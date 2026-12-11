# Unit 6: Window Functions and the Trend Over Time

**Theme 5: Airline Booking**
**Database:** `ex603_data` loaded from `airline.sql` (PostgreSQL)
**Queries:** `queries/unit6/q6_1.sql`, `queries/unit6/q6_2.sql`, `queries/unit6/q6_3.sql`
**Author:** Ayotola O. Jinadu

Role mapping: actor = `passengers`, producer = `flights`, event = `bookings`, metric = `fare_paid`.

Failure state, carried over from Units 3 to 5: a booking fails when the passenger does not show up (`cancellation_reason = 'Passenger no show'`). Bookings the passenger cancelled themselves are left out of the rate, and a blank `cancellation_reason` counts as "not a passenger cancellation" (the Unit 3 fix). Platform rate: 12 of 192, or 6.3%.

The data covers one calendar year: 200 bookings from 1 January to 28 December 2023, on 155 distinct days.

---

## Task 6.1: Compute across a window without collapsing

### What the queries showed

**6.1a Partitioned average.** The window version returns **200 rows**, one per booking, each with its flight's average fare on the same row. The `GROUP BY` version returns **13 rows**, one per flight with bookings. The averages are identical; what the `GROUP BY` loses is every individual booking, so it can tell you VN204 averages 29.23 on paid bookings but not that booking 43 paid 70.86, 41.63 above that average.

I added a second average with `AVG(fare_paid) FILTER (WHERE fare_paid > 0) OVER (...)`. Unit 4 found that every cancelled booking is stored at 0.00, so the plain average mixes real fares with zeros. VN204's plain average is 19.49; its paid-fare average is 29.23. Comparing a booking to the plain average would make nearly every paid booking look "above average."

**6.1b Three rankings.** Four ties appear in the output:

| Flight | Bookings | ROW_NUMBER | RANK | DENSE_RANK |
| --- | --- | --- | --- | --- |
| VN205 | 18 | 4 | 4 | 4 |
| VN207 | 18 | 5 | 4 | 4 |
| VN212 | 17 | 6 | 6 | 5 |
| VN202 | 16 | 7 | 7 | 6 |
| VN211 | 16 | 8 | 7 | 6 |
| VN201 | 11 | 11 | 11 | 9 |
| VN213 | 11 | 12 | 11 | 9 |
| VN214 | 0 | 14 | 14 | 11 |
| VN215 | 0 | 15 | 14 | 11 |

`ROW_NUMBER` always gives a unique position, so it has to break the tie somehow; here it puts VN202 above VN211 purely because of the alphabet. `RANK` gives tied flights the same place and then skips (there is no 5th, 8th or 12th). `DENSE_RANK` gives tied flights the same place and does not skip, so 15 flights end at place 11. The query starts from `flights` with a `LEFT JOIN`, so VN214 and VN215 appear with zero bookings instead of disappearing, the lesson from Unit 5.

**6.1c NTILE(4).** 15 flights split into bands of 4, 4, 4 and 3. VN205 and VN207 both have 18 bookings, but VN205 lands in band 1 and VN207 in band 2. `NTILE` cuts by row position, not by value, so two identical flights get different labels, and which one gets the better label depends only on the tie-breaker in the `ORDER BY`.

### Write-up

**A question that needs each row next to its group's average.** *"Which bookings paid far more or far less than is normal for their own flight?"* For example, a revenue analyst wants to find surge-priced outliers to check the surge rules are working, and a 47.81 fare means something very different on a flight that normally sells at 17 than on one that sells at 28. `GROUP BY flight_id` can only return one row per flight with its average. The booking's own fare is gone, so there is nothing to compare the average with. To answer the question with `GROUP BY` alone you would have to compute the averages in one query and join them back to `bookings` in a second step. The window function does both in one pass and keeps all 200 rows.

**Ranking is never neutral: which function for which feature.** The feature is a **"Most booked flights" board** on the operations dashboard and in leadership reports. It should use **`RANK()`**. Two flights with the same number of bookings have performed the same, so they should share a place; `ROW_NUMBER` would quietly promote one of them on something meaningless (here, the alphabet), and the route manager of the flight placed lower would be right to complain. `RANK` also keeps the place numbers honest about how many flights are above you: VN202 at 7th really does have six flights ahead of it. `DENSE_RANK` would call it 6th, which understates the competition. If the board were ever used to hand out something scarce, such as one marketing slot for "the busiest flight," that is the one case where a unique `ROW_NUMBER` is needed, and the tie-breaker should then be a stated business rule (for example, the higher no-show-adjusted completion rate), not the flight number.

---

## Task 6.2: Compare each row to its neighbors

### What the queries showed

**6.2A Row to row (VN202).** I picked VN202 because it is the flight flagged in every unit since Unit 4. Its 16 bookings in time order show:

