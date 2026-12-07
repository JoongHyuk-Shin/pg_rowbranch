use strict;
use warnings FATAL => 'all';
use IPC::Run;
use Time::HiRes qw(usleep);
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('trigger_path_waits');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
my $database = 'rb_trigger_path_waits';
$node->safe_psql('postgres', "CREATE DATABASE $database");

sub psql_command
{
	my ($name, @args) = @_;
	my $connstr = $node->connstr($database) . ($name eq '' ? '' : " application_name=$name");
	return [ $node->installed_command('psql'), '-X', '-q', '-At', '-d', $connstr, @args ];
}

sub query
{
	my (@args) = @_;
	my $out = '';
	IPC::Run::run(psql_command('', @args), '<', \undef, '>&', \$out);
	$out =~ s/\n+\z//;
	return $out;
}

sub waiting_on_lock
{
	my ($name) = @_;
	return $node->safe_psql('postgres', "SELECT count(*) FROM pg_stat_activity WHERE application_name = '$name' AND wait_event_type = 'Lock'") eq '1';
}

my $table = q{CREATE TABLE %s (id int PRIMARY KEY, qty int, note text);
INSERT INTO %s SELECT k, 5, 'n' FROM generate_series(100, 399) k;
CREATE VIEW %s_view AS SELECT id, qty, note FROM %s;};
$node->safe_psql($database,
	'SET client_min_messages = warning; CREATE EXTENSION pg_rowbranch; ' . sprintf($table, ('shop') x 4) . ' ' . sprintf($table, ('twin') x 4)
	  . q{ SELECT rowbranch.enable('shop'); SELECT rowbranch.create_branch('f');});
$node->safe_psql($database, q{SET rowbranch.branch = 'f'; UPDATE shop SET qty = qty WHERE id >= 300;});
is(query('-c', 'SELECT count(*) FROM rowbranch.enabled'), '1', 'shop is enabled before the races');

sub race
{
	my ($branch, $first, $ending, $second, $read, $name) = @_;
	my $holder = $node->background_psql($database, on_error_stop => 0);
	$holder->query_safe('SET client_min_messages = warning');
	$holder->query_safe("SET rowbranch.branch = '$branch'");
	$holder->query_safe('BEGIN');
	$holder->query($first);
	my $out = '';
	my $run = IPC::Run::start(psql_command($name, '-v', 'VERBOSITY=sqlstate', '-c', "SET rowbranch.branch = '$branch'", '-c', $second), '<', \undef, '>&', \$out);
	my $deadline = time + $PostgreSQL::Test::Utils::timeout_default;
	my $waited = 0;
	while ($run->pumpable && time < $deadline)
	{
		if (waiting_on_lock($name))
		{
			$waited = 1;
			last;
		}
		$run->pump_nb;
		usleep(20_000);
	}
	$holder->query_safe($ending);
	$holder->quit;
	$run->finish;
	my @lines = split /\n/, $out;
	my @report = ("waited=$waited");
	for my $line (@lines)
	{
		push @report, map { s/ +/ /gr } ($line =~ /(ERROR: *[0-9A-Z]*)/g);
	}
	push @report, sort grep { !/ERROR/ } @lines;
	push @report, 'after:', query('-c', "SET rowbranch.branch = '$branch'", '-c', $read);
	return join("\n", @report);
}

my $n = 0;

sub compare
{
	my ($label, $branch, $key, $first, $ending, $second, $may_refuse) = @_;
	my $read = 'SELECT id, qty, note FROM {t} WHERE id = {k}';
	my ($plain_first, $plain_second, $plain_read, $first_e, $second_e, $read_e) = map { s/\{k\}/$key/gr } ($first, $second, $read) x 2;
	s/\{t\}/twin/g for ($plain_first, $plain_second, $plain_read);
	s/\{t\}/shop/g for ($first_e, $second_e, $read_e);
	$n++;
	my $plain = race('main', $plain_first, $ending, $plain_second, $plain_read, "p$n");
	my $enabled = race($branch, $first_e, $ending, $second_e, $read_e, "e$n");
	my $refused = "waited=1\nERROR: 40001\nafter:\n$key|7|nA";
	my $expected = $plain =~ /could not connect|FATAL|^psql:/m ? "the plain table's run failed: $plain" : ($may_refuse && $enabled eq $refused) ? $refused : $plain;
	is($enabled, $expected, "$label on $branch, key $key: $second_e");
}

my $change = q{UPDATE {t} SET qty = qty + 2, note = note || 'A' WHERE id = {k}};
my $lock = 'SELECT id FROM {t} WHERE id = {k} FOR UPDATE';
my @statements = (
	[ 'with_update', q{WITH u AS (UPDATE {t} SET qty = qty * 3, note = note || 'B' WHERE id = {k} RETURNING id, qty, note) SELECT * FROM u} ],
	[ 'with_delete', 'WITH d AS (DELETE FROM {t} WHERE id = {k} AND qty = 5 RETURNING id) SELECT count(*) FROM d' ],
	[ 'merge_two',
		q{MERGE INTO {t} t USING (VALUES ({k}, 3)) v(id, m) ON t.id = v.id WHEN MATCHED THEN UPDATE SET qty = t.qty * v.m, note = t.note || 'B' WHEN NOT MATCHED THEN INSERT VALUES (v.id, v.m, 'new')} ],
	[ 'returning_old_new', q{UPDATE {t} SET qty = qty * 3, note = note || 'B' WHERE id = {k} RETURNING WITH (OLD AS o, NEW AS n) o.qty, n.qty} ],
	[ 'view_update', q{UPDATE {t}_view SET qty = qty * 3, note = note || 'B' WHERE id = {k} RETURNING id, qty} ],
	[ 'view_delete', 'DELETE FROM {t}_view WHERE id = {k} AND qty = 5 RETURNING id' ]);
my @firsts = ([ 'changed', 'COMMIT', 1, $change ], [ 'rolled_back', 'ROLLBACK', 0, $change ], [ 'locked', 'COMMIT', 0, $lock ], [ 'no_wait', 'COMMIT', 0, 'SELECT 1' ]);

my $offset = 0;
for my $first_item (@firsts)
{
	my ($kind, $ending, $may_refuse, $first) = @$first_item;
	for my $item (@statements)
	{
		my ($label, $second) = @$item;
		compare("$label after $kind", 'main', 100 + $offset, $first, $ending, $second, $may_refuse);
		compare("$label after $kind", 'f', 200 + $offset, $first, $ending, $second, $may_refuse);
		compare("$label after $kind", 'f', 300 + $offset, $first, $ending, $second, $may_refuse);
		$offset++;
	}
}

my $new_key = q{INSERT INTO {t} VALUES ({k}, 7, 'nA')};
my $insert = q{INSERT INTO {t} VALUES ({k}, 3, 'new') RETURNING id, qty, note};
compare('insert after a committed insert of the key', 'main', 1001, $new_key, 'COMMIT', $insert, 0);
compare('insert after a committed insert of the key', 'f', 1002, $new_key, 'COMMIT', $insert, 0);
compare('insert after a rolled back insert of the key', 'main', 1003, $new_key, 'ROLLBACK', $insert, 0);
compare('insert after a rolled back insert of the key', 'f', 1004, $new_key, 'ROLLBACK', $insert, 0);

done_testing();
