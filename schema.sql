-- ============================================================================
-- sql-prep : shared payments / AP domain
-- ----------------------------------------------------------------------------
-- Postgres 14+.  Rebuild from scratch at any time:
--     psql -d sqlprep -f schema.sql
--
-- Story: public-sector AGENCIES pay VENDORS out of ACCOUNTS. Each PAYMENT has a
-- current status; every status change is appended to PAYMENT_STATUS_EVENTS. Some
-- payments are challenged and get a DISPUTE row. The books have two sides:
-- LEDGER_ENTRIES (what finance recorded) and SETTLEMENTS (what the processor
-- actually moved) -- these intentionally disagree on a handful of payments,
-- which is what makes the reconciliation drill real.
-- ============================================================================

DROP TABLE IF EXISTS settlements        CASCADE;
DROP TABLE IF EXISTS ledger_entries     CASCADE;
DROP TABLE IF EXISTS disputes           CASCADE;
DROP TABLE IF EXISTS payment_status_events CASCADE;
DROP TABLE IF EXISTS payments           CASCADE;
DROP TABLE IF EXISTS vendors            CASCADE;
DROP TABLE IF EXISTS accounts           CASCADE;
DROP TABLE IF EXISTS agencies           CASCADE;

-- ----------------------------------------------------------------------------
-- DDL
-- ----------------------------------------------------------------------------

CREATE TABLE agencies (
    agency_id    int PRIMARY KEY,
    agency_name  text NOT NULL,
    region       text NOT NULL
);

CREATE TABLE accounts (
    account_id   int PRIMARY KEY,
    agency_id    int  NOT NULL REFERENCES agencies(agency_id),
    account_name text NOT NULL,
    account_type text NOT NULL
        CHECK (account_type IN ('operating', 'payroll', 'escrow', 'capital')),
    opened_date  date NOT NULL
);

CREATE TABLE vendors (
    vendor_id      int PRIMARY KEY,
    vendor_name    text NOT NULL,
    category       text NOT NULL,
    onboarded_date date NOT NULL,
    is_active      boolean NOT NULL DEFAULT true
);

CREATE TABLE payments (
    payment_id   bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    account_id   int  NOT NULL REFERENCES accounts(account_id),
    vendor_id    int  NOT NULL REFERENCES vendors(vendor_id),
    payment_date date NOT NULL,
    amount       numeric(14,2) NOT NULL CHECK (amount > 0),
    currency     char(3) NOT NULL DEFAULT 'USD',
    method       text NOT NULL CHECK (method IN ('ach', 'wire', 'card', 'check')),
    -- current status, denormalised from payment_status_events for convenience
    status       text NOT NULL
        CHECK (status IN ('authorized', 'settled', 'failed', 'returned', 'disputed', 'voided')),
    created_at   timestamptz NOT NULL
);

CREATE INDEX ON payments (vendor_id, payment_date);
CREATE INDEX ON payments (account_id, payment_date);
CREATE INDEX ON payments (payment_date);

-- Append-only status history. A payment has 1..N rows here.
CREATE TABLE payment_status_events (
    event_id   bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    payment_id bigint NOT NULL REFERENCES payments(payment_id),
    status     text   NOT NULL
        CHECK (status IN ('authorized', 'settled', 'failed', 'returned', 'disputed', 'voided')),
    event_time timestamptz NOT NULL,
    changed_by text NOT NULL
);

CREATE INDEX ON payment_status_events (payment_id, event_time DESC);

CREATE TABLE disputes (
    dispute_id     bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    payment_id     bigint NOT NULL REFERENCES payments(payment_id),
    opened_date    date NOT NULL,
    closed_date    date,                       -- NULL = still open
    reason_code    text NOT NULL,
    dispute_amount numeric(14,2) NOT NULL,
    outcome        text                        -- NULL while open
        CHECK (outcome IN ('won', 'lost', 'withdrawn'))
);

CREATE INDEX ON disputes (payment_id);
CREATE INDEX ON disputes (opened_date);

-- What finance recorded.
CREATE TABLE ledger_entries (
    entry_id   bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    payment_id bigint NOT NULL REFERENCES payments(payment_id),
    entry_date date NOT NULL,
    amount     numeric(14,2) NOT NULL,
    gl_account text NOT NULL
);

CREATE INDEX ON ledger_entries (payment_id);

