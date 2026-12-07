use strict;
use warnings FATAL => 'all';
use IPC::Run;
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('dump_restore');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;

sub psql_command
{
	my ($database, @args) = @_;
	return [ $node->installed_command('psql'), '-X', '-q', '-At', '-v', 'ON_ERROR_STOP=1', '-d', $node->connstr($database), @args ];
}

sub q_out
{
	my ($database, @args) = @_;
	my ($out, $err) = ('', '');
	IPC::Run::run(psql_command($database, @args), '<', \undef, '>', \$out, '2>', \$err);
	chomp $out;
	return $out;
}

sub q_merged
{
	my ($database, @args) = @_;
	my $out = '';
	IPC::Run::run(psql_command($database, @args), '<', \undef, '>&', \$out);
	chomp $out;
	return $out;
}

sub setup
{
	my ($database, @args) = @_;
	my $out = '';
	IPC::Run::run(psql_command($database, @args), '<', \undef, '>&', \$out) or die "setup failed: $out";
}

sub fresh
{
	my (@databases) = @_;
	for my $database (@databases)
	{
		$node->safe_psql('postgres', "DROP DATABASE IF EXISTS $database");
		$node->safe_psql('postgres', "CREATE DATABASE $database");
	}
}

sub copied
{
	my ($source, $target) = @_;
	my $dump = $node->basedir . "/$source.sql";
	$node->command_ok([ $node->installed_command('pg_dump'), '-f', $dump, '-d', $node->connstr($source) ], "pg_dump of $source");
	$node->command_ok(psql_command($target, '-o', '/dev/null', '-f', $dump), "$source restores into $target");
}

sub rows_on
{
	my ($branch) = @_;
	return q_out('rb_dump_copy', '-c', "SET rowbranch.branch = '$branch'", '-c', "SELECT string_agg(id || '=' || val, ' ' ORDER BY id) FROM items");
}

sub switched
{
	my ($database) = @_;
	return q_merged($database, '-c', "SET rowbranch.branch = 'f'", '-c', "INSERT INTO pets VALUES (2, 9, 'b') RETURNING val", '-c', 'DELETE FROM owners WHERE id = 1 RETURNING id',
		'-c', "INSERT INTO logs VALUES (1, 'x') RETURNING val", '-c', 'ALTER TABLE pets ADD COLUMN extra int', '-c', 'ALTER TABLE owners ADD COLUMN extra int',
		'-c', "INSERT INTO pets VALUES (3, 8, 'c') RETURNING val", '-c', 'DELETE FROM owners WHERE id = 2 RETURNING id');
}

sub on_f
{
	my ($database, @args) = @_;
	return join(' ', split /\n/, q_merged($database, '-v', 'VERBOSITY=sqlstate', '-c', "SET rowbranch.branch = 'f'", @args));
}

sub deferrable
{
	my ($database) = @_;
	return join("\n",
		on_f($database, '-c', 'BEGIN', '-c', 'INSERT INTO seats VALUES (3, 1, 3) RETURNING id', '-c', 'COMMIT'),
		on_f($database, '-c', 'BEGIN', '-c', 'INSERT INTO seats VALUES (4, 2, 4) RETURNING id', '-c', 'SET CONSTRAINTS seats_a_key IMMEDIATE'),
		on_f($database, '-c', 'BEGIN', '-c', 'INSERT INTO seats VALUES (5, 5, 1) RETURNING id', '-c', 'COMMIT'),
		on_f($database, '-c', "SELECT string_agg(id::text, ' ' ORDER BY id) FROM seats"));
}

sub apart
{
	my ($database) = @_;
	return join("\n",
		on_f($database, '-c', 'BEGIN', '-c', "INSERT INTO rooms VALUES (3, '[2,3)') RETURNING id", '-c', 'COMMIT'),
		on_f($database, '-c', 'BEGIN', '-c', "INSERT INTO rooms VALUES (4, '[12,13)') RETURNING id", '-c', 'SET CONSTRAINTS rooms_apart IMMEDIATE'),
		on_f($database, '-c', 'BEGIN', '-c', 'SET CONSTRAINTS ALL IMMEDIATE', '-c', 'SET CONSTRAINTS rooms_apart DEFERRED',
			'-c', "UPDATE rooms SET r = '[10,20)' WHERE id = 1 RETURNING id", '-c', "UPDATE rooms SET r = '[0,10)' WHERE id = 2", '-c', 'COMMIT',
			'-c', 'BEGIN', '-c', 'SET CONSTRAINTS ALL IMMEDIATE', '-c', 'SET CONSTRAINTS rooms_apart DEFERRED',
			'-c', "UPDATE rooms SET r = '[0,10)' WHERE id = 1 RETURNING id", '-c', "UPDATE rooms SET r = '[10,20)' WHERE id = 2", '-c', 'COMMIT'));
}

sub named
{
	my ($database) = @_;
	return on_f($database, '-c', "INSERT INTO halls VALUES (2, '[2,3)'), (3, '[20,30)'), (4, '[25,26)') ON CONFLICT ON CONSTRAINT halls_apart DO NOTHING RETURNING id");
}

