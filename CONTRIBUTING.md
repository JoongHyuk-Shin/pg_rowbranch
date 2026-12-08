# Contributing to pg_rowbranch

Bug reports and pull requests are welcome on [GitHub](https://github.com/JoongHyuk-Shin/pg_rowbranch). Please report security problems privately, as [SECURITY.md](SECURITY.md) describes, not in a public issue.

## Building

pg_rowbranch is built with PGXS against PostgreSQL 18. You need the server headers (on Debian and Ubuntu, `postgresql-server-dev-18`) and a C compiler.

```sh
make PG_CONFIG=/path/to/postgresql-18/bin/pg_config
```

The C sources are in `src/`. The install script is `pg_rowbranch--0.1.sql`, and the server settings the extension needs are in `rowbranch.conf`.

## Running the tests

```sh
PG_CONFIG=/path/to/postgresql-18/bin/pg_config test/run.sh
```

`test/run.sh` uses the PostgreSQL 18 install whose `pg_config` `PG_CONFIG` names (default: `pg_config` on `PATH`). It only reads that install: it builds the extension with `make install DESTDIR=...` into a scratch folder under `tmp/` and points each test server at it with `extension_control_path` and `dynamic_library_path`. It refuses to run when pg_rowbranch is already installed into that PostgreSQL, because the installed copy would be loaded instead of the one under test.

The runner needs Python 3.10 or later, `make`, `perl` and `prove` in `/usr/bin` or `/bin`, the Perl module `IPC::Run` (on Debian and Ubuntu, `libipc-run-perl`), and `pg_regress`, `pg_isolation_regress`, `isolationtester` and the Perl module `PostgreSQL::Test::Cluster` of the PostgreSQL install (a source build needs `--enable-tap-tests`). Two checks also need programs on `PATH`: `keyed_delete_work` counts instructions with `valgrind`, and `inherited_rows_from_two_sessions` holds a session at a fixed point with `gdb`. Both find server functions by name, so a packaged PostgreSQL needs its debug symbols (on Debian and Ubuntu, `postgresql-18-dbgsym`). `gdb` attaches to a running server process, so on Linux `kernel.yama.ptrace_scope` must be 0. The limit of `keyed_delete_work` (6 times a plain table) was set on PostgreSQL built with `--enable-debug --enable-cassert`, which is how the CI workflow builds it; on the PGDG package of 18.7 the same statements count about 8 times, and the check fails there.

| Command | What it does |
|---|---|
| `test/run.sh` | Runs the tests listed in `test/suite`, in that order, and stops at the first failure. |
| `test/run.sh <name>...` | Runs the named tests. |
| `test/run.sh --list` | Names every test. |
| `test/run.sh --show <name>` | Prints the output of a regression or isolation test without comparing it, as the start of its expected file. |
| `test/run.sh --outside` | Runs `make install` into a copy of the PostgreSQL install, starts one server from that copy and runs `make installcheck`; passes when every regression, isolation and TAP test of `test/suite` passes there. |

The runner prints `FAIL <name>` or `MALFORMED <name>: <reason>` for each test that does not pass, and exits 0 when all pass, 1 when one fails, 2 when one is malformed and 3 when a tool broke. The output of a failed test is kept under `tmp/test-out/<name>/`.

The tests of the runner itself are in `test/runner/test_run.py` (`python3 -I test/runner/test_run.py`; they need `bwrap`).

## How a test is laid out

A test is one name in one of four places under `test/`. The name is letters, digits and `_`, does not end in `_` and digits, has at most 63 characters and is not `postgres`, `template0` or `template1`, because it becomes the name of the test's database. One name is used in one place only.

| Files | Kind | Use it for |
|---|---|---|
| `test/sql/<name>.sql` and `test/expected/<name>.out` | `pg_regress` test | Statements in one session. psql echoes every line it reads, and the output is compared with the expected file. |
| `test/specs/<name>.spec` and `test/expected/<name>.out` | `pg_isolation_regress` test | The order in which two or more sessions interleave. |
| `test/t/<name>.pl` | TAP test with `PostgreSQL::Test::Cluster` | Restarts, server settings, command-line programs such as `pg_dump`, and files read at run time. |
| `test/checks/<name>.sh` | Python check under `test/checks/lib/` | Random operations compared with a reference model, and timings against a plain table. |

Each regression and isolation test gets a fresh server (`initdb -E UTF8 --no-locale`, `rowbranch.conf` appended, a Unix socket only). The test runs `CREATE EXTENSION pg_rowbranch` itself, does not depend on another test, and drops everything it made: the runner reports objects, settings, prepared transactions, replication slots and replication origins left behind as malformed. In a `.sql` file, write each `COPY` statement on one line ending in `;`, and do not use `\set ECHO`, `\q` or `\prompt`; every non-empty line of the file must appear, in order, in the expected output.

To add a regression test, write `test/sql/<name>.sql`, run `test/run.sh --show <name>`, check that what it prints is what the statements should answer, and save it as `test/expected/<name>.out`. Add the name to `test/suite` so that `test/run.sh` and `make installcheck` run it.

A Python check runs with `python3 -I test/checks/lib/rb.py <check>` (or the library its `.sh` file names): it starts a throwaway server on `PGPORT` (default 54321), installs the extension into a scratch folder, runs one check and prints `PASS <check>` or `FAIL <check>: <reason>`. A timing check compares its timings with its limit only when `PG_ROWBRANCH_TIMING=1` is set; otherwise it prints what it measured and passes on correctness alone. Timings are only meaningful on a machine with little other load.

`test/checks/shell/` holds longer scenarios in shell. `python3 -I test/checks/lib/shell.py <name>` runs `test/checks/shell/<name>.sh` against its own throwaway server and prints `PASS shell_<name>` or `FAIL shell_<name>: <reason>`. They are not in `test/suite`.

`test/checks/selfcheck/` holds a deliberately simple implementation built from views and triggers, with faults planted in it, and `test/checks/selfcheck/run.py` shows that each correctness check passes on it and catches the fault named next to it, and that the cost checks fail on it.

## Pull requests

- Add a test for the change, and run `test/run.sh` before you open the pull request.
- Add a line under `## [Unreleased]` in [CHANGELOG.md](CHANGELOG.md) for a change a user can see.
- Do not edit the install script of a released version. To change SQL objects, raise `default_version` in `pg_rowbranch.control` and put the change in `pg_rowbranch--<old>--<new>.sql`, listed under `DATA` in the `Makefile`. CI (`.github/release-compat.sh`) fails when the last release's install script has changed, and otherwise installs the last release and runs `ALTER EXTENSION pg_rowbranch UPDATE`.
