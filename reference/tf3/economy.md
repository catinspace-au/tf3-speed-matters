# TF3 economy -- inflation, the cost index, vehicle costs

How TF3 inflates, which costs follow the calendar, how vehicle price and running cost are derived, and the levers a mod has on each. Read from the install's archives and declarations, 2026-10-20. The probes at the end need the running game.

## How to read the references

- `I/` is the install root, `~/Library/Application Support/Steam/steamapps/common/Transport Fever 3/`.
- Base content ships inside zips under `I/base/content/`. A reference written `game_mechanics.zip:game_mechanics/company/company_growth.script.tl:48` means that member of that zip, line 48. In-game it is the resource path `::/game_mechanics/company/company_growth.script.tl`.
- `unzip -p <zip> <member>` reads a single member. Some directory entries carry a non-standard `UG\x03\x04` signature that breaks a full `unzip`, so `tools/extract_text.py` uses Python `zipfile` to extract every text member at once.
- [M] = measured: read off the file or produced by a command. [C] = concluded: inferred, with what would disprove it.

## Verdicts

| # | Question | Verdict | Evidence |
|---|---|---|---|
| 1 | Company-level income cut: where, formula, can a mod change or zero it | **PROVEN** | Linear in rank 1..15 to `ticketPriceMultiplierAtMaxLevel`, set from the Inflation setting. Zero it with the setting "None", or by writing the res in `postRunFn` (shipped `urbangames_tycoon` writes the same res) |
| 2 | Year cost index: curve, scope, exposed to mods, any income year index | **PROVEN** curve and exposure, **UNKNOWN** for streets, tracks and vehicles engine-side | `baseConfig.treeCostYearMultipliers` 1900=1.0 to 2020=6.0, set in base `preRunFn`, typed in `BaseConfig`. Applies to constructions flagged `costsYearProgression`, their modules, and trees. Delivery income has no year index. Subsidies and loan offers each carry their own hard-coded year index |
| 3 | Vehicle price and running cost formula | **PROVEN** (Lua side) | `model_metadata_util.lua:488-551`. All 334 shipped vehicle `.mdl` (311 base, 23 DLC) author `price = -1` and `runningCosts = -1`. No year or era term. Condition penalty and depreciation are engine-side |
| 4 | Levers per mechanism | **PROVEN / DECLARED / BLOCKED per row** | Levers table below |
| 5 | Difficulty settings | **PROVEN** | Four presets only: Easy, Normal, Hard, Very Hard. There is no "Extreme Hard". Very Hard already sits at the maximum of every economy slider |

## Company-level income reduction

**The chain** [M]:

1. Game setting "Inflation", `I/base/mod.json:456-471`, values None, Low, Normal, High, Very High, default index 2 (Normal). Its own tooltip says it reduces passenger and cargo income "proportionally to the company rank".
2. `base.zip:base/difficulty_util.tl:50` maps it: `level2InflationFactor = { 1, 0.9, 0.75, 0.6, 0.5 }`.
3. Base `postRunFn` writes the result into a game-script config: `base.zip:base/mod.script.tl:694-697` sets `ticketPriceMultiplierAtMaxLevel` in `::/game_mechanics/company/company_growth_config.res` (the res ships 0.5, `game_mechanics.zip:game_mechanics/company/company_growth_config.res.lua:6`, and is always overwritten).
4. `game_mechanics.zip:game_mechanics/company/company_progression_util.tl:25-40`:

```lua
return 1 + (level - 1) * (ticketPriceMultiplierAtMaxLevel - 1) / (maxRank - 1)   -- maxRank = 15 (:21-23)
```

   Returns nil at rank 1 or when the setting is 1, meaning no multiplier.
5. `company_growth.script.tl:48` stores it per company. `:121` subscribes to `OnCalcTicketPrice`, and `:159-170` answers that event from `TransportVehicleSystem` (cargo) and `SimEntityAtVehicleSystem` (passengers) with `multipliers[0] = multiplier`, commented "multipliers[0] is used for all".

**The table** [M], computed from the formula:

