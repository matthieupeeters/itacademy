# Specs: export and display model

The app helps a data engineer turn a slice of a SQL Server database into a self-contained SQLite file, and check that file's star schema in an explorer before sharing it. Three specs describe it, each covering stories from the [story map](../product/story-map.md):

| Spec | Feature | Stories | Status |
| ---- | ------- | ------- | ------ |
| [001](001-export-to-sqlite.md) | Export SQL Server tables to SQLite | 001, 003, 007 | Implemented |
| [002](002-explore-star-schema.md) | Explore any star schema | 016, 017, 018, 019 | Implemented |
| [003](003-display-exported-model.md) | Display an exported model in the explorer | 015, 020 | Implemented |

## End-to-end flow

```
 Export from SQL Server                                         Explore
 ──────────────────────                                         ───────
 1. Choose a database  ──►  2. Tick tables, name   ──►  3. Result: download   ──►  4. Chart, filter,
    on the server            the model                  the file, and                download CSV
    (spec 001)               (specs 001, 003)           "Explore ..." buttons       (spec 002)
                                                         (specs 001, 003)
                                                              │
 5. Remove the model when done (spec 003)  ◄──────────────────┘
```

1. **Choose a database.** *Export from SQL Server* shows the configured server and its user databases.
2. **Tick tables.** The data engineer ticks tables (or *Select all*), keeps *Load into the explorer* on, and picks a model name (default: the database name).
3. **Export.** The tables are written to `exports/<database>_<timestamp>.sqlite`, with types, primary keys and foreign keys. They are also loaded into the explorer as `<model>.<table>`, replacing an earlier model with that name.
4. **Explore.** The explorer recognises the model's fact tables from their foreign keys. The data engineer charts measures by dimension attributes, filters, and downloads figures as CSV to compare with the source.
5. **Remove.** When done, the model is removed from the explorer. The export file stays available for download.

## Shared vocabulary

| Term           | Meaning                                                                                                   |
| -------------- | --------------------------------------------------------------------------------------------------------- |
| Export         | A SQLite file made from selected SQL Server tables (spec 001)                                            |
| Model          | An export loaded into the explorer under a name; its tables are called `<model>.<table>` (spec 003)     |
| Fact table     | A table with foreign keys that no other table references (spec 002)                                     |
| Role           | A single-column foreign key from a fact table to a dimension table, named after the key column (spec 002) |
| Attribute      | A non-key column of a dimension table, shown as `<role> · <column>` (spec 002)                           |
| Measure        | Row count, or sum/average/min/max of a numeric fact column (spec 002)                                    |

## Not yet specified

- Story 002 (browse tables and row counts) works through spec 001's table list (FR-004), but has no spec of its own.
- Stories 004-006 (columns, row filters, related rows) and 008-014 (progress, error detail, profiles, masking, readme, scheduling, history) are still open.

Run `/spec <numbers>` to specify them; new specs start at 004.
