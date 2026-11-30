# Feature Specification: Export SQL Server tables to SQLite

<!--
  TEMPLATE INSTRUCTIONS
  =====================
  Fill in each section focusing on WHAT the feature does and WHY - not HOW it should
  be implemented.

  Usage:
  - One spec per feature or functional slice; a spec may cover one or more stories
  - Feature ID: the next free spec number in docs/specs/, independent of story numbers
  - Store in docs/specs/ and version-control alongside your code
  - Use [NEEDS CLARIFICATION: question] markers for unresolved decisions (max 3)
  - Remove optional sections that don't apply - don't leave them as N/A
  - Reference your arc42 architecture docs where relevant rather than duplicating them
-->

## 1. Overview

| Field           | Value                                                                  |
| --------------- | ---------------------------------------------------------------------- |
| Feature ID      | 001                                                                    |
| Stories         | 001, 003, 007                                                          |
| Status          | Implemented                                                            |
| Author          | Claude Code, written after the implementation; to be reviewed by the product owner |
| Created         | 2026-11-30                                                             |
| Last updated    | 2026-11-30 (review fixes, see docs/reviews)                            |
| Epic / Parent   | [Specs overview](README.md): export and display model                  |
| Arc42 reference | 3 (context), 5 (building blocks), 9 (ADR 0002)                         |

### 1.1 Problem Statement

Data engineers get requests for "a slice of the warehouse" from analysts and partners who have no access to SQL Server. Today they copy tables by hand, which is slow and loses keys and types, so recipients can't tell how the tables relate.

### 1.2 Goal

From a browser, a data engineer picks a database on the configured SQL Server, ticks the tables they need, and gets one SQLite file. That file keeps the column types, primary keys and the foreign keys between the exported tables, and can be downloaded right away.

### 1.3 Non-Goals

- Choosing columns or filtering rows (stories 004, 005), and adding related rows automatically (006)
- Progress reporting during the export (008); only a summary afterwards
- Saved profiles, masking, a readme inside the file, scheduling, run history (010-014)
- Connecting to other servers from the UI: the server is configured in `.env`
- Exporting views, stored procedures, indexes other than primary keys, or triggers

## 2. User Stories

### US-001: Connect to SQL Server

**As a** data engineer,
**I want** to connect to a SQL Server database,
**so that** I can export data from it.

### US-003: Pick the tables to export

**As a** data engineer,
**I want** to pick which tables to export,
**so that** the file only has what the analyst needs.

### US-007: Export to a SQLite file

**As a** data engineer,
**I want** to export my selection to a new SQLite file that keeps column types and keys,
**so that** recipients get a consistent, self-contained copy.

## 3. Functional Requirements

| ID     | Requirement                                                                                                         | Priority | User Story |
| ------ | ------------------------------------------------------------------------------------------------------------------- | -------- | ---------- |
| FR-001 | The system shall show the name, version and edition of the configured SQL Server and the login it connects with.    | Must     | US-001     |
| FR-002 | The system shall list the online user databases on the server that the login can open (not master, tempdb, model or msdb), with their creation date, and their size when the login may see it. | Must | US-001 |
| FR-003 | When the server can't be reached or the login fails, the system shall show the error and point to the `SQLSERVER_URL` setting. | Must | US-001 |
| FR-004 | The system shall list the user tables of a chosen database with schema, name and row count.                        | Must     | US-003     |
| FR-005 | The system shall let the user tick any subset of the tables, and offer "Select all" and "Clear selection".         | Must     | US-003     |
| FR-006 | The system shall export the ticked tables into a new SQLite file named `<database>_<yyyyMMdd_HHmmss>.sqlite`, with `_2`, `_3`, ... added when that name is taken. | Must | US-007 |
| FR-007 | The system shall keep, per column, the name, the SQL Server type name (with length, precision and scale) as the declared type, and NOT NULL. Alias types such as `sysname` get their base type. | Must | US-007 |
| FR-008 | The system shall keep primary keys, including composite keys, and unique constraints and unfiltered unique indexes. | Must | US-007 |
| FR-009 | The system shall keep foreign keys between exported tables, and leave out foreign keys to tables that aren't exported. | Must  | US-007     |
| FR-010 | The system shall name tables in the `dbo` schema after the table, and tables in other schemas `<schema>_<table>`.  | Must     | US-007     |
| FR-011 | The system shall copy all rows: text including non-ASCII characters, numbers, dates and times as ISO 8601 text, binary data as blobs, and NULLs. Types SQLite can't hold (spatial, hierarchyid, xml, sql_variant, datetimeoffset, time) are stored as text. | Must | US-007 |
| FR-012 | After an export, the system shall show the file name, size and duration, the source and target name and row count per table, and a download button. | Must | US-007 |
| FR-013 | When an export fails, the system shall show the reason and leave no partial file behind.                            | Must     | US-007     |