| Setting | Preset that uses it | Rank 2 | Rank 5 | Rank 10 | Rank 15 (Tycoon) | Cut per rank |
|---|---|---|---|---|---|---|
| None | -- | 1.0 | 1.0 | 1.0 | 1.0 | 0 |
| Low | Easy | 0.993 | 0.971 | 0.936 | 0.90 | 0.71% |
| Normal | Normal | 0.982 | 0.929 | 0.839 | 0.75 | 1.79% |
| High | Hard | 0.971 | 0.886 | 0.743 | 0.60 | 2.86% |
| Very High | Very Hard | 0.964 | 0.857 | 0.679 | 0.50 | 3.57% |

Rank names are `company_static_util.tl:7-22`, rank 15 is "Tycoon".

**What drives the rank** [M]:

- The multiplier is computed from the POTENTIAL level, the one earned from experience, not the level the player has applied (`company_growth.script.tl:39-48`, applying is a separate `applyLevel` event at `:153-157`). Delaying a promotion does not delay the cut.
- Experience is raised to the world's residential population every update (`company_growth.script.tl:25-27`, `company_util.tl:365-371`). Rank thresholds scale from `basePopulation`, the world population at new game (`company.script.tl:393-395`, `company_progression_util.tl:6-14`). The cut therefore tracks world population growth since game start, not profit or the calendar.
- `urbangames_tycoon` sets `enforcedLevel = 15` (`I/mods/release/urbangames_tycoon/content/mod.script.tl:4-9`). That changes the reported level (`company_progression_util.tl:84-90`) but NOT the multiplier, which `company_growth.script.tl:48` still derives from experience. [C] from reading only, disproved if a tycoon-mod game at low population earns 50% less than a normal game.

**Changing it**:

- Player setting "None" removes it with no code [M: `company_progression_util.tl:36-38` returns nil when the factor is 1].
- A mod `postRunFn` can write `ticketPriceMultiplierAtMaxLevel = 1` with `api.res.genericRep.get(...):setData(...)`, the same form `urbangames_tycoon` uses on the same res. A mod `postRunFn` runs after the base one, so the write survives: measured in game 2026-10-21, it read 0.75 before writing 1, and the fare script saw 1 at runtime (P5).
- A mod game script can also answer `OnCalcTicketPrice` with its own multiplier. How the engine combines several handlers' returns is not in Lua (probe P1).

## Cost index by year

**The curve** [M], `base.zip:base/mod.script.tl:92-100`, typed at `I/api/tealdef/api/type.d.tl:3717`:

| Year | 1900 | 1920 | 1940 | 1960 | 1980 | 2000 | 2020 |
|---|---|---|---|---|---|---|---|
| Multiplier | 1.0 | 1.5 | 2.2 | 3.2 | 4.0 | 5.0 | 6.0 |
| Implied rate to next key | 2.05%/yr | 1.93% | 1.89% | 1.12% | 1.12% | 0.92% | -- |

1.50%/yr averaged over 1900-2020. Evaluated by the engine function `api.engine.util.construction.getCostMultiplierForYear(costMultipliers, year)` (`I/api/tealdef/api/engine/util.d.tl:818-822`). Interpolation and clamping outside 1900-2020 are engine-side (probe P2). The binary carries the field name: `strings` on `I/TransportFever3` finds `treeCostYearMultipliers` and `costsYearProgression`.

**What it applies to** [M], every Lua call site of `getCostMultiplierForYear`:

| Target | Year used | Evidence |
|---|---|---|
| Upkeep of a construction whose desc has `costsYearProgression` | current year | `gui.zip:gui/entity_window/entity_window_util.tl:183-193` |
| Build cost of such a construction | build year, applied engine-side | `gui.zip:gui/construction/construction.tl:3676` "cost is adjusted by updateFn". No Lua construction script contains a year cost term (`rg -i year` over `scripts.zip:scripts/construction` finds only availability windows and the tram catenary date in `param_util.tl`) |
| Street terminals (bus and truck stops) | current year, cost and upkeep | `construction.tl:3683-3690` |
| Station modules added later | cost at the PARENT construction's build year, upkeep at current year | `construction.tl:3710-3718`, build year from `constructionComp.params["year"]` at `construction.tl:4352-4357` |
| Trees | current year, on `baseConfig.costs.tree` | `construction.tl:3695-3706` |
| Meta constructions | all flagged true by the GUI | `construction_react_util.tl:1149` |

