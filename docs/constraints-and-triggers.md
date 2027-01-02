# Constraints, foreign keys and triggers

What holds a write on a branch, which constraints wait for the merge into `main`, how foreign keys behave between rows of a branch, and which triggers fire.

- [What a write on a branch is checked against](#what-a-write-on-a-branch-is-checked-against)
- [Unique indexes and exclusion constraints](#unique-indexes-and-exclusion-constraints)
- [Keys WITHOUT OVERLAPS](#keys-without-overlaps)
- [Deferrable constraints](#deferrable-constraints)
- [Constraints that a branch does not hold](#constraints-that-a-branch-does-not-hold)
- [Foreign keys on a branch](#foreign-keys-on-a-branch)
- [Foreign keys where only one table is enabled](#foreign-keys-where-only-one-table-is-enabled)
- [Changing a referenced key](#changing-a-referenced-key)
- [Checks that wait for the commit](#checks-that-wait-for-the-commit)
- [Triggers on a branch](#triggers-on-a-branch)
- [Triggers that change or clear the way for a row](#triggers-that-change-or-clear-the-way-for-a-row)
- [Triggers that are refused on a branch](#triggers-that-are-refused-on-a-branch)
- [Triggers and rules in merge, merge_from and resolve](#triggers-and-rules-in-merge-merge_from-and-resolve)

What a merge does with foreign keys is under [Foreign keys in a merge](merging.md#foreign-keys-in-a-merge). Adding a constraint while branches exist is under [Adding and validating constraints](schema-changes.md#adding-and-validating-constraints).

## What a write on a branch is checked against

A write on a branch is checked against the table's primary key, its unique indexes and exclusion constraints, `NOT NULL`, `CHECK` constraints and the types of its columns.

`merge_from`, `resolve` with `'theirs'` and a `merge` into another branch are such writes too.

A row that the branch inserts or updates has to satisfy the `NOT NULL` and `CHECK` constraints, also those added `NOT VALID` (`23502`, `23514`, with a plain table's message). A row from before the constraint can be read, locked and deleted as it is.

Where a row that `merge_from`, `resolve` or `merge` into another branch would write breaks a constraint added `NOT VALID`, as a row of `main` from before the constraint can, they raise `23502` or `23514`. They change nothing until the row is put right on one of the two sides.

A `CHECK` that reads the whole row or `tableoid` is applied by `merge` alone.

## Unique indexes and exclusion constraints

The table's unique indexes and constraints hold on a branch among the rows a branch reads, its own and the ones it inherits. A write that would leave two rows with one value raises `23505` with the table's constraint name and a plain table's message.

Held in the same way are:

- indexes on expressions
- partial indexes
- `NULLS NOT DISTINCT`
- columns of an enum, or of a domain over an enum or a type of PostgreSQL's own

An exclusion constraint is held with `23P01`. That is so also where it needs the operator classes of an extension, such as `EXCLUDE USING gist (room WITH =, during WITH &&)` with `btree_gist`.

A unique index that branches hold is refused when it is made, with the branch named, while a branch reads two rows with one value.

While `CREATE UNIQUE INDEX CONCURRENTLY` makes one on an expression or with a predicate, each row written on a branch reads the history from end to end, and a role that may not read every row gets `0A000`.

Where a `CREATE UNIQUE INDEX CONCURRENTLY` is cancelled near its end, that stays so, or, for an index on columns alone too, a write on a branch raises `0A000` with the index named. `REINDEX INDEX CONCURRENTLY` of the index ends either.

While `DROP INDEX CONCURRENTLY` of a unique index waits for the statements that use the index, and after one that was cancelled in that time, a branch is held to the index, as a plain table is. A value written on a branch under it then reads the rows of the branch from end to end, and for an index on an expression or with a predicate it raises `0A000` for a role that may not read every row.

From then on the index holds no table to its values. The statement still drops the copy of the index on the rows of the branches, for which it waits until the transactions that use the table or those rows have ended. Until then a branch can come to read one value in two rows, and a write there of the second of them, or of both, raises `23505`. So does one that gives two rows of the branch one value. Where the statement is cancelled in that time, that stays so until `REINDEX TABLE CONCURRENTLY` of the table, or an `ALTER TABLE` that changes its columns, drops the copy. Making the index again, under any name, asks the branches as it does elsewhere.

[Constraints that a branch does not hold](#constraints-that-a-branch-does-not-hold) lists the exceptions.

## Keys WITHOUT OVERLAPS

A primary key or a unique constraint `WITHOUT OVERLAPS` holds on a branch. A write that would leave two rows whose periods overlap raises `23P01`, and one that leaves an empty period `23514`, as on a plain table.

Under a primary key, one `UPDATE` can move a row onto the period that another row leaves in the same statement, which a plain table refuses.

Rows that overlap only once two branches come together raise `23P01` in `merge` or `merge_from`, which then takes nothing. `conflicts` and `conflicts_from` do not list them.

## Deferrable constraints

A `DEFERRABLE` constraint is asked on a branch when it is on a plain table: at the end of the statement, or at the commit or at `SET CONSTRAINTS`. So one `UPDATE` can exchange two values, and under `INITIALLY DEFERRED` two can.

`create_branch`, `merge` and `merge_from` raise `23505` or `23P01` in a transaction that has left two rows with one value under a `DEFERRABLE` constraint and not repaired it yet, where the branch would go on reading them.

After an `UPDATE` that changes the primary key on a branch, `ALTER TABLE` is refused (`55006`) while such a constraint waits for the commit, also where no other row had the value and a plain table takes it. `SET CONSTRAINTS ALL IMMEDIATE` before it asks at once.

Two transactions that write one value on a branch at the same moment can deadlock (`40P01`) under a `DEFERRABLE` unique or exclusion constraint where they do not on a plain table.

## Constraints that a branch does not hold

These unique indexes and exclusion constraints are not held on a branch. `merge` into `main` writes the table itself, which applies them then and takes nothing of the merge when a row breaks one:

- a unique constraint `WITHOUT OVERLAPS` that is `DEFERRABLE`
- an index with an operator class, a column or an expression of a type that is not PostgreSQL's own, such as `citext`, a range or composite type of yours or an array of an enum. Held all the same are enums, columns of a domain over an enum or a type of PostgreSQL's own, for an exclusion constraint what an extension brings, and the index of a key `WITHOUT OVERLAPS`
- an index on an expression that ends in a cast to a domain
- an index whose expression or predicate reads the whole row
- an index of 32 columns
- a `UNIQUE NULLS NOT DISTINCT` constraint that is `DEFERRABLE` and has 32 columns or more when each key column of an array type is counted twice
- an exclusion constraint `USING hash` or `USING spgist` with an operator that neither the default btree equality nor the default gist operator class of its type has

No branch is asked when such an index or constraint is made. It is made also where a branch reads two rows with one value, and the merge of that branch into `main` raises `23505` or `23P01` until one of the two is changed.

A `merge` into another branch does not ask it either.

## Foreign keys on a branch

A foreign key is held among the rows a branch reads, with its `ON DELETE` actions, `MATCH FULL`, `DEFERRABLE` and `SET CONSTRAINTS` as on a plain table.

A key with `PERIOD` is held by `merge` into `main` alone.

A statement that deletes several rows can take them in another order than on a plain table. So where one row's `CASCADE` removes the row that references another of them, a `NO ACTION` key can raise `23503` where it does not on a plain table, and the other way round.

The check of a new row locks the row it references, which [copies it to the branch](reading-and-writing.md#inherited-rows-are-copied-to-be-locked). So two sessions that insert rows referencing the same inherited rows in opposite orders can deadlock (`40P01`).

An `UPDATE` of a row's own key checks what the row references again, also where the key is `NOT VALID` and the reference was broken before.

`ALTER CONSTRAINT ... NOT DEFERRABLE` and `NOT ENFORCED` are refused (`55006`) in a transaction that deleted a row of the referenced table or changed its key on a branch, also where a plain table takes them. `NOT DEFERRABLE` waits for the transactions that read or wrote the referenced table on a branch, and can deadlock with one that wrote it (`40P01`).

`create_branch` is refused (`23503`) in a transaction that has broken a `DEFERRABLE` key and not repaired it yet.

### Inside the action of a key that references a plain table

A trigger, or a function in a default, a check or a generated column, can run inside the `CASCADE`, `SET NULL` or `SET DEFAULT` action of a foreign key that references a table that is not enabled. On a branch a statement that reads or writes an enabled table from there raises an error. A statement whose plan the session kept from a run outside such an action, as a PL/pgSQL function's is, is not refused there and reads and writes the branch.

A rule that fires inside such an action is refused when its action or its condition names an enabled table, and so is any rule of an enabled table.

## Foreign keys where only one table is enabled

Where only one table of a foreign key is enabled, the other has the same rows on every branch.

A write of that other table is checked against `main` and not against branches. The `ON UPDATE` and `ON DELETE` actions of the key change the rows of `main`, from a session on a branch too, and leave the rows a branch reads as they were. So a branch that has deleted a row can read a row of the other table that references it.

From a session on a branch, an action that would move a row into an enabled partition raises `0A000`.

Adding or validating the key and `ATTACH PARTITION` are stricter and ask every branch, as under [Adding and validating constraints](schema-changes.md#adding-and-validating-constraints).

A branch cannot delete a row that the other table references or change the key of one, whatever the actions of the key are (`23503`).

Where the other table gets a row that references one the branch had deleted before, `merge` of the branch raises `23503` until one of the two is undone.

A row of the other table cannot reference a row that only a branch has (`23503`): merge the branch first.

The other table has no branches, so a row deleted from it is gone for a branch too. A row that references it stays on the branch, whether the branch wrote it or still reads it from before `main` deleted it. Neither `merge` nor `resolve` writes such a row to `main` (`23503`).

## Changing a referenced key

A foreign key with `ON UPDATE RESTRICT` refuses the `UPDATE` of a referenced key with `23001` as on a plain table, also where another row takes the old key in the same statement.

An `UPDATE` that changes a primary key raises `0A000` on a branch while an enabled table references the table by a foreign key with `ON UPDATE CASCADE`, `SET NULL` or `SET DEFAULT`, also one to another key. A primary key that is equal and written differently is a changed one. Another key can be changed, and the action follows it as on a plain table.

So does a `merge` into another branch of one that deleted a row and inserted it again with a key that is equal and written differently, as `'ann'` and `'Ann'` of type `citext`.

## Checks that wait for the commit

`CREATE INDEX` and `ALTER TABLE` work in a transaction that has updated the table on a branch, as in a migration that fills a column and then indexes it.

A row that the transaction wrote once, with its foreign key columns left as they were, leaves no check of a `DEFERRABLE` key waiting that would refuse them (`55006`). One that it writes a second time does, as on a plain table. A row that got another reference is checked when a plain table checks it.

### What is refused while a check waits

While such a check, one of a `DEFERRABLE` unique or exclusion constraint, or a deferred trigger waits, these are refused with the table named (`55006`), as on a plain table:

- `CREATE INDEX` with `UNIQUE` or on columns alone
- `CLUSTER`, and `REPACK`, which PostgreSQL 19 adds
- `TRUNCATE`
- `DROP TABLE`
- `ALTER TABLE ... DROP CONSTRAINT`
- an `ALTER TABLE` that adds, drops or rewrites a column or gives the table to another owner

`SET CONSTRAINTS ALL IMMEDIATE` runs what waits, and they go through after it.

### What is refused where a plain table takes it

- Where a foreign key is `INITIALLY DEFERRED`, the check after an `UPDATE` of a row's own key waits for the commit. One of the statements above is refused (`55006`) later in that transaction where a plain table takes it
- `RENAME CONSTRAINT` of a `CHECK` constraint is refused (`55006`) while a check of the table waits on a branch
- `TRUNCATE` on another branch is refused (`55006`) while a check of the table waits on a branch

### What goes through where a plain table refuses it

What waits is still checked after these.

- `TRUNCATE` on `main` while a check waits on a branch, and on a branch while a check waits on `main`
- `ALTER TABLE` with `SET DEFAULT`, `OWNER TO` the role that owns the table already, a storage parameter, `ENABLE ROW LEVEL SECURITY`, `DISABLE TRIGGER`, `VALIDATE CONSTRAINT` of a foreign key, a new `CHECK` or foreign key, or `ALTER CONSTRAINT ... DEFERRABLE INITIALLY IMMEDIATE`
- a `CREATE INDEX` without `UNIQUE` that has an expression or a `WHERE`, or is defined as one the table has
- `CREATE INDEX IF NOT EXISTS` with the name of an index that is there

## Triggers on a branch

The table's triggers fire on a branch for the writes made there.

An `AFTER` trigger of a write on `main`, deferred or not, writes on the branch the session is on when it fires. Where the session has moved to a branch before, as with `UPDATE ... RETURNING set_config('rowbranch.branch', 'b', false)` or a `SET` ahead of the `COMMIT`, what it writes goes to that branch. The triggers of a write on a branch write there wherever the session has moved.

These differ from a plain table:

- the rows of one statement can reach the row triggers, and come from its `RETURNING`, in another order
- a `BEFORE ... FOR EACH STATEMENT` trigger of a statement whose source is a `WITH` query that writes to the same table fires after that write
- an `AFTER ... FOR EACH ROW` trigger that another trigger drops, renames or gives another function during the statement is no longer called, or is called as it is by then
- `ALTER TABLE ... DISABLE TRIGGER` and `ALTER COLUMN ... SET DEFAULT` go through on a branch while a deferred trigger or key check waits for the commit, which still comes then, where a plain table refuses the statement (`55006`)

### A log that a trigger writes

A table that triggers fill, such as an audit log, can be enabled or not:

| | Log not enabled | Log enabled |
|---|---|---|
| A write on a branch | Its line is in the log of every branch at once, and stays when the branch is dropped without a merge | Its line is on that branch, and comes to `main` with the merge |
| A merge | Writes no line, as it fires no trigger | Carries the lines of the branch over |
| A row that a review refuses | Its line stays | Its line is merged unless it is refused too |
| `merge_from('main')` by a role [bound to a branch](roles.md#functions-for-a-bound-role) | Works | Raises `42501` once `main` has new lines, unless the role may insert into the log itself |

Leave it as it is where the log has to tell who wrote what, on any branch. A column tells the lines of the branches apart, and holds an empty text or NULL for a write on `main`:

```sql
ALTER TABLE audit ADD COLUMN branch text;
ALTER TABLE audit ALTER COLUMN branch SET DEFAULT current_setting('rowbranch.branch', true);
```

Enable it where the log has to tell how the rows of `main` came about.

### Switching triggers off

`ALTER TABLE ... DISABLE TRIGGER ALL` and `ENABLE TRIGGER ALL` on an enabled table need a superuser, as on a table with a foreign key: the extension's own triggers on the table are system triggers.

`DISABLE TRIGGER ALL` switches off the table's triggers and foreign-key checks and leaves the extension's triggers firing, so the history is still kept and a branch reads what it read before.

A superuser's switch of one of the extension's own triggers by name reports `ALTER TABLE` and leaves the trigger firing.

## Triggers that change or clear the way for a row

A trigger, or a function in an `UPDATE` or in an `INSERT` without `ON CONFLICT`, can clear the way for the row being written. Where it deletes the row that holds the key, the unique value or the range, or gives that row another value, the new row takes its place, as on a plain table. Another session that writes the same key or value waits until the one that deletes the row commits or rolls back.

A `BEFORE INSERT` trigger can give the row another key or value. `INSERT ... ON CONFLICT` answers for what the trigger left, as on a plain table: `DO UPDATE` updates the row that holds it, and `DO NOTHING` skips the new one, also where the branch only inherits that row.

## Triggers that are refused on a branch

These raise `0A000` on a branch:

- an `UPDATE` that changes a key of a table with a trigger on `UPDATE`
- a `BEFORE UPDATE` trigger that returns the row with another key, or with another value in a column that a generated key is made of
- a `FOR EACH ROW` trigger that names a transition table
- a trigger whose `WHEN` condition reads a system column other than `tableoid`

## Triggers and rules in merge, merge_from and resolve

`merge`, `merge_from` and `resolve` fire none of the table's triggers for the rows they carry over. So a total that a trigger keeps, in another row or in the row itself, is not brought up to date by `resolve`: after deciding the rows and merging, set it by hand.

A row that the merged branch did not hold and that an `ON UPDATE` action of a foreign key changes during the merge is changed there for the first time. Its triggers fire as on a plain table, also those of the statement, whose transition tables hold such rows alone. A deferred trigger of such a row of `main` fires at the commit, on the branch the session is on by then.

The triggers of the rows that an `ON UPDATE` action changes because of `resolve` with `'theirs'` fire in the same way, and one that raises an error refuses the call. None fires for the rows that [go along with a deleted row](merging.md#taking-a-deleted-row).

Where such an action changes a key of a table with a trigger on `UPDATE`, a `merge` into a branch and a `resolve` there raise `0A000`.

`merge` and `merge_from` raise an error for a branch that changed a table with an `INSERT`, `UPDATE` or `DELETE` rule on the commands the merge needs. `enable` takes the table, and the merge goes through while the rule is disabled. Where the branch inserted a row, an `UPDATE` rule stops the merge even while it is disabled (`0A000`), as PostgreSQL takes no `INSERT ... ON CONFLICT` on such a table: drop the rule for the merge.
