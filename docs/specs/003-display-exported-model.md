# Feature Specification: Display an exported model in the explorer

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
| Feature ID      | 003                                                                    |
| Stories         | 015, 020                                                               |
| Status          | Implemented                                                            |
| Author          | Claude Code, written after the implementation; to be reviewed by the product owner |
| Created         | 2026-11-30                                                             |
| Last updated    | 2026-11-30                                                             |
| Epic / Parent   | [Specs overview](README.md): export and display model                  |
| Arc42 reference | 5 (building blocks), 6 (runtime: export and load), 9 (ADR 0002)       |

### 1.1 Problem Statement

An export (spec 001) produces a file, and the explorer (spec 002) shows star schemas, but they don't meet: to check an export, the data engineer would have to load the file into the explorer by hand. Checking the model before sharing it should be one click.

### 1.2 Goal

When exporting, the data engineer can load the exported tables into the explorer as a named **model**. The model appears in the explorer right away, next to other models, can be replaced by exporting again under the same name, and can be removed when it's no longer needed.

### 1.3 Non-Goals

- Loading arbitrary SQLite files (e.g. uploaded ones) into the explorer
- Editing a model, or loading only some tables of an existing export file
- Keeping old versions of a model: loading under the same name replaces it
- Deleting export files (removing a model keeps its file)

## 2. User Stories

### US-015: Load an export into the explorer

**As a** data engineer,
**I want** to load an export into the explorer under a name I choose,
**so that** I can check the model before I share it.

### US-020: Remove a model

**As a** data engineer,
**I want** to remove a model from the explorer when I no longer need it,
**so that** the explorer only shows models that matter.

## 3. Functional Requirements

