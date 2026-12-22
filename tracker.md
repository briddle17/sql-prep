# Drill tracker

Work top to bottom. Tick the next unchecked row, set a 15-minute timer, write the query in
`drills/`, compare to `solutions/`, then fill in **My Time** and one **Notes** gotcha.

Status key: `[ ]` not started · `[~]` attempted, didn't finish · `[x]` done · `[xx]` done twice (from memory)

---

## Week 1 — Fundamentals & payments KPIs

| # | Topic | Pattern | Target | Status | My Time | Notes / gotcha |
|---|---|---|---|---|---|---|
| 01 | Net payment volume | Conditional aggregation with `FILTER (WHERE …)` | 8 min | [ ] | | |
| 02 | Active vendor retention | Set logic: `GROUP BY` + `HAVING` + semi/anti-join | 10 min | [ ] | | |
| 03 | Monthly MoM growth | `DATE_TRUNC` + `LAG` + safe division | 12 min | [ ] | | |
| 04 | Duplicate payment detection | Self-join on a date window / `GROUP BY` key | 12 min | [ ] | | |
| 05 | Vendor Pareto spend share | Cumulative `SUM() OVER (ORDER BY …)` + ratio to total | 15 min | [ ] | | |

## Week 2 — Window functions & deduplication

| # | Topic | Pattern | Target | Status | My Time | Notes / gotcha |
|---|---|---|---|---|---|---|
| 06 | Latest status per payment | `DISTINCT ON` vs `ROW_NUMBER() = 1` | 12 min | [ ] | | |
| 07 | Rolling 7-day chargeback rate | `RANGE BETWEEN '6 days' PRECEDING` frame | 15 min | [ ] | | |
| 08 | First-time vs repeat vendor spend | `MIN() OVER` / first-event flagging | 12 min | [ ] | | |
| 09 | Top 3 vendors per agency | `DENSE_RANK()` in a partition | 12 min | [ ] | | |
| 10 | Payment lag between payments | `LAG` + date difference per partition | 15 min | [ ] | | |

## Week 3 — Hard interview patterns

> Week 3 drills are genuinely 15–25 minute problems. If the timer ends mid-query, mark `[~]`,
> write down where you stopped, and finish it as tomorrow's session. Two sessions on one hard
> drill is the expected path, not a failure.

| # | Topic | Pattern | Target | Status | My Time | Notes / gotcha |
|---|---|---|---|---|---|---|
| 11 | Consecutive active months | Gaps-and-islands (`row_number` difference trick) | 20 min | [ ] | | |
| 12 | Cohort retention matrix | Cohort month × month offset pivot | 20 min | [ ] | | |
| 13 | Ledger ↔ settlement reconciliation | `FULL OUTER JOIN` anti-join + null-safe compare | 18 min | [ ] | | |
| 14 | Funnel: authorized → settled → disputed | Event-table funnel with ordered stage flags | 18 min | [ ] | | |
| 15 | Burst / velocity fraud alert | `COUNT() OVER (RANGE … PRECEDING)` time window | 20 min | [ ] | | |

---

## Re-attempt queue

Any drill you marked `[~]` or want to redo from memory. Add it here; it gets picked before
starting a new week.

| # | Topic | Why re-queued | Date re-done |
|---|---|---|---|
| | | | |

---

## Gotcha log

Copy the one-line gotcha from each drill here so you end up with one scannable list of
*your own* recurring mistakes. Re-read this list for 60 seconds before any real screen.

- [ ] 01 —
- [ ] 02 —
- [ ] 03 —
- [ ] 04 —
- [ ] 05 —
- [ ] 06 —
- [ ] 07 —
- [ ] 08 —
- [ ] 09 —
- [ ] 10 —
- [ ] 11 —
- [ ] 12 —
- [ ] 13 —
- [ ] 14 —
- [ ] 15 —

---

## Streak

One mark per day you did *anything* (a drill, a re-do, or just reading the cheatsheet).

```
Week 1   M _  T _  W _  T _  F _  S _  S _
Week 2   M _  T _  W _  T _  F _  S _  S _
Week 3   M _  T _  W _  T _  F _  S _  S _
```
