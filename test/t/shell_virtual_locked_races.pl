use strict;
use warnings FATAL => 'all';
use IPC::Run;
use Time::HiRes qw(usleep);
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('virtual_locked');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
my $database = 'rb_virtual_locked';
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

sub setup
{
	my ($sql) = @_;
	my $out = '';
	IPC::Run::run(psql_command('', '-v', 'ON_ERROR_STOP=1', '-c', $sql), '<', \undef, '>&', \$out) or BAIL_OUT("setup: $out");
}

sub waiting_on_lock
{
	my ($name) = @_;
	return $node->safe_psql('postgres', "SELECT count(*) FROM pg_stat_activity WHERE application_name = '$name' AND wait_event_type = 'Lock'") eq '1';
}

sub race
{
	my ($branch, $first, $second, $read, $name) = @_;
	my $holder = $node->background_psql($database, on_error_stop => 0);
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
	$holder->query_safe('COMMIT');
	$holder->quit;
	$run->finish;
	my @lines = split /\n/, $out;
	my @report = ("waited=$waited");
	for my $line (@lines)
	{
		push @report, map { s/ +/ /gr } ($line =~ /(ERROR: *[0-9A-Z]*)/g);
	}
	push @report, grep { !/ERROR/ } @lines;
	push @report, 'after:', query('-c', "SET rowbranch.branch = '$branch'", '-c', $read);
	return join("\n", @report);
}

sub same
{
	my ($label, $plain, $enabled) = @_;
	is($enabled, $plain =~ /^psql:/m ? "the plain table's run did not connect: $plain" : $plain, $label);}

my $table = q{CREATE TABLE %s (id int PRIMARY KEY, qty int, note text, twice int GENERATED ALWAYS AS (qty * 2) VIRTUAL,
  label text COLLATE "C" GENERATED ALWAYS AS (note || ':' || qty) VIRTUAL);
INSERT INTO %s SELECT k, k + 2, 'n' FROM generate_series(1, 60) k;};
my $setup = 'CREATE EXTENSION pg_rowbranch;';
$setup .= ' ' . sprintf($table, $_, $_) for ('shop', 'twin');
$setup .= " CREATE TABLE $_ (id int PRIMARY KEY, qty int, note text); INSERT INTO $_ SELECT k, k % 4, 'n' FROM generate_series(1, 60) k;" for ('shop_z', 'twin_z');
$setup .= q{ SELECT rowbranch.enable('shop'); SELECT rowbranch.enable('shop_z'); SELECT rowbranch.create_branch('f');};
setup($setup);
setup(q{SET rowbranch.branch = 'f'; UPDATE shop SET note = note WHERE id > 40;});
setup('UPDATE twin SET note = note WHERE id > 40;');
setup(q{SET rowbranch.branch = 'f'; UPDATE shop_z SET note = note WHERE id > 40; RESET rowbranch.branch;
       UPDATE twin_z SET note = note WHERE id > 40;
       ALTER TABLE shop_z ADD COLUMN per int GENERATED ALWAYS AS (100 / qty) VIRTUAL;
       ALTER TABLE twin_z ADD COLUMN per int GENERATED ALWAYS AS (100 / qty) VIRTUAL;});

