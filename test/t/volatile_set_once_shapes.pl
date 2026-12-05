use strict;
use warnings FATAL => 'all';
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;
use IPC::Run;
use Time::HiRes qw(usleep);

my $node = PostgreSQL::Test::Cluster->new('volatile_set_once');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;

my $table = '(id int PRIMARY KEY, code int, n int, arr int[])';
my $rows = "VALUES (1, 1, 1, '{1,1}'), (2, 2, 2, '{2,2}'), (3, 3, 3, '{3,3}')";
$node->safe_psql('postgres', <<"SQL");
CREATE EXTENSION pg_rowbranch;
CREATE ROLE writer LOGIN;
CREATE TABLE calls (n int);
GRANT INSERT, SELECT, TRUNCATE ON calls TO writer;
CREATE FUNCTION note_call() RETURNS int LANGUAGE sql VOLATILE AS 'INSERT INTO calls VALUES (1) RETURNING 0';
CREATE SEQUENCE s;
GRANT USAGE, SELECT, UPDATE ON SEQUENCE s TO writer;
CREATE TABLE shop $table;
CREATE TABLE twin $table;
CREATE TABLE fork $table;
CREATE TABLE src (x int);
INSERT INTO src VALUES (1), (2), (3);
GRANT SELECT ON src TO writer;
INSERT INTO shop $rows;
INSERT INTO twin $rows;
INSERT INTO fork $rows;
GRANT SELECT, UPDATE, INSERT, DELETE ON shop, twin, fork TO writer;
SELECT rowbranch.enable('shop');
SELECT rowbranch.create_branch('f');
SET rowbranch.branch = 'f';
UPDATE shop SET n = n + 10 WHERE id = 1;
UPDATE fork SET n = n + 10 WHERE id = 1;
SQL

my $superuser = $node->safe_psql('postgres', 'SELECT current_user');

compare('SET code = nextval() of a row by key, RETURNING',
	"UPDATE {t} SET code = nextval('s') WHERE id = 1 RETURNING code;");
compare('SET n = n + a function that inserts a row, by key',
	'UPDATE {t} SET n = n + note_call() WHERE id = 1;');
compare('SET n = n + a function that inserts a row, every row, RETURNING',
	'UPDATE {t} SET n = n + note_call() RETURNING id, n;');
compare('SET (code, n) = (nextval(), n + 1), a row of values',
	"UPDATE {t} SET (code, n) = (nextval('s'), n + 1) WHERE id = 1 RETURNING code, n;");
compare('SET arr[1] = nextval(), an array element',
	"UPDATE {t} SET arr[1] = nextval('s') WHERE id = 1 RETURNING arr;");
compare('SET code = nextval() with FROM, a value that names no joined column',
	"UPDATE {t} SET code = nextval('s') FROM src WHERE id = src.x AND src.x = 1 RETURNING code;");
compare('SET code = nextval() beside n = n * 2',
	"UPDATE {t} SET code = nextval('s'), n = n * 2 WHERE id = 1 RETURNING code, n;");
compare('MERGE ... WHEN MATCHED THEN UPDATE SET code = nextval()',
	"MERGE INTO {t} USING (VALUES (1)) v(x) ON id = v.x WHEN MATCHED THEN UPDATE SET code = nextval('s');");
compare('SET id = id + 100, code = nextval(), a key update',
	"UPDATE {t} SET id = id + 100, code = nextval('s') WHERE id = 1 RETURNING id, code; UPDATE {t} SET id = id - 100 WHERE id = 101;");
compare('SET code = src.x + nextval() with FROM, a value that names a joined column',
	"UPDATE {t} SET code = src.x + nextval('s') FROM src WHERE id = src.x AND src.x = 1 RETURNING code;");
compare('SET code = src.x + nextval(), n = src.x with FROM, every row',
	"UPDATE {t} SET code = src.x + nextval('s'), n = src.x FROM src WHERE id = src.x;");

contend('after waiting for another session\'s UPDATE (SET drawn again on the committed row)', 1,
	'UPDATE {t} SET n = n + 1000 WHERE id = 1;');
contend('after waiting for another session\'s UPDATE of a row f inherits until then', 2,
	'UPDATE {t} SET n = n + 1000 WHERE id = 2;');
