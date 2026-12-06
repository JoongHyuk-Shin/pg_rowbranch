use strict;
use warnings FATAL => 'all';
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('restored_family');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;

my $shop = "CREATE EXTENSION pg_rowbranch;\n"
	. "CREATE ROLE reader LOGIN;\n"
	. "CREATE SCHEMA shop;\n"
	. "CREATE TABLE shop.customers (id int PRIMARY KEY, email text NOT NULL, team text NOT NULL DEFAULT 'a', gone boolean NOT NULL DEFAULT false);\n"
	. "CREATE UNIQUE INDEX customers_email ON shop.customers (lower(email)) WHERE NOT gone;\n"
	. "CREATE TABLE shop.orders (id int PRIMARY KEY, customer_id int REFERENCES shop.customers (id) ON DELETE CASCADE, qty int NOT NULL, total int GENERATED ALWAYS AS (qty * 10) STORED, code text UNIQUE, n int GENERATED ALWAYS AS IDENTITY);\n"
	. "CREATE TABLE shop.lines (id int PRIMARY KEY, order_id int NOT NULL, note text, CONSTRAINT lines_order_fk FOREIGN KEY (order_id) REFERENCES shop.orders (id) DEFERRABLE INITIALLY DEFERRED);\n"
	. "CREATE TABLE audit (op text, id int);\n"
	. "CREATE TABLE notes (id serial PRIMARY KEY, order_id int REFERENCES shop.orders (id), body text);\n"
	. "CREATE FUNCTION log_change() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN INSERT INTO audit VALUES (TG_NAME || ' ' || TG_OP, coalesce(NEW.id, OLD.id)); RETURN NULL; END \$\$;\n"
	. "CREATE TRIGGER logged AFTER INSERT OR UPDATE OR DELETE ON shop.orders FOR EACH ROW EXECUTE FUNCTION log_change();\n"
	. "CREATE TRIGGER big_only AFTER UPDATE OF qty ON shop.orders FOR EACH ROW WHEN (NEW.qty > 100) EXECUTE FUNCTION log_change();\n"
	. "INSERT INTO shop.customers VALUES (1, 'a\@x.org', 'a', false), (2, 'b\@x.org', 'a', false), (3, 'c\@x.org', 'a', false), (4, 'd\@x.org', 'b', false), (5, 'e\@x.org', 'b', true);\n"
	. "INSERT INTO shop.orders (id, customer_id, qty, code) VALUES (1, 1, 1, 'c1'), (2, 1, 2, 'c2'), (3, 2, 3, 'c3'), (4, 3, 4, 'c4'), (5, 4, 5, NULL);\n"
	. "INSERT INTO shop.lines VALUES (1, 1, 'l1'), (2, 1, 'l2'), (3, 2, 'l3'), (4, 3, NULL), (5, 5, NULL);\n"
	. "INSERT INTO notes (order_id, body) VALUES (2, 'n1');\n"
	. "GRANT USAGE ON SCHEMA shop TO reader;\n"
	. "GRANT SELECT, INSERT, UPDATE, DELETE ON shop.customers TO reader;\n"
	. "ALTER TABLE shop.customers ENABLE ROW LEVEL SECURITY;\n"
	. "CREATE POLICY team_a ON shop.customers TO reader USING (team = 'a') WITH CHECK (team = 'a');\n"
	. "SELECT rowbranch.enable('shop.customers');\n"
	. "SELECT rowbranch.enable('shop.orders');\n"
	. "SELECT rowbranch.enable('shop.lines');\n";

