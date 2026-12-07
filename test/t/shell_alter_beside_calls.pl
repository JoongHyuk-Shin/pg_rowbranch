use strict;
use warnings FATAL => 'all';
use IPC::Run;
use Time::HiRes qw(usleep);
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('alter_beside_calls');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
$node->safe_psql('postgres', 'CREATE ROLE reader; CREATE ROLE stranger LOGIN;');

sub psql_command
{
	my ($database, $role, @statements) = @_;
	return [ $node->installed_command('psql'), '-X', '-q', '-A', '-t', '-v', 'VERBOSITY=sqlstate',
		'-d', $node->connstr($database) . (defined $role ? " user=$role" : ''), map { ('-c', $_) } @statements ];
}

sub query
{
	my ($database, @statements) = @_;
	my $out = '';
	IPC::Run::run(psql_command($database, undef, @statements), '<', \undef, '>&', \$out);
	$out =~ s/\n+\z//;
	return $out;
}

sub setup
{
	my ($database, @statements) = @_;
	$node->safe_psql('postgres', "CREATE DATABASE $database");
	$node->safe_psql($database, join("\n", 'CREATE EXTENSION pg_rowbranch;', @statements));
}

sub on_table
{
	my ($text, $table) = @_;
	$text =~ s/\{t\}/$table/g;
	return $text;
}

sub race
{
	my ($database, $hold, $racer, $role) = @_;
	my $holder = $node->background_psql($database, on_error_stop => 0);
	$holder->query_safe('SET client_min_messages = warning');
	$holder->query_safe('BEGIN');
	$holder->query_safe($hold);
	my $out = '';
	my $run = IPC::Run::start(psql_command($database, $role, $racer), '<', \undef, '>&', \$out);
	my $deadline = time + $PostgreSQL::Test::Utils::timeout_default;
	while ($run->pumpable
		&& $node->safe_psql('postgres', "SELECT count(*) = 0 FROM pg_stat_activity WHERE datname = '$database' AND wait_event_type = 'Lock'") eq 't'
		&& time < $deadline)
	{
		$run->pump_nb;
		usleep(20_000);
	}
	my $early = $run->pumpable ? 'no' : 'yes';
	$holder->query_safe('COMMIT');
	$holder->quit;
	$run->finish;
	$out =~ s/\n+\z//;
	return ($out, $early);
}

sub answers
{
	my ($database, $table, @statements) = @_;
	return join(' | ', map { query($database, on_table($_, $table)) } @statements);
}

my $table = q{CREATE TABLE {t} (id int PRIMARY KEY, room int4range, during daterange, who text);
INSERT INTO {t} VALUES (1, '[1,2)', '[2026-01-01,2026-02-01)', 'a'), (2, '[2,3)', '[2026-01-10,2026-02-10)', 'b');};

sub beside
{
	my ($name, $extra, @statements) = @_;
	for my $direction ('disable', 'enable')
	{
		my $database = "${direction}_$name";
		setup($database, on_table($table, 'shop'), on_table($table, 'twin'), on_table($extra, 'shop'), on_table($extra, 'twin'));
		my $want = answers($database, 'twin', @statements);
		if ($direction eq 'disable')
		{
			query($database, q{SELECT rowbranch.enable('shop');});
		}
		else
		{
			setup("control_$name", on_table($table, 'shop'), on_table($extra, 'shop'), q{SELECT rowbranch.enable('shop');});
			my $control = answers("control_$name", 'shop', @statements);
			if ($control ne $want)
			{
				note("$name: an enabled table answers [$control] where a plain table answers [$want], with nothing beside it");
				$want = $control;
			}
		}
		my ($first, @rest) = map { on_table($_, 'shop') } @statements;
		my ($got) = race($database, "SELECT rowbranch.$direction('shop');", $first);
		$got = join(' | ', $got, map { query($database, $_) } @rest);
		is($got, $want, "$database: `$first` beside another session's uncommitted $direction() answers as after its commit");
	}
}

my $row = q{INSERT INTO {t} VALUES (8, '[5,6)', NULL, 'n');};

