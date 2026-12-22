-- ============================================================================
-- SOLUTION 06 -- Latest status per payment
-- ============================================================================
--
-- HINT
--   DISTINCT ON (payment_id) keeps the FIRST row per payment_id as seen by the
--   ORDER BY. So to get the latest event, order by
--   payment_id, event_time DESC, event_id DESC -- the DISTINCT ON column comes
--   first, then your "which one wins" ordering.
--   The event_count can't come from the same DISTINCT ON scan: it needs a
--   count(*) OVER (PARTITION BY payment_id) added before the dedup.
-- ============================================================================


-- --- A1: DISTINCT ON ---------------------------------------------------------

SELECT DISTINCT ON (e.payment_id)
       e.payment_id,
       e.status                                            AS latest_status,
       e.event_time                                        AS latest_event_at,
       e.changed_by,
       count(*) OVER (PARTITION BY e.payment_id)           AS event_count
FROM payment_status_events e
JOIN payments p ON p.payment_id = e.payment_id
WHERE p.payment_date >= DATE '2026-10-01'
ORDER BY e.payment_id, e.event_time DESC, e.event_id DESC;


-- --- A2: ROW_NUMBER ----------------------------------------------------------

WITH ranked AS (
    SELECT e.payment_id,
           e.status,
           e.event_time,
           e.changed_by,
           row_number() OVER (PARTITION BY e.payment_id
                              ORDER BY e.event_time DESC, e.event_id DESC) AS rn,
           count(*)     OVER (PARTITION BY e.payment_id)                   AS event_count
    FROM payment_status_events e
    JOIN payments p ON p.payment_id = e.payment_id
    WHERE p.payment_date >= DATE '2026-10-01'
)
SELECT payment_id,
       status      AS latest_status,
       event_time  AS latest_event_at,
       changed_by,
       event_count
FROM ranked
WHERE rn = 1
ORDER BY payment_id;


-- --- B: stored vs derived mismatch -------------------------------------------

WITH latest AS (
    SELECT DISTINCT ON (payment_id)
           payment_id, status, event_time
    FROM payment_status_events
    ORDER BY payment_id, event_time DESC, event_id DESC
)
SELECT p.payment_id,
       p.status       AS stored_status,
       l.status       AS derived_status,
       l.event_time   AS latest_event_at
FROM payments p
JOIN latest l ON l.payment_id = p.payment_id
WHERE p.status IS DISTINCT FROM l.status
ORDER BY p.payment_id;


-- ============================================================================
-- WHY THIS MATTERS
-- ============================================================================
-- "Latest row per group" is THE most-asked analytics SQL question, in every
-- dialect. Being able to write it two ways and explain the tradeoff is a strong
-- signal; being able to name DISTINCT ON at all marks you as a Postgres user
-- rather than a T-SQL user visiting.
--
-- DISTINCT ON vs ROW_NUMBER -- what to actually say
--   * DISTINCT ON is shorter and, with a matching btree index on
--     (payment_id, event_time DESC), Postgres can often satisfy it with an
--     index scan -- typically faster for the plain "latest row" case.
--   * ROW_NUMBER is portable (it's the only option in T-SQL, BigQuery,
--     Snowflake) and generalises: rn <= 3 gives you the latest THREE per group,
--     which DISTINCT ON cannot express at all.
--   * Use DISTINCT ON for latest-one in Postgres; reach for ROW_NUMBER the
--     moment you need latest-N or want dialect-portable SQL.
--
-- FIVE THINGS THAT BITE
--   1. DISTINCT ON columns must be the LEADING ORDER BY columns. ORDER BY
--      event_time DESC alone is a hard error; it's not a warning you can ignore.
--   2. Without a tiebreaker, DISTINCT ON and ROW_NUMBER both pick an arbitrary
--      row among ties -- and they may pick DIFFERENT ones, so your two queries
--      disagree and you can't tell which is wrong. The duplicate 'settled'
--      events planted in this data exist to catch exactly that. event_id DESC
--      makes the ordering total.
--   3. count(*) OVER (PARTITION BY ...) is computed BEFORE DISTINCT ON applies
--      (window functions run before DISTINCT), which is why A1 can report the
--      full event_count from the single surviving row. That evaluation order is
--      worth knowing cold: WHERE -> GROUP BY -> HAVING -> WINDOW -> DISTINCT ->
--      ORDER BY -> LIMIT.
--   4. `p.status <> l.status` silently drops rows where either side is NULL.
--      `IS DISTINCT FROM` is the null-safe comparison, and Postgres gives it to
--      you natively -- T-SQL makes you write
--      `(a <> b OR (a IS NULL) <> (b IS NULL))`. Make IS DISTINCT FROM your
--      default for any comparison in a reconciliation context.
--   5. Filtering on p.payment_date requires the join to payments, which can
--      change the row count if payment_id ever didn't match -- it's a FK here,
--      so it can't, but check that assumption before relying on it.
--
-- IF YOU FINISH EARLY
--   Rewrite A1 as a LATERAL join: `FROM payments p, LATERAL (SELECT ... FROM
--   payment_status_events e WHERE e.payment_id = p.payment_id ORDER BY
--   e.event_time DESC LIMIT 1) l`. That's the Postgres form of CROSS APPLY, and
--   it is often the fastest of the three when you're starting from a filtered
--   set of payments.
-- ============================================================================
