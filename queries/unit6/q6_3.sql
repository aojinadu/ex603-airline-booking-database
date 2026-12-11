-- ============================================================
-- Task 6.3: Build the reporting patterns
-- Theme: Airline Booking (producer = flights, event = bookings,
--        metric = fare_paid, failure = passenger no-show)
-- Run against: ex603_data loaded from airline.sql
-- ============================================================

-- ------------------------------------------------------------
-- Part A: Top N per category
-- ------------------------------------------------------------

-- 6.3A The three highest-fare bookings on each flight.
-- Question: For each flight, which bookings paid the most, and how far
-- below the flight's best fare are the second and third?
-- Requirement: a ranking window partitioned by flight, a CTE that keeps
-- rank <= 3, and FIRST_VALUE.
--
-- Ties at third place: RANK is used, not ROW_NUMBER. If two bookings on a
-- flight paid exactly the same third-highest fare, both are returned and
-- that flight shows four rows. ROW_NUMBER would drop one of them on an
-- arbitrary tie-breaker, and a "top fares" list should not hide a booking
-- that paid the same as one it shows. DENSE_RANK was not used because
-- after a tie at first place it would let a fourth and fifth booking in
-- under "rank 3". In this dataset no two bookings on the same flight share
-- a fare in the top three, so every flight returns exactly 3 rows.
--
-- FIRST_VALUE needs no special frame here: with ORDER BY fare_paid DESC
-- the first row of the default frame is always the top fare. (LAST_VALUE
-- would need ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING.)


WITH ranked AS (
    SELECT f.flight_number,
           b.booking_id,
           b.booked_at,
           b.fare_paid,
           b.fare_multiplier,
           RANK()        OVER w                      AS fare_rank,
           FIRST_VALUE(b.fare_paid) OVER w           AS flight_top_fare,
           COUNT(*)      OVER (PARTITION BY b.flight_id) AS flight_bookings
    FROM bookings b
    JOIN flights f ON f.flight_id = b.flight_id
    WINDOW w AS (PARTITION BY b.flight_id ORDER BY b.fare_paid DESC)
)
SELECT flight_number,
       fare_rank,
       booking_id,
       booked_at::date            AS booked_on,
       fare_paid,
       fare_multiplier,
       flight_top_fare,
       flight_top_fare - fare_paid AS below_top_fare,
       flight_bookings
FROM ranked
WHERE fare_rank <= 3
ORDER BY flight_number, fare_rank, booking_id;
-- Result: 39 rows, 3 for each of the 13 flights with bookings. The single
-- highest fare on the platform is booking 43 on VN204 (70.86, a 2.0x
-- surge). Of the 39 top-three bookings, 26 were sold above the base
-- fare (fare_multiplier > 1.00), so the top of each flight's list is
-- mostly surge pricing.

-- 6.3A (follow-up) How much of the top three is surge-priced?
SELECT COUNT(*)                                        AS top3_bookings,
       COUNT(*) FILTER (WHERE fare_multiplier > 1.00)  AS sold_above_base_fare
FROM (
    SELECT b.fare_multiplier,
           RANK() OVER (PARTITION BY b.flight_id ORDER BY b.fare_paid DESC) AS fare_rank
    FROM bookings b
) r
WHERE fare_rank <= 3;
-- Result: 39 and 26. Two in three of the "best" bookings were surge-priced.

-- ------------------------------------------------------------
-- Part B: Period over period
-- ------------------------------------------------------------

