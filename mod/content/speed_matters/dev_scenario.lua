-- Dev scenario probe. dev_autoload.lua hands over when a `catinspace_scenario__<name>` marker exists: this starts a
-- new game from the main menu, then tries to build one straight track and a rail station, logs each result and quits.
local TAG = "[SpeedMatters] scenario: "
local TIMEOUT_FRAMES = 60 * 60 * 6

local scenario = {}

local function say(s)
	pcall(function() log.message(TAG .. s) end)
end

local function try(label, fn)
	local ok, result = pcall(fn)
	say(("%s %s %s"):format(label, ok and "ok" or "failed", tostring(result)))
	return ok, result
end

-- One straight track from (x0, y) to (x1, y) on the ground, laid out like the shipped track builder
-- (mission.zip mission/tasks/auto_builder/track_builder.tl:7-74).
local function buildTrack(x0, x1, y, done)
	local z0 = api.engine.terrain.getHeightAt(api.type.Vec2f.new(x0, y))
	local z1 = api.engine.terrain.getHeightAt(api.type.Vec2f.new(x1, y))
	local proposal = api.type.SimpleProposal.new()
	local node0 = api.type.NodeAndEntity.new()
	node0.entity = -3
	node0.comp.position = api.type.Vec3f.new(x0, y, z0)
	local node1 = api.type.NodeAndEntity.new()
	node1.entity = -4
	node1.comp.position = api.type.Vec3f.new(x1, y, z1)
	local edge = api.type.SegmentAndEntity.new()
	edge.entity = -1
	edge.comp.node0 = -3
	edge.comp.node1 = -4
	edge.comp.tangent0 = api.type.Vec3f.new(x1 - x0, 0, z1 - z0)
	edge.comp.tangent1 = api.type.Vec3f.new(x1 - x0, 0, z1 - z0)
	edge.comp.type = api.type["enum"].BaseEdgeType.NORMAL
	edge.comp.typeIndex = 1
	edge.comp.position0 = node0.comp.position
	edge.comp.position1 = node1.comp.position
	edge.type = 1
	local templateName = "::/infrastructure/track/simple/simple_catenary.street_template"
	local template = api.res.streetTemplateRep.get(api.res.streetTemplateRep.find(templateName))
	edge.comp.laneConfigs = template.laneConfigs
	edge.comp.roadTemplate = templateName
	edge.comp.roadStyle = template.streetStyle
	edge.comp.roadType = api.type["enum"].RoadType.TRACK
	proposal.streetProposal.nodesToAdd = { node0, node1 }
	proposal.streetProposal.edgesToAdd = { edge }
	api.cmd.sendCommand(api.cmd.makeWorldBuildProposalCmd(proposal, nil, false, false), function(res, success)
		local nodes = "?"
		pcall(function()
			local seg = res.proposal.proposal.addedSegments[1]
			nodes = tostring(seg.comp.node0) .. "," .. tostring(seg.comp.node1)
		end)
		done(success, nodes)
	end)
	return ("sent %.0f..%.0f at y %.0f, z %.1f..%.1f"):format(x0, x1, y, z0, z1)
end

-- A rail station construction centred at (x, y), the construction form of the shipped mission helper
-- (mission.zip mission/mission_framework/mission_framework_util_entity.tl:98-120).
local function buildStation(x, y, done)
	local z = api.engine.terrain.getHeightAt(api.type.Vec2f.new(x, y))
	local proposal = api.type.SimpleProposal.new()
	local c = api.type.SimpleProposal.ConstructionEntity.new()
	c.fileName = "station/rail/modular_station/modular_station.con"
	c.playerEntity = api.engine.util.getPlayer()
	c.name = "Scenario station"
	c.transf = api.type.Mat4f.new(
		api.type.Vec4f.new(1, 0, 0, 0), api.type.Vec4f.new(0, 1, 0, 0),
		api.type.Vec4f.new(0, 0, 1, 0), api.type.Vec4f.new(x, y, z, 1))
	pcall(function() c.autoFillSlots = true end)
	proposal.constructionsToAdd[1] = c
	api.cmd.sendCommand(api.cmd.makeWorldBuildProposalCmd(proposal, nil, false, false), function(res, success)
		local errs = "?"
		pcall(function() errs = tostring(res.resultProposalData.errorState.messages[1]) end)
		done(success, errs)
	end)
	return ("sent at %.0f,%.0f z %.1f"):format(x, y, z)
end

function scenario.start(name)
	local stage, frames, stageAt = "menu", 0, 0
	local runner = {}
	say("start " .. name)

	local function setStage(s)
		stage, stageAt = s, frames
		say("stage " .. s)
	end

	function runner.update()
		frames = frames + 1
		if frames > TIMEOUT_FRAMES then
			say("timeout in stage " .. stage .. ", quitting")
			pcall(app.quit, true)
			return
		end
		if stage == "menu" then
			try("startGame", function()
				app.startGame()
				return "called"
			end)
			setStage("starting")
		elseif stage == "starting" then
			if (frames - stageAt) % 120 == 0 then
				local okW, waiting = pcall(app.isWaitForStartReadyGame)
				local okP, progress = pcall(function() return app.getProgressMonitor():getProgress() end)
				say(("waiting=%s progress=%s"):format(tostring(okW and waiting), tostring(okP and progress)))
				if okW and waiting and (not okP or progress >= 1) then
					try("startReadyGame", function() app.startReadyGame() return "called" end)
				end
			end
		elseif stage == "ingame" and frames - stageAt == 180 then
			try("track", function()
				return buildTrack(-300, 300, 0, function(success, nodes)
					say(("track built=%s nodes=%s"):format(tostring(success), nodes))
				end)
			end)
			setStage("track")
		elseif stage == "track" and frames - stageAt == 180 then
			try("station", function()
				return buildStation(0, 200, function(success, errs)
					say(("station built=%s first error=%s"):format(tostring(success), errs))
				end)
			end)
			setStage("station")
		elseif stage == "station" and frames - stageAt == 300 then
			say("done " .. name)
			pcall(app.quit, true)
		end
	end

	function runner.handleEvent(id, evName, _param)
		if evName == "ready" and (stage == "starting" or stage == "menu") then
			setStage("ingame")
		end
	end

	return runner
end

return scenario
