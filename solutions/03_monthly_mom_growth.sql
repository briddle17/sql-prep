-- ============================================================================
-- SOLUTION 03 -- Monthly MoM growth
-- ============================================================================
--
-- HINT
--   Aggregate to one row per month in a CTE first. Then LAG over that CTE.
--   You cannot LAG and GROUP BY in the same SELECT level -- window functions
--   run AFTER aggregation, so the window sees the aggregated rows, which is
--   exactly what you want, but only if the aggregate is already one row per
--   month at that level.
-- ============================================================================

WITH monthly AS (
    SELECT date_trunc('month', payment_date)::date AS payment_month,
           sum(amount)                             AS settled_amount
    FROM payments
    WHERE status = 'settled'
    GROUP BY 1
)
SELECT
    payment_month,
    settled_amount,
    lag(settled_amount) OVER w                                      AS prior_month_amt,
    settled_amount - lag(settled_amount) OVER w                     AS mom_change,
    round(
        100.0 * (settled_amount - lag(settled_amount) OVER w)
        / NULLIF(lag(settled_amount) OVER w, 0),
        1
    )                                                               AS mom_growth_pct,
    CASE
        WHEN lag(settled_amount) OVER w IS NULL                 THEN 'n/a'
        WHEN settled_amount > lag(settled_amount) OVER w        THEN 'up'
        WHEN settled_amount < lag(settled_amount) OVER w        THEN 'down'
        ELSE 'flat'
    END                                                             AS trend
FROM monthly
WINDOW w AS (ORDER BY payment_month)
ORDER BY payment_month;


-- ============================================================================
-- BONUS -- gap-proof version with a generate_series month spine
-- ============================================================================
-- WITH spine AS (
--     SELECT generate_series(
--                date_trunc('month', (SELECT min(payment_date) FROM payments)),
--                date_trunc('month', (SELECT max(payment_date) FROM payments)),
--                INTERVAL '1 month'
--            )::date AS payment_month
-- ),
-- monthly AS (
--     SELECT date_trunc('month', payment_date)::date AS payment_month,
--            sum(amount)                             AS settled_amount
--     FROM payments
--     WHERE status = 'settled'
--     GROUP BY 1
-- ),
-- filled AS (
--     SELECT s.payment_month,
--            COALESCE(m.settled_amount, 0) AS settled_amount
--     FROM spine s
--     LEFT JOIN monthly m USING (payment_month)
-- )
-- SELECT payment_month,
--        settled_amount,
--        lag(settled_amount) OVER (ORDER BY payment_month) AS prior_month_amt,
--        settled_amount - lag(settled_amount) OVER (ORDER BY payment_month)
--                                                          AS mom_change,
--        round(100.0 * (settled_amount - lag(settled_amount) OVER (ORDER BY payment_month))
--              / NULLIF(lag(settled_amount) OVER (ORDER BY payment_month), 0), 1)
--                                                          AS mom_growth_pct
-- FROM filled
-- ORDER BY payment_month;


-- ============================================================================
-- WHY THIS MATTERS
-- ============================================================================
-- Every BI screen has a period-over-period question. The gap-filling follow-up
-- ("what if a month had no activity?") is the standard second question, and
-- generate_series is the Postgres answer that T-SQL people reach for a calendar
-- table or a recursive CTE to solve.
--
-- FIVE THINGS THAT BITE
--   1. LAG does not skip missing months. If June is absent from the result set,
--      July's "prior month" is May and the growth number is silently wrong.
--      The month spine is not decoration -- it's correctness. Say this out loud.
--   2. ORDER BY inside OVER is mandatory for LAG. Without it you get an error,
--      and with the WRONG column (payment_date instead of payment_month) you
--      get a plausible-looking wrong answer.
--   3. NULLIF(prior, 0) is the divide-by-zero guard. 0 is a real possible value
--      for a monthly sum once you fill gaps with COALESCE(..., 0) -- the bonus
--      version NEEDS it, the simple version merely benefits.
--   4. date_trunc returns timestamp. ::date keeps the join in the bonus version
--      type-clean (date = date) so USING (payment_month) works at all.
--   5. The WINDOW clause: naming the window once as `w` and reusing it via
--      `OVER w` is pure Postgres sugar. It makes a five-LAG query readable.
--      Most candidates don't know it exists. Low effort, high signal.
--
-- T-SQL CONTRAST
--   SQL Server has LAG and date_trunc-ish DATEFROMPARTS/EOMONTH, but no
--   generate_series -- you would be writing a numbers table or a recursive CTE.
--   Being able to say "in Postgres I'd just generate_series the spine" is the
--   kind of concrete dialect knowledge that reads as real experience.
-- ============================================================================
