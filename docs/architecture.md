# Speed Matters design

Speed Matters makes getting stuff there fast worth real money, and keeps raising the bar for what fast means. This way the 1900 steam train stops being a bargain, like the real world.

- Early pays more, up to 1.5x for cargo and 2x for passengers as shipped. Late pays less, down to 0.25x for cargo and 0.3x for passengers, never nothing.
- The expected norm tracks the vehicles on sale. A truck that was quick in 1912 is slow by 1950, so an old fleet earns less.
- Towns judge you on the same smooth scale, not on an on-time-or-late flag.
- Inflation eats idle cash, not income. Costs and fares move together, and money sitting in the bank goes backwards.
- Vehicle costs come from one formula over what each vehicle can do, modded ones included, so no truck is the best buy forever.

TF3's mechanics, each fact with the game file and line it came from, are in `reference/tf3/`.

## It's still a game

TF3 is a great game. Outside the economics this mod and Fleet Manager attempt to fix, it's just excellent, and I don't want to touch any of that. So these mods fix their niche problem sets and leave the rest alone.

Here's the problem. Run your network the way a real transport company would and you go broke. Buy the faster truck, retire the old tram, and the wheels fall off your P&L.

So 'more realistic' here means 'your real-world instincts work'. Not a hyper-realistic economic sim. It's a game. Each curve is close enough to how things roughly work in the real world, then checked against the game's own economy. Where they disagree, the game wins.

## Built to need little upkeep

I already work into the evenings - this mod can't turn into a second job. A lot of the design decisions below that I have made come back to that.

Anything that I can make a formula, I do, so it doesn't need ongoing maintenance. I do the maths outside the game.

A game update shouldn't break it, as much as I can anyway. The mod uses the hooks the game offers, and multiplies the game's numbers rather than replacing them. I only patch base code where there was no other way, and there are two patches, the town rating and the loan offers. Each switches off and tells you if an update changes what it relies on, and the town rating checks itself against the game on every call.

Tuning is config, not code. Every number lives in `config.lua`, and the ones worth playing with are mod options. If a tester tells me "patience at 2x felt right", that's the fix.

Nothing is a hand-kept list. The expected norm, and what a vehicle should cost, both come from the vehicle data the game already has. So a new vehicle or a modded one just works.

## Core design

Every fare the game pays goes past the mod's handler on `OnCalcTicketPrice` first. The handler works out how long the delivery should have taken, compares it with how long it did take, and hands back a multiplier. The base game does the rest.

"Should have taken" is crow-flies distance over a reference speed, plus an allowance for the stops on the way and for each change of carrier. The reference is the expected top speed this year for that carrier and cargo, worked out from the vehicles on sale. It's turned into an average speed on the base game's own curve, then cut by `realism` because routes run longer than crow-flies. So the bar rises on its own as new models come out (and as mods add them).

Town happiness, inflation and vehicle costs sit beside it, each below.

```mermaid
flowchart LR
    Config[(config and mod options)] --> Pure
    subgraph Pure[Pure maths]
        direction TB
        Ref[reference speed] --> Curve[fare curve]
        Curve --> Town[town rating]
        Cost[cost formula]
        Erode[erosion]
    end
    Pure --> Adapters
    subgraph Adapters[Game adapters]
        direction TB
        Script[ticket price script]
        Patch[town_util patch]
        Post[postRunFn costs]
        Pre[preRunFn index]
        Journal[journal booker]
    end
    Adapters --> Game(Transport Fever 3)

    classDef store fill:#2EA4F6,stroke:#2EA4F6,stroke-width:2px,color:#000647
    classDef ext fill:#8CCDFA,stroke:#2EA4F6,stroke-width:2px,color:#000647
    class Config store
    class Game ext
```

Blue is the mod's config, pale blue the base game. Everything else is mod controlled. The pure maths makes no game calls and is tested on its own. The adapters are thin, and each one is a row in `docs/base-game-overrides.md`.

## The fare curve

Take actual delivery time over expected time and call it $r$. On time is $r = 1$, half the time is 0.5, twice the time is 2. The fare multiplier $m$ is a smooth S-curve in $r$.

![Fare multiplier against delivery time for meat, books, iron ore and passengers](img/fare-curve.svg)

Each line is a cargo. Meat spoils in 900 s, so its curve is sharp and a few minutes either way matter. Iron ore keeps for 4500 s and gets a lazy curve. Passengers declare no tolerance in the base game, so theirs is config (`delivery.passengers.toleranceSeconds`, 1800 like books as shipped), with a higher cap and floor. The two dots are the worked example below. The curves are drawn at the shipped defaults.

The maths. With $x = \ln r$:

$$
m(r) = \begin{cases}
1 + (c - 1)\tanh\left(\dfrac{-x}{s_e}\right) & x < 0 \quad \text{(early)} \\[1.5ex]
1 - (1 - f)\tanh\left(\dfrac{x}{s_l}\right) & x \ge 0 \quad \text{(late)}
\end{cases}
$$

$$
s_e = w \left(\frac{\tau}{\tau_0}\right)^{k} \qquad s_l = s_e \, \frac{1 - f}{c - 1}
$$

$c$ is the cap and $f$ the floor. $\tau$ is the cargo's tolerance, the game's own `timeToDeliverInSeconds`. $\tau_0$ is the tolerance where the early width $s_e$ comes out at exactly $w$, and $k$ sets how hard width follows tolerance.

Why $\ln r$? Twice as fast and twice as slow then sit the same distance from on time. Why $\tanh$? It's the S-shape that flattens at both ends, so pay tops out at the cap and bottoms out at the floor (no reward for absurd speed, no zero pay for slow). And $s_l$ is picked so both halves leave $r = 1$ at the same slope, $-(c - 1)/s_e$. No kink to notice.

The same in code (`curve.lua`):

