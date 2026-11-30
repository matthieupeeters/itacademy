# Data Explorer with SQL Server export (SQLPage + SQLite + Python)

A SQLPage app with two halves:
- **Export:** export tables from SQL Server into a SQLite file, and optionally load them into the explorer as a *model* (`<label>.<table>`).
- **Explore:** discover the star schemas in the explorer's SQLite database and explore any fact table: filter on dimension members, pick the x-axis/series attributes, measure and chart type, and download the aggregated selection as CSV. New or changed fact and dimension tables show up without code changes.

User-facing docs are in `README.md`. Specs are in `docs/specs/` (start with `docs/specs/README.md`), and the architecture decisions in `docs/architecture/decisions/`.

## Running

```
.\start.ps1               # serves http://127.0.0.1:8080; -Port 8082 for another port
```

`start.ps1` downloads `sqlpage.exe`, creates `.env` from `.env.example`, sets up `.venv` with `pyodbc`, puts `.venv\Scripts` first on PATH (so `sqlpage.exec('python', ...)` finds pyodbc) and starts SQLPage.

- **Config:** `sqlpage/sqlpage.json`. The database is `sqlpage/sqlpage.db`, created on first start. It lives inside `sqlpage/` because SQLPage serves the project root, but never `sqlpage/`.
- **SQL Server connection:** `SQLSERVER_URL` in `.env`. Never put `DATABASE_URL` in `.env`: SQLPage reads that file too, and would switch away from SQLite.
- **Reloading:** SQLPage reloads `.sql` pages on change. Restart it after changing `sqlpage.json`, `.env` or migrations.
- **Exporter:** a SQL Server for it is described in `sqlserver/README.md` (Docker + SalesDW sample database, `sqlserver\run-migrations.ps1`).

## Layout

- `index.sql`: fact table overview and picker; generates and embeds the explorer page for the chosen fact table.
- `shell.sql`: shared shell with the Explore / Export menu, included with `sqlpage.run_sql('shell.sql')`.
- `sqlpage/explorer.sql.tpl`: template of the explorer page (form, chart, CSV), with `{{PLACEHOLDERS}}`.
- `export/`: export pages; `index.sql` (server, databases, models), `database.sql` (table selection), `run.sql` (export + load), `unload.sql` (remove a model).
- `exporter/export.py`: all SQL Server access, writing export files, loading and unloading models. Commands: `databases`, `tables <db>`, `export <db> [<ids-json>] [--label=X] [--explore]`, `unload --label=X`.
- `exports/`: export files, served at `/exports/<file>` (not in git).
- `sqlpage/migrations/`: schema and data, applied by SQLPage at startup.
  - `0002_sales_star_schema.sql`: demo star schema, `fact_sales` + `dim_date`, `dim_product`, `dim_store`, `dim_customer`.
  - `0004_dynamic_explorer.sql`: `sqlpage_files` and the schema discovery views `meta_fact_table`, `meta_dimension`, `meta_attribute`, `meta_measure`.
  - `0005_pascal_case_roles.sql`: recreates `meta_dimension` so `DateKey`/`CustomerID` give roles `Date`/`Customer`.
  - `0006_export_models.sql`: `export_model`, the registry of models loaded into the explorer.
  - `0001_create_items.sql`, `0003_ui_metadata.sql`: unused leftovers from earlier versions; kept because applied migrations must not disappear.
- `tests/`: test suite (`unittest`), see Testing.
- `sqlserver/`: SalesDW sample star schema for SQL Server (T-SQL scripts) and `run-migrations.ps1`.
- `docs/`: story map, specs, arc42 docs and ADRs, review notes. `.claude/skills/` and `.github/` hold the story-mapping and spec workflows; keep the two copies in sync.

## How it works

### Explorer

- **Discovery** (views in migrations 0004/0005, computed live from `pragma_foreign_key_list` / `pragma_table_info`):
  - fact table = a table with foreign keys that no other table references;
  - dimension = each single-column foreign key of a fact table (so two keys to `dim_date` are two roles). The role name is the key column without `_key`/`_id`, or without `Key`/`Id`/`ID` after a lowercase letter or digit (`DateKey` → `Date`);
  - attribute = every non-key column of a dimension table, keyed `a1`, `a2`, … in schema order;
  - measure = sum/avg/min/max of every numeric, non-key fact column, plus a row count.
