WARNING: AI generated code

# Gebeurtenis en detail browser

A web version of the Excel pivot table "Gebeurtenis en detail browser", built with [SQLPage](https://sql-page.com). For a selection of tumours it shows which events (gebeurtenissen), event details and outcomes (uitkomsten) occur, and in how many episodes. The analysis of the Excel version is in [`docs/analysis/gebeurtenis-en-detail-browser.md`](docs/analysis/gebeurtenis-en-detail-browser.md).

The data comes from a SQLite demo database (fictitious data) or from SQL Server, chosen in a configuration file.

## Starting

```powershell
.\start.ps1               # http://localhost:8080; .\start.ps1 -Port 8081 for another port
```

The first start downloads `sqlpage.exe`, creates `.env` from `.env.example`, and sets up a Python environment (`.venv`) with `pyodbc`. You need Python 3.10 or newer. For SQL Server you also need the Microsoft ODBC Driver 17 or 18 for SQL Server.

## Using it

- **Vraag (question):** pick one of the five questions from the Excel version:
  - which events occur;
  - which details occur;
  - which outcomes occur;
  - which event and detail combinations occur;
  - which details occur in which incidence year.
- **Filters:**
  - every filter is a multi-select, and the page updates on every change;
  - the options of each filter only show values that occur under the other filters;
  - a tumour group must be chosen before anything is counted.
- **Drilling down:** click an event to see its details, and a detail to see its outcomes.
- **Counts:**
  - *Aantal episodes* counts **distinct** episodes, so the rows don't add up to the total;
  - *% van totaal* is the share of all episodes in the selection.
- **Sharing and downloading:**
  - the URL holds the whole selection, so you can bookmark or share it;
  - **Download CSV** saves the table (`;`-separated, with a decimal comma, for Excel with Dutch settings).

## Configuration

`BROWSER_CONFIG` in `.env` selects a JSON configuration file. Restart the app after changing `.env`.

| File | Source |
|---|---|
| `config/demo.json` (default) | Fictitious demo data in SQLite (`sqlpage/sqlpage.db`) |
| `config/sqlserver-demo.json` | The same demo data in SQL Server (see below) |

To use your own data warehouse, copy one of them, adjust it, and point `BROWSER_CONFIG` at the copy.

### The data the browser needs

The browser queries one *relation*, a table, view or query, with one row per episode × event × detail (× outcome) and these columns:

- an episode id, which is counted distinct;
- the event type, the event, the detail, the outcome and the incidence year;
- any number of extra columns to filter on, for example tumour type, episode type or sex.

Events without details, and details without an outcome, have NULL there (shown as `-`).

### Settings

| Key | Meaning |
|---|---|
| `title` | Page title. |
| `source.type` | `"sqlite"` or `"sqlserver"`. |
| `source.path` | SQLite: database file, relative to the project folder. |
| `source.connection_env` | SQL Server: environment variable with the connection (default `SQLSERVER_URL`, see below). |
| `source.database` | SQL Server: database name. |
| `source.query_timeout` | SQL Server: seconds before a query is cancelled (default 60). |
| `source.description` | Text shown in the page footer as the source. |
| `relation.table` | Table or view, optionally with schema: `"dbo.v_gebeurtenis_detail"`. |
| `relation.query` | Or a `SELECT` that produces the relation (no `ORDER BY`). Instead of `relation.table`. |
| `episode_column` | Column with the episode id. |
| `fields` | Field name → `{"column": ..., "label": ...}`. Fields `type`, `gebeurtenis`, `detail`, `uitkomst` and `jaar` are required. Field names are lowercase letters, digits and `_`. |
| `filters` | Fields shown as filters, in order. `gebeurtenis` and `detail` are added when missing, because drill-down links filter on them. |
| `required_filters` | Fields that must have a value before anything is counted (guards against huge queries). |
| `defaults` | Filter values used on the first visit, e.g. `{"hoofdgroep": ["Hoofd en hals"]}`. |
| `default_view` | `gebeurtenissen`, `details`, `uitkomsten`, `combinaties` or `jaren`. |
| `cascade_options` | `true`: a filter's options are limited by the other filters. `false`: all values (fewer and simpler queries). |
| `max_rows` | Maximum number of table rows (default 1000); the page says when the result is cut off. |
| `max_options` | Maximum number of options per filter (default 500). |
| `csv_separator`, `csv_decimal_comma` | CSV format (default `;` and `true`). |

Column names in the configuration are quoted as identifiers. Filter values are always passed as query parameters, never as SQL text.

### SQL Server connection

`SQLSERVER_URL` in `.env` (or the variable named in `source.connection_env`) is either:

- a URL with SQL Server authentication, `mssql://user:password@host:port`;
- an ODBC connection string, for example for Windows authentication:
  `Driver={ODBC Driver 18 for SQL Server};Server=myserver\prod;Trusted_Connection=yes;Encrypt=yes`

Either way, the database comes from `source.database`. The browser connects read-only.

### Demo data in SQL Server

To try the SQL Server source with the fictitious demo data:

1. Start a SQL Server, for example in Docker; see `sqlserver/README.md` on the `export-and-display-model` branch.
2. Start the app once, so that `sqlpage/sqlpage.db` exists.
3. Copy the demo data into database `GebeurtenisDemo`:

   ```powershell
   .venv\Scripts\python.exe browser\load_demo_sqlserver.py
   ```

4. Set `BROWSER_CONFIG=config/sqlserver-demo.json` in `.env` and restart.

`config/sqlserver-demo.json` builds the relation with a `query` that joins the normalized demo tables. That's an example of mapping a star schema without creating a view.
