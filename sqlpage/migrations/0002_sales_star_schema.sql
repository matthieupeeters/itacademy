CREATE TABLE dim_date (
    date_key     INTEGER PRIMARY KEY,
    full_date    TEXT NOT NULL,
    year         INTEGER NOT NULL,
    quarter      INTEGER NOT NULL,
    month        INTEGER NOT NULL,
    month_name   TEXT NOT NULL,
    day_of_month INTEGER NOT NULL,
    day_of_week  INTEGER NOT NULL,
    day_name     TEXT NOT NULL,
    is_weekend   INTEGER NOT NULL
);

CREATE TABLE dim_product (
    product_key INTEGER PRIMARY KEY,
    product_name TEXT NOT NULL,
    category     TEXT NOT NULL,
    subcategory  TEXT NOT NULL,
    brand        TEXT NOT NULL,
    list_price   REAL NOT NULL,
    unit_cost    REAL NOT NULL
);

CREATE TABLE dim_store (
    store_key  INTEGER PRIMARY KEY,
    store_name TEXT NOT NULL,
    city       TEXT NOT NULL,
    region     TEXT NOT NULL,
    country    TEXT NOT NULL,
    store_type TEXT NOT NULL
);

CREATE TABLE dim_customer (
    customer_key  INTEGER PRIMARY KEY,
    customer_name TEXT NOT NULL,
    gender        TEXT NOT NULL,
    age_group     TEXT NOT NULL,
    segment       TEXT NOT NULL,
    city          TEXT NOT NULL
);

CREATE TABLE fact_sales (
    sales_id     INTEGER PRIMARY KEY,
    date_key     INTEGER NOT NULL REFERENCES dim_date(date_key),
    product_key  INTEGER NOT NULL REFERENCES dim_product(product_key),
    store_key    INTEGER NOT NULL REFERENCES dim_store(store_key),
    customer_key INTEGER NOT NULL REFERENCES dim_customer(customer_key),
    quantity     INTEGER NOT NULL,
    unit_price   REAL NOT NULL,
    discount_pct REAL NOT NULL,
    sales_amount REAL NOT NULL,
    cost_amount  REAL NOT NULL,
    profit       REAL NOT NULL
);

CREATE INDEX ix_fact_sales_date     ON fact_sales(date_key);
CREATE INDEX ix_fact_sales_product  ON fact_sales(product_key);
CREATE INDEX ix_fact_sales_store    ON fact_sales(store_key);
CREATE INDEX ix_fact_sales_customer ON fact_sales(customer_key);

WITH RECURSIVE d(dt) AS (
    SELECT '2024-01-01'
    UNION ALL
    SELECT date(dt, '+1 day') FROM d WHERE dt < '2025-12-31'
)
INSERT INTO dim_date
SELECT
    CAST(strftime('%Y%m%d', dt) AS INTEGER),
    dt,
    CAST(strftime('%Y', dt) AS INTEGER),
    (CAST(strftime('%m', dt) AS INTEGER) + 2) / 3,
    CAST(strftime('%m', dt) AS INTEGER),
    CASE strftime('%m', dt)
        WHEN '01' THEN 'January'   WHEN '02' THEN 'February' WHEN '03' THEN 'March'
        WHEN '04' THEN 'April'     WHEN '05' THEN 'May'      WHEN '06' THEN 'June'
        WHEN '07' THEN 'July'      WHEN '08' THEN 'August'   WHEN '09' THEN 'September'
        WHEN '10' THEN 'October'   WHEN '11' THEN 'November' ELSE 'December'
    END,
    CAST(strftime('%d', dt) AS INTEGER),
    CAST(strftime('%w', dt) AS INTEGER),
    CASE strftime('%w', dt)
        WHEN '0' THEN 'Sunday'   WHEN '1' THEN 'Monday' WHEN '2' THEN 'Tuesday'
        WHEN '3' THEN 'Wednesday' WHEN '4' THEN 'Thursday' WHEN '5' THEN 'Friday'
        ELSE 'Saturday'
    END,
    strftime('%w', dt) IN ('0', '6')
FROM d;

INSERT INTO dim_product (product_key, product_name, category, subcategory, brand, list_price, unit_cost) VALUES
    (1,  'UltraBook 14',          'Electronics', 'Laptops',     'Novatek', 1199.00, 820.00),
    (2,  'WorkStation 16 Pro',    'Electronics', 'Laptops',     'Novatek', 1899.00, 1350.00),
    (3,  'Pixel Phone X',         'Electronics', 'Phones',      'Orbit',    799.00, 520.00),
    (4,  'Pixel Phone Lite',      'Electronics', 'Phones',      'Orbit',    399.00, 260.00),
    (5,  'NoiseFree Headphones',  'Electronics', 'Audio',       'Sonora',   249.00, 120.00),
    (6,  'Pocket Speaker',        'Electronics', 'Audio',       'Sonora',    79.00,  35.00),
    (7,  'Oak Dining Table',      'Furniture',   'Tables',      'Hearth',   649.00, 380.00),
    (8,  'Glass Coffee Table',    'Furniture',   'Tables',      'Hearth',   229.00, 120.00),
    (9,  'Ergo Office Chair',     'Furniture',   'Chairs',      'Posture',  349.00, 190.00),
    (10, 'Stackable Chair',       'Furniture',   'Chairs',      'Posture',   59.00,  25.00),
    (11, 'Bookcase 5-Shelf',      'Furniture',   'Storage',     'Hearth',   149.00,  80.00),
    (12, 'Trail Running Shoes',   'Apparel',     'Footwear',    'Stride',   129.00,  55.00),
    (13, 'City Sneakers',         'Apparel',     'Footwear',    'Stride',    89.00,  38.00),
    (14, 'Rain Jacket',           'Apparel',     'Outerwear',   'Northpeak',179.00,  80.00),
    (15, 'Down Parka',            'Apparel',     'Outerwear',   'Northpeak',299.00, 140.00),
    (16, 'Cotton T-Shirt',        'Apparel',     'Tops',        'Basics',    19.00,   6.00),
    (17, 'Espresso Machine',      'Home',        'Kitchen',     'Brewlux',  499.00, 290.00),
    (18, 'Chef Knife Set',        'Home',        'Kitchen',     'Edgecraft',139.00,  60.00),
    (19, 'Robot Vacuum',          'Home',        'Cleaning',    'Tidy',     349.00, 210.00),
    (20, 'LED Desk Lamp',         'Home',        'Lighting',    'Lumen',     45.00,  18.00);

