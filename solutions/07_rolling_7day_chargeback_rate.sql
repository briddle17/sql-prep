-- ============================================================================
-- SOLUTION 07 -- Rolling 7-day chargeback rate
-- ============================================================================
--
-- HINT
--   Four steps, each a CTE:
--     1. spine      -- generate_series of every date in range
--     2. daily      -- settled count per day, disputes count per day
--     3. joined     -- spine LEFT JOIN both, COALESCE to 0
--     4. final      -- sum(...) OVER (ORDER BY activity_date
--                         RANGE BETWEEN INTERVAL '6 days' PRECEDING
--                                   AND CURRENT ROW)
--   Aggregate the two daily counts SEPARATELY before joining -- joining
--   payments to disputes first would fan out and inflate the denominator.
-- ============================================================================

WITH spine AS (
    SELECT generate_series(DATE '2026-06-01', DATE '2026-12-15', INTERVAL '1 day')::date
           AS activity_date
),
daily_settled AS (
    SELECT payment_date AS activity_date,
           count(*)     AS settled_count
    FROM payments
    WHERE status IN ('settled', 'disputed')
      AND payment_date BETWEEN DATE '2026-06-01' AND DATE '2026-12-15'
    GROUP BY 1
),
daily_disputes AS (
    SELECT opened_date AS activity_date,
           count(*)    AS disputes_opened
    FROM disputes
    WHERE opened_date BETWEEN DATE '2026-06-01' AND DATE '2026-12-15'
    GROUP BY 1
),
joined AS (
    SELECT s.activity_date,
           COALESCE(ds.settled_count,   0) AS settled_count,
           COALESCE(dd.disputes_opened, 0) AS disputes_opened
    FROM spine s
    LEFT JOIN daily_settled  ds USING (activity_date)
    LEFT JOIN daily_disputes dd USING (activity_date)
),
rolled AS (
    SELECT j.*,
           sum(j.settled_count)   OVER w AS roll7_settled,
           sum(j.disputes_opened) OVER w AS roll7_disputes
    FROM joined j
    WINDOW w AS (
        ORDER BY j.activity_date
        RANGE BETWEEN INTERVAL '6 days' PRECEDING AND CURRENT ROW
    )
)
SELECT
    activity_date,
    settled_count,
    disputes_opened,
    roll7_settled,
    roll7_disputes,
    round(100.0 * roll7_disputes / NULLIF(roll7_settled, 0), 3) AS roll7_chargeback_pct,
    CASE WHEN 100.0 * roll7_disputes / NULLIF(roll7_settled, 0) > 2.0
         THEN 'ALERT' END                                       AS alert_flag
FROM rolled
ORDER BY activity_date;


-- ============================================================================
-- WHY THIS MATTERS
-- ============================================================================
-- Trailing-window rates are the core metric of every fraud/risk and payments
-- monitoring job: chargeback rate, auth rate, decline rate, return rate. The
-- interviewer is testing whether you understand window FRAMES and whether you
-- think about missing days unprompted.
--
-- RANGE vs ROWS -- the actual answer
--   ROWS 6 PRECEDING counts six preceding ROWS of the result set.
--   RANGE BETWEEN INTERVAL '6 days' PRECEDING counts rows whose ORDER BY VALUE
--   falls inside a six-day span of the current row's value.
--   With a complete daily spine they produce the same numbers. The moment a day
--   is missing, ROWS silently reaches back 7, 8, 9 calendar days to find its
--   six rows -- so a quiet weekend makes your "7-day rate" span ten days. RANGE
--   stays anchored to the calendar and is correct either way.
--   RANGE with an interval offset requires the ORDER BY to be a single
--   date/timestamp column -- which it is here.
--
-- SIX THINGS THAT BITE
--   1. Joining payments to disputes BEFORE aggregating. A payment with two
--      dispute rows would duplicate it in the denominator. Aggregate each side
--      to one row per day, THEN join. This is the single most common wrong
--      answer to any "rate" question.
--   2. No spine -> wrong rolling window (see above) AND missing rows in the
--      chart. Both are silent.
--   3. COALESCE(..., 0) after the LEFT JOIN. Without it a NULL day makes
--      sum() skip it, which is harmless for the sum but leaves NULL in the
--      daily column -- and NULL in a chart reads as "no data" rather than
--      "zero".
--   4. NULLIF on the denominator. An early quiet week really can have
--      roll7_settled = 0; without NULLIF that's a division-by-zero error that
--      kills the whole query, not just that row.
--   5. The window frame is INCLUSIVE of the current row, so "7-day" = 6
--      PRECEDING + CURRENT ROW. Writing '7 days' PRECEDING gives you an 8-day
--      window. Off-by-one here is the classic.
--   6. The first six days of output have an incomplete window (a 1-day window
--      on day one). That's expected but should be flagged if someone is going
--      to threshold on it -- add
--      `count(*) OVER w = 7 AS window_complete` if you want to be rigorous.
--
-- VARIATION TO TRY
--   Make it an amount-weighted rate: sum(dispute_amount) over the window
--   divided by sum(settled amount) over the window. Risk teams care about the
--   dollar rate more than the count rate, and card network thresholds are
--   specified both ways.
-- ============================================================================
