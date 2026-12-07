use strict;
use warnings FATAL => 'all';
use IPC::Run;
use Time::HiRes qw(usleep);
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('nested_upsert_waits');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
my $database = 'rb_nested_upsert_waits';
$node->safe_psql('postgres', "CREATE DATABASE $database");

sub psql_command
{
	my ($name, @args) = @_;
	my $connstr = $node->connstr($database) . ($name eq '' ? '' : " application_name=$name");
	return [ $node->installed_command('psql'), '-X', '-q', '-At', '-d', $connstr, @args ];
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

my $tables = q{CREATE TABLE rs{p} (id int PRIMARY KEY, note text);
CREATE TRIGGER r AFTER UPDATE ON rs{p} REFERENCING OLD TABLE AS was NEW TABLE AS now FOR EACH ROW EXECUTE FUNCTION seen('rows');
CREATE TABLE st{p} (id int PRIMARY KEY, note text);
CREATE TRIGGER b BEFORE INSERT OR UPDATE ON st{p} FOR EACH STATEMENT EXECUTE FUNCTION seen('rows');
CREATE TRIGGER a AFTER INSERT OR UPDATE ON st{p} FOR EACH STATEMENT EXECUTE FUNCTION seen('rows');
CREATE TABLE tt{p} (id int PRIMARY KEY, note text);
CREATE TRIGGER ru AFTER UPDATE ON tt{p} REFERENCING OLD TABLE AS was NEW TABLE AS now FOR EACH ROW EXECUTE FUNCTION seen('tables');
CREATE TRIGGER ri AFTER INSERT ON tt{p} REFERENCING NEW TABLE AS now FOR EACH ROW EXECUTE FUNCTION seen('tables');
CREATE TRIGGER su AFTER UPDATE ON tt{p} REFERENCING OLD TABLE AS was NEW TABLE AS now FOR EACH STATEMENT EXECUTE FUNCTION seen('tables');
CREATE TRIGGER si AFTER INSERT ON tt{p} REFERENCING NEW TABLE AS now FOR EACH STATEMENT EXECUTE FUNCTION seen('tables');
CREATE TABLE tu{p} (id int PRIMARY KEY, code text UNIQUE, note text);
CREATE TRIGGER ru AFTER UPDATE ON tu{p} REFERENCING OLD TABLE AS was NEW TABLE AS now FOR EACH ROW EXECUTE FUNCTION seen('tables');
CREATE TRIGGER si AFTER INSERT ON tu{p} REFERENCING NEW TABLE AS now FOR EACH STATEMENT EXECUTE FUNCTION seen('tables');};
my @setup = ('SET client_min_messages = warning;', 'CREATE EXTENSION pg_rowbranch;', 'CREATE TABLE log (n serial, who text, line text);',
	q{CREATE FUNCTION seen() RETURNS trigger LANGUAGE plpgsql AS $$ DECLARE w text := '-'; v text := '-'; BEGIN
      IF TG_ARGV[0] = 'tables' AND TG_OP = 'UPDATE' THEN SELECT coalesce(string_agg(id || ':' || note, ',' ORDER BY id), '') INTO w FROM was; END IF;
      IF TG_ARGV[0] = 'tables' THEN SELECT coalesce(string_agg(id || ':' || note, ',' ORDER BY id), '') INTO v FROM now; END IF;
      INSERT INTO log (who, line) VALUES (current_setting('rb.who', true), TG_NAME || ' ' || TG_WHEN || ' ' || TG_OP || ' ' || TG_LEVEL
        || CASE WHEN TG_LEVEL = 'ROW' THEN ' ' || coalesce(NEW.id, OLD.id) ELSE '' END || ' was ' || w || ' now ' || v);
      RETURN NULL; END $$;},
	$tables =~ s/\{p\}//gr, $tables =~ s/\{p\}/_p/gr);
push @setup, "INSERT INTO $_ SELECT k, 'n' || k FROM generate_series(1, 60) k;" for qw(rs st tt rs_p st_p tt_p);
push @setup, "INSERT INTO $_ SELECT k, 'c' || k, 'n' || k FROM generate_series(1, 60) k;" for qw(tu tu_p);
push @setup, q{SELECT rowbranch.enable(t) FROM unnest(ARRAY['rs', 'st', 'tt', 'tu']::regclass[]) t;}, q{SELECT rowbranch.create_branch('f');},
  q{SET rowbranch.branch = 'f';};
push @setup, "UPDATE $_ SET note = note WHERE id IN (3, 23, 43);" for qw(rs st tt tu);
push @setup, 'DELETE FROM log;';
$node->safe_psql($database, join("\n", @setup));
is(query('-c', 'SELECT count(*) FROM rowbranch.enabled'), '4', 'four tables enabled before the branch');

my $update = q{WITH up AS (INSERT INTO {t} AS u VALUES ({k}, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT count(*) FROM up};
my $nothing = q{WITH up AS (INSERT INTO {t} AS u VALUES ({k}, 'up') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT count(*) FROM up};
my $by_code = q{WITH up AS (INSERT INTO {t} AS u VALUES ({k}, 'c{k}', 'up') ON CONFLICT (code) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT count(*) FROM up};

sub filled
{
	my ($text, $table, $key) = @_;
	return $text =~ s/\{t\}/$table/gr =~ s/\{k\}/$key/gr;
}

my $races = 0;

sub race
{
	my ($branch, $table, $key, $first, $second) = @_;
	my $name = 'second' . ++$races;
	my $holder = $node->background_psql($database, on_error_stop => 0);
	$holder->query_safe('SET client_min_messages = warning');
	$holder->query_safe("SET rowbranch.branch = '$branch'");
	$holder->query_safe(q{SET rb.who = 'first'});
	$holder->query_safe('BEGIN');
	$holder->query(filled($first, $table, $key));
	my $said = '';
	my $run = IPC::Run::start(
		psql_command($name, '-v', 'VERBOSITY=sqlstate', '-c', "SET rowbranch.branch = '$branch'", '-c', q{SET rb.who = 'second'}, '-c', filled($second, $table, $key)),
		'<', \undef, '>&', \$said);
	my $deadline = time + $PostgreSQL::Test::Utils::timeout_default;
	my $waited = 0;
	while ($run->pumpable && time < $deadline)
	{
		if (waiting_on_lock($name))
		{
			$waited = 1;
			last;
		}
		$run->pump_nb;
		usleep(20_000);
	}
	$holder->query_safe('COMMIT');
	$holder->quit;
	$run->finish;
	my @codes = $said =~ /ERROR: *([0-9A-Z]{5})/g;
	my $returned = join(',', grep { !/ERROR/ && $_ ne '' } split /\n/, $said);
	my $row = query('-c', "SET rowbranch.branch = '$branch'", '-c', "SELECT coalesce(string_agg(id || ':' || note, ','), 'none') FROM $table WHERE id = $key");
	my $triggers = query('-c', q{WITH gone AS (DELETE FROM log RETURNING n, who, line) SELECT coalesce(string_agg(line, ' | ' ORDER BY n) FILTER (WHERE who = 'second'), '') FROM gone});
	return ($waited ? 'waited' : 'at once') . " returned [$returned] " . (@codes ? $codes[-1] : 'ok') . " row $row second's triggers $triggers";
}

sub pair
{
	my ($label, $table, $base, $first, $second, $compared) = @_;
	for my $spot ([ 'main', $base + 1, 'an existing key on main' ], [ 'main', $base + 101, 'a new key on main' ], [ 'f', $base + 2, 'a key f inherits' ],
		[ 'f', $base + 3, 'a key f wrote before' ], [ 'f', $base + 102, 'a new key on f' ])
	{
		my ($branch, $key, $kind) = @$spot;
		my $plain = race($branch, "${table}_p", $key, $first, $second);
		my $enabled = race($branch, $table, $key, $first, $second);
		if ($compared eq 'results')
		{
			s/^.*? returned/ returned/ for ($plain, $enabled);
		}
		is($enabled, $plain =~ /^psql:|rror/m ? "an answer from the plain table, not: $plain" : $plain, "$label on $table, $kind: as on a plain table");
	}
}

pair('two nested DO UPDATE', 'rs', 0, $update, $update, 'all');
pair('two nested DO UPDATE', 'st', 0, $update, $update, 'all');
pair('two nested DO UPDATE', 'tt', 0, $update, $update, 'all');
pair('two nested DO UPDATE on a unique column', 'tu', 0, $by_code, $by_code, 'all');
pair('two nested DO NOTHING', 'st', 20, $nothing, $nothing, 'all');
pair('two nested DO NOTHING', 'tt', 20, $nothing, $nothing, 'all');
pair('nested DO UPDATE, then nested DO NOTHING (results, rows and triggers; a DO NOTHING on a row another session updates does not wait, at the top level too)',
	'tt', 40, $update, $nothing, 'results');

done_testing();
