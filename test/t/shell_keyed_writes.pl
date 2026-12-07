use strict;
use warnings FATAL => 'all';
use IPC::Run;
use Time::HiRes qw(usleep);
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('keyed_writes');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
my $database = 'rb_keyed_writes';
$node->safe_psql('postgres', "CREATE DATABASE $database");

sub psql_command
{
	my (@args) = @_;
	return [ $node->installed_command('psql'), '-X', '-A', '-t', '-d', $node->connstr($database), @args ];
}

sub sorted_out
{
	my ($out) = @_;
	$out =~ s/items_[fm]/items/g;
	return join(' ', sort split /\n/, $out);
}

sub run_on
{
	my ($branch, $sql) = @_;
	my $out = '';
	IPC::Run::run(psql_command('-q', '-v', 'VERBOSITY=sqlstate', '-c', "SET rowbranch.branch = '$branch'", '-c', $sql), '<', \undef, '>&', \$out);
	return sorted_out($out);
}

sub tag_on
{
	my ($branch, $sql) = @_;
	my $out = '';
	IPC::Run::run(psql_command('-c', "SET rowbranch.branch = '$branch'", '-c', $sql), '<', \undef, '>&', \$out);
	my @lines = split /\n/, $out;
	return @lines ? $lines[-1] : '';
}

sub on_table
{
	my ($text, $table) = @_;
	$text =~ s/\{t\}/$table/g;
	return $text;
}

sub keyed
{
	my ($text, $k) = @_;
	$text =~ s/\{k\}/$k/g;
	return $text;
}

sub report
{
	my ($label, $plain, $enabled) = @_;
	is($enabled, $plain, $label);
}

sub compare
{
	my ($sql) = @_;
	for my $pair ([ 'f', 'items_f' ], [ 'main', 'items_m' ])
	{
		my ($branch, $twin) = @$pair;
		report("same on $branch: $sql", run_on('main', on_table($sql, $twin)), run_on($branch, on_table($sql, 'items')));
	}
}

sub compare_tag
{
	my ($sql) = @_;
	for my $pair ([ 'f', 'items_f' ], [ 'main', 'items_m' ])
	{
		my ($branch, $twin) = @$pair;
		report("same on $branch: tag of $sql", tag_on('main', on_table($sql, $twin)), tag_on($branch, on_table($sql, 'items')));
	}
}

sub raced
{
	my ($branch, $table, $first, $second, $k) = @_;
	my $holder = $node->background_psql($database, on_error_stop => 0);
	$holder->query_safe('SET client_min_messages = warning');
	$holder->query_safe("SET rowbranch.branch = '$branch'");
	$holder->query_safe('BEGIN');
	$holder->query_safe($first);
	my $out = '';
	my $run = IPC::Run::start(psql_command('-q', '-v', 'VERBOSITY=sqlstate', '-c', "SET rowbranch.branch = '$branch'", '-c', $second),
		'<', \undef, '>&', \$out);
	my $deadline = time + $PostgreSQL::Test::Utils::timeout_default;
	while ($run->pumpable
		&& $node->safe_psql('postgres', "SELECT count(*) = 0 FROM pg_stat_activity WHERE datname = '$database' AND wait_event_type = 'Lock'") eq 't'
		&& time < $deadline)
	{
		$run->pump_nb;
		usleep(20_000);
	}
	$holder->query_safe('COMMIT');
	$holder->quit;
	$run->finish;
	my $after = run_on($branch, "SELECT * FROM $table WHERE id IN ($k, $k + 100, $k + 200) ORDER BY id");
	return 'returned [' . sorted_out($out) . "] afterwards [$after]";
}

sub race
{
	my ($first_shape, $second_shape, $i) = @_;
	for my $case ([ 'f', 'items_f', 30 + $i ], [ 'f', 'items_f', 40 + $i ], [ 'main', 'items_m', 50 + $i ])
	{
		my ($branch, $twin, $key) = @$case;
		my $first = keyed($first_shape, $key);
		my $second = keyed($second_shape, $key);
		report("same on $branch, key $key: $first then $second",
			raced('main', $twin, on_table($first, $twin), on_table($second, $twin), $key),
			raced($branch, 'items', on_table($first, 'items'), on_table($second, 'items'), $key));
	}
}

