# How fast it is

What an enabled table costs: writes on `main`, writes and reads on a branch, drops and merges, and DDL beside branches.

- [Writes on main](#writes-on-main)
- [Writes on a branch](#writes-on-a-branch)
- [Unique indexes and exclusion constraints on expressions](#unique-indexes-and-exclusion-constraints-on-expressions)
- [Reads on a branch or a tag](#reads-on-a-branch-or-a-tag)
- [Planning on a branch](#planning-on-a-branch)
- [Drops and merges](#drops-and-merges)
- [Deciding conflicts](#deciding-conflicts)
- [Making and validating constraints](#making-and-validating-constraints)

## Writes on main

A statement that writes many rows on `main` takes longer than on a plain table, as each row is also recorded in the history. With both in memory, statements of 10,000 short rows took this many times as long as on a plain table:

| Statement | On `main` of an enabled table |
|---|---|
| `DELETE` | about nine to twelve times |
| `INSERT` | about one and a half to two times |
| `UPDATE` | up to about twice |

A write on `main` beside a branch or a tag also writes the history and its index. So where those do not fit in memory, reads from disk slow it sooner than they slow a write to a plain table.

## Writes on a branch

On a branch such a statement costs more, as a row it deletes or changes is written beside the table, with its index entries and a record of its own.

In statements of 10,000 short rows, with everything in memory, on a server with 12 CPUs, PostgreSQL 18.7 and `shared_buffers = 1GB`:

| Statement | On a branch, against a plain table |
|---|---|
| `DELETE` | 25 to 30 times as long, 8 to 10 microseconds a row. On `main` it took 3 to 4 microseconds. A plain table only marks the row |
| `INSERT` | about two and a half to four and a half times as long |
| `UPDATE` | about two and a half to four times as long |

Under a key `WITHOUT OVERLAPS` that is `NULLS NOT DISTINCT`, each row written on a branch with a NULL in the key reads the index of the key from end to end.

### The first job a worker takes from a queue

`SELECT ... FOR UPDATE SKIP LOCKED LIMIT 1` over a table of waiting jobs copies [every waiting job](reading-and-writing.md#inherited-rows-are-copied-to-be-locked) to the branch the first time. Other workers on the branch wait for that, also with `SKIP LOCKED`, until its transaction ends.

With 100,000 waiting jobs the first statement on a branch took 1.2 seconds and 24 MB for that branch, and the later ones 1 to 32 ms. On a plain table one took 3 ms. This was a build of PostgreSQL 18.7 with assertions, which is slower than an ordinary one, on a laptop with 16 CPUs under other load and `shared_buffers = 256MB`.

Take one job and commit before the workers of a branch start. A condition that reaches fewer rows copies fewer.

## Unique indexes and exclusion constraints on expressions

A unique index or an exclusion constraint on an expression has no copy beside the table's history. So each row written on a branch under it reads the history from end to end, and the write slows as the history grows.

### Expressions that raise an error

The expression runs on the versions of rows that the history keeps for the branch, inside the index's predicate.

- Where it raises an error on a version that the branch reads, the index cannot be made
- Where it raises one on a version that the branch has written over, the index is made and each write on the branch under it raises that error
- Where it raises one on a row that a branch left to the branches made from it when it took a merge, the index cannot be made either, even if each of them has written over that row

Where the predicate calls a function whose `COST` is above 1000, or for an exclusion constraint one that costs more than the constraint's own operator and expression, as a PL/pgSQL function does unless told otherwise, the expression may run on rows outside the predicate. An error it raises there fails the write.

## Reads on a branch or a tag

A read of an enabled table on a branch or a tag uses the table's indexes for a condition that compares a column with a value the statement gives.

A join, `IN (SELECT ...)`, `ORDER BY` with `LIMIT`, `max` and `min` read the whole table there.

## Planning on a branch

A session plans its first statement of each kind on a branch in some milliseconds more than on a plain table, and again after a branch is made or dropped.

A statement that is sent as text is planned each time, as on a plain table. On a branch the planning takes most of the time of a read of one row by its key, and a prepared statement or one in a PL/pgSQL function, whose plan the session keeps, takes a fraction of it.

It keeps about 25 kB for each branch and table it has read together, until a branch is made or dropped or the session ends.

## Drops and merges

`drop_branch`, `drop_tag`, `merge` and `merge_from` take longer the longer the histories of the enabled tables are, also those of tables that nothing was changed in: to find [the versions to delete](tags-and-history.md#which-calls-delete-old-versions) they read each history once from end to end.

How many branches and tags there are adds little to that, except where many were made while an older transaction that writes was open: each version that a statement of its own made or ended meanwhile is then compared with each of them.

On a server with 12 CPUs, PostgreSQL 18.7 and `shared_buffers = 1GB`, a history of 1,000,000 versions that a branch or a tag still reads adds about 30 ms to each call, and a call that deletes 1,000,000 versions takes 210 to 730 ms.

The first of these calls after rows were loaded into `main`, or passed through it, with no branch and no tag deletes a version for each row of it, and writes WAL for each. `prune()` right after the load takes that on instead.

A call that deletes versions of a table counts as a write to that table: until its transaction ends, an `ALTER TABLE` or `CREATE INDEX` of it in another session waits.

A write on `main` goes past it, unless it changes a row at the very moment that such a call, or `prune()`, deletes the version kept of that row. Then it waits for the transaction of the call, and where that one goes on to write the same row, one of the two fails with a deadlock (`40P01`).

## Deciding conflicts

`resolve` decides one row a call. The time grows with the number of conflicts and with the foreign keys around the table, and hardly with the size of the table. Measured under the conditions of [the queue above](#the-first-job-a-worker-takes-from-a-queue), all rows in one statement:

| Conflicts | Decided | All of them | Each |
|---|---|---|---|
| 200 in one table of 5,000 rows | `'mine'` | 1.9 s | 9 ms |
| the same | `'theirs'` | 4.5 s | 22 ms |
| 1,000 in a parent of 10,000 rows and a child of 30,000 | `'theirs'` | 43.6 s | 44 ms |
| 1,000 in a parent of 100,000 rows and a child of 300,000 | `'theirs'` | 51.4 s | 51 ms |
| 110 in 13 enabled tables | `'mine'` | 10.3 s | 94 ms |

## Making and validating constraints

Making or validating a unique index, a `CHECK` or a `NOT NULL` asks every branch about its rows, so the statement takes longer with each branch.

- For a `NOT NULL` that is about the rows the branch reads apart from `main`: its own, and those `main` has changed since
- A unique index and a `CHECK` ask about those rows alone in a table of more than 5,000 rows of which they are less than about an eighth, and otherwise read the whole table once for the branch. A `CHECK` also reads it whole for the one branch that reads the fewest rows apart
- A foreign key and an exclusion constraint always read it whole

A unique index reads the whole table for each branch as well where it

- is `NULLS NOT DISTINCT`,
- has both an expression and a `WHERE`,
- uses a function, an operator or a type PostgreSQL does not come with,
- or is made without `CONCURRENTLY` on a table updated while an older transaction was open.

So does a `CHECK` on a table whose primary key was made that way or is `WITHOUT OVERLAPS`.

`ADD CHECK` and `SET NOT NULL` block every read of the table until they end. Adding the constraint `NOT VALID` and validating it afterwards blocks no read on `main`.

Adding an exclusion constraint or a key `WITHOUT OVERLAPS` compares each row that a branch reads differently from `main` with every row of the branch. So where a branch differs in most of a large table it takes far longer than adding a unique constraint does.
