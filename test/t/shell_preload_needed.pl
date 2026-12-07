use strict;
use warnings FATAL => 'all';
use IPC::Run;
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('shell_preload_needed');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;

$node->safe_psql('postgres', q{
CREATE EXTENSION pg_rowbranch;
CREATE ROLE alice;
CREATE TABLE shop (id int PRIMARY KEY, note text);
INSERT INTO shop VALUES (1, 'a'), (2, 'b');
CREATE TABLE pol (id int PRIMARY KEY, owner_name text);
INSERT INTO pol VALUES (1, 'alice'), (2, 'bob');
ALTER TABLE pol ENABLE ROW LEVEL SECURITY;
CREATE POLICY mine ON pol USING (owner_name = current_user);
GRANT SELECT, UPDATE ON pol TO alice;
CREATE TABLE empty_t (id int PRIMARY KEY, note text);
CREATE TABLE later (id int PRIMARY KEY);
CREATE TABLE plain (id int PRIMARY KEY, note text);
INSERT INTO plain VALUES (1, 'p');
SELECT rowbranch.enable('shop');
SELECT rowbranch.enable('pol');
SELECT rowbranch.enable('empty_t');
SELECT rowbranch.create_branch('f');
CREATE VIEW shop_view AS SELECT id, note FROM shop;
CREATE FUNCTION shop_notes() RETURNS SETOF text LANGUAGE sql STABLE AS $$ SELECT note FROM shop ORDER BY id $$;
SET rowbranch.branch = 'f';
UPDATE shop SET note = 'on f' WHERE id = 1;
INSERT INTO pol VALUES (3, 'alice');
});
$node->safe_psql('postgres', 'CREATE DATABASE other_db');

sub run_psql
{
	my ($db, $sql, $input, @options) = @_;
	my $out = '';
	IPC::Run::run([ $node->installed_command('psql'), '-X', '-q', '-A', '-t', @options, '-c', $sql, '-d', $node->connstr($db) ],
		'<', \$input, '>&', \$out);
	chomp $out;
	return ($? >> 8, $out);
}

my $state = q{SELECT 'shop', id, note FROM shop UNION ALL SELECT 'pol', id, owner_name FROM pol UNION ALL SELECT 'empty_t', id, note FROM empty_t ORDER BY 1, 2;
SET rowbranch.branch = 'f';
SELECT 'f shop', id, note FROM shop UNION ALL SELECT 'f pol', id, owner_name FROM pol UNION ALL SELECT 'f empty_t', id, note FROM empty_t ORDER BY 1, 2;
SELECT * FROM rowbranch.branches() ORDER BY 1;
SELECT tbl::text FROM rowbranch.enabled ORDER BY 1;};
my (undef, $before) = run_psql('postgres', $state, '');

$node->append_conf('postgresql.conf', "shared_preload_libraries = ''");
$node->restart;
is($node->safe_psql('postgres', "SELECT current_setting('shared_preload_libraries') = ''"), 't', 'the server restarted without shared_preload_libraries');

