-- ============================================================================
-- SOLUTION 12 -- Cohort retention matrix
-- ============================================================================
--
-- HINT
--   Build three small things, then join them:
--     1. vendor_activity -- DISTINCT (vendor, activity_month)
--     2. cohorts         -- vendor -> min(activity_month) AS cohort_month
--     3. join 1 to 2 on vendor, compute the integer month offset, then
--        GROUP BY (cohort_month, month_offset) counting DISTINCT vendors.
--   Cohort size is count(DISTINCT vendor) at offset 0 -- or better, a window
--   function so it's attached to every offset row without a second join.
-- ============================================================================


-- --- A: long format ----------------------------------------------------------

WITH vendor_activity AS (
    SELECT DISTINCT
           vendor_id,
           date_trunc('month', payment_date)::date AS activity_month
    FROM payments
    WHERE status = 'settled'
),
cohorts AS (
    SELECT vendor_id,
           min(activity_month) AS cohort_month
    FROM vendor_activity
    GROUP BY vendor_id
),
offsets AS (
    SELECT c.cohort_month,
           va.vendor_id,
             ( (extract(year  FROM va.activity_month) * 12
              + extract(month FROM va.activity_month))
             - (extract(year  FROM c.cohort_month)    * 12
              + extract(month FROM c.cohort_month)) )::int AS month_offset
    FROM vendor_activity va
    JOIN cohorts c USING (vendor_id)
)
SELECT
    cohort_month,
    -- cohort size is constant within a cohort: a window max over the offset-0
    -- count avoids re-joining
    max(count(DISTINCT vendor_id)) FILTER (WHERE month_offset = 0)
        OVER (PARTITION BY cohort_month)                       AS cohort_size,
    month_offset,
    count(DISTINCT vendor_id)                                  AS active_vendors,
    round(100.0 * count(DISTINCT vendor_id)
          / NULLIF(max(count(DISTINCT vendor_id)) FILTER (WHERE month_offset = 0)
                       OVER (PARTITION BY cohort_month), 0), 1) AS retention_pct
FROM offsets
GROUP BY cohort_month, month_offset
ORDER BY cohort_month, month_offset;


-- --- B: wide matrix ----------------------------------------------------------

WITH vendor_activity AS (
    SELECT DISTINCT vendor_id,
           date_trunc('month', payment_date)::date AS activity_month
    FROM payments
    WHERE status = 'settled'
),
cohorts AS (
    SELECT vendor_id, min(activity_month) AS cohort_month
    FROM vendor_activity
    GROUP BY vendor_id
),
cohort_size AS (
    SELECT cohort_month, count(*) AS cohort_size
    FROM cohorts
    GROUP BY cohort_month
),
offsets AS (
    SELECT c.cohort_month,
           va.vendor_id,
             ( (extract(year  FROM va.activity_month) * 12
              + extract(month FROM va.activity_month))
             - (extract(year  FROM c.cohort_month)    * 12
              + extract(month FROM c.cohort_month)) )::int AS month_offset
    FROM vendor_activity va
    JOIN cohorts c USING (vendor_id)
),
agg AS (
    SELECT cohort_month,
           month_offset,
           count(DISTINCT vendor_id) AS active_vendors
    FROM offsets
    GROUP BY cohort_month, month_offset
),
-- how many offsets can we even observe for this cohort?
observable AS (
    SELECT cs.cohort_month,
           cs.cohort_size,
             ( (extract(year  FROM DATE '2026-12-01') * 12
              + extract(month FROM DATE '2026-12-01'))
             - (extract(year  FROM cs.cohort_month)   * 12
              + extract(month FROM cs.cohort_month)) )::int AS max_observable_offset
    FROM cohort_size cs
)
SELECT
    o.cohort_month,
    o.cohort_size,
    CASE WHEN o.max_observable_offset >= 0 THEN round(100.0 * COALESCE(sum(a.active_vendors) FILTER (WHERE a.month_offset = 0), 0) / o.cohort_size, 1) END AS m0,
    CASE WHEN o.max_observable_offset >= 1 THEN round(100.0 * COALESCE(sum(a.active_vendors) FILTER (WHERE a.month_offset = 1), 0) / o.cohort_size, 1) END AS m1,
    CASE WHEN o.max_observable_offset >= 2 THEN round(100.0 * COALESCE(sum(a.active_vendors) FILTER (WHERE a.month_offset = 2), 0) / o.cohort_size, 1) END AS m2,
    CASE WHEN o.max_observable_offset >= 3 THEN round(100.0 * COALESCE(sum(a.active_vendors) FILTER (WHERE a.month_offset = 3), 0) / o.cohort_size, 1) END AS m3,
    CASE WHEN o.max_observable_offset >= 4 THEN round(100.0 * COALESCE(sum(a.active_vendors) FILTER (WHERE a.month_offset = 4), 0) / o.cohort_size, 1) END AS m4,
    CASE WHEN o.max_observable_offset >= 5 THEN round(100.0 * COALESCE(sum(a.active_vendors) FILTER (WHERE a.month_offset = 5), 0) / o.cohort_size, 1) END AS m5,
    CASE WHEN o.max_observable_offset >= 6 THEN round(100.0 * COALESCE(sum(a.active_vendors) FILTER (WHERE a.month_offset = 6), 0) / o.cohort_size, 1) END AS m6
