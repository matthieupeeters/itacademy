# ADR 0003: Generated explorer pages for schema-driven exploration

- **Status:** Accepted (documents the design of the `dynamic` branch, commit 03b48b9)
- **Date:** 2026-11-30
- **Specs:** [002](../../specs/002-explore-star-schema.md)

## Context

The explorer must work for any star schema in its SQLite database, including models that are loaded at runtime (ADR 0002). Its queries need table and column names that are only known at runtime. SQLite has no dynamic SQL (no `EXEC`), and SQLPage parses each `.sql` file before running it.

## Decision

- **Discovery is done by views** (migration 0004, refined by 0005): `meta_fact_table`, `meta_dimension`, `meta_attribute` and `meta_measure` derive the star schema live from `pragma_foreign_key_list` and `pragma_table_info`.
- **`index.sql` generates one page per fact table.** It fills `sqlpage/explorer.sql.tpl` with SQL fragments built from those views, and upserts the result into SQLPage's `sqlpage_files` table as `dynamic/<hex of the fact table name>.sql`. SQLPage serves pages from that table like files. `index.sql` embeds the page with `sqlpage.run_sql`.
- The page is regenerated on every request, but only written when its contents changed.
- All names are quoted when they are put into the generated SQL; URL values are only compared with known keys or used as bound values.

## Consequences

- New or changed fact and dimension tables work without code changes, which is what lets exported models appear right away.
- The generated SQL is hard to read and debug. If a page fails to parse, its SQL is in `sqlpage_files.contents`.
- Generated pages of removed fact tables stay in `sqlpage_files` until something deletes them. `exporter/export.py` deletes those of the models it removes.
- Attribute keys (`a1`, `a2`, ...) are positional, so explorer URLs are only stable while the schema stays the same.
