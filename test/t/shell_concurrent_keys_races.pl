use strict;
use warnings FATAL => 'all';
use IPC::Run;
use Time::HiRes qw(usleep);
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('concurrent_keys');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
my $database = 'rb_concurrent_keys';
$node->safe_psql('postgres', "CREATE DATABASE $database");

sub psql_command
{
	my ($name, @args) = @_;
	my $connstr = $node->connstr($database) . ($name eq '' ? '' : " application_name=$name");
	return [ $node->installed_command('psql'), '-X', '-q', '-A', '-t', '-d', $connstr, @args ];
}

sub query
{
	my (@args) = @_;
	my $out = '';
	IPC::Run::run(psql_command('', @args), '<', \undef, '>&', \$out);
	$out =~ s/\n+\z//;
	return $out;
}

sub waiting_on_lock
{
	my ($name) = @_;
	return $node->safe_psql('postgres', "SELECT count(*) FROM pg_stat_activity WHERE application_name = '$name' AND wait_event_type = 'Lock'") eq '1';
}

sub holder_runs
{
	my ($holder, $sql, $failed) = @_;
	return if $sql eq '';
	my (undef, $ret) = $holder->query($sql);
	push @$failed, $holder->{stderr} if $ret;
}

sub race
{
	my ($branch, $first, $second, $name, $read) = @_;
	my ($before, $after) = split /; HOLD/, $first, 2;
	$after = ($after // '') =~ s/^; //r;
	my @failed;
	my $holder = $node->background_psql($database, on_error_stop => 0);
	holder_runs($holder, "SET rowbranch.branch='$branch'; BEGIN; $before", \@failed);
	my $out = '';
	my $run = IPC::Run::start(psql_command($name, '-v', 'VERBOSITY=sqlstate', '-c', "SET rowbranch.branch='$branch'", '-c', $second), '<', \undef, '>&', \$out);
	my $deadline = time + $PostgreSQL::Test::Utils::timeout_default;
	my $how = 'neither finished nor waited on a lock';
	while (time < $deadline)
	{
		$run->pump_nb if $run->pumpable;
		if (!$run->pumpable)
		{
			$how = 'at once';
			last;
		}
		if (waiting_on_lock($name))
		{
			$how = 'waited';
			last;
		}
		usleep(20_000);
	}
	holder_runs($holder, $after, \@failed);
	holder_runs($holder, 'COMMIT', \@failed);
	$holder->quit;
	$run->finish;
	my @codes = $out =~ /ERROR: *([0-9A-Z]+)/g;
	my $result = "$how " . (@codes ? join("\n", @codes) : 'ok');
	$result .= "\nfirst failed: " . join('', @failed) if @failed;
	$result .= ' ' . query('-c', "SET rowbranch.branch='$branch'", '-c', $read) if defined $read;
	return $result;
}

my $setup = <<'SQL';
CREATE EXTENSION pg_rowbranch;
CREATE TABLE shop (id int PRIMARY KEY, code text UNIQUE, src text, label text GENERATED ALWAYS AS ('l' || src) STORED UNIQUE, note text);
INSERT INTO shop (id, code, src, note) SELECT i, 'c' || i, i, 'p' FROM generate_series(1000, 2999) i;
CREATE TABLE kids (id bigint PRIMARY KEY, pid bigint REFERENCES shop, code text REFERENCES shop (code), label text REFERENCES shop (label));
CREATE TABLE stores (id int PRIMARY KEY, code text UNIQUE, note text);
INSERT INTO stores SELECT i, 'c' || i FROM generate_series(1000, 2999) i;
CREATE FUNCTION stores_move() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF NEW.note = 'move' THEN NEW.code := 'm' || OLD.code; END IF; RETURN NEW; END $$;
CREATE TRIGGER stores_move BEFORE UPDATE ON stores FOR EACH ROW EXECUTE FUNCTION stores_move();
CREATE TABLE stock (id bigint PRIMARY KEY, code text REFERENCES stores (code));
CREATE TABLE late (id int PRIMARY KEY, pid int REFERENCES shop DEFERRABLE INITIALLY DEFERRED);
INSERT INTO kids (id) SELECT generate_series(1000, 2999);
CREATE TABLE rates (id numeric PRIMARY KEY); INSERT INTO rates SELECT generate_series(1000, 2999);
CREATE TABLE quotes (id int PRIMARY KEY, rate numeric REFERENCES rates);
CREATE TABLE depots (id int PRIMARY KEY); INSERT INTO depots SELECT generate_series(1000, 2999);
CREATE TABLE orders (id int PRIMARY KEY, pid int REFERENCES depots, note text);
INSERT INTO orders SELECT i, i, 'pre' FROM generate_series(1000, 2999) i;
CREATE TABLE carts (id int, pid int REFERENCES depots, note text, PRIMARY KEY (id, pid));
INSERT INTO carts SELECT i, i, 'pre' FROM generate_series(1000, 2999) i;
SELECT rowbranch.enable(t) FROM unnest(ARRAY['shop', 'kids', 'late', 'rates', 'quotes', 'depots', 'orders', 'carts', 'stores', 'stock']::regclass[]) t;
CREATE ROLE rb_clerk; GRANT SELECT, INSERT, UPDATE, DELETE ON shop, kids TO rb_clerk;
SELECT rowbranch.create_branch(b) FROM unnest(ARRAY['f', 'e', 'h', 'x']) b;
ALTER TABLE quotes ALTER COLUMN rate TYPE int;
SQL
$node->safe_psql($database, $setup);

my @referencing = (
	[ 'insert of a referencing row, then delete of its row', 'INSERT INTO kids VALUES (1K, K); HOLD', 'DELETE FROM shop WHERE id = K', 'waited 23503' ],
	[ 'delete of a row, then insert of a row that references it', 'DELETE FROM shop WHERE id = K; HOLD', 'INSERT INTO kids VALUES (1K, K)', 'waited 23503' ],
	[ 'update of a reference, then delete of its row', 'UPDATE kids SET pid = K WHERE id = K; HOLD', 'DELETE FROM shop WHERE id = K', 'waited 23503' ],
	[ 'delete of a row, then update of a reference to it', 'DELETE FROM shop WHERE id = K; HOLD', 'UPDATE kids SET pid = K WHERE id = K', 'waited 23503' ],
	[ 'insert of a referencing row, then update of the key', 'INSERT INTO kids VALUES (1K, K); HOLD', 'UPDATE shop SET id = 1K WHERE id = K', 'waited 23503' ],
	[ 'update of a key, then insert of a row that references the old value', 'UPDATE shop SET id = 1K WHERE id = K; HOLD', 'INSERT INTO kids VALUES (1K, K)', 'waited 23503' ],
	[ 'insert of a referencing row, then update of the referenced unique column', q{INSERT INTO kids VALUES (1K, NULL, 'cK'); HOLD}, q{UPDATE shop SET code = 'xK' WHERE id = K}, 'waited 23503' ],
	[ 'update of a referenced unique column, then insert of a row that references the old value', q{UPDATE shop SET code = 'xK' WHERE id = K; HOLD}, q{INSERT INTO kids VALUES (1K, NULL, 'cK')}, 'waited 23503' ],
	[ 'insert of a referencing row, then update of the source of the referenced generated column', q{INSERT INTO kids VALUES (1K, NULL, NULL, 'lK'); HOLD}, q{UPDATE shop SET src = 'xK' WHERE id = K}, 'waited 23503' ],
	[ 'update of the source of a referenced generated column, then insert of a row that references the old value', q{UPDATE shop SET src = 'xK' WHERE id = K; HOLD}, q{INSERT INTO kids VALUES (1K, NULL, NULL, 'lK')}, 'waited 23503' ],
	[ 'insert of a referencing row, then a trigger assigns the referenced unique column', q{INSERT INTO stock VALUES (1K, 'cK'); HOLD}, q{UPDATE stores SET note = 'move' WHERE id = K}, 'waited 23503' ],
	[ 'a trigger assigns a referenced unique column, then insert of a row that references the old value', q{UPDATE stores SET note = 'move' WHERE id = K; HOLD}, q{INSERT INTO stock VALUES (1K, 'cK')}, 'waited 23503' ],
	[ 'insert of a referencing row, then MERGE that deletes its row', 'INSERT INTO kids VALUES (1K, K); HOLD', 'MERGE INTO shop USING (VALUES (K), (9K)) v(i) ON id = i WHEN MATCHED THEN DELETE WHEN NOT MATCHED THEN INSERT (id) VALUES (i)', 'waited 23503' ],
	[ 'insert of a referencing row, then delete of another row', 'INSERT INTO kids VALUES (1K, K); HOLD', 'DELETE FROM shop WHERE id = K + 500', 'at once ok' ],
	[ 'insert of a referencing row, then update of another column of its row', 'INSERT INTO kids VALUES (1K, K); HOLD', q{UPDATE shop SET note = 'n' WHERE id = K}, 'at once ok' ],
	[ 'insert of a referencing row, then insert of another one', 'INSERT INTO kids VALUES (1K, K); HOLD', 'INSERT INTO kids VALUES (2K, K)', 'at once ok' ],
	[ 'delete of a row that is taken back, then insert of a row that references it', 'DELETE FROM shop WHERE id = K; HOLD; ABORT; BEGIN', 'INSERT INTO kids VALUES (1K, K)', 'waited ok' ],
	[ 'the first updates the row it references while the second waits to delete it', q{INSERT INTO kids VALUES (1K, K); HOLD; UPDATE shop SET note = 'n' WHERE id = K}, 'DELETE FROM shop WHERE id = K', 'waited 23503' ],
	[ 'the first updates the row it references while the second waits to move its key', q{INSERT INTO kids VALUES (1K, K); HOLD; UPDATE shop SET note = 'n' WHERE id = K}, 'UPDATE shop SET id = 1K WHERE id = K', 'waited 23503' ],
	[ 'REPEATABLE READ, the second deletes', 'INSERT INTO kids VALUES (1K, K); HOLD', 'BEGIN ISOLATION LEVEL REPEATABLE READ; SELECT count(*) FROM kids; DELETE FROM shop WHERE id = K; COMMIT', 'waited 23503' ],
	[ 'REPEATABLE READ, the second references', 'DELETE FROM shop WHERE id = K; HOLD', 'BEGIN ISOLATION LEVEL REPEATABLE READ; SELECT count(*) FROM kids; INSERT INTO kids VALUES (1K, K); COMMIT', 'waited 40001' ],
	[ 'a role without rights in schema rowbranch deletes', 'INSERT INTO kids VALUES (1K, K); HOLD', 'SET ROLE rb_clerk; DELETE FROM shop WHERE id = K', 'waited 23503' ],
	[ 'a role without rights in schema rowbranch references', 'DELETE FROM shop WHERE id = K; HOLD', 'SET ROLE rb_clerk; INSERT INTO kids VALUES (1K, K)', 'waited 23503' ],
	[ 'insert of a referencing row whose column changed its type, then delete of its row', 'INSERT INTO quotes VALUES (K, K); HOLD', 'DELETE FROM rates WHERE id = K', 'waited 23503' ],
	[ 'delete of a row, then insert on another branch of a row that references it', 'DELETE FROM shop WHERE id = K; HOLD', q{SET rowbranch.branch = 'x'; INSERT INTO kids VALUES (1K, K)}, 'at once ok' ],
	[ 'insert of a referencing row, then delete of its row on another branch', 'INSERT INTO kids VALUES (1K, K); HOLD', q{SET rowbranch.branch = 'x'; DELETE FROM shop WHERE id = K}, 'at once ok' ],
	[ 'a deferred key, insert of a referencing row, then delete of its row', 'INSERT INTO late VALUES (1K, K); HOLD', 'DELETE FROM shop WHERE id = K', 'waited 23503' ]);

my @rereading = (
	[ 'update of another column, then update of the reference', 'orders', q{UPDATE orders SET note = 'first' WHERE id = K; HOLD}, 'UPDATE orders SET pid = K + 500 WHERE id = K', 'waited ok 0:500:first' ],
	[ 'update of the reference, then update computed from it', 'orders', 'UPDATE orders SET pid = K + 500 WHERE id = K; HOLD', q{UPDATE orders SET pid = pid + 1, note = 'second' WHERE id = K}, 'waited ok 0:501:second' ],
	[ 'update of another column, then update of the reference to a row its WITH inserts', 'orders', q{UPDATE orders SET note = 'first' WHERE id = K; HOLD}, 'WITH w AS (INSERT INTO depots VALUES (100000 + K) RETURNING id) UPDATE orders SET pid = w.id FROM w WHERE orders.id = K', 'waited ok 0:100000:first' ],
	[ 'delete, then update of the reference', 'orders', 'DELETE FROM orders WHERE id = K; HOLD', 'UPDATE orders SET pid = K + 500 WHERE id = K', 'waited ok none' ],
	[ 'update of the reference, then update of it whose WHERE no longer matches', 'orders', 'UPDATE orders SET pid = K + 500 WHERE pid = K; HOLD', 'UPDATE orders SET pid = K + 1 WHERE pid = K', 'waited ok 0:500:pre' ],
	[ 'update of another column, then update of the reference to a value without a row', 'orders', q{UPDATE orders SET note = 'first' WHERE id = K; HOLD}, 'UPDATE orders SET pid = -1 WHERE id = K', 'waited 23503 0:0:first' ],
	[ 'update of the reference, then MERGE that updates it', 'orders', q{UPDATE orders SET pid = K + 500, note = 'first' WHERE id = K; HOLD}, 'MERGE INTO orders o USING (VALUES (K)) v(i) ON o.id = v.i WHEN MATCHED THEN UPDATE SET pid = o.pid + 1', 'waited ok 0:501:first' ],
	[ 'update of the reference, then update of the key and the reference', 'orders', q{UPDATE orders SET pid = K + 500, note = 'first' WHERE id = K; HOLD}, 'UPDATE orders SET id = 100000 + K, pid = pid + 1 WHERE id = K', 'waited ok 100000:501:first' ],
	[ 'update of another column, then update of a key column that is a reference', 'carts', q{UPDATE carts SET note = 'first' WHERE id = K; HOLD}, 'UPDATE carts SET pid = K + 500 WHERE id = K', 'waited ok 0:500:first' ],
	[ 'delete, then update of a key column that is a reference', 'carts', 'DELETE FROM carts WHERE id = K; HOLD', 'UPDATE carts SET pid = K + 500 WHERE id = K', 'waited ok none' ]);

my $n = 0;
for my $branch ('main', 'f')
{
	my $base = $branch eq 'main' ? 10 : 20;
	for my $case (@referencing)
	{
		my ($what, $first, $second, $expected) = @$case;
		my $k = $base . sprintf('%02d', $n % 100);
		is(race($branch, $first =~ s/K/$k/gr, $second =~ s/K/$k/gr, "race$n"), $expected, "$branch: $what");
		$n++;
	}
	for my $case (@rereading)
	{
		my ($what, $table, $first, $second, $expected) = @$case;
		my $k = $base . sprintf('%02d', $n % 100);
		my $read = "SELECT coalesce(string_agg(concat_ws(':', id - K, pid - K, note), ' '), 'none') FROM $table WHERE id IN (K, 100000 + K)";
		is(race($branch, $first =~ s/K/$k/gr, $second =~ s/K/$k/gr, "race$n", $read =~ s/K/$k/gr), $expected, "$branch: $what");
		$n++;
	}
}
is(race('e', 'INSERT INTO kids SELECT 100000 + i, i FROM generate_series(1500, 1799) i; HOLD', 'DELETE FROM shop WHERE id = 1750', 'race' . $n++),
	'waited 23503', 'insert of 300 referencing rows, then delete of one of their rows');
is(race('h', 'DELETE FROM shop WHERE id BETWEEN 2500 AND 2799; HOLD', 'INSERT INTO kids VALUES (100000, 2750)', 'race' . $n++),
	'waited 23503', 'delete of 300 rows, then insert of a row that references one of them');

my $orphans = '';
for my $branch ('main', 'f')
{
	$orphans .= query('-c', "SET rowbranch.branch='$branch'; SELECT (SELECT count(*) FROM kids k WHERE k.pid IS NOT NULL AND NOT EXISTS (SELECT 1 FROM shop s WHERE s.id = k.pid)
    OR k.code IS NOT NULL AND NOT EXISTS (SELECT 1 FROM shop s WHERE s.code = k.code) OR k.label IS NOT NULL AND NOT EXISTS (SELECT 1 FROM shop s WHERE s.label = k.label))
    + (SELECT count(*) FROM stock k WHERE NOT EXISTS (SELECT 1 FROM stores s WHERE s.code = k.code));") . ' ';
}
is($orphans, '0 0 ', 'no referencing row is left without its row, on main and on f');

done_testing();