## 4. Acceptance Scenarios

### SC-001: See the connected server (FR-001, FR-002)

```gherkin
Given SQLSERVER_URL points to a running SQL Server with the SalesDW database
When the data engineer opens Export from SQL Server
Then they see the server name, version and login
  And SalesDW is listed with its size and creation date
  And master, tempdb, model and msdb are not listed
```

### SC-002: Server unreachable (FR-003)

```gherkin
Given SQLSERVER_URL has a wrong password
When the data engineer opens Export from SQL Server
Then they see "Cannot connect to SQL Server" with the login error
  And a hint to check SQLSERVER_URL in .env
```

### SC-003: Browse and select tables (FR-004, FR-005)

```gherkin
Given the data engineer chose SalesDW
Then they see 8 tables, e.g. "fact.Sales" with "60,000 rows"
When they click Select all
Then all 8 tables are ticked
```

### SC-004: Export keeps types and keys (FR-006 - FR-010)

```gherkin
Given the data engineer ticked all tables of SalesDW
When they click Export to SQLite
Then a file SalesDW_<timestamp>.sqlite is created
  And it contains a table fact_InventorySnapshot with primary key (DateKey, StoreKey, ProductKey)
  And fact_Sales has a foreign key from CustomerKey to dim_Customer
  And the column UnitPrice has declared type DECIMAL(10,2)
```

### SC-005: Foreign keys to tables left out (FR-009)

```gherkin
Given the data engineer ticked only fact.Sales and dim.Date
When they export
Then fact_Sales has a foreign key to dim_Date only
```

### SC-006: Values survive the round trip (FR-011)

```gherkin
Given the SalesDW sample data
When all tables are exported
Then the sum of fact_Sales.SalesAmount equals the sum in SQL Server (600,180.00)
  And dim_Store contains "Köln Hauptbahnhof"
  And customers without a phone number have NULL in Phone
```

### SC-007: Result and download (FR-012)

```gherkin
When an export of all SalesDW tables finishes
Then the page shows "Export finished" with file name, size in MB and seconds
  And a table with 8 rows of SQL Server table, SQLite table and row count
  And the Download SQLite file button downloads the file
```

### SC-008: Nothing selected (FR-013)

```gherkin
Given no table is ticked
When the data engineer clicks Export to SQLite
Then they see "Export failed: Select at least one table to export."
  And no file is created
```

### SC-009: Table dropped meanwhile (FR-013)

```gherkin
Given a ticked table was dropped in SQL Server after the list was shown
When the data engineer exports
Then they see "Tables not found (were they dropped?)"
  And no file is created
```

## 5. Domain Model

### 5.1 Entities

#### SourceDatabase

A user database on the configured SQL Server.

| Attribute | Type     | Constraints                     | Description                 |
| --------- | -------- | ------------------------------- | --------------------------- |
| name      | string   | unique on the server            | Database name               |
| sizeMb    | decimal  | ≥ 0                             | Data and log files together |
| createdAt | date     |                                 |                             |

#### SourceTable

| Attribute | Type    | Constraints                      | Description                                  |
| --------- | ------- | -------------------------------- | -------------------------------------------- |
| objectId  | integer | unique within the database       | Identifies the table in the selection        |
| schema    | string  | required                         |                                              |
| name      | string  | required                         |                                              |
| rowCount  | integer | ≥ 0                              | From partition statistics (approximate)      |

#### ExportFile

| Attribute | Type     | Constraints                          | Description                         |
| --------- | -------- | ------------------------------------ | ----------------------------------- |
| fileName  | string   | `<database>_<yyyyMMdd_HHmmss>[_n].sqlite` | Stored in `exports/`           |
| bytes     | integer  | > 0                                  |                                     |
| seconds   | decimal  | ≥ 0                                  | Duration of the export              |

#### ExportedTable

| Attribute | Type    | Constraints                                     | Description              |
| --------- | ------- | ----------------------------------------------- | ------------------------ |
| source    | string  | `<schema>.<table>`                              | Name in SQL Server       |
| target    | string  | unique in the file (case-insensitive)           | Name in SQLite           |
| rows      | integer | ≥ 0                                             | Rows copied              |

### 5.2 Relationships

- A **SourceDatabase** has many **SourceTables**
- An **ExportFile** is made from one **SourceDatabase** and has one or more **ExportedTables**
- Each **ExportedTable** comes from exactly one **SourceTable**

### 5.4 Domain Rules and Invariants

- **No partial files**: an export file exists only if all its tables were copied completely.
- **Unique target names**: two selected tables may not map to the same SQLite name (e.g. `dbo.dim_Date` and `dim.Date`); the export is refused.
- **Foreign keys stay inside the file**: an exported foreign key always references a table in the same file.
- **Files are never overwritten**: every export gets a new, timestamped file.

