use strict;
use warnings FATAL => 'all';
use IPC::Run;
use Time::HiRes qw(usleep);
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('exclusion_column_late');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
my @psql = ($node->installed_command('psql'), '-X', '-q', '-A', '-t', '-d', $node->connstr('postgres'));

sub on_table
{
	my ($text, $table) = @_;
	$text =~ s/\{t\}/$table/g;
	return $text;
}

sub run_sql
{
	my ($branch, $sql) = @_;
	my $out = '';
	IPC::Run::run([ @psql, '-c', "SET rowbranch.branch = '$branch'", '-c', '\set VERBOSITY sqlstate', '-c', $sql ], '<', \undef, '>&', \$out);
	$out =~ s/\btw/shop/g;
	return $out;
}

sub flat
{
	my ($text) = @_;
	$text =~ s/\n+\z//;
	$text =~ s/\n/ /g;
	return "$text ";
}

sub report
{
	my ($name, $plain, $enabled) = @_;
	my $wanted = ($plain eq '' || $plain =~ /could not connect|connection to server/) ? 'an answer from the plain table' : $plain;
	is($enabled, $wanted, $name);
}

sub compare
{
	my ($branch, $sql, $read) = @_;
	report("$sql on $branch, then $read",
		run_sql('main', on_table($sql, 'tw')) . run_sql('main', on_table($read, 'tw')),
		run_sql($branch, on_table($sql, 'shop')) . run_sql($branch, on_table($read, 'shop')));
}

sub raced
{
	my ($branch, $first, $second, $read) = @_;
	my $holder = $node->background_psql('postgres', on_error_stop => 0);
	$holder->query_safe('SET client_min_messages = warning');
	$holder->query_safe("SET rowbranch.branch = '$branch'");
	$holder->query_safe('BEGIN');
	$holder->query($first);
	my $out = '';
	my $run = IPC::Run::start([ @psql, '-c', "SET rowbranch.branch = '$branch'", '-c', '\set VERBOSITY sqlstate', '-c', $second ],
		'<', \undef, '>&', \$out);
	my $deadline = time + $PostgreSQL::Test::Utils::timeout_default;
	while ($run->pumpable
		&& $node->safe_psql('postgres', "SELECT count(*) = 0 FROM pg_stat_activity WHERE datname = 'postgres' AND wait_event_type = 'Lock'") eq 't'
		&& time < $deadline)
	{
		$run->pump_nb;
		usleep(20_000);
	}
	my $early = $run->pumpable ? 'no' : 'yes';
	$holder->query('COMMIT');
	$holder->quit;
	$run->finish;
	$out =~ s/\btw/shop/g;
	return "ended early [$early] returned [" . flat($out) . "] afterwards [" . flat(run_sql($branch, $read)) . "]";
}

sub race
{
	my ($branch, $first, $second, $read) = @_;
	report("$first, then $second on $branch, then $read",
		raced('main', on_table($first, 'tw'), on_table($second, 'tw'), on_table($read, 'tw')),
		raced($branch, on_table($first, 'shop'), on_table($second, 'shop'), on_table($read, 'shop')));
}

sub plan_shape
{
	my ($expected, $branch, $sql) = @_;
	my ($shape) = run_sql($branch, "EXPLAIN (COSTS OFF) $sql") =~ /((?:Insert on|Update on|Delete on|Merge on) (?:data_|shop))/;
	$shape //= '';
	$shape =~ s/_$//;
	is($shape, $expected, "plan $expected: $sql on $branch");
}