No shipped `.con.lua` sets `costsYearProgression`, so which constructions carry it is decided engine-side (probe P4). The shipped stations and maintenance stations do carry it, per the video match below.

**What it does not reach in Lua** [M]: vehicles (vehicle store prices from `metadata.cost.price`, `vehicle_store_window.tl:3758-3768`, running costs from `metadata.maintenance.runningCosts`, `vehicle_store_util.tl:310-313`, neither with a year term), streets, tracks, bridges (no call site). Engine-side for these is probe P3 and P4.

**Two more year indexes, hard-coded in Lua** [M]:

- Subsidy rewards: `game_mechanics.zip:game_mechanics/finance/finances_util.tl:87-90`, linear 1.0 at 1900 to 4.0 at 2000, clamped, rounded up to 10k. Used by all four subsidy scripts (`deliver_cargo.script.tl:120,127` and siblings).
- Loan offer sizes: `finance/loan_util.tl:7-10`, geometric 0.4 at 1900 to 2.4 at 2020 (6x), clamped.
- Loan rates: Small 3-5%, Medium 5-8%, Large 8-10%, ExtraLarge 10-12%, a random whole percent per offer, no year term (`loan_util.tl` create functions). The loan window labels it "Annual Interest Rate" (`finances_loan_gui.tl:347`), but each month charges `percentage` of that month's principal repayment, so the whole loan pays `percentage` once, about 0.5-5% a year. Repaying early waives the interest still to come (the interest line is commented out in `loan.script.tl` Repay). Offers refresh half a year after they appear. `createAvailableLoans` fills each slot from a random create function, then renames it to the slot's type.
- `ug_require "/game_mechanics/finance/loan_util.tl"` from a mod game script returns the module the base loan script calls, so wrapping its create functions sets the offers (measured 2026-11-08). `api.engine.system.gameScriptSystem.getEntityForGameScript("::/game_mechanics/finance/loan.gs")` reads the loan state from a game script.

Neither reads `treeCostYearMultipliers`. Changing either means wrapping a cached module table (rung 8).

**Income has no year index** [M]: `economy.zip:economy/cargo_income.script.lua:10-17` is `incomeFactor * difficultyFactor * travelDistance` (passengers also `* (0.5 + vehiclePriceFactor)`). The `OnCalcTicketPrice` handlers that return multipliers are company rank (`company_growth.script.tl:159-170`) and completed subsidies, 2x (`deliver_cargo.script.tl:456-484`, `deliver_passengers.script.tl:284-303`). None reads the year.

**Who sets the scales** [M]: base `preRunFn` builds `baseConfig.costs` with `infrastructureMaintenanceScale`, `infrastructureCostScale`, `vehicleMaintenanceScale`, `vehiclePurchaseCostScale` from the difficulty sliders (`mod.script.tl:19-42,221-239`). `constructWithModules` applies `infrastructureCostScale` to build and bulldoze cost and defaults upkeep to cost/6 (`scripts.zip:scripts/construction/construction.script.tl:23-47`). Base `postRunFn` applies all four scales to the resource repositories (`base.zip:base/post_run_util.tl:23-121`).

## Vehicle price and running cost formulas

`base.zip:base/model_metadata_util.lua:488-551`, registered as a `loadModel` modifier at `base_mod.lua:81` [M]. It runs only when `cost.price < 0` or `runningCosts < 0`, which is every shipped vehicle.

