use strict;
use warnings FATAL => 'all';
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('dump_restore');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;

my $items = "SELECT id, val FROM items ORDER BY id;";

$node->safe_psql('postgres', "CREATE EXTENSION pg_rowbranch;\n"
	. "CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);\n"
	. "INSERT INTO items VALUES (1, 'a'), (2, 'b'), (3, 'c'), (7, 'h');\n"
	. "SELECT rowbranch.enable('items');");
$node->safe_psql('postgres', "SELECT rowbranch.create_branch('f');");
on('postgres', 'f', "UPDATE items SET val = 'B' WHERE id = 2; DELETE FROM items WHERE id = 3; INSERT INTO items VALUES (4, 'd');");
$node->safe_psql('postgres', "SELECT rowbranch.create_branch('g', 'f');");
$node->stop('immediate');
$node->start;
on('postgres', undef, "UPDATE items SET val = 'A' WHERE id = 1; INSERT INTO items VALUES (5, 'e');");
on('postgres', 'f', "INSERT INTO items VALUES (10, 'f10');");
on('postgres', 'g', "INSERT INTO items VALUES (6, 'g');");

my %expected = (
	main => "1|A\n2|b\n3|c\n5|e\n7|h",
	f => "1|a\n2|B\n4|d\n7|h\n10|f10",
	g => "1|a\n2|B\n4|d\n6|g\n7|h",
);
for my $name ('main', 'f', 'g')
{
	is(on('postgres', $name, $items), $expected{$name}, "$name after a crash and later writes on its parent, before the dump");
}

my $dump = $node->basedir . '/dump.sql';
$node->command_ok([ $node->installed_command('pg_dump'), '-f', $dump, '-d', $node->connstr('postgres') ], 'pg_dump');
$node->command_ok([ $node->installed_command('createdb'), 'copy' ], 'createdb copy');
$node->command_ok([ $node->installed_command('psql'), '-X', '-q', '-v', 'ON_ERROR_STOP=1', '-d', $node->connstr('copy'), '-f', $dump ],
	'restoring the pg_dump output into a new database');

is($node->safe_psql('copy', "SELECT name, coalesce(parent, '-') FROM rowbranch.branches() ORDER BY name;"),
	"f|main\ng|f\nmain|-", 'branch list of the restored database');
for my $name ('main', 'f', 'g')
{
	is(on('copy', $name, $items), $expected{$name}, "$name in the restored database");
}
on('copy', undef, "UPDATE items SET val = 'H' WHERE id = 7; INSERT INTO items VALUES (8, 'new');");
is(on('copy', undef, $items), "1|A\n2|b\n3|c\n5|e\n7|H\n8|new", 'restored main after writes on it');
is(on('copy', 'f', $items), $expected{f}, 'restored f after later writes on main');
is(on('copy', 'g', $items), $expected{g}, 'restored g after later writes on main');
on('copy', 'f', "INSERT INTO items VALUES (9, 'f9'); UPDATE items SET val = 'hf' WHERE id = 7;");
is(on('copy', 'g', $items), $expected{g}, 'restored g after later writes on f');
is(sqlstate('copy', 'f', "INSERT INTO items VALUES (4, 'dup');"), '23505', 'duplicate key on restored f');
$node->safe_psql('copy', "SELECT rowbranch.create_branch('h', 'f');");
is(on('copy', 'h', $items), "1|a\n2|B\n4|d\n7|hf\n9|f9\n10|f10", 'a branch created in the restored database');
$node->safe_psql('copy', "SELECT rowbranch.drop_branch('h'); SELECT rowbranch.drop_branch('g');");
is($node->safe_psql('copy', "SELECT name FROM rowbranch.branches() ORDER BY name;"), "f\nmain", 'restored branch list after dropping');
for my $name ('main', 'f', 'g')
{
	is(on('postgres', $name, $items), $expected{$name}, "$name in the original database after the copy was written to");
}

$node->stop;
done_testing();

sub on
{
	my ($db, $branch, $sql) = @_;
	my $prefix = defined $branch ? "SET rowbranch.branch = '$branch';\n" : '';
	return $node->safe_psql($db, $prefix . $sql);
}

sub sqlstate
{
	my ($db, $branch, $sql) = @_;
	my ($out, $err) = ('', '');
	$node->psql($db, "SET rowbranch.branch = '$branch';\n$sql", stdout => \$out, stderr => \$err,
		extra_params => [ '--variable' => 'VERBOSITY=sqlstate' ]);
	return $err =~ /ERROR:\s+([0-9A-Z]{5})/ ? $1 : 'none';
}
