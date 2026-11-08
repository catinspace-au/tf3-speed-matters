-- The town window works its Delivery rating out in the GUI's own Lua states, which the ticket price script never
-- reaches. This wraps town_util there to show the rating the simulation last used for town growth, so the window
-- matches what the town does.
local townWindow = {}

-- `now` returns game time in ms, `maxAgeMs` is how stale the simulation's cached rating may be before the base
-- rating stands. Returns false when this town_util is already wrapped.
function townWindow.install(townUtil, now, maxAgeMs)
	if townUtil.speedMattersWindow then
		return false
	end
	townUtil.speedMattersWindow = true
	local original = townUtil.getRatingCargoDelivery
	townUtil.getRatingCargoDelivery = function(entity, townState)
		local base = original(entity, townState)
		local ok, cached = pcall(function()
			local c = townState.cachedRatings and townState.cachedRatings.cargo_delivery
			local applied = townState.lastApplyTime
			if c ~= nil and type(c.value) == "number" and type(applied) == "number" and now() - applied <= maxAgeMs then
				return c.value
			end
		end)
		return (ok and cached ~= nil) and cached or base
	end
	return true
end

return townWindow
