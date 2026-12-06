use strict;
use warnings FATAL => 'all';
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('restored_round');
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

my $round = "CREATE DOMAIN shop.lowmail AS text CHECK (VALUE = lower(VALUE));\n"
	. "CREATE UNIQUE INDEX customers_low ON shop.customers ((email::shop.lowmail));\n"
	. "ALTER TABLE shop.orders ADD COLUMN during int4range;\n"
	. "ALTER TABLE shop.orders ADD CONSTRAINT orders_live EXCLUDE USING gist (during WITH &&) WHERE (qty < 1000);\n"
	. "ALTER TABLE shop.orders ADD CONSTRAINT orders_tag_hash EXCLUDE USING hash (tag WITH =) WHERE (tag <> 'none');\n"
	. "ALTER TABLE shop.lines ADD CONSTRAINT lines_note_low EXCLUDE (lower(note) WITH =);\n"
	. "ALTER TABLE shop.lines ADD COLUMN customer_id int;\n"
	. "ALTER TABLE shop.lines ADD CONSTRAINT lines_customer_fk FOREIGN KEY (customer_id) REFERENCES shop.customers ON UPDATE SET NULL ON DELETE SET NULL (customer_id);\n"
	. "ALTER TABLE shop.lines RENAME COLUMN order_id TO order_no;\n"
	. "ALTER TABLE shop.lines RENAME CONSTRAINT lines_order_fk TO lines_order_ref;\n"
	. "ALTER TABLE shop.orders ADD CONSTRAINT orders_rb_seq_not_null CHECK (qty <> 13);\n"
	. "ALTER TABLE shop.orders ALTER COLUMN qty SET DEFAULT 3, ADD CONSTRAINT orders_qty_small CHECK (qty < 100000) NOT VALID;\n";

