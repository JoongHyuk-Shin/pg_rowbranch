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

my $history_file = 'test/sql/shell_deferred_fkeys.sql';
open my $history_fh, '<', $history_file or die "$history_file: $!";
my $history = do { local $/; <$history_fh> };
close $history_fh;
my $teardown = index($history, "\nDROP DATABASE rb_deferred;\n");
die "no DROP DATABASE rb_deferred in $history_file" if $teardown < 0;
my $reconnect = rindex($history, "\n\\c :\"testdb\" :\"boot\"\n", $teardown);
die "no reconnect before the teardown of $history_file" if $reconnect < 0;
my $replay = substr($history, 0, $reconnect + 1);
my $replayed = '';
$node->safe_psql('postgres', 'DROP DATABASE rb_deferred');
IPC::Run::run([ $node->installed_command('psql'), '-X', '-a', '-q', '-d', $node->connstr('postgres') ], '<', \$replay, '>&', \$replayed);
my $expected_file = 'test/expected/shell_deferred_fkeys.out';
open my $expected_fh, '<', $expected_file or die "$expected_file: $!";
my $expected = do { local $/; <$expected_fh> };
close $expected_fh;
my $expected_cut = rindex($expected, "\n\\c :\"testdb\" :\"boot\"\n", index($expected, "\nDROP DATABASE rb_deferred;\n"));
die "no reconnect before the teardown of $expected_file" if $expected_cut < 0;
is($replayed, substr($expected, 0, $expected_cut + 1), "replaying $history_file up to its teardown prints what $expected_file expects");
my $state = q{SELECT concat_ws(' / ',
	(SELECT string_agg(name, ',' ORDER BY name) FROM rowbranch.branch_names),
	(SELECT string_agg(user_rel::text, ',' ORDER BY user_rel::text) FROM rowbranch.enabled),
	(SELECT string_agg(child::text || '.' || name || ':' || deferral::text, ',' ORDER BY child::text, name) FROM rowbranch.foreign_keys))};
my $history_state = $node->safe_psql('rb_deferred', $state);
isnt($history_state, '', "replaying $history_file up to its teardown leaves enabled tables in rb_deferred");
$node->safe_psql('postgres', 'CREATE DATABASE rb_deferred_history');
my $history_dump = $node->basedir . '/rb_deferred_history.sql';
$node->command_ok([ $node->installed_command('pg_dump'), '-f', $history_dump, '-d', $node->connstr('rb_deferred') ],
	"pg_dump of rb_deferred as $history_file left it");
$node->command_ok(
	[ $node->installed_command('psql'), '-X', '-q', '-v', 'ON_ERROR_STOP=1', '-o', '/dev/null', '-f', $history_dump, '-d', $node->connstr('rb_deferred_history') ],
	"rb_deferred as $history_file left it restores into rb_deferred_history");
is($node->safe_psql('rb_deferred_history', $state), $history_state, 'the restored copy has the branches, enabled tables and keys of the original');

done_testing();
