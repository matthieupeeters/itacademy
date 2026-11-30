"""Unit tests for the pure functions of exporter/export.py (spec 001 and 003). No SQL Server needed."""

import sqlite3
import tempfile
import unittest
from pathlib import Path

from support import column, export, star_schema_tables, table


class SqliteTypeTest(unittest.TestCase):
    def test_types_with_length(self):
        self.assertEqual(export.sqlite_type("varchar", 50, 0, 0), "VARCHAR(50)")
        self.assertEqual(export.sqlite_type("varbinary", -1, 0, 0), "VARBINARY(MAX)")

    def test_unicode_length_is_in_characters(self):
        self.assertEqual(export.sqlite_type("nvarchar", 100, 0, 0), "NVARCHAR(50)")
        self.assertEqual(export.sqlite_type("nchar", -1, 0, 0), "NCHAR(MAX)")

    def test_precision_and_scale(self):
        self.assertEqual(export.sqlite_type("decimal", 9, 10, 2), "DECIMAL(10,2)")
        self.assertEqual(export.sqlite_type("datetime2", 8, 27, 7), "DATETIME2(7)")

    def test_other_types_keep_their_name(self):
        self.assertEqual(export.sqlite_type("int", 4, 10, 0), "INT")
        self.assertEqual(export.sqlite_type("date", 3, 10, 0), "DATE")

    def test_numeric_types_get_numeric_affinity(self):
        # Measures are discovered by type name (meta_measure), so these must contain INT/DEC/NUM/...
        db = sqlite3.connect(":memory:")
        for type_name, args, affinity in [("int", (4, 10, 0), "integer"), ("decimal", (9, 10, 2), "real"),
                                          ("money", (8, 19, 4), "real"), ("float", (8, 53, 0), "real"),
                                          ("nvarchar", (20, 0, 0), "text")]:
            declared = export.sqlite_type(type_name, *args)
            value = "1.5" if affinity == "real" else ("1" if affinity == "integer" else "x")
            db.execute(f"CREATE TABLE t (c {declared})")
            db.execute("INSERT INTO t VALUES (?)", (value,))
            self.assertEqual(db.execute("SELECT typeof(c) FROM t").fetchone()[0], affinity, declared)
            db.execute("DROP TABLE t")


class CreateTableSqlTest(unittest.TestCase):
    def test_columns_keys_and_foreign_keys(self):
        tables, _ = star_schema_tables()
        sql = export.create_table_sql(tables[3], tables)
        self.assertEqual(sql, 'CREATE TABLE "fact_Sales" (\n'
                              '  "SalesID" INT NOT NULL,\n'
                              '  "DateKey" INT NOT NULL,\n'
                              '  "ProductKey" INT NOT NULL,\n'
                              '  "Quantity" INT NOT NULL,\n'
                              '  "Amount" DECIMAL(10,2) NOT NULL,\n'
                              '  PRIMARY KEY ("SalesID"),\n'
                              '  FOREIGN KEY ("DateKey") REFERENCES "dim_Date" ("DateKey"),\n'
                              '  FOREIGN KEY ("ProductKey") REFERENCES "dim_Product" ("ProductKey")\n'
                              ')')

    def test_foreign_keys_to_tables_not_exported_are_left_out(self):
        tables, _ = star_schema_tables()
        sql = export.create_table_sql(tables[3], [t for t in tables if t["name"] != "Date"])
        self.assertNotIn("dim_Date", sql)
        self.assertIn('REFERENCES "dim_Product"', sql)

    def test_nullable_composite_and_unique_keys(self):
        t = table(1, "dbo", "Line", [column("OrderID"), column("Line"), column("Code", "VARCHAR(5)", nullable=True)],
                  primary_key=["OrderID", "Line"], unique_keys=[["Code"]])
        sql = export.create_table_sql(t, [t])
        self.assertIn('"Code" VARCHAR(5),', sql)
        self.assertIn('PRIMARY KEY ("OrderID", "Line")', sql)
        self.assertIn('UNIQUE ("Code")', sql)
        sqlite3.connect(":memory:").execute(sql)  # valid SQLite

    def test_names_are_quoted(self):
        t = table(1, "dbo", 'odd "name"', [column('a "b"'), column("with space")])
        sql = export.create_table_sql(t, [t])
        db = sqlite3.connect(":memory:")
        db.execute(sql)
        self.assertEqual([r[1] for r in db.execute("""PRAGMA table_info('odd "name"')""")], ['a "b"', "with space"])


