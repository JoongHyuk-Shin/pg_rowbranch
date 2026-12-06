use strict;
use warnings FATAL => 'all';
use IPC::Run;
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $section = '## Not supported';

my @probes = (
	[ 'enable_without_overlaps', qr/create table \w+ \(.*without overlaps/,
		"CREATE TABLE t (id int PRIMARY KEY, room int4range, during daterange, UNIQUE (room, during WITHOUT OVERLAPS));\n",
		undef, "SELECT rowbranch.enable('t');\n" ],
	[ 'add_without_overlaps', qr/alter table \w+ add .*without overlaps/,
		"CREATE TABLE t (id int PRIMARY KEY, room int4range, during daterange);\n", 't',
		"ALTER TABLE t ADD CONSTRAINT t_room_during UNIQUE (room, during WITHOUT OVERLAPS);\n" ],
);

my $node = PostgreSQL::Test::Cluster->new('not_supported_temporal');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;

my @entries = readme_entries(slurp_file('README.md'));
my $number = 0;
foreach my $probe (@probes)
{
	$number++;
	my ($name, $pattern, $before, $table, $statement) = @$probe;
	my $enabled = answer("temporal_${number}_enabled", $before . (defined $table ? "SELECT rowbranch.enable('$table');\n" : '') . $statement);
	my $plain = answer("temporal_${number}_plain", $before . (defined $table ? $statement : ''));
	note("$name: enabled " . last_line($enabled) . ', plain ' . last_line($plain));
	next if $enabled eq $plain;
	my $last = last_line($enabled);
	ok((grep { flat($_->[0]) =~ $pattern && last_line($_->[1]) eq $last } @entries),
		"an entry covers $name: a sql block matching $pattern whose stated answer ends with $last");
}
pass('every probe that answers as a plain table needs no entry');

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
