# Feature Specification: Explore any star schema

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

| Field           | Value                                                                                      |
| --------------- | ------------------------------------------------------------------------------------------ |
| Feature ID      | 002                                                                                        |
| Stories         | 016, 017, 018, 019                                                                         |
| Status          | Implemented                                                                                |
| Author          | Claude Code, documenting the explorer from the `dynamic` branch (03b48b9) plus migration 0005; to be reviewed by the product owner |
| Created         | 2026-11-30                                                                                 |
| Last updated    | 2026-11-30                                                                                 |
| Epic / Parent   | [Specs overview](README.md): export and display model                                      |
| Arc42 reference | 5 (building blocks), 8 (crosscutting: schema discovery), 9 (ADR 0003)                      |

### 1.1 Problem Statement

To check whether an exported model makes sense, a data engineer needs to look at it: which fact tables there are, how they connect to dimensions, and whether the numbers add up. Writing SQL for every question is slow, and a hand-built dashboard only works for one fixed schema.

### 1.2 Goal

Any star schema in the explorer database is recognised from its foreign keys and can be explored without code changes: pick a fact table, a measure, how to group and break it down, filter on dimension members, see a chart, and download the figures as CSV.

### 1.3 Non-Goals

- Following snowflaked dimensions (a dimension's own foreign keys, e.g. Store → Region)
- Measures based on expressions (e.g. margin = sales - cost) or distinct counts
- Saving or sharing chart configurations other than through the URL
- Editing data

## 2. User Stories

### US-016: See the model's structure

**As a** data engineer,
**I want** to see the fact tables with their dimensions and measures,
**so that** I understand the model's structure at a glance.

### US-017: Chart a measure

**As a** data engineer,
**I want** to chart a measure grouped by one dimension attribute and broken down by another, in the chart type I choose,
**so that** I can check whether the figures make sense.

### US-018: Filter on dimension members

**As a** data engineer,
**I want** to filter on dimension members and see which members have no data under the current filters,
**so that** I can focus on a slice and avoid empty selections.

### US-019: Download as CSV

**As a** data engineer,
**I want** to download the charted figures as CSV,
**so that** I can check or share them elsewhere.

## 3. Functional Requirements

| ID     | Requirement                                                                                                                       | Priority | User Story |
| ------ | --------------------------------------------------------------------------------------------------------------------------------- | -------- | ---------- |
| FR-001 | The system shall treat every table that has foreign keys and is not referenced by any other table's foreign key as a fact table. | Must     | US-016     |
| FR-002 | The system shall treat every single-column foreign key of a fact table as a dimension (a "role"); two keys to the same table are two roles. Multi-column foreign keys are ignored. | Must | US-016 |
| FR-003 | The system shall offer every column of a dimension table except its key as an attribute, labelled `<role> · <column>`.          | Must     | US-016     |
| FR-004 | The system shall name a role after its key column without a key suffix: `date_key`/`customer_id` → `date`/`customer`, and `DateKey`/`CustomerID` → `Date`/`Customer`. | Must | US-016 |
| FR-005 | The system shall offer a row count, and sum, average, minimum and maximum of every numeric fact column that is neither part of the primary key nor a foreign key, as measures. A column is numeric when its declared type contains INT, REAL, FLOA, DOUB, NUM or DEC. | Must | US-016 |
| FR-006 | The system shall show an overview of all fact tables with their roles (`role → dimension table`) and their summable columns.     | Must     | US-016     |
| FR-007 | The system shall let the user choose the fact table, x-axis attribute, series attribute (or none), measure, chart type (line, area, column, bar, pie, heatmap) and stacking. | Must | US-017 |
| FR-008 | Without a choice, the system shall default to: x = the attribute of the first role with the most distinct values (at most 12); series = the attribute of the second role with the fewest distinct values (at least 2); measure = the first sum. | Should | US-017 |
| FR-009 | The system shall order the x-axis by the fact table's foreign key value (so dates appear in date order), then by label.           | Should   | US-017     |
| FR-010 | The system shall keep the whole selection in the URL, and update the chart as soon as a field changes.                            | Should   | US-017     |
| FR-011 | The system shall offer a multi-select filter for every attribute with at most 200 distinct values; an empty filter means "all".   | Must     | US-018     |
| FR-012 | When a filter is active, the system shall show members that have no facts under the filters of the other roles in italics.        | Should   | US-018     |
| FR-013 | The system shall offer a CSV download of the current chart data with columns `x`, `series`, `y` (rounded to 2 decimals), named `<fact table>.csv`. | Must | US-019 |
| FR-014 | When the database has no fact tables, the system shall explain what a fact table is and link to the export.                      | Must     | US-016     |

## 4. Acceptance Scenarios

### SC-001: Discover an exported model (FR-001 - FR-006)

```gherkin
Given the SalesDW export was loaded into the explorer as model "SalesDW"
When the data engineer opens the explorer
Then the overview lists SalesDW.fact_Sales with roles Date, Store, Product and Customer
  And SalesDW.fact_InventorySnapshot with roles Date, Store and Product
  And SalesDW.dim_Store is not listed as a fact table, although it has a foreign key to SalesDW.dim_Region
```

### SC-002: Default chart (FR-008)

```gherkin
Given the demo fact table fact_sales
When the data engineer opens the explorer without parameters
Then a line chart of the first sum measure is shown
  And the x-axis attribute has at most 12 distinct values
```

### SC-003: Chart with a breakdown (FR-007, FR-010)

```gherkin
Given the model SalesDW
When the data engineer chooses fact table SalesDW.fact_Sales, x-axis "Store · City", series "Date · CalendarYear", measure "Sum of SalesAmount"
Then the chart shows one series per year with one point per city
  And the URL contains the selection, so reloading it shows the same chart
```

### SC-004: Filter (FR-011, FR-012)

```gherkin
Given the chart of SC-003
When the data engineer filters "Customer · LoyaltyTier" on Gold
Then only sales to Gold customers are counted
  And members of other filters that have no Gold sales are shown in italics
```

### SC-005: CSV matches the source (FR-013)

```gherkin
Given the selection of SC-003
When the data engineer clicks Download CSV
Then they get SalesDW.fact_Sales.csv with columns x, series, y
  And the row "Amsterdam,2024,77120.55" equals the same total in SQL Server
```

### SC-006: Empty explorer (FR-014)

```gherkin
Given a database without fact tables
When the data engineer opens the explorer
Then they see "No fact tables found" with a link to Export from SQL Server
```

## 5. Domain Model

### 5.1 Entities

#### FactTable

| Attribute | Type   | Constraints                                       | Description     |
| --------- | ------ | ------------------------------------------------- | --------------- |
| name      | string | has foreign keys; referenced by no foreign key    | Table name      |

#### Role (dimension)

| Attribute | Type    | Constraints                          | Description                                  |
| --------- | ------- | ------------------------------------ | -------------------------------------------- |
| ordinal   | integer | 1..n, in fact column order           | Position; roles 1 and 2 drive the defaults   |
| keyColumn | string  | single-column foreign key            | Column in the fact table                     |
| table     | string  |                                      | The dimension table                          |
| name      | string  | key column without key suffix        | Shown in labels                              |

#### Attribute

| Attribute | Type   | Constraints                       | Description                              |
| --------- | ------ | --------------------------------- | ---------------------------------------- |
| key       | string | `a1`, `a2`, ... per fact table    | Used in the URL (`x=a12`, `a28[]=Gold`)  |
| column    | string | not the dimension's key           |                                          |
| label     | string | `<role> · <column>`               |                                          |

#### Measure

| Attribute | Type   | Constraints                                  | Description                     |
| --------- | ------ | -------------------------------------------- | ------------------------------- |
| key       | string | `count`, or `<sum/avg/min/max>:<column>`     | Used in the URL                 |
| label     | string | e.g. "Sum of SalesAmount", "Row count"       |                                 |

### 5.2 Relationships

- A **FactTable** has one or more **Roles**, each pointing to one dimension table
- A **Role** has the **Attributes** of its dimension table
- A **FactTable** has a row count **Measure** plus four per numeric column

### 5.4 Domain Rules and Invariants

- **Discovery is live**: adding, changing or removing tables changes the explorer on the next page load, without code changes.
- **Attribute keys are positional**: `a1`, `a2`, ... follow role order and column order, so they change when the schema changes. Saved URLs are only valid for the same schema.
- **Unknown parameters fall back to defaults**: an invalid fact table, attribute or measure in the URL never causes an error.

## 6. Non-Functional Requirements

| ID      | Category    | Requirement                                                                                     |
| ------- | ----------- | ----------------------------------------------------------------------------------------------- |
| NFR-001 | Performance | A chart page for SalesDW.fact_Sales (60,000 facts) loads in under 2 seconds on a developer laptop. |
| NFR-002 | Security    | Table and column names from the schema are always quoted; URL values are only used as bound values or compared with known keys. |

## 7. Edge Cases and Error Scenarios

| ID   | Scenario                                             | Expected Behavior                                                         |
| ---- | ---------------------------------------------------- | ------------------------------------------------------------------------- |
| EC-1 | Dimension table with only a key column               | Warning "No dimension attributes"; no chart                               |
| EC-2 | Attribute with more than 200 distinct values         | Usable for x-axis and series, but no filter field                         |
| EC-3 | Two foreign keys to the same dimension table         | Two roles, each with its own attributes and filters                       |
| EC-4 | Names with spaces or quotes                          | Quoted correctly in the generated page                                    |
| EC-5 | Fact rows whose key has no dimension row             | Counted, with an empty x or series value (left join)                      |
| EC-6 | Pie chart with a series chosen                       | Series is ignored                                                         |

## 8. Success Criteria

| ID      | Criterion                                                                                       |
| ------- | ----------------------------------------------------------------------------------------------- |
| SUC-001 | The demo schema and an export of all SalesDW tables are both explorable without code changes.  |
| SUC-002 | CSV totals match the same aggregation in SQL Server.                                            |

## 9. Dependencies and Constraints

### 9.1 Dependencies

- Foreign keys in the explorer database: without them, nothing is recognised
- Migrations 0004 (discovery views) and 0005 (PascalCase role names)

### 9.2 Constraints

- SQLite has no dynamic SQL, so a page per fact table is generated from `sqlpage/explorer.sql.tpl` (ADR 0003).

### 9.3 Architecture References

| Arc42 Section                    | Relevance to This Feature                                |
| -------------------------------- | -------------------------------------------------------- |
| 5. Building Block View           | `index.sql`, the template, the `meta_*` views            |
| 9. Architecture Decisions (ADRs) | ADR 0003: generated explorer pages                       |

## 10. Open Questions

| #   | Question                                                                                                     | Owner         | Status | Resolution |
| --- | ------------------------------------------------------------------------------------------------------------ | ------------- | ------ | ---------- |
| 1   | Should the explorer follow snowflaked dimensions, so SalesDW's region and category names become attributes? | Product owner | Open   |            |
| 2   | Should non-additive columns such as `OrderLine` be excluded from measures, e.g. by name or by a setting?    | Product owner | Open   |            |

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
