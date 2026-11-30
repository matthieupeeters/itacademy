"""The pages, served by a private SQLPage instance (see support.SQLPageServer): the explorer
(spec 002), models in the explorer (spec 003) and the parts of the export pages that don't
need SQL Server (spec 001). Tests that do need SQL Server are in test_sqlserver.py."""

import csv
import html
import io
import re
import unittest

from support import SQLPageServer, create_export_file, export, sqlpage_skip_reason, star_schema_tables

server: SQLPageServer | None = None


def setUpModule():
    global server
    if reason := sqlpage_skip_reason():
        raise unittest.SkipTest(reason)
    server = SQLPageServer().start()


def tearDownModule():
    if server:
        server.stop()


def page_path(fact: str) -> str:
    return f"/dynamic/{fact.encode().hex().upper()}.sql"


def read_csv(text: str) -> list[dict]:
    return list(csv.DictReader(io.StringIO(text)))


class ExplorerTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        server.request("/")  # generates the explorer page of fact_sales

    def csv(self, fact="fact_sales", params=()):
        response = server.request(page_path(fact), [("format", "csv"), *params])
        self.assertEqual(response.status, 200, response.text)
        self.assertTrue(response.headers["content-type"].startswith("text/csv"))
        return read_csv(response.text)

    def test_home_page(self):
        response = server.request("/")
        self.assertEqual(response.status, 200)
        self.assertIn("fact_sales", response.text)
        self.assertIn("date → dim_date", html.unescape(response.text))
        self.assertIn('name="x"', response.text)
        self.assertIn('name="a11[]"', response.text)  # product category filter
        self.assertIn("Export from SQL Server", response.text)  # menu
        self.assertNotIn("error", response.text.lower().replace("model_error", ""))

    def test_generated_page_is_stored_once(self):
        query = "SELECT contents, last_modified FROM sqlpage_files WHERE path = ?", (page_path("fact_sales")[1:],)
        server.request("/")
        first = server.query(*query)
        self.assertEqual(len(first), 1)
        server.request("/")
        self.assertEqual(server.query(*query), first)

    def test_unknown_fact_falls_back_to_the_first(self):
        response = server.request("/", {"fact": "no_such_table"})
        self.assertEqual(response.status, 200)
        self.assertIn('value="fact_sales" selected', html.unescape(response.text).replace('selected="selected"', "selected"))

    def test_csv_matches_the_data(self):
        rows = self.csv(params=[("x", "a11"), ("series", "none"), ("measure", "sum:sales_amount")])
        expected = server.query("""SELECT p.category, round(SUM(f.sales_amount), 2) FROM fact_sales f
                                   JOIN dim_product p USING (product_key) GROUP BY p.category""")
        self.assertEqual({r["x"]: float(r["y"]) for r in rows}, {c: y for c, y in expected})
        self.assertEqual({r["series"] for r in rows}, {""})  # no "null" text in the CSV

    def test_csv_with_series(self):
        rows = self.csv(params=[("x", "a11"), ("series", "a12"), ("measure", "count")])
        expected = server.query("""SELECT p.category, p.subcategory, COUNT(*) FROM fact_sales f
                                   JOIN dim_product p USING (product_key) GROUP BY 1, 2""")
        self.assertEqual({(r["x"], r["series"]): float(r["y"]) for r in rows}, {(c, s): n for c, s, n in expected})

    def test_default_selection(self):
        rows = self.csv()
        self.assertEqual(list(rows[0]), ["x", "series", "y"])
        # x: the date attribute with the most distinct values, at most 12 (month or month_name).
        months = server.query("SELECT COUNT(DISTINCT month) FROM dim_date")[0][0]
        self.assertEqual(len({r["x"] for r in rows}), months)
        # measure: the first sum, of quantity
        total = server.query("SELECT SUM(quantity) FROM fact_sales")[0][0]
        self.assertAlmostEqual(sum(float(r["y"]) for r in rows), total)

    def test_filters(self):
        params = [("x", "a11"), ("series", "none"), ("measure", "count")]
        rows = self.csv(params=[*params, ("a11[]", "Home"), ("a11[]", "Apparel")])
        expected = server.query("""SELECT p.category, COUNT(*) FROM fact_sales f JOIN dim_product p USING (product_key)
                                   WHERE p.category IN ('Home', 'Apparel') GROUP BY 1""")
        self.assertEqual({r["x"]: float(r["y"]) for r in rows}, {c: n for c, n in expected})

    def test_filters_on_two_dimensions(self):
        store = server.query("SELECT store_name FROM dim_store ORDER BY store_key LIMIT 1")[0][0]
        store_key = server.query("SELECT attr_key FROM meta_attribute WHERE fact_table = 'fact_sales' "
                                 "AND attr_column = 'store_name'")[0][0]
        rows = self.csv(params=[("x", "a11"), ("series", "none"), ("measure", "count"),
                                ("a11[]", "Home"), (f"{store_key}[]", store)])
        expected = server.query("""SELECT COUNT(*) FROM fact_sales f JOIN dim_product p USING (product_key)
                                   JOIN dim_store s USING (store_key) WHERE p.category = 'Home' AND s.store_name = ?""",
                                (store,))[0][0]
        self.assertEqual([(r["x"], float(r["y"])) for r in rows], [("Home", expected)])

    def test_invalid_parameters_are_ignored(self):
        params = {"x": "a11", "series": "none", "measure": "count"}
        unfiltered = self.csv(params=params.items())
        for name, value in [("a11", "Home"), ("a11", "{}"), ("measure", "sum:nope"), ("chart", "<script>")]:
            with self.subTest(**{name: value}):
                rows = self.csv(params={**params, name: value}.items())
                if name == "measure":  # falls back to the default measure, the first sum
                    self.assertEqual([r["x"] for r in rows], [r["x"] for r in unfiltered])
                else:
                    self.assertEqual(rows, unfiltered)

    def test_unavailable_members_are_italic(self):
        response = server.request("/", [("fact", "fact_sales"), ("a11[]", "Home")])
        style = re.search(r"<style>(.*?)</style>", response.text, re.S)
        self.assertIsNotNone(style)
        # Products outside the Home category have no facts under the category filter.
        other = server.query("SELECT product_name FROM dim_product WHERE category <> 'Home' LIMIT 1")[0][0]
        home = server.query("SELECT product_name FROM dim_product WHERE category = 'Home' LIMIT 1")[0][0]
        self.assertIn(f'select[name="a10[]"] option[value="{other}"]', html.unescape(style.group(1)))
        self.assertNotIn(f'option[value="{home}"]', html.unescape(style.group(1)))

    def test_no_style_without_filters(self):
        self.assertNotIn("<style>", server.request("/").text)

    def test_download_link(self):
        response = server.request("/", [("fact", "fact_sales"), ("x", "a11"), ("a11[]", "Home")])
        link = re.search(r'href="([^"]*format[^"]*)"', response.text)
        self.assertIsNotNone(link, "Download CSV link")
        url = html.unescape(link.group(1))
        self.assertIn(page_path("fact_sales").lstrip("/"), url)
        rows = read_csv(server.request("/" + url.lstrip("/")).text)
        self.assertEqual({r["x"] for r in rows}, {"Home"})

    def test_all_chart_types(self):
        for chart in ["line", "area", "column", "bar", "pie", "heatmap"]:
            with self.subTest(chart=chart):
                response = server.request("/", {"fact": "fact_sales", "chart": chart, "stacked": "1"})
                self.assertEqual(response.status, 200)
                self.assertIn(f'value="{chart}" selected', response.text.replace('selected="selected"', "selected"))