```
x      = ln(elapsed / expected)
sEarly = widthAtReference * (tolerance / referenceToleranceSeconds) ^ tolerancePower
sLate  = sEarly * (1 - floor) / (cap - 1)
m      = 1 + (cap - 1)   * tanh(-x / sEarly)     -- early, x < 0
m      = 1 - (1 - floor) * tanh( x / sLate)      -- late,  x >= 0
```

| Config | Shipped, cargo / passengers | What it does |
|---|---|---|
| `delivery.<group>.cap` | 1.5 / 2.0 | the most an early delivery earns |
| `delivery.<group>.floor` | 0.25 / 0.3 | the least a late one earns |
| `delivery.<group>.widthAtReference` | 0.5 | early width at the reference tolerance |
| `delivery.<group>.referenceToleranceSeconds` | 1800 | the tolerance that width belongs to |
| `delivery.<group>.tolerancePower` | 1 | 1 scales width with tolerance, 0 ignores it |

Values are the shipped defaults. Tuning moves them, and `mod/content/speed_matters/config.lua` is the source.

Books, worked through at the shipped defaults (cap 1.5, floor 0.25, $s_e$ 0.5):

| r | 0.5 | 0.8 | 1 | 1.25 | 2 | 4 |
|---|---|---|---|---|---|---|
| m | 1.44 | 1.21 | 1.00 | 0.78 | 0.45 | 0.29 |

`tests/unit/curve_spec.lua` holds it to these numbers, the bounds, and no kink.

## Pay by shelf life

The base game pays every cargo the same per metre. Meat and iron ore earn alike. So the mod scales each cargo's pay by its shelf life $T$ (`timeToDeliverInSeconds`), smooth, no groups to fall between:

$$
L(T) = \text{clamp}\left( (T / T_p)^{-p}, \; 0.5, \; 1.5 \right)
$$

$T_p$ is the pivot, the shelf life that earns the base pay, 2250 s as shipped. $p$ is 0.43, which pays meat (900 s) twice iron ore (4500 s), the spread the Cargo Freshness mod uses. A modded cargo declares its own shelf life, so it's covered with no table. The fare is $L$ times the delivery-time multiplier. The cards show the speed bonus on the re-levelled fare, $L(m - 1)$, not $L$ itself.

The floor is the balance dial, and it follows the game's difficulty. Base game bulk lines run on about 11% margin, so the full spread at 2250 cut a 12-month TestMod2 run's cash by 10% and turned a logs line from +95.6K to -0.5K. The base game's difficulty scales costs and never income, so the floor comes from its vehicle purchase cost setting. Easy and Normal never pay below base, Hard cuts bulk to 0.85, Very Hard pays the full spread. From `tools/pay_levels.lua`:

| Shelf life | Cargo | Easy, Normal | Hard | Very Hard |
|---|---|---|---|---|
| 900 s | meat | 1.48 | 1.48 | 1.48 |
| 1125 s | vegetables, fish, beverages | 1.35 | 1.35 | 1.35 |
| 1800 s | books, paper, furniture, tinned food | 1.10 | 1.10 | 1.10 |
| 2250 s | cement, glass, fuel, machines, tools | 1.00 | 1.00 | 1.00 |
| 3000 s | bricks, coal, logs, planks, crude oil | 1.00 | 0.88 | 0.88 |
| 4500 s | iron ore, sand, steel, stone | 1.00 | 0.85 | 0.74 |

"Cargo: pay perishables more than bulk" sets $p$: Base game, Gentle 0.2, Normal 0.43, Strong 0.7. "Cargo: least bulk cargo earns" defaults to Follow difficulty, or pins the floor at base pay, 0.85 or the full spread. A Custom game goes by its vehicle purchase cost slider, and the 75% step counts as Normal.

On TestMod2 at Normal, 12 months, the floor of 1 earned 1,684,326 against 1,646,018 with the pay level off, 2.3% more. Bulk paid at 1.00 and vegetables at 1.35, and no line lost money it made without the pay level.

## Expected time

$$
t_{\text{expected}} = \frac{d}{\rho \, a(v_{\text{ref}})}
$$

$d$ is the crow-flies distance the game already pays on. $v_{\text{ref}}$ is the reference top speed, next. $a(v)$ is the base game's own average speed for a top speed $v$ (`model_metadata_util.lua:449-470`): a road vehicle averages 72% of its top speed at 20 km/h and 38% at 120 km/h. On that curve a vehicle at exactly the reference speed is on time in every era.

$\rho$ is realism, crow-flies distance over route length, 0.75 as shipped, a starting guess to tune in play. Planes fly straighter and ships sail further round, so each carrier scales it: air 1.25 and water 0.8 as shipped.

The game's ticket event leaves `distance` empty, so $d$ comes back out of the fare: `basePrice / (income per metre * difficulty)`, the distance the game pays on. Elapsed counts from when the cargo was loaded (`SimCargo.pickupTime`), so a train that sits waiting to fill is slower service and earns less.

Cargo that changes vehicle on the way, say train to ship to truck, is paid once at the final drop on the start-to-end crow-flies distance, timed from the first pickup. So the trip is judged as one, each leg at its own carrier's speed:

$$
t_{\text{expected}} = \min\left( d \sum_k \frac{s_k}{\rho_k \, a_k(v_{\text{ref},k})} + h \, c, \;\; \lambda \, T \right)
$$

$s_k$ is leg $k$'s share of the trip from the pickup and drop positions, adding to 1. The legs set the mix of carriers, never the distance, so a roundabout route buys no time. $h$ is the allowance for each of the $c$ changes of carrier (120 game seconds). Truck to truck counts nothing. $T$ is the cargo's shelf life (`timeToDeliverInSeconds`) and $\lambda$ its cap (1), so a slow carrier loses perishables on a long haul and bricks rarely notice.

