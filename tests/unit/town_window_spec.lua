package.path = "mod/content/?.lua;" .. package.path
local townWindow = require("speed_matters.town_window")

local function fakeTownUtil()
	return { getRatingCargoDelivery = function() return 0.5 end }
end

local function clock(t)
	return function() return t end
end

describe("town window rating", function()
	it("shows the rating the simulation last used for growth", function()
		local u = fakeTownUtil()
		townWindow.install(u, clock(1000), 500)
		local state = { cachedRatings = { cargo_delivery = { value = 0.8 } }, lastApplyTime = 900 }
		assert.are.equal(0.8, u.getRatingCargoDelivery(1, state))
	end)

	it("falls back to the base rating when the cache is stale, missing or malformed", function()
		local u = fakeTownUtil()
		townWindow.install(u, clock(10000), 500)
		assert.are.equal(0.5, u.getRatingCargoDelivery(1, { cachedRatings = { cargo_delivery = { value = 0.8 } }, lastApplyTime = 900 }))
		assert.are.equal(0.5, u.getRatingCargoDelivery(1, {}))
		assert.are.equal(0.5, u.getRatingCargoDelivery(1, nil))
		assert.are.equal(0.5, u.getRatingCargoDelivery(1, { cachedRatings = { cargo_delivery = { value = "x" } }, lastApplyTime = 9900 }))
	end)

	it("wraps a town_util only once", function()
		local u = fakeTownUtil()
		assert.is_true(townWindow.install(u, clock(0), 1))
		assert.is_false(townWindow.install(u, clock(0), 1))
	end)
end)
