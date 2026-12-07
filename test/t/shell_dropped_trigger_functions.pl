use strict;
use warnings FATAL => 'all';
use IPC::Run;
use Time::HiRes qw(usleep);
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('dropped_trigger_functions');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
$node->safe_psql('postgres', 'CREATE DATABASE rb_dropped_functions');
$node->safe_psql('postgres', 'CREATE DATABASE rb_dropped_functions_copy');
$node->safe_psql('postgres', 'CREATE ROLE rb_df_other LOGIN');

our $database = 'rb_dropped_functions';
my $function_body = 'BEGIN INSERT INTO public.seen VALUES (TG_NAME); RETURN NEW; END';

sub psql_command
{
	my (@args) = @_;
	return [ $node->installed_command('psql'), '-X', '-q', '-At', '-v', 'VERBOSITY=terse', '-d', $node->connstr($database), @args ];
}

sub filtered
{
	my ($out) = @_;
	return join('', grep { !/drop cascades to/ } split /(?<=\n)/, $out);
}

sub q_raw
{
	my (@args) = @_;
	my $out = '';
	IPC::Run::run(psql_command(@args), '<', \undef, '>&', \$out);
	return filtered($out);
}

sub stripped
{
	my ($text) = @_;
	$text =~ s/\n+\z//;
	return $text;
}

sub query { return stripped(q_raw(@_)); }

sub on
{
	my ($branch, @args) = @_;
	return query('-c', "SET rowbranch.branch = '$branch'", @args);
}

sub code
{
	my (@args) = @_;
	my $out = on(@args, '-v', 'VERBOSITY=sqlstate');
	return $out =~ /ERROR: *([0-9A-Z]{5})/ ? $1 : '';
}

sub setup
{
	my (@args) = @_;
	my $out = '';
	IPC::Run::run(psql_command('-v', 'ON_ERROR_STOP=1', @args), '<', \undef, '>&', \$out) or die "setup failed: $out";
}

sub kept { return query('-c', "SELECT array_to_string(triggers, ' ') FROM rowbranch.enabled WHERE user_rel = 'shop'::regclass"); }

sub make_function
{
	my ($name) = @_;
	setup('-c', "CREATE FUNCTION $name() RETURNS trigger LANGUAGE plpgsql AS \$\$ $function_body \$\$");
}

sub fired_args
{
	my ($branch) = @_;
	return ('-c', "SET rowbranch.branch = '$branch'", '-c', 'TRUNCATE seen', '-c', "INSERT INTO shop (id, note) VALUES (100, 'n')",
		'-c', 'DELETE FROM shop WHERE id = 100', '-c', "SELECT string_agg(what, ' ' ORDER BY what) FROM seen");
}

sub fired { return query(fired_args($_[0])); }

sub lock_waiters
{
	return $node->safe_psql('postgres', "SELECT count(*) FROM pg_stat_activity WHERE datname = '$database' AND wait_event_type = 'Lock'");
}

sub wait_for_lock_waiters
{
	my ($count) = @_;
	$node->poll_query_until('postgres', "SELECT count(*) >= $count FROM pg_stat_activity WHERE datname = '$database' AND wait_event_type = 'Lock'")
	  or die "timed out waiting for $count sessions to wait on a lock";
}

setup('-c', 'CREATE EXTENSION pg_rowbranch', '-c', 'CREATE TABLE seen (what text)', '-c', 'GRANT ALL ON seen TO PUBLIC', '-c', 'CREATE SCHEMA side');
make_function($_) for ('gone', 'stays', 'side.away');
setup('-c', 'CREATE TABLE shop (id int PRIMARY KEY, note text, qty int)', '-c', "INSERT INTO shop VALUES (1, 'a', 1), (2, 'b', 2)",
	'-c', 'CREATE TRIGGER a_gone BEFORE INSERT ON shop FOR EACH ROW EXECUTE FUNCTION gone()',
	'-c', 'CREATE TRIGGER b_stays BEFORE INSERT ON shop FOR EACH ROW EXECUTE FUNCTION stays()',
	'-c', 'CREATE TRIGGER c_side AFTER INSERT ON shop FOR EACH STATEMENT EXECUTE FUNCTION side.away()',
	'-c', 'CREATE CONSTRAINT TRIGGER d_gone AFTER INSERT ON shop DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION gone()',
	'-c', 'CREATE TABLE other (id int PRIMARY KEY)',
	'-c', "SELECT rowbranch.enable('shop')", '-c', "SELECT rowbranch.enable('other')", '-c', "SELECT rowbranch.create_branch('f')",
	'-c', 'ALTER TABLE shop DISABLE TRIGGER c_side');