sub plan_shape
{
	my ($expected, $sql) = @_;
	my $plan = $node->safe_psql($database, "SET rowbranch.branch = 'f';\nEXPLAIN (COSTS OFF) $sql");
	my ($shape) = $plan =~ /^((?:Insert on|Update on|Delete on|Merge on) [a-z_]+)/m;
	$shape =~ s/_[0-9]*$// if defined $shape;
	is($shape, $expected, "plan $expected: $sql");
}

my $setup = q{CREATE TABLE {t} (id int PRIMARY KEY, val text NOT NULL, n int, code text UNIQUE, tags text[] DEFAULT '{a,b}');
INSERT INTO {t} (id, val, n, code) SELECT k, 'v' || k, k, 'code' || k FROM generate_series(1, 70) k;};
$node->safe_psql($database, join("\n", 'CREATE EXTENSION pg_rowbranch;', on_table($setup, 'items'), on_table($setup, 'items_f'),
		on_table($setup, 'items_m'), q{SELECT rowbranch.enable('items');}, q{SELECT rowbranch.create_branch('f');},
		'CREATE ROLE rb_keys;', 'GRANT SELECT (id, val), UPDATE (id) ON items, items_f, items_m TO rb_keys;',
		'CREATE ROLE rb_vals;', 'GRANT SELECT (id, val), UPDATE (val) ON items, items_f, items_m TO rb_vals;'));
my $own = q{UPDATE {t} SET val = 'own' || id WHERE id BETWEEN 11 AND 20 OR id BETWEEN 41 AND 50 OR id BETWEEN 61 AND 70;};
run_on('f', on_table($own, 'items'));
run_on('main', on_table($own, 'items_f'));

compare(q{UPDATE {t} SET id = id + 100 WHERE id IN (1, 11) RETURNING id, val, code;});
compare(q{UPDATE {t} SET id = id, val = val || '+s' WHERE id IN (2, 12) RETURNING *;});
compare(q{UPDATE {t} SET id = 4 WHERE id = 3 RETURNING id;});
compare(q{UPDATE {t} AS x SET id = x.id + 200, code = 'c' || x.id WHERE x.id IN (5, 15) RETURNING x.id, x.code;});
compare(q{UPDATE {t} SET id = id + 300 WHERE val = 'none' RETURNING id;});
compare(q{UPDATE {t} SET id = (SELECT max(id) FROM {t} WHERE id < 100) + 1 WHERE id = 6 RETURNING id, val;});
compare(q{WITH w AS (SELECT 7 AS k UNION ALL SELECT 17) UPDATE {t} SET id = id + 400 WHERE id IN (SELECT k FROM w) RETURNING id;});
compare(q{UPDATE {t} SET id = id + 500, code = 'code9' WHERE id = 8 RETURNING id;});
compare(q{DELETE FROM {t} WHERE id = 9 RETURNING id;});
compare(q{UPDATE {t} SET id = 9 WHERE id = 10 RETURNING id, val, code;});
compare(q{UPDATE {t} SET id = id + 600 WHERE id IN (13, 14) RETURNING id;});
compare_tag(q{UPDATE {t} SET id = id + 700 WHERE id IN (16, 18);});
compare(q{PREPARE p(int) AS UPDATE {t} SET id = id + 800 WHERE id = $1 RETURNING id, val; EXECUTE p(19);});
compare(q{SET ROLE rb_keys; UPDATE {t} SET id = id + 900 WHERE id = 20 RETURNING id, val;});
compare(q{SET ROLE rb_vals; UPDATE {t} SET id = id + 900 WHERE id = 4 RETURNING id;});
compare(q{WITH next AS (SELECT id FROM {t} WHERE id = 21 FOR UPDATE) UPDATE {t} t SET val = t.val || '+L' FROM next WHERE t.id = next.id RETURNING t.val;});
compare(q{UPDATE {t} SET val = val || '+L' WHERE id IN (SELECT id FROM {t} WHERE id IN (22, 62) FOR UPDATE) RETURNING val;});
compare(q{UPDATE {t} SET val = val || '+L' WHERE id = 23 AND EXISTS (SELECT 1 FROM {t} s WHERE s.id = 24 FOR UPDATE) RETURNING val;});
compare(q{DELETE FROM {t} WHERE id IN (SELECT id FROM {t} WHERE id = 25 FOR UPDATE) RETURNING id;});
compare(q{UPDATE {t} SET id = id + 800 WHERE id IN (SELECT id FROM {t} WHERE id IN (26, 66) FOR UPDATE) RETURNING id, val;});
compare(q{SELECT id, val, code FROM {t} WHERE id < 30 OR id > 100 ORDER BY id;});

