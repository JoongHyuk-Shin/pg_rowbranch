use strict;
use warnings FATAL => 'all';
use IPC::Run;
use Time::HiRes qw(usleep);
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('write_limit_histories');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;

sub on_branch
{
	my ($branch) = @_;
	return $node->connstr('postgres') . " options='-c rowbranch.branch=$branch'";
}

sub merged
{
	my ($connstr, $input, @commands) = @_;
	my $out = '';
	IPC::Run::run([ $node->installed_command('psql'), '-X', '-q', '-A', '-t', '-d', $connstr, map({ ('-c', $_) } @commands) ],
		'<', \$input, '>&', \$out);
	return $out;
}

sub behind_holder
{
	my ($branch, $first, $second) = @_;
	my $holder = $node->background_psql('postgres', connstr => on_branch($branch));
	$holder->query_safe('BEGIN');
	$holder->query_safe($first);
	my $out = '';
	my $run = IPC::Run::start([ $node->installed_command('psql'), '-X', '-q', '-A', '-t', '-d', on_branch($branch), '-c', $second ],
		'<', \undef, '>&', \$out);
	my $deadline = time + $PostgreSQL::Test::Utils::timeout_default;
	while ($run->pumpable
		&& $node->safe_psql('postgres', "SELECT count(*) = 0 FROM pg_stat_activity WHERE wait_event_type = 'Lock'") eq 't'
		&& time < $deadline)
	{
		$run->pump_nb;
		usleep(20_000);
	}
	$holder->query_safe('COMMIT');
	$holder->quit;
	$run->finish;
	$out =~ s/\n+\z//;
	return $out;
}