is(fired('f'), 'a_gone b_stays d_gone', 'the triggers fire');
is(code('main', '-c', 'DROP FUNCTION gone()') . ' ' . kept(), '2BP01 Oa_gone Ob_stays Dc_side Od_gone', 'without CASCADE the function stays');
is(on('f', '-c', 'BEGIN', '-c', 'DROP FUNCTION gone() CASCADE', '-c', "INSERT INTO shop VALUES (3, 'c', 3)", '-c', 'ROLLBACK') . ' ' . kept(),
	' Oa_gone Ob_stays Dc_side Od_gone', 'a rolled back DROP changes nothing');
is(on('f', '-c', q{DO $$ BEGIN DROP FUNCTION gone() CASCADE; INSERT INTO shop VALUES (3, 'c', 3); RAISE EXCEPTION 'undo'; EXCEPTION WHEN raise_exception THEN NULL; END $$})
	  . ' ' . kept(),
	' Oa_gone Ob_stays Dc_side Od_gone', 'one undone inside a block changes nothing');
is(on('main', '-c', 'BEGIN', '-c', "INSERT INTO shop VALUES (4, 'd', 4)", '-c', 'DROP FUNCTION gone() CASCADE', '-c', "INSERT INTO shop VALUES (5, 'e', 5) RETURNING id",
		'-c', 'COMMIT') . ' ' . kept(),
	'5 Ob_stays Dc_side', 'DROP FUNCTION ... CASCADE drops the triggers, with events of theirs pending, and the same transaction can write');
is(fired('main') . ' ' . fired('f'), 'b_stays b_stays', 'writes go on on both branches');
is(code('main', '-c', 'BEGIN', '-c', 'SET CONSTRAINTS d_gone IMMEDIATE') . ' ' . query('-c', "SELECT count(*) FROM pg_constraint WHERE conname = 'd_gone'"),
	'42704 0', 'its constraint is gone');
is(code('main', '-c', 'DROP SCHEMA side') . ' ' . query('-c', 'DROP SCHEMA side CASCADE') . ' ' . kept(), '2BP01  Ob_stays', 'DROP SCHEMA ... CASCADE drops a disabled one');
is(code('main', '-c', 'ALTER TABLE shop ENABLE TRIGGER c_side'), '42704', 'its name cannot be enabled');
make_function('gone');
is(query('-c', 'CREATE TRIGGER a_gone BEFORE INSERT ON shop FOR EACH ROW EXECUTE FUNCTION gone()',
		'-c', 'CREATE CONSTRAINT TRIGGER d_gone AFTER INSERT ON shop DEFERRABLE FOR EACH ROW EXECUTE FUNCTION gone()') . ' ' . fired('f'),
	' a_gone b_stays d_gone', 'a trigger of the name can be made again');
setup('-c', 'ALTER FUNCTION gone() OWNER TO rb_df_other');
is(code('main', '-U', 'rb_df_other', '-c', 'DROP OWNED BY rb_df_other') . ' ' . query('-U', 'rb_df_other', '-c', 'DROP OWNED BY rb_df_other CASCADE') . ' ' . fired('f'),
	'2BP01  b_stays', 'DROP OWNED by a role that does not own the table');

my $extensions = PostgreSQL::Test::Utils::tempdir();
mkdir "$extensions/extension" or die "mkdir: $!";
PostgreSQL::Test::Utils::append_to_file("$extensions/extension/rb_df_ext.control", "default_version = '1'\n");
PostgreSQL::Test::Utils::append_to_file("$extensions/extension/rb_df_ext--1.sql",
	"CREATE FUNCTION ext_fn() RETURNS trigger LANGUAGE plpgsql AS \$\$ $function_body \$\$;\n");
