package.path = "mod/content/?.lua;" .. package.path
local settings = require("speed_matters.settings")
local options = require("speed_matters.options")
local config = require("speed_matters.config")

local first = config.modOptions.firstIndex

local function find(key)
	for _, o in ipairs(options) do
		if settings.key(o) == key then
			return o
		end
	end
end

describe("mod options", function()
	it("every option opens on the config default", function()
		for _, o in ipairs(options) do
			assert.is_not_nil(settings.defaultIndex(o, config), "no choice matches config for " .. settings.key(o))
		end
	end)

	it("keys are unique", function()
		local seen = {}
		for _, o in ipairs(options) do
			local key = settings.key(o)
			assert.is_nil(seen[key], "duplicate key " .. key)
			seen[key] = true
		end
	end)

	it("leaves config alone when nothing is chosen", function()
		local applied = settings.apply(config, options, nil, first)
		assert.are.same(config, applied)
	end)

	it("sets one path from a plain choice", function()
		local o = find("delivery.strength")
		local applied = settings.apply(config, options, { ["delivery.strength"] = first }, first)
		assert.are.equal(0, applied.delivery.strength)
		assert.are.equal(1, config.delivery.strength, "config itself is never touched")
		assert.is_not_nil(o)
	end)

	it("sets several paths from one choice", function()
		local applied = settings.apply(config, options, { ["inflation.erosion"] = first + 2 }, first)
		assert.are.equal(true, applied.inflation.erosion.enabled)
		assert.are.equal("historic", applied.inflation.erosion.mode)
	end)

	it("scales a coefficient from its default", function()
		local o = find("delivery.cargo.widthAtReference")
		local applied = settings.apply(config, options, { [o.path] = first + 5 }, first)
		assert.are.near(config.delivery.cargo.widthAtReference * 2, applied.delivery.cargo.widthAtReference, 1e-12)
	end)

	it("scales several coefficients together", function()
		local applied = settings.apply(config, options, { ["delivery.stops.perStopSeconds"] = first + 4 }, first)
		for carrier, seconds in pairs(config.delivery.stops.perStopSeconds) do
			assert.are.near(seconds * 2, applied.delivery.stops.perStopSeconds[carrier], 1e-12)
		end
	end)

	it("ignores an index it doesn't know", function()
		local applied = settings.apply(config, options, { ["delivery.strength"] = 99 }, first)
		assert.are.equal(config.delivery.strength, applied.delivery.strength)
	end)
end)
