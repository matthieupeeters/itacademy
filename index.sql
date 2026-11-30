-- Unknown values from the URL fall back to defaults; multi-select filters must be JSON arrays.
SET x_dim        = COALESCE((SELECT key FROM ui_dimension WHERE key = $x), 'month');
SET series_dim   = CASE WHEN $series = 'none' THEN 'none'
                        ELSE COALESCE((SELECT key FROM ui_dimension WHERE key = $series), 'category') END;
SET measure_key  = COALESCE((SELECT key FROM ui_measure WHERE key = $measure), 'sales');
SET chart_type   = COALESCE((SELECT key FROM ui_chart_type WHERE key = $chart), 'line');

SET f_year       = CASE WHEN json_valid($year)        THEN iif(json_type($year) = 'array',        $year,        '[]') ELSE '[]' END;
SET f_quarter    = CASE WHEN json_valid($quarter)     THEN iif(json_type($quarter) = 'array',     $quarter,     '[]') ELSE '[]' END;
SET f_category   = CASE WHEN json_valid($category)    THEN iif(json_type($category) = 'array',    $category,    '[]') ELSE '[]' END;
SET f_product    = CASE WHEN json_valid($product)     THEN iif(json_type($product) = 'array',     $product,     '[]') ELSE '[]' END;
SET f_region     = CASE WHEN json_valid($region)      THEN iif(json_type($region) = 'array',      $region,      '[]') ELSE '[]' END;
SET f_store      = CASE WHEN json_valid($store)       THEN iif(json_type($store) = 'array',       $store,       '[]') ELSE '[]' END;
SET f_segment    = CASE WHEN json_valid($segment)     THEN iif(json_type($segment) = 'array',     $segment,     '[]') ELSE '[]' END;
SET f_age_group  = CASE WHEN json_valid($age_group)   THEN iif(json_type($age_group) = 'array',   $age_group,   '[]') ELSE '[]' END;

-- In CSV mode the csv component must be the first one, so every UI statement below is skipped.
SELECT 'csv' AS component, 'sales_by_' || $x_dim || '.csv' AS filename
WHERE $format = 'csv';

SELECT 'shell' AS component, 'Sales Explorer' AS title, 'chart-bar' AS icon
WHERE COALESCE($format, '') <> 'csv';

