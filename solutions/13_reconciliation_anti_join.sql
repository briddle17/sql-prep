-- ============================================================================
-- SOLUTION 13 -- Ledger <-> settlement reconciliation
-- ============================================================================
--
-- HINT
--   Collapse each side to one row per payment_id FIRST (a payment could in
--   principle have several ledger lines). Then FULL OUTER JOIN the two
--   one-row-per-payment sets, COALESCE the key, and classify with a CASE that
--   tests l.payment_id IS NULL / s.payment_id IS NULL / amounts IS DISTINCT FROM.
-- ============================================================================


-- --- A: exception list -------------------------------------------------------

WITH led AS (
    SELECT payment_id, sum(amount) AS ledger_amount
    FROM ledger_entries
    GROUP BY payment_id
),
settled AS (
    SELECT payment_id, sum(settled_amount) AS settled_amount
    FROM settlements
    GROUP BY payment_id
),
recon AS (
    SELECT COALESCE(l.payment_id, s.payment_id) AS payment_id,
           l.payment_id                        AS ledger_key,
           s.payment_id                        AS settled_key,
           l.ledger_amount,
           s.settled_amount
    FROM led l
    FULL OUTER JOIN settled s ON s.payment_id = l.payment_id
)
SELECT
    r.payment_id,
    CASE
        WHEN r.settled_key IS NULL THEN 'MISSING_SETTLEMENT'
        WHEN r.ledger_key  IS NULL THEN 'MISSING_LEDGER'
        ELSE 'AMOUNT_MISMATCH'
    END                                              AS break_type,
    r.ledger_amount,
    r.settled_amount,
    r.ledger_amount - r.settled_amount               AS variance,
    v.vendor_name,
    ag.agency_name,
    p.status                                         AS payment_status
FROM recon r
JOIN payments p  ON p.payment_id  = r.payment_id
JOIN vendors  v  ON v.vendor_id   = p.vendor_id
JOIN accounts ac ON ac.account_id = p.account_id
JOIN agencies ag ON ag.agency_id  = ac.agency_id
WHERE r.ledger_key  IS NULL
   OR r.settled_key IS NULL
   OR r.ledger_amount IS DISTINCT FROM r.settled_amount
ORDER BY abs(r.ledger_amount - r.settled_amount) DESC NULLS LAST,
         r.payment_id;


-- --- B: close summary --------------------------------------------------------

WITH led AS (
    SELECT payment_id, sum(amount) AS ledger_amount
    FROM ledger_entries GROUP BY payment_id
),
settled AS (
    SELECT payment_id, sum(settled_amount) AS settled_amount
    FROM settlements GROUP BY payment_id
),
breaks AS (
    SELECT CASE
               WHEN s.payment_id IS NULL THEN 'MISSING_SETTLEMENT'
               WHEN l.payment_id IS NULL THEN 'MISSING_LEDGER'
               ELSE 'AMOUNT_MISMATCH'
           END                 AS break_type,
           l.ledger_amount,
           s.settled_amount
    FROM led l
    FULL OUTER JOIN settled s ON s.payment_id = l.payment_id
    WHERE l.payment_id IS NULL
       OR s.payment_id IS NULL
       OR l.ledger_amount IS DISTINCT FROM s.settled_amount
)
SELECT
    COALESCE(break_type, 'TOTAL')                                  AS break_type,
    count(*)                                                       AS payment_count,
    COALESCE(sum(ledger_amount),  0)                               AS total_ledger,
    COALESCE(sum(settled_amount), 0)                               AS total_settled,
    COALESCE(sum(ledger_amount), 0) - COALESCE(sum(settled_amount), 0)
                                                                   AS net_variance,
    sum(abs(COALESCE(ledger_amount, 0) - COALESCE(settled_amount, 0)))
                                                                   AS abs_variance
FROM breaks
GROUP BY ROLLUP (break_type)
ORDER BY (break_type IS NULL), break_type;


-- ============================================================================
-- WHY THIS MATTERS
-- ============================================================================
-- Reconciliation IS the job in payments, AR/AP, and banking ops. If you can
-- write the three-way break classification cleanly, you can do most of what a
-- payments analytics engineer does on a Monday. It's also the one interview
-- question where FULL OUTER JOIN is the right answer rather than a code smell.
--
-- SEVEN THINGS THAT BITE
--   1. After a FULL OUTER JOIN, BOTH sides' keys can be NULL -- on different
--      rows. Selecting l.payment_id alone loses the settlement-only breaks
--      entirely, and they're the scariest kind (money moved that nobody booked).
--      COALESCE(l.payment_id, s.payment_id) is mandatory.
--   2. Classify on the KEY being null, not the AMOUNT being null. A legitimate
--      0.00 or NULL amount on a present row would be misclassified as missing.
--      That's why the recon CTE keeps ledger_key/settled_key separately from the
--      amounts -- it looks redundant and it is not.
--   3. `l.amount <> s.amount` silently drops every row where either side is
--      NULL, which means your AMOUNT_MISMATCH bucket quietly excludes the
--      missing-side rows AND any NULL amount. IS DISTINCT FROM treats NULL as a
--      comparable value and returns true/false, never NULL. In T-SQL you'd be
--      writing the three-part OR by hand.
--   4. Predicates in ON vs WHERE. A condition in the ON clause of an outer join
--      filters the JOIN, not the result -- `ON s.payment_id = l.payment_id AND
--      l.amount <> s.amount` would still emit unmatched rows for every matching
--      payment, inflating the exception list enormously. Anti-join conditions go
--      in WHERE. This is the single most common outer-join error.
--   5. Grain. If a payment has two ledger lines, joining the raw tables fans out
--      and the "variance" is computed against a duplicated amount. Aggregate
--      each side to one row per key BEFORE the join, every time, even when you
--      believe it's already unique.
--   6. abs(NULL) is NULL, and in `ORDER BY ... DESC` Postgres puts NULLs FIRST
--      by default -- so every missing-side break would sort to the top ahead of
--      the biggest real variance. `DESC NULLS LAST` is doing real work here.
--      T-SQL's default is the opposite, which is exactly why this bites.
--   7. In the summary, variance and abs_variance are different questions. Net
--      variance can be near zero while a million dollars of offsetting breaks
--      hide inside it. Report both -- auditors ask for the absolute number.
--
-- POSTGRES NOTES
--   * GROUP BY ROLLUP (break_type) adds the TOTAL row; the rollup row has
--     break_type = NULL, which is why you need COALESCE for the label and
--     `ORDER BY (break_type IS NULL)` to pin it to the bottom. GROUPING(x) = 1
--     is the rigorous way to tell a rollup NULL from a data NULL.
--   * The whole thing can also be written as
--     `SELECT ... FROM led FULL JOIN settled USING (payment_id)` -- USING
--     automatically merges the key column so it's never NULL, which removes
--     trap #1 but also removes your ability to tell WHICH side was missing.
--     Convenient, and wrong for this problem. Know why.
-- ============================================================================
