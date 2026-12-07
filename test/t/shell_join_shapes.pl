use strict;
use warnings FATAL => 'all';
use IPC::Run;
use Time::HiRes qw(usleep);
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('join_shapes');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
my $database = 'rb_join_shapes';
$node->safe_psql('postgres', "CREATE DATABASE $database");

sub psql_command
{
	my (@args) = @_;
	return [ $node->installed_command('psql'), '-X', '-q', '-A', '-t', '-d', $node->connstr($database), @args ];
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
	IPC::Run::run(psql_command('-v', 'VERBOSITY=sqlstate', '-c', "SET rowbranch.branch = '$branch'", '-c', $sql), '<', \undef, '>&', \$out);
	return sorted_out($out);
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
	die "the plain twin gave no answer for: $label" if $plain eq '';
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

sub raced
{
	my ($branch, $table, $first, $second, $k) = @_;
	my $holder = $node->background_psql($database, on_error_stop => 0);
	$holder->query_safe('SET client_min_messages = warning');
	$holder->query_safe("SET rowbranch.branch = '$branch'");
	$holder->query_safe('BEGIN');
	$holder->query_safe($first);
	my $out = '';
	my $run = IPC::Run::start(psql_command('-v', 'VERBOSITY=sqlstate', '-c', "SET rowbranch.branch = '$branch'", '-c', $second),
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
	my $after = run_on($branch, "SELECT * FROM $table WHERE id = $k");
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
	my ($shape) = $plan =~ /^((?:Insert on|Update on|Delete on) [a-z_]+)/m;
	$shape =~ s/_[0-9]*$// if defined $shape;
	is($shape, $expected, "plan $expected: $sql");
}

my $setup = q{CREATE TABLE {t} (id int PRIMARY KEY, val text NOT NULL, n int, grp int);
INSERT INTO {t} SELECT k, 'v' || k, k, 1 FROM generate_series(1, 60) k;};
$node->safe_psql($database, join("\n", 'CREATE EXTENSION pg_rowbranch;', on_table($setup, 'items'), on_table($setup, 'items_f'),
		on_table($setup, 'items_m'), 'CREATE TABLE picks (id int PRIMARY KEY);', 'INSERT INTO picks SELECT generate_series(1, 60);',
		'CREATE TABLE pairs (id int, tag text);', q{INSERT INTO pairs SELECT k, t FROM generate_series(1, 60) k, unnest(ARRAY['a', 'b']) t;},
		'CREATE TABLE groups (grp int PRIMARY KEY, label text);', q{INSERT INTO groups VALUES (3, 'three'), (1, 'one'), (2, 'two');},
		q{SELECT rowbranch.enable('items');}, q{SELECT rowbranch.create_branch('f');}, 'CREATE ROLE rb_cols;',
		'GRANT SELECT (val, grp), UPDATE (val) ON items, items_f, items_m TO rb_cols;', 'GRANT SELECT ON groups TO rb_cols;'));
my $own = q{UPDATE {t} SET val = 'own' || id WHERE id BETWEEN 11 AND 20 OR id BETWEEN 41 AND 50;};
run_on('f', on_table($own, 'items'));
run_on('main', on_table($own, 'items_f'));

compare(q{UPDATE {t} SET val = val || '!' WHERE id IN (SELECT id FROM picks WHERE id IN (2, 12)) RETURNING id, val;});
compare(q{UPDATE {t} SET val = val || '?' WHERE EXISTS (SELECT 1 FROM picks WHERE picks.id = n) AND id IN (3, 13) RETURNING id, val;});
compare(q{UPDATE {t} SET val = val || (SELECT '+s') WHERE id IN (4, 14) RETURNING val;});
compare(q{UPDATE {t} t SET val = t.val || '+m' FROM pairs p WHERE t.id = p.id AND t.id IN (5, 15) RETURNING t.id, t.val;});
compare(q{WITH w AS (SELECT 6 AS id UNION ALL SELECT 16) UPDATE {t} t SET val = 'w' FROM w WHERE t.id = w.id RETURNING t.*;});
compare(q{DELETE FROM {t} t USING pairs p WHERE t.id = p.id AND p.id IN (7, 17) RETURNING t.*;});
compare(q{UPDATE {t} t SET val = g.label FROM groups g WHERE t.grp = g.grp AND t.id IN (8, 18) RETURNING t.val;});
compare(q{UPDATE {t} t SET n = n + 100 FROM groups g WHERE t.grp = g.grp AND t.id IN (9, 19) RETURNING t.id, t.n, g.label;});
compare(q{SET ROLE rb_cols; UPDATE {t} t SET val = t.val || '+r' FROM groups g WHERE t.grp = g.grp AND t.val IN ('v10', 'own20') RETURNING t.val;});
compare(q{SET ROLE rb_cols; UPDATE {t} t SET val = t.val || '+r' FROM groups g WHERE t.grp = g.grp AND t.val = 'v10+r' RETURNING t.n;});
compare(q{UPDATE {t} t SET (val, n) = (g.label, t.n + length(g.label)), grp = DEFAULT FROM groups g WHERE t.grp = g.grp AND t.id IN (1, 11) RETURNING t.*;});
compare(q{SELECT * FROM {t} ORDER BY id;});

race(q{UPDATE {t} SET grp = 2 WHERE id = {k};},
	q{UPDATE {t} t SET val = t.val || '+B' FROM groups g WHERE t.grp = g.grp AND t.id = {k} RETURNING t.val;}, 1);
race(q{UPDATE {t} SET n = n + 1000 WHERE id = {k};},
	q{UPDATE {t} SET val = val || '+B' WHERE id = {k} AND EXISTS (SELECT 1 FROM picks WHERE picks.id = n) RETURNING val, n;}, 2);
race(q{UPDATE {t} SET grp = 2 WHERE id = {k};},
	q{DELETE FROM {t} t USING groups g WHERE t.grp = g.grp AND g.grp = 1 AND t.id = {k} RETURNING t.val;}, 3);
race(q{UPDATE {t} SET val = val || '+A' WHERE id = {k};},
	q{UPDATE {t} t SET val = t.val || '+B' FROM pairs p WHERE t.id = p.id AND t.id = {k} RETURNING t.val;}, 4);
race(q{UPDATE {t} SET val = val || '+A' WHERE id = {k};},
	q{UPDATE {t} SET val = val || '+B' WHERE id = {k} AND n = (SELECT max(id) FROM picks WHERE id <= n) RETURNING val;}, 5);
race(q{UPDATE {t} SET val = val || '+A' WHERE id = {k};},
	q{UPDATE {t} t SET val = t.val || g.label FROM groups g WHERE t.grp = g.grp AND t.id = {k} RETURNING t.val;}, 6);
race(q{UPDATE {t} SET grp = 2 WHERE id = {k};},
	q{UPDATE {t} t SET val = g.label FROM groups g WHERE g.grp + 0 BETWEEN t.grp AND t.grp + 1 AND t.id = {k} RETURNING t.val;}, 7);

plan_shape('Insert on data', q{UPDATE items SET val = 'a' WHERE id = (SELECT id FROM picks WHERE id = 1)});
plan_shape('Insert on data', q{UPDATE items SET val = (SELECT 'a') WHERE id = 1});
plan_shape('Insert on data', q{UPDATE items t SET val = 'a' FROM picks p WHERE t.id = p.id RETURNING t.val});
plan_shape('Insert on data', q{WITH w AS (SELECT 1 AS id) UPDATE items t SET val = 'a' FROM w WHERE t.id = w.id});
plan_shape('Insert on data', q{DELETE FROM items t USING picks p WHERE t.id = p.id RETURNING t.*});
plan_shape('Insert on data', q{UPDATE items t SET val = g.label FROM groups g WHERE t.grp = g.grp});
plan_shape('Insert on data', q{UPDATE items t SET val = 'a' FROM groups g WHERE t.grp = g.grp RETURNING g.label});
plan_shape('Insert on data', q{UPDATE items t SET val = 'a' FROM groups g WHERE t.grp = g.grp RETURNING *});
plan_shape('Insert on data', q{DELETE FROM items t USING groups g WHERE t.grp = g.grp RETURNING g.label});
plan_shape('Insert on data', q{WITH d AS (DELETE FROM picks WHERE id = 99 RETURNING id) UPDATE items SET val = 'a' WHERE id IN (SELECT id FROM d)});

done_testing();
