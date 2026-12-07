use strict;
use warnings FATAL => 'all';
use IPC::Run;
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('deferred_plain_child_dump');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
$node->safe_psql('postgres', 'CREATE DATABASE rb_deferred_plain');
$node->safe_psql('postgres', 'CREATE DATABASE rb_deferred_plain_copy');
$node->safe_psql('rb_deferred_plain', q{
CREATE EXTENSION pg_rowbranch;
CREATE TABLE s (id int PRIMARY KEY, qty int);
INSERT INTO s SELECT k, 5 FROM generate_series(1, 300) k;
CREATE TABLE s_kids (id int PRIMARY KEY, pid int REFERENCES s DEFERRABLE INITIALLY DEFERRED);
INSERT INTO s_kids SELECT k, k FROM generate_series(1, 300) k;
CREATE TABLE s_strict (id int PRIMARY KEY, pid int REFERENCES s ON DELETE RESTRICT DEFERRABLE INITIALLY DEFERRED);
INSERT INTO s_strict SELECT k, k FROM generate_series(291, 300) k;
SELECT rowbranch.enable('s');
CREATE FUNCTION kids_noop() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN RETURN NULL; END';
CREATE CONSTRAINT TRIGGER kids_watch AFTER INSERT ON s_kids DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION kids_noop();
});

my $dump = $node->basedir . '/rb_deferred_plain.sql';
$node->command_ok([ $node->installed_command('pg_dump'), '-f', $dump, '-d', $node->connstr('rb_deferred_plain') ], 'pg_dump of rb_deferred_plain');
$node->command_ok(
	[ $node->installed_command('psql'), '-X', '-q', '-v', 'ON_ERROR_STOP=1', '-o', '/dev/null', '-f', $dump, '-d', $node->connstr('rb_deferred_plain_copy') ],
	'rb_deferred_plain restores into rb_deferred_plain_copy');

sub in_copy
{
	my ($statement) = @_;
	my $out = '';
	IPC::Run::run([ $node->installed_command('psql'), '-X', '-q', '-At', '-v', 'VERBOSITY=sqlstate', '-c', $statement, '-d', $node->connstr('rb_deferred_plain_copy') ],
		'<', \undef, '>&', \$out);
	chomp $out;
	return $out =~ tr/\n/ /r;
}

is(in_copy(q{SELECT string_agg(c.conname || ':' || c.condeferred, ',' ORDER BY c.conname) FROM pg_constraint c
	WHERE c.conrelid IN ('s_kids'::regclass, 's_strict'::regclass) AND c.contype = 't'}),
	'kids_watch:true,s_kids_pid_fkey:true,s_strict_pid_fkey:true', "the restored copy has the key's constraint on its referencing table");
is(in_copy('BEGIN; DELETE FROM s WHERE id = 60 RETURNING id; DELETE FROM s_kids WHERE id = 60 RETURNING id; COMMIT;'), '60 60',
	'in the copy, a delete of a referenced row and of its referencing row commits');
is(in_copy('BEGIN; DELETE FROM s WHERE id = 61 RETURNING id; COMMIT;'), '61 ERROR:  23503',
	'in the copy, a delete of a referenced row whose referencing row stays: 23503 at COMMIT');

done_testing();
