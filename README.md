# Speed Matters

A Transport Fever 3 mod that pays you for getting stuff there fast, and gives you a reason to finally retire that 1900 steam tram.

TF3 is a great game, and outside the economics it's just excellent. This mod leaves all that alone and fixes the money.

TF3 pays for crow-flies distance and that's it. Speed doesn't matter. Being late doesn't matter. Meanwhile every newer, faster vehicle costs more to buy and run, your income shrinks as the company grows, and the bills climb every year while fares sit still. So the best business in the game is a network of slow 1900 trams you never touch again. That's backwards.

This mod flips it round:

- Get it there early and you earn a bonus, get it there late and you take a hit. On a smooth curve, so there's no magic number to game.
- What counts as "fast" rises as faster vehicles come onto the market, so the old fleet slowly stops cutting it.
- Towns judge your deliveries on the same smooth scale, not on a straight on-time-or-late flag.
- Costs and income move together. The only thing inflation eats is cash sitting idle in the bank, so go spend it.
- Loan interest follows inflation, fixed when you take the loan, and inflation shrinks your debt too. Same as real life.
- One formula prices every vehicle on what it can do, modded ones included. No more universal truck from 1924 that's the best buy forever.

Bricks don't care how long they take. Lettuce does. So each cargo gets its own curve.

Every dial worth tuning is a mod option, grouped by feature with the main switch first, so you can tweak it in the mod settings and see what happens.

It's a side project from someone who already works into the evenings, so it's built to need little upkeep. It touches the base game as lightly as it can, so it plays nicely with other mods and should ride out game updates, and if an update does break a part, that part switches itself off and tells you.

## Urban Games -- help yourself

**If any of this is useful to you, take it. Merge it into the core game, adapt it, or lift one idea out of it. No permission needed and no attribution required beyond what MIT already says.**

## Status

Early. Fares on delivery time, the expected norm, the town score, cash erosion, loan rates and the vehicle cost formula all run in the game. The bonus and penalty cards in the vehicle, line and game bar windows haven't been checked in game yet, and the town window still shows the base game's Delivery rating. The numbers are starting guesses, tuned as it gets played.

## Works with Fleet Manager

[Fleet Manager](https://github.com/catinspace-au/tf3-fleet-manager) is the sibling mod -- fuel, ageing and the whole maintenance mess, done properly. Each works fine alone. Together they share one vehicle cost formula, Fleet Manager adds fuel and ageing on top, and Speed Matters looks after fares, towns and inflation.

## Where things are

- `docs/architecture.md` -- how it works, and the maths behind the curves
- `docs/base-game-overrides.md` -- every place it changes the base game, and how it backs off
- `reference/tf3/` -- what's known about TF3 modding
- `reference/docs/` -- the outside research

## Licence

MIT. See `LICENSE`.

This covers the mod's own code and research only. Transport Fever 3 and its assets belong to Urban Games.