- **Generation**: SQLite cannot run dynamic SQL, so `index.sql` fills the template with SQL fragments built from the views and upserts the result into `sqlpage_files` as `dynamic/<hex of fact name>.sql`. SQLPage serves files from that table; `index.sql` embeds it with `sqlpage.run_sql`. The page is regenerated on every request, but only written when its contents changed.
- **Explorer page** (the template):
  - GET form with `auto_submit` and `action = index.sql`, so the URL holds the full selection.
  - Multi-select filters are named `a1[]`, `a2[]`, …; SQLPage delivers them as JSON arrays. Anything that isn't a JSON array means "no filter". Only attributes with ≤ 200 distinct values get a filter field.
  - Defaults: x = the attribute of the first dimension with the most distinct values (at most 12); series = the attribute of the second dimension with the fewest distinct values (at least 2); measure = the first sum.
  - `format=csv` (used by the Download CSV link, which points straight at the generated page) makes the `csv` component the first one; every UI statement is guarded with `WHERE COALESCE($format, '') <> 'csv'`.
  - Members with no facts under the *other* filters are italicized via a generated `<style>` block that targets Tom Select's `data-value` attributes. It is computed per dimension (`keys_N` CTEs) to stay fast.

### Export and models

- SQLPage only talks to SQLite. The export pages call `sqlpage.exec('python', 'exporter/export.py', ...)` and read the JSON it prints with `json_extract` / `json_each`.
- The exporter always prints exactly one JSON object and exits 0, because a non-zero exit fails the whole page. Errors are `{"ok": false, "error": "..."}`, shown in an alert.
- Tables are selected by SQL Server `object_id` (checkbox values), so names never go into SQL text. Export files get a unique name (`_2`, `_3` within the same second), are written as `.partial` and renamed when complete.
- With `--explore`, the explorer database is checked before the export starts. If loading still fails, the export counts as successful and the reason is in `model_error`.
- **Loading a model**: the export file is `ATTACH`ed to the explorer database, and in one `BEGIN IMMEDIATE` transaction:
  1. the old model's tables, generated pages and registry row are dropped;
  2. each table's `CREATE TABLE` is copied with `<label>.` put before its name and its `REFERENCES` targets;
  3. the rows are copied and the model is registered in `export_model`.

  Labels are case-insensitive, like SQLite table names.

## Changing the explorer

Edit `sqlpage/explorer.sql.tpl`. To add a placeholder, compute its value in the `p` CTE of `index.sql` and add a `replace(...)` for it (keep the count of `replace(` calls equal to the number of placeholders).

## Changing the export

- New SQL Server queries belong in `exporter/export.py`, returning JSON. Pages only format it.
- `sqlpage.exec` quirks:
  - Its arguments must be literals or variables; compute them with `SET` first.
  - It leaves out NULL arguments entirely, which is how optional flags (`$label_arg`, `$explore_arg`) work.
  - Put options first, then `'--'`, then user input (database name, table ids). Otherwise a name like `-h` is read as an option.
  - It passes SQLPage's environment, including `SQLSERVER_URL`, to the program.
- Pages that change state (POST) start with an `Origin` check against `Host` (CSRF); copy it to new ones.
- `sqlpage.url_encode()` can't be applied per row; the exporter returns `url_name` fields, or pages encode with a `replace()` chain.
- Specs come first: update `docs/specs/` when behaviour changes, and add stories to `docs/product/story-map.md` before specifying new features (keep story numbers stable).

## Gotchas

- **Migrations:**
  - Never edit or remove a migration that has already been applied to `sqlpage.db`; add a new numbered file instead.
  - Databases created on this branch have migrations 0005 and 0006, which `dynamic` and `main` lack, so they won't start there; delete the database to rebuild.
- **SQLPage parses SQL before SQLite sees it, and rewrites it:**
  - SQLite-only syntax can fail with "Parsing failed", e.g. `x IS NOT 'value'`; use `COALESCE(x, '') <> 'value'`.
  - In `index.sql`, an empty string written as `''''` inside a string literal loses a quote. Avoid empty literals in generated SQL.
