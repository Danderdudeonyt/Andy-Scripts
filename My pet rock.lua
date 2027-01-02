if not game:IsLoaded() then game.Loaded:Wait() end

local SN = loadstring(game:HttpGet("https://scriptnow.net/ui/v1.luau"))()

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local StarterGui = game:GetService("StarterGui")
local StarterPlayer = game:GetService("StarterPlayer")
local TeleportService = game:GetService("TeleportService")
local MarketplaceService = game:GetService("MarketplaceService")
local SoundService = game:GetService("SoundService")
local LocalPlayer = Players.LocalPlayer

local FIRST_FIRE_DELAY = 0.05 -- seconds on the rock before the first fire
local FIRE_GAP = 0.12 -- seconds between fires
local MAX_FIRES = 5
local LATE_CONFIRM_TIME = 2 -- seconds to keep watching for a slow server update after returning
local AGE_JUMP = 10 -- seconds your own rock must gain at once to count as a steal
local CAMERA_BIND_NAME = "RockGrabberCameraHold"

local SCRIPT_URL = "https://raw.githubusercontent.com/Danderdudeonyt/Andy-Scripts/main/My%20pet%20rock.lua"
local HOP_FILE = "RockGrabberHop.json"
local RESUME_WINDOW = 180 -- seconds a hop may take before auto farm no longer resumes by itself
local JOIN_SETTLE = 6 -- seconds after joining for rock ages to load
local FARM_RETRY = 4 -- seconds between tries on a farm target that is still holding its rock
local HOP_DELAY = 3 -- seconds to stay after the last target so a steal can register
local TELEPORT_TIMEOUT = 25
local CONNECT_GRACE = 30 -- seconds after starting in which scriptnow may still be connecting
local SECONDS_PER_DAY = 86400
local PROMPT_CONFIRM = 1 -- seconds an automatic grab waits for the steal prompt before firing again
local PROMPT_HOLD = 60 -- seconds to wait for an answer to the steal prompt before moving on
local GRAB_SOUND = "rbxasset://sounds/electronicpingshort.wav"
local GRAB_SOUND_REPEATS = 3
local THEFT_CONFIRM = 3 -- seconds to see the theft on your own rock
local DISCONNECT_GRACE = 2 -- seconds a "STEAL ALL" disconnect waits to see whether your rock needs taking back
local ADMIN_PASS_ID = 982401307 -- ADMIN PACK gamepass, read from the game's pass list (place version 778)
local ADMIN_SPEED_BONUS = 10 -- the pack's "+10 SPEED" button
local ADMIN_RECHECK = 300 -- seconds before a player is looked up again, in case they buy the pack mid-game
local ADMIN_RETRY = 8 -- seconds before repeating a lookup Roblox did not answer
local ADMIN_SOUND_REPEATS = 7
local MASS_PULL_WINDOW = 1 -- seconds
local ADMIN_LOG_FILE = "RockGrabberAdmins.json"
local ANNOUNCEMENT_FILE = "RockGrabberAnnouncements.json" -- wording of the game's popups, to tune the admin detection
local ANNOUNCEMENT_LIMIT = 200
local INVISIBLE_TIME = 2 -- seconds a whole body must stay invisible, so spawning does not count
local STEAL_ALL_MINIMUM = 3 -- rocks reset to zero inside the window before it counts as "STEAL ALL"
local STEAL_ALL_WINDOW = 3 -- seconds
local STEAL_ALL_SETTLE = 1 -- seconds to wait for the thief's time to go up before naming them
local YEAR = 365 * 86400
local MASS_PULL_MINIMUM = 4 -- rocks pulled out inside the window before it counts as "PULL OUT ALL"
local FLING_VISIT = 0.5 -- seconds spent ramming one leashed rock
local FLING_ROUND = 4 -- rocks per round before returning home
local FLING_REST = 0.6 -- seconds at home between rounds, which lets grabs and hops run
local FLING_SPEED = 12000 -- studs per second other players see your character hit the rock with
local FLING_RANGE = 3000 -- studs; rocks further away than this have already left the map
local BRING_SPEED = 160 -- studs per second the rock pushes a player towards you
local BRING_ARRIVAL_SPEED = 60 -- slowest it brakes to near you, so they don't slide past
local BRING_DISTANCE = 12 -- studs from you at which a player counts as brought
local BRING_TIMEOUT = 10 -- seconds per player, on top of twice the time the distance needs
local BRING_DELAY = 0.5 -- seconds other players see the rock late
local BRING_UNDERCUT = 6 -- studs the rock's middle stays below a player's, so it never presses them through the floor
local BRING_PATIENCE = 1 -- seconds the rock may be ahead of a player before it goes behind them again
local BRING_OVERLAP = 20 -- studs the rock may run into a player who is not moving
local BRING_LEAD = 0.8 -- seconds the rock may be ahead of a player who is moving
local BRING_SLIP = 15 -- studs they may lag beyond that
local BRING_SETTLED = 25 -- studs per second; faster than this they are still sliding past you
local BRING_RANGE = 2000 -- studs
local OVERHEAD_GAP = 70 -- studs between you and the underside of your held rock
local OVERHEAD_PAUSE = 0.5 -- seconds the rock hangs overhead first, so other players see it leave your hand
local STOW_SETTLE = 0.7 -- seconds your rock has to stay away before a grab is over
local LONG_ROPE = 5000 -- studs
local SPIN_SPEED = 1e4 -- radians per second other players see your character spin at
local SPIN_LEAD = 0.3 -- seconds; sweeps up to this far ahead of a moving player, who sees you late
local SPIN_TIMEOUT = 4 -- seconds per player
local SPIN_FLUNG_SPEED = 250 -- studs per second at which a player counts as flung
local SPIN_FLUNG_DISTANCE = 60 -- studs away from where they stood, same
local SPIN_CONFIRM = 0.25 -- seconds they have to keep that speed; a single spike is not a fling
local SPIN_RETURN = 0.3 -- seconds you are held still back at your old spot
local STANDING_ON_YOU = 3.5 -- studs from your middle to theirs when they stand on you lying flat
-- How a player moves while you are locked under their feet, measured in this game.
local LIFT_DELAY = 0.5 -- seconds between you pushing and seeing them move, until a lift has measured it
local SHORTEST_DELAY, LONGEST_DELAY, DELAY_STEP = 0.25, 0.8, 0.05
local DELAY_MEMORY = 3 -- seconds
local LOCK_TIME = 0.5 -- seconds until they see you under them, before anything else starts
-- A kick is you sweeping past under their feet, from one side of them to the other. Resting under them
-- would do too, but when a position arrives late they see you stay there, and that throws them far up.
local SWEEPS = {
	-- height below their middle, studs to either side, up speed it gives, seconds of contact,
	-- seconds until the next one
	-- Any higher than this and a kick now and then throws them hundreds of studs up.
	hold = { height = -3, reach = 6, speed = 39, contact = 0.03, rest = 0.13 },
	steer = { height = -3.25, reach = 4, speed = 32, contact = 0.04, rest = 0.13 }, -- softer, so more of it goes sideways
	launch = { height = -2.7, reach = 3, speed = 95, contact = 0.05, rest = 0.2 }, -- shorter is slower, which kicks harder
	-- The ground swallows a quick sweep, so this one stops under them for a moment.
	-- It can throw them hundreds of studs up, so only launches use it.
	liftOff = { height = -3.1, reach = 4, speed = 50, contact = 0.07, rest = 0.14, stop = 0.07 },
}
local FLOOR_GRIP = 90 -- studs per second squared for every stud per second the floor moves under their feet
local SIDE_CAUTION = 0.6 -- how much of a wrong sideways speed one kick corrects
local MOST_SIDE_KICK = 35 -- studs per second
local HEIGHT_TRIM = 0.3 -- how fast a steady error in height is corrected
local TRUST_SPEED = 4 -- how fast the calculated player is corrected by the one you see, per second
local TRUST_HEIGHT = 4
local LEARN_PUSH = 2 -- how fast a lift learns that its kicks are stronger or weaker than expected
local MOST_LEARNED = 60 -- studs per second squared
local AIR_BRAKE = 115 -- studs per second squared towards their walking speed while nothing is under them
local TURN_TIME = 0.4 -- seconds to believe they walk in another direction than they face
local AIR_LOSS = 12 -- studs per second the air takes back between two kicks, averaged
local AIR_FLOOR_TIME = 0.1 -- seconds the mid-air floor is there, and then gone again
local THROWN_SPEED = 50 -- studs per second up above their height; kicks wait until it is over
local SINK_SPEED = 60 -- studs per second
local ELEVATOR_SPEED = 30 -- studs per second
local LAUNCH_TIMEOUT = 5 -- seconds
local LAUNCHED_HEIGHT = 15 -- studs
local JUMP_SPEED = 15 -- studs per second up at which they count as jumping
local CONTROL_SPEED = 30
local CONTROL_CLEARANCE = 20 -- studs off the ground to start from
local AIR_FLOOR = -3.8 -- studs; close enough to jump from, too far to stand on
local LID_OFFSET = 2.2 -- studs; overlaps their head, which pushes them back down
local FLUNG_SPEED = 150 -- a rock faster than this counts as sent flying

local environment = type(getgenv) == "function" and getgenv() or _G
local runToken = {}
local stopCount = environment.SNStop
local startedAt = os.clock()
local sourceUrl = environment.RockGrabberSource or SCRIPT_URL
environment.RockGrabberRun = runToken

local busy = false
local alive = true
local grabId = 0
local rows = {}
local order = {}
local autoEnabled = {}
local autoDone = {}
local rockLocked = false
local farmTargets = {}
local farmFinished = {} -- players the farm is done with on this server
local takeback -- { thief, answer } while your stolen rock is being taken back
local openPrompt -- { player, at } while a steal prompt from an automatic grab waits for an answer

-- scriptnow sets SNStop when it connects, which can be after this script resumed from a hop. That is not a stop.
local startedBeforeScriptnow = stopCount == nil
local function stopRequested()
	if stopCount == nil or (startedBeforeScriptnow and os.clock() - startedAt < CONNECT_GRACE) then
		stopCount = environment.SNStop
	end
	return environment.SNStop ~= stopCount
end

local function running()
	return alive and environment.RockGrabberRun == runToken and not stopRequested()
end

local Window = SN:CreateWindow({
	Title = "Rock Grabber",
	Subtitle = "Steal time",
	Size = UDim2.fromOffset(470, 400),
	AutoSave = true,
	OnClose = function() alive = false end,
})
local Tab = Window:CreateTab({ Name = "Rocks", Icon = "gem" })
local Status = Tab:CreateLabel("Status: click a player")

local function setStatus(text)
	if running() then Status:SetText("Status: " .. text) end
end

local function ageSeconds(player)
	local value = player:FindFirstChild("RockAge")
	return value and value:IsA("NumberValue") and value.Value or nil
end

