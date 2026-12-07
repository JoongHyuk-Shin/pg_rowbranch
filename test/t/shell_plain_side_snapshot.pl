use strict;
use warnings FATAL => 'all';
use IPC::Run;
use Time::HiRes qw(usleep);
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('plain_side_snapshot');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
my $database = 'rb_plain_side_snapshot';
$node->safe_psql('postgres', "CREATE DATABASE $database");

sub psql_command
{
	my ($options, @commands) = @_;
	return ($node->installed_command('psql'), '-X', '-q', '-At', @$options, '-d', $node->connstr($database), map({ ('-c', $_) } @commands));
}

sub said
{
	my ($options, @commands) = @_;
	my $out = '';
	IPC::Run::run([ psql_command($options, @commands) ], '<', \undef, '>&', \$out);
	$out =~ s/\n+\z//;
	return $out;
}

sub setup
{
	my $out = '';
	IPC::Run::run([ psql_command([ '-v', 'ON_ERROR_STOP=1' ], @_) ], '<', \undef, '>&', \$out) or BAIL_OUT("setup failed: $out");
}

sub check
{
	my ($label, $got, $expected) = @_;
	if ($expected ne '' && $expected !~ /rror/)
	{
		is($got, $expected, $label);
	}
	else
	{
		fail("$label: expected [$expected]");
	}
}

sub on_table
{
	my ($text, $table) = @_;
	$text =~ s/\{t\}/$table/g;
	return $text;
}

setup('CREATE EXTENSION pg_rowbranch');
for my $t ('shop', 'shop_p')
{
	(my $w = $t) =~ s/shop/w/;
	setup("CREATE TABLE $t (id int PRIMARY KEY, note text)",
		"INSERT INTO $t SELECT v * 10000 + b * 1000 + n * 10 + d, 'p' FROM generate_series(0, 5) v, generate_series(1, 2) b, generate_series(0, 5) n, (VALUES (0), (5)) x(d)",
		"CREATE TABLE ${t}_kids (id int PRIMARY KEY, pid int REFERENCES $t, note text)",
		"INSERT INTO ${t}_kids SELECT v * 10000 + b * 1000 + n * 10 + 1, v * 10000 + b * 1000 + n * 10 + 5, 'pre' FROM generate_series(0, 5) v, generate_series(1, 2) b, generate_series(2, 3) n");
	setup(qq{CREATE TABLE $w ("Shop Id" int, code text COLLATE "C", arr int[], PRIMARY KEY ("Shop Id", code), UNIQUE (arr))},
		"INSERT INTO $w SELECT k, 'c' || k, ARRAY[k, k + 1] FROM generate_series(1, 20) k",
		qq{CREATE TABLE ${w}_kids (id int PRIMARY KEY, "Pid" int, "Code" text, arr int[],
          FOREIGN KEY ("Pid", "Code") REFERENCES $w MATCH FULL, FOREIGN KEY (arr) REFERENCES $w (arr))});
}
setup(q{SELECT rowbranch.enable('shop')}, q{SELECT rowbranch.enable('w')}, q{SELECT rowbranch.create_branch('f')});
check('shop and w are enabled, shop_kids and w_kids stay plain tables',
	said([], q{SELECT string_agg(e.user_rel::regclass::text, ',' ORDER BY e.user_rel::regclass::text) FROM rowbranch.enabled e}), 'shop,w');

sub outcome
{
	my ($waited, $returned) = @_;
	my @codes = $returned =~ /ERROR: *([0-9A-Z]{5})/g;
	my $result = "$waited " . (@codes ? $codes[-1] : 'ok');
	$result .= ' returned ' . join(',', grep({ !/^(0|1|)$/ } split(/\n/, $returned))) unless @codes;
	return $result;
}

