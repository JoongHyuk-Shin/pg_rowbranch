use strict;
use warnings FATAL => 'all';
use IPC::Run;
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('maintenance_more');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
$node->safe_psql('postgres', 'CREATE ROLE postgres SUPERUSER');

sub psql_out
{
	my (@args) = @_;
	my $out = '';
	IPC::Run::run([ $node->installed_command('psql'), '-X', '-q', '-A', '-t', '-d', $node->connstr('postgres'), @args ], '<', \undef, '>&', \$out);
	$out =~ s/\n+\z//;
	return $out;
}

sub plain { return psql_out(map { ('-c', $_) } @_); }

sub run
{
	my ($branch, $role, $sql) = @_;
	my $out = psql_out('-c', "SET rowbranch.branch = '$branch'", '-c', "SET ROLE $role", '-c', $sql);
	$out =~ s/items_p\b/items/g;
	$out =~ s/items_p_/items_/g;
	return join("\n", grep { !/^(CONTEXT|LINE)|^ *\^$/ } split /\n/, $out, -1);
}

sub code
{
	my ($branch, $role, $sql) = @_;
	return psql_out('-v', 'VERBOSITY=sqlstate', '-c', "SET rowbranch.branch = '$branch'", '-c', "SET ROLE $role", '-c', $sql);
}

sub on_table
{
	my ($text, $table) = @_;
	$text =~ s/\{t\}/$table/g;
	return $text;
}

sub compare
{
	my ($role, $branch, $sql) = @_;
	is(run($branch, $role, on_table($sql, 'items')), run('main', $role, on_table($sql, 'items_p')), "as $role on $branch: $sql");
}

sub storage
{
	my ($what) = @_;
	return plain("SELECT $what FROM pg_class c WHERE c.relnamespace = 'rowbranch'::regnamespace AND c.relkind = 'r' AND c.relname ~ '^(data|base)_' ORDER BY c.relname");
}

sub errors_only { return join("\n", grep { /ERROR/ } split /\n/, $_[0]); }

my $setup = q{CREATE TABLE {t} (id int PRIMARY KEY, val text NOT NULL, grp int, n int, code text CONSTRAINT {t}_code_key UNIQUE);
COMMENT ON TABLE {t} IS 'made before';
COMMENT ON COLUMN {t}.n IS 'a number';
CREATE INDEX {t}_n ON {t} (n);
INSERT INTO {t} SELECT k, 'v' || k, k % 100, k % 100, 'c' || k FROM generate_series(1, 2000) k;
ALTER TABLE {t} OWNER TO alice;};
$node->safe_psql('postgres', join("\n", 'CREATE EXTENSION pg_rowbranch;', 'CREATE ROLE alice;', 'CREATE ROLE bob;', 'CREATE ROLE dave IN ROLE alice;',
		'GRANT CREATE ON SCHEMA public TO alice, bob;', on_table($setup, 'items'), on_table($setup, 'items_p'),
		q{SELECT rowbranch.enable('items');}, q{SELECT rowbranch.create_branch('f');}, 'GRANT SELECT ON items, items_p TO bob;'));

compare('bob', 'f', q{SELECT obj_description('{t}'::regclass, 'pg_class'), col_description('{t}'::regclass, 4), col_description('{t}'::regclass, 2) IS NULL;});
is(plain(q{SELECT count(*) FROM pg_description d JOIN pg_class c ON c.oid = d.objoid WHERE c.relname ~ '^data_'}), '0',
	'the storage table keeps no comment of its own');

for my $role ('alice', 'dave')
{
	compare($role, 'f', 'REINDEX TABLE {t};');
	compare($role, 'main', 'REINDEX (VERBOSE false) INDEX {t}_n;');
	compare($role, 'f', 'REINDEX INDEX public.{t}_code_key;');
	compare($role, 'f', 'CLUSTER {t} USING {t}_pkey;');
	compare($role, 'main', 'CLUSTER {t};');
}
compare('bob', 'f', 'REINDEX TABLE {t};');
compare('bob', 'f', 'REINDEX INDEX {t}_n;');
compare('bob', 'main', 'CLUSTER {t};');
compare('alice', 'f', 'REINDEX INDEX {t}_nope;');
compare('alice', 'f', 'CLUSTER {t} USING {t}_nope;');
compare('postgres', 'f', 'REINDEX TABLE CONCURRENTLY {t};');
compare('postgres', 'f', 'REINDEX INDEX CONCURRENTLY {t}_n;');
is(code('f', 'alice', 'REINDEX TABLE CONCURRENTLY items;'), 'ERROR:  0A000', 'REINDEX CONCURRENTLY by an owner without USAGE on schema rowbranch is refused');
is(run('f', 'alice', 'SELECT count(*), sum(id) FROM items'), '2000|2001000', 'the storage tables keep their rows on f after CLUSTER');
is(storage('(SELECT ic.relname FROM pg_index i JOIN pg_class ic ON ic.oid = i.indexrelid WHERE i.indrelid = c.oid AND i.indisclustered)'), "\nitems_pkey",
	'CLUSTER marks the primary key of the storage table');

