use strict;
use warnings FATAL => 'all';
use IPC::Run;
use Time::HiRes qw(usleep);
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('deferred_child_waits');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
my $database = 'rb_deferred_child_waits';
$node->safe_psql('postgres', "CREATE DATABASE $database");

sub psql_command
{
	my (@args) = @_;
	return [ $node->installed_command('psql'), '-X', '-q', '-At', '-d', $node->connstr($database), @args ];
}

sub query
{
	my (@statements) = @_;
	my $out = '';
	IPC::Run::run(psql_command('-v', 'VERBOSITY=sqlstate', map { ('-c', $_) } @statements), '<', \undef, '>&', \$out);
	$out =~ s/\n+\z//;
	return $out;
}

sub on_table
{
	my ($text, $table) = @_;
	$text =~ s/\{t\}/$table/g;
	return $text;
}

sub against_plain
{
	my ($label, $enabled, $plain) = @_;
	die "the plain twin gave no usable answer for: $label" if $plain eq '' || $plain =~ /rror/;
	is($enabled, $plain, $label);
}

sub lock_waiter
{
	return $node->safe_psql('postgres',
		"SELECT count(*) FROM pg_stat_activity WHERE datname = '$database' AND application_name = 'second' AND wait_event_type = 'Lock'");
}

my %forms = (
	alone => sub { my ($level, $second) = @_; return ("SET default_transaction_isolation = '$level'", $second); },
	block => sub { my ($level, $second) = @_; return ("BEGIN ISOLATION LEVEL $level", $second, 'COMMIT'); },
	immediate => sub { my ($level, $second) = @_; return ("BEGIN ISOLATION LEVEL $level", $second, 'SET CONSTRAINTS ALL IMMEDIATE', 'COMMIT'); });
my %form_names = (alone => 'as a statement of its own', block => 'inside BEGIN ... COMMIT',
	immediate => 'inside BEGIN, then SET CONSTRAINTS ALL IMMEDIATE, then COMMIT');

