-- ============================================================================
-- SOLUTION 05 -- Vendor Pareto / spend share
-- ============================================================================
--
-- HINT
--   Three layers:
--     1. CTE: aggregate spend per vendor.
--     2. CTE: add rank, cumulative sum, and the grand total -- all three are
--        window functions over the SAME partition-less window, so
--        sum(vendor_spend) OVER () gives you the grand total for free with no
--        second scan and no subquery.
--     3. Outer SELECT: turn those into percentages and apply the 'core' flag
--        using the PREVIOUS row's cumulative share.
-- ============================================================================

WITH vendor_spend AS (
    SELECT p.vendor_id,
           count(*)      AS payment_count,
           sum(p.amount) AS vendor_spend
    FROM payments p
    WHERE p.status = 'settled'
      AND p.payment_date >= DATE '2026-01-01'
      AND p.payment_date <  DATE '2027-01-01'
    GROUP BY p.vendor_id
),
ranked AS (
    SELECT vs.*,
           row_number() OVER (ORDER BY vs.vendor_spend DESC, vs.vendor_id) AS spend_rank,
           sum(vs.vendor_spend) OVER (ORDER BY vs.vendor_spend DESC, vs.vendor_id
                                      ROWS UNBOUNDED PRECEDING)            AS cumulative_spend,
           sum(vs.vendor_spend) OVER ()                                    AS grand_total
    FROM vendor_spend vs
)
SELECT
    r.spend_rank,
    v.vendor_name,
    v.category,
    r.payment_count,
    r.vendor_spend,
    round(100.0 * r.vendor_spend     / r.grand_total, 2) AS pct_of_total,
    r.cumulative_spend,
    round(100.0 * r.cumulative_spend / r.grand_total, 2) AS cumulative_pct,
    CASE
        -- a vendor is 'core' if the cumulative share BEFORE it had not yet
        -- reached 80% -- which keeps the vendor that crosses the line
        WHEN COALESCE(
                 lag(100.0 * r.cumulative_spend / r.grand_total)
                     OVER (ORDER BY r.spend_rank),
                 0) < 80
        THEN 'core' ELSE 'tail'
    END                                                  AS pareto_segment
FROM ranked r
JOIN vendors v ON v.vendor_id = r.vendor_id
ORDER BY r.spend_rank;


-- ============================================================================
-- BONUS -- the one-row answer
-- ============================================================================
-- WITH vendor_spend AS (
--     SELECT vendor_id, sum(amount) AS vendor_spend
--     FROM payments
--     WHERE status = 'settled'
--       AND payment_date >= DATE '2026-01-01'
--       AND payment_date <  DATE '2027-01-01'
--     GROUP BY vendor_id
-- ),
-- cume AS (
--     SELECT vendor_id,
--            100.0 * sum(vendor_spend) OVER (ORDER BY vendor_spend DESC, vendor_id
--                                            ROWS UNBOUNDED PRECEDING)
--                  / sum(vendor_spend) OVER ()                     AS cumulative_pct
--     FROM vendor_spend
-- )
-- SELECT count(*) FILTER (WHERE cumulative_pct <= 80) + 1   AS vendors_for_80pct,
--        count(*)                                           AS vendors_total,
--        round(100.0 * (count(*) FILTER (WHERE cumulative_pct <= 80) + 1)
--              / count(*), 1)                               AS pct_of_vendor_base
-- FROM cume;


-- ============================================================================
-- WHY THIS MATTERS
-- ============================================================================
-- Concentration analysis is the bread and butter of procurement, credit risk,
-- and merchant portfolios alike. The query is also the standard test of whether
-- you understand window FRAMES, not just window functions.
--
-- FIVE THINGS THAT BITE
--   1. sum(x) OVER () -- empty OVER, no ORDER BY -- is the grand total over the
--      whole result set, computed in the same scan. Most people write a
--      CROSS JOIN to a (SELECT sum(amount) ...) subquery instead. Both work;
--      the window version is one pass and no extra CTE.
--   2. RANGE vs ROWS. The DEFAULT frame for a window with ORDER BY is
--      `RANGE BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW`, and RANGE includes
--      ALL PEER ROWS with the same ORDER BY value. If two vendors have the
--      exact same spend, RANGE gives both the same cumulative total (jumping
--      past both at once) -- the cumulative column then looks "stuck". Writing
--      ROWS UNBOUNDED PRECEDING makes it strictly row-by-row. Adding vendor_id
--      as a tiebreaker in the ORDER BY also eliminates peers; do both.
--   3. The 80% boundary is an off-by-one trap. `cumulative_pct <= 80` cuts off
--      the vendor that crosses the line, so your 'core' group covers less than
--      80% of spend -- which is the opposite of the question. Test it on the
--      prior row's value (LAG), or equivalently use
--      `cumulative_spend - vendor_spend < 0.8 * grand_total`.
--   4. 100.0 * not 100 *. numeric / numeric is fine here, but the moment a count
--      sneaks into a ratio you're back in integer division.
--   5. row_number vs rank for spend_rank: with a tiebreaker they're identical.
--      Without one, rank() leaves gaps and row_number() picks arbitrarily. For
--      a Pareto you want a dense sequential position -> row_number + tiebreaker.
--
-- INTERVIEW LINE WORTH HAVING READY
--   "I use ROWS rather than the default RANGE for running totals, because RANGE
--   treats ties as peers and will over-count at the current row."
-- ============================================================================
