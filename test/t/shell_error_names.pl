use strict;
use warnings FATAL => 'all';
use IPC::Run;
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('error_names');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
$node->safe_psql('postgres', 'CREATE DATABASE rb_error_names');

sub psql_args
{
	my (@statements) = @_;
	return ($node->installed_command('psql'), '-X', '-q', '-At', '-d', $node->connstr('rb_error_names'), map { ('-c', $_) } @statements);
}

sub named
{
	my ($input, @statements) = @_;
	my $out = '';
	IPC::Run::run([ psql_args(@statements), '-v', 'VERBOSITY=verbose' ], '<', \$input, '>&', \$out);
	my @kept = grep { /^(ERROR|SCHEMA NAME|TABLE NAME|CONSTRAINT NAME):/ } split(/\n/, $out);
	s/^ERROR: *[0-9A-Z]{5}: /ERROR: /, s/: */: / for @kept;
	return join('|', @kept);
}

$node->command_ok([ psql_args('CREATE EXTENSION pg_rowbranch', 'CREATE SCHEMA a', 'CREATE SCHEMA b',
			'CREATE TABLE a.t (id int PRIMARY KEY, code text CONSTRAINT t_code_key UNIQUE)',
			'CREATE TABLE b.t (id int PRIMARY KEY, code text CONSTRAINT t_code_key UNIQUE, qty int CHECK (qty >= 0))',
			'CREATE TABLE b.kid (id int PRIMARY KEY, parent int REFERENCES b.t DEFERRABLE INITIALLY DEFERRED)',
			'CREATE TABLE b.plain_kid (id int PRIMARY KEY, parent int REFERENCES b.t)',
			'CREATE TABLE b.slot (id int PRIMARY KEY, room int4range, CONSTRAINT slot_room_excl EXCLUDE USING gist (room WITH &&))',
			q{INSERT INTO a.t VALUES (1, 'x')}, q{INSERT INTO b.t VALUES (1, 'x', 1), (2, 'y', 2)}, q{INSERT INTO b.slot VALUES (1, '[7,9)')},
			q{SELECT rowbranch.enable('a.t')}, q{SELECT rowbranch.enable('b.t')}, q{SELECT rowbranch.enable('b.kid')},
			q{SELECT rowbranch.enable('b.slot')}, q{SELECT rowbranch.create_branch('f')}), '-v', 'ON_ERROR_STOP=1', '-o', '/dev/null' ], 'setup');

is(named('', q{INSERT INTO b.t VALUES (3, 'y', 3)}),
	'ERROR: duplicate key value violates unique constraint "t_code_key"|SCHEMA NAME: b|TABLE NAME: t|CONSTRAINT NAME: t_code_key',
	"b.t's unique index, stored as t_code_key1, is named t_code_key when it refuses a value on main");
is(named('', q{INSERT INTO b.t VALUES (1, 'z', 3)}),
	'ERROR: duplicate key value violates unique constraint "t_pkey"|SCHEMA NAME: b|TABLE NAME: t|CONSTRAINT NAME: t_pkey',
	"a primary key violation on b.t names b.t's primary key");
is(named("5\tq\t-1\n", 'COPY b.t FROM STDIN'),
	'ERROR: new row for relation "t" violates check constraint "t_qty_check"|SCHEMA NAME: b|TABLE NAME: t|CONSTRAINT NAME: t_qty_check',
	'COPY FROM that breaks a CHECK names b.t');
is(named('', q{SET rowbranch.branch = 'f'}, 'BEGIN', 'INSERT INTO b.kid VALUES (1, 99)', 'COMMIT'),
	'ERROR: insert or update on table "kid" violates foreign key constraint "kid_parent_fkey"|SCHEMA NAME: b|TABLE NAME: kid|CONSTRAINT NAME: kid_parent_fkey',
	'a deferred key broken on f names b.kid at COMMIT');
is(named('', 'INSERT INTO b.plain_kid VALUES (1, 99)'),
	'ERROR: insert or update on table "plain_kid" violates foreign key constraint "plain_kid_parent_fkey"|SCHEMA NAME: b|TABLE NAME: plain_kid|CONSTRAINT NAME: plain_kid_parent_fkey',
	"a plain table's key to b.t names the plain table");
IPC::Run::run([ psql_args('INSERT INTO b.plain_kid VALUES (2, 2)') ], '<', \undef, '>', '/dev/null', '2>', '/dev/null');
is(named('', 'DELETE FROM b.t WHERE id = 2'),
	'ERROR: update or delete on table "t" violates foreign key constraint "plain_kid_parent_fkey" on table "plain_kid"|SCHEMA NAME: b|TABLE NAME: plain_kid|CONSTRAINT NAME: plain_kid_parent_fkey',
	'deleting a row of b.t that a plain table references names the plain table');
is(named('', q{SET rowbranch.branch = 'f'}, q{INSERT INTO b.slot VALUES (2, '[8,10)')}),
	'ERROR: conflicting key value violates exclusion constraint "slot_room_excl"|SCHEMA NAME: b|TABLE NAME: slot|CONSTRAINT NAME: slot_room_excl',
	'an exclusion constraint refusing an inherited value on f names b.slot');
is(named('', q{INSERT INTO b.t VALUES (6, 'w', 1 / 0)}), 'ERROR: division by zero',
	'an error outside class 23 raised on the storage table keeps its fields');

done_testing();