- The largest rise is **+27.98** (booking 18 on 4 May, a 2.0x surge fare of 47.81). The booking straight after it falls **-32.59**, so the spike did not last.
- The deltas into the three no-shows (20 January, 10 March, 17 December) are not price moves. A cancelled booking is stored at 0.00, so its delta just wipes out the previous fare.
- Apart from the one surge, paid fares stay between 13.19 and 29.42 all year. There is no rising or falling fare trend on VN202, and its no-shows are spread across the year rather than bunched in one period.

**6.2B Running total, target and moving average.** The daily series has 155 rows (one per day with a booking).

- The running total for 2023 ends at **3,628.19**, matching the Unit 4 baseline.
- **Target:** Q4 fare should at least match Q3. The query reads Q3's actual fare from the data (**1,004.11**) and uses it as the Q4 target. The running total within Q4 ends at **857.31, or 85.4% of target**, a miss of 146.80.
- The 7-row moving average of daily fare peaks at 44.00 on 23 September and stays between 16.11 and 36.44 through Q4.
- The `days_spanned_by_7_rows` column shows the caveat in the brief: because 210 days had no bookings, a 7-row window covers anywhere from **7 to 27 calendar days**.

A second query keeps a **rolling no-show rate over the last 30 eligible bookings**. Once the window is full (16 February), it moves between 3.3% and 10.0%, sits at **0.0% from 18 October to 14 December**, and ends the year at 6.7% after two December no-shows.

**ROWS versus RANGE.** On 8 January three bookings share the same date. With `ROWS`, the running total climbs one booking at a time (65.36, 84.60, 131.62). With `RANGE`, all three rows are peers because they have the same `ORDER BY` value, so each one shows the full day's total (131.62). `ROWS` also needs a tie-breaker (`booking_id`) to give the same in-between totals every time it runs.

**6.2C Gaps.** With a 60-day threshold, **11 gaps** show up across 9 flights. The longest is **VN209: no bookings between 5 January and 28 April 2023 (113 days)**. It then took 12 more bookings, the last on 17 December. A follow-up query shows the platform kept recording bookings throughout that stretch: 43 bookings in February to April across 7 to 10 flights a month.

### Write-up

**What a large delta would tell someone, and what to do.** On a single flight, a large positive delta in `fare_paid` means a booking was sold well above the one before it. In this data every large jump traces back to `fare_multiplier` (surge pricing), and every large drop to a cancellation being stored at 0.00. So a large delta tells a revenue manager one of two things: the surge rule fired (check that it fired for a real demand reason and not a pricing bug), or a booking was lost (check why). The action is to read the delta next to `fare_multiplier` and `booking_status` before reacting. A drop caused by a 0.00 cancellation is not a price change and should not trigger a price cut. This is also the second time the zeroed fares have distorted a metric (the first was the Unit 4 average), which strengthens the case for storing the original fare and recording refunds separately.

**Why a running total answers what a plain SUM cannot.** `SUM(fare_paid)` gives one number: 857.31 for Q4. It cannot say whether Q4 was on track in November or fell behind early. The running total gives the position at every point in the quarter, so leadership can see that Q4 was at about 20% of target by mid-October and only 58.4% by the end of November. That shape is what lets someone act during the quarter instead of finding out afterwards.

**Why a 7-row moving average.** Seven rows is roughly half a month of trading days in this dataset (155 days with bookings across 12 months). It smooths over single-day spikes such as the 70.86 surge booking without hiding a real shift that lasts a few weeks. A 3-row window just re-traces the daily noise, and a 30-row window covers two to three months, which would flatten the Q4 slowdown leadership needs to see. The trade-off is that the window is defined in rows, not days, so it stretches when bookings are sparse, which is why the query prints the number of days each window actually covers. For the no-show rate I used 30 bookings instead, because at a 6% rate a window needs about 30 bookings before it holds two expected no-shows; anything shorter is mostly zeros.

**What the gap means here.** VN209's gap is **a real stop in activity**, not a data-quality problem and not a recording side effect. Three pieces of evidence:

1. The feed did not stop. Other flights kept booking every month during the gap (6.2C follow-up).
2. VN209 came back on its own and took 12 more ordinary bookings through December, with normal statuses and check-in times.
3. Long gaps are common on this platform. 9 of the 13 flights have at least one gap over 60 days, because the whole platform only sells 200 seats a year. March and April were quiet for everyone (11 bookings each, against 21 in January and February).

What the data cannot tell us is *why* VN209 paused. The flight has no schedule table, and its only route (SGN) has an `effective_from` of 9 May 2023, after the gap ended, so it is possible the flight was not sellable on that route until then. The response is to ask the scheduling team, not to repair data. The more serious finding is the flag: VN209 is marked **inactive** yet kept selling until 17 December, and the other inactive flight, VN203, sold until 28 December. Between them they took 6 bookings in Q4. Either the flag is wrong or bookings are being taken on flights that are not supposed to operate.

