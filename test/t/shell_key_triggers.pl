use strict;
use warnings FATAL => 'all';
use IPC::Run;
use Time::HiRes qw(usleep);
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('key_triggers');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
my $database = 'rb_key_triggers';
$node->safe_psql('postgres', "CREATE DATABASE $database");

sub psql_command
{
	my (@args) = @_;
	return [ $node->installed_command('psql'), '-X', '-A', '-t', '-d', $node->connstr($database), @args ];
}

sub plain_names
{
	my ($out) = @_;
	$out =~ s/(items|kept|seen|linked|tagged)_[fm]/$1/g;
	$out =~ s/\n+\z//;
	return $out;
}

sub run_on
{
	my ($branch, $sql) = @_;
	my $out = '';
	IPC::Run::run(psql_command('-q', '-v', 'VERBOSITY=sqlstate', '-c', "SET rowbranch.branch = '$branch'", '-c', $sql), '<', \undef, '>&', \$out);
	return plain_names($out);
}

sub tag_on
{
	my ($branch, $sql) = @_;
	my $out = '';
	IPC::Run::run(psql_command('-c', "SET rowbranch.branch = '$branch'", '-c', $sql), '<', \undef, '>&', \$out);
	my @lines = split /\n/, $out;
	return @lines ? $lines[-1] : '';
}

sub logged { return run_on($_[0], "DELETE FROM log; $_[1] SELECT line FROM log ORDER BY seq;"); }

sub sorted { return join("\n", sort split /\n/, $_[0]); }

sub as_is { return $_[0]; }

sub on_table
{
	my ($text, $table) = @_;
	$text =~ s/\{t\}/$table/g;
	return $text;
}

sub with_value
{
	my ($text, $name, $value) = @_;
	$text =~ s/\{$name\}/$value/g;
	return $text;
}

sub report
{
	my ($label, $plain, $enabled) = @_;
	is($enabled, $plain, $label);
}

sub compare
{
	my ($shape, $table, $order) = @_;
	$order //= \&as_is;
	for my $branch ('f', 'main')
	{
		my $suffix = $branch eq 'f' ? 'f' : 'm';
		my $twin = "${table}_$suffix";
		report("same on $branch: $shape", $order->(logged('main', with_value(on_table($shape, $twin), 's', $suffix))),
			$order->(logged($branch, with_value(on_table($shape, $table), 's', "e$suffix"))));
	}
}

sub raced
{
	my ($branch, $table, $first, $second, $k) = @_;
	$node->safe_psql($database, 'DELETE FROM log');
	my $holder = $node->background_psql($database, on_error_stop => 0);
	$holder->query_safe('SET client_min_messages = warning');
	$holder->query_safe("SET rowbranch.branch = '$branch'");
	$holder->query_safe('BEGIN');
	$holder->query_safe($first);
	my $out = '';
	my $run = IPC::Run::start(psql_command('-q', '-v', 'VERBOSITY=sqlstate', '-c', "SET rowbranch.branch = '$branch'", '-c', $second),
		'<', \undef, '>&', \$out);
	my $deadline = time + $PostgreSQL::Test::Utils::timeout_default;
	while ($run->pumpable
		&& $node->safe_psql('postgres', "SELECT count(*) = 0 FROM pg_stat_activity WHERE datname = '$database' AND wait_event_type = 'Lock'") eq 't'
		&& time < $deadline)
	{
		$run->pump_nb;
		usleep(20_000);
	}
	$holder->query_safe('COMMIT');
	$holder->quit;
	$run->finish;
	my $after = run_on($branch, "SELECT * FROM $table WHERE id IN ($k, $k + 100, $k + 200) ORDER BY id");
	my $log = $node->safe_psql($database, 'SELECT line FROM log ORDER BY seq');
	return 'returned [' . plain_names($out) . "] afterwards [$after] logged [$log]";
}

