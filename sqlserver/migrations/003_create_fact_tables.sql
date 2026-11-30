-- Fact tables for the SalesDW star schema.

USE SalesDW;
SET QUOTED_IDENTIFIER ON;  -- classic sqlcmd defaults to OFF; SQL Server requires ON for persisted computed columns
GO

IF SCHEMA_ID(N'fact') IS NULL
    EXEC (N'CREATE SCHEMA fact');
GO

-- Transaction fact: one row per order line.
-- CustomerKey is NULL for walk-in (anonymous) purchases.
IF OBJECT_ID(N'fact.Sales', N'U') IS NULL
CREATE TABLE fact.Sales (
    SalesKey       BIGINT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_Sales PRIMARY KEY,
    DateKey        INT            NOT NULL CONSTRAINT FK_Sales_Date     REFERENCES dim.[Date] (DateKey),
    StoreKey       INT            NOT NULL CONSTRAINT FK_Sales_Store    REFERENCES dim.Store (StoreKey),
    ProductKey     INT            NOT NULL CONSTRAINT FK_Sales_Product  REFERENCES dim.Product (ProductKey),
    CustomerKey    INT            NULL     CONSTRAINT FK_Sales_Customer REFERENCES dim.Customer (CustomerKey),
    OrderNumber    VARCHAR(10)    NOT NULL,
    OrderLine      TINYINT        NOT NULL,
    Quantity       INT            NOT NULL,
    UnitPrice      DECIMAL(10, 2) NOT NULL,
    DiscountAmount DECIMAL(10, 2) NOT NULL CONSTRAINT DF_Sales_DiscountAmount DEFAULT (0),
    CostAmount     DECIMAL(12, 2) NOT NULL,
    SalesAmount    AS (Quantity * UnitPrice - DiscountAmount) PERSISTED,
    CONSTRAINT UQ_Sales_Order UNIQUE (OrderNumber, OrderLine)
);
GO

IF OBJECT_ID(N'fact.Sales', N'U') IS NOT NULL
   AND NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_Sales_DateKey' AND object_id = OBJECT_ID(N'fact.Sales'))
BEGIN
    CREATE INDEX IX_Sales_DateKey     ON fact.Sales (DateKey);
    CREATE INDEX IX_Sales_StoreKey    ON fact.Sales (StoreKey);
    CREATE INDEX IX_Sales_ProductKey  ON fact.Sales (ProductKey);
    CREATE INDEX IX_Sales_CustomerKey ON fact.Sales (CustomerKey);
END
GO

-- Periodic snapshot fact: stock level per store and product at each month end.
IF OBJECT_ID(N'fact.InventorySnapshot', N'U') IS NULL
CREATE TABLE fact.InventorySnapshot (
    DateKey        INT NOT NULL CONSTRAINT FK_InventorySnapshot_Date    REFERENCES dim.[Date] (DateKey),
    StoreKey       INT NOT NULL CONSTRAINT FK_InventorySnapshot_Store   REFERENCES dim.Store (StoreKey),
    ProductKey     INT NOT NULL CONSTRAINT FK_InventorySnapshot_Product REFERENCES dim.Product (ProductKey),
    QuantityOnHand INT NOT NULL,
    CONSTRAINT PK_InventorySnapshot PRIMARY KEY (DateKey, StoreKey, ProductKey)
);
GO
