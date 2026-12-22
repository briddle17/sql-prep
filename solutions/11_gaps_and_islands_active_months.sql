-- ============================================================================
-- SOLUTION 11 -- Gaps and islands: consecutive active months
-- ============================================================================
--
-- HINT
--   Three CTEs and you're done:
--     1. monthly  -- DISTINCT (vendor, month) + the month's spend
--     2. keyed    -- month_num - row_number() OVER (PARTITION BY vendor
--                                                   ORDER BY month)
--                    = the island key (a constant within a run)
--     3. islands  -- GROUP BY vendor, island_key -> min/max month, count, sum
--   Part B is then just window functions over the islands.
-- ============================================================================


-- --- A: the islands ----------------------------------------------------------

WITH monthly AS (
    SELECT vendor_id,
           date_trunc('month', payment_date)::date AS activity_month,
           sum(amount)                             AS month_spend
    FROM payments
    WHERE status = 'settled'
    GROUP BY 1, 2
),
keyed AS (
    SELECT m.*,
           -- month ordinal minus its position in the vendor's sequence:
           -- constant for consecutive months, jumps at every gap
             (extract(year FROM m.activity_month) * 12
            + extract(month FROM m.activity_month))::int
           - row_number() OVER (PARTITION BY m.vendor_id
                                ORDER BY m.activity_month)::int
               AS island_key
    FROM monthly m
),
islands AS (
    SELECT vendor_id,
           island_key,
           min(activity_month) AS island_start,
           max(activity_month) AS island_end,
           count(*)            AS months_in_island,
           sum(month_spend)    AS island_spend
    FROM keyed
    GROUP BY vendor_id, island_key
)
SELECT v.vendor_name,
       row_number() OVER (PARTITION BY i.vendor_id
                          ORDER BY i.island_start) AS island_seq,
       i.island_start,
       i.island_end,
       i.months_in_island,
       i.island_spend
FROM islands i
JOIN vendors v ON v.vendor_id = i.vendor_id
ORDER BY v.vendor_name, i.island_start;


-- --- B: longest streak per vendor --------------------------------------------

WITH monthly AS (
    SELECT vendor_id,
           date_trunc('month', payment_date)::date AS activity_month
    FROM payments
    WHERE status = 'settled'
    GROUP BY 1, 2
),
keyed AS (
    SELECT vendor_id,
           activity_month,
             (extract(year FROM activity_month) * 12
            + extract(month FROM activity_month))::int
           - row_number() OVER (PARTITION BY vendor_id
                                ORDER BY activity_month)::int AS island_key
    FROM monthly
),
islands AS (
    SELECT vendor_id,
           min(activity_month) AS island_start,
           max(activity_month) AS island_end,
           count(*)            AS months_in_island
    FROM keyed
    GROUP BY vendor_id, island_key
),
with_gaps AS (
    SELECT i.*,
           -- months between the end of the previous island and this island's start
           ( (extract(year FROM i.island_start) * 12 + extract(month FROM i.island_start))
           - (extract(year FROM lag(i.island_end) OVER w) * 12
            + extract(month FROM lag(i.island_end) OVER w))
           - 1 )::int                                   AS gap_before_months,
           count(*) OVER (PARTITION BY i.vendor_id)      AS island_count,
           row_number() OVER (PARTITION BY i.vendor_id
                              ORDER BY i.months_in_island DESC, i.island_start)
                                                         AS longest_rn
    FROM islands i
    WINDOW w AS (PARTITION BY i.vendor_id ORDER BY i.island_start)
),
gap_summary AS (
    SELECT vendor_id, max(gap_before_months) AS largest_gap_months
    FROM with_gaps
    GROUP BY vendor_id
)
SELECT v.vendor_name,
       wg.months_in_island AS longest_streak_months,
       wg.island_start     AS streak_start,
       wg.island_end       AS streak_end,
       wg.island_count,
       gs.largest_gap_months
FROM with_gaps wg
JOIN gap_summary gs ON gs.vendor_id = wg.vendor_id
JOIN vendors     v  ON v.vendor_id  = wg.vendor_id
WHERE wg.longest_rn = 1
ORDER BY longest_streak_months DESC, v.vendor_name;


-- ============================================================================
-- WHY THIS MATTERS
-- ============================================================================
-- Gaps-and-islands is the canonical "hard" SQL interview pattern. It shows up as
-- consecutive login days, uninterrupted subscription months, continuous
-- delinquency streaks, contiguous ranges of free seat numbers, and sessionising
-- events. One trick, many disguises -- learn it once.
--
-- WHY THE TRICK WORKS (be able to explain this, not just type it)
--   Take months 1, 2, 3, 7, 8:
--     month_num      1   2   3   7   8
--     row_number     1   2   3   4   5
--     difference     0   0   0   3   3
--   Inside a consecutive run both sides increment by 1, so the difference is
--   constant. At a gap, month_num jumps but row_number doesn't, so the
--   difference steps up and never returns. Each distinct difference value
--   therefore identifies exactly one run. The VALUE of the key is meaningless --
--   only its constancy matters -- so never display it.
--
-- SIX THINGS THAT BITE
--   1. Not de-duplicating to one row per (vendor, month) FIRST. row_number over
--      raw payments counts payments, not months, and the difference is garbage.
--      The DISTINCT/GROUP BY step is load-bearing.
--   2. Subtracting dates to measure months. `island_start - prev_end` gives
--      DAYS, so a one-month gap reads as 28-31 depending on the month. Convert
--      to a month ordinal (year*12 + month) and subtract integers.
--   3. Forgetting PARTITION BY vendor_id on the row_number -- one global
--      sequence silently merges all vendors into nonsense islands.
--   4. extract() returns NUMERIC. Mixing it into integer arithmetic works but
--      your output column type is numeric, so `months_in_island` comparisons and
--      JSON exports look odd. ::int the whole expression.
--   5. The gap definition is off-by-one bait. From an island ending in Jan to
--      one starting in Apr, the MISSING months are Feb and Mar: that's
--      (4 - 1) - 1 = 2. Without the `- 1` you report 3, which is the distance
--      between the endpoints, not the gap. Decide which you mean and label it.
--   6. Part B needs TWO different per-vendor aggregations (the longest island,
--      and the max gap) at different grains. Trying to do both in one GROUP BY
--      forces you to pick one, which is why there's a separate gap_summary CTE.
--
-- THE ALTERNATIVE (mention it, it reads as depth)
--   You can also build islands with a "new group starts here" flag:
--     lag(activity_month) OVER w <> activity_month - INTERVAL '1 month'
--   then take a running sum() of that boolean-as-int as the group id. It handles
--   non-uniform steps (e.g. "within 30 days of the last event") that the
--   row_number trick can't, because that trick assumes a fixed step size. For
--   sessionisation by time gap, the running-sum version is the one you need.
-- ============================================================================
