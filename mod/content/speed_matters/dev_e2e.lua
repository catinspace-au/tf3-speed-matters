-- Dev only. Automated economy runs, handed over by dev_autoload.lua from a `catinspace_e2e__<arm>__<months>__<save>`
-- marker, driven by tools/e2e. Loads the save with the arm's mod options over its stored ones, repays every loan,
-- books the balance to a fixed amount, logs one `e2e month=` line per game month, then quits. The `speed` arm
-- measures how fast each game speed runs instead, then quits.
local MOD = "catinspace_speed_matters_1"
local TAG = "[SpeedMatters] e2e "
local BONUS_LOG, PENALTY_LOG = "catinspace_speed_matters_bonus", "catinspace_speed_matters_penalty"
local LOAN_SCRIPT = "::/game_mechanics/finance/loan.gs"
-- Under 100M, where the base game stops paying town contract cash rewards (deliver_cargo_town.script.tl:206-207).
local TARGET_BALANCE = 50000000
-- Frames for a sent command to land before the next step reads its result.
local SETTLE_FRAMES = 120
local CHECK_EVERY = 30
-- Game speed for a run, set from what the `speed` arm measured.
local SPEEDUP = 4
-- The `speed` arm holds each speedup for SWEEP_S real seconds, then tries STEPS debug simulation steps while paused.
local SWEEP = { 4, 8, 16, 32, 64 }
local SWEEP_S = 20
local STEPS = { 100, 1000 }
-- The main menu shows a mod download dialog from inside its render when a load starts while the mod hub is busy,
-- which fails an engine assertion (gui/menu/main_menu.tl:635-655). A load waits up to this long for it to go idle.
local IDLE_WAIT_S = 90

-- Mod option keys each arm sets to its first choice, the "Off" or "Base game" one (options.lua). Erosion is off in
-- both arms, so idle cash on the booked balance does not swamp the flows. The unit tests own erosion.
local ARMS = {
	mod = { "inflation.erosion" },
	speed = { "inflation.erosion" },
	base = { "delivery.strength", "town.enabled", "inflation.erosion", "inflation.flattenInfrastructureIndex",
		"inflation.removeRankCut", "vehicleCosts" },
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

-- One period's metrics as { key = value }. Each group runs on its own, so one failing engine call blanks only its keys.
local function snapshot(from, to)
	local m, util = {}, api.engine.util
	local groups = {
		function()
			m.balance = balance()
			m.gametime = to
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
function e2e.start(arm, months, save)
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
	local monthLength
	local idleSince, lastIdleLog = os.time(), 0
	local sweep = { index = 0, real = 0, game = 0, frames = 0 }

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
		probe("time", function()
			return ("GAME_TIME=%s yearDuration=%s monthDuration=%s"):format(fmt(gameTime()),
				fmt(api.util.getDefaultYearDuration()), fmt(api.util.getDefaultMonthDuration()))
		end)
		setSpeed(arm == "speed" and SWEEP[1] or SPEEDUP)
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

	local function begin()
		probe("balance after", function() return fmt(balance()) end)
		local okT, err = pcall(function()
			t0 = gameTime()
			monthLength = api.util.getDefaultMonthDuration()
		end)
		if not okT then
			fail("no game time", err)
			return
		end
		local m = snapshot(t0, t0)
		say(("start arm=%s months=%d save=%s t0=%s %s"):format(arm, months, save, fmt(t0), kv(m)))
		stage = arm == "speed" and "sweep" or "running"
	end

	local function tick()
		local now = gameTime()
		if now < t0 + (month + 1) * monthLength then
			return
		end
		local from = t0 + month * monthLength
		month = month + 1
		local m = snapshot(from, now)
		say(("month=%d arm=%s %s"):format(month, arm, kv(m)))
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
					begin()
				end
			end
		elseif (stage == "running" or stage == "sweep" or stage == "steps") and frames - lastCheck >= CHECK_EVERY then
			lastCheck = frames
			local step = stage == "running" and tick or (stage == "sweep" and sweepStep or stepsStep)
			local ok, err = pcall(step)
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

	say(("handed over: arm=%s months=%d save=%s firstIndex=%s"):format(arm, months, save, tostring(firstIndex)))
	return { update = update, handleEvent = handleEvent }
end

return e2e
