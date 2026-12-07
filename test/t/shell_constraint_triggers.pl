use strict;
use warnings FATAL => 'all';
use IPC::Run;
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('constraint_triggers');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;

our $database = 'rb_constraint_triggers';

sub run_psql
{
	my (@args) = @_;
	my $out = '';
	IPC::Run::run([ $node->installed_command('psql'), '-X', '-q', '-At', '-v', 'VERBOSITY=terse', '-d', $node->connstr($database), @args ],
		'<', \undef, '>&', \$out);
	chomp $out;
	return $out;
}

sub on
{
	my ($branch, @args) = @_;
	return run_psql('-c', "SET rowbranch.branch = '$branch'", @args);
}

sub code
{
	my (@args) = @_;
	my ($first) = on(@args, '-v', 'VERBOSITY=sqlstate') =~ /ERROR: *([0-9A-Z]{5})/;
	return $first // '';
}

sub setup
{
	my (@args) = @_;
	my $out = '';
	IPC::Run::run([ $node->installed_command('psql'), '-X', '-q', '-At', '-v', 'ON_ERROR_STOP=1', '-d', $node->connstr($database), @args ],
		'<', \undef, '>&', \$out) or die "setup failed: $out";
}

my $boot = $node->safe_psql('postgres', 'SELECT current_user');
$node->safe_psql('postgres', "CREATE DATABASE rb_constraint_triggers");
$node->safe_psql('postgres', "CREATE DATABASE rb_constraint_triggers_copy");
$node->safe_psql('postgres', "CREATE ROLE rb_ct_writer LOGIN");

setup('-c', 'CREATE EXTENSION pg_rowbranch',
	'-c', 'CREATE TABLE owners (id int PRIMARY KEY)', '-c', 'INSERT INTO owners VALUES (1), (2)',
	'-c', 'CREATE TABLE items (id int PRIMARY KEY, qty int NOT NULL, note text, owner int REFERENCES owners ON DELETE CASCADE)',
	'-c', "INSERT INTO items VALUES (1, 1, 'a', 1), (2, 2, 'b', 2)",
	'-c', q{CREATE FUNCTION tell() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE NOTICE '% % % % old=% new=% sum=% args=% depth=% role=%', TG_NAME, TG_OP, TG_WHEN, TG_LEVEL, CASE WHEN TG_OP <> 'INSERT' THEN OLD.id || '/' || OLD.qty || '/' || length(OLD.note) END, CASE WHEN TG_OP <> 'DELETE' THEN NEW.id || '/' || NEW.qty || '/' || length(NEW.note) END, (SELECT sum(qty) FROM public.items), TG_ARGV, pg_trigger_depth(), current_user; IF TG_OP <> 'DELETE' AND NEW.qty > 100 THEN RAISE EXCEPTION 'too many' USING ERRCODE = 'P0001'; END IF; RETURN NULL; END $$},
	'-c', "CREATE CONSTRAINT TRIGGER early AFTER INSERT OR UPDATE OR DELETE ON items DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION tell('x')",
	'-c', "SELECT rowbranch.enable(t) FROM unnest(ARRAY['owners', 'items']::regclass[]) t",
	'-c', "SELECT rowbranch.create_branch('f')", '-c', 'GRANT ALL ON owners, items TO rb_ct_writer');

is(on('f', '-c', 'BEGIN', '-c', "INSERT INTO items VALUES (3, 3, repeat('x', 300000), 1)", '-c', 'UPDATE items SET qty = 4 WHERE id = 3',
		'-c', "SELECT 'open'", '-c', 'COMMIT'),
	"open\nNOTICE:  early INSERT AFTER ROW old=<NULL> new=3/3/300000 sum=7 args=[0:0]={x} depth=1 role=$boot\n"
	  . "NOTICE:  early UPDATE AFTER ROW old=3/3/300000 new=3/4/300000 sum=7 args=[0:0]={x} depth=1 role=$boot",
	"a deferred trigger gets the rows at COMMIT, large values included, with the branch's table");