-- What the processor actually moved.
CREATE TABLE settlements (
    settlement_id  bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    payment_id     bigint NOT NULL REFERENCES payments(payment_id),
    settled_date   date NOT NULL,
    settled_amount numeric(14,2) NOT NULL,
    processor_ref  text NOT NULL
);

CREATE INDEX ON settlements (payment_id);

-- ============================================================================
-- SAMPLE DATA
-- ============================================================================
-- Deterministic: setseed() fixes random() for the rest of the session, so two
-- people running this file get byte-identical data and can compare row counts.
SELECT setseed(0.42);

-- ---------------------------------------------------------------- agencies --
INSERT INTO agencies (agency_id, agency_name, region) VALUES
    (1, 'Dept. of Transportation',   'Northeast'),
    (2, 'Dept. of Health Services',  'Northeast'),
    (3, 'Parks & Recreation',        'Midwest'),
    (4, 'Dept. of Public Works',     'South'),
    (5, 'Office of Technology',      'West'),
    (6, 'Housing Authority',         'West');

-- ---------------------------------------------------------------- accounts --
INSERT INTO accounts (account_id, agency_id, account_name, account_type, opened_date) VALUES
    ( 1, 1, 'DOT Operating',          'operating', '2019-03-01'),
    ( 2, 1, 'DOT Capital Projects',   'capital',   '2020-07-15'),
    ( 3, 2, 'DHS Operating',          'operating', '2018-01-10'),
    ( 4, 2, 'DHS Payroll',            'payroll',   '2018-01-10'),
    ( 5, 3, 'Parks Operating',        'operating', '2021-04-05'),
    ( 6, 3, 'Parks Escrow',           'escrow',    '2022-09-01'),
    ( 7, 4, 'DPW Operating',          'operating', '2017-06-20'),
    ( 8, 4, 'DPW Capital Projects',   'capital',   '2021-11-30'),
    ( 9, 5, 'OTech Operating',        'operating', '2020-02-14'),
    (10, 5, 'OTech Payroll',          'payroll',   '2020-02-14'),
    (11, 6, 'HA Operating',           'operating', '2019-08-08'),
    (12, 6, 'HA Escrow',              'escrow',    '2023-01-03');

-- ----------------------------------------------------------------- vendors --
-- Vendors 21 and 22 deliberately have NO payments (anti-join practice).
INSERT INTO vendors (vendor_id, vendor_name, category, onboarded_date, is_active) VALUES
    ( 1, 'Northstar Construction',   'construction',   '2019-02-11', true),
    ( 2, 'Apex Medical Supply',      'medical',        '2019-05-23', true),
    ( 3, 'Cobalt IT Services',       'technology',     '2020-01-07', true),
    ( 4, 'Greenline Landscaping',    'facilities',     '2020-03-18', true),
    ( 5, 'Harbor Fuel & Energy',     'utilities',      '2018-11-02', true),
    ( 6, 'Lumen Office Products',    'office',         '2021-02-25', true),
    ( 7, 'Vertex Staffing Group',    'staffing',       '2021-06-14', true),
    ( 8, 'Ironwood Paving',          'construction',   '2019-09-30', true),
    ( 9, 'Clearwater Labs',          'medical',        '2022-01-19', true),
    (10, 'Summit Security Systems',  'facilities',     '2020-08-04', true),
    (11, 'Redline Fleet Repair',     'automotive',     '2021-10-12', true),
    (12, 'Bluepeak Consulting',      'professional',   '2022-04-28', true),
    (13, 'Fairmont Printing',        'office',         '2019-12-06', true),
    (14, 'Quarry Ridge Materials',   'construction',   '2023-03-15', true),
    (15, 'Nimbus Cloud Hosting',     'technology',     '2022-07-21', true),
    (16, 'Pioneer Food Services',    'catering',       '2021-01-11', true),
    (17, 'Granite Legal Partners',   'professional',   '2020-05-16', true),
    (18, 'Westbrook Transit Parts',  'automotive',     '2023-08-09', true),
    (19, 'Orchard Waste Removal',    'utilities',      '2024-02-02', true),
    (20, 'Keystone Architects',      'professional',   '2024-06-17', true),
    (21, 'Delta Signage Co.',        'facilities',     '2025-09-01', false),
    (22, 'Monarch Translation',      'professional',   '2026-02-10', true);

