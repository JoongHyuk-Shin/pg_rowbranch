use strict;
use warnings FATAL => 'all';
use IPC::Run;
use Time::HiRes qw(usleep);
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('unique_races');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;

sub psql_command
{
	my (@statements) = @_;
	return [ $node->installed_command('psql'), '-X', '-q', '-A', '-t', '-d', $node->connstr('postgres'), map { ('-c', $_) } @statements ];
}

sub plain_out
{
	my $out = '';
	IPC::Run::run(psql_command(@_), '<', \undef, '>&', \$out);
	$out =~ s/\n+\z//;
	return $out;
}

sub cleaned
{
	my ($out) = @_;
	$out =~ s/(items|cards|shops|rooms)_[fm]/$1/g;
	return join("\n", sort split /\n/, $out);
}

sub run
{
	my ($branch, $sql) = @_;
	return cleaned(plain_out("SET rowbranch.branch = '$branch'", '\set VERBOSITY sqlstate', $sql));
}

sub on_table
{
	my ($text, $table) = @_;
	$text =~ s/\{t\}/$table/g;
	return $text;
}

sub keyed
{
	my ($text, $k) = @_;
	$text =~ s/\{k\}/$k/g;
	return $text;
}

sub report
{
	my ($where, $name, $plain, $enabled) = @_;
	is($enabled, $plain, "on $where: $name");
}

sub compare_on
{
	my ($table, $sql) = @_;
	for my $pair ([ 'f', "${table}_f" ], [ 'main', "${table}_m" ])
	{
		my ($branch, $twin) = @$pair;
		report($branch, $sql, run('main', on_table($sql, $twin)), run($branch, on_table($sql, $table)));
	}
}

sub compare { compare_on('items', $_[0]); }
sub upsert { compare_on('shops', $_[0]); }
sub apart { compare_on('rooms', $_[0]); }

sub waiting_on_lock
{
	return $node->safe_psql('postgres', q{SELECT count(*) > 0 FROM pg_stat_activity WHERE datname = 'postgres' AND wait_event_type = 'Lock'}) eq 't';
}

sub holding
{
	my ($branch, $statement) = @_;
	my $holder = $node->background_psql('postgres', on_error_stop => 0);
	$holder->query_safe('SET client_min_messages = warning');
	$holder->query_safe("SET rowbranch.branch = '$branch'");
	$holder->query_safe('BEGIN');
	$holder->query($statement);
	return $holder;
}

sub raced
{
	my ($branch, $table, $first, $second, $key) = @_;
	my ($before, $after) = split /\s*SELECT pg_sleep\(1\);\s*/, $first, 2;
	my $holder = holding($branch, $before);
	my $out = '';
	my $run = IPC::Run::start(psql_command("SET rowbranch.branch = '$branch'", '\set VERBOSITY sqlstate', $second), '<', \undef, '>&', \$out);
	my $deadline = time + $PostgreSQL::Test::Utils::timeout_default;
	while ($run->pumpable && !waiting_on_lock() && time < $deadline)
	{
		$run->pump_nb;
		usleep(20_000);
	}
	$holder->query($after) if defined $after;
	$holder->query('COMMIT');
	$holder->quit;
	$run->finish;
	$out =~ s/\n+\z//;
	return 'returned [' . cleaned($out) . '] afterwards [' . run($branch, "SELECT * FROM $table WHERE id IN ($key, $key + 100, $key + 200) ORDER BY id") . ']';
}

sub race
{
	my ($table, $first_shape, $second_shape, $i) = @_;
	for my $case ([ 'f', "${table}_f", 30 + $i ], [ 'f', "${table}_f", 50 + $i ], [ 'main', "${table}_m", 70 + $i ])
	{
		my ($branch, $twin, $k) = @$case;
		my ($first, $second) = (keyed($first_shape, $k), keyed($second_shape, $k));
		report("$branch, key $k", "$first then $second", raced('main', $twin, on_table($first, $twin), on_table($second, $twin), $k),
			raced($branch, $table, on_table($first, $table), on_table($second, $table), $k));
	}
}

sub held
{
	my ($branch, $hold, $tried) = @_;
	my $holder = holding($branch, $hold);
	my $out = run($branch, "SET lock_timeout = '300ms'; $tried");
	$holder->query('COMMIT');
	$holder->quit;
	return $out;
}

sub plan_is
{
	my ($shape, $sql) = @_;
	my ($found) = map { /^((?:Insert on|Update on|Delete on|Merge on) [a-z_]+)/ ? $1 : () } split /\n/, run('f', "EXPLAIN (COSTS OFF) $sql");
	$found //= '';
	$found =~ s/_[0-9]*$//;
	is($found, $shape, "plan $shape: $sql");
}

sub pgbench
{
	my ($branch, $clients, $transactions, $script) = @_;
	my $file = $node->basedir . '/bench.sql';
	open(my $fh, '>', $file) or die "cannot write $file";
	print $fh $script;
	close $fh;
	local $ENV{PGOPTIONS} = "-c rowbranch.branch=$branch";
	my ($out, $err) = ('', '');
	IPC::Run::run([ $node->installed_command('pgbench'), '-n', '-c', $clients, '-t', $transactions, '-f', $file, $node->connstr('postgres') ],
		'<', \undef, '>', \$out, '2>', \$err);
	return $err;
}

