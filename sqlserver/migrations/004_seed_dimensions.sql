-- Example data for the dimension tables.
-- Each table is only filled when it is empty, so this script is safe to rerun.

USE SalesDW;
SET QUOTED_IDENTIFIER ON;  -- classic sqlcmd defaults to OFF; SQL Server requires ON for persisted computed columns
GO

SET NOCOUNT ON;
SET LANGUAGE us_english;  -- resets DATEFIRST, so set that afterwards
SET DATEFIRST 1;          -- Monday = 1
GO

-- Date: every day in 2024 and 2025
IF NOT EXISTS (SELECT 1 FROM dim.[Date])
BEGIN
    DECLARE @FirstDate DATE = '2024-01-01', @LastDate DATE = '2025-12-31';

    WITH n AS (
        SELECT TOP (DATEDIFF(DAY, @FirstDate, @LastDate) + 1)
               ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 AS i
        FROM sys.all_objects a CROSS JOIN sys.all_objects b
    ), d AS (
        SELECT DATEADD(DAY, i, @FirstDate) AS dt FROM n
    )
    INSERT INTO dim.[Date]
        (DateKey, FullDate, CalendarYear, CalendarQuarter, CalendarMonth, MonthName,
         DayOfMonth, DayOfWeek, DayName, IsWeekend)
    SELECT YEAR(dt) * 10000 + MONTH(dt) * 100 + DAY(dt),
           dt,
           YEAR(dt),
           DATEPART(QUARTER, dt),
           MONTH(dt),
           DATENAME(MONTH, dt),
           DAY(dt),
           DATEPART(WEEKDAY, dt),
           DATENAME(WEEKDAY, dt),
           CASE WHEN DATEPART(WEEKDAY, dt) IN (6, 7) THEN 1 ELSE 0 END
    FROM d;
END
GO

IF NOT EXISTS (SELECT 1 FROM dim.Region)
BEGIN
    SET IDENTITY_INSERT dim.Region ON;
    INSERT INTO dim.Region (RegionKey, RegionName, Country) VALUES
        (1, N'Noord-Holland',          N'Netherlands'),
        (2, N'Zuid-Holland',           N'Netherlands'),
        (3, N'Utrecht',                N'Netherlands'),
        (4, N'Flanders',               N'Belgium'),
        (5, N'Brussels',               N'Belgium'),
        (6, N'North Rhine-Westphalia', N'Germany');
    SET IDENTITY_INSERT dim.Region OFF;
END
GO

IF NOT EXISTS (SELECT 1 FROM dim.Store)
BEGIN
    SET IDENTITY_INSERT dim.Store ON;
    INSERT INTO dim.Store (StoreKey, StoreCode, StoreName, City, RegionKey, OpenedDate) VALUES
        (1, 'AMS-01', N'Amsterdam Centraal',    N'Amsterdam', 1, '2019-04-01'),
        (2, 'AMS-02', N'Amsterdam Zuid',        N'Amsterdam', 1, '2021-09-15'),
        (3, 'HLM-01', N'Haarlem Grote Markt',   N'Haarlem',   1, '2020-06-01'),
        (4, 'RTD-01', N'Rotterdam Markthal',    N'Rotterdam', 2, '2018-11-20'),
        (5, 'UTR-01', N'Utrecht Neude',         N'Utrecht',   3, '2022-02-01'),
        (6, 'ANT-01', N'Antwerpen Meir',        N'Antwerp',   4, '2021-05-10'),
        (7, 'BRU-01', N'Bruxelles Grand-Place', N'Brussels',  5, '2023-03-01'),
        (8, 'CGN-01', N'Köln Hauptbahnhof',     N'Cologne',   6, '2023-10-01');
    SET IDENTITY_INSERT dim.Store OFF;
END
GO

IF NOT EXISTS (SELECT 1 FROM dim.ProductCategory)
BEGIN
    SET IDENTITY_INSERT dim.ProductCategory ON;
    INSERT INTO dim.ProductCategory (ProductCategoryKey, CategoryName) VALUES
        (1, N'Coffee'),
        (2, N'Tea'),
        (3, N'Bakery'),
        (4, N'Snacks'),
        (5, N'Merchandise');
    SET IDENTITY_INSERT dim.ProductCategory OFF;
END
GO