my $setup = q{CREATE TABLE {t} (id int PRIMARY KEY, code int, slot int4range, span int4range, gone bool, pcode int, qty int, note text,
  EXCLUDE USING btree (code WITH =),
  EXCLUDE USING gist (slot WITH &&, span WITH &&),
  EXCLUDE USING btree (pcode WITH =) WHERE (NOT gone));
INSERT INTO {t} SELECT k, 10 * k + 1000, int4range(10 * k, 10 * k + 5), int4range(0, 100), k % 2 = 0, 10 * k + 2000, 5, 'n'
  FROM generate_series(1, 60) k;
CREATE TABLE {t}_d (id int PRIMARY KEY, code int, qty int, note text, EXCLUDE USING btree (code WITH =) DEFERRABLE INITIALLY DEFERRED);
INSERT INTO {t}_d SELECT k, 10 * k + 1000, 5, 'n' FROM generate_series(1, 60) k;};
$node->safe_psql('postgres', 'CREATE EXTENSION pg_rowbranch');
$node->safe_psql('postgres', on_table($setup, 'shop'));
$node->safe_psql('postgres', on_table($setup, 'tw'));
$node->safe_psql('postgres', "SELECT rowbranch.enable('$_')") for qw(shop shop_d);
is($node->safe_psql('postgres', 'SELECT count(*) FROM rowbranch.enabled'), '2', '2 tables enabled');
$node->safe_psql('postgres', q{SELECT rowbranch.create_branch('f')});
run_sql('f', "UPDATE $_ SET qty = qty WHERE id BETWEEN 41 AND 60") for qw(shop shop_d);

for my $branch ('main', 'f')
{
	plan_shape('Insert on data', $branch, 'UPDATE shop SET code = code + 3 WHERE id = 1');
	plan_shape('Insert on data', $branch, 'UPDATE shop SET slot = int4range(lower(slot) + 1, upper(slot)) WHERE id = 1');
	plan_shape('Insert on data', $branch, 'UPDATE shop SET gone = NOT gone WHERE id = 1');
	plan_shape('Insert on data', $branch, 'UPDATE shop_d SET code = code + 3 WHERE id = 1');
}

my $read = 'SELECT id, code, slot, gone, pcode, qty, note FROM {t} WHERE id IN ({k}, {k} + 1) ORDER BY id;';
my $read_d = 'SELECT id, code, qty, note FROM {t}_d WHERE id IN ({k}, {k} + 1) ORDER BY id;';
my @lates = (
	[ 1, q{UPDATE {t} SET qty = qty + 2, note = note || 'A' WHERE id = {k};},
		q{UPDATE {t} SET code = code + 3, note = note || 'B' WHERE id = {k} RETURNING id, code, qty, note;}, $read ],
	[ 2, q{UPDATE {t} SET qty = qty + 2, note = note || 'A' WHERE id = {k};},
		q{UPDATE {t} SET slot = int4range(lower(slot) + 1, upper(slot)), qty = qty * 3 WHERE id = {k} RETURNING id, slot, qty;}, $read ],
	[ 3, q{UPDATE {t} SET qty = qty + 2, note = note || 'A' WHERE id = {k};},
		q{UPDATE {t} SET gone = NOT gone, qty = qty * 3 WHERE id = {k} RETURNING id, gone, qty;}, $read ],
	[ 4, q{UPDATE {t} SET code = code + 5 WHERE id = {k};}, q{UPDATE {t} SET code = code + 5, qty = qty * 3 WHERE id = {k} RETURNING id, code;}, $read ],
	[ 6, q{UPDATE {t} SET code = code + 5 WHERE id = {k};}, q{UPDATE {t} SET code = code + 10, qty = qty * 3 WHERE id = {k} RETURNING id, code;}, $read ],
	[ 8, q{UPDATE {t} SET slot = int4range(lower(slot) + 3, upper(slot) + 3) WHERE id = {k};},
		q{UPDATE {t} SET slot = int4range(lower(slot), upper(slot) + 5) WHERE id = {k} RETURNING id, slot;}, $read ],
	[ 10, q{UPDATE {t} SET pcode = pcode + 10 WHERE id = {k};}, q{UPDATE {t} SET gone = NOT gone WHERE id = {k} RETURNING id, gone, pcode;}, $read ],
	[ 12, q{UPDATE {t} SET code = 9000 + {k} WHERE id = {k} + 1;}, q{UPDATE {t} SET code = 9000 + {k} WHERE id = {k} RETURNING id, code;}, $read ],
	[ 14, q{UPDATE {t}_d SET code = code + 5 WHERE id = {k};},
		q{BEGIN; UPDATE {t}_d SET code = code + 5 WHERE id = {k} RETURNING id, code; COMMIT;}, $read_d ],
	[ 16, q{UPDATE {t}_d SET code = code + 5 WHERE id = {k};},
		q{BEGIN; UPDATE {t}_d SET code = code + 5 WHERE id = {k} RETURNING id, code; UPDATE {t}_d SET code = code + 1 WHERE id = {k} RETURNING id, code; COMMIT;}, $read_d ]);
