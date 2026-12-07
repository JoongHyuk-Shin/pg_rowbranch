use strict;
use warnings FATAL => 'all';
use IPC::Run;
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('row_type_functions_dump');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
$node->safe_psql('postgres', 'CREATE DATABASE rb_row_types');
$node->safe_psql('postgres', 'CREATE DATABASE rb_row_types_copy');

my $objects = q{CREATE TABLE {t} (id int PRIMARY KEY, code int UNIQUE, note text, extra int);
INSERT INTO {t} VALUES (1, 10, 'a', 1), (2, 20, 'b', 2);
CREATE FUNCTION {t}_all() RETURNS SETOF {t} LANGUAGE plpgsql AS $$ BEGIN RETURN QUERY SELECT * FROM {t} ORDER BY id; END $$;
CREATE FUNCTION {t}_label(r {t}) RETURNS text LANGUAGE sql AS $$ SELECT r.id::text || ':' || r.note $$;
CREATE FUNCTION {t}_labels(r {t}[]) RETURNS text LANGUAGE sql AS $$ SELECT string_agg(x.note, ',') FROM unnest(r) x $$;
CREATE FUNCTION {t}_eq(a {t}, b {t}) RETURNS boolean LANGUAGE sql AS $$ SELECT a.id = b.id $$;
CREATE OPERATOR === (LEFTARG = {t}, RIGHTARG = {t}, FUNCTION = {t}_eq);
CREATE FUNCTION {t}_text(r {t}) RETURNS text LANGUAGE sql AS $$ SELECT 'row ' || r.id $$;
CREATE CAST ({t} AS text) WITH FUNCTION {t}_text({t});
CREATE FUNCTION {t}_acc(s text, r {t}) RETURNS text LANGUAGE sql AS $$ SELECT coalesce(s || '+', '') || r.note $$;
CREATE AGGREGATE {t}_notes({t}) (SFUNC = {t}_acc, STYPE = text);
CREATE DOMAIN {t}_d AS {t};
CREATE FUNCTION {t}_dom(r {t}_d) RETURNS int LANGUAGE sql AS $$ SELECT (r).code $$;
CREATE TYPE {t}_pair AS (s {t}, n int);
CREATE FUNCTION {t}_pair_of(r {t}) RETURNS {t}_pair LANGUAGE sql AS $$ SELECT ROW(r, 7)::{t}_pair $$;
CREATE PROCEDURE {t}_proc(r {t}, INOUT t text) LANGUAGE plpgsql AS $$ BEGIN t := r.note; END $$;};
my $calls = q{SELECT {t}_label(s), {t}_labels(ARRAY[s]), s === s, s::text, {t}_dom(s::{t}_d), (({t}_pair_of(s)).s).note FROM {t} s ORDER BY id;
SELECT {t}_notes(s ORDER BY id) FROM {t} s;
SELECT id, note FROM {t}_all();
DO $$ DECLARE r {t}; t text; BEGIN SELECT * INTO r FROM {t} WHERE id = 2; CALL {t}_proc(r, t); PERFORM set_config('rb.proc', t, false); END $$;
SELECT current_setting('rb.proc');};

sub run_psql
{
	my ($db, @statements) = @_;
	my $out = '';
	IPC::Run::run([ $node->installed_command('psql'), '-X', '-q', '-At', '-v', 'ON_ERROR_STOP=1', (map { ('-c', $_) } @statements), '-d', $node->connstr($db) ],
		'<', \undef, '>&', \$out);
	return $out;
}

sub same
{
	my ($what, $db, $branch) = @_;
	is(run_psql($db, "SET rowbranch.branch = '$branch'", $calls =~ s/\{t\}/shop/gr), run_psql($db, $calls =~ s/\{t\}/twin/gr), $what);
}

$node->safe_psql('rb_row_types', 'CREATE EXTENSION pg_rowbranch');
$node->safe_psql('rb_row_types', $objects =~ s/\{t\}/shop/gr);
$node->safe_psql('rb_row_types', $objects =~ s/\{t\}/twin/gr);
$node->safe_psql('rb_row_types', "SELECT rowbranch.enable('shop')");
$node->safe_psql('rb_row_types', "SELECT rowbranch.create_branch('f')");
$node->safe_psql('rb_row_types', "SET rowbranch.branch = 'f'; INSERT INTO shop VALUES (3, 30, 'c', 3);");
$node->safe_psql('rb_row_types', "INSERT INTO twin VALUES (3, 30, 'c', 3)");
$node->safe_psql('rb_row_types', "SELECT rowbranch.merge('f')");
for my $change ('ALTER TABLE {t} ADD COLUMN later int DEFAULT 5', 'ALTER TABLE {t} DROP COLUMN extra', 'ALTER TABLE {t} ALTER COLUMN code TYPE bigint')
{
	$node->safe_psql('rb_row_types', $change =~ s/\{t\}/shop/gr);
	$node->safe_psql('rb_row_types', $change =~ s/\{t\}/twin/gr);
}

my $dump = $node->basedir . '/rb_row_types.sql';
$node->command_ok([ $node->installed_command('pg_dump'), '-f', $dump, '-d', $node->connstr('rb_row_types') ], 'pg_dump of rb_row_types');
$node->command_ok(
	[ $node->installed_command('psql'), '-X', '-q', '-v', 'ON_ERROR_STOP=1', '-o', '/dev/null', '-f', $dump, '-d', $node->connstr('rb_row_types_copy') ],
	'rb_row_types restores into rb_row_types_copy');

same('the calls in a restored copy, on main', 'rb_row_types_copy', 'main');
same('the calls in a restored copy, on f', 'rb_row_types_copy', 'f');
$node->safe_psql('rb_row_types_copy', "SELECT rowbranch.merge('f')");
$node->safe_psql('rb_row_types_copy', "SELECT rowbranch.drop_branch('f')");
$node->safe_psql('rb_row_types_copy', "SELECT rowbranch.disable('shop')");
same('the calls in the restored copy after disable()', 'rb_row_types_copy', 'main');

done_testing();
