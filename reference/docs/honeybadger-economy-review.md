# HoneyBadger Gaming -- "the game is so mathematically unbalanced"

HoneyBadger Gaming put 49 minutes into proving TF3's economy is upside down, and it's worth the watch: <https://www.youtube.com/watch?v=DPMb2bb-KK4> (published 2026-10-18, retrieved 2026-10-20). This is a summary in original words, lined up against what Speed Matters does about it.

*Snap. Same conclusion, reached independently, and this mod is the answer to it. Hopefully Urban Games folds it in, or something better, over time -- TF3 gets most of the rest right and has heaps of potential.*

These are the video's numbers, on one build. Most have since been checked against the game files -- `reference/tf3/economy.md` and `payment.md` have the corrections. The big one: it was almost certainly recorded on Very Hard, which puts every cost at 1.5x.

## How TF3 pays

- Price is distance as the crow flies between the two stations (passengers) or the two industries (cargo). Route length, vehicle type and speed change nothing.
- Lateness only touches town happiness, and has no effect on pay while happiness stays at or above 1%.
- Industry output caps volume. A line carrying more than the source produces only fills the destination stock (to 800 in the test) and earns nothing extra.

The volume cap is what kills the "faster means more trips" argument: once a line moves everything the industry makes, extra speed buys no revenue at all. Only a per-unit price that depends on delivery time can reward speed.

## Faster vehicles earn less per unit

Profit per cargo unit, worked out as (income - vehicle maintenance) per year / cargo rate, with identical starter platforms on every line:

| Line | Vehicle | Profit per unit |
|---|---|---|
| 7.5 km | 3x tram, 30 km/h, 8 wagons | 9,899 |
| 7.5 km | 1x tram, 30 km/h, 27 wagons | 10,130 |
| 7.5 km | 1x tram, 40 km/h, cargo-carrying head, 19 wagons | 12,814 |
| 7.5 km | 1x tram, 60 km/h, 4 wagons | about 10.2k |
| 7.5 km | 1x tram, 100 km/h | about 8.4k, the lowest tram |
| 7.5 km | trains at 50, 80 and 100 km/h | below every tram, falling as speed rises |
| 7.5 km | 1x train, 200 km/h, 2 wagons | negative |
| 23 km diagonal | 1x train, 200 km/h, 13 wagons | 19,596 |
| 23 km diagonal | 3x tram, 55 km/h, 21 wagons | 32,453 |

Train infrastructure costs more too: the starter cargo platform is 258k against 66k for trams, and the depot runs 240k a year against 60k.

## "Inflation" is two separate mechanisms

- A revenue cut by company rank. The video called it 3% a level, 45% at tycoon. The game files say it's the Inflation setting: 0, 10, 25, 40 or 50 percent off at rank 15, spread evenly from rank 2, and the rank follows world population, not your profit (`economy.md`). One line in the video went from 739k to 460k profit on reaching tycoon with nothing else changed.
- A year index on infrastructure. Stations and maintenance buildings climb with the calendar, about sixfold from 1900 to 2020, then flat. Fares don't climb with them, and neither do vehicles.

| Year | Bus station | Road depot | Train depot |
|---|---|---|---|
| 1900 | 7.5k | 15k | 60k |
| 1920 | 11k | 22k | 90k |
| 1940 | 16k | 33k | 132k |
| 1960 | 24k | 48k | 192k |
| 1980 | 30k | 60k | 240k |
| 2000 | 37k | 75k | 300k |
| 2020 | 45k | 90k | 360k |
| 2040+ | flat | flat | flat |

All three rise about sixfold from 1900 to 2020, which reads as one shared cost index.

## Era availability makes it worse

- The cheapest locomotives (Prussian T3, Russian OB) are available in 1900, the 50 km/h freight train is gone by 1920, and by 1940 the remaining locomotives cost about 1.2M a year to maintain.
- The cheapest freight locomotive costs about 1.4M a year in 2000 and 2M in 2040 (a 160 km/h unit).
- In 2000, 120 to 180 km/h wagons arrive while the affordable locomotives top out at 80 km/h.
- No goods wagon reaches 200 km/h. Only the oil wagon does.
- Trams keep their best tram head until 2040, which is why a tram network built around 1900 stays the most profitable play.

## What this mod takes from it

| Finding | Mod response (see [SCOPE.md](../../SCOPE.md)) |
|---|---|
| Pay has no time term | Add one: a bonus or penalty around each cargo's expected delivery time |
| Volume is capped by industry output | Speed can only pay through per-unit price, never through volume |
| Revenue cut per company level | Remove it, or offset it so level has no net effect on pay |
| Maintenance indexed by year, pay is not | Index pay by the same curve so costs and income move together |
| Newer vehicles cost more and earn less | Rebalance purchase and running cost by era, or defer to fleet-manager's override when it is loaded |