sub race
{
	my ($first_shape, $second_shape, $i) = @_;
	for my $case ([ 'f', 'items_f', 40 + $i ], [ 'f', 'items_f', 50 + $i ], [ 'main', 'items_m', 60 + $i ])
	{
		my ($branch, $twin, $key) = @$case;
		my $first = with_value($first_shape, 'k', $key);
		my $second = with_value($second_shape, 'k', $key);
		report("same on $branch, key $key: $first then $second",
			raced('main', $twin, on_table($first, $twin), on_table($second, $twin), $key),
			raced($branch, 'items', on_table($first, 'items'), on_table($second, 'items'), $key));
	}
}

sub plan_shape
{
	my ($expected, $sql) = @_;
	my $plan = $node->safe_psql($database, "SET rowbranch.branch = 'f';\nEXPLAIN (COSTS OFF) $sql");
	my ($shape) = $plan =~ /^((?:Insert on|Update on) [a-z_]+)/m;
	$shape =~ s/_[0-9]*$// if defined $shape;
	is($shape, $expected, "plan $expected: $sql");
}

my $functions = q{CREATE TABLE log (seq serial PRIMARY KEY, line text);
CREATE FUNCTION say() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  INSERT INTO log (line) VALUES (concat_ws(' ', TG_NAME, TG_WHEN, TG_OP, pg_trigger_depth(), to_jsonb(OLD) ->> 'id', to_jsonb(OLD) ->> 'note',
                                           '>', to_jsonb(NEW) ->> 'id', to_jsonb(NEW) ->> 'note'));
  RETURN coalesce(NEW, OLD); END $$;
CREATE FUNCTION alter_row() RETURNS trigger LANGUAGE plpgsql AS $$ DECLARE here bigint; BEGIN
  EXECUTE format('SELECT count(*) FROM %I WHERE id = $1', TG_TABLE_NAME) USING OLD.id INTO here;
  INSERT INTO log (line) VALUES (concat_ws(' ', TG_NAME, 'sees', here, 'row with the old key'));
  IF OLD.note LIKE 'stay%' THEN RETURN NULL; END IF;
  IF OLD.note LIKE 'further%' THEN NEW.id := NEW.id + 1000; END IF;
  NEW.note := NEW.note || '+b';
  RETURN NEW; END $$;
CREATE FUNCTION say_tables() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  INSERT INTO log (line) SELECT concat_ws(' ', TG_NAME, TG_OP, NEW.id, (SELECT string_agg(id || ':' || note, ',' ORDER BY id) FROM was),
                                          '>', (SELECT string_agg(id || ':' || note, ',' ORDER BY id) FROM now));
  RETURN NULL; END $$;
CREATE FUNCTION count_up() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  EXECUTE format('UPDATE %I SET n = n + 1 WHERE id = 100', TG_TABLE_NAME);
  IF OLD.note = 'old' THEN RETURN OLD; END IF;
  RETURN NEW; END $$;
CREATE SEQUENCE draws_f START 2000; CREATE SEQUENCE draws_m START 2000; CREATE SEQUENCE draws_ef START 2000; CREATE SEQUENCE draws_em START 2000;};
my $triggers = q{CREATE TABLE {t} (id int PRIMARY KEY, note text, n int, code text UNIQUE);
INSERT INTO {t} SELECT k, 'v' || k, k, 'c' || k FROM generate_series(1, 70) k;
CREATE TRIGGER b_all BEFORE INSERT OR UPDATE OR DELETE ON {t} FOR EACH ROW EXECUTE FUNCTION say();
CREATE TRIGGER a_all AFTER INSERT OR UPDATE OR DELETE ON {t} FOR EACH ROW EXECUTE FUNCTION say();
CREATE TRIGGER a_key AFTER UPDATE OF id ON {t} FOR EACH ROW EXECUTE FUNCTION say();
CREATE TRIGGER b_key BEFORE UPDATE OF id ON {t} FOR EACH ROW EXECUTE FUNCTION say();
CREATE TRIGGER a_note AFTER UPDATE OF note ON {t} FOR EACH ROW EXECUTE FUNCTION say();
CREATE TRIGGER a_far AFTER UPDATE ON {t} FOR EACH ROW WHEN (NEW.id > OLD.id + 150) EXECUTE FUNCTION say();};
my $altered = q{CREATE TABLE {t} (id int PRIMARY KEY, note text, code int UNIQUE);
INSERT INTO {t} SELECT k, CASE k % 3 WHEN 0 THEN 'stay' WHEN 1 THEN 'go' ELSE 'further' END || k, k FROM generate_series(1, 30) k;
CREATE TRIGGER b_alter BEFORE UPDATE ON {t} FOR EACH ROW EXECUTE FUNCTION alter_row();
CREATE TRIGGER b_then BEFORE UPDATE ON {t} FOR EACH ROW EXECUTE FUNCTION say();
CREATE TRIGGER a_all AFTER INSERT OR UPDATE OR DELETE ON {t} FOR EACH ROW EXECUTE FUNCTION say();};
my $tables = q{CREATE TABLE {t} (id int PRIMARY KEY, note text);
INSERT INTO {t} SELECT k, 'v' || k FROM generate_series(1, 20) k;
CREATE TRIGGER a_rows AFTER UPDATE ON {t} REFERENCING OLD TABLE AS was NEW TABLE AS now FOR EACH ROW EXECUTE FUNCTION say_tables();
CREATE TRIGGER a_inserted AFTER INSERT ON {t} FOR EACH ROW EXECUTE FUNCTION say();};
my $linked = q{CREATE TABLE {t} (id int PRIMARY KEY, n int, note text);
INSERT INTO {t} SELECT k, k, CASE WHEN k = 6 THEN 'old' ELSE 'v' || k END FROM generate_series(1, 10) k;
INSERT INTO {t} VALUES (100, 0, 'count');
CREATE TRIGGER b_count BEFORE UPDATE ON {t} FOR EACH ROW WHEN (OLD.id < 100) EXECUTE FUNCTION count_up();
CREATE TRIGGER a_all AFTER UPDATE ON {t} FOR EACH ROW WHEN (OLD.id < 100) EXECUTE FUNCTION say();};
my $tagged = q{CREATE TABLE {t} (id int PRIMARY KEY, note text);
INSERT INTO {t} SELECT k, 'v' || k FROM generate_series(1, 20) k;
CREATE TRIGGER b_all BEFORE UPDATE ON {t} FOR EACH ROW EXECUTE FUNCTION say();
CREATE TRIGGER a_all AFTER INSERT OR UPDATE ON {t} FOR EACH ROW EXECUTE FUNCTION say();};
my $many = q{CREATE FUNCTION pass() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RETURN NEW; END $$;
CREATE TABLE many (id int PRIMARY KEY, note text);
INSERT INTO many SELECT k, 'n' || k FROM generate_series(1, 60000) k;
CREATE TRIGGER b BEFORE UPDATE ON many FOR EACH ROW EXECUTE FUNCTION pass();
CREATE TRIGGER a AFTER UPDATE ON many FOR EACH ROW EXECUTE FUNCTION pass();};
$node->safe_psql($database, $functions);
$node->safe_psql($database, $many);
for my $set ([ $triggers, 'items' ], [ $altered, 'kept' ], [ $tables, 'seen' ], [ $linked, 'linked' ], [ $tagged, 'tagged' ])
{
	my ($shape, $base) = @$set;
	$node->safe_psql($database, on_table($shape, $_)) for ($base, "${base}_f", "${base}_m");
}
$node->safe_psql($database, 'CREATE EXTENSION pg_rowbranch;');
$node->safe_psql($database, "SELECT rowbranch.enable('$_');") for qw(items kept seen linked tagged many);
$node->safe_psql($database, join("\n", q{SELECT rowbranch.create_branch('f');}, 'CREATE ROLE rb_keys;', 'GRANT INSERT, SELECT ON log TO rb_keys;',
		'GRANT USAGE ON SEQUENCE log_seq_seq TO rb_keys;', 'GRANT SELECT (id), UPDATE (id) ON items, items_f, items_m TO rb_keys;'));
