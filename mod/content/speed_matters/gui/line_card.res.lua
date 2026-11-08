-- Sorts just after the base Balance card (order 60), with the same player-owned condition it uses.
function data()
	return {
		type = "react-plugin ::LineEowExtensionPoint",
		data = {
			filePath = "catinspace_speed_matters_1::/speed_matters/gui/line_card.script@SpeedMattersLinePlugin",
			condition = "::/gui/entity_window/line/line_eow.script@conditionPlayerOwned",
			order = 65,
		},
	}
end
