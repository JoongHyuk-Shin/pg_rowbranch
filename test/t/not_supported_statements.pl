use strict;
use warnings FATAL => 'all';
use IPC::Run;
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $section = '## Not supported';
my $enable = "SELECT rowbranch.enable('%s');\n";
my $items = "CREATE TABLE t (id int PRIMARY KEY, v text);\nINSERT INTO t VALUES (1, 'a'), (2, 'b');\n";
my $family = "CREATE TABLE p (id int PRIMARY KEY);\nINSERT INTO p VALUES (1);\n"
  . "CREATE TABLE t (id int PRIMARY KEY, pid int REFERENCES p);\nINSERT INTO t VALUES (1, 1);\n"
  . "CREATE FUNCTION say() RETURNS trigger LANGUAGE plpgsql AS \$f\$ BEGIN RAISE NOTICE 'after row'; RETURN NULL; END \$f\$;\n"
  . "CREATE TRIGGER p_after AFTER DELETE ON p FOR EACH ROW EXECUTE FUNCTION say();\n";

my @probes = (
	[ 'key_swap_in_one_statement', qr/update \w+ set id = 3 - id/, $items, ['t'],
		"UPDATE t SET id = 3 - id;\nSELECT id, v FROM t ORDER BY id;\n" ],
	[ 'with_delete_beside_insert_of_its_key', qr/with \w+ as \(\s*delete from \w+ where id = 1 returning id\s*\) insert into/, $items, ['t'],
		"WITH gone AS (DELETE FROM t WHERE id = 1 RETURNING id) INSERT INTO t VALUES (1, 'z');\nSELECT id, v FROM t ORDER BY id;\n" ],
	[ 'user_trigger_before_key_check', qr/create trigger \w+ after delete on/, $family, [ 'p', 't' ], "DELETE FROM p WHERE id = 1;\n" ],
	[ 'catalog_columns', qr/information_schema\.columns/, $items, ['t'],
		"SELECT is_nullable FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 't' AND column_name = 'id';\n" ],
	[ 'catalog_indexes', qr/\bpg_indexes\b/, $items, ['t'],
		"SELECT count(*) FROM pg_indexes WHERE schemaname = 'public' AND tablename = 't';\n" ],
	[ 'index_renamed_by_another_database_name', qr/alter index \w+\.\w+\.\w+ rename to/, $items . "CREATE INDEX t_v_i ON t (v);\n", ['t'],
		"\\set ON_ERROR_STOP 1\nALTER INDEX nowhere.public.t_v_i RENAME TO t_v_j;\nSELECT 'renamed';\n" ],
	[ 'detail_of_a_duplicate_key', qr/\\set verbosity default/, $items, ['t'],
		"\\set VERBOSITY default\n\\set SHOW_CONTEXT never\nINSERT INTO t VALUES (1, 'again');\n" ],
);

my $node = PostgreSQL::Test::Cluster->new('not_supported_statements');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;

my @entries = readme_entries(slurp_file('README.md'));
ok(@entries > 0, 'the section has sql blocks');

my $number = 0;
foreach my $probe (@probes)
{
	$number++;
	my ($name, $pattern, $before, $tables, $statement) = @$probe;
	my $enabled = answer("probe_${number}_enabled", $before . join('', map { sprintf($enable, $_) } @$tables) . $statement);
	my $plain = answer("probe_${number}_plain", $before . $statement);
	next if $enabled eq $plain;
	my $last = last_line($enabled);
	ok((grep { flat($_->[0]) =~ $pattern && last_line($_->[1]) eq $last } @entries),
		"an entry covers $name: a sql block matching $pattern whose stated answer ends with $last")
	  or diag("the statements\n${statement}answer on an enabled table\n$enabled\nand on a plain table\n$plain");
}

$node->stop;
done_testing();

sub answer
{
	my ($database, $script) = @_;
	$node->safe_psql('postgres', "CREATE DATABASE $database;");
	$node->safe_psql($database, 'CREATE EXTENSION pg_rowbranch;');
	my $printed = '';
	IPC::Run::run([ 'psql', '-X', '-q', '-A', '-t', '-v', 'VERBOSITY=sqlstate', '-d', $node->connstr($database) ],
		'<', \$script, '>&', \$printed);
	$node->safe_psql('postgres', "DROP DATABASE $database WITH (FORCE);");
	return kept_lines($printed);
}

sub readme_entries
{
	my ($readme) = @_;
	my @lines = split /\n/, $readme;
	my ($start) = grep { $lines[$_] eq $section } 0 .. $#lines;
	die "README.md has no line `$section`" unless defined $start;
	my @inside;
	my $fenced = 0;
	foreach my $line (@lines[ $start + 1 .. $#lines ])
	{
		$fenced = !$fenced if $line =~ /^```/;
		last if !$fenced && $line =~ /^## /;
		push @inside, $line;
	}
	my @blocks;
	my ($language, @body);
	foreach my $line (@inside)
	{
		if (!defined $language && $line =~ /^```(.*)$/)
		{
			$language = lc trim($1);
			@body = ();
		}
		elsif (defined $language && trim($line) eq '```')
		{
			push @blocks, [ $language, join("\n", @body) . "\n" ];
			undef $language;
		}
		elsif (defined $language)
		{
			push @body, $line;
		}
	}
	my @found;
	foreach my $position (0 .. $#blocks)
	{
		next unless $blocks[$position][0] eq 'sql';
		my $following = $blocks[ $position + 1 ];
		die "a sql block of the README's section is not followed by a block with its answer:\n$blocks[$position][1]"
		  unless defined $following && ($following->[0] eq '' || $following->[0] eq 'text');
		push @found, [ $blocks[$position][1], kept_lines($following->[1]) ];
	}
	return @found;
}

sub kept_lines
{
	my ($text) = @_;
	return join("\n", map { s/\s+$//r } grep { /\S/ } split(/\n/, $text));
}

sub last_line
{
	my ($text) = @_;
	my @lines = split /\n/, $text;
	return @lines ? $lines[-1] : '';
}

sub flat
{
	my ($text) = @_;
	return join(' ', split(' ', lc $text));
}

sub trim
{
	my ($text) = @_;
	return $text =~ s/^\s+|\s+$//gr;
}
