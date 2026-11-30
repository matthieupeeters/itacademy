# User Story Map: SQL Server Export and Data Explorer

## Goal
Let data engineers quickly export a chosen slice of a SQL Server database into a single, self-contained SQLite file, and explore the exported star schema right away, so analysts and partners get data they can trust without needing server access.

## Primary User
A DBA or data engineer who handles data requests from analysts and partners. They want to package exactly the right data (consistent, safe to share, and well documented) with as little manual work as possible.

## Story Map

### Connect
| #   | Story                                                                                  |
| --- | -------------------------------------------------------------------------------------- |
| 001 | As a data engineer, I can connect to a SQL Server database so I can export data from it |
| 002 | As a data engineer, I can browse the database's tables and their row counts so I know what's available |

### Choose the data
| #   | Story                                                                                                  |
| --- | ------------------------------------------------------------------------------------------------------ |
| 003 | As a data engineer, I can pick which tables to export so the file only has what the analyst needs        |
| 004 | As a data engineer, I can pick which columns to include for each table so I leave out irrelevant data    |
| 005 | As a data engineer, I can filter rows (e.g. last year only, one region) so I export just the relevant slice |
| 006 | As a data engineer, related rows are included automatically so the exported data stays consistent       |

### Run the export
| #   | Story                                                                                                          |
| --- | -------------------------------------------------------------------------------------------------------------- |
| 007 | As a data engineer, I can export my selection to a new SQLite file that keeps column types and keys             |
| 008 | As a data engineer, I can see progress during the export and a summary at the end (tables, rows, file size)     |
| 009 | As a data engineer, I get clear error messages when a table or value can't be exported so I can fix the problem |

### Reuse & share
| #   | Story                                                                                                           |
| --- | --------------------------------------------------------------------------------------------------------------- |
| 010 | As a data engineer, I can save an export setup as a named profile and rerun it later so I don't redo the work     |
| 011 | As a data engineer, I can mask or anonymize sensitive columns (names, emails) so the file is safe to share       |
| 012 | As a data engineer, the SQLite file includes a readme describing its contents and when it was made so recipients understand it |

### Schedule
| #   | Story                                                                                                   |
| --- | ------------------------------------------------------------------------------------------------------- |
| 013 | As a data engineer, I can run a saved profile on a schedule (e.g. every Monday) so recurring requests run by themselves |
| 014 | As a data engineer, I can see the history of export runs and whether each one succeeded                   |

### Explore the exported model
| #   | Story                                                                                                   |
| --- | ------------------------------------------------------------------------------------------------------- |
| 015 | As a data engineer, I can load an export into the explorer under a name I choose, so I can check the model before I share it |
| 016 | As a data engineer, I can see the fact tables with their dimensions and measures, so I understand the model's structure at a glance |
| 017 | As a data engineer, I can chart a measure grouped by one dimension attribute and broken down by another, in the chart type I choose |
| 018 | As a data engineer, I can filter on dimension members and see which members have no data under the current filters |
| 019 | As a data engineer, I can download the charted figures as CSV, so I can check or share them elsewhere |
| 020 | As a data engineer, I can remove a model from the explorer when I no longer need it |
