use strict;
use warnings FATAL => 'all';
use IPC::Run;
use Time::HiRes qw(usleep);
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('plain_key_races');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
my $database = 'rb_plain_key_races';
$node->safe_psql('postgres', "CREATE DATABASE $database");

sub psql_command
{
	my (@args) = @_;
	return [ $node->installed_command('psql'), '-X', '-q', '-At', '-d', $node->connstr($database), @args ];
}

sub query
{
	my $out = '';
	IPC::Run::run(psql_command(map { ('-c', $_) } @_), '<', \undef, '>&', \$out);
	$out =~ s/\n+\z//;
	return $out;
}

sub on_table
{
	my ($text, $table) = @_;
	$text =~ s/\{t\}/$table/g;
	return $text;
}

sub no_lock_waiter
{
	return $node->safe_psql('postgres', "SELECT count(*) = 0 FROM pg_stat_activity WHERE datname = '$database' AND wait_event_type = 'Lock'") eq 't';
}

sub hold_and_run
{
	my ($branch, $first, $end, @second) = @_;
	my $holder = $node->background_psql($database, on_error_stop => 0);
	$holder->query_safe('SET client_min_messages = warning');
	$holder->query_safe("SET rowbranch.branch = '$branch'");
	$holder->query_safe('BEGIN');
	$holder->query($first);
	my $out = '';
	my $run = IPC::Run::start(psql_command(@second), '<', \undef, '>&', \$out);
	my $deadline = time + $PostgreSQL::Test::Utils::timeout_default;
	while ($run->pumpable && no_lock_waiter() && time < $deadline)
	{
		$run->pump_nb;
		usleep(20_000);
	}
	my $waited = $run->pumpable ? 'waited' : 'at once';
	$holder->query($end);
	$holder->quit;
	$run->finish;
	return ($waited, $out);
}

sub race
{
	my ($branch, $table, $first, $end, $second) = @_;
	my ($waited, $out) = hold_and_run($branch, on_table($first, $table), on_table($end, $table),
		'-v', 'VERBOSITY=sqlstate', '-c', "SET rowbranch.branch = '$branch'", '-c', on_table($second, $table));
	my @codes = $out =~ /ERROR: *([0-9A-Z]{5})/g;
	return "$waited " . (@codes ? $codes[-1] : 'ok');
}

sub rows
{
	my ($branch, $table, $block) = @_;
	my $last = $block + 9;
	return join(' ', split /\n/, query("SET rowbranch.branch = '$branch'",
			"SELECT coalesce(string_agg(id::text, ',' ORDER BY id), '') FROM $table WHERE id BETWEEN $block AND $last",
			"SELECT coalesce(string_agg(id || '>' || pid, ',' ORDER BY id), '') FROM ${table}_kids WHERE id BETWEEN $block AND $last"), -1);
}

my $suffix = '';

sub both
{
	my ($name, $branch, $expected, $block, @race) = @_;
	for my $table ('shop_p', 'shop')
	{
		next if $table eq 'shop_p' && $branch ne 'main';
		is(race($branch, $table, @race) . ' ' . rows($branch, "$table$suffix", $block), $expected, "$name ($table on $branch)");
	}
}

