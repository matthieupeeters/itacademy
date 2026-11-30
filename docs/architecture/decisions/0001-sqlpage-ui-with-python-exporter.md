# ADR 0001: SQLPage web UI with a Python exporter

- **Status:** Superseded by [ADR 0002](0002-one-sqlpage-app-on-sqlite.md) (2026-11-30)
- **Date:** 2026-11-30
- **Stories:** 001, 003, 007

## Context

The exporter needs a user interface for data engineers to choose a database and tables (stories 001, 003) and to run an export to a SQLite file (story 007). The project owner asked for the UI to be built with [SQLPage](https://sql-page.com), which builds web pages from `.sql` files.

SQLPage connects to a single database. It can read SQL Server, but it cannot write a SQLite file from a SQL Server connection.

## Decision

- **SQLPage (v0.48) is the web UI.** It connects to SQL Server through `DATABASE_URL` in `.env`. The pages in `app/` read server and catalog information directly with T-SQL. Catalogs of other databases are read with dynamic SQL (`EXEC`) on a `QUOTENAME`d name that was first validated against `sys.databases`.
- **A Python script (`exporter/export.py`) does the export**, using `pyodbc` and the standard `sqlite3` module. SQLPage calls it with `sqlpage.exec`, which requires `allow_exec: true`. The script always prints a JSON result, and the page shows that with `JSON_VALUE` / `OPENJSON`.
- Exported files are written to `app/exports/` and served by SQLPage as static files.
- SQLPage only listens on `127.0.0.1`: it is a local tool for a trusted user.

## Consequences

- Two runtimes are needed (SQLPage and Python 3.10+), plus the Microsoft ODBC Driver for SQL Server. `start.ps1` sets them up.
- `allow_exec` lets the `.sql` files run programs. That is acceptable for a local, single-user tool, but the server must not be exposed to a network without adding authentication.
- The export runs synchronously inside the page request. That's fine for typical analysis extracts (60,000 rows take about 2 seconds), but very large exports will keep the page loading. Progress reporting (story 008) will need a different approach.
- The server is fixed by `DATABASE_URL`. Story 001 is covered as "connect to the configured server and choose a database". Connecting to other servers from the UI would require passing credentials to the exporter.
- Everything exported from `app/exports/` can be downloaded by anyone who can reach the server.