-- ---------------------------------------------------------------- payments --
-- ~1,100 rows across 2025-07-01 .. 2026-12-15.
-- Vendor choice is power-skewed toward low ids so a real Pareto curve exists.
INSERT INTO payments (account_id, vendor_id, payment_date, amount, currency, method, status, created_at)
SELECT
    1 + floor(random() * 12)::int                                   AS account_id,
    1 + floor(power(random(), 2.1) * 20)::int                       AS vendor_id,
    d::date                                                         AS payment_date,
    round((75 + power(random(), 2.6) * 92000)::numeric, 2)          AS amount,
    'USD',
    (ARRAY['ach','wire','card','check'])[1 + floor(random() * 4)::int] AS method,
    CASE
        WHEN random() < 0.760 THEN 'settled'
        WHEN random() < 0.500 THEN 'authorized'
        WHEN random() < 0.420 THEN 'failed'
        WHEN random() < 0.550 THEN 'returned'
        WHEN random() < 0.700 THEN 'disputed'
        ELSE 'voided'
    END                                                             AS status,
    d::timestamp
        + make_interval(hours => 7, mins => floor(random() * 660)::int)
                                                                    AS created_at
FROM generate_series('2025-07-01'::date, '2026-12-15'::date, interval '1 day') AS g(d)
CROSS JOIN generate_series(1, 3) AS n(i)
WHERE random() < 0.72
  -- weekends are quiet in AP
  AND (extract(isodow FROM d) < 6 OR random() < 0.15);

-- --- planted edge cases -------------------------------------------------- --

-- (a) True duplicate payments: same account + vendor + amount within 3 days.
--     Drill 04 must find these.
INSERT INTO payments (account_id, vendor_id, payment_date, amount, method, status, created_at) VALUES
    (1,  1, '2026-03-04', 48250.00, 'wire',  'settled',  '2026-03-04 09:12:00'),
    (1,  1, '2026-03-05', 48250.00, 'wire',  'settled',  '2026-03-05 09:40:00'),  -- dupe of above
    (7,  8, '2026-05-19', 12900.50, 'ach',   'settled',  '2026-05-19 14:03:00'),
    (7,  8, '2026-05-19', 12900.50, 'ach',   'returned', '2026-05-19 16:48:00'),  -- same-day dupe
    (3,  2, '2026-08-11',  3410.00, 'check', 'settled',  '2026-08-11 10:25:00'),
    (3,  2, '2026-08-13',  3410.00, 'check', 'settled',  '2026-08-13 11:02:00'),  -- 2-day dupe
    (9,  3, '2026-10-02', 76500.00, 'wire',  'settled',  '2026-10-02 08:31:00'),
    (9,  3, '2026-10-02', 76500.00, 'wire',  'voided',   '2026-10-02 08:34:00'),  -- caught & voided
    -- near-miss: same amount but 9 days apart -> must NOT be flagged
    (5,  4, '2026-06-01',  2200.00, 'ach',   'settled',  '2026-06-01 13:00:00'),
    (5,  4, '2026-06-10',  2200.00, 'ach',   'settled',  '2026-06-10 13:00:00');

-- (b) Velocity burst: 9 payments to Vertex Staffing inside 40 minutes.
--     Drill 15 must alert on this.
INSERT INTO payments (account_id, vendor_id, payment_date, amount, method, status, created_at)
SELECT 4, 7, '2026-11-18',
       round((4800 + random() * 2400)::numeric, 2),
       'card',
       CASE WHEN i IN (7, 8, 9) THEN 'disputed' ELSE 'settled' END,
       '2026-11-18 02:14:00'::timestamp + make_interval(mins => (i - 1) * 5)
FROM generate_series(1, 9) AS b(i);

-- (c) A second, smaller burst on a different vendor/night.
INSERT INTO payments (account_id, vendor_id, payment_date, amount, method, status, created_at)
SELECT 11, 11, '2026-09-27',
       round((910 + random() * 450)::numeric, 2),
       'card', 'settled',
       '2026-09-27 23:02:00'::timestamp + make_interval(mins => (i - 1) * 7)
FROM generate_series(1, 6) AS b(i);

-- (d) An intermittent vendor: Quarry Ridge is active, goes dark, comes back.
--     Drill 11 (gaps-and-islands) needs a real gap to find.
DELETE FROM payments
WHERE vendor_id = 14
  AND payment_date BETWEEN '2026-02-01' AND '2026-04-30';

-- ------------------------------------------------------ status event trail --

-- Every payment is authorized first.
INSERT INTO payment_status_events (payment_id, status, event_time, changed_by)
SELECT payment_id, 'authorized', created_at, 'gateway'
FROM payments;

