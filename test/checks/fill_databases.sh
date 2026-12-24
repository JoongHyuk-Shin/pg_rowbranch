#!/bin/bash
set -uo pipefail
dropdb rowbranch_low_a
dropdb rowbranch_low_b
filled=0
for number in $(seq 70); do
  db="rowbranch_fill_$number"
  dropdb --if-exists "$db" 2>/dev/null
  createdb "$db"
  psql -X -q -At -v ON_ERROR_STOP=1 -d "$db" -c "create extension pg_rowbranch" -c "select rowbranch.create_branch('b')" > /dev/null 2>&1 || break
  filled=$number
  psql -X -q -At -d "$KEEPER" -c "select rowbranch.create_branch('filled_$number')" > /dev/null
done
echo "filled $filled"
psql -X -q -At -d "$db" -c "select 'installed beyond them ' || count(*) from pg_extension where extname = 'pg_rowbranch'"
psql -X -q -At -d "$KEEPER" -c "select 'new session ' || newest_pin_seq from rowbranch.pin_state()"
