use strict;
use warnings FATAL => 'all';
use IPC::Run;
use Time::HiRes qw(usleep);
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('code_set_excluded');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
my $database = 'rb_code_set_excluded';
$node->safe_psql('postgres', "CREATE DATABASE $database");

sub psql_command
{
	my (@args) = @_;
	return [ $node->installed_command('psql'), '-X', '-q', '-At', '-d', $node->connstr($database), @args ];
}

sub on_table
{
	my ($text, $table) = @_;
	$text =~ s/\{t\}/$table/g;
	return $text;
}

sub tidy
{
	my ($out) = @_;
	$out =~ s/\btw/shop/g;
	return join(' ', sort grep { $_ ne '' } split /\n/, $out);
}

sub run_on
{
	my ($branch, $sql) = @_;
	my $out = '';
	IPC::Run::run(psql_command('-v', 'VERBOSITY=sqlstate', '-c', "SET rowbranch.branch = '$branch'", '-c', $sql), '<', \undef, '>&', \$out);
	return tidy($out);
}

sub against_plain
{
	my ($label, $plain, $enabled) = @_;
	die "the plain twin gave no answer for: $label" if $plain eq '';
	is($enabled, $plain, $label);
}

sub compare
{
	my ($branch, $sql, $read) = @_;
	against_plain("$sql on $branch, then $read",
		run_on('main', on_table($sql, 'tw')) . ' | ' . run_on('main', on_table($read, 'tw')),
		run_on($branch, on_table($sql, 'shop')) . ' | ' . run_on($branch, on_table($read, 'shop')));
}

sub lock_waiter
{
	return $node->safe_psql('postgres',
		"SELECT count(*) FROM pg_stat_activity WHERE datname = '$database' AND application_name = 'second' AND wait_event_type = 'Lock'");
}

sub raced
{
	my ($branch, $first, $second, $read) = @_;
	my $holder = $node->background_psql($database, on_error_stop => 0);
	$holder->query_safe('SET client_min_messages = warning');
	$holder->query_safe("SET rowbranch.branch = '$branch'");
	$holder->query_safe('BEGIN');
	$holder->query($first);
	my $out = '';
	my $run;
	{
		local $ENV{PGAPPNAME} = 'second';
		$run = IPC::Run::start(psql_command('-v', 'VERBOSITY=sqlstate', '-c', "SET rowbranch.branch = '$branch'", '-c', $second), '<', \undef, '>&', \$out);
	}
	my $waited = 'at once';
	my $deadline = time + $PostgreSQL::Test::Utils::timeout_default;
	while ($run->pumpable && time < $deadline)
	{
		if (lock_waiter() eq '1')
		{
			$waited = 'waited';
			last;
		}
		$run->pump_nb;
		usleep(20_000);
	}
	$holder->query('COMMIT');
	$holder->quit;
	$run->finish;
	return "$waited, returned [" . tidy($out) . '] afterwards [' . run_on($branch, $read) . ']';
}

sub race
{
	my ($branch, $first, $second, $read) = @_;
	against_plain("$first, then $second on $branch, then $read",
		raced('main', on_table($first, 'tw'), on_table($second, 'tw'), on_table($read, 'tw')),
		raced($branch, on_table($first, 'shop'), on_table($second, 'shop'), on_table($read, 'shop')));
}

my $setup = q{CREATE TABLE {t} (id int PRIMARY KEY, code int UNIQUE, qty int, note text, EXCLUDE USING btree (code WITH =));
INSERT INTO {t} SELECT k, k + 1000, 5, 'n' FROM generate_series(1, 60) k;
CREATE TABLE {t}_kids (id int PRIMARY KEY, pcode int REFERENCES {t} (code));
INSERT INTO {t}_kids SELECT k, k + 1000 FROM generate_series(1, 60) k;
CREATE TABLE {t}_ex (id int PRIMARY KEY, code int, qty int, note text, EXCLUDE USING btree (code WITH =));
INSERT INTO {t}_ex SELECT k, k + 1000, 5, 'n' FROM generate_series(1, 60) k;
CREATE TABLE {t}_rng (id int PRIMARY KEY, slot int4range, span int4range, qty int, note text, EXCLUDE USING gist (slot WITH &&, span WITH &&));
INSERT INTO {t}_rng SELECT k, int4range(k * 10, k * 10 + 5), int4range(0, 100), 5, 'n' FROM generate_series(1, 60) k;
CREATE FUNCTION {t}_slot(k int, slot int4range) RETURNS int LANGUAGE plpgsql AS $f$#variable_conflict use_variable
BEGIN UPDATE {t}_rng SET slot = slot WHERE id = k; RETURN k; END $f$;};
$node->safe_psql($database, join("\n", 'CREATE EXTENSION pg_rowbranch;', on_table($setup, 'shop'), on_table($setup, 'tw')));
$node->safe_psql($database, "SELECT rowbranch.enable('$_')") for qw(shop shop_kids shop_ex shop_rng);
is($node->safe_psql($database, 'SELECT count(*) FROM rowbranch.enabled'), '4', '4 tables enabled');
$node->safe_psql($database, q{SELECT rowbranch.create_branch('f')});
$node->safe_psql($database, "SET rowbranch.branch = 'f'; UPDATE $_ SET qty = qty WHERE id BETWEEN 41 AND 60") for qw(shop shop_ex shop_rng);

my $first = q{UPDATE {t} SET qty = qty + 2, note = note || 'A' WHERE id = {k};};
my @lates = (
	[ '', 'UPDATE {t} SET code = code, qty = qty * 3 WHERE id = {k} RETURNING qty;', 'SELECT id, code, qty, note FROM {t} WHERE id = {k};' ],
	[ '', q{UPDATE {t} SET (code, note) = (code, note || 'B') WHERE id = {k} AND qty = 5 RETURNING id;}, 'SELECT id, code, qty, note FROM {t} WHERE id = {k};' ],
	[ '_ex', q{UPDATE {t} SET code = code, qty = qty * 3, note = note || 'B' WHERE id = {k} RETURNING id, qty, note;},
		'SELECT id, code, qty, note FROM {t} WHERE id = {k};' ],
	[ '_rng', q{UPDATE {t} SET slot = slot, qty = qty * 3, note = note || 'B' WHERE id = {k} RETURNING id, qty, note;},
		'SELECT id, slot, span, qty, note FROM {t} WHERE id = {k};' ]);
for my $group ([ 'main', 0 ], [ 'f', 20 ], [ 'f', 40 ])
{
	my ($branch, $base) = @$group;
	for my $late (@lates)
	{
		my ($suffix, $second, $read) = @$late;
		my $k = $base + ($second =~ /qty = 5/ ? 2 : 1);
		my @texts = map { my $text = $_; $text =~ s/\{k\}/$k/g; $text =~ s/\{t\}/{t}$suffix/g; $text } ($first, $second, $read);
		race($branch, @texts);
	}
}

compare('f', 'UPDATE {t}_rng SET span = span, slot = int4range(30, 35) WHERE id = 31 RETURNING id;', 'SELECT id, slot FROM {t}_rng WHERE id IN (3, 31) ORDER BY id;');
compare('f', 'SELECT {t}_slot(32, int4range(40, 45));', 'SELECT id, slot FROM {t}_rng WHERE id IN (4, 32) ORDER BY id;');

done_testing();