for my $group ([ 'main', 0 ], [ 'f', 20 ], [ 'f', 40 ])
{
	my ($branch, $base) = @$group;
	for my $late (@lates)
	{
		my ($offset, @texts) = @$late;
		my $k = $base + $offset;
		s/\{k\}/$k/g for @texts;
		race($branch, @texts);
	}
}

compare('f', 'UPDATE {t} SET code = 1190 WHERE id = 18 RETURNING id;', 'SELECT id, code FROM {t} WHERE id IN (18, 19) ORDER BY id;');
compare('f', 'UPDATE {t} SET slot = int4range(382, 392) WHERE id = 38 RETURNING id;', 'SELECT id, slot FROM {t} WHERE id IN (38, 39) ORDER BY id;');
compare('f', 'UPDATE {t} SET slot = int4range(382, 389) WHERE id = 38 RETURNING id, slot;', 'SELECT id, slot FROM {t} WHERE id IN (38, 39) ORDER BY id;');
compare('f', 'UPDATE {t} SET gone = false, pcode = pcode + 10 WHERE id = 18 RETURNING id;', 'SELECT id, gone, pcode FROM {t} WHERE id IN (18, 19) ORDER BY id;');
compare('f', 'UPDATE {t} SET gone = false WHERE id = 20 RETURNING id, gone;', 'SELECT id, gone, pcode FROM {t} WHERE id = 20;');
compare('f', 'MERGE INTO {t} USING (VALUES (39)) v(k) ON {t}.id = v.k WHEN MATCHED THEN UPDATE SET code = 1400;', 'SELECT id, code FROM {t} WHERE id IN (39, 40) ORDER BY id;');
compare('f', 'UPDATE {t} SET code = 1590 WHERE id = 58 RETURNING id;', 'SELECT id, code FROM {t} WHERE id IN (58, 59) ORDER BY id;');
compare('f', 'UPDATE {t} SET code = 1180 WHERE id = 58 RETURNING id;', 'SELECT id, code FROM {t} WHERE id IN (18, 58) ORDER BY id;');
compare('f', 'UPDATE {t} SET code = code + 1 WHERE id = 59 RETURNING id, code;', 'SELECT id, code FROM {t} WHERE id = 59;');
compare('f', 'BEGIN; UPDATE {t}_d SET code = 1090 WHERE id = 8 RETURNING id; COMMIT;', 'SELECT id, code FROM {t}_d WHERE id IN (8, 9) ORDER BY id;');
compare('f', 'BEGIN; UPDATE {t}_d SET code = 1100 WHERE id = 9 RETURNING id; UPDATE {t}_d SET code = 1101 WHERE id = 9 RETURNING id; COMMIT;',
	'SELECT id, code FROM {t}_d WHERE id IN (9, 10) ORDER BY id;');
compare('f', 'BEGIN; SET CONSTRAINTS ALL IMMEDIATE; UPDATE {t}_d SET code = 1120 WHERE id = 11 RETURNING id; COMMIT;',
	'SELECT id, code FROM {t}_d WHERE id IN (11, 12) ORDER BY id;');
compare('f', 'BEGIN; UPDATE {t}_d SET code = 1480 WHERE id = 47 RETURNING id; COMMIT;', 'SELECT id, code FROM {t}_d WHERE id IN (47, 48) ORDER BY id;');
compare('main', 'UPDATE {t} SET code = 1190 WHERE id = 18 RETURNING id;', 'SELECT id, code FROM {t} WHERE id IN (18, 19) ORDER BY id;');
compare('main', 'BEGIN; UPDATE {t}_d SET code = 1030 WHERE id = 2 RETURNING id; COMMIT;', 'SELECT id, code FROM {t}_d WHERE id IN (2, 3) ORDER BY id;');

done_testing();