class PrefixTableNamesTest(unittest.TestCase):
    def test_prefixes_table_and_references(self):
        tables, _ = star_schema_tables()
        sql = export.create_table_sql(tables[3], tables)
        prefixed = export.prefix_table_names(sql, ["dim_Date", "dim_Product", "fact_Sales"], "M.")
        self.assertTrue(prefixed.startswith('CREATE TABLE "M.fact_Sales" ('))
        self.assertIn('REFERENCES "M.dim_Date" ("DateKey")', prefixed)
        self.assertIn('REFERENCES "M.dim_Product" ("ProductKey")', prefixed)
        self.assertIn('"DateKey" INT NOT NULL', prefixed)  # column names untouched

    def test_names_with_quotes(self):
        sql = 'CREATE TABLE "a""b" (\n  "x" INT,\n  FOREIGN KEY ("x") REFERENCES "c""d" ("y")\n)'
        prefixed = export.prefix_table_names(sql, ['a"b', 'c"d'], "M.")
        self.assertEqual(prefixed, 'CREATE TABLE "M.a""b" (\n  "x" INT,\n  FOREIGN KEY ("x") REFERENCES "M.c""d" ("y")\n)')

    def test_unknown_names_are_left_alone(self):
        sql = 'CREATE TABLE "t" (\n  "x" INT,\n  FOREIGN KEY ("x") REFERENCES "other" ("y")\n)'
        self.assertIn('REFERENCES "other"', export.prefix_table_names(sql, ["t"], "M."))


class LabelTest(unittest.TestCase):
    def test_default_label(self):
        self.assertEqual(export.default_label("SalesDW"), "SalesDW")
        self.assertEqual(export.default_label("Sales DW (2024)"), "Sales_DW_2024")
        self.assertEqual(export.default_label("x" * 50), "x" * 40)

    def test_default_label_falls_back_to_export(self):
        for database in ["2024data", "___", "-", ""]:
            self.assertEqual(export.default_label(database), "export", database)

    def test_check_label(self):
        for label in ["A", "SalesDW", "my-model_2", "a" * 40]:
            self.assertEqual(export.check_label(label), label)
        for label in ["", None, "1abc", "_x", "a.b", "a b", "a" * 41, "x;DROP"]:
            with self.assertRaises(export.UserError, msg=label):
                export.check_label(label)


class ParseTableIdsTest(unittest.TestCase):
    def test_valid(self):
        self.assertEqual(export.parse_table_ids('["581577110", "613577224"]'), [581577110, 613577224])
        self.assertEqual(export.parse_table_ids("[1]"), [1])

    def test_nothing_selected(self):
        for value in ["", "  ", "[]"]:
            with self.assertRaisesRegex(export.UserError, "at least one table"):
                export.parse_table_ids(value)

    def test_invalid(self):
        for value in ["not json", '["abc"]', "[null]", "5"]:
            with self.assertRaisesRegex(export.UserError, "Invalid table selection"):
                export.parse_table_ids(value)


class FileNameTest(unittest.TestCase):
    def test_safe_file_name(self):
        self.assertEqual(export.safe_file_name("SalesDW"), "SalesDW")
        self.assertEqual(export.safe_file_name("../../etc/passwd"), "etc_passwd")
        self.assertEqual(export.safe_file_name("a b\\c:d"), "a_b_c_d")
        self.assertEqual(export.safe_file_name(".."), "export")

    def test_reserve_file_name_is_unique(self):
        with tempfile.TemporaryDirectory() as d:
            out = Path(d) / "new"
            names = []
            for _ in range(3):
                target, partial = export.reserve_file_name(out, "db")
                self.assertTrue(partial.exists())
                self.assertFalse(target.exists())
                self.assertEqual(partial.name, target.name + ".partial")
                names.append(target.name)
            self.assertEqual(len(set(names)), 3)
            self.assertRegex(names[0], r"^db_\d{8}_\d{6}\.sqlite$")

    def test_reserve_file_name_skips_existing_files(self):
        with tempfile.TemporaryDirectory() as d:
            target, partial = export.reserve_file_name(Path(d), "db")
            partial.replace(target)
            second, _ = export.reserve_file_name(Path(d), "db")
            self.assertNotEqual(second, target)


class QuotingTest(unittest.TestCase):
    def test_sqlite_identifier(self):
        self.assertEqual(export.q('a"b'), '"a""b"')

    def test_sqlserver_identifier(self):
        self.assertEqual(export.bracket("a]b"), "[a]]b]")


class ErrorTest(unittest.TestCase):
    def test_describe_error(self):
        self.assertEqual(export.describe_error(ValueError("bad")), "ValueError: bad")


if __name__ == "__main__":
    unittest.main()
