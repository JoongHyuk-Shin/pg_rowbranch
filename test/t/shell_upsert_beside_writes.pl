use strict;
use warnings FATAL => 'all';
use IPC::Run;
use Time::HiRes qw(usleep);
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('upsert_beside_writes');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
my $database = 'rb_upsert_beside_writes';
$node->safe_psql('postgres', "CREATE DATABASE $database");

sub psql_command
{
	return ($node->installed_command('psql'), '-X', '-q', '-At', '-v', 'VERBOSITY=sqlstate', '-d', $node->connstr($database),
		map({ ('-c', $_) } @_));
}

sub said
{
	my $out = '';
	IPC::Run::run([ psql_command(@_) ], '<', \undef, '>&', \$out);
	$out =~ s/\n+\z//;
	return $out;
}

sub setup
{
	my $out = '';
	IPC::Run::run([ psql_command(@_), '-v', 'ON_ERROR_STOP=1' ], '<', \undef, '>&', \$out) or BAIL_OUT("setup failed: $out");
}

sub check
{
	my ($label, $got, $expected) = @_;
	if ($expected ne '' && $expected !~ /psql:/)
	{
		is($got, $expected, $label);
	}
	else
	{
		fail("$label: expected [$expected]");
	}
}

sub on_table
{
	my ($text, $table) = @_;
	$text =~ s/\{t\}/$table/g;
	return $text;
}

my $tables = q{CREATE TABLE rs{p} (id int PRIMARY KEY, note text);
CREATE TRIGGER r AFTER UPDATE ON rs{p} REFERENCING OLD TABLE AS was NEW TABLE AS now FOR EACH ROW EXECUTE FUNCTION seen('rows');
CREATE TABLE st{p} (id int PRIMARY KEY, note text);
CREATE TRIGGER b BEFORE INSERT OR UPDATE OR DELETE ON st{p} FOR EACH STATEMENT EXECUTE FUNCTION seen('rows');
CREATE TRIGGER a AFTER INSERT OR UPDATE OR DELETE ON st{p} FOR EACH STATEMENT EXECUTE FUNCTION seen('rows');
CREATE TABLE tt{p} (id int PRIMARY KEY, note text);
CREATE TRIGGER b BEFORE INSERT OR UPDATE OR DELETE ON tt{p} FOR EACH STATEMENT EXECUTE FUNCTION seen('rows');
CREATE TRIGGER ru AFTER UPDATE ON tt{p} REFERENCING OLD TABLE AS was NEW TABLE AS now FOR EACH ROW EXECUTE FUNCTION seen('tables');
CREATE TRIGGER ri AFTER INSERT ON tt{p} REFERENCING NEW TABLE AS now FOR EACH ROW EXECUTE FUNCTION seen('tables');
CREATE TRIGGER rd AFTER DELETE ON tt{p} REFERENCING OLD TABLE AS was FOR EACH ROW EXECUTE FUNCTION seen('tables');
CREATE TRIGGER su AFTER UPDATE ON tt{p} REFERENCING OLD TABLE AS was NEW TABLE AS now FOR EACH STATEMENT EXECUTE FUNCTION seen('tables');
CREATE TRIGGER si AFTER INSERT ON tt{p} REFERENCING NEW TABLE AS now FOR EACH STATEMENT EXECUTE FUNCTION seen('tables');
CREATE TRIGGER sd AFTER DELETE ON tt{p} REFERENCING OLD TABLE AS was FOR EACH STATEMENT EXECUTE FUNCTION seen('tables');
CREATE TABLE ar{p} (id int PRIMARY KEY, note text);
CREATE TRIGGER r AFTER INSERT OR UPDATE OR DELETE ON ar{p} FOR EACH ROW EXECUTE FUNCTION seen('rows');
CREATE TRIGGER s AFTER INSERT OR UPDATE OR DELETE ON ar{p} FOR EACH STATEMENT EXECUTE FUNCTION seen('rows');};
my $seen = q{CREATE FUNCTION seen() RETURNS trigger LANGUAGE plpgsql AS $$ DECLARE w text := '-'; n text := '-'; BEGIN
      IF TG_ARGV[0] = 'tables' AND TG_OP <> 'INSERT' THEN SELECT coalesce(string_agg(id || ':' || note, ',' ORDER BY id), '') INTO w FROM was; END IF;
      IF TG_ARGV[0] = 'tables' AND TG_OP <> 'DELETE' THEN SELECT coalesce(string_agg(id || ':' || note, ',' ORDER BY id), '') INTO n FROM now; END IF;
      INSERT INTO log (line) VALUES (TG_NAME || ' ' || TG_WHEN || ' ' || TG_OP || ' ' || CASE WHEN TG_LEVEL = 'ROW' THEN coalesce(NEW.id, OLD.id)::text ELSE 's' END
        || CASE WHEN TG_ARGV[0] = 'tables' THEN ' was ' || w || ' now ' || n ELSE '' END); RETURN NULL; END $$};
