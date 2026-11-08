-- The player's notice that a game update has switched part of the mod off, in plain words. `feature` picks them.
local MESSAGES = {
	towns = {
		"Speed Matters: towns back to standard",
		"A game update changed how towns rate your deliveries, so Speed Matters has handed that back to the game. "
			.. "Towns judge each delivery on time or late again until the mod is updated. Fares and the rest of the mod still work.",
	},
	fares = {
		"Speed Matters: standard fares",
		"A game update changed how deliveries are paid, so Speed Matters is paying the game's standard fares until the mod "
			.. "is updated. Fast and slow deliveries earn the same again.",
	},
	loans = {
		"Speed Matters: standard loan rates",
		"A game update changed how loans are offered, so Speed Matters is leaving loan interest to the game until the mod "
			.. "is updated. The rest of the mod still works.",
	},
	cash = {
		"Speed Matters: no cash erosion",
		"A game update changed the company accounts, so Speed Matters has stopped charging inflation on money in the bank "
			.. "until the mod is updated. The rest of the mod still works.",
	},
}

local FALLBACK = {
	"Speed Matters: part switched off",
	"A game update changed something Speed Matters relies on, so that part is back to the game's standard behaviour "
		.. "until the mod is updated.",
}

local function useDataState(params)
	local m = MESSAGES[params and params.feature] or FALLBACK
	return { title = m[1], description = m[2], icon = "::/gui/radial_menu/icons/notification_exclamation_mark_48.tga" }
end

-- A plain Lua script hands its table to the game through data(), like every shipped .script.lua.
function data()
	return { useDataState = useDataState }
end
