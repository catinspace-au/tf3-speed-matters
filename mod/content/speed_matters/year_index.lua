-- Flattens the base game's construction cost year index. Each year is multiplied by (first year / that year)^strength,
-- so 0 leaves the curve alone, 1 holds every year at the first year's cost, and whatever another mod did to the curve
-- is scaled, not replaced.
local yearIndex = {}

function yearIndex.flatten(multipliers, strength)
	if type(multipliers) ~= "table" or not strength or strength == 0 then
		return multipliers
	end
	local first
	for year in pairs(multipliers) do
		if first == nil or year < first then
			first = year
		end
	end
	local start = first and multipliers[first]
	if not start or start <= 0 then
		return multipliers
	end
	local out = {}
	for year, value in pairs(multipliers) do
		out[year] = value > 0 and value * (start / value) ^ strength or value
	end
	return out
end

return yearIndex
