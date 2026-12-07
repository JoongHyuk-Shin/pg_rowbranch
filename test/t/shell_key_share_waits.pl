use strict;
use warnings FATAL => 'all';
use IPC::Run;
use Time::HiRes qw(usleep);
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('key_share_waits');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
my $database = 'rb_key_share_waits';
$node->safe_psql('postgres', "CREATE DATABASE $database");

sub psql_command
{
	my (@args) = @_;
	return [ $node->installed_command('psql'), '-X', '-q', '-At', '-F', ' ', '-v', 'VERBOSITY=sqlstate', '-d', $node->connstr($database), @args ];
}

sub query
{
	my (@args) = @_;
	my $out = '';
	IPC::Run::run(psql_command(@args), '<', \undef, '>&', \$out);
	$out =~ s/\n+\z//;
	return $out;
}

sub on
{
	my ($branch, @statements) = @_;
	return query('-c', "SET rowbranch.branch = '$branch'", map { ('-c', $_) } @statements);
}

sub waiting_on_lock
{
	return $node->safe_psql('postgres', "SELECT count(*) > 0 FROM pg_stat_activity WHERE datname = '$database' AND wait_event_type = 'Lock'") eq 't';
}

sub holding
{
	my ($branch, $statement) = @_;
	my $holder = $node->background_psql($database, on_error_stop => 0);
	$holder->query_safe('SET client_min_messages = warning');
	$holder->query_safe("SET rowbranch.branch = '$branch'");
	$holder->query_safe('BEGIN');
	$holder->query($statement);
	return { session => $holder, open => 1 };
}

sub beside
{
	my ($holder, $branch, @statements) = @_;
	my $out = '';
	my $run = IPC::Run::start(psql_command('-c', "SET rowbranch.branch = '$branch'", map { ('-c', $_) } @statements), '<', \undef, '>&', \$out);
	my $deadline = time + $PostgreSQL::Test::Utils::timeout_default;
	while ($run->pumpable && $holder->{open} && !waiting_on_lock() && time < $deadline)
	{
		$run->pump_nb;
		usleep(20_000);
	}
	my $when = 'early';
	if ($run->pumpable && $holder->{open})
	{
		release($holder);
		$when = 'late';
	}
	elsif (!$holder->{open})
	{
		$when = 'late';
	}
	$run->finish;
	return join(' ', split /\n/, $out) . " $when";
}

sub release
{
	my ($holder) = @_;
	return unless $holder->{open};
	$holder->{session}->query_safe('COMMIT');
	$holder->{session}->quit;
	$holder->{open} = 0;
}

sub race
{
	my ($branch, $first, $second, $key, $table) = @_;
	s/\{t\}/$table/g for ($first, $second);
	my $holder = holding($branch, $first);
	my $out = beside($holder, $branch, q{SET lock_timeout = '10s'}, $second);
	release($holder);
	return "$out | " . on($branch, "SELECT id || ' ' || qty || note FROM $table WHERE id = $key");
}

sub carried
{
	my ($branch, $key, $table) = @_;
	my $keeper = holding($branch, "SELECT id FROM $table WHERE id = $key FOR KEY SHARE");
	my $middle = beside($keeper, $branch, "UPDATE $table SET qty = qty + 1 WHERE id = $key RETURNING qty");
	my $out = beside($keeper, $branch, q{SET lock_timeout = '10s'}, "DELETE FROM $table WHERE id = $key RETURNING id");
	release($keeper);
	return "$middle | $out";
}

query('-c', 'CREATE EXTENSION pg_rowbranch');
for my $table ('shop', 'twin')
{
	query('-c', "CREATE TABLE $table (id int PRIMARY KEY, qty int, note text)", '-c', "INSERT INTO $table SELECT k, 5, 'n' FROM generate_series(1, 900) k");
}
on('main', q{SELECT rowbranch.enable('shop')}, q{SELECT rowbranch.create_branch('f')});
on('f', 'UPDATE shop SET qty = qty WHERE id > 600');
is(query('-c', 'SELECT count(*) FROM rowbranch.enabled', '-c', q{SET rowbranch.branch = 'f'}, '-c', 'SELECT count(*) FROM shop WHERE id > 600'),
	"1\n300", 'shop is enabled and f has rows of its own');