setup('CREATE EXTENSION pg_rowbranch', 'CREATE TABLE log (n serial, line text)', $seen, map({ (my $copy = $tables) =~ s/\{p\}/$_/g; $copy } ('', '_p', '_q')));
for my $table (qw(rs st tt ar))
{
	setup("INSERT INTO $_ SELECT k, 'n' || k FROM generate_series(1, 99) k") for ($table, "${table}_p", "${table}_q");
}
setup(q{SELECT rowbranch.enable(t) FROM unnest(ARRAY['rs', 'st', 'tt', 'ar']::regclass[]) t}, q{SELECT rowbranch.create_branch('f')});
for my $table (qw(rs st tt ar))
{
	setup(q{SET rowbranch.branch = 'f'}, "UPDATE $table SET note = note WHERE id BETWEEN 21 AND 29");
	setup("CREATE VIEW ${_}_v AS SELECT * FROM $_") for ($table, "${table}_p", "${table}_q");
}
check('four tables enabled before the branch', said('SELECT count(*) FROM rowbranch.enabled'), '4');
said('TRUNCATE log');

sub twin_of
{
	my ($branch, $table) = @_;
	return $branch eq 'main' ? "${table}_p" : "${table}_q";
}

sub taken
{
	return said(q{WITH gone AS (DELETE FROM log RETURNING n, line) SELECT string_agg(line, ' | ' ORDER BY n) FROM gone});
}

sub run_statement
{
	my ($branch, $statement, $order) = @_;
	my @out = split(/\n/, said("SET rowbranch.branch = '$branch'", $statement));
	my @log = split(/\n/, said('WITH gone AS (DELETE FROM log RETURNING n, line) SELECT line FROM gone ORDER BY n'));
	if ($order eq 'sorted')
	{
		@out = sort @out;
		@log = sort @log;
	}
	return join(' ', @out) . ' ' . join(' | ', @log);
}

