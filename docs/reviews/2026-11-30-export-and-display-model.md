# Review: branch `export-and-display-model`

- **Date:** 2026-11-30
- **Scope:** `git diff dynamic...731ad53`, i.e. the merge of the SQL Server exporter into the explorer, the specs and the docs.
- **How:** an independent review agent read the code against specs 001-003 and the ADRs, and tested against a running instance and the SalesDW database. Each finding was then checked again and fixed or documented in the commit that adds this file.

## Findings

| #  | Finding                                                                                     | Severity | Verified | Outcome |
| -- | ------------------------------------------------------------------------------------------- | -------- | -------- | ------- |
| 1  | Two exports in the same second got the same file name: the second overwrote the first, or a concurrent one failed with a locked file | High | Confirmed (parallel CLI runs) | **Fixed**: file names are reserved by creating the `.partial` file exclusively, with `_2`, `_3`, ... when taken; only the process's own `.partial` file is ever deleted |
| 2  | Alias types (`sysname`, user-defined like `AccountNumber`) became unknown SQLite types with NUMERIC affinity, so `'00123'` became `123` | High | Confirmed (test database with alias types) | **Fixed**: alias types are mapped to their base type (`sysname` → `NVARCHAR(128)`); CLR types keep their names |
| 3  | When loading into the explorer failed after a complete export, the page said "Export failed" without a download | Medium | Confirmed | **Fixed**: the explorer database is checked before exporting; a load failure afterwards shows "Export finished" with a warning |
| 4  | Logins without `VIEW ANY DEFINITION` saw no databases (inner join on `sys.master_files`) | Medium | Plausible | **Fixed**: left join (size shown only when visible), and only databases the login can open (`HAS_DBACCESS`) |
| 5  | A database name starting with `-` was read as an option of the exporter (e.g. `?db=--explore` broke the page) | Medium | Confirmed | **Fixed**: pages pass options first, then `--`, then user input |
| 6  | No CSRF protection: any website could submit forms to the local app to start exports or remove models | Medium | Plausible | **Fixed**: `export/run.sql` and `export/unload.sql` refuse POSTs whose `Origin` doesn't match the app |
| 7  | The model name was validated even with "Load into the explorer" off | Low | Confirmed | **Fixed**: only validated when loading |
| 8a | `DECIMAL` values are stored as REAL, so values beyond about 15 significant digits are rounded | Low | Confirmed | **Documented** (README, spec 001 EC-11, open question 3): keeping numbers numeric is what lets the explorer sum them |
| 8b | More than 2,100 selected tables exceeded SQL Server's parameter limit | Low | Plausible | **Fixed**: the selection is filtered in Python |
| 8c | Foreign keys to unique (non-primary) keys failed SQLite's `foreign_key_check`, because unique constraints weren't exported | Low | Confirmed after the fix | **Fixed**: unique constraints and unfiltered unique indexes are exported |
| 8d | A table name containing a newline breaks the markdown link in the models list | Low | Plausible | **Not fixed**: cosmetic, and such names are very rare |

Also found while writing the specs, before the review: model names were case-sensitive while SQLite table names aren't, so `salesdw` next to `SalesDW` failed with a raw error. **Fixed**: model names are case-insensitive (spec 003 EC-2).

## Checked and found OK

- **XSS:** table names with HTML in the models list are escaped.
- **Not served:** `.env`, `.git/`, `.venv/` and `sqlpage/sqlpage.db`.
- **Migration 0005:** it leaves the demo schema's roles unchanged and adds the PascalCase names.
- **Loading and removing models:** atomic (`BEGIN IMMEDIATE`, rollback on errors), including case-insensitive replace and remove.

## Doc corrections

- **Spec 001:**
  - FR-002: databases the login can open; size only when visible.
  - FR-006: unique file names.
  - FR-007: alias types.
  - FR-008: unique keys.
  - NFR-004/005: command-line arguments and CSRF.
  - Edge cases EC-9 to EC-11.
- **Spec 003:**
  - FR-001: fallback name `export`.
  - FR-002: name only checked when loading.
  - FR-005: failed load still offers the file.
  - Edge cases EC-6 and EC-7.
- **README** and **AGENTS.md:** updated to match.