my $shop_later = "ALTER TABLE shop.orders ADD COLUMN tag text DEFAULT 'none';\n"
	. "ALTER TABLE shop.orders ADD CONSTRAINT qty_pos CHECK (qty > 0);\n"
	. "CREATE INDEX orders_qty ON shop.orders (qty);\n"
	. "CREATE TRIGGER late AFTER DELETE ON shop.lines FOR EACH ROW EXECUTE FUNCTION log_change();\n"
	. "COMMENT ON TABLE shop.orders IS 'orders of the shop';\n"
	. "ALTER TABLE shop.lines ADD CONSTRAINT lines_note_key UNIQUE (note);\n"
	. "SELECT rowbranch.create_branch('f');\n"
	. "SET rowbranch.branch = 'f';\n"
	. "UPDATE shop.orders SET qty = 20 WHERE id = 2;\n"
	. "INSERT INTO shop.customers VALUES (6, 'f\@x.org');\n"
	. "INSERT INTO shop.orders (id, customer_id, qty, code) VALUES (6, 6, 6, 'c6');\n"
	. "DELETE FROM shop.lines WHERE id = 4;\n"
	. "RESET rowbranch.branch;\n"
	. "SELECT rowbranch.create_branch('g', 'f');\n"
	. "SET rowbranch.branch = 'g';\n"
	. "UPDATE shop.customers SET gone = true WHERE id = 2;\n"
	. "INSERT INTO shop.lines VALUES (7, 6, 'g7');\n"
	. "RESET rowbranch.branch;\n"
	. "INSERT INTO shop.orders (id, customer_id, qty, code) VALUES (8, 1, 8, 'c8');\n"
	. "UPDATE shop.orders SET qty = 30 WHERE id = 3;\n";