```
c = 3700/1000 m * (365 * 4 s) / 2 * 0.5 / 2  = 675.25
    -- "divide by two to allow profitablity delivering one way"
    -- "reduce costs to account for the purchase of the vehicle"
    -- "divide by 2 to account ticket price reduction per company level"
capacity = sum over compartments of the largest cargo-carrying loadConfig capacity, / 4     (:422-447)
v = average speed in m/s from top speed (:449-470)
    ROAD, TRAM:  (topKmh^0.78 + 4) / 3.6
    RAIL:        (topKmh^0.86 + 10) / 3.6
    AIR:         (-0.0000203 k^2 + 0.17 k + 28.36) / 3.6,  k = min(topKmh, 4000)
    WATER:       topSpeed * 0.65
raw = AIR, WATER, ROAD, or a powered TRAM with capacity:   v * capacity * c
      otherwise (rail, unpowered tram):                     v * capacity * c * 0.5
                                                          + v * (powerKw / topKmh * 12.5) * c * 0.5
price        = raw * 6 * priceScale            (priceScale default 1)
runningCosts = raw * runningCostScale          (runningCostScale default 1)
```

- No year, era, age or energy term [M]. `lifespan` is not an input: it feeds only age display (`gui.zip:gui/line_vehicle_mgmt/vehicle_util.tl:31-33`, `lifespan * 1000` ms). `maintenanceScale` is declared (`type.d.tl:3961-3967`) and read by nothing in Lua.
- Purchase price is six years of running cost, before the two authored scales [M]. Across the 334 vehicles the price-to-running ratio is 6.0 for 213, 7.2 for 46, 4.8 for 24, 12.0 for 16, and a tail up to 36.
- A locomotive's cost is close to proportional to engine power, about 650-950 per kW per year (36 locomotives). Power earns nothing directly.
- Difficulty then multiplies `price` and `runningCosts` in base `postRunFn` (`post_run_util.tl:54-81`). Defect at `:72`: when `runningCosts < 0` it ROUNDS the scale, `mathutil.round(runningCostScale * maintenanceCostScale)`, so 0.75 and 1.25 become 1. It does not bite shipped vehicles, which are already derived to a positive value by then.
- Condition penalty [M, GUI mirror]: running cost shown as `runningCosts * (1 + getMaintenanceRunningCostPenalty(maintenanceState))` (`vehicle_store_util.tl:256-259`), only when `advancedOptions.vehicleMaintenanceRunningCostsEffect > 0`. Difficulty sets that effect to 0, 0.5, 1, 1.5 or 2 (`mod.script.tl:241-245`, `difficulty_util.tl:42`). The penalty curve itself is engine-side (`I/api/tealdef/api/engine/util.d.tl:500-504`, probe P8).
- Depreciation and resale (`getDepreciatedValue`, `getPartPrice`) are engine-side (`util.d.tl:465-472`, probe P11).

**Re-derived for every shipped vehicle** [M]: `tools/vehicle_costs.lua` loads each `.mdl` in a sandbox and applies the formula above, 334 rows. Cheapest locomotive in service by year (before difficulty):

| Year | Cheapest loco running/yr | Model, km/h, kW | Median loco |
|---|---|---|---|
| 1900 | 182,478 | BR 89 (Prussian T3), 50, 200 | 318,733 |
| 1920 | 318,733 | Mogul 2-6-0, 75, 400 | 437,689 |
| 1940 | 366,397 | Alco HH600 switcher, 70, 450 | 898,496 |
| 1980 | 610,500 | DB V100, 90, 809 | 1,276,684 |
| 2000 | 937,561 | China DF5, 80, 1200 | 2,665,238 |
| 2020-2060 | 1,428,521 | BR 246 Traxx, 160, 2200 | 2,719,960 |

The rise is model availability: low-power locomotives reach `yearTo` (BR 89 ends 1920) and their replacements carry more power. Running cost per unit of capacity per km/h of top speed FALLS with speed (road 37 to 22, rail 18 to 11, air 18 to 9), so the formula is sublinear in speed, not punitive.

[C] Why faster vehicles still lose: running cost scales with formula speed times capacity, while delivery income scales with crow-flies distance times units delivered, and industry output caps the units. A faster vehicle on a volume-capped or stop-heavy line pays for speed it cannot turn into extra units. Disproved if a measured line shows realised average speed tracking the formula's `v` and income per vehicle-year rising with it.

## Difficulty