-- Settled payments (and anything later disputed) clear 1-4 days after auth.
INSERT INTO payment_status_events (payment_id, status, event_time, changed_by)
SELECT payment_id,
       'settled',
       created_at + make_interval(days => 1 + floor(random() * 4)::int),
       'settlement_job'
FROM payments
WHERE status IN ('settled', 'disputed');

-- Disputes land 5-45 days after settlement.
INSERT INTO payment_status_events (payment_id, status, event_time, changed_by)
SELECT payment_id,
       'disputed',
       created_at + make_interval(days => 6 + floor(random() * 45)::int),
       'risk_ops'
FROM payments
WHERE status = 'disputed';

-- Terminal failure states.
INSERT INTO payment_status_events (payment_id, status, event_time, changed_by)
SELECT payment_id,
       status,
       created_at + make_interval(days => floor(random() * 3)::int,
                                  hours => 1 + floor(random() * 20)::int),
       CASE status WHEN 'voided' THEN 'ap_clerk' ELSE 'gateway' END
FROM payments
WHERE status IN ('failed', 'returned', 'voided');

-- A few payments have a duplicate 'settled' event (same status logged twice by
-- two jobs). Dedup drills must survive this.
INSERT INTO payment_status_events (payment_id, status, event_time, changed_by)
SELECT payment_id, 'settled', event_time + interval '11 minutes', 'settlement_job_retry'
FROM payment_status_events
WHERE status = 'settled'
  AND payment_id % 37 = 0;

-- ---------------------------------------------------------------- disputes --
INSERT INTO disputes (payment_id, opened_date, closed_date, reason_code, dispute_amount, outcome)
SELECT p.payment_id,
       e.event_time::date                                              AS opened_date,
       CASE WHEN random() < 0.72
            THEN (e.event_time + make_interval(days => 10 + floor(random() * 50)::int))::date
       END                                                             AS closed_date,
       (ARRAY['DUPLICATE_CHARGE','SERVICE_NOT_RENDERED','AMOUNT_MISMATCH',
              'UNAUTHORIZED','GOODS_NOT_RECEIVED','CONTRACT_DISPUTE'])
           [1 + floor(random() * 6)::int]                              AS reason_code,
       round(p.amount * (0.35 + random() * 0.65), 2)                   AS dispute_amount,
       CASE WHEN random() < 0.72
            THEN (ARRAY['won','lost','withdrawn'])[1 + floor(random() * 3)::int]
       END                                                             AS outcome
FROM payments p
JOIN payment_status_events e
  ON e.payment_id = p.payment_id AND e.status = 'disputed'
WHERE p.status = 'disputed';

-- ---------------------------------------------------------- ledger entries --
-- Finance records everything except voided payments.
INSERT INTO ledger_entries (payment_id, entry_date, amount, gl_account)
SELECT payment_id,
       payment_date,
       amount,
       '2000-' || lpad((100 + (vendor_id * 7) % 90)::text, 3, '0')
FROM payments
WHERE status <> 'voided';

-- -------------------------------------------------------------- settlements --
-- The processor only moves money for settled / disputed payments.
INSERT INTO settlements (payment_id, settled_date, settled_amount, processor_ref)
SELECT payment_id,
       payment_date + (1 + floor(random() * 4)::int),
       amount,
       'PRC-' || lpad(payment_id::text, 9, '0')
FROM payments
WHERE status IN ('settled', 'disputed');

-- --- planted reconciliation breaks --------------------------------------- --

-- (1) AMOUNT MISMATCH: processor moved a different amount than the ledger says.
UPDATE settlements
SET settled_amount = round(settled_amount * 1.015, 2)
WHERE payment_id % 53 = 0;

-- (2) MISSING SETTLEMENT: ledger says we paid, processor has no record.
DELETE FROM settlements
WHERE payment_id % 97 = 0;

-- (3) MISSING LEDGER ENTRY: processor moved money finance never booked.
DELETE FROM ledger_entries
WHERE payment_id % 89 = 0
  AND payment_id IN (SELECT payment_id FROM settlements);

-- ============================================================================
-- Sanity check -- run this after loading.
-- ============================================================================
-- SELECT 'payments' t, count(*) FROM payments
-- UNION ALL SELECT 'status_events', count(*) FROM payment_status_events
-- UNION ALL SELECT 'disputes',      count(*) FROM disputes
-- UNION ALL SELECT 'ledger_entries',count(*) FROM ledger_entries
-- UNION ALL SELECT 'settlements',   count(*) FROM settlements;
