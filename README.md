# pg_rowbranch

**This branch, `v0.2`, is under development. The released version is on [`main`](https://github.com/JoongHyuk-Shin/pg_rowbranch/tree/main).**

pg_rowbranch adds branches to the rows of ordinary PostgreSQL 18 tables. After `rowbranch.enable('accounts')`, a session picks a branch with `SET rowbranch.branch = 'feature'`, and plain SQL on `accounts` reads and writes that branch's rows only.

0.2 is a rewrite with a new storage structure: a trigger records the history of each enabled table, a branch is a point in that history plus a layer of the rows it changed, and the planner hook routes a session's statements to its branch. A database that uses 0.1 cannot be upgraded to this branch.

## What works

- `enable` and `disable`, by a superuser or the table's owner
- `create_branch`, `drop_branch` and `branches()`; a branch is made from `main` or from another branch, to any depth
- `SELECT`, `INSERT`, `UPDATE`, `DELETE`, `COPY ... FROM` and `INSERT ... ON CONFLICT` on the primary key, on a branch
- `UPDATE` of a key column on a branch: the row leaves its old key and is read at the new one. `diff` and `merge` see a delete and an insert, so a row that a branch and its parent each moved to a different key is at both keys after `merge`. A key that another row of the branch holds raises `23505`; two rows can take each other's key in one statement, which on `main` the table's own key refuses. Where a key column is generated, an `UPDATE` of a column its expression reads is an `UPDATE` of a key column, here and below. A row of a table on `main` that references the old key gets that key's `ON DELETE` action at `merge`
- The table's unique indexes and constraints on a branch: among the rows a branch reads, its own and the ones it inherits, a write that would leave two rows with one value raises `23505` with the table's constraint name and a plain table's message. Indexes on expressions, partial indexes and `NULLS NOT DISTINCT` are held the same way. A unique index made on a table is refused, with the branch named, while a branch reads two rows with one value
- `TRUNCATE` of an enabled table. On `main` it empties the table and every branch and tag goes on reading the rows it read. On a branch it empties the branch's view of the tables it names, and of the ones `CASCADE` reaches, and leaves `main` and the other branches as they were. Each row is kept for its readers, so the statement takes the time of deleting every row. After a `TRUNCATE` on `main`, a statement whose snapshot is older raises a serialization failure (`40001`) where it reads the table on a branch or a tag, or through `diff`, `conflicts`, `conflicts_from` or `history`, and in a `REPEATABLE READ` or `SERIALIZABLE` transaction also where it empties the table itself; run again in a new transaction it succeeds. A statement that empties the table on `main` in one function and reads it on a branch in another, under the snapshot it began with, is refused (`55000`)
- `diff`, `conflicts` and `merge` of a branch into the branch it was made from. `merge` needs `SELECT` on a table besides the rights for what it writes there: it compares the branch's rows with the rows it merges into
- `merge_from('b')`: the session's branch takes the rows that `b` changed since the two last had them in common, and the call returns how many. One of the two has to be made from the other. A branch takes what the branch it was made from changed since, `main` included, and keeps its own changes; `main`, or a branch others were made from, takes a branch's changes as `merge` does and the branch goes on from there. The two can be called in any order and as often as wanted: what one side has taken is no change of the other the next time. Where both changed a row differently the call raises `RB409` and takes nothing, and `conflicts_from('b')` lists those rows with the row they had in common and the row of each side. When a branch takes rows of the branch it was made from, it takes the ones committed before the call and those of its own transaction; the role needs the rights the same writes would need on the branch, and a value that a row of the branch and a row it takes would share under a unique index raises `23505`
- `create_tag`, `drop_tag` and `tags()`: a session on a tag reads every enabled table as `main` was at that moment
- `history(table, key)`: the row as each tag saw it, and as it is now
- Row-level security and table privileges for reads and writes on a branch
- The history and the layers of an enabled table belong to the table's owner and are kept in schema `rowbranch_storage`, which no role is granted: `ANALYZE`, `VACUUM` and `REINDEX` run the code of the table's types with the owner's rights, and the owner cannot add triggers or indexes of its own to them

## What does not work yet

These raise an error on a branch:

- A branch made from a tag
- `SELECT ... FOR UPDATE` and the other locking clauses
- `MERGE`, `INSERT ... ON CONFLICT` on another unique key, and `WHERE CURRENT OF`
- `UPDATE` of a key column with `RETURNING` of `old` values or of another table's columns, or with `SET (a, b) = (SELECT ...)`, or by the `DO UPDATE` of an `INSERT ... ON CONFLICT`
- `INSERT ... ON CONFLICT ... DO UPDATE SET (a, b) = (SELECT ...)`, also where it sets no key column; `SET a = ..., b = ...` works there
- `UPDATE ... RETURNING` of a key column that its caller stops after a number of rows while more rows remain, as the row count of `SPI_execute` does. PL/pgSQL's `RETURNING ... INTO` gets this error, and not `too_many_rows`, when three rows or more match
- A statement that reads or writes a table's rows on a branch, the session's or another, from inside an `UPDATE` of that table's key columns on a branch, such as a function in its `SET`, `WHERE` or `RETURNING`, or `merge`, `merge_from`, `diff`, `conflicts` and `conflicts_from` called there. A function there that sets `rowbranch.branch` to `main` reads and writes the table on `main`, one that sets it to a tag reads the tag, and `history` runs
- `TABLESAMPLE`
- A read of a system column of an enabled table, such as `ctid`, `xmin` or `tableoid`
- `TRUNCATE` of an enabled table together with a table that is not enabled, of a table whose inheritance child is enabled, of an enabled table with `FORCE ROW LEVEL SECURITY`, and of one whose owner may not `DELETE` from it
- A statement that reads or writes an enabled table from a trigger, or from a function in a default, a check or a generated column, that runs inside a foreign key's `CASCADE`, `SET NULL` or `SET DEFAULT` action; a statement whose plan the session kept from a run outside such an action, as a PL/pgSQL function's is, is not refused there and reads and writes the branch. A rule that fires inside such an action is refused when its action or its condition names an enabled table, and so is any rule of an enabled table
- `diff`, `conflicts`, `conflicts_from`, `merge`, `merge_from` and `drop_branch` for a role that a row-level security policy applies to

`TRUNCATE ... RESTART IDENTITY` of an enabled table that owns a sequence raises an error on `main` and on a branch: every branch draws from the one sequence. `COPY ... (FREEZE)` into an enabled table raises an error on `main` and on a branch.

The extension keeps column names that start with `rb_` for itself: `enable` refuses a table that has such a column, and `ADD COLUMN` and `RENAME COLUMN` on an enabled table refuse such a name. `enable` also refuses a table with a generated column that reads `tableoid`, and an enabled table cannot be given one.

`ALTER TABLE ... DISABLE TRIGGER ALL` and `ENABLE TRIGGER ALL` on an enabled table need a superuser, as on a table with a foreign key: the extension's own triggers on the table are system triggers. `DISABLE TRIGGER ALL` switches off the table's triggers and foreign-key checks and leaves the extension's triggers firing, so the history is still kept and a branch reads what it read before. A superuser's switch of one of the extension's own triggers by name reports `ALTER TABLE` and leaves the trigger firing.

A key type whose equality function calls another function without naming its schema needs a `search_path` that finds that function. Without it a read of the table on a branch, a write there that compares keys, `diff`, `conflicts`, `merge` and the two calls ending in `_from`, and on `main` an `UPDATE` of a row that has history, raise `42883`.

`pg_dump` does not carry branches. In the restored database an enabled table is a plain table with the rows of `main`, there is no branch and no tag, and the extension's storage relations arrive as plain tables; a session that sets `rowbranch.branch` to a branch's old name reads the rows of `main` there.

These go through on a branch and differ from a plain table:

- A write on a branch is checked against the table's primary key, its unique indexes, `NOT NULL` and the types of its columns. `CHECK` and exclusion constraints, foreign keys and the table's triggers are not applied on a branch: `merge` into `main` writes the table itself, which applies them then and takes nothing of the merge when a row breaks one. A `NOT NULL` constraint added `NOT VALID` is checked on a branch from the time it is validated, and until then by `merge`
- `merge` of a branch that exchanged the values of two rows under a unique index raises `23505`, as one `UPDATE` that exchanges them does on a plain table; it goes through where the constraint is `DEFERRABLE`
- These unique indexes are not held on a branch either, and are applied by `merge` into `main` in the same way: a constraint that is `DEFERRABLE` or `WITHOUT OVERLAPS`; an index with an operator class, a column or an expression of a type that is not PostgreSQL's own, such as an enum or a domain; an index whose expression or predicate reads the whole row; an index of 32 columns
- `TRUNCATE` on a branch does not fire the table's `TRUNCATE` triggers. Until its transaction ends no other transaction writes on that branch, and it waits itself for the transactions that have written on the branch. A transaction whose snapshot is older goes on reading the branch's rows, where a plain table that was truncated reads as empty. In a `REPEATABLE READ` or `SERIALIZABLE` transaction it raises a serialization failure rather than leave a row its own transaction would go on reading, as it would after another transaction deleted a row on the branch, or updated one the branch had written, since the transaction's snapshot. A `TRUNCATE` that is its transaction's first statement takes that snapshot before it waits for the branch's writers. It runs the expressions of the table's indexes and generated columns as the table's owner under the search path `pg_catalog, pg_temp`, so a function in one of them that finds another function through the search path raises an error. On `main`, `TRUNCATE` of a plain table that an enabled table references is PostgreSQL's own: with `CASCADE`, or with the enabled table named beside it, it empties the enabled table on `main`, and a branch goes on reading rows that reference what is gone
- `INSERT ... ON CONFLICT DO NOTHING` without a conflict target skips a row whose primary key is taken, and raises `23505` for a row whose value under another unique index is taken, where a plain table skips that row too
- A unique index on an expression has no copy beside the table's history, so each row written on a branch under such an index reads the history from end to end, and the write slows as the history grows. The expression runs on the versions of rows that the history keeps for the branch, inside the index's predicate: where it raises an error on one that the branch reads, the index cannot be made, and where it raises one on a version that the branch has written over, the index is made and each write on the branch under it raises that error
- A value under a unique index that an inherited row holds is refused at once while another transaction on the branch is changing or deleting that row; a plain table waits, and takes the write if that transaction commits
- A unique index cannot be made on an enabled table in a transaction above `READ COMMITTED`, except while the table has no history and no row written on a branch, nor on a table with `FORCE ROW LEVEL SECURITY` while row security applies to its owner. When `CREATE UNIQUE INDEX CONCURRENTLY` is refused for the rows of a branch, the index stays on the table, valid: a branch is then held to the values of the rows it inherits and not to those of its own rows, and each statement that changes the table's columns or indexes raises the same error until the index is dropped or the branch no longer reads the value twice
- For a role that cannot `SELECT` the whole table or that row security applies to, a `NOT NULL` error on a branch has no `DETAIL`; a plain table shows the columns the role gave or may read, and none under row security. The error of the `WITH CHECK OPTION` of a view of an enabled table has no `DETAIL` on a branch, for any role
- Under row-level security, an `UPDATE` of a key column on a branch to a key that the role's policy forbids raises `23505`, and not the policy's error, when a row the role cannot see holds that key
- An `UPDATE` of a key column holds back the other writes of its branch, on any table, until its transaction ends, and waits itself for the transactions that have written on the branch; a plain table holds back only writes of the same rows. A write that waited finds the row at its new key, as on a plain table. Of two transactions that each wrote on a branch and then each update a key, one ends with `40P01`. `COPY (a write) TO`, `EXPLAIN ANALYZE` of a write and `CREATE TABLE AS` with a write in `WITH` hold back the other writes of the branch in the same way when the write is of an enabled table, or of a view or a table with rules, which may reach one

## Build and test

```sh
make PG_CONFIG=/path/to/postgresql-18/bin/pg_config
PG_CONFIG=/path/to/postgresql-18/bin/pg_config bash test/run.sh
```

The server must load the library at start: `shared_preload_libraries = 'pg_rowbranch'`. [CONTRIBUTING.md](CONTRIBUTING.md) describes the tests.