```
expected = sum over legs: distance * share / (realism * carrierRealism * averageSpeed(carrier, referenceTopSpeed))
         + handlingSeconds * changesOfCarrier + stopAllowance(stops, last carrier)       -- delivery.expectedTrip
expected = min(expected, shelfLife * shelfLifeCap)                                       -- delivery.tripMultiplier
```

A single-leg delivery is the one-leg case, $s_1 = 1$ and $c = 0$.

Passengers carry no trip start, but the vehicle records when it last left each stop. So a ride runs from leaving the boarding stop to getting off, dwell on the way included. Distance comes out of the fare the same way, through the game's own passenger formula. A vehicle that hasn't left the boarding stop since the game loaded falls back to a speed ratio, $r = a(v_{\text{ref}}) / a(v_{\text{vehicle}})$.

## Stops

Stops count, but only up to a point. A bus that stops at B on its way from A to C is still giving decent service, so each stop passed earns an allowance on top of the crow-flies run. But passengers still expect to get there, so the allowance saturates and a stop-heavy line pays for every stop past it:

$$
t_{\text{allow}}(n) = a \, k \left( 1 - e^{-n/k} \right) \qquad\qquad t_{\text{expected}} = \frac{d}{\rho \, a(v_{\text{ref}})} + t_{\text{allow}}(n)
$$

$n$ is the stops passed between boarding and getting off, $a$ the allowance per stop and $k$ how many stops before it flattens out. Only passengers count stops for now. Cargo is timed from loading, with no stop count. The first few stops get close to $a$ each. Many stops top out at $a k$ in total, with no cut-off anywhere.

```
allowance = perStopSeconds * saturationStops * (1 - exp(-stops / saturationStops))   -- delivery.stopAllowance
```

| Config | Shipped | What it does |
|---|---|---|
| `delivery.stops.perStopSeconds.<carrier>` | road 15, tram 15, rail 45, water 90, air 600 | the allowance per stop |
| `delivery.stops.saturationStops.<carrier>` | road 6, tram 8, rail 5, water 2, air 2 | stops a normal service makes, before the allowance flattens out |
| `delivery.carrierRealism.<carrier>` | air 1.25, water 0.8, others 1 | each carrier's realism over the road and rail figure |
| `delivery.cargo.handlingSeconds` | 120 | accepted time for each change of carrier on a cargo trip |
| `delivery.cargo.shelfLifeCap` | 1 | expected time never runs past shelf life times this, 0 off |

The stop counts as shipped are what a normal line makes: about 6 for a bus, 8 or more for a tram, 4-6 for a train. Planes mostly fly point to point, and 2 leaves room for a hub on the way.

A passenger ride also counts `delivery.passengers.endStops` more stops than it passes (1 as shipped), for pulling away at the start and braking at the end. Cargo's is 0. Without it a short hop pays as late for the stops it can't avoid. The time per stop sits just under a typical dwell, so the allowance never quite covers a stop. Every stop costs the player something, and more as they pile up. Braking and pulling away are on the player too.

## The expected norm

The reference speed for a cargo is the average top speed across the 60-90% band (as shipped) of vehicles on sale that can carry it, slowest first. Not the fastest, because one exotic release shouldn't move the bar. Not the middle either, because that's what everyone already runs.

