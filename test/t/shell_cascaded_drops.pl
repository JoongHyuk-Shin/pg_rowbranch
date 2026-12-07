use strict;
use warnings FATAL => 'all';
use IPC::Run;
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('cascaded_drops');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
$node->safe_psql('postgres', 'CREATE DATABASE rb_cd');

sub q_out
{
	my @args = @_;
	my $out = '';
	IPC::Run::run([ $node->installed_command('psql'), '-X', '-q', '-At', '-d', $node->connstr('rb_cd'), @args ], '<', \undef, '>&', \$out);
	$out =~ s/\n+\z//;
	return $out;
}

sub setup
{
	my @statements = @_;
	$node->command_ok([ $node->installed_command('psql'), '-X', '-q', '-At', '-d', $node->connstr('rb_cd'), '-v', 'ON_ERROR_STOP=1',
			'-o', '/dev/null', map { ('-c', $_) } @statements ], 'setup: ' . join(' ', @statements));
}

sub outcome
{
	my ($branch, $statement) = @_;
	my $out = q_out('-v', 'VERBOSITY=sqlstate', '-c', 'SET client_min_messages = warning', '-c', "SET rowbranch.branch = '$branch'", '-c', $statement);
	my ($error) = grep { /^ERROR/ } split(/\n/, $out);
	return defined $error ? ($error =~ /([0-9A-Z]{5})$/ ? $1 : '') : ($out =~ tr/\n/ /r) . ' ';
}

sub rows
{
	my ($table) = @_;
	return q_out('-c', "SET rowbranch.branch = 'main'", '-c', "SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM $table r");
}

sub named
{
	my ($template, $table) = @_;
	return $template =~ s/\@/$table/gr;
}

sub prepare
{
	my ($scenario, $template) = @_;
	setup(named($template, "twin_$scenario"));
	setup(named($template, "shop_$scenario"));
	setup("SELECT rowbranch.enable('shop_$scenario')");
}

sub compare
{
	my ($scenario, @steps) = @_;
	for my $step (@steps)
	{
		my ($branch, $template) = split(/\|/, $step, 2);
		my $plain = outcome('main', named($template, "twin_$scenario"));
		my $enabled = outcome($branch, named($template, "shop_$scenario"));
		is($enabled, $plain, "$scenario: " . named($template, "shop_$scenario") . " gives [$plain]");	}
}

my $extensions = $node->basedir . '/extensions';
mkdir $extensions;
mkdir "$extensions/extension";
for my $t ('twin_c', 'shop_c')
{
	append_to_file("$extensions/extension/rb_cd_$t.control", "default_version = '1'\n");
	append_to_file("$extensions/extension/rb_cd_$t--1.sql",
		"CREATE TABLE ${t}_towns (id int PRIMARY KEY); INSERT INTO ${t}_towns VALUES (1);\nCREATE TABLE ${t}_logs (id int PRIMARY KEY, shop_id int);\n");
}
setup('CREATE EXTENSION pg_rowbranch', "ALTER DATABASE rb_cd SET extension_control_path = '$extensions:\$system'");

prepare('a', q{CREATE SCHEMA @_side; CREATE TABLE @_side.towns (id int PRIMARY KEY); INSERT INTO @_side.towns VALUES (1), (2);
CREATE ROLE @_owner; CREATE TABLE @_owned (id int PRIMARY KEY); INSERT INTO @_owned VALUES (1); ALTER TABLE @_owned OWNER TO @_owner;
CREATE TABLE @ (id int PRIMARY KEY, town_id int, owned_id int); INSERT INTO @ VALUES (1, 1, 1);});
prepare('b', q{CREATE TABLE @_base (note text); CREATE TABLE @_towns (id int PRIMARY KEY) INHERITS (@_base); INSERT INTO @_towns (id) VALUES (1), (2);
CREATE DOMAIN @_code AS int; CREATE TABLE @_codes (c @_code PRIMARY KEY, label text); INSERT INTO @_codes VALUES (10, 'x');
CREATE TABLE @ (id int PRIMARY KEY, town_id int, code int); INSERT INTO @ VALUES (1, 1, 10), (2, 2, 10);
CREATE DOMAIN @_ref AS int; CREATE TABLE @_kids (id int PRIMARY KEY, ref @_ref REFERENCES @ (id)); INSERT INTO @_kids VALUES (1, 1);
CREATE TABLE @_logbase (line text); CREATE TABLE @_logs (id int PRIMARY KEY, shop_id int REFERENCES @) INHERITS (@_logbase);
INSERT INTO @_logs (id, shop_id) VALUES (1, 2);});
prepare('c', q{CREATE EXTENSION rb_cd_@; CREATE TABLE @ (id int PRIMARY KEY, town_id int); INSERT INTO @ VALUES (1, 1);});
setup("SELECT rowbranch.create_branch('f')");