Presets [M], `base.zip:base/difficulty_util.tl:90-199`, buttons `gui.zip:gui/menu/difficulty_react_util.tl:21-26`. Mod params are the 0-based `defaultIndex` plus 1 [C, strong]: every `mod.json` default equals the Medium preset under that mapping, `getScale` rejects levels below 1 (`difficulty_util.tl:243`), and weather maps `index == 1` to its first value (`mod.script.tl:702`). Confirmed in game (P6).

| Field (scale table) | Easy | Normal | Hard | Very Hard |
|---|---|---|---|---|
| Industry productivity | 1.5 | 1.0 | 0.75 | 0.5 |
| Industry closure probability factor (x 0.011/yr) | 0 | 1 | 2 | 8 |
| Passenger and cargo income | 1.0 | 1.0 | 1.0 | 1.0 |
| Vehicle purchase, vehicle maintenance, infrastructure build, infrastructure upkeep | 0.5 | 1.0 | 1.25 | 1.5 |
| Vehicle maintenance effect (condition penalties) | 0.5 | 1.0 | 1.5 | 2.0 |
| Subsidies offered / risk | Often / None | Sometimes / Fair | Rarely / Risky | Never / Very Risky |
| Landmark resources | 0.5 | 1.0 | 2.0 | 4.0 |
| Inflation (rank-15 income multiplier) | 0.9 | 0.75 | 0.6 | 0.5 |
| Town sensitivities (traffic, happiness, delivery, noise, pollution) | Low | Normal | High | Very High |

- Very Hard is already the maximum or minimum of every economy slider. A "Custom" game can only go further on the town sensitivities, to "Extreme" (`I/base/mod.json:485-574`).
- Income is never scaled by difficulty except through the inflation rank cut.
- Field routes: income through `baseConfig.economy.cargoIncomeScript.params.difficultyFactor` and the passenger twin (`mod.script.tl:207-219`), costs through `baseConfig.costs` (`:221-239`), condition effects through `baseConfig.advancedOptions.vehicleMaintenance*Effect` (`:241-245`), inflation through the company res (`:694-697`).

## Levers, ranked on the compatibility ladder

PROVEN = a shipped mod or base code does it through the same surface a mod gets. DECLARED = typed and present, no shipped mod does it. BLOCKED = no surface.

