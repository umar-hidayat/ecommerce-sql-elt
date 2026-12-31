-- =========================================================================
-- 01_raw_load.sql
-- Raw layer: ingest unprocessed CSV data as TEXT to prevent load failures.
-- =========================================================================

DROP TABLE IF EXISTS raw_orders;

CREATE TABLE raw_orders (
    invoice      TEXT,
    stock_code   TEXT,
    description  TEXT,
    quantity     TEXT,
    invoice_date TEXT,
    price        TEXT,
    customer_id  TEXT,
    country      TEXT
);

-- Load both CSV files into raw_orders via psql client-side \copy
\copy raw_orders FROM 'data/retail_2009_2010.csv' WITH (FORMAT csv, HEADER true, DELIMITER ',');
\copy raw_orders FROM 'data/retail_2010_2011.csv' WITH (FORMAT csv, HEADER true, DELIMITER ',');

-- Hard-fail sanity check: stop pipeline if raw ingestion is empty
DO $$
DECLARE
    v_row_count BIGINT;
BEGIN
    SELECT COUNT(*) INTO v_row_count FROM raw_orders;
    IF v_row_count = 0 THEN
        RAISE EXCEPTION 'FAIL: raw_orders is empty after \\copy load.';
    END IF;
    RAISE NOTICE 'PASS: raw_orders loaded % rows.', v_row_count;
END $$;