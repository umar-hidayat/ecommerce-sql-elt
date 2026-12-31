-- =========================================================================
-- 02_staging_clean.sql
-- Staging layer: standardize dates, cast data types, flag cancellations,
-- and deduplicate exact raw duplicates.
-- =========================================================================

DROP TABLE IF EXISTS stg_orders;

CREATE TABLE stg_orders AS
WITH cleaned AS (
    SELECT
        TRIM(invoice) AS invoice,
        TRIM(stock_code) AS stock_code,
        NULLIF(TRIM(description), '') AS description,
        quantity::INT AS quantity,
        date_trunc(
            'minute',
            CASE
                WHEN invoice_date LIKE '%/%'
                    THEN TO_TIMESTAMP(TRIM(invoice_date), 'MM/DD/YY HH24:MI')
                WHEN invoice_date LIKE '%.%'
                    THEN TO_TIMESTAMP(TRIM(invoice_date), 'DD.MM.YYYY HH24:MI:SS')
            END
        )::TIMESTAMP AS invoice_timestamp,
            price::NUMERIC(10, 2) AS price,
            NULLIF(TRIM(customer_id), '') AS customer_id,
            TRIM(country) AS country,
            (TRIM(invoice) LIKE 'C%') AS is_cancelled
    FROM raw_orders
    WHERE TRIM(invoice) <> ''
    AND TRIM(stock_code) <> ''
    AND TRIM(stock_code) <> 'B'
    AND price::NUMERIC > 0
    AND quantity::INT <> 0
),
deduplicated AS (
    SELECT
        *,
        ROW_NUMBER() OVER (
            PARTITION BY 
                invoice,
                stock_code,
                description,
                quantity,
                invoice_timestamp,
                price,
                customer_id,
                country
            ORDER BY invoice_timestamp
        ) AS rn 
    FROM cleaned
)
SELECT
    invoice,
    stock_code,
    description,
    quantity,
    invoice_timestamp,
    price,
    (quantity * price) AS line_total,
    customer_id,
    country,
    is_cancelled
FROM deduplicated
WHERE rn = 1;

-- Hard-fail sanity check: ensure staging is populated and timestamps are valid
DO $$
DECLARE
    v_total      BIGINT;
    v_null_ts    BIGINT;
    v_cancelled  BIGINT;
    v_guest      BIGINT;
BEGIN
    SELECT
        COUNT(*),
        COUNT(*) FILTER (WHERE invoice_timestamp IS NULL),
        COUNT(*) FILTER (WHERE is_cancelled),
        COUNT(*) FILTER (WHERE customer_id IS NULL)
    INTO v_total, v_null_ts, v_cancelled, v_guest
    FROM stg_orders;

    IF v_total = 0 THEN
        RAISE EXCEPTION 'FAIL: stg_orders is empty.';
    END IF;
    IF v_null_ts > 0 THEN
        RAISE EXCEPTION 'FAIL: stg_orders has % rows with NULL invoice_timestamp.', v_null_ts;
    END IF;

    RAISE NOTICE 'PASS: stg_orders=% rows (cancelled=%, guest=%).', v_total, v_cancelled, v_guest;
END $$;