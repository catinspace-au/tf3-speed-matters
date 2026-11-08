-- A town's smoothed on-time share, from each delivery's town score. The maths is in docs/architecture.md.
-- State per town is three numbers, so it saves cheaply: faded delivery count, faded score sum, time of the last update.
-- In game, require only resolves a mod-prefixed .lua path. Outside it, busted loads by module name.
local function load(name)
	local ok, module = pcall(require, "catinspace_speed_matters_1::/speed_matters/" .. name .. ".lua")
	if ok and type(module) == "table" then
		return module
	end
	return require("speed_matters." .. name)
end

local curve = load("curve")

local townRating = {}

-- One delivery's town score g(r): the fare curve's shape with the town config.
function townRating.score(r, tolerance, cfg)
	return curve.multiplier(r, curve.paramsFor(tolerance, cfg))
end

-- The base game's Delivery rating ramp (game_mechanics/towns/town_util.tl:505-519), fed the mod's share in place of
-- the on-time share.
function townRating.rating(share, sensitivity)
	if sensitivity <= 0 then
		return 1
	end
	local low = 1 - math.exp(-0.35667 * sensitivity)
	local s = math.min(1, math.max(0, sensitivity))
	local high = -1.2 * s * s + 2.2 * s
	if high <= low then
		return share >= high and 1 or 0
	end
	return math.min(1, math.max(0, (share - low) / (high - low)))
end

function townRating.new()
	return { count = 0, score = 0, at = nil }
end

local function fadeTo(state, now, windowYears)
	if state.at ~= nil and now > state.at then
		local keep = math.exp(-(now - state.at) / windowYears)
		state.count = state.count * keep
		state.score = state.score * keep
	end
	state.at = math.max(state.at or now, now)
end

-- Record one delivery's town score `g` at `now`, in years.
function townRating.add(state, g, now, windowYears)
	fadeTo(state, now, windowYears)
	state.count = state.count + 1
	state.score = state.score + g
	return state
end

-- The share the Delivery rating reads in place of the game's on-time share. Too few deliveries count the gap as on time.
function townRating.share(state, now, cfg)
	fadeTo(state, now, cfg.windowYears)
	local topUp = math.max(0, cfg.minimumDeliveries - state.count)
	return math.min(1, (state.score + topUp) / math.max(cfg.minimumDeliveries, state.count))
end

return townRating
