#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_partial_unique" -c "CREATE DATABASE rb_partial_unique"
export PGDATABASE=rb_partial_unique
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
rows() { on "$1" -c "SELECT string_agg(id || ':' || email || ':' || gone || ':' || coalesce(slot::text, '-'), ' ' ORDER BY id) FROM items"; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE TABLE items (id int PRIMARY KEY, email text NOT NULL, gone boolean NOT NULL DEFAULT false, slot int)" \
  -c "CREATE UNIQUE INDEX items_email ON items (lower(email))" -c "CREATE UNIQUE INDEX items_slot ON items (slot) WHERE NOT gone" \
  -c "INSERT INTO items VALUES (1, 'Ann@x', false, 1), (2, 'bob@x', false, 2), (3, 'cy@x', true, 3)" \
  -c "SELECT rowbranch.enable('items')" \
  -c "SELECT rowbranch.create_branch('p')" -c "SELECT rowbranch.create_branch('r', 'p')" -c "SELECT rowbranch.create_branch('q', 'p')"

check "enable keeps the expression and the WHERE of each index" \
  "$(q -c "SELECT string_agg(regexp_replace(pg_get_indexdef(i.indexrelid), '^.* USING ', ''), ' | ' ORDER BY i.indexrelid::regclass::text)
             FROM pg_index i JOIN rowbranch.enabled e ON e.data_rel = i.indrelid AND NOT i.indisprimary")" \
  "btree (rb_branch, lower(email)) WHERE (NOT rb_dead) | btree (rb_branch, slot) WHERE ((NOT rb_dead) AND (NOT gone))"

setup -c "SET rowbranch.branch = 'r'" -c "INSERT INTO items VALUES (23, 'ron@x', false, 30)"
setup -c "SET rowbranch.branch = 'q'" -c "INSERT INTO items VALUES (24, 'quinn@x', true, 22), (25, 'quill@x', false, 40)"
setup -c "INSERT INTO items VALUES (22, 'Ron@X', false, 22), (26, 'max@x', false, 40)" -c "SELECT rowbranch.merge('p')"
check "merge into p: a folded address p inherits from main" "$(code main -c "SELECT rowbranch.merge('r')")" "23505"
check "merge into p: a slot p inherits from main" "$(code main -c "SELECT rowbranch.merge('q')")" "23505"
check "p after the refused merges" "$(rows p)" "1:Ann@x:false:1 2:bob@x:false:2 3:cy@x:true:3 22:Ron@X:false:22 26:max@x:false:40"
check "a holder outside the WHERE does not block the merge" \
  "$(on q -c "UPDATE items SET slot = 41 WHERE id = 25" -c "RESET rowbranch.branch" -c "SELECT rowbranch.merge('q')")" "2"
check "p after merging q" "$(rows p)" \
  "1:Ann@x:false:1 2:bob@x:false:2 3:cy@x:true:3 22:Ron@X:false:22 24:quinn@x:true:22 25:quill@x:false:41 26:max@x:false:40"

setup -c "SELECT rowbranch.create_branch('g', 'p')"
check "grandchild: a slot its parent holds" "$(code g -c "INSERT INTO items VALUES (30, 'gus@x', false, 41)")" "23505"
check "grandchild: a row entering the WHERE meets main's holder" "$(code g -c "UPDATE items SET gone = false WHERE id = 24")" "23505"
check "grandchild: the slot is free once main's holder leaves the WHERE" \
  "$(on g -c "UPDATE items SET gone = true WHERE id = 22" -c "UPDATE items SET gone = false WHERE id = 24" -c "SELECT id FROM items WHERE slot = 22 AND NOT gone")" "24"
check "grandchild: main still holds its slot" "$(code main -c "INSERT INTO items VALUES (31, 'x@x', false, 22)")" "23505"

check "CREATE UNIQUE INDEX: a value two levels of g hold, one outside the WHERE" \
  "$(on g -c "INSERT INTO items VALUES (32, 'Ann@y', false, 60)" -c "RESET rowbranch.branch" \
       -c "CREATE UNIQUE INDEX items_local ON items (split_part(email, '@', 1)) WHERE slot < 50" -c "SELECT 'made'")" "made"
check "CREATE UNIQUE INDEX: the new index holds on g" "$(code g -c "INSERT INTO items VALUES (33, 'Ann@z', false, 5)")" "23505"
check "CREATE UNIQUE INDEX: two levels of g hold a value inside the WHERE" \
  "$(code main -c "CREATE UNIQUE INDEX items_name ON items (split_part(email, '@', 1))")" "23505"
check "the refused index left nothing" "$(q -c "SELECT count(*) FROM pg_class WHERE relname = 'items_name'")" "0"

check "DO NOTHING without a target skips a folded address the branch inherits" \
  "$(on g -c "INSERT INTO items VALUES (40, 'MAX@x', false, 99) ON CONFLICT DO NOTHING RETURNING id" -c "SELECT count(*) FROM items WHERE id = 40")" "0"
check "DO NOTHING without a target skips a slot the branch inherits" \
  "$(on g -c "INSERT INTO items VALUES (40, 'new@x', false, 40) ON CONFLICT DO NOTHING RETURNING id" -c "SELECT count(*) FROM items WHERE id = 40")" "0"
check "DO NOTHING without a target inserts a slot whose holder is outside the WHERE" \
  "$(on g -c "INSERT INTO items VALUES (40, 'new@x', false, 3) ON CONFLICT DO NOTHING RETURNING id")" "40"
check "ON CONFLICT naming the expression updates the row the branch inherits" \
  "$(on g -c "INSERT INTO items VALUES (41, 'MAX@x', false, 99) ON CONFLICT (lower(email)) DO UPDATE SET slot = 98 RETURNING id, slot")" "26|98"
check "ON CONFLICT with a WHERE that implies the index's" \
  "$(on g -c "INSERT INTO items VALUES (42, 'b2@x', false, 2) ON CONFLICT (slot) WHERE NOT gone AND slot > 0 DO UPDATE SET email = 'bob2@x' RETURNING id, email")" "2|bob2@x"
check "ON CONFLICT on the partial index's column without its WHERE" "$(code g -c "INSERT INTO items VALUES (43, 'c3@x', false, 7) ON CONFLICT (slot) DO NOTHING")" "42P10"
check "ON CONFLICT naming the expression under another collation" \
  "$(code g -c "INSERT INTO items VALUES (43, 'c3@x', false, 7) ON CONFLICT (lower(email) COLLATE \"C\") DO NOTHING")" "42P10"
setup -c "CREATE UNIQUE INDEX items_open ON items (slot) WHERE NOT gone OR slot > 35" -c "SET rowbranch.branch = 'g'" -c "UPDATE items SET gone = true WHERE id = 25"
check "every index the target matches is an arbiter" \
  "$(on g -c "INSERT INTO items VALUES (44, 'd4@x', false, 41) ON CONFLICT (slot) WHERE NOT gone DO UPDATE SET email = 'took@x' RETURNING id, email")" "25|took@x"
setup -c "DROP INDEX items_open"

setup -c "CREATE TABLE plain (id int PRIMARY KEY, gone boolean NOT NULL, slot int)" -c "CREATE UNIQUE INDEX plain_slot ON plain (slot) WHERE NOT gone"
check "a type that the WHERE cannot take fails as on a table" "$(code main -c "ALTER TABLE items ALTER COLUMN gone TYPE int USING gone::int")" \
  "$(code main -c "ALTER TABLE plain ALTER COLUMN gone TYPE int USING gone::int")"

setup -c "SELECT rowbranch.drop_branch(b) FROM unnest(ARRAY['g', 'r', 'q', 'p']) b" -c "DROP INDEX items_local" -c "SELECT rowbranch.disable('items')"
check "disable gives the indexes back as written" \
  "$(q -c "SELECT string_agg(pg_get_indexdef(indexrelid), ' | ' ORDER BY indexrelid::regclass::text) FROM pg_index WHERE indrelid = 'items'::regclass AND NOT indisprimary")" \
  "CREATE UNIQUE INDEX items_email ON public.items USING btree (lower(email)) | CREATE UNIQUE INDEX items_slot ON public.items USING btree (slot) WHERE (NOT gone)"

setup -c "CREATE TABLE rates (id int PRIMARY KEY, per int NOT NULL)" -c "CREATE UNIQUE INDEX rates_share ON rates ((100 / per)) WHERE per <> 0" \
  -c "INSERT INTO rates VALUES (1, 1), (2, 2), (3, 0)" -c "SELECT rowbranch.enable('rates')" -c "SELECT rowbranch.create_branch('s')"
check "DO NOTHING on a partial index with a proposed row outside its WHERE" \
  "$(on s -c "INSERT INTO rates VALUES (4, 0) ON CONFLICT ((100 / per)) WHERE per <> 0 DO NOTHING RETURNING id")" "4"
check "DO UPDATE of two rows on a partial index, one outside its WHERE" \
  "$(on s -c "INSERT INTO rates VALUES (5, 0), (6, 1) ON CONFLICT ((100 / per)) WHERE per <> 0 DO UPDATE SET per = 10 RETURNING id, per" | sort | tr '\n' ' ')" "1|10 5|0 "

exit $status
