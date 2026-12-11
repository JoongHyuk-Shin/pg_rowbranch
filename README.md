# pg_rowbranch

pg_rowbranch adds branches to the rows of ordinary PostgreSQL tables. After `rowbranch.enable('accounts')`, the table keeps its name and its existing rows, which become the rows of branch `main`. A session picks a branch with `SET rowbranch.branch = 'feature'`, and from then on plain `SELECT`, `INSERT`, `UPDATE` and `DELETE` on `accounts` read and write that branch's rows only. `rowbranch.diff` lists the rows a branch changed, `rowbranch.merge` applies those changes to the branch it was made from, and a merge that would overwrite a change made there in the meantime is refused, with `rowbranch.conflicts` listing the rows row by row. Creating a branch copies no rows, and several branches exist side by side in one database, so an application can try changes on real data without a copy of the database and without changing its SQL.

pg_rowbranch is written for PostgreSQL 18; its releases are listed in [CHANGELOG.md](CHANGELOG.md). What an enabled table does differently from a plain table, and what is left out, is listed under [Not supported](#not-supported).

## Installation

pg_rowbranch needs PostgreSQL 18 with its server headers (on Debian and Ubuntu, the `postgresql-server-dev-18` package). It is built with PGXS, so `make` uses the `pg_config` found on `PATH`, or the one that `PG_CONFIG` names:

```sh
git clone https://github.com/JoongHyuk-Shin/pg_rowbranch.git
cd pg_rowbranch
make PG_CONFIG=/path/to/postgresql-18/bin/pg_config
make PG_CONFIG=/path/to/postgresql-18/bin/pg_config install
```

The extension must be loaded when the server starts. Add this line, which is also in `rowbranch.conf`, to `postgresql.conf` and restart the server:

```
shared_preload_libraries = 'pg_rowbranch'
```

Then, in each database that should have branches:

```sql
CREATE EXTENSION pg_rowbranch;
```

The extension's functions and its storage live in schema `rowbranch`. Without the `shared_preload_libraries` setting, `CREATE EXTENSION` and the reads and writes of enabled tables fail with an error that names `shared_preload_libraries`, and change nothing.

## Walkthrough

This runs as a superuser in a new database in which `CREATE EXTENSION pg_rowbranch` ran. Run the blocks in order, each as its own session with `psql -X -q -A -t -v VERBOSITY=sqlstate -d <database> < block`; the block after each one is what it prints (an error shows as its SQLSTATE only, and empty lines are left out). Since a session starts on `main`, a block that works on a branch sets `rowbranch.branch` itself.

Make a table as you would without the extension, enable it, and create two branches from `main`.

```sql
CREATE TABLE accounts (id int PRIMARY KEY, owner text, balance int);
INSERT INTO accounts VALUES (1, 'ana', 100), (2, 'ben', 50), (3, 'cy', 75);
SELECT rowbranch.enable('accounts');
SELECT rowbranch.create_branch('feature');
SELECT rowbranch.create_branch('hotfix');
SELECT name, parent FROM rowbranch.branches() ORDER BY name;
```

```text
feature|main
hotfix|main
main|
```

On `feature`, the same table name takes ordinary SQL: a session reads and writes the rows of the branch it is on.

```sql
SET rowbranch.branch = 'feature';
UPDATE accounts SET balance = balance - 10 WHERE id = 1;
INSERT INTO accounts VALUES (4, 'dee', 20);
SELECT * FROM accounts ORDER BY id;
```

```text
1|ana|90
2|ben|50
3|cy|75
4|dee|20
```

A session on `main` does not see those writes. `rowbranch.diff` compares the branch with its source, one row per key that the branch changed, with the row before and after as JSON.

```sql
SELECT * FROM accounts ORDER BY id;
SELECT tbl, pk, op, old_row, new_row FROM rowbranch.diff('feature') ORDER BY pk;
```

```text
1|ana|100
2|ben|50
3|cy|75
accounts|{"id": 1}|update|{"id": 1, "owner": "ana", "balance": 100}|{"id": 1, "owner": "ana", "balance": 90}
accounts|{"id": 4}|insert||{"id": 4, "owner": "dee", "balance": 20}
```

The second branch is independent of the first: a write on `hotfix` is not seen on `feature`. `rowbranch.merge` applies a branch's changes to its source, here `main`, and returns the number of rows it applied.

```sql
SET rowbranch.branch = 'hotfix';
UPDATE accounts SET owner = 'Ben' WHERE id = 2;
SET rowbranch.branch = 'feature';
SELECT owner FROM accounts WHERE id = 2;
RESET rowbranch.branch;
SELECT rowbranch.merge('hotfix');
SELECT * FROM accounts ORDER BY id;
```

```text
ben
1
1|ana|100
2|Ben|50
3|cy|75
```

Now `main` changes row 1 too, which `feature` changed already. Merging `feature` would overwrite that change, so the merge is refused with `RB409` and changes nothing.

```sql
UPDATE accounts SET balance = balance + 5 WHERE id = 1;
SELECT rowbranch.merge('feature');
SELECT * FROM accounts ORDER BY id;
```

```text
ERROR:  RB409
1|ana|105
2|Ben|50
3|cy|75
```

`rowbranch.conflicts` reports the refusal row by row: the key, the row when the branch was created, the row on the branch and the row on its source.

```sql
SELECT tbl, pk, base_row, branch_row, parent_row FROM rowbranch.conflicts('feature');
```

```text
accounts|{"id": 1}|{"id": 1, "owner": "ana", "balance": 100}|{"id": 1, "owner": "ana", "balance": 90}|{"id": 1, "owner": "ana", "balance": 105}
```

A row that both sides hold with the same values is not a conflict. Keep both changes by writing 95 on both sides, and the merge goes through: it applies the rows `feature` changed, and `main` now has them.

```sql
SET rowbranch.branch = 'feature';
UPDATE accounts SET balance = 95 WHERE id = 1;
RESET rowbranch.branch;
UPDATE accounts SET balance = 95 WHERE id = 1;
SELECT count(*) FROM rowbranch.conflicts('feature');
SELECT rowbranch.merge('feature');
SELECT * FROM accounts ORDER BY id;
```

```text
0
2
1|ana|95
2|Ben|50
3|cy|75
4|dee|20
```

A branch that is no longer needed is dropped with its rows.

```sql
SELECT rowbranch.drop_branch('hotfix');
SELECT name, parent FROM rowbranch.branches() ORDER BY name;
```

```text
feature|main
main|
```

## Reference

### Setting

| Setting | Description |
|---|---|
| `rowbranch.branch` | The branch whose rows the session reads and writes. Empty, the default, means `main`. Any role may set it. Reads and writes of an enabled table on a branch that does not exist raise `RB404`. |

### Functions

All functions are in schema `rowbranch`.

| Function | Returns | Description |
|---|---|---|
| `enable(tbl regclass)` | `void` | Makes a plain table an enabled table. The table keeps its name, and its rows become the rows of `main`. The table needs a primary key, and `main` must be the only branch (`RB400` otherwise). [Not supported](#not-supported) lists the tables it refuses. |
| `disable(tbl regclass)` | `void` | Makes an enabled table a plain table again, holding the rows of `main`, with its constraints, indexes, triggers, comments and grants. `main` must be the only branch (`RB400` otherwise). |
| `create_branch(branch text, source text DEFAULT 'main')` | `void` | Creates branch `branch` from the current rows of branch `source`. No rows are copied. `RB400` for an empty or `NULL` name or a name that exists, `RB404` for a `source` that does not exist. |
| `drop_branch(branch text)` | `void` | Drops a branch and its rows. `RB400` for `main` and for a branch that other branches were made from, `RB404` for a branch that does not exist. |
| `branches()` | `TABLE (name text, parent text)` | Lists the branches and the branch each was made from; the `parent` of `main` is `NULL`. |
| `diff(branch text)` | `TABLE (tbl regclass, pk jsonb, op text, old_row jsonb, new_row jsonb)` | One row for each key of each enabled table that the branch changed since it was made or last merged: `op` is `insert`, `update` or `delete`, and `old_row` and `new_row` are the row before and after as JSON. `RB400` for `main`. |
| `conflicts(branch text)` | `TABLE (tbl regclass, pk jsonb, base_row jsonb, branch_row jsonb, parent_row jsonb)` | The rows that make `merge(branch)` fail: keys that both the branch and its parent changed to different values, with the row when the branch was made, the row on the branch and the row on the parent. A row that both sides hold with the same values is not a conflict. `RB400` for `main`. |
| `merge(branch text)` | `bigint` | Applies the branch's inserts, updates and deletes to the branch it was made from, returns the number of rows applied, and then resets the branch to the rows of that branch. When `conflicts(branch)` is not empty it raises `RB409` and changes nothing. `RB400` for `main`. |

### Error codes

| SQLSTATE | Meaning |
|---|---|
| `RB400` | The call is not allowed in the current state, for example `enable()` of a table it does not support or while a branch other than `main` exists. |
| `RB404` | The named branch does not exist. |
| `RB409` | `merge()` refused because the branch and its parent changed the same rows differently; `conflicts()` lists them. |

### Privileges

Without a grant only a superuser may call the branch functions. To let a role call them, the owner of an enabled table included:

```sql
GRANT USAGE ON SCHEMA rowbranch TO dev;
GRANT EXECUTE ON FUNCTION rowbranch.create_branch(text, text), rowbranch.merge(text), rowbranch.drop_branch(text),
  rowbranch.diff(text), rowbranch.conflicts(text), rowbranch.branches() TO dev;
```

`diff` and `conflicts` then refuse rows of a table the role may not read and leave out rows its row-level security policies hide. `merge` raises `42501` unless the role's own `INSERT`, `UPDATE` and `DELETE` could make the branch's changes on the parent, its policies included. `drop_branch` raises `42501` unless the role has `DELETE` on every enabled table of which the branch holds changed rows and, where row-level security applies, its `DELETE` policies reach every row the branch inserted or updated there. `create_branch` asks nothing more.

With `USAGE` on schema `rowbranch` and `EXECUTE` on `rowbranch.enable(regclass)`, a role may also enable a table it owns, and then add triggers and `CHECK` constraints to it (`42501` for a table it does not own). `disable()` takes the same roles as `enable()`. Once no table is enabled, `DROP EXTENSION pg_rowbranch` leaves the tables in place.

### Statements that need the preloaded library

These need `shared_preload_libraries = 'pg_rowbranch'`: `INSERT ... ON CONFLICT`, `TRUNCATE`, `COPY ... TO`, `COPY ... FROM` without a column list, `CREATE INDEX`, `DROP INDEX`, `COMMENT ON INDEX` and `ALTER INDEX` of an enabled table's index, `CREATE TABLE ... (LIKE <enabled table>)`, an `UPDATE` or `DELETE` that waits for another session's write to the same row (to apply to the committed row), `SELECT ... FOR UPDATE` and the other row locks on an enabled table, the `428C9` refusals of explicit values on a table with generated or `GENERATED ALWAYS` identity columns, `ALTER TABLE ... ALTER COLUMN ... ADD GENERATED`, `SET GENERATED`, `RESTART`, `SET INCREMENT BY` and `DROP IDENTITY`, and `pg_get_serial_sequence` of an identity column.

## Not supported

What follows is what an enabled table answers differently from a plain table, and what the first release leaves out. Where one session shows it, the entry has a script and, after it, what the script prints when it runs as a superuser in a new database in which `CREATE EXTENSION pg_rowbranch` ran, with `psql -X -q -A -t -v VERBOSITY=sqlstate -d <database> < script`. An error shows as its SQLSTATE only, and empty lines are left out. The same script without its `rowbranch.enable()` and `rowbranch.disable()` calls is the plain table's case.

### Tables that `rowbranch.enable()` does not take

`enable()` raises `RB400` and leaves the table as it was for a partitioned table, a partition, a temporary table, a table without a primary key, a typed table (made with `CREATE TABLE ... OF` or `ALTER TABLE ... OF`; after `ALTER TABLE ... NOT OF` it can be enabled), a table that inherits from another table or has inheritance children, and a table with a column named `rb_branch`, `rb_seq`, `rb_dead`, `rb_until`, `rb_old`, `rb_new`, `rb_was` or `rb_parent`. Such a table stays a plain table and works as one.

```sql
CREATE TABLE partitioned (id int PRIMARY KEY, v text) PARTITION BY RANGE (id);
CREATE TABLE a_partition PARTITION OF partitioned FOR VALUES FROM (0) TO (100);
CREATE TEMPORARY TABLE temporary_items (id int PRIMARY KEY, v text);
CREATE TABLE no_key (v text);
CREATE TYPE pair AS (id int, v text);
CREATE TABLE typed OF pair (PRIMARY KEY (id));
CREATE TABLE made_typed (id int PRIMARY KEY, v text);
ALTER TABLE made_typed OF pair;
CREATE TABLE base (id int PRIMARY KEY, v text);
CREATE TABLE heir (PRIMARY KEY (id)) INHERITS (base);
CREATE TABLE named (id int PRIMARY KEY, rb_branch text);
SELECT rowbranch.enable('partitioned');
SELECT rowbranch.enable('a_partition');
SELECT rowbranch.enable('temporary_items');
SELECT rowbranch.enable('no_key');
SELECT rowbranch.enable('typed');
SELECT rowbranch.enable('made_typed');
SELECT rowbranch.enable('base');
SELECT rowbranch.enable('heir');
SELECT rowbranch.enable('named');
```

```text
ERROR:  RB400
ERROR:  RB400
ERROR:  RB400
ERROR:  RB400
ERROR:  RB400
ERROR:  RB400
ERROR:  RB400
ERROR:  RB400
ERROR:  RB400
```

`enable()` also raises `RB400` for a table that something else refers to in a way the extension cannot carry over: a materialized view, a rule, a function with a SQL-standard body (`BEGIN ATOMIC`), a policy on another table, a view that reads a system column such as `ctid`, another session's temporary view, a column of another table whose type is the table's row type (or an array, domain, range or composite type over it), a foreign key that is `NOT ENFORCED` or `PERIOD`, and a foreign key that comes from a partitioned table or a partition. It also refuses a table with an exclusion constraint `USING spgist` whose operator only a user-made `spgist` operator class has.

```sql
CREATE TABLE in_matview (id int PRIMARY KEY, v text);
CREATE MATERIALIZED VIEW counted AS SELECT count(*) FROM in_matview;
CREATE TABLE in_rule (id int PRIMARY KEY, v text);
CREATE TABLE log (id int);
CREATE RULE log_rule AS ON INSERT TO log DO ALSO DELETE FROM in_rule WHERE id = NEW.id;
CREATE TABLE in_function (id int PRIMARY KEY, v text);
CREATE FUNCTION counted_rows() RETURNS bigint LANGUAGE sql BEGIN ATOMIC SELECT count(*) FROM in_function; END;
CREATE TABLE in_policy (id int PRIMARY KEY, v text);
CREATE TABLE other (id int);
CREATE POLICY listed ON other USING (id IN (SELECT id FROM in_policy));
CREATE TABLE in_view (id int PRIMARY KEY, v text);
CREATE VIEW positions AS SELECT ctid, id FROM in_view;
CREATE TABLE as_type (id int PRIMARY KEY, v text);
CREATE TABLE holder (id int, item as_type);
CREATE TABLE unenforced (id int PRIMARY KEY, v text);
CREATE TABLE refers_unenforced (id int PRIMARY KEY, uid int REFERENCES unenforced NOT ENFORCED);
CREATE TABLE from_partitioned (id int PRIMARY KEY, v text);
CREATE TABLE refers_partitioned (id int, fid int REFERENCES from_partitioned) PARTITION BY RANGE (id);
SELECT rowbranch.enable('in_matview');
SELECT rowbranch.enable('in_rule');
SELECT rowbranch.enable('in_function');
SELECT rowbranch.enable('in_policy');
SELECT rowbranch.enable('in_view');
SELECT rowbranch.enable('as_type');
SELECT rowbranch.enable('unenforced');
SELECT rowbranch.enable('from_partitioned');
```

```text
ERROR:  RB400
ERROR:  RB400
ERROR:  RB400
ERROR:  RB400
ERROR:  RB400
ERROR:  RB400
ERROR:  RB400
ERROR:  RB400
```

A table cannot be enabled while a branch other than `main` exists (`RB400`): enable every table first, then make branches.

```sql
CREATE TABLE t (id int PRIMARY KEY, v text);
CREATE TABLE u (id int PRIMARY KEY, v text);
SELECT rowbranch.enable('t');
SELECT rowbranch.create_branch('feature');
SELECT rowbranch.enable('u');
```

```text
ERROR:  RB400
```

### Keys `WITHOUT OVERLAPS`

`enable()` raises `RB400` and leaves the table as it was for a table with a primary key or unique constraint `WITHOUT OVERLAPS`. Such a table stays a plain table, and its key holds.

```sql
CREATE TABLE booking (room int4range, during daterange, PRIMARY KEY (room, during WITHOUT OVERLAPS));
CREATE TABLE slot (id int PRIMARY KEY, room int4range, during daterange, UNIQUE (room, during WITHOUT OVERLAPS));
SELECT rowbranch.enable('booking');
SELECT rowbranch.enable('slot');
```

```text
ERROR:  RB400
ERROR:  RB400
```

On an enabled table, `ALTER TABLE ... ADD CONSTRAINT` with a primary key or unique constraint `WITHOUT OVERLAPS` raises `0A000`, on `main` and on every branch. A plain table adds the key.

```sql
CREATE TABLE stay (id int PRIMARY KEY, room int4range, during daterange);
SELECT rowbranch.enable('stay');
ALTER TABLE stay ADD CONSTRAINT stay_room_during UNIQUE (room, during WITHOUT OVERLAPS);
```

```text
ERROR:  0A000
```

### Statements an enabled table refuses

`UPDATE` and `DELETE ... WHERE CURRENT OF` a cursor raise `0A000` on `main` and on every branch, whatever the cursor (also where a plain table raises `24000` or `34000`). A plain table updates the row the cursor is on.

```sql
CREATE TABLE t (id int PRIMARY KEY, v text);
INSERT INTO t VALUES (1, 'a'), (2, 'b');
SELECT rowbranch.enable('t');
BEGIN;
DECLARE c CURSOR FOR SELECT * FROM t FOR UPDATE;
FETCH c;
UPDATE t SET v = 'x' WHERE CURRENT OF c;
```

```text
1|a
ERROR:  0A000
```

`TABLESAMPLE` on an enabled table raises `0A000`; a plain table returns the sampled rows.

```sql
CREATE TABLE t (id int PRIMARY KEY, v text);
INSERT INTO t VALUES (1, 'a'), (2, 'b');
SELECT rowbranch.enable('t');
SELECT count(*) FROM t TABLESAMPLE SYSTEM (100);
```

```text
ERROR:  0A000
```

The system columns `ctid`, `xmin`, `xmax` and `tableoid` do not exist on an enabled table (`42703`).

```sql
CREATE TABLE t (id int PRIMARY KEY, v text);
INSERT INTO t VALUES (1, 'a'), (2, 'b');
SELECT rowbranch.enable('t');
SELECT ctid FROM t WHERE id = 1;
SELECT xmin, xmax FROM t WHERE id = 1;
SELECT tableoid::regclass FROM t WHERE id = 1;
```

```text
ERROR:  42703
ERROR:  42703
ERROR:  42703
```

An enabled table cannot become a parent or a child in inheritance or partitioning: `CREATE TABLE ... INHERITS (<enabled table>)`, `ALTER TABLE <enabled table> INHERIT <table>` and `ALTER TABLE <partitioned table> ATTACH PARTITION <enabled table>` raise `42809`. A plain table accepts each.

```sql
CREATE TABLE t1 (id int PRIMARY KEY, v text);
CREATE TABLE t2 (id int PRIMARY KEY, v text);
CREATE TABLE t3 (id int PRIMARY KEY, v text);
CREATE TABLE base (id int, v text);
CREATE TABLE parent (id int PRIMARY KEY, v text) PARTITION BY RANGE (id);
SELECT rowbranch.enable('t1');
SELECT rowbranch.enable('t2');
SELECT rowbranch.enable('t3');
CREATE TABLE child () INHERITS (t1);
ALTER TABLE t2 INHERIT base;
ALTER TABLE parent ATTACH PARTITION t3 FOR VALUES FROM (0) TO (100);
```

```text
ERROR:  42809
ERROR:  42809
ERROR:  42809
```

Logical replication does not see an enabled table: `CREATE PUBLICATION ... FOR TABLE <enabled table>` raises `22023`, and a publication `FOR ALL TABLES` leaves it out. A plain table is published (the `WARNING` is the server's own, for `wal_level` below `logical`).

```sql
CREATE TABLE t (id int PRIMARY KEY, v text);
SELECT rowbranch.enable('t');
CREATE PUBLICATION every_table FOR ALL TABLES;
SELECT count(*) FROM pg_publication_tables WHERE pubname = 'every_table' AND tablename = 't';
CREATE PUBLICATION only_t FOR TABLE t;
```

```text
WARNING:  55000
0
ERROR:  22023
```

`ALTER TABLE ... ADD COLUMN` with one of the eight names above raises `42701`, as a system column's name does on a plain table. A new column with `PRIMARY KEY` raises `0A000` (a plain table that has a primary key raises `42P16`), and dropping a primary key column raises `0A000` where a plain table drops the column and its key.

```sql
CREATE TABLE t (id int PRIMARY KEY, v text);
SELECT rowbranch.enable('t');
ALTER TABLE t ADD COLUMN rb_seq int;
ALTER TABLE t ADD COLUMN k int PRIMARY KEY;
ALTER TABLE t DROP COLUMN id;
```

```text
ERROR:  42701
ERROR:  0A000
ERROR:  0A000
```

For a foreign key from an enabled table to a plain table, `ALTER CONSTRAINT ... DEFERRABLE` and `ALTER CONSTRAINT ... NOT ENFORCED` raise `0A000`, and so does `TRUNCATE` of the plain table, also when the statement names the enabled table too or says `CASCADE`. A plain table changes the key, and truncates both tables.

```sql
CREATE TABLE p (id int PRIMARY KEY);
INSERT INTO p VALUES (1);
CREATE TABLE t (id int PRIMARY KEY, pid int REFERENCES p);
INSERT INTO t VALUES (1, 1);
SELECT rowbranch.enable('t');
ALTER TABLE t ALTER CONSTRAINT t_pid_fkey DEFERRABLE;
ALTER TABLE t ALTER CONSTRAINT t_pid_fkey NOT ENFORCED;
TRUNCATE p, t;
```

```text
ERROR:  0A000
ERROR:  0A000
ERROR:  0A000
```

`ON DELETE CASCADE`, `ON DELETE SET NULL` and `ON UPDATE CASCADE` of a foreign key from a plain table to an enabled table are not carried out: deleting or moving a referenced row raises `23503`, as `RESTRICT` would. A plain table deletes, nulls or moves the referencing rows. Between two enabled tables these actions work.

```sql
CREATE TABLE t (id int PRIMARY KEY, v text);
INSERT INTO t VALUES (1, 'a'), (2, 'b'), (3, 'c');
CREATE TABLE child_cascade (id int PRIMARY KEY, tid int REFERENCES t ON DELETE CASCADE);
CREATE TABLE child_null (id int PRIMARY KEY, tid int REFERENCES t ON DELETE SET NULL);
CREATE TABLE child_moves (id int PRIMARY KEY, tid int REFERENCES t ON UPDATE CASCADE);
INSERT INTO child_cascade VALUES (1, 1);
INSERT INTO child_null VALUES (1, 2);
INSERT INTO child_moves VALUES (1, 3);
SELECT rowbranch.enable('t');
UPDATE t SET id = 4 WHERE id = 3;
DELETE FROM t WHERE id = 2;
DELETE FROM t WHERE id = 1;
```

```text
ERROR:  23503
ERROR:  23503
ERROR:  23503
```

`ALTER TABLE <typed plain table> RENAME CONSTRAINT` of a foreign key from a typed plain table to an enabled table renames the key, where PostgreSQL refuses to rename a constraint of a typed table (`42809`). The key holds afterwards.

```sql
CREATE TABLE t (id int PRIMARY KEY, v text);
CREATE TYPE pair AS (id int, tid int);
CREATE TABLE c OF pair (PRIMARY KEY (id), tid WITH OPTIONS REFERENCES t);
SELECT rowbranch.enable('t');
ALTER TABLE c RENAME CONSTRAINT c_tid_fkey TO c_t_fkey;
INSERT INTO c VALUES (1, 99);
```

```text
ERROR:  23503
```

### Statements an enabled table accepts where a plain table refuses them

An `UPDATE` that gives two rows each other's primary key in one statement goes through, on `main` and on a branch, and the rows keep their keys swapped. A plain table checks a key that is not `DEFERRABLE` at each row it writes, and raises `23505`. An `UPDATE` that leaves two rows with one key raises `23505` on both.

```sql
CREATE TABLE t (id int PRIMARY KEY, v text);
INSERT INTO t VALUES (1, 'a'), (2, 'b');
SELECT rowbranch.enable('t');
UPDATE t SET id = 1;
UPDATE t SET id = 3 - id;
SELECT id, v FROM t ORDER BY id;
```

```text
ERROR:  23505
1|b
2|a
```

A `WITH` that deletes a row while the statement around it inserts a row with the same key stores the new row, on `main` and on a branch. A plain table raises `23505` and keeps the old row.

```sql
CREATE TABLE t (id int PRIMARY KEY, v text);
INSERT INTO t VALUES (1, 'a'), (2, 'b');
SELECT rowbranch.enable('t');
WITH gone AS (DELETE FROM t WHERE id = 1 RETURNING id) INSERT INTO t VALUES (1, 'z');
SELECT id, v FROM t ORDER BY id;
```

```text
1|z
2|b
```

`ALTER INDEX` with the name of an enabled table's index written with another database in front, as `nowhere.public.t_v_i`, acts on the index: `RENAME TO` renames it and `SET (...)` sets its options. A plain table raises `0A000`, since PostgreSQL does not take a name of another database.

```sql
CREATE TABLE t (id int PRIMARY KEY, v text);
INSERT INTO t VALUES (1, 'a'), (2, 'b');
CREATE INDEX t_v_i ON t (v);
SELECT rowbranch.enable('t');
ALTER INDEX nowhere.public.t_v_i RENAME TO t_v_j;
ALTER INDEX nowhere.public.t_v_j SET (fillfactor = 70);
SELECT reloptions FROM pg_class WHERE relname = 't_v_j';
SELECT 'renamed' FROM pg_class WHERE relname = 't_v_j';
```

```text
{fillfactor=70}
renamed
```

### A user's trigger and a foreign key check

When a `DELETE` removes a row of an enabled table that a row of another enabled table references, a user's `AFTER DELETE` row trigger on the first table runs before the foreign key is checked: below, the trigger's notice comes before `23503`. On a plain table the triggers of one event run in the order of their names, and the key's own triggers are named `RI_ConstraintTrigger_...`, so a trigger named `p_after` runs after the key check and the statement raises `23503` without running it (a trigger whose name sorts before `RI_`, as `A_after`, runs first on both).

```sql
CREATE TABLE p (id int PRIMARY KEY);
INSERT INTO p VALUES (1);
CREATE TABLE t (id int PRIMARY KEY, pid int REFERENCES p);
INSERT INTO t VALUES (1, 1);
CREATE FUNCTION say() RETURNS trigger LANGUAGE plpgsql AS $f$ BEGIN RAISE NOTICE 'after row'; RETURN NULL; END $f$;
CREATE TRIGGER p_after AFTER DELETE ON p FOR EACH ROW EXECUTE FUNCTION say();
SELECT rowbranch.enable('p');
SELECT rowbranch.enable('t');
DELETE FROM p WHERE id = 1;
```

```text
NOTICE:  00000
ERROR:  23503
```

### What the system says about an enabled table

An enabled table is a view over storage tables in schema `rowbranch`. The catalogs and `information_schema` show the view: `relkind` is `v`, `table_type` is `VIEW`, the table has no index of its own in `pg_index` and only its primary key in `pg_constraint`, and `ALTER TABLE ... SET UNLOGGED` changes the storage but not the view's `relpersistence`. A plain table shows `r`, `BASE TABLE`, its index and its constraints.

```sql
CREATE TABLE t (id int PRIMARY KEY, v text);
INSERT INTO t VALUES (1, 'a'), (2, 'b');
SELECT rowbranch.enable('t');
ALTER TABLE t SET UNLOGGED;
SELECT relpersistence FROM pg_class WHERE oid = 't'::regclass;
SELECT table_type FROM information_schema.tables WHERE table_name = 't';
SELECT conname FROM pg_constraint WHERE conrelid = 't'::regclass ORDER BY 1;
SELECT count(*) FROM pg_index WHERE indrelid = 't'::regclass;
SELECT relkind FROM pg_class WHERE oid = 't'::regclass;
```

```text
p
VIEW
t_pkey
0
v
```

`pg_relation_size`, `pg_table_size`, `pg_indexes_size` and `pg_total_relation_size` of an enabled table are 0; the rows are in the storage tables.

```sql
CREATE TABLE t (id int PRIMARY KEY, v text);
INSERT INTO t VALUES (1, 'a'), (2, 'b');
SELECT rowbranch.enable('t');
SELECT pg_total_relation_size('t') > 0, pg_indexes_size('t') > 0;
SELECT pg_relation_size('t') > 0;
```

```text
f|f
f
```

`EXPLAIN` of a statement on an enabled table shows the storage tables and the extension's conditions, not a scan of the table.

```sql
CREATE TABLE t (id int PRIMARY KEY, v text);
INSERT INTO t VALUES (1, 'a'), (2, 'b');
SELECT rowbranch.enable('t');
CREATE FUNCTION plan_of(query text) RETURNS SETOF text LANGUAGE plpgsql AS $$ BEGIN RETURN QUERY EXECUTE 'EXPLAIN (COSTS OFF) ' || query; END $$;
SELECT bool_or(line LIKE '% on t %' OR line LIKE '% on t') FROM plan_of('SELECT * FROM t WHERE id = 1') AS line;
```

```text
f
```

`information_schema.columns` says `YES` in `is_nullable` for every column of an enabled table, the primary key and `NOT NULL` columns included, and `pg_attribute` has `attnotnull` false for them. The table still refuses a null in those columns (`23502`). A plain table says `NO` and `true`.

```sql
CREATE TABLE t (id int PRIMARY KEY, v text NOT NULL);
INSERT INTO t VALUES (1, 'a'), (2, 'b');
SELECT rowbranch.enable('t');
INSERT INTO t VALUES (NULL, 'c');
INSERT INTO t VALUES (3, NULL);
SELECT attnotnull FROM pg_attribute WHERE attrelid = 't'::regclass AND attname = 'v';
SELECT is_nullable FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 't' AND column_name = 'v';
SELECT is_nullable FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 't' AND column_name = 'id';
```

```text
ERROR:  23502
ERROR:  23502
f
YES
YES
```

`pg_indexes` lists no index under an enabled table's schema and name. Its primary key's index and the indexes made on it, before or after `enable()`, are listed in schema `rowbranch` under their own names. A plain table lists them under its own schema and name.

```sql
CREATE TABLE t (id int PRIMARY KEY, v text);
INSERT INTO t VALUES (1, 'a'), (2, 'b');
SELECT rowbranch.enable('t');
CREATE INDEX t_v_i ON t (v);
SELECT schemaname, count(*) FROM pg_indexes WHERE indexname IN ('t_pkey', 't_v_i') GROUP BY schemaname;
SELECT count(*) FROM pg_indexes WHERE schemaname = 'public' AND tablename = 't';
```

```text
rowbranch|2
0
```

### An owner without `USAGE` on schema `rowbranch`

When a superuser enables a table whose owner has no `USAGE` on schema `rowbranch`, some statements that the owner may run on a plain table fail: `CREATE TRIGGER` on the table (`42501`), `REINDEX ... CONCURRENTLY` (`0A000`), `ALTER COLUMN ... SET EXPRESSION` (`42501`), and a `DELETE` from a plain table that the enabled table references by a key made before `enable()`, also of a row nothing references (`42501`). With `GRANT USAGE ON SCHEMA rowbranch TO <owner>` all four go through.

```sql
CREATE ROLE readme_owner;
CREATE TABLE p (id int PRIMARY KEY);
INSERT INTO p VALUES (1), (2);
CREATE TABLE t (id int PRIMARY KEY, pid int REFERENCES p, w int GENERATED ALWAYS AS (pid + 1) STORED);
INSERT INTO t VALUES (1, 1);
ALTER TABLE p OWNER TO readme_owner;
ALTER TABLE t OWNER TO readme_owner;
SELECT rowbranch.enable('t');
CREATE FUNCTION keep() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RETURN NEW; END $$;
SET ROLE readme_owner;
CREATE TRIGGER keep BEFORE INSERT ON t FOR EACH ROW EXECUTE FUNCTION keep();
REINDEX TABLE CONCURRENTLY t;
ALTER TABLE t ALTER COLUMN w SET EXPRESSION AS (pid + 2);
DELETE FROM p WHERE id = 2;
RESET ROLE;
DROP TABLE t;
DROP TABLE p;
DROP FUNCTION keep();
DROP ROLE readme_owner;
```

```text
ERROR:  42501
ERROR:  0A000
ERROR:  42501
ERROR:  42501
```

### Going back with `rowbranch.disable()`

`disable()` raises `RB400` and leaves the table enabled when a foreign key links it to another enabled table (either way), when a plain table references it, and when it references a plain table by a key made after `enable()` (a key to a plain table made before `enable()` stays). Drop the key, then `disable()` goes through. A plain table has nothing to give back.

```sql
CREATE TABLE p (id int PRIMARY KEY);
CREATE TABLE t (id int PRIMARY KEY, pid int, v text);
SELECT rowbranch.enable('t');
ALTER TABLE t ADD FOREIGN KEY (pid) REFERENCES p;
SELECT rowbranch.disable('t');
SELECT relkind FROM pg_class WHERE oid = 't'::regclass;
ALTER TABLE t DROP CONSTRAINT t_pid_fkey;
SELECT rowbranch.disable('t');
SELECT relkind FROM pg_class WHERE oid = 't'::regclass;
```

```text
ERROR:  RB400
v
r
```

```sql
CREATE TABLE p (id int PRIMARY KEY);
CREATE TABLE t (id int PRIMARY KEY, pid int REFERENCES p);
CREATE TABLE c (id int PRIMARY KEY, tid int REFERENCES t);
SELECT rowbranch.enable('p');
SELECT rowbranch.enable('t');
SELECT rowbranch.disable('p');
SELECT rowbranch.disable('t');
```

```text
ERROR:  RB400
ERROR:  RB400
```

A column of another table whose type is the enabled table's row type, made after `enable()`, makes `ALTER COLUMN ... TYPE` and `DROP COLUMN` of the enabled table and `disable()` raise `RB400` while it exists. A plain table refuses the type change with `0A000` and allows the `DROP COLUMN`.

```sql
CREATE TABLE t (id int PRIMARY KEY, v text);
SELECT rowbranch.enable('t');
CREATE TABLE holder (id int, item t);
ALTER TABLE t ALTER COLUMN v TYPE varchar;
ALTER TABLE t DROP COLUMN v;
SELECT rowbranch.disable('t');
```

```text
ERROR:  RB400
ERROR:  RB400
ERROR:  RB400
```

A table made `WITH (fillfactor = ...)` comes back from `enable()` and `disable()` without its fillfactor; set it again with `ALTER TABLE ... SET (fillfactor = ...)`. A fillfactor set after `enable()` comes back, and so do `autovacuum_enabled` and `toast_tuple_target` given at `CREATE TABLE`. After `disable()`, when one row breaks two unique or exclusion constraints, the error can name another constraint than on a table that was never enabled, since PostgreSQL checks them in another order.

```sql
CREATE TABLE t (id int PRIMARY KEY, v text) WITH (fillfactor = 50);
SELECT rowbranch.enable('t');
SELECT rowbranch.disable('t');
SELECT coalesce(reloptions::text, 'none') FROM pg_class WHERE oid = 't'::regclass;
```

```text
none
```

### A materialized view made after `enable()`

`enable()` refuses a table that a materialized view reads, but such a view can be made after `enable()`. While it exists, `disable()` raises `2BP01` and leaves the table enabled. Drop the view, then `disable()` goes through. A plain table has nothing to give back.

```sql
CREATE TABLE t (id int PRIMARY KEY, v text);
INSERT INTO t VALUES (1, 'a'), (2, 'b');
SELECT rowbranch.enable('t');
CREATE MATERIALIZED VIEW counted AS SELECT count(*) FROM t;
SELECT rowbranch.disable('t');
SELECT relkind FROM pg_class WHERE oid = 't'::regclass;
DROP MATERIALIZED VIEW counted;
SELECT rowbranch.disable('t');
SELECT relkind FROM pg_class WHERE oid = 't'::regclass;
```

```text
ERROR:  2BP01
v
r
```

### `merge` by a role with `INSERT` on some columns

`rowbranch.merge` writes the branch's value into every column of a row the branch inserted, so it asks the caller for `INSERT` on every column that is not generated, and raises `42501` and changes nothing otherwise. That is stricter than the role's own `INSERT` on a plain table, which leaves the other columns to their defaults: here the role inserts with its grant on `id` and `v` on `main` and on the branch, the branch's row holds the default in `w`, and the merge still raises `42501` until the role may insert into `w` too.

```sql
CREATE TABLE t (id int PRIMARY KEY, v text, w text DEFAULT 'd');
SELECT rowbranch.enable('t');
SELECT rowbranch.create_branch('f');
CREATE ROLE readme_writer;
GRANT USAGE ON SCHEMA rowbranch TO readme_writer;
GRANT EXECUTE ON FUNCTION rowbranch.merge(text) TO readme_writer;
GRANT SELECT, INSERT (id, v) ON t TO readme_writer;
SET ROLE readme_writer;
INSERT INTO t (id, v) VALUES (1, 'a');
SET rowbranch.branch = 'f';
INSERT INTO t (id, v) VALUES (2, 'b');
RESET rowbranch.branch;
SELECT rowbranch.merge('f');
RESET ROLE;
GRANT INSERT (w) ON t TO readme_writer;
SET ROLE readme_writer;
SELECT rowbranch.merge('f');
RESET ROLE;
SELECT * FROM t ORDER BY id;
DROP OWNED BY readme_writer;
DROP ROLE readme_writer;
```

```text
ERROR:  42501
1
1|a|d
2|b|d
```

### Volatile functions in some `UPDATE` statements

An `UPDATE` evaluates each `SET` expression once for each row it writes, as a plain table does, except in three cases on a row that the session's branch already holds. `SET (a, b) = (SELECT ...)` runs the subquery once for each column it assigns, which a plain table runs once; the values written are the same. Two or more assignments to elements of one column, as `SET arr[1] = ..., arr[2] = ...`, are evaluated twice, and the second values are written. In an `UPDATE ... RETURNING`, a `WHERE` that calls a volatile function runs twice on `main` and three times on a branch, where a plain table runs it once. Below, `nextval()` and a function that inserts a row show the three: a plain table answers `1|1|7`, `3|{2,3}`, `8` and `1`.

```sql
CREATE TABLE t (id int PRIMARY KEY, a int, b int, arr int[]);
INSERT INTO t VALUES (1, 0, 0, '{0,0}');
CREATE SEQUENCE s;
CREATE TABLE calls (n int);
CREATE FUNCTION note_call() RETURNS int LANGUAGE sql VOLATILE AS 'INSERT INTO calls VALUES (1) RETURNING 0';
SELECT rowbranch.enable('t');
UPDATE t SET (a, b) = (SELECT nextval('s'), 7) WHERE id = 1;
SELECT last_value, a, b FROM s, t;
UPDATE t SET arr[1] = nextval('s'), arr[2] = nextval('s') WHERE id = 1;
SELECT last_value, arr FROM s, t;
UPDATE t SET b = b + 1 WHERE id = 1 AND note_call() = 0 RETURNING b;
SELECT count(*) FROM calls;
```

```text
2|1|7
6|{5,6}
8
2
```

### The first write of rows a branch inherits

An `UPDATE` on a branch first inserts the rows the branch inherits without looking for a row of the branch at each key, inside a subtransaction, and runs again with that lookup when it meets a row another session wrote at one of those keys. Three things differ from a plain table:

- When the statement runs again, a function in `SET` or `WHERE` that is not `VOLATILE` but does something outside the table, as `RAISE NOTICE`, runs once more for each row the first attempt reached. An `UPDATE` whose `SET` or `WHERE` calls a volatile function does not insert this way.
- Each such `UPDATE` keeps its subtransaction until the transaction ends, at most 32 in one transaction. PostgreSQL caches 64 subtransactions of a session; with 32 of them taken, the transaction's own savepoints that write overflow that cache after 32, where on a plain table they overflow after 64.
- `EXPLAIN ANALYZE` of such an `UPDATE` shows the write with the lookup at each key (`Conflict Resolution: UPDATE`) and its time, which the statement without `EXPLAIN` does not take.

### Two sessions

These need two sessions at once, so they have no script.

- Reading the row again after waiting for another session's write, in these statements on an enabled table: `UPDATE` and `DELETE` inside `WITH`, `UPDATE` and `DELETE` with `RETURNING WITH (OLD AS ..., NEW AS ...)`, `MERGE` with more than one action, `UPDATE` and `DELETE` through a view made before or after `enable()`, and `INSERT ... ON CONFLICT DO UPDATE SET (a, b) = (SELECT ...)`. When the other session commits a change to the row the statement waited for, the statement fails with `40001` (could not serialize access due to concurrent update) and changes nothing; run it again. A plain table at `READ COMMITTED` applies the statement to the committed row instead.
- `rowbranch.enable()` in a `REPEATABLE READ` or `SERIALIZABLE` transaction raises `40001` and leaves the table as it was when, after the transaction's snapshot was taken, another session committed a change of the table's definition (a column, a constraint, inheritance, `ALTER TABLE ... OF`, a column of the table's row type in another table) or created a branch, also when that session committed while `enable()` waited for it. Called again in a new transaction, `enable()` decides on the definition as committed, as at `READ COMMITTED`.
- Two sessions of which one runs at `REPEATABLE READ` or `SERIALIZABLE` were not compared with a plain table as a whole. Known differences: at `REPEATABLE READ`, `SELECT ... FOR KEY SHARE` of a row that another session updated without changing its key, and committed after the transaction's snapshot, raises `40001` where a plain table returns the row as the snapshot has it; and a `DELETE` of a row of an enabled table, after another session committed an `UPDATE` that changed the key of a plain table's row that references it but not the referencing column, raises `23503` where a plain table raises `40001`.
- A `DELETE` of a row of an enabled table that a plain table references waits for another session's uncommitted `UPDATE` of a referencing row even when the update leaves the referencing column as it was, and then raises `23503`; a plain table raises `23503` at once.
- When another session's uncommitted `DELETE` of the referencing row of a plain table with `ON DELETE CASCADE` or `ON DELETE SET NULL` rolls back, a `DELETE` of the referenced row of the enabled table waits and then raises `23503`; a plain table deletes or nulls the referencing row and goes through.
- An `INSERT` into a plain table that references an enabled table, when it waits for a session that deleted the referenced key and inserted it again, stores the row; a plain table raises `23503`. The key exists afterwards.
- On a branch, `SELECT ... FOR SHARE` of a row the branch reads from its source makes another session's `FOR SHARE` of the same row wait for the first session (with `NOWAIT`: `55P03`); a plain table grants both locks at once.
- On a branch, a session that holds many `FOR KEY SHARE` row locks (200 in one run, with `max_locks_per_transaction` 64) makes another session's `DELETE` of a row it did not lock wait until it ends.
- `INSERT ... ON CONFLICT DO NOTHING`, with or without a conflict target, of a key whose row another session has updated and not committed does not wait for that session, on `main` and on a branch: it inserts nothing at once and raises no error. A plain table waits, and then: when the other session commits an update that left the key as it was, it inserts nothing at `READ COMMITTED` and raises `40001` at `REPEATABLE READ`; when the other session commits an update that moved the row to another key, it inserts the row at both levels, where the enabled table has inserted nothing and the key is missing afterwards; when the other session rolls back, it inserts nothing, as the enabled table did. A key that the other session inserted, or that its update moved a row onto, makes the statement wait as on a plain table.
- At `REPEATABLE READ` or `SERIALIZABLE`, on a branch, `INSERT ... ON CONFLICT DO NOTHING` of a value of a `UNIQUE` column other than the primary key, held by a row the branch reads from its source, while another session's uncommitted `UPDATE` gives that row another value, waits for that session as on a plain table. When that session commits, the statement raises `23505` and inserts nothing, where a plain table inserts the row; when it rolls back, both insert nothing. On `main`, at `READ COMMITTED`, and when the branch has already written that row itself, the statement inserts the row as a plain table does.

### Texts of errors

- An enabled table that references a plain table by a key made before `enable()`: the missing-key `DETAIL` shows the key's values only to the table's owner and to superusers (`Key is not present in table "pp".`), where a plain table shows them to every role that may read the key columns (`Key (ppid)=(99) is not present in table "pp".`).
- A plain table that references an enabled table: the missing-key `DETAIL` on `main` ends with `on branch "main"`, which a plain table does not add.

A duplicate key raises `23505` with a plain table's message, but its `DETAIL` differs: a duplicate primary key has none, on `main` and on a branch, where a plain table adds `Key (id)=(1) already exists.`; and on `main` the `DETAIL` of a `UNIQUE` constraint names a column `rb_branch` before the table's columns, as `Key (rb_branch, u)=(1, 10) already exists.` (on a branch it is a plain table's). The `CONTEXT` lines of these errors show the extension's own statements and functions. The script below sets `VERBOSITY` to `default` to print the texts, and `SHOW_CONTEXT` to `never`.

```sql
CREATE TABLE t (id int PRIMARY KEY, v text, u int UNIQUE);
INSERT INTO t VALUES (1, 'a', 10), (2, 'b', 20);
SELECT rowbranch.enable('t');
\set VERBOSITY default
\set SHOW_CONTEXT never
INSERT INTO t VALUES (3, 'c', 10);
INSERT INTO t VALUES (1, 'again');
```

```text
ERROR:  duplicate key value violates unique constraint "t_u_key"
DETAIL:  Key (rb_branch, u)=(1, 10) already exists.
ERROR:  duplicate key value violates unique constraint "t_pkey"
```

### Merging

`rowbranch.merge(branch)` applies a branch's changes to the branch it was made from and then resets the branch to that branch's rows; a branch cannot take later changes of its source. A merge of another branch into the session's branch, as `git merge X` takes X into the checked-out branch, by the last common point of the two, for a branch and its source in either direction, is planned as `rowbranch.merge_from(branch)` with `rowbranch.conflicts_from(branch)` and is not built yet. Merging two branches made from one source with each other, or any two branches that are not a branch and its source, is not in the first release: `merge_from` is to refuse it with `RB400`, and the rows get there through the source (one branch merges into the source, then the other takes the source).

## Performance

The aim is a write cost within 2 times that of a plain table, and reads and storage that do not get worse than they were on 2026-11-26. For writes this is measured per update of 20,000 rows: the median, over 24 timed repetitions, of its elapsed time divided by that of the same update on a plain table that holds the same rows. Within 2 times so far, for a table with no constraint besides its primary key: three updates in a row on a branch of `main`, a fourth on that branch after another branch was made from it, and one on `main` while both branches exist; and an update that moves the 20,000 values of a `UNIQUE` column, as the first and as the second write on a branch of `main`. Still over 2 times: that move on `main` while a branch exists, which keeps the 20,000 old row versions for the branch, and the first update of a branch three or more levels below `main`. How reads are to be measured is not settled yet.

## Running the tests

```sh
PG_CONFIG=/path/to/postgresql-18/bin/pg_config test/run.sh
```

`test/run.sh` builds the extension into a scratch folder under `tmp/`, starts a throwaway server of its own for each test, and runs the tests listed in `test/suite`. It only reads the PostgreSQL install that `PG_CONFIG` names, and refuses to run when pg_rowbranch is already installed there. With the extension installed and a server started with `shared_preload_libraries = 'pg_rowbranch'` (`PGHOST` and `PGPORT` name it), `make installcheck` runs the regression, isolation and TAP tests of `test/suite` against that server. See [CONTRIBUTING.md](CONTRIBUTING.md) for the layout of the tests and how to run one.

## License

pg_rowbranch is released under the [PostgreSQL License](LICENSE).