is(code('f', '-c', 'BEGIN', '-c', "INSERT INTO items VALUES (4, 400, 'd', 1)", '-c', 'COMMIT') . ' '
	  . on('f', '-c', 'SELECT count(*) FROM items WHERE id = 4'),
	'P0001 0', 'it fails the COMMIT');
is(on('f', '-c', 'BEGIN', '-c', "INSERT INTO items VALUES (5, 5, 'e', 1)", '-c', 'SAVEPOINT s', '-c', "INSERT INTO items VALUES (6, 600, 'f', 1)",
		'-c', 'ROLLBACK TO s', '-c', 'SET CONSTRAINTS early IMMEDIATE', '-c', "SELECT 'before COMMIT'", '-c', 'COMMIT'),
	"NOTICE:  early INSERT AFTER ROW old=<NULL> new=5/5/1 sum=12 args=[0:0]={x} depth=1 role=$boot\nbefore COMMIT",
	'ROLLBACK TO SAVEPOINT drops its events, SET CONSTRAINTS IMMEDIATE fires the others');
is(on('f', '-c', 'BEGIN', '-c', 'DELETE FROM items WHERE id = 5', '-c', "SET rowbranch.branch = ''", '-c', 'COMMIT',
		'-c', "SELECT current_setting('rowbranch.branch') || '/' || count(*) FROM items"),
	"NOTICE:  early DELETE AFTER ROW old=5/5/1 new=<NULL> sum=7 args=[0:0]={x} depth=1 role=$boot\n/2",
	'an event of f fires on f when the session is on main at COMMIT, and leaves the session on main');
is(on('f', '-c', 'BEGIN', '-c', 'SET ROLE rb_ct_writer', '-c', 'UPDATE items SET qty = 5 WHERE id = 3', '-c', 'RESET ROLE', '-c', 'COMMIT'),
	'NOTICE:  early UPDATE AFTER ROW old=3/4/300000 new=3/5/300000 sum=8 args=[0:0]={x} depth=1 role=rb_ct_writer',
	'it runs as the role that wrote, not as the role at COMMIT');
is(on('f', '-U', 'rb_ct_writer', '-c', 'DELETE FROM owners WHERE id = 2'),
	'NOTICE:  early DELETE AFTER ROW old=2/2/1 new=<NULL> sum=6 args=[0:0]={x} depth=1 role=rb_ct_writer',
	"a foreign key's action does not run it as the role that made the extension");

setup('-c', 'CREATE CONSTRAINT TRIGGER late AFTER UPDATE OF qty ON items DEFERRABLE FOR EACH ROW WHEN (OLD.qty < NEW.qty) EXECUTE FUNCTION tell()',
	'-c', 'CREATE CONSTRAINT TRIGGER never AFTER INSERT ON items FOR EACH ROW EXECUTE FUNCTION tell()', '-c', 'ALTER TABLE items DISABLE TRIGGER early');
is(on('main', '-c', 'BEGIN', '-c', 'UPDATE items SET qty = qty + 1', '-c', 'UPDATE items SET qty = qty - 1', '-c', "UPDATE items SET note = 'n'",
		'-c', "SELECT 'open'", '-c', 'COMMIT'),
	"NOTICE:  late UPDATE AFTER ROW old=1/1/1 new=1/2/1 sum=5 args=<NULL> depth=1 role=$boot\n"
	  . "NOTICE:  late UPDATE AFTER ROW old=2/2/1 new=2/3/1 sum=5 args=<NULL> depth=1 role=$boot\nopen",
	'an immediate one fires at the end of the statement, once per row, under its WHEN and UPDATE OF');