| ID     | Requirement                                                                                                                  | Priority | User Story |
| ------ | ---------------------------------------------------------------------------------------------------------------------------- | -------- | ---------- |
| FR-001 | The export form shall offer "Load into the explorer" (on by default) and a model name, defaulting to the database name with characters other than letters, digits, `_` and `-` replaced by `_` (or `export` when that doesn't start with a letter). | Must | US-015 |
| FR-002 | When loading into the explorer, the system shall accept model names that start with a letter and have at most 40 letters, digits, `_` or `-`, and refuse others before any file is written. Without loading, the name is ignored. | Must | US-015 |
| FR-003 | The system shall load every table of the export file into the explorer as `<model>.<table>`, with the same columns, keys and data, and with foreign keys pointing to the model's own tables. | Must | US-015 |
| FR-004 | Loading a model with an existing name shall replace all of that model's tables, and the result page shall say so.           | Must     | US-015     |
| FR-005 | Loading shall be all or nothing: when it fails, the explorer still shows the previous version of the model, or no model. The export file is still offered for download, with a warning that loading failed. | Must | US-015 |
| FR-006 | After loading, the result page shall show an "Explore <fact table>" button for each fact table of the model.               | Must     | US-015     |
| FR-007 | The system shall list the loaded models with name (linking to the explorer), source server and database, number of tables and rows, and load time. | Must | US-015, US-020 |
| FR-008 | The system shall let the user remove a model, which removes its tables and the explorer pages generated for them, and keeps the export file. | Must | US-020 |
| FR-009 | Every page shall have a menu with Explore and Export from SQL Server.                                                       | Must     | US-015     |
| FR-010 | With "Load into the explorer" off, the export shall only produce the file (spec 001).                                       | Must     | US-015     |

## 4. Acceptance Scenarios

### SC-001: Export and explore (FR-001, FR-003, FR-006)

```gherkin
Given the data engineer ticked all tables of SalesDW
  And "Load into the explorer" is on with model name "SalesDW"
When they click Export to SQLite
Then they see "Loaded into the explorer" with "SalesDW.<table>"
  And buttons "Explore fact_InventorySnapshot" and "Explore fact_Sales"
When they click "Explore fact_Sales"
Then the explorer shows SalesDW.fact_Sales with roles Date, Store, Product and Customer
```

### SC-002: Replace a model (FR-004)

```gherkin
Given the model SalesDW with 8 tables
When the data engineer exports only fact.Sales and dim.Date under the name SalesDW
Then the page says the earlier model was replaced
  And the explorer has exactly the tables SalesDW.fact_Sales and SalesDW.dim_Date
```

### SC-003: Invalid model name (FR-002)

```gherkin
When the data engineer exports with model name "9bad"
Then they see "A model name starts with a letter ..."
  And no export file is created
```

### SC-004: File only (FR-010)

```gherkin
Given "Load into the explorer" is off
When the data engineer exports
Then the result page shows the file and the download button
  And no model is added or changed
```

### SC-005: List and remove (FR-007, FR-008)

```gherkin
Given the model SalesDW is loaded
When the data engineer opens Export from SQL Server
Then "Models in the explorer" lists SalesDW with source "localhost:1433 / SalesDW", 8 tables and 65,110 rows
When they remove SalesDW
Then the list is empty, the explorer no longer shows SalesDW tables
  And the export file is still in exports/
```

### SC-006: Remove twice (FR-008)

```gherkin
Given the model SalesDW was already removed, e.g. in another browser tab
When the data engineer removes SalesDW again
Then they see "There is no model named 'SalesDW' in the explorer."
```

## 5. Domain Model

### 5.1 Entities

#### Model

An export loaded into the explorer.

| Attribute      | Type     | Constraints                                      | Description                        |
| -------------- | -------- | ------------------------------------------------ | ---------------------------------- |
| label          | string   | unique, case-insensitive; `[A-Za-z][A-Za-z0-9_-]{0,39}` | Prefix of the model's table names |
| sourceServer   | string   | `host:port` from `SQLSERVER_URL`                 |                                    |
| sourceDatabase | string   | required                                         |                                    |
| exportFile     | string   | file name in `exports/`                          | The file the model was loaded from |
| tableCount     | integer  | ≥ 1                                              |                                    |
| rowCount       | integer  | ≥ 0                                              | All rows of all tables             |
| loadedAt       | datetime | UTC, set on every (re)load                       |                                    |

### 5.2 Relationships

- A **Model** is loaded from exactly one **ExportFile** (spec 001); an export file can be loaded under several names by exporting again.
- A **Model** has the tables `<label>.<table>`; the explorer (spec 002) discovers its fact tables like any other.

### 5.4 Domain Rules and Invariants

- **Tables belong to their model**: every table whose name starts with `<label>.` belongs to that model, and is replaced or removed with it.
- **All or nothing**: a model is either fully loaded or not changed.
- **Registry matches tables**: a model is listed exactly when its tables exist.

## 6. Non-Functional Requirements

| ID      | Category    | Requirement                                                                                           |
| ------- | ----------- | ----------------------------------------------------------------------------------------------------- |
| NFR-001 | Performance | Loading the full SalesDW export adds less than 2 seconds to the export.                              |
| NFR-002 | Security    | The explorer database, which now holds exported data, can't be downloaded over HTTP.                  |
| NFR-003 | Reliability | Loading or removing a model while someone views the explorer doesn't corrupt the database; the viewer sees the old or the new state. |

## 7. Edge Cases and Error Scenarios

| ID   | Scenario                                                  | Expected Behavior                                                       |
| ---- | --------------------------------------------------------- | ----------------------------------------------------------------------- |
| EC-1 | Model name empty                                          | The form requires it; without it the database name is used             |
| EC-2 | Model name that differs only in case from an existing one | Same model: names are case-insensitive, like SQLite table names, so `salesdw` replaces `SalesDW` |
| EC-3 | The explorer database is busy (e.g. a long chart query)   | Loading waits up to 30 seconds, then fails without changes              |
| EC-4 | SQLPage never started, so migrations didn't run           | Error asking to start the app once, before any file is written         |
| EC-5 | A model's name looks like the demo tables (e.g. "fact")   | No clash: model tables always contain a dot, demo tables never do       |
| EC-6 | Loading fails after the file was written                  | "Export finished" with the download button, plus a warning with the reason loading failed |
| EC-7 | Another website submits a form to the app (CSRF)          | Refused: redirected to the export page without changes                 |

## 8. Success Criteria

| ID      | Criterion                                                                                          |
| ------- | -------------------------------------------------------------------------------------------------- |
| SUC-001 | All acceptance scenarios pass against the SalesDW sample database.                                |
| SUC-002 | After loading and removing a model, the explorer database has no tables or generated pages left of it. |

## 9. Dependencies and Constraints

### 9.1 Dependencies

- Spec 001 (export) and spec 002 (explorer)
- Migration 0006 (`export_model` registry)

### 9.2 Constraints

- SQLPage can only query the explorer database, so the exporter writes the model into it directly (ADR 0002).

### 9.3 Architecture References

| Arc42 Section                    | Relevance to This Feature                                 |
| -------------------------------- | --------------------------------------------------------- |
| 5. Building Block View           | `export/run.sql`, `export/unload.sql`, `exporter/export.py` |
| 9. Architecture Decisions (ADRs) | ADR 0002                                                  |

## 10. Open Questions

| #   | Question                                                                          | Owner         | Status | Resolution |
| --- | --------------------------------------------------------------------------------- | ------------- | ------ | ---------- |
| 1   | Should removing a model also offer to delete its export file?                    | Product owner | Open   |            |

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
