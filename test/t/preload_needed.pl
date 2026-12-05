use strict;
use warnings FATAL => 'all';
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('preload_needed');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;

my $read = "SELECT id, note FROM shop ORDER BY id;";
my $on_f = "SET rowbranch.branch = 'f';\n";

$node->safe_psql('postgres', "CREATE EXTENSION pg_rowbranch;\n"
	. "CREATE TABLE shop (id int PRIMARY KEY, note text);\n"
	. "INSERT INTO shop VALUES (1, 'a'), (2, 'b');\n"
	. "SELECT rowbranch.enable('shop');\n"
	. "SELECT rowbranch.create_branch('f');");
$node->safe_psql('postgres', 'CREATE DATABASE other;');
$node->safe_psql('postgres', "${on_f}UPDATE shop SET note = 'on f' WHERE id = 1;");
is($node->safe_psql('postgres', $read), "1|a\n2|b", 'main before the restart');
is($node->safe_psql('postgres', "${on_f}${read}"), "1|on f\n2|b", 'f before the restart');

$node->append_conf('postgresql.conf', "shared_preload_libraries = ''");
$node->restart;
is($node->safe_psql('postgres', "SELECT current_setting('shared_preload_libraries');"), '', 'the server runs without the library');

my @unloaded = (
	[ 'other', 'CREATE EXTENSION pg_rowbranch;' ],
	[ 'postgres', $read ],
	[ 'postgres', "${on_f}${read}" ],
	[ 'postgres', "INSERT INTO shop VALUES (3, 'c');" ],
	[ 'postgres', "UPDATE shop SET note = 'late' WHERE id = 1;" ],
	[ 'postgres', "${on_f}UPDATE shop SET note = 'late' WHERE id = 2;" ],
	[ 'postgres', 'DELETE FROM shop WHERE id = 2;' ],
);
my $number = 0;
foreach my $case (@unloaded)
{
	my ($database, $sql) = @$case;
	$number++;
	my ($code, $stdout, $stderr) = $node->psql($database, $sql);
	isnt($code, 0, "statement $number in $database fails without the library");
	like($stderr, qr/shared_preload_libraries/, "statement $number in $database names the setting");
}

$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->restart;
is($node->safe_psql('postgres', $read), "1|a\n2|b", 'main once the library is preloaded again');
is($node->safe_psql('postgres', "${on_f}${read}"), "1|on f\n2|b", 'f once the library is preloaded again');

$node->stop;
done_testing();
