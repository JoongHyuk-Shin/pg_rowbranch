use strict;
use warnings FATAL => 'all';
use IPC::Run;
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('plain_child_names');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;

our $database = 'rb_plain_child_names';

sub run_psql
{
	my (@args) = @_;
	my $out = '';
	IPC::Run::run([ $node->installed_command('psql'), '-X', '-q', '-At', '-d', $node->connstr($database), @args ], '<', \undef, '>&', \$out);
	chomp $out;
	return $out;
}

sub setup
{
	my (@args) = @_;
	my $out = '';
	IPC::Run::run([ $node->installed_command('psql'), '-X', '-q', '-At', '-v', 'ON_ERROR_STOP=1', '-d', $node->connstr($database), @args ],
		'<', \undef, '>&', \$out) or die "setup failed: $out";
}

sub ran
{
	my ($verbosity, $sql) = @_;
	(my $out = run_psql('-v', "VERBOSITY=$verbosity", '-c', $sql)) =~ s/twin/shop/g;
	return $out;
}

sub compared
{
	my ($verbosity, $label, $sql) = @_;
	(my $on_plain = $sql) =~ s/@/twin/g;
	(my $on_enabled = $sql) =~ s/@/shop/g;
	my $plain = ran($verbosity, $on_plain);
	my $enabled = ran($verbosity, $on_enabled);
	if ("$plain$enabled" =~ /psql:|could not connect/)
	{
		fail("$label: no answer from the server: [$plain] [$enabled]");
		return;
	}
	is($enabled, $plain, $label);
}

sub both
{
	my ($sql) = @_;
	(my $label = $sql) =~ s/@/shop/g;
	compared('sqlstate', $label, $sql);
}

sub message
{
	my ($sql) = @_;
	(my $label = $sql) =~ s/@/shop/g;
	compared('terse', "the message of $label", $sql);
}

$node->safe_psql('postgres', 'CREATE DATABASE rb_plain_child_names');
$node->safe_psql('postgres', 'CREATE DATABASE rb_plain_child_names_copy');
$node->safe_psql('postgres', 'CREATE ROLE rb_pcn_other');

my $a50 = 'a' x 50;
my $b62 = 'b' x 62;
for my $t ('shop', 'twin')
{
	setup('-c', "CREATE TABLE $t (id int PRIMARY KEY, note text)", '-c', "INSERT INTO $t VALUES (1, 'a'), (2, 'b')",
		'-c', "CREATE TABLE ${t}_kids (id int PRIMARY KEY, pid int CONSTRAINT ${t}_kids_fk REFERENCES $t, qid int)",
		'-c', "INSERT INTO ${t}_kids VALUES (1, 1, 1)",
		'-c', "CREATE TABLE ${t}_one (id int PRIMARY KEY)", '-c', "CREATE TABLE ${t}_two (id int PRIMARY KEY)",
		'-c', "INSERT INTO ${t}_one VALUES (1)", '-c', "INSERT INTO ${t}_two VALUES (1)",
		'-c', "CREATE TABLE ${t}_both (id int PRIMARY KEY, one int CONSTRAINT ${t}_both_one REFERENCES ${t}_one, two int CONSTRAINT ${t}_both_two REFERENCES ${t}_two)");
}
setup('-c', 'CREATE EXTENSION pg_rowbranch', '-c', "SELECT rowbranch.enable(t) FROM unnest(ARRAY['shop', 'shop_one', 'shop_two']::regclass[]) t",
	'-c', "SELECT rowbranch.create_branch('f')");
is(run_psql('-c', "SELECT (SELECT string_agg(user_rel::text, ' ' ORDER BY user_rel::text) FROM rowbranch.enabled), (SELECT count(*) FROM pg_constraint WHERE conrelid = 'shop_kids'::regclass AND contype = 'f')"),
	'shop shop_one shop_two|0', 'shop, shop_one and shop_two are the enabled tables and shop_kids keeps its key in the extension');

both('ALTER TABLE @_kids RENAME CONSTRAINT @_kids_fk TO @_kids_fk2');
both('INSERT INTO @_kids VALUES (2, 9, 1)');
message('INSERT INTO @_kids VALUES (2, 9, 1)');
both('DELETE FROM @ WHERE id = 1');
both("ALTER TABLE \@_kids ADD CONSTRAINT ${a50}1 FOREIGN KEY (qid) REFERENCES \@");
both("ALTER TABLE \@_kids ADD CONSTRAINT ${a50}2 FOREIGN KEY (qid) REFERENCES \@");
both('INSERT INTO @_kids VALUES (3, 1, 9)');
both("ALTER TABLE \@_kids DROP CONSTRAINT ${a50}2");
both('INSERT INTO @_kids VALUES (4, 2, 9)');
both("ALTER TABLE \@_kids DROP CONSTRAINT ${a50}1");
both('INSERT INTO @_kids VALUES (5, 2, 9)');
both('ALTER TABLE @_kids DROP CONSTRAINT @_kids_fk2');
both('INSERT INTO @_kids VALUES (6, 9, 9)');
both('SELECT id, pid, qid FROM @_kids ORDER BY id');
both('SELECT id, note FROM @ ORDER BY id');