FROM observable o
LEFT JOIN agg a ON a.cohort_month = o.cohort_month
GROUP BY o.cohort_month, o.cohort_size, o.max_observable_offset
ORDER BY o.cohort_month;


-- ============================================================================
-- WHY THIS MATTERS
-- ============================================================================
-- The cohort triangle is the most-requested "show me you can do analytics SQL"
-- artefact there is. It also hides three separate traps -- grain, offset
-- arithmetic, and observability -- which is why it's a good 20-minute problem.
--
-- SIX THINGS THAT BITE
--   1. Cohort assigned from the WRONG date. Using vendors.onboarded_date rather
--      than first PAYMENT month gives a different (also defensible) cohort. The
--      prompt pins it to first settled payment -- read the definition, don't
--      assume. In a real interview, ask: "cohort by signup or by first
--      transaction?"
--   2. The m0 = 100% check. If any cohort shows m0 < 100, your cohort month and
--      your activity months disagree -- usually because one is truncated to
--      month and the other isn't, or because the cohort came from a different
--      status filter than the activity. Build the cohort FROM the activity set
--      (as here) and it's true by construction.
--   3. date_trunc differences measured in days. 'Apr 1' - 'Jan 1' = 90, not 3.
--      Month ordinal arithmetic ((year*12 + month) difference) is exact and
--      calendar-proof. age() works too but only on month-aligned dates, and it
--      returns an interval you still have to decompose.
--   4. NULL vs 0 in the triangle. A June 2026 cohort cannot have an m6 yet --
--      that's December 2027. Printing 0.0 there makes the chart show a cliff
--      that isn't real, and it's the most common bug in production cohort
--      dashboards. Compute each cohort's max observable offset from the data's
--      end date and blank the rest. In part A you avoid the issue entirely,
--      which is a good reason to prefer long format and pivot in the BI tool.
--   5. count(DISTINCT vendor_id) is required, not optional. A vendor with five
--      payments in a month must count once. The DISTINCT in vendor_activity
--      already collapses it, so the outer DISTINCT is belt-and-braces -- but
--      drop the CTE's DISTINCT and the outer one is all that saves you.
--   6. Nesting an aggregate inside a window -- max(count(...)) OVER (...) in
--      part A -- is legal and often surprising. Window functions run after
--      aggregation, so the window sees the GROUPED rows and count() is just a
--      value at that point. Handy, but if it makes the query hard to read
--      (it does), use the separate cohort_size CTE as part B does.
--
-- POSTGRES NOTE
--   crosstab() from the tablefunc extension can pivot this properly, but it
--   needs a fixed column list anyway and most interviewers won't have the
--   extension installed. Conditional aggregation with FILTER is portable,
--   readable, and what they expect. Dynamic column counts are not SQL's job --
--   say that rather than trying.
-- ============================================================================
