use strict;
use warnings FATAL => 'all';
use IPC::Run;
use Time::HiRes qw(usleep);
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('enabled_child_waits');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
my $database = 'rb_enabled_child_waits';
$node->safe_psql('postgres', "CREATE DATABASE $database");

sub psql_command
{
	my (@args) = @_;
	return [ $node->installed_command('psql'), '-X', '-q', '-At', '-d', $node->connstr($database), @args ];
}

sub query
{
	my (@args) = @_;
	my $out = '';
	IPC::Run::run(psql_command(@args), '<', \undef, '>&', \$out);
	$out =~ s/\n+\z//;
	return $out;
}

sub waiting_on_lock
{
	return $node->safe_psql('postgres', "SELECT count(*) > 0 FROM pg_stat_activity WHERE datname = '$database' AND wait_event_type = 'Lock'") eq 't';
}

sub check
{
	my ($name, $actual, $expected) = @_;
	ok($expected ne '' && $expected !~ /rror/, "$name: the plain answer is not an error");
	is($actual, $expected, $name);
}

my %actions = (na => '', r => ' ON DELETE RESTRICT ON UPDATE RESTRICT', c => ' ON DELETE CASCADE ON UPDATE CASCADE', n => ' ON DELETE SET NULL ON UPDATE SET NULL');
my @kinds = qw(na r c n);
my @setup = ('CREATE EXTENSION pg_rowbranch;');
for my $kind (@kinds)
{
	for my $table ("s_$kind", "p_$kind")
	{
		push @setup, "CREATE TABLE $table (id int PRIMARY KEY, qty int, note text);", "INSERT INTO $table SELECT k, 5, 'n' FROM generate_series(1, 100) k;",
		  "CREATE TABLE ${table}_kids (id int PRIMARY KEY, pid int REFERENCES $table$actions{$kind});",
		  "INSERT INTO ${table}_kids SELECT k, k FROM generate_series(1, 100) k;";
	}
	push @setup, "SELECT rowbranch.enable('s_$kind');", "SELECT rowbranch.enable('s_${kind}_kids');";
}
push @setup, q{SELECT rowbranch.create_branch('f');};
for my $kind (@kinds)
{
	push @setup, q{SET rowbranch.branch = 'f';}, "UPDATE s_$kind SET qty = qty WHERE id BETWEEN 41 AND 80;",
	  "UPDATE s_${kind}_kids SET pid = pid WHERE id BETWEEN 61 AND 80;", "DELETE FROM s_${kind}_kids WHERE id BETWEEN 86 AND 89;",
	  'RESET rowbranch.branch;', "DELETE FROM s_${kind}_kids WHERE id BETWEEN 81 AND 84;";
}
$node->safe_psql($database, join("\n", @setup));
check('the s_ tables and their kids are enabled, the p_ twins stay plain',
	query('-c', 'SELECT string_agg(e.user_rel::regclass::text, \',\' ORDER BY e.user_rel::regclass::text) FROM rowbranch.enabled e'),
	's_c,s_c_kids,s_n,s_n_kids,s_na,s_na_kids,s_r,s_r_kids');

sub race
{
	my ($first_branch, $branch, $table, $level, $ending, $first, $second) = @_;
	s/\{t\}/$table/g for ($first, $second);
	my $holder = $node->background_psql($database, on_error_stop => 0);
	$holder->query_safe('SET client_min_messages = warning');
	$holder->query_safe("SET rowbranch.branch = '$first_branch'");
	$holder->query_safe('BEGIN');
	$holder->query($first);
	my $returned = '';
	my $run = IPC::Run::start(
		psql_command('-v', 'VERBOSITY=sqlstate', '-c', "SET rowbranch.branch = '$branch'", '-c', "BEGIN ISOLATION LEVEL $level", '-c', $second, '-c', 'COMMIT'),
		'<', \undef, '>&', \$returned);
	my $deadline = time + $PostgreSQL::Test::Utils::timeout_default;
	while ($run->pumpable && !waiting_on_lock() && time < $deadline)
	{
		$run->pump_nb;
		usleep(20_000);
	}
	my $waited = $run->pumpable;
	$holder->query_safe($ending);
	$holder->quit;
	$run->finish;
	my @codes = $returned =~ /ERROR: *([0-9A-Z]{5})/g;
	my $answer = ($waited ? 'waited ' : 'at once ') . (@codes ? $codes[-1] : 'ok');
	$answer .= ' returned ' . join(',', grep { !/^(COMMIT|ROLLBACK|)$/ } split /\n/, $returned) unless @codes;
	return $answer;
}

