if not game:IsLoaded() then game.Loaded:Wait() end

local SN = loadstring(game:HttpGet("https://scriptnow.net/ui/v1.luau"))()

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local LocalPlayer = Players.LocalPlayer

-- How a player moves while you are locked under their feet, measured in My Pet Rock.
local STANDING_ON_YOU = 3.5 -- studs from your middle to theirs when they stand on you lying flat
local PUSH_PER_STUD = 2300 -- studs per second squared for every stud you overlap their feet
local DROP_TIME = 0.1 -- seconds of a hair-thin gap under their feet, the only way down
local DROP_SPEED = 22 -- studs per second they lose in that time
local FLOOR_GRIP = 90 -- studs per second squared for every stud per second you slide under their feet
local MOST_GRIP = 750 -- studs per second squared
local LIFT_DELAY = 0.5 -- seconds between you pushing and seeing them move, until a lift has measured it
local SHORTEST_DELAY, LONGEST_DELAY = 0.25, 0.8
local SPEED_UP_TIME = 0.07 -- seconds before a push shows as movement
local LOCK_TIME = 0.5 -- seconds until they see you under them, before anything else starts
local TURN_TIME = 0.4 -- seconds to believe they walk in another direction than they face
local MOST_SIDE_PUSH = 300 -- studs per second squared
local ELEVATOR_SPEED = 30 -- studs per second
local LAUNCH_PUSH = 400 -- studs per second squared
local LAUNCH_TIMEOUT = 5 -- seconds
local LAUNCHED_HEIGHT = 15 -- studs
local JUMP_SPEED = 30 -- studs per second up at which they count as jumping
local CONTROL_SPEED = 30
local CONTROL_CLEARANCE = 12 -- studs off the ground to start from
local AIR_FLOOR = -3.8 -- studs; close enough to jump from, too far to stand on
local AIR_FLOOR_TIME = 0.1 -- seconds the mid-air floor is there, and then gone again
local LID_OFFSET = 2.2 -- studs; overlaps their head, which pushes them back down
local RETURN_TIME = 0.3 -- seconds you are held still back at your old spot
local CONNECT_GRACE = 30 -- seconds after starting in which scriptnow may still be connecting

local environment = type(getgenv) == "function" and getgenv() or _G
local runToken = {}
local stopCount = environment.SNStop
local startedAt = os.clock()
environment.WeldHubRun = runToken

local busy = false
local alive = true
local liftRun = 0
local LiftHeight, LaunchPower

-- scriptnow sets SNStop when it connects, which can be after this script resumed from a hop. That is not a stop.
local startedBeforeScriptnow = stopCount == nil
local function stopRequested()
	if stopCount == nil or (startedBeforeScriptnow and os.clock() - startedAt < CONNECT_GRACE) then
		stopCount = environment.SNStop
	end
	return environment.SNStop ~= stopCount
end

local function running()
	return alive and environment.WeldHubRun == runToken and not stopRequested()
end

local Window = SN:CreateWindow({
	Title = "Andys Weld Hub",
	Subtitle = "Player lift",
	Size = UDim2.fromOffset(470, 400),
	AutoSave = true,
	OnClose = function() alive = false end,
})
local LiftTab = Window:CreateTab({ Name = "Weld", Icon = "link" })
local LiftSection = LiftTab:CreateSection("Player lift")
local LiftStatus

local function setLiftStatus(text)
	if running() then LiftStatus:SetText("Player lift: " .. text) end
end

