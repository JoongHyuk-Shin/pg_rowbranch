use strict;
use warnings FATAL => 'all';
use IPC::Run;
use Time::HiRes qw(usleep);
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('locks_through_view');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
my $database = 'rb_locks_through_view';
$node->safe_psql('postgres', "CREATE DATABASE $database");
$node->safe_psql('postgres', 'CREATE ROLE rb_view_locker');

sub psql_command
{
	my (@args) = @_;
	return [ $node->installed_command('psql'), '-X', '-q', '-At', '-F', ' ', '-v', 'VERBOSITY=sqlstate', '-d', $node->connstr($database), @args ];
}

sub raw
{
	my (@statements) = @_;
	my $out = '';
	IPC::Run::run(psql_command(map { ('-c', $_) } @statements), '<', \undef, '>&', \$out);
	return $out;
}

sub flat { my ($out) = @_; return $out =~ tr/\n/ /r; }

sub query
{
	my $out = raw(@_);
	$out =~ s/\n+\z//;
	return $out;
}

sub waiting_on_lock
{
	return $node->safe_psql('postgres', "SELECT count(*) > 0 FROM pg_stat_activity WHERE datname = '$database' AND wait_event_type = 'Lock'") eq 't';
}

sub views
{
	my ($t) = @_;
	return "CREATE VIEW ${t}_view AS SELECT id, qty, note FROM $t;
CREATE VIEW ${t}_vv AS SELECT * FROM ${t}_view;
CREATE VIEW ${t}_sb WITH (security_barrier) AS SELECT id, qty, note FROM $t WHERE id % 2 = 0;
CREATE VIEW ${t}_join AS SELECT s.id, s.qty, o.x FROM $t s JOIN other o ON o.id = s.id;
CREATE VIEW ${t}_left AS SELECT o.id, s.qty FROM other o LEFT JOIN $t s ON s.id = o.id;
CREATE VIEW ${t}_agg AS SELECT qty, count(*) FROM $t GROUP BY qty;
CREATE VIEW ${t}_limit AS SELECT id, qty FROM $t ORDER BY id LIMIT 3;
CREATE VIEW ${t}_union AS SELECT id FROM $t UNION ALL SELECT id FROM other;";
}

$node->safe_psql($database, join("\n",
		'CREATE EXTENSION pg_rowbranch;', 'CREATE TABLE other (id int PRIMARY KEY, x text);', q{INSERT INTO other SELECT k, 'x' FROM generate_series(1, 900) k;},
		map({ ("CREATE TABLE $_ (id int PRIMARY KEY, qty int, note text);", "INSERT INTO $_ SELECT k, 5, 'n' FROM generate_series(1, 900) k;") } qw(shop twin)),
		views('shop'), q{SELECT rowbranch.enable('shop');}, q{SELECT rowbranch.create_branch('f');},
		q{SET rowbranch.branch = 'f';}, 'UPDATE shop SET qty = qty WHERE id > 600;', 'RESET rowbranch.branch;',
		views('twin'), 'CREATE VIEW shop_after AS SELECT id, qty * 2 AS dbl, note FROM shop WHERE qty > 0;',
		'CREATE VIEW twin_after AS SELECT id, qty * 2 AS dbl, note FROM twin WHERE qty > 0;'));

sub race
{
	my ($branch, $first, $second, $key, $table) = @_;
	s/\{t\}/$table/g for ($first, $second);
	my $holder = $node->background_psql($database, on_error_stop => 0);
	$holder->query_safe('SET client_min_messages = warning');
	$holder->query_safe("SET rowbranch.branch = '$branch'");
	$holder->query_safe('BEGIN');
	$holder->query($first);
	my $out = '';
	my $run = IPC::Run::start(psql_command('-c', "SET rowbranch.branch = '$branch'", '-c', $second), '<', \undef, '>&', \$out);
	my $deadline = time + $PostgreSQL::Test::Utils::timeout_default;
	while ($run->pumpable && !waiting_on_lock() && time < $deadline)
	{
		$run->pump_nb;
		usleep(20_000);
	}
	$holder->query_safe('COMMIT');
	$holder->quit;
	$run->finish;
	return flat($out) . '| ' . query("SET rowbranch.branch = '$branch'", "SELECT qty || note FROM $table WHERE id = $key");
}

my $key = 0;

sub compare
{
	my ($first, $second) = @_;
	$key++;
	for my $group ([ 'main', 0, 'a row of main' ], [ 'f', 300, 'a row f inherits' ], [ 'f', 600, 'a row f wrote' ])
	{
		my ($branch, $base, $kind) = @$group;
		my $k = $base + $key;
		my ($f, $s) = ($first, $second);
		s/\{k\}/$k/g for ($f, $s);
		(my $named = $s) =~ s/\{t\}/shop/g;
		is(race($branch, $f, $s, $k, 'shop'), race('main', $f, $s, $k, 'twin'), "$kind: $named");
	}
}