my $moved = 'SELECT * FROM items WHERE id IN (27, 50, 1027, 1050) ORDER BY id';
$node->safe_psql($database, q{SELECT rowbranch.create_branch('g', 'f');});
my $before = run_on('g', $moved);
run_on('f', 'UPDATE items SET id = id + 1000, val = val || \'+f\' WHERE id IN (27, 50)');
report('same on g: rows of g after f moved two of the rows g forked with', $before, run_on('g', $moved));
report('same on f: rows of f after it moved them', '1027|v27+f|27|code27|{a,b} 1050|own50+f|50|code50|{a,b}', run_on('f', $moved));

race(q{UPDATE {t} SET val = val || '+A' WHERE id = {k};}, q{UPDATE {t} SET id = id + 100 WHERE id = {k} RETURNING id, val;}, 1);
race(q{UPDATE {t} SET val = val || '+A' WHERE id = {k};},
	q{UPDATE {t} SET id = id + 100, val = val || '+B' WHERE id = {k} AND val NOT LIKE '%+A' RETURNING id, val;}, 2);
race(q{DELETE FROM {t} WHERE id = {k};}, q{UPDATE {t} SET id = id + 100 WHERE id = {k} RETURNING id;}, 3);
race(q{UPDATE {t} SET id = id + 100 WHERE id = {k};}, q{UPDATE {t} SET val = val || '+B' WHERE id = {k} RETURNING val;}, 4);
race(q{UPDATE {t} SET id = id + 100 WHERE id = {k};}, q{UPDATE {t} SET id = id + 200 WHERE id = {k} RETURNING id;}, 5);
race(q{INSERT INTO {t} (id, val) VALUES ({k} + 100, 'new');}, q{UPDATE {t} SET id = id + 100 WHERE id = {k} RETURNING id;}, 6);
race(q{UPDATE {t} SET val = val || '+A' WHERE id = {k};},
	q{WITH next AS (SELECT id FROM {t} WHERE id = {k} FOR UPDATE) UPDATE {t} t SET val = t.val || '+B' FROM next WHERE t.id = next.id RETURNING t.val;}, 7);
race(q{SELECT id FROM {t} WHERE id = {k} FOR UPDATE;}, q{UPDATE {t} SET val = val || '+B' WHERE id = {k} RETURNING val;}, 8);
race(q{UPDATE {t} SET val = val || '+A' WHERE id = {k};},
	q{UPDATE {t} SET id = id + 100 WHERE id IN (SELECT id FROM {t} WHERE id = {k} FOR UPDATE) RETURNING id, val;}, 9);

plan_shape('Insert on items', q{UPDATE items SET id = id + 100 WHERE id = 30 RETURNING id;});
plan_shape('Insert on data', q{UPDATE items SET val = val WHERE id IN (SELECT id FROM items WHERE id = 30 FOR UPDATE);});
plan_shape('Insert on data', q{WITH l AS (SELECT id FROM items WHERE id = 30 FOR UPDATE) UPDATE items SET val = val WHERE id = 30;});
plan_shape('Insert on items', q{UPDATE items SET id = id + 100 FROM (VALUES (30)) s(k) WHERE id = s.k;});

done_testing();
