"""Schema discovery views meta_fact_table, meta_dimension, meta_attribute and meta_measure
(migrations 0004 and 0005, spec 002), on the demo schema and on extra test tables."""

import sqlite3
import tempfile
import unittest
from pathlib import Path

from support import create_explorer_db


class DiscoveryTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.db_path = create_explorer_db(Path(cls.tmp.name) / "explorer.db")

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def setUp(self):
        # Every test gets its own copy, so the extra tables it creates don't leak into other tests.
        self.db = sqlite3.connect(":memory:")
        source = sqlite3.connect(self.db_path)
        source.backup(self.db)
        source.close()

    def tearDown(self):
        self.db.close()

    def rows(self, sql, *params):
        return self.db.execute(sql, params).fetchall()

    def test_demo_fact_table(self):
        self.assertEqual(self.rows("SELECT fact_table FROM meta_fact_table"), [("fact_sales",)])

    def test_demo_dimensions(self):
        self.assertEqual(
            self.rows("SELECT dim_ord, fk_column, dim_table, dim_key, role FROM meta_dimension "
                      "WHERE fact_table = 'fact_sales' ORDER BY dim_ord"),
            [(1, "date_key", "dim_date", "date_key", "date"),
             (2, "product_key", "dim_product", "product_key", "product"),
             (3, "store_key", "dim_store", "store_key", "store"),
             (4, "customer_key", "dim_customer", "customer_key", "customer")])

    def test_demo_attributes(self):
        attrs = self.rows("SELECT attr_key, attr_column, label FROM meta_attribute WHERE fact_table = 'fact_sales' "
                          "ORDER BY CAST(substr(attr_key, 2) AS INTEGER)")
        self.assertEqual(attrs[0], ("a1", "full_date", "date · full_date"))
        self.assertEqual(attrs[10], ("a11", "category", "product · category"))  # used in AGENTS.md examples
        self.assertEqual([a[0] for a in attrs], [f"a{i}" for i in range(1, len(attrs) + 1)])
        self.assertNotIn("date_key", [a[1] for a in attrs])

    def test_demo_measures(self):
        measures = self.rows("SELECT measure_key, label, expr FROM meta_measure WHERE fact_table = 'fact_sales' ORDER BY ord")
        self.assertEqual(measures[0], ("count", "Row count", "COUNT(*)"))
        self.assertEqual(measures[1], ("sum:quantity", "Sum of quantity", 'SUM(f."quantity")'))
        keys = [m[0] for m in measures]
        for name in ["quantity", "unit_price", "discount_pct", "sales_amount", "cost_amount", "profit"]:
            for agg in ["sum", "avg", "min", "max"]:
                self.assertIn(f"{agg}:{name}", keys)
        self.assertEqual(len(keys), 1 + 6 * 4)  # no keys, no primary key

    def test_measure_expressions_run(self):
        for (expr,) in self.rows("SELECT expr FROM meta_measure WHERE fact_table = 'fact_sales'"):
            self.db.execute(f"SELECT {expr} FROM fact_sales f").fetchone()

    def test_pascal_case_roles(self):
        self.db.executescript("""
            CREATE TABLE "M.Date" (DateKey INT PRIMARY KEY, Year INT);
            CREATE TABLE "M.Customer" (CustomerID INT PRIMARY KEY, Name TEXT);
            CREATE TABLE "M.Product" (ProductId INT PRIMARY KEY, Name TEXT);
            CREATE TABLE "M.Store" (STOREID INT PRIMARY KEY, Name TEXT);
            CREATE TABLE "M.Sales" (DateKey INT REFERENCES "M.Date", CustomerID INT REFERENCES "M.Customer",
                                    ProductId INT REFERENCES "M.Product", STOREID INT REFERENCES "M.Store",
                                    Amount DECIMAL(10,2));
        """)
        self.assertEqual(
            self.rows("SELECT role, dim_key FROM meta_dimension WHERE fact_table = 'M.Sales' ORDER BY dim_ord"),
            [("Date", "DateKey"), ("Customer", "CustomerID"), ("Product", "ProductId"),
             ("STOREID", "STOREID")])  # no lowercase letter before ID: kept as is

    def test_dimension_tables_are_not_facts(self):
        # A snowflaked dimension has foreign keys, but is referenced, so it isn't a fact table.
        self.db.executescript("""
            CREATE TABLE region (region_id INT PRIMARY KEY, name TEXT);
            CREATE TABLE shop (shop_id INT PRIMARY KEY, name TEXT, region_id INT REFERENCES region);
            CREATE TABLE visits (shop_id INT REFERENCES shop, n INT);
        """)
        facts = [r[0] for r in self.rows("SELECT fact_table FROM meta_fact_table ORDER BY 1")]
        self.assertEqual(facts, ["fact_sales", "visits"])

    def test_two_roles_for_one_dimension(self):
        self.db.executescript("""
            CREATE TABLE fact_shipment (
                order_date_key INT REFERENCES dim_date(date_key),
                ship_date_key  INT REFERENCES dim_date(date_key),
                weight REAL);
        """)
        self.assertEqual(
            self.rows("SELECT dim_ord, role, dim_table FROM meta_dimension WHERE fact_table = 'fact_shipment'"),
            [(1, "order_date", "dim_date"), (2, "ship_date", "dim_date")])
        attrs = self.rows("SELECT DISTINCT dim_ord FROM meta_attribute WHERE fact_table = 'fact_shipment'")
        self.assertEqual(sorted(attrs), [(1,), (2,)])

    def test_foreign_key_without_column_uses_primary_key(self):
        self.db.executescript("CREATE TABLE fact_x (store INT REFERENCES dim_store, v INT);")
        self.assertEqual(self.rows("SELECT dim_key, role FROM meta_dimension WHERE fact_table = 'fact_x'"),
                         [("store_key", "store")])

    def test_composite_foreign_keys_are_not_dimensions(self):
        self.db.executescript("""
            CREATE TABLE dim_pair (a INT, b INT, label TEXT, PRIMARY KEY (a, b));
            CREATE TABLE fact_pair (a INT, b INT, d INT REFERENCES dim_date, v INT,
                                    FOREIGN KEY (a, b) REFERENCES dim_pair (a, b));
        """)
        self.assertEqual(self.rows("SELECT fk_column FROM meta_dimension WHERE fact_table = 'fact_pair'"), [("d",)])

    def test_odd_column_names(self):
        self.db.executescript("""
            CREATE TABLE "dim odd" ("the key" INT PRIMARY KEY, "a ""quoted"" name" TEXT);
            CREATE TABLE "fact odd" ("the key" INT REFERENCES "dim odd", "unit price" REAL, note TEXT);
        """)
        self.assertEqual(self.rows("SELECT attr_column FROM meta_attribute WHERE fact_table = 'fact odd'"),
                         [('a "quoted" name',)])
        measures = self.rows("SELECT measure_key, expr FROM meta_measure WHERE fact_table = 'fact odd' ORDER BY ord")
        self.assertEqual(measures[1], ("sum:unit price", 'SUM(f."unit price")'))
        self.assertNotIn("sum:note", [m[0] for m in measures])  # text isn't a measure
        for _, expr in measures:
            self.db.execute(f'SELECT {expr} FROM "fact odd" f').fetchone()


if __name__ == "__main__":
    unittest.main()