my $first_template = 'UPDATE {t} SET qty = qty + 5 WHERE id = {k}';
my $after_template = 'SELECT id, qty, note, twice, label FROM {t} WHERE id = {k}';
my @races = (
	'SELECT id, qty, twice, label FROM {t} WHERE id = {k} FOR UPDATE',
	'SELECT id, twice FROM {t} WHERE twice = {old} FOR UPDATE',
	'SELECT id, twice + 1 FROM {t} WHERE id = {k} AND twice > 0 FOR SHARE',
	q{SELECT label FROM {t} WHERE label = 'n:{oldqty}' FOR NO KEY UPDATE},
	q{UPDATE {t} SET note = 'x' WHERE id = {k} AND twice = {old} RETURNING id, twice},
	'UPDATE {t} SET qty = qty + 1 WHERE id = {k} AND twice >= {old} RETURNING id, qty, twice, label',
	'DELETE FROM {t} WHERE id = {k} AND twice = {old} RETURNING id, twice',
	'DELETE FROM {t} WHERE twice = {old} RETURNING id',
	q{INSERT INTO {t} VALUES ({k}, 0, 'u') ON CONFLICT (id) DO UPDATE SET note = 'u' WHERE {t}.twice = {old} RETURNING id, twice},
	q{INSERT INTO {t} VALUES ({k}, 0, 'u') ON CONFLICT (id) DO UPDATE SET qty = {t}.qty + 1 RETURNING id, twice, label},
	q{MERGE INTO {t} USING (VALUES ({k})) v(id) ON {t}.id = v.id WHEN MATCHED AND {t}.twice = {old} THEN UPDATE SET note = 'm' RETURNING {t}.twice},
	'MERGE INTO {t} USING (VALUES ({k})) v(id) ON {t}.id = v.id WHEN MATCHED THEN UPDATE SET qty = {t}.qty + 1 RETURNING {t}.twice, {t}.label');
my @spots = ([ 'main', 0, 'a row of main' ], [ 'f', 20, 'a row f inherits' ], [ 'f', 40, 'a row f wrote before' ]);

sub filled
{
	my ($template, $k, $t) = @_;
	my ($old, $oldqty) = (2 * $k + 4, $k + 2);
	return $template =~ s/\{k\}/$k/gr =~ s/\{old\}/$old/gr =~ s/\{oldqty\}/$oldqty/gr =~ s/\{t\}/$t/gr;
}

for my $spot (@spots)
{
	my ($branch, $base, $kind) = @$spot;
	my $n = 0;
	for my $second (@races)
	{
		$n++;
		my $k = $base + $n;
		my $plain = race('main', filled($first_template, $k, 'twin'), filled($second, $k, 'twin'), filled($after_template, $k, 'twin'), "p$k");
		my $enabled = race($branch, filled($first_template, $k, 'shop'), filled($second, $k, 'shop'), filled($after_template, $k, 'shop'), "e$k");
		same("$kind, after a wait for `" . filled($first_template, $k, 'shop') . "` on $branch: " . filled($second, $k, 'shop'), $plain, $enabled);
	}
}

my $unread_after = 'SELECT id, qty, note FROM {t} WHERE id = {k}';
my @unread_races = (
	[ 4, 'SELECT id FROM {t} WHERE id = {k} FOR UPDATE', 'SELECT id, qty, note FROM {t} WHERE id = {k} FOR UPDATE' ],
	[ 5, 'UPDATE {t} SET qty = 0 WHERE id = {k}', 'SELECT id, qty FROM {t} WHERE id = {k} FOR UPDATE' ],
	[ 6, 'UPDATE {t} SET qty = 0 WHERE id = {k}', 'SELECT id FROM {t} WHERE id = {k} AND (qty = 0 OR per > 0) FOR UPDATE' ],
	[ 7, 'UPDATE {t} SET qty = 0 WHERE id = {k}', 'SELECT id, per FROM {t} WHERE id = {k} FOR UPDATE' ]);

for my $spot (@spots)
{
	my ($branch, $base, $kind) = @$spot;
	for my $race (@unread_races)
	{
		my ($offset, $first, $second) = @$race;
		my $k = $base + $offset;
		my $plain = race('main', filled($first, $k, 'twin_z'), filled($second, $k, 'twin_z'), filled($unread_after, $k, 'twin_z'), "pz$k");
		my $enabled = race($branch, filled($first, $k, 'shop_z'), filled($second, $k, 'shop_z'), filled($unread_after, $k, 'shop_z'), "ez$k");
		same("$kind of a table whose virtual column fails where qty = 0, after a wait for `" . filled($first, $k, 'shop_z') . "` on $branch: " . filled($second, $k, 'shop_z'), $plain, $enabled);
	}
}

done_testing();
