-- ============================================================================
-- SOLUTION 10 -- Payment lag / time between consecutive payments
-- ============================================================================
--
-- HINT
--   Part A is one window function:
--     lag(payment_date) OVER (PARTITION BY vendor_id ORDER BY payment_date, payment_id)
--   Part B aggregates part A -- so compute the gap CTE over the WHOLE history,
--   then GROUP BY vendor. The gap for a vendor's first payment is NULL, and
--   avg/max/percentile_cont all ignore NULLs, which is exactly the behaviour you
--   want for the single-payment case.
-- ============================================================================


-- --- A: the gap series -------------------------------------------------------

WITH gaps AS (
    SELECT p.vendor_id,
           p.payment_id,
           p.payment_date,
           p.amount,
           lag(p.payment_date) OVER (PARTITION BY p.vendor_id
                                     ORDER BY p.payment_date, p.payment_id)
               AS prev_payment_date
    FROM payments p
    WHERE p.status = 'settled'
)
SELECT v.vendor_name,
       g.payment_id,
       g.payment_date,
       g.prev_payment_date,
       (g.payment_date - g.prev_payment_date) AS days_since_prev,
       g.amount
FROM gaps g
JOIN vendors v ON v.vendor_id = g.vendor_id
WHERE g.prev_payment_date IS NOT NULL
  AND g.payment_date >= DATE '2026-01-01'
ORDER BY v.vendor_name, g.payment_date;


-- --- B: the vendor cadence summary -------------------------------------------

WITH gaps AS (
    SELECT p.vendor_id,
           p.payment_date,
           p.payment_date - lag(p.payment_date) OVER (PARTITION BY p.vendor_id
                                                      ORDER BY p.payment_date,
                                                               p.payment_id)
               AS gap_days
    FROM payments p
    WHERE p.status = 'settled'
),
per_vendor AS (
    SELECT vendor_id,
           count(*)                                              AS settled_payments,
           min(payment_date)                                     AS first_payment_date,
           max(payment_date)                                     AS last_payment_date,
           round(avg(gap_days), 2)                               AS avg_gap_days,
           percentile_cont(0.5) WITHIN GROUP (ORDER BY gap_days) AS median_gap_days,
           max(gap_days)                                         AS max_gap_days
    FROM gaps
    GROUP BY vendor_id
)
SELECT
    v.vendor_name,
    COALESCE(pv.settled_payments, 0)            AS settled_payments,
    pv.first_payment_date,
    pv.last_payment_date,
    pv.avg_gap_days,
    round(pv.median_gap_days::numeric, 1)       AS median_gap_days,
    pv.max_gap_days,
    (DATE '2026-12-21' - pv.last_payment_date)  AS days_since_last,
    CASE
        WHEN pv.settled_payments >= 5
         AND (DATE '2026-12-21' - pv.last_payment_date) > 2 * pv.avg_gap_days
        THEN 'STALE'
    END                                         AS cadence_flag
FROM vendors v
LEFT JOIN per_vendor pv ON pv.vendor_id = v.vendor_id   -- keeps vendors 21, 22
ORDER BY cadence_flag NULLS LAST,
         days_since_last DESC NULLS LAST;


-- ============================================================================
-- WHY THIS MATTERS
-- ============================================================================
-- "Time between events" is the backbone of churn prediction, dunning, velocity
-- rules, and SLA reporting. LAG is the tool; the interview value is in handling
-- the first row, the single-row group, and the absent entity correctly.
--
-- SIX THINGS THAT BITE
--   1. date - date -> INTEGER days. timestamp - timestamp -> INTERVAL. If you
--      had used created_at here, `max(gap)` would be an interval and
--      `2 * avg_gap` would fail to compare against an integer. When you need
--      numeric days from timestamps:
--      extract(epoch FROM (b - a)) / 86400.
--   2. The partition is the whole problem. PARTITION BY vendor_id, with no
--      vendor in the ORDER BY -- putting vendor_id in the ORDER BY instead
--      gives one global sequence and the first payment of each vendor gets
--      the previous VENDOR's date as its "previous payment". Silent, plausible,
--      completely wrong.
--   3. Computing the gaps only over 2026 (filtering inside the CTE) makes each
--      vendor's January 2026 payment look like a first payment. Compute over
--      full history, filter in the OUTER query. Part A's date filter is
--      deliberately placed outside the CTE for this reason.
--   4. avg/max/percentile_cont all SKIP NULLs, so a vendor with one payment
--      yields NULL for all three -- which is the correct answer and needs no
--      special-casing. Resist the urge to COALESCE it to 0: a 0-day average
--      cadence would read as "paid daily".
--   5. NULLS LAST. Postgres sorts NULLs LAST in ASC and FIRST in DESC -- the
--      opposite of T-SQL's always-first. Without `cadence_flag NULLS LAST`
--      you'd get... actually the right thing here by luck, since 'STALE' < NULL
--      under NULLS LAST in ASC. Under `days_since_last DESC` the vendors with
--      no payments (NULL) would sort to the TOP without the explicit
--      NULLS LAST. Never rely on the default; write it.
--   6. percentile_cont is an ORDERED-SET aggregate: the ORDER BY goes in a
--      WITHIN GROUP clause, not inside the parentheses. It returns
--      double precision, so cast before round(x, 1) -- round() with two
--      arguments only exists for numeric. `round(double, int)` is the classic
--      "function round(double precision, integer) does not exist" error.
--      percentile_disc(0.5) returns an actual observed value instead of
--      interpolating; for integer day counts that's often what you want.
--
-- T-SQL CONTRAST
--   SQL Server: DATEDIFF(day, prev, cur), and PERCENTILE_CONT is a WINDOW
--   function there (requires OVER()), not an aggregate -- so the T-SQL version
--   needs a DISTINCT or a separate aggregation step. In Postgres it aggregates
--   straight inside GROUP BY, which is simpler. Worth knowing both.
-- ============================================================================
