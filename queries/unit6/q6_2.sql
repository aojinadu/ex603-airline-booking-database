-- ============================================================
-- Task 6.2: Compare each row to its neighbors
-- Theme: Airline Booking (producer = flights, event = bookings,
--        metric = fare_paid, failure = passenger no-show)
-- Run against: ex603_data loaded from airline.sql
-- ============================================================

-- ------------------------------------------------------------
-- Part A: Row to row
-- ------------------------------------------------------------

-- 6.2A Each booking next to the previous and next booking on its flight.
-- Question: Is VN202's fare moving up or down from one booking to the
-- next, and where do its no-shows fall in the sequence?
-- Requirement: LAG and LEAD partitioned by flight, ordered by time, a
-- delta column, and a final filter to one flight.
-- The window runs over every flight in the CTE; the filter to VN202 is
-- applied afterwards, so LAG and LEAD only ever look inside one flight.



WITH sequenced AS (
    SELECT f.flight_number,
           b.booking_id,
           b.booked_at,
           b.booking_status,
           b.cancellation_reason,
           b.fare_paid,
           LAG(b.fare_paid)  OVER w AS prev_fare,
           LEAD(b.fare_paid) OVER w AS next_fare,
           b.fare_paid - LAG(b.fare_paid) OVER w AS delta_from_prev
    FROM bookings b
    JOIN flights f ON f.flight_id = b.flight_id
    WINDOW w AS (PARTITION BY b.flight_id ORDER BY b.booked_at, b.booking_id)
)
SELECT flight_number, booking_id, booked_at, booking_status,
       cancellation_reason, fare_paid, prev_fare, next_fare, delta_from_prev
FROM sequenced
WHERE flight_number = 'VN202'
ORDER BY booked_at;
-- Result: 16 rows. The first row has no prev_fare and the last has no
-- next_fare (NULL, nothing before or after). The largest swings are
-- +27.98 (booking 18, a 2.0x surge fare of 47.81 on 4 May) and -32.59 on
-- the booking right after it, so the spike did not last. The deltas into
-- the no-shows (0.00 and -20.29) are not price moves at all: a
-- cancelled booking is stored at 0.00, so its delta just erases the
-- previous fare. The three no-shows (20 Jan, 10 Mar, 17 Dec) are spread
-- across the year, not bunched, and there is no rising or falling fare
-- trend on VN202 (paid fares stay between 13.19 and 29.42 apart from the
-- one surge).

-- ------------------------------------------------------------
-- Part B: Cumulative and smoothed
-- ------------------------------------------------------------