my $held = q{UPDATE {t} SET qty = qty + 2, note = note || 'A' WHERE id = {k}};
for my $clause ('FOR UPDATE', 'FOR NO KEY UPDATE', 'FOR SHARE', 'FOR UPDATE NOWAIT', 'FOR SHARE NOWAIT', 'FOR UPDATE SKIP LOCKED', 'FOR KEY SHARE',
	'FOR KEY SHARE SKIP LOCKED')
{
	compare($held, "SELECT id, qty FROM {t}_view WHERE id = {k} $clause");
	compare($held, "SELECT id, dbl FROM {t}_after WHERE id = {k} $clause");
}
for my $view (qw(vv sb join limit union))
{
	compare($held, "SELECT * FROM {t}_$view WHERE id = {k} FOR UPDATE");
	compare($held, "SELECT * FROM {t}_$view WHERE id = {k} FOR UPDATE NOWAIT");
}
compare($held, 'SELECT * FROM {t}_view WHERE id IN ({k}, {k} + 1) ORDER BY id FOR UPDATE SKIP LOCKED');
compare($held, 'SELECT v.id, v.qty FROM {t}_view v JOIN other o ON o.id = v.id WHERE v.id = {k} FOR UPDATE OF v');
compare($held, 'SELECT v.id, v.qty FROM {t}_view v JOIN other o ON o.id = v.id WHERE v.id = {k} FOR UPDATE OF o');
compare($held, 'SELECT v.id, v.qty FROM {t}_view v JOIN other o ON o.id = v.id WHERE v.id = {k} FOR UPDATE OF v NOWAIT');
compare($held, 'SELECT s.id FROM (SELECT id FROM {t}_vv WHERE id = {k} FOR UPDATE) s');
compare($held, 'WITH c AS (SELECT id FROM {t}_view WHERE id = {k} FOR UPDATE) SELECT id FROM c');
compare($held, 'SELECT * FROM {t}_view WHERE id + 1 = {k} + 1 FOR UPDATE');
compare($held, 'SELECT * FROM {t}_view WHERE id = {k} AND random() >= 0 FOR UPDATE');
compare(q{UPDATE other SET x = x || 'A' WHERE id = {k}}, 'SELECT * FROM {t}_join WHERE id = {k} FOR UPDATE NOWAIT');
compare(q{UPDATE other SET x = x || 'A' WHERE id = {k}}, 'SELECT id, qty FROM {t}_join WHERE id = {k} FOR UPDATE');
compare($held, 'SELECT * FROM {t}_left WHERE id = {k} FOR UPDATE');
compare($held, 'SELECT * FROM {t}_agg FOR UPDATE');

for my $s ('SELECT o.id, t.qty FROM other o LEFT JOIN {t} t ON t.id = o.id WHERE t.id = 3 FOR UPDATE',
	'SELECT o.id, t.qty FROM other o LEFT JOIN {t} t ON t.id = o.id WHERE o.id = 3 FOR UPDATE',
	'SELECT o.id, t.qty FROM other o LEFT JOIN {t} t ON t.id = o.id WHERE o.id = 3 FOR UPDATE OF o',
	'SELECT o.id, v.qty FROM other o LEFT JOIN {t}_view v ON v.id = o.id WHERE v.qty > 0 AND o.id = 3 FOR UPDATE',
	'SELECT o.id, v.qty FROM other o LEFT JOIN {t}_view v ON v.id = o.id WHERE o.id = 3 FOR UPDATE',
	'SELECT o.id, v.qty FROM other o LEFT JOIN (SELECT * FROM {t}) v ON v.id = o.id WHERE o.id = 3 FOR UPDATE',
	'SELECT p.id, t.qty FROM other p JOIN (other o LEFT JOIN {t} t ON t.id = o.id) ON t.id = p.id WHERE p.id = 3 FOR UPDATE')
{
	my ($on_shop, $on_twin) = ($s, $s);
	$on_shop =~ s/\{t\}/shop/g;
	$on_twin =~ s/\{t\}/twin/g;
	is(flat(raw($on_shop)), flat(raw($on_twin)), "an outer join answers as on a plain table: $on_shop");
}

(my $held_290 = $held) =~ s/\{k\}/290/g;
(my $held_292 = $held) =~ s/\{k\}/292/g;
is(race('main', $held_290, 'SELECT id FROM {t}_view WHERE id = 291 FOR UPDATE NOWAIT', 290, 'shop'), '291 | 7nA',
	'a lock through a view leaves a row its WHERE excludes unlocked');
is(race('main', $held_292, 'SELECT id FROM {t}_limit FOR UPDATE NOWAIT', 292, 'shop'), '1 2 3 | 7nA', 'and a row outside a view with LIMIT');

$node->safe_psql($database, join("\n",
		'GRANT SELECT, UPDATE ON shop_view, twin_view, shop_vv, twin_vv TO rb_view_locker;', 'GRANT SELECT ON shop_sb, twin_sb TO rb_view_locker;',
		'GRANT USAGE ON SCHEMA rowbranch TO rb_view_locker;',
		q{CREATE FUNCTION seen(int) RETURNS boolean LANGUAGE plpgsql COST 0.0001 AS $$ BEGIN RAISE NOTICE 'saw %', $1; RETURN true; END $$;}));
for my $t ('shop', 'twin')
{
	my $locker = 'SET SESSION AUTHORIZATION rb_view_locker';
	is(query($locker, "SELECT id FROM ${t}_vv WHERE id = 30 FOR UPDATE"), '30', "a role with UPDATE on the view only locks through it ($t)");
	is((split /\n/, query($locker, "SELECT id FROM ${t}_sb WHERE id = 30 FOR UPDATE"))[-1], 'ERROR:  42501', "and a role without UPDATE on the view may not ($t)");
}

sub leaks
{
	my ($t) = @_;
	return join(' ', sort split /\n/, raw('SET client_min_messages = notice', "SELECT id FROM ${t}_sb WHERE seen(id) AND id < 5 FOR UPDATE")) . ' ';
}
is(leaks('shop'), leaks('twin'), 'a security_barrier view runs a leaky function only on the rows it shows');

done_testing();
