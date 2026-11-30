# 5. Building Block View

## Level 1: Overall System

<!-- Top-level decomposition of the system into its main building blocks -->

```
 Browser ──HTTP──► SQLPage (app/*.sql) ──T-SQL──► SQL Server
                        │                             ▲
                  sqlpage.exec                        │ pyodbc
                        ▼                             │
                exporter/export.py ───────────────────┘
                        │
                        ▼
              app/exports/*.sqlite ──(static download)──► Browser
```

| Building Block       | Description                                                                                           |
| -------------------- | ----------------------------------------------------------------------------------------------------- |
| `app/index.sql`      | Shows the server connection and lists the user databases (story 001)                                   |
| `app/database.sql`   | Lists the tables of a database with row counts and lets the user tick the ones to export (story 003)   |
| `app/export.sql`     | Runs the exporter and shows the result with a download button (story 007)                              |
| `exporter/export.py` | Copies the selected tables, with column types, primary keys and foreign keys, into a new SQLite file    |
| `sqlpage/sqlpage.json` | SQLPage configuration (web root, port, `allow_exec`)                                                 |

See [ADR 0001](decisions/0001-sqlpage-ui-with-python-exporter.md) for the reasoning.

## Level 2: Component Details

<!-- Decomposition of individual building blocks from level 1 -->

### [Component Name]

<!-- Purpose, interfaces, contained building blocks -->

```
[diagram placeholder: level 2 building blocks]
```

## Level 3: Internal Structure (if needed)

<!-- Further decomposition only where architecturally significant -->
