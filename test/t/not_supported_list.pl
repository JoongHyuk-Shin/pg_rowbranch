use strict;
use warnings FATAL => 'all';
use IPC::Run;
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $section = '## Not supported';
my $enable = "SELECT rowbranch.enable('%s');\n";
my $items = "CREATE TABLE t (id int PRIMARY KEY, v text);\nINSERT INTO t VALUES (1, 'a'), (2, 'b');\n";

my @probes = (
	[ 'where_current_of', qr/where current of/, $items, 't',
		"BEGIN;\nDECLARE c CURSOR FOR SELECT * FROM t FOR UPDATE;\nFETCH c;\nUPDATE t SET v = 'x' WHERE CURRENT OF c;\n" ],
	[ 'tablesample', qr/tablesample/, $items, 't', "SELECT count(*) FROM t TABLESAMPLE SYSTEM (100);\n" ],
	[ 'ctid', qr/\bctid\b/, $items, 't', "SELECT ctid FROM t WHERE id = 1;\n" ],
	[ 'tableoid', qr/\btableoid\b/, $items, 't', "SELECT tableoid::regclass FROM t WHERE id = 1;\n" ],
	[ 'relkind', qr/\brelkind\b/, $items, 't', "SELECT relkind FROM pg_class WHERE oid = 't'::regclass;\n" ],
	[ 'relation_size', qr/pg_(total_)?relation_size/, $items, 't', "SELECT pg_relation_size('t') > 0;\n" ],
	[ 'inherits', qr/inherits\s*\(/, $items, 't', "CREATE TABLE child () INHERITS (t);\n" ],
	[ 'publication', qr/create publication/, $items, 't', "CREATE PUBLICATION pub FOR TABLE t;\n" ],
	[ 'attach_partition', qr/attach partition/,
		"CREATE TABLE parent (id int PRIMARY KEY, v text) PARTITION BY RANGE (id);\n" . $items, 't',
		"ALTER TABLE parent ATTACH PARTITION t FOR VALUES FROM (0) TO (100);\n" ],
	[ 'cascade_from_plain', qr/on delete cascade/,
		$items . "CREATE TABLE child (id int PRIMARY KEY, tid int REFERENCES t ON DELETE CASCADE);\nINSERT INTO child VALUES (1, 1);\n", 't',
		"DELETE FROM t WHERE id = 1;\n" ],
	[ 'alter_inherit', qr/\binherit\b/, $items . "CREATE TABLE base (id int, v text);\n", 't', "ALTER TABLE t INHERIT base;\n" ],
	[ 'enable_partitioned', qr/partition by/,
		"CREATE TABLE t (id int PRIMARY KEY, v text) PARTITION BY RANGE (id);\n", undef, sprintf($enable, 't') ],
	[ 'enable_temporary', qr/create temp(orary)? table/,
		"CREATE TEMPORARY TABLE t (id int PRIMARY KEY, v text);\n", undef, sprintf($enable, 't') ],
	[ 'enable_without_key', qr/create table \w+ \(\s*v text\s*\)/, "CREATE TABLE t (v text);\n", undef, sprintf($enable, 't') ],
	[ 'enable_typed', qr/create table \w+ of /,
		"CREATE TYPE pair AS (id int, v text);\nCREATE TABLE t OF pair (PRIMARY KEY (id));\n", undef, sprintf($enable, 't') ],
	[ 'enable_inheritance_child', qr/inherits\s*\(/,
		"CREATE TABLE base (id int PRIMARY KEY, v text);\nCREATE TABLE t (PRIMARY KEY (id)) INHERITS (base);\n", undef, sprintf($enable, 't') ],
);

my $node = PostgreSQL::Test::Cluster->new('not_supported_list');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;

my @entries = readme_entries(slurp_file('README.md'));
ok(@entries > 0, 'the section has sql blocks');
my $number = 0;
foreach my $entry (@entries)
{
	$number++;
	my ($block, $stated) = @$entry;
	is(answer("entry_$number", $block), $stated, "entry $number of the README's section answers as it says");
}

$number = 0;
foreach my $probe (@probes)
{
	$number++;
	my ($name, $pattern, $before, $table, $statement) = @$probe;
	my $enabled = answer("probe_${number}_enabled", $before . (defined $table ? sprintf($enable, $table) : '') . $statement);
	my $plain = answer("probe_${number}_plain", $before . (defined $table ? $statement : ''));
	next if $enabled eq $plain;
	my $last = last_line($enabled);
	ok((grep { flat($_->[0]) =~ $pattern && last_line($_->[1]) eq $last } @entries),
		"an entry covers $name: a sql block matching $pattern whose stated answer ends with $last");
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