my @tables;
for my $t ('shop', 'shop_p')
{
	push @tables, "CREATE TABLE $t (id int PRIMARY KEY, note text);",
		"INSERT INTO $t SELECT b * 1000 + n * 10 + d, 'p' FROM generate_series(1, 2) b, generate_series(0, 15) n, (VALUES (0), (5)) v(d);",
		"CREATE TABLE ${t}_kids (id int PRIMARY KEY, pid int REFERENCES $t, note text);",
		"INSERT INTO ${t}_kids SELECT b * 1000 + n * 10 + 1, b * 1000 + n * 10 + 5, 'pre' FROM generate_series(1, 2) b, generate_series(0, 15) n;",
		"CREATE TABLE ${t}_g (id int PRIMARY KEY, src text, label text GENERATED ALWAYS AS ('l' || src) STORED UNIQUE);",
		"INSERT INTO ${t}_g (id, src) SELECT b * 1000 + d, (b * 1000 + d)::text FROM generate_series(1, 2) b, generate_series(0, 5) d;",
		"CREATE TABLE ${t}_g_kids (id int PRIMARY KEY, pid text REFERENCES ${t}_g (label));",
		"CREATE TABLE ${t}_m (id int PRIMARY KEY, note text);",
		"INSERT INTO ${t}_m SELECT b * 1000 + d, 'p' FROM generate_series(1, 2) b, (VALUES (0), (5)) v(d);",
		"CREATE TABLE ${t}_m_ek (id int PRIMARY KEY, pid int REFERENCES ${t}_m);",
		"CREATE TABLE ${t}_m_kids (id int PRIMARY KEY, pid int REFERENCES ${t}_m);";
}
$node->safe_psql($database, join("\n", 'CREATE EXTENSION pg_rowbranch;', @tables));
$node->safe_psql($database, join("\n", q{SELECT rowbranch.enable('shop');}, q{SELECT rowbranch.enable('shop_g');}, q{SELECT rowbranch.enable('shop_m');},
		q{SELECT rowbranch.enable('shop_m_ek');}, q{SELECT rowbranch.create_branch('f');}, 'CREATE ROLE rb_plain_racer;',
		'GRANT SELECT, INSERT, UPDATE, DELETE ON shop, shop_p, shop_kids, shop_p_kids TO rb_plain_racer;',
		'GRANT USAGE ON SCHEMA rowbranch TO rb_plain_racer;'));
is(query(q{SELECT string_agg(e.user_rel::regclass::text, ',' ORDER BY e.user_rel::regclass::text) FROM rowbranch.enabled e}),
	'shop,shop_g,shop_m,shop_m_ek', 'shop, shop_g, shop_m and shop_m_ek are enabled, the tables named kids stay plain');

