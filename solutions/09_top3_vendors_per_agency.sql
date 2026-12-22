-- ============================================================================
-- SOLUTION 09 -- Top 3 vendors per agency
-- ============================================================================
--
-- HINT
--   Aggregate to (agency, vendor, spend) in a CTE. Then in the next level add
--   BOTH window functions over the same partition:
--       dense_rank() OVER (PARTITION BY agency_id ORDER BY spend DESC)
--       sum(spend)   OVER (PARTITION BY agency_id)        -- the agency total
--   Filter rank <= 3 in the outer query. The agency total comes from the window
--   BEFORE the filter, so it still covers all vendors -- that's the trick.
-- ============================================================================

WITH agency_vendor_spend AS (
    SELECT ac.agency_id,
           p.vendor_id,
           sum(p.amount) AS vendor_spend,
           count(*)      AS payment_count
    FROM payments p
    JOIN accounts ac ON ac.account_id = p.account_id
    WHERE p.status = 'settled'
      AND p.payment_date >= DATE '2026-01-01'
      AND p.payment_date <  DATE '2027-01-01'
    GROUP BY ac.agency_id, p.vendor_id
),
ranked AS (
    SELECT avs.*,
           dense_rank() OVER (PARTITION BY avs.agency_id
                              ORDER BY avs.vendor_spend DESC) AS vendor_rank,
           -- computed over ALL vendors of the agency, before the rank filter
           sum(avs.vendor_spend) OVER (PARTITION BY avs.agency_id) AS agency_total
    FROM agency_vendor_spend avs
)
SELECT
    ag.agency_name,
    ag.region,
    r.vendor_rank,
    v.vendor_name,
    v.category,
    r.vendor_spend,
    r.payment_count,
    round(100.0 * r.vendor_spend / NULLIF(r.agency_total, 0), 1) AS pct_of_agency,
    r.agency_total
FROM ranked r
JOIN agencies ag ON ag.agency_id = r.agency_id
JOIN vendors  v  ON v.vendor_id  = r.vendor_id
WHERE r.vendor_rank <= 3
ORDER BY ag.agency_name, r.vendor_rank, v.vendor_name;


-- ============================================================================
-- WHY THIS MATTERS
-- ============================================================================
-- Top-N-per-group is asked in some form in nearly every analytics screen. The
-- discriminator between candidates isn't writing it -- it's being able to say
-- which ranking function you chose and why in under five seconds.
--
-- THE THREE RANKING FUNCTIONS -- memorise this
--   Spend:         500   400   400   300   200
--   row_number():    1     2     3     4     5    <- arbitrary among ties, always
--                                                    exactly N rows
--   rank():          1     2     2     4     5    <- ties share, then SKIPS (no 3)
--   dense_rank():    1     2     2     3     4    <- ties share, no gaps
--
--   rank() <= 3    -> 500, 400, 400          (3 rows -- the 300 is excluded!)
--   dense_rank()<=3-> 500, 400, 400, 300     (4 rows -- three distinct levels)
--   row_number()<=3-> 500, 400, 400          (exactly 3, tie broken arbitrarily)
--
--   "Top 3" is ambiguous and the interviewer knows it. Say which you picked:
--     * exactly 3 rows, don't care about ties      -> row_number (+ tiebreaker)
--     * all vendors tied at the 3rd position       -> rank
--     * the top 3 distinct spend LEVELS            -> dense_rank
--   For an exec report, dense_rank is usually the humane answer: nobody wants
--   to explain why one of two vendors with identical spend got cut.
--
-- FIVE THINGS THAT BITE
--   1. Filtering rank in the WHERE of the SAME select level. Window functions
--      run after WHERE -- it's an error. Needs a CTE/subquery.
--   2. Computing agency_total AFTER the rank filter (e.g. with a
--      GROUP BY in the outer query) gives you the top-3 subtotal, so
--      pct_of_agency sums to 100% on every agency and tells you nothing. The
--      window sum must be computed in the same level as the rank, before the
--      filter. This is the actual lesson of the drill.
--   3. Forgetting the accounts hop. payments has account_id, not agency_id. A
--      two-table schema question where you join one table too few produces no
--      error, just a wrong grain.
--   4. No tiebreaker on dense_rank's ORDER BY. With real money, exact ties are
--      rare; with counts or rounded amounts they're common. Add vendor_id to
--      the ORDER BY if you want determinism across runs -- but note that doing
--      so DESTROYS the tie behaviour you chose dense_rank for. Pick one intent.
--   5. ORDER BY in the final query is separate from ORDER BY in the window.
--      The window's ordering doesn't propagate to the output; without a final
--      ORDER BY, Postgres can return rows in any order at all.
--
-- IF YOU FINISH EARLY
--   Rewrite with LATERAL (Postgres' CROSS APPLY):
--     FROM agencies ag
--     CROSS JOIN LATERAL (
--         SELECT ... FROM agency_vendor_spend avs
--         WHERE avs.agency_id = ag.agency_id
--         ORDER BY avs.vendor_spend DESC LIMIT 3
--     ) t
--   With 6 agencies and an index this can beat the window version, and it's the
--   direct translation of the T-SQL you'd have written.
-- ============================================================================