local function rootOf(player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return humanoid and humanoid.Health > 0 and character:FindFirstChild("HumanoidRootPart") or nil
end

local function flat(vector)
	return Vector3.new(vector.X, 0, vector.Z)
end

local function waitUntil(seconds, condition)
	local deadline = os.clock() + seconds
	while running() and os.clock() < deadline do
		if condition() then return true end
		task.wait()
	end
	return condition()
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

-- Your rock would be dragged along, so it goes back into the backpack.
local function stowTools()
	local character = LocalPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid and character:FindFirstChildOfClass("Tool") then humanoid:UnequipTools() end
end

local function returnHome(myRoot, home)
	local returned = os.clock()
	while home and rootOf(LocalPlayer) == myRoot and os.clock() - returned < RETURN_TIME do
		myRoot.CFrame = home
		myRoot.AssemblyLinearVelocity = Vector3.zero
		myRoot.AssemblyAngularVelocity = Vector3.zero
		RunService.Heartbeat:Wait()
	end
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
		ride:fly(height, Vector3.zero)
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
		if ride.theirHeight - ride.startHeight > LAUNCHED_HEIGHT and ride.theirSpeed.Y > JUMP_SPEED then return nil, "launched" end
		if ride.now - ride.startedAt > LAUNCH_TIMEOUT then return nil, "could not launch" end
		ride:launch()
		return "launching"
	end,
	superJump = function(ride)
		if ride.jumpedAt and not ride.thrown then
			ride.thrown = ride:launch()
			return "super jump for"
		end
		ride:away()
		if not ride.jumpedAt and ride.theirSpeed.Y > JUMP_SPEED then
			ride.jumpedAt = ride.now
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
	local sent = {} -- what you did to them that you cannot see yet
	local dropDebt, dropLeft = 0, 0
	local backwards = Vector3.new(0, 0, 1)
	local finished, lastText, failure

	local function place(height)
		offset = CFrame.new(0, height, 0) * CFrame.Angles(-math.pi / 2, 0, 0)
	end

	-- slide is how you move under their feet as others see it, nil while you do not touch them.
	local function remember(up, slide)
		table.insert(sent, { at = ride.now, dt = ride.dt, up = up, slide = slide })
	end

	function ride:at(height)
		place(height)
		push = Vector3.zero
	end

	function ride:away()
		self:at(-20)
		remember(self.theirHeight > self.startHeight + 1 and -workspace.Gravity or 0)
	end

	-- You move with them, so every step they take on you would make you both faster without end. Sliding
	-- backwards under their feet at their own walking speed cancels it, like a treadmill.
	local function slideUnder(acceleration)
		if acceleration.Magnitude > MOST_SIDE_PUSH then acceleration = acceleration.Unit * MOST_SIDE_PUSH end
		local steer = acceleration * (1 / FLOOR_GRIP)
		push = ride.treadmill + theirRoot.CFrame.Rotation:VectorToObjectSpace(steer)
		return steer - ride.walk
	end

	-- Up is gradual: the further you overlap their feet, the harder they are pushed. Down is not: any gap
	-- and they fall. So they are lowered with short, counted drops.
	local function pushVertically(acceleration)
		local dt = ride.dt
		if acceleration >= 0 then
			dropDebt = math.max(0, dropDebt - acceleration * dt)
			dropLeft = 0
			place(acceleration / PUSH_PER_STUD - STANDING_ON_YOU)
			return acceleration
		end
		dropDebt -= acceleration * dt
		if dropLeft <= 0 and dropDebt >= DROP_SPEED then
			dropDebt -= DROP_SPEED
			dropLeft = DROP_TIME
		end
		local dropping = dropLeft > 0
		dropLeft -= dt
		place(dropping and -STANDING_ON_YOU - 0.1 or -STANDING_ON_YOU)
		return dropping and -DROP_SPEED / DROP_TIME or 0
	end

	-- Stays under their feet the whole time.
	function ride:fly(height, wanted)
		if self.now - self.startedAt < LOCK_TIME then
			place(-STANDING_ON_YOU)
			remember(0, slideUnder(Vector3.zero))
			return
		end
		if not self.flying then
			self.flying = true
			if math.abs(self.theirSpeed.Y) < 2 then self.pushedAt = self.now end
		elseif self.pushedAt and self.theirSpeed.Y > 5 then
			-- A jump shows as full speed at once and says nothing about the delay.
			if self.theirSpeed.Y < JUMP_SPEED then
				liftDelay = math.clamp(self.now - self.pushedAt - SPEED_UP_TIME, SHORTEST_DELAY, LONGEST_DELAY)
			end
			self.pushedAt = nil
		end

		local climb = math.clamp((height - self.nextPosition.Y) * 1.2, -25, ELEVATOR_SPEED)
		local up = pushVertically(math.clamp((climb - self.nextSpeed.Y) * 2.5, -100, 120))
		remember(up, slideUnder((wanted - flat(self.nextSpeed)) * 2))
	end

	-- A floor below them that comes and goes, so they can jump from it but not run off on it.
	function ride:airFloor()
		if self.now % (AIR_FLOOR_TIME * 2) < AIR_FLOOR_TIME then
			place(AIR_FLOOR)
			push = self.treadmill
		else
			self:at(-20)
		end
	end

	-- Returns true once they have been pushed to full speed.
	function ride:launch()
		local missing = LaunchPower:Get() - self.nextSpeed.Y
		local up = missing > 5 and math.min(LAUNCH_PUSH, missing / self.dt) or 0
		place(up / PUSH_PER_STUD - STANDING_ON_YOU)
		remember(up, slideUnder(flat(self.nextSpeed) * -2))
		return up == 0
	end

	local function hold()
		if not myRoot.Parent or not theirRoot.Parent then return end
		myRoot.CFrame = offset
		myRoot.AssemblyLinearVelocity = push
		myRoot.AssemblyAngularVelocity = Vector3.zero
		lockTo(myRoot, theirRoot)
	end

	-- People face where they walk, except in shift lock. They turn faster than you can see, so the
	-- treadmill starts straight behind them and only slowly follows any other direction.
	local function readWalk(dt)
		ride.walk = flat(theirHumanoid.MoveDirection) * theirHumanoid.WalkSpeed
		local pace = ride.walk.Magnitude
		if pace < 1 then
			backwards = Vector3.new(0, 0, 1)
			ride.treadmill = Vector3.zero
			return
		end
		local seen = theirRoot.CFrame.Rotation:VectorToObjectSpace(ride.walk) * (-1 / pace)
		backwards += (flat(seen) - backwards) * math.min(1, dt / TURN_TIME)
		ride.treadmill = backwards * pace
	end

	-- Where they will be once everything you did has reached your screen.
	local function predict()
		while sent[1] and sent[1].at < ride.now - liftDelay do table.remove(sent, 1) end
		local position, speed = theirRoot.Position, ride.theirSpeed
		for _, done in sent do
			position += speed * done.dt
			speed += Vector3.new(0, done.up * done.dt, 0)
			if done.slide and position.Y > ride.startHeight + 0.5 then
				local carried = (ride.walk + done.slide) * FLOOR_GRIP
				if carried.Magnitude > MOST_GRIP then carried = carried.Unit * MOST_GRIP end
				speed += carried * done.dt
			end
			if position.Y < ride.startHeight and speed.Y < 0 then speed = flat(speed) end
		end
		ride.nextPosition, ride.nextSpeed = position, speed
	end

	local function step(dt)
		if finished or not theirRoot.Parent then return end
		ride.now, ride.dt = os.clock(), math.max(dt, 1e-3)
		ride.theirHeight = theirRoot.Position.Y
		ride.theirSpeed = theirRoot.AssemblyLinearVelocity
		readWalk(ride.dt)
		predict()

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
		setLiftStatus("still returning you, try again")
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
		stowTools()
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
		warn("[Andys Weld Hub]: " .. tostring(ok and homeError or err))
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

Window:CreateTab({ Name = "Settings", Icon = "settings" }):CreateSettingsSection()
Window:LoadConfig()
