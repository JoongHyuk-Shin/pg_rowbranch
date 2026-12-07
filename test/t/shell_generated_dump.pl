use strict;
use warnings FATAL => 'all';
use IPC::Run;
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('generated_dump');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
$node->safe_psql('postgres', 'CREATE DATABASE rb_generated');
$node->safe_psql('postgres', 'CREATE DATABASE rb_generated_copy');
$node->safe_psql('rb_generated', q{
CREATE EXTENSION pg_rowbranch;
CREATE TABLE calc (id int PRIMARY KEY, a int NOT NULL, twice int GENERATED ALWAYS AS (a * 2) STORED, next int GENERATED ALWAYS AS (a + 1) VIRTUAL);
INSERT INTO calc (id, a) VALUES (1, 10), (2, 20), (3, 30);
CREATE TABLE tickets (id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY, body text NOT NULL);
INSERT INTO tickets (body) VALUES ('first'), ('second');
CREATE TABLE lots (id int PRIMARY KEY, a int, s int GENERATED ALWAYS AS (a * 2) STORED UNIQUE);
INSERT INTO lots (id, a) SELECT k, k FROM generate_series(1, 9) k;
CREATE TABLE picks (id int PRIMARY KEY, b int, r int GENERATED ALWAYS AS (b / 10) STORED);
INSERT INTO picks (id, b) VALUES (1, 20), (2, 40), (3, 990);
ALTER TABLE picks ADD FOREIGN KEY (r) REFERENCES lots (s) NOT VALID;
SELECT rowbranch.enable(t) FROM unnest(ARRAY['calc', 'tickets', 'lots', 'picks']::regclass[]) t;
SELECT rowbranch.create_branch('f');
SELECT rowbranch.create_branch('k');
DELETE FROM picks WHERE id = 2;
UPDATE lots SET a = 100 WHERE id = 2;
});

my $dump = $node->basedir . '/rb_generated.sql';
$node->command_ok([ $node->installed_command('pg_dump'), '-f', $dump, '-d', $node->connstr('rb_generated') ], 'pg_dump of rb_generated');
$node->command_ok([ $node->installed_command('psql'), '-X', '-q', '-v', 'ON_ERROR_STOP=1', '-o', '/dev/null', '-f', $dump, '-d', $node->connstr('rb_generated_copy') ],
	'rb_generated restores into rb_generated_copy');

sub on_copy
{
	my ($branch, $statement) = @_;
	my $out = '';
	IPC::Run::run([ $node->installed_command('psql'), '-X', '-q', '-At', '-v', 'VERBOSITY=sqlstate', '-c', "SET rowbranch.branch = '$branch'", '-c', $statement,
			'-d', $node->connstr('rb_generated_copy') ], '<', \undef, '>&', \$out);
	chomp $out;
	return $out;
}

is(on_copy('f', 'INSERT INTO calc (id, a) VALUES (99, 9) RETURNING twice, next'), '18|10', 'a restored copy computes generated values');
is(on_copy('k', 'UPDATE lots SET a = 50 WHERE id = 2'), 'ERROR:  23503', 'a restored copy checks a referenced generated column');
is(on_copy('f', q{INSERT INTO tickets (id, body) VALUES (700, 'x')}), 'ERROR:  428C9', 'a restored copy refuses an explicit identity key');

done_testing();
