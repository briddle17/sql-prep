-- ============================================================================
-- SOLUTION 14 -- Funnel: authorized -> settled -> disputed
-- ============================================================================
--
-- HINT
--   Flatten the event trail to ONE row per payment carrying three timestamps:
--       min(event_time) FILTER (WHERE status = 'authorized') AS authorized_at
--       min(event_time) FILTER (WHERE status = 'settled')    AS settled_at
--       min(event_time) FILTER (WHERE status = 'disputed')   AS disputed_at
--   That single GROUP BY payment_id both de-duplicates the retry events and
--   gives you the earliest of each stage. Then enforce the ordering with
--   `settled_at >= authorized_at` rather than just `settled_at IS NOT NULL`.
-- ============================================================================


-- --- A: funnel by month and method -------------------------------------------

WITH stage_times AS (
    SELECT e.payment_id,
           min(e.event_time) FILTER (WHERE e.status = 'authorized') AS authorized_at,
           min(e.event_time) FILTER (WHERE e.status = 'settled')    AS settled_at,
           min(e.event_time) FILTER (WHERE e.status = 'disputed')   AS disputed_at
    FROM payment_status_events e
    GROUP BY e.payment_id
),
staged AS (
    SELECT st.payment_id,
           p.method,
           p.amount,
           date_trunc('month', st.authorized_at)::date AS auth_month,
           st.authorized_at,
           -- ordering enforced here: a stage only counts if it came AFTER the last
           (st.settled_at IS NOT NULL
            AND st.settled_at >= st.authorized_at)                AS reached_settled,
           (st.settled_at IS NOT NULL
            AND st.settled_at >= st.authorized_at
            AND st.disputed_at IS NOT NULL
            AND st.disputed_at >= st.settled_at)                  AS reached_disputed,
           extract(epoch FROM (st.settled_at - st.authorized_at)) / 86400.0
                                                                  AS days_to_settle
    FROM stage_times st
    JOIN payments p ON p.payment_id = st.payment_id
    WHERE st.authorized_at IS NOT NULL
)
SELECT
    auth_month,
    method,
    count(*)                                                AS authorized_count,
    count(*) FILTER (WHERE reached_settled)                 AS settled_count,
    count(*) FILTER (WHERE reached_disputed)                AS disputed_count,
    sum(amount)                                             AS authorized_amount,
    COALESCE(sum(amount) FILTER (WHERE reached_settled), 0) AS settled_amount,
    round(100.0 * count(*) FILTER (WHERE reached_settled)
          / NULLIF(count(*), 0), 2)                         AS auth_to_settled_pct,
    round(100.0 * count(*) FILTER (WHERE reached_disputed)
          / NULLIF(count(*) FILTER (WHERE reached_settled), 0), 2)
                                                            AS settled_to_disp_pct,
    round(100.0 * count(*) FILTER (WHERE reached_disputed)
          / NULLIF(count(*), 0), 2)                         AS auth_to_disp_pct,
    round(
        percentile_cont(0.5) WITHIN GROUP (ORDER BY days_to_settle)
            FILTER (WHERE reached_settled)::numeric,
        2)                                                  AS median_days_to_settle
FROM staged
WHERE auth_month >= DATE '2026-01-01'
  AND auth_month <  DATE '2027-01-01'
GROUP BY auth_month, method
ORDER BY auth_month, method;


-- --- B: vertical funnel summary ----------------------------------------------

WITH stage_times AS (
    SELECT payment_id,
           min(event_time) FILTER (WHERE status = 'authorized') AS authorized_at,
           min(event_time) FILTER (WHERE status = 'settled')    AS settled_at,
           min(event_time) FILTER (WHERE status = 'disputed')   AS disputed_at
    FROM payment_status_events
    GROUP BY payment_id
),
staged AS (
    SELECT (settled_at IS NOT NULL AND settled_at >= authorized_at) AS reached_settled,
           (settled_at IS NOT NULL AND settled_at >= authorized_at
            AND disputed_at IS NOT NULL AND disputed_at >= settled_at)
                                                                   AS reached_disputed
    FROM stage_times
    WHERE authorized_at >= TIMESTAMPTZ '2026-01-01'
      AND authorized_at <  TIMESTAMPTZ '2027-01-01'
),
counts AS (
    SELECT 1 AS stage_order, 'authorized' AS stage_name, count(*) AS payments FROM staged
    UNION ALL
    SELECT 2, 'settled',  count(*) FILTER (WHERE reached_settled)  FROM staged
    UNION ALL
    SELECT 3, 'disputed', count(*) FILTER (WHERE reached_disputed) FROM staged
)
SELECT
    stage_order,
    stage_name,
    payments,
    round(100.0 * payments
          / NULLIF(first_value(payments) OVER (ORDER BY stage_order), 0), 2)
                                                        AS pct_of_top,
    round(100.0 * payments
          / NULLIF(lag(payments) OVER (ORDER BY stage_order), 0), 2)
                                                        AS pct_of_previous
FROM counts
ORDER BY stage_order;


-- ============================================================================
-- WHY THIS MATTERS
-- ============================================================================
-- Funnels are the standard analytics-engineer question, and the payments
-- version (auth -> capture -> settle -> dispute -> recover) is the one these
-- teams live in. What separates a good answer is handling event ORDER and
-- duplicate events without being told to.
--
-- SEVEN THINGS THAT BITE
--   1. Counting a stage as "reached" just because the event EXISTS. Real event
--      tables contain out-of-order and replayed rows -- a 'settled' event
--      timestamped before the 'authorized' event is a data-quality bug, and
--      counting it inflates conversion above what's possible. The >= chain is
--      the whole difference between a funnel and a set of unrelated counts.
--   2. Not de-duplicating. The duplicate 'settled' events planted in this data
--      (every 37th payment_id) would double-count those payments if you joined
--      the event table three times instead of flattening it once. After
--      flattening with min(...) FILTER, duplicates are structurally impossible.
--   3. Joining the events table to itself three times. It works, it's slow, and
--      every join multiplies the row count if any stage repeats. One GROUP BY
--      payment_id with three FILTERed MINs is one scan and cannot fan out.
--   4. Cohorting by the wrong date. The prompt says month of AUTHORIZATION. Use
--      payment_date and a payment authorized on Jan 31 but settled Feb 2 lands
--      in a different bucket than its own conversion -- and the denominators
--      shift under you. Always cohort a funnel by the TOP-of-funnel event time.
--   5. Denominators. settled_to_disp_pct divides by settled_count, which can be
--      0 for a thin month/method slice -> NULLIF or the query dies. auth_to_disp
--      divides by the top of the funnel. Three rates, three different
--      denominators; mislabelling them is a correctness bug people miss in
--      review because the numbers still look plausible.
--   6. timestamptz - timestamptz is an INTERVAL. round() won't take it and
--      percentile_cont can't average it into days. extract(epoch FROM ...)/86400
--      converts to a numeric day count -- and the result of extract is
--      double precision, so you still need ::numeric before round(x, 2).
--   7. FILTER works on ordered-set aggregates too -- `percentile_cont(0.5)
--      WITHIN GROUP (ORDER BY x) FILTER (WHERE flag)` is valid and the FILTER
--      goes after WITHIN GROUP. Most people don't know that and write a CASE
--      inside the ORDER BY instead, which silently includes NULLs in the
--      ordering.
--
-- MONOTONICITY CHECK
--   Run this after part A; it must return zero rows:
--     ... WHERE settled_count > authorized_count OR disputed_count > settled_count
--   Build that habit. Any funnel that violates it is wrong, and it's the first
--   thing a sharp interviewer will test.
-- ============================================================================
