-- =========================================================================
-- 03_star_schema.sql
-- Dimensional modeling (Star Schema): split stg_orders into dimension
-- tables (dim_customers, dim_products, dim_date) and fact_sales.
-- =========================================================================

-- Drop fact table first because it references dimension tables
DROP TABLE IF EXISTS fact_sales;
DROP TABLE IF EXISTS dim_customers;
DROP TABLE IF EXISTS dim_products;
DROP TABLE IF EXISTS dim_date;

-- 1. Dimension: Customers (latest country per customer_id)
CREATE TABLE dim_customers (
    customer_id TEXT PRIMARY KEY,
    country     TEXT NOT NULL
);

INSERT INTO dim_customers (customer_id, country)
SELECT DISTINCT ON (customer_id)
    customer_id,
    country
FROM stg_orders
WHERE customer_id IS NOT NULL
ORDER BY customer_id, invoice_timestamp DESC;

-- 2. Dimension Products (latest non-null description per stock_code)
CREATE TABLE dim_products (
    stock_code   TEXT PRIMARY KEY,
    description  TEXT,
    is_product   BOOLEAN NOT NULL DEFAULT TRUE
);

INSERT INTO dim_products (stock_code, description, is_product)
SELECT DISTINCT ON (stock_code)
    stock_code,
    COALESCE(description, 'Unknown'),
    CASE
        WHEN UPPER(stock_code) IN ('POST', 'DOT', 'M', 'BANK CHARGES', 'D', 'C2', 'CRUK', 'AMAZONFEE')
             OR UPPER(stock_code) LIKE 'TEST%'
            THEN FALSE
        ELSE TRUE
    END AS is_product
FROM stg_orders
ORDER BY stock_code, (description IS NULL), invoice_timestamp DESC;

-- 3. Dimension: Date (calendar table covering min to max order date)
CREATE TABLE dim_date (
    date_key     INT PRIMARY KEY,
    full_date    DATE NOT NULL UNIQUE,
    year         INT NOT NULL,
    quarter      INT NOT NULL,
    month        INT NOT NULL,
    month_name   TEXT NOT NULL,
    day          INT NOT NULL,
    day_of_week  INT NOT NULL,
    day_name     TEXT NOT NULL,
    is_weekend   BOOLEAN NOT NULL
);

INSERT INTO dim_date
SELECT 
    TO_CHAR(d, 'YYYYMMDD')::INT AS date_key,
    d::DATE AS full_date,
    EXTRACT(YEAR FROM d)::INT AS year,
    EXTRACT(QUARTER FROM d)::INT AS quarter,
    EXTRACT(MONTH FROM d)::INT AS month,
    TRIM(TO_CHAR(d, 'Month')) AS month_name,
    EXTRACT(DAY FROM d)::INT AS day,
    EXTRACT(ISODOW FROM d)::INT AS day_of_week,
    TRIM(TO_CHAR(d, 'Day')) AS day_name,
    (EXTRACT(ISODOW FROM d) IN (6, 7)) AS is_weekend
FROM generate_series(
    (SELECT MIN(invoice_timestamp)::DATE FROM stg_orders),
    (SELECT MAX(invoice_timestamp)::DATE FROM stg_orders),
    INTERVAL '1 day'
) AS d;

-- 4. Fact Table: Sales transactions (keeps country for guest checkouts)
CREATE TABLE fact_sales (
    sales_id           BIGSERIAL PRIMARY KEY,
    invoice            TEXT NOT NULL,
    date_key           INT NOT NULL REFERENCES dim_date(date_key),
    customer_id        TEXT REFERENCES dim_customers(customer_id),
    stock_code         TEXT NOT NULL REFERENCES dim_products(stock_code),
    country            TEXT NOT NULL,
    invoice_timestamp  TIMESTAMP NOT NULL,
    quantity           INT NOT NULL,
    unit_price         NUMERIC(10, 2) NOT NULL,
    line_total         NUMERIC(12, 2) NOT NULL,
    is_cancelled       BOOLEAN NOT NULL
);

INSERT INTO fact_sales (
    invoice,
    date_key,
    customer_id,
    stock_code,
    country,
    invoice_timestamp,
    quantity,
    unit_price,
    line_total,
    is_cancelled
)
SELECT
    invoice,
    TO_CHAR(invoice_timestamp::DATE, 'YYYYMMDD')::INT AS date_key,
    customer_id,
    stock_code,
    country,
    invoice_timestamp,
    quantity,
    price AS unit_price,
    line_total,
    is_cancelled
FROM stg_orders;

-- Hard-fail sanity check: verify row counts and reconciliation with stg_orders
DO $$
DECLARE
    v_stg_cnt  BIGINT;
    v_fact_cnt BIGINT;
    v_cust_cnt BIGINT;
    v_prod_cnt BIGINT;
    v_date_cnt BIGINT;
BEGIN
    SELECT COUNT(*) INTO v_stg_cnt FROM stg_orders;
    SELECT COUNT(*) INTO v_fact_cnt FROM fact_sales;
    SELECT COUNT(*) INTO v_cust_cnt FROM dim_customers;
    SELECT COUNT(*) INTO v_prod_cnt FROM dim_products;
    SELECT COUNT(*) INTO v_date_cnt FROM dim_date;

    IF v_fact_cnt = 0 OR v_fact_cnt <> v_stg_cnt THEN
        RAISE EXCEPTION 'FAIL: Row mismatch (stg_orders=%, fact_sales=%).', v_stg_cnt, v_fact_cnt;
    END IF;
    IF v_cust_cnt = 0 OR v_prod_cnt = 0 OR v_date_cnt = 0 THEN
        RAISE EXCEPTION 'FAIL: Empty dimension table (customers=%, products=%, date=%).',
            v_cust_cnt, v_prod_cnt, v_date_cnt;
    END IF;

    RAISE NOTICE 'PASS: fact_sales=% | customers=% | products=% | dates=%',
        v_fact_cnt, v_cust_cnt, v_prod_cnt, v_date_cnt;
END $$;