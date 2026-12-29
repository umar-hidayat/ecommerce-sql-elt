# E-Commerce SQL ELT Pipeline & Star Schema (Online Retail II)

An end-to-end **ELT (Extract, Load, Transform)** data pipeline built with **PostgreSQL 16** that transforms 1.06M+ raw, inconsistent e-commerce transactions from the **UCI Online Retail II** dataset into a clean, deduplicated, analytics-ready **Star Schema**.

---

## Architecture & Pipeline Flow

```text
Raw CSV Files (2009–2010 & 2010–2011)
        │
        ▼
[01_raw_load.sql]      → raw_orders       (1,067,371 rows | ingested as TEXT)
        │
        ▼
[01b_raw_audit.sql]    → Data Profiling   (NULLs, mixed date formats, anomalies)
        │
        ▼
[02_staging_clean.sql] → stg_orders       (1,027,016 rows | typed, deduplicated, flagged)
        │
        ▼
[03_star_schema.sql]   → Star Schema      (dim_customers, dim_products, dim_date, fact_sales)
        │
        ▼
[04_analytics.sql]     → BI Layer         (Gross vs Net revenue, MoM growth, top products, cancellation rate, segments)
```

---

## Project Structure

```text
ecommerce-sql-elt/
├── data/
│   ├── retail_2009_2010.csv       # Raw dataset (ignored in Git)
│   └── retail_2010_2011.csv       # Raw dataset (ignored in Git)
├── sql/
│   ├── 01_raw_load.sql            # Extract & Load raw CSVs as TEXT
│   ├── 01b_raw_audit.sql          # Data profiling & quality audit
│   ├── 02_staging_clean.sql       # Date standardization, minute truncation, dedup, flagging
│   ├── 03_star_schema.sql         # Dimensional modeling (Star Schema + FK constraints)
│   └── 04_analytics.sql           # Business intelligence queries
├── .gitattributes                 # Ensures GitHub detects SQL accurately
├── .gitignore
└── README.md
```

---

## Tech Stack