compare('alice', 'f', 'CREATE STATISTICS {t}_s (dependencies) ON grp, n FROM {t};');
compare('alice', 'f', 'CREATE STATISTICS ON grp, n FROM {t};');
compare('alice', 'f', 'CREATE STATISTICS IF NOT EXISTS {t}_s ON grp FROM {t};');
compare('alice', 'f', 'CREATE STATISTICS {t}_s ON grp, n FROM {t};');
compare('alice', 'f', 'CREATE STATISTICS {t}_x ON rb_branch, n FROM {t};');
compare('alice', 'f', 'CREATE STATISTICS {t}_x ON (rb_seq + n), grp FROM {t};');
compare('alice', 'f', 'CREATE STATISTICS {t}_e ON (n + grp), val FROM {t};');
compare('bob', 'f', 'CREATE STATISTICS {t}_b ON grp, n FROM {t};');
compare('dave', 'f', 'CREATE STATISTICS {t}_d ON grp, n FROM {t};');
my $names = q{('{t}_s', '{t}_grp_n_stat', '{t}_e', '{t}_d', '{t}_b', '{t}_x')};
compare('postgres', 'f', "SELECT s.stxname, s.stxnamespace::regnamespace, s.stxowner::regrole FROM pg_statistic_ext s WHERE s.stxname IN $names ORDER BY 1;");
compare('alice', 'f', "ANALYZE {t}; SELECT count(*) FROM pg_stats_ext WHERE statistics_name IN $names AND dependencies IS NOT NULL;");
compare('alice', 'f', 'DROP STATISTICS {t}_s, {t}_grp_n_stat; DROP STATISTICS {t}_s;');

compare('alice', 'f', 'ALTER TABLE {t} SET (fillfactor = 70, autovacuum_enabled = false, toast.autovacuum_enabled = false);');
is(storage(q{array_to_string(c.reloptions, ',')}), "fillfactor=70,autovacuum_enabled=false\nfillfactor=70,autovacuum_enabled=false",
	'both storage tables carry the parameters');
compare('alice', 'f', 'ALTER TABLE {t} RESET (fillfactor, autovacuum_enabled);');
is(storage(q{array_to_string(c.reloptions, ',')}), "\nfillfactor=50", 'after RESET (fillfactor) the data table has the fillfactor enable() gives it');
compare('alice', 'f', 'ALTER TABLE {t} SET (security_barrier = true);');
compare('alice', 'f', 'ALTER TABLE {t} SET (fillfactor = 5);');
compare('bob', 'f', 'ALTER TABLE {t} RESET (fillfactor);');
compare('alice', 'f', 'ALTER TABLE {t} ALTER COLUMN val SET STATISTICS 50, ALTER COLUMN n SET STATISTICS 70;');
is(storage(q{(SELECT a.attstattarget FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attname = 'val')}), "0\n50",
	'SET STATISTICS reaches the data table and leaves the base table at 0');
compare('alice', 'f', 'ALTER TABLE {t} ALTER COLUMN rb_seq SET STATISTICS 50;');
compare('alice', 'f', 'ALTER TABLE {t} ALTER COLUMN nope SET STATISTICS 50;');
compare('alice', 'f', 'ALTER TABLE {t} ADD COLUMN extra int, ALTER COLUMN extra SET STATISTICS 30, SET (fillfactor = 70), RESET (fillfactor); SELECT count(extra) FROM {t};');
is(storage(q{(SELECT a.attstattarget FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attname = 'extra')}), "\n30",
	'SET STATISTICS of the column added in the same statement');
compare('alice', 'f', 'ALTER TABLE IF EXISTS {t}_nope SET (fillfactor = 70);');