sub all_three
{
	my ($database) = @_;
	return join("\n", deferrable($database), apart($database), named($database));
}

my $late_dump = $node->basedir . '/late.dump';
my $late_list = $node->basedir . '/late.list';

sub list_with_last
{
	my ($pattern) = @_;
	my $listing = '';
	IPC::Run::run([ $node->installed_command('pg_restore'), '-l', $late_dump ], '<', \undef, '>', \$listing) or die 'pg_restore -l failed';
	my (@kept, @held);
	for my $line (split /(?<=\n)/, $listing)
	{
		if ($line =~ $pattern) { push @held, $line } else { push @kept, $line }
	}
	open(my $out, '>', $late_list) or die "could not write $late_list: $!";
	print $out @kept, @held;
	close($out);
}

sub restored_last
{
	my ($pattern, $options) = @_;
	fresh('rb_dump_defer_late');
	list_with_last($pattern);
	{
		local $ENV{PGOPTIONS} = $options // '';
		my $ignored = '';
		IPC::Run::run([ $node->installed_command('pg_restore'), '--exit-on-error', '-L', $late_list, '-d', $node->connstr('rb_dump_defer_late'), $late_dump ],
			'<', \undef, '>&', \$ignored);
	}
	return all_three('rb_dump_defer_late');
}

fresh('rb_dump_source', 'rb_dump_copy');
setup('rb_dump_source', '-c', 'CREATE EXTENSION pg_rowbranch', '-c', 'CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL)',
	'-c', "INSERT INTO items VALUES (1, 'a'), (2, 'b'), (3, 'c')", '-c', "SELECT rowbranch.enable('items')", '-c', "SELECT rowbranch.create_branch('f')");
setup('rb_dump_source', '-c', "SET rowbranch.branch = 'f'", '-c', "UPDATE items SET val = 'B' WHERE id = 2", '-c', 'DELETE FROM items WHERE id = 3',
	'-c', "INSERT INTO items VALUES (4, 'd')");
copied('rb_dump_source', 'rb_dump_copy');
is(q_out('rb_dump_copy', '-c', "SELECT string_agg(concat_ws(' ', tbl, pk, op, old_row, new_row), ' | ' ORDER BY pk::text) FROM rowbranch.diff('f')"),
	'items {"id": 2} update {"id": 2, "val": "b"} {"id": 2, "val": "B"} | items {"id": 3} delete {"id": 3, "val": "c"} | items {"id": 4} insert {"id": 4, "val": "d"}',
	'diff of f in the restored database');

setup('rb_dump_source', '-c', "SELECT rowbranch.create_branch('g', 'f')", '-c', "SELECT rowbranch.merge('f')",
	'-c', "SET rowbranch.branch = 'f'", '-c', "UPDATE items SET val = 'F' WHERE id = 1");
fresh('rb_dump_copy');
copied('rb_dump_source', 'rb_dump_copy');
is(rows_on('g'), '1=a 2=B 4=d', 'a child of a merged branch in the restored database');
my $merged = q_out('rb_dump_copy', '-c', "SELECT rowbranch.merge('f')");
is("$merged | main: " . rows_on('main'), '1 | main: 1=F 2=B 4=d', 'merge in the restored database');
is(q_out('rb_dump_copy', '-c', "INSERT INTO items VALUES (2, 'x') ON CONFLICT ON CONSTRAINT items_pkey DO UPDATE SET val = items.val || '+c' RETURNING id, val"),
	'2|B+c', 'ON CONFLICT ON CONSTRAINT in the restored database');

fresh('rb_dump_switch', 'rb_dump_switch_copy');
setup('rb_dump_switch', '-c', 'CREATE EXTENSION pg_rowbranch',
	'-c', q{CREATE FUNCTION mark() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN NEW.val := NEW.val || '+' || TG_NAME; RETURN NEW; END $$},
	'-c', 'CREATE TABLE owners (id int PRIMARY KEY)', '-c', 'INSERT INTO owners VALUES (1), (2)',
	'-c', 'CREATE TABLE pets (id int PRIMARY KEY, owner int REFERENCES owners, val text)', '-c', "INSERT INTO pets VALUES (1, 1, 'a'), (4, 2, 'd')",
	'-c', 'CREATE TABLE logs (id int PRIMARY KEY, val text)',
	'-c', "SELECT rowbranch.enable(t) FROM unnest(ARRAY['owners', 'pets', 'logs']::regclass[]) t",
	'-c', 'CREATE TRIGGER pet_mark BEFORE INSERT ON pets FOR EACH ROW EXECUTE FUNCTION mark()',
	'-c', 'CREATE TRIGGER log_mark BEFORE INSERT ON logs FOR EACH ROW EXECUTE FUNCTION mark()',
	'-c', 'ALTER TABLE pets DISABLE TRIGGER ALL', '-c', 'ALTER TABLE owners DISABLE TRIGGER ALL',
	'-c', 'ALTER TABLE logs ENABLE ALWAYS TRIGGER log_mark', '-c', 'ALTER TRIGGER log_mark ON logs RENAME TO log_renamed',
	'-c', "SELECT rowbranch.create_branch('f')");