- `SET` variables are stored as text. JSON `true`/`false` from `json_extract` become `1`/`0`.
- The csv component writes SQL `NULL` as the text `null`; return `''` instead where that matters (see the series column in the template).
- SQLite table names are case-insensitive: the demo's `fact_sales` and an export's `fact_Sales` would clash, which is one reason models get a `<label>.` prefix.

## Testing

- **Test suite:** `tests/`, stdlib `unittest`: `.venv\Scripts\python.exe -m unittest discover tests` (about 80 s; see README.md for what each file covers).
  - `tests/support.py` builds throwaway explorer databases from the migrations, and `SQLPageServer` runs a private SQLPage on a free port in a temporary copy of the app. Tests never touch `sqlpage/sqlpage.db`, `exports/` or running instances.
  - Tests that need `sqlpage.exe` or SQL Server (SalesDW) skip themselves when it's missing; `SKIP_SQLPAGE=1` / `SKIP_SQLSERVER=1` skip them on purpose.
  - The demo fact data is random, so page tests compare against queries on the instance's own database (`server.query`) rather than fixed numbers.
  - Add tests with every behaviour change. If a test copies a new file or folder into the temporary app, add it to `SQLPageServer.COPY`.
- **Manual checks:** with SQLPage running, check pages with curl. If the explorer fails to parse, the generated SQL is in `sqlpage_files.contents`.

  ```
  curl -s -G http://127.0.0.1:8082/index.sql -d fact=fact_sales -d x=a2 --data-urlencode 'a11[]=Home'
  curl -s -d "db=SalesDW&label=SalesDW&explore=on&tables[]=<object_id>" http://127.0.0.1:8082/export/run.sql
  ```

- **Separate instance:** the user usually has SQLPage running on port 8080 from `../sqlpage-app` (`main`). To test this branch without touching it, run `.\start.ps1 -Port 8082` from this folder. Each worktree has its own `sqlpage/sqlpage.db`.
- **Stopping instances:** only stop SQLPage instances you started. Several run at once, so stop by PID (check the path with `(Get-Process -Id <pid>).Path`), never by image name.
- **The exporter without the UI:** `.venv\Scripts\python.exe exporter\export.py tables SalesDW`. Object ids for test requests come from that output. The SalesDW database must exist (see `sqlserver/README.md`).
- **Schema discovery:** add extra fact/dimension tables to the test database (never in a migration unless asked). For example: a second fact table with two foreign keys to `dim_date`, a foreign key without a column name, a column name with a space.
- **Links in rendered HTML are entity-encoded** (`&#x3D;`, `&amp;`); decode them before requesting them with curl.
- **Checking query results:** use Python's `sqlite3` module (`python -I`) against `sqlpage/sqlpage.db`, and `sqlcmd` against SQL Server. The `sqlite3` CLI is not installed.
- **"Parsing failed"** points at the end of the statement, not the cause. Find the culprit by requesting a scratch page that contains a growing prefix of the generated statements.
- **Visual checks:** page edits can't be checked visually from the shell (chart rendering, Tom Select dropdowns); ask the user to look in the browser.

## Environment

- **Machine:** Windows 11, Git Bash.
- **Tools:**
  - Python 3 (`python`), Node.js, git
  - `sqlcmd` (go-sqlcmd)
  - GitHub CLI at `C:\Program Files\GitHub CLI\gh.exe` (may not be on PATH in older shells)
  - Docker via Rancher Desktop: SQL Server runs in the `sqlserver` container
- **SQLPage v0.48.0:** `sqlpage.exe`, `sqlpage/sqlpage.db`, `.venv/`, `.env` and `exports/*` are not in git.

## Git

- **Remote:** `github.com/matthieupeeters/itacademy` (public). `gh` is logged in with a fine-grained token scoped to this repo only; git uses it via `gh auth git-credential`.
- **Branches:**
  - `main`: hand-written explorer for the sales star schema, in `../sqlpage-app`
  - `dynamic`: schema-driven explorer, in `../sqlpage-app-dynamic`
  - `export-and-display-model`: this branch, explorer plus SQL Server export, in `../sqlpage-app-export-and-display-model`
- **Commit identity** is set in the repo config (GitHub noreply address); don't change the global git config.
- **Line endings:** `.gitattributes` forces LF, because SQLPage checksums applied migrations, so a CRLF checkout would make them look modified.
- **Personal settings:** `.claude/settings.json` in this worktree holds the user's personal hooks. Don't commit it.
