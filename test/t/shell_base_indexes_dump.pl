use strict;
use warnings FATAL => 'all';
use IPC::Run;
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('base_indexes_dump');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
$node->safe_psql('postgres', 'CREATE DATABASE rb_base_indexes');
$node->safe_psql('postgres', 'CREATE DATABASE rb_base_indexes_copy');
$node->safe_psql('rb_base_indexes', q{
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, sku text NOT NULL UNIQUE, email text, slot int, gone boolean NOT NULL DEFAULT false, n int);
CREATE UNIQUE INDEX items_email ON items (lower(email)) NULLS NOT DISTINCT;
CREATE UNIQUE INDEX items_slot ON items (slot) WHERE NOT gone;
CREATE INDEX items_n ON items (n);
INSERT INTO items SELECT k, 's' || k, 'E' || k || '@x', k, false, k FROM generate_series(1, 50) k;
SELECT rowbranch.enable('items');
SELECT rowbranch.create_branch('f');
});
$node->safe_psql('rb_base_indexes', q{UPDATE items SET sku = 'moved' || id, email = 'M' || id || '@x', slot = slot + 1000 WHERE id <= 10});
$node->psql('rb_base_indexes', "SET rowbranch.branch = 'f'; INSERT INTO items (id, sku) VALUES (100, 's3');");
$node->psql('rb_base_indexes', "SET rowbranch.branch = 'f'; INSERT INTO items (id, sku, email) VALUES (101, 'free1', 'e4\@X');");
$node->psql('rb_base_indexes', "SET rowbranch.branch = 'f'; INSERT INTO items (id, sku, slot) VALUES (102, 'free2', 5);");
$node->safe_psql('rb_base_indexes', "SET rowbranch.branch = 'f'; INSERT INTO items (id, sku, slot, gone, n) VALUES (103, 'free3', 5, true, 103);");
$node->safe_psql('rb_base_indexes', "SET rowbranch.branch = 'f'; INSERT INTO items VALUES (104, 'moved3', 'M3\@x', 1003, false, 104);");
$node->safe_psql('rb_base_indexes', q{
CREATE UNIQUE INDEX items_late ON items (n) INCLUDE (gone);
ALTER TABLE items ADD CONSTRAINT items_pair UNIQUE (slot, n);
ALTER TABLE items ADD COLUMN code int UNIQUE;
});
$node->safe_psql('rb_base_indexes', 'UPDATE items SET n = 5000 + id WHERE id = 20');
$node->psql('rb_base_indexes', "SET rowbranch.branch = 'f'; INSERT INTO items (id, sku, n) VALUES (105, 'free5', 20);");
$node->safe_psql('rb_base_indexes', 'ALTER TABLE items RENAME COLUMN sku TO label');
$node->safe_psql('rb_base_indexes', "SET rowbranch.branch = 'main'; ALTER TABLE items ALTER COLUMN code TYPE bigint;");
$node->safe_psql('rb_base_indexes', q{
DROP INDEX items_late;
ALTER TABLE items DROP CONSTRAINT items_pair;
ALTER TABLE items DROP COLUMN code;
ALTER TABLE items DROP COLUMN email;
});
$node->safe_psql('rb_base_indexes', 'BEGIN; DROP INDEX items_slot; ROLLBACK;');
$node->safe_psql('rb_base_indexes', 'DROP INDEX CONCURRENTLY items_slot');
$node->safe_psql('rb_base_indexes', 'CREATE UNIQUE INDEX items_slot ON items (slot) WHERE NOT gone');

my $dump = $node->basedir . '/rb_base_indexes.sql';
$node->command_ok([ $node->installed_command('pg_dump'), '-f', $dump, '-d', $node->connstr('rb_base_indexes') ], 'pg_dump of rb_base_indexes');
$node->command_ok(
	[ $node->installed_command('psql'), '-X', '-q', '-v', 'ON_ERROR_STOP=1', '-o', '/dev/null', '-f', $dump, '-d', $node->connstr('rb_base_indexes_copy') ],
	'rb_base_indexes restores into rb_base_indexes_copy');

my $rows = q{SELECT CASE WHEN i.indrelid = e.data_rel THEN 'data' ELSE 'base' END AS kind,
	CASE WHEN i.indisunique THEN 'unique ' ELSE '' END || rowbranch.index_body(i.indexrelid) AS body
	FROM rowbranch.enabled e JOIN pg_index i ON i.indrelid IN (e.data_rel, e.base_rel) AND NOT i.indisprimary
	WHERE e.user_rel = 'items'::regclass AND (i.indrelid = e.data_rel AND i.indisunique OR i.indrelid = e.base_rel)};
my $bodies = "SELECT coalesce(string_agg(u.kind || ' ' || u.body, ' | ' ORDER BY u.kind, u.body), '-') FROM ($rows) u";

is($node->safe_psql('rb_base_indexes_copy', $bodies), $node->safe_psql('rb_base_indexes', $bodies), 'a restored copy has the same indexes');

my $out = '';
IPC::Run::run([ $node->installed_command('psql'), '-X', '-q', '-At', '-v', 'VERBOSITY=sqlstate', '-c', "SET rowbranch.branch = 'f'",
	'-c', "INSERT INTO items (id, label) VALUES (106, 's4')", '-d', $node->connstr('rb_base_indexes_copy') ],
	'<', \undef, '>&', \$out);
chomp $out;
is($out, 'ERROR:  23505', 'the restored copy refuses on f a value f sees only in base_<n>');

$node->safe_psql('rb_base_indexes_copy', 'DROP INDEX items_slot');
is($node->safe_psql('rb_base_indexes_copy', "SELECT count(*) FROM ($rows) u WHERE strpos(u.kind || ' ' || u.body, 'rb_branch, slot') > 0"),
	'0', 'DROP INDEX in the restored copy takes the copy');

done_testing();