local function formatAge(seconds)
	if not seconds then return "unknown" end
	local s = math.max(0, math.floor(seconds))
	local days = s // 86400
	local clock = string.format("%02d:%02d:%02d", s % 86400 // 3600, s % 3600 // 60, s % 60)
	if days >= 365 then
		return string.format("%dy %dd %s", days // 365, days % 365, clock)
	end
	return string.format("%dd %s", days, clock)
end

local function heldRockHandle(player)
	local character = player.Character
	local rock = character and character:FindFirstChild("Rock")
	return rock and rock:FindFirstChild("Handle")
end

local function findPrompt(player)
	local handle = heldRockHandle(player)
	return handle and handle:FindFirstChildWhichIsA("ProximityPrompt"), handle
end

local function rowText(player)
	local suffix = heldRockHandle(player) and "" or "  (put away)"
	return string.format("%s  |  %s%s", player.Name, formatAge(ageSeconds(player)), suffix)
end

local function localPlayerReady()
	local character = LocalPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health > 0 and character:FindFirstChild("HumanoidRootPart") ~= nil
end

local function waitUntil(seconds, condition)
	local deadline = os.clock() + seconds
	while running() and os.clock() < deadline do
		if condition() then return true end
		task.wait()
	end
	return condition()
end

local function holdCamera()
	local camera = workspace.CurrentCamera
	local cameraFrame, cameraFocus = camera.CFrame, camera.Focus
	pcall(function() RunService:UnbindFromRenderStep(CAMERA_BIND_NAME) end)
	RunService:BindToRenderStep(CAMERA_BIND_NAME, Enum.RenderPriority.Camera.Value + 1, function()
		camera.CFrame = cameraFrame
		camera.Focus = cameraFocus
	end)
	return function()
		pcall(function() RunService:UnbindFromRenderStep(CAMERA_BIND_NAME) end)
	end
end

local function leaveSeat()
	local character = LocalPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid then return false end
	if humanoid.SeatPart then
		humanoid.Sit = false
		task.wait(0.2)
	end
	return humanoid.SeatPart == nil
end

local function lockToCenter(target)
	local character = LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid or humanoid.Health <= 0 or humanoid.SeatPart then return nil end

	local home = root.CFrame
	local originalCollision = {}

	local function stopMotion()
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
	end

	local function snap()
		if not root.Parent or not target:IsDescendantOf(workspace) then return end
		if humanoid.Health <= 0 or humanoid.SeatPart then return end
		root.CFrame = CFrame.new(target.Position) * home.Rotation
		stopMotion()
	end

	local function disableCollision()
		for _, part in character:GetDescendants() do
			if part:IsA("BasePart") and part.CanCollide then
				originalCollision[part] = true
				part.CanCollide = false
			end
		end
	end

	disableCollision()
	snap()

	local beforePhysics = RunService.Stepped:Connect(function()
		disableCollision()
		snap()
	end)
	local afterPhysics = RunService.Heartbeat:Connect(snap)

	return function()
		beforePhysics:Disconnect()
		afterPhysics:Disconnect()
		if root.Parent and humanoid.Health > 0 and not humanoid.SeatPart then
			root.CFrame = home
			stopMotion()
		end
		for part in originalCollision do
			if part.Parent then part.CanCollide = true end
		end
	end
end

-- The server sets Target to the victim's name when it opens the steal prompt.
local function promptOpened(player)
	return LocalPlayer:GetAttribute("Target") == player.Name
end

local function playPings(count, pitch)
	task.spawn(function()
		for _ = 1, count do
			local sound = Instance.new("Sound")
			sound.SoundId = GRAB_SOUND
			sound.Volume = 2
			sound.PlaybackSpeed = pitch
			sound.Parent = SoundService
			sound:Play()
			task.delay(2, function() sound:Destroy() end)
			task.wait(0.3)
		end
	end)
end

local function announceGrab(player, rockAge)
	openPrompt = { player = player, at = os.clock() }
	if farmTargets[player] then farmFinished[player] = true end
	playPings(GRAB_SOUND_REPEATS, 1)
	SN:Notify({
		Title = "Rock grabbed",
		Content = string.format("%s, %s. Confirm or cancel the steal prompt.", player.Name, formatAge(rockAge)),
		Duration = 10,
	})
end

local purchaseConnection
purchaseConnection = MarketplaceService.PromptProductPurchaseFinished:Connect(function(userId, _, bought)
	if not running() then
		purchaseConnection:Disconnect()
	elseif userId == LocalPlayer.UserId then
		openPrompt = nil
		if takeback then takeback.answer = bought and "bought" or "cancelled" end
	end
end)

local function grab(player)
	if busy or not running() then return end
	busy = true
	grabId += 1

	local id = grabId
	local result = "could not fire on " .. player.Name
	local fires = 0
	local automatic = autoEnabled[player] == true
	local prompted = false
	local returnHome, releaseCamera
	local myAge, theirAge = ageSeconds(LocalPlayer), ageSeconds(player)

	local function stealWorked()
		local myNewAge, theirNewAge = ageSeconds(LocalPlayer), ageSeconds(player)
		if theirAge and theirNewAge and theirNewAge < theirAge then return true end
		return myAge ~= nil and myNewAge ~= nil and myNewAge - myAge > AGE_JUMP
	end

	local ok, err = pcall(function()
		if type(fireproximityprompt) ~= "function" then
			result = "this executor has no fireproximityprompt"
			return
		end

		local prompt, target = findPrompt(player)
		if not prompt or not target then
			result = player.Name .. " has their rock put away"
			return
		end
		if not prompt.Enabled then
			result = "that prompt is disabled right now"
			return
		end
		if not leaveSeat() then
			result = "your character cannot move right now"
			return
		end

		setStatus("grabbing from " .. player.Name)
		releaseCamera = holdCamera()
		returnHome = lockToCenter(target)
		if not returnHome then
			result = "your character cannot move right now"
			return
		end

		task.wait(FIRST_FIRE_DELAY)
		while running() and fires < MAX_FIRES do
			if not prompt:IsDescendantOf(workspace) or not prompt.Enabled then break end
			fireproximityprompt(prompt)
			fires += 1
			if automatic then
				prompted = waitUntil(PROMPT_CONFIRM, function() return promptOpened(player) end)
				if prompted then break end
			elseif waitUntil(FIRE_GAP, stealWorked) then
				break
			end
		end
	end)

	if returnHome then
		local returned, returnError = pcall(returnHome)
		if not returned then warn("[Rock Grabber] return: " .. tostring(returnError)) end
		task.wait()
		task.wait()
	end
	if releaseCamera then releaseCamera() end
	if prompted then announceGrab(player, theirAge) end
	busy = false

	if not ok then
		warn("[Rock Grabber] " .. tostring(err))
		setStatus("error, see console")
	elseif fires == 0 then
		setStatus(result)
	elseif prompted then
		setStatus("steal prompt open for " .. player.Name)
	elseif stealWorked() then
		setStatus(string.format("grabbed from %s (fires: %d)", player.Name, fires))
	else
		setStatus("fired on " .. player.Name .. ", waiting for the server")
		task.spawn(function()
			local worked = waitUntil(LATE_CONFIRM_TIME, stealWorked)
			if id ~= grabId then return end
			setStatus(worked and ("grabbed from " .. player.Name .. " (slow server)")
				or ("fired on " .. player.Name .. ", no age change seen"))
		end)
	end
end

local function hideBackpack()
	if StarterGui:GetCoreGuiEnabled(Enum.CoreGuiType.Backpack) then
		environment.RockGrabberHidBackpack = true
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
	end
end

local function restoreBackpack()
	if environment.RockGrabberHidBackpack then
		environment.RockGrabberHidBackpack = nil
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, true)
	end
end

local function stowMyRock()
	local character = LocalPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local rock = character and character:FindFirstChild("Rock")
	if humanoid and rock and rock:IsA("Tool") then humanoid:UnequipTools() end
end

local holdingRock = false -- while Player grab has the rock out, the lock leaves it alone

local LockSection = Tab:CreateSection("My rock")
local LockToggle = LockSection:CreateToggle({
	Name = "Rock lock",
	Description = "Keeps your rock put away",
	Flag = "RockLock",
	Callback = function(on)
		rockLocked = on
		if not on then restoreBackpack() end
	end,
})

local lockConnection
lockConnection = RunService.Heartbeat:Connect(function()
	if not running() then
		lockConnection:Disconnect()
		if rockLocked and environment.RockGrabberRun == runToken then restoreBackpack() end
		return
	end
	if not rockLocked then return end
	hideBackpack()
	if not holdingRock then stowMyRock() end
end)

local teleporting = false
local hopQueued = false

LocalPlayer.OnTeleport:Connect(function(state)
	teleporting = state ~= Enum.TeleportState.Failed
end)

local function readHopState()
	local ok, state = pcall(function()
		return isfile(HOP_FILE) and HttpService:JSONDecode(readfile(HOP_FILE)) or nil
	end)
	state = ok and type(state) == "table" and state or {}
	return {
		resumeAt = tonumber(state.resumeAt) or 0,
		visited = type(state.visited) == "table" and state.visited or {},
	}
end

local hopState = readHopState()
local resumeFarm = os.time() - hopState.resumeAt < RESUME_WINDOW

local function saveHopState(resumeAt)
	hopState.resumeAt = resumeAt
	writefile(HOP_FILE, HttpService:JSONEncode(hopState))
end

if resumeFarm then pcall(saveHopState, 0) end

-- The queued code checks the file itself, so turning auto farm off also cancels an already queued resume.
local function queueResume()
	if hopQueued then return end
	queue_on_teleport(string.format([[
local ok, state = pcall(function()
	return game:GetService("HttpService"):JSONDecode(readfile(%q))
end)
if ok and os.time() - (tonumber(state.resumeAt) or 0) < %d then
	getgenv().RockGrabberSource = %q
	loadstring(game:HttpGet(%q))()
end
]], HOP_FILE, RESUME_WINDOW, sourceUrl, sourceUrl))
	hopQueued = true
end

local function fetchServers()
	local url = string.format(
		"https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Desc&excludeFullGames=true&limit=100",
		game.PlaceId
	)
	local page = HttpService:JSONDecode(game:HttpGet(url))
	assert(type(page.data) == "table", "no server list in the reply")
	return page.data
end

local function pickServer(servers)
	local best, bestVisited
	for _, server in servers do
		local playing, maxPlayers = tonumber(server.playing) or 0, tonumber(server.maxPlayers) or 0
		if server.id and server.id ~= game.JobId and playing > 0 and playing < maxPlayers then
			local visitedAt = tonumber(hopState.visited[server.id]) or 0
			if not best or visitedAt < bestVisited or (visitedAt == bestVisited and playing > best.playing) then
				best, bestVisited = server, visitedAt
			end
		end
	end
	return best
end

local function pruneVisited(servers)
	local listed = {}
	for _, server in servers do
		if server.id then listed[server.id] = hopState.visited[server.id] end
	end
	hopState.visited = listed
end

local function releaseTarget(player)
	local target = farmTargets[player]
	farmTargets[player] = nil
	if not target or not target.switchedOn then return end
	autoEnabled[player] = nil
	autoDone[player] = nil
	local row = rows[player]
	if row then row.toggle:Set(false, true) end
end

local FarmTab = Window:CreateTab({ Name = "Auto farm", Icon = "bot" })
local FarmSection = FarmTab:CreateSection("Auto farm")
local MinimumAge, PullOutTime
local FarmStatus

local function setFarmStatus(text)
	if running() then FarmStatus:SetText("Farm: " .. text) end
end

local function farmWait(seconds, active)
	local deadline = os.clock() + seconds
	while active() and running() and os.clock() < deadline do task.wait(0.1) end
	return active() and running()
end

local function hop(active)
	setFarmStatus("looking for another server")
	local ok, servers = pcall(fetchServers)
	if not ok then
		warn("[Rock Grabber] server list: " .. tostring(servers))
		setFarmStatus("server list failed, trying again in 10s")
		farmWait(10, active)
		return
	end
	if not active() or not running() then return end

	pruneVisited(servers)
	local server = pickServer(servers)
	if not server then
		setFarmStatus("no other open server, trying again in 15s")
		farmWait(15, active)
		return
	end

	hopState.visited[game.JobId] = os.time()
	hopState.visited[server.id] = os.time()
	saveHopState(os.time())
	queueResume()
	Window:SaveConfig()

	local failure
	local failed = TeleportService.TeleportInitFailed:Connect(function(player, result)
		if player == LocalPlayer then failure = result.Name end
	end)
	setFarmStatus(string.format("hopping to a server with %d players", server.playing))
	local sent, err = pcall(function()
		TeleportService:TeleportToPlaceInstance(game.PlaceId, server.id, LocalPlayer)
	end)
	if not sent then failure = tostring(err) end

	local deadline = os.clock() + TELEPORT_TIMEOUT
	while active() and running() and not failure and os.clock() < deadline do task.wait(0.1) end
	failed:Disconnect()
	if not active() or not running() then return end

	teleporting = false
	warn("[Rock Grabber] hop failed: " .. (failure or "timed out"))
	setFarmStatus("hop failed, trying another server")
	farmWait(5, active)
end

-- Returns how many targets are still worth waiting for, and the most seconds left on any of them.
local function updateTargets()
	local minimum = MinimumAge:Get() * SECONDS_PER_DAY
	local patience = PullOutTime:Get()
	local now = os.clock()

	for player in farmTargets do
		local age = ageSeconds(player)
		if player.Parent ~= Players or farmFinished[player] or not age or age < minimum then releaseTarget(player) end
	end

	local count, longest = 0, 0
	for _, player in Players:GetPlayers() do
		local age = ageSeconds(player)
		if player == LocalPlayer or farmFinished[player] or not age or age < minimum then continue end

		local target = farmTargets[player]
		if not target then
			target = { foundAt = now, triedAt = now, switchedOn = not autoEnabled[player] }
			farmTargets[player] = target
			autoEnabled[player] = true
			local row = rows[player]
			if row then row.toggle:Set(true, true) end
		end

		local left = target.foundAt + patience - now
		if left <= 0 and not busy then
			farmFinished[player] = true
			releaseTarget(player)
			continue
		end
		if autoDone[player] and not busy and now - target.triedAt >= FARM_RETRY then
			target.triedAt = now
			autoDone[player] = nil
		end
		count += 1
		longest = math.max(longest, left)
	end
	return count, longest
end

-- Waits for an answer to the steal prompt. Other targets keep the time they had left.
local function holdForPrompt(active)
	local prompt = openPrompt
	if farmFinished[prompt.player] then releaseTarget(prompt.player) end
	local heldFrom = os.clock()
	while active() and running() and openPrompt == prompt do
		local left = PROMPT_HOLD - (os.clock() - prompt.at)
		if left <= 0 then
			openPrompt = nil
			break
		end
		setFarmStatus(string.format("steal prompt open for %s, %ds to answer", prompt.player.Name, math.ceil(left)))
		task.wait(0.1)
	end
	for _, target in farmTargets do target.foundAt += os.clock() - heldFrom end
end

local function farm(active)
	table.clear(farmFinished)
	local emptySince
	while active() and running() do
		if os.clock() - startedAt < JOIN_SETTLE or not localPlayerReady() then
			setFarmStatus("waiting for the server to load")
		elseif openPrompt then
			emptySince = nil
			holdForPrompt(active)
		else
			local count, left = updateTargets()
			if count > 0 then
				emptySince = nil
				setFarmStatus(string.format("%d matching rock(s), %ds left", count, math.max(0, math.ceil(left))))
			else
				emptySince = emptySince or os.clock()
				setFarmStatus("no matching rocks here, hopping")
				if not busy and os.clock() - emptySince >= HOP_DELAY then hop(active) end
			end
		end
		task.wait(0.25)
	end
end

local FarmToggle = FarmSection:CreateToggle({
	Name = "Auto rock farm",
	Description = "Hops servers until a rock fits",
	Callback = function(on, active)
		if not on then
			for player in farmTargets do releaseTarget(player) end
			if not teleporting then pcall(saveHopState, 0) end
			setFarmStatus("off")
			return
		end
		if type(queue_on_teleport) ~= "function" or type(writefile) ~= "function" then
			setFarmStatus("this executor cannot resume after a hop")
			return
		end
		local ok, err = pcall(farm, active)
		if not ok then
			warn("[Rock Grabber] farm: " .. tostring(err))
			setFarmStatus("error, see console")
		end
	end,
})
MinimumAge = FarmSection:CreateSlider({
	Name = "Minimum rock age",
	Min = 1, Max = 10000, Default = 365, Step = 1, Suffix = " days",
	Flag = "FarmMinimumAge",
})
PullOutTime = FarmSection:CreateSlider({
	Name = "Wait for pull out",
	Min = 5, Max = 300, Default = 30, Step = 5, Suffix = "s",
	Flag = "FarmPullOutTime",
})
FarmStatus = FarmSection:CreateLabel("Farm: off")

local lastRammed = setmetatable({}, { __mode = "k" })

-- Rocks in the hand have no collision, so only a rock on its rope can be hit.
local function leashedRocks(origin)
	local found = {}
	for _, player in Players:GetPlayers() do
		local handle = player ~= LocalPlayer and heldRockHandle(player)
		if handle and handle.CanCollide and handle:FindFirstChildOfClass("RopeConstraint")
			and (handle.Position - origin).Magnitude < FLING_RANGE then
			table.insert(found, handle)
		end
	end
	table.sort(found, function(a, b) return (lastRammed[a] or 0) < (lastRammed[b] or 0) end)
	return found
end

-- The rock is simulated by its owner, so only a collision moves it for everyone. The high speed is set
-- after physics and cleared before the next step: others receive it, but it never launches this character.
local function ramRock(root, humanoid, handle, origin, active)
	local direction = Vector3.new(math.random() * 2 - 1, 0.4 + math.random(), math.random() * 2 - 1).Unit
	local reach = math.min(handle.Size.X, handle.Size.Y, handle.Size.Z) / 2
	local deadline = os.clock() + FLING_VISIT
	local topSpeed = 0
	lastRammed[handle] = os.clock()

	while active() and running() and os.clock() < deadline do
		RunService.Heartbeat:Wait()
		if not handle:IsDescendantOf(workspace) or not root.Parent or humanoid.Health <= 0 then break end
		if not ((handle.Position - origin).Magnitude < FLING_RANGE) then break end
		root.CFrame = CFrame.new(handle.Position - direction * reach)
		root.AssemblyLinearVelocity = direction * FLING_SPEED
		root.AssemblyAngularVelocity = Vector3.zero
		RunService.RenderStepped:Wait()
		root.AssemblyLinearVelocity = Vector3.zero
		RunService.Stepped:Wait()
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
		topSpeed = math.max(topSpeed, handle.AssemblyLinearVelocity.Magnitude)
	end
	return topSpeed >= FLUNG_SPEED
end

local function flingRound(active)
	local character = LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid or humanoid.Health <= 0 or not leaveSeat() then return 0, 0 end

	local home = root.CFrame
	local rocks = leashedRocks(home.Position)
	if #rocks == 0 or busy then return #rocks, 0 end

	busy = true
	local camera = workspace.CurrentCamera
	local viewpoint = Instance.new("Part")
	viewpoint.Anchored = true
	viewpoint.CanCollide = false
	viewpoint.CanQuery = false
	viewpoint.Transparency = 1
	viewpoint.Size = Vector3.new(1, 1, 1)
	viewpoint.CFrame = home + Vector3.new(0, 1.5, 0)
	viewpoint.Parent = workspace
	camera.CameraSubject = viewpoint

	local flung = 0
	local ok, err = pcall(function()
		for index = 1, math.min(#rocks, FLING_ROUND) do
			if not active() or not running() then break end
			if ramRock(root, humanoid, rocks[index], home.Position, active) then flung += 1 end
		end
	end)

	for _ = 1, 3 do
		if root.Parent and humanoid.Health > 0 then
			root.CFrame = home
			root.AssemblyLinearVelocity = Vector3.zero
			root.AssemblyAngularVelocity = Vector3.zero
		end
		RunService.Heartbeat:Wait()
	end
	local currentCharacter = LocalPlayer.Character
	camera.CameraSubject = currentCharacter and currentCharacter:FindFirstChildOfClass("Humanoid") or humanoid
	viewpoint:Destroy()
	busy = false
	if not ok then error(err, 0) end
	return #rocks, flung
end

local FunTab = Window:CreateTab({ Name = "Fun", Icon = "wind" })
local FunSection = FunTab:CreateSection("Fling")
local FlingStatus

local function setFlingStatus(text)
	if running() then FlingStatus:SetText("Fling: " .. text) end
end

local FlingToggle = FunSection:CreateToggle({
	Name = "Fling rocks",
	Description = "Launches every rock on a leash",
	Callback = function(on, active)
		if not on then
			setFlingStatus("off")
			return
		end
		local total = 0
		while active() and running() do
			local ok, rocks, flung = pcall(flingRound, active)
			if not ok then
				warn("[Rock Grabber] fling: " .. tostring(rocks))
				setFlingStatus("error, see console")
				return
			end
			if not active() then return end
			total += flung
			setFlingStatus(rocks == 0 and "no leashed rocks here"
				or string.format("%d leashed rock(s), %d launches", rocks, total))
			task.wait(FLING_REST)
		end
	end,
})
FlingStatus = FunSection:CreateLabel("Fling: off")

local BringSection = FunTab:CreateSection("Player grab")
local BringStatus
local bringRun = 0
local liftRun = 0
local LiftHeight, LaunchPower

local function setBringStatus(text)
	if running() then BringStatus:SetText("Player grab: " .. text) end
end

local function myLeashedRock()
	local handle = heldRockHandle(LocalPlayer)
	local rope = handle and handle:FindFirstChildOfClass("RopeConstraint")
	if rope then return handle, rope end
	return nil, nil
end

local function rootOf(player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return humanoid and humanoid.Health > 0 and character:FindFirstChild("HumanoidRootPart") or nil
end

local function flat(vector)
	return Vector3.new(vector.X, 0, vector.Z)
end

-- The leashed rock is solid and can be far bigger than you, so on its own it throws you off the map.
-- These changes only exist here: other players still see a solid rock on a normal rope.
-- The rope has to stay enabled, because the rock's movement does not reach other players without it.
local softened -- { handle, rope, ropeLength, parts } while the rock is being held
local rockConnections = {}
local rockGoal -- { cframe, velocity } while a player is being pushed

local function softenRock()
	if not (running() and holdingRock) then return end
	local handle, rope = myLeashedRock()
	if not handle then return end
	if not softened or softened.handle ~= handle or softened.rope ~= rope then
		softened = { handle = handle, rope = rope, ropeLength = rope.Length, parts = {} }
	end
	for _, part in handle.Parent:GetDescendants() do
		if part:IsA("BasePart") and part.CanCollide then
			softened.parts[part] = true
			part.CanCollide = false
		end
	end
	if rope.Length ~= LONG_ROPE then rope.Length = LONG_ROPE end
end

-- Only call this once the rock is out of the world: turning solid next to people throws them.
local function restoreRock()
	local held = softened
	softened = nil
	if not held or not held.rope:IsDescendantOf(held.handle) then return end
	held.rope.Length = held.ropeLength
	for part in held.parts do part.CanCollide = true end
end

local function holdRock()
	if not softened then return end
	local handle = softened.handle
	if not handle:IsDescendantOf(workspace) then
		restoreRock()
		return
	end
	if not softened.rope:IsDescendantOf(handle) then
		softened = nil
		return
	end
	if not (running() and holdingRock) then
		stowMyRock()
		if not handle:IsDescendantOf(workspace) then restoreRock() end
		return
	end

	local myRoot = rootOf(LocalPlayer)
	local assembly = handle.AssemblyRootPart
	-- Fresh out of the backpack it is welded to your hand for a moment, and moving it would move you.
	if assembly and myRoot and assembly == myRoot.AssemblyRootPart then return end
	if rockGoal then
		handle.CFrame = rockGoal.cframe
		handle.AssemblyLinearVelocity = rockGoal.velocity
	elseif myRoot then
		handle.CFrame = CFrame.new(myRoot.Position + Vector3.new(0, handle.Size.Y / 2 + OVERHEAD_GAP, 0))
		handle.AssemblyLinearVelocity = Vector3.zero
	end
	handle.AssemblyAngularVelocity = Vector3.zero
end

local function standingHeight(position)
	local ignored = {}
	for _, player in Players:GetPlayers() do
		if player.Character then table.insert(ignored, player.Character) end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignored
	local hit = workspace:Raycast(position, Vector3.new(0, -100, 0), params)
	return hit and hit.Position.Y + 3
end

-- Places the rock behind the player and moves its front edge towards you at a steady speed.
local function pushToMe(player, handle, stillWanted)
	local radius = math.max(handle.Size.X, handle.Size.Z) / 2
	local deadline
	local front -- studs left between the rock's front edge and you
	local last = os.clock()
	local standing
	local trail = {} -- { time, front } of the last BRING_PATIENCE seconds

	while stillWanted() and not (deadline and os.clock() > deadline) do
		local myRoot, theirRoot = rootOf(LocalPlayer), rootOf(player)
		if not myRoot or not theirRoot or not handle:IsDescendantOf(workspace) then
			local complete = waitUntil(1, function()
				return rootOf(LocalPlayer) and rootOf(player) and handle:IsDescendantOf(workspace)
			end)
			if not complete then
				if not handle:IsDescendantOf(workspace) then return false, "your rock was put away" end
				return false, rootOf(player) and "you died" or player.Name .. " died or left"
			end
			last = os.clock()
			continue
		end
		local offset = flat(theirRoot.Position - myRoot.Position)
		local distance = offset.Magnitude
		local velocity = flat(theirRoot.AssemblyLinearVelocity)
		if distance <= BRING_DISTANCE and velocity.Magnitude <= BRING_SETTLED then return true end
		if not (distance < BRING_RANGE) then return false, player.Name .. " is too far away" end

		local now = os.clock()
		deadline = deadline or now + BRING_TIMEOUT + 2 * distance / BRING_SPEED
		local away = distance > 0.1 and offset.Unit or Vector3.xAxis
		while trail[2] and now - trail[2].time >= BRING_PATIENCE do table.remove(trail, 1) end
		local leftBehind = trail[1] and now - trail[1].time >= BRING_PATIENCE and distance > trail[1].front + BRING_SLIP
		-- Someone held up by a house would end up inside the rock and get squeezed through the floor.
		local approach = math.clamp(-velocity:Dot(away), 0, BRING_SPEED)
		local limit = distance - BRING_OVERLAP - approach * BRING_LEAD
		local overrun = front and front < limit - BRING_OVERLAP
		if not front or leftBehind or overrun or distance < front - BRING_SLIP then
			front = distance + 6
			table.clear(trail)
		end
		local speed = math.clamp(front * 1.5, BRING_ARRIVAL_SPEED, BRING_SPEED)
		front = math.max(front - speed * (now - last), math.min(front, limit), BRING_DISTANCE - 8)
		table.insert(trail, { time = now, front = front })
		last = now

		-- Aims at where they will be once they see the rock, or its round side rolls them off course.
		local sideways = velocity - away * velocity:Dot(away)
		if distance > BRING_DISTANCE then away = (offset + sideways * BRING_DELAY).Unit end
		standing = standingHeight(theirRoot.Position) or standing or theirRoot.Position.Y
		local center = myRoot.Position + away * (front + radius)
		rockGoal = {
			cframe = CFrame.new(center.X, math.min(theirRoot.Position.Y, standing) - BRING_UNDERCUT, center.Z),
			velocity = away * -speed,
		}
		RunService.Heartbeat:Wait()
	end
	return false, stillWanted() and player.Name .. " got stuck on the way" or "stopped"
end

-- The game listens for these clicks on the server, so the click itself has to be sent there.
local function pressRockButton(name)
	local gui = LocalPlayer.PlayerGui:FindFirstChild("Rock Customization")
	local frame = gui and gui:FindFirstChild("Play_Frame")
	if not frame or type(replicatesignal) ~= "function" then return false end
	for _, label in frame:GetDescendants() do
		if label:IsA("TextLabel") and label.Text == name and label.Parent:IsA("GuiButton") then
			replicatesignal(label.Parent.MouseButton1Click)
			return true
		end
	end
	return false
end

-- Returns the rock's handle once it hangs overhead on its leash, or nil and the reason.
-- The last value tells whether the rock was switched from CARRY to WALK.
local function takeOutRock()
	local character = LocalPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not rootOf(LocalPlayer) then return nil, "wait until you have respawned", false end

	if not heldRockHandle(LocalPlayer) then
		local rock = LocalPlayer.Backpack:FindFirstChild("Rock")
		if not rock or not rock:IsA("Tool") then return nil, "you have no rock to use", false end
		humanoid:EquipTool(rock)
		if not waitUntil(2, function() return heldRockHandle(LocalPlayer) ~= nil end) then
			return nil, "could not pull your rock out", false
		end
	end

	local pressedWalk = false
	if not myLeashedRock() then
		pressedWalk = pressRockButton("WALK")
		if not pressedWalk then return nil, "could not press WALK", false end
		if not waitUntil(3, function() return myLeashedRock() ~= nil end) then
			return nil, "the leash did not come out, try again", true
		end
	end

	local handle = myLeashedRock()
	local ready = waitUntil(3, function()
		local myRoot = rootOf(LocalPlayer)
		local assembly = handle.AssemblyRootPart
		local inHand = assembly and myRoot and assembly == myRoot.AssemblyRootPart
		local controlled = type(isnetworkowner) ~= "function" or isnetworkowner(handle)
		return softened ~= nil and softened.handle == handle and controlled and not inHand
	end)
	if not ready then return nil, "the server controls your rock right now, try again", pressedWalk end
	task.wait(OVERHEAD_PAUSE)
	return handle, nil, pressedWalk
end

local function putRockAway(pressedWalk)
	-- Left on WALK, the rock would be solid and throw you the next time you pull it out yourself.
	if pressedWalk and heldRockHandle(LocalPlayer) and pressRockButton("CARRY") then
		waitUntil(2, function() return myLeashedRock() == nil end)
	end
	-- CARRY also makes the server hand you the rock, sometimes just after it was put away.
	local awaySince
	local stayedAway = waitUntil(4, function()
		if heldRockHandle(LocalPlayer) then
			awaySince = nil
			stowMyRock()
		else
			awaySince = awaySince or os.clock()
		end
		return awaySince ~= nil and os.clock() - awaySince >= STOW_SETTLE
	end)
	stowMyRock()
	holdingRock = false
	return stayedAway
end

local function bringPlayers(targets)
	bringRun += 1
	liftRun += 1
	local run = bringRun
	local function stillWanted() return running() and bringRun == run end

	if not waitUntil(5, function() return not busy end) then
		setBringStatus("busy with a rock, try again")
		return
	end
	if not stillWanted() then return end

	busy = true
	holdingRock = true
	local brought, tried = 0, 0
	local problem, failure
	local pressedWalk = false
	setBringStatus("taking your rock out")
	local ok, err = pcall(function()
		local handle
		handle, problem, pressedWalk = takeOutRock()
		if not handle then return end
		for _, player in targets do
			if not stillWanted() or not handle:IsDescendantOf(workspace) then break end
			if player.Parent == Players and player ~= LocalPlayer and rootOf(player) then
				tried += 1
				setBringStatus("bringing " .. player.Name)
				local arrived, reason = pushToMe(player, handle, stillWanted)
				if arrived then brought += 1 else failure = reason end
				rockGoal = nil
			end
		end
	end)
	rockGoal = nil
	local putAway, stayedAway = pcall(putRockAway, pressedWalk)
	holdingRock = false
	busy = false
	if not ok or not putAway then
		warn("[Rock Grabber] player grab: " .. tostring(ok and stayedAway or err))
		setBringStatus("error, see console")
	elseif not stayedAway then
		setBringStatus("YOUR ROCK IS STILL OUT, put it away")
	elseif problem then
		setBringStatus(problem)
	else
		setBringStatus(string.format("brought %d of %d", brought, tried) .. (failure and ", " .. failure or ""))
	end
end

local function everyoneByDistance()
	local myRoot = rootOf(LocalPlayer)
	local found, distances = {}, {}
	for _, player in Players:GetPlayers() do
		local root = player ~= LocalPlayer and rootOf(player)
		if myRoot and root then
			distances[player] = (root.Position - myRoot.Position).Magnitude
			table.insert(found, player)
		end
	end
	table.sort(found, function(a, b) return distances[a] < distances[b] end)
	return found
end

table.insert(rockConnections, RunService.Stepped:Connect(softenRock))
table.insert(rockConnections, RunService.Heartbeat:Connect(function()
	holdRock()
	if not running() and not softened then
		for _, connection in rockConnections do connection:Disconnect() end
	end
end))

local BringTarget = BringSection:CreateDropdown({ Name = "Player", Players = true })
BringSection:CreateButton({
	Name = "Grab player",
	Callback = function()
		local player = BringTarget:Get()
		if player then bringPlayers({ player }) else setBringStatus("pick a player first") end
	end,
})
BringSection:CreateButton({ Name = "Grab everyone", Callback = function() bringPlayers(everyoneByDistance()) end })
BringSection:CreateButton({ Name = "Stop", Callback = function() bringRun += 1 end })
BringStatus = BringSection:CreateLabel("Player grab: takes your rock out, then puts it away")

local PlayerFlingSection = FunTab:CreateSection("Player fling")
local PlayerFlingStatus
local playerFlingRun = 0

local function setPlayerFlingStatus(text)
	if running() then PlayerFlingStatus:SetText("Player fling: " .. text) end
end

-- Other players' games throw them off a spinning body. The spin is set after each physics step and
-- removed before the next, so it is sent out but never moves your own character.
local function spinInto(player, myRoot, rotation, stillWanted)
	local theirRoot = rootOf(player)
	local start = theirRoot.Position
	local startedFling = os.clock()
	local flyingSince

	local function place()
		if not myRoot.Parent then return end
		if flyingSince or not theirRoot.Parent then
			myRoot.AssemblyLinearVelocity = Vector3.zero
			return
		end
		local lead = SPIN_LEAD * (0.5 + 0.5 * math.sin((os.clock() - startedFling) * 12))
		myRoot.CFrame = CFrame.new(theirRoot.Position + theirRoot.AssemblyLinearVelocity * lead) * rotation
		myRoot.AssemblyLinearVelocity = Vector3.zero
	end

	local beforePhysics = RunService.Stepped:Connect(function()
		place()
		myRoot.AssemblyAngularVelocity = Vector3.zero
	end)
	local afterPhysics = RunService.Heartbeat:Connect(function()
		place()
		myRoot.AssemblyAngularVelocity = Vector3.new(0, SPIN_SPEED, 0)
	end)

	local flung = false
	while stillWanted() and rootOf(LocalPlayer) == myRoot and os.clock() - startedFling < SPIN_TIMEOUT do
		if theirRoot:IsGrounded() then break end
		if rootOf(player) ~= theirRoot then
			flung = player.Parent == Players
			break
		end
		if (theirRoot.Position - start).Magnitude > SPIN_FLUNG_DISTANCE then
			flung = true
			break
		end
		if theirRoot.AssemblyLinearVelocity.Magnitude > SPIN_FLUNG_SPEED then
			flyingSince = flyingSince or os.clock()
			if os.clock() - flyingSince >= SPIN_CONFIRM then
				flung = true
				break
			end
		else
			flyingSince = nil
		end
		task.wait()
	end
	beforePhysics:Disconnect()
	afterPhysics:Disconnect()
	if myRoot.Parent then myRoot.AssemblyAngularVelocity = Vector3.zero end
	return flung
end

local function returnHome(myRoot, home)
	local returned = os.clock()
	while home and rootOf(LocalPlayer) == myRoot and os.clock() - returned < SPIN_RETURN do
		myRoot.CFrame = home
		myRoot.AssemblyLinearVelocity = Vector3.zero
		myRoot.AssemblyAngularVelocity = Vector3.zero
		RunService.Heartbeat:Wait()
	end
end

local function flingPlayers(targets)
	playerFlingRun += 1
	liftRun += 1
	local run = playerFlingRun
	local function stillWanted() return running() and playerFlingRun == run end

	if not waitUntil(5, function() return not busy end) then
		setPlayerFlingStatus("busy with a rock, try again")
		return
	end
	if not stillWanted() then return end

	busy = true
	local flung, tried = 0, 0
	local problem, myRoot, home, releaseCamera, myHumanoid
	local ok, err = pcall(function()
		if not leaveSeat() or not rootOf(LocalPlayer) then
			problem = "your character cannot move right now"
			return
		end
		stowMyRock()
		myRoot = rootOf(LocalPlayer)
		home = myRoot.CFrame
		releaseCamera = holdCamera()
		-- Touching a chair next to someone would sit you down and fix you to the map.
		myHumanoid = LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
		myHumanoid:SetStateEnabled(Enum.HumanoidStateType.Seated, false)
		for _, player in targets do
			if not stillWanted() then break end
			if rootOf(LocalPlayer) ~= myRoot then
				problem = "you died"
				break
			end
			if player.Parent == Players and player ~= LocalPlayer and rootOf(player) then
				tried += 1
				-- A chair that is part of the map holds them in place.
				if rootOf(player):IsGrounded() then
					problem = player.Name .. " is sitting and cannot be flung"
					continue
				end
				setPlayerFlingStatus("flinging " .. player.Name)
				if spinInto(player, myRoot, home.Rotation, stillWanted) then flung += 1 end
			end
		end
	end)

	local homeOk, homeError = pcall(returnHome, myRoot, home)
	if myHumanoid then myHumanoid:SetStateEnabled(Enum.HumanoidStateType.Seated, true) end
	if releaseCamera then releaseCamera() end
	busy = false
	if not ok or not homeOk then
		warn("[Rock Grabber] player fling: " .. tostring(ok and homeError or err))
		setPlayerFlingStatus("error, see console")
	else
		setPlayerFlingStatus(string.format("flung %d of %d", flung, tried) .. (problem and ", " .. problem or ""))
	end
end

local PlayerFlingTarget = PlayerFlingSection:CreateDropdown({ Name = "Player to fling", Players = true })
PlayerFlingSection:CreateButton({
	Name = "Fling player",
	Callback = function()
		local player = PlayerFlingTarget:Get()
		if player then flingPlayers({ player }) else setPlayerFlingStatus("pick a player first") end
	end,
})
PlayerFlingSection:CreateButton({ Name = "Fling all", Callback = function() flingPlayers(everyoneByDistance()) end })
PlayerFlingSection:CreateButton({ Name = "Stop flinging", Callback = function() playerFlingRun += 1 end })
PlayerFlingStatus = PlayerFlingSection:CreateLabel("Player fling: flings with your character, then returns you")

local LiftSection = FunTab:CreateSection("Player lift")
local LiftStatus

local function setLiftStatus(text)
	if running() then LiftStatus:SetText("Player lift: " .. text) end
end

local LIFT_KEYS = {
	{ Enum.KeyCode.W, "LookVector", 1 },
	{ Enum.KeyCode.S, "LookVector", -1 },
	{ Enum.KeyCode.D, "RightVector", 1 },
	{ Enum.KeyCode.A, "RightVector", -1 },
}

local function steeringVelocity()
	if UserInputService:GetFocusedTextBox() then return Vector3.zero end
	local view = workspace.CurrentCamera.CFrame
	local direction = Vector3.zero
	for _, key in LIFT_KEYS do
		if UserInputService:IsKeyDown(key[1]) then direction += flat(view[key[2]]) * key[3] end
	end
	if direction.Magnitude > 0.01 then direction = direction.Unit end
	if UserInputService:IsKeyDown(Enum.KeyCode.Space) then direction += Vector3.new(0, 1, 0) end
	if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then direction -= Vector3.new(0, 1, 0) end
	return direction * CONTROL_SPEED
end

-- While PhysicsRepRootPart is set, the position you send out counts as an offset from that part, so for
-- everyone else you stay exactly at that spot of the player, however fast they move and whatever the ping.
local function lockTo(myRoot, theirRoot)
	sethiddenproperty(myRoot, "PhysicsRepRootPart", theirRoot)
end

local liftDelay = LIFT_DELAY

local LIFT_MODES = {
	elevator = function(ride)
		local height = ride.startHeight + LiftHeight:Get()
		ride:fly(height)
		return math.abs(height - ride.theirHeight) < 6 and "holding" or "lifting"
	end,
	control = function(ride, dt)
		local steer = steeringVelocity()
		ride.height = ride.height or ride.startHeight + CONTROL_CLEARANCE
		-- Going down, the wanted height does not run far ahead of them.
		if steer.Y > 0 or ride.height > ride.theirHeight - 60 then ride.height += steer.Y * dt end
		ride:fly(ride.height, flat(steer))
		return "WASD, Space and Ctrl move"
	end,
	launch = function(ride)
		if ride.thrown and ride.theirHeight - ride.startHeight > LAUNCHED_HEIGHT and ride.now - (ride.kickedAt or ride.startedAt) > liftDelay then
			return nil, "launched"
		end
		if ride.now - ride.startedAt > LAUNCH_TIMEOUT then return nil, "could not launch" end
		ride.thrown = ride.thrown or ride:launch()
		if ride.thrown and ride:onGround() and ride.now - (ride.kickedAt or ride.startedAt) > liftDelay + 0.2 then
			ride.thrown = false -- it did not reach them
			ride:startOver()
		end
		return "launching"
	end,
	superJump = function(ride)
		if ride.jumpedAt and not ride.thrown then
			ride.thrown = ride:launch()
			return "super jump for"
		end
		ride:beside(SWEEPS.launch)
		if not ride.jumpedAt and ride.theirSpeed.Y > JUMP_SPEED then
			ride.jumpedAt = ride.now
			ride:startOver()
		elseif ride.jumpedAt and ride.now - ride.jumpedAt > 2 and math.abs(ride.theirSpeed.Y) < 2 then
			ride.jumpedAt, ride.thrown = nil, nil
		end
		return "super jump for"
	end,
	infiniteJump = function(ride)
		ride:airFloor()
		return "can jump in the air:"
	end,
	noJump = function(ride)
		ride:at(LID_OFFSET)
		return "no jumping for"
	end,
}

-- How high they stand, even if they are in the middle of a jump.
local function standingHeight(root)
	local characters = {}
	for _, player in Players:GetPlayers() do
		if player.Character then table.insert(characters, player.Character) end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = characters
	local floor = workspace:Raycast(root.Position, Vector3.new(0, -30, 0), params)
	return floor and math.min(root.Position.Y, floor.Position.Y + 3) or root.Position.Y
end

local function carryPlayer(player, myRoot, mode, stillWanted)
	local theirRoot = rootOf(player)
	local theirHumanoid = player.Character:FindFirstChildOfClass("Humanoid")
	local ride = { startHeight = standingHeight(theirRoot), startedAt = os.clock() }
	local offset, push = CFrame.new(0, -20, 0), Vector3.zero
	local side = 1
	-- Where they are right now, which you only see liftDelay later. It is calculated from your kicks and
	-- slowly corrected by what you see; history is what it was, to compare like with like.
	local height, speed, history = theirRoot.Position.Y, Vector3.zero, {}
	local learned, misses = 0, {}
	local backwards = Vector3.new(0, 0, 1)
	local finished, lastText, failure

	local function place(height, sideways)
		offset = CFrame.new(sideways or 0, height, 0) * CFrame.Angles(-math.pi / 2, 0, 0)
	end

	function ride:at(height)
		place(height)
		push = Vector3.zero
	end

	function ride:away()
		self:at(-20)
	end

	-- Beside them, touching nothing. Changing sides is what kicks.
	function ride:beside(sweep)
		self.sweep = sweep
		local stopped = sweep.stop and self.kickedAt and self.now - self.kickedAt < sweep.stop
		place(sweep.height, stopped and 0 or side * sweep.reach)
	end

	function ride:onGround() return self.theirHeight < self.startHeight + 2 and math.abs(self.theirSpeed.Y) < 10 end

	-- Every third kick is one for the ground as long as you see them on it: you see them leave it late.
	function ride:liftOffOr(sweep)
		if not self:onGround() then return sweep end
		self.groundKicks = (self.groundKicks or 0) + 1
		return self.groundKicks % 3 == 1 and SWEEPS.liftOff or sweep
	end

	function ride:canKick() return self.now - (self.kickedAt or 0) >= self.sweep.rest end

	function ride:kick(sweep, wanted)
		side = -side
		self.kickedAt = self.now
		self:beside(sweep)
		self.gained = Vector3.new(0, sweep.speed, 0) + self:pushSideways(wanted)
	end

	-- Without somewhere to steer them to there is no correction: it would arrive late, often after they
	-- have already turned, and the air slows them down anyway.
	function ride:pushSideways(wanted)
		local change = Vector3.zero
		if wanted then
			change = (wanted - flat(ride.nextSpeed)) * SIDE_CAUTION
			local lost = wanted - ride.walk
			if lost.Magnitude > AIR_LOSS then lost = lost.Unit * AIR_LOSS end
			change += lost
			if change.Magnitude > MOST_SIDE_KICK then change = change.Unit * MOST_SIDE_KICK end
		end
		push = ride.treadmill + theirRoot.CFrame.Rotation:VectorToObjectSpace(change * (1 / (ride.sweep.contact * FLOOR_GRIP)))
		return change
	end

	-- Carries them with short kicks. In between nothing is under them, and there the game itself keeps
	-- them at walking speed, so a step you could not see in time does little.
	function ride:fly(height, wanted)
		local usual = wanted and SWEEPS.steer or SWEEPS.hold
		self:beside(self.sweep or usual)
		if self.now - self.startedAt < LOCK_TIME then return end
		local missing = height - self.theirHeight
		if math.abs(missing) < 20 then
			self.raise = math.clamp((self.raise or 0) + missing * HEIGHT_TRIM * self.dt, -15, 15)
		end
		local climb = math.clamp((height + (self.raise or 0) - self.nextHeight) * 1.2, -SINK_SPEED, ELEVATOR_SPEED)
		local onGround = climb > 0 and self:onGround()
		-- Something threw them: more kicks would only add to it.
		if self.theirHeight > height and self.theirSpeed.Y > THROWN_SPEED then return end
		if self:canKick() and (onGround or self.nextSpeed.Y < climb - usual.speed / 2) then
			local sinking = climb - self.nextSpeed.Y > usual.speed * 1.2
			self:kick((onGround or sinking) and SWEEPS.hold or usual, wanted)
		end
	end

	-- A floor below them that comes and goes, so they can jump from it but not run off on it.
	function ride:airFloor()
		if self.now % (AIR_FLOOR_TIME * 2) < AIR_FLOOR_TIME then
			place(AIR_FLOOR)
			push = self.treadmill
		else
			self:away()
		end
	end

	-- Returns true once they have been kicked to full speed.
	function ride:launch()
		self:beside(self.sweep or SWEEPS.launch)
		if self:canKick() and self.now - self.startedAt >= LOCK_TIME then
			if LaunchPower:Get() - self.nextSpeed.Y < SWEEPS.launch.speed / 2 then return true end
			self:kick(self:liftOffOr(SWEEPS.launch))
		end
		return false
	end

	local function hold()
		if not myRoot.Parent or not theirRoot.Parent then return end
		myRoot.CFrame = offset
		myRoot.AssemblyLinearVelocity = push
		myRoot.AssemblyAngularVelocity = Vector3.zero
		lockTo(myRoot, theirRoot)
	end

	-- What you would be seeing now if it took this long to reach you.
	local function seenNow(delay)
		local newest
		for _, entry in history do
			if entry.at > ride.now - delay then break end
			newest = entry
		end
		return newest
	end

	-- The delay that explains best what you see wins. It differs from player to player.
	local function measureDelay(dt)
		if ride.theirHeight < ride.startHeight + 3 or not seenNow(LONGEST_DELAY) then return end
		local best
		for delay = SHORTEST_DELAY, LONGEST_DELAY + 0.001, DELAY_STEP do
			local key = math.floor(delay * 100 + 0.5)
			local miss = math.abs(ride.theirSpeed.Y - seenNow(delay).speed.Y)
			misses[key] = (misses[key] or 0) * (1 - dt / DELAY_MEMORY) + miss * dt
			if not best or misses[key] < misses[best] then best = key end
		end
		liftDelay += (best / 100 - liftDelay) * math.min(1, dt * 2)
	end

	local function predict(dt)
		local gained = (ride.gained or Vector3.zero) + Vector3.new(0, (learned - workspace.Gravity) * dt, 0)
		ride.gained = nil
		speed += gained
		local change = ride.walk - flat(speed)
		if change.Magnitude > AIR_BRAKE * dt then change = change.Unit * (AIR_BRAKE * dt) end
		speed += change
		height += speed.Y * dt
		if height < ride.startHeight then
			height = ride.startHeight
			if speed.Y < 0 then speed = flat(speed) end
		end
		table.insert(history, { at = ride.now, height = height, speed = speed })
		while history[2] and history[2].at <= ride.now - LONGEST_DELAY do table.remove(history, 1) end
		measureDelay(dt)
		local past = seenNow(liftDelay)
		if not past then return end
		local wrong = ride.theirSpeed - past.speed
		local speedFix = wrong * math.min(1, TRUST_SPEED * dt)
		local heightFix = (ride.theirHeight - past.height) * math.min(1, TRUST_HEIGHT * dt)
		speed += speedFix
		height += heightFix
		for _, entry in history do
			entry.speed += speedFix
			entry.height += heightFix
		end
		if ride.theirHeight > ride.startHeight + 1 then
			learned = math.clamp(learned + wrong.Y * LEARN_PUSH * dt, -MOST_LEARNED, MOST_LEARNED)
		end
	end

	-- For when they did something themselves, such as a jump.
	function ride:startOver()
		speed = self.theirSpeed - Vector3.new(0, workspace.Gravity * liftDelay, 0)
		height = self.theirHeight + (self.theirSpeed.Y + speed.Y) / 2 * liftDelay
		history = {}
	end

	local function step(dt)
		if finished or not theirRoot.Parent then return end
		local now = os.clock()
		ride.now, ride.dt = now, math.max(dt, 1e-3)
		ride.theirHeight = theirRoot.Position.Y
		ride.theirSpeed = theirRoot.AssemblyLinearVelocity
		ride.walk = flat(theirHumanoid.MoveDirection) * theirHumanoid.WalkSpeed
		-- People face where they walk, except in shift lock. They turn faster than you can see, so the
		-- treadmill starts straight behind them and only slowly follows any other direction.
		local pace = ride.walk.Magnitude
		if pace < 1 then
			backwards = Vector3.new(0, 0, 1)
			ride.treadmill = Vector3.zero
		else
			local seen = theirRoot.CFrame.Rotation:VectorToObjectSpace(ride.walk) * (-1 / pace)
			backwards += (flat(seen) - backwards) * math.min(1, dt / TURN_TIME)
			ride.treadmill = backwards * pace
		end
		predict(ride.dt)
		ride.nextHeight, ride.nextSpeed = height, speed

		local text, last = LIFT_MODES[mode](ride, dt)
		if not text then
			finished = last
		elseif text ~= lastText then
			lastText = text
			setLiftStatus(text .. " " .. player.Name)
		end
	end

	local beforePhysics = RunService.Stepped:Connect(hold)
	local afterPhysics = RunService.Heartbeat:Connect(function(dt)
		local ok, err = pcall(function()
			step(dt)
			hold()
		end)
		if not ok then
			failure = failure or err
			finished = "error"
		end
	end)
	while stillWanted() and not finished and rootOf(LocalPlayer) == myRoot do
		if rootOf(player) ~= theirRoot then
			finished = "lost"
		elseif theirRoot:IsGrounded() then
			finished = "cannot lift a seated player:"
		end
		task.wait()
	end
	beforePhysics:Disconnect()
	afterPhysics:Disconnect()
	if failure then error(failure, 0) end
	return (finished or "let go of") .. " " .. player.Name
end

local latestLift
local function liftPlayer(player, mode)
	liftRun += 1
	local run = liftRun
	latestLift = run
	local function stillWanted() return running() and liftRun == run end
	if not player then
		setLiftStatus("pick a player first")
		return
	end
	if type(sethiddenproperty) ~= "function" then
		setLiftStatus("your executor cannot do this")
		return
	end
	if not waitUntil(5, function() return not busy or not stillWanted() end) then
		setLiftStatus("busy with a rock, try again")
		return
	end
	if not stillWanted() then return end

	busy = true
	local result, myRoot, home, myHumanoid
	local camera = workspace.CurrentCamera
	local ok, err = pcall(function()
		if not leaveSeat() or not rootOf(LocalPlayer) then
			result = "your character cannot move right now"
			return
		end
		if player.Parent ~= Players or not rootOf(player) then
			result = player.Name .. " has no character right now"
			return
		end
		stowMyRock()
		myRoot = rootOf(LocalPlayer)
		home = myRoot.CFrame
		myHumanoid = LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
		myHumanoid:SetStateEnabled(Enum.HumanoidStateType.Seated, false)
		myHumanoid.PlatformStand = true
		camera.CameraSubject = player.Character:FindFirstChildOfClass("Humanoid")
		result = carryPlayer(player, myRoot, mode, stillWanted)
	end)

	if myHumanoid then
		myHumanoid.PlatformStand = false
		camera.CameraSubject = myHumanoid
	end
	local homeOk, homeError = pcall(function()
		if myRoot and myRoot.Parent then lockTo(myRoot, nil) end
		returnHome(myRoot, home)
	end)
	if myHumanoid then myHumanoid:SetStateEnabled(Enum.HumanoidStateType.Seated, true) end
	busy = false
	if not ok or not homeOk then
		warn("[Rock Grabber] player lift: " .. tostring(ok and homeError or err))
		result = "error, see console"
	end
	if latestLift == run then setLiftStatus(result) end
end

local LiftTarget = LiftSection:CreateDropdown({ Name = "Player to lift", Players = true })
for _, button in {
	{ "Elevator", "elevator" },
	{ "Launch up", "launch" },
	{ "Control player", "control" },
	{ "Super jump", "superJump" },
	{ "Infinite jump", "infiniteJump" },
	{ "No jump", "noJump" },
} do
	LiftSection:CreateButton({ Name = button[1], Callback = function() liftPlayer(LiftTarget:Get(), button[2]) end })
end
LiftSection:CreateButton({
	Name = "Let go",
	Callback = function() liftRun += 1 end,
})
LiftHeight = LiftSection:CreateSlider({
	Name = "Elevator height",
	Min = 10, Max = 500, Default = 50, Step = 10, Suffix = " studs",
	Flag = "LiftHeight",
})
LaunchPower = LiftSection:CreateSlider({
	Name = "Launch power",
	Min = 60, Max = 1000, Default = 150, Step = 10, Suffix = " studs/s",
	Flag = "LaunchPower",
})
LiftStatus = LiftSection:CreateLabel("Player lift: locks your character to them")

local AdminTab = Window:CreateTab({ Name = "Protection", Icon = "shield" })
local AdminSection = AdminTab:CreateSection("Admin alert")
local AdminToggle = AdminSection:CreateToggle({
	Name = "Admin alert",
	Description = "Warns when an ADMIN PACK owner is here",
	Default = true,
	Flag = "AdminAlert",
})
local DisconnectToggle = AdminSection:CreateToggle({
	Name = "Disconnect on admin",
	Description = "Leaves the game when one is found",
	Default = true,
	Flag = "AdminDisconnect",
})
local TakebackToggle = AdminSection:CreateToggle({
	Name = "Takeback",
	Description = "Takes your rock back if it is stolen",
	Flag = "Takeback",
})
local TakebackStatus = AdminSection:CreateLabel("Takeback: ready when on")
local AdminStatus = AdminSection:CreateLabel("Admins: checking")
local AdminList = AdminSection:CreateParagraph({ Title = "Details", Content = "Checking players" })
local AdminLogSection = AdminTab:CreateSection("Admin log")
local AdminLogList = AdminLogSection:CreateParagraph({ Title = "Logged players", Content = "Nobody logged yet." })

local adminChecks = {} -- player -> { result = "owner" | "clear" | "private" | nil, nextAt }
local adminWarned = {} -- player -> "confirmed" | "suspected"
local seenSigns = {} -- player -> { sign = true } for this visit
local invisibleSince = {}
local rockTotals = {}
local resets, gains = {}, {}
local stealDecideAt
local announcedSteals = {}
local stealAllNamedAt = -math.huge
local lastYearAll = -math.huge
local wasHolding = {}
local recentPulls = {}
local lastMassPull = -math.huge

local function adminAlert(title, content)
	playPings(ADMIN_SOUND_REPEATS, 0.6)
	warn("[Rock Grabber] " .. title .. ": " .. content)
	SN:Notify({ Title = title, Content = content, Duration = 20 })
end

local disconnected = false
-- Leaving would give up a stolen rock, so a takeback finishes first.
local function disconnect(reason, mayHaveStolenMine)
	if disconnected or not DisconnectToggle:Get() then return end
	disconnected = true
	task.spawn(function()
		if mayHaveStolenMine and TakebackToggle:Get() then task.wait(DISCONNECT_GRACE) end
		while takeback and running() do task.wait(0.2) end
		if running() and DisconnectToggle:Get() then
			LocalPlayer:Kick("[Rock Grabber] " .. reason)
		else
			disconnected = false
		end
	end)
end

local adminLog = {} -- user id -> { name, level, signs, lastSeen }
pcall(function()
	if isfile(ADMIN_LOG_FILE) then
		local saved = HttpService:JSONDecode(readfile(ADMIN_LOG_FILE))
		for id, entry in saved do
			if type(entry) == "table" and type(entry.name) == "string" and type(entry.signs) == "table" then
				adminLog[id] = entry
			end
		end
	end
end)

local function saveAdminLog()
	local ok, err = pcall(function() writefile(ADMIN_LOG_FILE, HttpService:JSONEncode(adminLog)) end)
	if not ok then warn("[Rock Grabber] admin log not saved: " .. tostring(err)) end
end

local function signList(entry)
	local signs = {}
	for sign in entry.signs do table.insert(signs, sign) end
	table.sort(signs)
	return table.concat(signs, ", ")
end

-- Logs the player and sounds the alarm, once per sign and visit.
local function recordSign(player, sign, level, title, content)
	local signs = seenSigns[player] or {}
	seenSigns[player] = signs
	if signs[sign] then return end
	signs[sign] = true

	local id = tostring(player.UserId)
	local entry = adminLog[id] or { signs = {}, level = level }
	entry.name = player.Name
	entry.signs[sign] = true
	entry.lastSeen = os.time()
	if level == "confirmed" then entry.level = level end
	adminLog[id] = entry
	saveAdminLog()

	adminWarned[player] = entry.level
	adminAlert(title, content)
	if entry.level == "confirmed" then disconnect(content, sign == "used STEAL ALL") end
end

local function warnLoggedAdmins()
	for _, player in Players:GetPlayers() do
		local entry = adminLog[tostring(player.UserId)]
		if player == LocalPlayer or not entry or adminWarned[player] then continue end
		adminWarned[player] = entry.level
		adminAlert(
			entry.level == "confirmed" and "LOGGED ADMIN IN SERVER" or "Logged suspect in server",
			string.format("%s. Seen before: %s (%s).", player.Name, signList(entry), os.date("%Y-%m-%d", entry.lastSeen))
		)
		entry.name = player.Name
		entry.lastSeen = os.time()
		saveAdminLog()
		if entry.level == "confirmed" then disconnect(entry.name .. " is a logged admin: " .. signList(entry)) end
	end
end

-- A lookup that says "does not own it" outweighs weak signs such as speed, which items can also cause.
local function clearSuspect(player)
	local id = tostring(player.UserId)
	if adminLog[id] and adminLog[id].level ~= "confirmed" then
		adminLog[id] = nil
		adminWarned[player] = nil
		saveAdminLog()
	end
end

-- UserOwnsGamePassAsync only answers for the local player, so other players go through the inventory API.
-- It answers 403 for a private inventory, which is not the same as "does not own it".
local function lookUpAdmin(player)
	local ok, response = pcall(request, {
		Url = string.format("https://inventory.roblox.com/v1/users/%d/items/GamePass/%d/is-owned", player.UserId, ADMIN_PASS_ID),
		Method = "GET",
	})
	if not ok or type(response) ~= "table" then return nil end
	if response.StatusCode == 403 then return "private" end
	if response.StatusCode ~= 200 then return nil end
	local body = string.lower(tostring(response.Body))
	if string.find(body, "true", 1, true) then return "owner" end
	if string.find(body, "false", 1, true) then return "clear" end
	return nil
end

local function checkNextAdmin()
	for _, player in Players:GetPlayers() do
		local check = adminChecks[player]
		if player == LocalPlayer or (check and os.clock() < check.nextAt) then continue end

		local result = lookUpAdmin(player)
		if player.Parent ~= Players then return end
		adminChecks[player] = {
			result = result or (check and check.result),
			nextAt = os.clock() + (result and ADMIN_RECHECK or ADMIN_RETRY),
		}
		if result == "owner" then
			recordSign(player, "owns ADMIN PACK", "confirmed", "ADMIN IN SERVER",
				player.Name .. " owns the ADMIN PACK and can steal every rock.")
		elseif result == "clear" then
			clearSuspect(player)
		end
		return
	end
end

local function couldBeAdmin(player)
	local check = adminChecks[player]
	return player ~= LocalPlayer and (type(request) ~= "function" or (check ~= nil and check.result == "private"))
end

local function bodyInvisible(character)
	local parts = 0
	for _, part in character:GetChildren() do
		if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
			if part.Transparency < 0.9 then return false end
			parts += 1
		end
	end
	return parts >= 5
end

local function watchPerks()
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not humanoid or not couldBeAdmin(player) then
			invisibleSince[player] = nil
			continue
		end
		if humanoid.WalkSpeed >= StarterPlayer.CharacterWalkSpeed + ADMIN_SPEED_BONUS then
			recordSign(player, "speed boost", "suspected", "Possible admin",
				player.Name .. " has the admin speed boost, or a speed item.")
		end
		if bodyInvisible(character) then
			invisibleSince[player] = invisibleSince[player] or os.clock()
			if os.clock() - invisibleSince[player] >= INVISIBLE_TIME then
				recordSign(player, "went invisible", "suspected", "Possible admin", player.Name .. " went invisible.")
			end
		else
			invisibleSince[player] = nil
		end
	end
end

-- "PULL OUT ALL" and "+1 YEAR ALL" do not show who pressed them, so a name is only logged
-- when one person in the server could have done it.
local function serverWideAction(sign, title, content)
	local suspects, names = {}, {}
	for _, player in Players:GetPlayers() do
		if adminWarned[player] == "confirmed" then
			adminAlert(title, content .. " Likely by " .. player.Name .. ".")
			disconnect(content, sign == "used STEAL ALL")
			return
		end
		if player ~= LocalPlayer and not (adminChecks[player] and adminChecks[player].result == "clear") then
			table.insert(suspects, player)
			table.insert(names, player.Name)
		end
	end
	if #suspects == 1 then
		recordSign(suspects[1], sign, "suspected", title, content .. " Likely by " .. names[1] .. ".")
	else
		adminAlert(title, content .. (#names > 0 and " Could be: " .. table.concat(names, ", ") or ""))
	end
	disconnect(content, sign == "used STEAL ALL") -- whoever pressed it, an admin is here
end

local function dropOld(events, now, window)
	for index = #events, 1, -1 do
		if now - events[index].at > window then table.remove(events, index) end
	end
end

local function nameThief()
	local lost, gained = 0, {}
	for _, event in resets do lost += event.amount end
	for _, event in gains do gained[event.player] = (gained[event.player] or 0) + event.amount end
	local thief, most = nil, lost * 0.5
	for player, amount in gained do
		if amount >= most then thief, most = player, amount end
	end
	return thief
end

local function watchRockTimes()
	local now = os.clock()
	for _, player in Players:GetPlayers() do
		local age = ageSeconds(player)
		if not age then continue end
		-- Stolen time waits in AddValue while the game counts it up, so both belong to the total.
		local add = player:FindFirstChild("AddValue")
		local total = age + (add and add:IsA("NumberValue") and add.Value or 0)
		local before = rockTotals[player]
		rockTotals[player] = total
		if not before then continue end
		if before > 30 and total < 5 then
			table.insert(resets, { at = now, player = player, amount = before })
		elseif total - before > 30 then
			table.insert(gains, { at = now, player = player, amount = total - before })
		end
	end
	dropOld(resets, now, STEAL_ALL_WINDOW)
	dropOld(gains, now, STEAL_ALL_WINDOW)

	if #resets >= STEAL_ALL_MINIMUM and not stealDecideAt then stealDecideAt = now + STEAL_ALL_SETTLE end
	if stealDecideAt and now >= stealDecideAt then
		local thief = nameThief()
		stealDecideAt = nil
		table.clear(resets)
		table.clear(gains)
		if now - stealAllNamedAt < 10 then
			return
		elseif thief == nil then
			serverWideAction("used STEAL ALL", "STEAL ALL used", "Several rocks were reset at once.")
		elseif thief ~= LocalPlayer and thief.Parent == Players then
			recordSign(thief, "used STEAL ALL", "confirmed", "STEAL ALL used", thief.Name .. " just stole several rocks at once.")
		end
	end

	local yearGains = 0
	for _, event in gains do
		if math.abs(event.amount - YEAR) < YEAR * 0.01 then yearGains += 1 end
	end
	if yearGains >= 3 and now - lastYearAll > 15 then
		lastYearAll = now
		serverWideAction("used +1 YEAR ALL", "+1 YEAR ALL used", "Several rocks gained a year at once.")
	end
end

local function watchMassPull()
	local now = os.clock()
	local stowed = 0
	for _, player in Players:GetPlayers() do
		if player == LocalPlayer then continue end
		local holding = heldRockHandle(player) ~= nil
		if holding and wasHolding[player] == false then table.insert(recentPulls, now) end
		if not holding then stowed += 1 end
		wasHolding[player] = holding
	end
	for index = #recentPulls, 1, -1 do
		if now - recentPulls[index] > MASS_PULL_WINDOW then table.remove(recentPulls, index) end
	end
	if #recentPulls >= MASS_PULL_MINIMUM and #recentPulls > stowed and now - lastMassPull > 15 then
		lastMassPull = now
		serverWideAction("used PULL OUT ALL", "PULL OUT ALL used", "Rocks were pulled out all at once.")
	end
end

-- Announcements use display names, which are not unique. Everything logged is the username.
local function playersCalled(name)
	local found = {}
	for _, player in Players:GetPlayers() do
		if player.Name == name then return { player } end
		if player.DisplayName == name then table.insert(found, player) end
	end
	return found
end

local function announcedAction(people, sign, title, content)
	if #people == 1 then
		if people[1] ~= LocalPlayer then
			recordSign(people[1], sign, "confirmed", title, people[1].Name .. " " .. content)
		end
		return
	end
	local names = {}
	for _, player in people do table.insert(names, player.Name) end
	adminAlert(title, "Several players share that display name: " .. table.concat(names, ", "))
	disconnect(title)
end

local function onStealAnnounced(thiefName, victimName)
	if type(thiefName) ~= "string" then return end
	local now = os.clock()
	local people = playersCalled(thiefName)
	if #people == 0 then return end

	dropOld(announcedSteals, now, STEAL_ALL_WINDOW)
	table.insert(announcedSteals, { at = now, thief = thiefName, victim = tostring(victimName) })
	local victims, count = {}, 0
	for _, steal in announcedSteals do
		if steal.thief == thiefName and not victims[steal.victim] then
			victims[steal.victim] = true
			count += 1
		end
	end
	if count >= STEAL_ALL_MINIMUM and now - stealAllNamedAt >= 10 then
		stealAllNamedAt = now
		announcedAction(people, "used STEAL ALL", "STEAL ALL used", "just stole everyone's rocks.")
	end
end

local function setTakebackStatus(text)
	if running() then TakebackStatus:SetText("Takeback: " .. text) end
end

local function setGrabSwitch(player, on)
	autoEnabled[player] = on and true or nil
	autoDone[player] = nil
	local row = rows[player]
	if row then row.toggle:Set(on, true) end
end

local function stopOtherModules()
	FarmToggle:Set(false)
	FlingToggle:Set(false)
	bringRun += 1
	playerFlingRun += 1
	liftRun += 1
	for player in autoEnabled do setGrabSwitch(player, false) end
	local lockWasOn = LockToggle:Get()
	if lockWasOn then LockToggle:Set(false) end
	return lockWasOn
end

local function takebackWanted()
	return running() and TakebackToggle:Get()
end

local function takeBackFromThief(state)
	local triedAt = os.clock()
	while takebackWanted() do
		local thief = state.thief
		if not thief then return "could not tell who took it" end
		if thief.Parent ~= Players then return thief.Name .. " left the server" end
		if state.answer then return state.answer end

		if openPrompt then
			setTakebackStatus("confirm the steal prompt for " .. thief.Name)
		else
			if not autoEnabled[thief] then setGrabSwitch(thief, true) end
			if autoDone[thief] and not busy and os.clock() - triedAt >= FARM_RETRY then
				triedAt = os.clock()
				autoDone[thief] = nil
			end
			setTakebackStatus(heldRockHandle(thief) and "grabbing from " .. thief.Name
				or "waiting for " .. thief.Name .. " to pull the rock out")
		end
		task.wait(0.1)
	end
	return "stopped"
end

local function beginTakeback(thief)
	if takeback then
		takeback.thief = takeback.thief or thief
		return
	end
	if not takebackWanted() or teleporting then return end
	local state = { thief = thief }
	takeback = state
	local lockWasOn = stopOtherModules()

	task.spawn(function()
		local ok, result = pcall(function()
			playPings(5, 1.4)
			SN:Notify({
				Title = "YOUR ROCK WAS STOLEN",
				Content = (thief and "Taken by " .. thief.Name .. ". " or "") .. "Confirm the steal prompt when it opens.",
				Duration = 15,
			})
			setTakebackStatus("your rock was stolen")
			waitUntil(THEFT_CONFIRM, function() return not busy end)
			openPrompt = nil
			state.answer = nil
			return takeBackFromThief(state)
		end)
		if not ok then
			warn("[Rock Grabber] takeback: " .. tostring(result))
			result = "error, see console"
		end
		if state.thief and autoEnabled[state.thief] then setGrabSwitch(state.thief, false) end
		if lockWasOn and running() then LockToggle:Set(true) end
		takeback = nil
		setTakebackStatus(result == "bought" and "done, purchase confirmed" or result)
	end)
end

local function onTheftAnnounced(thiefName, victimName)
	if victimName ~= LocalPlayer.Name and victimName ~= LocalPlayer.DisplayName then return end
	local people = playersCalled(tostring(thiefName))
	local thief = #people == 1 and people[1] or nil
	if thief == LocalPlayer then return end
	-- Someone else can share your display name, so the theft must also show on your side.
	task.spawn(function()
		local mine = waitUntil(THEFT_CONFIRM, function()
			return (ageSeconds(LocalPlayer) or math.huge) < 10
		end)
		if mine then beginTakeback(thief) end
	end)
end

local function saveAnnouncement(text)
	local pattern = string.gsub(text, "%d+", "#")
	local names = {}
	for _, player in Players:GetPlayers() do
		for _, name in { player.Name, player.DisplayName } do
			table.insert(names, (string.gsub(name, "%d+", "#")))
		end
	end
	table.sort(names, function(a, b) return #a > #b end)
	for _, name in names do
		local first, last = string.find(pattern, name, 1, true)
		if first then pattern = string.sub(pattern, 1, first - 1) .. "<player>" .. string.sub(pattern, last + 1) end
	end
	pcall(function()
		local saved = isfile(ANNOUNCEMENT_FILE) and HttpService:JSONDecode(readfile(ANNOUNCEMENT_FILE)) or {}
		if #saved >= ANNOUNCEMENT_LIMIT or table.find(saved, pattern) then return end
		table.insert(saved, pattern)
		writefile(ANNOUNCEMENT_FILE, HttpService:JSONEncode(saved))
	end)
end

-- The player named first in the text, preferring the longest match when names overlap.
local function playersNamedIn(text)
	local bestAt, bestName
	for _, player in Players:GetPlayers() do
		for _, name in { player.Name, player.DisplayName } do
			local at = #name >= 3 and string.find(text, name, 1, true)
			if at and (not bestAt or at < bestAt or (at == bestAt and #name > #bestName)) then
				bestAt, bestName = at, name
			end
		end
	end
	return bestName and playersCalled(bestName) or {}, bestName
end

local function onPopup(text)
	if type(text) ~= "string" then return end
	saveAnnouncement(text)
	local people, name = playersNamedIn(text)
	if #people == 0 then return end

	local first, last = string.find(text, name, 1, true)
	local rest = string.lower(string.sub(text, 1, first - 1) .. " " .. string.sub(text, last + 1))
	local everyone = string.find(rest, "%f[%a]all%f[%A]") or string.find(rest, "every", 1, true)
	if everyone and (string.find(rest, "stole", 1, true) or string.find(rest, "steal", 1, true)) then
		stealAllNamedAt = os.clock()
		announcedAction(people, "used STEAL ALL", "STEAL ALL used", "just stole everyone's rocks.")
	elseif everyone and string.find(rest, "pull", 1, true) then
		lastMassPull = os.clock()
		announcedAction(people, "used PULL OUT ALL", "PULL OUT ALL used", "pulled out everyone's rocks.")
	elseif everyone and string.find(rest, "year", 1, true) then
		lastYearAll = os.clock()
		announcedAction(people, "used +1 YEAR ALL", "+1 YEAR ALL used", "gave everyone a year.")
	elseif string.find(rest, "invisib", 1, true) then
		announcedAction(people, "went invisible", "Admin went invisible", "went invisible.")
	end
end

local function listenToAnnouncements()
	for name, handler in { Publish_Chat_Message = onStealAnnounced, NOTIFICATION = onPopup } do
		local remote = ReplicatedStorage:FindFirstChild(name)
		if not remote then
			warn("[Rock Grabber] announcement remote missing: " .. name)
			continue
		end
		local connection
		connection = remote.OnClientEvent:Connect(function(...)
			if not running() then
				connection:Disconnect()
				return
			end
			if handler == onStealAnnounced and TakebackToggle:Get() then onTheftAnnounced(...) end
			if AdminToggle:Get() then handler(...) end
		end)
	end
end

local function showAdmins()
	local names = { confirmed = {}, suspected = {}, private = {}, pending = {} }
	for _, player in Players:GetPlayers() do
		if player == LocalPlayer then continue end
		local check = adminChecks[player]
		local group = names[check and check.result or "pending"]
		if group then table.insert(group, player.Name) end
		if adminWarned[player] then table.insert(names[adminWarned[player]], player.Name) end
	end
	if #names.confirmed > 0 then
		AdminStatus:SetText("ADMIN HERE: " .. table.concat(names.confirmed, ", "), Color3.fromRGB(255, 70, 70))
	elseif #names.suspected > 0 then
		AdminStatus:SetText("Possible admin: " .. table.concat(names.suspected, ", "), Color3.fromRGB(255, 170, 60))
	else
		AdminStatus:SetText("Admins: none confirmed", nil)
	end
	local lines = {}
	if #names.suspected > 0 then table.insert(lines, "Possible admin: " .. table.concat(names.suspected, ", ")) end
	if #names.private > 0 then table.insert(lines, "Can't check (private inventory): " .. table.concat(names.private, ", ")) end
	if #names.pending > 0 then table.insert(lines, "Still checking: " .. table.concat(names.pending, ", ")) end
	AdminList:SetContent(#lines > 0 and table.concat(lines, "\n") or "Everyone here was checked and is clear.")

	local logged = {}
	for _, entry in adminLog do
		table.insert(logged, string.format("%s%s: %s", entry.name, entry.level == "confirmed" and "" or " (suspect)", signList(entry)))
	end
	table.sort(logged)
	AdminLogList:SetContent(#logged > 0 and table.concat(logged, "\n") or "Nobody logged yet.")
end

local function forgetLeavers()
	for _, tracked in { adminChecks, adminWarned, seenSigns, invisibleSince, rockTotals, wasHolding } do
		for player in tracked do
			if player.Parent ~= Players then
				if tracked == adminWarned and AdminToggle:Get() then
					SN:Notify({ Title = tracked[player] == "confirmed" and "Admin left" or "Suspect left", Content = player.Name .. " left the server.", Duration = 8 })
				end
				tracked[player] = nil
			end
		end
	end
end

local function adminLoop(interval, step)
	task.spawn(function()
		local warned = false
		while running() do
			if AdminToggle:Get() then
				local ok, err = pcall(step)
				if not ok and not warned then
					warned = true
					warn("[Rock Grabber] admin alert: " .. tostring(err))
				end
			end
			task.wait(interval)
		end
	end)
end

AdminLogSection:CreateButton({
	Name = "Clear admin log",
	Callback = function()
		table.clear(adminLog)
		saveAdminLog()
		showAdmins()
	end,
})

local function startAdminAlert()
	listenToAnnouncements()
	if type(request) == "function" then
		adminLoop(0.3, checkNextAdmin)
	else
		warn("[Rock Grabber] no request function, so admin ownership cannot be checked")
	end
	adminLoop(0.2, function()
		watchMassPull()
		watchPerks()
		watchRockTimes()
	end)
	adminLoop(1, function()
		forgetLeavers()
		warnLoggedAdmins()
		showAdmins()
	end)
end

local List = Tab:CreateSection("Players (oldest rock first)")

local function sortedPlayers()
	local sorted, ages = {}, {}
	for _, player in Players:GetPlayers() do
		if player ~= LocalPlayer then
			table.insert(sorted, player)
			ages[player] = ageSeconds(player) or -1
		end
	end
	table.sort(sorted, function(a, b)
		if ages[a] == ages[b] then return a.Name < b.Name end
		return ages[a] > ages[b]
	end)
	return sorted
end

local function rebuild(sorted)
	local oldRows = rows
	rows = {}
	order = sorted
	for _, row in oldRows do
		row.button:Destroy()
		row.toggle:Destroy()
	end
	for _, player in sorted do
		local row = {}
		rows[player] = row
		row.button = List:CreateButton({
			Name = rowText(player),
			Callback = function() grab(player) end,
		})
		row.toggle = List:CreateToggle({
			Name = "Auto grab " .. player.Name,
			Default = autoEnabled[player] == true,
			Callback = function(on)
				if rows[player] ~= row then return end
				autoEnabled[player] = on and true or nil
				if not on then autoDone[player] = nil end
			end,
		})
	end
end

local function orderChanged(sorted)
	if #sorted ~= #order then return true end
	for index, player in sorted do
		if order[index] ~= player then return true end
	end
	return false
end

Tab:CreateSettingsSection()
rebuild(sortedPlayers())

local autoConnection
autoConnection = RunService.Heartbeat:Connect(function()
	if not running() then
		autoConnection:Disconnect()
		return
	end

	if openPrompt and os.clock() - openPrompt.at >= PROMPT_HOLD then openPrompt = nil end

	local ready = localPlayerReady()
	for player in autoEnabled do
		if not heldRockHandle(player) then
			autoDone[player] = nil
			continue
		end
		if busy or openPrompt or not ready or autoDone[player] then continue end

		local prompt = findPrompt(player)
		if not prompt or not prompt.Enabled then continue end

		autoDone[player] = true
		task.spawn(grab, player)
		break
	end
end)

task.spawn(function()
	while running() do
		task.wait(1)
		if not running() then break end
		for player in autoEnabled do
			if player.Parent ~= Players then
				autoEnabled[player] = nil
				autoDone[player] = nil
			end
		end
		local sorted = sortedPlayers()
		if orderChanged(sorted) then
			rebuild(sorted)
		else
			for player, row in rows do row.button:SetText(rowText(player)) end
		end
	end
end)

Window:LoadConfig()
startAdminAlert()
if resumeFarm then FarmToggle:Set(true) end
