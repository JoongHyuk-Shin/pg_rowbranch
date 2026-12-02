#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_upsert" -c "DROP ROLE IF EXISTS rb_upsert_writer, rb_upsert_adder" \
  -c "CREATE DATABASE rb_upsert" -c "CREATE ROLE rb_upsert_writer LOGIN" -c "CREATE ROLE rb_upsert_adder LOGIN"
export PGDATABASE=rb_upsert
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

q -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL)" -c "INSERT INTO items VALUES (1, 'a'), (2, 'b'), (3, 'c')" \
  -c "CREATE TABLE users (id int PRIMARY KEY, email text UNIQUE, n int NOT NULL)" -c "INSERT INTO users VALUES (1, 'a@x', 0), (2, 'b@x', 0)" \
  -c "CREATE TABLE pairs (a int, b text, v text, PRIMARY KEY (b, a))" -c "INSERT INTO pairs VALUES (1, 'x', 'p')" \
  -c "CREATE TABLE tags (id serial PRIMARY KEY, name varchar(5) UNIQUE)" -c "INSERT INTO tags (name) VALUES ('red')" \
  -c "CREATE TABLE ids (u uuid PRIMARY KEY, v text)" -c "INSERT INTO ids VALUES ('00000000-0000-0000-0000-000000000001', 'one')" \
  -c "CREATE TABLE plain (id int PRIMARY KEY, val text)" -c "INSERT INTO plain VALUES (1, 'a')" \
  -c "CREATE TABLE crew (id int PRIMARY KEY)" -c "INSERT INTO crew VALUES (1), (2)" \
  -c "CREATE TABLE staff (id int PRIMARY KEY, email text UNIQUE, crew_id int REFERENCES crew, val text, len int GENERATED ALWAYS AS (length(val)) STORED)" \
  -c "INSERT INTO staff VALUES (1, 's1', 1, 'v1'), (2, 's2', 1, 'v2'), (3, 's3', 1, 'v3'), (4, 's4', 1, 'v4')" \
  -c "CREATE TABLE fired (n serial, tbl text, what text)" \
  -c "CREATE FUNCTION note_fired() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN INSERT INTO fired (tbl, what) VALUES (TG_TABLE_NAME, TG_WHEN || ' ' || TG_OP); RETURN NEW; END \$\$" \
  -c "CREATE TABLE logged (id int PRIMARY KEY, val text)" -c "CREATE TABLE logged_plain (id int PRIMARY KEY, val text)" \
  -c "INSERT INTO logged VALUES (1, 'a'), (2, 'b')" -c "INSERT INTO logged_plain VALUES (1, 'a'), (2, 'b')" \
  -c "CREATE TRIGGER before_rows BEFORE INSERT OR UPDATE ON logged FOR EACH ROW EXECUTE FUNCTION note_fired()" \
  -c "CREATE TRIGGER after_rows AFTER INSERT OR UPDATE ON logged FOR EACH ROW EXECUTE FUNCTION note_fired()" \
  -c "CREATE TRIGGER before_rows BEFORE INSERT OR UPDATE ON logged_plain FOR EACH ROW EXECUTE FUNCTION note_fired()" \
  -c "CREATE TRIGGER after_rows AFTER INSERT OR UPDATE ON logged_plain FOR EACH ROW EXECUTE FUNCTION note_fired()" \
  -c "CREATE TABLE counted (id int PRIMARY KEY, val text, seq int GENERATED ALWAYS AS IDENTITY)" -c "INSERT INTO counted (id, val) VALUES (1, 'a'), (2, 'b')" \
  -c "CREATE TABLE noted (id int PRIMARY KEY, val text)" -c "CREATE TABLE noted_plain (id int PRIMARY KEY, val text)" \
  -c "INSERT INTO noted VALUES (1, 'a'), (2, 'b')" -c "INSERT INTO noted_plain VALUES (1, 'a'), (2, 'b')" \
  -c "CREATE TRIGGER before_all BEFORE INSERT OR UPDATE ON noted FOR EACH STATEMENT EXECUTE FUNCTION note_fired()" \
  -c "CREATE TRIGGER after_all AFTER INSERT OR UPDATE ON noted FOR EACH STATEMENT EXECUTE FUNCTION note_fired()" \
  -c "CREATE TRIGGER before_all BEFORE INSERT OR UPDATE ON noted_plain FOR EACH STATEMENT EXECUTE FUNCTION note_fired()" \
  -c "CREATE TRIGGER after_all AFTER INSERT OR UPDATE ON noted_plain FOR EACH STATEMENT EXECUTE FUNCTION note_fired()" \
  -c "CREATE FUNCTION make_slots(tbl text) RETURNS void LANGUAGE plpgsql AS \$\$ BEGIN
        EXECUTE format('CREATE TABLE %1\$I (id int PRIMARY KEY, r int4range, a int, tag text, code text, tens int GENERATED ALWAYS AS (a / 10) STORED,
          CONSTRAINT %1\$s_apart EXCLUDE USING gist (r WITH &&), CONSTRAINT %1\$s_tag EXCLUDE (tag WITH =) WHERE (tag <> ''free'' AND code IS NULL),
          CONSTRAINT %1\$s_tens EXCLUDE (tens WITH =), CONSTRAINT %1\$s_late EXCLUDE (code WITH =) DEFERRABLE)', tbl);
        EXECUTE format('INSERT INTO %I (id, r, a, tag) VALUES (1, ''[1,5)'', 10, ''a''), (2, ''[10,20)'', 20, ''b''), (3, ''[30,40)'', 30, ''free'')', tbl);
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', tbl);
        EXECUTE format('CREATE POLICY not_one ON %I USING (id <> 1) WITH CHECK (id < 1000)', tbl);
        EXECUTE format('GRANT INSERT (id, r, tag), SELECT (id, r, tag) ON %I TO rb_upsert_writer', tbl); END \$\$" \
  -c "SELECT make_slots('slots'), make_slots('slots_f')" \
  -c "CREATE COLLATION nocase (provider = icu, locale = 'und-u-ks-level2', deterministic = false)" -c "CREATE SCHEMA hidden" -c "CREATE FUNCTION hidden.twice(int) RETURNS int LANGUAGE sql IMMUTABLE AS 'SELECT \$1 * 2'" \
  -c "CREATE FUNCTION make_made(tbl text) RETURNS void LANGUAGE plpgsql AS \$\$ BEGIN
        EXECUTE format('CREATE TABLE %1\$I (id int PRIMARY KEY, a int, n numeric(6,1), w text COLLATE \"C\", note text, s int GENERATED ALWAYS AS (hidden.twice(a)) STORED,
          ten numeric GENERATED ALWAYS AS (n * 10) STORED UNIQUE, up text COLLATE \"POSIX\" GENERATED ALWAYS AS (upper(w)) STORED UNIQUE,
          home boolean GENERATED ALWAYS AS (tableoid > 0) STORED, v int GENERATED ALWAYS AS (a + 1) VIRTUAL, x text COLLATE nocase, same boolean GENERATED ALWAYS AS (x = ''ABC'') STORED, CONSTRAINT %1\$s_s UNIQUE (s))', tbl);
        EXECUTE format('CREATE UNIQUE INDEX ON %I ((s + 1000)) WHERE s > 4', tbl);
        EXECUTE format('INSERT INTO %I (id, a, n, w, note) SELECT k, k, k, chr(96 + k), ''n'' || k FROM generate_series(1, 9) k', tbl);
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', tbl);
        EXECUTE format('CREATE POLICY small ON %I USING (true) WITH CHECK (s < 1000 AND (ten < 1000 OR ten IS NULL))', tbl);
        EXECUTE format('GRANT ALL ON %I TO rb_upsert_writer', tbl); END \$\$" \
  -c "SELECT make_made('made'), make_made('made_f')" \
  -c "CREATE FUNCTION make_coded(tbl text) RETURNS void LANGUAGE plpgsql AS \$\$ BEGIN
        EXECUTE format('CREATE TABLE %I (grp int DEFAULT 1, slug text GENERATED ALWAYS AS (lower(name) || coalesce(tail, '''')) STORED, name text, tail text, n int UNIQUE, note text, PRIMARY KEY (grp, slug))', tbl);
        EXECUTE format('INSERT INTO %I (name, tail, n) SELECT chr(64 + k), NULL, k FROM generate_series(1, 9) k UNION ALL SELECT ''Pq'', ''r'', 10', tbl);
        EXECUTE format('GRANT SELECT (grp, slug, name, n), INSERT (grp, name, n), UPDATE (name, n) ON %I TO rb_upsert_writer', tbl); END \$\$" \
  -c "SELECT make_coded('coded'), make_coded('coded_f'), make_coded('coded_m')" \
  -c "CREATE FUNCTION note_op() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN IF TG_OP = 'DELETE' THEN RETURN OLD; END IF; NEW.note := coalesce(NEW.note, '') || '/' || lower(TG_OP); RETURN NEW; END \$\$" \
  -c "CREATE FUNCTION make_spoken(tbl text) RETURNS void LANGUAGE plpgsql AS \$\$ BEGIN
        EXECUTE format('CREATE TABLE %I (id text GENERATED ALWAYS AS (lower(name)) STORED PRIMARY KEY, name text, note text, here boolean GENERATED ALWAYS AS (tableoid > 0) STORED)', tbl);
        EXECUTE format('INSERT INTO %I (name) SELECT chr(64 + k) FROM generate_series(1, 6) k', tbl);
        EXECUTE format('CREATE TRIGGER note_op BEFORE INSERT OR UPDATE OR DELETE ON %I FOR EACH ROW EXECUTE FUNCTION note_op()', tbl);
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', tbl);
        EXECUTE format('CREATE POLICY not_zz ON %I USING (true) WITH CHECK (id <> ''zz'' AND here)', tbl);
        EXECUTE format('GRANT ALL ON %I TO rb_upsert_writer', tbl); END \$\$" \
  -c "SELECT make_spoken('spoken'), make_spoken('spoken_f')" \
  -c "CREATE TABLE graded (id numeric GENERATED ALWAYS AS (n) STORED PRIMARY KEY, n numeric)" -c "INSERT INTO graded (n) VALUES (1.0), (2.0), (3.0)" \
  -c "CREATE TABLE stem (id int GENERATED ALWAYS AS (a * 2) STORED PRIMARY KEY, a int)" -c "INSERT INTO stem VALUES (DEFAULT, 1), (DEFAULT, 2)" \
  -c "CREATE TABLE leaf (id int PRIMARY KEY, stem int REFERENCES stem)" -c "INSERT INTO leaf VALUES (1, 2)" \
  -c "CREATE TABLE ranged (id int GENERATED ALWAYS AS (a * 2) STORED PRIMARY KEY, a int, r int4range, EXCLUDE USING gist (r WITH &&))" \
  -c "INSERT INTO ranged (a, r) SELECT k, int4range(k * 10, k * 10 + 5) FROM generate_series(1, 2) k" \
  -c "CREATE TABLE crew_m (id int PRIMARY KEY)" -c "INSERT INTO crew_m VALUES (1), (2)" \
  -c "CREATE FUNCTION make_bound(tbl text, crew text) RETURNS void LANGUAGE plpgsql AS \$\$ BEGIN
        EXECUTE format('CREATE TABLE %I (id int GENERATED ALWAYS AS (a * 2) STORED PRIMARY KEY, a int, crew int, u int UNIQUE DEFERRABLE, r int4range, z int, code int GENERATED ALWAYS AS (z * 10) STORED UNIQUE, EXCLUDE USING gist (r WITH &&))', tbl);
        EXECUTE format('INSERT INTO %I (a, crew, u, r, z) SELECT k, CASE WHEN k = 6 THEN 99 ELSE 1 END, k, int4range(k * 10, k * 10 + 5), k FROM generate_series(1, 6) k', tbl);
        EXECUTE format('ALTER TABLE %I ADD FOREIGN KEY (crew) REFERENCES %I NOT VALID', tbl, crew);
        EXECUTE format('CREATE TABLE %I (id int PRIMARY KEY, code int REFERENCES %I (code))', tbl || '_ref', tbl);
        EXECUTE format('INSERT INTO %I VALUES (1, 10)', tbl || '_ref'); END \$\$" \
  -c "SELECT make_bound('bound', 'crew'), make_bound('bound_m', 'crew_m')" \
  -c "CREATE FUNCTION fill_note() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN NEW.note := coalesce(NEW.note, 'filled'); RETURN NEW; END \$\$" \
  -c "CREATE FUNCTION make_strict(tbl text) RETURNS void LANGUAGE plpgsql AS \$\$ BEGIN
        EXECUTE format('CREATE TABLE %1\$I (id int PRIMARY KEY, gone text, code int NOT NULL UNIQUE, qty int CHECK (qty > 0), note text NOT NULL, n numeric(6,1) CHECK (n <= 1.0), slot int,
          twice int GENERATED ALWAYS AS (qty * 2) STORED CHECK (twice < 100), z int GENERATED ALWAYS AS (nullif(qty, 7)) STORED NOT NULL, v int GENERATED ALWAYS AS (nullif(qty, 8)) VIRTUAL NOT NULL, CONSTRAINT %1\$s_slot EXCLUDE (slot WITH =))', tbl);
        EXECUTE format('ALTER TABLE %I DROP COLUMN gone', tbl);
        EXECUTE format('INSERT INTO %I (id, code, qty, note, slot) SELECT k, k * 10, k, ''n'' || k, k FROM generate_series(1, 6) k', tbl);
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', tbl);
        EXECUTE format('CREATE POLICY no_no ON %I USING (true) WITH CHECK (note <> ''no'')', tbl);
        EXECUTE format('CREATE VIEW %1\$I AS SELECT id AS i, code AS c, qty AS q, note AS t FROM %2\$I', tbl || '_v', tbl);
        EXECUTE format('GRANT ALL ON %I TO rb_upsert_writer', tbl); END \$\$" \
  -c "SELECT make_strict('strict'), make_strict('strict_f')" \
  -c "CREATE TABLE filled (id int PRIMARY KEY, code int UNIQUE, note text NOT NULL)" -c "INSERT INTO filled VALUES (1, 10, 'a')" \
  -c "CREATE TRIGGER fill BEFORE INSERT ON filled FOR EACH ROW EXECUTE FUNCTION fill_note()" \
  -c "CREATE FUNCTION make_granted(tbl text) RETURNS void LANGUAGE plpgsql AS \$\$ BEGIN
        EXECUTE format('CREATE TABLE %1\$I (id int PRIMARY KEY, r int4range, code int, note text DEFAULT ''d'', secret text DEFAULT ''s'',
          CONSTRAINT %1\$s_code UNIQUE (code), CONSTRAINT %1\$s_apart EXCLUDE USING gist (r WITH &&))', tbl);
        EXECUTE format('INSERT INTO %I VALUES (1, ''[1,5)'', 10, ''a'', ''top''), (2, ''[10,20)'', 20, ''b'', ''low'')', tbl);
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', tbl);
        EXECUTE format('CREATE POLICY not_one ON %I USING (id <> 1) WITH CHECK (true)', tbl);
        EXECUTE format('GRANT INSERT ON %I TO rb_upsert_adder', tbl);
        EXECUTE format('GRANT INSERT (id, r, code), SELECT (code, r) ON %I TO rb_upsert_writer', tbl); END \$\$" \
  -c "SELECT make_granted('granted'), make_granted('granted_f')" \
  -c "CREATE FUNCTION tidy_row() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN
        INSERT INTO fired (tbl, what) VALUES (TG_TABLE_NAME, concat_ws(' ', TG_OP, pg_trigger_depth(), NEW.id, NEW.email, NEW.qty, NEW.up, NEW.note));
        IF NEW.note = 'max' THEN EXECUTE format('SELECT max(id) + 1 FROM %s', TG_RELID::regclass) INTO NEW.id; END IF;
        IF NEW.note LIKE 'key%' THEN NEW.id := substr(NEW.note, 4); END IF;
        IF NEW.note = 'skip' THEN RETURN NULL; END IF;
        NEW.email := lower(NEW.email); NEW.note := coalesce(NEW.note, 'filled'); NEW.up := 'trigger';
        RETURN NEW; END \$\$" \
  -c "CREATE FUNCTION make_tidied(tbl text) RETURNS void LANGUAGE plpgsql AS \$\$ BEGIN
        EXECUTE format('CREATE TABLE %1\$I (id int PRIMARY KEY, email varchar(20) COLLATE \"C\" UNIQUE, qty numeric(6,1), note text NOT NULL CHECK (note <> ''bad''), up text GENERATED ALWAYS AS (upper(email)) STORED UNIQUE,
          big text, size int GENERATED ALWAYS AS (length(big)) STORED UNIQUE, CONSTRAINT %1\$s_qty EXCLUDE (qty WITH =))', tbl);
        EXECUTE format('INSERT INTO %I SELECT k, ''u'' || k, k, ''n'' || k FROM generate_series(1, 20) k', tbl);
        EXECUTE format('CREATE TRIGGER tidy BEFORE INSERT ON %I FOR EACH ROW EXECUTE FUNCTION tidy_row()', tbl);
        EXECUTE format('CREATE TRIGGER noted AFTER INSERT OR UPDATE ON %I FOR EACH ROW WHEN (NEW.qty > 0) EXECUTE FUNCTION note_fired()', tbl);
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', tbl);
        EXECUTE format('CREATE POLICY lowered ON %I USING (true) WITH CHECK (email = lower(email) AND up <> ''DENIED'')', tbl);
        EXECUTE format('CREATE VIEW %I AS SELECT id, email AS mail, qty, note FROM %I', tbl || '_v', tbl);
        EXECUTE format('GRANT ALL ON %1\$I, %2\$I TO rb_upsert_writer', tbl, tbl || '_v'); END \$\$" \
  -c "SELECT make_tidied('tidied'), make_tidied('tidied_m'), make_tidied('tidied_f')" -c "GRANT ALL ON fired TO rb_upsert_writer" -c "GRANT ALL ON SEQUENCE fired_n_seq TO rb_upsert_writer" \
  -c "CREATE FUNCTION make_typed(tbl text) RETURNS void LANGUAGE plpgsql AS \$\$ BEGIN
        EXECUTE format('CREATE DOMAIN %I AS numeric(5,1) CHECK (VALUE < 900)', tbl || '_small');
        EXECUTE format('CREATE TABLE %1\$I (id int PRIMARY KEY, n numeric(6,1) UNIQUE, at timestamp(0) UNIQUE, tag varchar(3) UNIQUE, fix char(4) UNIQUE, bits bit(3) UNIQUE, c text COLLATE \"C\" UNIQUE, d %2\$I UNIQUE,
          r regclass, j json, note text DEFAULT ''d'', late numeric(4,2) DEFAULT 1.234, k numeric(3,0) DEFAULT 2.6 UNIQUE, own int GENERATED BY DEFAULT AS IDENTITY)', tbl, tbl || '_small');
        EXECUTE format('INSERT INTO %I (id, n, at, tag, fix, bits, c, d, note, k) SELECT k, k, timestamp ''2026-01-01'' + k * interval ''1 hour'', ''tg'' || k, ''f'' || k, k::bit(3), ''c'' || k, k + 0.5, ''n'' || k, 100 + k
          FROM generate_series(1, 6) k', tbl); END \$\$" \
  -c "SELECT make_typed('typed'), make_typed('typed_m'), make_typed('typed_f')" \
  -c "CREATE DOMAIN must AS text NOT NULL" -c "CREATE TABLE needed (id int PRIMARY KEY, v must, note text)" -c "INSERT INTO needed VALUES (1, 'a', 'n1'), (2, 'b', 'n2')" \
  -c "CREATE TABLE needed_m (LIKE needed INCLUDING ALL)" -c "CREATE TABLE needed_f (LIKE needed INCLUDING ALL)" -c "INSERT INTO needed_m SELECT * FROM needed" -c "INSERT INTO needed_f SELECT * FROM needed" \
  -c "CREATE FUNCTION make_boxed(tbl text) RETURNS void LANGUAGE plpgsql AS \$\$ BEGIN
        EXECUTE format('CREATE TYPE %I AS (x int, y text)', tbl || '_pair');
        EXECUTE format('CREATE TYPE %I AS (a %I, b numeric(4,1)[], c varchar(3))', tbl || '_nest', tbl || '_pair');
        EXECUTE format('CREATE DOMAIN %I AS %I CHECK ((VALUE).x IS NOT NULL OR (VALUE).y IS NULL)', tbl || '_whole', tbl || '_pair');
        EXECUTE format('CREATE TABLE %1\$I (id int PRIMARY KEY, p %2\$I UNIQUE, arr int[] UNIQUE, q %3\$I, z %4\$I, w varchar(3)[], ps %2\$I[], n int UNIQUE, note text)', tbl, tbl || '_pair', tbl || '_whole', tbl || '_nest');
        EXECUTE format('INSERT INTO %1\$I SELECT k, ROW(k, ''y'' || k)::%2\$I, ARRAY[k, k], NULL, NULL, NULL, NULL, k * 10, ''n'' || k FROM generate_series(1, 6) k', tbl, tbl || '_pair');
        EXECUTE format('CREATE VIEW %I AS SELECT id AS i, p AS pair, arr, n, note FROM %I', tbl || '_v', tbl); END \$\$" \
  -c "SELECT make_boxed('boxed'), make_boxed('boxed_m'), make_boxed('boxed_f')" \
  -c "CREATE FUNCTION keep_note() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN IF NEW.note LIKE '%keep' THEN RETURN NULL; END IF; RETURN NEW; END \$\$" \
  -c "CREATE FUNCTION make_met(tbl text) RETURNS void LANGUAGE plpgsql AS \$\$ BEGIN
        EXECUTE format('CREATE TABLE %1\$I (id int PRIMARY KEY, code int UNIQUE, name text, tag text, active boolean, a int, b text, vb varbit UNIQUE, cents numeric UNIQUE, note text, bits varbit[] UNIQUE, CONSTRAINT %2\$I UNIQUE NULLS NOT DISTINCT (a, b))', tbl, tbl || '_ab');
        EXECUTE format('CREATE UNIQUE INDEX ON %I (lower(name))', tbl);
        EXECUTE format('CREATE UNIQUE INDEX ON %I (tag) WHERE active', tbl);
        EXECUTE format('INSERT INTO %I SELECT k, k * 10, ''N'' || k, ''t'' || k, true, k, ''b'' || k, k::bit(4)::varbit, k * 1.0, ''n'' || k FROM generate_series(1, 9) k', tbl);
        EXECUTE format('CREATE VIEW %I AS SELECT * FROM %I', tbl || '_v', tbl); END \$\$" \
  -c "SELECT make_met('met'), make_met('met_m'), make_met('met_f'), make_met('kept'), make_met('kept_m'), make_met('kept_f')" \
  -c "CREATE TRIGGER keep BEFORE UPDATE ON kept FOR EACH ROW EXECUTE FUNCTION keep_note()" -c "CREATE TRIGGER keep BEFORE UPDATE ON kept_m FOR EACH ROW EXECUTE FUNCTION keep_note()" \
  -c "CREATE TRIGGER keep BEFORE UPDATE ON kept_f FOR EACH ROW EXECUTE FUNCTION keep_note()" \
  -c "CREATE TABLE aside (id int PRIMARY KEY, code int UNIQUE, note text)" -c "INSERT INTO aside VALUES (1, 10, 'n1')" \
  -c "CREATE TRIGGER keep BEFORE UPDATE ON aside FOR EACH ROW EXECUTE FUNCTION keep_note()" \
  -c "CREATE FUNCTION beside(n text, v text) RETURNS text LANGUAGE plpgsql AS \$\$ BEGIN INSERT INTO aside VALUES (100, 10, v) ON CONFLICT (code) DO UPDATE SET note = excluded.note; RETURN n; END \$\$" \
  -c "CREATE FUNCTION inside(tbl text, n text, v text) RETURNS text LANGUAGE plpgsql AS \$\$ BEGIN EXECUTE format('INSERT INTO %I (id, code, note) VALUES (100, 90, %L) ON CONFLICT (code) DO UPDATE SET note = excluded.note', tbl, v); RETURN n; END \$\$" \
  -c "CREATE FUNCTION refuse(n text) RETURNS text LANGUAGE plpgsql AS \$\$ BEGIN IF n = 'refused' THEN RAISE EXCEPTION 'refused'; END IF; RETURN n; END \$\$" \
  -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['items', 'users', 'pairs', 'tags', 'ids', 'crew', 'staff', 'logged', 'counted', 'noted', 'slots', 'made', 'coded', 'spoken', 'graded', 'stem', 'leaf', 'ranged', 'bound', 'bound_ref', 'strict', 'filled', 'tidied', 'granted', 'typed', 'boxed', 'met', 'kept', 'aside', 'needed']::regclass[]) t" \
  -c "SELECT rowbranch.create_branch('f')" -c "SELECT rowbranch.create_branch('h', 'f')" \
  -c "GRANT SELECT, INSERT, UPDATE ON items TO rb_upsert_writer" >/dev/null

check "plain table keeps its own ON CONFLICT" "$(q -c "INSERT INTO plain VALUES (1, 'x') ON CONFLICT (id) DO UPDATE SET val = plain.val || EXCLUDED.val RETURNING val")" "ax"
check "alias and EXCLUDED in SET and WHERE" \
  "$(on f -c "INSERT INTO items AS t VALUES (1, 'x'), (2, 'y') ON CONFLICT (id) DO UPDATE SET val = t.val || excluded.val WHERE excluded.val <> 'y' RETURNING id, val")" "1|ax"
check "main untouched by the upsert on f" "$(q -c "SELECT string_agg(val, ',' ORDER BY id) FROM items")" "a,b,c"
check "a child made before f's upsert upserts the row it inherited" \
  "$(on h -c "INSERT INTO items VALUES (1, 'h') ON CONFLICT (id) DO UPDATE SET val = items.val || EXCLUDED.val RETURNING val")" "ah"
check "f keeps its row after h upserts" "$(on f -c "SELECT val FROM items WHERE id = 1")" "ax"
check "conflict target on another unique column, inherited row" \
  "$(on f -c "INSERT INTO users VALUES (9, 'a@x', 5) ON CONFLICT (email) DO UPDATE SET n = users.n + EXCLUDED.n RETURNING id, n")" "1|5"
check "DO NOTHING without a target skips a conflict on another unique column" \
  "$(on f -c "INSERT INTO users VALUES (8, 'b@x', 0), (7, 'c@x', 0) ON CONFLICT DO NOTHING RETURNING id")" "7"
check "DO NOTHING without a target skips a row for an earlier row it inserted, not for one it skipped" \
  "$(on f -c "INSERT INTO users VALUES (71, 'a@x', 0), (71, 'n71@x', 0), (72, 'n72@x', 0), (73, 'n72@x', 0) ON CONFLICT DO NOTHING RETURNING id" | sort -n | tr '\n' ' ')" "71 72 "
check "an upsert inside WITH that reads another query of the WITH" \
  "$(on h -c "WITH src (id, val) AS (VALUES (81, 's')), up AS (INSERT INTO items SELECT * FROM src ON CONFLICT (id) DO UPDATE SET val = items.val || '+s' RETURNING id, val) SELECT * FROM up")" "81|s"
check "an upsert inside WITH on a unique column other than the key" \
  "$(on f -c "WITH up AS (INSERT INTO users VALUES (82, 'b@x', 1) ON CONFLICT (email) DO UPDATE SET n = 40 RETURNING id, n) SELECT * FROM up")" "2|40"
check "conflict target that no unique index matches" "$(code f -c "INSERT INTO users VALUES (6, 'd@x', 0) ON CONFLICT (n) DO NOTHING")" "42P10"
check "two-column key in another order" \
  "$(on f -c "INSERT INTO pairs VALUES (1, 'x', 'q'), (2, 'x', 'r') ON CONFLICT (a, b) DO UPDATE SET v = EXCLUDED.v RETURNING a, b, v")" "1|x|q
2|x|r"
check "uuid key given as a string literal" \
  "$(on f -c "INSERT INTO ids VALUES ('00000000-0000-0000-0000-000000000001', 'ONE') ON CONFLICT (u) DO UPDATE SET v = EXCLUDED.v RETURNING v")" "ONE"
check "column list without the serial key, conflict on the name" \
  "$(on f -c "INSERT INTO tags (name) VALUES ('red'), ('blue') ON CONFLICT (name) DO NOTHING RETURNING name")" "blue"
check "too long a value still fails as on a plain table" "$(code f -c "INSERT INTO tags (name) VALUES ('purple') ON CONFLICT (name) DO NOTHING")" "22001"
check "conflict target filled by its default" "$(on f -c "INSERT INTO tags (name) VALUES ('green') ON CONFLICT (id) DO NOTHING RETURNING name")" "green"
check "DEFAULT VALUES" "$(on f -c "INSERT INTO tags DEFAULT VALUES ON CONFLICT DO NOTHING RETURNING name IS NULL")" "t"
check "EXCLUDED of an omitted column without a default is null" \
  "$(on f -c "INSERT INTO ids (u) VALUES ('00000000-0000-0000-0000-000000000001') ON CONFLICT (u) DO UPDATE SET v = coalesce(EXCLUDED.v, 'nulled') RETURNING v")" "nulled"
check "RETURNING old and new" \
  "$(on f -c "INSERT INTO items VALUES (3, 'z') ON CONFLICT (id) DO UPDATE SET val = EXCLUDED.val RETURNING old.val, new.val")" "c|z"
check "RETURNING * after an alias gives the table's columns" \
  "$(on f -c "INSERT INTO items AS t VALUES (3, '!') ON CONFLICT (id) DO UPDATE SET val = t.val || EXCLUDED.val RETURNING *")" "3|z!"
check "INSERT ... SELECT with a WITH clause" \
  "$(on f -c "WITH s (k, v) AS (VALUES (2, 's'), (50, 'fifty')) INSERT INTO items SELECT k, v FROM s ON CONFLICT (id) DO UPDATE SET val = EXCLUDED.val RETURNING id, val")" "2|s
50|fifty"
check "EXPLAIN of an upsert plans" "$(on f -c "EXPLAIN (COSTS OFF) INSERT INTO items VALUES (1, 'e') ON CONFLICT (id) DO NOTHING" | head -1 | grep -o '^Insert on data_[0-9]* items' | sed 's/[0-9]*//g')" "Insert on data_ items"
check "EXPLAIN of an upsert on the key of a table with another unique index plans an insert" "$(on f -c "EXPLAIN (COSTS OFF) INSERT INTO users VALUES (1, 'e@x', 0) ON CONFLICT (id) DO NOTHING" | head -1 | grep -o '^Insert on data_[0-9]* users' | sed 's/[0-9]*//g')" "Insert on data_ users"
check "EXPLAIN of DO NOTHING without a target on that table plans an insert with every unique index as arbiter" \
  "$(on f -c "EXPLAIN (COSTS OFF) INSERT INTO users VALUES (1, 'e@x', 0) ON CONFLICT DO NOTHING" | grep -o '^Insert on data_[0-9]* users\|Conflict Arbiter Indexes' | sed 's/[0-9]*//g')" "Insert on data_ users"
q -c "CREATE FUNCTION up(k int, v text) RETURNS text LANGUAGE plpgsql AS \$\$ DECLARE r text; BEGIN
       INSERT INTO items VALUES (k, v) ON CONFLICT (id) DO UPDATE SET val = items.val || '+' || EXCLUDED.val RETURNING val INTO r; RETURN r; END \$\$" >/dev/null
check "plpgsql upsert on f, then main, in one session" \
  "$(on f -c "SELECT up(1, 'p')" -c "RESET rowbranch.branch" -c "SELECT up(1, 'm')")" "ax+p
a+m"
check "a role with SELECT, INSERT and UPDATE on the table" \
  "$(on f -U rb_upsert_writer -c "INSERT INTO items VALUES (2, 'w'), (60, 'w') ON CONFLICT (id) DO UPDATE SET val = EXCLUDED.val RETURNING id")" "2
60"
check "a plain INSERT of an existing key still fails" "$(code f -c "INSERT INTO items VALUES (1, 'dup')")" "23505"
check "DO NOTHING inserts a key h deleted and skips h's own and inherited keys" \
  "$(on h -c "DELETE FROM items WHERE id = 3" -c "INSERT INTO items VALUES (3, 'back'), (1, 'own'), (2, 'inherited'), (70, 'new') ON CONFLICT DO NOTHING RETURNING id, val")" "3|back
70|new"
check "diff of f lists the upserted rows" "$(q -c "SELECT string_agg(pk->>'id' || op, ',' ORDER BY (pk->>'id')::int) FROM rowbranch.diff('f') WHERE tbl = 'items'::regclass")" "1update,2update,3update,50insert,60insert"
up_staff() { echo "INSERT INTO staff VALUES ($1, '$2', $3, 'x') ON CONFLICT (id) DO UPDATE SET $4"; }
check "upsert of a new key whose unique value only an inherited row holds" "$(code f -c "$(up_staff 10 s2 1 "val = 'y'")")" "23505"
check "upsert of an inherited key, generated column in RETURNING" "$(on f -c "$(up_staff 1 s1 1 "val = staff.val || '+'") RETURNING val, len")" "v1+|3"
check "upsert setting the unique column of f's own row to an inherited row's value" "$(code f -c "$(up_staff 1 s1 1 "email = 's4'")")" "23505"
check "upsert setting the unique column of an inherited row to another inherited row's value" "$(code f -c "$(up_staff 2 s2 1 "email = 's3'")")" "23505"
check "upsert of a new key referencing a row f deleted" "$(code f -c "DELETE FROM crew WHERE id = 2" -c "$(up_staff 11 s11 2 "val = 'y'")")" "23503"
check "upsert pointing f's own row at a row f deleted" "$(code f -c "$(up_staff 1 s1 1 "crew_id = 2")")" "23503"
check "upsert pointing an inherited row at a row f deleted" "$(code f -c "$(up_staff 2 s2 1 "crew_id = 2")")" "23503"
check "the same upsert on main, which sees that row" "$(q -c "$(up_staff 2 s2 1 "crew_id = 2") RETURNING crew_id, len")" "2|2"
check "EXPLAIN of an upsert on a table with a key, a unique column and a generated column" "$(on f -c "EXPLAIN (COSTS OFF) $(up_staff 1 s1 1 "val = 'e'")" | head -1 | grep -o '^Insert on data_[0-9]* staff' | sed 's/[0-9]*//g')" "Insert on data_ staff"
fired() {
  on "$1" -c "INSERT INTO $2 VALUES ($3, 'n') ON CONFLICT (id) DO UPDATE SET val = $2.val || '+'" >/dev/null
  q -c "WITH gone AS (DELETE FROM fired WHERE tbl = '$2' RETURNING n, what) SELECT string_agg(what, ',' ORDER BY n) FROM gone"
}
check "row triggers of an upsert of a new key on f, as on a plain table" "$(fired f logged 30)" "$(fired main logged_plain 30)"
check "row triggers of an upsert of f's own key, as on a plain table" "$(fired f logged 30)" "$(fired main logged_plain 30)"
on f -c "DELETE FROM logged WHERE id = 30" >/dev/null
q -c "DELETE FROM logged_plain WHERE id = 30" >/dev/null
check "row triggers of an upsert of a key f deleted, as on a plain table" "$(fired f logged 30)" "$(fired main logged_plain 30)"
check "row triggers of an upsert of a key of main, as on a plain table" "$(fired main logged 1)" "$(fired main logged_plain 1)"
check "row triggers of an upsert of an inherited key, as on a plain table" "$(fired f logged 2)" "$(fired main logged_plain 2)"
check "rows of logged on f" "$(on f -c "SELECT string_agg(id || val, ',' ORDER BY id) FROM logged")" "1a,2b+,30n"
check "EXPLAIN of an upsert on a table with an ALWAYS identity column plans an insert" \
  "$(on f -c "EXPLAIN (COSTS OFF) INSERT INTO counted (id, val) VALUES (1, 'e') ON CONFLICT (id) DO UPDATE SET val = 'e'" | head -1 | grep -o '^Insert on data_[0-9]* counted' | sed 's/[0-9]*//g')" "Insert on data_ counted"
check "upserts of a new and an inherited key on a table with an ALWAYS identity column" \
  "$(on f -c "INSERT INTO counted (id, val) VALUES (5, 'n'), (2, 'x') ON CONFLICT (id) DO UPDATE SET val = counted.val || '+' RETURNING id, val, seq > 2")" "5|n|t
2|b+|f"
stated() {
  on "$1" -c "$3" >/dev/null
  q -c "WITH gone AS (DELETE FROM fired WHERE tbl = '$2' RETURNING n, what) SELECT string_agg(what, ',' ORDER BY n) FROM gone"
}
up_noted() { echo "INSERT INTO $1 VALUES ($2, 'n') ON CONFLICT (id) DO UPDATE SET val = $1.val || '+'"; }
check "EXPLAIN of an upsert on a table with statement triggers plans an insert" \
  "$(on f -c "EXPLAIN (COSTS OFF) $(up_noted noted 1)" | head -1 | grep -o '^Insert on data_[0-9]* noted' | sed 's/[0-9]*//g')" "Insert on data_ noted"
check "statement triggers of an upsert of a new key on f, as on a plain table" "$(stated f noted "$(up_noted noted 40)")" \
  "$(stated main noted_plain "$(up_noted noted_plain 40)")"
check "statement triggers of DO NOTHING on f, as on a plain table" \
  "$(stated f noted "INSERT INTO noted VALUES (41, 'n') ON CONFLICT DO NOTHING")" "$(stated main noted_plain "INSERT INTO noted_plain VALUES (41, 'n') ON CONFLICT DO NOTHING")"
check "DO NOTHING without a target puts back a key and value f deleted" \
  "$(on f -c "DELETE FROM users WHERE id = 2" -c "INSERT INTO users VALUES (2, 'b@x', 5) ON CONFLICT DO NOTHING RETURNING id, n")" "2|5"
planned() { on f -c "EXPLAIN (COSTS OFF) INSERT INTO $1 ON CONFLICT (id) DO UPDATE $2" | head -1 | grep -o '^[A-Za-z]* on data_'; }
check "EXPLAIN of upserts with a subquery in SET or WHERE, RETURNING old.* and new and SET (a, b) = (...) plans inserts" \
  "$(planned "items VALUES (1, 'e')" "SET val = (SELECT items.val || '+')"; planned "items VALUES (1, 'e')" "SET val = 'e' WHERE (SELECT items.val <> 'x')"
     planned "items VALUES (1, 'e')" "SET val = 'e' RETURNING old.*, new.val"; planned "users VALUES (1, 'e@x', 0)" "SET (email, n) = (users.email, 1)")" \
  "Insert on data_
Insert on data_
Insert on data_
Insert on data_"
q -c "INSERT INTO items VALUES (90, 'm90'), (91, 'm91'), (92, 'm92'), (93, 'm93')" -c "SELECT rowbranch.create_branch('k')" >/dev/null
on k -c "UPDATE items SET val = 'k' WHERE id IN (2, 93)" >/dev/null
check "a subquery in SET reads a column of its own table, on a key k inherits and on k's own key" \
  "$(on k -c "INSERT INTO items VALUES (90, 'x'), (2, 'x') ON CONFLICT (id) DO UPDATE SET val = (SELECT val FROM plain WHERE id = 1) || items.val RETURNING id, val" | sort -n)" "2|axk
90|axm90"
check "RETURNING old and new of a key k deleted, a key k inherits and a new key" \
  "$(on k -c "DELETE FROM items WHERE id = 93" -c "INSERT INTO items VALUES (93, 'back'), (91, 'x'), (94, 'new') ON CONFLICT (id) DO UPDATE SET val = items.val || '+' RETURNING id, old.val, new.val" | sort -n)" "91|m91|m91+
93||back
94||new"
check "RETURNING old and new as whole rows of a key k inherits" \
  "$(on k -c "INSERT INTO items VALUES (92, 'x') ON CONFLICT (id) DO UPDATE SET val = 'y' RETURNING old, new")" "(92,m92)|(92,y)"
check "OVERRIDING USER VALUE ignores the value given for an identity column" \
  "$(on f -c "INSERT INTO counted (id, val, seq) OVERRIDING USER VALUE VALUES (50, 'n', 999) ON CONFLICT (id) DO NOTHING RETURNING seq < 999")" "t"

slots() {
  local user=${4:-postgres}
  check "$1" "$(on f -U "$user" -v VERBOSITY=sqlstate -c "${2//TBL/slots}")|$(q -U "$user" -v VERBOSITY=sqlstate -c "${2//TBL/slots_f}")" "$3|$3"
}
by() { echo "ON CONFLICT ON CONSTRAINT TBL_$1 DO NOTHING RETURNING id"; }
slots "exclusion constraint as target: a row that overlaps an inherited row is skipped, the next one inserted" \
  "INSERT INTO TBL (id, r) VALUES (10, '[2,3)'), (11, '[50,60)') $(by apart)" "11"
slots "exclusion constraint as target: a row is skipped for an earlier row that was inserted, not for one that was skipped" \
  "INSERT INTO TBL (id, r) VALUES (12, '[100,110)'), (13, '[105,115)'), (14, '[112,120)'), (15, '[118,130)'), (16, '[125,126)') $(by apart)" "12
14
16"
slots "exclusion constraint as target: a conflict under another exclusion constraint" "INSERT INTO TBL (id, r, tag) VALUES (17, '[200,201)', 'a') $(by apart)" "ERROR:  23P01"
slots "exclusion constraint as target: an inherited key" "INSERT INTO TBL (id, r) VALUES (1, '[200,201)') $(by apart)" "ERROR:  23505"
slots "exclusion constraint as target: an inherited key in a row that is skipped" "INSERT INTO TBL (id, r) VALUES (1, '[2,3)') $(by apart)" ""
slots "partial exclusion constraint as target" "INSERT INTO TBL (id, tag) VALUES (18, 'a'), (19, 'free'), (20, 'new'), (21, 'new') $(by tag)" "19
20"
slots "exclusion constraint on a stored generated column as target" "INSERT INTO TBL (id, a) VALUES (22, 15), (23, 45), (24, 47) $(by tens)" "23"
slots "exclusion constraint as target of DO UPDATE" "INSERT INTO TBL (id, r) VALUES (25, '[300,301)') ON CONFLICT ON CONSTRAINT TBL_apart DO UPDATE SET tag = 'x'" "ERROR:  42809"
slots "a name that is no constraint as target" "INSERT INTO TBL (id, r) VALUES (25, '[300,301)') $(by nosuch)" "ERROR:  42704"
slots "a DEFERRABLE exclusion constraint as target" "INSERT INTO TBL (id, r) VALUES (25, '[300,301)') $(by late)" "ERROR:  55000"
slots "a DEFERRABLE exclusion constraint as target of DO UPDATE" "INSERT INTO TBL (id, r) VALUES (25, '[300,301)') ON CONFLICT ON CONSTRAINT TBL_late DO UPDATE SET tag = 'x'" "ERROR:  42809"
slots "the range and the key of a row deleted on f are free" "DELETE FROM TBL WHERE id = 2; INSERT INTO TBL (id, r) VALUES (26, '[12,13)'), (2, '[14,15)') $(by apart)" "26
2"
slots "INSERT ... SELECT with an exclusion constraint as target" "INSERT INTO TBL (id, r) SELECT 30 + k, int4range(k * 100, k * 100 + 5) FROM generate_series(0, 3) k $(by apart)" "32
33"
slots "an exclusion constraint as target inside WITH" "WITH i AS (INSERT INTO TBL (id, r) VALUES (34, '[400,401)'), (35, '[400,402)') $(by apart)) SELECT id FROM i" "34"
slots "a role with rights on some columns: a hidden row keeps its range" "INSERT INTO TBL (id, r) VALUES (40, '[2,3)'), (41, '[500,501)') $(by apart)" "41" rb_upsert_writer
slots "a role without SELECT on a column of the constraint's WHERE" "INSERT INTO TBL (id, tag) VALUES (51, 'a'), (52, 'p') $(by tag)" "52" rb_upsert_writer
slots "a role without SELECT on the column of the constraint" "INSERT INTO TBL (id, r) VALUES (42, '[502,503)') $(by tens)" "ERROR:  42501" rb_upsert_writer
slots "a row that a policy refuses and the constraint would skip" "INSERT INTO TBL (id, r) VALUES (1001, '[2,3)') ON CONFLICT ON CONSTRAINT TBL_apart DO NOTHING" "ERROR:  42501" rb_upsert_writer
check "command tag with an exclusion constraint as target" \
  "$(psql -X -At -c "SET rowbranch.branch = 'f'" -c "INSERT INTO slots (id, r) VALUES (43, '[2,3)'), (44, '[510,511)') ON CONFLICT ON CONSTRAINT slots_apart DO NOTHING" | tail -1)" "INSERT 0 1"
q -c "INSERT INTO slots_f (id, r) VALUES (44, '[510,511)')" -c "ALTER INDEX slots_apart RENAME TO slots_far" -c "ALTER INDEX slots_f_apart RENAME TO slots_f_far"
slots "an exclusion constraint renamed through its index, by the new name" "INSERT INTO TBL (id, r) VALUES (45, '[2,3)'), (46, '[520,521)') $(by far)" "46"
check "an error of a plain INSERT names the exclusion constraint as renamed through its index" \
  "$(on f -c "INSERT INTO slots (id, r) VALUES (55, '[2,3)')" | grep -o 'exclusion constraint "[a-z_]*"')" 'exclusion constraint "slots_far"'
slots "an exclusion constraint renamed through its index, by the old name" "INSERT INTO TBL (id, r) VALUES (47, '[2,3)') $(by apart)" "ERROR:  42704"
q -c "ALTER TABLE slots ADD CONSTRAINT slots_a EXCLUDE (a WITH =)" -c "ALTER TABLE slots_f ADD CONSTRAINT slots_f_a EXCLUDE (a WITH =)"
slots "an exclusion constraint added after enable() as target" "INSERT INTO TBL (id, a) VALUES (48, 10), (49, 990) $(by a)" "49"
check "pg_get_constraintdef of every constraint" "$(q -c "SELECT count(pg_get_constraintdef(oid)) = count(*) FROM pg_constraint")" "t"
q -c "ALTER TABLE slots DROP CONSTRAINT slots_a" -c "ALTER TABLE slots_f DROP CONSTRAINT slots_f_a"
slots "a dropped exclusion constraint as target" "INSERT INTO TBL (id, a) VALUES (50, 10) $(by a)" "ERROR:  42704"
q -c "ALTER TABLE slots OWNER TO rb_upsert_writer" -c "ALTER TABLE slots FORCE ROW LEVEL SECURITY" \
  -c "ALTER TABLE slots_f OWNER TO rb_upsert_writer" -c "ALTER TABLE slots_f FORCE ROW LEVEL SECURITY"
slots "FORCE ROW LEVEL SECURITY: a row hidden from the owner keeps its range" "INSERT INTO TBL (id, r) VALUES (53, '[2,3)'), (54, '[530,531)') $(by far)" "54" rb_upsert_writer
check "rows of slots on f, as on a plain table" "$(on f -c "SELECT string_agg(s::text, ' ' ORDER BY id) FROM slots s")" "$(q -c "SELECT string_agg(s::text, ' ' ORDER BY id) FROM slots_f s")"
check "rows of slots on main" "$(q -c "SELECT string_agg(id::text, ' ' ORDER BY id) FROM slots")" "1 2 3"

made() {
  local user=${4:-postgres}
  check "$1" "$(on f -U "$user" -v VERBOSITY=sqlstate -c "${2//TBL/made}")|$(q -U "$user" -v VERBOSITY=sqlstate -c "${2//TBL/made_f}")" "$3|$3"
}
made "generated column as target of DO NOTHING, an inherited row and an earlier row of the statement" \
  "INSERT INTO TBL (id, a) VALUES (10, 1), (11, 50), (12, 50) ON CONFLICT (s) DO NOTHING RETURNING id, s" "11|100"
made "generated column as target of DO UPDATE, excluded gives the computed value" \
  "INSERT INTO TBL (id, a) VALUES (10, 2) ON CONFLICT (s) DO UPDATE SET note = excluded.s || ':' || excluded.v || ':' || excluded.home RETURNING id, note" "2|4:3:true"
made "generated column by constraint name" "INSERT INTO TBL (id, a) VALUES (10, 3) ON CONFLICT ON CONSTRAINT TBL_s DO UPDATE SET note = 'name' RETURNING id, note" "3|name"
made "DO UPDATE that moves the generated column onto another row" "INSERT INTO TBL (id, a) VALUES (10, 3) ON CONFLICT (s) DO UPDATE SET a = 4" "ERROR:  23505"
made "DO UPDATE that moves the generated column to a free value" "INSERT INTO TBL (id, a) VALUES (10, 3) ON CONFLICT (s) DO UPDATE SET a = 30 RETURNING id, s" "3|60"
made "the generated value of a moved row is free" "INSERT INTO TBL (id, a) VALUES (13, 3) ON CONFLICT (s) DO NOTHING RETURNING id, s" "13|6"
made "DO NOTHING without a target, a conflict on a generated column" "INSERT INTO TBL (id, a) VALUES (14, 5), (15, 60), (16, 60) ON CONFLICT DO NOTHING RETURNING id" "15"
made "a key as target, excluded gives the computed value of an inherited row's proposal" \
  "INSERT INTO TBL (id, a) VALUES (6, 70) ON CONFLICT (id) DO UPDATE SET note = excluded.s || ':' || excluded.v RETURNING id, a, note" "6|6|140:71"
made "DEFAULT given for a generated column" "INSERT INTO TBL (id, a, s) VALUES (17, 7, DEFAULT) ON CONFLICT (s) DO NOTHING RETURNING id" ""
made "a value given for a generated column" "INSERT INTO TBL (id, a, s) VALUES (17, 7, 14) ON CONFLICT (s) DO NOTHING RETURNING id" "ERROR:  428C9"
made "the source column is rounded to its type first" "INSERT INTO TBL (id, n) VALUES (17, 1.04) ON CONFLICT (ten) DO UPDATE SET note = excluded.ten::text RETURNING id, note" "1|10.0"
made "the source column is too large for its type" "INSERT INTO TBL (id, n) VALUES (17, 9999999) ON CONFLICT (ten) DO NOTHING" "ERROR:  22003"
made "a generated column whose expression has another collation" "INSERT INTO TBL (id, w) VALUES (17, 'b') ON CONFLICT (up) DO UPDATE SET note = excluded.up RETURNING id, note" "2|B"
made "the expression compares with the collation of its source column" "INSERT INTO TBL (id, a, x) VALUES (17, 2, 'aBc') ON CONFLICT (s) DO UPDATE SET note = excluded.same::text RETURNING id, note" "2|true"
made "a PL/pgSQL variable named as a column, use_variable" \
  "DO \$\$ #variable_conflict use_variable DECLARE note text := 'var'; BEGIN INSERT INTO TBL AS t (id, a) VALUES (17, 9) ON CONFLICT (s) DO UPDATE SET note = note || t.note; END \$\$; SELECT note FROM TBL WHERE id = 9" "varn9"
made "an index on an expression of a generated column" "INSERT INTO TBL (id, a) VALUES (17, 8), (18, 2) ON CONFLICT ((s + 1000)) WHERE s > 4 DO UPDATE SET note = 'e' RETURNING id" "ERROR:  23505"
made "an index on an expression of a generated column, no other conflict" "INSERT INTO TBL (id, a) VALUES (17, 8) ON CONFLICT ((s + 1000)) WHERE s > 4 DO NOTHING RETURNING id" ""
made "generated column as target inside WITH" "WITH i AS (INSERT INTO TBL (id, a) VALUES (17, 9) ON CONFLICT (s) DO UPDATE SET note = 'with' RETURNING *) SELECT id, note FROM i" "9|with"
made "generated column as target in a prepared statement" "PREPARE p(int) AS INSERT INTO TBL (id, a) VALUES (18, \$1) ON CONFLICT (s) DO NOTHING RETURNING id; EXECUTE p(9); EXECUTE p(80)" "18"
made "generated column as target, a source with the rewrite's own names" \
  "INSERT INTO TBL (id, a) SELECT 19, rowbranch_given.s FROM (SELECT 80 AS s) rowbranch_given ON CONFLICT (s) DO NOTHING RETURNING id" ""
made "a role without USAGE on the schema of the expression's function" "INSERT INTO TBL (id, a) VALUES (19, 80) ON CONFLICT (s) DO UPDATE SET note = 'r' || excluded.s RETURNING id, note" "18|r160" rb_upsert_writer
made "a policy on the generated column allows the proposed row" "INSERT INTO TBL (id, a) VALUES (19, 80), (20, 81) ON CONFLICT DO NOTHING RETURNING id" "20" rb_upsert_writer
made "a policy on the generated column refuses a proposed row" "INSERT INTO TBL (id, a) VALUES (2, 600) ON CONFLICT (id) DO NOTHING" "ERROR:  42501" rb_upsert_writer
made "an update policy on the generated column allows the row as updated" "INSERT INTO TBL (id, a) VALUES (2, 5) ON CONFLICT (id) DO UPDATE SET a = 90 RETURNING id, s" "2|180" rb_upsert_writer
made "an update policy on the generated column refuses the row as updated" "INSERT INTO TBL (id, a) VALUES (3, 5) ON CONFLICT (id) DO UPDATE SET a = 600" "ERROR:  42501" rb_upsert_writer
made "an update policy on the generated column, its source rounded to its type" "INSERT INTO TBL (id, a, n) VALUES (4, 5, 5) ON CONFLICT (id) DO UPDATE SET n = 99.96 RETURNING ten" "ERROR:  42501" rb_upsert_writer
made "NULL generated values do not conflict" "INSERT INTO TBL (id) VALUES (21), (22) ON CONFLICT DO NOTHING RETURNING id" "21
22"
check "EXPLAIN of upserts with another unique constraint or an exclusion constraint as target" \
  "$(on f -c "EXPLAIN (COSTS OFF) INSERT INTO made (id, a) VALUES (1, 9) ON CONFLICT (s) DO UPDATE SET a = 1" -c "EXPLAIN (COSTS OFF) INSERT INTO made (id, a) VALUES (1, 9) ON CONFLICT (s) DO NOTHING" \
     -c "EXPLAIN (COSTS OFF) INSERT INTO slots (id, a) VALUES (1, 9) ON CONFLICT ON CONSTRAINT slots_tens DO NOTHING" | grep -o '^[A-Z][a-z]* on [a-z]*\|^ERROR.*' | tr '\n' ' ')" "Insert on data Insert on data Insert on data "
check "rows of made on f, as on a plain table" "$(on f -c "SELECT string_agg(m::text, ' ' ORDER BY id) FROM made m")" "$(q -c "SELECT string_agg(m::text, ' ' ORDER BY id) FROM made_f m")"
check "generated column as target on main" "$(q -c "INSERT INTO made (id, a) VALUES (10, 1) ON CONFLICT (s) DO UPDATE SET note = 'm' || excluded.s RETURNING id, note")" "1|m2"
check "ON CONFLICT on a generated column after SET EXPRESSION" \
  "$(q -c "PREPARE p(int) AS INSERT INTO made (id, a) VALUES (40, \$1) ON CONFLICT (s) DO UPDATE SET note = 'p' || excluded.s RETURNING id, note" -c "EXECUTE p(1)" \
     -c "ALTER TABLE made ALTER COLUMN s SET EXPRESSION AS (a * 3)" -c "EXECUTE p(1)" | tr '\n' ' ')" "1|p2 1|p3 "

coded() {
  local user=${4:-postgres}
  check "$1" "$(on f -U "$user" -v VERBOSITY=sqlstate -c "${2//TBL/coded}")|$(q -U "$user" -v VERBOSITY=sqlstate -c "${2//TBL/coded_f}")" "$3|$3"
}
coded_main() { check "$1" "$(q -v VERBOSITY=sqlstate -c "${2//TBL/coded}")|$(q -v VERBOSITY=sqlstate -c "${2//TBL/coded_m}")" "$3|$3"; }
up_coded() { echo "INSERT INTO TBL AS t (name, n) VALUES ('$1', $2) ON CONFLICT (grp, slug) DO UPDATE SET $3"; }
coded "generated key: a SET of its source moves an inherited row" "$(up_coded a 100 "name = 'Moved', n = t.n + 10") RETURNING slug, n" "moved|11"
coded "the old key of a moved row is free" "INSERT INTO TBL (name, n) VALUES ('a', 20), ('Moved', 21) ON CONFLICT DO NOTHING RETURNING slug" "a"
coded "generated key: a move onto an inherited row" "$(up_coded b 101 "name = 'c'")" "ERROR:  23505"
coded "generated key: a move onto a row of the branch" "$(up_coded b 101 "name = 'MOVED'")" "ERROR:  23505"
coded "generated key: a moved row of the branch leaves no inherited row behind" \
  "UPDATE TBL SET note = 'own' WHERE slug = 'b'; $(up_coded b 101 "name = 'B2'") RETURNING slug, note; SELECT count(*) FROM TBL WHERE slug = 'b'" "b2|own
0"
coded "generated key: a move onto a key the branch deleted" "DELETE FROM TBL WHERE slug = 'c'; $(up_coded d 101 "name = 'C'") RETURNING slug, n" "c|4"
coded "generated key: a row of the branch moves onto a key the branch deleted and keeps its unique value" "$(up_coded h 101 "name = 'Z'"); $(up_coded z 101 "name = 'H'") RETURNING slug, n" "h|8"
coded "generated key: its source set to the proposed value keeps the row in place" "$(up_coded E 102 "name = excluded.name, tail = excluded.tail, n = t.n + 100") RETURNING slug, name, n" "e|E|105"
coded "generated key: only one of two sources set to the proposed value" \
  "INSERT INTO TBL (name, tail) VALUES ('P', 'qr') ON CONFLICT (grp, slug) DO UPDATE SET name = excluded.name, note = 'part' RETURNING slug, name, tail, note" "pr|P|r|part"
coded "generated key: a role with rights on some columns moves a row" "$(up_coded f 103 "name = 'Fm'") RETURNING slug, n" "fm|6" rb_upsert_writer
coded "generated key: a role without UPDATE on a column" "$(up_coded g 103 "name = 'Gm', note = 'x'")" "ERROR:  42501" rb_upsert_writer
coded "generated key: a role without SELECT on a column that it reads under the name of the rewrite's own lookups" \
  "INSERT INTO TBL (name) SELECT rowbranch_seen.note FROM TBL rowbranch_seen ON CONFLICT (grp, slug) DO UPDATE SET name = 'x'" "ERROR:  42501" rb_upsert_writer
coded "generated key: moved inside WITH" "WITH u AS ($(up_coded g 104 "name = 'Gm'") RETURNING slug, n) SELECT * FROM u" "gm|7"
check "rows of coded on f, as on a plain table" "$(on f -c "SELECT string_agg(c::text, ' ' ORDER BY slug) FROM coded c")" "$(q -c "SELECT string_agg(c::text, ' ' ORDER BY slug) FROM coded_f c")"
check "a child of f that inherits the rows f moved" "$(on h -c "SELECT string_agg(slug, ' ' ORDER BY slug) FROM coded")" "a b c d e f g h i pqr"
check "EXPLAIN of upserts on a generated key: the source set to the proposed value or not" \
  "$(for set in "name = excluded.name, tail = excluded.tail" "name = excluded.name" "name = 'x'"; do on f -c "EXPLAIN (COSTS OFF) $(up_coded h 9 "$set" | sed 's/TBL/coded/')" | head -1 | grep -o '^[A-Z][a-z]* on'; done | tr '\n' ' ')" "Insert on Merge on Merge on "
coded_main "generated key on main: a move onto a key deleted there" "DELETE FROM TBL WHERE slug = 'b'; $(up_coded c 105 "name = 'B'") RETURNING slug, n" "b|3"
coded_main "generated key on main: a move onto a taken key" "$(up_coded d 105 "name = 'B'")" "ERROR:  23505"
coded_main "generated key on main: the rows of one statement move in the order given" \
  "INSERT INTO TBL AS t (name) VALUES ('i'), ('h'), ('g') ON CONFLICT (grp, slug) DO UPDATE SET name = chr(ascii(t.name) + 1) RETURNING slug" "j
i
h"
coded_main "generated key on main: one key twice in a statement that does not move it" "INSERT INTO TBL AS t (name) VALUES ('e'), ('e') ON CONFLICT (grp, slug) DO UPDATE SET name = t.name" "ERROR:  21000"
check "rows of coded on main, as on a plain table" "$(q -c "SELECT string_agg(c::text, ' ' ORDER BY slug) FROM coded c")" "$(q -c "SELECT string_agg(c::text, ' ' ORDER BY slug) FROM coded_m c")"
check "a branch made before main moved rows" "$(on h -c "SELECT string_agg(slug, ' ' ORDER BY slug) FROM coded")" "a b c d e f g h i pqr"
check "a branch made before main moved a row locks it" "$(on h -c "SELECT slug, n FROM coded WHERE slug = 'g' FOR UPDATE")" "g|7"
check "a prepared statement that moves a generated key on main, then on f, in one session" \
  "$(q -v VERBOSITY=sqlstate -c "PREPARE p(text, text) AS INSERT INTO coded AS t (name) VALUES (\$1) ON CONFLICT (grp, slug) DO UPDATE SET name = \$2 RETURNING slug, n" -c "EXECUTE p('e', 'Em')" \
     -c "SET rowbranch.branch = 'h'" -c "EXECUTE p('e', 'Eh')" -c "EXECUTE p('i', 'A')" -c "SELECT string_agg(slug, ' ' ORDER BY slug) FROM coded" | tr '\n' ' ')" \
  "em|5 eh|5 ERROR:  23505 a b c d eh f g h i pqr "
check "a cursor opened on main and fetched on f does not move a generated key with main's plan" \
  "$(q -v VERBOSITY=sqlstate -c "DO \$\$ DECLARE c refcursor; r record; BEGIN OPEN c FOR INSERT INTO coded AS t (name) VALUES ('e') ON CONFLICT (grp, slug) DO UPDATE SET name = 'Ex' RETURNING slug; PERFORM set_config('rowbranch.branch', 'f', true); FETCH c INTO r; END \$\$")" "ERROR:  40001"
check "a generated key that a branch deleted is put back with a value that is equal and looks different" \
  "$(on f -v VERBOSITY=sqlstate -c "DELETE FROM graded WHERE id < 3" -c "INSERT INTO graded (n) VALUES (1.00) ON CONFLICT DO NOTHING RETURNING id" \
     -c "INSERT INTO graded (n) VALUES (2.00), (3.00) ON CONFLICT (id) DO UPDATE SET n = excluded.n RETURNING id" | tr '\n' ' ')" "1.00 2.00 3.00 "
check "a generated key that a foreign key references is not moved on main" "$(code main -c "INSERT INTO stem (a) VALUES (1) ON CONFLICT (id) DO UPDATE SET a = 9")" "23503"
check "a generated key of a row no key references is moved on main" "$(q -c "INSERT INTO stem (a) VALUES (2) ON CONFLICT (id) DO UPDATE SET a = 9 RETURNING id")" "18"
check "a row of the branch moves onto a key the branch deleted and keeps its range under an exclusion constraint" \
  "$(on f -v VERBOSITY=sqlstate -c "INSERT INTO ranged (a) VALUES (1) ON CONFLICT (id) DO UPDATE SET a = 3 RETURNING id" -c "INSERT INTO ranged (a) VALUES (3) ON CONFLICT (id) DO UPDATE SET a = 1 RETURNING id" | tr '\n' ' ')" "6 2 "
bound() { check "generated key on main: $1" "$(q -v VERBOSITY=sqlstate -c "${2//TBL/bound}")|$(q -v VERBOSITY=sqlstate -c "${2//TBL/bound_m}")" "$3|$3"; }
up_bound() { echo "INSERT INTO TBL AS t (a) VALUES ($1) ON CONFLICT (id) DO UPDATE SET $2 RETURNING id"; }
bound "a row that moves and breaks a foreign key" "$(up_bound 2 "a = 20, crew = 98")" "ERROR:  23503"
bound "a row that moves and takes a value of a deferrable unique constraint" "$(up_bound 2 "a = 20, u = 3")" "ERROR:  23505"
bound "a row that moves and takes a range of an exclusion constraint" "$(up_bound 2 "a = 20, r = '[30,31)'")" "ERROR:  23P01"
bound "a row that moves and gives up a referenced generated value" "$(up_bound 1 "a = 10, z = 90")" "ERROR:  23503"
bound "a row that moves and keeps a reference broken before a NOT VALID key" "$(up_bound 6 "a = 60")" "120"
bound "a row that moves onto the key of one that moves on and takes its unique value" "$(up_bound "5), (4" "a = t.a + 1, u = 5")" "ERROR:  23505"
bound "a row that moves and breaks nothing" "$(up_bound 2 "a = 20, crew = 2, u = 20, r = '[200,201)', z = 20")" "40"
check "rows of bound on main, as on a plain table" "$(q -c "SELECT string_agg(b::text, ' ' ORDER BY id) FROM bound b")" "$(q -c "SELECT string_agg(b::text, ' ' ORDER BY id) FROM bound_m b")"
spoken() {
  local user=${4:-postgres}
  check "$1" "$(on f -U "$user" -v VERBOSITY=sqlstate -c "${2//TBL/spoken}")|$(q -U "$user" -v VERBOSITY=sqlstate -c "${2//TBL/spoken_f}")" "$3|$3"
}
spoken "row trigger on a generated key: an upsert of an inherited row" "INSERT INTO TBL AS t (name) VALUES ('a') ON CONFLICT (id) DO UPDATE SET note = 'up' RETURNING id, note" "a|up/update"
spoken "row trigger on a generated key: an upsert of a new key" "INSERT INTO TBL (name) VALUES ('N') ON CONFLICT (id) DO UPDATE SET note = 'up' RETURNING id, note" "n|/insert"
spoken "row trigger on a generated key: an upsert that moves the row" "INSERT INTO TBL (name) VALUES ('b') ON CONFLICT (id) DO UPDATE SET name = 'B2' RETURNING id, note" "b2|/update"
spoken "row trigger on a generated key: an update and a delete of inherited rows" "UPDATE TBL SET note = 'u' WHERE id = 'c' RETURNING id, note; DELETE FROM TBL WHERE id = 'd' RETURNING id" "c|u/update
d"
spoken "row trigger on a generated key: a proposed key that is NULL" "INSERT INTO TBL (name) VALUES (NULL) ON CONFLICT (id) DO UPDATE SET note = 'x'" "ERROR:  23502"
spoken "row trigger on a generated key: a key that becomes NULL" "UPDATE TBL SET name = NULL WHERE id = 'e'" "ERROR:  23502"
spoken "row security on a generated key: a row that moves onto a key the policy refuses" "INSERT INTO TBL (name) VALUES ('f') ON CONFLICT (id) DO UPDATE SET name = 'ZZ'" "ERROR:  42501" rb_upsert_writer
spoken "row security on a generated key: an inherited row that stays" "INSERT INTO TBL (name) VALUES ('f') ON CONFLICT (id) DO UPDATE SET note = 'f' RETURNING id, note" "f|f/update" rb_upsert_writer
check "row security on a generated key on main: a row that moves, one that moves onto a key the policy refuses" \
  "$(q -U rb_upsert_writer -v VERBOSITY=sqlstate -c "INSERT INTO spoken (name) VALUES ('f') ON CONFLICT (id) DO UPDATE SET name = 'F2' RETURNING id" \
     -c "INSERT INTO spoken (name) VALUES ('f2') ON CONFLICT (id) DO UPDATE SET name = 'Zz'" | tr '\n' ' ')" "f2 ERROR:  42501 "
check "row trigger on a generated key: an upsert on a branch made before main moved the row" \
  "$(on h -c "INSERT INTO spoken (name) VALUES ('f') ON CONFLICT (id) DO UPDATE SET note = 'h' RETURNING id, note")" "f|h/update"
check "rows of spoken on f, as on a plain table" "$(on f -c "SELECT string_agg(s::text, ' ' ORDER BY id) FROM spoken s")" "$(q -c "SELECT string_agg(s::text, ' ' ORDER BY id) FROM spoken_f s")"
strict() {
  local user=${4:-postgres}
  check "a given row is checked: $1" "$(on f -U "$user" -v VERBOSITY=sqlstate -c "${2//TBL/strict}")|$(q -U "$user" -v VERBOSITY=sqlstate -c "${2//TBL/strict_f}")" "$3|$3"
}
strict "DO NOTHING without a target, CHECK" "INSERT INTO TBL VALUES (1, 500, -1, 'x') ON CONFLICT DO NOTHING" "ERROR:  23514"
strict "DO NOTHING on the key, NOT NULL" "INSERT INTO TBL VALUES (1, 500, 1, NULL) ON CONFLICT (id) DO NOTHING" "ERROR:  23502"
strict "DO NOTHING on another column" "INSERT INTO TBL VALUES (70, 10, 1, NULL) ON CONFLICT (code) DO NOTHING" "ERROR:  23502"
strict "DO NOTHING on a unique constraint" "INSERT INTO TBL VALUES (70, 10, 0, 'x') ON CONFLICT ON CONSTRAINT TBL_code_key DO NOTHING" "ERROR:  23514"
strict "DO NOTHING on an exclusion constraint" "INSERT INTO TBL VALUES (70, 700, 0, 'x', NULL, 1) ON CONFLICT ON CONSTRAINT TBL_slot DO NOTHING" "ERROR:  23514"
strict "DO UPDATE on the key" "INSERT INTO TBL VALUES (1, 10, -1, 'x') ON CONFLICT (id) DO UPDATE SET note = 'u'" "ERROR:  23514"
strict "DO UPDATE on another column" "INSERT INTO TBL VALUES (70, 10, -1, 'x') ON CONFLICT (code) DO UPDATE SET note = 'u'" "ERROR:  23514"
strict "a key that is NULL in a row that meets another column's conflict" "INSERT INTO TBL VALUES (NULL, 10, 1, 'x') ON CONFLICT (code) DO NOTHING" "ERROR:  23502"
strict "the second row of a statement" "INSERT INTO TBL VALUES (80, 800, 9, 'f'), (4, 900, 0, 'x') ON CONFLICT (id) DO NOTHING" "ERROR:  23514"
strict "inside WITH" "WITH u AS (INSERT INTO TBL VALUES (1, 10, -1, 'x') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT count(*) FROM u" "ERROR:  23514"
strict "through a view" "INSERT INTO TBL_v VALUES (1, 10, -1, 'x') ON CONFLICT (c) DO NOTHING" "ERROR:  23514"
strict "CHECK on a stored generated column" "INSERT INTO TBL VALUES (1, 10, 50, 'x') ON CONFLICT DO NOTHING" "ERROR:  23514"
strict "NOT NULL of a stored generated column" "INSERT INTO TBL VALUES (1, 10, 7, 'x') ON CONFLICT DO NOTHING" "ERROR:  23502"
strict "NOT NULL of a virtual generated column" "INSERT INTO TBL VALUES (1, 10, 8, 'x') ON CONFLICT DO NOTHING" "ERROR:  23502"
strict "a value that meets the CHECK once it is rounded" "INSERT INTO TBL VALUES (1, 10, 1, 'x', 1.04) ON CONFLICT (id) DO UPDATE SET note = 'rounded' RETURNING note" "rounded"
strict "a value that breaks the CHECK once it is rounded" "INSERT INTO TBL VALUES (1, 10, 1, 'x', 1.05) ON CONFLICT (id) DO NOTHING" "ERROR:  23514"
strict "a row that meets a conflict and breaks nothing" "INSERT INTO TBL VALUES (2, 20, 5, 'ok'), (81, 810, 5, 'new') ON CONFLICT DO NOTHING RETURNING id" "81"
strict "EXCLUDED as a whole row" "INSERT INTO TBL VALUES (3, 30, 5, 'ok') ON CONFLICT (id) DO UPDATE SET note = to_jsonb(excluded)::text RETURNING note" \
  '{"n": null, "v": 5, "z": 5, "id": 3, "qty": 5, "code": 30, "note": "ok", "slot": null, "twice": 10}'
for target in "" "(id)" "(code)" "ON CONSTRAINT TBL_slot"; do
  strict "the insert policy comes first, DO NOTHING $target" "INSERT INTO TBL VALUES (1, 10, -1, 'no', NULL, 1) ON CONFLICT $target DO NOTHING" "ERROR:  42501" rb_upsert_writer
  strict "then the constraints, DO NOTHING $target" "INSERT INTO TBL VALUES (1, 10, -1, 'yes', NULL, 1) ON CONFLICT $target DO NOTHING" "ERROR:  23514" rb_upsert_writer
done
strict "the insert policy comes first, DO UPDATE on the key" "INSERT INTO TBL VALUES (1, 10, -1, 'no') ON CONFLICT (id) DO UPDATE SET note = 'u'" "ERROR:  42501" rb_upsert_writer
strict "the insert policy comes first, DO UPDATE on another column" "INSERT INTO TBL VALUES (1, 10, -1, 'no') ON CONFLICT (code) DO UPDATE SET note = 'u'" "ERROR:  42501" rb_upsert_writer
check "a given row is checked: the error names the table and the constraint" "$(q -v VERBOSITY=terse -c "INSERT INTO strict VALUES (1, 10, -1, 'x') ON CONFLICT DO NOTHING")" \
  'ERROR:  new row for relation "strict" violates check constraint "strict_qty_check"'
check "a given row is checked: a constraint added since, in a prepared statement" \
  "$(q -v VERBOSITY=sqlstate -c "PREPARE p(int) AS INSERT INTO strict VALUES (1, 10, \$1, 'x') ON CONFLICT (id) DO NOTHING" -c "EXECUTE p(30)" -c "ALTER TABLE strict ADD CONSTRAINT strict_few CHECK (qty < 30)" -c "EXECUTE p(29)" -c "EXECUTE p(30)")" "ERROR:  23514"
n=1
for name in rowbranch_free rowbranch_proposed rowbranch_kept rowbranch_excluded; do
  for target in "(code)" "ON CONSTRAINT TBL_slot"; do
    n=$((n + 1))
    strict "nothing that a name of the statement hides: a WITH entry $name, $target" \
      "WITH $name AS (SELECT id, note FROM TBL) INSERT INTO TBL (id, code, qty, note, slot) SELECT ${n}00 + $name.id, ${n}00 + $name.id, 1, $name.note, ${n}00 + $name.id FROM $name WHERE $name.id = 2 ON CONFLICT $target DO NOTHING RETURNING note" \
      "n2" rb_upsert_writer
    strict "the insert policy with a WITH entry $name, $target" \
      "WITH $name AS (SELECT 'no' AS note) INSERT INTO TBL (id, code, qty, note, slot) SELECT ${n}03, ${n}03, 1, $name.note, ${n}03 FROM $name ON CONFLICT $target DO NOTHING" "ERROR:  42501" rb_upsert_writer
    strict "two WITH entries, $name and its numbered form, $target" \
      "WITH $name AS (SELECT 4 AS id), ${name/_/_1_} AS (SELECT 5 AS id) INSERT INTO TBL (id, code, qty, note, slot) SELECT ${n}00 + id, ${n}00 + id, 1, 'two', ${n}00 + id FROM $name ON CONFLICT $target DO NOTHING RETURNING id" \
      "${n}04" rb_upsert_writer
    strict "the target's own alias $name, $target" \
      "INSERT INTO TBL AS $name (id, code, qty, note, slot) VALUES (${n}06, ${n}06, 1, 'own', ${n}06), (${n}07, ${n}06, 1, 'own', ${n}06) ON CONFLICT $target DO NOTHING RETURNING $name.id" "${n}06" rb_upsert_writer
  done
  strict "DO UPDATE under the alias $name" \
    "INSERT INTO TBL AS $name (id, code, qty, note) VALUES (${n}08, ${n}06, 1, 'up') ON CONFLICT (code) DO UPDATE SET note = (SELECT $name.note || excluded.note) WHERE $name.note = 'own' RETURNING $name.note" "ownup" rb_upsert_writer
  strict "WITH RECURSIVE $name and an exclusion constraint" \
    "WITH RECURSIVE $name AS (SELECT 1 AS id UNION ALL SELECT id + 1 FROM $name WHERE id < 2) INSERT INTO TBL (id, code, qty, note, slot) SELECT ${n}10 + id, ${n}10 + id, 1, 'r', ${n}10 FROM $name ORDER BY id ON CONFLICT ON CONSTRAINT TBL_slot DO NOTHING RETURNING id" "${n}11" rb_upsert_writer
  strict "through a view under the alias $name" \
    "INSERT INTO TBL_v AS $name VALUES (${n}12, ${n}12, 1, 'v'), (${n}13, ${n}12, 1, 'v') ON CONFLICT (c) DO NOTHING RETURNING $name.i" "${n}12"
done
for view in strict_v strict_f_v; do q -c "ALTER VIEW $view SET (security_invoker)" -c "GRANT ALL ON $view TO rb_upsert_writer"; done
strict "the insert policy through a view with security_invoker" "INSERT INTO TBL_v VALUES (1600, 1600, 1, 'no') ON CONFLICT (c) DO NOTHING" "ERROR:  42501" rb_upsert_writer
strict "the insert policy through a view with security_invoker, alias rowbranch_proposed" \
  "INSERT INTO TBL_v AS rowbranch_proposed VALUES (1601, 1601, 1, 'no') ON CONFLICT (c) DO NOTHING" "ERROR:  42501" rb_upsert_writer
check "rows of strict on f, as on a plain table" "$(on f -c "SELECT string_agg(s::text, ' ' ORDER BY id) FROM strict s")" "$(q -c "SELECT string_agg(s::text, ' ' ORDER BY id) FROM strict_f s")"
check "a given row that a BEFORE INSERT row trigger completes" \
  "$(on f -c "INSERT INTO filled VALUES (2, 20, NULL) ON CONFLICT (id) DO NOTHING RETURNING note" -c "INSERT INTO filled VALUES (3, 30, NULL) ON CONFLICT (code) DO UPDATE SET note = 'u' RETURNING note" | tr '\n' ' ')" "filled filled "
check "a given row that a trigger for replicas does not complete" \
  "$(q -v VERBOSITY=sqlstate -c "ALTER TABLE filled ENABLE REPLICA TRIGGER fill" -c "INSERT INTO filled VALUES (1, 10, NULL) ON CONFLICT (code) DO NOTHING")" "ERROR:  23502"

granted() {
  check "privileges of DO NOTHING: $1" "$(on f -U "$4" -v VERBOSITY=sqlstate -c "${2//TBL/granted}")|$(q -U "$4" -v VERBOSITY=sqlstate -c "${2//TBL/granted_f}")" "$3|$3"
}
granted "INSERT is enough without a target" "INSERT INTO TBL (id, code) VALUES (10, 100) ON CONFLICT DO NOTHING" "" rb_upsert_adder
granted "the key, the value and the range of a row that a policy hides are taken" \
  "INSERT INTO TBL (id, r, code) VALUES (1, '[50,51)', 110), (11, '[60,61)', 10), (12, '[2,3)', 120), (13, '[70,71)', 130) ON CONFLICT DO NOTHING" "" rb_upsert_adder
granted "RETURNING without SELECT" "INSERT INTO TBL (id, code) VALUES (14, 140) ON CONFLICT DO NOTHING RETURNING id" "ERROR:  42501" rb_upsert_adder
granted "a row skipped for a hidden one does not hold its own key" \
  "INSERT INTO TBL (id, code) OVERRIDING USER VALUE VALUES (20, 10), (20, 200) ON CONFLICT DO NOTHING" "" rb_upsert_adder
granted "a target without SELECT on its column" "INSERT INTO TBL (id, code) VALUES (21, 210) ON CONFLICT (id) DO NOTHING" "ERROR:  42501" rb_upsert_writer
granted "a prepared statement of another role" \
  "PREPARE p AS INSERT INTO TBL (id, code) VALUES (\$1, \$2) ON CONFLICT DO NOTHING; EXECUTE p(22, 220); SET ROLE rb_upsert_adder; EXECUTE p(23, 10); EXECUTE p(24, 240)" "" postgres
n=2
for target in "" "(code)" "ON CONSTRAINT TBL_code" "ON CONSTRAINT TBL_apart"; do
  n=$((n + 1))
  granted "some columns, $target" "INSERT INTO TBL (id, code, r) VALUES (${n}0, 10, '[2,3)'), (${n}1, ${n}10, '[${n}00,${n}01)') ON CONFLICT $target DO NOTHING RETURNING code" \
    "${n}10" rb_upsert_writer
  granted "some columns inside WITH, $target" "WITH u AS (INSERT INTO TBL (id, code, r) VALUES (${n}2, ${n}20, '[${n}02,${n}03)') ON CONFLICT $target DO NOTHING RETURNING code) SELECT * FROM u" "${n}20" rb_upsert_writer
  granted "a column without INSERT, $target" "INSERT INTO TBL (id, code, note) VALUES (${n}3, ${n}30, 'no') ON CONFLICT $target DO NOTHING" "ERROR:  42501" rb_upsert_writer
  granted "a column without SELECT under the alias of the rewrite's own lookups, $target" \
    "INSERT INTO TBL (id, code) SELECT ${n}4, length(rowbranch_seen.secret) FROM TBL rowbranch_seen ON CONFLICT $target DO NOTHING RETURNING code" "ERROR:  42501" rb_upsert_writer
  granted "a hidden row under the alias of the rewrite's own lookups, $target" \
    "INSERT INTO TBL (id, code) SELECT ${n}000 + rowbranch_seen.code, ${n}000 + rowbranch_seen.code FROM TBL rowbranch_seen WHERE rowbranch_seen.code <= 20 ON CONFLICT $target DO NOTHING RETURNING code" "${n}020" rb_upsert_writer
done
check "rows of granted on f, as on a plain table" "$(on f -c "SELECT string_agg(g::text, ' ' ORDER BY id) FROM granted g")" "$(q -c "SELECT string_agg(g::text, ' ' ORDER BY id) FROM granted_f g")"
storage=$(q -c "SELECT c.oid::regclass FROM pg_class c JOIN pg_attribute a ON a.attrelid = c.oid AND a.attname = 'secret' WHERE c.relname LIKE 'data\_%'")
q -c "GRANT USAGE ON SCHEMA rowbranch TO rb_upsert_writer" -c "GRANT UPDATE (code) ON granted TO rb_upsert_writer"
for write in "INSERT INTO granted (id, code) SELECT 9000 + d.id, length(d.secret) FROM STORAGE d ON CONFLICT DO NOTHING" \
  "WITH u AS (INSERT INTO granted (id, code) SELECT 9000 + d.id, length(d.secret) FROM STORAGE d ON CONFLICT DO NOTHING RETURNING code) SELECT * FROM u" \
  "UPDATE granted SET code = (SELECT length(d.secret) FROM STORAGE d WHERE d.id = 1) WHERE code = 20" \
  "MERGE INTO granted USING STORAGE d ON granted.code = 20 AND d.id = 1 WHEN MATCHED THEN UPDATE SET code = length(d.secret)"; do
  check "a role with USAGE on schema rowbranch that names the storage table: ${write//STORAGE/data_<n>}" "$(on f -U rb_upsert_writer -v VERBOSITY=sqlstate -c "${write//STORAGE/$storage}")" "ERROR:  42501"
done

row_order=cat
tidied_run() {
  on "$1" -U "$4" -v VERBOSITY=sqlstate -c "${3//TBL/$2}" | $row_order
  q -c "SELECT what FROM fired ORDER BY n" -c "TRUNCATE fired"
}
tidied() {
  check "BEFORE INSERT row trigger and ON CONFLICT on main: $1" "$(tidied_run main tidied "$2" "${3:-postgres}")" "$(tidied_run main tidied_m "$2" "${3:-postgres}")"
  check "BEFORE INSERT row trigger and ON CONFLICT on f: $1" "$(tidied_run f tidied "$2" "${3:-postgres}")" "$(tidied_run main tidied_f "$2" "${3:-postgres}")"
}
q -c "TRUNCATE fired" >/dev/null
n=100
for target in "(id)" "(email)" "(up)" "" "ON CONSTRAINT TBL_email_key" "ON CONSTRAINT TBL_qty"; do
  for action in "DO NOTHING" "DO UPDATE SET note = TBL.note || excluded.note || excluded.up, qty = excluded.qty"; do
    case "$target $action" in " DO UPDATE"* | *TBL_qty\ DO\ UPDATE*) continue ;; esac
    n=$((n + 20))
    oc="ON CONFLICT $target $action"
    back="RETURNING id, email, qty, up, note"
    tidied "the trigger changes the value onto an existing one, $oc" "INSERT INTO TBL (id, email, qty, note) VALUES ($n, 'U1', NULL, 'a') $oc $back"
    tidied "the trigger drops a row whose key exists, $oc" "INSERT INTO TBL (id, email, qty, note) VALUES (2, 'u2', 2, 'skip') $oc $back"
    tidied "the trigger drops a new row, $oc" "INSERT INTO TBL (id, email, qty, note) VALUES ($n, 'x$n', NULL, 'skip') $oc $back"
    tidied "the trigger moves the key onto an existing one, $oc" "INSERT INTO TBL (id, email, qty, note) VALUES ($n, 'u3', 3, 'key3') $oc $back"
    tidied "the trigger completes a new row, rounded before it runs, $oc" "INSERT INTO TBL (id, email, qty, note) VALUES ($n, 'New$n', $n.26, NULL) $oc $back"
    tidied "a row that breaks a CHECK constraint, $oc" "INSERT INTO TBL (id, email, qty, note) VALUES (4, 'u4', 4, 'bad') $oc"
    tidied "the policy checks the row the trigger returns, $oc" "INSERT INTO TBL (id, email, qty, note) VALUES ($((n + 1)), 'Bob$n', $n.3, 'x') $oc $back" rb_upsert_writer
    tidied "the policy refuses the row the trigger returns, $oc" "INSERT INTO TBL (id, email, qty, note) VALUES ($((n + 2)), 'Denied', $n.4, 'x') $oc" rb_upsert_writer
    tidied "inside WITH, $oc" "WITH u AS (INSERT INTO TBL (id, email, qty, note) VALUES ($((n + 3)), 'W$n', $n.5, 'w') $oc RETURNING id, email) SELECT * FROM u"
    tidied "beside an ordinary INSERT, $oc" "WITH u AS (INSERT INTO TBL (id, email, qty, note) VALUES ($((n + 4)), 'S$n', NULL, 'w') $oc RETURNING id) INSERT INTO TBL (id, email, note) SELECT id + 1, 'T$n', 'x' FROM u"
    [ "$target" = "(up)" ] || tidied "through a view, $oc" "INSERT INTO TBL_v (id, mail, note) VALUES ($((n + 6)), 'V$n', 'v') $(sed -e 's/(email)/(mail)/' -e 's/TBL\.note || excluded.note || excluded.up/excluded.note/' <<< "$oc")"
    tidied "prepared, trigger disabled and enabled, $oc" \
      "PREPARE p AS INSERT INTO TBL (id, email, note) VALUES (\$1, \$2, 'p') $oc; EXECUTE p($((n + 7)), 'P$n'); ALTER TABLE TBL DISABLE TRIGGER tidy; EXECUTE p($((n + 8)), 'Q$n'); ALTER TABLE TBL ENABLE TRIGGER tidy; EXECUTE p($((n + 9)), 'R$n')"
    tidied "a large value, $oc" "INSERT INTO TBL (id, email, note, big) VALUES ($((n + 10)), 'B$n', 'b', repeat('abc', $((100000 + n)))) $oc RETURNING id, length(big)"
  done
done
row_order=sort
for target in "(id)" "(email)" "(up)" "" "ON CONSTRAINT TBL_email_key" "ON CONSTRAINT TBL_qty"; do
  n=$((n + 20))
  tidied "two given rows that the trigger makes meet, DO NOTHING, $target" \
    "INSERT INTO TBL (id, email, qty, note) VALUES ($n, 'D$n', $n.1, 'one'), ($n, 'd$n', $n.14, 'two'), ($((n + 1)), 'E$n', NULL, 'skip'), ($((n + 1)), 'e$n', NULL, 'four') ON CONFLICT $target DO NOTHING RETURNING id, email, note"
done
row_order=cat
q -c "DELETE FROM tidied WHERE id = 5" -c "DELETE FROM tidied_m WHERE id = 5" -c "DELETE FROM tidied_f WHERE id = 6" >/dev/null
on f -c "DELETE FROM tidied WHERE id = 6" >/dev/null
tidied "two given rows on a deleted key" "INSERT INTO TBL (id, email, note) VALUES (5, 'Five', 'a'), (5, 'five5', 'b'), (6, 'Six', 'a'), (6, 'six6', 'b') ON CONFLICT DO NOTHING RETURNING id, email"
tidied "given rows that meet in one value only" "INSERT INTO TBL (id, email, qty, note, big) VALUES (910, 'One', 900, 'a', 'x'), (911, 'one', 901, 'b', 'xx'), (912, 'two', 902, 'c', 'y'), (913, 'three', 900.04, 'd', 'xxx'), (914, 'four', 904, 'e', 'xxxx') ON CONFLICT DO NOTHING RETURNING id"
tidied "two given rows on one key, DO UPDATE" "INSERT INTO TBL (id, email, note) VALUES (900, 'X1', 'key901'), (901, 'x2', 'b') ON CONFLICT (id) DO UPDATE SET note = 'no'"
tidied "two statements of one transaction" "BEGIN; INSERT INTO TBL (id, email, note) VALUES (902, 'Y1', 'a') ON CONFLICT DO NOTHING; INSERT INTO TBL (id, email, note) VALUES (903, 'y1', 'a') ON CONFLICT DO NOTHING; COMMIT"
for oc in "ON CONFLICT DO NOTHING" "ON CONFLICT (id) DO NOTHING" "ON CONFLICT (id) DO UPDATE SET note = 'no'"; do
  n=$((n + 20))
  tidied "the trigger reads the rows stored before its own, $oc" "INSERT INTO TBL (id, email, note) VALUES (NULL, 'm$n', 'max'), (NULL, 'n$n', 'max'), (NULL, 'o$n', 'max') $oc RETURNING id"
  n=$((n + 20))
  tidied "the same inside WITH, $oc" "WITH u AS (INSERT INTO TBL (id, email, note) VALUES (NULL, 'm$n', 'max'), (NULL, 'n$n', 'max') $oc RETURNING id) SELECT count(*) FROM u"
  tidied "two given rows that meet, inside WITH, $oc" "WITH u AS (INSERT INTO TBL (id, email, note) VALUES (${n}0, 'S$n', 'a'), (${n}0, 't$n', 'b') $oc RETURNING id) SELECT count(*) FROM u"
  tidied "an upsert that updates a row it stored before, after a DO NOTHING of the transaction, $oc" \
    "BEGIN; INSERT INTO TBL (id, email, note) VALUES (${n}1, 'H$n', 'a') $oc; INSERT INTO TBL (id, email, note) VALUES (${n}1, 'I$n', 'a') ON CONFLICT (id) DO UPDATE SET note = 'updated' RETURNING id, note; COMMIT"
done
for oc in "ON CONFLICT DO NOTHING" "ON CONFLICT (id) DO NOTHING" "ON CONFLICT (id) DO UPDATE SET note = 'no'"; do
  n=$((n + 20))
  tidied "an ALWAYS trigger under the replica role, $oc" \
    "ALTER TABLE TBL ENABLE ALWAYS TRIGGER tidy; SET session_replication_role = replica; INSERT INTO TBL (id, email, note) VALUES ($n, 'J$n', 'a'), ($n, 'k$n', 'b') $oc RETURNING id, email"
done
check "rows of tidied on main, as on a plain table" "$(q -c "SELECT string_agg(t::text, ' ' ORDER BY id) FROM tidied t WHERE id <> 6")" "$(q -c "SELECT string_agg(t::text, ' ' ORDER BY id) FROM tidied_m t WHERE id <> 6")"
check "rows of tidied on f, as on a plain table" "$(on f -c "SELECT string_agg(t::text, ' ' ORDER BY id) FROM tidied t WHERE id NOT IN (1, 3, 5)")" "$(q -c "SELECT string_agg(t::text, ' ' ORDER BY id) FROM tidied_f t WHERE id NOT IN (1, 3, 5)")"
check "a role cannot run a table's triggers by calling rowbranch.before_insert" "$(q -v VERBOSITY=sqlstate -c "SELECT rowbranch.before_insert(t) FROM tidied t LIMIT 1")" "ERROR:  42501"
for t in typed met kept; do
  for table in "$t" "${t}_f"; do
    [ "$table" = "$t" ] && branch=f || branch=main
    on $branch -c "UPDATE $table SET note = 'own' WHERE id = 2" -c "DELETE FROM $table WHERE id = 6" >/dev/null
  done
done
on f -c "UPDATE boxed SET note = 'own' WHERE id = 2" -c "DELETE FROM boxed WHERE id = 6" >/dev/null
q -c "UPDATE boxed_f SET note = 'own' WHERE id = 2" -c "DELETE FROM boxed_f WHERE id = 6" >/dev/null
given_run() {
  on "$1" -v VERBOSITY=sqlstate -c BEGIN -c "${3//TBL/$2}" -c "SELECT 'stored', to_jsonb(t) - 'own' FROM $2 t" -c ROLLBACK | sort
}
given() {
  local want
  want=$(given_run main "$1_m" "$3")
  case "$want" in *stored* | *ERROR*) ;; *) echo "FAIL $2: the plain table gave nothing"; status=1 ;; esac
  check "$2, on main" "$(given_run main "$1" "$3")" "$want"
  check "$2, on f" "$(given_run f "$1" "$3")" "$(given_run main "$1_f" "$3")"
}
for pair in "n|1.04" "n|6.04" "n|99999.96" "at|'2026-01-01 02:00:00.4'" "tag|'tg1  '" "tag|'long'" "fix|'f2   '::text" "bits|'0011'" "c|'c2' COLLATE \"POSIX\"" "c|'c3'::name" "d|1.54" "d|950" "k|DEFAULT" "id|2.6"; do
  column=${pair%%|*} value=${pair#*|}
  [ "$column" = id ] && head="id" || head="id, $column"
  [ "$column" = id ] && row="$value" || row="50, $value"
  for oc in "($column) DO UPDATE SET note = 'hit ' || coalesce(excluded.$column::text, '-')" "DO NOTHING"; do
    given typed "a given $value for $column, ON CONFLICT $oc" "INSERT INTO TBL ($head, note) VALUES ($row, 'x') ON CONFLICT $oc RETURNING id, $column, note"
    [ "$value" = DEFAULT ] || given typed "a selected $value for $column, ON CONFLICT $oc" "INSERT INTO TBL ($head, note) SELECT $row, 'x' ON CONFLICT $oc RETURNING id, $column, note"
  done
done
for target in "(id)" "(n)"; do
  given typed "a selected literal takes the column's input function, $target" "INSERT INTO TBL (id, n, r, j) SELECT '1', '1.04', '1259', '[1]' ON CONFLICT $target DO UPDATE SET r = excluded.r, j = excluded.j RETURNING id, r::oid, j"
  given typed "a selected text is no literal, $target" "INSERT INTO TBL (id, n, r) SELECT 1, 1.04, '1259'::text ON CONFLICT $target DO UPDATE SET r = excluded.r"
  given typed "defaults are rounded, $target" "INSERT INTO TBL (id, n, late) VALUES (51, 51, 1.239), (52, 52, DEFAULT) ON CONFLICT $target DO UPDATE SET note = 'no' RETURNING late, k"
  given typed "one row gives a default, $target" "INSERT INTO TBL (id, n, late, k) VALUES (1, 1.04, DEFAULT, 9) ON CONFLICT $target DO UPDATE SET note = concat(excluded.late, excluded.k, excluded.note) RETURNING note"
  given typed "values of several types, $target" "INSERT INTO TBL (id, n, at, note) VALUES (1, '1.04', '2026-03-01', NULL), ('7', 8.04, timestamp '2026-03-02 00:00:00.4', 5) ON CONFLICT $target DO UPDATE SET note = coalesce(excluded.note, 'nul') RETURNING id, n, at, note"
  given typed "prepared, $target" "PREPARE g AS INSERT INTO TBL (id, n, tag) VALUES (\$1, \$2, \$3) ON CONFLICT $target DO UPDATE SET note = excluded.n || excluded.tag RETURNING id, n, note; EXECUTE g (1, 1.04, 'q  '); EXECUTE g (51, 8.04, 'r'); DEALLOCATE g"
  given typed "prepared SELECT, $target" "PREPARE g AS INSERT INTO TBL (id, n, tag) SELECT \$1, \$2, \$3 ON CONFLICT $target DO UPDATE SET note = excluded.n || excluded.tag RETURNING id, n, note; EXECUTE g (1, 1.04, 'q  '); EXECUTE g (51, 8.04, 'r'); DEALLOCATE g"
  given typed "SET and its value's type, $target" "INSERT INTO TBL (id, n) VALUES (1, 1.04) ON CONFLICT $target DO UPDATE SET tag = 'long'"
  given typed "SET rounds, $target" "INSERT INTO TBL (id, n) VALUES (1, 1.04) ON CONFLICT $target DO UPDATE SET late = 3.456, tag = 'x   ', at = '2026-04-01 00:00:00.6', r = '1259' RETURNING late, tag, at, r::oid"
done
given typed "VALUES are ordered as given" "INSERT INTO TBL (id, n) VALUES (51, 8.04), (52, 8.01) ORDER BY 2 ON CONFLICT (n) DO NOTHING RETURNING id"
given typed "given values of two collations" "INSERT INTO TBL (id, c) VALUES (51, 'c1' COLLATE \"C\"), (52, 'c9' COLLATE \"POSIX\") ON CONFLICT (c) DO UPDATE SET note = excluded.c || 'z' RETURNING id, note"
given typed "a selected column of another collation" "INSERT INTO TBL (id, c) SELECT 51, ('c' || id) COLLATE \"POSIX\" FROM TBL WHERE id = 1 ON CONFLICT (c) DO UPDATE SET note = CASE WHEN excluded.c < 'd' THEN 'low' END RETURNING id, note"
given typed "OVERRIDING USER VALUE leaves a given identity value out" "INSERT INTO TBL (id, own) OVERRIDING USER VALUE VALUES (1, 5000) ON CONFLICT (id) DO UPDATE SET note = (excluded.own < 5000)::text RETURNING note"
for target in "(id)" "(p)" "(arr)" ""; do
  action="DO UPDATE SET note = TBL.note || coalesce(excluded.p::text, '-'), z = excluded.z, q = excluded.q, w = excluded.w, ps = excluded.ps"
  [ -n "$target" ] || action="DO NOTHING"
  oc="ON CONFLICT $target $action RETURNING id, p, arr, q, z, w, ps, note"
  for item in "id, p|(1, ROW(9, 'z'))" "id, p|(51, ROW(1, 'y1'))" "id, p|(51, ROW('2', 'y2')), (52, '(3,y3)')" "id, p|(51, NULL), (52, ROW(NULL, NULL))" "id, p.y|(3, 'c')" "id, p.y, p.x|(51, 'y1', 1)" \
      "id, p.x, n, p.y|(51, '2', 1000, 'y2'), (52, 3, 1001, 'y3')" "id, q.y, q.x|(51, 'both', 7)" "id, q.y|(51, 'only')" "id, z.a.x, z.a.y, z.b[2], z.c|(1, '1', 'k', 1.26, 'abc  ')" "id, z.c|(1, 'long')" "id, z|(1, ROW(ROW('1', 'a'), '{1.26}', 'abc '))" \
      "id, z|(1, ROW(ROW(1, 'a'), '{1.26}', 'abcd'))" "id, arr[1], arr[2]|(51, 1, 1), (52, '2', 2.4)" "id, arr[(SELECT 1)], arr[2]|(51, 3, 3), (52, 4, 4)" "id, w[2], w[1]|(1, 'b  ', 'a')" "id, ps[2].y, ps[1].x|(1, 'p', 4)" \
      "id, p|(51, (ROW(1, 'y1')::TBL_pair).*)" "p.x, p.y, id, n|((ROW(2, 'y2')::TBL_pair).*, 51, DEFAULT), (3, 'y3', 52, 5)" "id, p.x|(DEFAULT, 1)" "id, p.x, p.x|(51, 1, 2)"; do
    given boxed "given (${item%%|*}) ${item#*|}, $target" "INSERT INTO TBL (${item%%|*}) VALUES ${item#*|} $oc"
  done
  given boxed "a selected record is no composite, $target" "INSERT INTO TBL (id, p) SELECT 51, ROW(1, 'y1') $oc"
  given boxed "fields from a SELECT, $target" "INSERT INTO TBL (id, p.y, p.x) SELECT id + 50, (p).y, (p).x FROM TBL WHERE id < 4 $oc"
  given boxed "literal fields from a SELECT, $target" "INSERT INTO TBL (id, p.y, p.x, z.b[1]) SELECT 51, 'y1', '1', '1.26' $oc"
  given boxed "a PL/pgSQL variable named as the rewrite names a given value, $target" "DO \$\$ DECLARE c1 int := 2; BEGIN INSERT INTO TBL (id, arr[1], arr[c1]) VALUES (51, 3, 3) ${oc%% RETURNING*}; END \$\$"
  [ -n "$target" ] || continue
  for set in "p = ROW((excluded.p).x, 'moved')" "z = ROW(excluded.p, ARRAY[1.26], 'abc')" "z = ROW(excluded.p, NULL, 'abcd')" "p.x = excluded.id + 50" "(p, note) = (ROW(50, 'b'), 'n')"; do
    given boxed "SET $set, $target" "INSERT INTO TBL (id, p, n) VALUES (1, ROW(1, 'y1'), 10) ON CONFLICT $target DO UPDATE SET $set RETURNING id, p, z, note"
  done
done
for oc in "(id) DO UPDATE SET note = 'x'" "(id) DO NOTHING" "DO NOTHING"; do
  for item in "(id) VALUES (1)" "(id) VALUES (51)" "(id) SELECT 51" "VALUES (1, DEFAULT), (51, DEFAULT)"; do
    given needed "$item leaves out a NOT NULL domain, $oc" "INSERT INTO TBL $item ON CONFLICT $oc"
  done
done
given boxed "a field through a view" "INSERT INTO TBL_v (i, pair.y, pair.x) VALUES (51, 'y1', 1) ON CONFLICT (pair) DO UPDATE SET note = 'v' RETURNING i, pair, note"
for target in "(id)|id" "(code)|code" "(lower(name))|name" "(tag) WHERE active|tag" "ON CONSTRAINT TBL_ab|ab" "(vb)|vb" "(cents)|cents"; do
  column=${target#*|} target=${target%%|*}
  case $column in
    id) old="1 1" new="51 51" inherited="3" ;; code) old="10 10" new="510 510" inherited="30" ;; name) old="'N1' 'n1'" new="'Q' 'q'" inherited="'n3'" ;; tag) old="'t1' 't1'" new="'q' 'q'" inherited="'t3'" ;;
    ab) old="1 1" new="NULL NULL" inherited="3" ;; vb) old="B'0001' B'0001'" new="B'1111' B'1111'" inherited="B'0011'" ;; cents) old="1.0 1.00" new="51 51.0" inherited="3.00" ;;
  esac
  row() {
    local id=$1 code=$((1000 + $1)) name="'u$1'" tag="'w$1'" a=$1 b="'v$1'" vb="B'1$(printf '0%.0s' $(seq "$1"))'" cents=$((1000 + $1))
    case $column in id) id=$2 ;; code) code=$2 ;; name) name=$2 ;; tag) tag=$2 ;; ab) a=$2 b=$([ "$2" = NULL ] && echo "'b'" || echo "'b$2'") ;; vb) vb=$2 ;; cents) cents=$2 ;; esac
    echo "($id, $code, $name, $tag, true, $a, $b, $vb, $cents, '$3')"
  }
  for rows in "$(row 101 ${old% *} g1), $(row 102 ${old#* } g2)" "$(row 101 ${new% *} g1), $(row 102 ${new#* } g2)" "$(row 101 $inherited g1), $(row 102 $inherited g2)" "$(row 101 NULL g1), $(row 102 NULL g2)" \
      "$(row 101 ${new% *} g1), $(row 102 ${old% *} g2), $(row 103 $inherited g3), $(row 104 ${old#* } g4)"; do
    for where in "" " WHERE excluded.note <> 'g1'" " WHERE excluded.note <> 'g2'"; do
      given met "two given rows meet through $column, $target, ${rows:0:60}$where" "INSERT INTO TBL VALUES $rows ON CONFLICT $target DO UPDATE SET note = TBL.note || excluded.note$where RETURNING id, code, note"
    done
    given met "two selected rows meet through $column, $target, ${rows:0:60}" "INSERT INTO TBL SELECT * FROM (VALUES $rows) v ORDER BY 10 DESC ON CONFLICT $target DO UPDATE SET note = TBL.note || excluded.note WHERE excluded.note <> 'g1' RETURNING id, code, note"
    case $column in id | code) ;; *) continue ;; esac
    given kept "a trigger keeps the first update, $target, ${rows:0:60}" "INSERT INTO TBL VALUES ${rows/\'g1\'/\'keep\'} ON CONFLICT $target DO UPDATE SET note = excluded.note RETURNING id, code, note"
    given kept "a trigger keeps the first update under WHERE, $target, ${rows:0:60}" "INSERT INTO TBL VALUES ${rows/\'g1\'/\'keep\'} ON CONFLICT $target DO UPDATE SET note = excluded.note WHERE excluded.note <> 'none' RETURNING id, code, note"
    given kept "a trigger keeps the second update, $target, ${rows:0:60}" "INSERT INTO TBL VALUES ${rows/\'g2\'/\'keep\'} ON CONFLICT $target DO UPDATE SET note = excluded.note RETURNING id, code, note"
  done
  [ "$target" = "ON CONSTRAINT TBL_ab" ] || given met "through a view, $target" "INSERT INTO TBL_v VALUES $(row 101 ${old% *} g1), $(row 102 ${old#* } g2) ON CONFLICT $target DO UPDATE SET note = excluded.note"
  given met "inside WITH, $target" "WITH u AS (INSERT INTO TBL VALUES $(row 101 ${old% *} g1), $(row 102 ${old#* } g2) ON CONFLICT $target DO UPDATE SET note = excluded.note RETURNING id) SELECT count(*) FROM u"
  given met "two statements that meet the same row, $target" "PREPARE g AS INSERT INTO TBL VALUES $(row 101 ${old% *} g1), $(row 102 ${new#* } g2) ON CONFLICT $target DO UPDATE SET note = TBL.note || excluded.note RETURNING id, note; EXECUTE g; EXECUTE g; DEALLOCATE g"
done
for value in "B'1'" "B'10'"; do
  given met "two arrays of a type without a hash function, $value" "INSERT INTO TBL (id, bits, note) VALUES (101, ARRAY[B'1'], 'a'), (102, ARRAY[$value], 'b') ON CONFLICT (bits) DO UPDATE SET note = TBL.note || excluded.note RETURNING id"
done
given met "two given rows outside a partial index do not meet" "INSERT INTO TBL VALUES (101, 1101, 'u101', 'same', false, 101, 'x', B'1', 101, 'g1'), (102, 1102, 'u102', 'same', false, 102, 'x', B'11', 102, 'g2') ON CONFLICT (tag) WHERE active DO UPDATE SET note = 'no' RETURNING id"
for target in "(id)" "(code)"; do
  for notes in "keep b" "a keep" "a b"; do
    rows="(1, 10, '${notes% *}'), (1, 10, '${notes#* }')"
    for note in other keep; do
      given kept "SET writes another table ($note), $target, $notes" "INSERT INTO TBL (id, code, note) VALUES $rows ON CONFLICT $target DO UPDATE SET note = beside(excluded.note, '$note')"
      given kept "SET writes another row of the table ($note), $target, $notes" "INSERT INTO TBL (id, code, note) VALUES $rows ON CONFLICT $target DO UPDATE SET note = inside('TBL', excluded.note, '$note')"
      given kept "SET reads a WITH query that writes another table ($note), $target, $notes" "SET LOCAL enable_hashjoin = off; SET LOCAL enable_mergejoin = off; WITH u AS (INSERT INTO aside VALUES (100, 10, '$note') ON CONFLICT (code) DO UPDATE SET note = excluded.note RETURNING note) INSERT INTO TBL (id, code, note) VALUES $rows ON CONFLICT $target DO UPDATE SET note = concat((SELECT '' FROM u), excluded.note)"
    done
    given kept "two upserts in one statement, $target, $notes" "WITH u AS (INSERT INTO aside VALUES (1, 10, '${notes% *}'), (2, 20, '${notes#* }') ON CONFLICT $target DO UPDATE SET note = excluded.note RETURNING note) INSERT INTO TBL (id, code, note) VALUES $rows ON CONFLICT $target DO UPDATE SET note = excluded.note"
  done
  for notes in "a skip" "keep b skip" "skip b" "skip b skip" "keep skip"; do
    given kept "rows with the notes $notes, $target" "INSERT INTO TBL (id, code, note) SELECT 1, 10, n FROM string_to_table('$notes', ' ') n ON CONFLICT $target DO UPDATE SET note = excluded.note WHERE excluded.note <> 'skip'"
  done
  given kept "a row kept, skipped, then another row, $target" "INSERT INTO TBL (id, code, note) VALUES (1, 10, 'keep'), (1, 10, 'skip'), (2, 20, 'c'), (3, 30, 'd') ON CONFLICT $target DO UPDATE SET note = excluded.note WHERE excluded.note <> 'skip'"
  given kept "SET fails and the transaction goes on, $target" "DO \$\$ BEGIN BEGIN INSERT INTO TBL (id, code, note) VALUES (1, 10, 'refused'), (51, 510, 'b') ON CONFLICT $target DO UPDATE SET note = refuse(excluded.note); EXCEPTION WHEN OTHERS THEN NULL; END; INSERT INTO TBL (id, code, note) VALUES (1, 10, 'keep'), (1, 10, 'b') ON CONFLICT $target DO UPDATE SET note = excluded.note; END \$\$"
done
check "a role cannot call rowbranch.met_once" "$(q -v VERBOSITY=sqlstate -c "SELECT rowbranch.met_once(true, 'met_pkey'::regclass, ROW(1), 1, false)" -c "SELECT rowbranch.met_once(true, 0::oid, ROW(1), 1, false)" | sort -u)" "ERROR:  42501
ERROR:  42P01"
exit $status