class ModelPagesTest(unittest.TestCase):
    """A model loaded into the server's database (as export/run.sql does via the exporter)."""

    def setUp(self):
        tables, rows = star_schema_tables()
        self.export_file = create_export_file(server.exports / "Test_20240101_000000.sqlite", tables, rows)
        export.load_into_explorer(server.db_path, "Test", "TestDB", self.export_file)

    def tearDown(self):
        if server.query("SELECT 1 FROM export_model WHERE label = 'Test'"):
            export.unload_model(server.db_path, "Test")
        self.export_file.unlink(missing_ok=True)

    def test_model_in_the_explorer(self):
        response = server.request("/", {"fact": "Test.fact_Sales"})
        self.assertEqual(response.status, 200)
        text = html.unescape(response.text)
        self.assertIn("Date → Test.dim_Date", text)
        self.assertIn("Product → Test.dim_Product", text)
        rows = read_csv(server.request(page_path("Test.fact_Sales"),
                                       [("format", "csv"), ("x", "a1"), ("series", "none"), ("measure", "sum:Amount")]).text)
        self.assertEqual({r["x"]: float(r["y"]) for r in rows}, {"2024": 1450.5, "2025": 590.0})

    def test_models_listed_on_export_page(self):
        response = server.request("/export/")
        self.assertEqual(response.status, 200)
        text = html.unescape(response.text)
        self.assertIn("Models in the explorer", text)
        self.assertIn("/?fact=Test.fact_Sales", text)
        self.assertIn("TestDB", text)
        self.assertIn("Remove from explorer", text)

    def test_unload_page(self):
        server.request("/", {"fact": "Test.fact_Sales"})
        response = server.request("/export/unload.sql", data={"label": "Test"}, follow=False)
        self.assertEqual(response.status, 302)
        self.assertEqual(server.query("SELECT name FROM sqlite_master WHERE name LIKE 'Test.%'"), [])
        self.assertEqual(server.query("SELECT path FROM sqlpage_files WHERE path = ?", (page_path("Test.fact_Sales")[1:],)), [])
        self.assertTrue(self.export_file.exists())
        self.assertNotIn("Test.fact_Sales", server.request("/").text)

    def test_unload_refuses_other_origins(self):
        response = server.request("/export/unload.sql", data={"label": "Test"}, follow=False,
                                  headers={"Origin": "http://evil.example"})
        self.assertEqual(response.status, 302)
        self.assertEqual(response.headers["location"], "/export/index.sql")
        self.assertEqual(server.query("SELECT label FROM export_model"), [("Test",)])

    def test_unload_accepts_own_origin(self):
        response = server.request("/export/unload.sql", data={"label": "Test"}, follow=False,
                                  headers={"Origin": server.base_url})
        self.assertEqual(response.status, 302)
        self.assertEqual(server.query("SELECT label FROM export_model"), [])


