-- Sorts just after the base Balance card (order 70), player vehicles only, the same condition Balance uses.
function data()
	return {
		type = "react-plugin ::VehicleEowExtensionPoint",
		data = {
			filePath = "catinspace_speed_matters_1::/speed_matters/gui/vehicle_card.script@SpeedMattersVehiclePlugin",
			condition = "::/gui/entity_window/vehicle/vehicle_eow.script@isPlayerOwned",
			order = 75,
		},
	}
end
