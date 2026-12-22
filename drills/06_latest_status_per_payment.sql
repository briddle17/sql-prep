-- ============================================================================
-- DRILL 06 -- Latest status per payment        Week 2 - Windows | target: 12 min
-- Pattern: DISTINCT ON  vs  ROW_NUMBER() = 1  (write BOTH)
-- ============================================================================
--
-- SCENARIO
--   payments.status is a denormalised convenience column. The source of truth
--   is the append-only payment_status_events table. Reporting needs the current
--   status derived from the event trail -- and needs to know where the two
--   disagree.
--
-- PROMPT (part A)
--   For every payment, find its LATEST status event (most recent event_time;
--   break ties on the higher event_id). Return:
--     payment_id, the latest status, when it happened, who changed it, and how
--     many status events that payment has in total.
--   Restrict to payments made on or after 2026-10-01 so the output stays
--   readable. Order by payment_id.
--
--   Write this TWICE in the file below:
--     A1. using DISTINCT ON
--     A2. using ROW_NUMBER() ... WHERE rn = 1
--   Both must return identical rows. Time yourself on each separately.
--
-- PROMPT (part B)
--   Then write a third query: list any payment where the derived latest status
--   does NOT equal payments.status. Return payment_id, payments.status as
--   stored_status, the derived latest status, and the event time.
--
-- EXPECTED OUTPUT COLUMNS (part A)
--   payment_id      bigint
--   latest_status   text
--   latest_event_at timestamptz
--   changed_by      text
--   event_count     bigint   total events for that payment
--
-- EXPECTED OUTPUT COLUMNS (part B)
--   payment_id      bigint
--   stored_status   text
--   derived_status  text
--   latest_event_at timestamptz
--
-- CONSTRAINTS
--   * Exactly one row per payment in part A.
--   * The data contains payments with a duplicated 'settled' event logged 11
--     minutes apart by a retry job (every 37th payment_id). Your tie-break must
--     be deterministic, and the event_count must reflect the real count
--     including the duplicate.
--
-- WATCH FOR (T-SQL habits)
--   DISTINCT ON has no T-SQL equivalent -- its columns MUST be the leading
--   columns of the ORDER BY, or Postgres errors out.
-- ============================================================================


-- YOUR QUERY BELOW -- A1: DISTINCT ON
-- ----------------------------------------------------------------------------



-- YOUR QUERY BELOW -- A2: ROW_NUMBER
-- ----------------------------------------------------------------------------



-- YOUR QUERY BELOW -- B: stored vs derived mismatch
-- ----------------------------------------------------------------------------
