use strict;
use warnings FATAL => 'all';
use IPC::Run;
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('deferred_fkeys_dump');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
$node->safe_psql('postgres', 'CREATE DATABASE rb_deferred');
$node->safe_psql('postgres', 'CREATE DATABASE rb_deferred_copy');
$node->safe_psql('rb_deferred', q{
CREATE EXTENSION pg_rowbranch;
CREATE TABLE authors (id int PRIMARY KEY, name text);
CREATE TABLE books (id int PRIMARY KEY, author_id int CONSTRAINT books_author_fk REFERENCES authors (id) ON DELETE RESTRICT DEFERRABLE INITIALLY DEFERRED);
INSERT INTO authors VALUES (1, 'a1'), (2, 'a2');
INSERT INTO books VALUES (1, 1), (2, 2);
SELECT rowbranch.enable('authors');
SELECT rowbranch.enable('books');
SELECT rowbranch.create_branch('f');
});

my $dump = $node->basedir . '/rb_deferred.sql';
$node->command_ok([ $node->installed_command('pg_dump'), '-f', $dump, '-d', $node->connstr('rb_deferred') ], 'pg_dump of rb_deferred');
$node->command_ok([ $node->installed_command('psql'), '-X', '-q', '-v', 'ON_ERROR_STOP=1', '-o', '/dev/null', '-f', $dump, '-d', $node->connstr('rb_deferred_copy') ],
	'rb_deferred restores into rb_deferred_copy');

sub on_f_copy
{
	my ($script) = @_;
	my $out = '';
	IPC::Run::run([ $node->installed_command('psql'), '-X', '-q', '-At', '-v', 'ON_ERROR_STOP=1', '-v', 'VERBOSITY=sqlstate',
			'-c', "SET rowbranch.branch = 'f'", '-f', '-', '-d', $node->connstr('rb_deferred_copy') ],
		'<', \"$script\n", '>&', \$out);
	return $out =~ tr/\n/ /r;
}

is(on_f_copy('BEGIN; INSERT INTO books VALUES (3, 9) RETURNING id; COMMIT;'), '3 psql:<stdin>:1: ERROR:  23503 ', 'restored copy: an orphan at COMMIT');
is(on_f_copy('BEGIN; INSERT INTO books VALUES (3, 9); SET CONSTRAINTS books_author_fk IMMEDIATE; COMMIT;'), 'psql:<stdin>:1: ERROR:  23503 ',
	"restored copy: SET CONSTRAINTS by the key's name");

done_testing();
