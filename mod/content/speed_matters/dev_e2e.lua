-- Dev only. Automated economy runs, handed over by dev_autoload.lua from a `catinspace_e2e__<arm>__<months>__<save>`
-- marker, driven by tools/e2e. Loads the save with the arm's mod options over its stored ones, repays every loan,
-- books the balance to a fixed amount, logs one `e2e month=` line per game month, then quits. The `speed` arm
-- measures how fast each game speed runs instead, then quits.
local MOD = "catinspace_speed_matters_1"
local TAG = "[SpeedMatters] e2e "
local BONUS_LOG, PENALTY_LOG = "catinspace_speed_matters_bonus", "catinspace_speed_matters_penalty"
local LOAN_SCRIPT = "::/game_mechanics/finance/loan.gs"
local SUBSIDY_SCRIPT = "::/game_mechanics/subventions/subventions.gs"
-- Under 100M, where the base game stops paying town contract cash rewards (deliver_cargo_town.script.tl:206-207).
local TARGET_BALANCE = 50000000
-- Frames for a sent command to land before the next step reads its result.
local SETTLE_FRAMES = 120
-- Frames between speed sweep checks. A run checks every frame, because at SPEEDUP a frame is over a game second.
local CHECK_EVERY = 30
-- Game speed for a run, from the start line on, unless the arm names one as `<arm>-x<speedup>`. The `speed` arm
-- measured game time scaling linearly up to 64, which is 15.8 game days a real second. Setup runs at SETUP_SPEEDUP,
-- the game bar's top speed.
local SPEEDUP = 64
local SETUP_SPEEDUP = 4
-- Every run starts at the save's load time plus START_OFFSET_MS of game time, after setup, so runs share one t0. Each
-- month boundary is approached at SETUP_SPEEDUP from APPROACH_MS before it, where a frame is under 0.1 game seconds.
local START_OFFSET_MS = 40000
local APPROACH_MS = 20000
-- The `speed` arm holds each speedup for SWEEP_S real seconds, then tries STEPS debug simulation steps while paused.
local SWEEP = { 4, 8, 16, 32, 64 }
local SWEEP_S = 20
local STEPS = { 100, 1000 }
-- The main menu shows a mod download dialog from inside its render when a load starts while the mod hub is busy,
-- which fails an engine assertion (gui/menu/main_menu.tl:635-655). A load waits up to this long for it to go idle.
local IDLE_WAIT_S = 90

-- Mod option keys each arm sets to its first choice, the "Off" or "Base game" one (options.lua). Every comparison
-- arm switches erosion off, so idle cash on the booked balance does not swamp the flows. The unit tests own erosion.
local ARMS = {
	mod = { "inflation.erosion" },
	-- Logs how the save's road stations and depots join their streets, the reference for scripted maps.
	inspect = { "inflation.erosion" },
	-- The mod with cargo pay by shelf life off, the A/B for that one feature.
	nolevel = { "inflation.erosion", "delivery.cargo.payLevel" },
	speed = { "inflation.erosion" },
	-- Every default on, erosion and loan rates included: takes loans and logs offers and loans each month.
	probe = {},
	-- Stages the preview's hero scene: a steam express on one of the save's rail lines, screenshotted.
	shoot = {},
	-- Modernising: both move the calendar to FLEET_YEAR. fleetnew replaces each road vehicle with the fastest one on
	-- sale that carries what it carried, fleetold keeps the old fleet. Base twins switch the mod off.
	fleetold = { "inflation.erosion" },
	fleetnew = { "inflation.erosion" },
	basefleetold = { "delivery.strength", "delivery.cargo.payLevel", "town.enabled", "inflation.erosion", "inflation.loans",
		"inflation.flattenInfrastructureIndex", "inflation.removeRankCut", "vehicleCosts" },
	basefleetnew = { "delivery.strength", "delivery.cargo.payLevel", "town.enabled", "inflation.erosion", "inflation.loans",
		"inflation.flattenInfrastructureIndex", "inflation.removeRankCut", "vehicleCosts" },
	base = { "delivery.strength", "delivery.cargo.payLevel", "town.enabled", "inflation.erosion", "inflation.loans",
		"inflation.flattenInfrastructureIndex", "inflation.removeRankCut", "vehicleCosts" },
}

local e2e = {}

local function say(s)
	pcall(function() log.message(TAG .. s) end)
end

local function fmt(v)
	if type(v) == "number" then
		if v == math.floor(v) and math.abs(v) < 1e15 then
			return ("%d"):format(v)
		end
		return ("%.6g"):format(v)
	end
	return (tostring(v):gsub("%s", "_"))
end

