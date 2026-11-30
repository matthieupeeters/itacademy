-- Dimension tables for the SalesDW star schema.
-- Product and Store are lightly snowflaked (ProductCategory, Region) so that
-- exports have foreign-key chains to follow.

USE SalesDW;
SET QUOTED_IDENTIFIER ON;  -- classic sqlcmd defaults to OFF; SQL Server requires ON for persisted computed columns
GO

IF SCHEMA_ID(N'dim') IS NULL
    EXEC (N'CREATE SCHEMA dim');
GO

IF OBJECT_ID(N'dim.[Date]', N'U') IS NULL
CREATE TABLE dim.[Date] (
    DateKey         INT          NOT NULL CONSTRAINT PK_Date PRIMARY KEY,  -- yyyymmdd
    FullDate        DATE         NOT NULL CONSTRAINT UQ_Date_FullDate UNIQUE,
    CalendarYear    SMALLINT     NOT NULL,
    CalendarQuarter TINYINT      NOT NULL,
    CalendarMonth   TINYINT      NOT NULL,
    MonthName       NVARCHAR(10) NOT NULL,
    DayOfMonth      TINYINT      NOT NULL,
    DayOfWeek       TINYINT      NOT NULL,  -- 1 = Monday
    DayName         NVARCHAR(10) NOT NULL,
    IsWeekend       BIT          NOT NULL
);
GO

IF OBJECT_ID(N'dim.Region', N'U') IS NULL
CREATE TABLE dim.Region (
    RegionKey  INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_Region PRIMARY KEY,
    RegionName NVARCHAR(50) NOT NULL,
    Country    NVARCHAR(50) NOT NULL
);
GO

IF OBJECT_ID(N'dim.Store', N'U') IS NULL
CREATE TABLE dim.Store (
    StoreKey   INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_Store PRIMARY KEY,
    StoreCode  VARCHAR(10)   NOT NULL CONSTRAINT UQ_Store_StoreCode UNIQUE,
    StoreName  NVARCHAR(100) NOT NULL,
    City       NVARCHAR(50)  NOT NULL,
    RegionKey  INT           NOT NULL CONSTRAINT FK_Store_Region REFERENCES dim.Region (RegionKey),
    OpenedDate DATE          NOT NULL
);
GO

IF OBJECT_ID(N'dim.ProductCategory', N'U') IS NULL
CREATE TABLE dim.ProductCategory (
    ProductCategoryKey INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_ProductCategory PRIMARY KEY,
    CategoryName       NVARCHAR(50) NOT NULL CONSTRAINT UQ_ProductCategory_CategoryName UNIQUE
);
GO

IF OBJECT_ID(N'dim.Product', N'U') IS NULL
CREATE TABLE dim.Product (
    ProductKey         INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_Product PRIMARY KEY,
    ProductCode        VARCHAR(20)   NOT NULL CONSTRAINT UQ_Product_ProductCode UNIQUE,
    ProductName        NVARCHAR(100) NOT NULL,
    ProductCategoryKey INT           NOT NULL CONSTRAINT FK_Product_ProductCategory REFERENCES dim.ProductCategory (ProductCategoryKey),
    UnitPrice          DECIMAL(10, 2) NOT NULL,
    UnitCost           DECIMAL(10, 2) NOT NULL,
    IsDiscontinued     BIT           NOT NULL CONSTRAINT DF_Product_IsDiscontinued DEFAULT (0)
);
GO

-- Contains personal data (names, email, phone, birth date) on purpose,
-- so masking/anonymization can be tested.
IF OBJECT_ID(N'dim.Customer', N'U') IS NULL
CREATE TABLE dim.Customer (
    CustomerKey  INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_Customer PRIMARY KEY,
    CustomerCode VARCHAR(10)   NOT NULL CONSTRAINT UQ_Customer_CustomerCode UNIQUE,
    FirstName    NVARCHAR(50)  NOT NULL,
    LastName     NVARCHAR(50)  NOT NULL,
    Email        NVARCHAR(100) NOT NULL,
    Phone        VARCHAR(20)   NULL,
    BirthDate    DATE          NOT NULL,
    RegionKey    INT           NOT NULL CONSTRAINT FK_Customer_Region REFERENCES dim.Region (RegionKey),
    LoyaltyTier  VARCHAR(10)   NOT NULL,
    CreatedAt    DATETIME2(0)  NOT NULL
);
GO
