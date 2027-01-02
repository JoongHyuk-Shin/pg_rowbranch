# Backup, upgrade and replication

What `pg_dump`, `pg_basebackup`, `pg_upgrade` and logical replication do with branches, how partitioned tables and inheritance go together with them, and what differs on a server that does not preload the library.

- [pg_dump](#pg_dump)
- [pg_basebackup](#pg_basebackup)
- [pg_upgrade](#pg_upgrade)
- [Logical replication](#logical-replication)
- [Standby servers and read-only transactions](#standby-servers-and-read-only-transactions)
- [Partitioned tables and inheritance](#partitioned-tables-and-inheritance)
- [A server that does not preload the library](#a-server-that-does-not-preload-the-library)

## pg_dump

`pg_dump` does not carry branches. In the restored database an enabled table is a plain table with the rows of `main`, and there is no branch and no tag.

Run it with `-N rowbranch_storage`, which leaves out the extension's storage relations:

```sh
pg_dump -N rowbranch_storage -Fc shop > shop.dump
```

Without the option the file holds the rows of the branches and of the history, also values that were changed, deleted or refused since. The restored database keeps them in plain tables and views that nothing reads. `enable` and `create_branch` replace those whose name they need, and `DROP EXTENSION` asks for `CASCADE` (`2BP01`) while one is left.

A session that sets `rowbranch.branch` to a branch's old name reads the rows of `main` there.

The rules of `set_merge_rule` are carried, and count once the table is enabled again. So are the [bindings of roles](roles.md#when-the-branch-is-dropped-or-the-database-restored).

### Running it

- For a role whose setting names a branch `pg_dump` fails (`55000`). Run it with `PGOPTIONS='-c rowbranch.branch='`
- A table owner without `USAGE` on schema `rowbranch` runs it with `-N rowbranch` besides. The merge rules are then not in the file, and the restore reports that schema `rowbranch` is not there: run `CREATE EXTENSION` afterwards
- Without `-N rowbranch_storage`, `pg_dump` fails for a table owner who may not read that schema. A restore can report an error for the history of a table with a column of a `NOT NULL` domain that was rewritten beside a branch or a tag, or with a unique index whose expression [raises an error on a version](performance.md#expressions-that-raise-an-error) the history keeps

## pg_basebackup

A `pg_basebackup` of the server carries everything: branches, tags, the history and the decisions of `resolve`. The server restored from it, also to a point in time, has them as they were at that moment and goes on with them. It needs the library preloaded too.

To keep branches, take such a backup beside the `pg_dump`.

## pg_upgrade

`pg_upgrade` does not carry branches or tags either: merge what is to be kept before it.

Afterwards a table that was enabled holds the rows of `main`, and a session with `rowbranch.branch` set gets `55000` for it until it is enabled again, or given up with `disable`. That takes a new server that preloads the library: on one that does not, such a session reads and writes the rows of `main`. So set `shared_preload_libraries` there before anybody connects.

`branches()` and `tags()` still list the names. `merge`, `diff`, `create_branch` from one of them and `enable` raise `55000` until `drop_branch`, on a branch made from another before that other, and `drop_tag` have taken all of them off the list.

`DROP TABLE` alone leaves the storage relations of such a table in the database: call `disable` on it first.

## Logical replication

Logical replication carries the rows of `main`. A `rowbranch.branch` that a database or a role sets means nothing to a subscription, on either side.

A publication `FOR ALL TABLES` publishes the extension's own tables too, under names of the publisher's database, and a subscriber stops with an error for them, with the extension or without it. Publish the tables or their schemas by name.

A publication `FOR ALL SEQUENCES`, which PostgreSQL 19 adds, publishes the two sequences of schema `rowbranch` too. A subscription leaves them out on a server that preloads the library. A role that is not a superuser needs `USAGE` on schema `rowbranch` of the subscriber to create it, or `CREATE SUBSCRIPTION` raises `42501`. In a database without the extension `CREATE SUBSCRIPTION` raises `3F000` for them.

A copy of the whole database, as `pg_createsubscriber` makes one, has the same names. Where a superuser owns the subscription, it leaves the rows of these tables out and its branches are its own, until a table is enabled on the publisher or disabled on the subscriber.

A published `TRUNCATE ... RESTART IDENTITY` of an enabled table restarts the sequence of the subscriber.

## Standby servers and read-only transactions

On a hot standby that preloads the library a session reads branches and tags as on the primary, and `diff`, `conflicts`, `history`, `branches` and `tags` answer.

Branches and tags are made on the primary. On the standby, and in a `READ ONLY` transaction of any server, every call that writes, as `enable`, `create_branch`, `create_tag`, `drop_branch`, `merge` and `prune`, and every write to an enabled table raise `25006`.

## Partitioned tables and inheritance

`enable` refuses a partitioned table, a partition and a table with inheritance children, see [Tables that enable refuses](enabling-tables.md#tables-that-enable-refuses).

What a statement through an inheritance parent or a partitioned table does on a branch is under [Statements that raise an error on a branch](reading-and-writing.md#statements-that-raise-an-error-on-a-branch).

What `ATTACH PARTITION` and `DETACH PARTITION` ask about foreign keys between a partition and an enabled table is under [ATTACH PARTITION and DETACH PARTITION](schema-changes.md#attach-partition-and-detach-partition).

## A server that does not preload the library

`CREATE EXTENSION` and every write to an enabled table raise `55000`.

A session with `rowbranch.branch` set reads `main` without an error until something in it loads the library.

Until then these do not ask the branches there either, so a branch can then read a row that breaks the key:

- `ATTACH PARTITION`
- `VALIDATE CONSTRAINT` of a key of a partition
- with `event_triggers = off`, `DETACH PARTITION` and every `VALIDATE CONSTRAINT`

Nor is an `ALTER TABLE` refused there that gives a column under a unique or an exclusion constraint a type that is not PostgreSQL's own and does not rewrite the table, although no branch holds the constraint from then on.

What a role that `bind_role` holds can do on such a server is under [Ways to live data that stay open](roles.md#ways-to-live-data-that-stay-open).