| Lever | Rung | Moves | Status | Evidence | Fleet Manager overlap |
|---|---|---|---|---|---|
| Player setting Inflation = None | 1 | Removes rank cut | PROVEN | `company_progression_util.tl:36-38` | none |
| `baseConfig.treeCostYearMultipliers` in `preRunFn` | 2 | The infrastructure year index: flatten, reshape, or replace with a CPI series | PROVEN by base, mod ordering proven by `urbangames_no_costs` (sets `noCosts` after base sets it false, `mod.script.tl:82`) | `mod.script.tl:92-100`, `type.d.tl:3717` | none planned. Becomes the shared year index if both mods read it |
| `baseConfig.costs.vehicleMaintenanceScale`, `vehiclePurchaseCostScale` in `preRunFn` | 2 | One global vehicle cost scalar, all vehicles incl. third-party | PROVEN pattern: `urbangames_campaign_mission_04` multiplies `costs.infrastructureMaintenanceScale` (`content/mod.script.tl:21`) | consumed at `post_run_util.tl:29-30,81` | low |
| `baseConfig.economy.cargoIncomeScript.params.difficultyFactor` and passenger twin in `preRunFn` | 2 | One global income scalar | PROVEN: campaign missions 02-08 set it (`mission_04 content/mod.script.tl:10-15`) | `cargo_income.script.lua:12,16` | none. Shared with the delivery-time work |
| `cargoIncomeScript.fileName` replacement in `preRunFn` | 2 | Whole income formula | DECLARED (base sets it at `mod.script.tl:174-175`). Last writer wins | -- | none. Shared with the delivery-time work |
| `baseConfig.advancedOptions.vehicleMaintenance*Effect` in `preRunFn` | 2 | Condition penalty strength | DECLARED, base sets it | `mod.script.tl:243-245` | MEDIUM: Fleet Manager "tunes the shipped penalties through config" (`docs/architecture.md`, Refusals) |
| Company res `ticketPriceMultiplierAtMaxLevel` in `postRunFn` | 2-3 | Rank cut | PROVEN pattern (`urbangames_tycoon` writes this res). Ordering after base `postRunFn` unproven | `mod.script.tl:694-697` | none |
| `addModifier("loadModel")` on cost and maintenance | 3 | Per-model price and running cost, third-party vehicles too | PROVEN hook (`urbangames_vehicles_no_end_year`). Write order-independent: scale `priceScale`/`runningCostScale` when the value is -1, else scale the value, as `post_run_util.tl:62-75` does | `mod.lua:142-152` runs modifiers in registration order | HIGH: Fleet Manager plans `loadModel` on `runningCosts`/`runningCostScale` |
| `postRunFn` sweep of `api.res.modelRep` | 3 | Same, after every conversion has run | PROVEN by base (`post_run_util.tl:54-81`) | -- | HIGH, same fields |
| `addModifier("loadConstruction")` setting `costsYearProgression` | 3 | Opt a construction in or out of the year index | DECLARED (`type.d.tl:1724`) | -- | none |
| `addModifier("loadCargoType")` pointing a cargo at a time-dependent income function | 3 | Per-cargo income | DECLARED, unexercised | `cargotype.script.lua:14-49` | none. Delivery-time work |
| Game script answering `OnCalcTicketPrice` | 5 | Per-delivery income multiplier, could carry a year index | PROVEN for base scripts and subsidies. Mods ship game scripts (`urbangames_campaign_mission_01/_content.json:2976`). Composition of several returns UNKNOWN | `company_growth.script.tl:159-170` | none. Delivery-time work likely uses it too |
| Journal entry, `makeJournalBookAssetCmd` | 1 (production API) | Any flat charge or credit: cash erosion, income top-up, vehicle surcharge | PROVEN in shipped mods (`urbangames_campaign_mission_02 .../everything.tl:43-48`, type OTHER) and base (`finance/loan.script.tl:101-103`) | -- | HIGH if booked per vehicle under MAINTENANCE. None under OTHER |
| Subsidy and loan year curves | 8 | Their own year indexes | Only by wrapping cached `finances_util` / `loan_util` | `finances_util.tl:87-90`, `loan_util.tl:7-10` | none |
| Per-instance vehicle cost at runtime | -- | -- | BLOCKED: not in `Modifiers`, only a debug command | Fleet Manager `mod-api.md` Blocked table | -- |

## Inflation design options

| Option | What it changes | For | Against |
|---|---|---|---|
| A. Real terms plus cash erosion | Flatten `treeCostYearMultipliers` (rung 2), rank cut off, then book a periodic OTHER entry of minus inflation rate times the net balance | Two rung-2 edits and one journal line. Vehicles and delivery income are ALREADY constant-price, so this brings the one inflating flow back into line. Same economics as "index everything": idle cash loses value, nothing else does. Matches Fleet Manager's constant-2025-dollar fuel. A variable or historical rate drives only the erosion line | Prices never read as historical dollars. Subsidies (4x) and loans (6x) still inflate unless wrapped at rung 8. Flattening makes 2020 infrastructure 1/6 of today's cost, a balance call |
| B. Nominal everywhere | Set `treeCostYearMultipliers` to the chosen CPI curve. Income times the same index per delivery. Vehicle price and running cost times the index at runtime | Prices read as real historical dollars. Subsidies and loans already roughly track | Income hook composition unproven (P1). Vehicles have NO runtime cost lever, so they need a per-vehicle journal surcharge, which is Fleet Manager's ground. Fleet Manager's fuel must then be re-inflated |
| C. Nominal for infrastructure and income, vehicles priced by model vintage at load | B without the runtime vehicle sweep, using CPI at `yearFrom` | No per-vehicle runtime code | An old model keeps its old nominal price and running cost while income inflates, so old vehicles get cheaper every year. Directly works against the modernisation goal |
| D. Income indexed to the existing curve, nothing else | Income times `getCostMultiplierForYear(treeCostYearMultipliers, year)` | One hook | Vehicles stay flat while income rises 6x, so the late game turns easily profitable |

