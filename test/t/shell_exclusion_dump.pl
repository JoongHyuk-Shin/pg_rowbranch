use strict;
use warnings FATAL => 'all';
use IPC::Run;
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('exclusion_dump');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
$node->safe_psql('postgres', 'CREATE DATABASE rb_exclusion');
$node->safe_psql('postgres', 'CREATE DATABASE rb_exclusion_copy');

my $columns = 'id int PRIMARY KEY, r int4range, p point, t text, c inet, n int, CONSTRAINT spans_r EXCLUDE USING spgist (r WITH &&) WHERE (n > 0), '
  . 'CONSTRAINT spans_p EXCLUDE USING spgist (p kd_point_ops WITH ~=) DEFERRABLE';
my @changes = ('ALTER TABLE spans ADD CONSTRAINT spans_c EXCLUDE USING spgist (c WITH &&)',
	'ALTER TABLE spans ADD CONSTRAINT spans_t EXCLUDE USING spgist (t WITH =) INCLUDE (n) WITH (fillfactor = 70)',
	'ALTER TABLE spans ADD EXCLUDE USING spgist ((r * int4range(0, 100)) WITH -|-)',
	'ALTER TABLE spans ALTER t TYPE varchar(20)');
my @renames = ('ALTER TABLE spans RENAME CONSTRAINT spans_p TO spans_spot', 'ALTER INDEX spans_c RENAME TO spans_net');
$node->safe_psql('rb_exclusion', join(";\n",
		'CREATE EXTENSION pg_rowbranch', 'CREATE SCHEMA twin_s', "CREATE TABLE spans ($columns)", "CREATE TABLE twin_s.spans ($columns)",
		q{INSERT INTO spans VALUES (1, '[0,10)', '(1,1)', 'a', '10.0.0.0/24', 1)}, q{INSERT INTO twin_s.spans VALUES (1, '[0,10)', '(1,1)', 'a', '10.0.0.0/24', 1)},
		q{SELECT rowbranch.enable('spans')}, q{SELECT rowbranch.create_branch('f')},
		@changes, 'SET search_path = twin_s, public', @changes, 'RESET search_path',
		q{SET rowbranch.branch = 'f'}, 'BEGIN', q{INSERT INTO spans VALUES (3, '[5,6)', NULL, NULL, NULL, 0)}, 'SET CONSTRAINTS spans_p DEFERRED',
		q{INSERT INTO spans VALUES (4, NULL, '(1,1)', NULL, NULL, 1)}, 'DELETE FROM spans WHERE id = 1', 'COMMIT', 'RESET rowbranch.branch',
		@renames, 'SET search_path = twin_s, public', @renames) . ";\n");

my $dump = $node->basedir . '/rb_exclusion.sql';
$node->command_ok([ $node->installed_command('pg_dump'), '-f', $dump, '-d', $node->connstr('rb_exclusion') ], 'pg_dump of rb_exclusion');
$node->command_ok([ $node->installed_command('psql'), '-X', '-q', '-v', 'ON_ERROR_STOP=1', '-o', '/dev/null', '-f', $dump, '-d', $node->connstr('rb_exclusion_copy') ],
	'rb_exclusion restores into rb_exclusion_copy');

sub in_copy
{
	my (@args) = @_;
	my $out = '';
	IPC::Run::run([ $node->installed_command('psql'), '-X', '-q', '-At', '-v', 'VERBOSITY=sqlstate', @args, '-d', $node->connstr('rb_exclusion_copy') ],
		'<', \undef, '>&', \$out);
	chomp $out;
	return $out;
}

sub on_copy
{
	my ($branch, $statement) = @_;
	return in_copy('-c', "SET rowbranch.branch = '$branch'", '-c', $statement);
}

sub code_of
{
	my ($out) = @_;
	return $out =~ /ERROR: *([0-9A-Z]{5})/ ? $1 : '';
}

sub definitions
{
	my ($table) = @_;
	return in_copy('-c', "SELECT string_agg(conname || ' ' || pg_get_constraintdef(oid), '; ' ORDER BY conname) FROM pg_constraint WHERE contype = 'x' AND conrelid = '$table'::regclass");
}

