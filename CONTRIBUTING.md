# Contributing to pg_rowbranch

Bug reports and pull requests are welcome on [GitHub](https://github.com/JoongHyuk-Shin/pg_rowbranch). Please report security problems privately, as [SECURITY.md](SECURITY.md) describes, not in a public issue.

## Building

You need PostgreSQL 18 or 19 with its server headers (on Debian and Ubuntu, `postgresql-server-dev-18` or `postgresql-server-dev-19`) and a C compiler.

```sh
make PG_CONFIG=/path/to/postgresql-18/bin/pg_config
```

The C sources are in `src/`, and the install script is `pg_rowbranch--0.2.sql`.

## Running the tests

`PG_CONFIG` names the PostgreSQL to test against (default: `pg_config` on `PATH`). The scripts build into a temporary folder and start their own server, so nothing is installed. A PostgreSQL built with `--enable-cassert` catches more. A change has to pass on 18 and on 19, as CI runs it.

| Command | What it does |
|---|---|
| `bash test/run.sh` | Runs the SQL tests in `test/sql`, the checks in `test/checks` that it can run on a server of its own, and the examples of `README.md`, `docs/schema-changes.md` and `docs/roles.md` that show what they print, and prints `status=0` when all pass. |
| `PART=2/5 bash test/run.sh` | Runs one part of that, a share of the SQL tests and of the checks. Every part starts a server of its own, so they can run side by side. |
| `PROBE=<file> bash test/run.sh` | Runs one SQL file on such a server and prints its output. |
| `bash test/run-mutations.sh <name>...` | Breaks one place in a copy of the code, as `test/build.sh` lists them by name, and runs the tests on it. The tests should fail. |
| `bash test/run-released-tests.sh [name]...` | Runs the SQL tests of 0.1.2, or of the release that `RELEASED` names, on this code and prints which still give the same output. |

Run one of these at a time: some tests write to fixed paths under `/tmp`. `make installcheck` is not enough: some tests need the helper module and the settings that `test/run.sh` makes.

`test/bench` holds the timing scripts and `test/checks` the longer checks. Each runs with `bash` against a running server that has the extension installed and preloaded. `not_preloaded.sh` wants a server that does not preload it.

## Pull requests

Add a test for the change to a file in `test/sql` and its output to `test/expected`, and run `bash test/run.sh` before you open the pull request.
