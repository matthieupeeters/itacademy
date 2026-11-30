# Sales Explorer (SQLPage + SQLite)

A SQLPage app for exploring a retail sales star schema: filter on dimension members, pick the x-axis/series dimensions, measure and chart type, and download the aggregated selection as CSV.

## Running

```
sqlpage.exe            # from this folder; serves http://127.0.0.1:8080
```

Config is in `sqlpage/sqlpage.json` (database `sqlpage.db`, created on first start). SQLPage reloads `.sql` pages on change; no restart needed for page edits.

## Layout

- `index.sql` – the whole UI: filter form, chart, CSV download.
- `sqlpage/migrations/` – schema and data, applied by SQLPage at startup.
  - `0002_sales_star_schema.sql` – `fact_sales` + `dim_date`, `dim_product`, `dim_store`, `dim_customer` (generated demo data, 2024–2025).
  - `0003_ui_metadata.sql` – `ui_dimension`, `ui_measure`, `ui_chart_type`: the choices offered in the form and their labels.
  - `0001_create_items.sql` – leftover starter table, unused.

## How index.sql works

- The form uses GET with `auto_submit`, so the URL holds the full selection.
- Single-value params (`x`, `series`, `measure`, `chart`) are validated against the `ui_*` tables and fall back to defaults.
- Multi-select filters are named `year[]`, `category[]`, …; SQLPage delivers them as JSON arrays in `$year`, `$category`, …. Anything that isn't a JSON array is treated as "no filter".
- `format=csv` turns the same page into a CSV download: the `csv` component must be the first component, so every UI statement is guarded with `WHERE COALESCE($format, '') <> 'csv'`. The final aggregate query feeds both the chart and the CSV.
- Filter members with no sales under the *other* dimensions' filters are italicized via a generated `<style>` block (`html` component) that targets Tom Select's `data-value` attributes.

## Adding a dimension attribute or measure

1. Add a row to `ui_dimension` / `ui_measure` in a **new** migration.
2. Add the matching `WHEN` branch to the `x` and `series` CASE expressions (or the measure CASE) in `index.sql`.

## Gotchas

- Never edit a migration that has already been applied to `sqlpage.db`; add a new numbered file instead.
- SQLPage parses SQL before SQLite sees it. SQLite-only syntax can fail with "Parsing failed", e.g. `x IS NOT 'value'` – use `COALESCE(x, '') <> 'value'`.
- `SET` variables are stored as text.

## Testing

No test suite. With SQLPage running, check pages with curl, e.g.:

```
curl -s -G http://127.0.0.1:8080/index.sql -d format=csv -d x=year --data-urlencode 'year[]=2025'
```