both('DELETE FROM @_kids WHERE id = 6');
both('UPDATE @_kids SET qid = 2 WHERE qid = 9');
both('ALTER TABLE @_kids ADD CONSTRAINT @_kids_back FOREIGN KEY (pid) REFERENCES @ (id)');
both('ALTER TABLE @_kids ADD CONSTRAINT @_kids_other FOREIGN KEY (qid) REFERENCES @');
both('ALTER TABLE @_kids RENAME CONSTRAINT @_kids_back TO @_kids_pkey');
both('ALTER TABLE @_kids RENAME CONSTRAINT @_kids_back TO @_kids_other');
both('ALTER TABLE @_kids RENAME CONSTRAINT @_kids_back TO @_kids_back');
both('ALTER TABLE @_kids RENAME CONSTRAINT @_kids_gone TO @_kids_new');
both('SET ROLE rb_pcn_other; ALTER TABLE @_kids RENAME CONSTRAINT @_kids_back TO @_kids_new');

both('ALTER TABLE @_kids RENAME TO @_kin');
both('INSERT INTO @_kin VALUES (7, 9, 1)');
message('INSERT INTO @_kin VALUES (7, 9, 1)');
both('ALTER TABLE @_kin RENAME COLUMN pid TO parent_id');
both('INSERT INTO @_kin (id, parent_id, qid) VALUES (8, 9, 1)');
both('INSERT INTO @_kin (id, parent_id, qid) VALUES (8, 2, 2)');
both('ALTER TABLE @ RENAME COLUMN id TO code');
both('INSERT INTO @_kin VALUES (9, 9, 2)');
both('DELETE FROM @ WHERE code = 2');
both('UPDATE @ SET code = 5 WHERE code = 2');
both('ALTER TABLE @_kin RENAME CONSTRAINT @_kids_back TO @_kin_back');
message('INSERT INTO @_kin VALUES (10, 9, 2)');
both('ALTER TABLE @_kin DROP CONSTRAINT @_kids_back');

both("ALTER TABLE \@_kin RENAME CONSTRAINT \@_kin_back TO ${b62}1");
both("ALTER TABLE \@_kin ADD CONSTRAINT ${b62}2 FOREIGN KEY (parent_id) REFERENCES \@");
message('INSERT INTO @_kin VALUES (11, 9, 2)');
both("ALTER TABLE \@_kin DROP CONSTRAINT ${b62}1");
message('INSERT INTO @_kin VALUES (11, 9, 2)');
both("ALTER TABLE \@_kin DROP CONSTRAINT ${b62}2");
both('INSERT INTO @_kin VALUES (11, 9, 2)');

both('ALTER TABLE @_kin DISABLE TRIGGER ALL');
both('ALTER TABLE @_kin RENAME CONSTRAINT @_kids_other TO @_kin_other');
both('INSERT INTO @_kin VALUES (12, 2, 9)');
both('ALTER TABLE @_kin ENABLE TRIGGER ALL');
both('INSERT INTO @_kin VALUES (13, 2, 9)');
message('INSERT INTO @_kin VALUES (13, 2, 9)');

both('ALTER TABLE @_kin ADD COLUMN rid int');
both('ALTER TABLE @_kin ADD CONSTRAINT @_kin_z FOREIGN KEY (rid) REFERENCES @');
both('ALTER TABLE @_kin ADD CONSTRAINT @_kin_y FOREIGN KEY (rid) REFERENCES @');
message('INSERT INTO @_kin VALUES (15, 2, 2, 9)');
both('ALTER TABLE @_kin RENAME CONSTRAINT @_kin_z TO @_kin_zz');
message('INSERT INTO @_kin VALUES (15, 2, 2, 9)');
both('ALTER TABLE @_kin DROP CONSTRAINT @_kin_y');
both('ALTER TABLE @_kin DROP CONSTRAINT @_kin_zz');
both('INSERT INTO @_kin VALUES (15, 2, 2, 9)');

both('DELETE FROM @_kin WHERE id = 12');
my $dump = $node->basedir . '/rb_plain_child_names.sql';
$node->command_ok([ $node->installed_command('pg_dump'), '-f', $dump, '-d', $node->connstr('rb_plain_child_names') ], 'pg_dump of the database');
$node->command_ok([ $node->installed_command('psql'), '-X', '-q', '-v', 'ON_ERROR_STOP=1', '-d', $node->connstr('rb_plain_child_names_copy'), '-f', $dump ],
	'the dump restores');
$database = 'rb_plain_child_names_copy';
message('INSERT INTO @_kin VALUES (14, 2, 9)');
both('ALTER TABLE @_kin DROP CONSTRAINT @_kids_other');
both('ALTER TABLE @_kin DROP CONSTRAINT @_kin_other');
both('INSERT INTO @_kin VALUES (14, 2, 9)');
both('SELECT id, parent_id, qid, rid FROM @_kin ORDER BY id');
both('SELECT code, note FROM @ ORDER BY code');

both('INSERT INTO @_both VALUES (1, 9, 1)');
both('DROP TABLE @_one CASCADE');
both('INSERT INTO @_both VALUES (1, 9, 9)');
both('INSERT INTO @_both VALUES (1, 9, 1)');
both('DROP TABLE @_two CASCADE');
both('INSERT INTO @_both VALUES (2, 9, 9)');
both('SELECT id, one, two FROM @_both ORDER BY id');
is(run_psql('-c', "SELECT (SELECT count(*) FROM rowbranch.foreign_keys), (SELECT count(*) FROM pg_trigger WHERE tgfoid = 'rowbranch.check_plain_child()'::regprocedure)"),
	'0|0', 'no key and no check trigger left in the restored copy');

done_testing();
