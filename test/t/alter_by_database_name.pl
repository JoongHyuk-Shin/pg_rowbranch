use strict;
use warnings FATAL => 'all';
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;
use IPC::Run;
use Time::HiRes qw(usleep);

my $node = PostgreSQL::Test::Cluster->new('by_database_name');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'\nmax_connections = 100");
$node->start;

my $table = "CREATE TABLE {t} (id int PRIMARY KEY, room int4range, during daterange, who text);\n"
  . "INSERT INTO {t} VALUES (1, '[1,2)', '[2026-01-01,2026-02-01)', 'a'), (2, '[2,3)', '[2026-01-10,2026-02-10)', 'b');";
my $row = "INSERT INTO {t} VALUES (8, '[5,6)', NULL, 'n');";
my $upper = "CREATE OR REPLACE FUNCTION up() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN NEW.who := upper(NEW.who); RETURN NEW; END';";
my $policy = "CREATE POLICY {t}_p ON {t} USING (who <> 'b');";

$node->safe_psql('postgres', 'CREATE ROLE reader');

my @cases = (
	[ 'add_column', '', 'ALTER TABLE {T} ADD COLUMN extra int;', 'SELECT id, extra FROM {t} ORDER BY id;' ],
	[ 'not_null', '', 'ALTER TABLE {T} ALTER COLUMN who SET NOT NULL;', "INSERT INTO {t} VALUES (8, '[5,6)', NULL, NULL);" ],
	[ 'unique_index', '', 'CREATE UNIQUE INDEX {t}_who_u ON {T} (who);', "INSERT INTO {t} VALUES (8, '[5,6)', NULL, 'a');", $row ],
	[ 'index', '', 'CREATE INDEX {t}_who_i ON {T} (who);', 'DROP INDEX {t}_who_i;' ],
	[ 'column_type', '', 'ALTER TABLE {T} ALTER COLUMN who TYPE varchar(3);',
		"INSERT INTO {t} VALUES (8, '[5,6)', NULL, 'long');", $row, 'SELECT id, who FROM {t} ORDER BY id;' ],
	[ 'drop_column', '', 'ALTER TABLE {T} DROP COLUMN who;', 'SELECT * FROM {t} ORDER BY id;' ],
	[ 'generated', '', 'ALTER TABLE {T} ADD COLUMN twice int GENERATED ALWAYS AS (id * 2) STORED;', $row,
		'SELECT id, twice FROM {t} ORDER BY id;' ],
	[ 'owner', '', 'ALTER TABLE {T} OWNER TO reader;', "SELECT relowner::regrole FROM pg_class WHERE oid = '{t}'::regclass;" ],
	[ 'foreign_key', 'CREATE TABLE IF NOT EXISTS refs (id int PRIMARY KEY); INSERT INTO refs VALUES (1), (2), (3) ON CONFLICT DO NOTHING;',
		'ALTER TABLE {T} ADD CONSTRAINT {t}_ref FOREIGN KEY (id) REFERENCES refs (id);', $row,
		"INSERT INTO {t} VALUES (3, '[5,6)', NULL, 'n');" ],
	[ 'referenced', 'CREATE TABLE {t}_kids (k int, parent int);', 'ALTER TABLE {t}_kids ADD FOREIGN KEY (parent) REFERENCES {T} (id);',
		'INSERT INTO {t}_kids VALUES (1, 9);', 'INSERT INTO {t}_kids VALUES (1, 1);' ],
	[ 'like', '', 'CREATE TABLE {t}_copy (LIKE {T} INCLUDING ALL);', "INSERT INTO {t}_copy VALUES (1, NULL, NULL, 'x');",
		'SELECT count(*) FROM {t}_copy;' ],
	[ 'trigger', $upper, 'CREATE TRIGGER {t}_up BEFORE INSERT ON {T} FOR EACH ROW EXECUTE FUNCTION up();', $row,
		'SELECT who FROM {t} WHERE id = 8;' ],
	[ 'drop_trigger', "$upper\nCREATE TRIGGER {t}_up BEFORE INSERT ON {t} FOR EACH ROW EXECUTE FUNCTION up();",
		'DROP TRIGGER {t}_up ON {T};', $row, 'SELECT who FROM {t} WHERE id = 8;' ],
	[ 'policy', '', "CREATE POLICY {t}_p ON {T} USING (who <> 'b');", "ALTER POLICY {t}_p ON {t} USING (who <> 'a');",
		'DROP POLICY {t}_p ON {t};' ],
	[ 'alter_policy', $policy, "ALTER POLICY {t}_p ON {T} USING (who <> 'a');", 'DROP POLICY {t}_p ON {t};' ],
	[ 'drop_policy', $policy, 'DROP POLICY {t}_p ON {T};', 'CREATE POLICY {t}_p ON {t} USING (true);' ],
	[ 'rename_column', '', 'ALTER TABLE {T} RENAME COLUMN who TO buyer;', 'SELECT id, buyer FROM {t} ORDER BY id;' ],
	[ 'rename_table', '', 'ALTER TABLE {T} RENAME TO {t}_new;', 'SELECT count(*) FROM {t}_new;' ],
	[ 'set_schema', 'CREATE SCHEMA IF NOT EXISTS elsewhere;', 'ALTER TABLE {T} SET SCHEMA elsewhere;', 'SELECT count(*) FROM elsewhere.{t};' ],
	[ 'statistics', '', 'CREATE STATISTICS {t}_st ON id, who FROM {T};', 'DROP STATISTICS {t}_st;' ],
	[ 'cluster', '', 'CLUSTER {T} USING {t}_pkey;', 'SELECT count(*) FROM {t};' ],
	[ 'reindex', '', 'REINDEX TABLE {T};', 'SELECT count(*) FROM {t};' ],
	[ 'vacuum', '', 'VACUUM (ANALYZE) {T};', 'SELECT count(*) FROM {t};' ],
	[ 'analyze', '', 'ANALYZE {T} (who);', 'SELECT count(*) FROM {t};' ],
	[ 'truncate', '', 'TRUNCATE {T};', 'SELECT count(*) FROM {t};' ],
	[ 'copy_out', '', 'COPY {T} TO STDOUT;', 'SELECT count(*) FROM {t};' ],
	[ 'copy_in', '', "COPY {T} (id, who) FROM PROGRAM 'echo 9,z' (FORMAT csv);", 'SELECT count(*) FROM {t};' ],
	[ 'comment', '', "COMMENT ON TABLE {T} IS 'goods';", "SELECT obj_description('{t}'::regclass, 'pg_class');" ],
	[ 'comment_column', '', "COMMENT ON COLUMN {T}.who IS 'buyer';", "SELECT col_description('{t}'::regclass, 4);" ],
	[ 'drop_table', '', 'DROP TABLE {T};', "SELECT to_regclass('{t}') IS NULL;" ],
	[ 'other_database', '', 'ALTER TABLE nowhere.public.{t} ADD COLUMN extra int;', 'SELECT count(*) FROM {t};' ],
);

