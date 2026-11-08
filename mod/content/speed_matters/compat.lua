-- Tells the player, through the game's own notifications, that a game update has switched part of the mod off.
-- Once per feature per save and mod build, so a fixed build that breaks again says so again. Game scripts only.
local MOD_ID = "catinspace_speed_matters_1"

local compat = {}

function compat.notice(state, feature)
	local okBuild, build = pcall(require, MOD_ID .. "::/speed_matters/build.lua")
	local stamp = okBuild and tostring(build) or "unstamped"
	local data = state:get() or {}
	data.noticed = data.noticed or {}
	if data.noticed[feature] == stamp then
		return false
	end
	data.noticed[feature] = stamp
	state:set(data)
	api.cmd.sendCommand(api.cmd.makeScriptingSendEventCmd("", "Notifications", "add", {
		type = MOD_ID .. "::/speed_matters/compat_notice.script",
		params = { feature = feature },
		-- The base game's default (game_mechanics/notifications/notification_util.tl:10).
		autoDismissDuration = 60000,
	}))
	return true
end

return compat