---

## Task 6.3: Build the reporting patterns

### What the queries showed

**6.3A Top three per flight.** 39 rows: three for each of the 13 flights with bookings. The highest fare on the platform is booking 43 on VN204 (70.86, a 2.0x surge). 26 of the 39 top-three bookings were sold above the base fare (`fare_multiplier > 1.00`), so the top of each flight's list is mostly surge pricing. `FIRST_VALUE(fare_paid)` puts each flight's best fare on every row, so the query also shows how far the second and third bookings sit below it.

Ties at third place are handled with `RANK`, explained in a comment in `q6_3.sql`: if two bookings paid the same third-highest fare, both are shown. In this data no flight has a tie inside its top three, so every flight returns exactly three rows.

**6.3B Period over period.** The missing-month check returns **0 rows**: all 12 months of 2023 have bookings, and the `months_since_prev` column is 1 on every row, so `LAG` compares true neighbours. The month-over-month query is built from a generated calendar with a `LEFT JOIN`, so a month with no bookings would still appear as a zero row.

Monthly results are too small to read on their own. Each month has 10 to 21 eligible bookings and 0 to 2 no-shows, so the rate swings between 0.0% and 20.0%. The percent change in no-shows is `NULL` after every zero month (`NULLIF` prevents the division by zero), which is correct: going from 0 to 2 no-shows has no meaningful percentage. The percentage-point change in the rate is the more honest column.

Grouped by quarter, the picture is clearer:

| Quarter | Bookings | Fare | No-shows | Eligible | No-show rate | Change |
| --- | --- | --- | --- | --- | --- | --- |
| Q1 | 53 | 909.78 | 4 | 49 | 8.2% | |
| Q2 | 48 | 856.99 | 3 | 47 | 6.4% | -1.8 pts |
| Q3 | 51 | 1,004.11 | 3 | 50 | 6.0% | -0.4 pts |
| Q4 | 48 | 857.31 | 2 | 46 | 4.3% | -1.7 pts |

### Write-up

**The feature top-N would power, and why three.** A **"Highest-value bookings" panel on each flight's page** for the route manager and the revenue team. It shows the three highest fares on that flight with their surge multiplier, so the manager can see what the flight's best demand looks like and whether the surge rules are earning money or just occasionally firing.

Three is the right number for this platform. One booking is an anecdote: VN204's top fare of 70.86 is more than double its next best, so a top-one list would give a misleading picture of what the flight earns. Ten does not fit the data: VN204 only has 6 bookings in total, and most flights have 11 to 21, so a top ten would be half or more of a flight's bookings and would no longer be "the top." Three is enough to tell a pattern (are the best fares all surge-priced?) from a one-off, and it still fits in a small card on a dashboard.

**What a large month-over-month change means, and what to do.** For bookings and fare, a large monthly change (for example the -47.6% drop in bookings from February to March) is a demand signal. The route and sales teams should check whether it is seasonal, whether one flight stopped selling (6.2C shows how to find that), or whether something in the booking path broke. For the no-show rate, a large month-over-month change on its own should usually **not** trigger action, because with fewer than 25 eligible bookings a month, one extra no-show moves the rate by 4 to 10 points. The rule I would set: act when the change survives aggregation, meaning the quarterly rate rises for a second quarter running, or the rolling 30-booking rate reaches 4 in 30 (13.3%), which it never did in 2023. When that happens, the response is to run the Unit 4 per-flight breakdown for the period and look for a concentrated cause, as VN202 was. A monthly number that nobody would act on belongs in the appendix, not on the front page of the report.

---

## Reflection

The question in this theme that window functions make easy is *"Is a flight's no-show problem getting better or worse, and how does each of its bookings compare with what came before?"* With a window function this is one query: partition `bookings` by `flight_id`, order by `booked_at`, and use `LAG` to put the previous booking on the same row, `SUM(...) OVER` to keep a running count of no-shows, and `AVG(...) OVER` to put the flight's normal fare beside each booking. Every booking is still there, so I can point at the exact booking where VN202's third no-show happened and see the bookings on either side of it.

With `GROUP BY` alone this is awkward or impossible. `GROUP BY` collapses each flight to one row, so the order of bookings is gone the moment the aggregate runs. "The previous booking" has no meaning once rows are merged. To fake it I would have to join `bookings` to itself on "same flight, earlier time, and no booking in between," which needs a correlated subquery to find the nearest earlier row. That is slow, fragile when two bookings share a timestamp, and hard to read. A running total is similar: it needs a self-join on "every booking up to this one," which grows with the square of the row count.

The deeper difference is that `GROUP BY` answers *how much*, while window functions answer *compared with what*. Leadership's question this week, better or worse, is a comparison over time.