sub race
{
	my ($first_branch, $branch, $table, $level, $ending, $form, $first, $second) = @_;
	my $holder = $node->background_psql($database, on_error_stop => 0);
	$holder->query_safe('SET client_min_messages = warning');
	$holder->query_safe("SET rowbranch.branch = '$first_branch'");
	$holder->query_safe('BEGIN');
	$holder->query(on_table($first, $table));
	my $out = '';
	my $run;
	{
		local $ENV{PGAPPNAME} = 'second';
		$run = IPC::Run::start(psql_command('-v', 'VERBOSITY=sqlstate', map { ('-c', $_) } "SET rowbranch.branch = '$branch'",
				$forms{$form}->($level, on_table($second, $table))), '<', \undef, '>&', \$out);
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
	$holder->query($ending);
	$holder->quit;
	$run->finish;
	my ($code) = $out =~ /ERROR: *([0-9A-Z]{5})/;
	return "$waited $code" if defined $code;
	return "$waited ok returned " . join(',', grep { !/^(COMMIT|ROLLBACK|SET CONSTRAINTS|)$/ } split /\n/, $out);
}

sub rows
{
	my ($branch, $table, $k) = @_;
	return join(' ', split /\n/, query("SET rowbranch.branch = '$branch'",
			"SELECT coalesce(string_agg(id::text, ',' ORDER BY id), '-') FROM $table WHERE id IN ($k, $k + 1000)",
			"SELECT coalesce(string_agg(id || '>' || coalesce(pid::text, 'null'), ',' ORDER BY id), '-') FROM ${table}_kids WHERE id IN ($k, $k + 500)"));
}

my @firsts = ('DELETE FROM {t}_kids WHERE id = {k}', 'DELETE FROM {t}_kids WHERE id = {k}', 'UPDATE {t}_kids SET pid = pid + 1 WHERE id = {k}',
	'UPDATE {t}_kids SET id = id + 500 WHERE id = {k}');
my @seconds = ('DELETE FROM {t} WHERE id = {k} RETURNING id', 'UPDATE {t} SET id = id + 1000 WHERE id = {k} RETURNING id',
	'DELETE FROM {t} WHERE id = {k} RETURNING id', 'DELETE FROM {t} WHERE id = {k} RETURNING id');

sub pairs
{
	my ($form, $npairs, $offset, @groups) = @_;
	for my $group (@groups)
	{
		my ($branch, $base, $where) = @$group;
		for my $p (0 .. $npairs - 1)
		{
			for my $e (0, 1)
			{
				my $ending = $e == 0 ? 'COMMIT' : 'ROLLBACK';
				for my $l (0, 1)
				{
					my $level = $l == 0 ? 'READ COMMITTED' : 'REPEATABLE READ';
					my $k = $base + $offset + 1 + $p * 4 + $e * 2 + $l;
					(my $first = $firsts[$p]) =~ s/\{k\}/$k/g;
					(my $second = $seconds[$p]) =~ s/\{k\}/$k/g;
					my $enabled = race($branch, $branch, 's', $level, $ending, $form, $first, $second) . ' ' . rows($branch, 's', $k);
					my $plain = race('main', 'main', 'p', $level, $ending, $form, $first, $second) . ' ' . rows('main', 'p', $k);
					against_plain('enabled s_kids to enabled s, first `' . on_table($first, 's') . "` then $ending, second `" . on_table($second, 's')
						  . "` $form_names{$form} at $level, $where ($branch): as on plain tables", $enabled, $plain);
				}
			}
		}
	}
}

$node->safe_psql($database, join("\n", 'CREATE EXTENSION pg_rowbranch;',
		map({ ("CREATE TABLE $_ (id int PRIMARY KEY, qty int, note text);", "INSERT INTO $_ SELECT k, 5, 'n' FROM generate_series(1, 200) k;",
				"CREATE TABLE ${_}_kids (id int PRIMARY KEY, pid int REFERENCES $_ DEFERRABLE INITIALLY DEFERRED);",
				"INSERT INTO ${_}_kids SELECT k, k FROM generate_series(1, 200) k;") } qw(s p))));
$node->safe_psql($database, q{SELECT rowbranch.enable('s'); SELECT rowbranch.enable('s_kids');});
$node->safe_psql($database, q{SELECT rowbranch.create_branch('f');});
$node->safe_psql($database, q{SET rowbranch.branch = 'f'; UPDATE s SET qty = qty WHERE id BETWEEN 41 AND 80; UPDATE s_kids SET pid = pid WHERE id BETWEEN 61 AND 80;});
is(query(q{SELECT string_agg(e.user_rel::regclass::text, ',' ORDER BY e.user_rel::regclass::text) FROM rowbranch.enabled e}), 's,s_kids',
	's and s_kids are enabled, the twins p and p_kids stay plain');
is(query(q{SELECT string_agg(r || ':' || d, ',' ORDER BY r) FROM (SELECT rowbranch.user_name(k.child), k.deferral::text FROM rowbranch.foreign_keys k
	UNION ALL SELECT c.conrelid::regclass::text, CASE WHEN c.condeferred THEN 'd' END FROM pg_constraint c WHERE c.contype = 'f' AND c.connamespace = 'public'::regnamespace) x(r, d)}),
	'p_kids:d,s_kids:d', 'every key is DEFERRABLE INITIALLY DEFERRED');

pairs('alone', 4, 0, [ 'main', 0, 'a row of main' ], [ 'f', 20, 'a row f reads from main' ], [ 'f', 40, 'a row f wrote (its kid f reads from main)' ],
	[ 'f', 60, 'a row f wrote and its kid f wrote' ]);
pairs('block', 1, 100, [ 'main', 0, 'a row of main' ], [ 'f', 20, 'a row f reads from main' ]);
pairs('immediate', 1, 104, [ 'main', 0, 'a row of main' ], [ 'f', 20, 'a row f reads from main' ]);

for my $cross ([ 'f', 'main', 181 ], [ 'main', 'f', 186 ])
{
	my ($first_branch, $branch, $base) = @$cross;
	for my $e (0, 1)
	{
		my $ending = $e == 0 ? 'COMMIT' : 'ROLLBACK';
		for my $l (0, 1)
		{
			my $level = $l == 0 ? 'READ COMMITTED' : 'REPEATABLE READ';
			my $k = $base + $e * 2 + $l;
			is(race($first_branch, $branch, 's', $level, $ending, 'alone', "DELETE FROM {t}_kids WHERE id = $k", "DELETE FROM {t} WHERE id = $k RETURNING id")
				  . ' ' . rows($branch, 's', $k),
				"at once 23503 $k $k>$k",
				"first `DELETE FROM s_kids WHERE id = $k` on $first_branch then $ending, second `DELETE FROM s WHERE id = $k RETURNING id` as a statement of its own on $branch at $level, whose rows still have the kid: does not wait for another branch");
		}
	}
}

for my $branch ('main', 'f')
{
	is(query("SET rowbranch.branch = '$branch'", 'SELECT count(*) FROM s_kids k WHERE k.pid IS NOT NULL AND NOT EXISTS (SELECT 1 FROM s WHERE s.id = k.pid)'), '0',
		"no row of s_kids is left without its row on $branch");
}
unlike(slurp_file($node->logfile), qr/terminated by signal|PANIC/, 'the server log has no crash line');

done_testing();