my $own = q{UPDATE {t} SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 60;};
run_on('f', on_table($own, 'items'));
run_on('main', on_table($own, 'items_f'));
run_on('f', q{UPDATE kept SET code = -code WHERE id > 15 AND note NOT LIKE 'further%'});
run_on('main', q{UPDATE kept_f SET code = -code WHERE id > 15 AND note NOT LIKE 'further%'});

compare(q{UPDATE {t} SET id = 170 WHERE id = 1 RETURNING id, note;}, 'items');
compare(q{UPDATE {t} SET id = id + 100, note = note || '+' WHERE id IN (2, 3, 21) RETURNING id, note;}, 'items', \&sorted);
compare(q{UPDATE {t} SET id = id, n = 0 WHERE id IN (4, 22) RETURNING id, n;}, 'items', \&sorted);
compare(q{UPDATE {t} SET id = id + 200 WHERE id IN (5, 23) RETURNING *;}, 'items', \&sorted);
compare(q{UPDATE {t} SET id = 7 WHERE id = 6;}, 'items');
compare(q{UPDATE {t} SET id = 500, code = 'c9' WHERE id = 8;}, 'items');
compare(q{UPDATE {t} SET id = id + 100 WHERE id = 999;}, 'items');
compare(q{UPDATE {t} SET id = NULL WHERE id = 10;}, 'items');
compare(q{UPDATE {t} AS x SET id = x.id + y.k FROM (VALUES (9, 150), (24, 250)) y(id, k) WHERE x.id = y.id RETURNING x.id;}, 'items', \&sorted);
compare(q{UPDATE {t} SET id = (SELECT max(id) + 1 FROM {t} s WHERE s.id < 100) WHERE id = 11 RETURNING id;}, 'items');
compare(q{PREPARE p(int) AS UPDATE {t} SET id = id + 300 WHERE id = $1 RETURNING id; EXECUTE p(12); EXECUTE p(25);}, 'items');
compare(q{SET ROLE rb_keys; UPDATE {t} SET id = id + 300 WHERE id = 13 RETURNING id; RESET ROLE;}, 'items');
compare(q{UPDATE {t} SET id = id + 100 WHERE id = 29 RETURNING id, n;}, 'items');
compare(q{UPDATE {t} SET id = nextval('draws_{s}') WHERE id = 14 RETURNING id; SELECT last_value FROM draws_{s};}, 'items');
compare(q{UPDATE {t} SET id = nextval('draws_{s}') WHERE id = 26 RETURNING id; SELECT last_value FROM draws_{s};}, 'items');
compare(q{DO $$ BEGIN UPDATE {t} SET id = id + 600 WHERE id = 15; UPDATE {t} SET id = id - 600 WHERE id = 615; END $$;}, 'items');
compare(q{BEGIN; SAVEPOINT s; UPDATE {t} SET id = id + 700 WHERE id = 16; ROLLBACK TO s; UPDATE {t} SET id = id + 800 WHERE id = 16; COMMIT;}, 'items');
compare(q{DO $$ DECLARE new record; old record; BEGIN SELECT 1300 AS k, 'named' AS s INTO new; SELECT 34 AS k INTO old;
  UPDATE {t} SET id = new.k, note = new.s WHERE id = old.k; END $$;}, 'items');