my @statements = (
	[ undef, "SELECT id, email, team, gone FROM shop.customers ORDER BY id;" ],
	[ "f", "SELECT id, email, team, gone FROM shop.customers ORDER BY id;" ],
	[ "g", "SELECT id, email, team, gone FROM shop.customers ORDER BY id;" ],
	[ undef, "SELECT id, customer_id, qty, total, code, n, tag FROM shop.orders ORDER BY id;" ],
	[ "f", "SELECT id, customer_id, qty, total, code, n, tag FROM shop.orders ORDER BY id;" ],
	[ "g", "SELECT id, customer_id, qty, total, code, n, tag FROM shop.orders ORDER BY id;" ],
	[ undef, "SELECT id, order_id, coalesce(note, '-') FROM shop.lines ORDER BY id;" ],
	[ "f", "SELECT id, order_id, coalesce(note, '-') FROM shop.lines ORDER BY id;" ],
	[ "g", "SELECT id, order_id, coalesce(note, '-') FROM shop.lines ORDER BY id;" ],
	[ undef, "SELECT tbl::text, pk::text, op FROM rowbranch.diff('f') ORDER BY 1, 2;" ],
	[ undef, "SELECT tbl::text, pk::text, op FROM rowbranch.diff('g') ORDER BY 1, 2;" ],
	[ undef, "SELECT name, coalesce(parent, '-') FROM rowbranch.branches() ORDER BY 1;" ],
	[ undef, "SELECT op, id, count(*) FROM audit GROUP BY op, id ORDER BY 1, 2;" ],
	[ undef, "SELECT coalesce(obj_description('shop.orders'::regclass, 'pg_class'), '-');" ],
	[ "f", "INSERT INTO shop.customers VALUES (20, 'A\@x.org', 'a');" ],
	[ "g", "INSERT INTO shop.customers VALUES (20, 'B\@x.org', 'a') RETURNING id;" ],
	[ "f", "INSERT INTO shop.orders (id, customer_id, qty, code) VALUES (30, 999, 1, 'c30');" ],
	[ "f", "INSERT INTO shop.orders (id, customer_id, qty, code) VALUES (31, 1, 0, 'c31');" ],
	[ "f", "INSERT INTO shop.orders (id, customer_id, qty, code) VALUES (32, 1, 5, 'c1');" ],
	[ "f", "INSERT INTO shop.orders (id, customer_id, qty, code, n) VALUES (33, 1, 5, 'c33', 7);" ],
	[ "f", "INSERT INTO shop.orders (id, customer_id, qty, code) VALUES (34, 1, 5, 'c34') RETURNING id, total, n, tag;" ],
	[ undef, "INSERT INTO shop.orders (id, customer_id, qty, code) VALUES (35, 1, 5, 'c35') RETURNING id, total, n, tag;" ],
	[ "f", "UPDATE shop.orders SET qty = 500 WHERE id = 2 RETURNING id, total;" ],
	[ "g", "UPDATE shop.orders SET qty = 50 WHERE id = 1 RETURNING id, total;" ],
	[ undef, "SELECT op, id, count(*) FROM audit GROUP BY op, id ORDER BY 1, 2;" ],
	[ "f", "INSERT INTO shop.orders (id, customer_id, qty, code) VALUES (2, 1, 9, 'x') ON CONFLICT ON CONSTRAINT orders_pkey DO UPDATE SET qty = EXCLUDED.qty RETURNING id, qty, total;" ],
	[ "f", "INSERT INTO shop.orders (id, customer_id, qty, code) VALUES (70, 1, 9, 'c3') ON CONFLICT (code) DO UPDATE SET qty = 77 RETURNING id, qty;" ],
	[ "f", "INSERT INTO shop.customers VALUES (22, 'B\@x.org', 'a') ON CONFLICT (lower(email)) WHERE NOT gone DO UPDATE SET team = 'b' RETURNING id, team;" ],
	[ "g", "INSERT INTO shop.customers VALUES (23, 'c\@X.org', 'a') ON CONFLICT (lower(email)) WHERE NOT gone DO NOTHING RETURNING id;" ],
	[ "f", "BEGIN;\nINSERT INTO shop.lines VALUES (50, 60, 'early');\nINSERT INTO shop.orders (id, customer_id, qty, code) VALUES (60, 1, 1, 'c60');\nCOMMIT;\nSELECT count(*) FROM shop.lines;" ],
	[ "f", "BEGIN;\nINSERT INTO shop.lines VALUES (51, 61, 'orphan');\nCOMMIT;" ],
	[ "g", "BEGIN;\nSET CONSTRAINTS ALL IMMEDIATE;\nINSERT INTO shop.lines VALUES (52, 62, 'orphan at once');\nCOMMIT;" ],
	[ "g", "INSERT INTO shop.lines VALUES (53, 1, 'l1');" ],
	[ undef, "INSERT INTO notes (order_id, body) VALUES (1, 'ok') RETURNING id;" ],
	[ undef, "INSERT INTO notes (order_id, body) VALUES (999, 'bad');" ],
	[ "f", "DELETE FROM shop.orders WHERE id = 2;" ],
	[ "g", "DELETE FROM shop.customers WHERE id = 4 RETURNING id;" ],
	[ "g", "SELECT id FROM shop.orders ORDER BY id;" ],
	[ undef, "SET ROLE reader;\nSELECT id FROM shop.customers ORDER BY id;" ],
	[ "g", "SET ROLE reader;\nSELECT id FROM shop.customers ORDER BY id;" ],
	[ "f", "SET ROLE reader;\nINSERT INTO shop.customers VALUES (21, 'r\@x.org', 'b');" ],
	[ "f", "SET ROLE reader;\nUPDATE shop.customers SET email = email || '.r' RETURNING id;" ],
	[ "f", "SET ROLE reader;\nSELECT count(*) FROM shop.orders;" ],
	[ undef, "ALTER TABLE shop.orders ADD COLUMN extra int DEFAULT 5;" ],
	[ undef, "ALTER TABLE shop.orders ALTER COLUMN tag TYPE varchar(20);" ],
	[ undef, "ALTER TABLE shop.orders DROP CONSTRAINT qty_pos;" ],
	[ "f", "INSERT INTO shop.orders (id, customer_id, qty, code) VALUES (36, 1, 0, 'c36') RETURNING id, extra, tag;" ],
	[ undef, "ALTER TABLE shop.orders ADD CONSTRAINT qty_small CHECK (qty < 100000);" ],
	[ "g", "UPDATE shop.orders SET qty = 100000 WHERE id = 3;" ],
	[ undef, "CREATE UNIQUE INDEX customers_team_one ON shop.customers (team) WHERE gone;" ],
	[ "g", "UPDATE shop.customers SET gone = true WHERE team = 'a' AND id IN (1, 3);" ],
	[ undef, "DROP INDEX shop.orders_qty;" ],
	[ undef, "DROP INDEX shop.orders_qty;" ],
	[ undef, "CREATE TRIGGER later AFTER INSERT ON shop.lines FOR EACH ROW EXECUTE FUNCTION log_change();" ],
	[ undef, "ALTER TABLE shop.lines DISABLE TRIGGER late;" ],
	[ undef, "DROP TRIGGER big_only ON shop.orders;" ],
	[ "f", "INSERT INTO shop.lines VALUES (54, 1, 'logged by later');\nDELETE FROM shop.lines WHERE id = 1 RETURNING id;\nUPDATE shop.orders SET qty = 900 WHERE id = 1 RETURNING id;" ],
	[ undef, "SELECT op, id, count(*) FROM audit GROUP BY op, id ORDER BY 1, 2;" ],
	[ undef, "ALTER TABLE shop.lines DROP CONSTRAINT lines_order_fk;" ],
	[ "g", "INSERT INTO shop.lines VALUES (55, 404, 'free') RETURNING id;" ],
	[ undef, "ALTER TABLE shop.lines ADD CONSTRAINT lines_order_again FOREIGN KEY (order_id) REFERENCES shop.orders (id);" ],
	[ "g", "DELETE FROM shop.lines WHERE id = 55 RETURNING id;" ],
	[ undef, "ALTER TABLE shop.lines ADD CONSTRAINT lines_order_again FOREIGN KEY (order_id) REFERENCES shop.orders (id);" ],
	[ "f", "INSERT INTO shop.lines VALUES (56, 405, 'refused');" ],
	[ undef, "ALTER TABLE shop.lines DROP CONSTRAINT lines_note_key;" ],
	[ "f", "INSERT INTO shop.lines VALUES (57, 1, 'l2') RETURNING id;" ],
	[ undef, "CREATE POLICY all_teams ON shop.customers FOR SELECT TO reader USING (true);" ],
	[ "g", "SET ROLE reader;\nSELECT count(*) FROM shop.customers;" ],
	[ undef, "DROP POLICY team_a ON shop.customers;" ],
	[ "f", "SET ROLE reader;\nUPDATE shop.customers SET email = email || '.s' RETURNING id;" ],
	[ undef, "ALTER TABLE shop.customers DISABLE ROW LEVEL SECURITY;" ],
	[ "f", "SET ROLE reader;\nUPDATE shop.customers SET email = email || '.t' WHERE id = 4 RETURNING id;" ],
	[ undef, "ALTER TABLE shop.orders RENAME COLUMN extra TO more;" ],
	[ undef, "CREATE TABLE shop.orders_like (LIKE shop.orders INCLUDING ALL);" ],
	[ undef, "SELECT a.attname, format_type(a.atttypid, a.atttypmod), a.attnotnull FROM pg_attribute a WHERE a.attrelid = 'shop.orders_like'::regclass AND a.attnum > 0 AND NOT a.attisdropped ORDER BY a.attnum;" ],
	[ undef, "SELECT count(*) FROM pg_index WHERE indrelid = 'shop.orders_like'::regclass;" ],
	[ undef, "SELECT rowbranch.create_branch('h', 'g');" ],
	[ "h", "INSERT INTO shop.customers VALUES (40, 'h\@x.org', 'c') RETURNING id;" ],
	[ "h", "INSERT INTO shop.orders (id, customer_id, qty, code) VALUES (41, 40, 4, 'c41') RETURNING id, n, more;" ],
	[ "h", "TRUNCATE shop.lines;" ],
	[ "h", "SELECT count(*) FROM shop.lines;" ],
	[ undef, "SELECT tbl::text, pk::text, op FROM rowbranch.diff('h') ORDER BY 1, 2;" ],
	[ undef, "SELECT tbl::text, pk::text FROM rowbranch.conflicts('g') ORDER BY 1, 2;" ],
	[ undef, "SELECT rowbranch.merge('h');" ],
	[ undef, "SELECT rowbranch.merge('g');" ],
	[ undef, "SELECT rowbranch.merge('f');" ],
	[ undef, "SELECT rowbranch.drop_branch('h');" ],
	[ undef, "SELECT rowbranch.drop_branch('f');" ],
	[ undef, "SELECT id, email, team, gone, 0 FROM shop.customers ORDER BY id;" ],
	[ "f", "SELECT id, email, team, gone, 0 FROM shop.customers ORDER BY id;" ],
	[ "g", "SELECT id, email, team, gone, 0 FROM shop.customers ORDER BY id;" ],
	[ undef, "SELECT id, customer_id, qty, total, code, n, tag, more FROM shop.orders ORDER BY id;" ],
	[ "f", "SELECT id, customer_id, qty, total, code, n, tag, more FROM shop.orders ORDER BY id;" ],
	[ "g", "SELECT id, customer_id, qty, total, code, n, tag, more FROM shop.orders ORDER BY id;" ],
	[ undef, "SELECT id, order_id, coalesce(note, '-') FROM shop.lines ORDER BY id;" ],
	[ "f", "SELECT id, order_id, coalesce(note, '-') FROM shop.lines ORDER BY id;" ],
	[ "g", "SELECT id, order_id, coalesce(note, '-') FROM shop.lines ORDER BY id;" ],
	[ undef, "SELECT rowbranch.disable('shop.lines');" ],
	[ undef, "DROP TABLE shop.lines;" ],
	[ undef, "DROP TABLE shop.orders;" ],
	[ undef, "DROP TABLE shop.orders CASCADE;" ],
	[ undef, "SELECT count(*) FROM notes;" ],
	[ undef, "INSERT INTO notes (order_id, body) VALUES (999, 'free now') RETURNING id;" ],
	[ "g", "SELECT id, email, team, gone FROM shop.customers ORDER BY id;" ],
);

