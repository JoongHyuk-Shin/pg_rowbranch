# Storage approach

How pg_rowbranch keeps the rows of every branch, and how each kind of statement on an enabled table reaches them. DESIGN.md is the contract, what a statement must answer; this file explains how the extension gets there. Where a behaviour is "as on a plain table", the contract in DESIGN.md is the reference.

## Layout

`rowbranch.enable(t)` moves the table to `rowbranch.data_<oid>`, keeping its oid, and adds three columns: `rb_branch` (the layer the row belongs to), `rb_seq` (the value of `rowbranch.write_seq` at the row's last write) and `rb_dead` (tombstone). The primary key becomes `(rb_branch, <pk>)`. A view with the table's old name and schema shows the rows of the session's branch, so applications keep the same table name.

A branch's name and its storage are two rows. `rowbranch.branch_names` maps a name to a layer, and `rowbranch.branch_list` holds the layer: its parent layer and `fork_seq`, the value of `write_seq` at the moment the layer was forked. A layer holds only the rows written on it. The chain of a branch is its layer, its parent layer bounded by the child's `fork_seq`, that layer's parent bounded the same way, and so on up to `main`, which has no parent and no bound.

A row of branch B at a key is the first row along the chain that is within its level's bound; a tombstone there means B has no row at the key. `create_branch` therefore writes one `branch_list` row and copies nothing, and its cost does not depend on the number of rows.

## Superseded versions

Each data table has a twin, `rowbranch.base_<oid>`, with the data table's columns plus `rb_until bigint` and primary key `(rb_branch, <pk>, rb_until)`. A row `(L, key, rb_seq = s, rb_until = t)` is the version that layer L had from `s` until the statement with `rb_seq = t` overwrote it.

- Saving. Every write that overwrites or deletes a row of layer L saves the old row once, with `rb_until` set to the statement's `rb_seq`, if its `rb_seq` is at most the largest `fork_seq` among L's child layers. That is one `max()` over `branch_list` and one insert per overwritten row, whatever the number of children. Nothing is copied into a child's layer.
- Reading. A level bounded by `b` reads the data rows and the saved versions together (`rowbranch.versions_sql`) under `rb_seq <= b AND (rb_until IS NULL OR rb_until > b)` (`rowbranch.valid_sql`). At most one version matches. Every place that reads a bounded level does this: the view, the check of new keys, the unique and foreign key checks, `diff`, `merge` and `conflicts`, and the lookups of single rows in `storage_rows.c` and `locks.c`.
- Why a reader always finds its version. A level L bounded by `b` is read only through a child layer of L whose `fork_seq` is `b`. When the version valid at `b` was overwritten, after `b`, that child already existed, so the version was saved.
- Cleanup. When a branch is dropped, `rowbranch.collect` removes its layer's rows and the parent's saved versions whose range no remaining child's `fork_seq` falls into. A merged branch's layer stays as a frozen layer while its children read its history.

`base_<oid>` has the owner of `data_<oid>`, a copy of the table's non-unique indexes, an index that is not unique for each unique index and exclusion constraint of the data table, and a statistics target of 0 on its user columns.

## Reads

The view has three `UNION ALL` arms:

- The session's own layer: `data_<n>` with `rb_branch = (SELECT rowbranch.current_branch_id()) AND NOT rb_dead`. The layer id is an index condition on `(rb_branch, <pk>)` or a filter.
- The parent's layer: `data_<n>` with `rb_branch = (SELECT rowbranch.layer_at(1))` within `bound_at(1)`, not a tombstone, and no row of the session's own layer with the same key, behind the one-time filter `(SELECT rowbranch.layer_at(1)) IS NOT NULL`.
- Layers two or more levels up, read through the chain and the saved versions, behind `(SELECT rowbranch.layer_at(2)) IS NOT NULL`.

`current_branch_id()`, `layer_at(k)` and `bound_at(k)` are C functions (`current_branch.c`). They read `rowbranch.branch`, look the name up in `branch_names` under the statement's snapshot and raise `RB404` for an unknown branch, even on an empty table. They share one resolution of the chain, kept in backend memory under a key, so a statement resolves the chain once.

Before the standard planner, the planner hook (`plan_write` in `writes.c`) calls `rowbranch_prune_arms` (`current_branch.c`): for every expanded view of an enabled table at any level of the statement, it keeps only the first arm on `main` and the first two on a branch made from `main`, and leaves a deeper chain or an unknown branch as it is. Setting `rowbranch.branch` to another branch resets the plan cache (`assign_branch`), and a pruned plan that finds the session's chain deeper than it was planned for, because another transaction merged the branch or dropped and made it again, raises `40001` and asks for the statement to be run again.

Until `data_<n>` is first analyzed, `pg_statistic` has no row for `rb_branch`, and PostgreSQL would assume 200 distinct values and keep one row in 200 for `rb_branch = <layer>`. The extension sets `get_relation_stats_hook` (`estimates.c`) to give the planner, for that column of a storage table without statistics, one distinct value and no NULLs, as after an `ANALYZE` of a table whose rows all belong to `main`. Once `pg_statistic` has a row, the hook steps aside.

## Writes

The parse analysis hook rewrites most writes into one statement on the storage table that PostgreSQL runs itself, so that waiting for other sessions, re-evaluating the condition on the committed row, `RETURNING` and row counts come from PostgreSQL's own executor.

- `UPDATE` and `DELETE` (`writes.c`) become one `INSERT INTO rowbranch.data_<n> ... SELECT ... FROM <the view> WHERE <condition> ON CONFLICT (rb_branch, <pk>) DO UPDATE SET ... WHERE NOT rb_dead AND <condition>`. A key that has a row in the session's layer conflicts, and `DO UPDATE` locks the newest version of that row, waits for a transaction still writing it and evaluates `SET` and `WHERE` again on the committed version, as an `UPDATE` of a plain table does under `READ COMMITTED`. A `SET` entry that calls a volatile function is evaluated once for a row the layer holds, as on a plain table: in `DO UPDATE SET` it reads `CASE WHEN rowbranch.seen_by_statement(<target>.xmin) THEN excluded.<column> ELSE <the SET expression> END` (`evaluate_set_once` in `writes.c`), so the entry takes the value the `SELECT` computed when the locked version is one the statement's snapshot sees, and is evaluated again only on a version another session committed after the snapshot, as a plain table evaluates `SET` again after such a wait. A subquery in `DO UPDATE SET` that calls a volatile function (a value from the `UPDATE`'s `FROM` list, or `SET (a, b) = (SELECT ...)`) gets the condition `NOT rowbranch.seen_by_statement(<target>.xmin)` and every column it feeds the same `CASE`, when the subquery has no aggregate, grouping, window function, set-returning function or set operation. Three shapes still evaluate a volatile function more often than a plain table does, with the same stored values in the first: `SET (a, b) = (SELECT ...)` runs its subquery once for each assigned column on the `SELECT` side, two element assignments to one column (`arr[1]`, `arr[2]`) are evaluated twice for a row the layer holds, and a volatile function in the `WHERE` of a statement that takes this form is called by the `SELECT` and again by the condition of `DO UPDATE`. A key whose row is inherited has no row in the layer and is inserted there. A `DELETE` writes a tombstone the same way. The layer and the statement's `rb_seq` come from a materialized CTE, `rowbranch.write_target`.
- An `UPDATE` of a narrow shape (no `FROM`, `WITH`, `RETURNING`, subquery or whole-row reference, plain `SET column = expression`, a table without foreign keys, exclusion constraints, deferrable unique constraints, generated or identity columns, row-level security or user triggers on the data table; unique indexes besides the primary key are allowed unless one is deferrable, and their check triggers on the data table with them; `is_own_rows_shape` in `writes.c`) writes the rows the session's layer already holds with an `UPDATE` of `data_<n>`: on `main` as the whole statement, on a branch as a CTE beside the `INSERT` above, which then reads only inherited rows.
- `INSERT ... ON CONFLICT` (`upsert.c`) becomes one `INSERT ... ON CONFLICT` on `data_<n>` whose arbiter is `(rb_branch, <pk>)`, or, for a conflict target on another unique constraint or index, that constraint's storage index `(rb_branch, <columns>) WHERE NOT rb_dead`. The proposed rows are joined with the session's own row and the inherited row at each key, so an inherited row and the branch's own row conflict alike, a key the branch deleted is free, and PostgreSQL's speculative insertion does the waiting. The conflict target picks its arbiter index as `infer_arbiter_indexes` does on a plain table.
- An `UPDATE` or `DELETE` of one row by primary key takes its own short path (`keyed_row`).
- Everything else (`INSERT`, most `MERGE` statements, and the writes that the rewrites leave alone) goes through the view's triggers: the rows are buffered for the statement, and one set-based function per table, `apply_<oid>()`, writes them. It takes `FOR SHARE` on the branch's `branch_names` row and then on its layer's `branch_list` row, checks in one query that no key is written twice in the statement or already visible on the branch (one primary key lookup per chain level, not counting keys the statement vacates, so swapping two keys works), takes one `rb_seq` for the whole statement, updates the branch's own rows at the written keys and inserts the rest with `INSERT ... ON CONFLICT (rb_branch, pk) DO UPDATE`. A key the statement introduces is written over an own row only if that row is a tombstone, and a shortfall in the row count raises `23505`: that is how a concurrent insert of the same key fails, as on a plain table.

Unqualified column names in a rewritten statement are resolved by a column reference hook while the statement is analysed, so they name the target and never `excluded`, and names a user gives to tables, columns and aliases cannot meet the names of the rewrite.

## Row locks

PostgreSQL pushes a locking clause into a view only through the view's `FROM` list, and the table's view is a `UNION ALL`, so the parse analysis hook rewrites a locking read (`locks.c`): the candidate rows are read through the view under the statement's snapshot, and each is locked by `rowbranch.lock_row`, which locks the session's row in the storage table, or for an inherited row the row the branch would write, waits as PostgreSQL waits and returns the latest version, which is tested against the statement's condition again. A locking clause on another view that reads an enabled table is handled by expanding that view in place first, so the same rewrite applies.

Branch operations lock the two rows of a branch so that writers are excluded where they must be and no two branch operations wait for each other:

| Operation | `branch_names` row | Layer row in `branch_list` |
|---|---|---|
| A write statement on B | `FOR SHARE` on B, first | `FOR SHARE` on B's layer, taken from the locked name |
| `create_branch(X, S)` | `FOR KEY SHARE` on S | `UPDATE` of S's layer, then `FOR KEY SHARE` |
| `merge(B)` into P | `FOR NO KEY UPDATE` on B, then on P; `UPDATE` of B's `layer` | `FOR NO KEY UPDATE` on P's layer; inserts B's new layer |
| `drop_branch(B)` | `DELETE` of B | `rowbranch.collect` |

## Diff, merge and conflicts

The base of branch B is the version valid at `B.fork_seq` along the chain of B's parent, history included. `rowbranch.changes_sql`, shared by `diff` and `merge`, lists B's own rows with `rb_seq > fork_seq` that differ from their base: exactly one of the base row and B's row is live, or both are and `NOT (ROW(<base>)::<table> OPERATOR(pg_catalog.*=) ROW(<branch>)::<table>)`. `*=` is PostgreSQL's record image equality, which compares each column's stored bytes, so 2.5 and 2.50 or 0 and -0 differ where `=` calls them equal. A key B did not change, or changed back to its base value, is not listed, so the cost follows the size of the change.

`rowbranch.conflicts_sql`, shared by `conflicts` and the check in `merge`, takes each row of `changes_sql` with the parent's current row for its key. A row conflicts when the parent's value differs from both its base value and the branch's value, compared the same way.

`merge(B)` refuses a branch with a conflicting row (`RB409`) and otherwise writes the changed rows into the parent, set-based, one statement per pass per table (`rowbranch.merge_rows`), with the branch row's values and tombstone flag. It then checks the parent's result once for unique indexes, exclusion constraints and foreign keys, and is refused, changing nothing, when the result breaks one. Finally it resets B: B gets a new empty layer forked from the parent's present, and its old layer stays as a frozen layer for B's children. The return value is the number of rows written.

A merge into the branch the session is on, judged by the last common point of the two branches (`rowbranch.merge_from` and `rowbranch.conflicts_from`), is in the contract as planned and not built; it needs a base that can move, which the layout does not keep.

## Write cost on a branch

The goal limits an update of 20,000 rows on a branch to 2 times the same update of a plain table holding the same rows, read as the median over repeated rounds of each update's time divided by that of its plain twin, with autovacuum off. Repeated updates on a branch of `main`, an update on that branch after another branch was made from it, and an update on `main` while branches exist are within. The first update of a branch three or more levels below `main` is not: it reads the inherited rows of every level above it, and no layout of `data_<n>` and `base_<n>` measured so far brings it within at five levels. Writing a branch's inherited rows without one `ON CONFLICT` check per row does not bring it within either; the read of the inherited rows is what stands in the way.

## Unique constraints and indexes

`enable()` rebuilds each unique index other than the primary key as `(rb_branch, <its columns>) WHERE NOT rb_dead` on the data table, under the same name and with the same operator classes, collations and `NULLS NOT DISTINCT`. A unique constraint becomes a plain unique index, and its name is kept in `rowbranch.index_names`. Tombstones keep their old values, which merge and the conflict report read, so the predicate leaves them out.

That index sees one layer, while a value is taken on branch B whenever a row B sees holds it. So a write runs one more query per such index after its writes: it looks up the values the statement wrote in the ancestor levels of B's chain, with the view's rule for one row, and raises `23505` naming the index if a row there holds one. Duplicates within B's own layer are the index's job, and the query is skipped on `main`. When a statement wrote 1,000 rows or more, a range test runs first for an index on plain columns that use their type's default btree class and their own collation, without `NULLS NOT DISTINCT`: is there a row at an ancestor level, within its bound, not a tombstone and not hidden by a closer level, whose columns lie between the smallest and the largest new value of each column, compared with the index's own btree operators? If there is none, no ancestor row holds a new value and the lookup is skipped; otherwise the lookup runs as for a smaller statement. What the range test adds to a statement whose range does hold an ancestor row was not timed. A partial index or an index on an expression keeps its `WHERE` and its expressions, so the same check covers it. `CREATE UNIQUE INDEX` checks every branch for a value seen twice before it succeeds, without needing statistics.

A `DEFERRABLE` unique constraint is kept as a plain index over `(rb_branch, <columns>) WHERE NOT rb_dead` and checked by a constraint trigger on `rowbranch.deferred_checks` under the user's constraint name, at the time `SET CONSTRAINTS` gives it. A second session writing a value that a first session holds uncommitted waits for it as PostgreSQL's recheck of a deferrable unique index does.

## Exclusion constraints

An exclusion constraint holds per branch. The constraint on `data_<n>` is built with the branch element in front of the user's elements, so it checks one layer, and the rows of ancestor levels are checked by a lookup per written row. A `WHERE` is kept as `(NOT rb_dead) AND (<the user's WHERE>)`, and expression elements pass through. `USING hash` is stored as `USING btree` with the same elements and operators, since exclusion by an equality operator gives the same answer whichever index finds the candidates; `USING spgist` is stored with a `btree` or `gist` operator class of the same input type whose family holds the same operator (`rowbranch.branched_class`). The user's method and operator class are kept in `rowbranch.index_names`. A `DEFERRABLE` constraint keeps a real constraint on `data_<n>` with PostgreSQL's recheck trigger disabled (`deferred.c`), and its check runs from a constraint trigger on `rowbranch.deferred_checks` under the user's constraint name.

## Foreign keys

`enable(T)` records every foreign key that references T, from a plain table, from an enabled table or from T itself, in `rowbranch.foreign_keys` and drops the constraint, since kept as it was the key would compare the storage rows of every branch, tombstones and saved versions included. The record holds the two tables, the column names, the constraint's equality operators written as `OPERATOR(schema.name)`, the match type and the actions. A key added later with `ADD FOREIGN KEY`, `REFERENCES` in `CREATE TABLE` or a new column's `REFERENCES` is recorded the same way.

The rule on branch B: a row B sees whose key columns are all non-null must match a row B sees in the referenced table, and a row of the referenced table cannot be deleted or have its key changed while B sees a row that references it. Other branches do not count. Generated functions per table (`checks_<n>()` for the referencing side, `fkeys_<n>()` and `holds_<n>()` for the referenced side) run these checks and the `ON DELETE` and `ON UPDATE` actions after the statement's writes, so they see what every part of the statement wrote; an action changes or removes the rows B sees on every level of keys and touches no other branch. A plain table that references an enabled table, or that an enabled table references, gets triggers that check the other side the same way. Merge runs no action and is refused with `23503` when its result leaves a row without its referenced row. A `DEFERRABLE` key is checked from a constraint trigger on `rowbranch.deferred_checks`, at the time PostgreSQL would check it.

## Triggers

`enable()` leaves every user trigger on `data_<n>` and disables it there, so no write to storage fires it, and records its name and firing mode in `rowbranch.enabled.triggers`. A write through the view copies those triggers into the statement's buffer and fires them itself, `BEFORE` and `AFTER`, row and statement level, with `WHEN`, `UPDATE OF`, transition tables and constraint triggers, so a row trigger fires once for each row the statement writes on the session's branch, as an `UPDATE` when the row was inherited, and never for the extension's own writes (saved versions, tombstones of a merge). `CREATE TRIGGER`, `DROP TRIGGER`, `ALTER TRIGGER ... RENAME` and `ENABLE`/`DISABLE TRIGGER` on the table's name act on that record and on `data_<n>`. The extension's own triggers fire under `session_replication_role = replica` too, so writes there act as on a plain table.

## Whose rights a write runs with

A write may run code of the table's owner (`CHECK` constraints, defaults, generated columns, index expressions, triggers) and code of the extension that writes the storage tables. A writer scope (`writer.c`) names the storage table, the role that writes and that role's `search_path`, taken when the statement reaches the extension; the extension's own statements run inside it, and the table owner's code runs as the role that writes, never as the role that ran `enable()`. The checks of a referencing plain table run as that table's owner, as PostgreSQL runs them.

Privileges stay where `enable()` leaves them: the table's owner and its table and column grants keep their meaning on the view, `GRANT` and `REVOKE` on the table's name act on the view, and reading and writing need nothing in schema `rowbranch`. The branch functions run as their owner and check the caller's rights themselves: `merge` asks for the grants and passes the row policies that its own `INSERT`, `UPDATE` and `DELETE` of the same rows would need, `drop_branch` asks what a `DELETE` of the branch's rows would need, and `diff` and `conflicts` leave out rows the caller may not read.

## Row-level security

The policies stay on `data_<oid>`, the original table renamed, with its `relrowsecurity`. Every internal access to `data_<oid>` is checked as its owner, so the policies never filter the storage itself. They are applied to the view instead (`policies.c`), with PostgreSQL's own `get_row_security_policies()` called on a probe query naming `data_<oid>`, so role matching, default deny, the extra `SELECT` policies and the `WITH CHECK` kinds are PostgreSQL's; the expressions are mapped from the storage's columns to the view's or to those of the rewritten statement. A policy with a subquery has its subquery prepared as PostgreSQL's rewriter prepares the policies it adds itself (`fireRIRrules()`), so it reads the session's branch of an enabled table and needs `SELECT` on what it reads. After a wait, the row's latest version is tested against the policies again.

## Changing a table's definition

A `ProcessUtility_hook` (`utility.c`) takes the statements that name an enabled table and would otherwise reach the view, and runs them on the storage tables so that they act on every branch at once:

- `ALTER TABLE` (`alter.c`): `ADD COLUMN` (with defaults, volatile defaults, serial and identity, `UNIQUE`, `REFERENCES`, `CHECK`, stored and virtual generated columns), `DROP COLUMN`, `ALTER COLUMN ... TYPE`, `SET`/`DROP NOT NULL`, `SET`/`DROP EXPRESSION`, identity actions, `ADD`/`DROP`/`RENAME`/`VALIDATE`/`ALTER CONSTRAINT`, `RENAME COLUMN`, `OWNER TO`, storage settings and the rest, alone or several in one statement. A statement runs on `data_<n>`, and `base_<n>` is given the same columns in the same order afterwards. A value PostgreSQL computes per stored row (a volatile default, a serial) is drawn once per key and copied to every version of that key, so a new column is not a change in `diff`. Constraint names are chosen as PostgreSQL would choose them on the table's own name.
- `CREATE INDEX`, `DROP INDEX`, `REINDEX`, `ALTER INDEX`, `COMMENT ON INDEX` and `CLUSTER` (`indexes.c`), with the caller's `CREATE` right on the table's schema checked as `DefineIndex` checks it. The storage tables live in schema `rowbranch` under the names they had, with `rowbranch.index_names` keeping the user's names, so tables of one name in two schemas do not collide.
- `DROP TABLE`, also by `DROP SCHEMA ... CASCADE` and `DROP OWNED ... CASCADE`, removes the table on every branch with everything `enable()` made for it. Keys kept in `rowbranch.foreign_keys` whose plain table or column a cascaded drop removes are removed with it.
- `TRUNCATE` and `COPY ... TO`: `COPY <table> TO` becomes `COPY (SELECT <columns> FROM <table>) TO` with the same options; `TRUNCATE` checks the caller's `TRUNCATE` right, deletes the rows of the session's branch through the view as the view's owner (referencing tables first), and refuses `RESTART IDENTITY` when the table owns a sequence, since every branch draws its keys from that one sequence.
- `ANALYZE`, `VACUUM` and `COMMENT ON TABLE` by the table's name act on `data_<n>` and `base_<n>` and on the comment `obj_description` reads.
- `CREATE TABLE ... (LIKE <enabled table>)` (`like.c`) gives the table that `LIKE` gives for a plain table with the enabled table's definition at that moment.

These statements raise `55006` while a deferred check of the table is pending in the session, as PostgreSQL does for a table with pending trigger events. A statement started beside another session's uncommitted `enable()` or `disable()` waits for it and answers as after it, whether it names the table alone, with its schema, or with the current database in front (`wait_for_table` in `utility.c` takes `ACCESS SHARE` on the name and lets go at once, before any hook looks the name up). A name with another database in front is left to PostgreSQL, which raises `0A000` as for a plain table; one statement differs there: `ALTER INDEX <another database>.<schema>.<index> RENAME` on an index of an enabled table succeeds, because the stored index is found by schema and name alone (`rowbranch_named_index` in `indexes.c`).

## Enabling and disabling

`enable()` decides on the definition it holds the lock on. Before it changes anything it reads the definitions of the views that read the table, takes the foreign keys and the triggers, and refuses what it cannot carry with `RB400` (DESIGN.md lists those cases). After the new view exists it redefines every view that read the table with `CREATE OR REPLACE VIEW` under `search_path = pg_catalog`, which keeps each view's oid, owner, grants and comments and every view built on it. User code that runs during `enable()` and `disable()` runs as the role that calls them, and no name a user chose is run as a statement.

`rowbranch.disable(tbl)` turns an enabled table back into a plain table under its name holding the rows of `main`, with its columns, defaults, constraints, indexes, sequences, triggers, comments, owner and grants as they are at that moment. It needs `main` to be the only branch. Once no table is enabled, `DROP EXTENSION pg_rowbranch` leaves the tables in place.

## Columns, defaults and keys

- `enable()` gives each view column the default of the data table column. A `GENERATED BY DEFAULT AS IDENTITY` column's view column draws from the identity sequence through `rowbranch.next_identity`; `enable()` changes an `ALWAYS` identity on the data table to `BY DEFAULT`, and the extension raises `428C9` for an explicit value where a plain table would.
- Serial and identity sequences stay in the table's schema, so `nextval`, `setval`, `currval`, `pg_get_serial_sequence` and `GRANT ... ON SEQUENCE` work as on a plain table.
- The data table keeps its generated columns, and the extension's own statements leave them out, so a stored column is computed from the row written and a virtual column is computed on read; `base_<n>` keeps a stored generated column as a plain column and a virtual one virtual.
- A column may have any name a plain table accepts, including the names of the storage columns: the generated functions keep the table's columns and their own variables apart.
- `rowbranch.draw(regclass)` (`counter.c`) draws from `write_seq` and `branch_id_seq` the way `nextval_internal` does, but sets none of the session's sequence state, so `lastval()` and `currval()` answer only for sequences the user's statements drew from.

## Transactions and crash recovery

Every write, including the saved versions and the rows of `branch_list`, lands in ordinary tables inside the writing transaction, so `ROLLBACK`, `ROLLBACK TO SAVEPOINT` and an error undo it with no code of the extension's own, and WAL replay keeps committed rows of every branch and drops uncommitted ones. The only non-transactional pieces are `write_seq` and `branch_id_seq`: rolled back work leaves gaps in them, which changes nothing, because `rb_seq` and `fork_seq` are only ever compared with each other.

## Dump and restore

pg_dump writes members of an extension only as `CREATE EXTENSION`, so the extension's tables and sequences are marked with `pg_extension_config_dump` and their contents go into the dump. Restoring gives the storage tables new oids, so the hooks find each table's storage by the names recorded for it (`rowbranch_data_of()` in `upsert.c`), not by the number in a name. The constraint rows on a view are not in a dump and are made again from the restored `rowbranch_apply` trigger and the rows of `rowbranch.enabled`, `index_names` and `foreign_keys`, in whatever order `pg_restore -j` restores them.

## The library must be preloaded

The hooks above are installed when the library loads, so the server needs `shared_preload_libraries = 'pg_rowbranch'` (`rowbranch.conf`). On a server without it, `CREATE EXTENSION pg_rowbranch`, the branch calls and every statement that runs the library's code on an enabled table raise `55000` with a message that names the setting, and nothing changes.

## Known gaps

- `create_branch` inside a repeatable read transaction forks from the source as of the fork, not as of the transaction's snapshot: a source write committed after that snapshot is in the new branch, though the creating transaction itself cannot see it there.
- Concurrent writers on one branch share `FOR SHARE` locks on its `branch_names` and `branch_list` rows through MultiXacts.
- The first update of a branch three or more levels below `main` is over the write limit (see "Write cost on a branch").
