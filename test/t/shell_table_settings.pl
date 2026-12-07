use strict;
use warnings FATAL => 'all';
use IPC::Run;
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('table_settings');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
my $database = 'rb_table_settings';
my $place = PostgreSQL::Test::Utils::tempdir();
$node->safe_psql('postgres', "CREATE DATABASE $database");
$node->safe_psql('postgres', 'CREATE ROLE rb_ts_owner LOGIN');
$node->safe_psql('postgres', "CREATE TABLESPACE rb_ts_side LOCATION '$place'");

sub said
{
	my ($options, @commands) = @_;
	my $out = '';
	IPC::Run::run([ $node->installed_command('psql'), '-X', '-q', '-At', @$options, '-d', $node->connstr($database), map({ ('-c', $_) } @commands) ],
		'<', \undef, '>&', \$out);
	$out =~ s/\n+\z//;
	return $out;
}

sub as_owner
{
	my ($statement) = @_;
	my $out = said([ '-v', 'VERBOSITY=sqlstate' ], 'SET ROLE rb_ts_owner', $statement);
	return $out eq '' ? '' : join(' ', split(/\n/, $out)) . ' ';
}

sub compare
{
	my ($statement) = @_;
	(my $enabled = $statement) =~ s/\@/_e/g;
	(my $plain = $statement) =~ s/\@/_p/g;
	is(as_owner($enabled), as_owner($plain), $statement);
}

sub storage
{
	my ($what, $join, $table) = @_;
	return said([], "SELECT string_agg($what, ',' ORDER BY c.oid = e.base_rel) FROM pg_class c JOIN rowbranch.enabled e ON c.oid IN (e.data_rel, e.base_rel) $join WHERE e.user_rel = '$table'::regclass");
}

my $setup = '';
IPC::Run::run([ $node->installed_command('psql'), '-X', '-q', '-At', '-v', 'ON_ERROR_STOP=1', '-d', $node->connstr($database),
		map({ ('-c', $_) } 'CREATE EXTENSION pg_rowbranch', 'GRANT CREATE ON SCHEMA public TO rb_ts_owner', 'SET ROLE rb_ts_owner',
			'CREATE TABLE a_e (id int PRIMARY KEY, v text, u int UNIQUE)', 'CREATE TABLE b_e (id int PRIMARY KEY, a_id int REFERENCES a_e (id), v text)',
			'CREATE TABLE a_p (id int PRIMARY KEY, v text, u int UNIQUE)', 'CREATE TABLE b_p (id int PRIMARY KEY, a_id int REFERENCES a_p (id), v text)',
			q{INSERT INTO a_e SELECT k, 'v' || k, k FROM generate_series(1, 5) k}, q{INSERT INTO a_p SELECT k, 'v' || k, k FROM generate_series(1, 5) k},
			q{INSERT INTO b_e VALUES (1, 1, 'x')}, q{INSERT INTO b_p VALUES (1, 1, 'x')}, 'RESET ROLE',
			q{SELECT rowbranch.enable('a_e'), rowbranch.enable('b_e')}, q{SELECT rowbranch.create_branch('f')}) ],
	'<', \undef, '>&', \$setup) or BAIL_OUT("setup failed: $setup");

compare('ALTER TABLE a@ SET UNLOGGED');
compare('ALTER TABLE b@ SET UNLOGGED');
compare('ALTER TABLE a@ SET UNLOGGED');
is(storage('c.relpersistence', '', 'a_e'), 'u,u', 'SET UNLOGGED makes the data table and the base table unlogged');
compare('ALTER TABLE b@ SET LOGGED');
compare('ALTER TABLE a@ SET LOGGED');
compare('ALTER TABLE b@ ALTER COLUMN v SET STORAGE EXTERNAL, SET LOGGED');
is(storage('c.relpersistence::text || a.attstorage::text', q{JOIN pg_attribute a ON a.attrelid = c.oid AND a.attname = 'v'}, 'b_e'),
	'pe,pe', 'SET LOGGED next to SET STORAGE');
compare('ALTER TABLE a@ ALTER COLUMN rb_seq SET STORAGE PLAIN');
compare('ALTER TABLE a@ ALTER COLUMN rb_branch SET COMPRESSION pglz');
compare('ALTER TABLE a@ ALTER COLUMN rb_dead SET (n_distinct = 2)');
compare('ALTER TABLE a@ SET TABLESPACE rb_ts_side');
said([], 'GRANT CREATE ON TABLESPACE rb_ts_side TO rb_ts_owner');
compare('ALTER TABLE a@ SET TABLESPACE rb_ts_side');
is(storage(q{coalesce(t.spcname, '-')}, 'LEFT JOIN pg_tablespace t ON t.oid = c.reltablespace', 'a_e'),
	'rb_ts_side,rb_ts_side', 'SET TABLESPACE moves the data table and the base table');
compare('ALTER TABLE a@ ADD COLUMN w text, ALTER COLUMN w SET STORAGE EXTERNAL, ALTER COLUMN w SET COMPRESSION pglz');
is(storage('a.attstorage::text || a.attcompression::text', q{JOIN pg_attribute a ON a.attrelid = c.oid AND a.attname = 'w'}, 'a_e'),
	'ep,ep', 'a column added and given storage and compression in one statement');
compare('ALTER TABLE a@ REPLICA IDENTITY FULL');
is(storage('c.relreplident', '', 'a_e'), 'f,d', 'REPLICA IDENTITY is set on the data table');
compare('ALTER TABLE a@ CLUSTER ON a@_pkey');
compare('ALTER TABLE a@ SET TABLESPACE pg_default, SET ACCESS METHOD heap');
is(join(' ', split(/\n/, said([], q{SET rowbranch.branch = 'f'}, q{INSERT INTO a_e VALUES (10, 'ten', 10)}, q{INSERT INTO b_e VALUES (2, 10, 'y')},
				'RESET rowbranch.branch', q{DO $$ BEGIN PERFORM rowbranch.merge('f'); END $$}, 'CLUSTER a_e', 'SELECT count(*), sum(id) FROM a_e',
				q{SELECT string_agg(id || ':' || a_id, ',' ORDER BY id) FROM b_e}))) . ' ',
	'6|25 1:1,2:10 ', 'rows of f and main after the settings, written and merged');
done_testing();
