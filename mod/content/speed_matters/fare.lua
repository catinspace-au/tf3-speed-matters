-- One priced item's fare multiplier, from what the game hands the ticket price event. The maths is in
-- docs/architecture.md. Every coefficient comes in from config.
-- In game, require only resolves a mod-prefixed .lua path. Outside it, busted loads by module name.
local function load(name)
	local ok, module = pcall(require, "catinspace_speed_matters_1::/speed_matters/" .. name .. ".lua")
	if ok and type(module) == "table" then
		return module
	end
	return require("speed_matters." .. name)
end

local curve = load("curve")
local costFormula = load("cost_formula")
local delivery = load("delivery")

local fare = {}

-- The distance the game pays on. The event's own distance field arrives empty, so it comes back out of the
-- fare: basePrice = income per metre * difficulty * distance.
function fare.paidDistance(basePrice, incomePerMetre, difficulty)
	local rate = (incomePerMetre or 0) * (difficulty or 0)
	if type(basePrice) ~= "number" or basePrice <= 0 or rate <= 0 then
		return nil
	end
	return basePrice / rate
end

-- Cargo: measured time since the first pickup against the expected time for the paid distance, over every leg the
-- item rode (`item.legs`, else one leg on `item.carrier`). Returns the multiplier and r.
function fare.cargo(item, cfg, base)
	local distance = fare.paidDistance(item.basePrice, item.incomePerMetre, item.difficulty)
	if distance == nil or item.elapsedSeconds == nil then
		return 1, nil
	end
	local legs = item.legs or { { carrier = item.carrier, referenceTopSpeed = item.referenceTopSpeed, share = 1 } }
	return delivery.tripMultiplier(item.elapsedSeconds, distance, legs, item.toleranceSeconds, cfg, base,
		(item.stops or 0) + (cfg.cargo.endStops or 0))
end

-- A cargo's pay over the base game's, from its shelf life: (shelf life / pivot) ^ -power, held between floor and cap.
-- The base game pays every cargo the same per metre, so this is what pays perishables more than ore.
function fare.payLevel(toleranceSeconds, cfg)
	if not (cfg and cfg.enabled ~= false and type(toleranceSeconds) == "number" and toleranceSeconds > 0) then
		return 1
	end
	local level = (toleranceSeconds / cfg.pivotSeconds) ^ -cfg.power
	return math.max(cfg.floor, math.min(cfg.cap, level))
end

-- The pay level floor for the base game's vehicle purchase cost setting, its index counting from 1 at 50%.
function fare.payLevelFloor(cfg, costScaleIndex)
	if cfg.followDifficulty and cfg.floorByDifficulty then
		return cfg.floorByDifficulty[costScaleIndex] or cfg.floor
	end
	return cfg.floor
end

-- Stops passed riding from line stop `from` to `to` (0-based) on a line of `count` stops, wrapping past the end.
function fare.stopsPassed(from, to, count)
	if not (from and to and count and count > 0) then
		return nil
	end
	return (to - from - 1) % count
end

-- Passengers: measured time from the vehicle leaving the boarding stop, when the game has it. Otherwise r is how
-- much slower the vehicle runs than the expected norm.
function fare.passenger(item, cfg, base)
	local distance = fare.paidDistance(item.basePrice, item.incomePerMetre, item.difficulty)
	if distance ~= nil and item.elapsedSeconds ~= nil and item.elapsedSeconds > 0 then
		return delivery.multiplier(item.elapsedSeconds, distance, item.carrier, item.referenceTopSpeed,
			cfg.passengers.toleranceSeconds, cfg.passengers, cfg, base, (item.stops or 0) + (cfg.passengers.endStops or 0))
	end
	if not (item.vehicleTopSpeed and item.vehicleTopSpeed > 0 and item.referenceTopSpeed and item.referenceTopSpeed > 0) then
		return 1
	end
	local expected = costFormula.averageSpeed(item.carrier, item.referenceTopSpeed, base)
	local actual = costFormula.averageSpeed(item.carrier, item.vehicleTopSpeed, base)
	if expected <= 0 or actual <= 0 then
		return 1
	end
	local m = curve.multiplier(expected / actual, curve.paramsFor(cfg.passengers.toleranceSeconds, cfg.passengers))
	return m ^ cfg.strength
end

return fare
