-- Books what inflation takes from idle cash as an OTHER line on the player's journal, once every intervalDays of
-- game time. The maths is in erosion.lua. Debt is never charged, and infinite money is never charged.
local MOD_ID = "catinspace_speed_matters_1"
local TAG = "[SpeedMatters] "

local function load(name)
	return require(MOD_ID .. "::/speed_matters/" .. name .. ".lua")
end

local erosion = load("erosion")
local defaults = load("config")

local function say(line)
	log.message(TAG .. line)
end

local cfg

local function settings()
	if cfg == nil then
		local source
		cfg, source = load("game_settings").read(defaults)
		say("cash script running, settings from " .. source)
	end
	return cfg
end

-- The same booking the base game makes for its own OTHER lines (gui/game_bar/game_bar.tl:229-234).
local function book(amount)
	local entry = api.type.JournalEntry.new()
	entry.amount = -amount
	entry.time = -1
	entry.category.type = api.type.JournalEntry.Type.OTHER
	api.cmd.sendCommand(api.cmd.makeJournalBookAssetCmd(api.engine.util.getPlayer(), entry))
end

local function erode(state)
	local e = settings().inflation.erosion
	if not e.enabled then
		return
	end
	local gameTime = api.engine.getComponent(api.engine.util.getWorld(), api.type.ComponentType.GAME_TIME).gameTime
	local yearMs = api.util.getDefaultYearDuration()
	local data = state:get() or {}
	-- The first look starts the clock, so a save the mod joins part way through isn't back-charged.
	if data.erodedAt == nil or gameTime < data.erodedAt then
		data.erodedAt = gameTime
		state:set(data)
		return
	end
	if gameTime - data.erodedAt < e.intervalDays / 365 * yearMs then
		return
	end
	local intervalYears = (gameTime - data.erodedAt) / yearMs
	data.erodedAt = gameTime
	state:set(data)
	local balance = api.engine.util.finance.getPlayersBalance(api.engine.util.getPlayer())
	if balance == nil then
		return true
	end
	-- The whole year is close enough for a rate that changes over decades.
	local amount = math.floor(erosion.charge(balance, api.engine.util.getYear(), intervalYears, e) + 0.5)
	if amount >= 1 then
		book(amount)
		say(("cash erosion: balance %.0f, %.3f years, booked -%.0f at %.0f"):format(balance, intervalYears, amount, gameTime))
	end
	return true
end

local failures = 0

local function update(_userParams, state, _dt)
	-- erode returns true once a booking attempt has run to the end, and only that clears the failure count.
	local ok, err = pcall(erode, state)
	if ok then
		if err then
			failures = 0
		end
		return
	end
	failures = failures + 1
	local d = settings().diagnostics
	if failures <= d.logFirst then
		say("cash erosion failed, nothing booked: " .. tostring(err))
	end
	-- Failing in a row means the game changed under the booker, so the player hears about it once.
	if failures == (d.cashNoticeAfter or d.logFirst) then
		local okNotice, errNotice = pcall(load("compat").notice, state, "cash")
		if not okNotice then
			say("compatibility notice failed: " .. tostring(errNotice))
		end
	end
end

-- A plain Lua game script hands its table to the game through data(), like every shipped .script.lua.
function data()
	return { update = update }
end
