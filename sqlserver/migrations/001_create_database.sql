-- Creates the SalesDW sample data warehouse.
-- Safe to run more than once.

IF DB_ID(N'SalesDW') IS NULL
    CREATE DATABASE SalesDW;
GO
