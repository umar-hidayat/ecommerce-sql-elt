-- =========================================================================
-- 04_analytics.sql
-- Business intelligence layer: analytical queries built on the Star Schema
-- separating Gross Revenue (excl. cancellations) and Net Revenue (incl.
-- negative cancellation lines).
-- =========================================================================

-- 1. Monthly Gross vs. Net Revenue Trend & MoM Net Growth (%)
WITH monthly_sales AS (
    SELECT
        d.year,
        d.month,
        d.month_name,
        SUM(f.line_total) FILTER (WHERE NOT f.is_cancelled) AS gross_revenue,
        SUM(f.line_total) FILTER (WHERE f.is_cancelled)     AS cancelled_amount,
        SUM(f.line_total)                                   AS net_revenue,
        COUNT(DISTINCT f.invoice) FILTER (WHERE NOT f.is_cancelled) AS completed_invoices
    FROM fact_sales f
    JOIN dim_date d ON f.date_key = d.date_key
    GROUP BY d.year, d.month, d.month_name
)
SELECT
    year,
    month,
    month_name,
    gross_revenue,
    cancelled_amount,
    net_revenue,
    completed_invoices,
    ROUND(
        (net_revenue - LAG(net_revenue) OVER (ORDER BY year, month))
        / NULLIF(LAG(net_revenue) OVER (ORDER BY year, month), 0) * 100,
        2
    ) AS mom_net_growth_pct
FROM monthly_sales
ORDER BY year, month;

-- 2. Top 10 Products by Gross & Net Revenue (excluding non-product fees/postage)
SELECT
    p.stock_code,
    p.description,
    SUM(f.quantity) FILTER (WHERE NOT f.is_cancelled)   AS gross_units_sold,
    SUM(f.line_total) FILTER (WHERE NOT f.is_cancelled) AS gross_revenue,
    SUM(f.line_total)                                   AS net_revenue
FROM fact_sales f
JOIN dim_products p ON f.stock_code = p.stock_code
WHERE p.is_product = TRUE
GROUP BY p.stock_code, p.description
ORDER BY net_revenue DESC
FETCH NEXT 10 ROWS ONLY;

-- 3. Top 10 Countries by Revenue & Cancellation Rate (incl. Guest Checkouts)
SELECT
    f.country,
    COUNT(DISTINCT f.invoice) AS total_invoices,
    COUNT(DISTINCT f.invoice) FILTER (WHERE f.is_cancelled) AS cancelled_invoices,
    ROUND(
        COUNT(DISTINCT f.invoice) FILTER (WHERE f.is_cancelled)::NUMERIC
        / NULLIF(COUNT(DISTINCT f.invoice), 0) * 100,
        2
    ) AS cancellation_rate_pct,
    SUM(f.line_total) FILTER (WHERE NOT f.is_cancelled) AS gross_revenue,
    SUM(f.line_total)                                   AS net_revenue
FROM fact_sales f
GROUP BY f.country
ORDER BY net_revenue DESC
FETCH NEXT 10 ROWS ONLY;

-- 4. Revenue Contribution: Registered Customers vs Guest Checkout
SELECT
    CASE
        WHEN customer_id IS NULL THEN 'Guest'
        ELSE 'Registered'
    END AS customer_type,
    COUNT(DISTINCT invoice) FILTER (WHERE NOT is_cancelled) AS completed_invoices,
    SUM(line_total) FILTER (WHERE NOT is_cancelled)         AS gross_revenue,
    SUM(line_total)                                         AS net_revenue,
    ROUND(
        SUM(line_total) / SUM(SUM(line_total)) OVER () * 100,
        2
    ) AS net_revenue_share_pct
FROM fact_sales
GROUP BY customer_type
ORDER BY net_revenue DESC;