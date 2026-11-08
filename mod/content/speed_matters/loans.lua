-- Loan rates that follow inflation, charged a year on the balance owed, as the loan window labels them. The base game
-- charges a loan's percentage once over its whole life, a share of each monthly repayment
-- (game_mechanics/finance/loan_util.tl), so the mod books the difference.
local function load(name)
	local ok, module = pcall(require, "catinspace_speed_matters_1::/speed_matters/" .. name .. ".lua")
	if ok then
		return module
	end
	return require("speed_matters." .. name)
end

local erosion = load("erosion")

local loans = {}

-- Inflation in `year` plus a real rate drawn at `u` in [0, 1] from the loan size's { low, high } band, scaled.
-- Deflation never takes the rate below the real rate.
function loans.annualRate(year, erosionCfg, band, scale, u)
	local real = (band[1] + u * (band[2] - band[1])) * scale
	local rate = math.max(0, erosion.rate(year, erosionCfg)) + real
	-- A whole percent marks a base-priced loan, so a mod rate never lands on one.
	if not loans.modPriced(rate) then
		rate = rate + 2e-5
	end
	return rate
end


-- The base game prices loans in whole percents and the mod's rates are drawn from a continuous band, so a whole
-- percent marks a base-priced loan. It keeps the base game's terms until repaid.
function loans.modPriced(percentage)
	if type(percentage) ~= "number" then
		return false
	end
	return math.abs(percentage * 100 - math.floor(percentage * 100 + 0.5)) > 1e-6
end

-- Years of `intervalYears`, ending now, that a loan started at `startMs` was owed for. A loan taken mid-interval
-- pays from its start. One repaid between bookings pays nothing for its last part-interval, as the base game waives
-- interest on early repayment.
function loans.owedYears(intervalYears, nowMs, startMs, yearMs)
	return math.min(intervalYears, math.max(0, (nowMs - startMs) / yearMs))
end

-- Principal still owed, the way the base game's repayments run it down. The last payment carries the rounding.
function loans.outstanding(amount, months, timesPaid)
	if months < 1 or timesPaid >= months then
		return 0
	end
	local monthly = math.floor(amount / months + 0.5)
	return math.max(0, amount - timesPaid * monthly)
end

-- Interest over `intervalYears` at `percentage` a year on the balance owed, less what the base game charges for the
-- same stretch, `percentage` of each monthly repayment. Negative where the base game charges more, a refund.
function loans.interestTopUp(amount, months, timesPaid, percentage, intervalYears)
	if months < 1 or timesPaid >= months then
		return 0
	end
	local owed = loans.outstanding(amount, months, timesPaid)
	return percentage * intervalYears * (owed - 12 * math.floor(amount / months + 0.5))
end

return loans
