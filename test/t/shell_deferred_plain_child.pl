use strict;
use warnings FATAL => 'all';
use IPC::Run;
use Time::HiRes qw(usleep);
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('deferred_plain_child');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
my $database = 'rb_deferred_plain_child';
$node->safe_psql('postgres', "CREATE DATABASE $database");

sub psql_command
{
	my (@args) = @_;
	return [ $node->installed_command('psql'), '-X', '-q', '-At', '-d', $node->connstr($database), @args ];
}

sub raw_query
{
	my (@args) = @_;
	my $out = '';
	IPC::Run::run(psql_command(@args), '<', \undef, '>&', \$out);
	$out =~ s/\n+\z//;
	return $out;
}

sub query { return raw_query('-v', 'VERBOSITY=sqlstate', map { ('-c', $_) } @_); }

sub spaced { return join(' ', split /\n/, $_[0]); }

sub setup { $node->safe_psql($database, join("\n", @_)); }

sub on_table
{
	my ($text, $table) = @_;
	$text =~ s/\{t\}/$table/g;
	return $text;
}

sub against_plain
{
	my ($label, $enabled, $plain) = @_;
	die "the plain twin gave no answer for: $label" if $plain eq '';
	is($enabled, $plain, $label);
}

sub same
{
	my ($label, $script) = @_;
	against_plain($label, spaced(query(on_table($script, 's'))), spaced(query(on_table($script, 'p'))));
}

