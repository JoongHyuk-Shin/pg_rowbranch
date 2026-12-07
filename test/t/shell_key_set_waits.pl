use strict;
use warnings FATAL => 'all';
use IPC::Run;
use Time::HiRes qw(usleep);
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('key_set_waits');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
my $database = 'rb_key_set_waits';
$node->safe_psql('postgres', "CREATE DATABASE $database");

sub psql_command
{
	my (@args) = @_;
	return [ $node->installed_command('psql'), '-X', '-q', '-At', '-v', 'VERBOSITY=sqlstate', '-d', $node->connstr($database), @args ];
}

sub sorted_output
{
	my ($out) = @_;
	$out =~ s/\btw/shop/g;
	return join("\n", sort split /\n/, $out);
}

sub run
{
	my ($branch, $sql) = @_;
	my $out = '';
	IPC::Run::run(psql_command('-c', "SET rowbranch.branch = '$branch'", '-c', $sql), '<', \undef, '>&', \$out);
	return sorted_output($out);
}

sub waiting_on_lock
{
	return $node->safe_psql('postgres', "SELECT count(*) > 0 FROM pg_stat_activity WHERE datname = '$database' AND wait_event_type = 'Lock'") eq 't';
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
	my $run = IPC::Run::start(psql_command('-c', "SET rowbranch.branch = '$branch'", '-c', $second), '<', \undef, '>&', \$out);
	my $deadline = time + $PostgreSQL::Test::Utils::timeout_default;
	while ($run->pumpable && !waiting_on_lock() && time < $deadline)
	{
		$run->pump_nb;
		usleep(20_000);
	}
	my $early = $run->pumpable ? 'no' : 'yes';
	$holder->query_safe('COMMIT');
	$holder->quit;
	$run->finish;
	my $returned = join(' ', split /\n/, sorted_output($out));
	my $afterwards = join(' ', split /\n/, run($branch, $read));
	return "ended early [$early] returned [$returned] afterwards [$afterwards]";
}

sub on_tables
{
	my ($text, $table) = @_;
	$text =~ s/\{t\}/$table/g;
	return $text;
}

sub compare
{
	my ($branch, $sql, $read) = @_;
	my $plain = run('main', on_tables($sql, 'tw')) . "\n" . run('main', on_tables($read, 'tw'));
	my $enabled = run($branch, on_tables($sql, 'shop')) . "\n" . run($branch, on_tables($read, 'shop'));
	is($enabled, $plain, "$sql on $branch, then $read");
}

sub race
{
	my ($branch, $first, $second, $read, $results_only) = @_;
	my $plain = raced('main', map { on_tables($_, 'tw') } $first, $second, $read);
	my $enabled = raced($branch, map { on_tables($_, 'shop') } $first, $second, $read);
	if ($results_only)
	{
		s/^ended early \[[a-z]*\] // for ($plain, $enabled);
	}
	is($enabled, $plain, "$first, then $second on $branch, then $read" . ($results_only ? ' (results only)' : ''));
}

