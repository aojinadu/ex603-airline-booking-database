# Unit 6 Finding: Is the No-Show Problem Getting Better or Worse?

**To:** Leadership team
**From:** Trust and Data team
**Re:** The trend across 2023, and what to do next quarter

## The short answer

**Slightly better, and not getting worse.** The real no-show rate fell every quarter of 2023, from 8.2% in Q1 to 4.3% in Q4. That is the right direction, but it rests on small numbers: the whole improvement from Q1 to Q4 is two fewer no-shows (4 down to 2). So we would describe it as a steady, slightly improving rate around the 6.3% platform average, not as a problem that has been solved.

The more pressing issue for next quarter is not failures. It is **revenue**. Q4 fares came in 14.6% below Q3, and the platform reached only 85% of a target that simply asked Q4 to match Q3.

| Quarter | Eligible bookings | No-shows | No-show rate | Fare collected |
| --- | --- | --- | --- | --- |
| Q1 | 49 | 4 | 8.2% | 909.78 |
| Q2 | 47 | 3 | 6.4% | 856.99 |
| Q3 | 50 | 3 | 6.0% | 1,004.11 |
| Q4 | 46 | 2 | 4.3% | 857.31 |

*Source: `q6_3.sql`, query 6.3B-3. Eligible bookings leave out the ones passengers cancelled themselves, as in every report since Unit 3.*

## How we know

**The quarterly rate falls four times out of four.** Grouping by quarter and comparing each quarter with the one before (`LAG`) gives drops of 1.8, 0.4 and 1.7 percentage points (6.3B-3). The wider measure, any booking that did not end as a normal confirmed trip, also had its best quarter in Q4: 16.7%, down from 20.8% to 25.5% in the first three quarters.

**Month by month, the numbers are too small to read on their own.** Each month has only 10 to 21 eligible bookings, so one no-show moves the monthly rate by 5 to 10 points. The monthly rate jumps between 0% and 20% (6.3B-2). Every month of 2023 is present in the data, so these swings are real and not caused by missing months (6.3B-1). They are just noise. This is why we report the trend by quarter.

**A rolling view tells the same story.** Over a rolling window of the last 30 bookings, the no-show rate moved between 3.3% and 10.0% for most of the year and never reached 4 in 30. It dropped to zero from 18 October to 14 December, then rose back to 6.7% after two no-shows in mid-December (6.2B-2). The year ends close to where it started, with a calmer autumn.

**The problem is still concentrated, not spreading.** VN202, the flight we flagged in Units 4 and 5, is the only flight with no-shows at both ends of the year: two in Q1 and one of the two in Q4. Its three no-shows (January, March, December) are spread across the year and came from three different passengers (6.2A, 6.3B-5), so the cause sits with the flight and has not faded on its own.

**Revenue fell in Q4.** The running total of fares within Q4 was at about 20% of target by mid-October and 58% by the end of November. It finished at 857.31 against a target of 1,004.11, the Q3 actual (6.2B-1). Paid bookings fell only from 43 to 41, while the average paid fare fell from 23.35 to 20.91, so most of the shortfall is lower fares, not fewer bookings (6.3B-4).

## What we cannot tell yet

- **Whether the improvement is real.** A move of two no-shows can happen by chance. One more quarter at or below about 5% would make it much more convincing.
- **What no-shows cost.** Cancelled bookings are still stored with a fare of 0.00 (Unit 4), so we can count no-shows but not price them.
- **Why some flights stop selling for months.** VN209 took no bookings for 113 days (5 January to 28 April) and then started again (6.2C). The platform kept recording bookings on other flights the whole time, so this was a real pause, not lost data. We do not hold schedule data, so the reason is unknown.

## What the team should do next quarter

1. **Focus the no-show work on VN202, not the whole platform.** The platform rate is falling without help. VN202 is the one flight where the problem has lasted all year. Review its booking and reminder process (check-in reminders, how far ahead people book, whether fare rules make skipping cheap), as recommended in Unit 5. If its rate is still well above the platform after one quarter, change its overbooking or fare rules.

2. **Make revenue the headline problem for Q1 2024.** Set a quarterly fare target and track it with the running-total report, so a shortfall is visible in the first month, not after the quarter closes. Start with the two flights that cannot sell at all: fix the missing route setup on VN214 and VN215 (Unit 5), then watch whether they begin to sell.

3. **Fix the two data issues that limit every report.**
   - Store the original fare on cancelled bookings and record refunds separately, so no-shows can be measured in money.
   - Reconcile the `is_active` flag. VN203 and VN209 are both marked inactive, but they took 6 bookings between them in Q4, the last on 28 December. Either the flag is wrong or seats are being sold on flights that should not operate. Both need fixing.

4. **Adopt one rule for when the no-show rate needs action.** Act if the quarterly rate rises two quarters in a row, or if the rolling 30-booking rate reaches 4 in 30 (13.3%). Neither happened in 2023. Monthly swings alone should not trigger action.

The supporting queries are in `queries/unit6/`, and the full working is in `analysis/unit6.md`.
