-- ============================================================================
-- SOLUTION 01 -- Net payment volume
-- ============================================================================
--
-- HINT (read this first if you're stuck, then go back to the drill)
--   Any aggregate can take a FILTER clause:  sum(amount) FILTER (WHERE status = 'settled')
--   It goes after the aggregate and before any OVER clause. Wrap the whole
--   thing in COALESCE(..., 0) so empty groups show 0 instead of NULL.
-- ============================================================================

SELECT
    date_trunc('month', p.payment_date)::date                             AS payment_month,
    count(*)                                                              AS payment_count,
    sum(p.amount)                                                         AS gross_amount,
    COALESCE(sum(p.amount) FILTER (WHERE p.status = 'settled'),  0)       AS settled_amount,
    COALESCE(sum(p.amount) FILTER (WHERE p.status = 'returned'), 0)       AS returned_amount,
    count(*) FILTER (WHERE p.status IN ('failed', 'voided'))              AS failed_or_voided,
      COALESCE(sum(p.amount) FILTER (WHERE p.status = 'settled'),  0)
    - COALESCE(sum(p.amount) FILTER (WHERE p.status = 'returned'), 0)     AS net_volume,
    round(
        100.0 * count(*) FILTER (WHERE p.status = 'settled') / count(*),
        1
    )                                                                     AS settled_rate_pct
FROM payments p
WHERE p.payment_date >= DATE '2026-01-01'
  AND p.payment_date <  DATE '2027-01-01'
GROUP BY 1
ORDER BY 1;


-- ============================================================================
-- WHY THIS MATTERS
-- ============================================================================
-- "Net volume" is the first question in every payments interview, and the
-- FILTER clause is the fastest signal that you actually write Postgres rather
-- than translating T-SQL in your head.
--
-- T-SQL equivalent you'd otherwise have written:
--   SUM(CASE WHEN status = 'settled' THEN amount ELSE 0 END)
-- Both are correct. FILTER is shorter, reads better, and composes with
-- COUNT(*) without the awkward CASE WHEN ... THEN 1 END.
--
-- THREE THINGS THAT BITE
--   1. count(*) FILTER (WHERE ...) returns 0 for an empty group, but
--      sum(...) FILTER (WHERE ...) returns NULL. Only sums need COALESCE.
--   2. 100 * count / count is INTEGER division in Postgres exactly as in
--      T-SQL -> you'd get whole numbers only. 100.0 * ... forces numeric.
--      (count(*) can never be 0 inside a GROUP BY group, so NULLIF isn't
--      needed here -- but add it the moment the denominator is a FILTERed
--      count, which CAN be 0.)
--   3. Half-open date range (>= Jan 1 AND < Jan 1 next year) beats
--      BETWEEN '2026-01-01' AND '2026-12-31' the day payment_date becomes a
--      timestamp. Make the half-open range your default habit.
--
-- VARIATION TO TRY IF YOU FINISH EARLY
--   Add disputed_amount and a dispute_rate_pct column, then add a grand-total
--   row using GROUP BY ROLLUP(1).
-- ============================================================================