local function sortedKeys(t)
	local keys = {}
	for k in pairs(t) do
		keys[#keys + 1] = k
	end
	table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
	return keys
end

local function kv(t)
	local out = {}
	for _, k in ipairs(sortedKeys(t)) do
		out[#out + 1] = tostring(k) .. "=" .. fmt(t[k])
	end
	return table.concat(out, " ")
end

local function copyParams(stored)
	local all = {}
	for mod, params in pairs(stored or {}) do
		local p = {}
		for k, v in pairs(params) do
			p[k] = v
		end
		all[mod] = p
	end
	return all
end

local function saveId(save)
	local id = api.type.SavegameId.new()
	id.path = ""
	id.saveGameName = save
	id.saveGameNamespace = app.SaveGameNamespace.getSavegame()
	return id
end

local function component(entity, kind)
	return api.engine.getComponent(entity, api.type.ComponentType[kind])
end

local function gameTime()
	return component(api.engine.util.getWorld(), "GAME_TIME").gameTime
end

local function balance()
	return api.engine.util.finance.getPlayersBalance(api.engine.util.getPlayer())
end

local function obtainedLoans()
	local entity = api.engine.system.gameScriptSystem.getEntityForGameScript(LOAN_SCRIPT)
	local state = component(entity, "GAME_SCRIPT").state
	return state and state.obtainedLoans or {}
end

local function loanSummary()
	local loans = obtainedLoans()
	local parts = { "count=" .. #loans }
	for i, loan in ipairs(loans) do
		parts[#parts + 1] = ("loan%d=%s/%s"):format(i, fmt(loan.amount), fmt(loan.id))
	end
	return table.concat(parts, " ")
end

local function loanState()
	local entity = api.engine.system.gameScriptSystem.getEntityForGameScript(LOAN_SCRIPT)
	return component(entity, "GAME_SCRIPT").state or {}
end

-- Offers as offer<i>=<type>/<amount>/<months>/<percentage>/<birthDay> and loans as loan<i>=<amount>/<months>/<paid>/
-- <percentage>, so a mod-priced offer (a rate off the base game's whole percents) shows.
local function loanLine()
	local s, monthMs, parts = loanState(), api.util.getDefaultMonthDuration(), { ("year=%s"):format(fmt(api.engine.util.getYear())) }
	for i, l in ipairs(s.availableLoans or {}) do
		parts[#parts + 1] = ("offer%d=%s/%s/%s/%.5f/%s"):format(i, tostring(l.type), fmt(l.amount or -1),
			fmt(l.duration and math.floor(l.duration / monthMs + 0.5) or -1), l.percentage or -1, fmt(l.birthDay or -1))
	end
	for i, l in ipairs(s.obtainedLoans or {}) do
		parts[#parts + 1] = ("loan%d=%s/%s/%s/%.5f"):format(i, fmt(l.amount), fmt(math.floor(l.duration / monthMs + 0.5)),
			fmt(l.timesPaid or 0), l.percentage or -1)
	end
	return table.concat(parts, " ")
end

-- Takes the first offer with an amount whose rate is not yet held, the way the loan window does.
local function takeLoan(wantModRate)
	local s, held = loanState(), {}
	for _, l in ipairs(s.obtainedLoans or {}) do
		held[l.percentage or -1] = true
	end
	for _, l in ipairs(s.availableLoans or {}) do
		local modRate = l.percentage ~= nil and math.abs(l.percentage * 100 - math.floor(l.percentage * 100 + 0.5)) > 1e-6
		if l.amount and not held[l.percentage] and (not wantModRate or modRate) then
			api.cmd.sendCommand(api.cmd.makeScriptingSendEventCmd("", "Loan", "Obtain", { l, l }))
			return ("obtain sent %s/%s/%.5f"):format(tostring(l.type), fmt(l.amount), l.percentage or -1)
		end
	end
	return "no offer to take"
end

-- Each road station and depot: file, then every frozen node as id@x,y:street edges. A node the player's street joins
-- carries 2 or more, which shows which node a working build joins.
local function roadJoins()
	local edges = api.engine.system.streetSystem.getNode2StreetEdgeMap()
	local parts = {}
	api.engine.forEachEntityWithComponent(function(e)
		local c = component(e, "CONSTRUCTION")
		local file = c and tostring(c.fileName) or ""
		if not (file:match("stations/street") or file:match("stations/road") or file:match("depots/road")) then
			return
		end
		local nodes = {}
		for _, n in ipairs(c.frozenNodes) do
			local p = component(n, "BASE_NODE")
			local list = edges[n]
			if p then
				nodes[#nodes + 1] = ("%d@%.1f,%.1f:%d"):format(n, p.position.x, p.position.y, list and #list or 0)
			end
		end
		parts[#parts + 1] = ("%s{%s}"):format(file:match("([^/]+)%.con$") or file, table.concat(nodes, " "))
	end, api.type.ComponentType.CONSTRUCTION)
	return table.concat(parts, " | ")
end

-- The stored params of the save's first modular rail station: every key, and the first three modules in full, to
-- copy when a script builds a station.
local function stationParams()
	local out = {}
	api.engine.forEachEntityWithComponent(function(e)
		if #out > 0 then
			return
		end
		local c = component(e, "CONSTRUCTION")
		if tostring(c.fileName) ~= "::/stations/rail/modular_station/modular_station.con" then
			return
		end
		local p = c.params
		local keys = {}
		for k, v in pairs(p) do
			if k ~= "modules" then
				keys[#keys + 1] = tostring(k) .. "=" .. tostring(v)
			end
		end
		out[#out + 1] = ("entity %d params {%s}"):format(e, table.concat(keys, ","))
		local n = 0
		for id, m in pairs(p.modules or {}) do
			n = n + 1
			if n <= 3 then
				local fields = {}
				for k, v in pairs(type(m) == "table" and m or { value = m }) do
					fields[#fields + 1] = tostring(k) .. "=" .. tostring(v)
				end
				out[#out + 1] = ("module %s {%s}"):format(tostring(id), table.concat(fields, ","))
			end
		end
		out[#out + 1] = "modules=" .. n
	end, api.type.ComponentType.CONSTRUCTION)
	return #out > 0 and table.concat(out, " | ") or "no modular rail station"
end

local FLEET_YEAR = 1930

local function speedOf(md)
	for _, key in ipairs({ "landVehicle", "airVehicle", "waterVehicle" }) do
		local v = md[key]
		if v ~= nil and type(v.topSpeed) == "number" and v.topSpeed > 0 then
			return v.topSpeed
		end
	end
	return 0
end

local function cargoClasses(tv)
	local set = {}
	for i = 1, #tv.compartments do
		for j = 1, #tv.compartments[i].loadConfigs do
			local included = tv.compartments[i].loadConfigs[j].cargoEntry.cargoTypeSet.cargoClassesIncluded
			for k = 1, #included do
				set[included[k]] = true
			end
		end
	end
	return set
end

-- The fastest road model on sale in `year` that carries every cargo class `old` does, or nil.
local function newestRoadModel(old, year)
	local wanted = cargoClasses(api.res.modelRep.get(old).metadata.transportVehicle)
	local best, bestSpeed = nil, 0
	for id in pairs(api.res.modelRep.getAll()) do
		local ok, md = pcall(function() return api.res.modelRep.get(id).metadata end)
		local tv = ok and md and md.transportVehicle
		if tv and md.roadVehicle ~= nil and md.availability.yearFrom <= year
			and (md.availability.yearTo == 0 or md.availability.yearTo >= year) then
			local have, covers = cargoClasses(tv), true
			for class in pairs(wanted) do
				covers = covers and have[class] == true
			end
			local speed = speedOf(md)
			if covers and next(wanted) ~= nil and speed > bestSpeed then
				best, bestSpeed = id, speed
			end
		end
	end
	return best, bestSpeed
end

-- Replaces every single-part road vehicle with the newest model that carries its cargo, keeping it on its line.
local function modernise(year)
	local done, skipped, parts = 0, 0, {}
	api.engine.forEachEntityWithComponent(function(e)
		local tv = component(e, "TRANSPORT_VEHICLE")
		local cfg = tv and tv.transportVehicleConfig
		if cfg == nil or #cfg.vehicles ~= 1 then
			skipped = skipped + 1
			return
		end
		local old = cfg.vehicles[1].part.modelId
		local md = api.res.modelRep.get(old).metadata
		if md.roadVehicle == nil then
			skipped = skipped + 1
			return
		end
		local new, speed = newestRoadModel(old, year)
		if new == nil or new == old then
			skipped = skipped + 1
			return
		end
		-- A replace only applies at the next depot visit, so buy at the line's depot, put it on the line, sell the old
		-- one, the way the vehicle window's clone does (gui.zip gui/line_vehicle_mgmt/vehicle_react_util.tl:345-392).
		-- Native lists and records come back as copies, so each level is changed and set back whole.
		local newCfg = api.type.TransportVehicleConfig.new(cfg)
		local vehicle = newCfg.vehicles[1]
		local part = vehicle.part
		part.modelId = new
		vehicle.part = part
		vehicle.purchaseTime = gameTime()
		newCfg.vehicles = { vehicle }
		local pair = api.engine.util.vehicle.findBestLineAndDepotForVehicle(e)
		local line, depot = pair[1], pair[2]
		if not (depot and depot >= 0 and line and line >= 0) then
			skipped = skipped + 1
			return
		end
		api.cmd.sendCommand(api.cmd.makeVehicleBuyCmd(api.engine.util.getPlayer(), depot, newCfg), function(res, success)
			say(("buy for %d model %d success=%s new=%s"):format(e, new, tostring(success), tostring(res.resultVehicleEntity)))
			if success then
				api.cmd.sendCommand(api.cmd.makeVehicleSetLineCmd(res.resultVehicleEntity, line, 0))
				api.cmd.sendCommand(api.cmd.makeVehicleSellCmd({ e }))
			end
		end)
		done = done + 1
		parts[#parts + 1] = ("%d:%d->%d(%.0fkm/h)"):format(e, old, new, speed * 3.6)
	end, api.type.ComponentType.TRANSPORT_VEHICLE)
	return ("replaced %d skipped %d %s"):format(done, skipped, table.concat(parts, " "))
end

-- The LNER A4 steam express, on sale 1935-1975.
local SHOOT_YEAR = 1970
local STEAM = "lner_class_a4"

-- The model whose file name contains `name`, or nil.
local function modelNamed(name)
	for id in pairs(api.res.modelRep.getAll()) do
		local ok, file = pcall(api.res.modelRep.getName, id)
		if ok and tostring(file):find(name, 1, true) then
			return id
		end
	end
	return nil
end

-- Unpowered rail passenger cars on sale in `year`, up to `count`.
local function coaches(year, count)
	local out = {}
	for id in pairs(api.res.modelRep.getAll()) do
		local md = api.res.modelRep.get(id).metadata
		local tv, rail, land = md.transportVehicle, md.railVehicle, md.landVehicle
		local powered = land ~= nil and land.engines ~= nil and #land.engines > 0
		local onSale = md.availability ~= nil and md.availability.yearFrom <= year and (md.availability.yearTo == 0 or md.availability.yearTo >= year)
		if tv and rail and not powered and onSale and #out < count and tostring(api.res.modelRep.getName(id)):find("waggon") then
			for i = 1, #tv.compartments do
				for j = 1, #tv.compartments[i].loadConfigs do
					local inc = tv.compartments[i].loadConfigs[j].cargoEntry.cargoTypeSet.cargoClassesIncluded
					for k = 1, #inc do
						if tostring(inc[k]) == "PASSENGERS" and out[#out] ~= id then out[#out + 1] = id end
					end
				end
			end
		end
	end
	return out
end

-- A train config for the model ids in order, laid out like the vehicle store's buy step (gui.zip
-- gui/line_vehicle_mgmt/vehicle_util.tl:8-28). Lists are built whole because native lists come back as copies.
local function trainConfig(ids)
	local parts = {}
	for _, id in ipairs(ids) do
		local part = api.type.TransportVehiclePart.new()
		part.part.modelId = id
		part.part.reversed = false
		local loads, auto = {}, {}
		for k = 1, #api.res.modelRep.get(id).metadata.transportVehicle.compartments do
			local lc = api.type.LoadConfig.new()
			lc.loadConfigIndex = 0
			loads[k], auto[k] = lc, true
		end
		part.part.compartment2loadConfig = loads
		part.autoLoadConfig = auto
		part.purchaseTime = math.max(1, math.floor(gameTime()))
		parts[#parts + 1] = part
	end
	local cfg = api.type.TransportVehicleConfig.new()
	cfg.vehicles = parts
	cfg.vehicleGroups = { #parts }
	cfg.muFileNames = {}
	return cfg
end

-- The first rail vehicle with a line and a depot: (vehicle, line, depot), or nil. Logs every rail vehicle seen.
local function railLine()
	local seen, pick = {}, nil
	api.engine.forEachEntityWithComponent(function(e)
		local cfg = component(e, "TRANSPORT_VEHICLE").transportVehicleConfig
		local first = cfg and cfg.vehicles[1]
		if first == nil or api.res.modelRep.get(first.part.modelId).metadata.railVehicle == nil then
			return
		end
		local pair = api.engine.util.vehicle.findBestLineAndDepotForVehicle(e)
		seen[#seen + 1] = ("%d:%s line=%s depot=%s"):format(e, tostring(api.res.modelRep.getName(first.part.modelId)),
			tostring(pair[1]), tostring(pair[2]))
		if pick == nil and pair[1] and pair[1] >= 0 and pair[2] and pair[2] >= 0 then
			pick = { e, pair[1], pair[2] }
		end
	end, api.type.ComponentType.TRANSPORT_VEHICLE)
	say(("shoot rail vehicles %d: %s"):format(#seen, table.concat(seen, " | ")))
	if pick then
		return pick[1], pick[2], pick[3]
	end
	return nil
end

local function logbookNames(entity)
	local book = component(entity, "LOG_BOOK")
	if book == nil then
		return "(no logbook)"
	end
	return table.concat(sortedKeys(book.name2log), ",")
end

local function towns()
	local list = {}
	api.engine.forEachEntityWithComponent(function(e) list[#list + 1] = e end, api.type.ComponentType.TOWN)
	table.sort(list)
	return list
end

local SUBSIDY_LISTS = { Proposed = "proposedSubventions", Active = "activeSubventions",
	Complete = "completedSubventions", Failed = "failedSubventions" }

-- Every subsidy as sub<uid>=<status>/<completedTime>/<delivered>of<toDeliver>, plus a count per status. Completing one
-- pays town reputation and experience, so a run whose subsidy completes in a different month moves town numbers.
local function subsidies(out)
	local entity = api.engine.system.gameScriptSystem.getEntityForGameScript(SUBSIDY_SCRIPT)
	local script = component(entity, "GAME_SCRIPT")
	for _, status in ipairs({ "Proposed", "Active", "Complete", "Failed" }) do
		local list = script.state and script.state[SUBSIDY_LISTS[status]]
		if list == nil and script.state_native then
			local native = script.state_native:find(SUBSIDY_LISTS[status])
			list = native and native:asTable()
		end
		local n = 0
		for _, s in pairs(list or {}) do
			n = n + 1
			local data = s.data or {}
			out["sub" .. fmt(s.uid)] = ("%s/%s/%sof%s"):format(status, fmt(s.completedTime or -1), fmt(data.delivered or -1),
				fmt(data.toDeliver or -1))
		end
		out["sub_n_" .. status] = n
	end
end

local function financeTable(interval)
	local config = api.type.ChartConfig.new()
	config.count = 4
	if interval then
		config.interval = interval
	end
	return api.engine.util.finance.computeFinanceTable(api.engine.util.getPlayer(), config)
end

local function lastOf(values)
	local last
	for _, v in ipairs(values) do
		last = v
	end
	return last
end

-- The newest column of the finance window, the current year to date, by row: fin_t<carrier>_<key> for transport,
-- fin_i<key> investment, fin_o<key> other. FinanceData is userdata, so it is read through its own iterators.
local function financeFlows(fin, out)
	fin:foreach_carrier(function(carrier)
		fin:foreach_transport(function(key, values)
			out[("fin_t%s_%s"):format(fmt(carrier), fmt(key))] = lastOf(values)
		end, carrier)
	end)
	fin:foreach_investment(function(key, values) out["fin_i" .. fmt(key)] = lastOf(values) end)
	fin:foreach_other(function(key, values) out["fin_o" .. fmt(key)] = lastOf(values) end)
	out.fin_interest = lastOf(fin.interest)
	out.fin_total = lastOf(fin.total)
	out.fin_balance = lastOf(fin.balance)
	out.fin_column = lastOf(fin.header)
end

-- Each finance row key with its {type, maintenance, construction} unfold, so the CSV columns can be named.
local function financeKeys(fin)
	local parts = {}
	fin:foreach_carrier(function(carrier)
		fin:foreach_transport(function(key)
			local ok, u = pcall(function() return fin:unfoldKey(key) end)
			parts[#parts + 1] = ("t%s_%s=%s"):format(fmt(carrier), fmt(key), ok and (fmt(u[1]) .. "/" .. fmt(u[2]) .. "/"
				.. fmt(u[3])) or "?")
		end, carrier)
	end)
	fin:foreach_investment(function(key)
		local ok, u = pcall(function() return fin:unfoldKey(key) end)
		parts[#parts + 1] = ("i%s=%s"):format(fmt(key), ok and (fmt(u[1]) .. "/" .. fmt(u[2]) .. "/" .. fmt(u[3])) or "?")
	end)
	return table.concat(parts, " ")
end

-- The main menu's own busy test (main_menu.tl:571-582, 635) on its publish backend, the one that is not info only
-- (mod_manager_react_util.tl:5041-5054). Asking an info-only backend for its state throws.
local function modhubState()
	for _, id in ipairs(api.modhub.getBackendIDs()) do
		local cap = api.modhub.getCapabilities(id)
		if not cap.isInfoOnly then
			local busy = api.modhub.getModManagementState(id).busy
			return busy or not cap.allowRestrictedMode,
				("%s busy=%s restricted=%s"):format(tostring(id), tostring(busy), tostring(cap.allowRestrictedMode))
		end
	end
	return false, "no publish backend"
end

-- One period's metrics as { key = value }, windowed on [from, to] where a call takes a window. Each group runs on its
-- own, so one failing engine call blanks only its keys.
local function snapshot(from, to)
	local m, util = {}, api.engine.util
	local groups = {
		function()
			m.balance = balance()
			m.gametime = gameTime()
			m.overshoot_ms = m.gametime - to
		end,
		function()
			m.player_window = util.finance.calculateBalance({ util.getPlayer() }, from, to, false)
			m.player_window_mi = util.finance.calculateBalance({ util.getPlayer() }, from, to, true)
		end,
		function()
			subsidies(m)
		end,
		function()
			local cv = util.headquarters.getCompaniesValue()
			for _, k in ipairs({ "totalScore", "balance", "totalAssets", "debt", "railVehicles", "trams", "roadVehicles",
				"aircrafts", "ships", "numberOfLines", "oldestTransportVehicle", "suppliedTowns", "connectedIndustries" }) do
				m["cv_" .. k] = cv[k]
			end
		end,
		function()
			local td = util.headquarters.getTransportedData()
			m.passengers = td.passengersTransported
			m.cargo = td.cargoTransported
		end,
		function()
			local sum = 0
			for _, line in ipairs(api.engine.system.lineSystem.getLinesForPlayer(util.getPlayer())) do
				local b = util.finance.calculateBalance({ line }, from, to, true)
				m["line" .. line] = b
				sum = sum + b
			end
			m.lines_balance = sum
		end,
		function()
			local world = util.getWorld()
			m.bonus_year = util.logbook.getLogValuePerYear(world, BONUS_LOG)
			m.penalty_year = util.logbook.getLogValuePerYear(world, PENALTY_LOG)
		end,
		function()
			local late, delivered, n, used, capacity = 0, 0, 0, {}, {}
			local window = api.util.getDefaultYearDuration()
			for _, town in ipairs(towns()) do
				n = n + 1
				local stats = util.town.getTownDeliveriesStats(town, window, false, false)
				local all = stats[-1] and stats[-1][-1]
				if all then
					late = late + all[1]
					delivered = delivered + all[2]
				end
				for i, use in ipairs(util.town.getTownCapacityUsage(town)) do
					used[i] = (used[i] or 0) + use.used
					capacity[i] = (capacity[i] or 0) + use.capacity
				end
			end
			m.towns = n
			m.town_late = late
			m.town_delivered = delivered
			for i in pairs(capacity) do
				m["town_cap_used" .. i] = used[i]
				m["town_cap" .. i] = capacity[i]
			end
		end,
		function()
			financeFlows(financeTable(), m)
		end,
		function()
			local speed = component(util.getWorld(), "GAME_SPEED")
			m.speedup = speed.speedup
			m.millis_per_day = speed.millisPerDay
		end,
		function()
			m.real_s = os.time()
		end,
	}
	for i, group in ipairs(groups) do
		local ok, err = pcall(group)
		if not ok then
			say(("fail metrics group %d: %s"):format(i, tostring(err)))
		end
	end
	return m
end

local function probe(label, fn)
	local ok, result = pcall(fn)
	say(("probe %s %s"):format(label, ok and tostring(result) or ("FAILED " .. tostring(result))))
	return ok and result or nil
end

-- Starts a run. Returns the update and handleEvent the harness forwards to, or nil when the run cannot start.
function e2e.start(armToken, months, save)
	local arm, speedText = armToken:match("^(%a+)%-x(%d+)$")
	arm = arm or armToken
	local speedup = tonumber(speedText) or SPEEDUP
	local keys = ARMS[arm]
	if keys == nil or months == nil or months < 1 then
		say(("abort: unknown arm %s or bad months %s"):format(tostring(arm), tostring(months)))
		return nil
	end
	local okConfig, config = pcall(require, MOD .. "::/speed_matters/config.lua")
	if not okConfig then
		say("abort: config.lua not loaded: " .. tostring(config))
		return nil
	end
	local firstIndex = config.modOptions.firstIndex
	local id = saveId(save)
	local stage, async, frames, wait, t0, month, lastCheck = "idle", nil, 0, 0, nil, 0, 0
	local monthLength, loadTime, slowed
	local idleSince, lastIdleLog = os.time(), 0
	local sweep = { index = 0, real = 0, game = 0, frames = 0 }
	local shot

	local function fail(what, err)
		say(("abort: %s: %s"):format(what, tostring(err)))
		stage = "failed"
	end

	local function finish()
		stage = "done"
		pcall(app.quit, true)
	end

	local function setSpeed(speedup)
		local ok, err = pcall(function() api.cmd.sendCommand(api.cmd.makeGameSetSpeedCmd(speedup)) end)
		if not ok then
			say(("fail speed %d: %s"):format(speedup, tostring(err)))
		end
	end

	local function load()
		local data = async:get()
		if data == nil or data.info == nil then
			error("no save info, error " .. tostring(data and data.errorMsg))
		end
		local stored = data.info.modParams
		say("probe stored modParams " .. MOD .. ": " .. ((stored and stored[MOD]) and kv(stored[MOD]) or "(none)"))
		local all = copyParams(stored)
		all[MOD] = all[MOD] or {}
		for _, key in ipairs(keys) do
			all[MOD][key] = firstIndex
		end
		say(("load %s arm=%s months=%d set %s"):format(save, arm, months, kv(all[MOD])))
		local info = api.type.SaveGameDetails.new(data.info)
		info.modParams = all
		-- No setWaitForStartReadyGame, which the base load button pairs with this call: it holds the loaded game
		-- for a progress page to start, and this script gets no update calls while it waits.
		app.loadGame(id, false, info)
	end

	local function onReady()
		pcall(function() loadTime = gameTime() end)
		probe("time", function()
			return ("GAME_TIME=%s yearDuration=%s monthDuration=%s"):format(fmt(gameTime()),
				fmt(api.util.getDefaultYearDuration()), fmt(api.util.getDefaultMonthDuration()))
		end)
		setSpeed(SETUP_SPEEDUP)
		probe("balance before", function() return fmt(balance()) end)
		probe("loans before", loanSummary)
		probe("debt before", function() return fmt(api.engine.util.headquarters.getCompaniesValue().debt) end)
		probe("finance keys", function() return financeKeys(financeTable()) end)
		probe("finance month interval", function()
			local fin, out = financeTable(api.util.getDefaultMonthDuration()), {}
			financeFlows(fin, out)
			return table.concat(fin.header, ",") .. " " .. kv(out)
		end)
		probe("world logbook", function() return logbookNames(api.engine.util.getWorld()) end)
		probe("town logbook", function()
			local first = towns()[1]
			return first and (tostring(first) .. " " .. logbookNames(first)) or "(no towns)"
		end)
		local okRepay, repaid = pcall(function()
			local n = 0
			for _, loan in ipairs(obtainedLoans()) do
				api.cmd.sendCommand(api.cmd.makeScriptingSendEventCmd("", "Loan", "Repay", { nil, loan }))
				n = n + 1
			end
			return n
		end)
		say(okRepay and ("repay sent for %d loans"):format(repaid) or ("fail repay: " .. tostring(repaid)))
		stage, wait = "repaying", SETTLE_FRAMES
	end

	local function topUp()
		probe("loans after", loanSummary)
		probe("debt after", function() return fmt(api.engine.util.headquarters.getCompaniesValue().debt) end)
		local okBook, err = pcall(function()
			local entry = api.type.JournalEntry.new()
			entry.amount = TARGET_BALANCE - balance()
			entry.time = -1
			entry.category.type = api.type.JournalEntry.Type.OTHER
			api.cmd.sendCommand(api.cmd.makeJournalBookAssetCmd(api.engine.util.getPlayer(), entry))
			return entry.amount
		end)
		say(okBook and ("booked %s to reach %d"):format(fmt(err), TARGET_BALANCE) or ("fail top-up: " .. tostring(err)))
		stage, wait = "booking", SETTLE_FRAMES
	end

	local function align()
		probe("balance after", function() return fmt(balance()) end)
		local okT, err = pcall(function()
			local now = gameTime()
			t0 = (loadTime or now) + START_OFFSET_MS
			if now > t0 then
				say(("late start: setup ran past t0 by %d ms"):format(now - t0))
				t0 = now
			end
			monthLength = api.util.getDefaultMonthDuration()
		end)
		if not okT then
			fail("no game time", err)
			return
		end
		stage = "aligning"
	end

	local function begin()
		if gameTime() < t0 then
			return
		end
		local m = snapshot(t0, t0)
		say(("start arm=%s months=%d save=%s run_speedup=%d t0=%s %s"):format(arm, months, save, speedup, fmt(t0), kv(m)))
		if arm == "probe" then
			probe("loan take", function() return takeLoan(false) end)
			probe("station params", stationParams)
		end
		if arm == "inspect" then
			probe("road joins", roadJoins)
			probe("line problems", function()
				local parts = {}
				for _, pair in ipairs(api.engine.system.lineSystem.getProblemLines(api.engine.util.getPlayer())) do
					parts[#parts + 1] = ("%d:%d"):format(pair[1], pair[2])
				end
				return table.concat(parts, " ")
			end)
		end
		if arm:match("fleet") then
			probe("set date", function()
				api.cmd.sendCommand(api.cmd.makeGameSetDateCmd(api.type.Date.new(FLEET_YEAR, 1, 1)))
				return FLEET_YEAR
			end)
		end
		if arm:match("fleetnew") then
			probe("modernise", function() return modernise(FLEET_YEAR) end)
		end
		if arm == "shoot" then
			local vehicle, line, depot = railLine()
			if not line then
				fail("shoot", "no rail vehicle with a line and a depot")
				return
			end
			shot = { line = line, depot = depot, near = vehicle, at = os.time(), step = "date", trains = {} }
			api.cmd.sendCommand(api.cmd.makeGameSetDateCmd(api.type.Date.new(SHOOT_YEAR, 6, 1)))
			setSpeed(1)
			stage = "shooting"
		elseif arm == "speed" then
			stage = "sweep"
		else
			setSpeed(speedup)
			stage = "running"
		end
	end

	local function tick()
		local now = gameTime()
		local boundary = t0 + (month + 1) * monthLength
		if now < boundary then
			if not slowed and speedup > SETUP_SPEEDUP and now >= boundary - APPROACH_MS then
				slowed = true
				setSpeed(SETUP_SPEEDUP)
			end
			return
		end
		local from = t0 + month * monthLength
		month = month + 1
		local m = snapshot(from, boundary)
		say(("month=%d arm=%s %s"):format(month, arm, kv(m)))
		if arm:match("fleet") then
			probe("fleet month=" .. month, function()
				local count = {}
				api.engine.forEachEntityWithComponent(function(e)
					local cfg = component(e, "TRANSPORT_VEHICLE").transportVehicleConfig
					local id = cfg and cfg.vehicles[1] and cfg.vehicles[1].part.modelId or -1
					count[id] = (count[id] or 0) + 1
				end, api.type.ComponentType.TRANSPORT_VEHICLE)
				local parts = {}
				for id, n in pairs(count) do parts[#parts + 1] = ("%d:%d"):format(id, n) end
				table.sort(parts)
				return table.concat(parts, " ")
			end)
		end
		if arm == "probe" then
			probe("loans month=" .. month, loanLine)
			if month == 7 then
				probe("loan take", function() return takeLoan(true) end)
			end
		end
		if slowed then
			slowed = false
			setSpeed(speedup)
		end
		if month >= months then
			say(("done arm=%s months=%d"):format(arm, months))
			finish()
		end
	end

	-- One measured window per speedup, then the debug simulation steps while paused.
	local function sweepStep()
		local now = os.time()
		if sweep.index > 0 and now - sweep.real < SWEEP_S then
			return
		end
		local game = gameTime()
		if sweep.index > 0 then
			local real, dGame = now - sweep.real, game - sweep.game
			local speed = component(api.engine.util.getWorld(), "GAME_SPEED")
			local dayMs = api.util.getDefaultYearDuration() / 365.25
			say(("sweep speedup=%d read=%s millis_per_day=%s real_s=%d game_ms=%d days_per_s=%.3f frames_per_s=%.1f")
				:format(SWEEP[sweep.index], fmt(speed.speedup), fmt(speed.millisPerDay), real, dGame,
					dGame / dayMs / real, (frames - sweep.frames) / real))
		end
		sweep.index = sweep.index + 1
		sweep.real, sweep.game, sweep.frames = now, game, frames
		if sweep.index <= #SWEEP then
			setSpeed(SWEEP[sweep.index])
		else
			setSpeed(0)
			stage, sweep.step = "steps", 0
		end
	end

	-- Pauses, sends each STEPS batch, and logs how far game time moved within SWEEP_S real seconds.
	local function stepsStep()
		local now = os.time()
		if sweep.step > 0 and now - sweep.real < SWEEP_S then
			return
		end
		local game = gameTime()
		if sweep.step > 0 then
			local real, dGame = now - sweep.real, game - sweep.game
			say(("steps amount=%d real_s=%d game_ms=%d game_ms_per_step=%.2f speedup=%s"):format(STEPS[sweep.step], real,
				dGame, dGame / STEPS[sweep.step], fmt(component(api.engine.util.getWorld(), "GAME_SPEED").speedup)))
		end
		sweep.step = sweep.step + 1
		sweep.real, sweep.game = now, game
		if sweep.step > #STEPS then
			say(("done arm=%s months=%d"):format(arm, months))
			finish()
			return
		end
		local ok, err = pcall(function()
			api.cmd.sendCommand(api.cmd.debug.makeGamePerformSimulationStepsCmd(STEPS[sweep.step]))
		end)
		say(ok and ("steps sent %d"):format(STEPS[sweep.step]) or ("fail steps: " .. tostring(err)))
	end

	-- Real seconds from the date change, which train, and camera distance in metres. The game runs at 4x after the
	-- buy, so the train is out of the depot by the first shot.
	local SHOTS = { { 60, "steam", 60 }, { 75, "steam", 120 }, { 90, "steam", 35 }, { 105, "steam", 220 } }
	local function shootStep()
		local elapsed = os.time() - shot.at
		if shot.step == "date" and elapsed >= 3 then
			shot.step = "buy"
			local steamIds = { modelNamed(STEAM) }
			for _, id in ipairs(coaches(SHOOT_YEAR, 3)) do
				steamIds[#steamIds + 1] = id
			end
			say(("shoot year=%s train=%s"):format(fmt(api.engine.util.getYear()), table.concat(steamIds, ",")))
			setSpeed(4)
			for key, ids in pairs({ steam = steamIds }) do
				api.cmd.sendCommand(api.cmd.makeVehicleBuyCmd(api.engine.util.getPlayer(), shot.depot, trainConfig(ids)),
					function(res, success)
						shot.trains[key] = success and res.resultVehicleEntity or nil
						say(("shoot bought %s=%s entity=%s"):format(key, tostring(success), tostring(shot.trains[key])))
						if shot.trains[key] then
							api.cmd.sendCommand(api.cmd.makeVehicleSetLineCmd(shot.trains[key], shot.line, 0), function(_r, ok)
								say(("shoot %s on line=%s"):format(key, tostring(ok)))
							end)
						end
					end)
			end
			return
		end
		shot.next = shot.next or 1
		local s = SHOTS[shot.next]
		if s == nil then
			say("shoot done")
			finish()
			return
		end
		if elapsed < s[1] then
			if elapsed == s[1] - 3 and shot.followed ~= shot.next then
				shot.followed = shot.next
				local target = shot.trains[s[2]] or shot.near
				local ok, err = pcall(api.gui.camera.followEntity, target, true)
				say(("shoot follow %s=%s %s"):format(s[2], tostring(target), ok and "ok" or tostring(err)))
			elseif elapsed == s[1] - 1 and shot.zoomed ~= shot.next then
				shot.zoomed = shot.next
				local ok, err = pcall(function()
					local c = api.gui.camera.getCameraData()
					api.gui.camera.setCameraData(api.type.Vec5f.new(c[1], c[2], s[3], c[4], c[5]))
				end)
				say(("shoot zoom %s to %d %s"):format(s[2], s[3], ok and "ok" or tostring(err)))
			end
			return
		end
		shot.next = shot.next + 1
		local okCam, cam = pcall(api.gui.camera.getCameraData)
		local ok, err = pcall(api.gui.camera.takeScreenshot, 2)
		say(("shoot screenshot %d of %s camera=%s %s"):format(shot.next - 1, s[2],
			okCam and ("%.0f,%.0f d=%.0f a=%.2f p=%.2f"):format(cam[1], cam[2], cam[3], cam[4], cam[5]) or tostring(cam),
			ok and "taken" or tostring(err)))
	end

	-- Waits for the mod hub to go idle, then asks for the save's details.
	local function idleStep()
		local okState, busy, detail = pcall(modhubState)
		local now = os.time()
		if not okState then
			busy, detail = false, "unreadable: " .. tostring(busy)
		end
		if busy and now - idleSince < IDLE_WAIT_S then
			if now - lastIdleLog >= 10 then
				lastIdleLog = now
				say("waiting for mod hub: " .. detail)
			end
			return
		end
		say(("mod hub %s after %ds: %s"):format(busy and "still busy" or "idle", now - idleSince, detail))
		stage = "info"
	end

	local function update()
		frames = frames + 1
		if stage == "idle" then
			idleStep()
		elseif stage == "info" then
			if async == nil then
				local ok, result = pcall(app.getSavegameInfo, id)
				if not ok then
					return fail("save info request", result)
				end
				async = result
				return
			end
			local ok, done = pcall(function() return async:isCompleted() end)
			if not ok then
				return fail("save info poll", done)
			end
			if done then
				local okLoad, err = pcall(load)
				if not okLoad then
					return fail("load", err)
				end
				stage = "loading"
			end
		elseif stage == "loading" then
			local ok, waiting = pcall(app.isWaitForStartReadyGame)
			if ok and waiting then
				local okProgress, ready = pcall(function() return app.getProgressMonitor():getProgress() >= 1 end)
				if not okProgress or ready then
					stage = "starting"
					say("starting")
					pcall(app.startReadyGame)
				end
			end
		elseif stage == "repaying" or stage == "booking" then
			wait = wait - 1
			if wait <= 0 then
				if stage == "repaying" then
					topUp()
				else
					align()
				end
			end
		elseif stage == "aligning" then
			local ok, err = pcall(begin)
			if not ok then
				fail("start", err)
			end
		elseif stage == "shooting" and frames % 10 == 0 then
			local ok, err = pcall(shootStep)
			if not ok then
				say("fail shooting: " .. tostring(err))
			end
		elseif stage == "running" then
			local ok, err = pcall(tick)
			if not ok then
				say("fail running: " .. tostring(err))
			end
		elseif (stage == "sweep" or stage == "steps") and frames - lastCheck >= CHECK_EVERY then
			lastCheck = frames
			local ok, err = pcall(stage == "sweep" and sweepStep or stepsStep)
			if not ok then
				say(("fail %s: %s"):format(stage, tostring(err)))
			end
		end
	end

	local function handleEvent(_, name)
		if name == "ready" and (stage == "starting" or stage == "loading") then
			onReady()
		end
	end

	say(("handed over: arm=%s months=%d speedup=%d save=%s firstIndex=%s"):format(arm, months, speedup, save,
		tostring(firstIndex)))
	return { update = update, handleEvent = handleEvent }
end

return e2e