my $items = q{CREATE TABLE {t} (id int PRIMARY KEY, val text NOT NULL, n int NOT NULL DEFAULT 0, code text UNIQUE);
INSERT INTO {t} (id, val, code) SELECT k, 'v' || k, 'c' || k FROM generate_series(1, 90) k;};
my $cards = q{CREATE TABLE {t} (id int PRIMARY KEY, email text NOT NULL, gone boolean NOT NULL DEFAULT false, slot int, n int NOT NULL DEFAULT 0);
CREATE UNIQUE INDEX {t}_email ON {t} (lower(email));
CREATE UNIQUE INDEX {t}_slot ON {t} (slot) WHERE NOT gone;
INSERT INTO {t} (id, email, slot) SELECT k, 'U' || k || '@x', k FROM generate_series(1, 90) k;};
my $shops = <<'SQL';
CREATE TABLE {t}_groups (id int PRIMARY KEY);
INSERT INTO {t}_groups SELECT generate_series(1, 5);
CREATE TABLE {t} (id int PRIMARY KEY, code text, note text, n int NOT NULL DEFAULT 0, group_id int REFERENCES {t}_groups, CONSTRAINT {t}_code UNIQUE (code));
CREATE UNIQUE INDEX {t}_note ON {t} (lower(note)) WHERE n < 100;
CREATE TABLE {t}_fired (n serial PRIMARY KEY, what text);
CREATE FUNCTION {t}_note() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  INSERT INTO {t}_fired (what) VALUES (concat_ws(' ', TG_WHEN, TG_OP, CASE WHEN TG_OP = 'UPDATE' THEN concat(OLD.id, OLD.note) END, concat(NEW.id, NEW.note)));
  RETURN NEW; END $$;
CREATE FUNCTION {t}_put(c text) RETURNS text LANGUAGE plpgsql AS $$ BEGIN
  INSERT INTO {t} (id, code, note) VALUES (950, c, 'inner') ON CONFLICT (code) DO UPDATE SET note = 'inner'; RETURN 'outer'; END $$;
INSERT INTO {t} (id, code, note, group_id) SELECT k, 's' || k, 'n' || k, CASE k WHEN 10 THEN 5 END FROM generate_series(1, 90) k;
CREATE TRIGGER before_row BEFORE INSERT OR UPDATE ON {t} FOR EACH ROW WHEN (NEW.n = 7) EXECUTE FUNCTION {t}_note();
CREATE TRIGGER after_row AFTER INSERT OR UPDATE ON {t} FOR EACH ROW WHEN (NEW.n = 7) EXECUTE FUNCTION {t}_note();
SQL
my $rooms = <<'SQL';
CREATE TABLE {t} (id int PRIMARY KEY, during int4range, tag text, note text, n int NOT NULL DEFAULT 0, CONSTRAINT {t}_apart EXCLUDE USING gist (during WITH &&),
  CONSTRAINT {t}_tag EXCLUDE (lower(tag) WITH =) WHERE (n < 100));
CREATE TABLE {t}_fired (n serial PRIMARY KEY, what text);
CREATE FUNCTION {t}_note() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  IF TG_WHEN = 'BEFORE' AND NEW.note LIKE 'to %' THEN NEW.during := substr(NEW.note, 4)::int4range; END IF;
  INSERT INTO {t}_fired (what) VALUES (concat_ws(' ', TG_WHEN, TG_OP, NEW.id, NEW.during)); RETURN NEW; END $$;
INSERT INTO {t} (id, during, tag, note) SELECT k, int4range(k * 10, k * 10 + 5), 'T' || k, 'n' || k FROM generate_series(1, 90) k;
CREATE TRIGGER before_row BEFORE INSERT ON {t} FOR EACH ROW WHEN (NEW.note LIKE 'to %') EXECUTE FUNCTION {t}_note();
CREATE TRIGGER after_row AFTER INSERT ON {t} FOR EACH ROW WHEN (NEW.note LIKE 'to %') EXECUTE FUNCTION {t}_note();
SQL
$node->safe_psql('postgres', join("\n", 'CREATE EXTENSION pg_rowbranch;',
		(map { on_table($items, $_) } qw(items items_f items_m)), (map { on_table($cards, $_) } qw(cards cards_f cards_m)),
		(map { on_table($shops, $_) } qw(shops shops_f shops_m)), (map { on_table($rooms, $_) } qw(rooms rooms_f rooms_m)),
		'CREATE TABLE halls (id int PRIMARY KEY, during int4range, CONSTRAINT halls_apart EXCLUDE USING gist (during WITH &&));',
		'INSERT INTO halls SELECT k, int4range(k * 10, k * 10 + 5) FROM generate_series(1, 20000) k;', q{SELECT rowbranch.enable('halls');}, 'ANALYZE halls;',
		map({ "SELECT rowbranch.enable('$_');" } qw(items cards rooms_fired rooms shops_groups shops_fired shops)),
		q{SELECT rowbranch.create_branch('f');},
		'CREATE ROLE rb_codes;', 'GRANT SELECT (id, code), UPDATE (code) ON items, items_f, items_m TO rb_codes;',
		'CREATE ROLE rb_vals;', 'GRANT SELECT (id, val), UPDATE (val) ON items, items_f, items_m TO rb_vals;',
		'CREATE ROLE rb_few;', 'GRANT SELECT (id, code), INSERT (id, code), UPDATE (code) ON shops, shops_f, shops_m TO rb_few;',
		'GRANT SELECT (id, during), INSERT (id, during) ON rooms, rooms_f, rooms_m TO rb_few;'));
report('main', 'tables enabled before the branch', '8', plain_out('SELECT count(*) FROM rowbranch.enabled'));
my $own = 'UPDATE {t} SET n = 1 WHERE id BETWEEN 11 AND 29 OR id BETWEEN 51 AND 69;';
run('f', on_table($own, $_)) for qw(items cards shops rooms);
run('main', on_table($own, $_)) for qw(items_f cards_f shops_f rooms_f);

