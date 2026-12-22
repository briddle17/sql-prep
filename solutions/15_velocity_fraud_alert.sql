-- ============================================================================
-- SOLUTION 15 -- Burst / velocity fraud alert rule
-- ============================================================================
--
-- HINT
--   Part A is one window definition reused three times:
--       WINDOW w AS (PARTITION BY vendor_id ORDER BY created_at
--                    RANGE BETWEEN INTERVAL '60 minutes' PRECEDING AND CURRENT ROW)
--   count(*) OVER w and sum(amount) OVER w give you the velocity. Compute them
--   over ALL payments, then filter in an outer level -- window functions can't
--   live in WHERE, and filtering first would destroy the window.
--
--   Part B is gaps-and-islands again (drill 11), but with a TIME gap instead of
--   a fixed month step -- so use the running-sum-of-a-flag form, not the
--   row_number-difference form.
-- ============================================================================


-- --- A: alerting payments ----------------------------------------------------

WITH velocity AS (
    SELECT p.payment_id,
           p.vendor_id,
           p.account_id,
           p.created_at,
           p.amount,
           extract(hour FROM p.created_at AT TIME ZONE 'UTC')::int AS hour_of_day,
           count(*)      OVER w AS trailing_60m_count,
           sum(p.amount) OVER w AS trailing_60m_amount,
           extract(epoch FROM (p.created_at
                               - lag(p.created_at) OVER (PARTITION BY p.vendor_id
                                                         ORDER BY p.created_at)))
               / 60.0            AS mins_since_prev
    FROM payments p
    WINDOW w AS (
        PARTITION BY p.vendor_id
        ORDER BY p.created_at
        RANGE BETWEEN INTERVAL '60 minutes' PRECEDING AND CURRENT ROW
    )
)
SELECT
    v.payment_id,
    ve.vendor_name,
    ac.account_name,
    v.created_at,
    v.hour_of_day,
    v.amount,
    v.trailing_60m_count,
    v.trailing_60m_amount,
    round(v.mins_since_prev::numeric, 1) AS mins_since_prev,
    CASE
        WHEN v.trailing_60m_count >= 8 OR v.trailing_60m_amount >= 50000
        THEN 'HIGH' ELSE 'MEDIUM'
    END                                  AS severity
FROM velocity v
JOIN vendors  ve ON ve.vendor_id  = v.vendor_id
JOIN accounts ac ON ac.account_id = v.account_id
WHERE v.trailing_60m_count  >= 5
  AND v.trailing_60m_amount >= 10000
  AND (v.hour_of_day < 6 OR v.hour_of_day >= 20)
ORDER BY v.trailing_60m_count DESC, v.created_at;


-- --- B: one row per burst ----------------------------------------------------

WITH velocity AS (
    SELECT p.payment_id,
           p.vendor_id,
           p.created_at,
           p.amount,
           extract(hour FROM p.created_at AT TIME ZONE 'UTC')::int AS hour_of_day,
           count(*)      OVER w AS trailing_60m_count,
           sum(p.amount) OVER w AS trailing_60m_amount
    FROM payments p
    WINDOW w AS (
        PARTITION BY p.vendor_id
        ORDER BY p.created_at
        RANGE BETWEEN INTERVAL '60 minutes' PRECEDING AND CURRENT ROW
    )
),
alerts AS (
    SELECT payment_id, vendor_id, created_at, amount,
           CASE WHEN trailing_60m_count >= 8 OR trailing_60m_amount >= 50000
                THEN 'HIGH' ELSE 'MEDIUM' END AS severity
    FROM velocity
    WHERE trailing_60m_count  >= 5
      AND trailing_60m_amount >= 10000
      AND (hour_of_day < 6 OR hour_of_day >= 20)
),
flagged AS (
    SELECT a.*,
           -- 1 exactly where a new burst begins, 0 inside an ongoing one
           CASE
               WHEN lag(a.created_at) OVER w IS NULL
                 OR a.created_at - lag(a.created_at) OVER w > INTERVAL '60 minutes'
               THEN 1 ELSE 0
           END AS is_new_burst
    FROM alerts a
    WINDOW w AS (PARTITION BY a.vendor_id ORDER BY a.created_at)
),
bursts AS (
    SELECT f.*,
           -- running sum of the flag = a stable burst id within the vendor
           sum(f.is_new_burst) OVER (PARTITION BY f.vendor_id
                                     ORDER BY f.created_at
                                     ROWS UNBOUNDED PRECEDING) AS burst_id
    FROM flagged f
)
SELECT
    v.vendor_name,
    min(b.created_at)                       AS burst_start,
    max(b.created_at)                       AS burst_end,
    round(extract(epoch FROM (max(b.created_at) - min(b.created_at)))::numeric / 60.0, 1)
                                            AS duration_minutes,
    count(*)                                AS payment_count,
    sum(b.amount)                           AS total_amount,
    max(b.severity)                         AS max_severity   -- 'MEDIUM' < 'HIGH'