setup('-c', "SET extension_control_path = '$extensions:\$system'", '-c', 'CREATE EXTENSION rb_df_ext',
	'-c', 'CREATE TRIGGER e_ext BEFORE INSERT ON shop FOR EACH ROW EXECUTE FUNCTION ext_fn()');
is(fired('f') . ' ' . code('main', '-c', 'DROP EXTENSION rb_df_ext') . ' ' . query('-c', 'DROP EXTENSION rb_df_ext CASCADE') . ' ' . fired('f'),
	'b_stays e_ext 2BP01  b_stays', 'DROP EXTENSION ... CASCADE of the extension that owns the function');

make_function('gone');
setup('-c', q{CREATE FUNCTION is_wanted(int) RETURNS boolean LANGUAGE sql IMMUTABLE AS 'SELECT true'},
	'-c', 'CREATE TRIGGER f_when BEFORE INSERT ON shop FOR EACH ROW WHEN (is_wanted(NEW.id)) EXECUTE FUNCTION gone()',
	'-c', 'CREATE TRIGGER g_column BEFORE UPDATE OF qty ON shop FOR EACH ROW EXECUTE FUNCTION gone()');
is(code('main', '-c', 'ALTER TABLE shop DROP COLUMN qty') . ' ' . fired('f') . ' '
	  . query('-c', 'DROP FUNCTION is_wanted(int) CASCADE', '-c', 'ALTER TABLE shop DROP COLUMN qty CASCADE') . ' ' . kept() . ' ' . fired('f'),
	'2BP01 b_stays f_when  Ob_stays b_stays', 'a function of its WHEN and a column of its UPDATE OF take a trigger with them');

setup('-c', 'CREATE TRIGGER a_gone BEFORE INSERT ON shop FOR EACH ROW EXECUTE FUNCTION gone()');
my $dropping = $node->background_psql($database, on_error_stop => 0);
$dropping->query_safe('SET client_min_messages = warning');
$dropping->query_safe('BEGIN');
$dropping->query_safe('DROP FUNCTION gone() CASCADE');
my $writer_out = '';
my $writer = IPC::Run::start(psql_command(fired_args('f')), '<', \undef, '>&', \$writer_out);
wait_for_lock_waiters(1);
$dropping->query_safe('COMMIT');
$writer->finish;
is(stripped(filtered($writer_out)), 'b_stays', 'a writer waits for the DROP and fires what is left');
$dropping->quit;

make_function('gone');
setup('-c', 'CREATE TRIGGER a_gone BEFORE INSERT ON other FOR EACH ROW EXECUTE FUNCTION gone()',
	'-c', 'CREATE TRIGGER a_gone BEFORE INSERT ON shop FOR EACH ROW EXECUTE FUNCTION gone()');
my $holder = $node->background_psql($database, on_error_stop => 0);
$holder->query_safe('BEGIN');
$holder->query_safe('INSERT INTO other VALUES (1)');
my $drop_out = '';
my $drop = IPC::Run::start(psql_command('-c', 'DROP FUNCTION gone() CASCADE'), '<', \undef, '>&', \$drop_out);
wait_for_lock_waiters(1);
my $written_out = '';
my $written = IPC::Run::start(psql_command('-c', "INSERT INTO shop VALUES (7, 'g') RETURNING id"), '<', \undef, '>&', \$written_out);
my $deadline = time + $PostgreSQL::Test::Utils::timeout_default;
while ($written->pumpable && lock_waiters() < 2 && time < $deadline)
{
	$written->pump_nb;
	usleep(100_000);
}
$holder->query_safe('COMMIT');
$drop->finish;
$written->finish;
is(stripped(filtered($written_out)) . stripped(filtered($drop_out)), '7', 'a DROP that waits for its second table and a writer of the first do not deadlock');
$holder->quit;

setup('-c', 'CREATE CONSTRAINT TRIGGER h_late AFTER INSERT ON shop DEFERRABLE FOR EACH ROW EXECUTE FUNCTION stays()',
	'-c', q{CREATE VIEW comments AS SELECT d.description, d.classoid::regclass AS kind FROM pg_description d WHERE d.description LIKE 'df %'});
