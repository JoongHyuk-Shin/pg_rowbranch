use strict;
use warnings FATAL => 'all';
use Test::More;

sub slurp
{
	my ($path) = @_;
	open my $fh, '<', $path or die "cannot read $path: $!";
	local $/;
	return <$fh>;
}

my %names;
for my $source (glob('src/*.c src/*.h'))
{
	my $text = slurp($source);
	$names{$1} = 1 while $text =~ /"(rowbranch_[a-z0-9_]*)/g;
}
delete $names{'rowbranch_'};
my $upsert = slurp('src/upsert.c');
$names{"rowbranch_$1"} = 1 while $upsert =~ /INTERNAL_NAME\(target, "([a-z]*)"/g;
$names{$_} = 1 for qw(rowbranch_1 rowbranch_2 rowbranch_key_1 rowbranch_excluded_1 rowbranch_excluded_2 c1 c2 rowbranch_lock
  rowbranch_candidate rowbranch_locked match_mark view_source excluded old new);
delete $names{'rowbranch_order'};

cmp_ok(scalar(keys %names), '>', 50, 'the C sources name many internal columns');
ok($names{rowbranch_seen} && $names{rowbranch_earlier}, 'rowbranch_seen and rowbranch_earlier are among them');

my ($ints) = slurp('test/sql/shell_seen_column.sql') =~ /^CREATE TABLE "ints" \((.*)\);$/m;
my %columns = map { $_ => 1 } ($ints // '') =~ /"([^"]+)" int DEFAULT 7/g;
my @missing = grep { !$columns{$_} } sort keys %names;
is(join(' ', @missing), '', 'every internal name the C sources use is a column of the seen_column tables');

done_testing();