sub plan_is
{
	my ($shape, $sql) = @_;
	my ($found) = run('f', "EXPLAIN (COSTS OFF) $sql") =~ /((?:Insert on|Update on|Delete on) data)_/;
	is($found // '', $shape, "plan $shape: $sql");
}

my $setup = <<'SQL';
CREATE TABLE {t} (id int PRIMARY KEY, qty int, note text);
INSERT INTO {t} SELECT k, 5, 'n' FROM generate_series(1, 120) k;
CREATE TABLE {t}_kids (id int PRIMARY KEY, pid int REFERENCES {t});
INSERT INTO {t}_kids SELECT k, k FROM generate_series(101, 120) k;
CREATE TABLE {t}_up (id int PRIMARY KEY, note text);
INSERT INTO {t}_up SELECT k, 'u' FROM generate_series(1, 9) k;
CREATE TABLE {t}_upk (id int PRIMARY KEY, pid int REFERENCES {t}_up ON UPDATE CASCADE ON DELETE CASCADE);
INSERT INTO {t}_upk SELECT k, k FROM generate_series(1, 9) k;
CREATE TABLE {t}_res (id int PRIMARY KEY, note text);
INSERT INTO {t}_res SELECT k, 'r' FROM generate_series(1, 9) k;
CREATE TABLE {t}_resk (id int PRIMARY KEY, pid int REFERENCES {t}_res ON UPDATE RESTRICT);
INSERT INTO {t}_resk SELECT k, k FROM generate_series(1, 9) k;
CREATE TABLE {t}_tree (id int PRIMARY KEY, up int REFERENCES {t}_tree, note text);
INSERT INTO {t}_tree VALUES (1, NULL, 'a'), (2, 1, 'b'), (3, NULL, 'c'), (4, 3, 'd'), (5, NULL, 'e'), (6, NULL, 'f');
CREATE TABLE {t}_pp (id int PRIMARY KEY, note text);
INSERT INTO {t}_pp SELECT k, 'p' FROM generate_series(1, 9) k;
CREATE TABLE {t}_plain (id int PRIMARY KEY, pid int REFERENCES {t}_pp);
INSERT INTO {t}_plain VALUES (1, 1), (2, 2);
SQL
$node->safe_psql($database, join("\n", 'CREATE EXTENSION pg_rowbranch;', on_tables($setup, 'shop'), on_tables($setup, 'tw'),
		map({ "SELECT rowbranch.enable('$_');" } qw(shop shop_kids shop_up shop_upk shop_res shop_resk shop_tree shop_pp)),
		q{SELECT rowbranch.create_branch('f');}));
run('f', 'UPDATE shop SET qty = qty WHERE id BETWEEN 41 AND 60');

plan_is('Insert on data', q{UPDATE shop SET id = id, note = note || 'B' WHERE id = 1});
plan_is('Insert on data', q{UPDATE shop SET (id, note) = (id, note || 'B') WHERE id = 1});
plan_is('Insert on data', 'UPDATE shop SET (id, note) = (SELECT id, note FROM shop WHERE id = 2) WHERE id = 1');
plan_is('Insert on data', 'UPDATE shop_up SET id = id + 100 WHERE id = 1');

my $first = q{UPDATE {t} SET qty = qty + 2, note = note || 'A' WHERE id = {k};};
my $read = 'SELECT id, qty, note FROM {t} WHERE id IN ({k}, {k} + 200, {k} + 300) ORDER BY id;';
my @late = (q{UPDATE {t} SET id = id, qty = qty * 3, note = note || 'B' WHERE id = {k} RETURNING id, qty, note;},
	q{UPDATE {t} SET id = id, note = note || 'B' WHERE id = {k} AND qty = 5 RETURNING id;},
	q{UPDATE {t} SET (id, note) = (id, note || 'B') WHERE id = {k} RETURNING note;},
	q{UPDATE {t} SET id = {k}, qty = qty * 3 WHERE id = {k} AND note = 'nA' RETURNING qty;},
	q{UPDATE {t} SET id = id + 200, note = note || 'B' WHERE id = {k} RETURNING id, qty, note;},
	'UPDATE {t} SET id = id + 200 WHERE id = {k} AND qty = 5 RETURNING id;',
	q{UPDATE {t} SET (id, note) = (SELECT {k} + 200, 'sub') WHERE id = {k} RETURNING id, qty, note;});

sub keyed
{
	my ($text, $k) = @_;
	$text =~ s/\{k\}/$k/g;
	return $text;
}

for my $group ([ 'main', 0 ], [ 'f', 20 ], [ 'f', 40 ])
{
	my ($branch, $base) = @$group;
	my $i = 0;
	for my $late (@late)
	{
		$i++;
		my $k = $base + $i;
		race($branch, keyed($first, $k), keyed($late, $k), keyed($read, $k));
	}
	my $k = $base + 8;
	race($branch, "DELETE FROM {t} WHERE id = $k;", "UPDATE {t} SET id = id + 200, note = note || 'B' WHERE id = $k RETURNING id;", keyed($read, $k));
	$k = $base + 9;
	race($branch, "UPDATE {t} SET id = id + 300 WHERE id = $k;", "UPDATE {t} SET id = id + 200 WHERE id = $k RETURNING id;", keyed($read, $k));
	$k = $base + 10;
	my $kid = $k + 1000;
	race($branch, "UPDATE {t} SET id = id + 200 WHERE id = $k;", "INSERT INTO {t}_kids VALUES ($kid, $k);", "SELECT count(*) FROM {t}_kids WHERE id = $kid;");
	$k = $base + 11;
	$kid = $k + 1000;
	race($branch, "INSERT INTO {t}_kids VALUES ($kid, $k);", "UPDATE {t} SET id = id + 200 WHERE id = $k RETURNING id;",
		"SELECT id, pid::text FROM {t}_kids WHERE id = $kid UNION ALL SELECT id, note FROM {t} WHERE id IN ($k, $k + 200);");
	$k = $base + 12;
	$kid = $k + 1000;
	race($branch, "INSERT INTO {t}_kids VALUES ($kid, $k);", "UPDATE {t} SET id = id, note = note || 'B' WHERE id = $k RETURNING id, note;",
		"SELECT id, pid::text FROM {t}_kids WHERE id = $kid UNION ALL SELECT id, note FROM {t} WHERE id IN ($k, $k + 200);", 1);
}

race('main', 'UPDATE {t} SET qty = qty + 2 WHERE id = 101;', 'UPDATE {t} SET id = id + 200 WHERE id = 101 RETURNING id;', keyed($read, 101));
race('main', 'UPDATE {t} SET qty = qty + 2 WHERE id = 102;', 'UPDATE {t} SET id = id, qty = qty * 3 WHERE id = 102 RETURNING id, qty;', keyed($read, 102));
race('f', 'UPDATE {t} SET qty = qty + 2 WHERE id = 104;', 'UPDATE {t} SET id = id + 200 WHERE id = 104 RETURNING id;', keyed($read, 104));

my $kids = q{SELECT 'kid', id, pid FROM {t}_kids WHERE id BETWEEN 105 AND 110 ORDER BY id;};
compare('main', 'UPDATE {t} SET id = id + 200 WHERE id = 105 RETURNING id;', $kids);
compare('f', 'UPDATE {t} SET id = id + 200 WHERE id = 106 RETURNING id;', $kids);
compare('main', q{UPDATE {t} SET id = id, note = 'same' WHERE id = 107 RETURNING id, note;}, $kids);
compare('f', 'UPDATE {t} SET id = id WHERE id = 108 RETURNING id;', $kids);
compare('f', 'DELETE FROM {t}_kids WHERE pid = 106;', $kids);
compare('f', 'UPDATE {t} SET id = id + 200 WHERE id = 106 RETURNING id;', 'SELECT id FROM {t} WHERE id IN (106, 306);');

my $upk = q{SELECT 'kid', id, pid FROM {t}_upk WHERE id <> 1 ORDER BY id;};
my $up = 'SELECT id, note FROM {t}_up WHERE id NOT IN (1, 101) ORDER BY id;';
compare('main', 'UPDATE {t}_up SET id = id + 100 WHERE id = 1 RETURNING id;', q{SELECT 'kid', id, pid FROM {t}_upk WHERE id = 1;});
compare('f', 'UPDATE {t}_up SET id = id + 200 WHERE id IN (2, 3) RETURNING id;', $upk);
compare('f', q{UPDATE {t}_up SET id = id, note = 'x' WHERE id = 4 RETURNING id, note;}, $upk);
compare('f', $up, $upk);

my $resk = q{SELECT 'kid', id, pid FROM {t}_resk ORDER BY id;};
compare('main', 'UPDATE {t}_res SET id = id + 100 WHERE id = 1 RETURNING id;', $resk);
compare('f', 'UPDATE {t}_res SET id = id + 100 WHERE id = 2 RETURNING id;', $resk);
compare('f', q{UPDATE {t}_res SET id = id, note = 'x' WHERE id = 3 RETURNING id, note;}, 'SELECT id, note FROM {t}_res WHERE id = 3;');
compare('main', q{UPDATE {t}_res SET (id, note) = (id, 'y') WHERE id = 4 RETURNING id, note;}, 'SELECT id, note FROM {t}_res WHERE id = 4;');

my $tree = 'SELECT id, up, note FROM {t}_tree WHERE id IN (3, 4, 5, 103, 105) ORDER BY id;';
compare('main', 'UPDATE {t}_tree SET id = id + 100 WHERE id = 1 RETURNING id;', 'SELECT id, up, note FROM {t}_tree WHERE id IN (1, 2, 101) ORDER BY id;');
compare('f', 'UPDATE {t}_tree SET id = id + 100 WHERE id = 3 RETURNING id;', $tree);
compare('f', q{UPDATE {t}_tree SET id = id, note = 'x' WHERE id = 3 RETURNING id, note;}, $tree);
compare('f', 'UPDATE {t}_tree SET id = id + 100, up = id + 100 WHERE id = 5 RETURNING id, up;', $tree);
compare('main', 'UPDATE {t}_tree SET id = 9, up = 6 WHERE id = 6 RETURNING id, up;', 'SELECT id, up, note FROM {t}_tree WHERE id IN (6, 9) ORDER BY id;');

my $plain = q{SELECT 'plain', id, pid FROM {t}_plain ORDER BY id;};
compare('main', 'UPDATE {t}_pp SET id = id + 100 WHERE id = 1 RETURNING id;', $plain);
compare('f', 'UPDATE {t}_pp SET id = id + 100 WHERE id = 2 RETURNING id;', $plain);
compare('f', q{UPDATE {t}_pp SET id = id, note = 'x' WHERE id = 1 RETURNING id, note;}, $plain);
compare('f', 'UPDATE {t}_pp SET id = id + 100 WHERE id = 3 RETURNING id;', $plain);

done_testing();
