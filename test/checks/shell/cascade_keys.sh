#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_cascade" -c "DROP ROLE IF EXISTS rb_cascade_owner, rb_cascade_writer" \
  -c "CREATE DATABASE rb_cascade" -c "CREATE ROLE rb_cascade_owner" -c "CREATE ROLE rb_cascade_writer" >/dev/null
export PGDATABASE=rb_cascade
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
tag() { psql -X -At -c "SET rowbranch.branch = '$1'" -c "$2" 2>&1 | tail -1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

q -c "CREATE EXTENSION pg_rowbranch" -c "CREATE SCHEMA app AUTHORIZATION rb_cascade_owner" \
  -c "GRANT USAGE ON SCHEMA rowbranch TO rb_cascade_owner" -c "GRANT EXECUTE ON FUNCTION rowbranch.enable(regclass) TO rb_cascade_owner" >/dev/null
q -c "SET ROLE rb_cascade_owner" -c "SET search_path = app" \
  -c "CREATE TABLE owners (id int PRIMARY KEY, name text NOT NULL)" \
  -c "CREATE TABLE pets (id int PRIMARY KEY, owner_id int REFERENCES owners ON DELETE CASCADE, name text NOT NULL)" \
  -c "CREATE TABLE seen (who text, path text, pet int)" \
  -c "CREATE FUNCTION note_pet() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN
        INSERT INTO seen VALUES (current_user, current_setting('search_path'), OLD.id); RETURN OLD; END \$\$" \
  -c "CREATE TRIGGER note BEFORE DELETE ON pets FOR EACH ROW EXECUTE FUNCTION note_pet()" \
  -c "INSERT INTO owners VALUES (1, 'a'), (2, 'b'), (3, 'c'), (4, 'd')" \
  -c "INSERT INTO pets VALUES (10, 1, 'p10'), (11, 1, 'p11'), (20, 2, 'p20'), (30, 3, 'p30')" >/dev/null
export PGOPTIONS="-c search_path=app"

q -c "SELECT rowbranch.enable('owners')" >/dev/null
check "a plain table with ON DELETE CASCADE: a referenced row cannot be deleted" "$(code main -c "DELETE FROM owners WHERE id = 3")" "23503"
check "a plain table with ON DELETE CASCADE: an unreferenced row can" \
  "$(on main -c "DELETE FROM owners WHERE id = 4" -c "SELECT count(*) FROM owners")" "3"
q -c "SELECT rowbranch.enable('pets')" -c "SELECT rowbranch.create_branch('f')" >/dev/null

check "command tag of a delete that cascades" "$(tag main "DELETE FROM owners WHERE id = 1")" "DELETE 1"
check "pets left on main" "$(on main -c "SELECT string_agg(id::text, ' ' ORDER BY id) FROM pets")" "20 30"
check "the referencing table's trigger runs as its owner, under the writer's search path" \
  "$(on main -c "SELECT string_agg(who || '/' || path || '/' || pet, ' ' ORDER BY pet) FROM seen")" \
  "rb_cascade_owner/app/10 rb_cascade_owner/app/11"
check "on f, f still sees the pets main deleted" "$(on f -c "SELECT string_agg(id::text, ' ' ORDER BY id) FROM pets")" "10 11 20 30"
check "on f, a cascade under another search path" \
  "$(on f -c "SET search_path = app, public" -c "DELETE FROM owners WHERE id = 2 RETURNING id" -c "SELECT path FROM seen WHERE pet = 20")" \
  "2
app, public"
check "diff of f lists the cascaded delete" "$(q -c "SELECT string_agg(tbl::text || (pk ->> 'id') || op, ' ' ORDER BY tbl::text, pk ->> 'id') FROM rowbranch.diff('f')")" \
  "owners2delete pets20delete"
check "main keeps the pet f's cascade deleted" "$(on main -c "SELECT count(*) FROM pets WHERE id = 20")" "1"
check "a cascade rolled back leaves the rows" \
  "$(on f -c "BEGIN" -c "DELETE FROM owners WHERE id = 3" -c "ROLLBACK" -c "SELECT count(*) FROM pets WHERE id = 30")" "1"
q -c "SELECT rowbranch.drop_branch('f')" >/dev/null

q -c "CREATE TABLE nodes (id int PRIMARY KEY, up int REFERENCES nodes ON DELETE CASCADE)" \
  -c "INSERT INTO nodes VALUES (1, NULL), (2, 1), (3, 2), (4, 1), (5, NULL)" \
  -c "SELECT rowbranch.enable('nodes')" -c "SELECT rowbranch.create_branch('t')" >/dev/null
check "self reference: a delete on t cascades down the tree" \
  "$(on t -c "DELETE FROM nodes WHERE id = 1" -c "SELECT string_agg(id::text, ' ' ORDER BY id) FROM nodes")" "5"
check "self reference: main keeps the tree" "$(on main -c "SELECT count(*) FROM nodes")" "5"
q -c "SELECT rowbranch.drop_branch('t')" >/dev/null

q -c "CREATE TABLE ma (a int, b int, note text, PRIMARY KEY (a, b))" \
  -c "CREATE TABLE mb (id int PRIMARY KEY, a int, b int, FOREIGN KEY (a, b) REFERENCES ma ON DELETE CASCADE)" \
  -c "CREATE TABLE mc (id int PRIMARY KEY, mb_id int REFERENCES mb)" \
  -c "CREATE FUNCTION touch() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN RETURN NULL; END \$\$" \
  -c "CREATE TRIGGER touch AFTER DELETE ON ma FOR EACH STATEMENT EXECUTE FUNCTION touch()" \
  -c "INSERT INTO ma VALUES (1, 1, 'x'), (1, 2, 'y'), (2, 1, 'z')" \
  -c "INSERT INTO mb VALUES (100, 1, 1), (101, 1, 2), (102, 2, 1), (103, 1, NULL)" -c "INSERT INTO mc VALUES (1000, 102)" \
  -c "SELECT rowbranch.enable('ma')" -c "SELECT rowbranch.enable('mb')" -c "SELECT rowbranch.enable('mc')" \
  -c "SELECT rowbranch.create_branch('m')" >/dev/null
check "two columns, a parent with a statement trigger: the cascade keeps a row with a NULL" \
  "$(on m -c "DELETE FROM ma WHERE a = 1" -c "SELECT string_agg(id::text, ' ' ORDER BY id) FROM mb")" "102 103"
check "a cascade that meets a NO ACTION key fails the statement" "$(code m -c "DELETE FROM ma WHERE a = 2")" "23503"
check "and leaves the parent row" "$(on m -c "SELECT count(*) FROM ma")" "1"
check "merge applies the diff and cascades nothing" "$(q -c "SELECT rowbranch.merge('m')")" "4"
check "main after the merge" "$(on main -c "SELECT string_agg(id::text, ' ' ORDER BY id) FROM mb")" "102 103"

q -c "CREATE TABLE da (id int PRIMARY KEY)" \
  -c "CREATE TABLE db (id int PRIMARY KEY, da_id int REFERENCES da ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED)" \
  -c "INSERT INTO da VALUES (1), (2)" -c "INSERT INTO db VALUES (10, 1), (20, 2)" -c "SELECT rowbranch.drop_branch('m')" \
  -c "SELECT rowbranch.enable('da')" -c "SELECT rowbranch.enable('db')" -c "SELECT rowbranch.create_branch('d')" >/dev/null
check "DEFERRABLE INITIALLY DEFERRED: the cascade still runs at the end of the statement" \
  "$(on d -c "BEGIN" -c "DELETE FROM da WHERE id = 1" -c "SELECT string_agg(id::text, ' ' ORDER BY id) FROM db" -c "COMMIT")" "20"
check "DEFERRABLE INITIALLY DEFERRED: a missing referenced row waits for COMMIT" \
  "$(on d -c "BEGIN" -c "INSERT INTO db VALUES (30, 9)" -c "SELECT count(*) FROM db" -c "ROLLBACK")" "2"
check "DEFERRABLE INITIALLY DEFERRED: where it raises 23503" "$(code d -c "BEGIN" -c "INSERT INTO db VALUES (30, 9)" -c "COMMIT")" "23503"
check "DEFERRABLE INITIALLY DEFERRED: main keeps both rows" "$(on main -c "SELECT count(*) FROM db")" "2"

q -c "SELECT rowbranch.drop_branch('d')" -c "CREATE TABLE sa (id int PRIMARY KEY)" \
  -c "CREATE TABLE sb (id int PRIMARY KEY, sa_id int REFERENCES sa ON DELETE SET NULL ON UPDATE CASCADE)" \
  -c "INSERT INTO sa VALUES (1), (2), (3)" -c "INSERT INTO sb VALUES (10, 1), (20, 2), (30, 3)" -c "SELECT rowbranch.enable('sa')" >/dev/null
check "a plain table with ON DELETE SET NULL: a referenced row cannot be deleted" "$(code main -c "DELETE FROM sa WHERE id = 1")" "23503"
check "a plain table with ON UPDATE CASCADE: a referenced key cannot change" "$(code main -c "UPDATE sa SET id = 9 WHERE id = 1")" "23503"
q -c "SELECT rowbranch.enable('sb')" -c "SELECT rowbranch.create_branch('s')" >/dev/null
check "ON UPDATE CASCADE: keys moved onto keys that other rows leave" \
  "$(on s -c "UPDATE sa SET id = id + 1" -c "SELECT string_agg(id || ':' || sa_id, ' ' ORDER BY id) FROM sb")" "10:2 20:3 30:4"

q -c "CREATE TABLE ta (id int PRIMARY KEY)" \
  -c "CREATE TABLE tb (id int PRIMARY KEY, ta_id int REFERENCES ta ON DELETE SET NULL ON UPDATE CASCADE DEFERRABLE INITIALLY DEFERRED)" \
  -c "INSERT INTO ta VALUES (1), (2)" -c "INSERT INTO tb VALUES (10, 1), (20, 2)" -c "SELECT rowbranch.drop_branch('s')" \
  -c "SELECT rowbranch.enable('ta')" -c "SELECT rowbranch.enable('tb')" -c "SELECT rowbranch.create_branch('t')" >/dev/null
check "DEFERRABLE INITIALLY DEFERRED: SET NULL and ON UPDATE CASCADE act at the end of the statement" \
  "$(on t -c "BEGIN" -c "DELETE FROM ta WHERE id = 1" -c "UPDATE ta SET id = 5 WHERE id = 2" \
     -c "SELECT string_agg(id || ':' || coalesce(ta_id::text, '-'), ' ' ORDER BY id) FROM tb" -c "COMMIT")" "10:- 20:5"

q -c "CREATE TABLE ua (a int, b int, PRIMARY KEY (a, b))" \
  -c "CREATE TABLE ub (id int PRIMARY KEY, a int DEFAULT 9, b int DEFAULT 9, FOREIGN KEY (a, b) REFERENCES ua ON DELETE SET DEFAULT ON UPDATE CASCADE)" \
  -c "INSERT INTO ua VALUES (1, 1), (1, 2), (9, 9)" -c "INSERT INTO ub VALUES (100, 1, 1), (101, 1, 2), (102, NULL, 2)" \
  -c "SELECT rowbranch.drop_branch('t')" -c "SELECT rowbranch.enable('ua')" -c "SELECT rowbranch.enable('ub')" \
  -c "SELECT rowbranch.create_branch('u')" >/dev/null
check "two columns: ON UPDATE CASCADE keeps a row with a NULL" \
  "$(on u -c "UPDATE ua SET b = 3 WHERE b = 2" -c "SELECT string_agg(id || ':' || coalesce(a::text, '-') || ',' || b, ' ' ORDER BY id) FROM ub")" \
  "100:1,1 101:1,3 102:-,2"
check "two columns, a delete through RETURNING WITH: ON DELETE SET DEFAULT" \
  "$(on u -c "DELETE FROM ua WHERE a = 1 AND b = 1 RETURNING WITH (OLD AS o) o.b" \
     -c "SELECT string_agg(id || ':' || a || ',' || b, ' ' ORDER BY id) FROM ub WHERE a IS NOT NULL")" "1
100:9,9 101:1,3"
check "SET DEFAULT that leaves a row referencing the deleted key raises 23503" "$(code u -c "DELETE FROM ua WHERE a = 9")" "23503"

left() { on "$1" -c "SELECT string_agg(id::text, ' ' ORDER BY id) FROM $2"; }
pairs() { on "$1" -c "SELECT string_agg(id || ':' || coalesce(a::text, '-'), ' ' ORDER BY id) FROM $2"; }
q -c "SELECT rowbranch.drop_branch('u')" \
  -c "CREATE TABLE wa (id int PRIMARY KEY)" -c "INSERT INTO wa SELECT generate_series(1, 9)" \
  -c "CREATE TABLE wk (id int PRIMARY KEY, a int REFERENCES wa)" -c "INSERT INTO wk VALUES (10, 1), (20, 2), (21, 2), (40, 4), (50, 5), (60, 6)" \
  -c "CREATE TABLE wn (id int PRIMARY KEY, a int REFERENCES wa ON DELETE SET NULL)" -c "INSERT INTO wn VALUES (30, 3), (31, 3)" \
  -c "CREATE TABLE wc (id int PRIMARY KEY, a int REFERENCES wa ON DELETE CASCADE)" -c "INSERT INTO wc VALUES (70, 7), (71, 7), (80, 8), (81, 8)" \
  -c "CREATE TABLE wg (id int PRIMARY KEY, c int REFERENCES wc)" -c "INSERT INTO wg VALUES (710, 71)" \
  -c "CREATE TABLE wo (id int PRIMARY KEY)" -c "INSERT INTO wo VALUES (1), (2), (3)" -c "CREATE TABLE ws (id int PRIMARY KEY, a int REFERENCES wa)" \
  -c "INSERT INTO ws VALUES (1, 9), (2, 9), (101, 9), (102, 9)" -c "CREATE TABLE wlog (branch text, line text)" \
  -c "CREATE FUNCTION seen_by() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN
        INSERT INTO wlog SELECT current_setting('rowbranch.branch'), string_agg(a::text, ' ' ORDER BY a) FROM wk; RETURN NULL; END \$\$" \
  -c "CREATE TRIGGER seen AFTER DELETE ON wo FOR EACH STATEMENT EXECUTE FUNCTION seen_by()" \
  -c "CREATE FUNCTION let_go() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN
        UPDATE ws SET a = NULL WHERE id = OLD.id + 100; RETURN OLD; END \$\$" \
  -c "CREATE TRIGGER let_go BEFORE DELETE ON ws FOR EACH ROW EXECUTE FUNCTION let_go()" \
  -c "CREATE FUNCTION gone_rows() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN
        INSERT INTO wlog SELECT current_setting('rowbranch.branch'), string_agg(id::text, ' ' ORDER BY id) FROM gone; RETURN NULL; END \$\$" \
  -c "CREATE TRIGGER gone AFTER DELETE ON ws REFERENCING OLD TABLE AS gone FOR EACH STATEMENT EXECUTE FUNCTION gone_rows()" \
  -c "CREATE FUNCTION note_write() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN INSERT INTO wlog VALUES ('none', '9'); RETURN NULL; END \$\$" \
  -c "CREATE TABLE wt (id int PRIMARY KEY, a int REFERENCES wa)" -c "INSERT INTO wt VALUES (1, 9)" \
  -c "CREATE TRIGGER noted BEFORE INSERT OR DELETE ON wt FOR EACH STATEMENT EXECUTE FUNCTION note_write()" \
  -c "CREATE TABLE wx (id int PRIMARY KEY)" \
  -c "CREATE FUNCTION two_parts() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN
        WITH d AS (DELETE FROM wt WHERE id = -NEW.id) DELETE FROM wo WHERE id = -NEW.id; RETURN NEW; END \$\$" \
  -c "CREATE TRIGGER two_parts BEFORE INSERT ON wx FOR EACH ROW EXECUTE FUNCTION two_parts()" \
  -c "CREATE TABLE wy (id int PRIMARY KEY)" -c "INSERT INTO wy VALUES (1)" \
  -c "CREATE FUNCTION copy_in() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN
        EXECUTE format('COPY (SELECT 500, NULL) TO %1\$L', current_setting('data_directory') || '/rb_cascade_copy');
        EXECUTE format('COPY wt FROM %1\$L', current_setting('data_directory') || '/rb_cascade_copy'); RETURN NULL; END \$\$" \
  -c "CREATE TRIGGER copy_in AFTER DELETE ON wy FOR EACH STATEMENT EXECUTE FUNCTION copy_in()" \
  -c "SELECT rowbranch.enable(t::regclass) FROM unnest(ARRAY['wa', 'wk', 'wn', 'wc', 'wg', 'wo', 'ws', 'wt', 'wx', 'wy']) t" -c "SELECT rowbranch.create_branch('u')" >/dev/null
for b in main u; do
  check "a WITH that deletes the referencing row, the referenced row in the statement ($b)" \
    "$(on $b -c "WITH d AS (DELETE FROM wk WHERE a = 1 RETURNING id) DELETE FROM wa WHERE id = 1 RETURNING id")/$(left $b wa)" "1/2 3 4 5 6 7 8 9"
  check "a WITH that deletes one of two referencing rows ($b)" "$(code $b -c "WITH d AS (DELETE FROM wk WHERE id = 20) DELETE FROM wa WHERE id = 2")" "23503"
  check "a WITH that deletes the referenced row of one of two rows the statement deletes ($b)" \
    "$(code $b -c "WITH p AS (DELETE FROM wa WHERE id = 2) DELETE FROM wk WHERE id = 20")" "23503"
  check "a WITH that deletes a row that the statement's action would change: it does not come back ($b)" \
    "$(on $b -c "WITH d AS (DELETE FROM wn WHERE id = 30 RETURNING id) DELETE FROM wa WHERE id = 3 RETURNING id")/$(pairs $b wn)" "3/31:-"
  check "both deletes in WITH, the referenced row's first ($b)" \
    "$(on $b -c "WITH p AS (DELETE FROM wa WHERE id = 4), k AS (DELETE FROM wk WHERE a = 4) SELECT 'done'")/$(pairs $b wk)" "done/20:2 21:2 50:5 60:6"
  check "a WITH that inserts the referenced row of the statement's row ($b)" \
    "$(on $b -c "WITH i AS (INSERT INTO wa VALUES (90)) INSERT INTO wk VALUES (900, 90) RETURNING id")/$(left $b wa)" "900/2 5 6 7 8 9 90"
  check "a WITH that points the referencing rows elsewhere while the statement moves the key ($b)" \
    "$(on $b -c "WITH u AS (UPDATE wk SET a = 91 WHERE a = 5) UPDATE wa SET id = 91 WHERE id = 5 RETURNING id")/$(pairs $b wk)" "91/20:2 21:2 50:91 60:6 900:90"
  check "a cascade to a table the WITH writes too runs that table's own checks ($b)" \
    "$(code $b -c "WITH d AS (DELETE FROM wc WHERE id = 70) DELETE FROM wa WHERE id = 7")" "23503"
  check "a trigger of the statement's table sees what the WITH wrote ($b)" \
    "$(on $b -c "WITH d AS (DELETE FROM wk WHERE a = 2) DELETE FROM wo WHERE id = 1" -c "SELECT line FROM wlog WHERE branch = '$b'")" "6 90 91"
  check "a row trigger that writes the WITH's own table leaves the statement's old rows together ($b)" \
    "$(on $b -c "DELETE FROM wlog" -c "WITH d AS (DELETE FROM ws WHERE id IN (1, 2)) DELETE FROM wo WHERE id = 2" \
       -c "SELECT string_agg(line, '/') FROM wlog WHERE line !~ '9'")/$(pairs $b ws)" "1 2/101:- 102:-"
  check "two parts that write one table, a statement trigger's write between them ($b)" \
    "$(on $b -c "WITH d AS (DELETE FROM wt WHERE id = 1), i AS (INSERT INTO wt VALUES (3, 2)) DELETE FROM wk WHERE a = 6 RETURNING id")/$(pairs $b wt)" "60/3:2"
  check "a COPY that a trigger runs into the WITH's own table keeps its row ($b)" \
    "$(on $b -c "WITH d AS (DELETE FROM wt WHERE id = 3) DELETE FROM wy WHERE id = 1 RETURNING id")/$(pairs $b wt)" "1/500:-"
  check "a trigger's statement of two parts leaves the rows of the statement that fired it ($b)" \
    "$(on $b -c "INSERT INTO wx VALUES (1), (2)")$(left $b wx)" "1 2"
done
check "a cascade on main to a table the WITH writes too leaves the branch its rows" \
  "$(on main -c "WITH d AS (DELETE FROM wc WHERE id = 80) DELETE FROM wa WHERE id = 8")$(left main wc)/$(left u wc)" "70 71/70 71 80 81"

q -c "SELECT rowbranch.drop_branch('u')" \
  -c "CREATE TABLE teams (id int PRIMARY KEY, code int NOT NULL UNIQUE)" \
  -c "CREATE TABLE members (id int PRIMARY KEY, team_id int REFERENCES teams ON DELETE CASCADE, team_code int REFERENCES teams (code))" \
  -c "INSERT INTO teams SELECT k, k * 10 FROM generate_series(1, 6) k" \
  -c "INSERT INTO members VALUES (10, 1, 10), (20, 2, 20), (30, 3, 40)" \
  -c "CREATE FUNCTION tidy() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN
        DELETE FROM members WHERE team_code NOT IN (SELECT code FROM teams); RETURN NULL; END \$\$" \
  -c "CREATE TRIGGER tidy AFTER DELETE ON teams FOR EACH STATEMENT EXECUTE FUNCTION tidy()" >/dev/null
q -c "SET ROLE rb_cascade_owner" \
  -c "CREATE FUNCTION is_owner() RETURNS boolean LANGUAGE plpgsql AS \$\$ BEGIN RETURN current_user = 'rb_cascade_owner'; END \$\$" \
  -c "CREATE DOMAIN card_id AS int CHECK (is_owner())" >/dev/null
for kind in "n:" "d:DEFERRABLE" "r:ON DELETE RESTRICT"; do
  x=${kind%%:*}
  q -c "SET ROLE rb_cascade_owner" -c "CREATE TABLE tenants_$x (id int PRIMARY KEY)" \
    -c "CREATE TABLE users_$x (id int PRIMARY KEY, tenant_id int REFERENCES tenants_$x ON DELETE CASCADE)" \
    -c "CREATE TABLE cards_$x (id card_id PRIMARY KEY, user_id int REFERENCES users_$x ON DELETE CASCADE)" \
    -c "CREATE TABLE posts_$x (id int PRIMARY KEY, tenant_id int REFERENCES tenants_$x ON DELETE CASCADE,
          card int CONSTRAINT \"by %s's_$x\" REFERENCES cards_$x ${kind#*:})" \
    -c "INSERT INTO tenants_$x VALUES (1), (2), (3)" -c "INSERT INTO users_$x VALUES (10, 1), (20, 2), (30, 3)" \
    -c "INSERT INTO cards_$x VALUES (10, 10), (20, 20), (30, 30)" \
    -c "INSERT INTO posts_$x VALUES (100, 1, 10), (200, 2, 20), (300, 1, 30)" \
    -c "GRANT SELECT, DELETE ON tenants_$x TO rb_cascade_writer" >/dev/null
done
for kind in "n:NO ACTION" "r:RESTRICT"; do
  x=${kind%%:*}
  q -c "CREATE TABLE zones_$x (id int PRIMARY KEY)" \
    -c "CREATE TABLE desks_$x (id int PRIMARY KEY, a int REFERENCES zones_$x ON UPDATE CASCADE,
          b int REFERENCES zones_$x ON UPDATE CASCADE, UNIQUE (a, b))" \
    -c "CREATE TABLE lamps_$x (id int PRIMARY KEY, a int, b int, FOREIGN KEY (a, b) REFERENCES desks_$x (a, b) ON UPDATE ${kind#*:})" \
    -c "INSERT INTO zones_$x VALUES (2), (3)" -c "INSERT INTO desks_$x VALUES (1, 2, 2), (2, 3, 3)" -c "INSERT INTO lamps_$x VALUES (1, 2, 2)" >/dev/null
done
for when in before after; do
  q -c "CREATE TABLE halls_$when (id int PRIMARY KEY, code int UNIQUE)" -c "CREATE TABLE seats_$when (id int PRIMARY KEY, hall_id int, hall_code int)" \
    -c "INSERT INTO halls_$when VALUES (1, 10), (2, 20)" -c "INSERT INTO seats_$when VALUES (100, 1, 10)" >/dev/null
  keys=(-c "ALTER TABLE seats_$when ADD CONSTRAINT z_code FOREIGN KEY (hall_code) REFERENCES halls_$when (code)"
        -c "ALTER TABLE seats_$when ADD CONSTRAINT a_id FOREIGN KEY (hall_id) REFERENCES halls_$when ON DELETE CASCADE")
  enables=(-c "SELECT rowbranch.enable('halls_$when')" -c "SELECT rowbranch.enable('seats_$when')")
  if [ $when = before ]; then q "${keys[@]}" "${enables[@]}"; else q "${enables[@]}" "${keys[@]}"; fi >/dev/null
done
q -c "GRANT USAGE ON SCHEMA app TO rb_cascade_writer" -c "SET ROLE rb_cascade_owner" -c "CREATE TABLE caught (what text)" \
  -c "CREATE FUNCTION poke() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN
        DELETE FROM users_n WHERE id = 20;
        RETURN OLD;
      EXCEPTION WHEN foreign_key_violation THEN
        INSERT INTO caught VALUES (SQLERRM);
        RETURN OLD;
      END \$\$" \
  -c "CREATE TRIGGER poke BEFORE DELETE ON users_n FOR EACH ROW WHEN (OLD.id = 10) EXECUTE FUNCTION poke()" -c "RESET ROLE" \
  -c "SELECT rowbranch.enable(t::regclass) FROM unnest(ARRAY['teams', 'members', 'zones_n', 'desks_n', 'lamps_n', 'zones_r', 'desks_r', 'lamps_r']) t" \
  -c "SELECT rowbranch.enable((t || '_' || x)::regclass) FROM unnest(ARRAY['tenants', 'users', 'cards', 'posts']) t, unnest(ARRAY['n', 'd', 'r']) x" \
  -c "SELECT rowbranch.create_branch('b')" >/dev/null

check "a key without an action beside a cascade: a row the cascade removes does not count" \
  "$(on b -c "DELETE FROM teams WHERE id = 1 RETURNING id")/$(left b members)" "1/20 30"
check "a key without an action beside a cascade: a row that is left does, also when a statement trigger would remove it" \
  "$(code main -c "DELETE FROM teams WHERE id = 4")" "23503"
check "a key without an action beside a cascade: the branch's own and inherited rows in one delete" \
  "$(on b -c "INSERT INTO teams VALUES (7, 70)" -c "INSERT INTO members VALUES (60, 6, 70)" -c "DELETE FROM teams WHERE id IN (6, 7)")$(left b members)" "20 30"
for when in before after; do
  check "a key without an action made before the cascading one is checked before the cascade, as on a table (keys made $when enable)" \
    "$(code b -c "DELETE FROM halls_$when WHERE id = 1")" "23503"
  on b -c "INSERT INTO halls_$when VALUES (3, 30)" -c "INSERT INTO seats_$when VALUES (300, 3, 30)" >/dev/null
  check "the same for a row of the branch's own deleted with an inherited one (keys made $when enable)" \
    "$(code b -c "DELETE FROM halls_$when WHERE id IN (2, 3)")" "23503"
done
for x in n d r; do
  check "two cascades and a key between their rows ($x): a row the second one removes does not count, as a role with rights on the first table" \
    "$(on b -c "SET ROLE rb_cascade_writer" -c "DELETE FROM tenants_$x WHERE id = 2 RETURNING id")/$(left b "users_$x")/$(left b "posts_$x")" "2/10 30/100 300"
  on b -c "SET ROLE rb_cascade_owner" -c "INSERT INTO tenants_$x VALUES (4), (5)" -c "INSERT INTO users_$x VALUES (40, 4), (50, 5)" \
    -c "INSERT INTO cards_$x VALUES (40, 40), (50, 50)" -c "INSERT INTO posts_$x VALUES (400, 4, 40), (500, 5, 50)" >/dev/null
  for left in 400 500; do
    check "two cascades and a key between their rows ($x): a row that is left does, beside one that is removed ($left)" \
      "$(code b -c "BEGIN" -c "UPDATE posts_$x SET tenant_id = 1 WHERE id = $left" -c "DELETE FROM tenants_$x WHERE id IN (4, 5)")" "$([ $x = r ] && echo 23001 || echo 23503)"
  done
done
check "two cascades and a key between their rows: the error names the key" \
  "$(on b -c "DELETE FROM tenants_n WHERE id = 3" | head -2)" \
  "ERROR:  update or delete on table \"cards_n\" violates foreign key constraint \"by %s's_n\" on table \"posts_n\"
DETAIL:  Key (id)=(30) is still referenced from table \"posts_n\"."
check "two cascades and a deferred key between their rows: checked at COMMIT" \
  "$(on b -c "BEGIN" -c "SET CONSTRAINTS ALL DEFERRED" -c "DELETE FROM tenants_d WHERE id = 3" -c "DELETE FROM posts_d WHERE id = 300" -c "COMMIT")$(left b users_d)" "10 40 50"
check "a delete that a trigger runs inside a cascade is refused at once" \
  "$(on main -c "DELETE FROM tenants_n WHERE id = 1")$(left main users_n)/$(q -c "SELECT count(*) FROM caught")" "20 30/1"
check "a key that one action takes away and a later one brings back: NO ACTION" \
  "$(on b -c "UPDATE zones_n SET id = id - 1" -c "SELECT a || ',' || b FROM desks_n ORDER BY id")" "1,1
2,2"
check "a key that one action takes away and a later one brings back: RESTRICT" "$(code b -c "UPDATE zones_r SET id = id - 1")" "23001"

q -c "SELECT rowbranch.drop_branch('b')" -c "CREATE TABLE trees (id int PRIMARY KEY, up int REFERENCES trees ON DELETE CASCADE, n int)" \
  -c "INSERT INTO trees VALUES (1, NULL, 0), (2, 1, 0), (3, 2, 0), (4, 3, 0), (5, NULL, 0), (6, 5, 0), (7, NULL, 0)" \
  -c "CREATE TABLE marks (id int PRIMARY KEY, tree int REFERENCES trees)" -c "INSERT INTO marks VALUES (1, 4)" \
  -c "CREATE TABLE ran (what text, who name)" -c "GRANT INSERT ON ran TO PUBLIC" \
  -c "CREATE FUNCTION ran(what text) RETURNS boolean LANGUAGE plpgsql AS \$\$ BEGIN INSERT INTO app.ran VALUES (what, current_user); RETURN true; END \$\$" \
  -c "SET ROLE rb_cascade_owner" \
  -c "CREATE TABLE codes (id int PRIMARY KEY, code text UNIQUE)" -c "INSERT INTO codes SELECT k, 'c' || k FROM generate_series(1, 9) k" \
  -c "CREATE TABLE coded (id int PRIMARY KEY, code_id int REFERENCES codes)" -c "INSERT INTO coded VALUES (1, 1)" \
  -c "CREATE FUNCTION run_code() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = app AS \$\$ BEGIN
        IF NEW.code LIKE '% %' THEN EXECUTE NEW.code; NEW.code := 'ran' || NEW.id; END IF;
        RETURN NEW;
      END \$\$" \
  -c "CREATE TRIGGER run BEFORE INSERT ON codes FOR EACH ROW EXECUTE FUNCTION run_code()" -c "GRANT ALL ON codes TO rb_cascade_writer" -c "RESET ROLE" \
  -c "SELECT rowbranch.enable(t::regclass) FROM unnest(ARRAY['trees', 'marks', 'codes', 'coded']) t" \
  -c "SELECT rowbranch.create_branch('m')" >/dev/null
delete_one="MERGE INTO trees t USING (VALUES (1), (7)) v(k) ON t.id = v.k WHEN MATCHED AND v.k = 1 THEN DELETE WHEN MATCHED THEN UPDATE SET n = 5"
for branch in main m; do
  check "MERGE that deletes and updates: a row a deeper level of its cascade removes is still referenced ($branch)" \
    "$(code $branch -c "$delete_one")/$(left $branch trees)" "23503/1 2 3 4 5 6 7"
  check "MERGE that deletes and inserts: the same ($branch)" \
    "$(code $branch -c "MERGE INTO trees t USING (VALUES (1), (9)) v(k) ON t.id = v.k WHEN MATCHED THEN DELETE WHEN NOT MATCHED THEN INSERT VALUES (v.k, NULL, 1)")/$(left $branch trees)" \
    "23503/1 2 3 4 5 6 7"
done
on m -c "DELETE FROM marks" >/dev/null
check "MERGE that deletes and updates: its cascade removes every level when nothing references them" \
  "$(tag m "$delete_one")/$(left m trees)/$(on m -c "SELECT n FROM trees WHERE id = 7")/$(left main trees)" "MERGE 2/5 6 7/5/1 2 3 4 5 6 7"
for branch in main m; do
  check "a trigger that deletes a referenced row of the table its statement inserts into ($branch)" \
    "$(code $branch -c "INSERT INTO codes VALUES (11, 'DELETE FROM codes WHERE id = 1')")" "23503"
  check "a trigger that deletes another row of that table ($branch)" \
    "$(tag $branch "INSERT INTO codes VALUES (12, 'DELETE FROM codes WHERE id = 2')")/$(left $branch codes)" "INSERT 0 1/1 3 4 5 6 7 8 9 12"
  check "a SECURITY DEFINER trigger's write of that table runs as the function's owner ($branch)" \
    "$(on $branch -c "SET ROLE rb_cascade_writer" -c "INSERT INTO codes VALUES (18, 'DELETE FROM codes WHERE id = 5 AND app.ran(''where'')')" -c "RESET ROLE" \
         -c "SELECT DISTINCT who FROM ran" -c "TRUNCATE ran")" "rb_cascade_owner"
done
check "a trigger that gives a row of that table a unique value the branch inherits" \
  "$(code m -c "INSERT INTO codes VALUES (13, 'UPDATE codes SET code = ''c3'' WHERE id = 4')")" "23505"
check "a trigger whose upsert into that table takes such a value" \
  "$(code m -c "INSERT INTO codes VALUES (14, 'INSERT INTO codes VALUES (15, ''c6'') ON CONFLICT (id) DO NOTHING')")" "23505"
check "a trigger whose upsert inside WITH takes such a value" \
  "$(code m -c "INSERT INTO codes VALUES (16, 'WITH u AS (INSERT INTO codes VALUES (17, ''c7'') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT count(*) FROM u')")" "23505"

q -c "SELECT rowbranch.drop_branch('m')" \
  -c "CREATE FUNCTION fold(a bigint, b bigint) RETURNS int LANGUAGE sql IMMUTABLE STRICT AS 'SELECT btint8cmp(abs(a), abs(b))'" >/dev/null
for types in "int, int" "int, bigint" "bigint, bigint"; do
  q -c "CREATE FUNCTION fold($types) RETURNS int LANGUAGE sql IMMUTABLE STRICT AS 'SELECT app.fold(\$1::bigint, \$2::bigint)'" >/dev/null
  for op in "lt <<< <" "le <<= <=" "eq === =" "ge >>= >=" "gt >>> >"; do
    read -r name folded plain <<<"$op"
    q -c "CREATE FUNCTION fold_$name($types) RETURNS boolean LANGUAGE sql IMMUTABLE STRICT AS 'SELECT app.fold(\$1::bigint, \$2::bigint) $plain 0'" \
      -c "CREATE OPERATOR $folded (LEFTARG = ${types%%,*}, RIGHTARG = ${types##*, }, FUNCTION = fold_$name)" >/dev/null
  done
done
q -c "CREATE FUNCTION never(bigint, int) RETURNS boolean LANGUAGE sql IMMUTABLE STRICT AS 'SELECT false'" \
  -c "CREATE OPERATOR === (LEFTARG = bigint, RIGHTARG = int, FUNCTION = never)" \
  -c "CREATE OPERATOR FAMILY folds USING btree" \
  -c "CREATE OPERATOR CLASS fold_int FOR TYPE int USING btree FAMILY folds AS OPERATOR 1 <<<, OPERATOR 2 <<=, OPERATOR 3 ===, OPERATOR 4 >>=, OPERATOR 5 >>>, FUNCTION 1 fold(int, int)" \
  -c "CREATE OPERATOR CLASS fold_bigint FOR TYPE bigint USING btree FAMILY folds AS OPERATOR 1 <<<, OPERATOR 2 <<=, OPERATOR 3 ===, OPERATOR 4 >>=, OPERATOR 5 >>>, FUNCTION 1 fold(bigint, bigint)" \
  -c "ALTER OPERATOR FAMILY folds USING btree ADD OPERATOR 1 <<< (int, bigint), OPERATOR 2 <<= (int, bigint), OPERATOR 3 === (int, bigint), OPERATOR 4 >>= (int, bigint), OPERATOR 5 >>> (int, bigint), FUNCTION 1 (int, bigint) fold(int, bigint)" \
  -c "CREATE TABLE boxes (id int PRIMARY KEY, a int NOT NULL, b int NOT NULL, c text NOT NULL, \"Day\" date NOT NULL, n numeric UNIQUE, UNIQUE (a, c, \"Day\"))" \
  -c "CREATE UNIQUE INDEX boxes_folded ON boxes (b fold_int)" \
  -c "INSERT INTO boxes SELECT k, k, k, 'a' || chr(39) || ' {,\"' || k, date '2026-01-01' + k, k FROM generate_series(1, 4) k" \
  -c "CREATE TABLE wide (id int PRIMARY KEY, box bigint REFERENCES boxes ON DELETE CASCADE)" \
  -c "CREATE TABLE fine (id int PRIMARY KEY, n int REFERENCES boxes (n) ON DELETE SET NULL)" \
  -c "CREATE TABLE \"Dated\" (id int PRIMARY KEY, a smallint, \"C\" text, d date, FOREIGN KEY (a, \"C\", d) REFERENCES boxes (a, c, \"Day\") ON DELETE CASCADE)" \
  -c "CREATE TABLE folded (id int PRIMARY KEY, b bigint REFERENCES boxes (b) ON DELETE CASCADE)" \
  -c "CREATE TABLE mixed_boxes (id int PRIMARY KEY, a int NOT NULL, b int NOT NULL)" -c "CREATE UNIQUE INDEX ON mixed_boxes (a, b fold_int)" \
  -c "INSERT INTO mixed_boxes VALUES (1, 1, 1), (2, -1, 1), (3, 2, -2), (4, 2, 3)" \
  -c "CREATE TABLE mixed (id int PRIMARY KEY, a int, b int, FOREIGN KEY (a, b) REFERENCES mixed_boxes (a, b) ON DELETE CASCADE)" \
  -c "INSERT INTO wide SELECT k, (k + 1) / 2 FROM generate_series(1, 8) k" -c "INSERT INTO wide VALUES (9, NULL)" \
  -c "INSERT INTO fine SELECT k, k FROM generate_series(1, 4) k" \
  -c "INSERT INTO \"Dated\" SELECT id, a, c, \"Day\" FROM boxes" -c "INSERT INTO \"Dated\" VALUES (9, 1, NULL, '2026-01-02'), (10, NULL, 'x', NULL)" \
  -c "INSERT INTO folded SELECT k, -k FROM generate_series(1, 4) k" -c "INSERT INTO mixed VALUES (1, 1, -1), (2, -1, 1), (3, 2, 2), (4, 2, -3), (5, 1, NULL)" \
  -c "SELECT rowbranch.enable(t::regclass) FROM unnest(ARRAY['boxes', 'wide', 'fine', '\"Dated\"', 'folded', 'mixed_boxes', 'mixed']) t" \
  -c "SELECT rowbranch.create_branch('k')" >/dev/null
check "keys with two kinds of equality operator, and with two types and an operator of its own" \
  "$(q -c "SELECT string_agg(k.pf_ops::text, ' ' ORDER BY e.user_rel::text) FROM rowbranch.foreign_keys k JOIN rowbranch.enabled e ON e.data_rel = k.child
             WHERE e.user_rel IN ('folded'::regclass, 'mixed'::regclass)")" "{OPERATOR(app.===)} {OPERATOR(pg_catalog.=),OPERATOR(app.===)}"
on k -c "UPDATE wide SET box = box WHERE id < 5" -c "UPDATE \"Dated\" SET a = a" -c "UPDATE mixed SET a = a" >/dev/null
for branch in k main; do
  check "keys of other types and of several columns, two rows in one delete ($branch)" \
    "$(tag $branch "DELETE FROM boxes WHERE id IN (1, 3)")/$(left $branch wide)/$(left $branch '"Dated"')/$(left $branch folded)/$(on $branch -c "SELECT string_agg(coalesce(n::text, '-'), ' ' ORDER BY id) FROM fine")" \
    "DELETE 2/3 4 7 8 9/2 4 9 10/2 4/- 2 - 4"
  check "a key with two kinds of equality operator ($branch)" \
    "$(tag $branch "DELETE FROM mixed_boxes WHERE id IN (1, 3)")/$(left $branch mixed)" "DELETE 2/2 4 5"
done

q -c "SELECT rowbranch.drop_branch('k')" -c "CREATE TABLE crates (id int PRIMARY KEY)" -c "INSERT INTO crates SELECT generate_series(1, 4000)" \
  -c "CREATE TABLE jars (id int PRIMARY KEY, crate bigint REFERENCES crates ON DELETE CASCADE, n int)" -c "CREATE INDEX ON jars (crate)" \
  -c "INSERT INTO jars SELECT k, (k + 1) / 2, 0 FROM generate_series(1, 8000) k" \
  -c "SELECT rowbranch.enable('crates')" -c "SELECT rowbranch.enable('jars')" -c "SELECT rowbranch.create_branch('c')" >/dev/null
on c -c "UPDATE jars SET n = 1" >/dev/null
for branch in main c; do
  check "a cascade over 4,000 keys whose rows are in the writer's own layer ends within five seconds ($branch)" \
    "$(on $branch -c "SET statement_timeout = '5s'" -c "DELETE FROM crates" -c "SELECT count(*) FROM jars")" "0"
done

exit $status