compare('bob', 'f', 'ALTER INDEX {t}_n RENAME TO {t}_m;');
compare('alice', 'f', 'ALTER INDEX {t}_n RENAME TO {t}_code_key;');
is(run('f', 'alice', 'ALTER INDEX items_n RENAME TO branch_list; REINDEX INDEX branch_list; CLUSTER items USING branch_list;'), '',
	'ALTER INDEX to a name that schema rowbranch holds');
is(plain(q{SELECT storage_name FROM rowbranch.index_names WHERE user_name = 'branch_list'}), 'branch_list1', 'the storage name of branch_list');
is(run('f', 'alice', 'ALTER INDEX branch_list RENAME TO items_n; REINDEX INDEX items_n;'), '', 'ALTER INDEX back to its old name');
is(plain('SELECT storage_name, user_name FROM rowbranch.index_names ORDER BY 1'), 'items_code_key|items_code_key', 'rowbranch.index_names after the rename and back');
compare('alice', 'f', 'BEGIN; ALTER INDEX {t}_n RENAME TO {t}_m; ROLLBACK; DROP INDEX {t}_m;');
compare('alice', 'f', 'ALTER INDEX {t}_n RENAME TO {t}_m; REINDEX INDEX {t}_m; CLUSTER {t} USING {t}_m;');
compare('alice', 'f', 'DROP INDEX {t}_n;');
compare('alice', 'f', 'ALTER INDEX IF EXISTS {t}_n RENAME TO {t}_o;');
compare('alice', 'f', 'ALTER INDEX {t}_code_key RENAME TO {t}_code_u;');
compare('alice', 'f', q{INSERT INTO {t} VALUES (3001, 'x', 1, 1, 'c5') ON CONFLICT ON CONSTRAINT {t}_code_u DO NOTHING RETURNING id;});
compare('alice', 'f', q{INSERT INTO {t} VALUES (3001, 'x', 1, 1, 'c5') ON CONFLICT ON CONSTRAINT {t}_code_key DO NOTHING RETURNING id;});
compare('alice', 'f', q{INSERT INTO {t} VALUES (3002, 'x', 1, 1, 'c6');});
compare('alice', 'f', q{ALTER TABLE {t} DROP CONSTRAINT {t}_code_u; INSERT INTO {t} VALUES (3003, 'x', 1, 1, 'c7') RETURNING code;});
compare('alice', 'f', q{ALTER INDEX {t}_pkey RENAME TO {t}_pk; INSERT INTO {t} VALUES (1, 'x') ON CONFLICT ON CONSTRAINT {t}_pk DO UPDATE SET val = 'up' RETURNING val;});
compare('alice', 'f', 'DROP INDEX {t}_pk;');
compare('alice', 'f', q{INSERT INTO {t} VALUES (4000, 'f') RETURNING id; SELECT count(*), sum(id), count(*) FILTER (WHERE val = 'up') FROM {t};});

plain('CREATE SCHEMA b AUTHORIZATION alice', 'CREATE TABLE b.items (id int PRIMARY KEY, n int)', 'CREATE INDEX items_q ON b.items (n)',
	'INSERT INTO b.items SELECT k, k FROM generate_series(1, 50) k', 'ALTER TABLE b.items OWNER TO alice');
is(plain(q{SELECT rowbranch.merge('f')}, q{SELECT rowbranch.drop_branch('f')}, q{SELECT rowbranch.enable('b.items')}, q{SELECT rowbranch.create_branch('f')}),
	'3', 'enable() of a second table');
is(run('f', 'alice', 'ALTER INDEX b.items_q RENAME TO items_m; REINDEX INDEX b.items_m; CLUSTER b.items USING items_m; SELECT count(*) FROM b.items'), '50',
	'ALTER INDEX of b.items_q to a storage name that public.items holds');
is(plain(q{SELECT storage_name, user_name FROM rowbranch.index_names WHERE user_name = 'items_m'}), 'items_m1|items_m', "the user's name of b.items_m");
is(run('f', 'alice', 'REINDEX INDEX public.items_m; DROP INDEX b.items_m; DROP INDEX public.items_m; SELECT count(*) FROM items'), '2002',
	'both indexes by their names');