is(join("\n", grep { !/CONTEXT/ } split /\n/,
		on('main', '-c', 'BEGIN', '-c', 'SET CONSTRAINTS late DEFERRED', '-c', 'UPDATE items SET qty = 200 WHERE id = 1', '-c', 'UPDATE items SET qty = 1 WHERE id = 1',
			'-c', "SELECT 'open'", '-c', 'COMMIT')),
	"open\nNOTICE:  late UPDATE AFTER ROW old=1/1/1 new=1/200/1 sum=3 args=<NULL> depth=1 role=$boot\nERROR:  too many",
	'SET CONSTRAINTS DEFERRED moves it to COMMIT');
is(code('main', '-c', 'BEGIN', '-c', 'SET CONSTRAINTS never DEFERRED') . ' ' . code('main', '-c', 'BEGIN', '-c', 'SET CONSTRAINTS nope DEFERRED'),
	'42809 42704', 'SET CONSTRAINTS of one that is not deferrable, of an unknown one');
is(code('main', '-c', 'CREATE CONSTRAINT TRIGGER items_pkey AFTER INSERT ON items FOR EACH ROW EXECUTE FUNCTION tell()') . ' '
	  . code('main', '-c', 'CREATE CONSTRAINT TRIGGER late AFTER INSERT ON items FOR EACH ROW EXECUTE FUNCTION tell()') . ' '
	  . code('main', '-c', 'ALTER TABLE items ADD CONSTRAINT late CHECK (qty > 0)'),
	'23505 42710 42710', 'a name a constraint of the table has');
setup('-c', 'ALTER TABLE items ENABLE TRIGGER early');
is(join(' ', map { code('main', '-c', 'BEGIN', '-c', "UPDATE items SET note = 'p' WHERE id = 1", '-c', $_, '-c', 'COMMIT') }
		('ALTER TABLE items ADD COLUMN extra int', 'TRUNCATE items', 'DROP TABLE items', 'ALTER TABLE items DISABLE TRIGGER early',
			"SELECT rowbranch.disable('items')")),
	'55006 55006 55006 55006 RB400', 'statements that change the table while an event is pending');
is(on('main', '-c', 'BEGIN', '-c', "UPDATE items SET note = 'q' WHERE id = 1", '-c', 'DROP TRIGGER early ON items', '-c', 'SELECT note FROM items WHERE id = 1',
		'-c', 'ROLLBACK', '-c', 'SELECT note FROM items WHERE id = 1'),
	"q\nn", 'DROP TRIGGER while an event is pending, as on a table: the event is dropped with it');
my $altered = run_psql('-c', "ALTER TABLE items ADD COLUMN extra text DEFAULT 'e'", '-c', 'ALTER TABLE items ALTER COLUMN note TYPE varchar', '-c', 'ALTER TABLE items DROP COLUMN extra');
is($altered . on('f', '-c', 'BEGIN', '-c', "UPDATE items SET note = 'zz' WHERE id = 1", '-c', "SELECT 'open'", '-c', 'COMMIT'),
	"open\nNOTICE:  early UPDATE AFTER ROW old=1/1/1 new=1/1/2 sum=6 args=[0:0]={x} depth=1 role=$boot",
	'ADD COLUMN, DROP COLUMN and ALTER TYPE keep the trigger and its deferral');
my $renamed = run_psql('-c', 'ALTER TRIGGER early ON items RENAME TO first', '-c', 'ALTER TABLE items RENAME CONSTRAINT late TO late_check');
is($renamed . on('main', '-c', 'BEGIN', '-c', 'SET CONSTRAINTS early IMMEDIATE', '-c', 'SET CONSTRAINTS late_check DEFERRED', '-c', 'UPDATE items SET qty = 2 WHERE id = 1',
		'-c', "SELECT 'open'", '-c', 'COMMIT'),
	"NOTICE:  first UPDATE AFTER ROW old=1/1/1 new=1/2/1 sum=4 args=[0:0]={x} depth=1 role=$boot\nopen\n"
	  . "NOTICE:  late UPDATE AFTER ROW old=1/1/1 new=1/2/1 sum=4 args=<NULL> depth=1 role=$boot",
	"RENAME of the trigger keeps the constraint's name, RENAME CONSTRAINT the trigger's");
