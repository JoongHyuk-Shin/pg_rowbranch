use strict;
use warnings FATAL => 'all';
use IPC::Run;
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('temporal_keys');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;

sub psql_in
{
	my ($database, @args) = @_;
	my $out = '';
	IPC::Run::run([ $node->installed_command('psql'), '-X', '-q', '-A', '-t', '-v', 'VERBOSITY=sqlstate', '-d', $node->connstr($database), @args ],
		'<', \undef, '>&', \$out);
	chomp $out;
	return $out;
}

sub setup
{
	my ($database, @args) = @_;
	my $out = '';
	IPC::Run::run([ $node->installed_command('psql'), '-X', '-q', '-A', '-t', '-v', 'ON_ERROR_STOP=1', '-d', $node->connstr($database), @args ],
		'<', \undef, '>&', \$out) or die "setup failed: $out";
}

sub restore_errors
{
	my ($database, $file) = @_;
	my $err = '';
	IPC::Run::run([ $node->installed_command('psql'), '-X', '-q', '-A', '-t', '-v', 'VERBOSITY=sqlstate', '-v', 'ON_ERROR_STOP=1', '-d', $node->connstr($database), '-f', $file ],
		'<', \undef, '>', '/dev/null', '2>', \$err);
	chomp $err;
	return $err;
}

sub run_on
{
	my ($database, $branch, $sql) = @_;
	return psql_in($database, '-c', "SET rowbranch.branch = '$branch'", '-c', $sql);
}

sub with_rows
{
	my ($database, $branch, $sql, $table) = @_;
	return join("\n", grep { length } (run_on($database, $branch, $sql), 'rows: ' . run_on($database, $branch, "SELECT count(*) FROM $table;")));
}

sub compare
{
	my ($database, $branch, $sql) = @_;
	my $twin = $branch eq 'f' ? 'fork' : 'twin';
	(my $on_plain = $sql) =~ s/\{t\}/$twin/g;
	(my $on_enabled = $sql) =~ s/\{t\}/shop/g;
	my $plain = with_rows($database, 'main', $on_plain, $twin);
	my $enabled = with_rows($database, $branch, $on_enabled, 'shop');
	if ($plain !~ /rows: [0-9]/)
	{
		fail("$database on $branch: $sql: the plain table gave [$plain]");
		return;
	}
	is($enabled, $plain, "$database on $branch: $sql");
}

sub on_table
{
	my ($text, $table) = @_;
	(my $named = $text) =~ s/\{t\}/$table/g;
	return $named;
}

my $catalog = "SELECT c.relkind, n.nspname, (SELECT string_agg(a.attname || ' ' || a.attnotnull, ', ' ORDER BY a.attnum) FROM pg_attribute a
   WHERE a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped),
  (SELECT string_agg(k.contype || ' ' || replace(k.conname, '{t}', 'T') || ' ' || pg_get_constraintdef(k.oid), '; ' ORDER BY k.conname)
     FROM pg_constraint k WHERE k.conrelid = c.oid)
  FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE c.oid = '{t}'::regclass;";
my @statements = (
	"INSERT INTO {t} VALUES (3, '[1,2)', '[2026-01-15,2026-03-01)', 'x');",
	"INSERT INTO {t} VALUES (4, '[1,2)', '[2026-02-01,2026-03-01)', 'c');",
	"UPDATE {t} SET during = '[2026-01-10,2026-02-10)' WHERE who = 'b';",
	"UPDATE {t} SET during = '[2026-01-20,2026-02-20)' WHERE who = 'a';",
	"INSERT INTO {t} VALUES (5, '[1,2)', '[2026-02-10,2026-03-05)', 'e') ON CONFLICT DO NOTHING;",
	"INSERT INTO {t} VALUES (7, '[1,2)', 'empty', 'm');",
	"INSERT INTO {t} VALUES (8, '[3,4)', NULL, 'n');",
	"UPDATE {t} SET room = '[2,3)' WHERE who = 'a';",
	"SELECT id, room, during, who FROM {t} ORDER BY id;");

my $multi_rows = "INSERT INTO {t} VALUES (1, '[1,2)', '{[2026-01-01,2026-02-01)}', 'a'), (2, '[2,3)', '{[2026-01-01,2026-02-01)}', 'b');";
my $rows = "INSERT INTO {t} VALUES (1, '[1,2)', '[2026-01-01,2026-02-01)', 'a'), (2, '[2,3)', '[2026-01-01,2026-02-01)', 'b');";
my @shapes = (
	"CREATE TABLE {t} (id int, room int4range, during daterange, who text, PRIMARY KEY (room, during WITHOUT OVERLAPS)); $rows",
	"CREATE TABLE {t} (id int PRIMARY KEY, room int4range, during daterange, who text, UNIQUE (room, during WITHOUT OVERLAPS)); $rows",
	"CREATE TABLE {t} (id int PRIMARY KEY, room int4range, during datemultirange, who text, CONSTRAINT {t}_k UNIQUE (room, during WITHOUT OVERLAPS) DEFERRABLE); $multi_rows");
