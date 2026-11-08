-- Re-derive TF3 vehicle price and running cost from each shipped .mdl using the
-- formula copied from base/model_metadata_util.lua:488-551 (addCostMetadata).
-- Usage: luajit vehicle_costs.lua <file listing .mdl paths, one per line>

local listFile = arg[1]

local function magic()
	local t = {}
	return setmetatable(t, {
		__index = function() return magic() end,
		__call = function(_, a) if type(a) == "string" then return a end return magic() end,
	})
end

local function loadMdl(path)
	local chunk = loadfile(path)
	if not chunk then return nil end
	local env = setmetatable({
		_ = function(s) return s end,
		math = math, string = string, table = table, pairs = pairs, ipairs = ipairs,
		tostring = tostring, tonumber = tonumber, type = type, unpack = unpack,
		require = function() return magic() end,
		ug_require = function() return magic() end,
	}, { __index = function() return magic() end })
	setfenv(chunk, env)
	local ok = pcall(chunk)
	if not ok or type(rawget(env, "data")) ~= "function" then return nil end
	local ok2, data = pcall(env.data)
	if not ok2 or type(data) ~= "table" then return nil end
	return data
end

local function maxCapacity(tv)
	local total = 0
	if type(tv.compartments) ~= "table" then return 0 end
	for _, comp in ipairs(tv.compartments) do
		local best = 0
		for _, lc in ipairs(comp.loadConfigs or {}) do
			local e = lc.cargoEntry
			if e and e.cargoTypeSet then
				local s = e.cargoTypeSet
				if (s.cargoClassesIncluded and #s.cargoClassesIncluded > 0) or (s.cargoTypesIncluded and #s.cargoTypesIncluded > 0) then
					best = math.max(best, e.capacity or 0)
				end
			end
		end
		total = total + best
	end
	return total
end

local function avgSpeed(md)
	local carrier = md.transportVehicle.carrier
	local lv = md.landVehicle
	if (carrier == "ROAD" or carrier == "TRAM") and lv then
		return (math.pow(lv.topSpeed * 3.6, 0.78) + 4) / 3.6, lv.topSpeed * 3.6
	end
	if lv then
		return (math.pow(lv.topSpeed * 3.6, 0.86) + 10) / 3.6, lv.topSpeed * 3.6
	end
	if md.airVehicle then
		local k = math.min(md.airVehicle.topSpeed * 3.6, 4000)
		return (-0.0000203 * k * k + 0.17 * k + 28.36) / 3.6, md.airVehicle.topSpeed * 3.6
	end
	if md.waterVehicle then
		return md.waterVehicle.topSpeed * 0.65, md.waterVehicle.topSpeed * 3.6
	end
	return 0, 0
end

local c = 3700 / 1000 * 365 * 4 / 2 * 0.5 / 2

print("file\tcarrier\tyearFrom\tyearTo\ttopKmh\tpowerKw\tcapacity\tpriceScale\trunningCostScale\tlifespan\tprice\trunningCosts\tauthoredPrice\tauthoredRunning")
for path in io.lines(listFile) do
	local data = loadMdl(path)
	local md = data and data.metadata
	if md and md.transportVehicle and md.cost and md.maintenance then
		local tv = md.transportVehicle
		local cap = math.max(0, maxCapacity(tv) / 4)
		local spd, topKmh = avgSpeed(md)
		spd = math.max(0, spd)
		local power = 0
		if md.landVehicle and md.landVehicle.engines then
			for _, e in ipairs(md.landVehicle.engines) do power = power + (e.power or 0) end
		end
		local raw = 0
		local carrier = tv.carrier
		if carrier == "AIR" or carrier == "WATER" or carrier == "ROAD" or (carrier == "TRAM" and power > 0 and cap > 0) then
			raw = math.floor(spd * cap * c + 0.5)
		else
			if cap > 0 then raw = raw + math.floor(spd * cap * c * 0.5 + 0.5) end
			if power > 0 then
				local capKN = power / topKmh * 12.5
				raw = raw + math.floor(spd * capKN * c * 0.5 + 0.5)
			end
		end
		local ps = md.cost.priceScale or 1
		local rs = md.maintenance.runningCostScale or 1
		local price = (md.cost.price or -1) < 0 and math.floor(raw * 6 * ps + 0.5) or md.cost.price
		local running = (md.maintenance.runningCosts or -1) < 0 and math.floor(raw * rs + 0.5) or md.maintenance.runningCosts
		local av = md.availability or {}
		print(table.concat({
			path:match("[^/]+$"), tostring(carrier), tostring(av.yearFrom or 0), tostring(av.yearTo or 0),
			string.format("%.0f", topKmh), tostring(power), string.format("%.1f", cap * 4),
			tostring(ps), tostring(rs), tostring(md.maintenance.lifespan or ""),
			tostring(price), tostring(running), tostring(md.cost.price), tostring(md.maintenance.runningCosts),
		}, "\t"))
	end
end