is(join("\n",
		code_of(on_copy('f', q{INSERT INTO spans VALUES (9, NULL, '(1,1)', NULL, NULL, 1)})),
		code_of(on_copy('main', q{INSERT INTO spans VALUES (9, '[5,6)', NULL, NULL, NULL, 1)})),
		code_of(on_copy('main', q{INSERT INTO spans VALUES (9, NULL, NULL, 'a', NULL, 1)})),
		on_copy('f', q{INSERT INTO spans VALUES (9, '[8,9)', NULL, NULL, NULL, 1) RETURNING id})),
	"23P01\n23P01\n23P01\n9", 'spgist: on f after a dump and restore');
in_copy('-c', q{SELECT rowbranch.drop_branch(name) FROM rowbranch.branches() WHERE name <> 'main'}, '-c', q{SELECT rowbranch.disable('spans')});
my $built = 'spans_expr_excl EXCLUDE USING spgist (((r * int4range(0, 100))) WITH -|-); spans_net EXCLUDE USING spgist (c WITH &&); '
  . 'spans_r EXCLUDE USING spgist (r WITH &&) WHERE ((n > 0)); spans_spot EXCLUDE USING spgist (p kd_point_ops WITH ~=) DEFERRABLE; '
  . "spans_t EXCLUDE USING spgist (t WITH =) INCLUDE (n) WITH (fillfactor='70')";
is(definitions('spans') . "\n" . definitions('twin_s.spans'), "$built\n$built", 'spgist: disable() in rb_exclusion_copy gives the table its constraints as they were');

my $history_file = 'test/sql/shell_exclusion.sql';
open my $history_fh, '<', $history_file or die "$history_file: $!";
my $history = do { local $/; <$history_fh> };
close $history_fh;
my $teardown = index($history, "\nDROP DATABASE rb_exclusion;\n");
die "no DROP DATABASE rb_exclusion in $history_file" if $teardown < 0;
my $reconnect = rindex($history, "\n\\c :\"testdb\" :\"boot\"\n", $teardown);
die "no reconnect before the teardown of $history_file" if $reconnect < 0;
my $replay = substr($history, 0, $reconnect + 1);
my $replayed = '';
$node->safe_psql('postgres', 'DROP DATABASE rb_exclusion');
IPC::Run::run([ $node->installed_command('psql'), '-X', '-a', '-q', '-d', $node->connstr('postgres') ], '<', \$replay, '>&', \$replayed);
my $expected_file = 'test/expected/shell_exclusion.out';
open my $expected_fh, '<', $expected_file or die "$expected_file: $!";
my $expected = do { local $/; <$expected_fh> };
close $expected_fh;
my $expected_cut = rindex($expected, "\n\\c :\"testdb\" :\"boot\"\n", index($expected, "\nDROP DATABASE rb_exclusion;\n"));
die "no reconnect before the teardown of $expected_file" if $expected_cut < 0;
is($replayed, substr($expected, 0, $expected_cut + 1), "replaying $history_file up to its teardown prints what $expected_file expects");
my $state = q{SELECT concat_ws(' / ',
	(SELECT string_agg(name, ',' ORDER BY name) FROM rowbranch.branch_names),
	(SELECT string_agg(user_rel::text, ',' ORDER BY user_rel::text) FROM rowbranch.enabled),
	(SELECT string_agg(child::text || '.' || name || ':' || deferral::text, ',' ORDER BY child::text, name) FROM rowbranch.foreign_keys))};
my $history_state = $node->safe_psql('rb_exclusion', $state);
isnt($history_state, '', "replaying $history_file up to its teardown leaves enabled tables in rb_exclusion");
$node->safe_psql('postgres', 'CREATE DATABASE rb_exclusion_history');
my $history_dump = $node->basedir . '/rb_exclusion_history.sql';
$node->command_ok([ $node->installed_command('pg_dump'), '-f', $history_dump, '-d', $node->connstr('rb_exclusion') ],
	"pg_dump of rb_exclusion as $history_file left it");
$node->command_ok(
	[ $node->installed_command('psql'), '-X', '-q', '-v', 'ON_ERROR_STOP=1', '-o', '/dev/null', '-f', $history_dump, '-d', $node->connstr('rb_exclusion_history') ],
	"rb_exclusion as $history_file left it restores into rb_exclusion_history");
is($node->safe_psql('rb_exclusion_history', $state), $history_state, 'the restored copy has the branches, enabled tables and keys of the original');

done_testing();
