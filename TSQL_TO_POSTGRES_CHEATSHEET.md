# T-SQL → Postgres: the traps that cost you timed screens

One page. These are the differences that make a SQL Server developer look slow in a
Postgres screen, not the ones that merely look different.

## Row limiting

| T-SQL | Postgres | Trap |
| --- | --- | --- |
| `SELECT TOP 10 *` | `SELECT * ... LIMIT 10` | `LIMIT` goes **last**, after `ORDER BY`. `TOP` before the column list is a syntax error. |
| `TOP 10 PERCENT` | `ORDER BY ... FETCH FIRST 10 PERCENT ROWS ONLY` | Rarely needed; `LIMIT` is what interviewers expect. |
| `TOP 1 WITH TIES` | `FETCH FIRST 1 ROWS WITH TIES` | Or `RANK() = 1`. |
| `OFFSET 20 ROWS FETCH NEXT 10 ROWS ONLY` | `LIMIT 10 OFFSET 20` | Both work in PG; `LIMIT/OFFSET` is idiomatic. |

## Dates & times

| T-SQL | Postgres | Trap |
| --- | --- | --- |
| `GETDATE()` | `now()` / `current_timestamp` | `now()` is `timestamptz`. For a bare date use `current_date`, **not** `now()::date` in a `GROUP BY` you forgot to cast. |
| `GETUTCDATE()` | `now() AT TIME ZONE 'utc'` | Returns a naive `timestamp`. |
| `DATEADD(day, 7, d)` | `d + INTERVAL '7 days'` | **Biggest one.** No `DATEADD` in Postgres. For a variable N: `d + (n \|\| ' days')::interval` or `d + n * INTERVAL '1 day'`. |
| `DATEADD(month, -1, d)` | `d - INTERVAL '1 month'` | Month arithmetic clamps end-of-month like T-SQL does. |
| `DATEDIFF(day, a, b)` | `b - a` (dates → integer days) | For timestamps, `b - a` yields an **interval**, not a number. Use `EXTRACT(EPOCH FROM b - a)/86400`. |
| `DATEDIFF(month, a, b)` | `EXTRACT(YEAR FROM age(b,a))*12 + EXTRACT(MONTH FROM age(b,a))` | Or the clean trick: compare `date_trunc('month', …)` values. |
| `DATEDIFF(year, dob, now())` | `EXTRACT(YEAR FROM age(dob))` | `age()` gives a human interval (y/m/d), **not** a day count. |
| `DATEPART(month, d)` | `EXTRACT(MONTH FROM d)` | Returns `numeric` — cast to `int` if you need it as a key. |
| `DATENAME(month, d)` | `to_char(d, 'Month')` | `to_char` right-pads to 9 chars; use `'FMMonth'` to trim. |
| `CAST(d AS date)` to floor a month | `date_trunc('month', d)` | Returns a **timestamp**, not a date. Cast: `date_trunc('month', d)::date`. |
| `EOMONTH(d)` | `(date_trunc('month', d) + INTERVAL '1 month - 1 day')::date` | No `EOMONTH`. |
| `CONVERT(varchar, d, 112)` | `to_char(d, 'YYYYMMDD')` | Style numbers don't exist; learn `to_char` format strings. |

## NULLs & conditionals

| T-SQL | Postgres | Trap |
| --- | --- | --- |
| `ISNULL(a, 0)` | `COALESCE(a, 0)` | No `ISNULL`. `COALESCE` takes N args; all must be type-compatible. |
| `NULLIF(a, b)` | `NULLIF(a, b)` | Same — your divide-by-zero guard: `x / NULLIF(y, 0)`. |
| `IIF(c, a, b)` | `CASE WHEN c THEN a ELSE b END` | No `IIF`. |
| `a = b` with NULLs | `a IS NOT DISTINCT FROM b` | Postgres gives you a real null-safe equality. Great for reconciliation anti-joins. |
| `ORDER BY x` (NULLs first) | `ORDER BY x NULLS LAST` | **Reversed default.** T-SQL sorts NULLs first ascending; Postgres sorts them **last** ascending and **first** descending. `ORDER BY total DESC NULLS LAST` is the safe habit. |

## Aggregation