is(run_psql('-c', 'SELECT count(*) FROM rowbranch.deferred_triggers'), '0', 'the queue keeps no row');
is(run_psql('-c', "SELECT has_function_privilege('rb_ct_writer', 'rowbranch.fire_deferred_trigger()', 'EXECUTE')",
		'-c', 'CREATE TABLE fake (LIKE rowbranch.deferred_triggers)',
		'-c', 'CREATE TRIGGER x AFTER INSERT ON fake FOR EACH ROW EXECUTE FUNCTION rowbranch.fire_deferred_trigger()',
		'-c', "INSERT INTO fake VALUES (1, 1, 1, 1, '', NULL, NULL)", '-c', 'DROP TABLE fake'),
	"f\nERROR:  rowbranch_fire_queued must be the trigger of rowbranch.deferred_triggers", "nobody else may call the queue's function");

my $dump = $node->basedir . '/rb_constraint_triggers.sql';
$node->command_ok([ $node->installed_command('pg_dump'), '-f', $dump, '-d', $node->connstr($database) ], 'pg_dump of the database');
$node->command_ok([ $node->installed_command('psql'), '-X', '-q', '-v', 'ON_ERROR_STOP=1', '-d', $node->connstr('rb_constraint_triggers_copy'), '-f', $dump ],
	'the dump restores');
{
	local $database = 'rb_constraint_triggers_copy';
	is(on('f', '-c', 'BEGIN', '-c', 'UPDATE items SET qty = 7 WHERE id = 1', '-c', "SELECT 'open'", '-c', 'COMMIT'),
		"NOTICE:  late UPDATE AFTER ROW old=1/1/2 new=1/7/2 sum=12 args=<NULL> depth=1 role=$boot\nopen\n"
		  . "NOTICE:  first UPDATE AFTER ROW old=1/1/2 new=1/7/2 sum=12 args=[0:0]={x} depth=1 role=$boot",
		'a restored dump has the triggers with their deferral');
}

my $dropped = run_psql('-c', 'DROP TRIGGER late ON items', '-c', 'DROP TRIGGER never ON items');
is($dropped . scalar(() = on('f', '-c', 'UPDATE items SET qty = 9 WHERE id = 1') =~ /NOTICE/g) . ' ' . code('main', '-c', 'BEGIN', '-c', 'SET CONSTRAINTS late_check DEFERRED'),
	'1 42704', 'DROP TRIGGER');
run_psql('-c', "SELECT rowbranch.drop_branch('f')", '-c', 'ALTER TABLE items DROP CONSTRAINT items_owner_fkey');
is(code('main', '-c', 'BEGIN', '-c', "UPDATE items SET note = 'p' WHERE id = 1", '-c', "SELECT rowbranch.disable('items')", '-c', 'COMMIT'),
	'55006', 'disable() with an event pending');
run_psql('-c', "SELECT rowbranch.disable('items')");
is(run_psql('-c', 'BEGIN', '-c', "UPDATE items SET note = 'p' WHERE id = 2", '-c', "SELECT 'open'", '-c', 'COMMIT',
		'-c', "SELECT tgname, tgenabled, tgdeferrable, tginitdeferred FROM pg_trigger WHERE tgrelid = 'items'::regclass AND NOT tgisinternal",
		'-c', "SELECT count(*) FROM pg_trigger WHERE tgrelid = 'rowbranch.deferred_triggers'::regclass", '-c', "SELECT count(*) FROM pg_constraint WHERE contype = 't'"),
	"open\nNOTICE:  first UPDATE AFTER ROW old=2/2/1 new=2/2/1 sum=4 args=[0:0]={x} depth=1 role=$boot\nfirst|O|t|t\n0\n1",
	'disable() gives the trigger back');

done_testing();