for my $i (0 .. $#shapes)
{
	my $db = "shape$i";
	my $shape = $shapes[$i];
	$node->safe_psql('postgres', "CREATE DATABASE $db");
	setup($db, '-c', 'CREATE EXTENSION pg_rowbranch', '-c', on_table($shape, 'shop'), '-c', on_table($shape, 'twin'));
	my $before = run_on($db, 'main', on_table($catalog, 'shop'));
	is(run_on($db, 'main', "SELECT rowbranch.enable('shop');"), 'ERROR:  RB400', "$db: enable() of a table with a key WITHOUT OVERLAPS");
	is(run_on($db, 'main', on_table($catalog, 'shop')), $before, "$db: the refused table is as it was");
	is(run_on($db, 'main', on_table($catalog, 'shop')), run_on($db, 'main', on_table($catalog, 'twin')), "$db: the refused table is as its twin");
	is(run_on($db, 'main', 'SELECT count(*) FROM rowbranch.enabled;'), '0', "$db: nothing is enabled");
	for my $listed (@statements)
	{
		my $statement = $listed;
		if ($shape =~ /datemultirange/)
		{
			$statement =~ s/'(\[2026[^']*)'/'{$1}'/g;
			$statement =~ s/'empty'/'{}'/;
		}
		compare($db, 'main', $statement);
	}
}

SKIP:
{
	skip 'btree_gist is not installed: a key WITHOUT OVERLAPS with an int column was not run', 3
	  unless psql_in('postgres', '-c', "SELECT count(*) FROM pg_available_extensions WHERE name = 'btree_gist';") eq '1';
	$node->safe_psql('postgres', 'CREATE DATABASE scalar');
	setup('scalar', '-c', 'CREATE EXTENSION pg_rowbranch', '-c', 'CREATE EXTENSION btree_gist',
		'-c', 'CREATE TABLE shop (id int, during daterange, who text, PRIMARY KEY (id, during WITHOUT OVERLAPS))',
		'-c', 'CREATE TABLE twin (id int, during daterange, who text, PRIMARY KEY (id, during WITHOUT OVERLAPS))',
		'-c', 'CREATE TABLE plainkey (id int PRIMARY KEY, during daterange, who text)', '-c', "SELECT rowbranch.enable('plainkey')");
	is(run_on('scalar', 'main', "SELECT rowbranch.enable('shop');"), 'ERROR:  RB400', 'scalar: enable() of a table with a primary key WITHOUT OVERLAPS on an int column');
	is(run_on('scalar', 'main', 'ALTER TABLE plainkey ADD CONSTRAINT plainkey_k UNIQUE (id, during WITHOUT OVERLAPS);'), 'ERROR:  0A000',
		'scalar: ADD CONSTRAINT UNIQUE (id, during WITHOUT OVERLAPS) on an enabled table');
	compare('scalar', 'main', "INSERT INTO {t} VALUES (1, '[2026-01-01,2026-02-01)', 'a'), (1, '[2026-01-15,2026-03-01)', 'b');");
}

$node->safe_psql('postgres', 'CREATE DATABASE later');
my $plain_shape = "CREATE TABLE {t} (id int PRIMARY KEY, room int4range, during daterange, who text); $rows";
setup('later', '-c', 'CREATE EXTENSION pg_rowbranch', '-c', on_table($plain_shape, 'shop'), '-c', on_table($plain_shape, 'twin'), '-c', on_table($plain_shape, 'fork'),
	'-c', 'CREATE TABLE period (id int, room int4range, during daterange, PRIMARY KEY (room, during WITHOUT OVERLAPS))',
	'-c', "SELECT rowbranch.enable('shop')", '-c', "SELECT rowbranch.create_branch('f')");