for my $case (@cases)
{
	my ($name, $extra, @statements) = @$case;
	for my $direction ('disable', 'enable')
	{
		beside("${direction}_$name", $name, $direction, $extra, @statements);
	}
}

$node->stop;
done_testing();

sub beside
{
	my ($db, $name, $direction, $extra, @statements) = @_;
	setup($db, $extra, 'shop', 'twin');
	my $want = answers($db, 'twin', @statements);
	if ($direction eq 'disable')
	{
		ask($db, "SELECT rowbranch.enable('shop');");
	}
	else
	{
		my $control = "control_$name";
		setup($control, $extra, 'shop');
		$node->safe_psql($control, "SELECT rowbranch.enable('shop');");
		my $enabled = answers($control, 'shop', @statements) =~ s/\Q$control\E/$db/gr;
		if ($enabled ne $want)
		{
			note("$name: an enabled table answers [$enabled] where a plain table answers [$want], with nothing beside it");
			$want = $enabled;
		}
	}
	$want =~ s/twin/shop/g;
	my $got = race($db, "SELECT rowbranch.$direction('shop');", named($db, 'shop', $statements[0]));
	$got .= ' | ' . ask($db, named($db, 'shop', $_)) for @statements[ 1 .. $#statements ];
	is($got, $want, "$db: `" . named($db, 'shop', $statements[0])
		  . "` beside another session's uncommitted $direction() answers as after its commit");
}

sub setup
{
	my ($db, $extra, @tables) = @_;
	$node->safe_psql('postgres', "CREATE DATABASE $db");
	my $sql = "CREATE EXTENSION pg_rowbranch;\n";
	$sql .= ($table =~ s/\{t\}/$_/gr) . "\n" for @tables;
	$sql .= ($extra =~ s/\{t\}/$_/gr) . "\n" for @tables;
	$node->safe_psql($db, $sql);
}

sub answers
{
	my ($db, $t, @statements) = @_;
	return join(' | ', map { ask($db, named($db, $t, $_)) } @statements);
}

sub named
{
	my ($db, $t, $statement) = @_;
	return $statement =~ s/\{T\}/$db.public.$t/gr =~ s/\{t\}/$t/gr;
}

sub ask
{
	my ($db, $sql) = @_;
	my ($out, $err) = ('', '');
	$node->psql($db, $sql, stdout => \$out, stderr => \$err, on_error_stop => 0,
		extra_params => [ '--variable' => 'VERBOSITY=sqlstate' ]);
	return join("\n", grep { length } $err, $out);
}

sub race
{
	my ($db, $hold, $racer) = @_;
	my $held = '';
	my $holder = IPC::Run::start(
		[ $node->installed_command('psql'), '--no-psqlrc', '--quiet', '--no-align', '--tuples-only',
			'--variable' => 'ON_ERROR_STOP=1', '--dbname' => $node->connstr($db),
			'--command' => "BEGIN; $hold SELECT pg_sleep(4); COMMIT;" ],
		'>&', \$held);
	my $sleeping = "SELECT count(*) FROM pg_stat_activity WHERE wait_event = 'PgSleep' AND datname = current_database();";
	for (my $tries = 0; ask($db, $sleeping) ne '1'; $tries++)
	{
		if ($tries > 300 || !$holder->pumpable)
		{
			$holder->finish;
			die "the other session never reached its sleep: $held";
		}
		usleep(100_000);
	}
	my $answer = ask($db, $racer);
	$holder->finish;
	$answer .= "; the other session failed: $held" if $holder->result;
	return $answer;
}
