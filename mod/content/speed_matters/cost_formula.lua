-- Vehicle price and running cost from what a vehicle can do. Meant to be shared with Fleet Manager, synced by hand.
-- The maths is in Speed Matters' docs/architecture.md. Every coefficient comes in from config.
local costFormula = {}

-- Average speed in m/s from top speed, the base game's own curve (base/model_metadata_util.lua:449-470).
function costFormula.averageSpeed(carrier, topSpeed, base)
	local kmh = topSpeed * 3.6
	if carrier == "ROAD" or carrier == "TRAM" then
		return (kmh ^ base.road.power + base.road.offset) / 3.6
	elseif carrier == "RAIL" then
		return (kmh ^ base.rail.power + base.rail.offset) / 3.6
	elseif carrier == "AIR" then
		local k = math.min(kmh, base.air.maxKmh)
		return (base.air.a * k * k + base.air.b * k + base.air.c) / 3.6
	elseif carrier == "WATER" then
		return topSpeed * base.waterFactor
	end
	return 0
end

-- The base game's yearly running cost before any authored scale (base/model_metadata_util.lua:488-551).
-- `m` carries carrier, topSpeed (m/s), capacity, powerKw.
function costFormula.raw(m, base)
	local v = math.max(0, costFormula.averageSpeed(m.carrier, m.topSpeed, base))
	local capacity = math.max(0, m.capacity / base.capacityDivisor)
	local wholly = m.carrier == "AIR" or m.carrier == "WATER" or m.carrier == "ROAD"
		or (m.carrier == "TRAM" and m.powerKw > 0 and capacity > 0)
	if wholly then
		return v * capacity * base.c
	end
	local traction = 0
	if m.powerKw > 0 and m.topSpeed > 0 then
		traction = m.powerKw / (m.topSpeed * 3.6) * base.tractionFactor
	end
	return v * (capacity + traction) * base.c * base.railShare
end

-- A model with no launch year (yearFrom 0, always on sale) gets no era adjustment.
local function eraFactor(m, cfg)
	if (m.yearFrom or 0) <= 0 then
		return 1
	end
	return math.exp(-cfg.eraRate * (m.yearFrom - cfg.eraBaseYear))
end

-- How far the vehicle's own costs sit from the formula: its authored scale, or for an explicitly
-- priced vehicle, authored over formula. 1 when there's nothing to compare.
local function ratio(authored, formula, scale)
	if authored ~= nil and authored > 0 and formula > 0 then
		return authored / formula
	end
	if type(scale) == "number" and scale > 0 then
		return scale
	end
	return 1
end

-- `m` adds name, yearFrom, classes (a set of cargo class tags), priceScale, runningCostScale, and the
-- authored price and runningCosts if it sets them. `cfg` is config.vehicleCosts.
function costFormula.balanced(m, cfg)
	local raw = costFormula.raw(m, cfg.base)
	local years = cfg.base.priceYears
	local priceRatio = ratio(m.price, raw * years, m.priceScale)
	local runRatio = ratio(m.runningCosts, raw, m.runningCostScale)
	local alpha = cfg.authoredScaleWeight
	local flexible = m.classes and m.classes.UNIVERSAL and (1 + cfg.universalPremium) or 1
	local era = eraFactor(m, cfg)
	local exception = cfg.exceptions[m.name] or {}
	local common = flexible * era
	return {
		price = raw * years * priceRatio ^ alpha * common * (exception.price or 1),
		runningCosts = raw * runRatio ^ alpha * common * (exception.runningCosts or 1),
	}
end

-- Cost difficulty scale by the base game's 1-based slider level (base/difficulty_util.tl).
local LEVEL_SCALE = { 0.5, 0.75, 1.0, 1.25, 1.5 }

-- The price and running cost scales the base post-run pass applies for the base game's mod params.
function costFormula.difficulty(baseParams)
	local p = baseParams or {}
	return {
		price = LEVEL_SCALE[p["advancedOptions.vehiclePurchaseCostScale"] or 3] or 1,
		runningCosts = LEVEL_SCALE[p["advancedOptions.vehicleMaintenanceScale"] or 3] or 1,
	}
end

-- The same result as factors on the model's current price and running cost. `cfg.difficulty` is divided out of
-- the authored ratio, so difficulty keeps its full effect, and so does a mod that multiplies after this one. One
-- that multiplied before counts as authored cost. Assumes current costs are the formula's raw times the authored
-- ratio, which holds for base vehicles and for explicitly priced modded ones.
function costFormula.multipliers(m, cfg)
	local raw = costFormula.raw(m, cfg.base)
	local d = cfg.difficulty or {}
	local priceRatio = ratio(m.price, raw * cfg.base.priceYears, m.priceScale) / (d.price or 1)
	local runRatio = ratio(m.runningCosts, raw, m.runningCostScale) / (d.runningCosts or 1)
	local alpha = cfg.authoredScaleWeight
	local flexible = m.classes and m.classes.UNIVERSAL and (1 + cfg.universalPremium) or 1
	local era = eraFactor(m, cfg)
	local exception = cfg.exceptions[m.name] or {}
	return {
		price = priceRatio ^ (alpha - 1) * flexible * era * (exception.price or 1),
		runningCosts = runRatio ^ (alpha - 1) * flexible * era * (exception.runningCosts or 1),
	}
end

return costFormula
