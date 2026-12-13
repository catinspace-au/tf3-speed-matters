-- Fails when Fleet Manager's copy of the vehicle cost defaults differs from config.lua's vehicleCosts.
-- Usage: luajit tools/shared_costs.lua <fleet manager repo>
local fm = assert(arg[1], "usage: shared_costs.lua <fleet manager repo>")
local ours = dofile("mod/content/speed_matters/config.lua").vehicleCosts
local theirs = dofile(fm .. "/mod/content/fleet_manager/cost_config.lua")

local function diff(a, b, path, out)
	if type(a) == "table" and type(b) == "table" then
		local keys = {}
		for k in pairs(a) do keys[k] = true end
		for k in pairs(b) do keys[k] = true end
		for k in pairs(keys) do
			diff(a[k], b[k], path .. "." .. tostring(k), out)
		end
	elseif a ~= b then
		out[#out + 1] = ("%s: Speed Matters %s, Fleet Manager %s"):format(path, tostring(a), tostring(b))
	end
	return out
end

local found = diff(ours, theirs, "vehicleCosts", {})
for _, line in ipairs(found) do
	io.stderr:write(line, "\n")
end
os.exit(#found == 0 and 0 or 1)