sub race_late
{
	my ($branch, $table, $first_level, $second_level, $first, $second) = @_;
	my $holder = $node->background_psql($database, on_error_stop => 0);
	$holder->query_safe("SET rowbranch.branch = '$branch'");
	$holder->query_safe("BEGIN ISOLATION LEVEL $first_level");
	$holder->query(on_table($first, $table));
	my $out = '';
	my $run = IPC::Run::start(
		[ psql_command([ '-v', 'VERBOSITY=sqlstate' ], "SET rowbranch.branch = '$branch'", "BEGIN ISOLATION LEVEL $second_level",
				"SELECT count(*) FROM $table WHERE false", 'SELECT 1', on_table($second, $table), 'COMMIT') ],
		'<', \undef, '>&', \$out);
	my $deadline = time + $PostgreSQL::Test::Utils::timeout_default;
	while ($run->pumpable
		&& $node->safe_psql('postgres', "SELECT count(*) = 0 FROM pg_stat_activity WHERE datname = '$database' AND wait_event_type = 'Lock'") eq 't'
		&& time < $deadline)
	{
		$run->pump_nb;
		usleep(20_000);
	}
	my $waited = $run->pumpable ? 'waited' : 'at once';
	$holder->query('COMMIT');
	$holder->quit;
	$run->finish;
	return outcome($waited, $out);
}

sub race_early
{
	my ($branch, $table, $first_level, $second_level, $first, $second) = @_;
	my $later = $node->background_psql($database, on_error_stop => 0);
	$later->query_safe('\set VERBOSITY sqlstate');
	$later->query_safe("SET rowbranch.branch = '$branch'");
	$later->query_safe("BEGIN ISOLATION LEVEL $second_level");
	my $returned = $later->query("SELECT count(*) FROM $table WHERE false");
	said([], "SET rowbranch.branch = '$branch'", "BEGIN ISOLATION LEVEL $first_level", on_table($first, $table), 'SELECT 1', 'COMMIT');
	my @parts = ($returned);
	for my $statement (on_table($second, $table), 'COMMIT')
	{
		push(@parts, scalar($later->query($statement)), $later->{stderr});
	}
	$later->quit;
	return outcome('at once', join("\n", grep({ $_ ne '' } @parts)));
}

sub race
{
	my ($early, @race) = @_;
	return $early eq 'yes' ? race_early(@race) : race_late(@race);
}

sub rows
{
	my ($branch, $table, $start) = @_;
	my $end = $start + 9;
	return join(' ', split(/\n/, said([], "SET rowbranch.branch = '$branch'",
				"SELECT coalesce(string_agg(id::text, ',' ORDER BY id), '') FROM $table WHERE id BETWEEN $start AND $end",
				"SELECT coalesce(string_agg(id || '>' || pid, ',' ORDER BY id), '') FROM ${table}_kids WHERE id BETWEEN $start AND $end")));
}

sub pairs
{
	my ($setting, $variant, $first_level, $second_level, $early) = @_;
	for my $branch ('main', 'f')
	{
		my $b = $variant * 10000 + ($branch eq 'main' ? 1000 : 2000);
		my @firsts = ("INSERT INTO {t}_kids VALUES (" . ($b + 1) . ", $b, 'first')",
			'DELETE FROM {t} WHERE id = ' . ($b + 10),
			'UPDATE {t}_kids SET pid = ' . ($b + 20) . ' WHERE id = ' . ($b + 21),
			'DELETE FROM {t} WHERE id = ' . ($b + 30),
			'INSERT INTO {t}_kids VALUES (' . ($b + 41) . ', ' . ($b + 40) . ", 'first')",
			'UPDATE {t} SET id = ' . ($b + 59) . ' WHERE id = ' . ($b + 50));
		my @seconds = ("DELETE FROM {t} WHERE id = $b RETURNING id",
			'INSERT INTO {t}_kids VALUES (' . ($b + 11) . ', ' . ($b + 10) . ", 'second') RETURNING id",
			'DELETE FROM {t} WHERE id = ' . ($b + 20) . ' RETURNING id',
			'UPDATE {t}_kids SET pid = ' . ($b + 30) . ' WHERE id = ' . ($b + 31) . ' RETURNING id',
			'UPDATE {t} SET id = ' . ($b + 49) . ' WHERE id = ' . ($b + 40) . ' RETURNING id',
			'INSERT INTO {t}_kids VALUES (' . ($b + 51) . ', ' . ($b + 50) . ", 'second') RETURNING id");
		for my $i (0 .. 5)
		{
			my ($first, $second) = ($firsts[$i], $seconds[$i]);
			my $got = race($early, $branch, 'shop', $first_level, $second_level, $first, $second) . ' ' . rows($branch, 'shop', $b + $i * 10);
			my $expected = race($early, 'main', 'shop_p', $first_level, $second_level, $first, $second) . ' ' . rows('main', 'shop_p', $b + $i * 10);
			check("$setting, first `" . on_table($first, 'shop') . '`, then `' . on_table($second, 'shop') . "` on $branch: as on plain tables",
				$got, $expected);
		}
	}
}