## 6. Non-Functional Requirements

| ID      | Category    | Requirement                                                                                            |
| ------- | ----------- | ------------------------------------------------------------------------------------------------------ |
| NFR-001 | Performance | Exporting all SalesDW tables (65,110 rows) takes less than 5 seconds on a developer laptop.           |
| NFR-002 | Security    | The SQL Server password lives only in `.env`, which is not committed and not served over HTTP.         |
| NFR-003 | Security    | The app listens on 127.0.0.1 only (see ADR 0002 for why it must not be exposed).                       |
| NFR-004 | Security    | User input never becomes part of SQL text: tables are selected by object_id, databases by name as a connection parameter. On the exporter's command line, user input always comes after `--`, so it can't be read as an option. |
| NFR-005 | Security    | POST requests that change state (export, remove a model) are refused when they come from another website (`Origin` header). |

## 7. Edge Cases and Error Scenarios

| ID   | Scenario                                              | Expected Behavior                                                         |
| ---- | ----------------------------------------------------- | ------------------------------------------------------------------------- |
| EC-1 | No table ticked                                       | "Select at least one table to export."; no file                           |
| EC-2 | Ticked table dropped before the export                | "Tables not found (were they dropped?)"; no file                          |
| EC-3 | Two tables map to the same SQLite name                | Export refused, naming the clashing names                                 |
| EC-4 | Database is offline or the login has no access to it  | "Cannot open database ..." with the SQL Server message                    |
| EC-5 | Python, pyodbc or the ODBC driver is missing          | Error that says what to install (or to start the app with `start.ps1`)    |
| EC-6 | Unknown database in the URL                           | Error from SQL Server on the tables page; no crash                        |
| EC-7 | Table and column names with spaces, quotes or `]`     | Quoted correctly in both SQL Server and SQLite                            |
| EC-8 | Very large tables                                     | Rows are copied in batches of 5,000; the page waits until the export ends |
| EC-9 | Two exports of the same database in the same second  | Two files: the second gets a `_2` suffix                                  |
| EC-10 | Database name starting with `-`                      | Treated as a name, not as an option of the exporter                       |
| EC-11 | `DECIMAL` values with more than 15 significant digits | Stored as SQLite REAL (8-byte float), so they are rounded; see Open Questions |

## 8. Success Criteria

| ID      | Criterion                                                                                 |
| ------- | ----------------------------------------------------------------------------------------- |
| SUC-001 | All acceptance scenarios pass against the SalesDW sample database.                       |
| SUC-002 | `PRAGMA foreign_key_check` on an export of all SalesDW tables returns no rows.           |
| SUC-003 | Sums of every numeric fact column match between SQL Server and the export.               |

## 9. Dependencies and Constraints

### 9.1 Dependencies

- A SQL Server instance; for development the SalesDW sample database (`sqlserver/`)
- Microsoft ODBC Driver 17 or 18 for SQL Server, Python 3.10+ with `pyodbc`
- SQLPage with `allow_exec` enabled

### 9.2 Constraints

- SQLPage connects to one database, the explorer's SQLite database, so all SQL Server access goes through `exporter/export.py` (ADR 0002).
- `sqlpage.exec` drops NULL arguments and fails the page on a non-zero exit code, so the exporter always exits 0 and reports errors as JSON.

### 9.3 Architecture References

| Arc42 Section                    | Relevance to This Feature                                |
| -------------------------------- | -------------------------------------------------------- |
| 5. Building Block View           | `export/*.sql` pages and `exporter/export.py`            |
| 9. Architecture Decisions (ADRs) | ADR 0002: SQLPage on SQLite, SQL Server through Python   |

## 10. Open Questions

| #   | Question                                                                                     | Owner         | Status | Resolution |
| --- | -------------------------------------------------------------------------------------------- | ------------- | ------ | ---------- |
| 1   | Story 001 is implemented as "the configured server". Should users be able to connect to other servers from the UI? | Product owner | Open | |
| 2   | Should exports be cleaned up automatically after some time? `exports/` grows with every export. | Product owner | Open | |
| 3   | Should `DECIMAL` values be stored as text to keep full precision? That would make them sum as text in the explorer. | Product owner | Open | |

---

<!--
  CHECKLIST
  =========
  - [x] Problem statement is clear and concise
  - [x] Every US-NNN matches a story map number listed in the Stories row
  - [x] All user stories have acceptance scenarios
  - [x] Each functional requirement traces to a user story
  - [x] Domain model covers all entities mentioned in the requirements
  - [x] Domain rules and invariants are listed
  - [x] Edge cases cover failure modes, not just happy paths
  - [x] Non-functional requirements are specific and measurable
  - [x] Arc42 references point to the right sections
  - [x] No more than 3 [NEEDS CLARIFICATION] markers remain
  - [ ] Open questions are assigned and have a resolution path
-->