INSERT INTO dim_store (store_key, store_name, city, region, country, store_type) VALUES
    (1, 'Amsterdam Central', 'Amsterdam', 'North',  'Netherlands', 'Flagship'),
    (2, 'Rotterdam Mall',    'Rotterdam', 'South',  'Netherlands', 'Mall'),
    (3, 'Utrecht Station',   'Utrecht',   'Center', 'Netherlands', 'Express'),
    (4, 'Eindhoven Plaza',   'Eindhoven', 'South',  'Netherlands', 'Mall'),
    (5, 'Groningen Market',  'Groningen', 'North',  'Netherlands', 'Express'),
    (6, 'Antwerp Meir',      'Antwerp',   'North',  'Belgium',     'Flagship'),
    (7, 'Brussels Toison',   'Brussels',  'Center', 'Belgium',     'Mall'),
    (8, 'Online Store',      'Online',    'Online', 'Netherlands', 'Online');

WITH
first_names(i, fname, gender) AS (VALUES
    (0,'Emma','F'),(1,'Liam','M'),(2,'Sophie','F'),(3,'Noah','M'),(4,'Julia','F'),
    (5,'Daan','M'),(6,'Tess','F'),(7,'Sem','M'),(8,'Anna','F'),(9,'Lucas','M'),
    (10,'Mila','F'),(11,'Finn','M'),(12,'Sara','F'),(13,'Levi','M'),(14,'Eva','F'),
    (15,'Milan','M'),(16,'Lotte','F'),(17,'Bram','M'),(18,'Zoe','F'),(19,'Thomas','M')),
last_names(j, lname) AS (VALUES
    (0,'de Jong'),(1,'Jansen'),(2,'de Vries'),(3,'van den Berg'),(4,'van Dijk'),
    (5,'Bakker'),(6,'Janssen'),(7,'Visser'),(8,'Smit'),(9,'Meijer'),
    (10,'de Boer'),(11,'Mulder'),(12,'de Groot'),(13,'Bos'),(14,'Vos'),
    (15,'Peters'),(16,'Hendriks'),(17,'van Leeuwen'),(18,'Dekker'),(19,'Brouwer'),
    (20,'de Wit'),(21,'Dijkstra'),(22,'Smits'),(23,'de Graaf'),(24,'van der Meer'))
INSERT INTO dim_customer (customer_key, customer_name, gender, age_group, segment, city)
SELECT
    j * 20 + i + 1,
    fname || ' ' || lname,
    gender,
    CASE (i * 7 + j) % 5
        WHEN 0 THEN '18-24' WHEN 1 THEN '25-34' WHEN 2 THEN '35-44'
        WHEN 3 THEN '45-54' ELSE '55+'
    END,
    CASE (i + j * 3) % 3 WHEN 0 THEN 'Consumer' WHEN 1 THEN 'Small Business' ELSE 'Corporate' END,
    CASE (i * 3 + j) % 7
        WHEN 0 THEN 'Amsterdam' WHEN 1 THEN 'Rotterdam' WHEN 2 THEN 'Utrecht'
        WHEN 3 THEN 'Eindhoven' WHEN 4 THEN 'Groningen' WHEN 5 THEN 'Antwerp'
        ELSE 'Brussels'
    END
FROM first_names CROSS JOIN last_names;

-- MATERIALIZED keeps each random() value fixed; otherwise SQLite may re-evaluate it per column reference.
WITH RECURSIVE
n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 50000),
r AS MATERIALIZED (
    SELECT
        CAST(strftime('%Y%m%d', date('2024-01-01', '+' || (abs(random()) % 731) || ' days')) AS INTEGER) AS date_key,
        1 + abs(random()) % 20  AS product_key,
        1 + abs(random()) % 8   AS store_key,
        1 + abs(random()) % 500 AS customer_key,
        1 + abs(random()) % 5   AS quantity,
        (abs(random()) % 4) * 0.05 AS discount_pct
    FROM n
)
INSERT INTO fact_sales (date_key, product_key, store_key, customer_key, quantity,
                        unit_price, discount_pct, sales_amount, cost_amount, profit)
SELECT
    r.date_key, r.product_key, r.store_key, r.customer_key, r.quantity,
    p.list_price,
    r.discount_pct,
    round(r.quantity * p.list_price * (1 - r.discount_pct), 2),
    round(r.quantity * p.unit_cost, 2),
    round(r.quantity * p.list_price * (1 - r.discount_pct) - r.quantity * p.unit_cost, 2)
FROM r
JOIN dim_product p ON p.product_key = r.product_key;
