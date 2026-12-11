-- ============================================================
-- Task 6.1: Compute across a window without collapsing
-- Theme: Airline Booking (actor = passengers, producer = flights,
--        event = bookings, metric = fare_paid)
-- Run against: ex603_data loaded from airline.sql
-- ============================================================

-- 6.1a Each booking next to its flight's average fare.
-- Question: Is this booking's fare unusual for its own flight, not just
-- high or low for the platform?
-- Requirement: AVG(...) OVER (PARTITION BY ...). Every booking is kept.
-- A second average leaves out the zero fares on cancelled bookings
-- (Unit 4 showed every cancellation is stored at 0.00), using FILTER
-- inside the window aggregate.
SELECT b.booking_id,
       f.flight_number,
       b.booked_at,
       b.booking_status,
       b.fare_paid,
       ROUND(AVG(b.fare_paid) OVER (PARTITION BY b.flight_id), 2)  AS flight_avg_fare,
       ROUND(AVG(b.fare_paid) FILTER (WHERE b.fare_paid > 0)
             OVER (PARTITION BY b.flight_id), 2)                   AS flight_avg_paid_fare,
       ROUND(b.fare_paid
             - AVG(b.fare_paid) FILTER (WHERE b.fare_paid > 0)
               OVER (PARTITION BY b.flight_id), 2)                 AS diff_from_flight_paid_avg
FROM bookings b
JOIN flights f ON f.flight_id = b.flight_id
ORDER BY f.flight_number, b.booked_at;
-- Result: 200 rows, one per booking. Example: booking 43 on VN204 paid
-- 70.86 against a VN204 paid-fare average of 29.23, so it is 41.63 above
-- its own flight. VN204's plain average (19.49) is dragged down by its two
-- cancelled (0.00) bookings.

-- 6.1a (comparison) The GROUP BY version of the same average.
-- Question: What is each flight's average fare?
SELECT f.flight_number,
       COUNT(*)                                                AS bookings,
       ROUND(AVG(b.fare_paid), 2)                              AS flight_avg_fare,
       ROUND(AVG(b.fare_paid) FILTER (WHERE b.fare_paid > 0), 2) AS flight_avg_paid_fare
FROM bookings b
JOIN flights f ON f.flight_id = b.flight_id
GROUP BY f.flight_number
ORDER BY f.flight_number;
-- Result: 13 rows, one per flight with bookings. The averages match the
-- window version, but the 200 individual bookings are gone, so there is
-- no way to tell which booking sits far from its flight's average.

-- 6.1b Rank flights by number of bookings three ways, side by side.
-- Question: For a published flight leaderboard, who appears higher when
-- two flights have the same number of bookings?
-- Requirement: ROW_NUMBER, RANK and DENSE_RANK in one query, with a tie.
-- LEFT JOIN so VN214 and VN215 (no bookings) appear with 0 instead of
-- disappearing (the Unit 5 lesson). flight_number is a deterministic
-- tie-breaker for ROW_NUMBER only.
WITH volume AS (
    SELECT f.flight_id,
           f.flight_number,
           COUNT(b.booking_id) AS bookings
    FROM flights f
    LEFT JOIN bookings b ON b.flight_id = f.flight_id
    GROUP BY f.flight_id, f.flight_number
)
SELECT flight_number,
       bookings,
       ROW_NUMBER() OVER (ORDER BY bookings DESC, flight_number) AS row_number,
       RANK()       OVER (ORDER BY bookings DESC)                AS rank,
       DENSE_RANK() OVER (ORDER BY bookings DESC)                AS dense_rank
FROM volume
ORDER BY bookings DESC, flight_number;
-- Result: four ties. VN205 and VN207 (18 each): ROW_NUMBER 4 and 5,
-- RANK 4 and 4, DENSE_RANK 4 and 4. VN202 and VN211 (16 each): ROW_NUMBER
-- 7 and 8, RANK 7 and 7, DENSE_RANK 6 and 6. VN201 and VN213 (11 each):
-- ROW_NUMBER 11 and 12, RANK 11 and 11, DENSE_RANK 9 and 9. VN214 and
-- VN215 (0 each): ROW_NUMBER 14 and 15, RANK 14 and 14, DENSE_RANK 11 and 11.
-- RANK skips a place after each tie (no 5th, 8th or 12th); DENSE_RANK does
-- not, so its last place is 11 for 15 flights. ROW_NUMBER puts VN202 above
-- VN211 only because of the alphabet.

-- 6.1c Sort flights into four bands by number of bookings.
-- Question: Which flights are in the busiest quarter, and does a tie ever
-- get split across two bands?
-- Requirement: NTILE(4). 15 flights do not divide by 4, so the bands hold
-- 4, 4, 4 and 3 flights.
WITH volume AS (
    SELECT f.flight_id,
           f.flight_number,
           COUNT(b.booking_id) AS bookings
    FROM flights f
    LEFT JOIN bookings b ON b.flight_id = f.flight_id
    GROUP BY f.flight_id, f.flight_number
)
SELECT flight_number,
       bookings,
       NTILE(4) OVER (ORDER BY bookings DESC, flight_number) AS volume_band,
       RANK()   OVER (ORDER BY bookings DESC)                AS rank
FROM volume
ORDER BY bookings DESC, flight_number;
-- Result: VN205 and VN207 both have 18 bookings, but VN205 lands in band 1
-- and VN207 in band 2. NTILE cuts by row position, not by value, so two
-- identical flights get different labels. The other ties (VN202/VN211,
-- VN201/VN213, VN214/VN215) happen to fall inside one band. Band 4 holds
-- VN204 and the two zero-booking flights.
