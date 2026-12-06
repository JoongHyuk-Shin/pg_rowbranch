use strict;
use warnings FATAL => 'all';
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;

my $node = PostgreSQL::Test::Cluster->new('restored');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;

my @statements = (
	[ undef, "SELECT id, val, n FROM things ORDER BY id;" ],
	[ 'f', "SELECT id, val, n FROM things ORDER BY id;" ],
	[ undef, "COPY things TO STDOUT;" ],
	[ 'f', "COPY things TO STDOUT;" ],
	[ 'f', "UPDATE things SET val = val || '!' WHERE id = 1 RETURNING id, val;" ],
	[ 'f', "INSERT INTO things VALUES (2, 'x', 0) ON CONFLICT (id) DO UPDATE SET val = things.val || '+up' RETURNING id, val;" ],
	[ undef, "INSERT INTO things VALUES (8, 'm8', 8) ON CONFLICT (id) DO UPDATE SET val = 'no' RETURNING id, val;" ],
	[ 'f', "DELETE FROM things WHERE id = 4 RETURNING id;" ],
	[ 'f', "SELECT id FROM things WHERE id = 5 FOR UPDATE;" ],
	[ undef, "CREATE INDEX things_n ON things (n);" ],
	[ undef, "ALTER TABLE things ADD COLUMN extra int DEFAULT 5;" ],
	[ undef, "ALTER TABLE things ALTER COLUMN n SET NOT NULL;" ],
	[ undef, "ALTER TABLE things ADD CONSTRAINT n_small CHECK (n < 1000);" ],
	[ 'f', "INSERT INTO things VALUES (9, 'big', 5000);" ],
	[ undef, "ALTER TABLE things RENAME COLUMN extra TO more;" ],
	[ undef, "SELECT pk ->> 'id', op FROM rowbranch.diff('f') ORDER BY (pk ->> 'id')::int;" ],
	[ undef, "SELECT rowbranch.create_branch('g', 'f');" ],
	[ 'g', "TRUNCATE things;" ],
	[ 'g', "SELECT count(*) FROM things;" ],
	[ undef, "SELECT rowbranch.drop_branch('g');" ],
	[ undef, "SELECT rowbranch.merge('f');" ],
	[ undef, "SELECT id, val, n, more FROM things ORDER BY id;" ],
	[ undef, "DROP INDEX things_n;" ],
	[ undef, "ALTER TABLE things DROP COLUMN more;" ],
	[ undef, "DROP TABLE things;" ],
	[ undef, "SELECT count(*) FROM things;" ],
);

$node->safe_psql('postgres', "CREATE EXTENSION pg_rowbranch;\nCREATE TABLE things (id int PRIMARY KEY, val text NOT NULL, n int);\n"
	. "INSERT INTO things SELECT k, 'v' || k, k FROM generate_series(1, 6) k;\n"
	. "SELECT rowbranch.enable('things');\nSELECT rowbranch.create_branch('f');");
$node->safe_psql('postgres', "SET rowbranch.branch = 'f';\n"
	. "UPDATE things SET val = 'f2' WHERE id = 2; DELETE FROM things WHERE id = 3; INSERT INTO things VALUES (7, 'f7', 7);");

my @copies = ([ 'copy', [] ], [ 'copy_inserts', ['--inserts'] ]);
for my $copy (@copies)
{
	my ($name, $options) = @$copy;
	my $dump = $node->basedir . "/$name.sql";
	$node->command_ok([ $node->installed_command('createdb'), $name ], "createdb $name");
	$node->command_ok([ $node->installed_command('pg_dump'), @$options, '-f', $dump, '-d', $node->connstr('postgres') ],
		"pg_dump @$options for $name");
	$node->command_ok([ $node->installed_command('psql'), '-X', '-q', '-v', 'ON_ERROR_STOP=1', '-d', $node->connstr($name), '-f', $dump ],
		"restoring the output of pg_dump @$options into $name");
}

my $first = 1;
for my $statement (@statements)
{
	my ($branch, $sql) = @$statement;
	my $original = outcome('postgres', $branch, $sql);
	for my $copy (@copies)
	{
		my ($name, $options) = @$copy;
		my $copied = outcome($name, $branch, $sql);
		is($copied, $original, "`$sql` on " . ($branch // 'main') . " in the database restored from pg_dump @$options");
		is($copied, "none\n1|v1|1\n2|v2|2\n3|v3|3\n4|v4|4\n5|v5|5\n6|v6|6", "main of $name holds the dumped rows")
		  if $first;
	}
	$first = 0;
}

$node->stop;
done_testing();

sub outcome
{
	my ($db, $branch, $sql) = @_;
	my ($out, $err) = ('', '');
	my $prefix = defined $branch ? "SET rowbranch.branch = '$branch';\n" : '';
	my $ret = $node->psql($db, $prefix . $sql, stdout => \$out, stderr => \$err,
		extra_params => [ '--variable' => 'VERBOSITY=sqlstate' ]);
	my $code = $err =~ /ERROR:\s+([0-9A-Z]{5})/ ? $1 : 'none';
	die "psql on $db failed without an SQLSTATE for `$sql`: $err" if $ret != 0 && $code eq 'none';
	return join("\n", $code, sort grep { length } split /\n/, $out);
}
