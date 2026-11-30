# SQL Server for development

To develop and test the export you need a SQL Server instance with realistic data. The scripts in [`migrations/`](migrations/) create a sample data warehouse called **SalesDW** for a fictional coffee chain, with a fact/dimension (star) schema and example data.

## 1. Install SQL Server

### Option A: Docker (recommended)

1. Install a container runtime: [Docker Desktop](https://www.docker.com/products/docker-desktop/) or [Rancher Desktop](https://rancherdesktop.io/) (choose the *dockerd (moby)* engine). On Windows, both need WSL 2.
2. Start SQL Server 2022 Developer Edition (free for development):

   ```bash
   docker run -d --name sqlserver \
     -e "ACCEPT_EULA=Y" \
     -e "MSSQL_SA_PASSWORD=Dev_Passw0rd_2026" \
     -e "MSSQL_PID=Developer" \
     -p 1433:1433 \
     -v sqlserver-data:/var/opt/mssql \
     mcr.microsoft.com/mssql/server:2022-latest
   ```

   In PowerShell, use a backtick (`` ` ``) instead of `\` for line continuation, or put everything on one line.

3. Wait about 20 seconds, then check that it started:

   ```bash
   docker logs sqlserver | grep "ready for client connections"
   ```

> The `sa` password must be at least 8 characters and include three of: uppercase, lowercase, digits, symbols. `Dev_Passw0rd_2026` is for **local development only**.
>
> On Apple Silicon Macs the image runs under emulation. Enable "Use Rosetta for x86/amd64 emulation" in Docker Desktop.

Useful commands:

| What                                | Command                                                       |
| ----------------------------------- | ------------------------------------------------------------- |
| Stop / start                        | `docker stop sqlserver` / `docker start sqlserver`            |
| Remove everything (data included)   | `docker rm -f sqlserver && docker volume rm sqlserver-data`   |

### Option B: Native install on Windows

1. Download **SQL Server 2022 Developer** from the [SQL Server downloads page](https://www.microsoft.com/en-us/sql-server/sql-server-downloads) and run the installer.
2. Choose **Custom** and, under *Database Engine Configuration*, select **Mixed Mode** authentication and set the `sa` password to `Dev_Passw0rd_2026`. You can also keep Windows authentication and replace `-U sa -P ...` in the commands below with `-E`.
3. Make sure TCP/IP is enabled on port 1433 (*SQL Server Configuration Manager → SQL Server Network Configuration → Protocols*), then restart the service.

## 2. Install sqlcmd

You need `sqlcmd` to run the migration scripts. Use either:

- **go-sqlcmd** (modern, cross-platform): `winget install sqlcmd` on Windows, `brew install sqlcmd` on macOS, or see the [install docs](https://learn.microsoft.com/sql/tools/sqlcmd/go-sqlcmd-utility).
- The classic **ODBC sqlcmd**, which comes with SQL Server and SSMS.

To browse the data, use [SSMS](https://learn.microsoft.com/sql/ssms/download-sql-server-management-studio-ssms) (Windows) or the [MSSQL extension for VS Code](https://marketplace.visualstudio.com/items?itemName=ms-mssql.mssql).

## 3. Create and fill the database

Run the scripts in order from the repository root. The flags mean: `-C` trusts the container's self-signed certificate, `-b` stops on the first error, and `-f 65001` reads the files as UTF-8 so names like *Zoë* and *Köln* load correctly.

Bash (Git Bash, macOS, Linux):

```bash
for f in sqlserver/migrations/*.sql; do
  echo "Running $f"
  sqlcmd -S localhost,1433 -U sa -P "Dev_Passw0rd_2026" -C -b -f 65001 -i "$f" || break
done
```

PowerShell:

```powershell
.\sqlserver\run-migrations.ps1
```

The script uses the local development defaults. Pass `-Server 'host,port'`, `-User` and `-Password` (or set `$env:SQLCMDPASSWORD`) for another server, or `-WindowsAuth` for Windows authentication. Run `Get-Help .\sqlserver\run-migrations.ps1` for details.

All scripts can be run again safely. Tables are only created when they don't exist yet, and they're only filled when they're empty. To start completely fresh, drop the database first:

```bash
sqlcmd -S localhost,1433 -U sa -P "Dev_Passw0rd_2026" -C -Q "DROP DATABASE IF EXISTS SalesDW"
```

## 4. Verify

```bash
sqlcmd -S localhost,1433 -U sa -P "Dev_Passw0rd_2026" -C -d SalesDW -Q "
SELECT s.name + '.' + t.name AS [table], SUM(p.rows) AS [rows]
FROM sys.tables t
JOIN sys.schemas s ON s.schema_id = t.schema_id
JOIN sys.partitions p ON p.object_id = t.object_id AND p.index_id IN (0, 1)
GROUP BY s.name, t.name
ORDER BY 1"
```

Expected row counts:

| Table                    | Rows   |
| ------------------------ | ------ |
| dim.Customer             | 500    |
| dim.Date                 | 731    |
| dim.Product              | 20     |
| dim.ProductCategory      | 5      |
| dim.Region               | 6      |
| dim.Store                | 8      |
| fact.InventorySnapshot   | 3,840  |
| fact.Sales               | 60,000 |

The app connects with `SQLSERVER_URL` in `.env` (see [`.env.example`](../.env.example)):

```
SQLSERVER_URL=mssql://sa:Dev_Passw0rd_2026@localhost:1433
```

## The SalesDW sample schema

```
                    dim.ProductCategory
                            │
                       dim.Product        dim.Date
                            │                │
   dim.Customer ──── fact.Sales ─────────────┤
        │                   │                │
        │              dim.Store ──── fact.InventorySnapshot
        │                   │
        └────────────► dim.Region
```

| Table                    | Type              | Contents                                                                 |
| ------------------------ | ----------------- | ------------------------------------------------------------------------ |
| `dim.Date`               | Dimension         | Every day in 2024–2025, with year, quarter, month, weekday and weekend flag |
| `dim.Region`             | Dimension         | Regions in the Netherlands, Belgium and Germany                           |
| `dim.Store`              | Dimension         | 8 coffee shops, each linked to a region                                   |
| `dim.ProductCategory`    | Dimension         | Coffee, Tea, Bakery, Snacks, Merchandise                                  |
| `dim.Product`            | Dimension         | 20 products with price, cost and a discontinued flag                      |
| `dim.Customer`           | Dimension         | 500 fictional loyalty customers with **personal data** (name, email, phone, birth date) |
| `fact.Sales`             | Transaction fact  | 20,000 orders × 3 lines, with quantity, price, discount, cost and a computed `SalesAmount` |
| `fact.InventorySnapshot` | Periodic snapshot | Stock on hand per store and product at each month end                     |

The data is generated deterministically, so every developer gets the same rows. It also contains edge cases that the exporter should handle:

- **Two schemas** (`dim`, `fact`) and a table called `Date`, which is a reserved word
- **Foreign-key chains** (Sales → Product → ProductCategory, Sales → Store → Region) for exporting related rows (story 006)
- **Filterable columns** such as dates and regions, for row filters (story 005)
- **Sensitive columns** in `dim.Customer`, for masking (story 011)
- **NULLs**: walk-in sales have no `CustomerKey`, and some customers have no phone number
- **Different data types**: `DECIMAL`, `DATE`, `DATETIME2`, `BIT`, `TINYINT`, `BIGINT`, `NVARCHAR` with non-ASCII characters, a persisted computed column and a composite primary key
