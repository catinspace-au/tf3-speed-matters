-- Notification type for compat_notice.script, laid out like the base game's company notifications.
function data()
	return {
		type = "notification",
		data = {
			guiType = "Caution",
			label = "Speed Matters compatibility",
			initiallyIgnoredType = false,
		},
	}
end
