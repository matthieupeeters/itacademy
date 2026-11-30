-- SQLPage serves pages stored here; index.sql writes one generated page per fact table.
CREATE TABLE sqlpage_files (
    path          TEXT PRIMARY KEY,
    contents      BLOB NOT NULL,
    last_modified TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- Fact tables: tables with foreign keys that no other table references.
CREATE VIEW meta_fact_table AS
SELECT m.name AS fact_table
FROM sqlite_master m
WHERE m.type = 'table'
  AND EXISTS (SELECT 1 FROM pragma_foreign_key_list(m.name))
  AND NOT EXISTS (
      SELECT 1
      FROM sqlite_master o, pragma_foreign_key_list(o.name) r
      WHERE o.type = 'table' AND r."table" = m.name
  );

-- One row per single-column foreign key of a fact table: a dimension (role).
CREATE VIEW meta_dimension AS
SELECT
    ft.fact_table,
    ROW_NUMBER() OVER (PARTITION BY ft.fact_table ORDER BY c.cid) AS dim_ord,
    fk."from"  AS fk_column,
    fk."table" AS dim_table,
    COALESCE(fk."to", (SELECT p.name FROM pragma_table_info(fk."table") p WHERE p.pk = 1)) AS dim_key,
    CASE
        WHEN fk."from" LIKE '%\_key' ESCAPE '\' THEN substr(fk."from", 1, length(fk."from") - 4)
        WHEN fk."from" LIKE '%\_id'  ESCAPE '\' THEN substr(fk."from", 1, length(fk."from") - 3)
        ELSE fk."from"
    END AS role
FROM meta_fact_table ft,
     pragma_foreign_key_list(ft.fact_table) fk,
     pragma_table_info(ft.fact_table) c
WHERE c.name = fk."from"
  AND (SELECT COUNT(*) FROM pragma_foreign_key_list(ft.fact_table) x WHERE x.id = fk.id) = 1;

-- Every non-key column of a dimension table is an attribute to filter or group on.
CREATE VIEW meta_attribute AS
SELECT
    d.fact_table,
    'a' || ROW_NUMBER() OVER (PARTITION BY d.fact_table ORDER BY d.dim_ord, c.cid) AS attr_key,
    d.dim_ord,
    d.role,
    d.fk_column,
    d.dim_table,
    d.dim_key,
    c.name AS attr_column,
    d.role || ' · ' || c.name AS label
FROM meta_dimension d, pragma_table_info(d.dim_table) c
WHERE c.name <> d.dim_key;

-- Numeric, non-key fact columns are measures; each gets sum/avg/min/max, plus a row count per fact.
CREATE VIEW meta_measure AS
SELECT ft.fact_table, 'count' AS measure_key, 'Row count' AS label, 'COUNT(*)' AS expr, 0 AS ord
FROM meta_fact_table ft
UNION ALL
SELECT
    ft.fact_table,
    a.agg || ':' || c.name,
    a.agg_label || ' of ' || c.name,
    upper(a.agg) || '(f."' || replace(c.name, '"', '""') || '")',
    c.cid * 10 + a.agg_ord
FROM meta_fact_table ft,
     pragma_table_info(ft.fact_table) c,
     (SELECT 'sum' AS agg, 'Sum' AS agg_label, 1 AS agg_ord
      UNION ALL SELECT 'avg', 'Average', 2
      UNION ALL SELECT 'min', 'Minimum', 3
      UNION ALL SELECT 'max', 'Maximum', 4) a
WHERE c.pk = 0
  AND c.name NOT IN (SELECT "from" FROM pragma_foreign_key_list(ft.fact_table))
  AND (upper(c.type) LIKE '%INT%'  OR upper(c.type) LIKE '%REAL%' OR upper(c.type) LIKE '%FLOA%'
    OR upper(c.type) LIKE '%DOUB%' OR upper(c.type) LIKE '%NUM%'  OR upper(c.type) LIKE '%DEC%');