-- Italicize filter members that have no sales under the filters of the other dimensions.
-- A member of dimension D is available when a row fails no filter, or fails only D's own filter.
SELECT 'html' AS component,
    '<style>' || COALESCE((
        WITH combos AS (
            SELECT DISTINCT CAST(d.year AS TEXT) AS year, CAST(d.quarter AS TEXT) AS quarter,
                p.category, p.product_name AS product, s.region, s.store_name AS store,
                c.segment, c.age_group
            FROM fact_sales f
            JOIN dim_date d     ON d.date_key = f.date_key
            JOIN dim_product p  ON p.product_key = f.product_key
            JOIN dim_store s    ON s.store_key = f.store_key
            JOIN dim_customer c ON c.customer_key = f.customer_key
        ),
        checked AS (
            SELECT *,
                (json_array_length($f_year) = 0      OR year      IN (SELECT value FROM json_each($f_year)))      AS ok_year,
                (json_array_length($f_quarter) = 0   OR quarter   IN (SELECT value FROM json_each($f_quarter)))   AS ok_quarter,
                (json_array_length($f_category) = 0  OR category  IN (SELECT value FROM json_each($f_category)))  AS ok_category,
                (json_array_length($f_product) = 0   OR product   IN (SELECT value FROM json_each($f_product)))   AS ok_product,
                (json_array_length($f_region) = 0    OR region    IN (SELECT value FROM json_each($f_region)))    AS ok_region,
                (json_array_length($f_store) = 0     OR store     IN (SELECT value FROM json_each($f_store)))     AS ok_store,
                (json_array_length($f_segment) = 0   OR segment   IN (SELECT value FROM json_each($f_segment)))   AS ok_segment,
                (json_array_length($f_age_group) = 0 OR age_group IN (SELECT value FROM json_each($f_age_group))) AS ok_age_group
            FROM combos
        ),
        scored AS (
            SELECT *, 8 - (ok_year + ok_quarter + ok_category + ok_product
                           + ok_region + ok_store + ok_segment + ok_age_group) AS fails
            FROM checked
        ),
        available (field, v) AS (
                  SELECT 'year[]',      year      FROM scored WHERE fails = 0 OR (fails = 1 AND NOT ok_year)
            UNION SELECT 'quarter[]',   quarter   FROM scored WHERE fails = 0 OR (fails = 1 AND NOT ok_quarter)
            UNION SELECT 'category[]',  category  FROM scored WHERE fails = 0 OR (fails = 1 AND NOT ok_category)
            UNION SELECT 'product[]',   product   FROM scored WHERE fails = 0 OR (fails = 1 AND NOT ok_product)
            UNION SELECT 'region[]',    region    FROM scored WHERE fails = 0 OR (fails = 1 AND NOT ok_region)
            UNION SELECT 'store[]',     store     FROM scored WHERE fails = 0 OR (fails = 1 AND NOT ok_store)
            UNION SELECT 'segment[]',   segment   FROM scored WHERE fails = 0 OR (fails = 1 AND NOT ok_segment)
            UNION SELECT 'age_group[]', age_group FROM scored WHERE fails = 0 OR (fails = 1 AND NOT ok_age_group)
        ),
        members (field, v) AS (
                  SELECT 'year[]',      CAST(year AS TEXT)    FROM dim_date
            UNION SELECT 'quarter[]',   CAST(quarter AS TEXT) FROM dim_date
            UNION SELECT 'category[]',  category              FROM dim_product
            UNION SELECT 'product[]',   product_name          FROM dim_product
            UNION SELECT 'region[]',    region                FROM dim_store
            UNION SELECT 'store[]',     store_name            FROM dim_store
            UNION SELECT 'segment[]',   segment               FROM dim_customer
            UNION SELECT 'age_group[]', age_group             FROM dim_customer
        ),
        unavailable AS (
            SELECT field, replace(replace(replace(v, '\', '\\'), '"', '\"'), '<', '\3c ') AS css_v
            FROM members m
            WHERE NOT EXISTS (SELECT 1 FROM available a WHERE a.field = m.field AND a.v = m.v)
        )
        SELECT group_concat(
            'select[name="' || field || '"] ~ .ts-wrapper [data-value="' || css_v || '"],'
            || 'select[name="' || field || '"] option[value="' || css_v || '"]{font-style:italic}', '')
        FROM unavailable
    ), '') || '</style>' AS html
WHERE COALESCE($format, '') <> 'csv';

SELECT 'form' AS component, 'get' AS method, TRUE AS auto_submit
WHERE COALESCE($format, '') <> 'csv';

SELECT 'x' AS name, 'Group by (x-axis)' AS label, 'select' AS type, 3 AS width,
    (SELECT json_group_array(json_object('label', label, 'value', key, 'selected', json(iif(key = $x_dim, 'true', 'false'))))
     FROM (SELECT key, label FROM ui_dimension ORDER BY sort)) AS options
WHERE COALESCE($format, '') <> 'csv';

SELECT 'series' AS name, 'Break down by (series)' AS label, 'select' AS type, 3 AS width,
    (SELECT json_group_array(json_object('label', label, 'value', key, 'selected', json(iif(key = $series_dim, 'true', 'false'))))
     FROM (SELECT 'none' AS key, '(none)' AS label, 0 AS sort
           UNION ALL SELECT key, label, sort FROM ui_dimension
           ORDER BY sort)) AS options
WHERE COALESCE($format, '') <> 'csv';

SELECT 'measure' AS name, 'Measure' AS label, 'select' AS type, 2 AS width,
    (SELECT json_group_array(json_object('label', label, 'value', key, 'selected', json(iif(key = $measure_key, 'true', 'false'))))
     FROM (SELECT key, label FROM ui_measure ORDER BY sort)) AS options
WHERE COALESCE($format, '') <> 'csv';

SELECT 'chart' AS name, 'Chart type' AS label, 'select' AS type, 2 AS width,
    (SELECT json_group_array(json_object('label', label, 'value', key, 'selected', json(iif(key = $chart_type, 'true', 'false'))))
     FROM (SELECT key, label FROM ui_chart_type ORDER BY sort)) AS options
WHERE COALESCE($format, '') <> 'csv';

SELECT 'stacked' AS name, 'Stacked' AS label, 'checkbox' AS type, 1 AS value,
    $stacked IS NOT NULL AS checked, 2 AS width
WHERE COALESCE($format, '') <> 'csv';

SELECT 'year[]' AS name, 'Year' AS label, 'select' AS type, TRUE AS multiple, TRUE AS dropdown,
    'All' AS placeholder, 3 AS width,
    (SELECT json_group_array(json_object('label', v, 'value', v, 'selected', json(iif(v IN (SELECT value FROM json_each($f_year)), 'true', 'false'))))
     FROM (SELECT DISTINCT CAST(year AS TEXT) AS v FROM dim_date ORDER BY v)) AS options
WHERE COALESCE($format, '') <> 'csv';

SELECT 'quarter[]' AS name, 'Quarter' AS label, 'select' AS type, TRUE AS multiple, TRUE AS dropdown,
    'All' AS placeholder, 3 AS width,
    (SELECT json_group_array(json_object('label', 'Q' || v, 'value', v, 'selected', json(iif(v IN (SELECT value FROM json_each($f_quarter)), 'true', 'false'))))
     FROM (SELECT DISTINCT CAST(quarter AS TEXT) AS v FROM dim_date ORDER BY v)) AS options
WHERE COALESCE($format, '') <> 'csv';

SELECT 'category[]' AS name, 'Product category' AS label, 'select' AS type, TRUE AS multiple, TRUE AS dropdown,
    'All' AS placeholder, 3 AS width,
    (SELECT json_group_array(json_object('label', v, 'value', v, 'selected', json(iif(v IN (SELECT value FROM json_each($f_category)), 'true', 'false'))))
     FROM (SELECT DISTINCT category AS v FROM dim_product ORDER BY v)) AS options
WHERE COALESCE($format, '') <> 'csv';

SELECT 'product[]' AS name, 'Product' AS label, 'select' AS type, TRUE AS multiple, TRUE AS dropdown,
    'All' AS placeholder, 3 AS width,
    (SELECT json_group_array(json_object('label', v, 'value', v, 'selected', json(iif(v IN (SELECT value FROM json_each($f_product)), 'true', 'false'))))
     FROM (SELECT DISTINCT product_name AS v FROM dim_product ORDER BY v)) AS options
WHERE COALESCE($format, '') <> 'csv';

SELECT 'region[]' AS name, 'Store region' AS label, 'select' AS type, TRUE AS multiple, TRUE AS dropdown,
    'All' AS placeholder, 3 AS width,
    (SELECT json_group_array(json_object('label', v, 'value', v, 'selected', json(iif(v IN (SELECT value FROM json_each($f_region)), 'true', 'false'))))
     FROM (SELECT DISTINCT region AS v FROM dim_store ORDER BY v)) AS options
WHERE COALESCE($format, '') <> 'csv';

SELECT 'store[]' AS name, 'Store' AS label, 'select' AS type, TRUE AS multiple, TRUE AS dropdown,
    'All' AS placeholder, 3 AS width,
    (SELECT json_group_array(json_object('label', v, 'value', v, 'selected', json(iif(v IN (SELECT value FROM json_each($f_store)), 'true', 'false'))))
     FROM (SELECT DISTINCT store_name AS v FROM dim_store ORDER BY v)) AS options
WHERE COALESCE($format, '') <> 'csv';

SELECT 'segment[]' AS name, 'Customer segment' AS label, 'select' AS type, TRUE AS multiple, TRUE AS dropdown,
    'All' AS placeholder, 3 AS width,
    (SELECT json_group_array(json_object('label', v, 'value', v, 'selected', json(iif(v IN (SELECT value FROM json_each($f_segment)), 'true', 'false'))))
     FROM (SELECT DISTINCT segment AS v FROM dim_customer ORDER BY v)) AS options
WHERE COALESCE($format, '') <> 'csv';

SELECT 'age_group[]' AS name, 'Customer age group' AS label, 'select' AS type, TRUE AS multiple, TRUE AS dropdown,
    'All' AS placeholder, 3 AS width,
    (SELECT json_group_array(json_object('label', v, 'value', v, 'selected', json(iif(v IN (SELECT value FROM json_each($f_age_group)), 'true', 'false'))))
     FROM (SELECT DISTINCT age_group AS v FROM dim_customer ORDER BY v)) AS options
WHERE COALESCE($format, '') <> 'csv';

SELECT 'button' AS component, 'end' AS justify
WHERE COALESCE($format, '') <> 'csv';

SELECT 'Download CSV' AS title, 'download' AS icon, 'primary' AS color,
    sqlpage.link('index.sql', json_object(
        'format', 'csv',
        'x', $x_dim, 'series', $series_dim, 'measure', $measure_key, 'chart', $chart_type,
        'year', $f_year, 'quarter', $f_quarter, 'category', $f_category, 'product', $f_product,
        'region', $f_region, 'store', $f_store, 'segment', $f_segment, 'age_group', $f_age_group
    )) AS link
WHERE COALESCE($format, '') <> 'csv';

SELECT 'chart' AS component,
    $chart_type AS type,
    (SELECT label FROM ui_measure WHERE key = $measure_key) || ' by ' ||
        (SELECT label FROM ui_dimension WHERE key = $x_dim) AS title,
    (SELECT label FROM ui_dimension WHERE key = $x_dim) AS xtitle,
    (SELECT label FROM ui_measure WHERE key = $measure_key) AS ytitle,
    $stacked IS NOT NULL AS stacked,
    TRUE AS toolbar
WHERE COALESCE($format, '') <> 'csv';

SELECT
    CASE $x_dim
        WHEN 'year'        THEN CAST(d.year AS TEXT)
        WHEN 'quarter'     THEN d.year || '-Q' || d.quarter
        WHEN 'month'       THEN substr(d.full_date, 1, 7)
        WHEN 'month_name'  THEN d.month_name
        WHEN 'day_name'    THEN d.day_name
        WHEN 'category'    THEN p.category
        WHEN 'subcategory' THEN p.subcategory
        WHEN 'brand'       THEN p.brand
        WHEN 'product'     THEN p.product_name
        WHEN 'store'       THEN s.store_name
        WHEN 'region'      THEN s.region
        WHEN 'country'     THEN s.country
        WHEN 'store_type'  THEN s.store_type
        WHEN 'segment'     THEN c.segment
        WHEN 'age_group'   THEN c.age_group
        WHEN 'gender'      THEN c.gender
    END AS x,
    -- A pie chart can only show one series.
    CASE WHEN $chart_type = 'pie' THEN NULL ELSE
        CASE $series_dim
            WHEN 'year'        THEN CAST(d.year AS TEXT)
            WHEN 'quarter'     THEN d.year || '-Q' || d.quarter
            WHEN 'month'       THEN substr(d.full_date, 1, 7)
            WHEN 'month_name'  THEN d.month_name
            WHEN 'day_name'    THEN d.day_name
            WHEN 'category'    THEN p.category
            WHEN 'subcategory' THEN p.subcategory
            WHEN 'brand'       THEN p.brand
            WHEN 'product'     THEN p.product_name
            WHEN 'store'       THEN s.store_name
            WHEN 'region'      THEN s.region
            WHEN 'country'     THEN s.country
            WHEN 'store_type'  THEN s.store_type
            WHEN 'segment'     THEN c.segment
            WHEN 'age_group'   THEN c.age_group
            WHEN 'gender'      THEN c.gender
        END
    END AS series,
    round(CASE $measure_key
        WHEN 'profit'       THEN SUM(f.profit)
        WHEN 'cost'         THEN SUM(f.cost_amount)
        WHEN 'quantity'     THEN SUM(f.quantity)
        WHEN 'transactions' THEN COUNT(*)
        WHEN 'avg_ticket'   THEN SUM(f.sales_amount) / COUNT(*)
        WHEN 'margin_pct'   THEN 100.0 * SUM(f.profit) / SUM(f.sales_amount)
        ELSE SUM(f.sales_amount)
    END, 2) AS y
FROM fact_sales f
JOIN dim_date d     ON d.date_key = f.date_key
JOIN dim_product p  ON p.product_key = f.product_key
JOIN dim_store s    ON s.store_key = f.store_key
JOIN dim_customer c ON c.customer_key = f.customer_key
WHERE (json_array_length($f_year) = 0      OR CAST(d.year AS TEXT)    IN (SELECT value FROM json_each($f_year)))
  AND (json_array_length($f_quarter) = 0   OR CAST(d.quarter AS TEXT) IN (SELECT value FROM json_each($f_quarter)))
  AND (json_array_length($f_category) = 0  OR p.category              IN (SELECT value FROM json_each($f_category)))
  AND (json_array_length($f_product) = 0   OR p.product_name          IN (SELECT value FROM json_each($f_product)))
  AND (json_array_length($f_region) = 0    OR s.region                IN (SELECT value FROM json_each($f_region)))
  AND (json_array_length($f_store) = 0     OR s.store_name            IN (SELECT value FROM json_each($f_store)))
  AND (json_array_length($f_segment) = 0   OR c.segment               IN (SELECT value FROM json_each($f_segment)))
  AND (json_array_length($f_age_group) = 0 OR c.age_group             IN (SELECT value FROM json_each($f_age_group)))
GROUP BY x, series
ORDER BY MIN(CASE $x_dim WHEN 'month_name' THEN d.month WHEN 'day_name' THEN (d.day_of_week + 6) % 7 END), x, series;