pairs('second session at REPEATABLE READ', 0, 'READ COMMITTED', 'REPEATABLE READ', 'no');
pairs('second session at SERIALIZABLE', 1, 'READ COMMITTED', 'SERIALIZABLE', 'no');
pairs('first session at REPEATABLE READ', 2, 'REPEATABLE READ', 'READ COMMITTED', 'no');
pairs('both sessions at REPEATABLE READ', 3, 'REPEATABLE READ', 'REPEATABLE READ', 'no');
pairs('second session at REPEATABLE READ, its snapshot taken before the first session began and its statement after the first committed', 4,
	'READ COMMITTED', 'REPEATABLE READ', 'yes');
pairs('second session at SERIALIZABLE, its snapshot taken before the first session began and its statement after the first committed', 5,
	'READ COMMITTED', 'SERIALIZABLE', 'yes');

for my $branch ('main', 'f')
{
	for my $statement (q{INSERT INTO {t}_kids VALUES (1, 1, 'c1', ARRAY[1, 2]), (2, 2, 'c2', NULL), (3, NULL, NULL, ARRAY[3, 4])},
		q{INSERT INTO {t}_kids VALUES (4, 4, 'c5', NULL)}, q{INSERT INTO {t}_kids VALUES (5, NULL, NULL, ARRAY[5, 5])},
		q{INSERT INTO {t}_kids VALUES (1, 1, 'c1', NULL); UPDATE {t}_kids SET "Pid" = 9, "Code" = 'c9' WHERE id = 1})
	{
		check('two keys of a plain table, one of two quoted columns with MATCH FULL and one on an array, `' . on_table($statement, 'w')
			  . "` at REPEATABLE READ on $branch",
			join(' ', split(/\n/, said([ '-v', 'VERBOSITY=sqlstate' ], "SET rowbranch.branch = '$branch'", 'BEGIN ISOLATION LEVEL REPEATABLE READ',
						on_table($statement, 'w'), q{SELECT string_agg(id || ':' || coalesce("Pid"::text, '-'), ',' ORDER BY id) FROM w_kids}, 'ROLLBACK'))),
			join(' ', split(/\n/, said([ '-v', 'VERBOSITY=sqlstate' ], 'BEGIN ISOLATION LEVEL REPEATABLE READ', on_table($statement, 'w_p'),
						q{SELECT string_agg(id || ':' || coalesce("Pid"::text, '-'), ',' ORDER BY id) FROM w_p_kids}, 'ROLLBACK'))));
	}
}

for my $branch ('main', 'f')
{
	check("no row of shop_kids is left without its row on $branch",
		said([], "SET rowbranch.branch = '$branch'", 'SELECT count(*) FROM shop_kids k WHERE NOT EXISTS (SELECT 1 FROM shop s WHERE s.id = k.pid)'), '0');
}
done_testing();