compare(q{UPDATE {t} SET code = code || '+s' WHERE id IN (1, 11) RETURNING id, code, n;});
compare(q{UPDATE {t} SET code = code, val = val || '+s' WHERE id IN (2, 12) RETURNING *;});
compare(q{UPDATE {t} SET code = 'c4' WHERE id = 3 RETURNING id;});
compare('UPDATE {t} SET code = NULL WHERE id IN (5, 15) RETURNING id, code;');
compare(q{UPDATE {t} SET code = 'c5' WHERE id = 6 RETURNING id, code;});
compare('DELETE FROM {t} WHERE id = 7 RETURNING id;');
compare(q{UPDATE {t} SET code = 'c7' WHERE id = 17 RETURNING id, code;});
compare(q{UPDATE {t} SET code = 'none' WHERE val = 'none' RETURNING id;});
compare(q{UPDATE {t} AS x SET code = s.c FROM (VALUES (8, 'eight'), (18, 'eighteen')) s(k, c) WHERE x.id = s.k RETURNING x.id, x.code;});
compare(q{UPDATE {t} t SET id = s.k + 100, code = t.code || s.c FROM (VALUES (9, '+n'), (19, '+m')) s(k, c) WHERE t.id = s.k RETURNING t.id, t.code;});
compare('UPDATE {t} t SET id = t.id + 100 FROM (VALUES (10), (10), (20)) s(k) WHERE t.id = s.k RETURNING t.id, t.n;');
compare(q{UPDATE {t} t SET id = t.id + 100 FROM (VALUES (21, 'x')) s(k, c) WHERE t.id = s.k RETURNING t.id, s.c;});
compare('UPDATE {t} t SET id = t.id + 100 FROM {t} o WHERE o.id = 22 AND t.id = o.id + 1 RETURNING t.id, t.val;');
compare('UPDATE {t} t SET id = 25 FROM (VALUES (24)) s(k) WHERE t.id = s.k RETURNING t.id;');
compare(q{UPDATE {t} t SET id = s.k + 100, n = '7', val = s.v FROM (VALUES (89, 'x89')) s(k, v) WHERE t.id = s.k RETURNING t.id, t.n, t.val;});
compare(q{UPDATE {t} SET code = 'c36' WHERE id = 4 RETURNING id;});
compare(q{UPDATE {t} SET code = 'c37' WHERE id = 13 RETURNING id;});
compare(q{UPDATE {t} SET code = 'c16' WHERE id = 14 RETURNING id;});
compare(q{MERGE INTO {t} t USING (VALUES (16, 'c38')) s(k, c) ON t.id = s.k WHEN MATCHED THEN UPDATE SET code = s.c;});
compare(q{MERGE INTO {t} t USING (VALUES (16, 'merged16')) s(k, c) ON t.id = s.k WHEN MATCHED THEN UPDATE SET code = s.c RETURNING t.code;});
compare(q{UPDATE {t} SET code = CASE id WHEN 28 THEN 'c29' ELSE 'c28' END WHERE id IN (28, 29) RETURNING id;});
compare(q{SET ROLE rb_codes; UPDATE {t} SET code = code || '+r' WHERE id = 26 RETURNING id, code;});
compare(q{SET ROLE rb_vals; UPDATE {t} SET code = 'r' WHERE id = 27 RETURNING id;});
compare('SELECT id, val, n, code FROM {t} WHERE id < 30 OR id > 100 ORDER BY id;');

race('items', 'UPDATE {t} SET n = n + 1 WHERE id = {k};', q{UPDATE {t} SET code = code || '-b' WHERE id = {k} RETURNING code, n;}, 1);
race('items', q{UPDATE {t} SET code = 'first{k}' WHERE id = {k};}, q{UPDATE {t} SET code = code || '-b' WHERE id = {k} RETURNING code;}, 2);
race('items', q{UPDATE {t} SET code = 'moved{k}' WHERE id = {k};}, q{UPDATE {t} SET code = 'late{k}', n = n + 5 WHERE code = 'c{k}' RETURNING id;}, 3);
race('items', 'DELETE FROM {t} WHERE id = {k};', q{UPDATE {t} SET code = 'gone{k}' WHERE id = {k} RETURNING id;}, 4);
race('items', 'UPDATE {t} SET id = id + 100 WHERE id = {k};', q{UPDATE {t} SET code = 'x{k}' WHERE id = {k} RETURNING id;}, 5);
race('items', 'UPDATE {t} SET n = n + 1 WHERE id = {k};', 'UPDATE {t} t SET id = t.id + 100 FROM (VALUES ({k})) v(k) WHERE t.id = v.k RETURNING t.id, t.n;', 6);
race('items', 'UPDATE {t} SET n = -1 WHERE id = {k};', 'UPDATE {t} t SET id = t.id + 100 FROM (VALUES ({k})) v(k) WHERE t.id = v.k AND t.n >= 0 RETURNING t.id;', 7);
race('items', q{UPDATE {t} SET val = val || '+A' WHERE id = {k};},
	q{UPDATE {t} t SET id = v.k + 200, val = t.val || v.s FROM (VALUES ({k}, '+B')) v(k, s) WHERE t.id = v.k RETURNING t.id, t.val;}, 8);
