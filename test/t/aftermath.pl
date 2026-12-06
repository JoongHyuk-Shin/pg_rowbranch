use strict;
use warnings FATAL => 'all';
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('aftermath');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;

my $on_f = "SET rowbranch.branch = 'f';\n";
my $on_g = "SET rowbranch.branch = 'g';\n";
my $items = "SELECT id, val FROM items ORDER BY id;";
my $state_sql = "SELECT 'main', id, val FROM items ORDER BY id;\n"
	. "${on_f}SELECT 'f', id, val FROM items ORDER BY id;\n"
	. "${on_g}SELECT 'g', id, val FROM items ORDER BY id;\n"
	. "RESET rowbranch.branch;\n"
	. "SELECT 'diff f', jsonb_build_array(pk, op, old_row, new_row) FROM rowbranch.diff('f') ORDER BY (pk ->> 'id')::int;\n"
	. "SELECT 'conflicts f', jsonb_build_array(pk, base_row, branch_row, parent_row) FROM rowbranch.conflicts('f') ORDER BY (pk ->> 'id')::int;\n"
	. "SELECT 'diff g', jsonb_build_array(pk, op, old_row, new_row) FROM rowbranch.diff('g') ORDER BY (pk ->> 'id')::int;\n"
	. "SELECT 'conflicts g', jsonb_build_array(pk, base_row, branch_row, parent_row) FROM rowbranch.conflicts('g') ORDER BY (pk ->> 'id')::int;\n"
	. "SELECT 'branch', name, coalesce(parent, '-') FROM rowbranch.branches() ORDER BY name;";

my %rows = (
	main => [ [ 1, 'a' ], [ 2, 'b' ], [ 3, 'C' ], [ 4, 'd' ] ],
	f => [ [ 1, 'a' ], [ 2, 'B' ], [ 4, 'd' ], [ 5, 'e' ] ],
	g => [ [ 1, 'a' ], [ 2, 'b' ], [ 3, 'c' ], [ 4, 'd' ], [ 8, 'g8' ] ]);
my @f_diff = (
	'[{"id": 2}, "update", {"id": 2, "val": "b"}, {"id": 2, "val": "B"}]',
	'[{"id": 3}, "delete", {"id": 3, "val": "c"}, null]',
	'[{"id": 5}, "insert", null, {"id": 5, "val": "e"}]');
my @f_conflicts = ('[{"id": 3}, {"id": 3, "val": "c"}, null, {"id": 3, "val": "C"}]');
my @g_diff = ('[{"id": 8}, "insert", null, {"id": 8, "val": "g8"}]');

sub expected_state
{
	my @lines;
	for my $branch ('main', 'f', 'g')
	{
		push @lines, map { "$branch|$_->[0]|$_->[1]" } @{ $rows{$branch} };
	}
	push @lines, map { "diff f|$_" } @f_diff;
	push @lines, map { "conflicts f|$_" } @f_conflicts;
	push @lines, map { "diff g|$_" } @g_diff;
	push @lines, 'branch|f|main', 'branch|g|main', 'branch|main|-';
	return join("\n", @lines);
}

sub unchanged
{
	my ($when) = @_;
	is($node->safe_psql('postgres', $state_sql), expected_state(), "rows, diffs, conflicts and branches $when");
}

$node->safe_psql('postgres', "CREATE EXTENSION pg_rowbranch;\n"
	. "CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);\n"
	. "INSERT INTO items VALUES (1, 'a'), (2, 'b'), (3, 'c'), (4, 'd');\n"
	. "SELECT rowbranch.enable('items');");
$node->safe_psql('postgres', "SELECT rowbranch.create_branch('f'); SELECT rowbranch.create_branch('g');");
$node->safe_psql('postgres', "${on_f}UPDATE items SET val = 'B' WHERE id = 2; DELETE FROM items WHERE id = 3; INSERT INTO items VALUES (5, 'e');");
$node->safe_psql('postgres', "${on_g}INSERT INTO items VALUES (8, 'g8');");
$node->safe_psql('postgres', "UPDATE items SET val = 'C' WHERE id = 3;");

