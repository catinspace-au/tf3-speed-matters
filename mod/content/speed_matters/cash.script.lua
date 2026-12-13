-- Books what inflation takes from idle cash as an OTHER line on the player's journal, once every intervalDays of
-- game time. Prices new loan offers off inflation and books their interest on the balance owed as INTEREST. The maths
-- is in erosion.lua and loans.lua. Infinite money is never charged.
local MOD_ID = "catinspace_speed_matters_1"
local TAG = "[SpeedMatters] "

local function load(name)
	return require(MOD_ID .. "::/speed_matters/" .. name .. ".lua")
end

local erosion = load("erosion")
local loans = load("loans")
local defaults = load("config")
local LOAN_SCRIPT = "::/game_mechanics/finance/loan.gs"

local function say(line)
	log.message(TAG .. line)
end

local cfg
local loansBroken = false
local loanBook

local function settings()
	if cfg == nil then
		local source
		cfg, source = load("game_settings").read(defaults)
		say("cash script running, settings from " .. source)
	end
	return cfg
end

-- The same booking the base game makes for its own OTHER lines (gui/game_bar/game_bar.tl:229-234).
local function book(amount, kind)
	local entry = api.type.JournalEntry.new()
	entry.amount = -amount
	entry.time = -1
	entry.category.type = api.type.JournalEntry.Type[kind or "OTHER"]
	api.cmd.sendCommand(api.cmd.makeJournalBookAssetCmd(api.engine.util.getPlayer(), entry))
end

local function loansFollowInflation()
	local c = settings().inflation
	return c.erosion.enabled and c.loans.enabled and not loansBroken
end

local loansWarned = false

-- Principal still owed on the mod-priced loans the base loan script holds, each weighted by the share of
-- `intervalYears` it was owed for, and their interest top-up for that share. Base-priced loans keep the base
-- game's terms. Unreadable state counts as no debt and no top-up.
loanBook = function(intervalYears)
	local ok, debt, topUp = pcall(function()
		local entity = api.engine.system.gameScriptSystem.getEntityForGameScript(LOAN_SCRIPT)
		local s = api.engine.getComponent(entity, api.type.ComponentType.GAME_SCRIPT).state
		local monthMs, owed, extra = api.util.getDefaultMonthDuration(), 0, 0
		local now = api.engine.getComponent(api.engine.util.getWorld(), api.type.ComponentType.GAME_TIME).gameTime
		local yearMs = api.util.getDefaultYearDuration()
		for _, loan in ipairs(s and s.obtainedLoans or {}) do
			if loans.modPriced(loan.percentage) then
				local months = math.floor(loan.duration / monthMs + 0.5)
				local paid = loan.timesPaid or 0
				-- The base loan script moves lastPayDay on at each repayment, one month step apart.
				local start = (loan.lastPayDay or now) - paid * (loan.duration / math.max(1, months))
				local years = loans.owedYears(intervalYears, now, start, yearMs)
				-- Erosion runs on debt for the share of the interval it was owed, so a loan taken just before a
				-- booking earns no whole interval of credit.
				owed = owed + loans.outstanding(loan.amount, months, paid) * years / math.max(intervalYears, 1e-9)
				extra = extra + loans.interestTopUp(loan.amount, months, paid, loan.percentage, years)
			end
		end
		return owed, extra
	end)
	if ok and type(debt) == "number" and type(topUp) == "number" then
		return debt, topUp
	end
	if not loansWarned then
		loansWarned = true
		say("loans unreadable, debt not eroded and no interest booked: " .. tostring(debt))
	end
	return 0, 0
end

-- The offer's rate per year: inflation now plus a real rate from the band for the creating function's loan size.
local function loanHook(loan, size)
	if not loansFollowInflation() or type(loan) ~= "table" or type(loan.duration) ~= "number" then
		return loan
	end
	local c = settings().inflation
	local band = c.loans.realRate[size]
	if band == nil then
		return loan
	end
	loan.percentage = loans.annualRate(api.engine.util.getYear(), c.erosion, band, c.loans.scale, math.random())
	return loan
end

-- Wraps the base loan offers once per Lua state. The base loan script shares this state's loan_util, so its next
-- offer takes the mod's rate. loan_util can outlive this script across a save load, so the wrapper calls whichever
-- hook the latest load set. Any failure leaves the base rates standing.
local LOAN_MAKERS = {
	createSmallLoan = "Small", createMediumLoan = "Medium", createLargeLoan = "Large", createExtraLargeLoan = "ExtraLarge",
}
local function patchLoans(state)
	local okUg, ugRequire = pcall(function() return ug_require end)
	local ok, loanUtil = false, nil
	if okUg and type(ugRequire) == "function" then
		ok, loanUtil = pcall(ugRequire, "/game_mechanics/finance/loan_util.tl")
	end
	local whole = ok and type(loanUtil) == "table"
	for name in pairs(LOAN_MAKERS) do
		whole = whole and type(loanUtil[name]) == "function"
	end
	if not whole then
		loansBroken = true
		say("loan rates not patched, loan_util or its offer functions are missing")
		if settings().inflation.loans.enabled then
			pcall(load("compat").notice, state, "loans")
		end
		return
	end
	loanUtil.speedMattersLoanHook = loanHook
	if not loanUtil.speedMattersLoans then
		loanUtil.speedMattersLoans = true
		for name, size in pairs(LOAN_MAKERS) do
			local original = loanUtil[name]
			loanUtil[name] = function(...)
				local loan = original(...)
				local okHook, priced = pcall(loanUtil.speedMattersLoanHook, loan, size)
				return (okHook and priced) or loan
			end
		end
	end
	say("loan rates patched")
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
	local follow = loansFollowInflation()
	local debt, topUp = 0, 0
	if follow then
		debt, topUp = loanBook(intervalYears)
	end
	local interest = topUp < 0 and -math.floor(-topUp + 0.5) or math.floor(topUp + 0.5)
	if interest ~= 0 then
		book(interest, "INTEREST")
		say(("loan interest: %.3f years, booked %.0f at %.0f"):format(intervalYears, -interest, gameTime))
	end
	-- The whole year is close enough for a rate that changes over decades.
	local position = erosion.position(balance, debt, follow)
	local amount = erosion.charge(position, api.engine.util.getYear(), intervalYears, e)
	amount = amount < 0 and -math.floor(-amount + 0.5) or math.floor(amount + 0.5)
	if amount ~= 0 then
		book(amount)
		say(("cash erosion: balance %.0f, debt %.0f, %.3f years, booked %.0f at %.0f"):format(balance, debt, intervalYears, -amount, gameTime))
	end
	return true
end

local failures = 0

local loansPatched = false

local function update(_userParams, state, _dt)
	if not loansPatched then
		loansPatched = true
		local okPatch, errPatch = pcall(patchLoans, state)
		if not okPatch then
			loansBroken = true
			say("loan rates not patched: " .. tostring(errPatch))
		end
	end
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