sub reads
{
	my ($what, $ids) = @_;
	same("rows of the tables after: $what", "SELECT string_agg(id::text, ',' ORDER BY id) FROM {t} WHERE id > 290 OR id IN ($ids);
SELECT string_agg(id || '>' || pid, ',' ORDER BY id) FROM {t}_kids WHERE id > 290 OR id IN ($ids) OR pid IN ($ids);");
}

sub drop_key_refusal
{
	my ($table) = @_;
	my $out = raw_query('-c', 'BEGIN', '-c', "DELETE FROM $table WHERE id = 53 RETURNING id", '-c', "ALTER TABLE ${table}_kids DROP CONSTRAINT ${table}_kids_pid_fkey",
		'-c', 'ROLLBACK');
	my $refusal = join("\n", $out =~ /(ERROR: .*)/g);
	$refusal =~ s/"$table"/"{t}"/g;
	return $refusal;
}

sub on_f { return spaced(query(q{SET rowbranch.branch = 'f'}, $_[0])); }

sub keyed
{
	my ($text, $table, $k) = @_;
	$text = on_table($text, $table);
	$text =~ s/\{k\}/$k/g;
	return $text;
}

sub waited_at
{
	return $node->safe_psql('postgres', "SELECT CASE WHEN query LIKE 'COMMIT%' THEN 'COMMIT' ELSE split_part(query, ' ', 1) END FROM pg_stat_activity
		WHERE datname = '$database' AND application_name = 'second' AND wait_event_type = 'Lock'");
}

sub race
{
	my ($branch, $table, $level, $ending, $k, $first, $second) = @_;
	my $holder = $node->background_psql($database, on_error_stop => 0);
	$holder->query_safe('SET client_min_messages = warning');
	$holder->query_safe("SET rowbranch.branch = '$branch'");
	$holder->query_safe('BEGIN');
	$holder->query(keyed($first, $table, $k));
	my $out = '';
	my $run;
	{
		local $ENV{PGAPPNAME} = 'second';
		$run = IPC::Run::start(psql_command('-v', 'VERBOSITY=sqlstate', '-c', "SET rowbranch.branch = '$branch'", '-c', "BEGIN ISOLATION LEVEL $level",
				'-c', keyed($second, $table, $k), '-c', 'COMMIT'), '<', \undef, '>&', \$out);
	}
	my $waited = 'none';
	my $deadline = time + $PostgreSQL::Test::Utils::timeout_default;
	while ($run->pumpable && time < $deadline)
	{
		my $at = waited_at();
		if ($at ne '')
		{
			$waited = $at;
			last;
		}
		$run->pump_nb;
		usleep(20_000);
	}
	$holder->query($ending);
	$holder->quit;
	$run->finish;
	my $returned = join(',', grep { !/^(COMMIT|)$/ } split /\n/, $out);
	my $rows = spaced(query("SET rowbranch.branch = '$branch'", "SELECT coalesce(string_agg(id::text, ','), '-') FROM $table WHERE id = $k",
			"SELECT coalesce(string_agg(id || '>' || pid, ','), '-') FROM ${table}_kids WHERE pid = $k"));
	return "waited at $waited: $returned; rows $rows";
}

sub pairs
{
	my ($label, $k, $first, $second) = @_;
	for my $branch ('main', 'f')
	{
		for my $level ('READ COMMITTED', 'REPEATABLE READ')
		{
			for my $ending ('COMMIT', 'ROLLBACK')
			{
				$k++;
				my $enabled = race($branch, 's', $level, $ending, $k, $first, $second);
				my $plain = race('main', 'p', $level, $ending, $k, $first, $second);
				against_plain("$label, on $branch at $level, the other session ends with $ending", $enabled, $plain);
			}
		}
	}
}

my $tables = q{CREATE TABLE {t} (id int PRIMARY KEY, qty int);
INSERT INTO {t} SELECT k, 5 FROM generate_series(1, 300) k;
CREATE TABLE {t}_kids (id int PRIMARY KEY, pid int REFERENCES {t} DEFERRABLE INITIALLY DEFERRED);
INSERT INTO {t}_kids SELECT k, k FROM generate_series(1, 300) k;
CREATE TABLE {t}_late (id int PRIMARY KEY, pid int CONSTRAINT {t}_late_key REFERENCES {t} DEFERRABLE INITIALLY IMMEDIATE);
INSERT INTO {t}_late SELECT k, k FROM generate_series(24, 39) k;
CREATE TABLE {t}_strict (id int PRIMARY KEY, pid int REFERENCES {t} ON DELETE RESTRICT DEFERRABLE INITIALLY DEFERRED);
INSERT INTO {t}_strict SELECT k, k FROM generate_series(291, 300) k;};
setup('CREATE EXTENSION pg_rowbranch;', on_table($tables, 's'), on_table($tables, 'p'),
	'CREATE TABLE s_more (id int PRIMARY KEY, pid int CONSTRAINT s_more_key REFERENCES s DEFERRABLE INITIALLY DEFERRED);',
	'INSERT INTO s_more SELECT k, k FROM generate_series(70, 79) k;');
setup(q{SELECT rowbranch.enable('s');});
is(query(q{SELECT string_agg(e.user_rel::regclass::text, ',') FROM rowbranch.enabled e}), 's',
	's is enabled, its referencing tables and the twins stay plain');
is(query(q{SELECT string_agg(rowbranch.user_name(k.child) || ':' || k.deferral::text, ',' ORDER BY k.name) FROM rowbranch.foreign_keys k}),
	's_kids:d,s_late:i,s_more:d,s_strict:d', 'the three keys keep their deferral');
is(query(q{SELECT string_agg(c.conrelid::regclass || '.' || c.conname || ':' || c.condeferred, ',' ORDER BY c.conname)
	FROM pg_constraint c WHERE c.conrelid IN ('s_kids'::regclass, 's_late'::regclass, 's_strict'::regclass) AND c.contype IN ('f', 't')}),
	's_kids.s_kids_pid_fkey:true,s_late.s_late_key:false,s_strict.s_strict_pid_fkey:true',
	'each deferrable key has a constraint of its name on its referencing table, as on a plain table');

same('delete of a referenced row, then of its referencing row',
	'BEGIN; DELETE FROM {t} WHERE id = 11 RETURNING id; DELETE FROM {t}_kids WHERE id = 11 RETURNING id; COMMIT;');
same('delete of a referenced row whose referencing row stays: 23503 at COMMIT, after the RETURNING row', 'BEGIN; DELETE FROM {t} WHERE id = 12 RETURNING id; COMMIT;');
same('key move of a referenced row, then of the referencing value',
	'BEGIN; UPDATE {t} SET id = 513 WHERE id = 13 RETURNING id; UPDATE {t}_kids SET pid = 513 WHERE id = 13 RETURNING pid; COMMIT;');
same('referencing row inserted before its referenced row',
	'BEGIN; INSERT INTO {t}_kids VALUES (314, 314) RETURNING id; INSERT INTO {t} VALUES (314, 5) RETURNING id; COMMIT;');
same('SET CONSTRAINTS ALL IMMEDIATE before the delete: 23503 at the DELETE',
	'BEGIN; SET CONSTRAINTS ALL IMMEDIATE; DELETE FROM {t} WHERE id = 15 RETURNING id; COMMIT;');
same('SET CONSTRAINTS ALL IMMEDIATE after the delete: 23503 at SET CONSTRAINTS',
	'BEGIN; DELETE FROM {t} WHERE id = 16 RETURNING id; SET CONSTRAINTS ALL IMMEDIATE; COMMIT;');
reads("the unit body's transactions", '11, 12, 13, 15, 16, 314, 513');

same("SET CONSTRAINTS by the key's name after the delete: 23503 there",
	'BEGIN; DELETE FROM {t} WHERE id = 17 RETURNING id; SET CONSTRAINTS {t}_kids_pid_fkey IMMEDIATE; COMMIT;');
same("SET CONSTRAINTS by the key's name, then the referencing row goes too",
	'BEGIN; DELETE FROM {t} WHERE id = 18 RETURNING id; DELETE FROM {t}_kids WHERE id = 18 RETURNING id; SET CONSTRAINTS {t}_kids_pid_fkey IMMEDIATE; COMMIT;');
same('a referencing row without its row that is deleted again before COMMIT is not checked',
	'BEGIN; INSERT INTO {t}_kids VALUES (319, 319) RETURNING id; DELETE FROM {t}_kids WHERE id = 319 RETURNING id; COMMIT;');
same('a referencing row without its row whose value changes again before COMMIT is checked for the new value only',
	'BEGIN; INSERT INTO {t}_kids VALUES (320, 320) RETURNING id; UPDATE {t}_kids SET pid = 20 WHERE id = 320 RETURNING pid; COMMIT;');
same('a referencing row without its row stays: 23503 at COMMIT', 'BEGIN; INSERT INTO {t}_kids VALUES (321, 321) RETURNING id; COMMIT;');
same('a referenced row deleted and inserted again before COMMIT',
	'BEGIN; DELETE FROM {t} WHERE id = 22 RETURNING id; INSERT INTO {t} VALUES (22, 7) RETURNING id; COMMIT;');
same('a delete rolled back to a savepoint queues nothing', 'BEGIN; SAVEPOINT a; DELETE FROM {t} WHERE id = 23 RETURNING id; ROLLBACK TO a; COMMIT;');
same('an INITIALLY IMMEDIATE key is checked at the DELETE', 'BEGIN; DELETE FROM {t} WHERE id = 24 RETURNING id; COMMIT;');
same('an INITIALLY IMMEDIATE key after SET CONSTRAINTS ALL DEFERRED is checked at COMMIT',
	'BEGIN; SET CONSTRAINTS ALL DEFERRED; DELETE FROM {t} WHERE id = 25 RETURNING id; DELETE FROM {t}_late WHERE id = 25 RETURNING id; DELETE FROM {t}_kids WHERE id = 25 RETURNING id; COMMIT;');
same('an INITIALLY IMMEDIATE key after SET CONSTRAINTS <name> DEFERRED: 23503 at COMMIT',
	'BEGIN; SET CONSTRAINTS {t}_late_key, {t}_kids_pid_fkey DEFERRED; DELETE FROM {t} WHERE id = 26 RETURNING id; COMMIT;');
same('an INITIALLY IMMEDIATE key: a referencing row before its row, after SET CONSTRAINTS ALL DEFERRED',
	'BEGIN; SET CONSTRAINTS ALL DEFERRED; INSERT INTO {t}_late VALUES (327, 327) RETURNING id; INSERT INTO {t} VALUES (327, 5) RETURNING id; COMMIT;');
same('an INITIALLY IMMEDIATE key: a referencing row before its row: 23503 at the INSERT',
	'BEGIN; INSERT INTO {t}_late VALUES (328, 328) RETURNING id; COMMIT;');
same('ON DELETE RESTRICT is not deferred: 23001 at the DELETE',
	'BEGIN; DELETE FROM {t} WHERE id = 291 RETURNING id; DELETE FROM {t}_strict WHERE id = 291 RETURNING id; COMMIT;');
reads('the further cases', '17, 18, 22, 23, 24, 25, 26, 291, 319, 320, 321, 327, 328');
same('ALTER TABLE of the referenced table while its check is pending: 55006',
	'BEGIN; DELETE FROM {t} WHERE id = 50 RETURNING id; ALTER TABLE {t} ADD COLUMN extra int; COMMIT;');
same('ALTER TABLE of the referencing table while its check is pending: 55006',
	'BEGIN; INSERT INTO {t}_kids VALUES (330, 330) RETURNING id; ALTER TABLE {t}_kids ADD COLUMN extra int; COMMIT;');
same('DROP TABLE of the referencing table while its check is pending: 55006',
	'BEGIN; INSERT INTO {t}_kids VALUES (331, 331) RETURNING id; DROP TABLE {t}_kids; COMMIT;');
same('DROP TABLE of a referencing table while only a check of the referenced row is pending goes through',
	q{BEGIN; DELETE FROM {t} WHERE id = 52 RETURNING id; DELETE FROM {t}_kids WHERE id = 52; DROP TABLE {t}_strict; SELECT 'dropped'; ROLLBACK;});
against_plain('DROP CONSTRAINT of the key while a check of its referenced row is pending names the referenced table, as on a plain table',
	drop_key_refusal('s'), drop_key_refusal('p'));

setup(q{CREATE FUNCTION kids_noop() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN RETURN NULL; END';},
	'CREATE CONSTRAINT TRIGGER kids_watch AFTER INSERT ON s_kids DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION kids_noop();');
setup('ALTER TABLE s_late RENAME CONSTRAINT s_late_key TO s_late_renamed;', 'ALTER TABLE p_late RENAME CONSTRAINT p_late_key TO p_late_renamed;');
is(query(q{SELECT string_agg(c.conname, ',' ORDER BY c.conname) FROM pg_constraint c WHERE c.conrelid = 's_kids'::regclass AND c.contype = 't'}),
	'kids_watch,s_kids_pid_fkey', "a user's constraint trigger on a referencing table stays when the keys' constraints are made again");
same('SET CONSTRAINTS by the new name',
	'BEGIN; SET CONSTRAINTS {t}_late_renamed DEFERRED; DELETE FROM {t} WHERE id = 31 RETURNING id; DELETE FROM {t}_late WHERE id = 31; DELETE FROM {t}_kids WHERE id = 31; COMMIT;');
same('SET CONSTRAINTS by the old name: 42704', 'BEGIN; SET CONSTRAINTS {t}_late_key DEFERRED; COMMIT;');
same('DROP CONSTRAINT of the renamed key', 'ALTER TABLE {t}_late DROP CONSTRAINT {t}_late_renamed; SELECT count(*) FROM {t}_late;');
same('the dropped key no longer checks',
	'BEGIN; DELETE FROM {t}_kids WHERE id = 32; DELETE FROM {t}_strict WHERE id = 32; DELETE FROM {t} WHERE id = 32 RETURNING id; COMMIT;');
is(query(q{SELECT count(*) FROM pg_constraint c WHERE c.conrelid = 's_late'::regclass AND c.contype = 't'}), '0',
	'no constraint is left on the table whose key was dropped');

is(query(q{SELECT string_agg(c.conrelid::regclass || '.' || c.conname, ',') FROM pg_constraint c WHERE c.conname = 's_more_key'}), 's_more.s_more_key',
	"while s_more is plain, its key's constraint is on it");
setup(q{SELECT rowbranch.enable('s_more');});
is(query(q{SELECT string_agg(c.conrelid::regclass || '.' || c.contype::text, ',') FROM pg_constraint c WHERE c.conname = 's_more_key'}), 's_more.t',
	"after enable('s_more') the key's constraint is on the view only");
is(spaced(query('BEGIN; DELETE FROM s WHERE id = 70 RETURNING id; DELETE FROM s_kids WHERE id = 70 RETURNING id; COMMIT;')), '70 70 ERROR:  23503',
	'the key between the two enabled tables is still checked at COMMIT');
is(spaced(query('BEGIN; DELETE FROM s WHERE id = 71 RETURNING id; DELETE FROM s_kids WHERE id = 71 RETURNING id; DELETE FROM s_more WHERE id = 71 RETURNING id; COMMIT;')),
	'71 71 71', 'and goes through when the referencing rows go too');

setup(q{SELECT rowbranch.create_branch('f');});
is(on_f('BEGIN; DELETE FROM s WHERE id = 41 RETURNING id; COMMIT;'), '41 ERROR:  23503',
	'on f: delete of a referenced row whose referencing row stays: 23503 at COMMIT');
is(on_f('BEGIN; DELETE FROM s WHERE id = 42 RETURNING id; DELETE FROM s_kids WHERE id = 42 RETURNING id; COMMIT;'), '42 42',
	'on f: delete of a referenced row and of its referencing row commits');
is(on_f('BEGIN; DELETE FROM s WHERE id = 43 RETURNING id; INSERT INTO s VALUES (43, 9) RETURNING id; COMMIT;'), '43 43',
	'on f: delete of a referenced row inserted again on f commits');
is(on_f('BEGIN; SET CONSTRAINTS ALL IMMEDIATE; DELETE FROM s WHERE id = 44 RETURNING id; COMMIT;'), 'ERROR:  23503',
	'on f: SET CONSTRAINTS ALL IMMEDIATE before the delete: 23503 at the DELETE');
is(on_f('BEGIN; INSERT INTO s_kids VALUES (345, 345) RETURNING id; INSERT INTO s VALUES (345, 5) RETURNING id; COMMIT;'), '345 345 ERROR:  23503',
	'on f: a referencing row before its row, which only f gets: 23503 at COMMIT (main does not see it)');
is(spaced(query('BEGIN; UPDATE s SET id = 546 WHERE id = 46 RETURNING id; UPDATE s_kids SET pid = 546 WHERE id = 46 RETURNING pid; COMMIT;')),
	'546 546 ERROR:  23503', 'on main: a key move whose new key f does not see: 23503 at COMMIT');
is(spaced(query('BEGIN; INSERT INTO s_kids VALUES (347, 347) RETURNING id; INSERT INTO s VALUES (347, 5) RETURNING id; COMMIT;')),
	'347 347 ERROR:  23503', 'on main: a referencing row before its row, which f does not see: 23503 at COMMIT');
is(spaced(query(q{BEGIN; INSERT INTO s_kids VALUES (348, 348) RETURNING id; INSERT INTO s VALUES (348, 5) RETURNING id; SET rowbranch.branch = 'f'; INSERT INTO s VALUES (348, 5) RETURNING id; COMMIT;})),
	'348 348 348', 'on main: a referencing row before its row, given on both branches, commits');
is(spaced(query('BEGIN; DELETE FROM s WHERE id = 49 RETURNING id; DELETE FROM s_kids WHERE id = 49 RETURNING id; COMMIT;')), '49 49',
	'on main: delete of a row f still sees, and of its referencing row, commits');
is(spaced(query(q{SELECT string_agg(id::text, ',' ORDER BY id) FROM s WHERE id BETWEEN 41 AND 49 OR id BETWEEN 341 AND 349}, q{SET rowbranch.branch = 'f'},
	q{SELECT string_agg(id::text, ',' ORDER BY id) FROM s WHERE id BETWEEN 41 AND 49 OR id BETWEEN 341 AND 349},
	q{SELECT string_agg(id || '>' || pid, ',' ORDER BY id) FROM s_kids WHERE id BETWEEN 41 AND 49 OR id BETWEEN 341 AND 349})),
	'41,42,43,44,45,46,47,48,348 41,43,44,45,46,47,48,49,348 41>41,43>43,44>44,45>45,46>46,47>47,48>48,348>348', 'rows on main and on f afterwards');

pairs("the other session's DELETE of the referencing row is uncommitted; this one deletes the referenced row", 100,
	'DELETE FROM {t}_kids WHERE id = {k}', 'DELETE FROM {t} WHERE id = {k} RETURNING id');
setup('DELETE FROM s_kids WHERE id BETWEEN 201 AND 208;', 'DELETE FROM p_kids WHERE id BETWEEN 201 AND 208;');
pairs("the other session's DELETE of the referenced row is uncommitted; this one inserts a referencing row", 200,
	'DELETE FROM {t} WHERE id = {k}', 'INSERT INTO {t}_kids VALUES ({k} + 600, {k}) RETURNING id');

for my $branch ('main', 'f')
{
	is(query("SET rowbranch.branch = '$branch'", 'SELECT count(*) FROM s_kids k WHERE NOT EXISTS (SELECT 1 FROM s WHERE s.id = k.pid)'), '0',
		"on $branch every row of s_kids has its row of s");
}

done_testing();