beside('index', '', 'CREATE INDEX {t}_who_i ON {t} (who);', 'DROP INDEX {t}_who_i;');
beside('unique_index', '', 'CREATE UNIQUE INDEX {t}_who_u ON {t} (who);', q{INSERT INTO {t} VALUES (8, '[5,6)', NULL, 'a');}, $row);
beside('trigger', q{CREATE OR REPLACE FUNCTION up() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN NEW.who := upper(NEW.who); RETURN NEW; END';},
	'CREATE TRIGGER {t}_up BEFORE INSERT ON {t} FOR EACH ROW EXECUTE FUNCTION up();', $row, 'SELECT who FROM {t} WHERE id = 8;');
beside('policy', '', q{CREATE POLICY {t}_p ON {t} USING (who <> 'b');}, q{ALTER POLICY {t}_p ON {t} USING (who <> 'a');}, 'DROP POLICY {t}_p ON {t};');
beside('foreign_key', 'CREATE TABLE IF NOT EXISTS refs (id int PRIMARY KEY); INSERT INTO refs VALUES (1), (2), (3) ON CONFLICT DO NOTHING;',
	'ALTER TABLE {t} ADD CONSTRAINT {t}_ref FOREIGN KEY (id) REFERENCES refs (id);', $row, q{INSERT INTO {t} VALUES (3, '[5,6)', NULL, 'n');});
beside('referenced', 'CREATE TABLE {t}_kids (k int, parent int);', 'ALTER TABLE {t}_kids ADD FOREIGN KEY (parent) REFERENCES {t} (id);',
	'INSERT INTO {t}_kids VALUES (1, 9);', 'INSERT INTO {t}_kids VALUES (1, 1);');
beside('generated', '', 'ALTER TABLE {t} ADD COLUMN twice int GENERATED ALWAYS AS (id * 2) STORED;', $row, 'SELECT id, twice FROM {t} ORDER BY id;');
beside('vacuum', '', 'VACUUM (ANALYZE) {t};', 'SELECT count(*) FROM {t};');
beside('analyze', '', 'ANALYZE {t} (who);', 'SELECT count(*) FROM {t};');
beside('comment', '', q{COMMENT ON TABLE {t} IS 'goods';}, q{SELECT obj_description('{t}'::regclass, 'pg_class');});
beside('comment_column', '', q{COMMENT ON COLUMN {t}.who IS 'buyer';}, q{SELECT col_description('{t}'::regclass, 4);});
beside('rename_column', '', 'ALTER TABLE {t} RENAME COLUMN who TO buyer;', 'SELECT id, buyer FROM {t} ORDER BY id;');
beside('column_type', '', 'ALTER TABLE {t} ALTER COLUMN who TYPE varchar(3);', q{INSERT INTO {t} VALUES (8, '[5,6)', NULL, 'long');}, $row,
	'SELECT id, who FROM {t} ORDER BY id;');
beside('drop_column', '', 'ALTER TABLE {t} DROP COLUMN who;', 'SELECT * FROM {t} ORDER BY id;');
beside('owner', '', 'ALTER TABLE {t} OWNER TO reader;', q{SELECT relowner::regrole FROM pg_class WHERE oid = '{t}'::regclass;});
beside('statistics', '', 'CREATE STATISTICS {t}_st ON id, who FROM {t};', 'DROP STATISTICS {t}_st;');
beside('truncate', '', 'TRUNCATE {t};', 'SELECT count(*) FROM {t};');
beside('copy_out', '', 'COPY {t} TO STDOUT;', 'SELECT count(*) FROM {t};');
beside('reserved_column', '', 'ALTER TABLE {t} ADD COLUMN rb_dead int;', 'SELECT count(*) FROM {t};');

for my $direction ('disable', 'enable')
{
	my $database = "no_rights_$direction";
	setup($database, on_table($table, 'shop'));
	query($database, q{SELECT rowbranch.enable('shop');}) if $direction eq 'disable';
	my ($out, $early) = race($database, "SELECT rowbranch.$direction('shop');", 'ALTER TABLE shop ADD COLUMN extra int;', 'stranger');
	if ($direction eq 'enable')
	{
		is("$out, early: $early", 'ERROR:  42501, early: yes',
			"no_rights_enable: a role without rights on shop gets 42501 before another session's enable() commits, as on a table");
	}
	else
	{
		is($out, 'ERROR:  42501', "no_rights_disable: a role without rights on shop gets 42501 beside another session's disable(), as on a table");
	}
}

done_testing();