unchanged('before anything is rolled back');
$node->safe_psql('postgres', "BEGIN; SELECT rowbranch.create_branch('tmp'); SET LOCAL rowbranch.branch = 'tmp'; INSERT INTO items VALUES (50, 'tmp'); "
	. "SELECT rowbranch.create_branch('tmp2', 'tmp'); ROLLBACK;");
unchanged('after a rolled back create_branch');
$node->safe_psql('postgres', "BEGIN; SELECT rowbranch.drop_branch('f'); SELECT rowbranch.drop_branch('g'); ROLLBACK;");
unchanged('after a rolled back drop_branch');
is($node->safe_psql('postgres', "BEGIN; SELECT rowbranch.merge('g'); SELECT count(*) FROM items; ROLLBACK;"), "1\n5",
	"merge count and main's row count inside a transaction that is then rolled back");
unchanged('after a rolled back merge');
$node->safe_psql('postgres', "BEGIN; INSERT INTO items VALUES (60, 'kept'); SAVEPOINT s; SELECT rowbranch.merge('g'); "
	. "SELECT rowbranch.create_branch('tmp'); ROLLBACK TO SAVEPOINT s; COMMIT;");
push @{ $rows{main} }, [ 60, 'kept' ];
unchanged('after a merge and a create_branch undone by a savepoint');
my ($ret, $stdout, $stderr) = $node->psql('postgres',
	"\\set VERBOSITY sqlstate\nBEGIN; INSERT INTO items VALUES (61, 'lost'); SELECT rowbranch.merge('f'); COMMIT;");
like($stderr, qr/ERROR:  RB409/, 'a merge of f with a conflict fails with RB409');
unchanged('after a transaction that failed on a conflicting merge');

my $pending_write = $node->background_psql('postgres', on_error_stop => 0);
$pending_write->query_safe("SET rowbranch.branch = 'f'");
$pending_write->query_safe("BEGIN");
$pending_write->query_safe("INSERT INTO items VALUES (77, 'uncommitted')");
$pending_write->query_safe("UPDATE items SET val = 'lost' WHERE id = 2");
$pending_write->query_safe("DELETE FROM items WHERE id = 4");
my $pending_merge = $node->background_psql('postgres', on_error_stop => 0);
$pending_merge->query_safe("BEGIN");
$pending_merge->query_safe("SELECT rowbranch.merge('g')");
my $pending_create = $node->background_psql('postgres', on_error_stop => 0);
$pending_create->query_safe("BEGIN");
$pending_create->query_safe("SELECT rowbranch.create_branch('h', 'g')");

$node->stop('immediate');
eval { $pending_write->quit; };
eval { $pending_merge->quit; };
eval { $pending_create->quit; };
$node->start;

unchanged('after a crash with an uncommitted write, merge and create_branch in flight');
$node->safe_psql('postgres', "UPDATE items SET val = 'A' WHERE id = 1; INSERT INTO items VALUES (6, 'm6'); DELETE FROM items WHERE id = 4;");
$rows{main} = [ [ 1, 'A' ], [ 2, 'b' ], [ 3, 'C' ], [ 6, 'm6' ], [ 60, 'kept' ] ];
unchanged('after main wrote to rows that f and g inherit, following the crash');
$node->safe_psql('postgres', "${on_f}INSERT INTO items VALUES (3, 'C');");
is($node->safe_psql('postgres', "SELECT rowbranch.merge('f');"), "3", 'rows applied by merging f after the crash');
my $merged = "1|A\n2|B\n3|C\n5|e\n6|m6\n60|kept";
is($node->safe_psql('postgres', $items), $merged, 'main after merging f');
is($node->safe_psql('postgres', "${on_f}${items}"), $merged, 'f after its merge');
is($node->safe_psql('postgres', "SELECT count(*) FROM rowbranch.diff('f'); SELECT count(*) FROM rowbranch.conflicts('f');"), "0\n0",
	'diff and conflicts of f after its merge');
is($node->safe_psql('postgres', "SELECT rowbranch.merge('g');"), "1", 'rows applied by merging g after the crash');
is($node->safe_psql('postgres', "${on_g}${items}"), "1|A\n2|B\n3|C\n5|e\n6|m6\n8|g8\n60|kept", 'g after its merge');

$node->stop;
done_testing();
