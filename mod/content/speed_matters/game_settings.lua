-- The settings postRunFn wrote into settings.res, or `defaults` when they can't be read. Game scripts only.
local MOD_ID = "catinspace_speed_matters_1"

local gameSettings = {}

function gameSettings.read(defaults)
	local ok, data = pcall(function()
		return api.res.genericRep.get(api.res.genericRep.find(MOD_ID .. "::/speed_matters/settings.res")).data
	end)
	if ok and type(data) == "table" and data.delivery ~= nil then
		return data, "settings.res"
	end
	return defaults, "config.lua"
end

return gameSettings
