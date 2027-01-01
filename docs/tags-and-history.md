# Tags, history and old versions

How to keep a name for what `main` holds now, how to see one row over time, and what deletes the versions of rows that nobody reads any more.

- [Tags](#tags)
- [The history of one row](#the-history-of-one-row)
- [Which calls delete old versions](#which-calls-delete-old-versions)
- [When a version goes](#when-a-version-goes)
- [What these calls wait for](#what-these-calls-wait-for)
- [prune](#prune)
- [How much the history holds](#how-much-the-history-holds)

## Tags

`create_tag`, `drop_tag` and `tags()` make, drop and list tags.

A session on a tag reads every enabled table as `main` was at the moment the tag was made.

A table enabled after the tag was made raises `55000` there, since what it held then was not kept.

A tag cannot be written, and no branch can be made from one.

What a session that reads a tag gets when another drops it is under [Making and dropping branches](reading-and-writing.md#making-and-dropping-branches).

### Comparing a tag with now

`diff` is for branches: a tag holds no changes. A function with a `SET rowbranch.branch` clause reads a tag or another branch beside what the session reads, in one statement:

```sql
CREATE TABLE accounts (id int PRIMARY KEY, owner text, balance int);
INSERT INTO accounts VALUES (1, 'ana', 100), (2, 'ben', 50), (3, 'cy', 75);
SELECT rowbranch.enable('accounts');
SELECT rowbranch.create_tag('month end');
UPDATE accounts SET balance = 60 WHERE id = 2;
DELETE FROM accounts WHERE id = 3;
INSERT INTO accounts VALUES (4, 'dee', 20);
CREATE FUNCTION accounts_at_month_end() RETURNS SETOF accounts
  LANGUAGE sql STABLE SET rowbranch.branch = 'month end'
  AS 'SELECT * FROM accounts';
SELECT id, was, now
  FROM accounts_at_month_end() was FULL JOIN accounts now USING (id)
 WHERE was IS DISTINCT FROM now ORDER BY id;
```

```text
2|(2,ben,50)|(2,ben,60)
3|(3,cy,75)|
4||(4,dee,20)
```

The function runs its own query to the end, so it reads the whole table also where the statement wants one row of it. Write a condition that should use an index inside the function.

[What main changed since a branch last took it](merging.md#what-the-branch-it-was-made-from-changed) is found in the same way.

## The history of one row

`history(table, key)` shows the row as each tag made since the table was enabled saw it, and as it is now on `main`, also when the session is on a branch.

## Which calls delete old versions

`drop_branch`, `drop_tag`, `merge` and `merge_from` delete every version of a row, in all enabled tables, that no branch and no tag reads any more, also those that none ever read.

[`prune`](#prune) does the same without dropping or merging anything.

An application whose sessions make and drop branches and tags with no moment in between has to call `prune()` now and then, which waits for the transactions that these calls do not wait for, or its histories keep growing.

## When a version goes

What the branch or tag read that such a call drops or merges itself is left to the next of these calls or to `prune()`, and so is what the call's own transaction wrote. After the last drop, a `prune()` deletes what remains.

The call that comes next deletes it once no transaction can see that branch or tag any more. A transaction that was open as the drop or merge committed still may, also where it only reads. So beside a long transaction of the same database, or one that has written in another database of the server, the versions of every branch and tag dropped since it began stay until it ends. A prepared transaction counts as open.

A version that another transaction is writing over, and a table that another holds locked against writes, are left to the next call too.

## What these calls wait for

To delete versions they wait for no one. While another transaction that has made, dropped or merged a branch or a tag is open they delete none, and the next call that no other overlaps deletes them.

Where a `SERIALIZABLE` transaction that has read `tags()` or `branches()` writes an enabled table on `main` while another one calls `drop_tag` or `drop_branch`, the one that commits later raises `40001` and is to be run again.

## prune

`prune(table)` and `prune()` delete every version of a row that no branch and no tag reads, as a drop does, in one table or in all that the role owns.

It is for the owner of the table, a member of that role, or a superuser. `prune()` passes over the tables of others.

What every branch and tag that is left reads, and what `diff`, `conflicts`, `merge` and `history` say, stays as it was. `history` shows the rows that tags saw, and those stay.

It deletes versions whatever the table's row-level security policies say, since those are no rows that anyone reads.

The space is free for new versions after a `VACUUM`, by autovacuum or by hand.

### prune beside other sessions

It can run beside sessions that read and write the table or make branches and tags.

Unlike a drop it waits for the transactions that have made, dropped or merged a branch or a tag and are still open when it starts, and not for a transaction that only writes. A version that another transaction is writing over is left to the next call, and so are those that its own transaction made.

As for a drop, what a branch or a tag read stays while a transaction may still see it, also one that `prune` waited for, and the calling transaction itself where it dropped or merged it.

Call it in a transaction of its own. In one that has written, made a branch or a tag or called `prune` before, it can deadlock (`40P01`) with a session that it waits for.

`prune()` locks one table after another, so also alone it can deadlock with a transaction that alters two enabled tables.

To an `ALTER TABLE` or `CREATE INDEX` in another session it is a write to the table: they wait for its transaction.

## How much the history holds

The history keeps one record for each row inserted on `main`, and one more for the row's first change or deletion after that and after each later branch, tag or merge.

While no branch and no tag is made, dropped or merged, nothing deletes them. So the history of a table that rows pass through, such as a queue, grows in `rowbranch_storage` until the next of these calls or `prune`.

Beside the row, a record takes about 40 bytes in an index on the key where that is an `integer`, and about 60 where it is a `uuid`.

What the history costs in time is under [How fast it is](performance.md).
