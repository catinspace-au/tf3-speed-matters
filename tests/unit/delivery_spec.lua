package.path = "mod/content/?.lua;" .. package.path
local delivery = require("speed_matters.delivery")
local costFormula = require("speed_matters.cost_formula")
local config = require("speed_matters.config")

local base = config.vehicleCosts.base
local d = config.delivery

describe("expected time", function()
	it("puts a vehicle at the reference speed on time in every era", function()
		for _, kmh in ipairs({ 20, 60, 120 }) do
			local top = kmh / 3.6
			local distance = 10000
			local routeTime = distance / (d.realism * costFormula.averageSpeed("ROAD", top, base))
			local m = delivery.multiplier(routeTime, distance, "ROAD", top, 1800, d.cargo, d, base)
			assert.are.near(1, m, 1e-9)
		end
	end)

	it("pays a vehicle twice the reference speed more, in a modern era as much as an early one", function()
		local function fasterPays(kmh)
			local top = kmh / 3.6
			local distance = 10000
			local elapsed = distance / (d.realism * costFormula.averageSpeed("ROAD", 2 * top, base))
			return delivery.multiplier(elapsed, distance, "ROAD", top, 1800, d.cargo, d, base)
		end
		assert.is_true(fasterPays(20) > 1)
		assert.is_true(fasterPays(60) > 1)
	end)

	it("scales with strength, from the base game at 0 to sharper above 1, and never below zero", function()
		local function at(strength, elapsed)
			local cfg = {}
			for k, v in pairs(d) do
				cfg[k] = v
			end
			cfg.strength = strength
			return delivery.multiplier(elapsed, 10000, "ROAD", 20, 1800, d.cargo, cfg, base)
		end
		assert.are.equal(1, at(0, 100))
		assert.is_true(at(1.5, 100) > at(1, 100))
		assert.is_true(at(1.5, 1e7) > 0 and at(1.5, 1e7) < at(1, 1e7))
	end)

	it("is neutral when it can't work out an expected time", function()
		assert.are.equal(1, delivery.multiplier(100, 10000, "ROAD", 0, 1800, d.cargo, d, base))
	end)
end)

describe("stop allowance", function()
	it("gives nearly the full allowance for the first stops and tops out for many", function()
		local first = delivery.stopAllowance(1, 20, 6)
		assert.is_true(first > 18 and first < 20)
		assert.is_true(delivery.stopAllowance(30, 20, 6) < 20 * 6)
		assert.is_true(delivery.stopAllowance(30, 20, 6) > delivery.stopAllowance(10, 20, 6))
	end)

	it("is zero with no stops or no allowance", function()
		assert.are.equal(0, delivery.stopAllowance(0, 20, 6))
		assert.are.equal(0, delivery.stopAllowance(3, 0, 6))
	end)
end)
