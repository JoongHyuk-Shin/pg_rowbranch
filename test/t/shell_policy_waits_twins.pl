use strict;
use warnings FATAL => 'all';
use IPC::Run;
use Time::HiRes qw(usleep);
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('policy_waits');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
my $database = 'rb_policy_waits';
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

my $table = q{CREATE TABLE %1$s (id int PRIMARY KEY, pid int, note text);
INSERT INTO %1$s SELECT k * 100 + n, 5, 'n' FROM generate_series(7, 8) k, generate_series(0, 49) n;
ALTER TABLE %1$s ENABLE ROW LEVEL SECURITY;
GRANT SELECT, INSERT, UPDATE, DELETE ON %1$s TO bob;};
my $rest = q{INSERT INTO %1$s SELECT k * 100 + n, 5, 'n' FROM generate_series(7, 8) k, generate_series(0, 49) n;
ALTER TABLE %1$s ENABLE ROW LEVEL SECURITY;
GRANT SELECT, INSERT, UPDATE, DELETE ON %1$s TO bob;};
my @setup = ('SET client_min_messages = warning;', 'CREATE EXTENSION pg_rowbranch; CREATE ROLE bob; GRANT CREATE ON SCHEMA public TO bob;',
	'CREATE TABLE grants (pid int); INSERT INTO grants VALUES (5), (7); GRANT SELECT ON grants TO bob;',
	'CREATE TABLE grants_b (id int PRIMARY KEY, pid int); INSERT INTO grants_b VALUES (5, 5), (7, 7); GRANT SELECT ON grants_b TO bob;',
	q{SELECT rowbranch.enable('grants_b');});
push @setup, sprintf($table, $_) for qw(shop twin shop_q twin_q shop_e twin_e);
for my $t (qw(shop_g twin_g))
{
	push @setup, "CREATE TABLE $t (id int PRIMARY KEY, pid int, note text, twice int GENERATED ALWAYS AS (pid * 2) VIRTUAL);", sprintf($rest, $t),
	  "CREATE POLICY ${t}_p ON $t USING (twice < 40) WITH CHECK (pid < 10);";
}
for my $t (qw(shop_h twin_h))
{
	push @setup, "CREATE TABLE $t (id int PRIMARY KEY, pid int, note text, secret int DEFAULT 5);", sprintf($rest, $t),
	  "CREATE POLICY ${t}_p ON $t USING (secret < 20) WITH CHECK (pid < 10);";
}
push @setup, q{CREATE POLICY shop_p ON shop USING (pid < 20) WITH CHECK (pid < 10);
CREATE POLICY twin_p ON twin USING (pid < 20) WITH CHECK (pid < 10);
CREATE POLICY shop_q_p ON shop_q USING (EXISTS (SELECT 1 FROM grants g WHERE g.pid = shop_q.pid)) WITH CHECK (pid < 10);
CREATE POLICY twin_q_p ON twin_q USING (EXISTS (SELECT 1 FROM grants g WHERE g.pid = twin_q.pid)) WITH CHECK (pid < 10);
CREATE POLICY shop_e_p ON shop_e USING (pid IN (SELECT pid FROM grants_b)) WITH CHECK (pid < 10);
CREATE POLICY twin_e_p ON twin_e USING (pid IN (SELECT pid FROM grants_b)) WITH CHECK (pid < 10);
SELECT rowbranch.enable(t) FROM unnest(ARRAY['shop', 'shop_q', 'shop_e', 'shop_g', 'shop_h']::regclass[]) t;
REVOKE SELECT, UPDATE ON shop_h, twin_h FROM bob;
GRANT SELECT (id, pid, note), UPDATE (pid, note) ON shop_h, twin_h TO bob;
SELECT rowbranch.create_branch('f');
SET ROLE bob;
CREATE VIEW shop_v WITH (security_barrier) AS SELECT id, pid, note FROM shop WHERE note IS NOT NULL;
CREATE VIEW twin_v WITH (security_barrier) AS SELECT id, pid, note FROM twin WHERE note IS NOT NULL;
RESET ROLE;};
$node->safe_psql($database, join("\n", @setup));
$node->safe_psql($database, qq{SET rowbranch.branch = 'f'; INSERT INTO $_ SELECT 900 + n, 5, 'n' FROM generate_series(0, 49) n;}) for qw(shop shop_q shop_e shop_g shop_h);
$node->safe_psql($database, "INSERT INTO $_ SELECT 900 + n, 5, 'n' FROM generate_series(0, 49) n;") for qw(twin twin_q twin_e twin_g twin_h);

