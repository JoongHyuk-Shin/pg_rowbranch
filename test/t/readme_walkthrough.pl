use strict;
use warnings FATAL => 'all';
use IPC::Run;
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;
use Time::HiRes qw(usleep);

my $section = '## Walkthrough';
my @needs = (
	[ [ 'enable' ], 1, 'one call of rowbranch.enable that goes through' ],
	[ [ 'create_branch' ], 2, 'two calls of rowbranch.create_branch that go through (several branches at once)' ],
	[ [ 'diff' ], 1, 'one call of rowbranch.diff that goes through (a branch compared with its source)' ],
	[ [ 'merge', 'merge_from' ], 1, 'one call of rowbranch.merge or rowbranch.merge_from that goes through' ],
	[ [ 'conflicts', 'conflicts_from' ], 1,
		'one call of rowbranch.conflicts or rowbranch.conflicts_from that goes through (the refused merge reported row by row)' ],
	[ [ 'drop_branch' ], 1, 'one call of rowbranch.drop_branch that goes through' ],
);

my $node = PostgreSQL::Test::Cluster->new('readme_walkthrough');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'\ntrack_functions = all");
$node->start;

my @steps = section_steps(slurp_file('README.md'));
ok(@steps > 0, "the README's section `$section` has sql blocks");
$node->safe_psql('postgres', 'CREATE DATABASE walk;');
$node->safe_psql('walk', 'CREATE EXTENSION pg_rowbranch;');

my @answers;
my $number = 0;
foreach my $step (@steps)
{
	$number++;
	my ($block, $stated) = @$step;
	my $printed = '';
	IPC::Run::run([ 'psql', '-X', '-q', '-A', '-t', '-v', 'VERBOSITY=sqlstate', '-d', $node->connstr('walk') ],
		'<', \$block, '>&', \$printed);
	my $found = kept_lines($printed);
	push @answers, split /\n/, $found;
	is($found, $stated, "block $number of the section answers as the README says, run after the blocks before it in the same database");
}

$node->poll_query_until('walk', "SELECT count(*) = 0 FROM pg_stat_activity WHERE datname = 'walk' AND pid <> pg_backend_pid();")
  or die 'the sessions of the blocks did not end';
usleep(500_000);
my %calls = map { split /\|/ } split /\n/, $node->safe_psql('walk',
	"SELECT funcname, sum(calls)::bigint FROM pg_stat_user_functions WHERE schemaname = 'rowbranch' GROUP BY funcname ORDER BY 1;");
note('calls of functions in schema rowbranch that went through: ' . join(', ', map { "$_ $calls{$_}" } sort keys %calls));
foreach my $need (@needs)
{
	my ($names, $least, $what) = @$need;
	my $made = 0;
	$made += $calls{$_} // 0 for @$names;
	cmp_ok($made, '>=', $least, "the blocks of the section make $what");
}
ok((grep { /^ERROR:/ && (split ' ')[-1] eq 'RB409' } @answers),
	'a block of the section shows a merge that is refused: an answer has a line `ERROR:  RB409`');

$node->stop;
done_testing();

sub section_steps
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

sub trim
{
	my ($text) = @_;
	return $text =~ s/^\s+|\s+$//gr;
}