sub refused
{
	my ($label, $sql, $input, $db) = @_;
	my ($code, $out) = run_psql($db // 'postgres', $sql, $input // '', '-v', 'ON_ERROR_STOP=1');
	ok($code != 0 && $out =~ /shared_preload_libraries/, $label) or diag("exit $code: $out");
}

sub core_refusal
{
	my ($label, $sqlstate, $sql) = @_;
	my (undef, $out) = run_psql('postgres', $sql, '', '-v', 'ON_ERROR_STOP=1', '-v', 'VERBOSITY=sqlstate');
	is($out, "ERROR:  $sqlstate", $label);
}

refused('read of a table with a policy, as a role the policy filters', 'SET ROLE alice; SELECT id, owner_name FROM pol;');
refused('update of a table with a policy, as a role the policy filters', "SET ROLE alice; UPDATE pol SET owner_name = 'alice' WHERE id = 1;");
refused('read of a table with a policy on branch f, as its owner', "SET rowbranch.branch = 'f'; SELECT id, owner_name FROM pol;");
refused('prepared read', 'PREPARE r AS SELECT id, note FROM shop WHERE id = $1; EXECUTE r(1);');
refused('prepared update on f', "SET rowbranch.branch = 'f'; PREPARE w(int) AS UPDATE shop SET note = 'late' WHERE id = \$1; EXECUTE w(2);");
refused('prepared insert', "PREPARE i(int) AS INSERT INTO shop VALUES (\$1, 'late'); EXECUTE i(7);");
refused('COPY out of a query on the table', 'COPY (SELECT id, note FROM shop) TO STDOUT;');
refused('COPY into the table', 'COPY shop FROM STDIN;', "8\tcopied\n\\.\n");
refused('COPY into the table on f', "SET rowbranch.branch = 'f'; COPY shop (id, note) FROM STDIN;", "9\tcopied\n\\.\n");
refused('read of an enabled table with no rows', 'SELECT count(*) FROM empty_t;');
refused('insert into an enabled table with no rows', "INSERT INTO empty_t VALUES (1, 'x');");
refused('read with LIMIT 0', 'SELECT id FROM shop LIMIT 0;');
refused('update that matches no row', "UPDATE shop SET note = 'none' WHERE id = 100;");
refused('delete of every row on f', "SET rowbranch.branch = 'f'; DELETE FROM shop;");
refused('MERGE', "MERGE INTO shop t USING (VALUES (1, 'm'), (5, 'm')) v(id, note) ON t.id = v.id WHEN MATCHED THEN UPDATE SET note = v.note WHEN NOT MATCHED THEN INSERT VALUES (v.id, v.note);");
refused('upsert without a conflict target', "INSERT INTO shop VALUES (1, 'u') ON CONFLICT DO NOTHING;");
refused('upsert whose rows come from the table', "INSERT INTO shop SELECT id, 'u' FROM shop ON CONFLICT (id) DO UPDATE SET note = excluded.note;");
core_refusal('upsert of given rows with a conflict target', '42P10', "INSERT INTO shop VALUES (1, 'u') ON CONFLICT (id) DO UPDATE SET note = excluded.note;");
core_refusal('TRUNCATE', '42809', 'TRUNCATE shop;');
core_refusal('COPY out of the table', '42809', 'COPY shop TO STDOUT;');
my (undef, $proven_empty) = run_psql('postgres', 'SELECT id FROM shop WHERE false;', '', '-v', 'ON_ERROR_STOP=1');
is($proven_empty, '', 'a read the planner proves empty: no rows and no error');
refused('locking read', 'SELECT id FROM shop WHERE id = 1 FOR UPDATE;');
refused('read through a view on the table', 'SELECT id, note FROM shop_view;');
refused('update through a view on the table', "UPDATE shop_view SET note = 'v' WHERE id = 2;");
refused('read in a SQL function', 'SELECT shop_notes();');
refused('read inside a transaction on f', "BEGIN; SET LOCAL rowbranch.branch = 'f'; SELECT id, note FROM shop; COMMIT;");
refused('rowbranch.create_branch', "SELECT rowbranch.create_branch('g');");
refused('rowbranch.drop_branch', "SELECT rowbranch.drop_branch('f');");
refused('rowbranch.diff', "SELECT * FROM rowbranch.diff('f');");
refused('rowbranch.conflicts', "SELECT * FROM rowbranch.conflicts('f');");
refused('rowbranch.merge', "SELECT rowbranch.merge('f');");
refused('rowbranch.enable', "SELECT rowbranch.enable('later');");
refused('rowbranch.disable', "SELECT rowbranch.disable('shop');");
refused('LOAD of the library', "LOAD 'pg_rowbranch';");
refused('CREATE EXTENSION in another database', 'CREATE EXTENSION pg_rowbranch;', '', 'other_db');

my (undef, $plain) = run_psql('postgres', "UPDATE plain SET note = 'q' WHERE id = 1; SELECT id, note FROM plain;", '', '-v', 'ON_ERROR_STOP=1');
is($plain, '1|q', 'a plain table is usable without shared_preload_libraries');
my (undef, $created) = run_psql('other_db', "SELECT count(*) FROM pg_extension WHERE extname = 'pg_rowbranch'", '');
is($created, '0', 'CREATE EXTENSION left no extension in the other database');

$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->restart;
my (undef, $after) = run_psql('postgres', $state, '');
is($after, $before, 'rows, branches and enabled tables are unchanged once preloaded again');
my (undef, $written) = run_psql('postgres', "SET rowbranch.branch = 'f'; UPDATE shop SET note = 'back' WHERE id = 2; SELECT id, note FROM shop ORDER BY id;
  RESET rowbranch.branch; SELECT id, note FROM shop ORDER BY id;", '', '-v', 'ON_ERROR_STOP=1');
is($written, "1|on f\n2|back\n1|a\n2|b", 'a write on f once preloaded again');
my (undef, $made) = run_psql('other_db', "CREATE EXTENSION pg_rowbranch; SELECT extversion FROM pg_extension WHERE extname = 'pg_rowbranch';", '', '-v', 'ON_ERROR_STOP=1');
is($made, '0.1', 'CREATE EXTENSION once preloaded again');

done_testing();