sub rows
{
	my ($branch, $table, $scope) = @_;
	return said("SET rowbranch.branch = '$branch'", "SELECT string_agg(id || ':' || note, ',' ORDER BY id) FROM $table
    WHERE '$scope' = 'main' OR id BETWEEN 21 AND 29 OR id BETWEEN 41 AND 99 OR id >= 200");
}

sub twin
{
	my ($label, $branch, $table, $statement) = @_;
	my $plain = twin_of($branch, $table);
	my $order = $branch eq 'f' ? 'sorted' : 'exact';
	check("$label, $table on $branch: result and triggers as on a plain table ($order)", run_statement($branch, on_table($statement, $table), $order),
		run_statement('main', on_table($statement, $plain), $order));
	check("$label, $table on $branch: rows as on a plain table", rows($branch, $table, $branch), rows('main', $plain, $branch));
}

sub upsert
{
	my ($values) = @_;
	return "INSERT INTO {t} AS u VALUES $values ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note";
}

sub shapes
{
	my ($branch, $table, $k, $kind) = @_;
	twin("upsert beside an UPDATE that matches no row ($kind)", $branch, $table,
		'WITH empty AS (UPDATE {t} SET note = note WHERE id = -1 RETURNING id), up AS (' . upsert("($k, 'up')") . ' RETURNING id, note) SELECT up.id, up.note FROM up');
	twin("upsert under a DELETE that matches no row ($kind)", $branch, $table,
		'WITH gone AS (DELETE FROM {t} WHERE id = -1 RETURNING id) ' . upsert('(' . ($k + 1) . ", 'up')") . ' RETURNING u.id, u.note');
	twin("upsert beside a second upsert ($kind)", $branch, $table,
		'WITH side AS (INSERT INTO {t} AS s VALUES (' . ($k + 2) . ", 'side') ON CONFLICT (id) DO UPDATE SET note = s.note || 's' RETURNING id), up AS ("
		  . upsert('(' . ($k + 3) . ", 'up')") . ' RETURNING id, note) SELECT up.id, up.note FROM up');
}

sub mixed
{
	my ($branch, $table, $o, $n) = @_;
	my %v = map({ ("o$_" => $o + $_, "n$_" => $n + $_) } 0 .. 24);
	twin('an UPDATE of two rows and an upsert that updates and inserts', $branch, $table,
		"WITH a AS (UPDATE {t} SET note = 'a' WHERE id IN ($v{o0}, $v{o1}) RETURNING id), b AS (" . upsert("($v{o2}, 'b'), ($v{n0}, 'b')")
		  . ' RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b)');
	twin('an upsert and then an UPDATE of two rows', $branch, $table,
		'WITH b AS (' . upsert("($v{o3}, 'b'), ($v{n1}, 'b')") . " RETURNING id), a AS (UPDATE {t} SET note = 'a' WHERE id IN ($v{o4}, $v{o5}) RETURNING id)"
		  . ' SELECT (SELECT count(*) FROM b), (SELECT count(*) FROM a)');
	twin('a DELETE of two rows under an upsert that updates and inserts', $branch, $table,
		"WITH d AS (DELETE FROM {t} WHERE id IN ($v{o6}, $v{o7}) RETURNING id) " . upsert("($v{o8}, 'b'), ($v{n2}, 'b')") . ' RETURNING u.id');
	twin('an INSERT and an upsert that updates and inserts', $branch, $table,
		"WITH i AS (INSERT INTO {t} VALUES ($v{n3}, 'i') RETURNING id), b AS (" . upsert("($v{o9}, 'b'), ($v{n4}, 'b')")
		  . ' RETURNING id) SELECT (SELECT count(*) FROM i), (SELECT count(*) FROM b)');
	twin('two upserts that update and insert', $branch, $table,
		'WITH a AS (' . upsert("($v{o10}, 'a'), ($v{n5}, 'a')") . ' RETURNING id), b AS (' . upsert("($v{o11}, 'b'), ($v{n6}, 'b')")
		  . ' RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b)');
	twin('an upsert under a top-level UPDATE', $branch, $table,
		'WITH b AS (' . upsert("($v{o12}, 'b'), ($v{n7}, 'b')") . " RETURNING id) UPDATE {t} SET note = 'a' WHERE id IN ($v{o13}, $v{o14}) RETURNING id");
	twin('an upsert under a top-level DELETE', $branch, $table,
		'WITH b AS (' . upsert("($v{o15}, 'b'), ($v{n8}, 'b')") . " RETURNING id) DELETE FROM {t} WHERE id IN ($v{o16}, $v{o17}) RETURNING id");
	twin('an upsert under a top-level upsert of other keys', $branch, $table,
		'WITH b AS (' . upsert("($v{o18}, 'b'), ($v{n9}, 'b')") . ' RETURNING id) ' . upsert("($v{o19}, 'c'), ($v{n10}, 'c')") . ' RETURNING u.id');
	twin('an UPDATE through a plain view over the table and an upsert', $branch, $table,
		"WITH a AS (UPDATE {t}_v SET note = 'v' WHERE id IN ($v{o20}, $v{o21}) RETURNING id), b AS (" . upsert("($v{o22}, 'b'), ($v{n11}, 'b')")
		  . ' RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b)');
	twin('a MERGE that updates and inserts and an upsert', $branch, $table,
		"WITH m AS (MERGE INTO {t} t USING (VALUES ($v{o23}, 'm'), ($v{n12}, 'm')) s(id, note) ON t.id = s.id WHEN MATCHED THEN UPDATE SET note = s.note"
		  . ' WHEN NOT MATCHED THEN INSERT VALUES (s.id, s.note) RETURNING t.id), b AS (' . upsert("($v{o24}, 'b'), ($v{n13}, 'b')")
		  . ' RETURNING id) SELECT (SELECT count(*) FROM m), (SELECT count(*) FROM b)');
}

for my $table (qw(rs st tt ar))
{
	shapes('main', $table, 1, 'existing keys on main');
	shapes('main', $table, 101, 'new keys on main');
	shapes('f', $table, 41, 'keys f inherits');
	shapes('f', $table, 21, 'keys f wrote before');
	shapes('f', $table, 201, 'new keys on f');
	said('TRUNCATE log');
}
for my $table (qw(rs st tt ar))
{
	mixed('main', $table, 5, 120);
	mixed('f', $table, 50, 220);
}

sub raced
{
	my ($branch, $first, $second) = @_;
	my $holder = $node->background_psql($database, on_error_stop => 0);
	$holder->query_safe("SET rowbranch.branch = '$branch'");
	$holder->query_safe('BEGIN');
	$holder->query($first);
	my $out = '';
	my $run = IPC::Run::start([ psql_command("SET rowbranch.branch = '$branch'", $second) ], '<', \undef, '>&', \$out);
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
	my $raced = join(' ', split(/\n/, $out)) . ' ';
	my $log = taken();
	return $log eq '' ? $raced : "$raced\n$log";
}

for my $table (qw(st tt ar))
{
	for my $keyed ([ 'main', 30, 'an existing key on main' ], [ 'main', 150, 'a new key on main' ], [ 'f', 75, 'a key f inherits' ],
		[ 'f', 25, 'a key f wrote before' ], [ 'f', 250, 'a new key on f' ])
	{
		my ($branch, $k, $kind) = @$keyed;
		my $plain = twin_of($branch, $table);
		for my $second ('WITH empty AS (UPDATE {t} SET note = note WHERE id = -1 RETURNING id), up AS (' . upsert("({k}, 'up')")
			. ' RETURNING id, note) SELECT up.id, up.note FROM up',
			'WITH gone AS (DELETE FROM {t} WHERE id = -1 RETURNING id) ' . upsert("({k}, 'up')") . ' RETURNING u.id, u.note',
			"WITH side AS (INSERT INTO {t} AS s VALUES ({k} + 1, 'side') ON CONFLICT (id) DO UPDATE SET note = s.note || 's' RETURNING id), up AS ("
			. upsert("({k}, 'up')") . ' RETURNING id, note) SELECT up.id, up.note FROM up')
		{
			(my $first = upsert("({k}, 'A')")) =~ s/\{k\}/$k/g;
			(my $statement = $second) =~ s/\{k\}/$k/g;
			check(on_table($statement, $table) . " behind another session's upsert of its key on $branch ($kind): as on a plain table",
				raced($branch, on_table($first, $table), on_table($statement, $table)), raced('main', on_table($first, $plain), on_table($statement, $plain)));
			check("rows of $table on $branch after it", rows($branch, $table, $branch), rows('main', $plain, $branch));
			$k += 2;
		}
	}
}done_testing();
