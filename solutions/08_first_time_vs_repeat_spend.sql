-- ============================================================================
-- SOLUTION 08 -- First-time vs repeat vendor spend
-- ============================================================================
--
-- HINT
--   row_number() OVER (PARTITION BY vendor_id ORDER BY payment_date, payment_id)
--   = 1 marks the first payment per vendor. Equivalent and sometimes cleaner:
--   min(payment_date) OVER (PARTITION BY vendor_id) -- but that flags ALL
--   payments on the earliest date, so it needs the id tiebreaker too. Use
--   row_number when you need exactly one row; use min() OVER when you need the
--   value itself (e.g. days-since-first).
-- ============================================================================

WITH flagged AS (
    SELECT p.payment_id,
           p.vendor_id,
           p.amount,
           date_trunc('month', p.payment_date)::date AS payment_month,
           row_number() OVER (PARTITION BY p.vendor_id
                              ORDER BY p.payment_date, p.payment_id) = 1
               AS is_first_payment
    FROM payments p
    WHERE p.status = 'settled'
)
SELECT
    payment_month,
    sum(amount)                                                 AS total_spend,
    count(*)                                                    AS total_payments,
    COALESCE(sum(amount) FILTER (WHERE is_first_payment), 0)     AS first_time_spend,
    count(*)             FILTER (WHERE is_first_payment)         AS first_time_payments,
    COALESCE(sum(amount) FILTER (WHERE NOT is_first_payment), 0) AS repeat_spend,
    count(*)             FILTER (WHERE NOT is_first_payment)     AS repeat_payments,
    round(
        100.0 * COALESCE(sum(amount) FILTER (WHERE is_first_payment), 0)
        / NULLIF(sum(amount), 0),
        1
    )                                                            AS first_time_pct,
    count(DISTINCT vendor_id) FILTER (WHERE is_first_payment)     AS new_vendors,
    -- bonus
    round(avg(amount) FILTER (WHERE is_first_payment),     2)     AS avg_first_time_amt,
    round(avg(amount) FILTER (WHERE NOT is_first_payment), 2)     AS avg_repeat_amt
FROM flagged
GROUP BY payment_month
ORDER BY payment_month;


-- ============================================================================
-- WHY THIS MATTERS
-- ============================================================================
-- New-vs-returning is the same query for customers, cards, merchants, and
-- vendors, and it's how an interviewer checks that you know window functions
-- are evaluated per row but filtered one level up.
--
-- FIVE THINGS THAT BITE
--   1. You cannot write `WHERE row_number() OVER (...) = 1`. Window functions
--      are evaluated AFTER WHERE. This errors out, which is the good case --
--      the bad case is restructuring into something subtly different. Flag in a
--      CTE, consume it in the parent. Same rule for HAVING.
--   2. `min(payment_date) OVER (PARTITION BY vendor_id) = payment_date` flags
--      EVERY payment made on the vendor's first day -- if a vendor got two
--      payments that day, both count as first-time and your counts are
--      inflated. row_number() is exactly-one by construction.
--   3. The partition must NOT include payment_month. Partitioning by
--      (vendor_id, payment_month) would make every vendor "first-time" in every
--      month it appears -- a wrong answer that looks completely reasonable in
--      the output. This is the trap in this drill.
--   4. `FILTER (WHERE NOT is_first_payment)` -- if is_first_payment could ever
--      be NULL, NOT NULL is NULL and the row falls into neither bucket, so
--      first + repeat <> total. row_number() = 1 is never NULL so it's safe
--      here, but always sanity-check that your two buckets sum to the total.
--   5. The window scope is the whole FILTERED set. Because the CTE filters to
--      status = 'settled', "first payment" means first SETTLED payment. If a
--      vendor's genuinely-first payment failed, this calls their second payment
--      the first. Whether that's right depends on the question -- state the
--      reading, and know that moving the status filter out of the CTE and into
--      the outer query changes the answer.
--
-- POSTGRES NOTE
--   `row_number() OVER (...) = 1` returns a real boolean you can select
--   directly and feed to FILTER (WHERE flag) with no `= true`. T-SQL has no
--   boolean type, so the habit there is CASE WHEN rn = 1 THEN 1 ELSE 0 END and
--   SUM() over it. Dropping that habit makes Postgres aggregates much shorter.
-- ============================================================================