compare(q{UPDATE {t} SET note = 'other' WHERE id = 17;}, 'items');
compare(q{DELETE FROM {t} WHERE id = 18;}, 'items');
compare(q{INSERT INTO {t} VALUES (18, 'back', 18, 'c18');}, 'items');
compare(q{UPDATE {t} SET id = 218 WHERE id = 18 RETURNING id, note;}, 'items');
compare(q{SELECT * FROM {t} ORDER BY id;}, 'items');
compare(q{UPDATE {t} SET id = id + 100 WHERE id IN (1, 2, 3) RETURNING id, note, code;}, 'kept', \&sorted);
compare(q{UPDATE {t} SET id = id + 100, note = 'stay here' WHERE id IN (16, 17, 18) RETURNING id, note, code;}, 'kept', \&sorted);
compare(q{UPDATE {t} SET id = id + 100 WHERE id IN (6, 9);}, 'kept', \&sorted);
compare(q{UPDATE {t} SET id = 1105 WHERE id = 8;}, 'kept');
compare(q{UPDATE {t} SET id = 105 WHERE id = 5;}, 'kept');
compare(q{SELECT * FROM {t} ORDER BY id;}, 'kept');
compare(q{UPDATE {t} SET id = id + 100 WHERE id IN (1, 2);}, 'seen', \&sorted);
compare(q{UPDATE {t} SET id = 103, note = 'x' WHERE id = 3;}, 'seen');
compare(q{UPDATE {t} SET id = id + 200 WHERE id IN (1, 2, 3);}, 'linked', \&sorted);
compare(q{UPDATE {t} SET id = id + 200 WHERE id = 6 RETURNING id, n;}, 'linked');
compare(q{UPDATE {t} SET id = id + 200 WHERE id IN (4, 5, 6) RETURNING id;}, 'linked', \&sorted);
compare(q{SELECT * FROM {t} ORDER BY id;}, 'linked');
my $upsert = q{WITH up AS (INSERT INTO {u} VALUES (9, 'up'), (40, 'new') ON CONFLICT (id) DO UPDATE SET note = excluded.note || {u}.note RETURNING id)
    UPDATE {t} SET id = id + 1100 WHERE id IN (31, 33) AND EXISTS (SELECT 1 FROM up) RETURNING id;};