-- 6.2B-1 Daily fare, running total for the year, running total within
-- each quarter against a target, and a 7-row moving average.
-- Question: How much fare has the platform collected so far, how close
-- did Q4 get to its target, and what does recent daily revenue look like?
-- Target: Q4 should at least match Q3, so the Q4 target is Q3's actual
-- fare, 1,004.11. It is read from the data, not typed in.
WITH daily AS (
    SELECT booked_at::date                   AS booking_date,
           COUNT(*)                          AS bookings,
           SUM(fare_paid)                    AS daily_fare
    FROM bookings
    GROUP BY booked_at::date
),
target AS (
    SELECT SUM(fare_paid) AS q4_target
    FROM bookings
    WHERE booked_at >= DATE '2023-07-01' AND booked_at < DATE '2023-10-01'
)
SELECT d.booking_date,
       d.bookings,
       d.daily_fare,
       SUM(d.daily_fare) OVER (ORDER BY d.booking_date
                               ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS running_fare_2023,
       SUM(d.daily_fare) OVER (PARTITION BY DATE_TRUNC('quarter', d.booking_date)
                               ORDER BY d.booking_date
                               ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS running_fare_quarter,
       CASE WHEN d.booking_date >= DATE '2023-10-01' THEN t.q4_target END        AS q4_target,
       CASE WHEN d.booking_date >= DATE '2023-10-01' THEN
            ROUND(100.0 * SUM(d.daily_fare) OVER (PARTITION BY DATE_TRUNC('quarter', d.booking_date)
                                                  ORDER BY d.booking_date
                                                  ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
                  / t.q4_target, 1) END                                          AS pct_of_q4_target,
       ROUND(AVG(d.daily_fare) OVER (ORDER BY d.booking_date
                                     ROWS BETWEEN 6 PRECEDING AND CURRENT ROW), 2) AS moving_avg_7_rows,
       d.booking_date - LAG(d.booking_date, 6) OVER (ORDER BY d.booking_date)     AS days_spanned_by_7_rows
FROM daily d
CROSS JOIN target t
ORDER BY d.booking_date;
-- Result: 155 rows (155 days had at least one booking; 210 days had none).
-- The year closes at 3,628.19, matching the Unit 4 baseline. Q4 closes at
-- 857.31, which is 85.4% of the 1,004.11 target, so Q4 missed by 146.80.
-- days_spanned_by_7_rows shows the ROWS caveat: a 7-row window covers
-- anywhere from 7 to 27 calendar days, depending on how many empty days
-- fall inside it.

-- 6.2B-2 Rolling no-show rate over the last 30 eligible bookings.
-- Question: Is the failure rate drifting up or down as the year goes on?
-- Bookings the passenger cancelled are left out, as in every unit since 3.
-- 30 bookings is about one month of traffic and holds about 2 expected
-- no-shows at the platform rate, so one extra no-show moves it by 3.3 points.
WITH eligible AS (
    SELECT booking_id,
           booked_at,
           CASE WHEN cancellation_reason = 'Passenger no show' THEN 1 ELSE 0 END AS is_no_show
    FROM bookings
    WHERE COALESCE(cancellation_reason, 'none') <> 'Passenger cancelled'
)
SELECT booking_id,
       booked_at,
       is_no_show,
       SUM(is_no_show) OVER (ORDER BY booked_at, booking_id
                             ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS running_no_shows,
       COUNT(*)        OVER (ORDER BY booked_at, booking_id
                             ROWS BETWEEN 29 PRECEDING AND CURRENT ROW)         AS window_rows,
       ROUND(100.0 * SUM(is_no_show) OVER (ORDER BY booked_at, booking_id
                                           ROWS BETWEEN 29 PRECEDING AND CURRENT ROW)
             / COUNT(*) OVER (ORDER BY booked_at, booking_id
                              ROWS BETWEEN 29 PRECEDING AND CURRENT ROW), 1)    AS rolling_30_no_show_pct
FROM eligible
ORDER BY booked_at, booking_id;
-- Result: 192 rows ending at 12 running no-shows. The window is full from
-- 16 Feb. After that the rolling rate moves between 3.3% and 10.0% (3 in
-- 30, reached in May, June and September), drops to 0.0% from 18 Oct to
-- 14 Dec, and ends the year at 6.7% after the two December no-shows.
-- It never settles into a steady climb or fall: it moves one no-show at
-- a time around the 6.3% platform rate.

-- 6.2B-3 ROWS versus RANGE when two rows share the same ORDER BY value.
-- Question: What does "running total up to today" mean when several
-- bookings fall on the same day?
SELECT booking_id,
       booked_at::date AS booking_date,
       fare_paid,
       SUM(fare_paid) OVER (ORDER BY booked_at::date, booking_id
                            ROWS  BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS running_rows,
       SUM(fare_paid) OVER (ORDER BY booked_at::date
                            RANGE BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS running_range
FROM bookings
WHERE booked_at < DATE '2023-01-11'
ORDER BY booked_at::date, booking_id;
-- Result: on 8 Jan three bookings share a date. ROWS adds them one at a
-- time (65.36, 84.60, 131.62), while RANGE treats all rows with the same
-- date as peers and gives each of them the full day's total (131.62).
-- ROWS needs the booking_id tie-breaker: without it, the order inside a
-- tied date is up to the database and the in-between totals can change
-- from one run to the next.

-- ------------------------------------------------------------
-- Part C: Where the series stops
-- ------------------------------------------------------------

-- 6.2C Gaps in each flight's bookings.
-- Question: Which flights stopped taking bookings for a long stretch and
-- then started again?
-- Threshold: 60 days. A flight with 14 bookings across a year averages
-- one booking about every 26 days, so 60 days is more than double the
-- normal spacing for even a mid-volume flight.
-- The gap is computed with LAG in a CTE; the WHERE in the outer query
-- keeps only the gaps, because a window result cannot be filtered with
-- WHERE or HAVING in the same query that computes it.
WITH spaced AS (
    SELECT f.flight_number,
           f.is_active,
           b.booked_at,
           LAG(b.booked_at) OVER (PARTITION BY b.flight_id
                                  ORDER BY b.booked_at, b.booking_id) AS prev_booked_at,
           COUNT(*)         OVER (PARTITION BY b.flight_id)           AS flight_bookings
    FROM bookings b
    JOIN flights f ON f.flight_id = b.flight_id
),
gaps AS (
    SELECT flight_number,
           is_active,
           flight_bookings,
           prev_booked_at::date                   AS last_booking_before_gap,
           booked_at::date                        AS first_booking_after_gap,
           booked_at::date - prev_booked_at::date AS gap_days
    FROM spaced
    WHERE prev_booked_at IS NOT NULL
)
SELECT flight_number, is_active, flight_bookings,
       last_booking_before_gap, first_booking_after_gap, gap_days
FROM gaps
WHERE gap_days > 60
ORDER BY gap_days DESC;
-- Result: 11 gaps longer than 60 days. The longest is VN209: no booking
-- between 5 Jan and 28 Apr 2023 (113 days), after which it took 12 more
-- bookings through 17 Dec. VN209 is also the flight marked inactive.

-- 6.2C (follow-up) Was the platform still recording bookings during
-- VN209's gap?
-- Question: Did the data lose VN209, or did VN209 stop on its own?
SELECT DATE_TRUNC('month', b.booked_at)::date            AS month,
       COUNT(*)                                          AS platform_bookings,
       COUNT(*) FILTER (WHERE f.flight_number = 'VN209') AS vn209_bookings,
       COUNT(DISTINCT b.flight_id)                       AS flights_with_bookings
FROM bookings b
JOIN flights f ON f.flight_id = b.flight_id
WHERE b.booked_at >= DATE '2023-01-01' AND b.booked_at < DATE '2023-06-01'
GROUP BY 1
ORDER BY 1;
-- Result: February to April 2023 recorded 43 bookings on the platform
-- (21, 11 and 11, across 10, 8 and 7 flights). VN209 had none until 28
-- April. Recording did not stop platform-wide, so this is a gap in VN209's
-- own activity, not a hole in the feed. The platform as a whole was also
-- quieter in March and April, so part of the gap is a general slowdown.