Three things keep it smooth. Firstly - a new model eases in. It counts for nothing at launch and in full after its ramp, 5 to 40 years by carrier and era (next section), and after production ends it eases out the same way (fleets don't vanish the day the factory stops). Second - a walking-pace floor always counts as one model, so an empty market sits on the floor and the first truck of 1912 eases the bar up instead of yanking it. Third - it never falls. A slow new city van, or a fast model going out of production, would otherwise lower it.

![Weight of one truck against year, easing in from 1980 and out after 2020](img/model-weight.svg)

That's one truck, on sale 1980 to 2020, so a 16-year road ramp each end at the shipped defaults. A model on sale for less than one ramp never reaches full weight, because the ease-in and ease-out multiply (`reference_speed.lua:26-30`).

![Expected road top speed against the fastest model on sale, books and passengers, 1880 to 2050](img/reference-speed.svg)

And that's the whole base-game road fleet. The thin steps are the fastest model on sale, which jumps 40 km/h in 1980 the moment the Kenworth lands. The thick lines are mod controlled, at the shipped defaults. Books can go by any `GOODS` or `UNIVERSAL` truck, passengers by bus, and passengers trail because the base buses are slower.

## The ramp

The ramp is how long a new, faster vehicle stays special before customers take its speed as normal. It's set by the carrier and the year the vehicle went on sale, not by how long it lasts. A faster truck in 1960 took about 16 years to become normal. A faster plane in 1930 took 5. The game's lifespans are flat across eras and don't match the real ones, so the mod ignores them.

Each carrier's ramp is an S-curve in the on-sale year $y$. It sits at $E$ years in the early eras and moves to $L$ years in the modern ones, half way there in year $M$. $W$ sets how gradually it moves, 10% to 90% of the way taking $4.4W$ years. $s$ scales every carrier at once, and it's the mod option.

$$
R(y) = s \left( E + \frac{L - E}{1 + e^{-(y - M)/W}} \right)
$$

```
rampYears = rampScale * (early + (late - early) / (1 + exp(-(yearFrom - mid) / width)))   -- reference_speed.lua
```

![Ramp years against on-sale year for road, tram, rail, water and air, fitted curves over the research points](img/ramp-years.svg)

Lines are the fit, dots the research it's fitted to. Each fit lands within 1.1 years of every point, bar one each on rail and water. Both dip in 1960, diesel and the container ship, and a curve that only moves one way can't follow that. So the dip is smoothed out, 6 years over for rail and 8 for water. Close enough, it's a game.

| Config | Shipped | What it does |
|---|---|---|
| `expectation.rampYears.<carrier>.early` | road 20, tram 20, rail 30, water 40, air 5 | ramp years in the early eras |
| `expectation.rampYears.<carrier>.late` | road 16, tram 30, rail 28, water 25, air 25 | ramp years in the late eras |
| `expectation.rampYears.<carrier>.mid` | road 1930, tram 1930, rail 1915, water 1915, air 1963 | on-sale year half way between |
| `expectation.rampYears.<carrier>.width` | road 10, tram 10, rail 10, water 20, air 8 | how gradually it moves |
| `expectation.rampScale` | 1 | multiplies every carrier's ramp |

A carrier the config doesn't name ramps like road.

## Ramp research

The points come from `reference/docs/fleet-turnover.md`, which has the evidence and the working for each.

The size of the advantage sets how fast a new technology takes over, not how long the old vehicles last. Steam locomotives built for 30-40 years were scrapped at 5-15 once diesel arrived.

Ramp years by on-sale year, `*` inferred with no direct data for that era:

| Carrier | 1850 | 1900 | 1930 | 1960 | 1990 | 2020 | 2050 |
|---|---|---|---|---|---|---|---|
| ROAD | 20* | 20 | 18 | 16 | 16 | 16 | 16* |
| TRAM | 20* | 20 | 25* | 30* | 30 | 30 | 30* |
| RAIL | 30* | 30* | 28* | 22 | 28 | 28 | 28* |
| WATER | 40* | 35* | 30* | 18 | 25 | 25 | 25* |
| AIR | - | - | 5 | 12 | 25 | 25 | 25* |

Diffusion studies quote the years a takeover takes to go from 10% to 90%. A smoothstep ramp of $R$ years covers that span in $0.61R$, so $R$ is 1.64 times the quoted figure. Air before 1930 has no data and holds at 5 years.

Sources:

- Grubler, A. (1990). The Rise and Fall of Infrastructures. https://pure.iiasa.ac.at/id/eprint/3351/1/XB-90-704.pdf
- Federal Aviation Agency (1968). Aviation Forecasts, Fiscal Years 1968-1979. https://apps.dtic.mil/sti/pdfs/AD0668835.pdf

## Reference speed maths

$S(t) = 3t^2 - 2t^3$ is the smoothstep, clamped to 0 below $t = 0$ and 1 above $t = 1$. Model $i$ launches in $y^{\text{from}}_i$ and ends production in $y^{\text{to}}_i$. With $R_i$ its carrier's ramp $R(y^{\text{from}}_i)$, its weight in year $y$ is

$$
w_i(y) = S\left(\frac{y - y^{\text{from}}_i}{R_i}\right) \left[ 1 - S\left(\frac{y - y^{\text{to}}_i}{R_i}\right) \right]
$$

where the bracket stays at 1 while the model is still in production.

Add the floor as one more sample, speed $v_{\min}$ with weight $\omega$. Sort every sample by speed and let $Q(u)$ be the weighted quantile function, the speed you hit at share $u$ of the market. Then

$$
\bar{v}(y) = \frac{1}{2b} \int_{p - b}^{p + b} Q(u) \, du \qquad\qquad v_{\text{ref}}(y) = \max_{y' \le y} \bar{v}(y')
$$

$Q$ is a step function, so the integral is a weighted sum of the speeds whose share overlaps the band. A plain percentile ($b = 0$) jumps whenever a weight crosses zero. The band average only slides.

The same in code (`reference_speed.lua`):

```
ramp    = rampYears(carrier, yearFrom)
weight  = smoothstep((year - yearFrom) / ramp)
        * (1 - smoothstep((year - yearTo) / ramp))   -- second term only after yearTo
samples = { floor at floorSpeed, weight floorWeight } + every model with weight > 0
v       = mean speed over the [percentile - band, percentile + band] share of samples, slowest first
ref     = highest v in any year up to now, looked at every historyStepYears
```

| Config | Shipped | What it does |
|---|---|---|
| `expectation.percentile` | 0.75 | centre of the band |
| `expectation.band` | 0.15 | half-width, so the default band is 60-90% |
| `expectation.floorWeight` | 1 | how many models the floor counts as |
| `expectation.floorKmh.<carrier>` | road 14, tram 18, rail 45, water 18, air 120 | the floor, just under each carrier's slowest base vehicle (16, 20, 50, 20, 135 km/h) |
| `expectation.historyStepYears` | 0.25 | how finely "never falls" looks back |

## Which vehicles count

A vehicle counts for a cargo when its `cargoClassesIncluded` shares a tag with the cargo's `cargoClasses`. Books declare `UNIVERSAL` and `GOODS`. Locomotives declare nothing, so rail works from wagons and multiple units, and locos don't count.

`tests/unit/reference_speed_spec.lua` checks the empty-market ease-in, a fast launch, the slowest model leaving, never falling, and an exotic release. It holds each carrier's ramp to its research points and to moving one way only. Continuity is tested by sampling: a jump stays the same size however finely you sample, a steep slope shrinks with the step.

## Town happiness

Late cargo already costs you town rating, but on one flag per item: on time or not. The engine counts late items per town over half a year, and the town's Delivery rating is a clamped straight line on the on-time share, binned into six levels. Full pipeline in `reference/tf3/payment.md`.

So each delivery gets a town score $g(r)$ instead of a 1 or a 0, and the Delivery rating reads the mod's per-town average of it. The mod patches `town_util.getRatingCargoDelivery` to do the reading, and swaps only the on-time share. The game's sensitivity and ramp stay, so the rating keeps meaning what players expect. Each town's record lives in the mod's saved script state, the way the base towns script keeps its own. A town the mod has no record for keeps the base rating, and so does any failure. It's a patch, so it checks itself: every call re-does the base calculation and compares answers, and the first time they differ the patch stands down for good. Standing down means the base rating, and a one-off notice telling the player.

![One delivery's score against r, and the Delivery rating a town ends up with against the median r of its deliveries](img/town-rating.svg)

Left is one delivery. The base game counts it 1 or 0 at $r = 1$. The mod's town score is the fare curve's S-shape, shallower: early tops out at 1.2 as shipped (an express run helps a town forgive a slow one, but you can't buy rating) and late heads to 0 more slowly.

Right is what a town makes of it at Medium difficulty and the shipped defaults, for deliveries spread around a median $r$. In the base game a perfectly steady line goes Excellent to VeryPoor at 1.01. A realistic one (spread 0.25) is VeryPoor by 1.06 and loses Excellent while still 26% early, because its late tail counts in full. Mod controlled, it steps down a level every 16-22% of extra lateness, Excellent to 1.16 and VeryPoor from 2.3, and barely moves with spread.

Hence shallower than the fare curve. The town already averages and bins, so a fare-steep score drops a meat town a level every 6-7% late. The town curve makes that 11-15%.

## Town maths

$g(r)$ is $m(r)$ from the fare curve with the `town` config: cap $c_t$, floor $f_t$, its own width and tolerance power. Each town keeps the deliveries it has received, each faded by age with time constant $T$:

$$
n = \sum_j e^{-(t - t_j)/T} \qquad \bar{g} = \min\left(1, \; \frac{\sum_j e^{-(t - t_j)/T} \, g(r_j) + \max(0, \, n_{\min} - n)}{\max(n_{\min}, \, n)}\right)
$$

$\bar{g}$ replaces the game's on-time share. Fewer than $n_{\min}$ deliveries are topped up as on time, which is what the game does. And old deliveries fade rather than drop off the end of a half-year window, so one bad month doesn't vanish from the rating all at once.

The same in code:

```
g      = multiplier(r, paramsFor(tolerance, config.town))         -- per delivery
fade   = exp(-(now - deliveredAt) / windowYears)
n      = sum(fade)
share  = min(1, (sum(fade * g) + max(0, minimumDeliveries - n)) / max(minimumDeliveries, n))
rating = the game's own ramp on share, then floor(rating * 6) for the level
```

| Config | Shipped | What it does |
|---|---|---|
| `town.cap` | 1.2 | the most one early delivery counts for |
| `town.floor` | 0 | the least a late one counts for |
| `town.widthAtReference` | 0.25 | early width, which sets a late width of 1.25 |
| `town.tolerancePower` | 0.5 | perishables matter to a town, less than to pay |
| `town.windowYears` | 0.5 | how fast old deliveries fade |
| `town.minimumDeliveries` | 10 | below this, the gap counts as on time |

## Inflation

Real terms. Vehicles and fares are already constant-price in TF3, so the mod takes out the two things that aren't, then erodes idle cash. It works on the 'producer passes inflation on to the consumer, for the most part' model, like reality.

| Mechanism | Change | Rung |
|---|---|---|
| Infrastructure year index | `preRunFn` multiplies each year of `baseConfig.treeCostYearMultipliers` by (first year / that year) to the power `flattenInfrastructureIndex`. Base runs it from 1.0 in 1900 to 6.0 in 2020 | 2 |
| Company-rank income cut | `postRunFn` multiplies the cut at the top rank, `ticketPriceMultiplierAtMaxLevel`, toward 1 to the power `removeRankCut`. Every rank between scales with it | 2 |
| Idle cash | a monthly `OTHER` journal charge | 1 |
| Loan offers | wrap the base loan offer functions to set each offer's rate | 8 |
| Loan interest | a monthly `INTEREST` journal line, so loans pay their rate a year on the balance owed | 1 |

Cash sitting in the bank loses value at the inflation rate, booked once a month. The rate comes in three flavours, picked in config.

Loans follow inflation the way they do in life. Each new offer charges inflation at the time of the offer plus a real rate, fixed for the loan's life, and bigger loans pay a higher real rate. Debt then erodes with inflation like cash, so a player in net debt sees a small monthly credit. A loan taken before inflation rises gets cheaper as it does.

The loan window's "Annual Interest Rate" is now what the loan charges, a year on the balance owed. Base loans label 3-12% but charge it once over the whole loan, about 1.3-2.7% a year, with no link to the year and bigger loans cheapest. The mod's real-rate bands are half those labels. A loan the base game priced, in whole percents, keeps the base game's terms until repaid: no yearly interest and no debt erosion.

![Cash erosion rate a year from 1850 to 2050, flat, historic and random](img/inflation-rate.svg)

Historic is the default. It follows real US prices: nothing to 1900, a 1970s peak around 4.3%, settling near 2.5%. Flat is 2% every year. Random wanders around the flat rate, the same way every time for the same seed, so a reload gives the same history.

## Inflation maths

The charge for a month, on position $P$, at rate $i(y)$ a year:

$$
E = P \left( 1 - e^{-i(y) \, \Delta t} \right)
$$

$P = \max(0, B)$ for balance $B$ while loans keep base game rates, and $P = \max(0, B) - D$ with $D$ the principal still owed on mod-priced loans while loans follow inflation. A negative $E$ is a credit, and an overdraft alone earns none.

A new loan's rate a year is $r = \max(0, i(y)) + s \, (\ell + u (h - \ell))$, for its size's real-rate band $[\ell, h]$, scale $s$ and a random $u \in [0, 1]$. The offer's percentage is set to $r$. The base game charges $r$ of each of $N$ monthly repayments $m$, which is $12 r m$ a year. A loan should pay $r O$ a year on the $O$ still owed, so each interval $\Delta t$ the mod books the difference, $r \, \Delta t \, (O - 12 m)$. It's negative near the end of a short loan, a refund.

Historic: fit a monotone cubic $S(y)$ through $\ln \text{CPI}$ at the sourced years, and $i(y) = S'(y)$. Monotone means no overshoot, so a flat stretch stays flat instead of dipping into fake deflation. And because $S$ passes through every point, $\int_{y_1}^{y_2} i \, dy = \ln(\text{CPI}_2 / \text{CPI}_1)$ exactly, so cash erodes by the real change in prices.

Random: seeded values $h_k \in [-1, 1]$ every $\lambda$ years, eased between with a cosine, so $i(y) = \bar{\imath} + a \, \big( h_k (1 - t) + h_{k+1} t \big)$ with $t = (1 - \cos \pi u)/2$ and $u$ how far into the step.

```
charge = position * (1 - exp(-rate(midInterval) * intervalYears))
position = max(0, balance) | max(0, balance) - modLoanPrincipalOwed     -- base loans | loans follow inflation
loanRate = max(0, rate(offerYear)) + scale * band(size, random)       -- fixed at the offer
interestTopUp = loanRate * intervalYears * (owed - 12 * monthlyRepayment)
rate   = ratePerYear                                         -- flat
       | d/dy of a monotone cubic through ln(cpi)            -- historic
       | ratePerYear + amplitude * wander(year, seed)        -- random
```

| Config | Shipped | What it does |
|---|---|---|
| `inflation.erosion.mode` | historic | flat, historic or random |
| `inflation.erosion.ratePerYear` | 0.02 | the flat rate, and random's mean |
| `inflation.erosion.intervalDays` | 30 | how often the charge is booked |
| `inflation.erosion.random.amplitude` | 0.015 | how far random strays |
| `inflation.erosion.random.wavelengthYears` | 8 | how quickly it changes its mind |
| `inflation.erosion.random.seed` | 1 | which history you get |
| `inflation.erosion.historic.cpi` | 5 points, 1850-2025 | Minneapolis Fed US CPI |
| `inflation.loans.enabled` | true | loan rates follow inflation, and debt erodes. Needs erosion on |
| `inflation.loans.scale` | 1 | multiplies every real-rate band |
| `inflation.loans.realRate` | Small 1.5-2.5%, Medium 2.5-4%, Large 4-5%, ExtraLarge 5-6% | real rate a year by loan size |

`tests/unit/erosion_spec.lua` checks the flat charge, debt left alone or eroded as a credit, the historic integral against the real 1950-2000 change, and no jumps in either curve.

## Vehicle costs

One formula sets what every vehicle costs to buy and run, from what it can do, base and modded alike. `cost_formula.lua` is one module both Speed Matters and Fleet Manager carry, applied once whichever are loaded, so both balance base costs the same way. "With Fleet Manager" has how.

The base game already prices on capability. Running cost $R$ is average speed $v$ times capacity times a constant, and price $P$ is six years of it. So speed and capacity cancel, and the yearly cost per unit carried comes down to

$$
\frac{R + P/L}{\text{capacity} \times v} = \frac{c}{4} \, \rho_r \left( 1 + \frac{6 \rho_p}{L} \right)
$$

where $\rho_r$ and $\rho_p$ are the model's hand-set running and price scales and $L$ its lifespan in years. Three authored numbers decide whether a vehicle is good value. Hence the outliers.

![Yearly cost per unit carried against launch year, base game against mod controlled, for trucks, buses, trams, and rail, air and water](img/vehicle-cost-index.svg)

Red is the base game, blue mod controlled, each vehicle against its kind's median. Trucks spread 2.1x as shipped. The universal variants skip the 1.5x price and 1.25x running scales their box, bulk and tank siblings carry, so the truck that carries anything is also the cheapest per unit carried. The late electrics carry 4-6x price scales and are never worth buying (Rivian EDV 1.64x, eCitaro 1.83x). Planes, ships and trains already sit within 1.3x.

Balanced at the shipped defaults, trucks come in to 1.3x and buses to 1.2x, and a universal truck costs a bit more than a specialist instead of less. Unpowered wagons and tram trailers are left off, since they need something to pull them and only compare as consists. Same story for a powered multiple unit, whose front car carries the whole train's traction (Twindexx, 1.37x). Consist-level analysis is still to do.

## Vehicle cost maths

The mod keeps the base game's capability cost $R_0$ (`model_metadata_util.lua:488-551`) and changes only what sits on top of it:

$$
R = R_0 \, \rho_r^{\alpha} \, u \, e^{-g (y - y_0)} \, x_r \qquad\qquad P = 6 R_0 \, \rho_p^{\alpha} \, u \, e^{-g (y - y_0)} \, x_p
$$

$\alpha$ pulls each authored scale toward 1, where 0 flattens it and 1 keeps it as shipped. $u$ is the universal premium for a vehicle that carries `UNIVERSAL`, else 1. $g$ is an era rate on the launch year $y$, off as shipped. $x$ is a per-model exception from config.

A modded vehicle that sets its own price or running cost gets $\rho$ = its cost over $6R_0$ or $R_0$, so it goes through the same pull. Best effort: a mod that authors odd speeds or capacities still gets odd costs.

```
raw          = averageSpeed(topSpeed) * capacity / 4 * c        -- rail and unpowered tram: half, plus traction
priceRatio   = authoredPrice > 0 and authoredPrice / (raw * 6) or priceScale
runRatio     = authoredRunning > 0 and authoredRunning / raw or runningCostScale
common       = (universal and 1 + universalPremium or 1) * exp(-eraRate * (yearFrom - eraBaseYear))
price        = raw * 6 * priceRatio ^ authoredScaleWeight * common * exception.price
runningCosts = raw * runRatio ^ authoredScaleWeight * common * exception.runningCosts
```

| Config | Shipped | What it does |
|---|---|---|
| `vehicleCosts.authoredScaleWeight` | 0.3 | how much of each authored scale survives |
| `vehicleCosts.universalPremium` | 0.15 | extra for a vehicle that carries anything |
| `vehicleCosts.eraRate` | 0 | yearly fall in cost per unit carried for newer models. Off, since the fare curve alone makes new vehicles the better buy (see "Does it pay to modernise") |
| `vehicleCosts.exceptions` | empty | per-model price and running multipliers |
| `vehicleCosts.base.*` | the base game's | its own formula coefficients |

`tests/unit/cost_formula_spec.lua` holds it to the base game's own numbers at weight 1, for a truck, a bus, a plane, a locomotive and a wagon.

## Does it pay to modernise

That's the question everything above has to answer, so here it is projected. Every base-game truck that can carry books, on a 10 km line with a minute stopped each end, from launch to end of life, at the shipped defaults.

![Earning power of each truck from launch to end of life, base game against mod controlled](img/modernise.svg)

Base game -> no. Every truck earns the same all its life. The best earners are the horse carts and the 1924 universal AMO at 1.3x the median, while a 2014 FAW earns 1.0x. Nobody would ever replace the horse cart (the steam tram problem, in numbers).

Mod controlled -> yes. Most trucks earn most at launch, 1.14-1.48x, and fade to 0.82-1.03x as faster trucks reset what customers expect, bar the 120 km/h Kenworth and FAW at 1.2x. At any year the leaders are trucks that are fast for their day, which mostly means new ones, and there are several close together. The slow late e-trucks stay poor on a line this long (0.69-0.77x). Fair enough, they're city vans.

![Earning power of each bus from launch to end of life, base game against mod controlled](img/modernise-bus.svg)

Buses tell the same story, louder. In the base game every bus but the late electrics earns the same, 1.0x. Mod controlled, most new buses launch at 1.13-1.51x and an old one fades to 0.56-0.99x (0.62-0.69x before 1930, 1.03-1.24x for the 120 km/h buses), because the passenger curve swings wider (cap 2.0, floor 0.3 as shipped).

Three things to tune in real games. The road ramp is 16-20 years as shipped, so the fall runs half a truck's life or more and may be too slow (`expectation.rampScale`). A gap of roughly 1.3 to 0.95 between new and old trucks may be too strong once Fleet Manager's ageing costs sit on top. And an old bus at 0.6x is likely too harsh, so the passenger cap and floor want a look first.

The projection runs on the base game's own average-speed curve, realism 0.75 as shipped, and the balanced costs. The fare rate per metre is common to every truck, so it cancels.

It holds in game. On TestMod2 moved to 1930, nine 40 km/h trucks lift line profit 39% a year with the mod and 14% in the base game, and pay back in about 2 years against about 20 (`tools/e2e TestMod2 12 --arms fleetold,fleetnew,basefleetold,basefleetnew`).

## With Fleet Manager

Fleet Manager does fuel, ageing and maintenance. Each mod works alone on the base game, and with both loaded they split the work like this:

| Concern | Speed Matters alone | Fleet Manager alone | Both |
|---|---|---|---|
| Vehicle price and base running cost | the shared cost formula | the shared cost formula | the shared formula, applied once, by Speed Matters |
| Fuel | none, TF3 has no fuel | Fleet Manager's own fuel line | Fleet Manager |
| Ageing and condition | base game | Fleet Manager scales the game's penalties and books maintenance | Fleet Manager |
| Fare multiplier | Speed Matters | base game | Speed Matters |
| Town Delivery rating | Speed Matters | base game | Speed Matters |
| Inflation and cash erosion | Speed Matters | base game | Speed Matters |
| Journal lines | `OTHER` | fuel and `MAINTENANCE` | each its own |

Two rules keep it safe in any load order. Any value both mods touch is multiplied, never set, so the order doesn't matter. And the formula runs once. Speed Matters applies it whenever vehicle costs are on. Fleet Manager looks for `catinspace_speed_matters_1` in `allModParams` and stands down when it's there, so with both loaded the Speed Matters option decides.

Both mods carry `cost_formula.lua` and `model_costs.lua` as identical copies, synced by hand like `reference/tf3`. Fleet Manager keeps the defaults in `cost_config.lua`. `tools/check` fails when either file or any default differs from the Fleet Manager repo beside this one.

The catch is double charging. Base running cost has no energy term, but players read it as "the cost of running the thing", fuel included. With both loaded, the formula's running cost probably wants its energy share taken out, since Fleet Manager charges fuel separately. That's a balance call for the cost statistics.

## Seeing it in game

A bonus you can't see isn't worth much. So the speed bonus and the late penalty sit right next to the game's own money figures: a Delivery Speed card under Balance in the vehicle and line windows, and a net Speed figure in the game bar beside earnings. Each card shows last year's bonus and penalty, with a yearly chart under it.

The numbers go where the game keeps its own. Every 7 game days as shipped (`display.flushDays`), the ticket price script writes the bonus and penalty into each vehicle's, line's and the world's logbook, the way the base town growth script logs its numbers. The cards read them back with the game's own logbook helpers. They're plugins on the game's designed extension points, so nothing in the base windows is patched.

Cargo goes to the vehicle its last leg rode, since the game can hand the event a wagon. The finance window and the statistics tables have no extension point, so they're left alone.

## Mod options

Every dial worth tuning is a mod option, grouped in blocks, so a tester can try any of it from the mod settings with no file edits. Each option picks a value for one or more config paths, and opens on whatever `config.lua` says.

The settings screen is one flat list with no headers or tooltips. So a block is a shared name prefix in a fixed order, and each block opens on its main dial:

| Block | Opens on | Choices | Then |
|---|---|---|---|
| Delivery | how much time changes the fare | Off, Gentle, **Normal**, Strong | crow-flies over route length |
| Cargo | most an early delivery earns | 1.1 to 3, **1.5** | floor, curve width, shelf life |
| Passengers | most an early trip earns | 1.25 to 3, **2** | floor, curve width, patience |
| Stops | time allowed at each stop | 0x to 2x, **1x** | normal stop count per carrier |
| Expected norm | how long a new, faster vehicle earns a speed bonus | Short 0.5x, **Normal 1x**, Long 1.5x, Very long 2x the ramp | where in the market, band width |
| Towns | rate deliveries on how late they are | Off, **On** | cap, curve width, memory |
| Inflation | idle cash erosion | Off, Flat, **Historic**, Random | rates, loan interest (Base game, Low, **Normal**, High), construction cost rise, rank cut |
| Vehicle costs | balance every vehicle from what it can do | Off, Light, **Normal**, Full | carry-anything premium, era rate |

Strength is applied as a power, $m^s$, so Strong sharpens the curve and nothing goes negative.

`options.lua` holds the choices, and `uv run tools/gen_params.py` writes them into `mod.json`. At load, `settings.lua` lays the player's choices over the config. The game passes each choice as an index counting from 1, measured in game (`modOptions.firstIndex`). `tests/unit/settings_spec.lua` fails if any option has no choice matching its config default.

## How the mod is built

Every number is config. It lives in `config.lua`, a Lua table like the game's own `.res.lua` files, and the dials worth tuning show up as mod options. A number in the code is the fallback for when config won't load, and its comment says so.

Thresholds are out. A threshold gets gamed (park just inside it), or it bites a player who never saw it and they're left going "what the hell just happened". So every effect here is a continuous curve, and the tests go looking for jumps.

The mod keeps no vehicle list. Speeds, years on sale and what each vehicle carries come from the models when the game loads, so modded vehicles and base game patches just work.

And the mod touches the base game as little as it can. Highest rung on Fleet Manager's compatibility ladder that does the job, and never a shadowed base file.

## Components

| Module | Layer | In | Out | Tested |
|---|---|---|---|---|
| `config.lua` | data | | every default | unit |
| `curve.lua` | pure | time ratio, tolerance, config | fare or town multiplier | unit |
| `delivery.lua`, `fare.lua` | pure | elapsed, distance, stops, carrier, reference speed, tolerance | one delivery's fare multiplier | unit |
| `options.lua`, `settings.lua` | data, pure | the player's choices, config | the config the mod runs on | unit |
| `reference_speed.lua` | pure | models, year, config | reference speed | unit |
| `town_rating.lua` | pure | town scores over time, config | the share the Delivery rating reads | unit |
| `erosion.lua` | pure | balance, debt, year, config | cash charge or credit | unit |
| `loans.lua` | pure | year, loan size, months, config | loan rate, principal owed, interest top-up | unit |
| `year_index.lua` | pure | construction cost year index, config | the flattened index | unit |
| `cost_formula.lua`, `model_costs.lua`, shared with Fleet Manager | pure | model metadata, config | price and running cost | unit |
| `mod.script.lua` `preRunFn` | adapter | config | construction cost year index | in game |
| `mod_post.script.lua` `postRunFn` | adapter | `api.res.modelRep`, mod options | vehicle costs, rank cut, `settings.res` | in game |
| `fare.script.lua` | adapter | `OnCalcTicketPrice`, `SimCargo`, line stop departures, game time | per-item multipliers, per-town records | in game |
| town rating patch, in `fare.script.lua` | adapter | per-town records | the share the Delivery rating reads | in game |
| `cash.script.lua` | adapter | balance, loans, game time | `OTHER` and `INTEREST` journal entries, loan offer rates | in game |
| `fare_ledger.lua` | pure | each fare's change from the base fare | bonus and penalty per vehicle, line and world | unit |
| `gui/` cards | adapter | logbooks | vehicle, line and game bar readouts | not yet |
| `compat.lua`, `compat_notice` | adapter | a feature that stood down | one plain-words notice | in game |

The pure modules make no `api.` calls and test under `luajit` with `busted`. The charts above are drawn from those same modules by `uv run tools/plot_curves.py`, so they can't drift from the code.

## Compatibility

| Touchpoint | Mechanism | Rung |
|---|---|---|
| Fare multiplier | own game script on `OnCalcTicketPrice` | 1 |
| Rank cut | `postRunFn` multiplies `ticketPriceMultiplierAtMaxLevel` toward 1 | 2 |
| Year index | `preRunFn`, multiplied | 2 |
| Vehicle costs | `postRunFn` on `modelRep`, multiplied, with the base game's difficulty scale kept whole | 2 |
| Cash erosion | `makeJournalBookAssetCmd`, `OTHER` | 1 |
| Loan offer rates | wrap `loan_util` offer functions | 8 |
| Model metadata | read only | 1 |
| Town rating | wraps `town_util.getRatingCargoDelivery`, self-checked | 8 |

The town rating and the loan offers are the two patches, each held to the minimum. The town rating wraps one function, calls one helper, and a self-check stands it down the moment the base game changes. The loan wrap changes one field of an offer the base function built. Anything that stands down tells the player in a plain-words notice. Every touchpoint, how heavy it is and how it backs off: `docs/base-game-overrides.md`. Fleet Manager books under `MAINTENANCE`, Speed Matters under `OTHER`.

## Open

| Question | Affects | Probe |
|---|---|---|
| How several scripts' multipliers combine | rank-cut offset, subsidy safety | P1 |
| Whether `basePrice` already carries difficulty | where $m$ applies | P2 |
| Rail, water and air dwell per stop | `delivery.stops.perStopSeconds` | a multi-stop passenger train, ship or plane line |
| The town window shows the base Delivery rating | town happiness display | the window's `TownRatingStatus` calls `town_util.GetRatings()` in the GUI's own Lua state (`town_react_util.tl:642-647`), where the ticket price script never runs. Town growth reads the patched rating, the window doesn't |

The P numbers are in `reference/tf3/payment.md` (fares) and `reference/tf3/economy.md` (load steps, Fleet Manager).