-- 6.3B-1 Check for missing months before trusting LAG.
-- Question: Does every calendar month between the first and last booking
-- have at least one booking?
-- LAG compares a row with the row before it, not with the month before
-- it, so one missing month would make it compare (for example) April
-- with February and call it month over month.
WITH bounds AS (
    SELECT DATE_TRUNC('month', MIN(booked_at)) AS first_month,
           DATE_TRUNC('month', MAX(booked_at)) AS last_month
    FROM bookings
),
calendar AS (
    SELECT generate_series(first_month, last_month, INTERVAL '1 month')::date AS month
    FROM bounds
),
actual AS (
    SELECT DISTINCT DATE_TRUNC('month', booked_at)::date AS month
    FROM bookings
)
SELECT c.month AS missing_month
FROM calendar c
LEFT JOIN actual a ON a.month = c.month
WHERE a.month IS NULL;
-- Result: 0 rows. All 12 months from January to December 2023 have
-- bookings, so LAG over the monthly series compares true neighbours.

-- 6.3B-2 Month over month: bookings, fare and the no-show rate.
-- Question: Is the platform getting better or worse each month?
-- The series is built from the calendar (LEFT JOIN), so a month with no
-- bookings would still appear as a zero row instead of being skipped.
-- months_since_prev is a second guard: it must be 1 on every row.
WITH calendar AS (
    SELECT generate_series(DATE '2023-01-01', DATE '2023-12-01', INTERVAL '1 month')::date AS month
),
monthly AS (
    SELECT c.month,
           COUNT(b.booking_id)                                                        AS bookings,
           COALESCE(SUM(b.fare_paid), 0)                                              AS fare,
           COUNT(*) FILTER (WHERE b.cancellation_reason = 'Passenger no show')        AS no_shows,
           COUNT(b.booking_id) FILTER (WHERE COALESCE(b.cancellation_reason, 'none')
                                             <> 'Passenger cancelled')                AS eligible
    FROM calendar c
    LEFT JOIN bookings b ON DATE_TRUNC('month', b.booked_at)::date = c.month
    GROUP BY c.month
),
with_rate AS (
    SELECT month, bookings, fare, no_shows, eligible,
           ROUND(100.0 * no_shows / NULLIF(eligible, 0), 1) AS no_show_pct
    FROM monthly
)
SELECT month,
       (EXTRACT(YEAR FROM AGE(month, LAG(month) OVER w)) * 12
        + EXTRACT(MONTH FROM AGE(month, LAG(month) OVER w)))::int           AS months_since_prev,
       bookings,
       LAG(bookings) OVER w                                                 AS prev_bookings,
       ROUND(100.0 * (bookings - LAG(bookings) OVER w)
             / NULLIF(LAG(bookings) OVER w, 0), 1)                          AS bookings_pct_change,
       fare,
       ROUND(100.0 * (fare - LAG(fare) OVER w)
             / NULLIF(LAG(fare) OVER w, 0), 1)                              AS fare_pct_change,
       no_shows,
       ROUND(100.0 * (no_shows - LAG(no_shows) OVER w)
             / NULLIF(LAG(no_shows) OVER w, 0), 1)                          AS no_shows_pct_change,
       no_show_pct,
       no_show_pct - LAG(no_show_pct) OVER w                                AS no_show_pct_point_change
FROM with_rate
WINDOW w AS (ORDER BY month)
ORDER BY month;
-- Result: 12 rows, months_since_prev = 1 on every row after January.
-- The no-show rate swings between 0.0% (Feb, Apr, Oct, Nov) and 20.0%
-- (Mar, 2 of 10), because each month holds only 10 to 21 eligible
-- bookings and 0 to 2 no-shows. no_shows_pct_change is NULL after every
-- zero month (division by zero avoided with NULLIF): going from 0 to 2
-- no-shows has no meaningful percent change, which is why the
-- percentage-point change of the rate is the more honest column here.

