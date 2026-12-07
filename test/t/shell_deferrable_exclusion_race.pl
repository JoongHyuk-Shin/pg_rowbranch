use strict;
use warnings FATAL => 'all';
use IPC::Run;
use Time::HiRes qw(usleep);
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('deferrable_exclusion_race');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
my $database = 'rb_exclusion_race';
$node->safe_psql('postgres', "CREATE DATABASE $database");
$node->safe_psql($database, join("\n",
		'CREATE EXTENSION pg_rowbranch;',
		map({ ("CREATE TABLE $_ (id int PRIMARY KEY, r int4range, n int, CONSTRAINT ${_}_r EXCLUDE USING gist (r WITH &&) DEFERRABLE INITIALLY DEFERRED);",
				"INSERT INTO $_ SELECT k, int4range(k * 10, k * 10 + 5), k FROM generate_series(1, 8) k;") } qw(rooms rooms_p)),
		q{SELECT rowbranch.enable('rooms');}, q{SELECT rowbranch.create_branch('f');},
		'CREATE ROLE rb_racer;', 'GRANT SELECT, INSERT ON rooms, rooms_p TO rb_racer;',
		map({ "ALTER TABLE $_ ADD CONSTRAINT ${_}_n EXCLUDE (n WITH =) DEFERRABLE;" } qw(rooms rooms_p))));

sub on_table
{
	my ($text, $table) = @_;
	$text =~ s/\{t\}/$table/g;
	return $text;
}

sub race
{
	my ($branch, $table, $first, $end, $second) = @_;
	my $gate;
	if ($second =~ /pg_advisory_lock_shared/)
	{
		$gate = $node->background_psql($database);
		$gate->query_safe('SELECT pg_advisory_lock(140)');
	}
	my $holder = $node->background_psql($database, on_error_stop => 0);
	$holder->query_safe('SET client_min_messages = warning');
	$holder->query_safe("SET rowbranch.branch = '$branch'");
	$holder->query_safe('BEGIN');
	$holder->query_safe(on_table($first, $table));
	my $out = '';
	my $run = IPC::Run::start([ $node->installed_command('psql'), '-X', '-q', '-A', '-t', '-v', 'VERBOSITY=sqlstate', '-d', $node->connstr($database),
			'-c', "SET rowbranch.branch = '$branch'", '-c', on_table($second, $table) ], '<', \undef, '>&', \$out);
	my $deadline = time + $PostgreSQL::Test::Utils::timeout_default;
	while ($run->pumpable
		&& $node->safe_psql('postgres', "SELECT count(*) = 0 FROM pg_stat_activity WHERE datname = '$database' AND wait_event_type = 'Lock'") eq 't'
		&& time < $deadline)
	{
		$run->pump_nb;
		usleep(20_000);
	}
	my $waited = $run->pumpable ? 'waited' : 'at once';
	$holder->query_safe($end);
	$holder->quit;
	if ($gate)
	{
		$gate->query_safe('SELECT pg_advisory_unlock(140)');
		$gate->quit;
	}
	$run->finish;
	my @codes = $out =~ /ERROR: *([0-9A-Z]{5})/g;
	return "$waited " . (@codes ? $codes[-1] : 'ok');
}

sub both
{
	my ($name, $branch, $expected, $read, @race) = @_;
	for my $table ('rooms_p', 'rooms')
	{
		next if $table eq 'rooms_p' && $branch ne 'main';
		my $got = race($branch, $table, @race);
		$got .= ' ' . $node->safe_psql($database, "SET rowbranch.branch = '$branch';\nSELECT coalesce(string_agg(id::text, ',' ORDER BY id), '') FROM $table WHERE $read");
		is($got, $expected, "$name ($table on $branch)");
	}
}

for my $branch ('main', 'f')
{
	both('INITIALLY IMMEDIATE: a second n = 100 waits for the first and fails', $branch, 'waited 23P01 100', 'n = 100',
		'INSERT INTO {t} VALUES (100, NULL, 100)', 'COMMIT', 'INSERT INTO {t} VALUES (101, NULL, 100)');
	both('INITIALLY DEFERRED: a second overlap waits at COMMIT and fails', $branch, 'waited 23P01 110', q{r && '[1100,1110)'},
		q{INSERT INTO {t} VALUES (110, '[1100,1110)', 110)}, 'COMMIT', q{INSERT INTO {t} VALUES (111, '[1105,1106)', 111)});
	both('the overlap moved away before COMMIT does not wait', $branch, 'at once ok 120,121', q{r && '[1200,1250)'},
		q{INSERT INTO {t} VALUES (120, '[1200,1210)', 120)}, 'COMMIT',
		q{BEGIN; INSERT INTO {t} VALUES (121, '[1205,1206)', 121); UPDATE {t} SET r = '[1220,1221)' WHERE id = 121; COMMIT});
	both('a first session that rolls back lets the second through', $branch, 'waited ok 131', 'n = 130',
		'INSERT INTO {t} VALUES (130, NULL, 130)', 'ROLLBACK', 'INSERT INTO {t} VALUES (131, NULL, 130)');
	both(q{the first session's COMMIT does not wait for the second}, $branch, 'waited 23P01 140', q{r && '[1400,1410)'},
		q{INSERT INTO {t} VALUES (140, '[1400,1410)', 140)}, 'COMMIT',
		q{BEGIN; INSERT INTO {t} VALUES (141, '[1405,1406)', 141); SELECT pg_advisory_lock_shared(140); COMMIT});
	both('REPEATABLE READ: a second overlap waits at COMMIT and fails', $branch, 'waited 23P01 150', q{r && '[1500,1510)'},
		q{INSERT INTO {t} VALUES (150, '[1500,1510)', 150)}, 'COMMIT',
		q{BEGIN ISOLATION LEVEL REPEATABLE READ; INSERT INTO {t} VALUES (151, '[1505,1506)', 151); COMMIT});
	both('a second session of a role that is not a superuser waits and fails', $branch, 'waited 23P01 160', 'n = 160',
		'INSERT INTO {t} VALUES (160, NULL, 160)', 'COMMIT', 'SET ROLE rb_racer; INSERT INTO {t} VALUES (161, NULL, 160)');
	both('a second session that overlaps nothing does not wait', $branch, 'at once ok 170,171', q{r && '[1700,1750)'},
		q{INSERT INTO {t} VALUES (170, '[1700,1710)', 170)}, 'COMMIT', q{INSERT INTO {t} VALUES (171, '[1720,1721)', 171)});
}
both('a value whose row another session deletes waits and goes through when it commits', 'main', 'waited ok 180', 'n = 3',
	'DELETE FROM {t} WHERE id = 3', 'COMMIT', 'INSERT INTO {t} VALUES (180, NULL, 3)');
both('and fails when it rolls back', 'main', 'waited 23P01 4', 'n = 4', 'DELETE FROM {t} WHERE id = 4', 'ROLLBACK', 'INSERT INTO {t} VALUES (181, NULL, 4)');

done_testing();