race('items', 'DELETE FROM {t} WHERE id = {k};', 'UPDATE {t} t SET id = t.id + 100 FROM (VALUES ({k})) v(k) WHERE t.id = v.k RETURNING t.id;', 9);
race('items', 'UPDATE {t} SET n = n + 1 WHERE id = {k};',
	q{UPDATE {t} t SET code = t.code || v.s FROM (VALUES ({k}, '-v')) v(k, s) WHERE t.id = v.k RETURNING t.code, t.n;}, 10);
race('cards', 'UPDATE {t} SET n = n + 1 WHERE id = {k};', q{UPDATE {t} SET email = email || 'b' WHERE id = {k} RETURNING email, n;}, 11);
race('cards', q{UPDATE {t} SET email = 'first{k}@x' WHERE id = {k};}, q{UPDATE {t} SET email = email || 'b' WHERE id = {k} RETURNING email;}, 12);
race('cards', 'UPDATE {t} SET n = n + 1 WHERE id = {k};', 'UPDATE {t} SET gone = true WHERE id = {k} RETURNING gone, n;', 13);
race('cards', 'UPDATE {t} SET gone = true WHERE id = {k};', 'UPDATE {t} SET slot = slot + 1000 WHERE id = {k} AND NOT gone RETURNING slot;', 14);

