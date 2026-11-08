# Transport Fever 3 modding knowledge

Everything learned about how TF3 modding works. This is the accumulating body of knowledge about the GAME, kept separate from the mod's own design and from real-world research.

Add to it whenever something is discovered about TF3 that the next reader would otherwise have to rediscover.

| File | Holds |
|---|---|
| `mod-api.md` | What the API permits. The capability verdict, the read and write surfaces, the hooks, the traps |
| `testing.md` | The dev environment and the test loop. Verified paths, the debug and verbose toggles, the log format, the debug input actions, and the four testing layers |
| `tech-stack.md` | What to learn before starting. ECS, Lua 5.2, Teal, the React-style UI, the command pattern, and the installed toolchain |
| `teal.md` | Writing Teal against the embedded compiler. Its version and patch, the Lua 5.2 runtime, the constructs the base game uses, the local `tl check` setup, the traps, and which files are `.tl` |
| `payment.md` | How a delivery is priced. The formula, the per-cargo parameters, the `OnCalcTicketPrice` hook and its multiplier contract, what a mod can read at delivery, and the routes to change pay |
| `economy.md` | Inflation and costs. The company-rank income cut, the year cost index, the vehicle price and running cost formula, difficulty presets, and the levers ranked |
| `vehicle-metadata.md` | What each vehicle model declares. Top speed, power, tractive effort, lifespan, availability years, and the cargo classes that separate passenger from freight |

## What belongs here

- API surfaces, with the declaration file and line that proves them
- Verified filesystem paths, for the macOS Steam install
- Settings, toggles and input actions
- Traps -- anything that fails silently, or behaves differently from what the documentation says
- Performance ceilings measured by anyone
- Packaging and publishing mechanics
- TF2-to-TF3 differences, clearly marked as such
- Useful external references, with retrieval dates

## What does NOT belong here

- The mod's own design decisions -- those are in `docs/architecture.md`
- Real-world economics research -- `reference/docs/`
- Curve tables and numbers -- `reference/data/`

## The rule that makes this worth keeping

**Prefer the game install over the internet.** TF3 ships its full mod API as typed Teal declarations under `api/tealdef/`, plus 316 files of the base game's own typed mechanics under `base/tealdef/`, plus working first-party example mods under `mods/release/`. Those beat any forum post, and they beat a model's memory of TF2 entirely.

Where something here contradicts the official wiki, the declarations and the shipped code win. Several documented argument lists are already known to be incomplete.

A claim in these files carries the file and line it came from, or it says plainly that it is unverified.