## The four video claims

| # | Claim | Verdict | Evidence |
|---|---|---|---|
| 1 | 3% cut per company level, 15 levels, 45% at tycoon | **PARTLY FALSIFIED** | Mechanism is real and rank-based. It is linear over 14 steps (rank 1 has none), the size is a setting: 25% at Tycoon on Normal, 50% on Very High, 3.57% a rank. "3% x 15 = 45%" fits none of the five settings. Rank follows world population, not profit |
| 2 | Maintenance indexed by year, stops at 2040, one shared index | **CONFIRMED with corrections** | Every video figure is the `treeCostYearMultipliers` curve times a base upkeep times 1.5: bus stop 5,000 (`stations/street.zip:.../small_stops/small_old.con.lua:48`), road maintenance station 10,000 (`depots/road.zip:.../road_maint_station.script.lua:256`), rail maintenance station 40,000 (`depots/rail.zip:.../rail_maint_station.script.lua:171`), giving 7,500 / 15,000 / 60,000 at 1900 and exactly 6x at 2020. The curve's last key is 2020, and the video's own figures are flat from 2020, not 2040. It also scales BUILD cost, and it does not touch vehicles. The video's "depots" are maintenance stations (road depot upkeep is 30,000, `road_depot.script.lua:212`) |
| 3 | Payments not indexed by year | **CONFIRMED for delivery income**, false for subsidies | `cargo_income.script.lua:10-17` and every `OnCalcTicketPrice` handler carry no year. Subsidy rewards scale 1x to 4x, 1900 to 2000 (`finances_util.tl:87-90`) |
| 4 | Loco running cost climbs by era, revenue does not | **NUMBERS CONFIRMED, implied mechanism FALSIFIED** | Derived costs times Very Hard's 1.5: China DF5 937,561 x 1.5 = 1.41M ("1.4M in 2000"), BR 246 Traxx 160 km/h 1,428,521 x 1.5 = 2.14M ("2M in 2040, a 160 km/h unit"). BR 89 ends 1920 ("50 km/h freight train gone by 1920"). No year index applies to vehicles: the same Traxx figure holds from 2008 to 2060. The rise is which models are on sale and their power. One discrepancy: the Alco HH600 switcher, 366k (549k on Very Hard), is on sale 1930-1975 against the video's "about 1.2M by 1940" |

[C] The video was recorded on Very Hard, or with every cost slider at 150%. Five independent figures fit a 1.5 factor exactly. Disproved by the creator's settings screen.

## Collision risk with Fleet Manager

- **HIGH, `loadModel` on `runningCosts`/`runningCostScale`.** Fleet Manager plans to remove a fuel share there. If either mod SETS a value, the later one silently wins. Contract: both only multiply, written order-independently. Or Speed Matters' per-model curve switches off when Fleet Manager is present.
- **HIGH, per-vehicle journal under MAINTENANCE.** Fleet Manager's whole cost model (`docs/architecture.md`, "Charging a fuel cost"). Speed Matters should book nothing per vehicle, and only OTHER for cash erosion.
- **MEDIUM, `advancedOptions.vehicleMaintenance*Effect`.** Fleet Manager plans to tune the shipped penalties. Multiply, never set.
- **SEMANTIC, the currency basis.** Fleet Manager prices fuel in constant 2025 US dollars, deflated with the Minneapolis Fed CPI (`reference/docs/fuel-economics.md:459`). Option A keeps both mods in real terms. Option B forces Fleet Manager to inflate fuel by Speed Matters' index.
- **Low:** `treeCostYearMultipliers`, `baseConfig.costs.vehicle*Scale`, the company res, `OnCalcTicketPrice`. Fleet Manager plans none of them.
- **Detection:** no shipped code shows how one mod sees another is active. `allModParams` in `preRunFn` is keyed by mod id, and Fleet Manager declares `params: null` (`mod/mod.json`), so it may not appear (probe P9).

## Other findings

