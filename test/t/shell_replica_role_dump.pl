use strict;
use warnings FATAL => 'all';
use IPC::Run;
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('replica_role_dump');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;

my $tables = q{CREATE TABLE shop (id int PRIMARY KEY, code int CHECK (code > 0), tag text UNIQUE, note text NOT NULL,
  span int4range, EXCLUDE USING gist (span WITH &&));
INSERT INTO shop SELECT k, k, 't' || k, 'n', int4range(k * 10, k * 10 + 5) FROM generate_series(1, 8) k;
CREATE TABLE kids (id int PRIMARY KEY, pid int REFERENCES shop ON DELETE CASCADE);
INSERT INTO kids SELECT k, k FROM generate_series(1, 8) k;
CREATE TABLE pk (id int PRIMARY KEY, pid int REFERENCES shop);
INSERT INTO pk VALUES (1, 6), (2, 8);
CREATE TRIGGER a_origin AFTER INSERT OR UPDATE OR DELETE ON shop FOR EACH ROW EXECUTE FUNCTION note();
CREATE TRIGGER b_replica BEFORE INSERT OR UPDATE ON shop FOR EACH ROW EXECUTE FUNCTION mark();
CREATE TRIGGER c_always AFTER INSERT ON shop FOR EACH STATEMENT EXECUTE FUNCTION note();
CREATE TRIGGER d_kids AFTER INSERT OR DELETE ON kids FOR EACH ROW EXECUTE FUNCTION note();
ALTER TABLE shop ENABLE REPLICA TRIGGER b_replica;
ALTER TABLE shop ENABLE ALWAYS TRIGGER c_always;};
my $schema = join("\n", grep { !/^INSERT/ } split(/\n/, $tables));
my $seen = q{WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone};

sub psql_args
{
	my ($db, @statements) = @_;
	return ($node->installed_command('psql'), '-X', '-q', '-d', $node->connstr($db), map { ('-c', $_) } @statements);
}

sub q_out
{
	my ($db, @statements) = @_;
	my $out = '';
	IPC::Run::run([ psql_args($db, @statements), '-At', '-v', 'VERBOSITY=sqlstate' ], '<', \undef, '>&', \$out);
	chomp $out;
	return $out;
}

sub setup
{
	my ($db, $label, @statements) = @_;
	$node->command_ok([ psql_args($db, @statements), '-At', '-v', 'VERBOSITY=sqlstate', '-v', 'ON_ERROR_STOP=1', '-o', '/dev/null' ], $label);
}

sub restore_into
{
	my ($db, @extra) = @_;
	$node->safe_psql('postgres', "CREATE DATABASE $db");
	setup($db, "setup of $db", 'CREATE EXTENSION pg_rowbranch', 'CREATE TABLE seen (n serial, what text)',
		q{CREATE FUNCTION note() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
        INSERT INTO seen (what) VALUES (concat_ws(' ', TG_NAME, TG_OP, CASE WHEN TG_LEVEL = 'ROW' THEN coalesce(NEW.id, OLD.id) END));
        RETURN NULL; END $$},
		q{CREATE FUNCTION mark() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN NEW.note := NEW.note || '+r'; RETURN NEW; END $$},
		$schema, @extra);
	my $restored = '';
	IPC::Run::run(
		[ $node->installed_command('pg_dump'), '-Fc', '--data-only', '-t', 'shop', '-t', 'kids', '-t', 'pk', '-d', $node->connstr('rb_replica_role_source') ],
		'|', [ $node->installed_command('pg_restore'), '--data-only', '--disable-triggers', '-d', $node->connstr($db) ],
		'>&', \$restored);
	chomp $restored;
	my $read = q_out($db, $seen, q{SELECT string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id) FROM shop},
		q{SELECT string_agg(id || ':' || pid, ',' ORDER BY id) FROM kids}, q{SELECT string_agg(id || ':' || pid, ',' ORDER BY id) FROM pk},
		q{INSERT INTO shop VALUES (40, 4, 't40', 'n', '[400,401)')}, q{INSERT INTO kids VALUES (61, 97)}, $seen);
	return join("\n", grep { $_ ne '' } $restored, $read);
}

$node->safe_psql('postgres', 'CREATE DATABASE rb_replica_role_source');
setup('rb_replica_role_source', 'setup of rb_replica_role_source',
	q{CREATE FUNCTION note() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RETURN NULL; END $$},
	q{CREATE FUNCTION mark() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RETURN NEW; END $$},
	$tables, 'SET session_replication_role = replica', 'INSERT INTO kids VALUES (60, 98)');

my $enabled = restore_into('rb_replica_role_restored', q{SELECT rowbranch.enable(t) FROM unnest(ARRAY['shop', 'kids']::regclass[]) t},
	q{SELECT rowbranch.create_branch('f')});
my $plain = restore_into('rb_replica_role_plain');
ok($plain ne '' && $plain !~ /could not connect/ && $enabled eq $plain, 'pg_restore --data-only --disable-triggers into enabled tables')
  or diag("enabled:\n$enabled\nplain:\n$plain");
is(q_out('rb_replica_role_restored', 'SELECT count(*) FROM rowbranch.enabled'), '2', 'the restored database has enabled tables');

done_testing();
