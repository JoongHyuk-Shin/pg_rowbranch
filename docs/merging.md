# Changes, conflicts and merging

How to see what a branch changed, which rows are in conflict, how to decide them, and what `merge` and `merge_from` write.

- [What diff shows](#what-diff-shows)
- [The two directions: merge and merge_from](#the-two-directions-merge-and-merge_from)
- [How two changed rows are combined](#how-two-changed-rows-are-combined)
- [What counts as the same value](#what-counts-as-the-same-value)
- [Listing conflicts](#listing-conflicts)
- [Deciding conflicts](#deciding-conflicts)
- [Refusing a change](#refusing-a-change)
- [How long a decision holds](#how-long-a-decision-holds)
- [Deciding with the rows as they were shown](#deciding-with-the-rows-as-they-were-shown)
- [Columns that never clash](#columns-that-never-clash)
- [Columns that add up](#columns-that-add-up)
- [Foreign keys in a merge](#foreign-keys-in-a-merge)
- [Deleted rows and the rows that reference them](#deleted-rows-and-the-rows-that-reference-them)
- [Unique values in a merge](#unique-values-in-a-merge)
- [Merges that are refused](#merges-that-are-refused)
- [Finishing a review while others write](#finishing-a-review-while-others-write)
- [Rules over several rows](#rules-over-several-rows)
- [A branch that takes main every night](#a-branch-that-takes-main-every-night)
- [Merging inside a larger transaction](#merging-inside-a-larger-transaction)

The [walkthrough](../README.md#walkthrough) shows the calls one after the other. What a role needs for them is under [Privileges](roles.md#privileges).

## What diff shows

`diff('b')` lists the rows that `b` changed against the branch it was made from, before and after.

`old_row` is the row that the two last had in common, when `b` was made or at the last merge between them. What the branch it was made from has changed since does not show in it. To see the rows a merge would give, merge and take it back:

```sql
BEGIN;
SELECT rowbranch.merge('b');
SELECT * FROM accounts ORDER BY id;
ROLLBACK;
```

The rows it writes stay locked until the `ROLLBACK`.

`diff`, `conflicts`, `conflicts_from` and `decided_from` write the dates in the rows in the ISO style, those in ranges too, whatever `DateStyle` is.

A `VIRTUAL` column can fail to be computed for a row, such as `amount / share` where `share` is 0. `diff`, `conflicts`, `conflicts_from`, `decided_from` and `history` show such a row without that column (one that is NULL is there, as `null`), and every other column and row as usual. `merge`, `merge_from` and `resolve` take such a row like any other.

### What the branch it was made from changed

`diff('main')` raises `RB400`. To see what the next `merge_from('main')` of `b` would bring, compare the rows of `main` with those of `b` and leave out the ones that `b` changed:

```sql
CREATE FUNCTION accounts_on_main() RETURNS SETOF accounts
  LANGUAGE sql STABLE SET rowbranch.branch = 'main'
  AS 'SELECT * FROM accounts';
SET rowbranch.branch = 'b';
SELECT id, ours, theirs
  FROM accounts ours FULL JOIN accounts_on_main() theirs USING (id)
 WHERE ours IS DISTINCT FROM theirs
   AND NOT EXISTS (SELECT FROM rowbranch.diff('b') d
                    WHERE d.tbl = 'accounts'::regclass AND d.pk = jsonb_build_object('id', id))
 ORDER BY id;
```

It leaves out a row that both changed. Where the two are in conflict there, `conflicts_from('main')` lists it. Without the `NOT EXISTS` the query gives every row in which `b` and `main` differ.

## The two directions: merge and merge_from

`merge('b')` applies the changes of `b` to the branch it was made from. `merge_from('b')` takes the changes of `b` into the session's branch. One of the two has to be made from the other.

- A branch takes what the branch it was made from changed since, `main` included, and keeps its own changes
- `main`, or a branch others were made from, takes a branch's changes as `merge` does, and the branch goes on from there

`merge('b')` besides moves `b` to the rows it was merged into. So a session on `b` then reads what others changed there, in rows the caller may not see too. After `merge_from('b')` a session on `b` reads what it read before.

The two can be called in any order and as often as wanted: what one side has taken is no change of the other the next time.

When a branch takes rows of the branch it was made from, it takes the ones committed before the call and those of its own transaction.

### What the calls return

`merge_from('b')` returns how many rows it took of those that `b` changed since the two last had them in common. A row that both sides had made the same, that was refused, or that was decided with `'mine'` and takes nothing else, is not among them.

`merge('b')` returns the number of rows that `b` changed, those already equal in both included.

The number that either call returns counts new rows that the role cannot see.

## How two changed rows are combined

A row both sides changed is combined column by column: what one side alone changed is taken from that side. `merge` and `merge_from` combine rows the same way.

The call raises `RB409` and takes nothing:

- where both sides gave one column different values
- where one side deleted a row the other changed
- where both inserted one key with different rows

Another error can come before it while rows are still in conflict. So a `merge` raises `23503` first where it would give a row another key and the foreign key would change a row with it that a decision keeps.

A rule for a column [leaves it out of this](#columns-that-never-clash) or [adds both changes up](#columns-that-add-up).

Without a rule values are compared, not what was done to them. Two sides that each add 10 to one balance have both 110 and no conflict, and one 10 is left after the merge.

Where a trigger sets a column at each write, such as `updated_at`, a row that both sides changed conflicts in that column, also where the two changed different columns. A [rule](#columns-that-never-clash) for that column ends that.

## What counts as the same value

Two values are the same when PostgreSQL shows them as the same text, floating-point numbers with all their digits. `1.0` and `1.00` are different numerics. An array is the same whether it was written at once or element by element, although PostgreSQL may store the two in different ways.

`diff`, `conflicts`, `merge` and `resolve` go by this too, whatever the session's settings are.

Two values of type `regproc` or `regoper`, or that contain such ones, are compared as they are stored, since several functions or operators have one name.

## Listing conflicts

`conflicts_from('b')` lists the rows in conflict between the session's branch and `b`, with the row they had in common, the row of each side and the columns that clash. These are NULL where the whole row is in conflict.

`conflicts('b')` lists the rows that both sides of `merge('b')` changed differently. Its `parent_row` is the `session_row` of a session on the branch that `b` was made from.

`conflicts_from('b')` leaves out a row that was decided with `'mine'` or `'refused'`. `conflicts('b')` goes on listing one that both sides changed differently.

`decided_from('b')` lists those rows instead, with the same columns and one more: what the next merge between the two leaves out. `decision` is `'mine'` or `'refused'`. `columns` has the columns that clash for `'mine'`, and every column that `b` changed for `'refused'`. A row that `'theirs'` has decided is in neither list, as it is written already.

Rows of a table that is not enabled are in no conflict. When a `DELETE` on `main` takes such rows along and the deleted row is written back or kept by a decision, it stands without them.

## Deciding conflicts

`resolve('b', 'accounts', '{"id": 1}', 'mine')` decides one of the rows that `conflicts_from('b')` lists, by its table and key.

- `'theirs'` writes what `b` has in the clashing columns, or its whole row where that is in conflict, on the session's branch at once and without firing the table's triggers
- `'mine'` keeps the session's side of them at the next merge between the two, which still takes the other columns `b` changed
- `'refused'` keeps the session's whole row: the merge takes nothing that `b` changed in it. It [refuses a row in no conflict](#refusing-a-change) as well
- `'undecided'` takes `'mine'` or `'refused'` back

`'theirs'` writes nothing where the session's branch already has what both sides changed as `b` has it, such as a child deleted along with the row it references, and takes back a `'mine'` said of that row before.

A row that `b` alone changed is in no conflict. Only `'refused'` decides it, and as a whole: no word takes some of its columns and leaves the others. The other three raise `RB400` unless it was refused before. For a row that `b` did not change every one of them raises `RB400`, and for one that both sides changed in the same way each but `'theirs'`.

`merge('b')` uses the decisions made on the branch that `b` was made from.

What `'theirs'` wrote stays when the merge after it is refused. To have both or neither, call them in one transaction.

The role needs the rights to write the row of `b` for `'mine'`, `'theirs'` and `'refused'`.

### Deciding many rows of a table

`resolve_rows('b', 'accounts', pks, 'mine')` decides the rows of a table whose keys are in the array `pks`, a `jsonb[]` of keys as `conflicts_from` and `diff` list them, and returns how many. Keys written as strings need the cast, as in `ARRAY['{"id": 1}', '{"id": 2}']::jsonb[]`. Each of the four words does for a row what it does in a call for that row alone.

```sql
SELECT rowbranch.resolve_rows('b', 'accounts', ARRAY(SELECT pk FROM rowbranch.conflicts_from('b') WHERE tbl = 'accounts'::regclass AND 'email' = ANY (columns)), 'theirs');
```

It decides all of them or none. Where the call for one of the rows would raise an error, this one raises it. For a key that there is nothing to decide about, the `RB400` names that key, or one of them where there are several.

A key that is given twice counts once. For NULL and for an array without a key it returns 0.

### Deciding all of them at once

`resolve('b', 'mine')` and `resolve('b', 'theirs')` decide every row that `conflicts_from('b')` still lists, in all tables, and return how many.

They decide no row that is in no conflict. So `resolve('b', 'mine')` does not refuse the work of `b`: where nothing is in conflict it returns 0, and the next merge takes every row that `b` changed. `resolve('b', 'refused')` [refuses them all](#refusing-many-changes), in conflict or not.

Where one of the rows cannot be decided that way, the call raises the error that the call for that row would raise and decides none. Decide that row by itself first.

A conflict that the policies hide from the role is neither decided nor counted, and the merge still raises `RB409` for it.

In these calls and in `resolve_rows`, rows that reference each other are decided together, so the order does not matter. A call for many rows takes far less time than one call for each.

## Refusing a change

A merge takes every row that `b` changed, but for the rows that a review refused. Here a branch lowers three prices, and `main` changed one of them meanwhile:

```sql
CREATE TABLE books (id integer PRIMARY KEY, title text, price integer);
INSERT INTO books VALUES (1, 'Moby-Dick', 10), (2, 'Emma', 12), (3, 'Dracula', 8);
SELECT rowbranch.enable('books');
SELECT rowbranch.create_branch('sale');
SET rowbranch.branch = 'sale';
UPDATE books SET price = price - 3;
RESET rowbranch.branch;
UPDATE books SET price = 9 WHERE title = 'Dracula';
SELECT pk, old_row ->> 'price', new_row ->> 'price' FROM rowbranch.diff('sale') ORDER BY pk;
SELECT pk, session_row ->> 'price', branch_row ->> 'price' FROM rowbranch.conflicts_from('sale');
```

```text
{"id": 1}|10|7
{"id": 2}|12|9
{"id": 3}|8|5
{"id": 3}|9|5
```

The first price is taken as it is, which needs no call. The second is refused, and the third, which is in conflict, is decided for the branch:

```sql
SELECT rowbranch.resolve('sale', 'books', '{"id": 2}', 'refused');
SELECT rowbranch.resolve('sale', 'books', '{"id": 3}', 'theirs');
SELECT pk, decision, session_row ->> 'price', branch_row ->> 'price' FROM rowbranch.decided_from('sale');
SELECT rowbranch.merge_from('sale');
SELECT * FROM books ORDER BY id;
```

```text
{"id": 2}|refused|12|9
1
1|Moby-Dick|7
2|Emma|12
3|Dracula|5
```

`'refused'` refuses a row that `b` inserted, changed or deleted, all of it, and writes nothing on `b`. The session's branch keeps the row it has, or none.

It means the same whatever the session's branch did with the row, before the call or after it. A row that both sides changed keeps every value of the session's branch, also in the columns that do not clash. Where the merge should take those, decide the row with `'mine'`.

For a row in no conflict, `'undecided'` and `'theirs'` both take the refusal back, and the next merge takes the row. `'mine'` does not: a refused row stays refused.

`diff('b')` goes on listing a refused row until the merge, and `decided_from('b')` lists it with the decision `refused`.

### Refusing many changes

`resolve('b', 'refused')` refuses every row that `b` changed, in all tables, and returns how many it refused. A row that was decided with `'mine'` before is refused too. Not counted are the rows that are refused already, those that both sides changed in the same way, and those that the policies hide from the role.

What `b` changes later in another row is not refused.

To take only some of the changes, refuse them all and take the refusal back for those, here on the branch of the example:

```sql
SET rowbranch.branch = 'sale';
UPDATE books SET price = price - 1;
INSERT INTO books VALUES (4, 'Ulysses', 6);
RESET rowbranch.branch;
SELECT rowbranch.resolve('sale', 'refused');
SELECT rowbranch.resolve_rows('sale', 'books', ARRAY(SELECT pk FROM rowbranch.diff('sale') WHERE new_row ->> 'title' IN ('Moby-Dick', 'Ulysses')), 'undecided');
SELECT rowbranch.merge_from('sale');
SELECT * FROM books ORDER BY id;
```

```text
4
2
2
1|Moby-Dick|6
2|Emma|12
3|Dracula|5
4|Ulysses|6
```

### When a refused row changes again

Once `b` changes the row again, whichever column it is, `conflicts_from` lists it and the merge raises `RB409`, although only one side changed it. `conflicts('b')` lists it too. Decide it again:

- `'refused'` or `'mine'` refuses it as it is now
- `'theirs'` or `'undecided'` ends the refusal. A row that only `b` changed is taken by the next merge, and for one that is in conflict `'undecided'` leaves the conflict to decide

`columns` names those in which the row of `b` differs from `base_row`. Where no merge came after the refusal, the refused ones are among them. Where the session's branch changed the row as well and the two clash, it names the clashing ones only.

The calls for many rows decide such rows with the others.

`merge('b')` ends the refusal, as it ends every decision: `b` then has the row of the branch it was merged into.

A `merge_from('b')` leaves the refusal in place. A session on `b` still reads the row as `b` left it, `diff`, `conflicts_from` and `decided_from` do not list it, and later calls of `merge_from('b')` leave it alone until `b` changes it, whichever column that is. Then it is listed and decided again as above. `'theirs'` takes what `b` changed since the last merge and ends the refusal.

- The next `merge_from` on `b` gives `b` the row that the refusal kept, and lists no conflict. A row that `b` had inserted is deleted there
- The refusal lasts through that call too, so the next change of the row on `b` is asked about, also where it makes the refused change again
- After the `merge_from('b')` the kept values count as the session's own change. So a new value of `b` in a refused column is in conflict with them, and `'undecided'` leaves that conflict to decide

Where `b` sets the row back and makes the refused change again before the next `merge_from` between the two, it is still refused.

After a `merge_from('b')` no call brings the refused change back: `'undecided'` ends the refusal, and the merges still leave that change out. Write it on the session's branch, or call `merge_from` on `b`, make the change there again and decide it with `'theirs'`. After an `'undecided'` it comes in without being asked about.

A row that is refused and then changed by the session as well stays refused.

### Refusing a change of the branch it was made from

A session on `b` can refuse a row that `main` changed in the same way, for its next `merge_from('main')`. After that call the row that `b` kept is a change of `b`: `diff('b')` lists it, and a later `merge('b')` undoes on `main` what was refused. A value is the old one again, a row that `main` inserted is deleted, and one that `main` deleted is back.

Where `merge('b')` comes before that `merge_from`, the refusal ends without effect and `b` has the row of `main`.

### Refused rows and foreign keys

A refusal is about one row. The rows that reference it are merged unless they are refused too, and those a deletion took along on `b` are deleted although the deleted row stays. The call raises `23503`, or `23001` for a key with `RESTRICT`, and changes nothing

- where a row it takes references an inserted row that was refused
- where it deletes a row, or gives it another key, and a refused row still references the one of before

The same goes for `resolve` with `'theirs'` where an `ON UPDATE` action would change a refused row. Refuse the other row too, or take the refusal back.

### What the role needs to refuse a row

The rights are those for deciding a conflict. A row that the role's policies hide is not found, so the call raises `RB400`. A row that another role refused stays out of a merge by a role that cannot see it, and is not in what `decided_from` shows that role.

## How long a decision holds

A decision is about the row of `b` that is there when it is made, also when that row changed after it was listed. Once a value in the row of `b` is another one, it is listed again and the merge raises `RB409`.

The same goes for `'mine'` once the row clashes in one more column than when it was made, or the session has deleted the row or inserted it again. A further change of the session in a column that clashed then keeps the decision.

Where a column no longer clashes at the merge, because one side set it back, the merge takes the side that changed it as it does without a decision.

A decision holds in every session, whatever its `TimeZone`, `DateStyle`, `IntervalStyle`, `bytea_output` or `extra_float_digits`. There are two exceptions, in which the row is listed again:

- a decision on a table with a key column of type `money` is found only in sessions with the same `lc_monetary`
- one with a key column that holds the name of an object, such as `regclass`, is found only in those with the same `search_path` and `quote_all_identifiers`

A decision holds through a change of a generated column or of one with the rule `'mine'`, and through `ADD COLUMN`, `DROP COLUMN` and an `ALTER TABLE` that gives a column another type or [rewrites the table](schema-changes.md#decisions-through-a-rewrite). Once a column was added with a default, a `VACUUM FULL` or `CLUSTER` of the table makes the row be listed again. After a key column is renamed it is listed again too, unless it was refused.

[A refusal](#when-a-refused-row-changes-again) ends with a change of any column of the row of `b`, one with a rule too.

## Deciding with the rows as they were shown

`resolve('b', 'accounts', '{"id": 1}', 'mine', session_row, branch_row)` decides with the two rows as `conflicts_from('b')` listed them, NULL for a side without a row. It raises `RB412` and changes nothing where one of them is another row now, or the row is no longer in conflict.

With `'refused'` the row need not be in conflict. `conflicts_from` does not list it then. On the branch that `b` was made from, `old_row` and `new_row` of `diff('b')` are the two rows where `b` alone changed the row. Elsewhere pass `to_jsonb` of the row as each branch reads it.

A program that shows conflicts to someone and passes back what it showed so never decides about values nobody saw, also when another session wrote the row in between. Without the two rows, `resolve` decides about the rows of the moment. `'undecided'` takes them too.

A call decides one row in this way. `resolve_rows` takes the keys alone.

`'theirs'` is no error where the session's branch has taken the row since, such as a child deleted along with the row it references. That is so as long as the row of `b` is still the one given and the session's row holds in every column what one of the two rows given holds.

### Passing the rows back unchanged

The rows can be listed in a session with another `TimeZone`, `DateStyle`, `IntervalStyle` or `bytea_output`. A range written with day and month in another order is refused.

They have to come back with the values as the server sent them. `1.10` in a `numeric` column without a scale is another value once a client turned it into `1.1`, and so is a floating-point number listed under an `extra_float_digits` below 1.

A generated column and a column with the rule `'mine'` are not compared. A change that the list does not show, such as the spaces in a `json` value, is not noticed. After `ADD COLUMN` the row has to be listed again.

## Columns that never clash

A table whose `BEFORE UPDATE` trigger sets `updated_at` has a conflict in that column for every row that both sides changed, also where they changed different columns otherwise. The owner of the table can take the column out of conflicts:

```sql
SELECT rowbranch.set_merge_rule('articles', 'updated_at', 'mine');
```

`merge`, `merge_from`, `conflicts`, `conflicts_from` and `resolve` then go by the other columns. Where both sides changed `updated_at`, the side that takes the merge keeps its own value: the session's branch in `merge_from`, and in `merge` the branch that is merged into. Where only the other side changed it, that value is taken, as in any other column.

A merge into the branch that the other was made from still needs the right to update every column the branch changed, one with a rule included.

`diff` goes on showing the column as changed.

### A row that changed in such columns alone

A side that changed nothing of a row but such columns counts as not having changed it. So when the other side deleted the row, the merge deletes it, or leaves it deleted, without a conflict.

Two rows that the sides inserted with one key and that differ in such columns alone are no conflict either.

One conflict stays: a foreign key column that `ON DELETE SET NULL` or `SET DEFAULT` changed because the row it references is in conflict is asked about also under a rule.

### Setting and removing a rule

The rule needs the rights of `ALTER TABLE`: the owner of the table, a member of that role, or a superuser.

It is for the whole table and every branch, and counts from the next call on. `set_merge_rule` waits for the transactions of the `merge`, `merge_from` and `resolve` calls that are under way, and such calls wait for its transaction.

It follows the column when it or the table is renamed, goes with a dropped column, and stays through `disable` and a new `enable`.

`set_merge_rule` with NULL takes it back, and `merge_rules()` lists the rules.

A column of the primary key, a generated column and a table that is not enabled are refused.

## Columns that add up

The rule `'sum'` is for a quantity that both sides count up or down, such as a stock or a balance. Here `main` and a branch each sell 10 bolts, and nuts besides:

```sql
CREATE TABLE stock (item text PRIMARY KEY, on_hand integer CHECK (on_hand >= 0));
INSERT INTO stock VALUES ('bolt', 100), ('nut', 100);
SELECT rowbranch.enable('stock');
SELECT rowbranch.set_merge_rule('stock', 'on_hand', 'sum');
SELECT rowbranch.create_branch('shop');
UPDATE stock SET on_hand = on_hand - 10;
SET rowbranch.branch = 'shop';
UPDATE stock SET on_hand = on_hand - 10 WHERE item = 'bolt';
UPDATE stock SET on_hand = on_hand - 25 WHERE item = 'nut';
RESET rowbranch.branch;
SELECT rowbranch.merge('shop');
SELECT * FROM stock ORDER BY item;
```

```text
2
bolt|80
nut|65
```

Where both sides changed the column, the merge adds both changes to the value the two last had in common. Two equal changes are two changes. Each is added once, however often the two merge and in either direction. Where one side alone changed the column, its value is taken, as in any other column.

The column clashes as it does without a rule where one of the three values is NULL, `NaN` or infinite, and where both sides inserted the row. A side that changed only such a column has changed the row, so it is a conflict if the other side deleted it. A row that one side deleted and inserted again with its key counts as changed, by the difference to its old value.

A sum that breaks a `CHECK` or a domain raises `23514`, and a sum or a change of one side that is out of the type's range `22003`. The merge then changes nothing, and `conflicts_from` does not list the row. Change the value on one side and merge again.

Where another session inserts one of the rows at that moment, a merge that adds up raises `40001` and changes nothing: call it again.

### Deciding a row with such a column

`'mine'` and `'theirs'` for a row that clashes in other columns leave the sum to the next merge.

Where `'theirs'` writes the column too, as in a row that the session's branch deleted, it writes the value the two last had in common, and the next merge adds the change of `b`.

When `b` changes such a column after a `'mine'`, the row is listed again.

`'refused'` [leaves such a column out](#refusing-a-change) with the rest of the row, also where the session's branch changed it by the same amount.

- Where `b` changes a refused row again after a `merge_from('b')`, `'theirs'` lets the next one add what `b` changed since, without what was refused. So where `b` only takes the refused amount back, as -5 after +5, both rows show the same value, `'theirs'` takes 5 off the session's, and `'refused'` leaves it
- Where `b` refused what `main` changed and took the rest, a later `merge('b')` takes that amount back on `main` and keeps what `main` changed since

### Which columns add up

Integer, `numeric`, floating-point, `money` and `interval` columns do, and domains over these types. A key column of a unique index or an exclusion constraint and a column of a foreign key do not, and `set_merge_rule` refuses them with `RB400`.

An `ALTER TABLE` or `CREATE UNIQUE INDEX` that makes such a column of one with the rule goes through. From then on `merge`, `merge_from`, `conflicts`, `conflicts_from`, `decided_from` and `resolve` raise `RB400` where they would compare rows of the table, and name the column and what stands in the way. Drop the index or the key, or take the rule away with `set_merge_rule` and NULL. `diff` and `drop_branch` go on.

The rule is [set and removed](#setting-and-removing-a-rule) as `'mine'` is. It counts for the changes that are not merged yet too, also where `'mine'` decided a clash in the column before the rule was set. If `'theirs'` took some of them by then, merge first, or they are added a second time.

## Foreign keys in a merge

`merge`, and `merge_from` of a branch, run no `ON DELETE` action. The rows that the branch's own `DELETE` took along are deleted or changed with it.

`merge` and `merge_from` fire none of the table's triggers for the rows they carry over, see [Triggers and rules in merge, merge_from and resolve](constraints-and-triggers.md#triggers-and-rules-in-merge-merge_from-and-resolve).

### What a merge says when a foreign key stops it

`merge` and `merge_from` raise `23503`, and `merge` raises `23001` where the key says `RESTRICT`. They change nothing. The message names the first key that stops the call. The detail lists, for every such key, how many rows stop it and the first ten of them, each with its primary key and what it references. The hint says for every key how to go on:

```
ERROR:  insert or update on table "bought" violates foreign key constraint "bought_buyer_fkey"
DETAIL:  On "main", 12 row(s) of "bought" would reference a row of "buyers" that is not there:
{"id": 1}: (buyer)=(1)
...
{"id": 10}: (buyer)=(1)
and 2 more
On "main", 1 row(s) of "parcels" would reference a row of "bought" that is not there:
{"id": 1}: (bought)=(50)
HINT:  On "main" that row of "buyers" was deleted, got another key, was not merged yet or is kept out by a decision. Write it there, take that decision back with rowbranch.resolve() and 'undecided', keep the rows of "bought" that reference it out with 'refused', or, in a session on "shop", delete them or let them reference another row, and merge again.
On "main" that row of "bought" was deleted, got another key, was not merged yet or is kept out by a decision. Write it there, take that decision back with rowbranch.resolve() and 'undecided', keep the rows of "parcels" that reference it out with 'refused', or, in a session on "shop", delete them or let them reference another row, and merge again.
```

Only rows that the calling role may read are counted and named. Where there are others, or the role lacks `SELECT` on the columns of either key, the detail says that rows this role may not see stop the call, and not how many.

`resolve` with `'theirs'` says it in the same way for the rows that it writes.

Some keys are told alone, without the others: one with `PERIOD`, with the first value found, and one whose value [another row took](#a-key-that-another-row-took), with its rows. `merge` tells a key that is `INITIALLY DEFERRED` only once no other key stops it.

### A row that the other side still references

Where the branch deleted a row that a row of the other side still references, one that was inserted there, pointed there since or kept by a decision, the call raises `23503`. That is so whether the key says `CASCADE`, `SET NULL`, `SET DEFAULT` or `NO ACTION`, also where another row of the branch took the value the key references.

To go on, [refuse](#refusing-a-change) the deletion, or delete the referencing row or let it reference another one, and merge again.

### A row whose referenced row the other side deleted

Where the branch added a row, or let one reference another, and the other side has deleted the row it references, the call raises `23503`.

To go on, write the referenced row there again, [refuse](#refusing-a-change) the referencing row, or delete it on the branch or let it reference another one, and merge again.

### In a session with session_replication_role = replica

`merge`, and `resolve` with `'theirs'`, ask no foreign key in such a session, as PostgreSQL asks none there for a plain write. They can leave a row whose parent is missing: `merge` in `main` or in the branch it merges into, `resolve` on the session's branch.

Unique indexes and exclusion constraints hold there too, and `merge_from` still raises `23503` where the branch would read a row without its parent.

### A key that another row took

Where a referenced row gave up its key on a branch and another row took it, `merge` leaves the rows that the branch reads with that key where they are. A row that the branch does not read with it, such as one that only the other side has, follows the row it referenced by the key's `ON UPDATE` action. With `RESTRICT` the merge raises `23001` only for such a row, and with `NO ACTION` `23503`.

`merge` and `merge_from` raise `23503` where they would leave a row with another parent than the one it had: one side added a row that references a value of a `UNIQUE` constraint, or let a row reference it, and on the other side the row with that value gave it up and another row took it.

- The key's `ON UPDATE` action moves such a row only in a `merge` of the branch that handed the value over, as above. Elsewhere it does not follow, since an update of a row and a delete followed by an insert leave the same records
- To go on, delete the referencing row or let it reference another one on the side that has it, merge, and let it reference the row it belongs to
- A referencing row that both sides read with that value is not refused: it belongs to the row that took the value

A foreign key that references the primary key is not asked in this way, since the primary key says which row is meant. Where one side gives a primary key to another row, or deletes a row and inserts one with the same key, a row that the other side added for the old one belongs to the new one after the merge.

### Keys that a merge would leave broken

`merge_from` of a branch's source is refused (`23503`) where the rows the branch would then read break a key, also one that is `DEFERRABLE`, and one that is `NOT VALID` where the merge gave the row a value that is in no row of the other table.

So is `merge` where the merged branch would read rows that break a `DEFERRABLE` key whose check waits for the commit: write the missing row before the merge, not after it.

### resolve with 'theirs' and foreign keys

For a row that the other side deleted, see [Taking a deleted row](#taking-a-deleted-row).

`resolve` with `'theirs'` raises `23503` where the row references one the branch has not taken yet: write that row on the branch first.

A row taken with `resolve(..., 'theirs')` is asked about once more by the next `merge` or `merge_from` that brings the changes of the side it was taken from to the side that took it. The call raises `23503` and changes nothing where the row would reference another row than on the side it was taken from. That happens where the rows that had and took the value of the `UNIQUE` constraint were decided the other way, or a merge rule kept that column. To go on, delete the row on the session's branch or let it reference another one, decide it once more where it is in conflict again, and merge again.

`resolve` with `'theirs'` for a row that has a value of a `UNIQUE` constraint, and gives it up or is deleted, raises `23503` where another row has that value on the other side and a row of the session's branch that references it would follow, or where the key's action would change the reference of a row taken before. Decide a referencing row that is in conflict first, and delete another one or let it reference another row.

`resolve` raises `0A000` where it would give a row back the value that `SET NULL` or `SET DEFAULT` changed, and rows that reference that value changed with it by an `ON UPDATE` action. Decide the row the other way, and set the value in the rows of both tables afterwards.

`resolve(..., 'theirs')` is refused for a row that references an enabled table by a foreign key with `PERIOD`, where it would write the columns of the key.

## Deleted rows and the rows that reference them

This is about foreign keys with `ON DELETE CASCADE`, `SET NULL` or `SET DEFAULT`, where one side deleted a row and the other changed it.

### Which rows are in conflict with a deleted row

The rows that reference it through such a key are in conflict with it, and so are, on every level, the rows that reference one of them that was deleted. They are the ones

- that referenced it when the two sides last had them in common,
- that the other side still has with that reference,
- and that the deleting side has as the action leaves a row.

A row whose reference `SET NULL` or `SET DEFAULT` changed clashes in the columns of the key alone, also where they have a rule, and what else a side changed in it is taken as in any merge.

The branches keep the rows that changed and not the statement that changed them. So a child that a statement of its own left as the action would is in conflict too: one deleted under `CASCADE`, one set to NULL under `SET NULL`, one deleted or given another reference under `SET DEFAULT`. A child given another reference under `CASCADE` or `SET NULL`, or deleted under `SET NULL`, is not.

A deleted row that the other side changed only in columns with the rule `'mine'` is in no conflict and takes no other row into one. Once a side has set back what it did to the row, its children, but for those decided with `'mine'`, follow the side that changed them.

### Which row to decide first

Each row is listed and decided by itself, with or without the two rows given, and `merge` and `merge_from` are refused until all are decided, with `RB409` or an error that [comes before it](#how-two-changed-rows-are-combined).

Decide the row they reference first, and where the session's side has given its value to another row that is in conflict too, that row as well.

Then list the conflicts again before you decide its children. [Taking a deleted row](#taking-a-deleted-row) deletes with it the children that only the other side changed, and they are in conflict no more. For such a child, `'mine'` and `'refused'` raise `RB412` with the two rows of the list from before, and `RB400` without them. `'theirs'` is no error.

A child that the session's side changed stops the call that takes the deleted row, until `'theirs'` has decided the child.

The calls that decide many rows at once need no order among their rows.

### Taking a child with 'theirs'

`'theirs'` writes a deleted child back only where a row with the value it references is there, for a deferred key at the commit. Otherwise it raises `23503`.

It raises `23503` too where that is another row than the one the child references on the other side and did not have the value when the two sides last had it in common. It does not where the key is `DEFERRABLE` and that row is still in conflict: the next merge asks then, so two rows that each need the other decided first can be decided in one transaction, if the key has no action that would change the reference. The same holds for a reference it writes alone.

Where the other side alone handed the value over, the child is written and belongs to the row that still has the value here. The next merge gives it to the right one, and without a merge it stays where it is.

### Children of a row that stays deleted

Where `'mine'` or `'refused'` leaves the referenced row deleted, `conflicts_from` lists the children no more, but for those that the other side decided to keep with `'mine'`, and the merge deletes or changes them with it.

Where `'theirs'` deletes it, [its children go along](#taking-a-deleted-row), and one whose value another row has taken over stays in conflict until it is decided.

### Taking a deleted row

`'theirs'` for a row that the other side deleted deletes it on the session's branch, and does to the rows that reference it there what a merge would do. It never deletes or changes a row that the other side has not deleted or changed itself, whatever action the key has.

- A child that the other side deleted, and the session's side did not change, is deleted too, and so are its own children
- A child that the other side gave to another row, or to none, gets that reference and keeps what the session's side changed in its other columns
- Any other child stops the call: one that the session's side inserted or gave to the row, one that both sides changed, and one that a `'mine'` or `'refused'` keeps

The call then raises `23503`, changes nothing, and names the first ten such children in the detail. Where the policies hide some from the role, or it may not read the key of their table, the detail says that there are such rows, without their keys or how many. Delete them or let them reference another row, decide those that are in conflict, or keep the row with `'mine'` or `'refused'`.

It raises `23503` too where a child would go to a row that the session's branch does not have: insert that row there first.

No trigger fires for the rows that go along, and the role needs the rights to delete or update them.

This leaves out a session with `session_replication_role = replica`, which asks no key, and a key with `NO ACTION` that is `DEFERRABLE`, which PostgreSQL asks at the commit. Where another row has the value on the other side, the call raises `23503` for such a key as well.

### Children of a row that is kept or written back

Where the decision keeps the row or writes it back, the children stay in conflict, also for a call in the other direction, and after `'theirs'` has written the row back also when the other side changes the row again.

### Children kept with 'mine'

A merge keeps a child decided with `'mine'`, also after the session deleted the referenced row itself or set it back to what the two sides had in common. Where the child would have no row to reference, the merge raises `23503` and changes nothing.

A child that the session's branch keeps with `'mine'` and had not written itself becomes a row the branch wrote at the next `merge_from`. So where it breaks a constraint added `NOT VALID`, that call raises `23502` or `23514` and changes nothing, until the child gets a value the constraint takes.

## Unique values in a merge

A value that a row of the branch and a row it takes would share under a unique index raises `23505`, and values that an exclusion constraint or a key `WITHOUT OVERLAPS` does not let two rows have raise `23P01`. Delete or change one of the two rows on the branch it is on, or [refuse](#refusing-a-change) the one of the branch, and merge again.

Values under such an index that a branch exchanged between rows, gave from one row to another or moved one after another, go through in `merge` and `merge_from`. The call asks the index about the rows as they are at its end, so any order of the branch's writes goes through, and the error is raised, with nothing written, where two rows then hold values that clash. The exceptions are below.

In a merge into the branch that the other was made from, a row that only that branch has, and that references an exchanged value with `ON UPDATE CASCADE`, goes on referencing the row it referenced. Where a branch takes the changes of the branch it was made from, such a row does not follow, and the call raises `23503`.

### Exchanged values that are refused all the same

`merge` and `merge_from` of values exchanged under a unique index can raise `23505`, with nothing written, in three cases where no two rows would hold one value:

- Where the call waited for another session that changed one of the rows, under an exclusion constraint too (`23P01`). The error says so in its hint, and called again it goes through
- On a branch, where a row that only the branch has references an exchanged value with a column of its own primary key and `ON UPDATE CASCADE`
- Where the referencing table is partitioned by the referencing column and has a unique index on it

A merge of exchanged values raises `0A000` where a trigger that it fires moves a referencing row to another partition, and where its own foreign key action does so to a row that others reference by more than one column.

## Merges that are refused

These raise an error:

- `resolve(..., 'theirs')`, and `merge_from` on a branch for a row it would combine, where the other side changed a `GENERATED ALWAYS` identity column
- `merge` and `merge_from` of a branch that deleted a row and inserted another at the same key, where the two differ in such a column
- `merge` of a branch that set such a column of a row to `DEFAULT`

`merge` and `merge_from` raise `0A000` in a transaction above `READ COMMITTED`.

Tables with rules are under [Triggers and rules in merge, merge_from and resolve](constraints-and-triggers.md#triggers-and-rules-in-merge-merge_from-and-resolve), and what row-level security refuses under [Row-level security](roles.md#row-level-security).

## Finishing a review while others write

A decision stays once it is committed, so a review needs no transaction around it:

1. List `conflicts_from('b')` and decide each row [with the two rows as they were shown](#deciding-with-the-rows-as-they-were-shown). Where somebody changed a row meanwhile the call raises `RB412`, also where the change came during the call, and the next list shows the row as it is by then
2. Call `merge('b')`. Where it raises `RB409`, go back to the list, which holds only what is new or changed again. Where it raises `23503`, do what its `HINT` says and call it again

A merge takes what `b` holds at that moment, not what `diff('b')` listed earlier. A row that `b` changed after you read the list comes in with the others and is in no list of conflicts. Where `b` gave a refused row another key, the row at the new key comes in the same way: only the old key is listed again, and not even that where `b` had inserted the row. Where `b` goes on writing, as an agent does, stop it before you read. `bind_role` [binds its role to another branch](roles.md#a-role-that-writes-on-one-branch), and its writes to `b` fail from then on: read once the transactions that it has open, which `pg_stat_activity` shows, have ended. Or hold all writers back as below, and read `diff` in that transaction.

Where rows change faster than they are decided, do the last round with the writers held back:

```sql
BEGIN;
LOCK TABLE customers, orders IN SHARE ROW EXCLUSIVE MODE;
SELECT tbl, pk, old_row, new_row FROM rowbranch.diff('tidy');
SELECT tbl, pk, session_row, branch_row FROM rowbranch.conflicts_from('tidy');
SELECT rowbranch.resolve('tidy', 'customers', '{"id": 1}', 'theirs');
SELECT rowbranch.merge('tidy');
COMMIT;
```

`LOCK TABLE` names every table that the branch changed. It waits for the transactions that have written there. Later writes, on every branch, wait for the `COMMIT`, and reads go on. An error undoes the whole round, unless a `SAVEPOINT` stands before the call.

## Rules over several rows

A merge compares row by row. Two branches that read the same rows and then change different ones have no conflict, and together they can break a rule that no constraint holds. With doctors `A` and `B` both on duty, where one of them has to be, one branch takes `A` off and the other takes `B` off. Each is right by itself, both merge, and nobody is on duty.

Ask for the rule in the transaction of the merge:

```sql
BEGIN;
LOCK TABLE oncall IN SHARE ROW EXCLUSIVE MODE;
SELECT rowbranch.merge('w2');
SELECT count(*) FROM oncall WHERE on_duty;
```

`COMMIT` where the answer is right. `ROLLBACK` takes the merge back otherwise. `LOCK TABLE` names every table that the rule reads, and keeps the other sessions from writing there between the question and the `COMMIT`.

To see it earlier, call `merge_from('main')` in a session on the branch and ask there.

## A branch that takes main every night

A plan that lives for weeks on a branch stays close to `main` by taking it often. Each round, in a session on the branch `plan`:

1. List `conflicts_from('main')` and decide each row: `'mine'` keeps the plan's value, `'theirs'` takes that of `main`
2. Call `merge_from('main')`. It takes everything or nothing, and raises `23503` where a row that `main` inserted references one that the plan deleted
3. Mend what the error names, as below, and call it again

A decision is for the values it was made on. A row is in conflict again once `main` changes the same column again, and not where only other rows changed.

Where `main` goes on inserting sales of an item that the plan deleted, one of these goes on from the `23503`:

- The item stays deleted in the plan: [refuse](#refusing-a-change) the new sales. They are then rows that the plan deleted: `diff('plan')` lists them, and `merge('plan')` deletes them on `main` with the item. A refused row that `main` changes again is listed again, and so is refused again
- The plan keeps the item after all: insert it there again. Its earlier sales, which the plan deleted with it, are still in `diff('plan')` as deleted until they are inserted again too

One call refuses the sales of a night, where `sales_on_main()` [reads the sales of main](#what-the-branch-it-was-made-from-changed):

```sql
SET rowbranch.branch = 'plan';
SELECT rowbranch.resolve_rows('main', 'sales', ARRAY(
         SELECT jsonb_build_object('id', id) FROM sales_on_main()
          WHERE item_id = 2
            AND NOT EXISTS (SELECT FROM rowbranch.diff('plan') d
                             WHERE d.tbl = 'sales'::regclass AND d.pk = jsonb_build_object('id', id))), 'refused');
SELECT rowbranch.merge_from('main');
```

At the end of the plan, take `main` once more, read `diff('plan')`, which then lists what the merge will do, and call `merge('plan')` in a session on `main`. A sale inserted between the two calls stops the merge with `23503`, and another round takes it along.

How long a round takes and what it leaves on disk is under [Drops and merges](performance.md#drops-and-merges) and [Disk space](performance.md#disk-space).

## Merging inside a larger transaction

While `merge`, `merge_from` or `resolve` takes the changes of a branch, or of `main`, the session cannot write there. A trigger, a rule or a function that the call runs and that sets `rowbranch.branch` to it and writes an enabled table raises `55006`, and nothing of the call stays. The call has listed the changes by then, so it could neither carry such a write nor tell of it later. Write there before the call or after it. A write to the side that takes the changes, or to a third branch, goes through.

`merge` or `merge_from` of a branch from which another branch was made raises `55006` inside a statement that writes to it, as in a trigger of a table written there.

`merge`, `merge_from` and `drop_branch` raise `55006` while a cursor or a statement of the session that locks rows of a branch is open and the call would move or drop those rows, as inside a PL/pgSQL loop over `SELECT ... FOR UPDATE` there: call them after the loop. A loop without a locking clause goes on with the rows it began with.

A setting that a function changes while `merge`, `merge_from`, `resolve`, `diff` or another of these calls runs it, such as `search_path` by a function of a generated column, is back at its old value when the call goes on.