upsert(q{INSERT INTO {t} (id, code, note) VALUES (201, 's1', 'x') ON CONFLICT (code) DO NOTHING RETURNING id;});
upsert(q{INSERT INTO {t} (id, code, note) VALUES (201, 's11', 'x') ON CONFLICT ON CONSTRAINT {t}_code DO NOTHING RETURNING id;});
upsert(q{INSERT INTO {t} (id, code, note) VALUES (201, 's1', 'x'), (202, 's12', 'y'), (203, 'new203', 'z') ON CONFLICT (code) DO UPDATE SET note = {t}.note || excluded.note || excluded.id RETURNING id, old.note, new.note, n;});
upsert(q{INSERT INTO {t} (id, code, note) VALUES (2, 's3', 'x') ON CONFLICT (code) DO UPDATE SET note = 'given key held' RETURNING id;});
upsert(q{INSERT INTO {t} (id, code, note) VALUES (2, 'new2', 'x') ON CONFLICT (code) DO NOTHING RETURNING id;});
upsert(q{INSERT INTO {t} (id, code, note) VALUES (2, 'new2', 'x') ON CONFLICT (code) DO UPDATE SET n = 1 RETURNING id;});
upsert(q{INSERT INTO {t} (id, code, note) VALUES (4, 's4', 'x') ON CONFLICT (code) DO UPDATE SET note = excluded.note || 4 WHERE {t}.n > 5 RETURNING id;});
upsert(q{INSERT INTO {t} (id, code, note) VALUES (204, 'twice', 'a'), (205, 'twice', 'b') ON CONFLICT (code) DO NOTHING RETURNING id;});
upsert(q{INSERT INTO {t} (id, code, note) VALUES (206, 'both', 'c'), (206, 'both', 'd') ON CONFLICT (code) DO UPDATE SET n = 2;});
upsert(q{INSERT INTO {t} (id, code, note) VALUES (207, 'chain', 'e'), (3, 'chain', 'f') ON CONFLICT (code) DO NOTHING RETURNING id;});
upsert(q{INSERT INTO {t} (id, code, note) VALUES (208, 's5', 'E5') ON CONFLICT (code) DO UPDATE SET note = 'N6' RETURNING id;});
upsert(q{INSERT INTO {t} (id, code, note) VALUES (208, 'new208', 'N6') ON CONFLICT (lower(note)) WHERE n < 100 DO UPDATE SET code = excluded.code RETURNING id, code;});
upsert(q{INSERT INTO {t} (id, code, note, n) VALUES (209, 'new209', 'N6', 100) ON CONFLICT (lower(note)) WHERE n < 100 DO NOTHING RETURNING id;});
upsert(q{INSERT INTO {t} (id, code, note) VALUES (210, 's7', 'x') ON CONFLICT (code) DO UPDATE SET code = 's8' RETURNING id;});
upsert('DELETE FROM {t} WHERE id IN (5, 15, 16, 30) RETURNING id;');
upsert(q{INSERT INTO {t} (id, code, note) VALUES (5, 's5', 'back'), (15, 'new15', 'back15') ON CONFLICT (code) DO NOTHING RETURNING id, note;});
upsert(q{INSERT INTO {t} (id, code, note) VALUES (16, 's8', 'k') ON CONFLICT (code) DO UPDATE SET note = 'the deleted key stays deleted' RETURNING id;});
upsert(q{INSERT INTO {t} (id, code, note) VALUES (211, 'late', 'l'), (16, 'late', 'm') ON CONFLICT (code) DO NOTHING RETURNING id;});
upsert('SELECT id FROM {t} WHERE id = 16;');
upsert(q{INSERT INTO {t} (id, code, note, n) VALUES (30, 'new30', 'fired', 7) ON CONFLICT (code) DO UPDATE SET n = 7 RETURNING id, old.note;});
upsert(q{INSERT INTO {t} (id, code, note, n) VALUES (212, 's9', 'fired9', 7) ON CONFLICT (code) DO UPDATE SET n = 7, note = excluded.note RETURNING id, old.note;});
upsert(q{INSERT INTO {t} (id, code, note, n) VALUES (213, 's9', 'fired10', 7) ON CONFLICT (code) DO NOTHING RETURNING id;});
upsert('SELECT what FROM {t}_fired ORDER BY n;');
upsert(q{INSERT INTO {t} (id, code, note) VALUES (224, 's27', 'x'), (225, 's39', 'y') ON CONFLICT (code) DO UPDATE SET n = 7, note = {t}_put('s40') || {t}.id RETURNING id, note, n;});
upsert('SELECT what FROM {t}_fired ORDER BY n;');
upsert('DELETE FROM {t} WHERE id = 10; DELETE FROM {t}_groups WHERE id = 5;');
upsert(q{INSERT INTO {t} (id, code, group_id) VALUES (10, 's10', 5) ON CONFLICT (code) DO NOTHING RETURNING id;});
upsert(q{INSERT INTO {t} (id, code, group_id) VALUES (10, 's10', 4) ON CONFLICT (code) DO NOTHING RETURNING id;});
upsert(q{INSERT INTO {t} (id, code, group_id) VALUES (214, 's10', 5) ON CONFLICT (code) DO UPDATE SET group_id = excluded.group_id RETURNING id;});
upsert(q{SET ROLE rb_few; INSERT INTO {t} (id, code) VALUES (215, 's17'), (216, 'new216') ON CONFLICT (code) DO UPDATE SET code = excluded.code || 'r' RETURNING id, code;});
upsert(q{SET ROLE rb_few; INSERT INTO {t} (id, code) VALUES (217, 's18'), (218, 'new218') ON CONFLICT ON CONSTRAINT {t}_code DO NOTHING RETURNING id;});
upsert(q{SET ROLE rb_few; INSERT INTO {t} (id, code) VALUES (217, 's18') ON CONFLICT (code) DO UPDATE SET n = 5;});
upsert(q{SET ROLE rb_few; INSERT INTO {t} (id, code) VALUES (217, 's18') ON CONFLICT (code) DO NOTHING RETURNING note;});
upsert(q{WITH up AS (INSERT INTO {t} (id, code, note) VALUES (219, 's20', 'w'), (220, 'new220', 'w2') ON CONFLICT (code) DO UPDATE SET note = 'with' RETURNING id, note) SELECT * FROM up;});
run('main', "CREATE VIEW ${_}_v AS SELECT id, code, note FROM $_; GRANT SELECT, INSERT, UPDATE ON ${_}_v TO rb_vals;") for qw(shops shops_f shops_m);
upsert(q{SET ROLE rb_vals; INSERT INTO {t}_v (id, code, note) VALUES (226, 's38', 'x'), (227, 'new227', 'y') ON CONFLICT (code) DO UPDATE SET note = 'through a view' RETURNING id, note;});
upsert(q{SET ROLE rb_vals; INSERT INTO {t}_v (id, code, note) VALUES (228, 's38', 'x'), (229, 'new229', 'z') ON CONFLICT (code) DO NOTHING RETURNING id;});
upsert(q{INSERT INTO {t} (id, code, note) VALUES (221, 's24', 'x') ON CONFLICT (code) DO UPDATE SET note = excluded::text || {t}::text RETURNING note;});
upsert(q{INSERT INTO {t} (id, code, note) VALUES (221, 's32', 'x') ON CONFLICT (code) DO UPDATE SET note = ROW(excluded.*)::text || ROW({t}.*)::text RETURNING note;});
upsert(q{WITH a AS (INSERT INTO {t} (id, code, note) VALUES (222, 'new222', 'N36') ON CONFLICT (code) DO NOTHING RETURNING id),
  b AS (INSERT INTO {t} (id, code, note) VALUES (223, 'new223', 'x') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT a.id, b.id FROM a, b;});
upsert(q{WITH a AS (INSERT INTO {t} (id, code, note) VALUES (222, 'new222', 'N36') ON CONFLICT (id) DO NOTHING RETURNING id),
  b AS (INSERT INTO {t} (id, code, note) VALUES (223, 'new223', 'x') ON CONFLICT (code) DO NOTHING RETURNING id) SELECT a.id, b.id FROM a, b;});
upsert('SELECT * FROM {t} ORDER BY id;');
for my $table (qw(shops shops_f shops_m))
{
	run('main', "ALTER TABLE $table ENABLE ROW LEVEL SECURITY; CREATE POLICY p_read ON $table FOR SELECT USING (id < 40); "
		  . "CREATE POLICY p_put ON $table FOR INSERT WITH CHECK (id < 500); CREATE POLICY p_up ON $table FOR UPDATE USING (id NOT IN (22, 37)) WITH CHECK (code <> 'barred');");
}
upsert(q{SET ROLE rb_few; INSERT INTO {t} (id, code) VALUES (37, 's25') ON CONFLICT (code) DO UPDATE SET code = excluded.code || 'q' RETURNING id, code;});
upsert(q{SET ROLE rb_few; INSERT INTO {t} (id, code) VALUES (1, 's21'), (2, 's31') ON CONFLICT (code) DO UPDATE SET code = excluded.code || 'p' RETURNING id, code;});
upsert(q{SET ROLE rb_few; INSERT INTO {t} (id, code) VALUES (3, 's22') ON CONFLICT (code) DO UPDATE SET code = 'p';});
upsert(q{SET ROLE rb_few; INSERT INTO {t} (id, code) VALUES (3, 's41') ON CONFLICT (code) DO UPDATE SET code = 'p';});
upsert(q{SET ROLE rb_few; INSERT INTO {t} (id, code) VALUES (3, 's42') ON CONFLICT (code) DO NOTHING;});
upsert(q{SET ROLE rb_few; INSERT INTO {t} (id, code) VALUES (501, 's23') ON CONFLICT (code) DO NOTHING;});
upsert(q{SET ROLE rb_few; INSERT INTO {t} (id, code) VALUES (4, 's23') ON CONFLICT (code) DO UPDATE SET code = 'barred';});
upsert('SELECT * FROM {t} ORDER BY id;');
run('main', 'ALTER TABLE shops DISABLE ROW LEVEL SECURITY; ALTER TABLE shops_f DISABLE ROW LEVEL SECURITY; ALTER TABLE shops_m DISABLE ROW LEVEL SECURITY;');

run('f', q{DELETE FROM shops WHERE id = 31; SELECT rowbranch.create_branch('g', 'f'); INSERT INTO shops (id, code) VALUES (31, 'again31') ON CONFLICT (code) DO NOTHING;});
report('f', 'a child forked before a deleted key was inserted again', 'gone gone 31',
	join(' ', run('g', q{SELECT coalesce((SELECT 'here' FROM shops WHERE id = 31), 'gone')}),
		run('g', q{SELECT coalesce((SELECT 'here' FROM shops WHERE code = 'again31'), 'gone')}), run('f', q{SELECT id FROM shops WHERE code = 'again31'})));
for my $call ('rowbranch.hold_row(s, true)', 'rowbranch.hold_row(s, false)', q{rowbranch.claim_key(s, '{1}')})
{
	report('main', "$call called directly", 'ERROR:  42501', run('main', "SELECT $call FROM shops s LIMIT 1"));
}

race('shops', q{INSERT INTO {t} (id, code) VALUES ({k} + 100, 's{k}') ON CONFLICT (code) DO UPDATE SET code = 'moved{k}';},
	q{INSERT INTO {t} (id, code) VALUES ({k} + 200, 's{k}') ON CONFLICT (code) DO NOTHING RETURNING id;}, 5);
race('shops', q{INSERT INTO {t} (id, code) VALUES ({k} + 100, 'r{k}');},
	q{INSERT INTO {t} (id, code, note) VALUES ({k} + 200, 'r{k}', 'second') ON CONFLICT ON CONSTRAINT {t}_code DO NOTHING RETURNING id;}, 11);
race('shops', q{INSERT INTO {t} (id, code, note) VALUES ({k} + 100, 'r{k}', 'first{k}');},
	q{INSERT INTO {t} (id, code, note) VALUES ({k} + 200, 'r{k}', 'second') ON CONFLICT (code) DO UPDATE SET note = {t}.note || excluded.note RETURNING id, note;}, 12);
race('shops', q{INSERT INTO {t} (id, code, note) VALUES ({k} + 100, 'r{k}', 'Same{k}');},
	q{INSERT INTO {t} (id, code, note) VALUES ({k} + 200, 'q{k}', 'sAME{k}') ON CONFLICT (lower(note)) WHERE n < 100 DO UPDATE SET code = excluded.code RETURNING id, code;}, 13);
race('shops', q{SAVEPOINT a; INSERT INTO {t} (id, code) VALUES ({k} + 100, 'r{k}'); SELECT pg_sleep(1); ROLLBACK TO a;},
	q{INSERT INTO {t} (id, code, note) VALUES ({k} + 200, 'r{k}', 'second{k}') ON CONFLICT (code) DO NOTHING RETURNING id, note;}, 14);
race('shops', 'DELETE FROM {t} WHERE id = {k};', q{INSERT INTO {t} (id, code) VALUES ({k} + 200, 's{k}') ON CONFLICT (code) DO UPDATE SET n = 9 RETURNING id, n;}, 15);
race('shops', 'DELETE FROM {t} WHERE id = {k};', q{INSERT INTO {t} (id, code) VALUES ({k} + 200, 's{k}') ON CONFLICT (code) DO NOTHING RETURNING id;}, 16);
race('shops', 'DELETE FROM {t} WHERE id = {k};', q{INSERT INTO {t} (id, code) VALUES ({k}, 'k{k}') ON CONFLICT (code) DO UPDATE SET n = 9 RETURNING id, n;}, 17);
race('shops', q{UPDATE {t} SET code = 'moved{k}' WHERE id = {k};},
	q{INSERT INTO {t} (id, code) VALUES ({k} + 200, 's{k}') ON CONFLICT (code) DO UPDATE SET n = 9 RETURNING id, n;}, 18);
race('shops', q{UPDATE {t} SET note = note || '+A' WHERE id = {k};},
	q{INSERT INTO {t} (id, code, note) VALUES ({k} + 200, 's{k}', 'B') ON CONFLICT (code) DO UPDATE SET note = {t}.note || '+' || excluded.note RETURNING id, note;}, 19);
race('shops', q{UPDATE {t} SET code = 'moved{k}' WHERE id = {k};}, q{INSERT INTO {t} (id, code) VALUES ({k} + 200, 's{k}') ON CONFLICT (code) DO NOTHING RETURNING id;}, 20);

for my $case ([ 'f', 33 ], [ 'f', 52 ], [ 'main', 73 ])
{
	my ($branch, $k) = @$case;
	report($branch, "DO NOTHING leaves the row that holds the value unlocked (key $k)", '3',
		held($branch, "INSERT INTO shops (id, code) VALUES (900, 's$k') ON CONFLICT (code) DO NOTHING;", "UPDATE shops SET n = 3 WHERE id = $k RETURNING n;"));
}
for my $case ([ 'f', 34 ], [ 'f', 53 ], [ 'main', 74 ])
{
	my ($branch, $k) = @$case;
	report($branch, "DO NOTHING does not wait for a row lock (key $k)", '',
		held($branch, "SELECT id FROM shops WHERE id = $k FOR UPDATE;", "INSERT INTO shops (id, code) VALUES (901, 's$k') ON CONFLICT (code) DO NOTHING RETURNING id;"));
}
plain_out('CREATE SEQUENCE ids START 100000');
for my $branch ('f', 'main')
{
	pgbench($branch, 8, 50, q{\set code random(1, 12)
INSERT INTO shops (id, code, n) VALUES (nextval($$ids$$), $$many$$ || :code, 1) ON CONFLICT (code) DO UPDATE SET n = shops.n + 1;
});
	report($branch, '8 sessions, 50 upserts each of 12 codes', '12|400', run($branch, q{SELECT count(*), sum(n) FROM shops WHERE code LIKE 'many%'}));
}

my $by = 'ON CONFLICT ON CONSTRAINT {t}_apart DO NOTHING';
apart(qq{INSERT INTO {t} (id, during) VALUES (201, '[12,13)'), (202, '[2020,2030)'), (203, '[2025,2035)'), (204, '[2032,2033)'), (205, '[112,113)') $by RETURNING id, during;});
apart(q{INSERT INTO {t} (id, tag) VALUES (206, 't2'), (207, 'new'), (208, 'NEW') ON CONFLICT ON CONSTRAINT {t}_tag DO NOTHING RETURNING id, tag;});
apart(q{INSERT INTO {t} (id, tag, n) VALUES (209, 't2', 100), (210, 't12', 99) ON CONFLICT ON CONSTRAINT {t}_tag DO NOTHING RETURNING id, tag;});
apart(qq{INSERT INTO {t} (id, during, tag) VALUES (211, '[2110,2111)', 't3') $by;});
apart(qq{INSERT INTO {t} (id, during, tag) VALUES (211, '[12,13)', 't3') $by RETURNING id;});
apart(qq{INSERT INTO {t} (id, during) VALUES (1, '[2120,2121)') $by;});
apart(qq{INSERT INTO {t} (id, during) VALUES (1, '[22,23)') $by RETURNING id;});
apart('DELETE FROM {t} WHERE id IN (3, 13, 4, 16, 17) RETURNING id;');
apart(qq{INSERT INTO {t} (id, during) VALUES (3, '[32,33)'), (13, '[130,135)'), (212, '[42,43)'), (4, '[43,44)') $by RETURNING id, during;});
apart(qq{INSERT INTO {t} (id, during) VALUES (17, '[12,13)') $by RETURNING id;});
apart(qq{INSERT INTO {t} (id, during) VALUES (213, '[2130,2131)'), (17, '[2130,2132)') $by RETURNING id;});
apart('SELECT id, during FROM {t} WHERE id < 5 OR id IN (13, 17, 212, 213) ORDER BY id;');
apart(qq{INSERT INTO {t} (id, during, note) VALUES (214, '[2140,2141)', 'to [52,53)'), (215, '[62,63)', 'to [2150,2151)'), (216, '[2160,2161)', 'to [2150,2153)'), (16, '[2161,2162)', 'to [2162,2163)') $by RETURNING id, during;});
apart('SELECT what FROM {t}_fired ORDER BY n;');
apart(qq{SET ROLE rb_few; INSERT INTO {t} (id, during) VALUES (217, '[72,73)'), (218, '[2180,2181)') $by RETURNING id, during;});
apart(qq{SET ROLE rb_few; INSERT INTO {t} (id, during, note) VALUES (219, '[2190,2191)', 'x') $by;});
apart(qq{SET ROLE rb_few; INSERT INTO {t} (id, during) VALUES (219, '[2190,2191)') $by RETURNING note;});
apart(qq{WITH w AS (INSERT INTO {t} (id, during) VALUES (219, '[2190,2191)'), (220, '[73,74)') $by RETURNING id) SELECT * FROM w;});
apart(q{INSERT INTO {t} (id, during) VALUES (221, '[2210,2211)') ON CONFLICT ON CONSTRAINT {t}_apart DO UPDATE SET n = 1;});
apart(q{PREPARE p AS INSERT INTO {t} (id, tag) VALUES ($1, $2) ON CONFLICT ON CONSTRAINT {t}_tag DO NOTHING RETURNING id; EXECUTE p(222, 't8'); EXECUTE p(223, 'x223');
  BEGIN; ALTER TABLE {t} DROP CONSTRAINT {t}_tag; ALTER TABLE {t} ADD CONSTRAINT {t}_tag EXCLUDE (tag WITH =); EXECUTE p(224, 't8'); EXECUTE p(225, 'T8'); ROLLBACK;});
for my $table (qw(rooms rooms_f rooms_m))
{
	run('main', "ALTER TABLE $table ENABLE ROW LEVEL SECURITY; CREATE POLICY p_read ON $table FOR SELECT USING (id <> 9); "
		  . "CREATE POLICY p_put ON $table FOR INSERT WITH CHECK (id < 500);");
}
apart(qq{SET ROLE rb_few; INSERT INTO {t} (id, during) VALUES (226, '[92,93)'), (227, '[2270,2271)') $by RETURNING id;});
apart(qq{SET ROLE rb_few; INSERT INTO {t} (id, during) VALUES (501, '[92,93)') $by;});
apart(qq{SET ROLE rb_few; INSERT INTO {t} (id, during) VALUES (9, '[2280,2281)') $by;});
apart('SELECT * FROM {t} ORDER BY id;');
run('main', 'ALTER TABLE rooms DISABLE ROW LEVEL SECURITY; ALTER TABLE rooms_f DISABLE ROW LEVEL SECURITY; ALTER TABLE rooms_m DISABLE ROW LEVEL SECURITY;');

my $over = q{VALUES ({k} + 200, int4range({k} * 10, {k} * 10 + 1), 'second')};
race('rooms', 'INSERT INTO {t} (id, during) VALUES ({k} + 100, int4range({k} * 10 + 5000, {k} * 10 + 5008));',
	"INSERT INTO {t} (id, during) VALUES ({k} + 200, int4range({k} * 10 + 5005, {k} * 10 + 5006)), ({k}, int4range({k} * 10 + 5005, {k} * 10 + 5006)) $by RETURNING id;", 1);
race('rooms', q{INSERT INTO {t} (id, tag) VALUES ({k} + 100, 'Race{k}');},
	q{INSERT INTO {t} (id, tag, n) VALUES ({k} + 200, 'rACE{k}', 99) ON CONFLICT ON CONSTRAINT {t}_tag DO NOTHING RETURNING id;}, 2);
race('rooms', 'SAVEPOINT a; INSERT INTO {t} (id, during) VALUES ({k} + 100, int4range({k} * 10 + 5000, {k} * 10 + 5008)); SELECT pg_sleep(1); ROLLBACK TO a;',
	"INSERT INTO {t} (id, during) VALUES ({k} + 200, int4range({k} * 10 + 5005, {k} * 10 + 5006)) $by RETURNING id;", 3);
race('rooms', 'DELETE FROM {t} WHERE id = {k};', "INSERT INTO {t} (id, during, note) $over $by RETURNING id, note;", 4);
race('rooms', 'UPDATE {t} SET during = int4range({k} * 10 + 5000, {k} * 10 + 5008) WHERE id = {k};', "INSERT INTO {t} (id, during, note) $over $by RETURNING id, note;", 5);
race('rooms', 'UPDATE {t} SET n = 5 WHERE id = {k};', "INSERT INTO {t} (id, during, note) $over $by RETURNING id, note;", 6);
race('rooms', 'DELETE FROM {t} WHERE id = {k};',
	"INSERT INTO {t} (id, during, note) VALUES ({k}, int4range({k} * 10, {k} * 10 + 1), 'second') $by RETURNING id, note;", 7);
race('rooms', 'UPDATE {t} SET during = int4range({k} * 10 + 5000, {k} * 10 + 5008) WHERE id = {k};',
	"INSERT INTO {t} (id, during) VALUES ({k} + 200, int4range({k} * 10 + 5005, {k} * 10 + 5006)), ({k} + 100, int4range({k} * 10 + 7000, {k} * 10 + 7001)) $by RETURNING id;", 8);
for my $case ([ 'f', 33 ], [ 'f', 52 ], [ 'main', 73 ])
{
	my ($branch, $k) = @$case;
	report($branch, "DO NOTHING leaves the row of an overlapping range unlocked (key $k)", '3',
		held($branch, "INSERT INTO rooms (id, during) VALUES (900, '[${k}2,${k}3)') ON CONFLICT ON CONSTRAINT rooms_apart DO NOTHING;",
			"UPDATE rooms SET n = 3 WHERE id = $k RETURNING n;"));
}
for my $branch ('f', 'main')
{
	my $errors = pgbench($branch, 8, 60, q{\set low random(1, 900)
INSERT INTO rooms (id, during) VALUES (nextval($$ids$$), int4range(:low + 8000, :low + 8007)) ON CONFLICT ON CONSTRAINT rooms_apart DO NOTHING;
});
	report($branch, '8 sessions, 60 inserts each of ranges that overlap', '0 t 0',
		join(' ', scalar(() = $errors =~ /ERROR/g), run($branch, 'SELECT count(*) > 50 FROM rooms WHERE lower(during) > 8000'),
			run($branch, 'SELECT count(*) FROM rooms a JOIN rooms b ON a.id < b.id AND a.during && b.during')));
}
report('main', 'no sequential scan of the stored rows for each given row', '0',
	scalar(grep { /Seq Scan on data/ } split /\n/, run('main',
			'EXPLAIN INSERT INTO halls SELECT k, int4range(k * 10, k * 10 + 5) FROM generate_series(30000, 31000) k ON CONFLICT ON CONSTRAINT halls_apart DO NOTHING')));

plan_is('Insert on data', q{INSERT INTO rooms (id, during) VALUES (90, '[1,2)') ON CONFLICT ON CONSTRAINT rooms_apart DO NOTHING;});
plan_is('Insert on rooms', q{INSERT INTO rooms (id, during) OVERRIDING USER VALUE VALUES (90, '[1,2)') ON CONFLICT ON CONSTRAINT rooms_apart DO NOTHING;});
plan_is('Insert on data', q{INSERT INTO shops (id, code) VALUES (90, 's1') ON CONFLICT (code) DO NOTHING;});
plan_is('Insert on data', q{INSERT INTO shops (id, code) VALUES (90, 's1') ON CONFLICT (lower(note)) WHERE n < 100 DO UPDATE SET n = 2;});
plan_is('Merge on shops', q{INSERT INTO shops (id, code) VALUES (90, 's1') ON CONFLICT (code) DO UPDATE SET id = 91;});
plan_is('Insert on data', 'UPDATE items SET code = code WHERE id = 90;');
plan_is('Insert on data', q{MERGE INTO items t USING (VALUES (90)) s(k) ON t.id = s.k WHEN MATCHED THEN UPDATE SET code = 'm';});
plan_is('Insert on items', 'UPDATE items t SET id = t.id + 100 FROM (VALUES (90)) s(k) WHERE t.id = s.k RETURNING t.id;');
plan_is('Update on items', 'UPDATE items t SET id = t.id + 100 FROM (VALUES (90)) s(k) WHERE t.id = s.k RETURNING s.k;');

done_testing();
