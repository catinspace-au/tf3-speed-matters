package.path = "mod/content/?.lua;" .. package.path
local yearIndex = require("speed_matters.year_index")

-- The base game's curve, base/mod.script.tl:92-100.
local base = { [1900] = 1.0, [1920] = 1.5, [1940] = 2.2, [1960] = 3.2, [1980] = 4.0, [2000] = 5.0, [2020] = 6.0 }

describe("year index", function()
	it("leaves the curve alone at strength 0", function()
		assert.are.same(base, yearIndex.flatten(base, 0))
	end)

	it("holds every year at the first year's cost at strength 1", function()
		for _, v in pairs(yearIndex.flatten(base, 1)) do
			assert.are.near(1, v, 1e-12)
		end
	end)

	it("halves the rise on a log scale at 0.5, so 2020 costs the square root of 6", function()
		assert.are.near(math.sqrt(6), yearIndex.flatten(base, 0.5)[2020], 1e-12)
	end)

	it("keeps another mod's overall scaling", function()
		local doubled = {}
		for y, v in pairs(base) do
			doubled[y] = 2 * v
		end
		assert.are.near(2, yearIndex.flatten(doubled, 1)[2020], 1e-12)
	end)

	it("never touches the original table", function()
		yearIndex.flatten(base, 1)
		assert.are.equal(6.0, base[2020])
	end)
end)