copied('rb_dump_switch', 'rb_dump_switch_copy');
is(switched('rb_dump_switch_copy'), "b\n1\nx+log_renamed\nc\n2",
	'DISABLE TRIGGER ALL, ENABLE ALWAYS TRIGGER and a renamed trigger in the restored database, also after ADD COLUMN');
is(switched('rb_dump_switch'), "b\n1\nx+log_renamed\nc\n2", 'the same writes in the dumped database');

fresh('rb_dump_defer', 'rb_dump_defer_copy');
setup('rb_dump_defer', '-c', 'CREATE EXTENSION pg_rowbranch', '-c', 'CREATE TABLE seats (id int PRIMARY KEY, a int, b int)',
	'-c', 'INSERT INTO seats VALUES (1, 1, 1), (2, 2, 2)', '-c', "SELECT rowbranch.enable('seats')",
	'-c', 'ALTER TABLE seats ADD CONSTRAINT seats_a_key UNIQUE (a) DEFERRABLE INITIALLY DEFERRED',
	'-c', 'ALTER TABLE seats ADD CONSTRAINT seats_b_key UNIQUE (b) DEFERRABLE', '-c', "SELECT rowbranch.create_branch('f')",
	'-c', 'CREATE TABLE rooms (id int PRIMARY KEY, r int4range, CONSTRAINT rooms_apart EXCLUDE USING gist (r WITH &&) DEFERRABLE INITIALLY DEFERRED)',
	'-c', "INSERT INTO rooms VALUES (1, '[0,10)'), (2, '[10,20)')",
	'-c', 'CREATE TABLE halls (id int PRIMARY KEY, r int4range, CONSTRAINT halls_apart EXCLUDE USING gist (r WITH &&))', '-c', "INSERT INTO halls VALUES (1, '[0,10)')");
setup('rb_dump_defer', '-c', "SELECT rowbranch.drop_branch('f')", '-c', "SELECT rowbranch.enable(t) FROM unnest(ARRAY['rooms', 'halls']::regclass[]) t",
	'-c', "SELECT rowbranch.create_branch('f')");
copied('rb_dump_defer', 'rb_dump_defer_copy');
my $deferrable_expected = "3 ERROR:  23505\n4 ERROR:  23505\nERROR:  23505\n1 2";
is(deferrable('rb_dump_defer_copy'), $deferrable_expected,
	'DEFERRABLE unique constraints added after enable() in the restored database: at COMMIT, at SET CONSTRAINTS, at the statement');
is(deferrable('rb_dump_defer'), $deferrable_expected, 'the same statements in the dumped database');

my $apart_expected = "3 ERROR:  23P01\n4 ERROR:  23P01\n1 1";
is(apart('rb_dump_defer_copy'), $apart_expected,
	'a DEFERRABLE exclusion constraint in the restored database: at COMMIT, at SET CONSTRAINTS, deferred by name after ALL IMMEDIATE');
is(apart('rb_dump_defer'), $apart_expected, 'the same statements in the dumped database');
fresh('rb_dump_defer_late');
$node->command_ok([ $node->installed_command('pg_dump'), '-Fc', '-d', $node->connstr('rb_dump_defer'), '-f', $late_dump ], 'pg_dump -Fc of rb_dump_defer');
list_with_last(qr/ CONSTRAINT rowbranch .* (rooms|halls)_apart /);
$node->command_ok([ $node->installed_command('pg_restore'), '-L', $late_list, '-d', $node->connstr('rb_dump_defer_late'), $late_dump ],
	"pg_restore with the exclusion constraints after the tables' triggers");
is(apart('rb_dump_defer_late'), $apart_expected, "the same statements in a database where the constraint was restored after the table's triggers");
is(named('rb_dump_defer_copy'), '3', 'ON CONFLICT ON CONSTRAINT of an exclusion constraint in the restored database');
is(named('rb_dump_defer_late'), '3', "the same statement in a database where the constraint was restored after the table's triggers");

my $all_expected = "$deferrable_expected\n$apart_expected\n3";
is(restored_last(qr/ INDEX rowbranch seats_/), $all_expected,
	'the statements in a database where the indexes of deferrable unique constraints were restored after the triggers');
for my $table ('branch_list', 'enabled', 'index_names', 'foreign_keys')
{
	is(restored_last(qr/ TABLE DATA rowbranch $table /), $all_expected,
		"the statements in a database where the rows of rowbranch.$table were restored after everything else");
}
is(restored_last(qr/ TABLE DATA rowbranch enabled /, '-c session_replication_role=replica'), $all_expected,
	'the rows of rowbranch.enabled restored last by a session that fires replica triggers only');
for my $run (1 .. 6)
{
	fresh('rb_dump_defer_jobs');
	$node->command_ok([ $node->installed_command('pg_restore'), '--exit-on-error', '-j', '6', '-d', $node->connstr('rb_dump_defer_jobs'), $late_dump ],
		"pg_restore by six jobs, run $run");
	is(all_three('rb_dump_defer_jobs'), $all_expected, "the statements in a database restored by six jobs, run $run");
}

done_testing();