my $in_use = q{CREATE TABLE {t}_up (id int PRIMARY KEY, word text);
INSERT INTO {t}_up VALUES (1, 'a'), (2, 'b');
CREATE TABLE {t}_late (id int PRIMARY KEY, up int, CONSTRAINT {t}_late_fk FOREIGN KEY (up) REFERENCES {t}_up DEFERRABLE INITIALLY DEFERRED);
CREATE TABLE {t}_again (id int PRIMARY KEY);
CREATE FUNCTION {t}_again() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN TRUNCATE {t}_again; RETURN NULL; END';
CREATE TRIGGER {t}_again BEFORE TRUNCATE ON {t}_again FOR EACH STATEMENT EXECUTE FUNCTION {t}_again();
ALTER TABLE {t}_up OWNER TO alice; ALTER TABLE {t}_late OWNER TO alice; ALTER TABLE {t}_again OWNER TO alice;
GRANT SELECT ON {t}_up TO bob;
INSERT INTO {t}_late VALUES (1, 1);};
is(errors_only(plain(q{SELECT rowbranch.merge('f')}, q{SELECT rowbranch.drop_branch('f')}, on_table($in_use, 'items'), on_table($in_use, 'items_p'),
			q{SELECT rowbranch.enable('items_up'), rowbranch.enable('items_late'), rowbranch.enable('items_again')}, q{SELECT rowbranch.create_branch('f')})),
	'', 'enable() of the tables in use');
my $pending = 'BEGIN; INSERT INTO {t}_late VALUES (2, 99);';
compare('alice', 'main', "$pending CLUSTER {t}_late USING {t}_late_pkey;");
compare('alice', 'f', "$pending CLUSTER {t}_late USING {t}_late_pkey;");
compare('alice', 'f', 'BEGIN; DELETE FROM {t}_up WHERE id = 1; CLUSTER {t}_up USING {t}_up_pkey;');
compare('alice', 'f', "$pending CLUSTER {t}_late USING nope;");
compare('alice', 'f', "$pending CLUSTER (nope) {t}_late USING {t}_late_pkey;");
compare('alice', 'f', "$pending CLUSTER {t}_late;");
compare('alice', 'f', "$pending CLUSTER {t}_up USING {t}_up_pkey; SELECT 'clustered';");
compare('alice', 'f', q{CLUSTER {t}_late USING {t}_late_pkey; SELECT 'clustered';});
compare('alice', 'f', "$pending CLUSTER {t}_late;");
my $cursor = 'BEGIN; DECLARE c CURSOR FOR SELECT id FROM {t}_up; FETCH 1 FROM c;';
compare('alice', 'main', "$cursor TRUNCATE {t}_up;");
compare('alice', 'f', "$cursor TRUNCATE {t}_late, {t}_up;");
compare('alice', 'f', "$cursor CLUSTER {t}_up USING {t}_up_pkey;");
compare('bob', 'f', "$cursor TRUNCATE {t}_up;");
compare('alice', 'f', "$cursor TRUNCATE {t}_late; SELECT count(*) FROM {t}_late;");
compare('alice', 'f', 'BEGIN; DECLARE c CURSOR FOR SELECT id FROM {t}_late; INSERT INTO {t}_late VALUES (2, 99); TRUNCATE {t}_late;');
compare('alice', 'f', 'BEGIN; DECLARE c CURSOR FOR SELECT id FROM {t}_late; CLOSE c; TRUNCATE {t}_late; SELECT count(*) FROM {t}_late;');
compare('alice', 'f', 'TRUNCATE {t}_again;');

