# ADR 0002: One SQLPage app on SQLite, SQL Server through the Python exporter

- **Status:** Accepted
- **Date:** 2026-11-30
- **Supersedes:** [ADR 0001](0001-sqlpage-ui-with-python-exporter.md)
- **Specs:** [001](../../specs/001-export-to-sqlite.md), [003](../../specs/003-display-exported-model.md)

## Context

Two SQLPage apps were merged on the branch `export-and-display-model`:

- **The exporter** (ADR 0001): SQLPage connected to SQL Server, with T-SQL pages and a Python script that writes SQLite files.
- **The explorer** (branch `dynamic`): SQLPage on a SQLite database. It finds star schemas through SQLite pragmas, generates pages into `sqlpage_files`, and applies its schema through SQLPage migrations.

A SQLPage instance connects to exactly one database. The explorer depends on SQLite throughout, while the exporter only needed SQL Server to list databases and tables.

## Decision

1. **SQLPage stays on the explorer's SQLite database.** The export pages (`export/*.sql`) are written for SQLite.
2. **All SQL Server access goes through `exporter/export.py`.** It has the commands `databases`, `tables`, `export` and `unload`, which SQLPage calls with `sqlpage.exec` (`allow_exec: true`). Each command prints one JSON object, which the pages read with `json_extract` and `json_each`. The script always exits 0, so errors are shown on the page instead of failing it. The SQL Server connection is `SQLSERVER_URL` in `.env`.
3. **Exports are loaded into the explorer database as models.** The tables of an export file are copied into the explorer database as `<label>.<table>`, in one transaction, and registered in `export_model` (migration 0006). The dot keeps model tables apart from the explorer's demo tables and from each other. Because SQLite table names are case-insensitive, labels are too.
4. **The explorer database moves to `sqlpage/sqlpage.db`.** SQLPage serves files from the web root, which is the project root. At `./sqlpage.db` the database, which now contains exported data, could be downloaded. SQLPage never serves the `sqlpage/` folder.
5. **PascalCase keys get readable role names** (migration 0005), because SQL Server schemas usually name keys `DateKey` rather than `date_key`.

## Alternatives considered

- **Attach export files to the explorer at runtime** (`ATTACH` in `on_connect.sql`). Rejected: attachments are per connection and fixed at connect time, and the discovery views and generated SQL would all need schema-qualified names.
- **Run the explorer on SQL Server.** Rejected: that would rewrite the explorer's discovery, which is built on SQLite pragmas, and exports are SQLite files anyway.
- **Two SQLPage instances**, one per database. Rejected: two ports and no shared navigation, and the handover from export to explorer would still need a copy step.

## Consequences

- One app, one port, one menu. An export can be explored with one click.
- Exported data lives twice: in the export file and in the explorer database. Removing a model deletes the copy but keeps the file.
- `allow_exec` lets the `.sql` files run programs, and SQLPage passes its environment, including `SQLSERVER_URL`, to them. The app has no login and must only listen on 127.0.0.1.
- The export runs inside the page request: about 3 seconds for SalesDW, much longer for big tables. Progress reporting (story 008) needs a background job.
- A `sqlpage.db` created on this branch has migrations 0005 and 0006, which the `dynamic` and `main` branches don't have, so it won't start there.
