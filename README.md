# Airline Booking Analytics in SQL

**A PostgreSQL analysis of an airline seat-booking platform: finding a broken dashboard metric, tracing the real failure rate to specific flights, and answering whether the platform is getting better or worse.**

Boston University EX 603 (Databases), Theme 5: Airline Booking. Author: Ayotola O. Jinadu.

> **Video walkthrough (4 min):** [Watch the presentation](https://youtu.be/pUhqpDva1UY)

---

## The domain

The platform sells seats on 15 flights to 30 passengers across Southeast and East Asia (Vietnam, Japan, Korea, Singapore and Thailand). Every sale is a row in `bookings`. A booking ends in one of three states: **confirmed** (the passenger flew), **cancelled** (with a reason such as "Passenger no show", "Payment failed" or "Flight cancelled") or **disputed**. The dataset covers 200 bookings across calendar year 2023.

The business question behind the whole project started with a dashboard. It reported that **about half of all bookings end in a no-show**, and leadership froze a route profitability review on the strength of it. Nobody on the ground believed the number. Over five units this repository works through the questions that followed:

1. Is the 46% figure real? (Unit 3: no. A NULL-handling bug threw away 166 of 200 rows. The real rate is **6.3%**.)
2. Where does the real failure rate come from? (Unit 4: it is concentrated. **VN202** runs at three times the platform rate on normal volume.)
3. What do reports that start from bookings miss? (Unit 5: two flights, **VN214 and VN215**, have never sold a seat and had no routes set up, so they were invisible.)
4. Is the platform getting better or worse, and what should the team do next quarter? (Unit 6: the no-show rate fell every quarter, **8.2% to 4.3%**, but the bigger problem for next quarter is that **Q4 fare revenue fell 14.6%**.)

## Database overview

The analysis runs on the reference dataset provided in Unit 3, [`data/airline.sql`](data/airline.sql). It creates six tables and loads the data. All names and emails in it are synthetic.

```mermaid
erDiagram
    PASSENGERS ||--o{ BOOKINGS : "makes"
    FLIGHTS ||--o{ BOOKINGS : "is booked on"
    FLIGHTS ||--o{ FLIGHT_ROUTES : "serves"
    AIRPORTS ||--o{ FLIGHT_ROUTES : "is served by"
    FLIGHTS ||--o{ FLIGHT_SERVICES : "offers"
    PASSENGERS |o--o{ PASSENGERS : "referred by"
    PASSENGERS {
        int passenger_id PK
        varchar passenger_name
        varchar home_country
        int referred_by FK
        boolean is_active
    }
    FLIGHTS {
        int flight_id PK
        varchar flight_number
        date first_scheduled_on
        varchar origin_country
        smallint seat_capacity
        boolean is_active
    }
    BOOKINGS {
        bigint booking_id PK
        int passenger_id FK
        int flight_id FK
        timestamp booked_at
        timestamp checked_in_at
        decimal fare_paid
        decimal fare_multiplier
        varchar booking_status
        varchar cancellation_reason
    }
    AIRPORTS {
        int airport_id PK
        varchar iata_code UK
        varchar airport_name
    }
    FLIGHT_ROUTES {
        int flight_id PK,FK
        int airport_id PK,FK
        date effective_from
    }
    FLIGHT_SERVICES {
        int flight_id PK,FK
        char service_code PK
    }
```

A static copy with every column is in [`schema/dataset-erd.png`](schema/dataset-erd.png) (source: [`schema/dataset-erd.mmd`](schema/dataset-erd.mmd)).

| Table | Role | Rows | What matters for the analysis |
| --- | --- | --- | --- |
| `bookings` | event | 200 | The fact table. `fare_paid` is the metric. `cancellation_reason` is **nullable by design** (only cancellations have one), which is the root of the Unit 3 bug. Cancelled bookings are stored with `fare_paid = 0.00`. |
| `flights` | producer | 15 | Each flight's `origin_country`, `seat_capacity` and `is_active` flag. Two flights are marked inactive but still take bookings. |
| `passengers` | actor | 30 | Who booked. A self-referencing `referred_by` key. |
| `airports` | catalog | 5 | SGN, HAN, SIN, NRT, ICN. |
| `flight_routes` | junction | 25 | Resolves the many-to-many link between flights and airports. Three flights (VN213, VN214, VN215) have no rows here. |
| `flight_services` | multivalued attribute | 28 | Services offered on each flight. Not used in the analysis. |

The failure state used throughout: **a booking fails when `cancellation_reason = 'Passenger no show'`**. The rate leaves out bookings the passenger cancelled themselves and counts a NULL reason as "not a passenger cancellation."

My own schema design from Units 1 and 2 is kept separately in [`schema/schema.sql`](schema/schema.sql) and [`schema/erd.png`](schema/erd.png), with the reasoning in [`analysis/unit2.md`](analysis/unit2.md). The queries do not run against it.

## Query catalogue

Every `.sql` file opens with a header naming the task and the question it answers. Each query is followed by a comment with its actual result.

### Unit 3: Is the dashboard number real?

| File | Business question |
| --- | --- |
| [`q3_1.sql`](queries/unit3/q3_1.sql) | What does the booking data actually contain (statuses, reasons, fares, missing values)? |
| [`q3_2.sql`](queries/unit3/q3_2.sql) | Why does the dashboard say 46% no-shows? Reproduces the NULL bug (`<>` on a nullable column), repairs it (6.3%), and fixes an alias-in-`WHERE` error two ways. |
| [`q3_3.sql`](queries/unit3/q3_3.sql) | Which passengers were in disputed bookings? Written three ways (`IN`, CTE, `EXISTS`) and proven identical with `EXCEPT`. |

Write-up: [`unit3-finding.md`](analysis/unit3-finding.md)

### Unit 4: Where does the failure rate come from?

| File | Business question |
| --- | --- |
| [`q4_1.sql`](queries/unit4/q4_1.sql) | What are the platform totals, and which flights have enough bookings for their rate to mean anything? (`GROUP BY`, `HAVING`, two-dimension breakdown) |
| [`q4_2.sql`](queries/unit4/q4_2.sql) | How does the no-show rate break down by flight and region against the baseline? (conditional aggregation, `ROLLUP`, CTE baseline) |

Write-ups: [`unit4.md`](analysis/unit4.md), [`unit4-finding.md`](analysis/unit4-finding.md)

### Unit 5: What do the joins reveal?

| File | Business question |
| --- | --- |
| [`q5_1.sql`](queries/unit5/q5_1.sql) | Who booked the flagged flights, which airports do they serve, and how do they compare with similar flights? (three-table join, junction traversal, self join) |
| [`q5_2.sql`](queries/unit5/q5_2.sql) | Which flights disappear from reports that start from bookings? (`LEFT`/`RIGHT`/`FULL OUTER` joins, `NOT EXISTS`, `EXCEPT`) |
| [`q5_3.sql`](queries/unit5/q5_3.sql) | How does PostgreSQL run the join, and what would slow it down? (`CROSS JOIN` check, `EXPLAIN ANALYZE`) |

Write-ups: [`unit5.md`](analysis/unit5.md), [`unit5-finding.md`](analysis/unit5-finding.md)

### Unit 6: Is it getting better or worse?

| File | Business question |
| --- | --- |
| [`q6_1.sql`](queries/unit6/q6_1.sql) | Is a booking's fare unusual for its own flight? How should a leaderboard rank tied flights? (`AVG() OVER`, `ROW_NUMBER`/`RANK`/`DENSE_RANK`, `NTILE`) |
| [`q6_2.sql`](queries/unit6/q6_2.sql) | Is VN202 trending up or down? How close did Q4 get to target? When did a flight stop selling? (`LAG`/`LEAD`, running total, moving average, `ROWS` vs `RANGE`, gap detection) |
| [`q6_3.sql`](queries/unit6/q6_3.sql) | What are each flight's top three fares? Is the platform better or worse month over month and quarter over quarter? (top-N per group, `FIRST_VALUE`, period-over-period with a missing-month check) |

Write-ups: [`unit6.md`](analysis/unit6.md), [`unit6-finding.md`](analysis/unit6-finding.md) (the closing memo)

Screenshots of each query running with its results are in [`screenshots/`](screenshots/).

## Technical highlights

**1. Three-valued logic and the NULL bug (Unit 3).** The dashboard filtered with `cancellation_reason <> 'Passenger cancelled'`. For the 166 bookings with no reason, that comparison is `UNKNOWN`, not `TRUE`, so `WHERE` silently dropped them and left a denominator of 26 instead of 192. The fix was `COALESCE(cancellation_reason, 'none') <> 'Passenger cancelled'`. It is the single most important line in the project. Every rate since then uses it.

**2. Conditional aggregation with `FILTER` (Units 4 to 6).** `COUNT(*) FILTER (WHERE cancellation_reason = 'Passenger no show')` divided by a second filtered count gives the no-show rate in one pass over the table, with `NULLIF(..., 0)` guarding the division. The same pattern works inside window functions: `AVG(fare_paid) FILTER (WHERE fare_paid > 0) OVER (PARTITION BY flight_id)` gives each flight's average *paid* fare without the zeroed cancellations.

**3. Outer joins to find what is missing (Unit 5).** Reports that start from `bookings` can never show a flight with no bookings. Starting from `flights` with a `LEFT JOIN` surfaced VN214 and VN215, and `NOT EXISTS` and `EXCEPT` confirmed the same two flights by independent routes. Every Unit 6 ranking starts from `flights` for the same reason, so zero-booking flights appear as zeros.

**4. Window functions for trends without losing rows (Unit 6).** `LAG` puts each month next to the one before it for period-over-period change, and a running `SUM() OVER (... ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)` tracks Q4 revenue against target day by day. A window result cannot be filtered in the same query, so gap detection computes `LAG` in a CTE and filters in the outer query.

**5. Checking the assumptions behind a window (Unit 6).** `LAG` compares rows, not months, so the monthly series is built from `generate_series` with a `LEFT JOIN` and checked for missing months first. `ROWS` counts rows, not days, so the moving-average query prints how many calendar days each 7-row window actually spans (7 to 27).

## Findings and recommendations

**1. The dashboard was wrong by a factor of seven.** The real no-show rate is 6.3% (12 of 192), not 46%. The error came from a NULL comparison, not from the data. *Recommendation:* lift the freeze on the route profitability review. Treat every filter on a nullable column as a likely bug until it handles NULL explicitly.

**2. The failure problem is concentrated and slowly improving.** The quarterly no-show rate fell four quarters in a row (8.2%, 6.4%, 6.0%, 4.3%), but the whole improvement is two no-shows, so it is not yet proof. VN202 is the only flight with no-shows in both the first and last quarter. *Recommendation:* focus no-show work on VN202's booking and reminder process rather than platform-wide changes. Act on the platform rate only if it rises two quarters running.

**3. Revenue, not failures, is the next quarter's problem.** Q4 fares reached only 85.4% of a target set at Q3's actual (857.31 against 1,004.11). Paid bookings barely changed (43 to 41), but the average paid fare fell from 23.35 to 20.91. *Recommendation:* track a quarterly fare target with the running-total report from week one, and fix the missing route setup on VN214 and VN215 so they can sell at all.

## Limitations and future improvements

**Cancelled bookings are stored with a fare of 0.00.** All 34 cancellations lose their original price. That means no-shows can be counted but not priced. It also drags down every average fare and creates false swings in row-to-row deltas. I worked around it by filtering `fare_paid > 0` where it mattered, but the money question cannot be answered from this data. The fix is to keep the original fare on the booking and record refunds in a separate table.

A second limitation is scale. One year and 200 bookings means a single no-show moves a monthly rate by 5 to 10 points, which is why the trend is reported by quarter. Two or three years of data, or a schedule table showing when each flight actually operated, would let the trend and the gaps in Unit 6 be tested properly instead of described.

## How to run it

You need PostgreSQL 14 or later and the `psql` command-line client. Nothing else.

```bash
# 1. Clone the repository
git clone https://github.com/aojinadu/ex603-airline-booking-database.git
cd ex603-airline-booking-database

# 2. Create the database and load the dataset (safe to re-run: it drops the tables first)
createdb ex603_data
psql -d ex603_data -f data/airline.sql

# 3. Run any query file, for example the Unit 6 trend queries
psql -d ex603_data -f queries/unit6/q6_3.sql
```

Every file in `queries/unit3` to `queries/unit6` runs end to end against `ex603_data`. If your database needs a user or host, add the usual `-U` and `-h` flags to `createdb` and `psql`.

## Repository layout

| Path | Contents |
| --- | --- |
| `data/airline.sql` | Reference dataset (DDL and data) provided in Unit 3. |
| `queries/unit3` to `queries/unit6` | The analysis queries, one file per task. |
| `analysis/` | Write-ups for each unit and the findings memos. |
| `screenshots/` | Each query running with its result set. |
| `schema/` | Dataset ERD, plus my own schema design from Units 1 and 2 (`schema.sql`, `erd.png`). |
| `queries/select-all-tables.sql` | Unit 2 check that every table in `schema/schema.sql` was created. |