my $linked = q{CREATE TABLE {t}_top (id int PRIMARY KEY, tip int);
CREATE TABLE {t}_mid (id int PRIMARY KEY, top int NOT NULL REFERENCES {t}_top ON DELETE SET NULL);
CREATE TABLE {t}_low (id int PRIMARY KEY, mid int REFERENCES {t}_mid ON DELETE CASCADE, up int REFERENCES {t}_low DEFERRABLE INITIALLY DEFERRED);
INSERT INTO {t}_top VALUES (1, 1), (2, 2); INSERT INTO {t}_mid VALUES (1, 1), (2, 2); INSERT INTO {t}_low VALUES (1, 1, NULL), (2, 2, 1);
ALTER TABLE {t}_top ADD CONSTRAINT {t}_top_tip FOREIGN KEY (tip) REFERENCES {t}_low DEFERRABLE INITIALLY DEFERRED;
CREATE TABLE {t}_bare (id int PRIMARY KEY, ser serial, CONSTRAINT {t}_bare_fk FOREIGN KEY (ser) REFERENCES {t}_top);
CREATE TABLE {t}_kept (id int PRIMARY KEY);
CREATE TABLE {t}_side (id int PRIMARY KEY, kept int REFERENCES {t}_kept);
INSERT INTO {t}_kept VALUES (1); INSERT INTO {t}_side VALUES (1, 1);
CREATE TABLE {t}_fired (what text);
CREATE FUNCTION {t}_fired() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN INSERT INTO {t}_fired VALUES (replace(TG_TABLE_NAME, ''items_p_'', ''items_'') || '' '' || TG_WHEN || '' '' || TG_OP); RETURN NULL; END';
CREATE TRIGGER before_it BEFORE TRUNCATE ON {t}_top FOR EACH STATEMENT EXECUTE FUNCTION {t}_fired();
CREATE TRIGGER after_it AFTER TRUNCATE ON {t}_mid FOR EACH STATEMENT EXECUTE FUNCTION {t}_fired();
CREATE TRIGGER of_rows AFTER DELETE OR UPDATE ON {t}_mid FOR EACH STATEMENT EXECUTE FUNCTION {t}_fired();
CREATE TRIGGER of_rows AFTER DELETE OR UPDATE ON {t}_low FOR EACH STATEMENT EXECUTE FUNCTION {t}_fired();
GRANT TRUNCATE ON {t}_top, {t}_low TO bob;};
is(errors_only(plain(q{SELECT rowbranch.drop_branch('f')}, on_table($linked, 'items'), on_table($linked, 'items_p'),
			q{SELECT rowbranch.enable('items_' || n) FROM unnest('{top,mid,low,bare,kept}'::text[]) n}, q{SELECT rowbranch.create_branch('f')})),
	'', 'enable() of the linked tables');
my $after = 'SELECT (SELECT count(*) FROM {t}_top), (SELECT count(*) FROM {t}_mid), (SELECT count(*) FROM {t}_low), (SELECT count(*) FROM {t}_kept), '
  . '(SELECT count(*) FROM {t}_side), (SELECT count(*) FROM {t}_up), (SELECT count(*) FROM {t}_late); SELECT what FROM {t}_fired; SET CONSTRAINTS ALL IMMEDIATE; ROLLBACK;';
for my $branch ('main', 'f')
{
	for my $list ('{t}_up', '{t}_up, {t}_late', '{t}_late, {t}_up', '{t}_up CASCADE', '{t}_late CASCADE', '{t}_top', '{t}_top, {t}_mid', '{t}_mid', '{t}_low',
		'{t}_top, {t}_mid, {t}_low, {t}_bare', '{t}_bare, {t}_low, {t}_mid, {t}_top', '{t}_mid, {t}_bare, {t}_top, {t}_low', '{t}_top CASCADE', '{t}_low CASCADE',
		'{t}_mid, {t}_mid CASCADE', '{t}_bare CASCADE', '{t}_kept', '{t}_kept, {t}_side', '{t}_side, {t}_kept', '{t}_kept CASCADE',
		'{t}_kept, {t}_up, {t}_top CASCADE')
	{
		compare('postgres', $branch, "BEGIN; TRUNCATE $list; $after");
	}
	compare('postgres', $branch, 'BEGIN; TRUNCATE {t}_up, {t}_late; INSERT INTO {t}_late VALUES (9, 1); SET CONSTRAINTS ALL IMMEDIATE;');
	compare('postgres', $branch, 'BEGIN; TRUNCATE {t}_top CASCADE; ROLLBACK; BEGIN; DELETE FROM {t}_mid WHERE id = 2; SELECT what FROM {t}_fired ORDER BY 1;');
	compare('bob', $branch, 'TRUNCATE {t}_top CASCADE;');
	compare('bob', $branch, 'TRUNCATE {t}_top;');
	compare('postgres', $branch, "$cursor TRUNCATE {t}_up, {t}_late CASCADE;");
	compare('postgres', $branch, 'BEGIN; DECLARE c CURSOR FOR SELECT id FROM {t}_late; FETCH c; TRUNCATE {t}_up CASCADE;');
}
is(errors_only(code('f', 'postgres', 'TRUNCATE items_top RESTART IDENTITY CASCADE')), 'ERROR:  0A000',
	'TRUNCATE ... RESTART IDENTITY CASCADE that reaches a table with a sequence');

