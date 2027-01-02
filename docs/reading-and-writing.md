# Reading and writing on a branch

How ordinary SQL behaves in a session that has set `rowbranch.branch`: what works, what raises an error, what differs from a plain table, and how sessions that work at the same time wait for each other.

- [Making and dropping branches](#making-and-dropping-branches)
- [Statements that work on a branch](#statements-that-work-on-a-branch)
- [Statements that raise an error on a branch](#statements-that-raise-an-error-on-a-branch)
- [What every branch shares](#what-every-branch-shares)
- [Changing a primary key value](#changing-a-primary-key-value)
- [INSERT ... ON CONFLICT](#insert--on-conflict)
- [MERGE](#merge)
- [TRUNCATE](#truncate)
- [SELECT ... FOR UPDATE and the other row locks](#select--for-update-and-the-other-row-locks)
- [Conditions and sources that are read twice](#conditions-and-sources-that-are-read-twice)
- [Rows that a statement copies to the branch](#rows-that-a-statement-copies-to-the-branch)
- [Several sessions on one branch](#several-sessions-on-one-branch)
- [REPEATABLE READ and SERIALIZABLE](#repeatable-read-and-serializable)
- [Error messages that differ](#error-messages-that-differ)

Constraints, foreign keys and triggers on a branch have [a page of their own](constraints-and-triggers.md), and so has [speed](performance.md).

## Making and dropping branches

A branch is made from `main` or from another branch, to any depth. It cannot be made from a tag.

`create_branch`, `drop_branch` and `branches()` make, drop and list them.

A tag or a branch made while a statement writes an enabled table, by a row trigger or by a function the statement calls, holds the changes of a part of that statement. One made by an `AFTER ... FOR EACH STATEMENT` trigger holds all of them.

A branch made before a table was enabled reads the table with the rows `main` had when it was enabled.

`drop_branch` waits for a transaction that has written on the branch.

A statement that writes a row after its own `BEFORE` trigger, or a function it calls, has dropped the branch raises `27000`, and the branch stays as it was. An `AFTER` trigger can drop it.

`drop_branch` and `drop_tag` do not wait for a transaction that only reads the branch or the tag. Its next statement there raises `RB404`, in `REPEATABLE READ` and `SERIALIZABLE` too. A cursor that is open reads on to its end.

`diff`, `merge`, `merge_from` and `drop_branch` look at every enabled table for rows of the branch. They wait for a transaction with an open `ALTER TABLE` of any of them, and take longer the more there are.

## Statements that work on a branch

- `SELECT`, `INSERT`, `UPDATE`, `DELETE`, `MERGE` and `COPY ... FROM`
- `INSERT ... ON CONFLICT` on the primary key or another unique index
- `SELECT ... FOR UPDATE`, `FOR NO KEY UPDATE`, `FOR SHARE` and `FOR KEY SHARE`, with `NOWAIT` and `SKIP LOCKED`
- `TRUNCATE` of an enabled table

The limits of each are in the sections below.

`EXPLAIN` of a joined write or `SELECT ... FOR UPDATE` on a branch shows `Custom Scan (Rowbranch Source)` above the read of an enabled table, and with a `UNION ALL` in the statement `Custom Scan (Rowbranch Target)` above an index scan of the table it writes or locks.

## Statements that raise an error on a branch

- `WHERE CURRENT OF`
- `TABLESAMPLE`
- A read of a system column of an enabled table, such as `ctid`, `xmin` or `tableoid`, also in `RETURNING`. To ask whether an `INSERT ... ON CONFLICT` inserted the row, write `RETURNING old.id IS NULL` with a column of the key, in place of `(xmax = 0)`. `postgres_fdw` reads `ctid` for an `UPDATE` or `DELETE` that it does not send whole
- `COPY FROM` into a table with an `INSERT` rule, where the rule would run for the session
- An `UPDATE` or `DELETE` of a row that a `WITH` query of the same statement updated or deleted, where it reads that query (`21000`). A plain table leaves the row to the `WITH` query
- A read, an `UPDATE` or a `DELETE` of a table through its inheritance parent, where the child is enabled
- A `COPY TO` of a partitioned table, which PostgreSQL 19 adds, where a partition is enabled
- An `INSERT` or a `COPY` through a partitioned table that gives a row to an enabled partition

`COPY ... (FREEZE)` into an enabled table raises an error on `main` and on a branch.

More of them are named under [changing a primary key value](#changing-a-primary-key-value), [`INSERT ... ON CONFLICT`](#insert--on-conflict), [`MERGE`](#merge) and [`TRUNCATE`](#truncate), and those that a trigger or a foreign key brings about under [Constraints, foreign keys and triggers](constraints-and-triggers.md).

## What every branch shares

What is not a row of an enabled table is the same for every branch: a sequence, a table that is not enabled, a large object.

A number that an `INSERT` on a branch draws from a sequence is used up for `main` and every other branch, and stays so when the branch is dropped. So the keys of a `serial` or identity column have gaps, and rows that two branches insert do not get the same one.

A trigger that writes there, such as `lo_manage`, does so for a write on a branch too, and dropping the branch does not take it back. Whether to enable a table that triggers fill is under [A log that a trigger writes](constraints-and-triggers.md#a-log-that-a-trigger-writes).

`REFRESH MATERIALIZED VIEW` in a session on a branch stores the rows of that branch in the view, which every session reads. To keep the totals of several branches side by side, make the view once in a schema for each: with `SET search_path = plan, public` next to `SET rowbranch.branch = 'plan'`, `REFRESH MATERIALIZED VIEW totals` fills the one of that branch.

## Changing a primary key value

An `UPDATE` of a key column on a branch works: the row leaves its old key and is read at the new one.

`diff` and `merge` see a delete and an insert. So a row that a branch and its parent each moved to a different key is at both keys after `merge`.

A key that another row of the branch holds raises `23505`. Two rows can take each other's key in one statement, which on `main` the table's own key refuses.

Where a key column is generated, an `UPDATE` of a column its expression reads is an `UPDATE` of a key column, everywhere in this documentation.

A key that is equal and written differently, as `1.0` and `1.00`, is a changed one.

Where a row on the other side of a `merge` or `merge_from` references the old key, the call raises `23503`. What foreign keys and triggers do to such an `UPDATE` is under [Changing a referenced key](constraints-and-triggers.md#changing-a-referenced-key) and [Triggers that are refused on a branch](constraints-and-triggers.md#triggers-that-are-refused-on-a-branch).

### Key updates that are refused

- `UPDATE` of a key column with `SET (a, b) = (SELECT ...)`
- `UPDATE` of a key column that sets a column from a subquery that locks rows of an enabled table (`0A000`)
- `UPDATE ... RETURNING` of a key column that its caller stops after a number of rows while more rows remain, as the row count of `SPI_execute` does. PL/pgSQL's `RETURNING ... INTO` gets this error, and not `too_many_rows`, when three rows or more match
- `UPDATE` of a key column with `RETURNING old.*` on a table of more than about 800 columns (`54011`): the row is carried once with its new values and once with the old. `RETURNING old`, the row as one value, works
- A statement that reads or writes a table's rows on a branch, the session's or another, from inside an `UPDATE` of that table's key columns on a branch. Such a statement can be in a function in its `SET`, `WHERE` or `RETURNING`, and `merge`, `merge_from`, `resolve`, `diff`, `conflicts`, `conflicts_from` and `decided_from` called there are such statements too. A function there that sets `rowbranch.branch` to `main` reads and writes the table on `main`, one that sets it to a tag reads the tag, and `history` runs

### Other sessions wait for a key update

An `UPDATE` of a key column, or of a column that `ON UPDATE CASCADE` carries into a key column of another enabled table, holds back the other writes of its branch, on any table, until its transaction ends. It waits itself for the transactions that have written on the branch. A plain table holds back only writes of the same rows.

A write that waited reads the branch as that transaction left it: it finds the row at its new key too, where a plain table leaves out a row that moved to a key while the statement waited.

Of two transactions that each wrote on a branch and then each update a key, one ends with `40P01`.

`COPY (a write) TO`, `EXPLAIN ANALYZE` of a write and `CREATE TABLE AS` with a write in `WITH` hold back the other writes of the branch in the same way when the write is of an enabled table, or of a view or a table with rules, which may reach one.

## INSERT ... ON CONFLICT

A `DO UPDATE` that changes a key raises an error. `DO UPDATE SET id = excluded.id` on a conflict on `id`, which writes the key the row has, works. So does the same in a `MERGE`.

Without a conflict target, `DO NOTHING` takes no notice of the constraints [a branch does not hold](constraints-and-triggers.md#constraints-that-a-branch-does-not-hold). A constraint or index that a branch does not hold as the target is refused with `0A000`.

`DO SELECT`, which PostgreSQL 19 adds, is refused with `0A000`.

A deferrable constraint as the target is refused with `55000`, as on a plain table, and so is `DO NOTHING` without a target on a table that has one.

`DO UPDATE` raises `21000` for a row whose key a trigger or a `WITH` query of the same statement deleted, where a plain table inserts the row. Three more statements can raise it, where a plain table inserts the row too:

- any `INSERT ... ON CONFLICT` where a function in the statement deleted the row in the way
- a `MERGE` that inserts where a function in the statement deleted the row in the way
- an `INSERT ... ON CONFLICT DO NOTHING` where a `WITH` query deleted the row in the way or gave it another value

An `INSERT ... ON CONFLICT` on a branch computes every row it is given before it writes the first. So a volatile function that reads the table does not see the rows of its own statement, and rows it would then give another key can be skipped by `DO NOTHING`.

An `INSERT ... ON CONFLICT DO NOTHING` on a branch locks the row it skips until its transaction ends, as a `FOR NO KEY UPDATE` does. A plain table does not. An `INSERT` of another session that references the row goes on. One that updates, deletes or skips the row waits, and can deadlock (`40P01`) where it does not on a plain table: where two transactions write or skip the same rows in opposite orders, or where one skips a row and then deletes it while the other inserts a reference to it and then updates it. Where the branch only inherits the row, the statement [copies it](#inherited-rows-are-copied-to-be-locked), and an `INSERT` that references it waits too.

What a `BEFORE INSERT` trigger changes is under [Triggers that change or clear the way for a row](constraints-and-triggers.md#triggers-that-change-or-clear-the-way-for-a-row), and what row-level security changes under [Writes of a role under row-level security](roles.md#writes-of-a-role-under-row-level-security).

## MERGE

These raise an error on a branch:

- `MERGE` with an `UPDATE` action that changes a key
- `MERGE` with both `UPDATE` and `DELETE` actions by a role whose row-level security policies differ between the two commands. A policy `FOR ALL` is the same for both

The condition of a `WHEN NOT MATCHED BY SOURCE` that updates or deletes is computed on a branch for rows that have a match too. `6 / n > 2` fails there for a matched row whose `n` is 0, where a plain table does not compute it. `CASE WHEN n = 0 THEN false ELSE 6 / n > 2 END` works on both.

A `MERGE` on a branch with a `WHEN NOT MATCHED BY SOURCE` action that inserts at a key which another transaction deleted while the statement waited can raise `27000`, where a plain table inserts the row. It changes nothing then, and goes through when it is run again.

## TRUNCATE

On `main`, `TRUNCATE` empties the table, and every branch and tag goes on reading the rows it read.

On a branch it empties the branch's view of the tables it names, and of the ones `CASCADE` reaches. It leaves `main` and the other branches as they were, also where one of its triggers sets `rowbranch.branch` to them.

Each row is kept for its readers, so the statement takes the time of deleting every row.

### Forms of TRUNCATE that are refused

- `TRUNCATE ... RESTART IDENTITY` of an enabled table that owns a sequence, on `main` and on a branch: every branch draws from the one sequence

On a branch these are refused too:

- `TRUNCATE` of an enabled table together with a table that is not enabled
- `TRUNCATE` of a table whose inheritance child is enabled
- `TRUNCATE` of an enabled table with `FORCE ROW LEVEL SECURITY`
- `TRUNCATE` of an enabled table whose owner may not `DELETE` from it or has no `USAGE` on its schema
- `TRUNCATE` of a table with a `DELETE` rule, where the rule would run for the session

### After a TRUNCATE on main

A statement whose snapshot is older than a `TRUNCATE` on `main` raises a serialization failure (`40001`) where it reads the table on a branch or a tag, or through `diff`, `conflicts`, `conflicts_from`, `decided_from`, `resolve` or `history`. In a `REPEATABLE READ` or `SERIALIZABLE` transaction it does so also where it empties the table itself. Run again in a new transaction it succeeds.

A statement that empties the table on `main` in one function and reads it on a branch in another, under the snapshot it began with, is refused (`55000`).

`TRUNCATE` on `main` of a plain table that an enabled table references is PostgreSQL's own. With `CASCADE`, or with the enabled table named beside it, it empties the enabled table on `main`, and a branch goes on reading rows that reference what is gone.

### After a REPACK (CONCURRENTLY)

`REPACK (CONCURRENTLY)` of PostgreSQL 19 works on an enabled table, and every branch and tag reads on as before. A statement on a branch or a tag whose snapshot is older raises `40001` as after a `TRUNCATE`. On `main` such a statement reads the table as empty, as it does a plain table. In `READ COMMITTED` the calls, such as `diff` and `merge`, read again instead.

`REPACK (CONCURRENTLY)` of a relation in schema `rowbranch_storage` or `rowbranch` raises an error. `REPACK` without `CONCURRENTLY` and `VACUUM FULL` take them.

### Beside other sessions on the branch

Until the transaction of a `TRUNCATE` on a branch ends no other transaction writes on that branch, and it waits itself for the transactions that have written on the branch.

A transaction whose snapshot is older goes on reading the branch's rows, where a plain table that was truncated reads as empty.

In a `REPEATABLE READ` or `SERIALIZABLE` transaction it raises a serialization failure rather than leave a row its own transaction would go on reading, as it would after another transaction deleted a row on the branch, or updated one the branch had written, since the transaction's snapshot. A `TRUNCATE` that is its transaction's first statement takes that snapshot before it waits for the branch's writers.

### The search path of what it computes

A `TRUNCATE` on a branch runs the expressions of the table's indexes and generated columns as the table's owner under the search path `pg_catalog, pg_temp`. So a function in one of them that finds another function through the search path raises an error.

## SELECT ... FOR UPDATE and the other row locks

A lock taken on a branch holds up the sessions of that branch that write or lock the row, and not a write or a lock on `main` or on another branch.

It is no change of the branch: `diff` does not show it and `merge` does not carry it.

Where one part of a statement locks a row that another part updates or deletes, such as two `WITH` queries, the one that runs first decides whether the lock returns the row. That is so on a plain table too, but on a branch it can be the other one.

### Inherited rows are copied to be locked

The first lock on a branch of a row it inherits copies the row into the branch's storage, where it stays. The statement copies every inherited row that its `FROM` and `WHERE` reach, also the ones past a `LIMIT`.

It copies every inherited row of the table:

- where a locking subquery reads a column of the query around it or a `WITH` query
- where the statement also writes in a `WITH` query that the locking part reads
- where a subquery that reads a column of the query around it has a `WITH` query of its own and reads it in an inner subquery with a `LIMIT`, an aggregate or a window
- where it calls a volatile function or reads a `TABLESAMPLE` without `REPEATABLE` in `FROM` or `WHERE`

A `FOR UPDATE` that names no table with `OF` locks the rows of a view or a subquery in `FROM` too, and then counts as a locking subquery without a `LIMIT`: every inherited row is copied.

### Waiting for another lock

While another transaction on the branch that made such a copy is open, the statement waits for it, also with `NOWAIT` and `SKIP LOCKED`. Above `READ COMMITTED` it raises `40001` where that transaction committed after the snapshot was taken.

A statement that waited so holds, until its transaction ends, every row it waited for, also one it did not return.

A `FOR UPDATE` or `FOR NO KEY UPDATE` that waits and has no `LIMIT` locks every row it reaches before it returns the first. So a cursor over one holds them all from its `DECLARE`, and above `READ COMMITTED` that `DECLARE` raises `40001` where another transaction has changed any of them since the snapshot. A plain table locks each row as it is fetched.

Otherwise rows that are already in the storage of the branch are locked as on a plain table.

An open transaction that has locked rows on a branch counts as one that has written there. A `TRUNCATE` and an `UPDATE` of a key column of any table on that branch wait for it, as do `merge` of the branch and a `TRUNCATE` of the locked table on `main`.

## Conditions and sources that are read twice

`FROM`, `USING`, `ON` and `WHERE` of an `UPDATE`, `DELETE`, `MERGE` or `SELECT ... FOR UPDATE` on a branch, and the conditions of the actions of a `MERGE`, are read twice.

A subquery that stands on its own and has a `LIMIT`, a window without `PARTITION BY` or an aggregate without `GROUP BY`, itself or in a `WITH` query of its own, is read once. A `WITH` query with one of them in it is computed as `MATERIALIZED`, also where it says `NOT MATERIALIZED`.

Any other source whose rows are a matter of chance can give the second reading other rows. An inherited row that only the second one reaches is then left unchanged without an error. Give such a source an `ORDER BY` that leaves no ties. Examples are:

- a `STABLE` function with a `LIMIT` inside
- a `LATERAL` source with a `LIMIT` over rows that its `ORDER BY` leaves tied
- a `DISTINCT ON`
- a source with a `LIMIT` beside a `FOR UPDATE` that is itself in a subquery

## Rows that a statement copies to the branch

A row copied and not changed is no difference of the branch.

An `UPDATE`, `DELETE` or `MERGE` on a branch copies every inherited row of the table into the branch's storage, or under row-level security every one the role's policies let it change, where its `FROM`, `USING`, `ON` or `WHERE`:

- calls a volatile function
- reads a `TABLESAMPLE` without `REPEATABLE`
- has a subquery that locks rows, except one that stands on its own and has a `LIMIT`
- has a subquery that reads a column of the query around it and has a `WITH` query of its own, read in an inner subquery with a `LIMIT`, an aggregate or a window

`MERGE` copies every inherited row its source joins, also one that no action changes. For its `WHEN NOT MATCHED BY SOURCE` actions it copies every inherited row their conditions reach: the whole table where one of them has no condition.

## Several sessions on one branch

Statements that write the same rows wait for each other.

An `UPDATE`, also as an action of a `MERGE`, that names a column of a unique index or of the primary key in `SET` locks its rows `FOR UPDATE` on a branch, also where the value stays as it was. Until its transaction ends, a `SELECT ... FOR KEY SHARE` of such a row and an `INSERT` that references it wait, and above `READ COMMITTED` they then raise `40001`. A plain table holds them back only where the value changes.

Two statements that each write several rows, an `UPDATE`, a `DELETE`, a `MERGE` or an `INSERT ... ON CONFLICT`, do not deadlock with each other for the rows they share, with [the exceptions below](#the-order-in-which-rows-are-locked).

### A joined write that waited

An `UPDATE ... FROM`, a `DELETE ... USING`, a `MERGE` or a joined `FOR UPDATE` that waited for a row joins the changed row to the source row it had joined before, as on a plain table, and does not read an enabled source again for it. There are these exceptions:

- Where a statement is the first on its branch to write an inherited row and waited for another transaction that changed it, it joins the row as that transaction left it, where a plain table keeps the row it had joined before. `DELETE FROM t USING e WHERE e.k = t.k` that waited for a change of `t.k` deletes the row if another row of `e` matches the new value. A `SELECT ... FOR UPDATE` that locks the rows of two tables, joined by a column that transaction changed in both, can leave out the pair it made. Run again it finds it
- Where such a statement reads that row through a second reference to the table as well, both references read the changed row. On a plain table the second one reads the row of the statement's snapshot
- A joined write or `SELECT ... FOR UPDATE` that waited for other transactions reads an enabled source again for each row it waited for, up to the row it had joined, where the statement calls a volatile function anywhere but in the values it sets or returns. It does so also where the statement reads an expression over the source from the inner side of an outer join, as in `LEFT JOIN (SELECT id, coalesce(n, 0) AS n FROM e) s`. A function is volatile unless it is declared `STABLE` or `IMMUTABLE`

### A key that was deleted and inserted again

A statement on a branch that waited for a transaction which deleted a row and inserted another at the same key reaches the new row, and an `UPDATE`, `DELETE` or `MERGE` acts on it. On a plain table it finds the old row deleted and passes the new one over.

### A key that another session is changing

The key of an inherited row that another transaction on the branch is changing raises `23505` at once. A plain table waits for that transaction, and takes the write where it goes on to delete the row.

### The order in which rows are locked

A write or a `FOR UPDATE` or `FOR NO KEY UPDATE` of several rows on a branch locks the rows it reaches in the order of the primary key before it writes the first, whichever order the statement names them in. A `MERGE` locks the rows that a `WHEN` changes and every inherited row that its `ON` matches.

In these cases the rows are not locked in that order, and two transactions that each take their rows in the order of the keys can deadlock (`40P01`) where they do not on a plain table:

- where the statement copies every inherited row of the table, as [above](#rows-that-a-statement-copies-to-the-branch)
- where a lock has `NOWAIT`, `SKIP LOCKED` or a `LIMIT` or is a `FOR SHARE` or `FOR KEY SHARE`
- where a `MERGE` changes rows both with and without a match in the source, or has a volatile function or a subquery that locks rows in the condition of a `WHEN MATCHED`
- where a `MERGE` deletes some rows, or sets a column of a unique index in them, and updates others without that, and another transaction holds a `FOR KEY SHARE` lock, as the check of a foreign key takes it
- where a trigger gives a row of an `INSERT ... ON CONFLICT` another key or value
- where an upsert adds new keys beside keys that another transaction added after the statement began

Outside these cases a `FOR UPDATE` cursor takes all its locks when it is declared, not row by row at `FETCH`. The `DECLARE` waits for another transaction that holds any of the rows, and above `READ COMMITTED` it raises `40001` for any of them changed since the snapshot. On a plain table the `FETCH` that reaches the row waits or raises.

### Reading a branch while it is merged

In `READ COMMITTED` a statement that began before a `merge` or `merge_from` moved its branch reads to its end the rows of before. Two kinds of read that start after the merge raise `40001` there:

- The read of a `STABLE` function that a statement calls which began before the merge
- A statement inside a PL/pgSQL function or a `DO` block, or a prepared one, that ran before the merge and runs again in the same transaction

In a `REPEATABLE READ` transaction that began before the merge every later read of the branch raises it. Run again in a new transaction, each of them succeeds.

## REPEATABLE READ and SERIALIZABLE

Above `READ COMMITTED`, these writes on a branch raise `40001`. A plain table takes them, or raises `23505` where the key is still held, and so does a new transaction:

- a write of a key that another transaction on the branch has given up or taken since the snapshot, also where the row is still at the key and was changed, or was locked and is one the branch inherits
- an `INSERT ... ON CONFLICT` of a unique value that an inherited row has given up since
- a `SELECT ... LIMIT ... FOR UPDATE` or another row lock with a `LIMIT`, where another transaction on the branch has changed a row past the `LIMIT` since
- an `UPDATE`, `DELETE`, `MERGE` or `INSERT ... ON CONFLICT`, also with `DO NOTHING`, that meets an inherited row which another transaction has locked since the snapshot, skipped with `DO NOTHING`, or [copied](#rows-that-a-statement-copies-to-the-branch) without changing it, as a `MERGE` copies each row that its source joins and a `FOR UPDATE` the rows past its `LIMIT`
- a write where another session has made a `DEFERRABLE` unique or exclusion constraint of the table, or changed the type of a column under one, since the snapshot
- a write where another session has made a unique index or an exclusion constraint on an expression or with a predicate since the snapshot
- a write of a value that another row has, where another session has made the unique index or exclusion constraint on it since the snapshot

Above `READ COMMITTED`, an `INSERT ... ON CONFLICT` on a branch raises `40001` where a row it meets was deleted or added by a transaction that committed after its snapshot.

Above `READ COMMITTED`, `drop_branch` raises `40001` where another session has written on the branch since the transaction took its snapshot.

`merge` and `merge_from` run under `READ COMMITTED` only. Above it they raise `0A000`.

Above `READ COMMITTED`, `diff`, `conflicts`, `conflicts_from`, `decided_from`, `history` and `resolve` raise `40001` where another session has added, dropped or renamed a column of a table they read since the transaction took its snapshot. Under `READ COMMITTED` a call that finds a table altered by another session since its statement began answers as of a moment after that, where the rest of the statement goes on reading as of its start.

What an `ALTER TABLE` does to a transaction with an older snapshot is under [After a rewrite](schema-changes.md#after-a-rewrite).

## Error messages that differ

- The error for a taken value of a unique index other than the primary key (`23505`) has no `DETAIL`, and that of an exclusion constraint does not name the values, for a role other than the owner when the row in the way is one the branch wrote
- For a role that cannot `SELECT` the whole table or that row security applies to, a `NOT NULL` or `CHECK` error on a branch has no `DETAIL`. A plain table shows the columns the role gave or may read, and none under row security
- The error of the `WITH CHECK OPTION` of a view of an enabled table has no `DETAIL` on a branch, for any role
