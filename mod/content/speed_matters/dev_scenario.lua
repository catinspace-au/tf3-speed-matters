-- Dev scenario probe. dev_autoload.lua hands over when a `catinspace_scenario__<name>` marker exists: this starts a
-- new game from the main menu, then runs the build steps in order, each waiting for its build callback, logs every
-- result and quits.
local TAG = "[SpeedMatters] scenario: "
local TIMEOUT_FRAMES = 60 * 60 * 8
local STEP_GAP_FRAMES = 60

local scenario = {}

local function say(s)
	pcall(function() log.message(TAG .. s) end)
end

local function node(entity)
	local n = api.engine.getComponent(entity, api.type.ComponentType.BASE_NODE)
	return n and n.position
end

local function height(x, y)
	return api.engine.terrain.getHeightAt(api.type.Vec2f.new(x, y))
end

local function send(proposal, done, ignoreErrors)
	api.cmd.sendCommand(api.cmd.makeWorldBuildProposalCmd(proposal, nil, ignoreErrors == true, false), function(res, success, entities)
		local ok, err = pcall(done, res, success, entities)
		if not ok then
			say("callback failed: " .. tostring(err))
		end
	end)
end

-- One straight track between two points, either of which may be an existing node entity, laid out like the shipped
-- track builder (mission.zip mission/tasks/auto_builder/track_builder.tl:7-74).
local function track(from, to, done)
	local proposal = api.type.SimpleProposal.new()
	local adds = {}
	local function endPoint(p, id)
		if type(p) == "number" then
			return p, node(p)
		end
		local n = api.type.NodeAndEntity.new()
		n.entity = id
		n.comp.position = api.type.Vec3f.new(p[1], p[2], height(p[1], p[2]))
		adds[#adds + 1] = n
		return id, n.comp.position
	end
	local e0, p0 = endPoint(from, -3)
	local e1, p1 = endPoint(to, -4)
	local edge = api.type.SegmentAndEntity.new()
	edge.entity = -1
	edge.comp.node0 = e0
	edge.comp.node1 = e1
	local t = api.type.Vec3f.new(p1.x - p0.x, p1.y - p0.y, p1.z - p0.z)
	edge.comp.tangent0 = t
	edge.comp.tangent1 = t
	edge.comp.type = api.type["enum"].BaseEdgeType.NORMAL
	edge.comp.typeIndex = 1
	edge.comp.position0 = p0
	edge.comp.position1 = p1
	edge.type = 1
	local templateName = "::/infrastructure/track/simple/simple_catenary.street_template"
	local template = api.res.streetTemplateRep.get(api.res.streetTemplateRep.find(templateName))
	edge.comp.laneConfigs = template.laneConfigs
	edge.comp.roadTemplate = templateName
	edge.comp.roadStyle = template.streetStyle
	edge.comp.roadType = api.type["enum"].RoadType.TRACK
	proposal.streetProposal.nodesToAdd = adds
	proposal.streetProposal.edgesToAdd = { edge }
	send(proposal, function(res, success)
		if not success then
			pcall(function()
				local es = res.resultProposalData.errorState
				local msgs = {}
				for _, m in ipairs(es.messages or {}) do msgs[#msgs + 1] = tostring(m) end
				say(("  track error critical=%s [%s]"):format(tostring(es.critical), table.concat(msgs, "; ")))
			end)
		end
		done(success)
	end, true)
	return ("%.0f,%.0f -> %.0f,%.0f"):format(p0.x, p0.y, p1.x, p1.y)
end

-- A construction at (x, y), the form of the shipped mission helper
-- (mission.zip mission/mission_framework/mission_framework_util_entity.tl:98-120). Calls done(entity) with the new
-- construction entity, or nil.
local function construction(fileName, x, y, done, extra, autoFill, strict)
	local proposal = api.type.SimpleProposal.new()
	local c = api.type.SimpleProposal.ConstructionEntity.new()
	c.fileName = fileName
	-- A depot builds unowned, as the shipped mission helper does. A station is owned by the player.
	c.playerEntity = strict and api.engine.util.getPlayer() or -1
	c.name = fileName:match("([^/]+)%.con$")
	c.transf = api.type.Mat4f.new(
		api.type.Vec4f.new(1, 0, 0, 0), api.type.Vec4f.new(0, 1, 0, 0),
		api.type.Vec4f.new(0, 0, 1, 0), api.type.Vec4f.new(x, y, height(x, y), 1))
	c.params = { seed = math.floor(7 * x + 3 * y) }
	for k, v in pairs(extra or {}) do
		c.params[k] = v
	end
	if autoFill then
		c.autoFillSlots = true
	end
	-- The list is native, so it is set whole, as the shipped helper does.
	proposal.constructionsToAdd = { c }
	local okData, data = pcall(api.engine.util.proposal.makeProposalData, proposal, nil)
	if okData and data then
		pcall(function()
			local es = data.errorState
			local msgs = {}
			for _, m in ipairs(es.messages or {}) do msgs[#msgs + 1] = tostring(m) end
			say(("  proposal data %s critical=%s messages=[%s]"):format(fileName, tostring(es.critical), table.concat(msgs, "; ")))
		end)
	else
		say("  proposal data failed: " .. tostring(data))
	end
	send(proposal, function(res, success, entities)
		local entity, seen, err = nil, {}, "none"
		pcall(function()
			for _, pair in pairs(entities or res.resultEntities or {}) do
				local e = type(pair) == "table" and pair[1] or pair
				seen[#seen + 1] = tostring(e)
				if type(e) == "number" and api.engine.getComponent(e, api.type.ComponentType.CONSTRUCTION) ~= nil then
					entity = e
				end
			end
		end)
		pcall(function()
			local es = res.resultProposalData.errorState
			err = tostring(es.critical) .. " " .. tostring(es.messages and es.messages[1])
		end)
		-- resultEntities comes back empty in this state, so find the construction by file and nearest frozen node.
		if success and entity == nil then
			entity = scenario.findConstruction(fileName, x, y)
		end
		say(("  %s success=%s entities=[%s] error=%s found=%s"):format(fileName, tostring(success), table.concat(seen, ","), err, tostring(entity)))
		done(success and entity or nil)
	end, not strict)
	return ("%s at %.0f,%.0f"):format(fileName, x, y)
end

-- The construction built from `fileName` whose frozen nodes sit nearest (x, y), within 300 m.
function scenario.findConstruction(fileName, x, y)
	local best, bestDistance
	api.engine.forEachEntityWithComponent(function(e)
		local c = api.engine.getComponent(e, api.type.ComponentType.CONSTRUCTION)
		if c and (tostring(c.fileName) == fileName or tostring(c.fileName) == fileName:gsub("@%d+$", "")) then
			for _, n in ipairs(c.frozenNodes) do
				local p = node(n)
				if p then
					local d = math.sqrt((p.x - x) ^ 2 + (p.y - y) ^ 2)
					if d < 300 and (bestDistance == nil or d < bestDistance) then
						best, bestDistance = e, d
					end
				end
			end
		end
	end, api.type.ComponentType.CONSTRUCTION)
	return best
end

-- A construction's frozen nodes as id@x,y, the two ends along its longer axis, and that axis ("x" or "y").
local function ends(entity)
	local c = api.engine.getComponent(entity, api.type.ComponentType.CONSTRUCTION)
	local list, pts = {}, {}
	for _, n in ipairs(c.frozenNodes) do
		local p = node(n)
		if p then
			list[#list + 1] = ("%d@%.0f,%.0f"):format(n, p.x, p.y)
			pts[#pts + 1] = { n, p.x, p.y }
		end
	end
	local function spread(i)
		local lo, hi = math.huge, -math.huge
		for _, q in ipairs(pts) do
			lo, hi = math.min(lo, q[i]), math.max(hi, q[i])
		end
		return hi - lo
	end
	local axis = spread(2) >= spread(3) and 2 or 3
	local first, last
	for _, q in ipairs(pts) do
		if first == nil or q[axis] < first[axis] then first = q end
		if last == nil or q[axis] > last[axis] then last = q end
	end
	local info = ("nodes=%d [%s] stations=%d depots=%d axis=%s"):format(#list, table.concat(list, " "), #c.stations,
		#c.depots, axis == 2 and "x" or "y")
	return first and first[1], last and last[1], info, axis == 2 and "x" or "y"
end

-- A construction's free track ends: nodes in exactly one of its frozen track edges, with that edge's outward
-- direction, sorted along `axis`. A station's other frozen nodes belong to platforms and lanes.
local function trackEnds(entity)
	local c = api.engine.getComponent(entity, api.type.ComponentType.CONSTRUCTION)
	local degree, dir = {}, {}
	for _, e in ipairs(c.frozenEdges) do
		local edge = api.engine.getComponent(e, api.type.ComponentType.BASE_EDGE)
		-- TF3 has no track edge component, only BASE_EDGE_STREET, so an edge without it is track.
		local street = api.engine.getComponent(e, api.type.ComponentType.BASE_EDGE_STREET)
		if edge and street == nil then
			for _, side in ipairs({ { edge.node0, edge.node1 }, { edge.node1, edge.node0 } }) do
				degree[side[1]] = (degree[side[1]] or 0) + 1
				local a, b = node(side[1]), node(side[2])
				if a and b then
					dir[side[1]] = { a.x - b.x, a.y - b.y }
				end
			end
		end
	end
	local ends = {}
	for n, d in pairs(degree) do
		if d == 1 and dir[n] then
			local p = node(n)
			ends[#ends + 1] = { n = n, x = p.x, y = p.y, dx = dir[n][1], dy = dir[n][2] }
		end
	end
	return ends
end

-- Modules for a modular rail station from the station's own template script, the call the build menu makes
-- (stations/rail.zip rail/modular_station/modular_station.script.lua createTemplateFn). The script defines a global
-- data(), so the harness's is put back after.
local function stationModules(year)
	local saved = data
	local ok, result = pcall(function()
		require("/stations/rail/modular_station/modular_station.script.lua")
		local fns = data()
		return fns.createTemplateFn({}, { templateIndex = 0, year = year, tracks = 0, length = 2, trackType = 1, catenary = 1 })
	end)
	data = saved
	if not ok then
		say("station template failed: " .. tostring(result))
		return nil
	end
	local modules, n, sample = {}, 0, ""
	for id, m in pairs(result) do
		n = n + 1
		-- A saved station stores { variant, name } with a "::" prefix, which the template's names lack.
		local name = type(m) == "string" and m or m.name
		if name:sub(1, 2) ~= "::" then
			name = "::" .. name
		end
		modules[id] = { name = name, variant = 0 }
		if n == 1 then sample = tostring(id) .. "=" .. tostring(type(m) == "string" and m or m.name) end
	end
	say("station template modules=" .. n .. " first " .. sample)
	return modules
end

function scenario.start(name)
	local stage, frames, stageAt, busy = "menu", 0, 0, false
	local found = {}
	local runner = {}
	say("start " .. name)

	local STATION = "::/stations/rail/modular_station/modular_station.con"
	local DEPOT = "::/depots/rail/rail_depot.con"
	local function template(year)
		return { templateIndex = 0, year = year, tracks = 1, length = 3, trackType = 1, catenary = 1, specialization = 1 }
	end
	local function keep(key, e)
		found[key] = e
		if e then
			found[key .. "First"], found[key .. "Last"], found[key .. "Info"], found[key .. "Axis"] = ends(e)
		end
		say(key .. " entity=" .. tostring(e) .. " " .. tostring(found[key .. "Info"]))
	end

	local steps = {
		{ "station A, template modules", function(next)
			local year = api.engine.util.getYear()
			local extra = template(year)
			extra.modules = stationModules(year)
			return construction(STATION, 0, 0, function(e) keep("a", e) next() end, extra, false, true)
		end },
		{ "station B, template modules", function(next)
			local bx, by = 1200, 0
			if found.aAxis == "y" then bx, by = 0, 1200 end
			local year = api.engine.util.getYear()
			local extra = template(year)
			extra.modules = stationModules(year)
			return construction(STATION, bx, by, function(e) keep("b", e) next() end, extra, false, true)
		end },
		{ "depot", function(next)
			return construction(DEPOT, -500, -500, function(e) keep("depot", e) next() end)
		end },
		{ "replace depot with station", function(next)
			if not found.depot then
				return "skipped, no depot"
			end
			local year = api.engine.util.getYear()
			local params = template(year)
			params.modules = stationModules(year)
			params.seed = 1
			local ok, proposal = pcall(api.engine.util.proposal.createProposalReplaceConstruction, found.depot, params, STATION)
			if not ok or proposal == nil then
				return "skipped, no proposal: " .. tostring(proposal)
			end
			send(proposal, function(_res, success, entities)
				local seen = {}
				for _, pair in pairs(entities or {}) do
					seen[#seen + 1] = tostring(type(pair) == "table" and pair[1] or pair)
				end
				say(("replace depot success=%s entities=%d"):format(tostring(success), #seen))
				for _, pair in pairs(entities or {}) do
					local e = type(pair) == "table" and pair[1] or pair
					-- The replaced depot's entity is gone, so the read is guarded.
					local okC, c = pcall(function()
						return type(e) == "number" and api.engine.getComponent(e, api.type.ComponentType.CONSTRUCTION)
					end)
					if okC and c and tostring(c.fileName) == STATION and found.a == nil then
						keep("a", e)
					end
				end
				next()
			end, false)
			return "sent"
		end },
		{ "track from a station end", function(next)
			if not found.a then
				return "skipped, no station"
			end
			local ends = trackEnds(found.a)
			local list = {}
			for _, e in ipairs(ends) do
				list[#list + 1] = ("%d@%.0f,%.0f dir %.0f,%.0f"):format(e.n, e.x, e.y, e.dx, e.dy)
			end
			say(("station track ends %d: %s"):format(#ends, table.concat(list, " | ")))
			local e = ends[1]
			if e == nil then
				return "skipped, no free track end"
			end
			local len = math.sqrt(e.dx * e.dx + e.dy * e.dy)
			local to = { e.x + 400 * e.dx / len, e.y + 400 * e.dy / len }
			return track(e.n, to, function(success)
				say("track from station end built=" .. tostring(success))
				next()
			end)
		end },
		{ "track A to B", function(next)
			local from, to = found.aLast, found.bFirst
			if not (from and to) then
				from, to = found.aLast, found.aLast and { node(found.aLast).x + 600, node(found.aLast).y } or nil
				if found.aAxis == "y" and from then to = { node(from).x, node(from).y + 600 } end
			end
			if not (from and to) then
				return "skipped, no station end"
			end
			return track(from, to, function(success)
				say("track from A built=" .. tostring(success))
				next()
			end)
		end },
		{ "track depot to A", function(next)
			if not (found.depotLast and found.aFirst) then
				return "skipped, no depot or station end"
			end
			return track(found.depotLast, found.aFirst, function(success)
				say("track depot to A built=" .. tostring(success))
				next()
			end)
		end },
	}
	local step = 0

	local function setStage(s)
		stage, stageAt = s, frames
		say("stage " .. s)
	end

	local function runStep()
		step = step + 1
		local s = steps[step]
		if s == nil then
			setStage("finished")
			return
		end
		busy = true
		local ok, result = pcall(s[2], function() busy = false end)
		say(("%s %s %s"):format(s[1], ok and "sent" or "failed", tostring(result)))
		if not ok or tostring(result):match("^skipped") then
			busy = false
		end
		stageAt = frames
	end

	function runner.update()
		frames = frames + 1
		if frames > TIMEOUT_FRAMES then
			say("timeout in stage " .. stage .. " step " .. step .. ", quitting")
			pcall(app.quit, true)
			return
		end
		if stage == "menu" then
			local ok, err = pcall(function()
				local params = api.type.StartGameParams.new()
				params.seed = "speedmatters"
				params.generateTowns = false
				params.generateIndustries = false
				params.generateAssets = false
				app.startGame(params)
			end)
			say("startGame " .. (ok and "called" or ("failed " .. tostring(err))))
			setStage("starting")
		elseif stage == "starting" then
			if (frames - stageAt) % 120 == 0 then
				local okW, waiting = pcall(app.isWaitForStartReadyGame)
				if okW and waiting then
					pcall(app.startReadyGame)
				end
			end
		elseif stage == "ingame" then
			if not busy and frames - stageAt >= STEP_GAP_FRAMES then
				runStep()
			end
		elseif stage == "finished" and frames - stageAt == 300 then
			say("done " .. name)
			pcall(app.quit, true)
		end
	end

	function runner.handleEvent(_id, evName, _param)
		if evName == "ready" and stage == "starting" then
			setStage("ingame")
		end
	end

	return runner
end

return scenario
