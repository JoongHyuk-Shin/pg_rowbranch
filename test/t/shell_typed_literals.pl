use strict;
use warnings FATAL => 'all';
use IPC::Run;
use Time::HiRes qw(usleep);
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('typed_literals');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
my $database = 'rb_typed_literals';
$node->safe_psql('postgres', "CREATE DATABASE $database");

sub psql_command
{
	my (@args) = @_;
	return [ $node->installed_command('psql'), '-X', '-q', '-A', '-t', '-d', $node->connstr($database), @args ];
}

sub sorted_out
{
	my ($out) = @_;
	$out =~ s/lit_[fm]/lit/g;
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
	for my $pair ([ 'f', 'lit_f' ], [ 'main', 'lit_m' ])
	{
		my ($branch, $twin) = @$pair;
		report("same on $branch: $sql", run_on('main', on_table($sql, $twin)), run_on($branch, on_table($sql, 'lit')));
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
	my $after = run_on($branch, "SELECT id, d, num FROM $table WHERE id IN ($k, $k + 100) ORDER BY id");
	return 'returned [' . sorted_out($out) . "] afterwards [$after]";
}

sub race
{
	my ($k, $first_shape, $second_shape) = @_;
	for my $case ([ 'f', 'lit_f', $k ], [ 'f', 'lit_f', $k + 10 ], [ 'main', 'lit_m', $k ])
	{
		my ($branch, $twin, $key) = @$case;
		my $first = keyed($first_shape, $key);
		my $second = keyed($second_shape, $key);
		report("same on $branch, key $key: $first then $second",
			raced('main', $twin, on_table($first, $twin), on_table($second, $twin), $key),
			raced($branch, 'lit', on_table($first, 'lit'), on_table($second, 'lit'), $key));
	}
}

my $setup = q{CREATE TABLE {t} (id int PRIMARY KEY, d date, r int4range, num numeric(6,2), n int, s small, v short, c char(3), p pair,
  ok boolean, t text);
INSERT INTO {t} SELECT k, DATE '2026-01-01' + k, int4range(k, k + 3), k + 0.25, k, k, 'v' || k, 'abc', ROW('p', k)::pair, true, 'row ' || k
  FROM generate_series(1, 60) k;};
$node->safe_psql($database, join("\n", 'CREATE EXTENSION pg_rowbranch;', 'CREATE TYPE pair AS (t text, n int);',
		'CREATE DOMAIN short AS varchar(5);', 'CREATE DOMAIN small AS int CHECK (VALUE < 1000);',
		on_table($setup, 'lit'), on_table($setup, 'lit_f'), on_table($setup, 'lit_m'),
		q{SELECT rowbranch.enable('lit');}, q{SELECT rowbranch.create_branch('f');}));
my $own = q{UPDATE {t} SET t = 'own ' || id WHERE id BETWEEN 11 AND 20 OR id BETWEEN 41 AND 60;};
run_on('f', on_table($own, 'lit'));
run_on('main', on_table($own, 'lit_f'));

compare(q{UPDATE {t} SET id = id + 100, d = '2027-02-03', r = '[5,12)' WHERE id IN (1, 11) RETURNING id, d, r;});
compare(q{UPDATE {t} SET id = id + 100, num = '1.005', d = d + 1 WHERE id IN (2, 12) RETURNING id, num, d;});
compare(q{UPDATE {t} SET id = 104, s = '5000' WHERE id = 4 RETURNING id, s;});
compare(q{UPDATE {t} SET id = 105, v = 'too long' WHERE id = 5 RETURNING id, v;});
compare(q{UPDATE {t} SET id = id + 100, p = ROW('a', 1) WHERE id IN (8, 18) RETURNING id, p;});
compare(q{UPDATE {t} x SET id = x.id + 100, t = x::text, ok = 'off' WHERE x.id IN (22, 13) RETURNING x.id, x.t, x.ok;});
compare(q{DO $$ DECLARE k int := 23; BEGIN UPDATE {t} SET id = k + 100, d = '2027-04-05', s = '7' WHERE id = k; END $$;
SELECT id, d, s FROM {t} WHERE id IN (23, 123);});
compare(q{SELECT to_jsonb(x) FROM {t} x ORDER BY id;});

race(31, q{UPDATE {t} SET num = num + 1000 WHERE id = {k};}, q{UPDATE {t} SET id = id + 100, d = '2027-07-08' WHERE id = {k} RETURNING id, d, num;});

my $plan = $node->safe_psql($database, q{SET rowbranch.branch = 'f';
EXPLAIN (COSTS OFF) UPDATE lit SET id = id + 100, d = '2027-02-03', r = '[5,12)' WHERE id = 30 RETURNING id;});
my ($shape) = $plan =~ /^((?:Insert on|Update on|Delete on|Merge on) [a-z_]+)/m;
$shape =~ s/_[0-9]*$// if defined $shape;
is($shape, 'Insert on lit', q{plan Insert on lit: UPDATE lit SET id = id + 100, d = '2027-02-03', r = '[5,12)' WHERE id = 30 RETURNING id;});

done_testing();
