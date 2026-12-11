use strict;
use warnings FATAL => 'all';
use IPC::Run;
use Time::HiRes qw(usleep);
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $heading = '### Two sessions';
my $pattern = qr/through a view made (?:before or )?after `enable\(\)`/;

my @probes = (
	[ 'update_through_later_view', 'main', 700, q{UPDATE {t}_v SET note = 'next' WHERE id = {k}} ],
	[ 'delete_through_later_view', 'main', 701, 'DELETE FROM {t}_v WHERE id = {k}' ],
	[ 'update_through_later_view_on_a_branch', 'f', 800, q{UPDATE {t}_v SET note = 'next' WHERE id = {k}} ],
);

my $node = PostgreSQL::Test::Cluster->new('later_view_wait_entry');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
my $database = 'rb_later_view';
$node->safe_psql('postgres', "CREATE DATABASE $database");
$node->safe_psql($database, q{SET client_min_messages = warning;
CREATE EXTENSION pg_rowbranch;
CREATE TABLE shop (id int PRIMARY KEY, pid int, note text);
CREATE TABLE twin (id int PRIMARY KEY, pid int, note text);
INSERT INTO shop SELECT k * 100 + n, 5, 'item' FROM generate_series(7, 8) k, generate_series(0, 9) n;
INSERT INTO twin SELECT k * 100 + n, 5, 'item' FROM generate_series(7, 8) k, generate_series(0, 9) n;
SELECT rowbranch.enable('shop');
CREATE VIEW shop_v AS SELECT id, pid, note FROM shop WHERE note IS NOT NULL;
CREATE VIEW twin_v AS SELECT id, pid, note FROM twin WHERE note IS NOT NULL;
SELECT rowbranch.create_branch('f');});

my @lines = readme_lines(slurp_file('README.md'));
my $races = 0;
foreach my $probe (@probes)
{
	my ($name, $branch, $key, $second) = @$probe;
	my ($plain, $enabled) = map { race($branch, $_, $key, $second) } qw(twin shop);
	note("$name: enabled [" . ($enabled =~ s/\n/; /gr) . '], plain [' . ($plain =~ s/\n/; /gr) . ']');
	like($plain, qr/^waited=1\n/, "$name: the statement on the plain table waited for the other session");
	next if $enabled eq $plain;
	my ($state) = $enabled =~ /ERROR: ([0-9A-Z]{5})/;
	if (!defined $state)
	{
		fail("$name differs from a plain table without an error: enabled [$enabled], plain [$plain]");
		next;
	}
	ok((grep { $_ =~ $pattern && index($_, '`' . lc($state) . '`') >= 0 } @lines),
		"a line under `$heading` covers $name: it matches $pattern and names `$state`");
}
pass('every probe that answers as a plain table needs no line');

$node->stop;
done_testing();

sub race
{
	my ($branch, $table, $key, $second) = @_;
	$races++;
	my $name = "race$races";
	my $statement = $second =~ s/\{t\}/$table/gr =~ s/\{k\}/$key/gr;
	my $holder = $node->background_psql($database, on_error_stop => 0);
	$holder->query_safe("SET rowbranch.branch = '$branch'");
	$holder->query_safe('BEGIN');
	$holder->query_safe("UPDATE $table SET pid = 7 WHERE id = $key");
	my $out = '';
	my $run = IPC::Run::start(psql_command($name, '-v', 'VERBOSITY=sqlstate', '-c', "SET rowbranch.branch = '$branch'", '-c', $statement),
		'<', \undef, '>&', \$out);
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
	$holder->query_safe('COMMIT');
	$holder->quit;
	$run->finish;
	my @report = ("waited=$waited");
	push @report, map { s/ +/ /gr } ($out =~ /(ERROR: *[0-9A-Z]*)/g);
	push @report, 'after:', query('-c', "SET rowbranch.branch = '$branch'", '-c', "SELECT id, pid, note FROM $table WHERE id = $key");
	return join("\n", @report);
}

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

sub readme_lines
{
	my ($readme) = @_;
	my @all = split /\n/, $readme;
	my ($start) = grep { $all[$_] eq $heading } 0 .. $#all;
	die "README.md has no line `$heading`" unless defined $start;
	my @found;
	foreach my $line (@all[ $start + 1 .. $#all ])
	{
		last if $line =~ /^#/;
		push @found, join(' ', split(' ', lc $line)) if $line =~ /^- /;
	}
	return @found;
}