sub rows
{
	my ($branch, $table, $k) = @_;
	return join(' ', split /\n/, query('-c', "SET rowbranch.branch = '$branch'",
			'-c', "SELECT coalesce(string_agg(id::text, ',' ORDER BY id), '-') FROM $table WHERE id IN ($k, $k + 1000)",
			'-c', "SELECT coalesce(string_agg(id || '>' || coalesce(pid::text, 'null'), ',' ORDER BY id), '-') FROM ${table}_kids WHERE id IN ($k, $k + 500)"));
}

sub action_words { return $actions{ $_[0] } eq '' ? ' (NO ACTION)' : $actions{ $_[0] }; }

my @firsts = ('DELETE FROM {t}_kids WHERE id = {k}', 'DELETE FROM {t}_kids WHERE id = {k}', 'UPDATE {t}_kids SET pid = pid + 1 WHERE id = {k}',
	'UPDATE {t}_kids SET id = id + 500 WHERE id = {k}');
my @seconds = ('DELETE FROM {t} WHERE id = {k} RETURNING id', 'UPDATE {t} SET id = id + 1000 WHERE id = {k} RETURNING id',
	'DELETE FROM {t} WHERE id = {k} RETURNING id', 'DELETE FROM {t} WHERE id = {k} RETURNING id');
my @row_groups = ([ 'main', 0, 'a row of main' ], [ 'f', 20, 'a row f reads from main' ], [ 'f', 40, 'a row f wrote (its kid f reads from main)' ],
	[ 'f', 60, 'a row f wrote and its kid f wrote' ]);
my @endings = ('COMMIT', 'ROLLBACK');
my @levels = ('READ COMMITTED', 'REPEATABLE READ');

for my $kind (@kinds)
{
	my $pairs = $kind eq 'na' ? 4 : 2;
	my $groups = $kind eq 'na' ? 4 : 2;
	for my $g (0 .. $groups - 1)
	{
		my ($branch, $base, $what) = @{ $row_groups[$g] };
		for my $p (0 .. $pairs - 1)
		{
			for my $e (0, 1)
			{
				for my $l (0, 1)
				{
					my $k = $base + 1 + $p * 4 + $e * 2 + $l;
					my ($first, $second) = ($firsts[$p], $seconds[$p]);
					s/\{k\}/$k/g for ($first, $second);
					my ($first_s, $second_s) = ($first, $second);
					s/\{t\}/s_$kind/g for ($first_s, $second_s);
					my $name = "key s_$kind" . action_words($kind) . ", first `$first_s` then $endings[$e], second `$second_s` at $levels[$l], $what ($branch)";
					my $actual = race($branch, $branch, "s_$kind", $levels[$l], $endings[$e], $first, $second) . ' ' . rows($branch, "s_$kind", $k);
					my $expected = race('main', 'main', "p_$kind", $levels[$l], $endings[$e], $first, $second) . ' ' . rows('main', "p_$kind", $k);
					check("$name: as on plain tables", $actual, $expected);
				}
			}
		}
	}
}

my %still_referenced = (na => '23503 {k} {k}>{k}', r => '23001 {k} {k}>{k}', c => 'ok returned {k} - -', n => 'ok returned {k} - {k}>null');
for my $kind (@kinds)
{
	for my $cross ([ 'f', 'main', 81, 0 ], [ 'main', 'f', 86, 0 ], [ 'f', 'main', 91, 1 ], [ 'main', 'f', 95, 1 ])
	{
		my ($first_branch, $branch, $base, $referenced) = @$cross;
		for my $e (0, 1)
		{
			for my $l (0, 1)
			{
				my $k = $base + $e * 2 + $l;
				my $outcome = $referenced ? $still_referenced{$kind} : 'ok returned {k} - -';
				$outcome =~ s/\{k\}/$k/g;
				my $name = "key s_$kind" . action_words($kind) . ", first `DELETE FROM s_${kind}_kids WHERE id = $k` on $first_branch then $endings[$e], "
				  . "second `DELETE FROM s_$kind WHERE id = $k RETURNING id` on $branch at $levels[$l], the kid "
				  . ($referenced ? "still on $branch" : "already deleted on $branch");
				check("$name: does not wait for another branch",
					race($first_branch, $branch, "s_$kind", $levels[$l], $endings[$e], "DELETE FROM {t}_kids WHERE id = $k", "DELETE FROM {t} WHERE id = $k RETURNING id")
					  . ' ' . rows($branch, "s_$kind", $k),
					"at once $outcome");
			}
		}
	}
}

for my $kind (@kinds)
{
	for my $branch ('main', 'f')
	{
		check("no row of s_${kind}_kids is left without its row on $branch",
			query('-c', "SET rowbranch.branch = '$branch'",
				'-c', "SELECT count(*) FROM s_${kind}_kids k WHERE k.pid IS NOT NULL AND NOT EXISTS (SELECT 1 FROM s_$kind s WHERE s.id = k.pid)"),
			'0');
	}
}

done_testing();