class ExportPagesTest(unittest.TestCase):
    """Export page behaviour that doesn't reach SQL Server."""

    def test_unload_unknown_model(self):
        response = server.request("/export/unload.sql", data={"label": "Nope"})
        self.assertEqual(response.status, 200)
        self.assertIn("Could not remove the model", response.text)
        self.assertIn("no model named", html.unescape(response.text))

    def test_run_without_tables(self):
        response = server.request("/export/run.sql", data={"db": "SalesDW"})
        self.assertIn("Export failed", response.text)
        self.assertIn("Select at least one table", response.text)
        self.assertEqual(list(server.exports.glob("SalesDW*")), [])

    def test_run_with_invalid_label(self):
        response = server.request("/export/run.sql", data={"db": "SalesDW", "label": "bad name", "explore": "on",
                                                           "tables[]": "1"})
        self.assertIn("Export failed", response.text)
        self.assertIn("starts with a letter", response.text)

    def test_run_refuses_other_origins(self):
        response = server.request("/export/run.sql", data={"db": "SalesDW", "tables[]": "1"}, follow=False,
                                  headers={"Origin": "http://evil.example"})
        self.assertEqual(response.status, 302)
        self.assertEqual(response.headers["location"], "/export/index.sql")

    def test_pages_without_parameters_redirect(self):
        for path, data in [("/export/database.sql", None), ("/export/run.sql", {}), ("/export/unload.sql", {})]:
            with self.subTest(path=path):
                response = server.request(path, data=data, follow=False)
                self.assertEqual(response.status, 302)
                self.assertEqual(response.headers["location"], "index.sql")

    def test_sqlpage_folder_is_not_served(self):
        for path in ["/sqlpage/sqlpage.db", "/sqlpage/sqlpage.json", "/sqlpage/explorer.sql.tpl"]:
            with self.subTest(path=path):
                self.assertIn(server.request(path).status, (403, 404))


if __name__ == "__main__":
    unittest.main()
