#!/bin/bash
set -euo pipefail

last=$(git tag --merged HEAD --list 'v*' --sort=-v:refname | head -n 1)
if [ -z "$last" ]; then
  echo "no release before this commit"
  exit 0
fi

version_of() {
  sed -n "s/^default_version = '\(.*\)'$/\1/p"
}
old=$(git show "$last:pg_rowbranch.control" | version_of)
new=$(version_of < pg_rowbranch.control)

if ! git diff --quiet "$last" HEAD -- "pg_rowbranch--$old.sql"; then
  echo "pg_rowbranch--$old.sql changed since $last: raise default_version and put the change in pg_rowbranch--$old--<new version>.sql"
  exit 1
fi
if [ "$old" = "$new" ]; then
  echo "default_version is $old, as in $last, and its install script is unchanged"
  exit 0
fi

work=$(mktemp -d)
bin=$("$PG_CONFIG" --bindir)
mkdir "$work/old"
git archive "$last" | tar -x -C "$work/old"
make -s -C "$work/old" PG_CONFIG="$PG_CONFIG" install
make -s PG_CONFIG="$PG_CONFIG" install
"$bin/initdb" -D "$work/data" -E UTF8 --no-locale -A trust > /dev/null
cat rowbranch.conf >> "$work/data/postgresql.conf"
printf "listen_addresses = ''\nunix_socket_directories = '%s'\n" "$work" >> "$work/data/postgresql.conf"
"$bin/pg_ctl" -D "$work/data" -l "$work/server.log" -w start > /dev/null
trap '"$bin/pg_ctl" -D "$work/data" -m fast -w stop > /dev/null' EXIT
"$bin/psql" -h "$work" -d postgres -X -q -v ON_ERROR_STOP=1 \
  -c "CREATE EXTENSION pg_rowbranch VERSION '$old'" -c "ALTER EXTENSION pg_rowbranch UPDATE"
reached=$("$bin/psql" -h "$work" -d postgres -X -A -t -c "SELECT extversion FROM pg_extension WHERE extname = 'pg_rowbranch'")
if [ "$reached" != "$new" ]; then
  echo "ALTER EXTENSION pg_rowbranch UPDATE from $old (release $last) reached $reached, not $new"
  exit 1
fi
echo "ALTER EXTENSION pg_rowbranch UPDATE goes from $old (release $last) to $new"
