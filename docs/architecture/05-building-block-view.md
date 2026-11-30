# 5. Building Block View

## Level 1: Overall System

```
                      ┌──────────────────────── SQLPage (web root = project root) ─────────────────────────┐
 Browser ──HTTP──►    │  shell.sql (menu)                                                                  │
                      │  index.sql ──► generated page in sqlpage_files ──┐        export/*.sql             │
                      │        (explorer, spec 002)                      │   (export, specs 001 + 003)     │
                      └──────────────────────────────────────────────────┼───────────────┬─────────────────┘
                                                                         │ SQL           │ sqlpage.exec → JSON
                                                                         ▼               ▼
                                                   sqlpage/sqlpage.db  ◄──── load/unload ── exporter/export.py ──pyodbc──► SQL Server
                                                   (demo schema, meta_*      models               │
                                                    views, models)                                 ▼
                                                                                         exports/*.sqlite ──► download
```

| Building Block               | Description                                                                                          |
| ---------------------------- | ---------------------------------------------------------------------------------------------------- |
| `index.sql`                  | Explorer: overview of fact tables, fact table picker; generates and embeds the explorer page (spec 002) |
| `sqlpage/explorer.sql.tpl`   | Template of the explorer page: form, filters, chart, CSV (spec 002, ADR 0003)                        |
| `shell.sql`                  | Shared page shell with the Explore / Export menu                                                     |
| `export/index.sql`           | SQL Server connection, list of databases, models in the explorer and their removal (specs 001, 003)  |
| `export/database.sql`        | Table selection, model name, "Load into the explorer" switch (specs 001, 003)                        |
| `export/run.sql`             | Runs the export and shows the result, download and Explore buttons (specs 001, 003)                  |
| `export/unload.sql`          | Removes a model (spec 003)                                                                           |
| `exporter/export.py`         | Everything that touches SQL Server, writes export files, and loads/unloads models (ADR 0002)         |
| `sqlpage/migrations/`        | Explorer database schema: demo star schema (0002), discovery views (0004, 0005), model registry (0006) |
| `sqlpage/sqlpage.db`         | Explorer database (not in git; created by the migrations on first start)                             |
| `exports/`                   | Exported SQLite files, served for download (not in git)                                               |
| `sqlserver/`                 | SalesDW sample database for SQL Server and the script that creates it                                |
| `start.ps1`                  | Sets up `sqlpage.exe`, `.env` and the Python environment, then starts SQLPage                        |

## Level 2: Component Details

### exporter/export.py

| Command     | Used by               | Does                                                                                  |
| ----------- | --------------------- | ------------------------------------------------------------------------------------- |
| `databases` | `export/index.sql`    | Server name, version, login, and the online user databases                           |
| `tables`    | `export/database.sql` | Tables of a database with schema, row count and object_id                            |
| `export`    | `export/run.sql`      | Copies tables (by object_id) into a new file; with `--explore`, loads it as a model   |
| `unload`    | `export/unload.sql`   | Drops a model's tables, generated pages and registry row                              |

Every command prints one JSON object (`{"ok": true, ...}` or `{"ok": false, "error": ...}`) and exits 0.

### Explorer discovery views (migrations 0004, 0005)

| View              | Contents                                                                   |
| ----------------- | -------------------------------------------------------------------------- |
| `meta_fact_table` | Tables with foreign keys that no other table references                   |
| `meta_dimension`  | Single-column foreign keys of fact tables: role, dimension table and key  |
| `meta_attribute`  | Non-key columns of dimension tables, keyed `a1`, `a2`, ... per fact table |
| `meta_measure`    | Row count, and sum/avg/min/max of numeric non-key fact columns            |

See [ADR 0002](decisions/0002-one-sqlpage-app-on-sqlite.md) and [ADR 0003](decisions/0003-generated-explorer-pages.md) for the reasoning.
