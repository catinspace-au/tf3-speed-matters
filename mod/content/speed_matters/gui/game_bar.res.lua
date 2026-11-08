-- The loader sorts on `order` (react.lua:114-116). The base readouts write `priority`, so they sit at 0 and this goes right of them.
function data()
	return {
		type = "react-plugin ::GameBarInfoDisplayExtension",
		data = {
			filePath = "catinspace_speed_matters_1::/speed_matters/gui/game_bar.script@SpeedMattersGameBarPlugin",
			order = 10,
		},
	}
end
