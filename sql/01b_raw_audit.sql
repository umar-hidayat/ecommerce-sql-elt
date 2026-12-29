-- =========================================================================
-- 01b_raw_audit.sql
-- Data profiling: identify nulls, mixed date formats, and business anomalies
-- in raw_orders before defining staging transformation rules.
-- =========================================================================

-- 1. Check NULL or blank strings across key columns
SELECT
    COUNT(*) FILTER (WHERE invoice IS NULL OR TRIM(invoice) = '') AS null_invoice,
    COUNT(*) FILTER (WHERE stock_code IS NULL OR TRIM(stock_code) = '') AS null_stock_code,
    COUNT(*) FILTER (WHERE description IS NULL OR TRIM(description) = '') AS null_description,
    COUNT(*) FILTER (WHERE customer_id IS NULL OR TRIM(customer_id) = '') AS null_customer_id
FROM raw_orders;

-- 2. Check mixed date format patterns (slash '/' vs dot '.')
SELECT
    COUNT(*) FILTER (WHERE invoice_date LIKE '%/%') AS slash_date_rows,
    COUNT(*) FILTER (WHERE invoice_date LIKE '%.%') AS dot_date_rows
FROM raw_orders;

-- 3. Check business anomalies: cancelled invoices ('C'), quantity <= 0, price <= 0
SELECT
    COUNT(*) FILTER (WHERE invoice LIKE 'C%') AS cancelled_invoices,
    COUNT(*) FILTER (WHERE quantity::NUMERIC <= 0) AS non_positive_qty,
    COUNT(*) FILTER (WHERE price::NUMERIC <= 0) AS non_positive_price
FROM raw_orders;

-- 4. Non-sales accounting entries (bad debt)
SELECT COUNT(*) AS bad_debt_rows
FROM raw_orders
WHERE TRIM(stock_code) = 'B';