sub race
{
	my ($branch, $first, $second, $read, $name) = @_;
	my $holder = $node->background_psql($database, on_error_stop => 0);
	$holder->query_safe('SET client_min_messages = warning');
	$holder->query_safe("SET rowbranch.branch = '$branch'");
	$holder->query_safe('BEGIN');
	$holder->query($first);
	my $out = '';
	my $run = IPC::Run::start(psql_command($name, '-v', 'VERBOSITY=sqlstate', '-c', "SET rowbranch.branch = '$branch'", '-c', 'SET ROLE bob', '-c', $second),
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

my $races = 0;

sub compare
{
	my ($label, $table, $plain, $branch, $key, $first, $second, $read) = @_;
	my $k1000 = $key + 1000;
	my @texts = map { s/\{k\}/$key/gr =~ s/\{k1000\}/$k1000/gr } ($first, $second, $read);
	my ($plain_first, $plain_second, $plain_read) = map { s/\{t\}/$plain/gr } @texts;
	my ($first_e, $second_e, $read_e) = map { s/\{t\}/$table/gr } @texts;
	$races++;
	my $plain_report = race('main', $plain_first, $plain_second, $plain_read, "p$races");
	my $enabled_report = race($branch, $first_e, $second_e, $read_e, "e$races");
	is($enabled_report, $plain_report =~ /could not connect|FATAL|^psql:/m ? "the plain table's run failed: $plain_report" : $plain_report,
		"$label on $branch, key $key: $second_e");
}

my $hide = 'UPDATE {t} SET pid = 25 WHERE id = {k}';
my $keep = q{UPDATE {t} SET pid = 7, note = 'A' WHERE id = {k}};
my $gone = 'DELETE FROM {t} WHERE id = {k}';
my $read = 'SELECT id, pid, note FROM {t} WHERE id IN ({k}, {k1000}) ORDER BY id;';
my @cases = (
	[ 'delete', $hide, 'DELETE FROM {t} WHERE id = {k} RETURNING id, pid, note' ],
	[ 'update', $hide, q{UPDATE {t} SET note = 'bob' WHERE id = {k} RETURNING id, pid, note} ],
	[ 'update_checked', $hide, 'UPDATE {t} SET pid = 5 WHERE id = {k} RETURNING id, pid, note' ],
	[ 'update_kept', $keep, q{UPDATE {t} SET note = note || 'B' WHERE id = {k} RETURNING id, pid, note} ],
	[ 'update_gone', $gone, q{UPDATE {t} SET note = 'bob' WHERE id = {k} RETURNING id, pid, note} ],
	[ 'for_update', $hide, 'SELECT id, pid, note FROM {t} WHERE id = {k} FOR UPDATE' ],
	[ 'for_share', $hide, 'SELECT id, pid, note FROM {t} WHERE id = {k} FOR SHARE' ],
	[ 'for_update_kept', $keep, 'SELECT id, pid, note FROM {t} WHERE id = {k} FOR UPDATE' ],
	[ 'key_update', $hide, 'UPDATE {t} SET id = id + 1000 WHERE id = {k} RETURNING id, pid, note' ],
	[ 'key_update_kept', $keep, 'UPDATE {t} SET id = id + 1000 WHERE id = {k} RETURNING id, pid, note' ],
	[ 'update_from', $hide, q{UPDATE {t} SET note = 'bob' FROM (VALUES ({k})) v(id) WHERE {t}.id = v.id RETURNING {t}.id, {t}.pid, {t}.note} ],
	[ 'delete_using', $hide, 'DELETE FROM {t} USING (VALUES ({k})) v(id) WHERE {t}.id = v.id RETURNING {t}.id, {t}.pid' ],
	[ 'merge_update', $hide, q{MERGE INTO {t} USING (VALUES ({k})) v(id) ON {t}.id = v.id WHEN MATCHED THEN UPDATE SET note = 'bob'} ],
	[ 'merge_delete', $hide, 'MERGE INTO {t} USING (VALUES ({k})) v(id) ON {t}.id = v.id WHEN MATCHED THEN DELETE' ],
	[ 'merge_kept', $keep,
		q{MERGE INTO {t} USING (VALUES ({k})) v(id) ON {t}.id = v.id WHEN MATCHED THEN UPDATE SET note = {t}.note || 'B' RETURNING {t}.id, {t}.pid, {t}.note} ],
	[ 'upsert', $hide, q{INSERT INTO {t} VALUES ({k}, 5, 'up') ON CONFLICT (id) DO UPDATE SET note = 'bob' RETURNING id, pid, note} ],
	[ 'upsert_kept', $keep, q{INSERT INTO {t} VALUES ({k}, 5, 'up') ON CONFLICT (id) DO UPDATE SET note = {t}.note || 'B' RETURNING id, pid, note} ]);
my $hide_secret = 'UPDATE {t} SET secret = 25 WHERE id = {k}';
my @virtual_cases = (
	[ 'virtual_delete', $hide, 'DELETE FROM {t} WHERE id = {k} RETURNING id, pid, note' ],
	[ 'virtual_update', $hide, q{UPDATE {t} SET note = 'bob' WHERE id = {k} RETURNING id, pid, note} ],
	[ 'virtual_for_update', $hide, 'SELECT id, pid, note FROM {t} WHERE id = {k} FOR UPDATE' ],
	[ 'virtual_for_update_kept', $keep, 'SELECT id, pid, note FROM {t} WHERE id = {k} FOR UPDATE' ],
	[ 'virtual_merge', $hide, q{MERGE INTO {t} USING (VALUES ({k})) v(id) ON {t}.id = v.id WHEN MATCHED THEN UPDATE SET note = 'bob'} ],
	[ 'virtual_upsert', $hide, q{INSERT INTO {t} VALUES ({k}, 5, 'up') ON CONFLICT (id) DO UPDATE SET note = 'bob' RETURNING id, pid, note} ]);
my @secret_cases = (
	[ 'secret_delete', $hide_secret, 'DELETE FROM {t} WHERE id = {k} RETURNING id, pid, note' ],
	[ 'secret_update', $hide_secret, q{UPDATE {t} SET note = 'bob' WHERE id = {k} RETURNING id, pid, note} ],
	[ 'secret_merge', $hide_secret, q{MERGE INTO {t} USING (VALUES ({k})) v(id) ON {t}.id = v.id WHEN MATCHED THEN UPDATE SET note = 'bob'} ],
	[ 'secret_upsert', $hide_secret, q{INSERT INTO {t} VALUES ({k}, 5, 'up') ON CONFLICT (id) DO UPDATE SET note = 'bob' RETURNING id, pid, note} ],
	[ 'secret_for_update_kept', $keep, 'SELECT id, pid, note FROM {t} WHERE id = {k} FOR UPDATE' ]);

sub run_cases
{
	my ($table, $plain, @items) = @_;
	my $n = 0;
	for my $item (@items)
	{
		my ($label, $first, $second) = @$item;
		compare($label, $table, $plain, 'main', 700 + $n, $first, $second, $read);
		compare($label, $table, $plain, 'f', 800 + $n, $first, $second, $read);
		compare($label, $table, $plain, 'f', 900 + $n, $first, $second, $read);
		$n++;
	}
}

run_cases('shop', 'twin', @cases);
run_cases('shop_q', 'twin_q', @cases);
run_cases('shop_e', 'twin_e', @cases);
run_cases('shop_g', 'twin_g', @virtual_cases);
run_cases('shop_h', 'twin_h', @secret_cases);

done_testing();