my $out = merged($node->connstr('postgres'), <<'SQL');
CREATE EXTENSION pg_rowbranch;
CREATE TABLE a (id int PRIMARY KEY, val text NOT NULL, n int);
INSERT INTO a SELECT k, 'v' || k, k FROM generate_series(1, 40) k;
SELECT rowbranch.enable('a');
CREATE TABLE pm (id int PRIMARY KEY, val text NOT NULL, n int);
INSERT INTO pm SELECT k, 'v' || k, k FROM generate_series(1, 40) k;
CREATE FUNCTION t(label text, stmt text, plain text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
  na bigint;
  np bigint;
  ra text;
  rp text;
BEGIN
  EXECUTE format(stmt, 'a');
  GET DIAGNOSTICS na = ROW_COUNT;
  EXECUTE format(stmt, plain);
  GET DIAGNOSTICS np = ROW_COUNT;
  SELECT string_agg(format('%s:%s:%s', id, val, n), ' ' ORDER BY id) INTO ra FROM a;
  EXECUTE format($q$SELECT string_agg(format('%%s:%%s:%%s', id, val, n), ' ' ORDER BY id) FROM %I$q$, plain) INTO rp;
  RETURN CASE WHEN na = np AND ra IS NOT DISTINCT FROM rp THEN 'ok ' || label
              ELSE format('FAIL %s: %s rows against %s; rows %s against %s', label, na, np, ra, rp) END;
END $$;
CREATE FUNCTION copy_plain(source text, target text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  EXECUTE format('CREATE TABLE %I (LIKE %I INCLUDING ALL)', target, source);
  EXECUTE format('INSERT INTO %I SELECT * FROM %I', target, source);
END $$;
CREATE FUNCTION plan_of(stmt text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
  line text;
  lines text := '';
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || stmt LOOP
    lines := lines || line || E'\n';
  END LOOP;
  RETURN lines;
END $$;
CREATE FUNCTION bump(k int) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE
  done bigint;
BEGIN
  UPDATE a SET n = n + 1000 WHERE id = k OR id = k + 1;
  GET DIAGNOSTICS done = ROW_COUNT;
  RETURN done;
END $$;
SELECT t('main, own rows', 'UPDATE %I SET n = n + 1 WHERE id <= 10', 'pm');
SELECT 'plan on main: ' || string_agg(p, ' | ') FROM regexp_split_to_table(plan_of('UPDATE a SET n = n + 1 WHERE id <= 10'), E'\n') p
 WHERE p ~ '^(Update|Insert) on';
SELECT rowbranch.create_branch('f');
SELECT copy_plain('pm', 'pf');
SET rowbranch.branch = 'f';
SELECT t('f, inherited rows', 'UPDATE %I SET val = val || ''f'' WHERE id <= 5', 'pf');
SELECT t('f, own and inherited rows', 'UPDATE %I SET n = n * 2 WHERE id <= 10', 'pf');
SELECT t('f, alias', 'UPDATE %I AS x SET n = x.n - 1 WHERE x.id BETWEEN 3 AND 12', 'pf');
SELECT t('f, delete', 'DELETE FROM %I WHERE id IN (7, 8, 30)', 'pf');
SELECT t('f, update beside deleted rows', 'UPDATE %I SET n = 0 WHERE id <= 9 OR id = 30', 'pf');
SELECT t('f, insert', 'INSERT INTO %I VALUES (100, ''new'', 1)', 'pf');
SELECT t('f, every row', 'UPDATE %I SET n = n + 1', 'pf');
SELECT t('f, no row', 'UPDATE %I SET n = n + 1 WHERE id > 1000', 'pf');
SELECT 'plan on f: ' || count(*) FILTER (WHERE p ~ 'CTE rowbranch_own') || ' own-row CTE, ' || count(*) FILTER (WHERE p ~ '^Insert on') || ' insert'
  FROM regexp_split_to_table(plan_of('UPDATE a SET n = n + 1 WHERE id <= 10'), E'\n') p;
SELECT 'read under the internal alias on f: ' || ((SELECT count(*) FROM a AS rowbranch_inherited) = (SELECT count(*) FROM pf));
SELECT rowbranch.create_branch('g', 'f');
SELECT copy_plain('pf', 'pg');
SET rowbranch.branch = 'g';
SELECT t('g, inherited rows', 'UPDATE %I SET val = val || ''g'' WHERE id > 30', 'pg');
SELECT rowbranch.create_branch('h', 'g');
SELECT copy_plain('pg', 'ph');
SET rowbranch.branch = 'h';
SELECT t('h, rows of three levels', 'UPDATE %I SET n = n + 5 WHERE id <= 40', 'ph');
SELECT t('h, again', 'UPDATE %I SET val = val || ''h'' WHERE id IN (1, 5, 9, 13, 30, 100)', 'ph');
SET rowbranch.branch = 'f';
SELECT t('f, own rows after g forked', 'UPDATE %I SET n = n + 10', 'pf');
SET rowbranch.branch = 'g';
SELECT t('g keeps its rows', 'UPDATE %I SET n = n WHERE false', 'pg');
SET rowbranch.branch = 'h';
SELECT t('h keeps its rows', 'UPDATE %I SET n = n WHERE false', 'ph');
RESET rowbranch.branch;
SELECT t('main, own rows with branches', 'UPDATE %I SET val = val || ''m''', 'pm');
SET rowbranch.branch = 'f';
SELECT t('f keeps its rows', 'UPDATE %I SET n = n WHERE false', 'pf');
SELECT 'diff of f: ' || count(*) FROM rowbranch.diff('f');
RESET rowbranch.branch;
SELECT 'bump on main: ' || bump(1);
UPDATE pm SET n = n + 1000 WHERE id = 1 OR id = 2;
SET rowbranch.branch = 'f';
SELECT 'bump on f: ' || bump(3);
UPDATE pf SET n = n + 1000 WHERE id = 3 OR id = 4;
SELECT t('f after a cached plan from main', 'UPDATE %I SET n = n WHERE false', 'pf');
RESET rowbranch.branch;
SELECT t('main after a cached plan from f', 'UPDATE %I SET n = n WHERE false', 'pm');
SQL
my $both = behind_holder('f', 'UPDATE a SET n = n + 1 WHERE id <= 2 OR id = 50', 'UPDATE a SET n = n + 10 WHERE id <= 2;');
merged($node->connstr('postgres'), '', "SELECT rowbranch.create_branch('k')");
my $inherited = behind_holder('k', 'UPDATE a SET n = n + 1 WHERE id = 20 OR id = 50', 'UPDATE a SET n = n + 10 WHERE id = 20 OR id = 21;');
my @after = split(/\n/, merged($node->connstr('postgres'), '',
		"SET rowbranch.branch = 'f'; SELECT string_agg(id || ':' || n, ' ' ORDER BY id) FROM a WHERE id <= 2;
               SET rowbranch.branch = 'k'; SELECT string_agg(id || ':' || n, ' ' ORDER BY id) FROM a WHERE id IN (20, 21);
               SELECT string_agg(id || ':' || n, ' ' ORDER BY id) FROM pf WHERE id <= 2;
               RESET rowbranch.branch; SELECT string_agg(id || ':' || n, ' ' ORDER BY id) FROM a WHERE id IN (20, 21);"));
my @lines = split(/\n/, $out);

is(join("\n", grep({ /^FAIL|ERROR/ } @lines)), '', 'no statement failed and no t() call found a difference from the plain table');
is(scalar(grep({ /^ok / } @lines)), 19, 'nineteen t() calls agree with the plain table');
ok(scalar(grep({ /^plan on main: Update on data_/ } @lines)), 'the update on main updates the storage table directly');
ok(scalar(grep({ /^plan on f: 1 own-row CTE, 1 insert/ } @lines)), 'the update on f has an own-row CTE');
ok(scalar(grep({ /^read under the internal alias on f: true$/ } @lines)), 'a read of the table under the alias rowbranch_inherited keeps its rows');
ok(scalar(grep({ /^bump on main: 2$/ } @lines)), 'ROW_COUNT on main');
ok(scalar(grep({ /^bump on f: 2$/ } @lines)), 'ROW_COUNT on f');
is($both, '', 'the waiting update on own rows of f');
is($inherited, '', 'the waiting update on inherited rows of k');
my ($f_plain) = $after[2] =~ /^1:(-?\d+) 2:(-?\d+)$/ ? ([ $1, $2 ]) : ([ 0, 0 ]);
is($after[0], sprintf('1:%d 2:%d', $f_plain->[0] + 11, $f_plain->[1] + 11), 'rows 1 and 2 of f got both updates');
my ($k_main) = $after[3] =~ /^20:(-?\d+) 21:(-?\d+)$/ ? ([ $1, $2 ]) : ([ 0, 0 ]);
is($after[1], sprintf('20:%d 21:%d', $k_main->[0] + 11, $k_main->[1] + 10), 'rows 20 and 21 of k got both updates');
done_testing();
