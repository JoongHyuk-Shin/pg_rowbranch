use strict;
use warnings FATAL => 'all';
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my @before_upgrade = (
	[ undef, "UPDATE {t} SET note = 'main' WHERE id = 1 RETURNING id;" ],
	[ 'f', "INSERT INTO {t} VALUES (1007, 10070, 7, 'f7') RETURNING id;" ],
	[ 'f', "UPDATE {t} SET qty = qty + 10 WHERE id = 2 RETURNING qty;" ],
	[ 'f', "INSERT INTO {t}_items VALUES (1003, 1007, 'f3') RETURNING id;" ]);
my @after_upgrade = (
	[ undef, "SELECT id, qty, note FROM {t} WHERE id IN (1, 3) ORDER BY id;" ],
	[ 'f', "SELECT id, qty, note FROM {t} WHERE id IN (2, 1007) ORDER BY id;" ],
	[ 'f', "SELECT id, shop_id FROM {t}_items WHERE id = 1003;" ],
	[ undef, "INSERT INTO {t} VALUES (8, 10, 1, 'dup code');" ],
	[ 'f', "INSERT INTO {t} VALUES (1009, 10070, 1, 'dup on f');" ],
	[ undef, "INSERT INTO {t} VALUES (8, 80, -1, 'negative');" ],
	[ undef, "INSERT INTO {t}_items VALUES (5, 999, 'orphan');" ],
	[ 'f', "INSERT INTO {t}_items VALUES (1005, 999, 'orphan');" ],
	[ undef, "DELETE FROM {t} WHERE id = 4 RETURNING id;" ],
	[ undef, "SELECT count(*) FROM {t}_items WHERE id = 4;" ],
	[ 'f', "DELETE FROM {t} WHERE id = 1007 RETURNING id;" ],
	[ 'f', "SELECT count(*) FROM {t}_items WHERE id = 1003;" ],
	[ 'f', "INSERT INTO {t} VALUES (1010, 10100, 1, 'f10') RETURNING id;" ],
	[ undef, "INSERT INTO {t} VALUES (9, 90, 9, 'n9') ON CONFLICT (code) DO UPDATE SET note = 'up' RETURNING id;" ],
	[ undef, "INSERT INTO {t} VALUES (10, 30, 9, 'x') ON CONFLICT (code) DO UPDATE SET note = 'up' RETURNING id, note;" ],
	[ undef, "ALTER TABLE {t} ADD COLUMN extra int DEFAULT 3;" ],
	[ 'f', "UPDATE {t} SET extra = 4 WHERE id = 5 RETURNING id, extra;" ],
	[ 'g', "INSERT INTO {t} VALUES (2011, 20110, 1, 'g11', 5) RETURNING id;" ],
	[ 'g', "INSERT INTO {t} VALUES (2012, 20, 1, 'dup on g', 5);" ]);

sub on_table
{
	my ($statement, $table) = @_;
	(my $sql = $statement) =~ s/\{t\}/$table/g;
	return $sql;
}

sub tables_named
{
	my ($t) = @_;
	return "CREATE TABLE $t (id int PRIMARY KEY, code int NOT NULL UNIQUE, qty int CHECK (qty >= 0), note text);\n"
	  . "INSERT INTO $t SELECT k, k * 10, k, 'n' || k FROM generate_series(1, 6) k;\n"
	  . "CREATE TABLE ${t}_items (id int PRIMARY KEY, shop_id int REFERENCES $t ON DELETE CASCADE, label text);\n"
	  . "INSERT INTO ${t}_items VALUES (1, 1, 'i1'), (2, 2, 'i2'), (4, 4, 'i4');\n"
	  . "CREATE INDEX ${t}_note ON $t (note);\n";
}

sub outcome
{
	my ($node, $branch, $sql) = @_;
	my $script = "\\set VERBOSITY sqlstate\n" . (defined $branch ? "SET rowbranch.branch = '$branch';\n" : '') . $sql;
	my ($ret, $stdout, $stderr) = $node->psql('postgres', $script);
	return "rows: $stdout" if $ret == 0;
	return $stderr =~ /ERROR:  ([0-9A-Z]{5})/ ? "error: $1" : "failed: $stderr";
}

sub new_node
{
	my ($name) = @_;
	my $node = PostgreSQL::Test::Cluster->new($name);
	$node->init(extra => [ '--no-locale', '--encoding=UTF8' ]);
	$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
	return $node;
}

my $old = new_node('old');
$old->start;
$old->safe_psql('postgres', tables_named('shop') . tables_named('twin'));
$old->safe_psql('postgres', "CREATE EXTENSION pg_rowbranch;\nSELECT rowbranch.enable('shop');\nSELECT rowbranch.enable('shop_items');");
is($old->safe_psql('postgres', "SELECT count(*) FROM rowbranch.enabled;"), "2", 'enabled tables');
$old->safe_psql('postgres', "SELECT rowbranch.create_branch('f');");
for my $step (@before_upgrade)
{
	my ($branch, $statement) = @$step;
	my $prefix = defined $branch ? "SET rowbranch.branch = '$branch';\n" : '';
	is($old->safe_psql('postgres', $prefix . on_table($statement, 'shop')),
		$old->safe_psql('postgres', on_table($statement, 'twin')),
		"`$statement` before pg_upgrade");
}
$old->stop;

my $new = new_node('new');
chdir ${PostgreSQL::Test::Utils::tmp_check};
command_ok(
	[
		'pg_upgrade', '--no-sync',
		'-d', $old->data_dir, '-D', $new->data_dir,
		'-b', $old->config_data('--bindir'), '-B', $new->config_data('--bindir'),
		'-s', $new->host, '-p', $old->port, '-P', $new->port
	],
	'pg_upgrade of a cluster with two enabled tables, a branch f and writes on main and on f');
$new->start;

like(outcome($new, undef, "SELECT rowbranch.create_branch('g');"), qr/^rows: /, 'create_branch after pg_upgrade');
for my $step (@after_upgrade)
{
	my ($branch, $statement) = @$step;
	is(outcome($new, $branch, on_table($statement, 'shop')), outcome($new, undef, on_table($statement, 'twin')),
		'`' . on_table($statement, 'shop') . '` on ' . ($branch // 'main') . ' answers as on the plain tables');
}
for my $branch ('f', 'g')
{
	like(outcome($new, undef, "SELECT rowbranch.merge('$branch');"), qr/^rows: /, "merge of $branch at the end");
}
for my $suffix ('', '_items')
{
	my $plain = outcome($new, undef, "SELECT to_jsonb(r) FROM twin$suffix r ORDER BY id;");
	like($plain, qr/^rows: /, "rows of the plain table twin$suffix at the end");
	is(outcome($new, undef, "SELECT to_jsonb(r) FROM shop$suffix r ORDER BY id;"), $plain,
		"rows of shop$suffix on main after f and g were merged");
}

$new->stop;
done_testing();
