-- ============================================================================
-- SOLUTION 04 -- Duplicate payment detection
-- ============================================================================
--
-- HINT
--   Self-join payments to payments on the natural key (account, vendor, amount),
--   then kill the mirror rows with an ordering predicate on the join itself:
--       AND (a.payment_date, a.payment_id) < (b.payment_date, b.payment_id)
--   That row-comparison tuple is one predicate that both de-mirrors the pair AND
--   defines which one is "first". Then bound the window with b.payment_date -
--   a.payment_date <= 3.
-- ============================================================================

SELECT
    v.vendor_name,
    ac.account_name,
    a.amount,
    a.payment_id                       AS first_payment_id,
    a.payment_date                     AS first_date,
    a.status                           AS first_status,
    b.payment_id                       AS second_payment_id,
    b.payment_date                     AS second_date,
    b.status                           AS second_status,
    (b.payment_date - a.payment_date)  AS days_apart
FROM payments a
JOIN payments b
  ON  b.account_id = a.account_id
  AND b.vendor_id  = a.vendor_id
  AND b.amount     = a.amount
  -- tuple comparison: de-duplicates the mirror AND orders the pair in one go
  AND (a.payment_date, a.payment_id) < (b.payment_date, b.payment_id)
  AND b.payment_date - a.payment_date <= 3
JOIN vendors  v  ON v.vendor_id  = a.vendor_id
JOIN accounts ac ON ac.account_id = a.account_id
ORDER BY a.amount DESC, a.payment_date;


-- ============================================================================
-- ALTERNATIVE -- window-function version (scales better, asked as a follow-up)
-- ============================================================================
-- The self-join is O(n^2) within each (account, vendor, amount) group. On a real
-- payments table you'd use LAG within the group instead -- one pass, no join:

-- WITH flagged AS (
--     SELECT p.*,
--            lag(p.payment_id)   OVER w AS prev_payment_id,
--            lag(p.payment_date) OVER w AS prev_date,
--            lag(p.status)       OVER w AS prev_status
--     FROM payments p
--     WINDOW w AS (PARTITION BY p.account_id, p.vendor_id, p.amount
--                  ORDER BY p.payment_date, p.payment_id)
-- )
-- SELECT v.vendor_name, ac.account_name, f.amount,
--        f.prev_payment_id AS first_payment_id,
--        f.prev_date       AS first_date,
--        f.prev_status     AS first_status,
--        f.payment_id      AS second_payment_id,
--        f.payment_date    AS second_date,
--        f.status          AS second_status,
--        (f.payment_date - f.prev_date) AS days_apart
-- FROM flagged f
-- JOIN vendors  v  ON v.vendor_id   = f.vendor_id
-- JOIN accounts ac ON ac.account_id = f.account_id
-- WHERE f.prev_date IS NOT NULL
--   AND f.payment_date - f.prev_date <= 3
-- ORDER BY f.amount DESC, f.prev_date;
--
-- NOTE the behaviour difference: with three payments 0, 2 and 4 days apart, the
-- self-join reports pairs (1,2) and (2,3) AND (1,3)-if-within-3; the LAG version
-- only reports CONSECUTIVE pairs. For a duplicate-payment control, consecutive
-- pairs are usually what you want. Know the difference and name it.


-- ============================================================================
-- WHY THIS MATTERS
-- ============================================================================
-- Duplicate payment detection is a live control at every AP shop, and it is the
-- interview question for "can you write a self-join without producing garbage".
-- The whole thing hinges on one predicate.
--
-- FOUR THINGS THAT BITE
--   1. a.payment_id <> b.payment_id is NOT enough. It removes self-pairing but
--      still returns (A,B) and (B,A) -- doubling every row. You need a strict
--      ordering (<), not just inequality.
--   2. Ordering on payment_date alone breaks on same-day duplicates: two
--      payments on 2026-05-19 compare equal, so `a.payment_date <
--      b.payment_date` drops them entirely -- and the planted vendor-8 pair IS
--      same-day. The tuple (date, id) is what makes the tie-break total.
--   3. abs(a.payment_date - b.payment_date) <= 3 is correct but redundant once
--      the join is ordered -- and writing abs() tempts you into dropping the
--      ordering predicate. Order first, then the difference is non-negative by
--      construction.
--   4. "Within 3 days" is inclusive of 0. An interviewer may mean strictly
--      different days; ask, or state your reading in a comment.
--
-- POSTGRES NOTE
--   Row-value comparison -- (x, y) < (a, b) -- is standard SQL and works in
--   T-SQL only in very limited forms. In Postgres it compares
--   lexicographically, exactly like a composite ORDER BY, and it's the cleanest
--   way to express "strictly earlier in a total ordering".
--
--   date - date -> integer (days). timestamp - timestamp -> interval. Mixing
--   those two up is the single most common T-SQL-to-Postgres date error; if you
--   need days from timestamps: extract(epoch from (b - a)) / 86400.
-- ============================================================================