- TF3 runs on a mixed currency basis. Vehicles and delivery income are constant-price, infrastructure inflates 6x, subsidies 4x, loan offers 6x, on three unrelated hard-coded curves. Only the infrastructure curve is configurable.
- The vehicle cost formula already halves every running cost "to account ticket price reduction per company level" (`model_metadata_util.lua:508`), sized to the res default of 0.5. Removing the rank cut lifts late-game margins by up to 1/0.75 on Normal and 2x on Very High.
- The income cut follows earned (potential) rank, which follows world population. Declining a promotion does not avoid it, and the tycoon mod's forced rank does not apply it.
- No "Extreme Hard" preset exists. Very Hard is already at every economic limit.
- Station modules are priced at the year the station was BUILT (`construction.tl:3710-3718`). Extending an old station is cheap.
- `post_run_util.tl:72` rounds a scale factor, so a 0.75 or 1.25 vehicle maintenance setting would become 1 for any vehicle still at `runningCosts = -1` at that point. Latent for shipped vehicles.
- Two different day lengths in shipped code: the cost formula assumes 4 s a day (`model_metadata_util.lua:502`), `cargotype.script.lua:3` assumes 2,000 ms. One of them misstates "per year" (probe P10).
- Journal labels settle Fleet Manager's open question in name: `Maintenance.VEHICLE` is "Running Costs Vehicles" and `VEHICLE_MAINTENANCE` is "Maintenance Vehicles" (`finances_util.tl:64-75`). Which engine flow books into each is still a probe.
- Fleet Manager's figure of 321 shipped vehicles is 334 here: 311 base plus 23 DLC, all at `price = -1` and `runningCosts = -1`.
- Not followed up: `cargotype.script.lua:14-49` ships three time-dependent income functions taking `timeInMs` (`logisticDecayFn`, `stoneFn`, `constructionMaterialsFn`), and all 46 cargo files use `constantFn` (passengers use the constant `passengersFn`). `calcPassengerIncomeFn` multiplies by `0.5 + vehiclePriceFactor`, and no shipped `.mdl` authors `priceFactor`. `towns.script.tl:425` reads on-time status per delivery through `api.engine.util.cargo.isGoodQuality(simEntity)` inside `OnCalcTicketPrice`.

## Open questions -- each needs an in-game probe

| # | Question | Probe |
|---|---|---|
| P1 | How the engine combines several `OnCalcTicketPrice` returns: multiply, override, or last wins | Mod game script returning `{[0] = 2}`. Compare per-delivery income on one line at rank 1, at rank above 1, and with a completed subsidy |
| P2 | `getCostMultiplierForYear` between keys and outside 1900-2020 | Log it for 1850, 1900, 1910, 1919, 1920, 2030, 2100 against the base table |
| P3 | Any engine-side year term on vehicle running cost or purchase | Same vehicle, `makeGameSetDateCmd` to 1900 then 2000. Log `getRunningCost` and the ACQUISITION journal amount against metadata values |
| P4 | Which constructions carry `costsYearProgression`, and whether streets and tracks are indexed | Log the flag across `constructionRep` and `metaConstructionRep`. Build one road segment in two years and compare the proposal cost |
| P5 | Does a mod `postRunFn` run after the base `postRunFn` | ANSWERED 2026-10-21: yes. The mod's `postRunFn` read 0.75, the base value at that difficulty |
| P6 | Mod params are 0-based index plus 1 | ANSWERED 2026-10-20: yes. `delivery.strength` arrived as 3 against a JSON `defaultIndex` of 2 (`payment.md`, "Measured in game") |
| P7 | Can a replacement income script read the year | `pcall(api.engine.util.getYear)` inside a replacement `calcCargoIncomeFn`, logged |
| P8 | The condition running-cost penalty curve | Log `getMaintenanceRunningCostPenalty(s)` for s = 0 to 1 in 0.1 steps at each effect level |
| P9 | How a mod detects Fleet Manager | Log the keys of `allModParams` in `preRunFn` with Fleet Manager on, params null and then declared |
| P10 | Real day and year length | Log `api.util.getDefaultDayDuration()` and `getDefaultYearDuration()` |
| P11 | Depreciation curve | Log `getDepreciatedValue` at purchase and yearly against `lifespan` |
