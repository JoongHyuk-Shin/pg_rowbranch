use strict;
use warnings FATAL => 'all';
use IPC::Run;
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('fkeys_dump');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
$node->safe_psql('postgres', 'CREATE DATABASE rb_fkeys');
$node->safe_psql('postgres', 'CREATE DATABASE rb_fkeys_copy');

sub on_branch
{
	my ($db, $branch, $script) = @_;
	my $out = '';
	IPC::Run::run([ $node->installed_command('psql'), '-X', '-q', '-At', '-v', 'VERBOSITY=sqlstate',
		'-c', "SET rowbranch.branch = '$branch'", '-f', '-', '-d', $node->connstr($db) ],
		'<', \$script, '>&', \$out);
	chomp $out;
	return $out;
}

sub code
{
	my ($db, $branch, $script) = @_;
	my @codes = on_branch($db, $branch, $script) =~ /ERROR: *([0-9A-Z]{5})/g;
	return @codes ? $codes[-1] : '';
}

for my $step (
	[ 'main', q{CREATE EXTENSION pg_rowbranch;
CREATE TABLE p (id int PRIMARY KEY, z int, UNIQUE (id, z));
INSERT INTO p VALUES (1, 1);
CREATE TABLE c (id int PRIMARY KEY, p int, z int, FOREIGN KEY (p, z) REFERENCES p (id, z) MATCH FULL);
CREATE TABLE d (id int PRIMARY KEY, p int, z int, FOREIGN KEY (p, z) REFERENCES p (id, z) MATCH FULL DEFERRABLE INITIALLY DEFERRED);
CREATE TABLE e (id int PRIMARY KEY, p int, z int);
INSERT INTO e VALUES (1, 1, NULL);} ],
	[ 'main', "SELECT rowbranch.enable('p');" ],
	[ 'main', 'INSERT INTO c VALUES (1, 1, NULL);' ],
	[ 'main', 'INSERT INTO c VALUES (2, NULL, NULL) RETURNING id;' ],
	[ 'main', 'ALTER TABLE e ADD FOREIGN KEY (p, z) REFERENCES p (id, z) MATCH FULL;' ],
	[ 'main', "SELECT rowbranch.enable('d'); SELECT rowbranch.create_branch('f');" ],
	[ 'f', "BEGIN;\nINSERT INTO d VALUES (1, NULL, 1);\nCOMMIT;" ],
	[ 'f', "BEGIN;\nINSERT INTO d VALUES (1, NULL, 1);\nUPDATE d SET z = NULL WHERE id = 1;\nCOMMIT;\nSELECT count(*) FROM d;" ],
	[ 'main', "SELECT rowbranch.drop_branch('f'); DROP TABLE c, d, e; DROP TABLE p;" ],
	[ 'main', q{CREATE TABLE authors (id bigint PRIMARY KEY, email text UNIQUE, name text);
CREATE TABLE books (id int PRIMARY KEY, author_id int REFERENCES authors (id), title text);
INSERT INTO authors VALUES (1, 'a@x', 'ann'), (2, 'b@x', 'bob'), (3, 'c@x', 'cy');
INSERT INTO books VALUES (10, 1, 'a1'), (11, 2, 'b1');
CREATE TABLE notes (id int PRIMARY KEY, author_id int REFERENCES authors (id) ON DELETE RESTRICT ON UPDATE RESTRICT, body text);
INSERT INTO notes VALUES (1, 1, 'n');
CREATE TABLE mails (id int PRIMARY KEY, email text REFERENCES authors (email));
INSERT INTO mails VALUES (1, 'b@x');
CREATE TABLE plain (id int PRIMARY KEY, author_id int REFERENCES authors (id));
INSERT INTO plain VALUES (1, 3);
SELECT rowbranch.enable('books');
SELECT rowbranch.enable('notes');
SELECT rowbranch.enable('mails');} ],
	[ 'main', "INSERT INTO books VALUES (12, 9, 'x');" ],
	[ 'main', "SELECT rowbranch.enable('authors');" ],
	[ 'main', "SELECT rowbranch.create_branch('f');" ],
	[ 'f', "INSERT INTO books VALUES (13, 7, 'x');" ],
	[ 'f', "INSERT INTO books VALUES (13, 2, 'x');" ],
	[ 'f', "INSERT INTO mails VALUES (2, 'z\@x');" ],
	[ 'f', "UPDATE authors SET email = 'b2\@x' WHERE id = 2;" ],
	[ 'f', 'DELETE FROM authors WHERE id = 2;' ],
	[ 'f', 'UPDATE authors SET id = 3 - id WHERE id IN (1, 2);' ],
	[ 'f', 'DELETE FROM notes; UPDATE authors SET id = 3 - id WHERE id IN (1, 2);' ],
	[ 'main', 'INSERT INTO plain VALUES (2, 2);' ],
	[ 'f', "INSERT INTO authors VALUES (5, 'e\@x', 'eve');" ],
	[ 'main', "INSERT INTO authors VALUES (6, 'f\@x', 'fay');" ],
	[ 'main', 'INSERT INTO plain VALUES (3, 5);' ],
	[ 'main', 'INSERT INTO plain VALUES (3, 6);' ],
	[ 'main', 'UPDATE plain SET author_id = 6 WHERE id = 1;' ],
	[ 'f', 'DELETE FROM authors WHERE id = 3;' ],
	[ 'main', 'DELETE FROM authors WHERE id = 3;' ],
	[ 'main', 'DELETE FROM authors WHERE id = 6;' ],
	[ 'main', 'ALTER TABLE plain RENAME TO plain2;' ],
	[ 'f', 'DELETE FROM authors WHERE id = 3;' ],
	[ 'main', 'INSERT INTO plain2 VALUES (4, 5);' ],
	[ 'main', 'DROP TABLE plain2;' ],
	[ 'f', 'DELETE FROM authors WHERE id = 5;' ],
	[ 'main', q{CREATE TABLE staff (id int PRIMARY KEY, boss int REFERENCES staff (id));
INSERT INTO staff VALUES (1, NULL), (2, 1);
CREATE TABLE pair_p (a int, b int, PRIMARY KEY (a, b));
CREATE TABLE pair_c (id int PRIMARY KEY, a int, b int, FOREIGN KEY (a, b) REFERENCES pair_p);
INSERT INTO pair_p VALUES (1, 1);
INSERT INTO pair_c VALUES (1, 1, 1), (2, 1, NULL);} ],
	[ 'main', "SELECT rowbranch.drop_branch('f'); SELECT rowbranch.enable('staff'); SELECT rowbranch.enable('pair_p'); SELECT rowbranch.enable('pair_c'); SELECT rowbranch.create_branch('g');" ],
	[ 'g', 'INSERT INTO staff VALUES (4, 3), (3, 2);' ],
	[ 'g', 'INSERT INTO staff VALUES (5, 9);' ],
	[ 'g', 'DELETE FROM staff WHERE id = 3;' ],
	[ 'g', 'DELETE FROM staff WHERE id IN (3, 4);' ],
	[ 'g', 'INSERT INTO pair_c VALUES (3, 1, 2);' ],
	[ 'g', 'INSERT INTO pair_c VALUES (3, 9, NULL);' ],
	[ 'g', 'DELETE FROM pair_p;' ],
	[ 'main', q{CREATE TABLE m_a (id int PRIMARY KEY);
CREATE TABLE m_b (id int PRIMARY KEY, a int REFERENCES m_a (id));
INSERT INTO m_a VALUES (1), (2);
CREATE TABLE m_plain (id int PRIMARY KEY, a int REFERENCES m_a (id));
INSERT INTO m_plain VALUES (1, 2);
SELECT rowbranch.drop_branch('g');
SELECT rowbranch.enable('m_a');
SELECT rowbranch.enable('m_b');
SELECT rowbranch.create_branch('h');} ],
	[ 'h', 'DELETE FROM m_a WHERE id = 1;' ],
	[ 'main', 'INSERT INTO m_b VALUES (1, 1);' ],
	[ 'main', "SELECT rowbranch.merge('h');" ],
	[ 'main', 'UPDATE m_b SET a = 2 WHERE id = 1;' ],
	[ 'main', "SELECT rowbranch.merge('h');" ],
	[ 'main', "INSERT INTO m_a VALUES (3), (4); INSERT INTO pair_p VALUES (2, 2); SELECT rowbranch.create_branch('k');
SELECT rowbranch.create_branch('k2', 'k'); SELECT rowbranch.create_branch('r'); SELECT rowbranch.create_branch('pq');" ],
	[ 'k2', 'INSERT INTO m_b VALUES (6, 3);' ],
	[ 'k', 'DELETE FROM m_a WHERE id = 3;' ],
	[ 'main', "SELECT rowbranch.merge('k2');" ],
	[ 'k2', 'UPDATE m_b SET a = 2 WHERE id = 6;' ],
	[ 'main', "SELECT rowbranch.merge('k2');" ],
	[ 'pq', 'INSERT INTO pair_c VALUES (7, 2, 2);' ],
	[ 'main', 'DELETE FROM pair_p WHERE a = 2;' ],
	[ 'main', "SELECT rowbranch.merge('pq');" ],
	[ 'pq', 'UPDATE pair_c SET b = NULL WHERE id = 7;' ],
	[ 'main', "SELECT rowbranch.merge('pq');" ],
	[ 'r', 'DELETE FROM m_a WHERE id = 4;' ],
	[ 'main', 'SET session_replication_role = replica; INSERT INTO m_plain VALUES (5, 4);' ],
	[ 'main', "SELECT rowbranch.merge('r');" ],
	[ 'main', 'DELETE FROM m_plain WHERE id = 5;' ],
	[ 'main', "SELECT rowbranch.merge('r');" ],
	[ 'main', "SELECT rowbranch.create_branch('em');" ],
	[ 'em', "UPDATE authors SET email = 'c2\@x' WHERE id = 3;" ],
	[ 'main', "INSERT INTO mails VALUES (3, 'c\@x');" ],
	[ 'main', "SELECT rowbranch.merge('em');" ],
	[ 'main', 'DELETE FROM mails WHERE id = 3;' ],
	[ 'main', "SELECT rowbranch.merge('em');" ])
{
	on_branch('rb_fkeys', @$step);
}

my $dump = $node->basedir . '/rb_fkeys.sql';
$node->command_ok([ $node->installed_command('pg_dump'), '-f', $dump, '-d', $node->connstr('rb_fkeys') ], 'pg_dump of rb_fkeys');
$node->command_ok(
	[ $node->installed_command('psql'), '-X', '-q', '-v', 'ON_ERROR_STOP=1', '-o', '/dev/null', '-f', $dump, '-d', $node->connstr('rb_fkeys_copy') ],
	'rb_fkeys restores into rb_fkeys_copy');

is(code('rb_fkeys_copy', 'h', 'INSERT INTO m_b VALUES (2, 9);'), '23503', 'restored copy: a missing key on a branch');
is(on_branch('rb_fkeys_copy', 'h', "INSERT INTO m_b VALUES (2, 2);\nSELECT count(*) FROM m_b;"), '2', 'restored copy: a key the branch sees');
is(code('rb_fkeys_copy', 'h', 'DELETE FROM m_a WHERE id = 2;'), '23503', 'restored copy: deleting a row the branch references');
is(code('rb_fkeys_copy', 'main', 'INSERT INTO m_plain VALUES (2, 9);'), '23503', "restored copy: a plain table's missing key");
is(code('rb_fkeys_copy', 'main', 'DELETE FROM m_a WHERE id = 2;'), '23503', 'restored copy: deleting a row a plain table references');
is(code('rb_fkeys_copy', 'main', 'DELETE FROM pair_p;'), '23503', 'restored copy: deleting a row a pair references');

done_testing();