sub truncate_beside
{
	my ($hold, $then, $truncate) = @_;
	my $holder = $node->background_psql('postgres', on_error_stop => 0);
	$holder->query_safe('\set VERBOSITY sqlstate');
	$holder->query_safe('BEGIN');
	$holder->query_safe($hold);
	my $out = '';
	my $run = IPC::Run::start([ $node->installed_command('psql'), '-X', '-q', '-A', '-t', '-v', 'VERBOSITY=sqlstate', '-d', $node->connstr('postgres'),
			'-c', q{SET rowbranch.branch = 'main'}, '-c', q{SET deadlock_timeout = '1h'}, '-c', 'SET ROLE postgres', '-c', $truncate ], '<', \undef, '>&', \$out);
	$node->poll_query_until('postgres', q{SELECT count(*) > 0 FROM pg_stat_activity WHERE datname = 'postgres' AND wait_event_type = 'Lock'})
	  or die 'TRUNCATE never waited';
	$holder->query($then);
	my ($code) = $holder->{stderr} =~ /ERROR: *([0-9A-Z]{5})/;
	$holder->query('COMMIT');
	$holder->quit;
	$run->finish;
	$out =~ s/\n+\z//;
	return "the other session: " . ($code // 'ok') . "\n$out";
}

plain('CREATE TABLE items_pub (id int PRIMARY KEY)', 'CREATE TABLE items_sub (id int PRIMARY KEY, pub int REFERENCES items_pub, n int, up int REFERENCES items_sub)',
	'CREATE TABLE items_leaf (id int PRIMARY KEY, sub int REFERENCES items_sub)', 'INSERT INTO items_pub VALUES (1)', 'INSERT INTO items_sub VALUES (1, 1, 0)',
	'INSERT INTO items_leaf VALUES (1, 1)', q{SELECT rowbranch.drop_branch('f')}, q{SELECT rowbranch.enable('items_' || n) FROM unnest('{pub,sub,leaf}'::text[]) n});
is(truncate_beside('UPDATE items_sub SET n = n + 1', 'INSERT INTO items_sub VALUES (2, 1, 0)', 'TRUNCATE items_pub, items_sub, items_leaf') . "\n"
	  . run('main', 'postgres', 'SELECT (SELECT count(*) FROM items_pub), (SELECT count(*) FROM items_sub), (SELECT count(*) FROM items_leaf)'),
	"the other session: ok\nERROR:  23503\n1|2|1", 'a referencing row that commits while TRUNCATE waits is not left without its row');
plain('CREATE TABLE items_ring (id int PRIMARY KEY, back int)', 'CREATE TABLE items_back (id int PRIMARY KEY, ring int REFERENCES items_ring, n int)',
	'INSERT INTO items_ring VALUES (1, 1)', 'INSERT INTO items_back VALUES (1, 1, 0)', 'ALTER TABLE items_ring ADD FOREIGN KEY (back) REFERENCES items_back',
	q{SELECT rowbranch.enable('items_ring'), rowbranch.enable('items_back')});
is(truncate_beside('UPDATE items_back SET n = n + 1', 'INSERT INTO items_back VALUES (2, 1, 0)', 'TRUNCATE items_ring, items_back')
	  . run('main', 'postgres', 'SELECT (SELECT count(*) FROM items_ring), (SELECT count(*) FROM items_back)'),
	"the other session: 40P01\n0|0", 'a row written in a ring of tables while TRUNCATE waits deadlocks, and TRUNCATE still empties both');

my $leaf_holder = $node->background_psql('postgres');
$leaf_holder->query_safe('BEGIN');
$leaf_holder->query_safe('UPDATE items_leaf SET id = id');
is(psql_out('-v', 'VERBOSITY=sqlstate', '-c', 'SET lock_timeout = 200', '-c', 'TRUNCATE items_pub, items_sub, items_leaf', '-c', 'DELETE FROM items_pub'),
	"ERROR:  55P03\nERROR:  23503", 'a TRUNCATE that times out leaves the key checked for the rest of the session');
$leaf_holder->query_safe('ROLLBACK');
$leaf_holder->quit;
is(errors_only(code('main', 'postgres', 'TRUNCATE items_pub CASCADE'))
	  . run('main', 'postgres', 'SELECT (SELECT count(*) FROM items_pub), (SELECT count(*) FROM items_sub), (SELECT count(*) FROM items_leaf)'),
	'0|0|0', 'TRUNCATE CASCADE once nothing holds the rows');

done_testing();