$node->safe_psql('postgres', $shop);
is($node->safe_psql('postgres', "SELECT count(*) FROM rowbranch.enabled;"), '3', 'enabled tables');
$node->safe_psql('postgres', $shop_later);

my $archive = $node->basedir . '/shop.dump';
my $plain = $node->basedir . '/shop.sql';
$node->command_ok([ $node->installed_command('pg_dump'), '-Fc', '-f', $archive, '-d', $node->connstr('postgres') ], 'pg_dump -Fc');
$node->command_ok([ $node->installed_command('createdb'), 'copy_plain' ], 'createdb copy_plain');
$node->command_ok([ $node->installed_command('createdb'), 'copy_custom' ], 'createdb copy_custom');
$node->command_ok([ $node->installed_command('pg_dump'), '-f', $plain, '-d', $node->connstr('postgres') ], 'pg_dump');
$node->command_ok([ $node->installed_command('psql'), '-X', '-q', '-v', 'ON_ERROR_STOP=1', '-d', $node->connstr('copy_plain'), '-f', $plain ],
	'restoring the output of pg_dump into a new database');
$node->command_ok([ $node->installed_command('pg_restore'), '--exit-on-error', '-d', $node->connstr('copy_custom'), $archive ],
	'pg_restore of a custom-format dump into a new database');

