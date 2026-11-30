-- Example data for the fact tables, generated deterministically from the
-- dimension data (rerunning on an empty database gives identical rows).
-- Requires 004_seed_dimensions.sql. Only fills tables that are empty.

USE SalesDW;
SET QUOTED_IDENTIFIER ON;  -- classic sqlcmd defaults to OFF; SQL Server requires ON for persisted computed columns
GO

SET NOCOUNT ON;
GO

-- Sales: 20,000 orders of 3 lines each, spread over all days in dim.Date.
-- Every 4th order is a walk-in without customer, every 10th gets a 10% discount.
IF NOT EXISTS (SELECT 1 FROM fact.Sales)
BEGIN
    DECLARE @FirstDate     DATE = (SELECT MIN(FullDate) FROM dim.[Date]);
    DECLARE @DayCount      INT  = (SELECT COUNT(*) FROM dim.[Date]);
    DECLARE @ProductCount  INT  = (SELECT COUNT(*) FROM dim.Product);
    DECLARE @StoreCount    INT  = (SELECT COUNT(*) FROM dim.Store);
    DECLARE @CustomerCount INT  = (SELECT COUNT(*) FROM dim.Customer);

    WITH n AS (
        SELECT TOP (60000) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS i
        FROM sys.all_objects a CROSS JOIN sys.all_objects b
    ), lines AS (
        SELECT i, (i - 1) / 3 + 1 AS o, (i - 1) % 3 AS ln FROM n
    )
    INSERT INTO fact.Sales
        (DateKey, StoreKey, ProductKey, CustomerKey, OrderNumber, OrderLine,
         Quantity, UnitPrice, DiscountAmount, CostAmount)
    SELECT d.DateKey,
           l.o % @StoreCount + 1,
           p.ProductKey,
           CASE WHEN l.o % 4 = 0 THEN NULL ELSE (l.o * 131) % @CustomerCount + 1 END,
           'SO' + RIGHT('000000' + CAST(l.o AS VARCHAR(6)), 6),
           l.ln + 1,
           x.Quantity,
           p.UnitPrice,
           CASE WHEN l.o % 10 = 0 THEN ROUND(x.Quantity * p.UnitPrice * 0.10, 2) ELSE 0 END,
           x.Quantity * p.UnitCost
    FROM lines l
    CROSS APPLY (
        SELECT (l.o * 7919) % @DayCount                 AS DayOffset,
               (l.o * 7 + l.ln * 5) % @ProductCount + 1 AS ProductKey,  -- 3 distinct products per order
               1 + (l.i * 13) % 3                       AS Quantity
    ) x
    JOIN dim.[Date]  d ON d.FullDate   = DATEADD(DAY, x.DayOffset, @FirstDate)
    JOIN dim.Product p ON p.ProductKey = x.ProductKey;
END
GO

-- Inventory: stock level per store and product on the last day of every month.
IF NOT EXISTS (SELECT 1 FROM fact.InventorySnapshot)
BEGIN
    INSERT INTO fact.InventorySnapshot (DateKey, StoreKey, ProductKey, QuantityOnHand)
    SELECT d.DateKey,
           s.StoreKey,
           p.ProductKey,
           (s.StoreKey * 17 + p.ProductKey * 13 + d.CalendarMonth * 7) % 120
    FROM dim.[Date] d
    CROSS JOIN dim.Store s
    CROSS JOIN dim.Product p
    WHERE d.FullDate = EOMONTH(d.FullDate);
END
GO
