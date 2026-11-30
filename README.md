WARNING: AI generated code

# Data Explorer with SQL Server export

A [SQLPage](https://sql-page.com) app for data engineers:

- **Export** a chosen set of tables from a SQL Server database into a single, self-contained SQLite file, with column types, primary keys and foreign keys.
- **Explore** any star schema: the explorer finds fact tables, dimensions and measures from the foreign keys, so an export can be checked with charts right after it's made. It works without code changes, both for the built-in demo schema and for exported models.

Specs: [docs/specs](docs/specs/README.md) · Stories: [docs/product/story-map.md](docs/product/story-map.md) · Architecture: [docs/architecture](docs/architecture/00-table-of-contents.md)

## Quick start

Requirements (Windows):
- **Python** 3.10 or newer
- **Microsoft ODBC Driver 17 or 18 for SQL Server**: comes with the SQL Server tools, or install it with `winget install Microsoft.msodbcsql.18`
- **A SQL Server** to export from: see [sqlserver/README.md](sqlserver/README.md) to run one in Docker with the SalesDW sample database

```powershell
.\start.ps1              # http://localhost:8080
.\start.ps1 -Port 8082   # if 8080 is taken
```

On first run, `start.ps1`:
- downloads `sqlpage.exe` (v0.48.0)
- creates a Python environment in `.venv/` with `pyodbc`
- copies `.env.example` to `.env`; edit `SQLSERVER_URL` there to export from another server

On its first start, SQLPage creates the explorer database `sqlpage/sqlpage.db` with a demo star schema.

## Features

### Export from SQL Server ([spec 001](docs/specs/001-export-to-sqlite.md))

Open **Export from SQL Server** in the menu.

1. **Choose a database.** The page shows the connected server (name, version, login) and its user databases, with size and creation date.
2. **Tick the tables** to export, or use *Select all*. Each table shows its schema and row count.
3. Click **Export to SQLite.** The result page shows the file name, size and duration, and the rows per table, with a **Download SQLite file** button.

What's in the file (`exports/<database>_<timestamp>.sqlite`):

| SQL Server                        | SQLite                                                                         |
| --------------------------------- | ------------------------------------------------------------------------------ |
| `dbo.Customer`, `fact.Sales`      | `Customer`, `fact_Sales` (schema prefix except for `dbo`)                       |
| Column types                      | The SQL Server type as declared type, e.g. `DECIMAL(10,2)`, `NVARCHAR(50)`, `DATE`; alias types such as `sysname` become their base type |
| `NOT NULL`, primary keys, unique keys | Kept, including composite keys                                             |
| Foreign keys                      | Kept between exported tables; keys to tables that weren't exported are left out |
| Dates and times                   | ISO 8601 text, e.g. `2024-01-31`, `2020-03-14 03:33:00`                        |
| `DECIMAL`, `MONEY`                | Numbers (SQLite REAL), so values with more than 15 significant digits are rounded |
| Spatial, `xml`, `hierarchyid`, ... | Text                                                                          |

Errors (no connection, nothing selected, a table that was dropped meanwhile, name clashes) are shown on the page, and never leave a half-written file behind.

### Explore the exported model ([spec 003](docs/specs/003-display-exported-model.md))

On the table page, **Load into the explorer** is on by default:
- **Name:** the export is loaded into the explorer as a *model* named after the database, or a name you choose.
- **Tables:** the model's tables are called `<model>.<table>`, e.g. `SalesDW.fact_Sales`.
- **Explore buttons:** the result page has an **Explore …** button for each of the model's fact tables.
- **Replacing:** exporting again under the same name replaces the model.

*Export from SQL Server* also lists the **models in the explorer**:
- **Details:** source server and database, number of tables and rows, and when it was loaded.
- **Removing:** **Remove from explorer** deletes a model's tables from the explorer. The export file stays available.

### Explore any star schema ([spec 002](docs/specs/002-explore-star-schema.md))

**Explore** (the home page) shows every fact table with its dimensions and measures, and a chart for the selected fact table:
- **How tables are recognised:**
  - **Fact table:** a table with foreign keys that no other table references.
  - **Dimensions (roles):** the fact table's single-column foreign keys, named after the key column, e.g. `DateKey` → *Date*, `customer_id` → *customer*.
  - **Measures:** row count, and sum, average, min and max of every other numeric fact column.
- **Chart:** pick the x-axis and an optional breakdown (series) from the dimension attributes, a measure, and the chart type (line, area, column, bar, pie, heatmap; optionally stacked). The URL holds the full selection, so you can bookmark or share it.
- **Filters:** a multi-select for every attribute with up to 200 distinct values. Members that have no data under the other filters are shown in *italics*.
- **Download CSV:** the chart's figures as `x, series, y`.

### Known limitations

- **One server:** the SQL Server is the one in `.env`; you can't switch servers from the UI.
- **Whole tables only:** exports always copy whole tables. Choosing columns or filtering rows (stories 004, 005) isn't built yet.
- **Waiting:** the page waits while an export runs, without a progress bar.
- **Snowflaked dimensions** (e.g. Store → Region) aren't followed, so region or category names aren't available as attributes.
- **Every numeric fact column is a measure**, including ones that don't add up meaningfully, such as `OrderLine`.
- **Local use only:** the app has no login, and its pages can run the exporter (`allow_exec`). It listens on 127.0.0.1 only; don't expose it to a network. Forms that change something refuse requests from other websites.

## Tests

The test suite is in [tests/](tests/) and uses Python's built-in `unittest`, so it needs nothing beyond what `start.ps1` installs. Run it from the project root, after `start.ps1` has run once (for `sqlpage.exe` and `.venv`):

```powershell
.venv\Scripts\python.exe -m unittest discover tests           # everything
.venv\Scripts\python.exe -m unittest discover tests -v        # with test names
.venv\Scripts\python.exe -m unittest discover tests -p test_exporter.py   # one file
```

| File                 | Tests                                                                                   | Needs                    |
| -------------------- | --------------------------------------------------------------------------------------- | ------------------------ |
| `test_exporter.py`   | Exporter functions: type mapping, `CREATE TABLE`, model names, file names               | —                        |
| `test_discovery.py`  | Discovery of fact tables, dimensions, attributes and measures                            | —                        |
| `test_models.py`     | Loading exports into the explorer and removing them; the exporter's command line         | —                        |
| `test_pages.py`      | Explorer page, CSV download, filters, models in the explorer, export page checks          | `sqlpage.exe`            |
| `test_sqlserver.py`  | Exporting from SQL Server, end to end, from the command line and through the pages       | SQL Server with SalesDW  |

The tests never touch your own data: they work on temporary databases, and the page tests start their own SQLPage on a free port in a temporary copy of the app. Tests whose requirements are missing are skipped, with the reason. To skip them on purpose, set `SKIP_SQLSERVER=1` or `SKIP_SQLPAGE=1`. The SQL Server tests use `SQLSERVER_URL` from `.env` and the SalesDW database from [sqlserver/README.md](sqlserver/README.md).

## Project layout

| Path                         | Contents                                                                         |
| ---------------------------- | -------------------------------------------------------------------------------- |
| `index.sql`                  | Explorer home page; generates the explorer page per fact table                  |
| `shell.sql`                  | Shared page shell with the menu                                                 |
| `export/*.sql`               | Export pages                                                                    |
| `exporter/export.py`         | SQL Server access, export and model loading, called by the export pages         |
| `sqlpage/sqlpage.json`       | SQLPage settings (database, port, `allow_exec`)                                 |
| `sqlpage/migrations/`        | Explorer database schema, demo data and discovery views                         |
| `sqlpage/explorer.sql.tpl`   | Template of the generated explorer page                                         |
| `exports/`                   | Exported SQLite files (not in git)                                              |
| `sqlserver/`                 | SalesDW sample database for SQL Server                                          |
| `tests/`                     | Test suite (see [Tests](#tests))                                                |
| `docs/`                      | Story map, specs, arc42 architecture docs and decisions, review notes           |

For developers and AI agents, [AGENTS.md](AGENTS.md) explains how the pieces work and how to test changes.
