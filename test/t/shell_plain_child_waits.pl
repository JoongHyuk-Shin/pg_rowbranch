use strict;
use warnings FATAL => 'all';
use IPC::Run;
use Time::HiRes qw(usleep);
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('plain_child_waits');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
my $database = 'rb_plain_child_waits';
$node->safe_psql('postgres', "CREATE DATABASE $database");

sub psql_command
{
	my ($name, @args) = @_;
	my $connstr = $node->connstr($database) . ($name eq '' ? '' : " application_name=$name");
	return [ $node->installed_command('psql'), '-X', '-q', '-At', '-d', $connstr, @args ];
}

sub query
{
	my (@statements) = @_;
	my $out = '';
	IPC::Run::run(psql_command('', map { ('-c', $_) } @statements), '<', \undef, '>&', \$out);
	$out =~ s/\n+\z//;
	return $out;
}

sub setup { $node->safe_psql($database, join("\n", @_)); }

sub waiting_on_lock
{
	my ($name) = @_;
	return $node->safe_psql('postgres', "SELECT count(*) FROM pg_stat_activity WHERE application_name = '$name' AND wait_event_type = 'Lock'") eq '1';
}

my $races = 0;

sub race
{
	my ($branch, $table, $level, $ending, $first, $second) = @_;
	$races++;
	my $name = "second$races";
	my $holder = $node->background_psql($database, on_error_stop => 0);
	$holder->query_safe('SET client_min_messages = warning');
	$holder->query_safe("SET rowbranch.branch = '$branch'");
	$holder->query_safe('BEGIN');
	$holder->query($first =~ s/\{t\}/$table/gr);
	my $out = '';
	my $run = IPC::Run::start(psql_command($name, '-v', 'VERBOSITY=sqlstate', '-c', "SET rowbranch.branch = '$branch'", '-c', "BEGIN ISOLATION LEVEL $level",
			'-c', $second =~ s/\{t\}/$table/gr, '-c', 'COMMIT'), '<', \undef, '>&', \$out);
	my $waited = 'timed out';
	my $deadline = time + $PostgreSQL::Test::Utils::timeout_default;
	while (time < $deadline)
	{
		if (waiting_on_lock($name))
		{
			$waited = 'waited';
			last;
		}
		if (!$run->pumpable)
		{
			$waited = 'at once';
			last;
		}
		$run->pump_nb;
		usleep(20_000);
	}
	$holder->query($ending);
	$holder->quit;
	$run->finish;
	my @codes = $out =~ /ERROR: *([0-9A-Z]{5})/g;
	return "$waited $codes[-1]" if @codes;
	return "$waited ok returned " . join(',', grep { !/^(COMMIT|ROLLBACK|)$/ } split /\n/, $out);
}

sub rows
{
	my ($branch, $table, $k) = @_;
	return join(' ', split /\n/, query("SET rowbranch.branch = '$branch'",
			"SELECT coalesce(string_agg(id::text, ',' ORDER BY id), '-') FROM $table WHERE id IN ($k, $k + 1000)",
			"SELECT coalesce(string_agg(id || '>' || coalesce(pid::text, 'null'), ',' ORDER BY id), '-') FROM ${table}_kids WHERE id IN ($k, $k + 500)"));
}

my %actions = (na => '', r => ' ON DELETE RESTRICT ON UPDATE RESTRICT', c => ' ON DELETE CASCADE ON UPDATE CASCADE', n => ' ON DELETE SET NULL ON UPDATE SET NULL');
my @kinds = ('na', 'r', 'c', 'n');
my @statements = ('CREATE EXTENSION pg_rowbranch;');
for my $kind (@kinds)
{
	for my $t ("s_$kind", "p_$kind")
	{
		push @statements, "CREATE TABLE $t (id int PRIMARY KEY, qty int, note text);", "INSERT INTO $t SELECT k, 5, 'n' FROM generate_series(1, 60) k;",
			"CREATE TABLE ${t}_kids (id int PRIMARY KEY, pid int REFERENCES $t$actions{$kind});",
			"INSERT INTO ${t}_kids SELECT k, k FROM generate_series(1, 60) k;";
	}
	push @statements, "SELECT rowbranch.enable('s_$kind');";
}
setup(@statements);
setup(q{SELECT rowbranch.create_branch('f');}, q{SET rowbranch.branch = 'f';}, map { "UPDATE s_$_ SET qty = qty WHERE id > 40;" } @kinds);
is(query(q{SELECT string_agg(e.user_rel::regclass::text, ',' ORDER BY e.user_rel::regclass::text) FROM rowbranch.enabled e}), 's_c,s_n,s_na,s_r',
	's_na, s_r, s_c and s_n are enabled, their kids and the p_ twins stay plain');

