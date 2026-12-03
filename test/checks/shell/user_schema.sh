#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_user_schema" -c "DROP ROLE IF EXISTS rb_us_eve" \
  -c "CREATE DATABASE rb_user_schema" -c "CREATE ROLE rb_us_eve"
export PGDATABASE=rb_user_schema
q() { psql -X -q -At -v VERBOSITY=sqlstate "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }

owner=$(q -c "SELECT quote_ident(current_user)")
schema() { echo "CREATE SCHEMA $1; CREATE TABLE $1.src (a text); INSERT INTO $1.src VALUES ('$2');
CREATE FUNCTION $1.pick() RETURNS text LANGUAGE sql AS \$\$ SELECT '$2' \$\$; GRANT SELECT ON $1.src TO rb_us_eve;"; }
table="CREATE TABLE public.{t} (id int PRIMARY KEY, code int UNIQUE, tag text);
INSERT INTO public.{t} VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');
CREATE VIEW public.{t}_v AS SELECT id, code, tag FROM public.{t};
GRANT SELECT, INSERT, UPDATE, DELETE ON public.{t}, public.{t}_v TO rb_us_eve;"
setup -c "CREATE EXTENSION pg_rowbranch" -c "$(schema rb_us_eve eve)" -c "$(schema "$owner" owner)" -c "$(schema rb_us_hidden hidden)" \
  -c "GRANT USAGE ON SCHEMA rb_us_eve, $owner TO rb_us_eve" \
  -c "${table//\{t\}/us_shop}" -c "${table//\{t\}/us_main}" -c "${table//\{t\}/us_f}" \
  -c "SELECT rowbranch.enable('public.us_shop')" -c "SELECT rowbranch.create_branch('f')"

eve='SET ROLE rb_us_eve; SET search_path = "$user", public; '
twin() { local branch=$1 statement=$2 plain=us_main; [ "$branch" = f ] && plain=us_f
  check "${statement//\{t\}/us_shop} on $branch" "$(on "$branch" -c "${statement//\{t\}/us_shop}")" "$(q -c "${statement//\{t\}/$plain}")"; }

twin main "$eve INSERT INTO public.{t} SELECT 9, 90, a FROM src ON CONFLICT (code) DO NOTHING RETURNING tag"
twin main "$eve INSERT INTO public.{t} SELECT 1, 11, a FROM src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING tag"
twin main "$eve INSERT INTO public.{t} VALUES (12, 120, pick()) ON CONFLICT (code) DO NOTHING RETURNING tag"
twin main "$eve INSERT INTO public.{t}_v SELECT 13, 130, a FROM src ON CONFLICT (code) DO NOTHING RETURNING tag"
twin main "$eve UPDATE public.{t} SET tag = (SELECT a FROM src) || '!' WHERE id = 3 RETURNING tag"
twin main "$eve MERGE INTO public.{t} m USING (SELECT a FROM src) s ON m.id = 9 WHEN MATCHED THEN UPDATE SET tag = s.a || '?' RETURNING m.tag"
twin main "$eve WITH w AS (INSERT INTO public.{t} SELECT 20, 200, a FROM src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING tag) SELECT tag FROM w"
twin main "$eve WITH w AS (UPDATE public.{t} SET tag = (SELECT a FROM src) || '+' WHERE id = 20 RETURNING tag) SELECT tag FROM w"
twin main "SET ROLE rb_us_eve; SET search_path = rb_us_hidden, \"\$user\", public; UPDATE public.{t} SET tag = pick() WHERE id = 12 RETURNING tag"
twin main "SET ROLE rb_us_eve; SET search_path = rb_us_hidden, \"\$user\", public; INSERT INTO public.{t} SELECT 21, 210, a FROM src ON CONFLICT (id) DO UPDATE SET tag = pick() RETURNING tag"
twin main "$eve CREATE TEMP TABLE src AS SELECT 'temp'::text AS a; UPDATE public.{t} SET tag = (SELECT a FROM src) WHERE id = 1 RETURNING tag"
twin main "SET ROLE rb_us_eve; SET search_path = \"\$user\", public, pg_temp; CREATE TEMP TABLE src AS SELECT 'temp'::text AS a; INSERT INTO public.{t} SELECT 1, 11, a FROM src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag || '#' RETURNING tag"
twin main "SET search_path = \"\$user\", public; PREPARE p AS INSERT INTO public.{t} SELECT 30, 300, a FROM src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING tag; EXECUTE p; SET ROLE rb_us_eve; EXECUTE p"
twin main "SET search_path = \"\$user\", public; PREPARE p AS UPDATE public.{t} SET tag = (SELECT a FROM src) || '*' WHERE id = 30 RETURNING tag; EXECUTE p; SET ROLE rb_us_eve; EXECUTE p"
twin f "$eve INSERT INTO public.{t} SELECT 1009, 10090, a FROM src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING tag"
twin f "$eve INSERT INTO public.{t} VALUES (2, 21, 'x') ON CONFLICT (id) DO UPDATE SET tag = pick() RETURNING tag"
twin f "$eve INSERT INTO public.{t}_v SELECT 1013, 10130, a FROM src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING tag"
twin f "$eve UPDATE public.{t} SET tag = (SELECT a FROM src) || '!' WHERE id = 1009 RETURNING tag"
twin f "$eve DELETE FROM public.{t} WHERE id = 1013 AND tag = (SELECT a FROM src) RETURNING id"
twin f "SET ROLE rb_us_eve; SET search_path = rb_us_hidden, \"\$user\", public; INSERT INTO public.{t} VALUES (2, 22, 'y') ON CONFLICT (id) DO UPDATE SET tag = pick() || '%' RETURNING tag"
twin f "$eve MERGE INTO public.{t} m USING (SELECT a FROM src) s ON m.id = 2 WHEN MATCHED THEN UPDATE SET tag = s.a || '?' RETURNING m.tag"

check "rows of the enabled table on main equal the plain table's" \
  "$(q -c "SELECT id, code, tag FROM us_shop ORDER BY id")" "$(q -c "SELECT id, code, tag FROM us_main ORDER BY id")"
check "rows written on f equal the plain table's" \
  "$(on f -c "SELECT id, code, tag FROM us_shop WHERE id = 2 OR id > 1000 ORDER BY id")" \
  "$(q -c "SELECT id, code, tag FROM us_f WHERE id = 2 OR id > 1000 ORDER BY id")"
exit $status