my $key = 0;

sub compare
{
	my ($first, $second, $skip) = @_;
	$skip //= '';
	$key++;
	for my $group ([ 'main', 0, 'a row of main' ], [ 'f', 300, 'a row f inherits' ], [ 'f', 600, 'a row f wrote' ])
	{
		my ($branch, $base, $kind) = @$group;
		next if $kind eq $skip;
		my $k = $base + $key;
		my ($first_k, $second_k) = ($first, $second);
		s/\{k\}/$k/g for ($first_k, $second_k);
		my $expected = race('main', $first_k, $second_k, $k, 'twin');
		isnt($expected, '', "$kind: first $first_k, then $second_k: twin gave an answer");
		is(race($branch, $first_k, $second_k, $k, 'shop'), $expected, "$kind: first $first_k, then $second_k");
	}
}

my $update = 'UPDATE {t} SET qty = qty + 2 WHERE id = {k}';
for my $second ('FOR KEY SHARE', 'FOR KEY SHARE SKIP LOCKED', 'FOR KEY SHARE NOWAIT', 'FOR SHARE NOWAIT', 'FOR NO KEY UPDATE NOWAIT', 'FOR UPDATE')
{
	compare($update, "SELECT id, qty FROM {t} WHERE id = {k} $second");
}
for my $first ('DELETE FROM {t} WHERE id = {k}', 'UPDATE {t} SET id = id + 5000 WHERE id = {k}')
{
	for my $second ('FOR KEY SHARE', 'FOR KEY SHARE SKIP LOCKED', 'FOR KEY SHARE NOWAIT', 'FOR SHARE')
	{
		compare($first, "SELECT id, qty FROM {t} WHERE id = {k} $second");
	}
}
for my $first ('FOR KEY SHARE', 'FOR SHARE', 'FOR NO KEY UPDATE', 'FOR UPDATE')
{
	for my $second ('FOR KEY SHARE', 'FOR SHARE', 'FOR NO KEY UPDATE', 'FOR UPDATE')
	{
		my $skip = "$first $second" eq 'FOR SHARE FOR SHARE' ? 'a row f inherits' : '';
		compare("SELECT id FROM {t} WHERE id = {k} $first", "SELECT id, qty FROM {t} WHERE id = {k} $second NOWAIT", $skip);
	}
	for my $second ('UPDATE {t} SET qty = qty + 1 WHERE id = {k} RETURNING qty', 'DELETE FROM {t} WHERE id = {k} RETURNING id',
		'UPDATE {t} SET id = id + 5000 WHERE id = {k} RETURNING id')
	{
		compare("SELECT id FROM {t} WHERE id = {k} $first", $second);
	}
}
my $keeper = 'SELECT id FROM {t} WHERE id = {k} FOR KEY SHARE';
compare($keeper, 'WITH d AS (DELETE FROM {t} WHERE id = {k} RETURNING id) SELECT id FROM d');
compare($keeper, 'WITH d AS (UPDATE {t} SET id = id + 7000 WHERE id = {k} RETURNING id) SELECT id FROM d');
compare($keeper, 'WITH d AS (UPDATE {t} SET qty = qty + 1 WHERE id = {k} RETURNING qty) SELECT qty FROM d');
compare($keeper, 'DELETE FROM {t} WHERE id = {k} RETURNING WITH (OLD AS o) o.id');
compare($keeper, 'MERGE INTO {t} USING (SELECT {k} AS id) s ON {t}.id = s.id WHEN MATCHED THEN DELETE');
compare($keeper, 'MERGE INTO {t} USING (SELECT {k} AS id) s ON {t}.id = s.id WHEN MATCHED AND false THEN UPDATE SET qty = 0 WHEN MATCHED THEN DELETE');

for my $group ([ 'main', 290, 'a row of main' ], [ 'f', 590, 'a row f inherits' ], [ 'f', 890, 'a row f wrote' ])
{
	my ($branch, $k, $kind) = @$group;
	my $expected = carried('main', $k, 'twin');
	is(carried($branch, $k, 'shop'), $expected, "$kind: FOR KEY SHARE, another session's update commits, a third session's DELETE");
}

done_testing();
