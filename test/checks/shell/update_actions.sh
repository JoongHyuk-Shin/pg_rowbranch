#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_update_actions" -c "DROP DATABASE IF EXISTS rb_update_actions_copy" \
  -c "CREATE DATABASE rb_update_actions" -c "CREATE DATABASE rb_update_actions_copy" >/dev/null
export PGDATABASE=rb_update_actions
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
refs="SELECT string_agg(t || id || ':' || coalesce(a::text, 'null') || coalesce('/' || b, ''), ' ' ORDER BY t, id) FROM (
        SELECT 'm' t, id, team_id a, NULL::int b FROM members UNION ALL SELECT 'b', id, team_id, NULL FROM badges
        UNION ALL SELECT 'c', id, team_id, zone FROM cards) r"

q -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE TABLE teams (id int PRIMARY KEY, zone int NOT NULL DEFAULT 1, UNIQUE (id, zone))" \
  -c "CREATE TABLE members (id int PRIMARY KEY, team_id int REFERENCES teams ON UPDATE SET NULL ON DELETE SET NULL)" \
  -c "CREATE TABLE badges (id int PRIMARY KEY, team_id int DEFAULT 9 REFERENCES teams ON UPDATE SET DEFAULT)" \
  -c "CREATE TABLE cards (id int PRIMARY KEY, team_id int, zone int, FOREIGN KEY (team_id, zone) REFERENCES teams (id, zone) ON DELETE SET NULL (team_id))" \
  -c "INSERT INTO teams (id) VALUES (1), (2), (3), (4), (9)" \
  -c "INSERT INTO members VALUES (10, 1), (20, 2)" -c "INSERT INTO badges VALUES (100, 1), (300, 3)" \
  -c "INSERT INTO cards VALUES (1000, 2, 1), (1001, 4, 1)" \
  -c "CREATE TABLE seen (what text)" \
  -c "CREATE FUNCTION note() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN INSERT INTO seen VALUES (TG_ARGV[0]); RETURN NULL; END \$\$" \
  -c "CREATE TRIGGER cards_team AFTER UPDATE OF team_id ON cards FOR EACH ROW EXECUTE FUNCTION note('team_id')" \
  -c "CREATE TRIGGER cards_zone AFTER UPDATE OF zone ON cards FOR EACH ROW EXECUTE FUNCTION note('zone')" >/dev/null
q -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['teams', 'members', 'badges', 'cards']) t" >/dev/null
check "enable() takes keys with ON UPDATE SET NULL, ON UPDATE SET DEFAULT and ON DELETE SET NULL with a column list" \
  "$(q -c "SELECT count(*) FROM rowbranch.enabled")" "4"
q -c "SELECT rowbranch.create_branch('f')" -c "SELECT rowbranch.create_branch('g')" >/dev/null

check "on f, a key change sets members to NULL and badges to their default" \
  "$(on f -c "UPDATE teams SET id = 11 WHERE id = 1" -c "$refs")" "b100:9 b300:3 c1000:2/1 c1001:4/1 m10:null m20:2"
check "on f, a delete sets only the listed column of cards" \
  "$(on f -c "DELETE FROM teams WHERE id = 2" -c "$refs")" "b100:9 b300:3 c1000:null/1 c1001:4/1 m10:null m20:null"
check "that change is an UPDATE OF the listed column only" "$(q -c "SELECT string_agg(what, ' ') FROM seen")" "team_id"
check "main keeps its references" "$(on main -c "$refs")" "b100:1 b300:3 c1000:2/1 c1001:4/1 m10:1 m20:2"
check "diff of f lists the rows the actions changed as updates" \
  "$(q -c "SELECT string_agg(tbl::text || (pk ->> 'id') || op, ' ' ORDER BY tbl::text, pk ->> 'id') FROM rowbranch.diff('f') WHERE tbl <> 'teams'::regclass")" \
  "badges100update cards1000update members10update members20update"
check "on g, ON UPDATE SET DEFAULT to a row g does not see fails" \
  "$(code g -c "UPDATE teams SET id = 99 WHERE id = 9" -c "UPDATE teams SET id = 33 WHERE id = 3")" "23503"
check "and changes nothing" "$(on g -c "SELECT string_agg(id::text, ' ' ORDER BY id) FROM teams" -c "SELECT team_id FROM badges WHERE id = 300")" \
  "1 2 3 4 99
3"

q -c "INSERT INTO members VALUES (12, 1)" >/dev/null
check "merge runs no action: a member main added for the team f moved refuses the merge" "$(code main -c "SELECT rowbranch.merge('f')")" "23503"
q -c "DELETE FROM members WHERE id = 12" >/dev/null
check "merge of f once main no longer references the old key" "$(on main -c "SELECT rowbranch.merge('f')" -c "$refs")" \
  "7
b100:9 b300:3 c1000:null/1 c1001:4/1 m10:null m20:null"

q -c "INSERT INTO teams (id) VALUES (8)" -c "INSERT INTO badges VALUES (900, 9)" -c "SELECT rowbranch.create_branch('s')" >/dev/null
check "on s, ON UPDATE SET DEFAULT onto the old key, which another row of the statement takes" \
  "$(on s -c "UPDATE teams SET id = CASE id WHEN 9 THEN 90 ELSE 9 END WHERE id IN (8, 9)" \
       -c "SELECT string_agg(id || ':' || team_id, ' ' ORDER BY id) FROM badges")" "100:9 300:3 900:9"

pg_dump -d rb_update_actions 2>/dev/null | q -d rb_update_actions_copy -f - >/dev/null
q -d rb_update_actions_copy -c "SELECT rowbranch.create_branch('h')" >/dev/null
check "a restored copy keeps the column list" \
  "$(q -d rb_update_actions_copy -c "SET rowbranch.branch = 'h'" -c "DELETE FROM teams WHERE id = 4" \
       -c "SELECT team_id IS NULL, zone FROM cards WHERE id = 1001")" "t|1"

psql -X -q -d postgres -c "DROP DATABASE rb_update_actions" -c "DROP DATABASE rb_update_actions_copy" >/dev/null
exit $status
