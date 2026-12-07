use strict;
use warnings FATAL => 'all';
use IPC::Run;
use Time::HiRes qw(usleep);
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('deferrable_unique_race');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
my $database = 'rb_deferrable_race';
$node->safe_psql('postgres', "CREATE DATABASE $database");
$node->safe_psql($database, join("\n",
		'CREATE EXTENSION pg_rowbranch;',
		map({ ("CREATE TABLE $_ (id int PRIMARY KEY, pos int NOT NULL, a int, b int, who text);",
				"INSERT INTO $_ SELECT k, k, k, NULL, 'w' || k FROM generate_series(1, 8) k;") } qw(seats seats_p)),
		q{SELECT rowbranch.enable('seats');}, q{SELECT rowbranch.create_branch('f');},
		'CREATE ROLE racer;', 'GRANT SELECT, INSERT ON seats, seats_p TO racer;',
		map({ ("ALTER TABLE $_ ADD CONSTRAINT ${_}_pos_key UNIQUE (pos) DEFERRABLE INITIALLY DEFERRED;",
				"ALTER TABLE $_ ADD CONSTRAINT ${_}_ab_key UNIQUE NULLS NOT DISTINCT (a, b) DEFERRABLE;",
				"ALTER TABLE $_ ADD CONSTRAINT ${_}_who_key UNIQUE (who) DEFERRABLE;") } qw(seats seats_p))));

sub on_table
{
	my ($text, $table) = @_;
	$text =~ s/\{t\}/$table/g;
	return $text;
}

sub race
{
	my ($branch, $table, $first, $end, $second) = @_;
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
	$run->finish;
	my @codes = $out =~ /ERROR: *([0-9A-Z]{5})/g;
	return "$waited " . (@codes ? $codes[-1] : 'ok');
}

sub both
{
	my ($name, $branch, $expected, $read, @race) = @_;
	for my $table ('seats_p', 'seats')
	{
		next if $table eq 'seats_p' && $branch ne 'main';
		my $got = race($branch, $table, @race);
		$got .= ' ' . $node->safe_psql($database, "SET rowbranch.branch = '$branch';\n" . on_table($read, $table));
		is($got, $expected, "$name ($table on $branch)");
	}
}

both('NULLS NOT DISTINCT: a second (70, NULL) waits for the first and fails', 'main', 'waited 23505 1',
	'SELECT count(*) FROM {t} WHERE a = 70 AND b IS NULL', 'INSERT INTO {t} VALUES (20, 20, 70, NULL)', 'COMMIT', 'INSERT INTO {t} VALUES (21, 21, 70, NULL)');
both('NULLS NOT DISTINCT: a second (70, NULL) waits for the first and fails', 'f', 'waited 23505 1',
	'SELECT count(*) FROM {t} WHERE a = 70 AND b IS NULL', 'INSERT INTO {t} VALUES (20, 20, 70, NULL)', 'COMMIT', 'INSERT INTO {t} VALUES (21, 21, 70, NULL)');
both('a second (90, NULL) waits and goes through when the first rolls back', 'main', 'waited ok 23',
	q{SELECT string_agg(id::text, ',') FROM {t} WHERE a = 90}, 'INSERT INTO {t} VALUES (22, 22, 90, NULL)', 'ROLLBACK', 'INSERT INTO {t} VALUES (23, 23, 90, NULL)');
both('REPEATABLE READ: a second pos waits for the first and fails at COMMIT', 'main', 'waited 23505 24',
	q{SELECT string_agg(id::text, ',') FROM {t} WHERE pos = 2400}, 'INSERT INTO {t} VALUES (24, 2400, 24, 24)', 'COMMIT',
	'BEGIN ISOLATION LEVEL REPEATABLE READ; INSERT INTO {t} VALUES (25, 2400, 25, 25); COMMIT');
both('REPEATABLE READ: the same on a branch', 'f', 'waited 23505 24',
	q{SELECT string_agg(id::text, ',') FROM {t} WHERE pos = 2400}, 'INSERT INTO {t} VALUES (24, 2400, 24, 24)', 'COMMIT',
	'BEGIN ISOLATION LEVEL REPEATABLE READ; INSERT INTO {t} VALUES (25, 2400, 25, 25); COMMIT');
both('a value whose row another session deletes waits and goes through when it commits', 'main', 'waited ok 26',
	q{SELECT string_agg(id::text, ',') FROM {t} WHERE who = 'w3'}, 'DELETE FROM {t} WHERE id = 3', 'COMMIT', q{INSERT INTO {t} VALUES (26, 26, 26, 26, 'w3')});
both('and fails when it rolls back', 'main', 'waited 23505 4',
	q{SELECT string_agg(id::text, ',') FROM {t} WHERE who = 'w4'}, 'DELETE FROM {t} WHERE id = 4', 'ROLLBACK', q{INSERT INTO {t} VALUES (27, 27, 27, 27, 'w4')});
both('a second session of a role that is not a superuser waits and fails', 'main', 'waited 23505 31',
	q{SELECT string_agg(id::text, ',') FROM {t} WHERE who = 'r31'}, q{INSERT INTO {t} VALUES (31, 31, 31, 31, 'r31')}, 'COMMIT',
	q{SET ROLE racer; INSERT INTO {t} VALUES (30, 30, 30, 30, 'r31')});
both('a second session whose value nobody else writes does not wait', 'f', 'at once ok 28',
	q{SELECT string_agg(id::text, ',') FROM {t} WHERE who = 'x28'}, q{INSERT INTO {t} VALUES (29, 29, 29, 29, 'x29')}, 'COMMIT',
	q{INSERT INTO {t} VALUES (28, 28, 28, 28, 'x28')});

done_testing();
