-- The mod options, in the order the mod settings screen lists them. Defaults come from config.lua.
-- An option either picks from `choices`, each { label, value } for `path` or { label, { [path] = value, ... } },
-- or scales its config default by each entry in `scale`, for `path` or every entry in `paths`.
-- One that sets several paths needs its own `key`.
-- The settings screen shows one flat list with no group headers or tooltips, so each block shares a name prefix
-- and opens on its main dial.
local wide = { 0.5, 0.75, 1, 1.25, 1.5, 2 }

local function stops(carrier, name, counts)
	local choices = { { "None", 0 } }
	for _, n in ipairs(counts) do
		choices[#choices + 1] = { tostring(n), n }
	end
	return { path = "delivery.stops.saturationStops." .. carrier, name = "normal for a " .. name .. " line",
		tooltip = "Past this many stops on the way, every extra stop costs its full time.", choices = choices }
end

local blocks = {
	{ "Delivery", {
		{ path = "delivery.strength", name = "how much time changes the fare",
			tooltip = "How much early and late deliveries change the fare.",
			choices = { { "Off", 0 }, { "Gentle", 0.5 }, { "Normal", 1 }, { "Strong", 1.5 } } },
		{ path = "delivery.realism", name = "crow-flies over route length", scale = { 0.6, 0.8, 1, 1.2 } },
	} },
	{ "Cargo", {
		{ key = "delivery.cargo.payLevel", name = "pay perishables more than bulk",
			tooltip = "Cargo that spoils fast pays more per km, long-lasting bulk less. Normal pays meat twice iron ore.",
			choices = {
				{ "Base game", { ["delivery.cargo.payLevel.enabled"] = false } },
				{ "Gentle", { ["delivery.cargo.payLevel.enabled"] = true, ["delivery.cargo.payLevel.power"] = 0.2 } },
				{ "Normal", { ["delivery.cargo.payLevel.enabled"] = true, ["delivery.cargo.payLevel.power"] = 0.43 } },
				{ "Strong", { ["delivery.cargo.payLevel.enabled"] = true, ["delivery.cargo.payLevel.power"] = 0.7 } },
			} },
		{ key = "delivery.cargo.payLevel.floor", name = "least bulk cargo earns",
			tooltip = "Follow difficulty: Easy and Normal never pay bulk below base, Hard cuts it to 0.85x, Very Hard up to 0.74x.",
			choices = {
				{ "Follow difficulty", { ["delivery.cargo.payLevel.followDifficulty"] = true, ["delivery.cargo.payLevel.floor"] = 1 } },
				{ "Base pay", { ["delivery.cargo.payLevel.followDifficulty"] = false, ["delivery.cargo.payLevel.floor"] = 1 } },
				{ "0.85x", { ["delivery.cargo.payLevel.followDifficulty"] = false, ["delivery.cargo.payLevel.floor"] = 0.85 } },
				{ "Full spread", { ["delivery.cargo.payLevel.followDifficulty"] = false, ["delivery.cargo.payLevel.floor"] = 0.5 } },
			} },
		{ path = "delivery.cargo.cap", name = "most an early delivery earns",
			choices = { { "1.1", 1.1 }, { "1.25", 1.25 }, { "1.5", 1.5 }, { "2", 2 }, { "3", 3 } } },
		{ path = "delivery.cargo.floor", name = "least a late delivery earns",
			choices = { { "0", 0 }, { "0.1", 0.1 }, { "0.25", 0.25 }, { "0.5", 0.5 }, { "0.75", 0.75 } } },
		{ path = "delivery.cargo.widthAtReference", name = "curve width", scale = wide },
		{ path = "delivery.cargo.tolerancePower", name = "how much shelf life matters",
			choices = { { "None", 0 }, { "Half", 0.5 }, { "Full", 1 } } },
	} },
	{ "Passengers", {
		{ path = "delivery.passengers.cap", name = "most an early trip earns",
			choices = { { "1.25", 1.25 }, { "1.5", 1.5 }, { "2", 2 }, { "3", 3 } } },
		{ path = "delivery.passengers.floor", name = "least a late trip earns",
			choices = { { "0", 0 }, { "0.1", 0.1 }, { "0.3", 0.3 }, { "0.5", 0.5 }, { "0.75", 0.75 } } },
		{ path = "delivery.passengers.widthAtReference", name = "curve width", scale = wide },
		{ path = "delivery.passengers.toleranceSeconds", name = "patience", scale = { 0.5, 1, 2 } },
	} },
	{ "Stops", {
		{ key = "delivery.stops.perStopSeconds", name = "time allowed at each stop",
			tooltip = "Scales the time every carrier gets for each stop on the way. 0x turns the allowance off.",
			paths = { "delivery.stops.perStopSeconds.ROAD", "delivery.stops.perStopSeconds.TRAM",
				"delivery.stops.perStopSeconds.RAIL", "delivery.stops.perStopSeconds.WATER", "delivery.stops.perStopSeconds.AIR" },
			scale = { 0, 0.5, 1, 1.5, 2 } },
		stops("ROAD", "bus or truck", { 2, 4, 6, 8, 10, 12 }),
		stops("TRAM", "tram", { 4, 6, 8, 10, 12, 16 }),
		stops("RAIL", "train", { 2, 3, 4, 5, 6, 8 }),
		stops("WATER", "ship", { 1, 2, 3, 4, 6 }),
		stops("AIR", "plane", { 1, 2, 3, 4 }),
	} },
	{ "Expected norm", {
		{ path = "expectation.rampScale", name = "how long a new, faster vehicle earns a speed bonus",
			tooltip = "Scales how many years a new, faster vehicle takes to become the expected norm.",
			choices = { { "Short", 0.5 }, { "Normal", 1 }, { "Long", 1.5 }, { "Very long", 2 } } },
		{ path = "expectation.percentile", name = "where in the market",
			choices = { { "Middle", 0.5 }, { "Upper", 0.6 }, { "Normal", 0.75 }, { "Leading edge", 0.85 } } },
		{ path = "expectation.band", name = "band width",
			choices = { { "Narrow", 0.05 }, { "Normal", 0.15 }, { "Wide", 0.25 } } },
	} },
	{ "Towns", {
		{ path = "town.enabled", name = "rate deliveries on how late they are",
			tooltip = "Towns rate deliveries on how late they are, not just on time or late.",
			choices = { { "Off", false }, { "On", true } } },
		{ path = "town.cap", name = "most an early delivery counts",
			choices = { { "1.1", 1.1 }, { "1.2", 1.2 }, { "1.5", 1.5 } } },
		{ path = "town.widthAtReference", name = "curve width", scale = wide },
		{ path = "town.windowYears", name = "memory", scale = { 0.5, 1, 2, 4 } },
	} },
	{ "Inflation", {
		{ key = "inflation.erosion", name = "idle cash erosion", tooltip = "Money sitting in the bank loses value each month.",
			choices = {
				{ "Off", { ["inflation.erosion.enabled"] = false } },
				{ "Flat", { ["inflation.erosion.enabled"] = true, ["inflation.erosion.mode"] = "flat" } },
				{ "Historic", { ["inflation.erosion.enabled"] = true, ["inflation.erosion.mode"] = "historic" } },
				{ "Random", { ["inflation.erosion.enabled"] = true, ["inflation.erosion.mode"] = "random" } },
			} },
		{ path = "inflation.erosion.ratePerYear", name = "flat erosion rate",
			choices = { { "1%", 0.01 }, { "2%", 0.02 }, { "3%", 0.03 }, { "5%", 0.05 } } },
		{ path = "inflation.erosion.random.amplitude", name = "random erosion swing", scale = { 0, 0.5, 1, 2 } },
		{ key = "inflation.loans", name = "loan interest follows inflation",
			tooltip = "New loans charge inflation plus a real rate a year, bigger loans more, fixed for the loan. Debt shrinks with inflation.",
			choices = {
				{ "Base game", { ["inflation.loans.enabled"] = false } },
				{ "Low", { ["inflation.loans.enabled"] = true, ["inflation.loans.scale"] = 0.5 } },
				{ "Normal", { ["inflation.loans.enabled"] = true, ["inflation.loans.scale"] = 1 } },
				{ "High", { ["inflation.loans.enabled"] = true, ["inflation.loans.scale"] = 2 } },
			} },
		{ path = "inflation.flattenInfrastructureIndex", name = "cancel the yearly construction cost rise",
			tooltip = "The base game makes building six times dearer from 1900 to 2020. This cancels it.",
			choices = { { "Base game", 0 }, { "Halved", 0.5 }, { "Cancelled", 1 } } },
		{ path = "inflation.removeRankCut", name = "cancel the company rank income cut",
			tooltip = "The base game cuts income as your company ranks up. This cancels it.",
			choices = { { "Base game", 0 }, { "Halved", 0.5 }, { "Cancelled", 1 } } },
	} },
	{ "Vehicle costs", {
		{ key = "vehicleCosts", name = "balance every vehicle from what it can do",
			tooltip = "Prices every vehicle from what it can do, pulling the hand-set outliers in.",
			choices = {
				{ "Off", { ["vehicleCosts.enabled"] = false } },
				{ "Light", { ["vehicleCosts.enabled"] = true, ["vehicleCosts.authoredScaleWeight"] = 0.6 } },
				{ "Normal", { ["vehicleCosts.enabled"] = true, ["vehicleCosts.authoredScaleWeight"] = 0.3 } },
				{ "Full", { ["vehicleCosts.enabled"] = true, ["vehicleCosts.authoredScaleWeight"] = 0 } },
			} },
		{ path = "vehicleCosts.universalPremium", name = "carry-anything premium",
			choices = { { "0%", 0 }, { "5%", 0.05 }, { "15%", 0.15 }, { "30%", 0.3 } } },
		{ path = "vehicleCosts.eraRate", name = "newer is cheaper per year",
			choices = { { "Off", 0 }, { "0.2%", 0.002 }, { "0.5%", 0.005 }, { "1%", 0.01 } } },
	} },
}

local options = {}
for _, block in ipairs(blocks) do
	local group, list = block[1], block[2]
	for _, option in ipairs(list) do
		option.group = group
		option.name = group .. ": " .. option.name
		options[#options + 1] = option
	end
end
return options