for my $branch ('main', 'f')
{
	my $base = $branch eq 'main' ? 1000 : 2000;
	my $n = sub { return $base + $_[0]; };
	both('a delete of a row that an uncommitted insert references waits and fails', $branch,
		"waited 23503 @{[$n->(0)]},@{[$n->(5)]} @{[$n->(1)]}>@{[$n->(5)]},@{[$n->(2)]}>@{[$n->(0)]}", $n->(0),
		"INSERT INTO {t}_kids VALUES (@{[$n->(2)]}, @{[$n->(0)]}, 'first')", 'COMMIT', "DELETE FROM {t} WHERE id = @{[$n->(0)]}");
	both('an insert that references a row an uncommitted delete removes waits and fails', $branch,
		"waited 23503 @{[$n->(15)]} @{[$n->(11)]}>@{[$n->(15)]}", $n->(10),
		"DELETE FROM {t} WHERE id = @{[$n->(10)]}", 'COMMIT', "INSERT INTO {t}_kids VALUES (@{[$n->(12)]}, @{[$n->(10)]}, 'second')");
	both('a delete of a row that an uncommitted update references waits and fails', $branch,
		"waited 23503 @{[$n->(20)]},@{[$n->(25)]} @{[$n->(21)]}>@{[$n->(20)]}", $n->(20),
		"UPDATE {t}_kids SET pid = @{[$n->(20)]} WHERE id = @{[$n->(21)]}", 'COMMIT', "DELETE FROM {t} WHERE id = @{[$n->(20)]}");
	both('an update that references a row an uncommitted delete removes waits and fails', $branch,
		"waited 23503 @{[$n->(35)]} @{[$n->(31)]}>@{[$n->(35)]}", $n->(30),
		"DELETE FROM {t} WHERE id = @{[$n->(30)]}", 'COMMIT', "UPDATE {t}_kids SET pid = @{[$n->(30)]} WHERE id = @{[$n->(31)]}");
	both('a key change of a row that an uncommitted insert references waits and fails', $branch,
		"waited 23503 @{[$n->(40)]},@{[$n->(45)]} @{[$n->(41)]}>@{[$n->(45)]},@{[$n->(42)]}>@{[$n->(40)]}", $n->(40),
		"INSERT INTO {t}_kids VALUES (@{[$n->(42)]}, @{[$n->(40)]}, 'first')", 'COMMIT', "UPDATE {t} SET id = @{[$n->(49)]} WHERE id = @{[$n->(40)]}");
	both('an insert that references a row an uncommitted key change moves waits and fails', $branch,
		"waited 23503 @{[$n->(55)]},@{[$n->(59)]} @{[$n->(51)]}>@{[$n->(55)]}", $n->(50),
		"UPDATE {t} SET id = @{[$n->(59)]} WHERE id = @{[$n->(50)]}", 'COMMIT', "INSERT INTO {t}_kids VALUES (@{[$n->(52)]}, @{[$n->(50)]}, 'second')");
	both('a delete that rolls back lets the insert through after the wait', $branch,
		"waited ok @{[$n->(60)]},@{[$n->(65)]} @{[$n->(61)]}>@{[$n->(65)]},@{[$n->(62)]}>@{[$n->(60)]}", $n->(60),
		"DELETE FROM {t} WHERE id = @{[$n->(60)]}", 'ROLLBACK', "INSERT INTO {t}_kids VALUES (@{[$n->(62)]}, @{[$n->(60)]}, 'second')");
	both('an insert that rolls back lets the delete through after the wait', $branch,
		"waited ok @{[$n->(75)]} @{[$n->(71)]}>@{[$n->(75)]}", $n->(70),
		"INSERT INTO {t}_kids VALUES (@{[$n->(72)]}, @{[$n->(70)]}, 'first')", 'ROLLBACK', "DELETE FROM {t} WHERE id = @{[$n->(70)]}");
	both('the first session writes the row it referenced while the delete waits', $branch,
		"waited 23503 @{[$n->(80)]},@{[$n->(85)]} @{[$n->(81)]}>@{[$n->(85)]},@{[$n->(82)]}>@{[$n->(80)]}", $n->(80),
		"INSERT INTO {t}_kids VALUES (@{[$n->(82)]}, @{[$n->(80)]}, 'first')", "UPDATE {t} SET note = 'kept' WHERE id = @{[$n->(80)]}; COMMIT",
		"DELETE FROM {t} WHERE id = @{[$n->(80)]}");
	both('two inserts that reference one row do not wait for each other', $branch,
		"at once ok @{[$n->(90)]},@{[$n->(95)]} @{[$n->(91)]}>@{[$n->(95)]},@{[$n->(92)]}>@{[$n->(90)]},@{[$n->(93)]}>@{[$n->(90)]}", $n->(90),
		"INSERT INTO {t}_kids VALUES (@{[$n->(92)]}, @{[$n->(90)]}, 'first')", 'COMMIT', "INSERT INTO {t}_kids VALUES (@{[$n->(93)]}, @{[$n->(90)]}, 'second')");
	both('an insert that references another row than the one being deleted does not wait', $branch,
		"at once ok @{[$n->(100)]},@{[$n->(105)]} @{[$n->(101)]}>@{[$n->(105)]},@{[$n->(103)]}>@{[$n->(105)]}", $n->(100),
		"DELETE FROM {t} WHERE id = @{[$n->(140)]}", 'ROLLBACK', "INSERT INTO {t}_kids VALUES (@{[$n->(103)]}, @{[$n->(105)]}, 'second')");
	both('a delete by a role that is not a superuser waits and fails', $branch,
		"waited 23503 @{[$n->(110)]},@{[$n->(115)]} @{[$n->(111)]}>@{[$n->(115)]},@{[$n->(112)]}>@{[$n->(110)]}", $n->(110),
		"SET ROLE rb_plain_racer; INSERT INTO {t}_kids VALUES (@{[$n->(112)]}, @{[$n->(110)]}, 'first')", 'COMMIT',
		"SET ROLE rb_plain_racer; DELETE FROM {t} WHERE id = @{[$n->(110)]}");
	both('an insert by a role that is not a superuser waits and fails', $branch,
		"waited 23503 @{[$n->(125)]} @{[$n->(121)]}>@{[$n->(125)]}", $n->(120),
		"SET ROLE rb_plain_racer; DELETE FROM {t} WHERE id = @{[$n->(120)]}", 'COMMIT',
		"SET ROLE rb_plain_racer; INSERT INTO {t}_kids VALUES (@{[$n->(122)]}, @{[$n->(120)]}, 'second')");
	both('the first session writes the row it referenced while a key change waits', $branch,
		"waited 23503 @{[$n->(150)]},@{[$n->(155)]} @{[$n->(151)]}>@{[$n->(155)]},@{[$n->(152)]}>@{[$n->(150)]}", $n->(150),
		"INSERT INTO {t}_kids VALUES (@{[$n->(152)]}, @{[$n->(150)]}, 'first')", "UPDATE {t} SET note = 'kept' WHERE id = @{[$n->(150)]}; COMMIT",
		"UPDATE {t} SET id = @{[$n->(159)]} WHERE id = @{[$n->(150)]}");
	$suffix = '_g';
	both('a change of a referenced generated column waits for an uncommitted insert and fails', $branch,
		"waited 23503 @{[join(',', map { $n->($_) } 0 .. 5)]} @{[$n->(1)]}>l@{[$n->(1)]}", $n->(0),
		"INSERT INTO {t}_g_kids VALUES (@{[$n->(1)]}, 'l@{[$n->(1)]}')", 'COMMIT', "UPDATE {t}_g SET src = 'x' WHERE id = @{[$n->(1)]}");
	both('an insert that references a generated value an uncommitted update changes waits and fails', $branch,
		"waited 23503 @{[join(',', map { $n->($_) } 0 .. 5)]} @{[$n->(1)]}>l@{[$n->(1)]}", $n->(0),
		"UPDATE {t}_g SET src = 'y' WHERE id = @{[$n->(2)]}", 'COMMIT', "INSERT INTO {t}_g_kids VALUES (@{[$n->(3)]}, 'l@{[$n->(2)]}')");
	$suffix = '_m';
	both('with an enabled table that references it too, the first session writes the row it referenced while a key change waits', $branch,
		"waited 23503 @{[$n->(0)]},@{[$n->(5)]} @{[$n->(1)]}>@{[$n->(0)]}", $n->(0),
		"INSERT INTO {t}_m_kids VALUES (@{[$n->(1)]}, @{[$n->(0)]})", "UPDATE {t}_m SET note = 'kept' WHERE id = @{[$n->(0)]}; COMMIT",
		"UPDATE {t}_m SET id = @{[$n->(9)]} WHERE id = @{[$n->(0)]}");
	$suffix = '';
}

my ($waited, $deleted) = hold_and_run('main', 'DELETE FROM shop WHERE id = 1130', 'ROLLBACK',
	'-c', q{SET rowbranch.branch = 'f'}, '-c', 'BEGIN', '-c', 'DELETE FROM shop WHERE id = 1130 RETURNING id', '-c', 'ROLLBACK');
$deleted =~ s/\n+\z//;
is("$waited $deleted", 'at once 1130', 'a delete on f does not wait for an uncommitted delete of the same row on main');
is(query('SELECT count(*) FROM shop_kids k WHERE NOT EXISTS (SELECT 1 FROM shop s WHERE s.id = k.pid)'), '0',
	'no row of shop_kids is left without its row on main');
is(query(q{SET rowbranch.branch = 'f'}, 'SELECT count(*) FROM shop_kids k WHERE NOT EXISTS (SELECT 1 FROM shop s WHERE s.id = k.pid)'), '0',
	'no row of shop_kids is left without its row on f');

done_testing();