for my $pair ([ 'f', 'items_f', 'tagged_f' ], [ 'main', 'items_m', 'tagged_m' ])
{
	my ($branch, $twin, $twin_tagged) = @$pair;
	report("same on $branch: $upsert", sorted(logged('main', with_value(on_table($upsert, $twin), 'u', $twin_tagged))),
		sorted(logged($branch, with_value(on_table($upsert, 'items'), 'u', 'tagged'))));
}
compare(q{SELECT * FROM {t} ORDER BY id;}, 'tagged');
compare(q{SELECT * FROM {t} ORDER BY id;}, 'seen');
for my $pair ([ 'f', 'items_f' ], [ 'main', 'items_m' ])
{
	my ($branch, $twin) = @$pair;
	report("same on $branch: tag", tag_on('main', "UPDATE $twin SET id = id + 900 WHERE id IN (19, 20)"),
		tag_on($branch, 'UPDATE items SET id = id + 900 WHERE id IN (19, 20)'));
}
report('same on f: 20000 rows within 30 seconds', 'UPDATE 20000',
	tag_on('f', q{SET statement_timeout = '30s'; UPDATE many SET id = id + 1000000 WHERE id <= 20000;}));

race(q{UPDATE {t} SET note = note || '+A' WHERE id = {k};}, q{UPDATE {t} SET id = id + 100, n = n + 1 WHERE id = {k} RETURNING id, note, n;}, 1);
race(q{UPDATE {t} SET note = note || '+A' WHERE id = {k};}, q{UPDATE {t} SET id = id + 100 WHERE id = {k} AND note NOT LIKE '%+A' RETURNING id;}, 2);
race(q{DELETE FROM {t} WHERE id = {k};}, q{UPDATE {t} SET id = id + 100 WHERE id = {k} RETURNING id;}, 3);
race(q{UPDATE {t} SET id = id + 100 WHERE id = {k};}, q{UPDATE {t} SET note = note || '+B' WHERE id = {k} RETURNING note;}, 4);
race(q{UPDATE {t} SET id = id + 100 WHERE id = {k};}, q{UPDATE {t} SET id = id + 200 WHERE id = {k} RETURNING id;}, 5);
plan_shape('Insert on items', q{UPDATE items SET id = id + 100 WHERE id = 30 RETURNING id;});

my $moved = 'SELECT * FROM items WHERE id IN (27, 28, 1027, 1028) ORDER BY id';
$node->safe_psql($database, q{SELECT rowbranch.create_branch('g', 'f');});
my $before = run_on('g', $moved);
run_on('f', q{UPDATE items SET id = id + 1000, note = note || '+f' WHERE id IN (27, 28)});
report('same on g: rows of g after f moved two of the rows g forked with', $before, run_on('g', $moved));

done_testing();
