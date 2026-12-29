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

-- Sanity check: verify total ingested rows
SELECT COUNT(*) AS total_raw_rows FROM raw_orders;