| T-SQL | Postgres | Trap |
| --- | --- | --- |
| `SUM(CASE WHEN c THEN amt END)` | `SUM(amt) FILTER (WHERE c)` | The single most impressive two-second upgrade in a PG screen. Works on any aggregate: `count(*) FILTER (WHERE status='disputed')`. |
| `STRING_AGG(x, ',') WITHIN GROUP (ORDER BY y)` | `string_agg(x, ',' ORDER BY y)` | Order goes **inside** the call. No `WITHIN GROUP`. |
| `COUNT(DISTINCT x) OVER (...)` | not supported | `COUNT(DISTINCT …)` can't be a window function. Pre-aggregate in a CTE, or use `dense_rank()` tricks. |
| n/a | `array_agg(x ORDER BY y)` | Arrays are first-class; `unnest()` turns them back into rows. |
| `GROUP BY` must list columns | `GROUP BY 1, 2` or `GROUP BY alias` | Postgres lets you group by ordinal position and by select-list alias. Fast in a timed screen. |

## Deduplication & ranking

| T-SQL | Postgres | Trap |
| --- | --- | --- |
| `ROW_NUMBER() OVER (PARTITION BY k ORDER BY t DESC)` then `WHERE rn = 1` | `DISTINCT ON (k) ... ORDER BY k, t DESC` | `DISTINCT ON` columns **must** be the leading `ORDER BY` columns. Shortest "latest row per group" in any dialect — know both, say why. |
| `TOP 1` per group via `CROSS APPLY` | `LEFT JOIN LATERAL (...) ON true` | `LATERAL` = `APPLY`. `CROSS APPLY` → `JOIN LATERAL`, `OUTER APPLY` → `LEFT JOIN LATERAL ... ON true`. |

## Series & text

| T-SQL | Postgres | Trap |
| --- | --- | --- |
| Recursive CTE / numbers table | `generate_series('2025-01-01'::date, '2025-12-01', INTERVAL '1 month')` | Fills gaps in month/day reports without a calendar table. Also `generate_series(1, 10)`. |
| `LIKE` + `LOWER()` for case-insensitive | `ILIKE` | `x ILIKE '%acme%'` — no `LOWER()` wrapper needed. |
| `LIKE '%x%'` escaping | `~` / `~*` for regex | `~*` is case-insensitive regex. |
| `+` to concatenate | `\|\|` | `'a' + 'b'` is an error on text. And `'a' \|\| NULL` is `NULL` — use `concat()`, which ignores NULLs. |
| `LEN(x)` | `length(x)` | `LEN` trims trailing spaces, `length` does not. |
| `CHARINDEX(a, b)` | `position(a IN b)` / `strpos(b, a)` | Argument order flips. |
| `x + ''` to cast | `x::text` | `::` is the cast operator. `CAST(x AS text)` also works. |

## Division — the silent wrong answer

```sql
-- T-SQL habit: integer division returns an integer. Postgres does the same.
SELECT 1 / 2;                      -- 0        <- wrong answer, no error
SELECT 1.0 * disputed / total;     -- works
SELECT disputed::numeric / total;  -- idiomatic PG
SELECT round(100.0 * disputed / NULLIF(total, 0), 2);  -- what you actually want
```

Every rate, share, and percentage drill in this kit will punish a missing cast. Cast the
**numerator**, and always wrap the denominator in `NULLIF(..., 0)`.

## Identifiers & misc

| T-SQL | Postgres | Trap |
| --- | --- | --- |
| `[Column Name]` | `"Column Name"` | Double quotes, and they are **case-sensitive**: `"Amount"` ≠ `amount`. Unquoted identifiers fold to **lower**case (T-SQL preserves case). |
| `#temp` table | `CREATE TEMP TABLE` or a CTE | `#` isn't valid. CTEs are the screen-friendly answer. |
| `SELECT @v = ...` | `SELECT ... INTO v` (PL/pgSQL only) | No variables in plain SQL; restructure with a CTE. |
| `TRY_CAST(x AS int)` | no direct equivalent | Use a regex guard: `CASE WHEN x ~ '^\d+$' THEN x::int END`. |
| `INSERT ... ON DUPLICATE` / `MERGE` | `INSERT ... ON CONFLICT (k) DO UPDATE` | `MERGE` exists from PG 15, but `ON CONFLICT` is what's expected. |
| `GO` | `;` | There is no batch separator. |
| `TOP` in a subquery without `ORDER BY` | n/a | Postgres has no implicit ordering anywhere. If output order matters, write `ORDER BY`. |
