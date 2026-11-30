# Gebeurtenis en detail browser (SQLPage + Python, SQLite or SQL Server)

A SQLPage rewrite of the Excel pivot table "Gebeurtenis en detail browser". For a tumour selection it shows which events, event details and outcomes occur, and in how many distinct episodes. It offers five fixed questions ("views"), multi-select filters, drill-down links and CSV download.

User-facing docs, including the configuration reference, are in `README.md`. The analysis of the Excel version is in `docs/analysis/gebeurtenis-en-detail-browser.md`.

## Running

```
.\start.ps1               # serves http://127.0.0.1:8080; -Port 8083 for another port
```

`start.ps1`:
- downloads `sqlpage.exe`;
- creates `.env` from `.env.example`;
- sets up `.venv` with `pyodbc`, and puts `.venv\Scripts` first on PATH, so `sqlpage.exec('python', ...)` finds it;
- starts SQLPage.

- **SQLPage config:** `sqlpage/sqlpage.json` (`allow_exec` is on). SQLPage's own database is `sqlpage/sqlpage.db`, created on first start. It holds only the demo data, and lives inside `sqlpage/` because SQLPage serves the project root, but never `sqlpage/`.
- **Browser config:** `BROWSER_CONFIG` in `.env` selects `config/*.json` (default `config/demo.json`). Restart SQLPage after changing `.env`: it reads the file at startup and passes it on to Python.
- **Never put `DATABASE_URL` in `.env`:** SQLPage reads that file too, and would switch away from SQLite.

## Layout

- `index.sql`: the whole UI. Calls `browser/browser.py` once, then renders its JSON.
- `browser/browser.py`: all querying, for both SQLite and SQL Server. One command: `query -- <get-variables-json>`.
- `browser/load_demo_sqlserver.py`: copies the demo tables from `sqlpage/sqlpage.db` to a SQL Server database (default `GebeurtenisDemo`).
- `config/demo.json`, `config/sqlserver-demo.json`: configurations (source, relation, column mapping, labels, filters, defaults, limits).
- `sqlpage/migrations/0001_gebeurtenis_demo.sql`: fictitious demo data (normalized tables and the flat view `v_gebeurtenis_detail`). The data is generated deterministically from id hashes, not with `random()`.
- `docs/analysis/`: the analysis of the Excel version.

## How it works

- **Request:**
  - `index.sql` passes `sqlpage.variables('get')` to Python as a single JSON argument, after `'--'`;
  - multi-selects named `x[]` arrive as arrays under `x`;
  - Python validates everything against the configuration and ignores unknown keys.
- **First visit:** a request without `view` gets `defaults` from the config. The form always submits `view`, so clearing every filter doesn't bring the defaults back.
- **Queries:** `browser.py` builds the SQL once for both dialects:
  - quoted identifiers (`"x"`), `?` parameters, `COUNT(DISTINCT)`, `IN (...)`;
  - no `LIMIT`/`TOP`: row limits use `fetchmany(n + 1)`, which also detects truncation;
  - per request, it runs one `SELECT DISTINCT` per filter (under the other filters when `cascade_options` is on), one total and one grouped query;
  - the relation is a quoted `table` or a parenthesized `query` from the config.
- **The count is distinct:**
  - the total is a separate `COUNT(DISTINCT episode)` over the whole selection, never a sum of rows;
  - the percentage is row / total.
- **Output:**
  - Python returns the filter fields with their options, plus the table and the CSV as ready-made lists of SQLPage components;
  - `index.sql` renders those with the `dynamic` component, because the columns differ per view;
  - drill-down links are markdown cells with query strings built in Python, since `sqlpage.url_encode` can't be applied per row.
- **CSV:** with `format=csv`, a `dynamic` component holding a `csv` component comes first, and every UI statement is guarded with `WHERE COALESCE($format, '') <> 'csv'`.
- **Errors:** `browser.py` always prints one JSON object and exits 0, because a non-zero exit fails the whole page. Errors are `{"ok": false, "error": "..."}`, shown in an alert.

## Changing things

- **A new filter field:** add it to `fields` and `filters` in the config. No code change is needed.
- **A new view:** add an entry to `VIEWS` in `browser.py`, and to the `default_view` list in `README.md`.
- **Required fields:** `type`, `gebeurtenis`, `detail`, `uitkomst` and `jaar` are used by the views. `DRILL` defines which fields link to which view.
- **SQL compatibility:** keep the SQL valid for both SQLite and SQL Server, and check new SQL against both (see Testing).

## Gotchas

- **`SET` variables are text:** compare `$ok` with `'1'`, not `1`. `COALESCE($ok, 0) <> 1` is always true.
- **SQLite affinity:** filters compare columns directly (`col IN (?)`) so that SQLite applies the column's affinity, e.g. year `2021` matches the parameter `'2021'`. Wrapping the column (e.g. `COALESCE(col, '')`) breaks that.
- **Migrations:** never edit or remove a migration that has already been applied to `sqlpage.db`; add a new numbered file instead.
- **Loading SQL Server:** use one transaction per bulk insert. With autocommit, SQL Server flushes its log after every row, which makes loading take minutes instead of seconds.

## Testing

- **Test suite:** none. With SQLPage running, check pages with curl:

  ```
  curl -s -G http://127.0.0.1:8083/ -d view=uitkomsten --data-urlencode 'hoofdgroep[]=Long' --data-urlencode 'detail[]=99D43 - Differentiatiegraad'
  curl -s "http://127.0.0.1:8083/?view=details&hoofdgroep%5B%5D=Borst&format=csv"
  ```

- **The script without the UI:**

  ```
  BROWSER_CONFIG=config/sqlserver-demo.json .venv/Scripts/python.exe browser/browser.py query -- '{"view":"details","hoofdgroep":["Long"]}'
  ```

- **Comparing the sources:**
  - run the same requests with `config/demo.json` and `config/sqlserver-demo.json`; the tables and options must be identical;
  - the SQL Server demo database is filled by `browser/load_demo_sqlserver.py`;
  - the local SQL Server runs in the Docker container `sqlserver`, with the connection from `.env`.
- **Separate instance:** the user usually has other SQLPage instances on ports 8080–8082 (other worktrees). Use another port, e.g. `.\start.ps1 -Port 8083`.
- **Stopping instances:** only stop instances you started. Stop by PID, after checking the path with `(Get-Process -Id <pid>).Path`, never by image name.
- **Checking query results:** use Python's `sqlite3` module (`python -I`) and `sqlcmd`. The `sqlite3` CLI is not installed.
- **Visual checks:** Tom Select dropdowns and the table layout can't be checked from the shell; ask the user to look in the browser.

## Environment

- **Machine:** Windows 11, Git Bash.
- **Tools:**
  - Python 3, git
  - `sqlcmd`
  - GitHub CLI at `C:\Program Files\GitHub CLI\gh.exe`
  - Docker via Rancher Desktop
- **SQLPage v0.48.0:** `sqlpage.exe`, `sqlpage/sqlpage.db`, `.venv/` and `.env` are not in git.

## Git

- **Remote:** `github.com/matthieupeeters/itacademy` (public). **Never commit real NKR data, internal server names or the original Excel file.** The demo data is fictitious.
- **Branches:**
  - `main`: sales explorer
  - `dynamic`: schema-driven explorer
  - `export-and-display-model`: explorer plus SQL Server export
  - `Gebeurtenis_en_detail_browser`: this branch, in `../Gebeurtenis_en_detail_browser`
- **Commit identity** is set in the repo config; don't change the global git config.
- **Line endings:** `.gitattributes` forces LF, because SQLPage checksums applied migrations.
