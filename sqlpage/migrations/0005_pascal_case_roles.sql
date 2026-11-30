-- Role names for PascalCase key columns, as exported from SQL Server (spec 002, FR-004):
-- DateKey -> Date, CustomerID -> Customer, in addition to date_key -> date and customer_id -> customer.
-- Views can't be altered, so meta_dimension is recreated; meta_attribute reads it by name.
DROP VIEW meta_dimension;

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
        WHEN fk."from" GLOB '*[a-z0-9]Key'      THEN substr(fk."from", 1, length(fk."from") - 3)
        WHEN fk."from" GLOB '*[a-z0-9]I[dD]'    THEN substr(fk."from", 1, length(fk."from") - 2)
        ELSE fk."from"
    END AS role
FROM meta_fact_table ft,
     pragma_foreign_key_list(ft.fact_table) fk,
     pragma_table_info(ft.fact_table) c
WHERE c.name = fk."from"
  AND (SELECT COUNT(*) FROM pragma_foreign_key_list(ft.fact_table) x WHERE x.id = fk.id) = 1;