IF NOT EXISTS (SELECT 1 FROM dim.Product)
BEGIN
    SET IDENTITY_INSERT dim.Product ON;
    INSERT INTO dim.Product (ProductKey, ProductCode, ProductName, ProductCategoryKey, UnitPrice, UnitCost, IsDiscontinued) VALUES
        ( 1, 'COF-ESP', N'Espresso',                1,  2.40, 0.45, 0),
        ( 2, 'COF-CAP', N'Cappuccino',              1,  3.20, 0.70, 0),
        ( 3, 'COF-LAT', N'Caffè Latte',             1,  3.60, 0.80, 0),
        ( 4, 'COF-FLW', N'Flat White',              1,  3.50, 0.75, 0),
        ( 5, 'COF-CLD', N'Cold Brew',               1,  3.90, 0.90, 0),
        ( 6, 'TEA-ENG', N'English Breakfast',       2,  2.60, 0.30, 0),
        ( 7, 'TEA-GRN', N'Green Tea',               2,  2.60, 0.30, 0),
        ( 8, 'TEA-CHA', N'Chai Latte',              2,  3.70, 0.85, 0),
        ( 9, 'BAK-CRO', N'Croissant',               3,  2.20, 0.60, 0),
        (10, 'BAK-CIN', N'Cinnamon Roll',           3,  3.10, 0.90, 0),
        (11, 'BAK-BAN', N'Banana Bread',            3,  2.90, 0.80, 0),
        (12, 'BAK-APP', N'Apple Pie',               3,  3.80, 1.10, 0),
        (13, 'SNK-COO', N'Chocolate Chip Cookie',   4,  1.90, 0.40, 0),
        (14, 'SNK-BRW', N'Brownie',                 4,  2.50, 0.65, 0),
        (15, 'SNK-SAL', N'Salmon Sandwich',         4,  6.50, 2.40, 0),
        (16, 'SNK-CHE', N'Grilled Cheese Sandwich', 4,  5.50, 1.80, 0),
        (17, 'MER-MUG', N'Ceramic Mug',             5, 12.95, 4.20, 0),
        (18, 'MER-TMB', N'Travel Tumbler',          5, 19.95, 6.80, 0),
        (19, 'MER-BNS', N'Coffee Beans 250g',       5,  8.95, 3.10, 0),
        (20, 'MER-GFT', N'Gift Card Holder',        5,  4.95, 0.90, 1);
    SET IDENTITY_INSERT dim.Product OFF;
END
GO

-- Customer: 500 fictional customers (20 first names x 25 last names).
-- Emails use the reserved example.com domain.
IF NOT EXISTS (SELECT 1 FROM dim.Customer)
BEGIN
    SET IDENTITY_INSERT dim.Customer ON;

    WITH f AS (
        SELECT * FROM (VALUES
            ( 1, N'Emma'),  ( 2, N'Noah'),  ( 3, N'Sophie'), ( 4, N'Liam'),  ( 5, N'Julia'),
            ( 6, N'Lucas'), ( 7, N'Mila'),  ( 8, N'Daan'),   ( 9, N'Zoë'),   (10, N'Sem'),
            (11, N'Anna'),  (12, N'Finn'),  (13, N'Lotte'),  (14, N'Levi'),  (15, N'Sara'),
            (16, N'Milan'), (17, N'Eva'),   (18, N'Jesse'),  (19, N'Fleur'), (20, N'Thijs')
        ) v (n, FirstName)
    ), l AS (
        SELECT * FROM (VALUES
            ( 1, N'de Jong'), ( 2, N'Jansen'),   ( 3, N'de Vries'),    ( 4, N'van den Berg'), ( 5, N'van Dijk'),
            ( 6, N'Bakker'),  ( 7, N'Janssen'),  ( 8, N'Visser'),      ( 9, N'Smit'),         (10, N'Meijer'),
            (11, N'de Boer'), (12, N'Mulder'),   (13, N'de Groot'),    (14, N'Bos'),          (15, N'Vos'),
            (16, N'Peters'),  (17, N'Hendriks'), (18, N'van Leeuwen'), (19, N'Dekker'),       (20, N'Brouwer'),
            (21, N'Müller'),  (22, N'Dubois'),   (23, N'Peeters'),     (24, N'Schmidt'),      (25, N'Maes')
        ) v (n, LastName)
    ), c AS (
        SELECT (f.n - 1) * 25 + l.n AS k, f.FirstName, l.LastName
        FROM f CROSS JOIN l
    )
    INSERT INTO dim.Customer
        (CustomerKey, CustomerCode, FirstName, LastName, Email, Phone, BirthDate, RegionKey, LoyaltyTier, CreatedAt)
    SELECT k,
           'C' + RIGHT('00000' + CAST(k AS VARCHAR(5)), 5),
           FirstName,
           LastName,
           LOWER(REPLACE(FirstName, N' ', N'') + N'.' + REPLACE(LastName, N' ', N''))
               + CAST(k AS NVARCHAR(5)) + N'@example.com',
           CASE WHEN k % 7 = 0 THEN NULL  -- some customers have no phone number
                ELSE '+31 6 ' + RIGHT('00000000' + CAST((k * 7919) % 100000000 AS VARCHAR(8)), 8) END,
           DATEADD(DAY, -((k * 997) % 20000), CAST('2006-12-31' AS DATE)),
           k % 6 + 1,
           CASE WHEN k % 10 = 0 THEN 'Gold'
                WHEN k % 10 IN (1, 2, 3) THEN 'Silver'
                ELSE 'Bronze' END,
           DATEADD(MINUTE, k * 4993, CAST('2020-01-01T08:00:00' AS DATETIME2(0)))
    FROM c;

    SET IDENTITY_INSERT dim.Customer OFF;
END
GO