my @firsts = ('DELETE FROM {t}_kids WHERE id = {k}', 'DELETE FROM {t}_kids WHERE id = {k}', 'UPDATE {t}_kids SET pid = pid + 1 WHERE id = {k}',
	'UPDATE {t}_kids SET id = id + 500 WHERE id = {k}');
my @seconds = ('DELETE FROM {t} WHERE id = {k} RETURNING id', 'UPDATE {t} SET id = id + 1000 WHERE id = {k} RETURNING id',
	'DELETE FROM {t} WHERE id = {k} RETURNING id', 'DELETE FROM {t} WHERE id = {k} RETURNING id');
my @row_groups = ([ 'main', 0, 'a row of main' ], [ 'f', 20, 'a row f reads from main' ], [ 'f', 40, 'a row f wrote' ]);

for my $kind (@kinds)
{
	my ($pairs, $groups) = $kind eq 'na' ? (4, 3) : (2, 2);
	for my $g (0 .. $groups - 1)
	{
		my ($branch, $base, $what) = @{ $row_groups[$g] };
		for my $p (0 .. $pairs - 1)
		{
			for my $e (0, 1)
			{
				my $ending = $e == 0 ? 'COMMIT' : 'ROLLBACK';
				for my $l (0, 1)
				{
					my $level = $l == 0 ? 'READ COMMITTED' : 'REPEATABLE READ';
					my $k = $base + 1 + $p * 4 + $e * 2 + $l;
					my $first = $firsts[$p] =~ s/\{k\}/$k/gr;
					my $second = $seconds[$p] =~ s/\{k\}/$k/gr;
					my $name = "key s_$kind" . ($actions{$kind} || ' (NO ACTION)') . ', first `' . ($first =~ s/\{t\}/s_$kind/gr) . "` then $ending, second `"
					  . ($second =~ s/\{t\}/s_$kind/gr) . "` at $level, $what ($branch)";
					my $actual = race($branch, "s_$kind", $level, $ending, $first, $second) . ' ' . rows($branch, "s_$kind", $k);
					my $expected = race('main', "p_$kind", $level, $ending, $first, $second) . ' ' . rows('main', "p_$kind", $k);
					if ($e == 1 && ($kind eq 'c' || $kind eq 'n'))
					{
						is($actual, "waited 23503 $k $k>$k",
							"$name: waits, then 23503 (a plain table acts on its row, which a key from a plain table to an enabled table does not do; the plain twin gives [$expected])");
					}
					elsif ($p == 3 && $e == 0 && $l == 1)
					{
						is($actual, "waited 23503 $k " . ($k + 500) . ">$k",
							"$name: waits, then 23503 (a known difference: the plain table's update trigger holds the value of every row it updates, so the check runs after the first commits and finds the moved row; the plain twin gives [$expected])");
					}
					else
					{
						is($actual, $expected =~ /rror/ ? "the plain twin gave an error text: $expected" : $expected, "$name: as on plain tables");
					}
				}
			}
		}
	}
}

for my $kind (@kinds)
{
	for my $branch ('main', 'f')
	{
		is(query("SET rowbranch.branch = '$branch'",
				"SELECT count(*) FROM s_${kind}_kids k WHERE k.pid IS NOT NULL AND NOT EXISTS (SELECT 1 FROM s_$kind s WHERE s.id = k.pid)"),
			'0', "no row of s_${kind}_kids is left without its row on $branch");
	}
}

done_testing();