-- 6.3B-3 The same comparison by quarter, where the counts are big enough
-- to read.
-- Question: Is the no-show rate falling across 2023 once month-to-month
-- noise is smoothed out?
WITH quarterly AS (
    SELECT DATE_TRUNC('quarter', booked_at)::date                              AS quarter,
           COUNT(*)                                                            AS bookings,
           SUM(fare_paid)                                                      AS fare,
           COUNT(*) FILTER (WHERE cancellation_reason = 'Passenger no show')   AS no_shows,
           COUNT(*) FILTER (WHERE COALESCE(cancellation_reason, 'none')
                                  <> 'Passenger cancelled')                    AS eligible,
           COUNT(*) FILTER (WHERE booking_status <> 'confirmed')               AS not_confirmed
    FROM bookings
    GROUP BY 1
)
SELECT quarter,
       bookings,
       fare,
       ROUND(100.0 * (fare - LAG(fare) OVER w) / NULLIF(LAG(fare) OVER w, 0), 1) AS fare_pct_change,
       no_shows,
       eligible,
       ROUND(100.0 * no_shows / NULLIF(eligible, 0), 1)                          AS no_show_pct,
       ROUND(100.0 * no_shows / NULLIF(eligible, 0), 1)
         - LAG(ROUND(100.0 * no_shows / NULLIF(eligible, 0), 1)) OVER w          AS no_show_pct_point_change,
       ROUND(100.0 * not_confirmed / bookings, 1)                                AS not_confirmed_pct
FROM quarterly
WINDOW w AS (ORDER BY quarter)
ORDER BY quarter;
-- Result: the no-show rate falls every quarter: 8.2% (4 of 49), 6.4%
-- (3 of 47), 6.0% (3 of 50), 4.3% (2 of 46). The direction is consistent,
-- but the whole move from Q1 to Q4 is two no-shows, so it is a hopeful
-- sign rather than proof. Fare dropped 14.6% from Q3 to Q4 (the Q4
-- target miss in 6.2B).

-- 6.3B-4 Why Q4 fare fell: fewer paid bookings, or lower fares?
-- Question: How much of the Q3-to-Q4 drop comes from volume and how much
-- from price?
-- Paid bookings only (fare_paid > 0), since cancellations are stored at 0.00.
WITH paid AS (
    SELECT DATE_TRUNC('quarter', booked_at)::date AS quarter,
           COUNT(*)                               AS paid_bookings,
           ROUND(AVG(fare_paid), 2)               AS avg_paid_fare
    FROM bookings
    WHERE fare_paid > 0
    GROUP BY 1
)
SELECT quarter,
       paid_bookings,
       paid_bookings - LAG(paid_bookings) OVER (ORDER BY quarter) AS paid_bookings_change,
       avg_paid_fare,
       avg_paid_fare - LAG(avg_paid_fare) OVER (ORDER BY quarter) AS avg_paid_fare_change
FROM paid
ORDER BY quarter;
-- Result: Q3 to Q4, paid bookings 43 to 41 (-2) and average paid fare
-- 23.35 to 20.91 (-2.44). At 41 bookings, the lower fare alone accounts
-- for about 100 of the 146.80 shortfall, so price, not volume, drove it.

-- 6.3B-5 Which flights produced the no-shows in each quarter?
-- Question: Is the falling rate spread across the platform, or is one
-- flight still producing no-shows all year?
SELECT f.flight_number,
       COUNT(*) FILTER (WHERE EXTRACT(QUARTER FROM b.booked_at) = 1) AS q1,
       COUNT(*) FILTER (WHERE EXTRACT(QUARTER FROM b.booked_at) = 2) AS q2,
       COUNT(*) FILTER (WHERE EXTRACT(QUARTER FROM b.booked_at) = 3) AS q3,
       COUNT(*) FILTER (WHERE EXTRACT(QUARTER FROM b.booked_at) = 4) AS q4,
       COUNT(*)                                                      AS year_total
FROM bookings b
JOIN flights f ON f.flight_id = b.flight_id
WHERE b.cancellation_reason = 'Passenger no show'
GROUP BY f.flight_number
ORDER BY year_total DESC, f.flight_number;
-- Result: 9 flights had at least one no-show. VN202 has 3 (two in Q1, one
-- in Q4) and VN203 has 2 (Q2 and Q3); every other flight has 1. VN202 is
-- the only flight with no-shows in both the first and the last quarter.
