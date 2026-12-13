package.path = "mod/content/?.lua;" .. package.path
local cf = require("speed_matters.cost_formula")
local config = require("speed_matters.config")

local function cfgWith(overrides)
	local cfg = {}
	for k, v in pairs(config.vehicleCosts) do
		cfg[k] = v
	end
	for k, v in pairs(overrides) do
		cfg[k] = v
	end
	return cfg
end

local asShipped = cfgWith({ authoredScaleWeight = 1, universalPremium = 0 })

-- Rows from tools/vehicle_costs.lua over the base game's .mdl files.
local function vehicle(name, carrier, kmh, kw, capacity, priceScale, runScale, classes, yearFrom)
	local set = {}
	for _, c in ipairs(classes or {}) do
		set[c] = true
	end
	return {
		name = name, carrier = carrier, topSpeed = kmh / 3.6, powerKw = kw, capacity = capacity,
		priceScale = priceScale, runningCostScale = runScale, classes = set, yearFrom = yearFrom or 1950,
	}
end

local tank = vehicle("amo_f15_tank", "ROAD", 40, 40, 48, 1.5, 1.25, { "LIQUID" })
local univ = vehicle("amo_f15_univ", "ROAD", 40, 40, 48, 1, 1, { "UNIVERSAL" })
local rivian = vehicle("rivian_edv", "ROAD", 70, 100, 30, 6, 1.25, { "GOODS" })

local function near(expected, actual)
	assert.is_true(math.abs(actual - expected) <= math.max(1, expected * 1e-4),
		("expected %.1f, got %.1f"):format(expected, actual))
end

describe("cost formula at authoredScaleWeight 1", function()
	it("reproduces the base game, road, air, rail loco and wagon", function()
		near(61241, cf.balanced(tank, asShipped).runningCosts)
		near(440937, cf.balanced(tank, asShipped).price)
		near(118130, cf.balanced(vehicle("ecitaro", "ROAD", 70, 150, 80, 4, 1), asShipped).runningCosts)
		near(1222708, cf.balanced(vehicle("airbus_a320", "AIR", 753, 0, 180, 1, 1), asShipped).runningCosts)
		near(182478, cf.balanced(vehicle("br89", "RAIL", 50, 200, 0, 1, 1), asShipped).runningCosts)
		near(29197, cf.balanced(vehicle("bay_05", "RAIL", 50, 0, 32, 1, 1), asShipped).runningCosts)
	end)
end)

describe("cost formula balancing", function()
	it("flattens authored scales at weight 0", function()
		local flat = cfgWith({ authoredScaleWeight = 0, universalPremium = 0 })
		near(cf.balanced(univ, flat).price, cf.balanced(tank, flat).price)
	end)

	it("pulls an outlier in rather than erasing it", function()
		local base = cf.balanced(rivian, asShipped).price
		local balanced = cf.balanced(rivian, cfgWith({ universalPremium = 0 })).price
		near(base * (6 ^ 0.3) / 6, balanced)
	end)

	it("charges a premium for carrying anything", function()
		local plain = cf.balanced(univ, cfgWith({ universalPremium = 0 })).runningCosts
		near(plain * 1.15, cf.balanced(univ, config.vehicleCosts).runningCosts)
		near(cf.balanced(rivian, cfgWith({ universalPremium = 0 })).runningCosts,
			cf.balanced(rivian, config.vehicleCosts).runningCosts)
	end)

	it("treats a modded vehicle's explicit price as its ratio", function()
		local modded = vehicle("modded_truck", "ROAD", 70, 100, 30, 1, 1, { "GOODS" })
		local formulaPrice = cf.balanced(modded, cfgWith({ universalPremium = 0 })).price
		modded.price = formulaPrice * 2
		near(formulaPrice * 2 ^ 0.3, cf.balanced(modded, cfgWith({ universalPremium = 0 })).price)
	end)

	it("applies a per-model exception on top", function()
		local cfg = cfgWith({ exceptions = { rivian_edv = { price = 0.5 } } })
		near(cf.balanced(rivian, config.vehicleCosts).price * 0.5, cf.balanced(rivian, cfg).price)
	end)

	it("gives multipliers that land on the balanced cost from the base game's own figures", function()
		local shipped = cf.balanced(rivian, asShipped)
		local factors = cf.multipliers(rivian, config.vehicleCosts)
		local balanced = cf.balanced(rivian, config.vehicleCosts)
		near(balanced.price, shipped.price * factors.price)
		near(balanced.runningCosts, shipped.runningCosts * factors.runningCosts)
	end)

	it("keeps another mod's multiplier on top", function()
		local factors = cf.multipliers(tank, config.vehicleCosts)
		local otherMod = 0.8
		local shipped = cf.balanced(tank, asShipped).runningCosts
		near(cf.balanced(tank, config.vehicleCosts).runningCosts * otherMod, shipped * otherMod * factors.runningCosts)
	end)

	it("keeps the full difficulty scale the base game applied first", function()
		for level, d in pairs({ [1] = 0.5, [3] = 1, [5] = 1.5 }) do
			local cfg = cfgWith({ difficulty = cf.difficulty({ ["advancedOptions.vehiclePurchaseCostScale"] = level,
				["advancedOptions.vehicleMaintenanceScale"] = level }) })
			local shipped = cf.balanced(tank, asShipped)
			local scaled = vehicle("amo_f15_tank", "ROAD", 40, 40, 48, 1.5 * d, 1.25 * d, { "LIQUID" })
			local factors = cf.multipliers(scaled, cfg)
			near(cf.balanced(tank, config.vehicleCosts).price * d, shipped.price * d * factors.price)
			near(cf.balanced(tank, config.vehicleCosts).runningCosts * d, shipped.runningCosts * d * factors.runningCosts)
		end
	end)

	it("reads Normal when the base game's params are missing", function()
		assert.are.same({ price = 1, runningCosts = 1 }, cf.difficulty(nil))
	end)

	it("makes a newer model cheaper when the era rate is on", function()
		local cfg = cfgWith({ eraRate = 0.01 })
		local old, new = vehicle("a", "ROAD", 70, 100, 30, 1, 1, {}, 1950), vehicle("b", "ROAD", 70, 100, 30, 1, 1, {}, 2000)
		assert.is_true(cf.balanced(new, cfg).runningCosts < cf.balanced(old, cfg).runningCosts)
	end)
end)

describe("odd authored scales", function()
	it("treats a zero or missing scale as 1 rather than an infinite multiplier", function()
		local odd = vehicle("odd", "ROAD", 60, 100, 40, 0, nil, {})
		local f = cf.multipliers(odd, config.vehicleCosts)
		assert.is_true(f.price > 0 and f.price < math.huge and f.runningCosts > 0 and f.runningCosts < math.huge)
	end)
end)

describe("a model with no launch year", function()
	it("gets no era adjustment, however steep the era rate", function()
		local cfg = cfgWith({ eraRate = 0.01 })
		local always = vehicle("always", "ROAD", 60, 100, 40, 1, 1, {}, 0)
		local at1900 = vehicle("at1900", "ROAD", 60, 100, 40, 1, 1, {}, cfg.eraBaseYear)
		assert.are.near(cf.balanced(at1900, cfg).price, cf.balanced(always, cfg).price, 1e-6)
		assert.are.near(1, cf.multipliers(always, cfg).price / cf.multipliers(at1900, cfg).price, 1e-9)
	end)
end)
