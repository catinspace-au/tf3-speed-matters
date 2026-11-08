-- The config the game scripts run on. Empty here, filled by postRunFn with the player's mod options laid over
-- config.lua, the way the base game hands company_growth_config.res to its own scripts.
function data()
	return {
		type = "game_script_config",
		data = {},
	}
end
