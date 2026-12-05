use strict;
use warnings FATAL => 'all';
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('recovery');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;

my $on_f = "SET rowbranch.branch = 'f';\n";
my $items = "SELECT id, val FROM items ORDER BY id;";

$node->safe_psql('postgres', "CREATE EXTENSION pg_rowbranch;\n"
	. "CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);\n"
	. "INSERT INTO items VALUES (1, 'a'), (2, 'b');\n"
	. "SELECT rowbranch.enable('items');");
$node->safe_psql('postgres', "SELECT rowbranch.create_branch('f');");
$node->safe_psql('postgres', "${on_f}INSERT INTO items VALUES (3, 'f3'); UPDATE items SET val = 'fb' WHERE id = 2;");
$node->safe_psql('postgres', "DELETE FROM items WHERE id = 1; INSERT INTO items VALUES (4, 'm4');");

my $pending = $node->background_psql('postgres', on_error_stop => 0);
$pending->query_safe("SET rowbranch.branch = 'f'");
$pending->query_safe("BEGIN");
$pending->query_safe("INSERT INTO items VALUES (77, 'uncommitted')");

$node->stop('immediate');
eval { $pending->quit; };
$node->start;

is($node->safe_psql('postgres', "${on_f}${items}"), "1|a\n2|fb\n3|f3", 'f after crash recovery');
is($node->safe_psql('postgres', $items), "2|b\n4|m4", 'main after crash recovery');
$node->safe_psql('postgres', "${on_f}INSERT INTO items VALUES (5, 'after');");
is($node->safe_psql('postgres', "${on_f}${items}"), "1|a\n2|fb\n3|f3\n5|after", 'f accepts writes after recovery');

$node->stop;
done_testing();