compare('a',
	q{main|ALTER TABLE @ ADD CONSTRAINT @_town_fk FOREIGN KEY (town_id) REFERENCES @_side.towns},
	q{main|ALTER TABLE @ ADD CONSTRAINT @_owned_fk FOREIGN KEY (owned_id) REFERENCES @_owned},
	q{main|BEGIN; DROP SCHEMA @_side CASCADE; ROLLBACK},
	q{main|INSERT INTO @ VALUES (2, 9, 1)},
	q{f|DO $$ BEGIN DROP SCHEMA @_side CASCADE; RAISE EXCEPTION 'undo'; EXCEPTION WHEN raise_exception THEN NULL; END $$},
	q{f|INSERT INTO @ VALUES (3, 9, 1)},
	q{main|DROP OWNED BY @_owner},
	q{main|INSERT INTO @ VALUES (4, 1, 9)},
	q{main|DROP OWNED BY @_owner CASCADE},
	q{main|INSERT INTO @ VALUES (4, 1, 9) RETURNING id},
	q{f|UPDATE @ SET owned_id = 7 WHERE id = 1 RETURNING id},
	q{main|DROP SCHEMA @_side CASCADE},
	q{f|INSERT INTO @ VALUES (5, 9, 9) RETURNING id});

compare('b',
	q{main|ALTER TABLE @ ADD CONSTRAINT @_town_fk FOREIGN KEY (town_id) REFERENCES @_towns},
	q{main|ALTER TABLE @ ADD CONSTRAINT @_code_fk FOREIGN KEY (code) REFERENCES @_codes},
	q{main|DELETE FROM @ WHERE id = 2},
	q{main|INSERT INTO @ VALUES (3, 9, 10)},
	q{main|DROP TABLE @_base CASCADE},
	q{main|INSERT INTO @ VALUES (3, 9, 10) RETURNING id},
	q{main|DROP TABLE @_logbase CASCADE},
	q{f|DELETE FROM @ WHERE id = 2 RETURNING id},
	q{f|INSERT INTO @ VALUES (4, 1, 99)},
	q{main|DROP TYPE @_code CASCADE},
	q{f|INSERT INTO @ VALUES (4, 1, 99) RETURNING id},
	q{main|DELETE FROM @ WHERE id = 1},
	q{main|DROP TYPE @_ref CASCADE},
	q{main|DELETE FROM @ WHERE id = 1 RETURNING id},
	q{main|UPDATE @ SET id = 30 WHERE id = 3 RETURNING id});

compare('c',
	q{main|ALTER TABLE @ ADD CONSTRAINT @_town_fk FOREIGN KEY (town_id) REFERENCES @_towns},
	q{main|ALTER TABLE @_logs ADD CONSTRAINT @_logs_fk FOREIGN KEY (shop_id) REFERENCES @},
	q{main|INSERT INTO @_logs VALUES (1, 1)},
	q{main|DROP EXTENSION rb_cd_@},
	q{main|INSERT INTO @ VALUES (2, 9)},
	q{main|DELETE FROM @ WHERE id = 1},
	q{main|DROP EXTENSION rb_cd_@ CASCADE},
	q{main|INSERT INTO @ VALUES (2, 9) RETURNING id},
	q{f|DELETE FROM @ WHERE id = 1 RETURNING id});
unlink map { ("$extensions/extension/rb_cd_$_.control", "$extensions/extension/rb_cd_$_--1.sql") } ('twin_c', 'shop_c');

is(outcome('main', q{SELECT 'merged' FROM rowbranch.merge('f')}), 'merged ', 'rowbranch.merge of f');
for my $scenario ('a', 'b', 'c')
{
	is(rows("shop_$scenario"), rows("twin_$scenario"), "$scenario: rows of the enabled table after the merge");
}
is(q_out('-c', q{SELECT count(*) FILTER (WHERE NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.oid = k.child)
                                     OR NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.oid = k.parent)
                                     OR EXISTS (SELECT 1 FROM unnest(k.child_cols || k.parent_cols) n
                                                 WHERE NOT EXISTS (SELECT 1 FROM pg_attribute a
                                                                    WHERE a.attrelid IN (k.child, k.parent) AND NOT a.attisdropped
                                                                      AND quote_ident(a.attname) = n))), count(*)
            FROM rowbranch.foreign_keys k}), '0|0', 'no key is left whose table or column is gone, and none of the keys stays');
is(q_out('-c', q{SELECT string_agg(c.relname, ' ' ORDER BY c.relname), count(t.oid) FROM pg_class c LEFT JOIN pg_trigger t ON t.tgrelid = c.oid AND t.tgname LIKE 'rowbranch\_%'
            WHERE c.relkind = 'r' AND c.relname ~ '^shop_' AND c.relnamespace = 'public'::regnamespace}), 'shop_b_codes shop_b_kids|0',
	'no trigger of a key is left on a plain table');

done_testing();