my $data = run_on('later', 'main', "SELECT data_rel FROM rowbranch.enabled WHERE user_rel = 'shop'::regclass;");
is(run_on('later', 'main', 'SELECT count(*) FROM rowbranch.enabled;'), '1', 'later: shop is enabled');
for my $branch ('main', 'f')
{
	is(run_on('later', $branch, 'ALTER TABLE shop ADD CONSTRAINT shop_k UNIQUE (room, during WITHOUT OVERLAPS);'), 'ERROR:  0A000',
		"later on $branch: ADD CONSTRAINT UNIQUE WITHOUT OVERLAPS");
	is(run_on('later', $branch, 'ALTER TABLE shop ADD PRIMARY KEY (room, during WITHOUT OVERLAPS);'), 'ERROR:  0A000',
		"later on $branch: ADD PRIMARY KEY WITHOUT OVERLAPS");
	is(run_on('later', $branch, 'ALTER TABLE shop ADD COLUMN z int, ADD CONSTRAINT shop_k UNIQUE (room, during WITHOUT OVERLAPS);'), 'ERROR:  0A000',
		"later on $branch: ADD COLUMN and ADD CONSTRAINT UNIQUE WITHOUT OVERLAPS in one statement");
	is(run_on('later', $branch, 'ALTER TABLE shop ADD CONSTRAINT shop_k UNIQUE (room, during WITHOUT OVERLAPS) DEFERRABLE;'), 'ERROR:  0A000',
		"later on $branch: ADD CONSTRAINT UNIQUE WITHOUT OVERLAPS DEFERRABLE");
}
is(run_on('later', 'main', "ALTER TABLE $data ADD CONSTRAINT data_k UNIQUE (room, during WITHOUT OVERLAPS);"), 'ERROR:  0A000',
	'later: ADD CONSTRAINT WITHOUT OVERLAPS on the storage table');
is(run_on('later', 'main', "DO \$\$ BEGIN EXECUTE 'ALTER TABLE $data ADD CONSTRAINT data_k UNIQUE (room, during WITHOUT OVERLAPS)'; END \$\$;"), 'ERROR:  0A000',
	'later: ADD CONSTRAINT WITHOUT OVERLAPS on the storage table from a DO block');
is(run_on('later', 'main', "SELECT count(*) FROM pg_constraint WHERE conperiod AND conrelid IN ('$data'::regclass, 'shop'::regclass);"), '0',
	'later: no key WITHOUT OVERLAPS on the storage table');
for my $branch ('main', 'f')
{
	compare('later', $branch, "INSERT INTO {t} VALUES (3, '[1,2)', '[2026-01-15,2026-03-01)', 'x');");
	compare('later', $branch, 'SELECT id, room, during, who FROM {t} ORDER BY id;');
}
run_on('later', 'main', "SELECT rowbranch.drop_branch('f');");
is(run_on('later', 'main', "SELECT rowbranch.enable('period');"), 'ERROR:  RB400',
	'later: enable() of the plain table with a primary key WITHOUT OVERLAPS beside an enabled table');

$node->safe_psql('postgres', 'CREATE DATABASE copy1');
$node->safe_psql('postgres', 'CREATE DATABASE copy2');
my $dump = $node->basedir . '/later.sql';
$node->command_ok([ $node->installed_command('pg_dump'), '-f', $dump, '-d', $node->connstr('later') ], 'pg_dump of later');
is(restore_errors('copy1', $dump), '', 'pg_dump of the enabled table and the plain table with a key WITHOUT OVERLAPS restores');
is(run_on('copy1', 'main', "SELECT (SELECT string_agg(user_rel::text, ',') FROM rowbranch.enabled), (SELECT relkind FROM pg_class WHERE oid = 'period'::regclass);"),
	'shop|r', 'copy1: shop is enabled and period is plain');
is(run_on('copy1', 'main', "INSERT INTO period VALUES (1, '[1,2)', '[2026-01-01,2026-03-01)'), (2, '[1,2)', '[2026-02-01,2026-04-01)');"), 'ERROR:  23P01',
	'copy1: the key WITHOUT OVERLAPS of period holds');
my $extended = $node->basedir . '/later_extra.sql';
open(my $out, '>', $extended) or die "could not write $extended: $!";
print $out slurp_file($dump), "ALTER TABLE ONLY $data ADD CONSTRAINT data_k UNIQUE (room, during WITHOUT OVERLAPS);\n";
close($out);
(my $refused = restore_errors('copy2', $extended)) =~ s/^.*ERROR:  //s;
is($refused, '0A000', 'a dump that adds a key WITHOUT OVERLAPS to the storage table of an enabled table');
is(run_on('copy2', 'main', "SELECT count(*) FROM pg_constraint WHERE conperiod AND conrelid = '$data'::regclass;"), '0',
	'copy2: no key WITHOUT OVERLAPS on the storage table');

done_testing();
