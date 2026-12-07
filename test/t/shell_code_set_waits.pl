use strict;
use warnings FATAL => 'all';
use IPC::Run;
use Time::HiRes qw(usleep);
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('code_set_waits');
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

sub renamed_sorted
{
	my ($text) = @_;
	$text =~ s/\btw/shop/g;
	return join('', map { "$_\n" } sort split(/\n/, $text));
}

sub run_sql
{
	my ($branch, $sql) = @_;
	my $out = '';
	IPC::Run::run([ @psql, '-c', "SET rowbranch.branch = '$branch'", '-c', '\set VERBOSITY sqlstate', '-c', $sql ], '<', \undef, '>&', \$out);
	return renamed_sorted($out);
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
	return "ended early [$early] returned [" . flat(renamed_sorted($out)) . "] afterwards [" . flat(run_sql($branch, $read)) . "]";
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

my $setup = q{CREATE TABLE {t} (id int PRIMARY KEY, code int UNIQUE, qty int, note text);
INSERT INTO {t} SELECT k, k + 1000, 5, 'n' FROM generate_series(1, 120) k;
CREATE TABLE {t}_kids (id int PRIMARY KEY, pcode int REFERENCES {t} (code));
INSERT INTO {t}_kids SELECT k, k + 1000 FROM generate_series(1, 120) k WHERE k % 20 IN (7, 9) OR k > 100;
CREATE TABLE {t}_two (id int PRIMARY KEY, a int, b int, qty int, note text, UNIQUE (a, b));
INSERT INTO {t}_two SELECT k, k, k + 1000, 5, 'n' FROM generate_series(1, 60) k;
CREATE TABLE {t}_twok (id int PRIMARY KEY, pa int, pb int, FOREIGN KEY (pa, pb) REFERENCES {t}_two (a, b));
INSERT INTO {t}_twok SELECT k, k, k + 1000 FROM generate_series(1, 60) k WHERE k % 20 = 7 OR k > 50;
CREATE TABLE {t}_up (id int PRIMARY KEY, code int UNIQUE, note text);
INSERT INTO {t}_up SELECT k, k + 1000, 'u' FROM generate_series(1, 9) k;
CREATE TABLE {t}_upk (id int PRIMARY KEY, pcode int REFERENCES {t}_up (code) ON UPDATE CASCADE);
INSERT INTO {t}_upk SELECT k, k + 1000 FROM generate_series(1, 9) k;
CREATE TABLE {t}_res (id int PRIMARY KEY, code int UNIQUE, note text);
INSERT INTO {t}_res SELECT k, k + 1000, 'r' FROM generate_series(1, 9) k;
CREATE TABLE {t}_resk (id int PRIMARY KEY, pcode int REFERENCES {t}_res (code) ON UPDATE RESTRICT);
INSERT INTO {t}_resk SELECT k, k + 1000 FROM generate_series(1, 9) k;
CREATE TABLE {t}_nul (id int PRIMARY KEY, code int UNIQUE, note text);
INSERT INTO {t}_nul SELECT k, k + 1000, 's' FROM generate_series(1, 9) k;
CREATE TABLE {t}_nulk (id int PRIMARY KEY, pcode int REFERENCES {t}_nul (code) ON UPDATE SET NULL);
INSERT INTO {t}_nulk SELECT k, k + 1000 FROM generate_series(1, 9) k;
CREATE TABLE {t}_pp (id int PRIMARY KEY, code int UNIQUE, note text);
INSERT INTO {t}_pp SELECT k, k + 1000, 'p' FROM generate_series(1, 9) k;
CREATE TABLE {t}_plain (id int PRIMARY KEY, pcode int REFERENCES {t}_pp (code));
INSERT INTO {t}_plain VALUES (1, 1001), (2, 1002);
CREATE FUNCTION {t}_set(k int, code int) RETURNS int LANGUAGE plpgsql AS $f$
{pragma}
BEGIN UPDATE {t} SET code = code WHERE id = k; RETURN k; END $f$;};
my $pragma = chr(35) . 'variable_conflict use_variable';
$setup =~ s/\{pragma\}/$pragma/;
$node->safe_psql('postgres', 'CREATE EXTENSION pg_rowbranch');
$node->safe_psql('postgres', on_table($setup, 'shop'));
$node->safe_psql('postgres', on_table($setup, 'tw'));
$node->safe_psql('postgres', "SELECT rowbranch.enable('$_')")
  for qw(shop shop_kids shop_two shop_twok shop_up shop_upk shop_res shop_resk shop_nul shop_nulk shop_pp);
is($node->safe_psql('postgres', 'SELECT count(*) FROM rowbranch.enabled'), '11', '11 tables enabled');
$node->safe_psql('postgres', q{SELECT rowbranch.create_branch('f')});
run_sql('f', "UPDATE $_ SET qty = qty WHERE id BETWEEN 41 AND 60") for qw(shop shop_two);

for my $branch ('main', 'f')
{
	plan_shape('Insert on data', $branch, q{UPDATE shop SET code = code, note = note || 'B' WHERE id = 1});
	plan_shape('Insert on data', $branch, q{UPDATE shop SET (code, note) = (code, note || 'B') WHERE id = 1});
	plan_shape('Insert on data', $branch, 'UPDATE shop SET code = code + 500 WHERE id = 1');
	plan_shape('Insert on data', $branch, 'UPDATE shop_two SET (a, b) = (a, b), qty = qty * 3 WHERE id = 1');
}

sub with_k
{
	my ($text, $k) = @_;
	$text =~ s/\{k\}/$k/g;
	return $text;
}

sub kid_insert
{
	my ($k) = @_;
	return 'INSERT INTO {t}_kids VALUES (' . ($k + 1000) . ', ' . ($k + 1000) . ');';
}

my $first = q{UPDATE {t} SET qty = qty + 2, note = note || 'A' WHERE id = {k};};
my $read = 'SELECT id, code, qty, note FROM {t} WHERE id = {k};';
my $kids = q{SELECT 'kid', id, pcode FROM {t}_kids WHERE id = {k} OR id = {k} + 1000 UNION ALL SELECT 'row', id, code FROM {t} WHERE id = {k};};
my @lates = (
	q{UPDATE {t} SET code = code, qty = qty * 3, note = note || 'B' WHERE id = {k} RETURNING id, qty, note;},
	q{UPDATE {t} SET code = code, note = note || 'B' WHERE id = {k} AND qty = 5 RETURNING id;},
	q{UPDATE {t} SET (code, note) = (code, note || 'B') WHERE id = {k} RETURNING note;},
	q{UPDATE {t} SET code = {k} + 1000, qty = qty * 3 WHERE id = {k} AND note = 'nA' RETURNING qty;},
	q{UPDATE {t} SET code = code + 500, note = note || 'B' WHERE id = {k} RETURNING id, code, qty, note;},
	q{UPDATE {t} SET code = code + 500 WHERE id = {k} AND qty = 5 RETURNING id;});

for my $group ([ 'main', 0 ], [ 'f', 20 ], [ 'f', 40 ])
{
	my ($branch, $base) = @$group;
	my $i = 0;
	for my $late (@lates)
	{
		$i++;
		my $k = $base + $i;
		race($branch, with_k($first, $k), with_k($late, $k), with_k($read, $k));
	}
	my $k = $base + 7;
	race($branch, with_k($first, $k), "UPDATE {t} SET code = code + 500 WHERE id = $k RETURNING id;", with_k($read, $k));
	$k = $base + 8;
	race($branch, "UPDATE {t} SET code = code + 500 WHERE id = $k;", kid_insert($k), with_k($kids, $k));
	$k = $base + 10;
	race($branch, kid_insert($k), "UPDATE {t} SET code = code + 500 WHERE id = $k RETURNING id;", with_k($kids, $k));
	$k = $base + 11;
	race($branch, kid_insert($k), "UPDATE {t} SET code = code, note = note || 'B' WHERE id = $k RETURNING id, note;",
		with_k($kids, $k) . " SELECT id, note FROM {t} WHERE id = $k;");
	$k = $base + 12;
	race($branch, "UPDATE {t} SET code = code, note = note || 'A' WHERE id = $k;", kid_insert($k), with_k($kids, $k));
	$k = $base + 1;
	race($branch, "UPDATE {t}_two SET qty = qty + 2, note = note || 'A' WHERE id = $k;",
		"UPDATE {t}_two SET a = a, qty = qty * 3, note = note || 'B' WHERE id = $k RETURNING id, qty, note;", "SELECT id, a, b, qty, note FROM {t}_two WHERE id = $k;");
	$k = $base + 2;
	race($branch, "UPDATE {t}_two SET qty = qty + 2, note = note || 'A' WHERE id = $k;",
		"UPDATE {t}_two SET (a, b) = (a, b), note = note || 'B' WHERE id = $k AND qty = 5 RETURNING id;", "SELECT id, a, b, qty, note FROM {t}_two WHERE id = $k;");
	$k = $base + 7;
	race($branch, "UPDATE {t}_two SET qty = qty + 2, note = note || 'A' WHERE id = $k;",
		"UPDATE {t}_two SET b = b + 500 WHERE id = $k RETURNING id;", "SELECT id, a, b, qty, note FROM {t}_two WHERE id = $k;");
}

sub row
{
	my ($ids) = @_;
	return "SELECT 'row', id, code FROM {t} WHERE id IN ($ids) UNION ALL SELECT 'kid', id, pcode FROM {t}_kids WHERE id IN ($ids) ORDER BY 1, 2;";
}
compare('main', 'UPDATE {t} SET code = code + 500 WHERE id = 101 RETURNING id;', row(101));
compare('f', 'UPDATE {t} SET code = code + 500 WHERE id = 102 RETURNING id;', row(102));
compare('main', q{UPDATE {t} SET code = code, note = 'same' WHERE id = 103 RETURNING id, note;}, row(103));
compare('f', q{UPDATE {t} SET (code, note) = (code, 'same') WHERE id = 104 RETURNING id, note;}, row(104));
compare('f', 'DELETE FROM {t}_kids WHERE pcode = 1105;', row(105));
compare('f', 'UPDATE {t} SET code = code + 500 WHERE id = 105 RETURNING id, code;', row(105));
compare('f', q{UPDATE {t} SET code = 1106, note = 'x' WHERE id = 106 RETURNING id, code, note;}, row(106));
compare('main', 'UPDATE {t} SET code = 2213 - code WHERE id IN (106, 107) RETURNING id, code;', row('106, 107'));
compare('f', q{MERGE INTO {t} USING (VALUES (108)) v(k) ON id = v.k WHEN MATCHED THEN UPDATE SET code = code, note = 'merged';},
	'SELECT id, code, note FROM {t} WHERE id = 108;');
compare('main', 'MERGE INTO {t} USING (VALUES (109)) v(k) ON id = v.k WHEN MATCHED THEN UPDATE SET code = code + 500;', row(109));
compare('f', 'MERGE INTO {t} USING (VALUES (110)) v(k) ON id = v.k WHEN MATCHED THEN UPDATE SET code = code + 500;', row(110));
compare('main', 'SELECT {t}_set(113, 1613);', row(113));
compare('f', 'SELECT {t}_set(114, 1614);', row(114));
compare('f', 'SELECT {t}_set(60, 1660);', row(60));
compare('main', 'DELETE FROM {t}_kids WHERE pcode = 1112;', row(112));
compare('main', 'UPDATE {t} SET code = code + 500 WHERE id = 112 RETURNING id, code;', row(112));

sub two
{
	my ($ids) = @_;
	return "SELECT 'two', id, a, b FROM {t}_two WHERE id IN ($ids) UNION ALL SELECT 'kid', id, pb FROM {t}_twok WHERE id IN ($ids) ORDER BY 1, 2;";
}
compare('main', 'UPDATE {t}_two SET b = b + 500 WHERE id = 51 RETURNING id;', two(51));
compare('f', 'UPDATE {t}_two SET a = a + 500 WHERE id = 52 RETURNING id;', two(52));
compare('f', q{UPDATE {t}_two SET (a, b) = (a, b), note = 'x' WHERE id = 53 RETURNING id, note;}, two(53));
compare('f', 'DELETE FROM {t}_twok WHERE id = 54;', two(54));
compare('f', 'UPDATE {t}_two SET b = b + 500 WHERE id = 54 RETURNING id, b;', two(54));
compare('main', 'UPDATE {t}_two SET b = b + 500 WHERE id = 3 RETURNING id, b;', two(3));

compare('main', 'UPDATE {t}_up SET code = code + 100 WHERE id = 1 RETURNING id, code;', q{SELECT 'kid', id, pcode FROM {t}_upk WHERE id = 1;});
compare('f', 'UPDATE {t}_up SET code = code + 200 WHERE id IN (2, 3) RETURNING id, code;', q{SELECT 'kid', id, pcode FROM {t}_upk WHERE id IN (2, 3, 4) ORDER BY id;});
compare('f', q{UPDATE {t}_up SET code = code, note = 'x' WHERE id = 4 RETURNING id, note;}, q{SELECT 'kid', id, pcode FROM {t}_upk WHERE id IN (2, 3, 4) ORDER BY id;});

compare('main', 'UPDATE {t}_res SET code = code + 100 WHERE id = 1 RETURNING id;', q{SELECT 'kid', id, pcode FROM {t}_resk WHERE id = 1;});
compare('f', 'UPDATE {t}_res SET code = code + 100 WHERE id = 2 RETURNING id;', q{SELECT 'kid', id, pcode FROM {t}_resk WHERE id = 2;});
compare('f', q{UPDATE {t}_res SET code = code, note = 'x' WHERE id = 3 RETURNING id, note;}, 'SELECT id, code, note FROM {t}_res WHERE id = 3;');

compare('main', 'UPDATE {t}_nul SET code = code + 100 WHERE id = 1 RETURNING id;', q{SELECT 'kid', id, pcode FROM {t}_nulk WHERE id = 1;});
compare('f', 'UPDATE {t}_nul SET code = code + 100 WHERE id = 2 RETURNING id;', q{SELECT 'kid', id, pcode FROM {t}_nulk WHERE id IN (2, 3) ORDER BY id;});
compare('f', q{UPDATE {t}_nul SET (code, note) = (code, 'x') WHERE id = 3 RETURNING id, note;}, q{SELECT 'kid', id, pcode FROM {t}_nulk WHERE id IN (2, 3) ORDER BY id;});

sub pp
{
	my ($ids) = @_;
	return "SELECT 'pp', id, code FROM {t}_pp WHERE id IN ($ids) UNION ALL SELECT 'plain', id, pcode FROM {t}_plain WHERE id IN ($ids) ORDER BY 1, 2;";
}
compare('main', 'UPDATE {t}_pp SET code = code + 100 WHERE id = 1 RETURNING id;', pp(1));
compare('f', 'UPDATE {t}_pp SET code = code + 100 WHERE id = 2 RETURNING id;', pp(2));
compare('f', q{UPDATE {t}_pp SET code = code, note = 'x' WHERE id = 1 RETURNING id, note;}, pp(1));
compare('f', 'UPDATE {t}_pp SET code = code + 100 WHERE id = 3 RETURNING id, code;', pp(3));
compare('main', 'UPDATE {t}_pp SET code = code + 100 WHERE id = 4 RETURNING id, code;', pp(4));

done_testing();
