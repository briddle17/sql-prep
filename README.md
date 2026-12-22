# sql-prep

A zero-friction, 15-minute-a-day Postgres SQL interview prep kit.

Built for a BI / Analytics Engineer coming from **SQL Server (T-SQL)** and targeting
**payments, AR/AP, banking, and fraud/risk** roles. Every drill runs against one small,
familiar business schema (`schema.sql`) so you never burn timer minutes re-learning tables.

---

## Setup (once, ~2 minutes)

```bash
createdb sqlprep
psql -d sqlprep -f schema.sql
```

Sanity check:

```bash
psql -d sqlprep -c "select count(*) from payments;"
```

That's it. Never touch setup again.

---

## The 15-minute daily routine

1. **Open `tracker.md`. Pick the next unchecked drill.** No choosing, no browsing — the
   next unchecked row is the drill. Decision-making is where prep dies.
2. **Set a 15-minute timer.** Phone, kitchen timer, whatever. Start it before you read the prompt.
3. **Open `drills/NN_*.sql` and write real Postgres** under the `-- YOUR QUERY BELOW` line.
   Run it against the database. Iterate until the output columns match the spec in the header.
4. **Compare against `solutions/NN_*.sql`.** Don't peek before the timer ends unless you're
   fully stuck — if you are, read *only* the hint at the top of the solution, then keep going.
5. **Log it in `tracker.md`:** tick the box, write your actual time, and write the
   **one gotcha** that cost you the most time. The gotcha log is the whole point — after
   15 drills you'll have a personal list of your own recurring mistakes.

Total: 15 minutes of query writing, ~2 minutes of logging. Stop when the timer stops, even
mid-query. Note where you were and resume tomorrow. Unfinished-but-timed beats
finished-but-untimed, because the screen you're prepping for is timed.

### Timer rules

- **Timer expires, query not working?** That's data, not failure. Log it, read the solution,
  and add the drill back to the bottom of the tracker to re-attempt later.
- **Done in 6 minutes?** Don't start the next drill. Spend the remaining time re-writing the
  same query a second way (window function instead of `GROUP BY`, `DISTINCT ON` instead of
  `ROW_NUMBER`). Fluency beats coverage.

---

## When you're low on energy

The failure mode isn't a bad session — it's a skipped one. On a bad day:

- **One drill is a win.** 15 minutes, nothing more. Tick the box and close the laptop.
- **Can't face a new drill?** Re-run a drill you already finished from memory. Repetition on
  easy material still builds the recall you need under screen-share pressure.
- **Can't face a drill at all?** Read `TSQL_TO_POSTGRES_CHEATSHEET.md` top to bottom. Two
  minutes, and it still counts as the day's session. Write it in the tracker Notes as
  `cheatsheet only`.
- **Never do two days of zero.** One zero day is noise; two is a stalled habit.

Streak over intensity. 15 drills at 15 minutes a day is three weeks, and three weeks is
the entire kit.

---

## What's in here

| Path | What it is |
| --- | --- |
| `README.md` | This file — the routine. |
| `TSQL_TO_POSTGRES_CHEATSHEET.md` | The T-SQL → Postgres traps that cost people timed screens. |
| `tracker.md` | Your checklist, times, and gotcha log. |
| `schema.sql` | Postgres DDL + sample data for the shared payments/AP domain. |
| `drills/01..15_*.sql` | The prompts. Write your answers here. |
| `solutions/01..15_*.sql` | Reference answers, each with a hint and a "why this matters". |

### The three weeks

| Week | Drills | Theme |
| --- | --- | --- |
| 1 | 01–05 | Fundamentals & payments KPIs |
| 2 | 06–10 | Window functions & deduplication |
| 3 | 11–15 | Hard interview patterns |

---

## The schema in one breath

`agencies` pay `vendors`. Each `payment` belongs to an `account` (owned by an agency) and a
vendor, and carries a current `status`. Status changes are appended to
`payment_status_events`. Some payments get a `dispute`. The books have two sides:
`ledger_entries` (what we recorded) and `settlements` (what the processor actually moved) —
these intentionally disagree, which is what makes reconciliation drills real.

```
agencies ──< accounts ──< payments >── vendors
                              │
                              ├──< payment_status_events
                              ├──< disputes
                              ├──< ledger_entries
                              └──< settlements
```
