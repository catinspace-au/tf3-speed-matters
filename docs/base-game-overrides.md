# Base game overrides

Every place Speed Matters changes how the base game behaves, how heavy-handed each one is, and how it backs off. Open this after a game update, and before adding anything new.

The bar is light touch. Multiply, never set, so other mods keep their effect in any load order. Change the input to a base mechanism rather than replacing the mechanism. Give every change an off switch, and degrade to base-game behaviour when a hook isn't there.

Patching base code is the last resort, and only where nothing cheaper does the job. Then it's the fewest touch points that keep the feature whole. A game update can change anything a patch leans on, so a patch that copies base logic checks that copy against the base answer on every call, and stands down at the first mismatch.

When anything stands down, the player hears about it. One in-game notice per feature per save, through the game's own notifications (`compat.lua`, `compat_notice.script.lua`), saying in plain words what's back to standard and that the rest still works.

## The register

| # | What | Mechanism | Rung | Weight | Back-off |
|---|---|---|---|---|---|
| 1 | Fare multiplier per delivery | own game script returns per-item multipliers on `OnCalcTicketPrice` | 1 | light | stacks with the base game's own multipliers, `delivery.enabled` off switch |
| 2 | Company-rank income cut | `postRunFn` multiplies `ticketPriceMultiplierAtMaxLevel` in `company_growth_config.res` toward 1, to the power `removeRankCut` | 2 | light | one config value, the base game's own route for it, and every rank scales with it. A renamed field means "left alone" and the base cut stands |
| 3 | Infrastructure year cost index | `preRunFn` on `baseConfig.treeCostYearMultipliers` | 2 | was heavy | multiply each year by (first year / that year) to the power `flattenInfrastructureIndex`, instead of setting it flat, so another mod's scaling of the index survives |
| 4 | Town Delivery rating | wrap `town_util.getRatingCargoDelivery` | 8 | heavy | swaps only the on-time share it reads. The game's ramp, levels and sensitivity stay. A self-check stands it down the moment the base calculation changes, and a missing target means no patch. Both leave base behaviour |
| 5 | Vehicle price and running cost | `postRunFn` on `api.res.modelRep`, after the base game applies its difficulty cost scales the same way (`base/post_run_util.tl:54-81`), so the player's options reach it | 2 | was heavy | multipliers on the model's current costs (`cost_formula.multipliers`), never a set, so a mod that multiplies later stacks. The difficulty scale is divided out of the authored ratio first, so it keeps its full effect. Scale-1 base vehicles are untouched except the universal premium, and 30% of every authored scale survives |
| 6 | Cash erosion | journal entry under `OTHER` | 1 | light, but a new cost | `inflation.erosion.enabled` off switch, historic by default. Erodes net debt as a credit only while loans follow inflation |
| 7 | Speed bonus and late penalty in the vehicle window, line window and game bar | the mod's own logbook entries on each vehicle, line and the world (`makeJournalLogEntryCmd`, the base `town_growth` pattern), shown by plugin cards on the base extension points | 1 | light | `display.enabled` off switch. A card that can't read its logbook says "No delivery times recorded yet." and the game bar readout hides |
| 8 | Loan offer rates and interest | wrap `loan_util.createSmallLoan`, `createMediumLoan`, `createLargeLoan`, `createExtraLargeLoan` to set each new offer's `percentage` to a rate a year, then book the rest of that rate on the balance owed as `INTEREST` | 8 | medium | changes one field of a loan the base function built, nothing copied. `inflation.loans` off switch, also off with erosion off. A missing module or function means no patch and a notice. Base-priced loans, in whole percents, keep base terms. Unreadable loan state books no interest and erodes no debt |

Rungs are Fleet Manager's compatibility ladder (its `docs/architecture.md`, "Compatibility"). Rows 4 and 8 are the only ones past rung 3, and each has its own entry below.

## 4 -- Town Delivery rating: GO, probe passed

Measured 2026-10-20: a game script loads `town_util` with `ug_require "/game_mechanics/towns/town_util.tl"`, replaces `getRatingCargoDelivery`, and the towns script then calls the replacement. Each Lua state loads its own copy of the module, so the mod patches once per state.

**Why.** The base game judges a town's deliveries on one boolean per item, so a steady line falls from Excellent to VeryPoor in one step (`docs/architecture.md`, "Town happiness"). The smooth score needs the rating to read a different on-time share. No event or config feeds that share in.

**How.** Wrap `town_util.getRatingCargoDelivery(entity, townState)` (`game_mechanics/towns/town_util.tl:505-519`). The wrapper always calls the original first. It then feeds the mod's per-town share, in place of `1 - late / max(10, total)`, through the same sensitivity and ramp. Two touch points in all: that one function, and `getRatingSensitivity` for the town's sensitivity.

**Self-check.** The ramp and the share calculation are copies, so every call re-does the base calculation from the engine's own delivery stats and compares it with what the original just returned. The first mismatch means the base game changed. The patch stands down for good in that Lua state, logs both values once, and the base rating stands from then on. So a TF update can switch the feature off, but it can't leave it quietly wrong.

**Breaks when.** The module moves, the function is renamed or changes signature, or the towns script stops calling it through the module table. Each of those means no patch, or a self-check failure, and base behaviour.

**Detect.** `town rating patched` once per Lua state. `town rating patch stood down` on a self-check failure. The `town <id> delivery rating base= mod=` log lines show the swap. The town window doesn't: it works the rating out in the GUI's Lua state, which the patch never reaches (`town_react_util.tl:642-647`).

**Fallback.** Leave the base rating alone, and tell the player once through `compat.lua`.

**Proven.** The towns script calls through the module table, so a patch made from the mod's game script takes effect.

## What a GO entry must state

Why, how (with the base file and line), what breaks it, how a break shows, and what the feature falls back to. Same as Fleet Manager's register.

## 8 -- Loan offer rates: GO, probe passed

**What.** `cash.script.lua` loads `loan_util` with `ug_require "/game_mechanics/finance/loan_util.tl"` and wraps the four offer functions. Each wrapper calls the base function, then sets the new loan's `percentage` to the rate a year from `loans.lua`. Amount, term, repayments and the half-yearly refresh stay the base game's (`finance/loan.script.tl`). Each erosion interval the script reads `obtainedLoans` from the base loan script's state and books the interest the base repayments don't cover as `INTEREST`.

**Why.** The loan window labels `percentage` an annual rate, but the base game charges it once over the whole loan, with no link to the year. With debt eroding, a long loan at base rates would pay for itself. No event or config sets the offer rate.

**Proven.** Measured 2026-11-08 with the e2e `probe` arm on TestMod2: after the next offer refresh the Medium loan came up at 5.528%, a rate only `loans.lua` gives, and the first erosion interval booked an `INTEREST` line from the base loan script's `obtainedLoans`. Offers made before the patch keep their whole-percent base rate until the half-yearly refresh replaces them.

