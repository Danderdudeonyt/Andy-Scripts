local SN = loadstring(game:HttpGet("https://scriptnow.net/ui/v1.luau"))()

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local LocalPlayer = Players.LocalPlayer

local FIRST_FIRE_DELAY = 0.05 -- seconds on the rock before the first fire
local FIRE_GAP = 0.12 -- seconds between fires
local MAX_FIRES = 5
local LATE_CONFIRM_TIME = 2 -- seconds to keep watching for a slow server update after returning
local AGE_JUMP = 10 -- seconds your own rock must gain at once to count as a steal
local CAMERA_BIND_NAME = "RockGrabberCameraHold"

local environment = type(getgenv) == "function" and getgenv() or _G
local runToken = {}
local stopCount = environment.SNStop
environment.RockGrabberRun = runToken

local busy = false
local alive = true
local grabId = 0
local rows = {}
local order = {}
local autoEnabled = {}
local autoDone = {}

local function running()
	return alive and environment.RockGrabberRun == runToken and environment.SNStop == stopCount
end

local Window = SN:CreateWindow({
	Title = "Rock Grabber",
	Subtitle = "Steal time",
	Size = UDim2.fromOffset(470, 400),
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

local function grab(player)
	if busy or not running() then return end
	busy = true
	grabId += 1

	local id = grabId
	local result = "could not fire on " .. player.Name
	local fires = 0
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
			if waitUntil(FIRE_GAP, stealWorked) then break end
		end
	end)

	if returnHome then
		local returned, returnError = pcall(returnHome)
		if not returned then warn("[Rock Grabber] return: " .. tostring(returnError)) end
		task.wait()
		task.wait()
	end
	if releaseCamera then releaseCamera() end
	busy = false

	if not ok then
		warn("[Rock Grabber] " .. tostring(err))
		setStatus("error, see console")
	elseif fires == 0 then
		setStatus(result)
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

	local ready = localPlayerReady()
	for player in autoEnabled do
		if not heldRockHandle(player) then
			autoDone[player] = nil
			continue
		end
		if busy or not ready or autoDone[player] then continue end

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