is(query('-c', q{COMMENT ON TRIGGER b_stays ON shop IS 'df one'}, '-c', q{COMMENT ON TRIGGER h_late ON public.shop IS 'df two'}, '-c', 'SELECT * FROM comments ORDER BY 1'),
	"df one|pg_trigger\ndf two|pg_trigger", 'COMMENT ON TRIGGER');
is(query('-c', q{COMMENT ON CONSTRAINT h_late ON shop IS 'df three'},
		'-c', q{SELECT obj_description(oid, 'pg_constraint') FROM pg_constraint WHERE conrelid = 'shop'::regclass AND conname = 'h_late'}),
	'df three', 'COMMENT ON CONSTRAINT of a constraint trigger');
is(join(' ',
		code('main', '-c', q{COMMENT ON TRIGGER nope ON shop IS 'x'}),
		code('main', '-c', q{COMMENT ON TRIGGER rowbranch_begin ON shop IS 'x'}),
		code('main', '-U', 'rb_df_other', '-c', q{COMMENT ON TRIGGER b_stays ON shop IS 'x'}),
		code('main', '-c', 'BEGIN READ ONLY', '-c', q{COMMENT ON TRIGGER b_stays ON shop IS 'x'}),
		code('main', '-c', 'ALTER TABLE shop ALTER CONSTRAINT h_late NOT DEFERRABLE')),
	'42704 42704 42501 25006 42809',
	'refusals: an unknown trigger, one of the extension\'s, another role\'s table, a read only transaction, ALTER CONSTRAINT of the constraint');

my $renamed = q_raw('-c', 'ALTER TRIGGER b_stays ON shop RENAME TO b_kept', '-c', 'ALTER TABLE shop ADD COLUMN extra int');
my $dump = $node->basedir . '/rb_dropped_functions.sql';
$node->command_ok([ $node->installed_command('pg_dump'), '-f', $dump, '-d', $node->connstr($database) ], 'pg_dump of rb_dropped_functions');
{
	local $database = 'rb_dropped_functions_copy';
	setup('-f', $dump);
	my $restored_comments = q_raw('-c', q{SELECT description FROM comments WHERE kind = 'pg_trigger'::regclass ORDER BY 1}) =~ tr/\n/ /r;
	is(stripped($renamed . $restored_comments . q_raw(fired_args('f'))), 'df one df two b_kept h_late', 'a comment stays through RENAME, ADD COLUMN and a dump');
	is(stripped(q_raw('-c', 'DROP FUNCTION stays() CASCADE') . q_raw('-c', 'SELECT count(*) FROM comments') . q_raw(fired_args('f'))), '0',
		'DROP FUNCTION ... CASCADE on the restored copy');
}
is(query('-c', 'COMMENT ON TRIGGER b_kept ON shop IS NULL', '-c', q{SELECT count(*) FROM comments WHERE description = 'df one'}), '0', 'COMMENT IS NULL takes it away');
is(join("\n", grep { length } split /\n/,
		query('-c', q{SELECT rowbranch.drop_branch('f')}, '-c', q{SELECT rowbranch.disable('shop')}, '-c', 'SELECT * FROM comments ORDER BY 1',
			'-c', q{SELECT rowbranch.enable('shop')},
			'-c', q{SELECT obj_description(oid, 'pg_constraint') FROM pg_constraint WHERE conrelid = 'shop'::regclass AND conname = 'h_late'},
			'-c', q{SELECT count(*) FROM comments WHERE kind = 'pg_trigger'::regclass})),
	"df three|pg_constraint\ndf two|pg_trigger\ndf three\n1", 'disable() keeps the comments, enable() too');
is(query('-c', 'BEGIN', '-c', 'DROP TABLE shop', '-c', 'ROLLBACK', '-c', 'BEGIN', '-c', 'DROP SCHEMA public CASCADE', '-c', 'ROLLBACK',
		'-c', 'DROP EXTENSION pg_rowbranch CASCADE', '-c', 'DROP FUNCTION stays() CASCADE', '-c', q{SELECT 'done'}),
	'done', 'DROP TABLE, and DROP SCHEMA rowbranch, with such triggers');

done_testing();
