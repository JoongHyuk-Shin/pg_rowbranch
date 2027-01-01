#!/bin/bash
set -euo pipefail
: "${1:?usage: walkthrough.sh README.md docs/schema-changes.md docs/roles.md docs/merging.md}"
db=rowbranch_walkthrough
w=$(mktemp -d /tmp/rowbranch-walkthrough.XXXXXX)
trap 'rm -rf "$w"' EXIT

awk -v w="$w" '
  /^## / {
    inside = ($0 == "## A short example" || $0 == "## Walkthrough" || $0 == "## Migrations" || $0 == "## A role that writes on one branch" || $0 == "## Refusing a change" || $0 == "## Columns that add up")
    next
  }
  !inside { next }
  /^```sql$/ { file = sprintf("%s/%02d.sql", w, ++blocks); next }
  /^```text$/ { file = sprintf("%s/%02d.stated", w, blocks); next }
  /^```/ { file = ""; next }
  file != "" { print > file }
' "$@"

dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
psql -X -q -v ON_ERROR_STOP=1 -d "$db" -c "CREATE EXTENSION pg_rowbranch"
wrong=0
blocks=0
for block in "$w"/*.sql; do
  blocks=$((blocks + 1))
  psql -X -q -A -t -v VERBOSITY=sqlstate -d "$db" < "$block" 2>&1 | sed '/^$/d' > "$w/printed"
  diff -N "${block%.sql}.stated" "$w/printed" || { echo "block $blocks prints something else"; wrong=1; }
done
dropdb "$db"
dropuser agent
if [ "$wrong" = 0 ] && [ "$blocks" -ge 20 ]; then
  echo "walkthrough: PASS, $blocks blocks print what the README and docs say"
else
  echo "walkthrough: FAIL, of $blocks blocks"
  exit 1
fi
