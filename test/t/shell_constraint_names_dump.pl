use strict;
use warnings FATAL => 'all';
use IPC::Run;
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('constraint_names_dump');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
$node->safe_psql('postgres', 'CREATE DATABASE rb_connames');
$node->safe_psql('postgres', 'CREATE DATABASE rb_connames_copy');

sub on_branch
{
	my ($db, $branch, $script) = @_;
	my $out = '';
	IPC::Run::run([ $node->installed_command('psql'), '-X', '-q', '-At', '-v', 'ON_ERROR_STOP=1', '-v', 'VERBOSITY=terse',
		'-c', "SET rowbranch.branch = '$branch'", '-f', '-', '-d', $node->connstr($db) ],
		'<', \$script, '>&', \$out);
	$out =~ s/^psql:<stdin>:\d+: //mg;
	return $out =~ tr/\n/ /r;
}

$node->safe_psql('rb_connames', q{
CREATE EXTENSION pg_rowbranch;
CREATE TABLE towns (id int PRIMARY KEY, name text);
INSERT INTO towns VALUES (1, 'one'), (2, 'two');
CREATE TABLE teams (id int PRIMARY KEY, during int4range, CONSTRAINT teams_during_excl EXCLUDE USING gist (during WITH &&));
INSERT INTO teams VALUES (1, '[10,15)'), (2, '[20,25)');
CREATE TABLE members (id int PRIMARY KEY, team_id int CONSTRAINT members_team_fk REFERENCES teams, town_id int CONSTRAINT members_town_fk REFERENCES towns, nick text, CONSTRAINT members_id_pos CHECK (id > 0));
INSERT INTO members VALUES (10, 1, 1, 'a'), (20, 2, 2, 'b');
SELECT rowbranch.enable('teams');
SELECT rowbranch.enable('members');
SELECT rowbranch.create_branch('f');
});
for my $step (
	[ 'main', 'ALTER TABLE members RENAME CONSTRAINT members_town_fk TO members_town_key;' ],
	[ 'main', 'DELETE FROM towns WHERE id = 2;' ],
	[ 'f', "INSERT INTO members VALUES (30, 1, 9, 'c');" ],
	[ 'main', 'ALTER TABLE members RENAME CONSTRAINT members_town_fk TO members_town_x;' ],
	[ 'main', 'ALTER TABLE members ALTER CONSTRAINT members_town_key DEFERRABLE;' ],
	[ 'main', 'ALTER TABLE members ALTER CONSTRAINT members_town_key NOT DEFERRABLE;' ],
	[ 'main', 'CREATE TABLE regions (id int PRIMARY KEY); INSERT INTO regions VALUES (1), (2); ALTER TABLE members ADD COLUMN region int;
ALTER TABLE members ADD CONSTRAINT members_region_fk FOREIGN KEY (region) REFERENCES regions;' ],
	[ 'main', 'ALTER TABLE members RENAME CONSTRAINT members_region_fk TO members_region_key;' ],
	[ 'f', 'UPDATE members SET region = 2 WHERE id = 20 RETURNING region;' ],
	[ 'main', 'DELETE FROM regions WHERE id = 2;' ],
	[ 'f', 'UPDATE members SET region = 9 WHERE id = 20;' ],
	[ 'main', 'ALTER TABLE members ALTER CONSTRAINT members_region_key DEFERRABLE INITIALLY DEFERRED;' ],
	[ 'main', 'ALTER TABLE members ALTER CONSTRAINT members_region_key NOT DEFERRABLE;' ],
	[ 'main', 'ALTER TABLE members DROP CONSTRAINT members_region_fk;' ],
	[ 'main', 'ALTER TABLE members DROP CONSTRAINT members_region_key;' ],
	[ 'main', 'DELETE FROM regions WHERE id = 2 RETURNING id;' ],
	[ 'main', "ALTER TABLE members RENAME CONSTRAINT members_team_fk TO members_team_key;\nALTER TABLE members ALTER CONSTRAINT members_team_key DEFERRABLE INITIALLY DEFERRED;" ],
	[ 'f', "BEGIN; INSERT INTO members VALUES (31, 7, 1, 'c'); SELECT 'inserted'; COMMIT;" ],
	[ 'f', "BEGIN; SET CONSTRAINTS members_team_key IMMEDIATE; SELECT 'set'; SET CONSTRAINTS members_team_fk IMMEDIATE; COMMIT;" ],
	[ 'f', "BEGIN; DELETE FROM teams WHERE id = 1; SELECT 'deleted'; INSERT INTO teams VALUES (1, '[10,15)'); COMMIT; SELECT count(*) FROM members WHERE team_id = 1;" ],
	[ 'f', 'ALTER TABLE members ALTER CONSTRAINT members_team_key DEFERRABLE INITIALLY IMMEDIATE;' ],
	[ 'f', "BEGIN; INSERT INTO members VALUES (32, 7, 1, 'c'); SELECT 'not reached'; COMMIT;" ],
	[ 'main', 'ALTER TABLE members ALTER CONSTRAINT members_id_pos DEFERRABLE;' ],
	[ 'main', 'ALTER TABLE members ALTER CONSTRAINT members_pkey NOT DEFERRABLE;' ],
	[ 'main', 'ALTER TABLE teams ALTER CONSTRAINT teams_during_excl DEFERRABLE;' ],
	[ 'main', 'ALTER TABLE members ALTER CONSTRAINT members_team_key NOT ENFORCED;' ],
	[ 'main', 'ALTER TABLE members RENAME CONSTRAINT members_rb_seq_not_null TO members_seq_nn;' ],
	[ 'main', 'ALTER TABLE members ALTER CONSTRAINT members_rb_dead_not_null NO INHERIT;' ],
	[ 'main', "ALTER TABLE members ADD CONSTRAINT members_nick_nn NOT NULL nick;\nALTER TABLE members RENAME CONSTRAINT members_nick_nn TO members_nick_required;\nALTER TABLE members ADD CONSTRAINT members_nick_nn CHECK (nick <> '');" ],
	[ 'f', 'INSERT INTO members VALUES (33, 1, 1, NULL);' ],
	[ 'f', "INSERT INTO members VALUES (34, 1, 1, '');" ],
	[ 'main', 'ALTER TABLE members DROP CONSTRAINT members_nick_required;' ],
	[ 'f', 'INSERT INTO members VALUES (35, 1, 1, NULL) RETURNING id;' ],
	[ 'main', 'ALTER TABLE teams RENAME CONSTRAINT teams_during_excl TO teams_no_overlap;' ],
	[ 'main', 'ALTER TABLE teams RENAME CONSTRAINT teams_no_overlap TO towns;' ],
	[ 'main', "SELECT rowbranch.create_branch('h');" ],
	[ 'h', "INSERT INTO teams VALUES (5, '[12,13)');" ])
{
	on_branch('rb_connames', @$step);
}

my $dump = $node->basedir . '/rb_connames.sql';
$node->command_ok([ $node->installed_command('pg_dump'), '-f', $dump, '-d', $node->connstr('rb_connames') ], 'pg_dump of rb_connames');
$node->command_ok(
	[ $node->installed_command('psql'), '-X', '-q', '-v', 'ON_ERROR_STOP=1', '-o', '/dev/null', '-f', $dump, '-d', $node->connstr('rb_connames_copy') ],
	'rb_connames restores into rb_connames_copy');

is(on_branch('rb_connames_copy', 'h', "INSERT INTO teams VALUES (5, '[12,13)');"),
	'ERROR:  conflicting key value violates exclusion constraint "teams_no_overlap" ',
	'a restored dump refuses an overlap on h under the new name');
is(on_branch('rb_connames_copy', 'f', "INSERT INTO members VALUES (36, 7, 1, 'c');")
	. on_branch('rb_connames_copy', 'f', "BEGIN; SET CONSTRAINTS members_team_key DEFERRED; INSERT INTO members VALUES (36, 7, 1, 'c'); SELECT 'inserted'; COMMIT;"),
	'ERROR:  insert or update on table "members" violates foreign key constraint "members_team_key" inserted ERROR:  insert or update on table "members" violates foreign key constraint "members_team_key" ',
	'a restored dump keeps the renamed key DEFERRABLE INITIALLY IMMEDIATE');
is(on_branch('rb_connames_copy', 'main', 'DELETE FROM towns WHERE id = 2;'),
	'ERROR:  update or delete on table "towns" violates foreign key constraint "members_town_key" on table "members" ',
	'a restored dump names the renamed key to a table that is not branched');

done_testing();
