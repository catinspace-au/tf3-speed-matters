package.path = "mod/content/?.lua;" .. package.path
local ledger = require("speed_matters.fare_ledger")

local function byKey(rows)
	local t = {}
	for _, r in ipairs(rows) do
		t[r.key] = r
	end
	return t
end

describe("fare ledger", function()
	it("keeps bonus and penalty apart under every key", function()
		local book = {}
		ledger.add(book, { "v1", "l1", "w" }, 30.4)
		ledger.add(book, { "v2", "l1", "w" }, -12.2)
		local rows = byKey(ledger.drain(book))
		assert.are.same({ key = "v1", bonus = 30, penalty = 0 }, rows.v1)
		assert.are.same({ key = "v2", bonus = 0, penalty = 12 }, rows.v2)
		assert.are.same({ key = "l1", bonus = 30, penalty = 12 }, rows.l1)
		assert.are.same({ key = "w", bonus = 30, penalty = 12 }, rows.w)
	end)

	it("empties the book on drain", function()
		local book = {}
		ledger.add(book, { "v1" }, 5)
		ledger.drain(book)
		assert.are.same({}, ledger.drain(book))
	end)

	it("ignores no change, nil and NaN", function()
		local book = {}
		ledger.add(book, { "v1" }, 0)
		ledger.add(book, { "v1" }, nil)
		ledger.add(book, { "v1" }, 0 / 0)
		assert.are.same({}, ledger.drain(book))
	end)

	it("leaves out a key whose totals round to nothing", function()
		local book = {}
		ledger.add(book, { "v1" }, 0.4)
		assert.are.same({}, ledger.drain(book))
	end)
end)