- **Database:** PostgreSQL 16.16
- **CLI / Execution:** `psql` (batch execution via Bash terminal)
- **Dataset:** [UCI Online Retail II](https://archive.ics.uci.edu/dataset/502/online+retail+ii) (Dec 1, 2009 – Dec 9, 2011)

---

## Pipeline Walkthrough

### 1. Raw Data Ingestion (`01_raw_load.sql`)
- Loads both raw CSV files (`retail_2009_2010.csv` and `retail_2010_2011.csv`) into a single staging-landing table (`raw_orders`) using client-side `\copy` with relative paths.
- All columns are intentionally ingested as **`TEXT`** to prevent load failures caused by mixed date formats, blank strings, and inconsistent numeric values in the source files.
- **Result:** `1,067,371` raw rows loaded without schema rejection.

### 2. Data Quality Audit (`01b_raw_audit.sql`)
Before writing transformation logic, `raw_orders` was profiled to quantify missing values, formatting discrepancies, and business anomalies:

| Quality Check | Row Count | Resolution in Staging (`02_staging_clean.sql`) |
| :--- | ---: | :--- |
| Blank/NULL `invoice` or `stock_code` | 0 | Guarded with `WHERE TRIM(...) <> ''` |
| Blank/NULL `description` | 4,382 | Normalized to `NULL`, filled as `'Unknown'` in `dim_products` |
| Blank/NULL `customer_id` | 243,007 | Preserved as `NULL` (tracked as *Guest* checkouts) |
| Date format `/` (`MM/DD/YY HH24:MI`) | 525,461 | Parsed via `TO_TIMESTAMP(..., 'MM/DD/YY HH24:MI')` |
| Date format `.` (`DD.MM.YYYY HH24:MI:SS`) | 541,910 | Parsed via `TO_TIMESTAMP(..., 'DD.MM.YYYY HH24:MI:SS')` |
| Cancelled invoices (`invoice LIKE 'C%'`) | 19,494 | Flagged via boolean `is_cancelled = TRUE` (not dropped) |
| Non-positive `quantity` (`<= 0`) | 22,950 | Only zero quantities filtered; negatives kept |
| Non-positive `price` (`<= 0`) | 6,207 | Filtered out with `price::NUMERIC > 0` |
| Bad debt adjustment (`stock_code = 'B'`) | 1 (positive) | Filtered out with `TRIM(stock_code) <> 'B'` (non-sales entry) |

### 3. Staging & Cleaning (`02_staging_clean.sql`)
Transforms `raw_orders` into a clean, typed, and deduplicated table (`stg_orders`) using CTEs:
- **Whitespace & NULL Handling:** Applies `TRIM()` to text fields and `NULLIF(..., '')` to convert blank strings into true SQL `NULL` values.
- **Date Standardization & Overlap Fix:** Unifies both `/` (`MM/DD/YY HH24:MI`) and `.` (`DD.MM.YYYY HH24:MI:SS`) formats into a single `TIMESTAMPTZ` column (`invoice_timestamp`), wrapped with **`date_trunc('minute', ...)`** so overlapping records from December 1–9, 2010 that differed only by seconds (`:00` vs `:59`) align to the exact same minute.
- **Type Casting & Derived Metrics:** Casts `quantity` to `INT`, `price` to `NUMERIC(10, 2)`, and calculates `line_total = quantity * price`.
- **Cancellation Flagging:** Marks return/cancellation invoices starting with `'C'` via `is_cancelled = TRUE` instead of dropping them, preserving auditability.
- **Deduplication:** Uses `ROW_NUMBER() OVER (PARTITION BY invoice, stock_code, description, quantity, invoice_timestamp, price, customer_id, country)` and retains only `rn = 1`.

**Staging Summary:**
- **Raw rows loaded:** `1,067,371`
- **Clean staging rows:** `1,027,016` (**40,355** invalid/duplicate rows removed, including **10,960** cross-sheet duplicates that only match after minute truncation)
- **Cancelled rows flagged:** `19,104`
- **Guest checkout rows (`customer_id IS NULL`):** `229,201`
- **Date range:** `2009-12-01 07:45:00` to `2011-12-09 12:49:00`

### 4. Star Schema (`03_star_schema.sql`)
Models `stg_orders` into a **Star Schema** with enforced `PRIMARY KEY` and `FOREIGN KEY` constraints:

| Table | Type | Row Count | Primary Key | Notes |
| :--- | :--- | ---: | :--- | :--- |
| `dim_customers` | Dimension | 5,939 | `customer_id` | Latest `country` per customer via `DISTINCT ON` |
| `dim_products` | Dimension | 4,930 | `stock_code` | Latest non-null `description` per product |
| `dim_date` | Dimension | 739 | `date_key` | Integer `YYYYMMDD` generated via `generate_series` |
| `fact_sales` | Fact | 1,027,016 | `sales_id` | Matches `stg_orders` 1:1; keeps `country` for guest checkouts (`customer_id` nullable) |

### 5. Key Analytical Insights (`04_analytics.sql`)

1. **Monthly Gross vs. Net Revenue & Seasonality:**
   - **Net revenue peaked in November in both 2010 and 2011.**
   - **November 2010:** Gross **£1,464,293.14** | Cancelled **-£47,595.94** | Net **£1,416,697.20** (`+31.10%` MoM)
   - **December 2010:** Gross **£821,452.73** | Cancelled **-£74,729.12** | Net **£746,723.61** (`-47.29%` MoM)
   - **November 2011:** Gross **£1,503,866.78** | Cancelled **-£47,720.98** | Net **£1,456,145.80** (`+36.17%` MoM)
   - **December 2011 (partial month ending Dec 9, 2011):** Gross **£637,808.33** | Cancelled **-£205,089.27** | Net **£432,719.06** (`-70.28%` MoM)

2. **Top Products (Gross vs. Net):**
   - Non-merchandise stock codes surfaced in the Top 10 net revenue list: **`DOT` (`DOTCOM POSTAGE` — £309,854.11 gross / £309,844.10 net)** and **`POST` (`POSTAGE` — £125,682.42 gross / £110,430.41 net)**.
   - Top physical products by net revenue: **`22423` (`REGENCY CAKESTAND 3 TIER` — £330,590.32 gross / £314,045.02 net)** and **`85123A` (`CREAM HANGING HEART T-LIGHT HOLDER` — £257,724.71 gross / £248,337.61 net)**.

3. **Country Performance & Cancellation Rate (incl. Guest Checkouts):**
   - **United Kingdom** dominates revenue (**£17,399,134.04 gross / £16,133,674.40 net**, `16.68%` cancellation rate across 43,849 invoices, incl. cancellations).
   - **EIRE** ranks second (**£658,767.31 gross / £609,953.78 net**, `22.33%` cancellation rate across 806 invoices, incl. cancellations).
   - **Germany** has a notably higher cancellation rate (**27.95%**) compared to **Netherlands (8.43%)**.

4. **Customer Segment Share:**
   - **Registered customers:** **£17,374,804.25 gross / £16,289,991.27 net (85.72% net share)** across 36,969 non-cancelled invoices.
   - **Guest checkouts:** **£3,090,394.12 gross / £2,713,156.49 net (14.28% net share)** across 3,107 non-cancelled invoices.

### Known Limitations & Assumptions
- **Deduplication assumption:** Identical rows are treated as duplicates; the source dataset has no line-item ID.
- **Mixed date formats:** Caused by CSV export from the original UCI `.xlsx` workbook.

---

## How to Run

1. Create the PostgreSQL database:
   ```bash
   createdb ecommerce_elt
   ```

2. Download the original Excel file (`online_retail_II.xlsx`) from the UCI link below, export each sheet (`Year 2009-2010` and `Year 2010-2011`) to CSV, and save them inside `data/` as `retail_2009_2010.csv` and `retail_2010_2011.csv`. Dates must be exported as `MM/DD/YY HH:MM` (2009–2010) and `DD.MM.YYYY HH:MM:SS` (2010–2011); other formats are not parsed.

3. **Run from the repository root** to execute the pipeline scripts in order:
   ```bash
   psql -v ON_ERROR_STOP=1 -d ecommerce_elt -f sql/01_raw_load.sql
   psql -v ON_ERROR_STOP=1 -d ecommerce_elt -f sql/01b_raw_audit.sql
   psql -v ON_ERROR_STOP=1 -d ecommerce_elt -f sql/02_staging_clean.sql
   psql -v ON_ERROR_STOP=1 -d ecommerce_elt -f sql/03_star_schema.sql
   psql -v ON_ERROR_STOP=1 -d ecommerce_elt -f sql/04_analytics.sql
   ```

---

## Dataset & Attribution

- **Dataset:** Chen, D. (2012). *Online Retail II* [Dataset]. UCI Machine Learning Repository. https://doi.org/10.24432/C5CG6D
- **Source:** [UCI Machine Learning Repository — Online Retail II](https://archive.ics.uci.edu/dataset/502/online+retail+ii)
- **License:** [Creative Commons Attribution 4.0 International (CC BY 4.0)](https://creativecommons.org/licenses/by/4.0/)
- **Changes:** The data is cleaned, deduplicated (including minute-level timestamp alignment for the December 2010 sheet overlap), and remodeled into a Star Schema by the SQL scripts in this repository. All reported figures are derived from this processed data.

*Note: Raw CSV files are excluded from this repository via `.gitignore`.*