FROM bursts b
JOIN vendors v ON v.vendor_id = b.vendor_id
GROUP BY v.vendor_name, b.vendor_id, b.burst_id
ORDER BY total_amount DESC;


-- ============================================================================
-- WHY THIS MATTERS
-- ============================================================================
-- Velocity rules are the entry-level fraud control at every processor and bank,
-- and "count the events in a trailing time window, per entity" is their whole
-- shape. This drill is also the capstone: it needs frames (07), LAG (10), and
-- islands (11) in one query.
--
-- SEVEN THINGS THAT BITE
--   1. ROWS instead of RANGE. `ROWS BETWEEN 4 PRECEDING AND CURRENT ROW` counts
--      four previous ROWS no matter how far back in time they are. A vendor paid
--      once a week would show a trailing count of 5 spanning a month and fire
--      constantly. RANGE with an interval is anchored to the clock. This is the
--      single most important sentence in the drill.
--   2. RANGE with an interval requires a single date/timestamp ORDER BY column.
--      Adding payment_id as a tiebreaker to that ORDER BY makes the RANGE frame
--      ILLEGAL ("RANGE with offset PRECEDING/FOLLOWING requires exactly one
--      ORDER BY column"). You must live with ties being treated as peers -- in a
--      velocity window that's actually correct: simultaneous payments should all
--      see each other.
--   3. Filtering before windowing. Putting the hour-of-day condition in the
--      velocity CTE's WHERE removes the daytime payments from the window, which
--      changes every trailing count. Compute the window over everything, filter
--      afterwards. Same reason you can't put the count threshold in WHERE --
--      window functions are evaluated after WHERE, so it's a syntax error that
--      saves you from a logic error.
--   4. Forgetting PARTITION BY vendor_id -- you'd be counting the trailing hour
--      of ALL payments across all vendors, which at this volume alerts on
--      everything and means nothing.
--   5. Part B must use the running-sum form of gaps-and-islands, not the
--      row_number-difference trick from drill 11. That trick assumes a FIXED
--      step (consecutive integers); here the step is "within 60 minutes",
--      which is variable. Reaching for the wrong islands variant is the mistake
--      this part is designed to surface.
--   6. `ROWS UNBOUNDED PRECEDING` on the running sum -- the default RANGE frame
--      would lump same-timestamp rows together and could assign two bursts the
--      same id, or merge them. For any running sum used as a GROUP ID, always
--      write ROWS.
--   7. extract(hour FROM timestamptz) depends on the session TimeZone, so the
--      same query gives different alerts for the same data in different
--      sessions. `AT TIME ZONE 'UTC'` makes it deterministic. In production
--      you'd use the vendor's or the processor's local zone -- but you'd choose
--      it explicitly. "Which time zone is business hours in?" is a genuinely
--      good question to ask an interviewer.
--
-- WHAT THE SELF-CHECK TEACHES
--   Vendor 7's burst (9 payments x ~6,000 = ~54,000 inside 40 minutes, at 02:00)
--   clears every threshold and should come back HIGH.
--   Vendor 11's burst (6 payments x ~1,100 = ~6,600) clears the COUNT threshold
--   and the hour test but fails the 10,000 amount threshold -- so it does not
--   alert. That is the rule working as specified, and it's the real lesson:
--   AND-ing a count rule with an amount rule suppresses low-value bursts, which
--   is exactly how card-testing attacks (many tiny authorisations) slip past
--   naive velocity rules. A production rule set runs several rules in parallel
--   with different thresholds rather than one conjunction. Say that in an
--   interview and you'll sound like you've worked in risk.
--
-- IF YOU FINISH EARLY
--   Add a distinct-account dimension: count(DISTINCT account_id) in the trailing
--   window. You'll find Postgres won't let you -- COUNT(DISTINCT x) is not
--   supported as a window function. Work out how you'd get it anyway (hint:
--   self-join with a range predicate, or a LATERAL subquery per row). Knowing
--   that limitation, and the workaround, is a real interview differentiator.
-- ============================================================================
