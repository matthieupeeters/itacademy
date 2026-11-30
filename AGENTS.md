# Data Explorer (SQLPage + SQLite)

A SQLPage app that discovers the star schemas in its SQLite database and lets you explore any fact table: filter on dimension members, pick the x-axis/series attributes, measure and chart type, and download the aggregated selection as CSV. New or changed fact and dimension tables show up without code changes.

## Running

```
sqlpage.exe            # from this folder; serves http://127.0.0.1:8080
```

Config is in `sqlpage/sqlpage.json` (database `sqlpage.db`, created on first start). SQLPage reloads `.sql` pages on change; no restart needed for page edits.

## Layout

- `index.sql` – fact table overview and picker; generates and embeds the explorer page for the chosen fact table.
- `sqlpage/explorer.sql.tpl` – template of the explorer page (form, chart, CSV), with `{{PLACEHOLDERS}}`.
- `sqlpage/migrations/` – schema and data, applied by SQLPage at startup.
  - `0002_sales_star_schema.sql` – demo star schema: `fact_sales` + `dim_date`, `dim_product`, `dim_store`, `dim_customer`.
  - `0004_dynamic_explorer.sql` – `sqlpage_files` and the schema discovery views `meta_fact_table`, `meta_dimension`, `meta_attribute`, `meta_measure`.
  - `0001_create_items.sql`, `0003_ui_metadata.sql` – unused leftovers from earlier versions; kept because applied migrations must not disappear.

## How it works

- **Discovery** (views in migration 0004, computed live from `pragma_foreign_key_list` / `pragma_table_info`):
  - fact table = a table with foreign keys that no other table references;
  - dimension = each single-column foreign key of a fact table (so two keys to `dim_date` are two roles); the role name is the key column without `_key`/`_id`;
  - attribute = every non-key column of a dimension table, keyed `a1`, `a2`, … in schema order;
  - measure = sum/avg/min/max of every numeric, non-key fact column, plus a row count.
- **Generation**: SQLite cannot run dynamic SQL, so `index.sql` fills the template with SQL fragments built from the views and upserts the result into `sqlpage_files` as `dynamic/<hex of fact name>.sql`. SQLPage serves files from that table; `index.sql` embeds it with `sqlpage.run_sql`. The page is regenerated on every request, but only written when its contents changed.
- **Explorer page** (the template):
  - GET form with `auto_submit` and `action = index.sql`, so the URL holds the full selection.
  - Multi-select filters are named `a1[]`, `a2[]`, …; SQLPage delivers them as JSON arrays. Anything that isn't a JSON array means "no filter". Only attributes with ≤ 200 distinct values get a filter field.
  - Defaults: x = the attribute of the first dimension with the most distinct values (at most 12); series = the attribute of the second dimension with the fewest distinct values (at least 2); measure = the first sum.
  - `format=csv` (used by the Download CSV link, which points straight at the generated page) makes the `csv` component the first one; every UI statement is guarded with `WHERE COALESCE($format, '') <> 'csv'`.
  - Members with no facts under the *other* filters are italicized via a generated `<style>` block that targets Tom Select's `data-value` attributes. It is computed per dimension (`keys_N` CTEs) to stay fast.

## Changing the explorer

Edit `sqlpage/explorer.sql.tpl`. To add a placeholder, compute its value in the `p` CTE of `index.sql` and add a `replace(...)` for it (keep the count of `replace(` calls equal to the number of placeholders).

## Gotchas

- Never edit or remove a migration that has already been applied to `sqlpage.db`; add a new numbered file instead. The `main` branch lacks migration 0004, so a `sqlpage.db` created on this branch won't start on `main` (delete it to rebuild).
- SQLPage parses SQL before SQLite sees it, and rewrites it:
  - SQLite-only syntax can fail with "Parsing failed", e.g. `x IS NOT 'value'` – use `COALESCE(x, '') <> 'value'`.
  - In `index.sql`, an empty string written as `''''` inside a string literal loses a quote. Avoid empty literals in generated SQL.
- `SET` variables are stored as text.
- The csv component writes SQL `NULL` as the text `null`; return `''` instead where that matters (see the series column in the template).

## Testing

No test suite. With SQLPage running, check pages with curl. If the explorer fails to parse, the generated SQL is in `sqlpage_files.contents`.

```
curl -s -G http://127.0.0.1:8080/index.sql -d fact=fact_sales -d x=a2 --data-urlencode 'a11[]=Home'
```

- The user usually has SQLPage running on port 8080 from `../sqlpage-app` (`main`). To test this branch without touching it or its database, start a second instance from this folder:
  `LISTEN_ON=127.0.0.1:8081 DATABASE_URL='sqlite://sqlpage.db?mode=rwc' ../sqlpage-app/sqlpage.exe`
- To test the schema discovery, add extra fact/dimension tables to that test database (never in a migration unless asked): e.g. a second fact table with two foreign keys to `dim_date`, a foreign key without a column name, a column name with a space.
- Links in rendered HTML are entity-encoded (`&#x3D;`, `&amp;`); decode them before requesting them with curl.
- Check query results against SQLite directly with Python's `sqlite3` module (`python -I`); the `sqlite3` CLI is not installed.
- A "Parsing failed" error points at the end of the statement, not the cause. Find the culprit by requesting a scratch page that contains a growing prefix of the generated statements.
- Page edits can't be checked visually from the shell (chart rendering, Tom Select dropdowns); ask the user to look in the browser.

## Environment

- Windows 11, Git Bash. Tools: Python 3 (`python`), Node.js, git, GitHub CLI at `C:\Program Files\GitHub CLI\gh.exe` (may not be on PATH in older shells).
- SQLPage v0.48.0. `sqlpage.exe` and `sqlpage.db` are not in git; download the Windows binary from SQLPage's GitHub releases (or run the one in `../sqlpage-app`).

## Git

- Remote: `github.com/matthieupeeters/itacademy` (public). `gh` is logged in with a fine-grained token scoped to this repo only; git uses it via `gh auth git-credential`.
- Branches: `main` (hand-written explorer for the sales star schema, in `../sqlpage-app`) and `dynamic` (this schema-driven explorer, a worktree in `../sqlpage-app-dynamic`).
- Commit identity is set in the repo config (GitHub noreply address); don't change the global git config.
- `.gitattributes` forces LF line endings: SQLPage checksums applied migrations, so a CRLF checkout would make them look modified.
