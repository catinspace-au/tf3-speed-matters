-- The speed bonus and late penalty the mod has added to fares, held per key (vehicle, line, world) until the
-- fare script writes them to each entity's logbook.
local ledger = {}

-- Adds one fare's change from the base fare, `extra`, under every key in `keys`.
function ledger.add(book, keys, extra)
	if type(extra) ~= "number" or extra == 0 or extra ~= extra then
		return
	end
	book.d = book.d or {}
	local side = extra > 0 and 1 or 2
	for _, key in ipairs(keys) do
		local e = book.d[key] or { 0, 0 }
		e[side] = e[side] + math.abs(extra)
		book.d[key] = e
	end
end

-- Whole-money bonus and penalty per key, both positive, and an emptied book. The logbook takes integers, and this
-- is display only, so a remainder under 0.5 is dropped.
function ledger.drain(book)
	local out = {}
	for key, e in pairs(book.d or {}) do
		local bonus, penalty = math.floor(e[1] + 0.5), math.floor(e[2] + 0.5)
		if bonus > 0 or penalty > 0 then
			out[#out + 1] = { key = key, bonus = bonus, penalty = penalty }
		end
	end
	book.d = {}
	return out
end

return ledger
