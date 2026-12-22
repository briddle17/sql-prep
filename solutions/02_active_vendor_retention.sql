-- ============================================================================
-- SOLUTION 02 -- Active vendor retention
-- ============================================================================
--
-- HINT
--   Reduce payments to a DISTINCT (month, vendor_id) set first. Once you have
--   that set, "retained" is a self-join of the set to itself on
--   (vendor_id, month = prior month), and churn is the same join read the other
--   way round. A FULL OUTER JOIN between this month and last month gives you
--   all three buckets in one pass.
-- ============================================================================

WITH monthly_active AS (
    -- one row per (month, vendor) -- the whole problem gets easy after this
    SELECT DISTINCT
           date_trunc('month', payment_date)::date AS activity_month,
           vendor_id
    FROM payments
    WHERE status = 'settled'
),
paired AS (
    -- FULL OUTER JOIN so a vendor present in only one of the two months survives
    SELECT
        COALESCE(cur.activity_month,
                 prv.activity_month + INTERVAL '1 month')::date AS activity_month,
        cur.vendor_id AS current_vendor,
        prv.vendor_id AS prior_vendor
    FROM monthly_active cur
    FULL OUTER JOIN monthly_active prv
      ON prv.vendor_id      = cur.vendor_id
     AND prv.activity_month = cur.activity_month - INTERVAL '1 month'
),
first_month AS (
    SELECT min(activity_month) AS m FROM monthly_active
)
SELECT
    p.activity_month,
    count(p.current_vendor)                                               AS active_vendors,
    CASE WHEN p.activity_month > f.m
         THEN count(*) FILTER (WHERE p.current_vendor IS NOT NULL
                                 AND p.prior_vendor   IS NOT NULL) END    AS retained_vendors,
    count(*) FILTER (WHERE p.current_vendor IS NOT NULL
                       AND p.prior_vendor   IS NULL)                      AS new_vendors,
    CASE WHEN p.activity_month > f.m
         THEN count(*) FILTER (WHERE p.current_vendor IS NULL
                                 AND p.prior_vendor   IS NOT NULL) END    AS churned_vendors,
    CASE WHEN p.activity_month > f.m
         THEN round(
                100.0 * count(*) FILTER (WHERE p.current_vendor IS NOT NULL
                                           AND p.prior_vendor   IS NOT NULL)
                / NULLIF(count(p.prior_vendor), 0),
                1) END                                                    AS retention_rate_pct
FROM paired p
CROSS JOIN first_month f
GROUP BY p.activity_month, f.m
ORDER BY p.activity_month;


-- ============================================================================
-- SIMPLER VARIANT -- retained only, no churn
-- ============================================================================
-- If the interviewer only asks for active + retained + rate, skip the FULL
-- OUTER JOIN entirely. This is the version to write under time pressure:

-- WITH monthly_active AS (
--     SELECT DISTINCT date_trunc('month', payment_date)::date AS activity_month,
--            vendor_id
--     FROM payments
--     WHERE status = 'settled'
-- )
-- SELECT
--     cur.activity_month,
--     count(*)                                        AS active_vendors,
--     count(prv.vendor_id)                            AS retained_vendors,
--     count(*) - count(prv.vendor_id)                 AS new_vendors,
--     round(100.0 * count(prv.vendor_id) / NULLIF(count(*), 0), 1)
--                                                     AS pct_of_current_retained
-- FROM monthly_active cur
-- LEFT JOIN monthly_active prv
--        ON prv.vendor_id      = cur.vendor_id
--       AND prv.activity_month = cur.activity_month - INTERVAL '1 month'
-- GROUP BY 1
-- ORDER BY 1;


-- ============================================================================
-- WHY THIS MATTERS
-- ============================================================================
-- Retention is the same shape whether the entity is a customer, a card, or a
-- vendor. Interviewers use it to see whether you can (a) nail down a fuzzy
-- definition of "active" before writing SQL, and (b) express "in A but not B"
-- without a correlated subquery per row.
--
-- FOUR THINGS THAT BITE
--   1. count(*) counts the join output, not distinct vendors. After a LEFT JOIN
--      that can fan out, you need count(DISTINCT vendor_id). It's safe here
--      ONLY because monthly_active is already distinct on (month, vendor) --
--      say that out loud in an interview, it's the detail they listen for.
--   2. count(column) ignores NULLs while count(*) does not. That asymmetry is
--      doing the real work in the FULL OUTER JOIN version -- count(p.prior_vendor)
--      IS last month's active count.
--   3. Denominators: "retention rate" is ambiguous. Retained / PRIOR active
--      (the churn-complement reading) and retained / CURRENT active (the
--      "how much of this month is repeat business" reading) are different
--      numbers. Pick one and label the column so nobody has to guess.
--   4. The first month genuinely has no answer. Returning 0% there is a wrong
--      answer that looks like a real one -- NULL is honest.
--
-- POSTGRES NOTE
--   cur.activity_month - INTERVAL '1 month' yields a timestamp, so the join
--   compares date against timestamp. Postgres casts it for you and it works,
--   but ::date keeps the plan and the output types clean.
-- ============================================================================
