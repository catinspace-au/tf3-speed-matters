package.path = "mod/content/?.lua;" .. package.path
local town = require("speed_matters.town_rating")

local cfg = { windowYears = 0.5, minimumDeliveries = 10 }

describe("town rating share", function()
	it("is fully on time with no deliveries", function()
		assert.are.equal(1, town.share(town.new(), 1900, cfg))
	end)

	it("tops a thin record up as on time", function()
		local s = town.new()
		town.add(s, 0, 1900, cfg.windowYears)
		assert.are.near(0.9, town.share(s, 1900, cfg), 1e-9)
	end)

	it("averages scores once there are enough deliveries", function()
		local s = town.new()
		for _ = 1, 20 do
			town.add(s, 0.5, 1900, cfg.windowYears)
		end
		assert.are.near(0.5, town.share(s, 1900, cfg), 1e-9)
	end)

	it("never goes above 1, however early the deliveries", function()
		local s = town.new()
		for _ = 1, 20 do
			town.add(s, 1.2, 1900, cfg.windowYears)
		end
		assert.are.equal(1, town.share(s, 1900, cfg))
	end)

	it("lets an early run make up for a late one", function()
		local s = town.new()
		for _ = 1, 10 do
			town.add(s, 0.8, 1900, cfg.windowYears)
			town.add(s, 1.2, 1900, cfg.windowYears)
		end
		assert.are.equal(1, town.share(s, 1900, cfg))
	end)

	it("forgets a bad patch gradually, never all at once", function()
		local s = town.new()
		for _ = 1, 40 do
			town.add(s, 0, 1900, cfg.windowYears)
		end
		local previous = town.share(s, 1900, cfg)
		for year = 1900.01, 1903, 0.01 do
			local v = town.share(s, year, cfg)
			assert.is_true(v >= previous and v - previous < 0.05, ("step %.3f at %.2f"):format(v - previous, year))
			previous = v
		end
		assert.is_true(previous > 0.99)
	end)
end)

describe("town delivery rating", function()
	local config = require("speed_matters.config")

	it("matches the base game's ramp at sensitivity 1: 0 at a 30% share, 1 at 100%", function()
		assert.are.near(0, town.rating(0.3, 1), 1e-4)
		assert.are.near(1, town.rating(1, 1), 1e-9)
		assert.are.near(0.5, town.rating(0.65, 1), 1e-3)
	end)

	it("is full marks when the town doesn't care", function()
		assert.are.equal(1, town.rating(0, 0))
	end)

	it("scores an on-time delivery 1, an early one more and a late one less", function()
		assert.are.near(1, town.score(1, 1800, config.town), 1e-9)
		assert.is_true(town.score(0.5, 1800, config.town) > 1)
		assert.is_true(town.score(2, 1800, config.town) < 1)
	end)
end)

describe("a town record written out of order", function()
	it("never moves its clock backwards", function()
		local s = town.new()
		town.add(s, 1, 1901, cfg.windowYears)
		town.add(s, 1, 1900.5, cfg.windowYears)
		assert.are.equal(1901, s.at)
	end)
end)