my %how = (copy_plain => 'pg_dump | psql', copy_custom => 'pg_dump -Fc, then pg_restore');
my $first = 1;
for my $statement (@statements)
{
	my ($branch, $sql) = @$statement;
	my $original = outcome('postgres', $branch, $sql);
	for my $name ('copy_plain', 'copy_custom')
	{
		my $copied = outcome($name, $branch, $sql);
		is($copied, $original, "`$sql` on " . ($branch // 'main') . " in the copy made by $how{$name}");
		is($copied, "none\n1|a\@x.org|a|f\n2|b\@x.org|a|f\n3|c\@x.org|a|f\n4|d\@x.org|b|f\n5|e\@x.org|b|t",
			"main customers of $name hold the dumped rows")
		  if $first;
	}
	$first = 0;
}

$node->stop;
done_testing();

sub outcome
{
	my ($db, $branch, $sql) = @_;
	my ($out, $err) = ('', '');
	my $prefix = defined $branch ? "SET rowbranch.branch = '$branch';\n" : '';
	my $ret = $node->psql($db, $prefix . $sql, stdout => \$out, stderr => \$err,
		extra_params => [ '--variable' => 'VERBOSITY=sqlstate' ]);
	my $code = $err =~ /ERROR:\s+([0-9A-Z]{5})/ ? $1 : 'none';
	die "psql on $db failed without an SQLSTATE for `$sql`: $err" if $ret != 0 && $code eq 'none';
	return join("\n", $code, sort grep { length } split /\n/, $out);
}