my @statements = (
	[ undef, "SELECT id, email FROM shop.customers ORDER BY id;" ],
	[ "f", "SELECT id, email FROM shop.customers ORDER BY id;" ],
	[ "g", "SELECT id, email FROM shop.customers ORDER BY id;" ],
	[ undef, "SELECT id, qty, tag, coalesce(during::text, '-') FROM shop.orders ORDER BY id;" ],
	[ "f", "SELECT id, qty, tag, coalesce(during::text, '-') FROM shop.orders ORDER BY id;" ],
	[ "g", "SELECT id, qty, tag, coalesce(during::text, '-') FROM shop.orders ORDER BY id;" ],
	[ undef, "SELECT id, order_no, coalesce(customer_id, 0), coalesce(note, '-') FROM shop.lines ORDER BY id;" ],
	[ "f", "SELECT id, order_no, coalesce(customer_id, 0), coalesce(note, '-') FROM shop.lines ORDER BY id;" ],
	[ "g", "SELECT id, order_no, coalesce(customer_id, 0), coalesce(note, '-') FROM shop.lines ORDER BY id;" ],
	[ undef, "INSERT INTO shop.customers VALUES (40, 'A\@x.org', 'a');" ],
	[ "f", "INSERT INTO shop.customers VALUES (41, 'New\@x.org', 'a');" ],
	[ "f", "INSERT INTO shop.customers VALUES (41, 'new\@x.org', 'a') RETURNING id;" ],
	[ undef, "INSERT INTO shop.orders (id, customer_id, qty, code, during) VALUES (90, 1, 1, 'c90', '[1,5)') RETURNING id;" ],
	[ undef, "INSERT INTO shop.orders (id, customer_id, qty, code, during) VALUES (91, 1, 1, 'c91', '[3,8)');" ],
	[ undef, "INSERT INTO shop.orders (id, customer_id, qty, code, during) VALUES (91, 1, 2000, 'c91', '[3,8)') RETURNING id;" ],
	[ "f", "INSERT INTO shop.orders (id, customer_id, qty, code, tag) VALUES (92, 1, 1, 'c92', 'red') RETURNING id;" ],
	[ "f", "INSERT INTO shop.orders (id, customer_id, qty, code, tag) VALUES (93, 1, 1, 'c93', 'red');" ],
	[ "g", "INSERT INTO shop.lines (id, order_no, note) VALUES (60, 1, 'L1');" ],
	[ "g", "INSERT INTO shop.lines (id, order_no, note, customer_id) VALUES (61, 1, 'new', 3) RETURNING id;" ],
	[ "g", "DELETE FROM shop.customers WHERE id = 3 RETURNING id;" ],
	[ "g", "SELECT id, coalesce(customer_id, 0) FROM shop.lines WHERE id = 61;" ],
	[ undef, "INSERT INTO shop.orders (id, customer_id, qty, code) VALUES (94, 1, 13, 'c94');" ],
	[ undef, "ALTER TABLE shop.orders DROP CONSTRAINT orders_rb_seq_not_null;" ],
	[ undef, "INSERT INTO shop.orders (id, customer_id, qty, code) VALUES (94, 1, 13, 'c94') RETURNING qty;" ],
	[ undef, "BEGIN; INSERT INTO shop.lines (id, order_no, note) VALUES (62, 999, 'late'); ALTER TABLE shop.lines RENAME CONSTRAINT lines_order_ref TO lines_order_third; COMMIT;" ],
	[ undef, "BEGIN; SET CONSTRAINTS shop.lines_order_ref IMMEDIATE; INSERT INTO shop.lines (id, order_no, note) VALUES (63, 998, 'now'); COMMIT;" ],
	[ undef, "INSERT INTO shop.orders (id, customer_id, code) VALUES (95, 1, 'c95') RETURNING qty;" ],
	[ undef, "ALTER TABLE shop.orders VALIDATE CONSTRAINT orders_qty_small;" ],
	[ undef, "ALTER TABLE shop.orders DROP CONSTRAINT orders_tag_hash;" ],
	[ "f", "INSERT INTO shop.orders (id, customer_id, qty, code, tag) VALUES (93, 1, 1, 'c93', 'red') RETURNING id;" ],
	[ undef, "ALTER TABLE shop.lines DROP CONSTRAINT lines_note_low;" ],
	[ undef, "ALTER TABLE shop.lines RENAME COLUMN order_no TO order_id;" ],
	[ undef, "INSERT INTO shop.lines (id, order_id, note) VALUES (64, 997, 'orphan');" ],
	[ undef, "DROP INDEX shop.customers_low;" ],
	[ "g", "INSERT INTO shop.customers VALUES (42, 'Up\@x.org', 'a') RETURNING id;" ],
	[ undef, "SELECT id, email FROM shop.customers ORDER BY id;" ],
	[ "f", "SELECT id, email FROM shop.customers ORDER BY id;" ],
	[ "g", "SELECT id, email FROM shop.customers ORDER BY id;" ],
	[ undef, "SELECT id, qty, tag, coalesce(during::text, '-') FROM shop.orders ORDER BY id;" ],
	[ "f", "SELECT id, qty, tag, coalesce(during::text, '-') FROM shop.orders ORDER BY id;" ],
	[ "g", "SELECT id, qty, tag, coalesce(during::text, '-') FROM shop.orders ORDER BY id;" ],
	[ undef, "SELECT tbl::text, pk::text, op FROM rowbranch.diff('f') ORDER BY 1, 2;" ],
	[ undef, "SELECT tbl::text, pk::text, op FROM rowbranch.diff('g') ORDER BY 1, 2;" ],
);

$node->safe_psql('postgres', $shop);
is($node->safe_psql('postgres', "SELECT count(*) FROM rowbranch.enabled;"), '3', 'enabled tables');
$node->safe_psql('postgres', $shop_later);
$node->safe_psql('postgres', $round);

my $archive = $node->basedir . '/round.dump';
my $plain = $node->basedir . '/round.sql';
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
		is($copied, "none\n1|a\@x.org\n2|b\@x.org\n3|c\@x.org\n4|d\@x.org\n5|e\@x.org", "main customers of $name hold the dumped rows")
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