contend('after waiting for another session\'s SELECT FOR UPDATE', 1,
	'SELECT id FROM {t} WHERE id = 1 FOR UPDATE;');
contend('after waiting for another session\'s SELECT FOR UPDATE of a row f inherits', 3,
	'SELECT id FROM {t} WHERE id = 3 FOR UPDATE;');

TODO:
{
	local $TODO = 'a known difference from a plain table';
	compare('SET (code, n) = (SELECT nextval(), 7), a subquery for two columns',
		"UPDATE {t} SET (code, n) = (SELECT nextval('s'), 7) WHERE id = 1 RETURNING code, n;");
	compare('a WHERE that calls a function that inserts a row, RETURNING',
		'UPDATE {t} SET n = n + 1 WHERE id = 2 AND note_call() = 0 RETURNING n;');
	compare('SET arr[1] = nextval(), arr[2] = nextval(), two elements of one column',
		"UPDATE {t} SET arr[1] = nextval('s'), arr[2] = nextval('s') WHERE id = 1 RETURNING arr;");
}

$node->stop;
done_testing();

sub compare
{
	my ($what, $statement) = @_;
	for my $user ($superuser, 'writer')
	{
		my $who = $user eq 'writer' ? 'writer' : 'the superuser';
		is(sorted('main', $user, 'shop', $statement), sorted('main', $user, 'twin', $statement), "$what, on main as $who");
		is(sorted('f', $user, 'shop', $statement), sorted('f', $user, 'fork', $statement), "$what, on f as $who");
	}
}

sub contend
{
	my ($what, $key, $first) = @_;
	my $late = "UPDATE {t} SET code = nextval('s'), n = n + 1 WHERE id = $key RETURNING code, n;";
	my $plain = race('main', 'twin', $first, $late);
	is(race('main', 'shop', $first, $late), $plain, "$what, row $key on main");
	$plain = race('f', 'fork', $first, $late);
	is(race('f', 'shop', $first, $late), $plain, "$what, row $key on f");
}

sub sorted
{
	return join("\n", sort split /\n/, run(@_));
}

sub run
{
	my ($branch, $user, $table, $statement) = @_;
	my ($out, $err) = ('', '');
	my $sql = "SET rowbranch.branch = '$branch';\n"
	  . "SELECT FROM setval('s', 100, false);\n"
	  . "TRUNCATE calls;\n"
	  . ($statement =~ s/\{t\}/$table/gr) . "\n"
	  . "SELECT 'drawn', last_value, is_called FROM s;\n"
	  . "SELECT 'calls', count(*) FROM calls;\n"
	  . "SELECT 'rows', id, code, n, arr FROM $table ORDER BY id;\n";
	$node->psql('postgres', $sql, stdout => \$out, stderr => \$err, on_error_stop => 0,
		extra_params => [ '--username' => $user ]);
	return join("\n", grep { length } $err, $out) =~ s/\b$table\b/T/gr;
}

sub race
{
	my ($branch, $table, $first, $late) = @_;
	my $held = '';
	my $script = PostgreSQL::Test::Utils::tempdir() . '/hold.sql';
	PostgreSQL::Test::Utils::append_to_file($script,
		"SET rowbranch.branch = '$branch';\nBEGIN;\n" . ($first =~ s/\{t\}/$table/gr) . "\nSELECT pg_sleep(1.5);\nCOMMIT;\n");
	my $holder = IPC::Run::start(
		[ $node->installed_command('psql'), '--no-psqlrc', '--quiet', '--no-align', '--tuples-only',
			'--dbname' => $node->connstr('postgres'), '--file' => $script ],
		'<', \undef, '>&', \$held);
	my $sleeping = "SELECT count(*) FROM pg_stat_activity WHERE wait_event = 'PgSleep';";
	for (my $tries = 0; $node->safe_psql('postgres', $sleeping) ne '1'; $tries++)
	{
		if ($tries > 300 || !$holder->pumpable)
		{
			$holder->finish;
			die "the other session never reached its sleep: $held";
		}
		usleep(100_000);
	}
	my $answer = run($branch, $superuser, $table, $late);
	$holder->finish;
	return $answer;
}
