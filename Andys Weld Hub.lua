if not game:IsLoaded() then game.Loaded:Wait() end

-- The menu library closes the menu that was opened before. Rock Grabber's may stay open next to this one.
local function loadMenuLibrary(mine, neighbour)
	local shared = type(getgenv) == "function" and getgenv() or _G
	shared.WeldHubRun = nil -- stops the copy that ran before this one, even if the download fails
	if shared[mine] then pcall(shared[mine].Reset, shared[mine]) end
	if shared[neighbour] and shared.__ScriptNowUI == shared[neighbour] then shared.__ScriptNowUI = nil end
	shared[mine] = loadstring(game:HttpGet("https://scriptnow.net/ui/v1.luau"))()
	return shared[mine]
end
local SN = loadMenuLibrary("WeldHubMenu", "RockGrabberMenu")

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local LocalPlayer = Players.LocalPlayer

-- How a player moves while you are locked under their feet, measured in My Pet Rock.
-- All heights below are for an R6 body, yours and theirs. fitTo shifts them for any other.
local R6_FEET = 3 -- studs from their middle to the ground
local R6_HEAD = 2 -- studs from their middle to the top of their head
local R6_THICKNESS = 0.5 -- studs from your middle to your back
local R6_WIDTH = 2 -- studs across the torso
local STANDING_ON_YOU = 3.5 -- studs from your middle to theirs when they stand on you lying flat
local PUSH_PER_STUD = 2300 -- studs per second squared for every stud you overlap their feet
local PUSH_PER_SPEED = 85 -- studs per second squared for every stud per second you move up or down under their feet
local SNUG = 0.015 -- studs you always overlap their feet. At 0.005 tiny gaps can make them jitter, from 0.02 on they get
-- shoved up noticeably whenever your speed gets lost on the way
local FLOOR_GRIP = 90 -- studs per second squared for every stud per second you slide under their feet
-- Someone who walks cannot be carried like that: each step pushes you both, and you see it half a second too
-- late. They get kicks instead, which are you sweeping past under their feet from one side to the other.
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
local WALK_MEMORY = 1.5 -- seconds someone has to stand still before you stay under their feet again
local STEADY_SPEED = 40 -- studs per second sideways; faster than this, kicks also brake them
local SIDE_CAUTION = 0.6 -- how much of a wrong sideways speed one kick corrects
local MOST_SIDE_KICK = 35 -- studs per second
local HEIGHT_TRIM = 0.3 -- how fast a steady error in height is corrected
local TRUST_SPEED = 4 -- how fast the calculated player is corrected by the one you see, per second
local TRUST_HEIGHT = 4
local LEARN_PUSH = 2 -- how fast a lift learns that its kicks are stronger or weaker than expected
local LEARN_DRIFT = 0.5 -- how fast a lift learns that they are pushed harder or softer than expected
local MOST_LEARNED = 60 -- studs per second squared
local AIR_BRAKE = 115 -- studs per second squared towards their walking speed while nothing is under them
local AIR_LOSS = 12 -- studs per second the air takes back between two kicks, averaged
local THROWN_SPEED = 50 -- studs per second up above their height; kicks wait until it is over
local SINK_SPEED = 60 -- studs per second
local DELAY_STEP = 0.05
local DELAY_MEMORY = 3 -- seconds
local MOST_GRIP = 750 -- studs per second squared
local LIFT_DELAY = 0.5 -- seconds between you pushing and seeing them move, until a lift has measured it
local SHORTEST_DELAY, LONGEST_DELAY = 0.25, 0.8
local SPEED_UP_TIME = 0.07 -- seconds before a push shows as movement
local LOCK_TIME = 0.5 -- seconds until they see you under them, before anything else starts
local TURN_TIME = 0.4 -- seconds to believe they walk in another direction than they face
local MOST_SIDE_PUSH = 300 -- studs per second squared
local ELEVATOR_SPEED = 30 -- studs per second
local ROCKET_OVERLAP = 1.5 -- studs you push up into them; measured to throw them up at 5500 studs per second
local OUT_OF_SIGHT = 1000 -- studs
local LAUNCH_PUSH = 400 -- studs per second squared
local JUMP_SPEED = 30 -- studs per second up at which they count as jumping
local CONTROL_CLEARANCE = 12 -- studs off the ground to start from
local AIR_FLOOR = -3.8 -- studs; close enough to jump from, too far to stand on
local AIR_FLOOR_TIME = 0.1 -- seconds the mid-air floor is there, and then gone again
local LID_OFFSET = 2.2 -- studs; overlaps their head, which pushes them back down
local TELEPORTED = 100 -- studs someone moves at once that their speed does not explain
local RETURN_TIME = 0.3 -- seconds you are held still back at your old spot
-- R15 players stand on a sensor under their hips instead of on their legs, so they need another grip. Measured in
-- Murder Mystery 2. Lying under their feet you are their floor: the closer you are, the faster they rise, they never
-- bounce and they stop dead sideways.
local R15_RISE = 27.2 -- studs per second up for every stud you are closer than where they rest on you
local R15_REST = 0.01 -- studs closer than your body's thickness, so they never lose their floor
-- To move them you lean from under their feet up against their hip and push. That also lifts them, so every push is
-- followed by a short drop. Pushing and dropping take turns while you steer.
-- Right under their feet they still creep up, so you lie a little lower. How much is learned for each player.
local R15_CREEP_GUESS, R15_MOST_CREEP, R15_LEARN_CREEP = 5.8, 12, 0.5 -- studs per second, the same, per second
local R15_PUSH_TIME = 0.2 -- seconds
local R15_PUSH_LIFT = 48 -- studs per second up that a push gives them
-- They only move sideways while you push, so steering is one step after another. Measured: pushing with 3, 5 and 8
-- studs per second moves them about 2, 9 and 25 studs.
local R15_STEP_BASE, R15_STEP_ROOT = 0.5, 1.6
local R15_FORWARD, R15_SIDEWAYS = 0.65, 0.85 -- they go further than that forwards and sideways, so those get less
-- Harder pushes drive you into them, and the game throws them out spinning.
local R15_SHORTEST_STEP, R15_LONGEST_STEP = 2, 6 -- studs
local R15_STEP_PAUSE = 0.45 -- seconds after a push until you have seen where it got them
local R15_CALM = 0.2 -- seconds you hold them before a push. Pushed while falling they shoot off
local R15_UPRIGHT = 0.98 -- how upright they have to be for a push, 1 is completely
local R15_FOOT_OUT = 0.3 -- studs your lower end is away from under their middle. Further out lifts and moves them less
local R15_PRESS, R15_REACH = 0.05, -0.03 -- studs you lean into their hip, and reach above it
-- Pushes slowly turn them. Turning yourself a little the other way turns them back.
local R15_TURN_BACK, R15_MOST_TURN = 0.4, math.rad(4) -- radians per radian they are off, radians
local R15_TOO_LOW = 7 -- studs below the wanted height where you lift them before pushing. Pushed on the ground they shoot off
-- They only ever rise on you, so going down is letting them drop and catching them again.
local R15_TOO_HIGH = 2.5 -- studs above the wanted height before you let them drop
local R15_CEILING_TIME, R15_CEILING_RISE = 1, 3 -- seconds, studs per second they should rise at but do not
local R15_MOST_FALL = 60 -- studs per second
local R15_CATCH = 600 -- studs per second squared that stop their fall once you are under them again
local R15_GRIP_RISE = 1 -- studs per second they always rise a little. Any less and they can slip off
local R15_SEEN_LATE = 0.42 -- seconds until you see what you did to them
-- A floor only carries players who weigh less than it. Those follow your speed, so you ride them smoothly instead of
-- pushing and dropping.
local R15_FOLLOW = 105 -- studs per second squared for every stud per second you move
local R15_FOLLOW_GAIN, R15_MOST_FOLLOW = 4, 250 -- per second, studs per second squared
local R15_FOLLOW_HEIGHT = 0.8 -- studs per second for every stud they are off the wanted height
-- Any closer to their feet and your body also lifts them by itself, far more the more you outweigh them.
local R15_FOLLOW_GAP = 0.2 -- studs lower than right under their feet
local R15_LIFT_GUESS = 20 -- studs per second squared they still rise by themselves. Learned from what they really do
local R15_MOST_LIFT, R15_LEARN_LIFT = 300, 0.5 -- studs per second squared, per second
local R15_RUNAWAY = 70 -- studs per second up at which you let go until they come down again
local R15_MOST_RIDE = 60 -- studs per second up that heavier players can take. Any faster and they start to tumble
local R15_INSIDE = 0.12 -- studs the bottom of your body stays above theirs for the launch
-- Everyone else gets at most about 32768 studs per second of your speed, so sending more changes nothing.
-- Holding on is what makes them faster: about 350000 studs per second more every second.
local FLING_SPEED = 32000 -- studs per second
local FLING_HOLD = 10 -- seconds
local FLING_LOWEST, FLING_STEP = -2.5, 0.4 -- studs; you move around under them, which touches them more often
local FLING_CIRCLE = 0.5 -- studs
local FLUNG_SPEED = 2000 -- studs per second at which they count as flung
local FLING_PATIENCE = 4 -- seconds for the fling to start
local RENDER_BIND_NAME = "WeldHubTruePosition"
local CONNECT_GRACE = 30 -- seconds after starting in which scriptnow may still be connecting

local environment = type(getgenv) == "function" and getgenv() or _G
local runToken = {}
local stopCount = environment.SNStop
local startedAt = os.clock()
environment.WeldHubRun = runToken

local busy = false
local alive = true
local liftRun = 0
local LiftHeight, LaunchPower, ControlSpeed, FitAvatar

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
	return direction * ControlSpeed:Get()
end

-- While PhysicsRepRootPart is set, the position you send out counts as an offset from that part, so for
-- everyone else you stay exactly at that spot of the player, however fast they move and whatever the ping.
local function lockTo(myRoot, theirRoot)
	sethiddenproperty(myRoot, "PhysicsRepRootPart", theirRoot)
end

-- Where you go back to. The game can teleport you while you are locked to someone, for a new round for example. Then
-- that is where you belong, so look for it before every time you move yourself.
local home, placedAt, placedWhen
local placedSpeed = Vector3.zero
local function placeMe(myRoot, frame, velocity)
	local now = os.clock()
	if placedAt then
		local explained = placedSpeed.Magnitude * (now - placedWhen) * 2
		if (myRoot.CFrame.Position - placedAt).Magnitude > TELEPORTED + explained then home = myRoot.CFrame end
	end
	myRoot.CFrame = frame
	placedAt, placedWhen = frame.Position, now
	if velocity then
		placedSpeed = velocity
		myRoot.AssemblyLinearVelocity = velocity
		myRoot.AssemblyAngularVelocity = Vector3.zero
	end
end

-- Tells you when the game moved them somewhere else. Call it once per frame.
local function teleportWatch(root)
	local last = root.Position
	return function(dt)
		local moved = (root.Position - last).Magnitude
		last = root.Position
		return moved > TELEPORTED + root.AssemblyLinearVelocity.Magnitude * dt * 3
	end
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
		ride.height = math.min(ride.height, math.max(ride.theirHeight, ride.startHeight) + 30)
		ride:fly(ride.height, flat(steer))
		return "WASD, Space and Ctrl move"
	end,
	-- A rocket: pushes up into them as hard as it can until it is switched off.
	launch = function(ride)
		ride:rocket()
		return "rocketing"
	end,
	superJump = function(ride)
		if ride.jumpedAt and not ride.thrown then
			ride.thrown = ride:launch()
			return "super jump for"
		end
		ride:wait()
		if not ride.jumpedAt and ride.theirSpeed.Y > JUMP_SPEED then
			ride.jumpedAt = ride.now
			if ride.sweeping then ride:startOver() end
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
		ride:lid()
		return "no jumping for"
	end,
}

-- How far this pair of bodies differs from two R6 ones.
local function fitTo(theirRoot, myRoot)
	local fit = { feet = R6_FEET, under = 0, over = 0, side = 0 }
	if not FitAvatar:Get() then return fit end
	local theirs, mine = theirRoot.Parent, myRoot.Parent
	local humanoid = theirs:FindFirstChildOfClass("Humanoid")
	local leg = theirs:FindFirstChild("Left Leg") or theirs:FindFirstChild("Right Leg")
	local head = theirs:FindFirstChild("Head")
	local theirTorso = theirs:FindFirstChild("Torso") or theirs:FindFirstChild("UpperTorso")
	local myTorso = mine:FindFirstChild("Torso") or mine:FindFirstChild("UpperTorso")

	-- HipHeight is the whole leg for R15, and what comes on top of the leg for R6.
	fit.feet = theirRoot.Size.Y / 2 + humanoid.HipHeight + (leg and leg.Size.Y or 0)
	local thicker = myTorso and myTorso.Size.Z / 2 - R6_THICKNESS or 0
	fit.under = R6_FEET - fit.feet - thicker
	if head then
		local top = theirRoot.CFrame:PointToObjectSpace(head.Position).Y + head.Size.Y / 2
		fit.over = top - R6_HEAD + thicker
	end
	if theirTorso then fit.side = math.max(0, (theirTorso.Size.X - R6_WIDTH) / 2) end
	return fit
end

-- How high they stand, even if they are in the middle of a jump.
local function standingHeight(root, feet)
	local characters = {}
	for _, player in Players:GetPlayers() do
		if player.Character then table.insert(characters, player.Character) end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = characters
	local floor = workspace:Raycast(root.Position, Vector3.new(0, -30, 0), params)
	return floor and math.min(root.Position.Y, floor.Position.Y + feet) or root.Position.Y
end

-- Distance from a character's middle down to the bottom of what others can bump into.
local function solidBottom(root)
	local bottom = root.Size.Y / 2
	for _, name in { "LowerTorso", "UpperTorso", "Torso" } do
		local part = root.Parent:FindFirstChild(name)
		if part then bottom = math.max(bottom, part.Size.Y / 2 - root.CFrame:PointToObjectSpace(part.Position).Y) end
	end
	return bottom
end

-- How far the solid parts of someone reach to one side at that height.
local function solidReach(root, direction, height)
	local reach = 0
	for _, part in root.Parent:GetChildren() do
		if part:IsA("BasePart") and part.CanCollide then
			local middle, half = root.CFrame:PointToObjectSpace(part.Position), part.Size / 2
			if math.abs(middle.Y - height) <= half.Y then
				reach = math.max(reach, middle:Dot(direction) + math.abs(half:Dot(direction)))
			end
		end
	end
	return reach
end

-- Runs these every frame until done says so, and never leaves them running, whatever goes wrong.
local function eachFrame(beforeCamera, beforePhysics, afterPhysics, done)
	RunService:BindToRenderStep(RENDER_BIND_NAME, Enum.RenderPriority.Camera.Value - 10, beforeCamera)
	local connections = { RunService.Stepped:Connect(beforePhysics), RunService.Heartbeat:Connect(afterPhysics) }
	local ok, err = pcall(function()
		while not done() do task.wait() end
	end)
	RunService:UnbindFromRenderStep(RENDER_BIND_NAME)
	for _, connection in connections do connection:Disconnect() end
	if not ok then error(err, 0) end
end

local function yawOf(frame)
	local look = frame.LookVector
	return math.atan2(-look.X, -look.Z)
end

local function carryR15(player, myRoot, mode, stillWanted)
	local theirRoot = rootOf(player)
	local theirHumanoid = player.Character:FindFirstChildOfClass("Humanoid")
	local myHumanoid = myRoot.Parent:FindFirstChildOfClass("Humanoid")
	local feet = theirRoot.Size.Y / 2 + theirHumanoid.HipHeight
	local rest = R15_REST - feet - myRoot.Size.Z / 2
	local inside = solidBottom(myRoot) - solidBottom(theirRoot) + R15_INSIDE
	local startHeight = standingHeight(theirRoot, feet)
	local goal = startHeight + (mode == "control" and CONTROL_CLEARANCE or 0)
	local offset, push = CFrame.new(0, -20, 0), Vector3.zero
	local sinking = false
	local did = {} -- what you did to them that you cannot see yet
	local lifting = 0 -- the speed they go up at, nil while nothing holds them
	local sent = {} -- speed you gave them that you cannot see yet
	local expected = {} -- how fast you thought they would be by the time you see it
	local lift = R15_LIFT_GUESS
	local runaway = false
	local touchingSince -- nil while you let them go
	local pushedAt, calmSince, leanOffset, leanPush
	local creep = R15_CREEP_GUESS
	local stuck, blockedSince = false, nil -- something above them keeps them from rising
	local lastWay = Vector3.zero
	-- Which way you push them next. Your head already points away from there while you lie under them, so that getting up
	-- to push never swings you through them.
	local side = Vector3.new(0, 0, 1)
	local aim -- where you are steering them to, nil while you are not
	local startYaw = yawOf(theirRoot.CFrame)
	local lastText, failure, finished
	local teleported = teleportWatch(theirRoot)
	local lighter = false -- whether they weigh less than you
	local highest = theirRoot.Position.Y
	local jumpedAt, leapt, stillSince -- for super jump
	local jumpedFrom = startHeight

	local function startAgain()
		did, sent, expected = {}, {}, {}
		lifting, calmSince, touchingSince, pushedAt, aim = nil, nil, nil, nil, nil
		sinking, stuck, runaway, blockedSince = false, false, false, nil
	end

	local function letDrop()
		offset, push = CFrame.new(0, -20, 0), Vector3.zero
		lifting, calmSince = nil, nil
	end

	-- Where they are right now: what you see of them plus everything you did since.
	local function predict(now, dt)
		table.insert(did, { at = now, dt = dt, lift = lifting })
		while did[1].at < now - R15_SEEN_LATE do table.remove(did, 1) end
		local height, speed = theirRoot.Position.Y, theirRoot.AssemblyLinearVelocity
		local ground = math.min(startHeight, height) -- they can be over lower ground by now
		-- Held for a while, so what you see them do should be what you meant.
		if calmSince and now - calmSince > R15_SEEN_LATE * 1.5 and did[1].lift and height > startHeight + 1 and not stuck then
			local wrong = math.clamp(speed.Y - did[1].lift, -5, 5)
			creep = math.clamp(creep + wrong * R15_LEARN_CREEP * dt, 0, R15_MOST_CREEP)
		end
		for _, past in did do
			if past.lift then
				speed = Vector3.new(0, math.min(past.lift, speed.Y + R15_CATCH * past.dt), 0)
			else
				speed -= Vector3.new(0, workspace.Gravity * past.dt, 0)
			end
			height += speed.Y * past.dt
			if height < ground and speed.Y < 0 then height, speed = ground, flat(speed) end
		end
		return height, speed
	end

	local function lie(up)
		offset = CFrame.fromMatrix(Vector3.new(0, rest + (math.max(up, 0) - creep) / R15_RISE, 0), (-side):Cross(Vector3.yAxis), -side, Vector3.yAxis)
		push = Vector3.zero
		lifting, calmSince = math.max(up, 0), calmSince or os.clock()
	end

	-- Your back runs from under their middle up against the hip that faces away from where they should go.
	local function leanAgainst(direction)
		local high = -0.4 * theirRoot.Size.Y
		local halfBody = solidReach(theirRoot, -direction, high)
		local low = math.max(0.01 - feet, high - 1.1 * myRoot.Size.Y)
		local foot, hip = Vector3.new(0, low, 0) - direction * R15_FOOT_OUT, Vector3.new(0, high, 0) - direction * (halfBody - R15_PRESS)
		local along = (hip - foot).Unit
		local outward = (direction * along.Y - Vector3.yAxis * along:Dot(direction)).Unit
		return CFrame.fromMatrix(hip - along * (myRoot.Size.Y / 2 - R15_REACH) - outward * myRoot.Size.Z / 2, along:Cross(outward), along, outward)
	end

	-- Holds them at the height you want. They only rise on you, so going down is a short drop.
	local function hover(height, speed)
		local stopsAt = height - math.min(speed.Y, 0) ^ 2 / (2 * R15_CATCH)
		sinking = stopsAt > goal + (sinking and 0 or R15_TOO_HIGH) and speed.Y > -R15_MOST_FALL
		if sinking then
			letDrop()
		else
			lie(math.clamp((goal - height) * 1.5, R15_GRIP_RISE, ELEVATOR_SPEED))
		end
	end

	local function startPush(now, distance)
		local turned = (startYaw - yawOf(theirRoot.CFrame) + math.pi) % (2 * math.pi) - math.pi
		local turn = math.clamp(turned * R15_TURN_BACK, -R15_MOST_TURN, R15_MOST_TURN)
		leanOffset = CFrame.Angles(0, turn, 0) * leanAgainst(side)
		local strength = side.X ~= 0 and R15_SIDEWAYS or side.Z < 0 and R15_FORWARD or 1
		leanPush = side * (R15_STEP_BASE + R15_STEP_ROOT * math.sqrt(distance)) * strength - Vector3.new(0, 10, 0)
		pushedAt = now
	end

	local function stepTowards(wanted, height, speed, now, dt)
		local position, way = flat(theirRoot.Position), wanted.Unit
		if way:Dot(lastWay) < 0.7 then aim = nil end
		lastWay = way
		local ahead = (aim or position) + wanted * dt - position
		if ahead.Magnitude > R15_LONGEST_STEP then ahead = ahead.Unit * R15_LONGEST_STEP end
		aim = position + ahead
		local since = pushedAt and now - pushedAt or math.huge
		if since < R15_PUSH_TIME then
			offset, push, lifting, calmSince = leanOffset, leanPush, R15_PUSH_LIFT, nil
			return
		end
		-- You can only push squarely against one of their four sides, so take the one that helps most.
		local facing = CFrame.Angles(0, yawOf(theirRoot.CFrame), 0)
		local left = facing:VectorToObjectSpace(ahead)
		local best = math.abs(left.X) > math.abs(left.Z) and Vector3.new(left.X > 0 and 1 or -1, 0, 0)
			or Vector3.new(0, 0, left.Z > 0 and 1 or -1)
		if best ~= side and left:Dot(best) > left:Dot(side) + 1 then
			side = best
			if calmSince then calmSince = now end
		end
		hover(height, speed)
		if since > R15_PUSH_TIME + R15_STEP_PAUSE and calmSince and now - calmSince > R15_CALM and speed.Y > -5
			and theirRoot.CFrame.UpVector.Y > R15_UPRIGHT and height > goal - R15_TOO_LOW and left:Dot(side) > R15_SHORTEST_STEP
			-- Too far already: waiting for the wanted spot to catch up is smoother than pushing them back.
			and facing:VectorToWorldSpace(side):Dot(way) > -0.3 then
			startPush(now, left:Dot(side))
		end
	end

	local function carryAlong(wanted, now, dt)
		while sent[1] and now - sent[1].at > R15_SEEN_LATE do table.remove(sent, 1) end
		while expected[2] and expected[2].at <= now - R15_SEEN_LATE do table.remove(expected, 1) end
		local speed = theirRoot.AssemblyLinearVelocity
		local height = theirRoot.Position.Y + speed.Y * R15_SEEN_LATE
		-- What they do beyond what was expected of them is the lift that was not accounted for.
		if touchingSince and now - touchingSince > R15_SEEN_LATE * 2 and not stuck and theirRoot.Position.Y > startHeight + 1 then
			local wrong = (speed.Y - expected[1].speed) / R15_SEEN_LATE
			lift = math.clamp(lift + wrong * R15_LEARN_LIFT * dt, -R15_MOST_LIFT, R15_MOST_LIFT)
		end
		for _, past in sent do
			speed += past.gain
			height += past.gain.Y * (R15_SEEN_LATE - (now - past.at))
		end
		table.insert(expected, { at = now, speed = speed.Y })
		runaway = theirRoot.AssemblyLinearVelocity.Y > (runaway and 0 or R15_RUNAWAY)
		if runaway then
			letDrop()
			touchingSince = nil
			table.insert(sent, { at = now, gain = Vector3.new(0, -workspace.Gravity * dt, 0) })
			return
		end
		touchingSince = touchingSince or now
		local up = math.clamp((goal - height) * R15_FOLLOW_HEIGHT, -ELEVATOR_SPEED, ELEVATOR_SPEED)
		local pull = (wanted + Vector3.new(0, up, 0) - speed) * R15_FOLLOW_GAIN
		if pull.Magnitude > R15_MOST_FOLLOW then pull = pull.Unit * R15_MOST_FOLLOW end
		pull = Vector3.new(pull.X, math.max(pull.Y, -workspace.Gravity), pull.Z) -- nothing pulls them down but gravity
		table.insert(sent, { at = now, gain = pull * dt })
		offset = CFrame.new(0, rest - R15_FOLLOW_GAP, 0) * CFrame.Angles(-math.pi / 2, 0, 0)
		-- What you send counts from where they face.
		push = CFrame.Angles(0, yawOf(theirRoot.CFrame), 0):VectorToObjectSpace((pull - Vector3.new(0, lift, 0)) / R15_FOLLOW)
	end

	-- Waits for them to jump and makes it a higher one.
	local function leap(now, dt)
		local speed = theirRoot.AssemblyLinearVelocity.Y
		if jumpedAt and not leapt then
			local wanted = LaunchPower:Get()
			if lighter then
				while sent[1] and now - sent[1].at > R15_SEEN_LATE do table.remove(sent, 1) end
				for _, past in sent do speed += past.gain end
				local missing = wanted - speed
				leapt = missing < 5
				local up = math.min(LAUNCH_PUSH, missing / dt)
				table.insert(sent, { at = now, gain = up * dt })
				offset = CFrame.new(0, rest - R15_FOLLOW_GAP, 0) * CFrame.Angles(-math.pi / 2, 0, 0)
				push = Vector3.new(0, (up - lift) / R15_FOLLOW, 0)
			else
				-- Nobody this heavy gets that fast, so you take them up to where the jump would have brought them.
				local height, ride = predict(now, dt), math.min(wanted, R15_MOST_RIDE)
				leapt = height - jumpedFrom > (wanted ^ 2 - ride ^ 2) / (2 * workspace.Gravity)
				lie(ride)
			end
			-- Something above them, or you never got hold of them.
			if now - jumpedAt > 1 and theirRoot.AssemblyLinearVelocity.Y < 1 then leapt = true end
			if not leapt then return end
		end
		letDrop()
		predict(now, dt)
		stillSince = math.abs(speed) < 2 and (stillSince or now) or nil
		if not jumpedAt and speed > JUMP_SPEED then
			jumpedAt, leapt = now, false
			-- By the time you get hold of them, gravity has worked on them for a while.
			sent = {}
			for part = 1, 10 do
				table.insert(sent, { at = now - R15_SEEN_LATE * (1 - part / 10), gain = -workspace.Gravity * R15_SEEN_LATE / 10 })
			end
		elseif stillSince and now - stillSince > R15_CALM then
			jumpedAt, jumpedFrom, startHeight = nil, theirRoot.Position.Y, theirRoot.Position.Y
		end
	end

	local function step(dt)
		if finished or not theirRoot.Parent then return end
		local now = os.clock()
		local height = theirRoot.Position.Y
		local text
		if teleported(dt) then
			startHeight = standingHeight(theirRoot, feet)
			goal = startHeight + (mode == "control" and CONTROL_CLEARANCE or 0)
			highest = height
			jumpedAt, leapt = nil, nil
			startAgain()
		end
		if (myRoot.AssemblyMass > theirRoot.AssemblyMass) ~= lighter then
			lighter = not lighter
			startAgain()
		end
		highest = math.max(highest, height)
		if mode == "launch" then
			offset, push = CFrame.new(0, inside, 0), Vector3.new(0, FLING_SPEED, 0)
			text = "rocketing"
		elseif mode == "superJump" then
			leap(now, dt)
			text = "super jump for"
		else
			local steer = Vector3.zero
			if mode == "elevator" then
				goal = startHeight + LiftHeight:Get()
				text = math.abs(goal - height) < 6 and "holding" or "lifting"
			else
				steer = steeringVelocity()
				goal = math.clamp(goal + steer.Y * dt, height - 30, height + 30)
				text = "WASD, Space and Ctrl move"
			end
			-- They should be rising but are not, so there is something above them.
			if goal - height > R15_CEILING_RISE and math.abs(theirRoot.AssemblyLinearVelocity.Y) < 1 then
				blockedSince = blockedSince or now
			else
				blockedSince = nil
			end
			stuck = blockedSince ~= nil and now - blockedSince > R15_CEILING_TIME
			if stuck and steer.Y >= 0 and mode == "control" then goal = height + R15_CEILING_RISE + 0.1 end
			local nowHeight, nowSpeed = predict(now, dt)
			if lighter then
				carryAlong(flat(steer), now, dt)
			elseif flat(steer).Magnitude > 0 then
				stepTowards(flat(steer), nowHeight, nowSpeed, now, dt)
			else
				aim = nil
				hover(nowHeight, nowSpeed)
			end
		end
		if text ~= lastText then
			lastText = text
			setLiftStatus(text .. " " .. player.Name)
		end
	end

	local function hold()
		if not myRoot.Parent or not theirRoot.Parent then return end
		-- Their game only lets you push them while it sees you falling. In any other state you are just a floor.
		myHumanoid.PlatformStand = false
		if myHumanoid:GetState() ~= Enum.HumanoidStateType.Freefall then
			myHumanoid:ChangeState(Enum.HumanoidStateType.Freefall)
		end
		placeMe(myRoot, offset, push)
		lockTo(myRoot, theirRoot)
	end
	local function showTruePosition()
		if myRoot.Parent and theirRoot.Parent then placeMe(myRoot, theirRoot.CFrame * offset) end
	end

	eachFrame(showTruePosition, hold, function(dt)
		local ok, err = pcall(function()
			step(dt)
			hold()
		end)
		if not ok then failure = failure or err end
	end, function()
		if not stillWanted() or finished or failure or rootOf(LocalPlayer) ~= myRoot then return true end
		if rootOf(player) ~= theirRoot then
			-- Characters this far away are no longer loaded on your side.
			local far = player.Parent == Players and highest - startHeight > OUT_OF_SIGHT
			finished = mode == "launch" and far and "rocketed" or "lost"
		elseif theirRoot:IsGrounded() then
			finished = "cannot lift someone seated or frozen:"
		end
	end)
	if failure then error(failure, 0) end
	return (finished or "let go of") .. " " .. player.Name
end

local R15_MODES = { elevator = true, control = true, launch = true, superJump = true }

local function carryPlayer(player, myRoot, mode, stillWanted)
	local rig = player.Character:FindFirstChildOfClass("Humanoid").RigType
	if rig == Enum.HumanoidRigType.R15 and R15_MODES[mode] then return carryR15(player, myRoot, mode, stillWanted) end

	local theirRoot = rootOf(player)
	local theirHumanoid = player.Character:FindFirstChildOfClass("Humanoid")
	local fit = fitTo(theirRoot, myRoot)
	local ride = { startHeight = standingHeight(theirRoot, fit.feet), startedAt = os.clock() }
	local offset, push = CFrame.new(0, -20, 0), Vector3.zero
	local sent = {} -- what you did to them that you cannot see yet
	local expected = {} -- how fast you thought they would be by the time you see it
	local backwards = Vector3.new(0, 0, 1)
	local finished, lastText, failure
	-- For the kicks: where they are right now, corrected by what you see. History is what it was before.
	local side = 1
	local height, speed, history = 0, Vector3.zero, {}
	local learned, misses = 0, {}
	local teleported = teleportWatch(theirRoot)

	local function place(height, sideways)
		offset = CFrame.new(sideways or 0, height + fit.under, 0) * CFrame.Angles(-math.pi / 2, 0, 0)
	end

	-- slide is how you move under their feet as others see it, nil while you do not touch them.
	local function remember(up, slide)
		table.insert(sent, { at = ride.now, dt = ride.dt, up = up, slide = slide })
	end

	function ride:at(height)
		place(height)
		push = Vector3.zero
	end

	function ride:lid()
		self:at(LID_OFFSET + fit.over - fit.under)
	end

	-- Locked to them, touching nothing.
	function ride:wait()
		if self.sweeping then
			self:beside(SWEEPS.launch)
			return
		end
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

	-- They follow the speed of what they stand on, so your speed pushes them up and down evenly. It also takes
	-- back what the overlap adds. Call it after slideUnder, which sets the rest of your speed.
	local function pushVertically(acceleration)
		place(SNUG - STANDING_ON_YOU)
		push += Vector3.new(0, (acceleration - SNUG * PUSH_PER_STUD) / PUSH_PER_SPEED, 0)
	end

	-- Not everyone is pushed exactly as hard as measured. What they do beyond what was expected of them one
	-- delay ago is taken off the next pushes.
	function ride:learnDrift()
		table.insert(expected, { at = self.now, speed = self.nextSpeed.Y })
		while expected[2] and expected[2].at <= self.now - liftDelay do table.remove(expected, 1) end
		local past = expected[1]
		if past.at <= self.now - liftDelay and not self:onGround() then
			local wrong = (self.theirSpeed.Y - past.speed) / liftDelay
			self.drift = math.clamp((self.drift or 0) + wrong * LEARN_DRIFT * self.dt, -MOST_LEARNED, MOST_LEARNED)
		end
		return self.drift or 0
	end

	-- Stays under their feet the whole time.
	local function carry(self, height, wanted)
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

		local drift = self:learnDrift()
		local climb = math.clamp((height - self.nextPosition.Y) * 1.2, -25, ELEVATOR_SPEED)
		local up = math.clamp((climb - self.nextSpeed.Y) * 2.5, -100, 120)
		remember(up, slideUnder(((wanted or Vector3.zero) - flat(self.nextSpeed)) * 2))
		pushVertically(up - drift)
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
	local function pushUp(self)
		local missing = LaunchPower:Get() - self.nextSpeed.Y
		local up = missing > 5 and math.min(LAUNCH_PUSH, missing / self.dt) or 0
		place(up / PUSH_PER_STUD - STANDING_ON_YOU)
		remember(up, slideUnder(flat(self.nextSpeed) * -2))
		return up == 0
	end

	-- Beside them, touching nothing. Changing sides is what kicks.
	function ride:beside(sweep)
		self.sweep = sweep
		local stopped = sweep.stop and self.kickedAt and self.now - self.kickedAt < sweep.stop
		place(sweep.height, stopped and 0 or side * (sweep.reach + fit.side))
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
	local function kickAlong(self, height, wanted)
		-- Starting to walk in your grip still throws them sideways for as long as you could not see it.
		if not wanted and (flat(self.nextSpeed) - self.walk).Magnitude > STEADY_SPEED then wanted = self.walk end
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

	-- Returns true once they have been kicked to full speed.
	local function kickUp(self)
		self:beside(self.sweep or SWEEPS.launch)
		if self:canKick() and self.now - self.startedAt >= LOCK_TIME then
			if LaunchPower:Get() - self.nextSpeed.Y < SWEEPS.launch.speed / 2 then return true end
			self:kick(self:liftOffOr(SWEEPS.launch))
		end
		return false
	end

	function ride:fly(height, wanted)
		if self.sweeping then kickAlong(self, height, wanted) else carry(self, height, wanted) end
	end

	function ride:rocket()
		place(ROCKET_OVERLAP - STANDING_ON_YOU)
		slideUnder(Vector3.zero)
	end

	function ride:launch()
		if self.sweeping then return kickUp(self) end
		return pushUp(self)
	end

	local function hold()
		if not myRoot.Parent or not theirRoot.Parent then return end
		placeMe(myRoot, offset, push)
		lockTo(myRoot, theirRoot)
	end

	-- What you send out is a distance from them, which on your own screen would be a spot near the middle of
	-- the map. So every picture is drawn with you where you really are, before the camera looks at you.
	local function showTruePosition()
		if not myRoot.Parent or not theirRoot.Parent then return end
		placeMe(myRoot, theirRoot.CFrame * offset)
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

	local function predictKicks(dt)
		local gained = (ride.gained or Vector3.zero) + Vector3.new(0, (learned - workspace.Gravity) * dt, 0)
		ride.gained = nil
		speed += gained
		local change = ride.walk - flat(speed)
		if change.Magnitude > AIR_BRAKE * dt then change = change.Unit * (AIR_BRAKE * dt) end
		speed += change
		height += speed.Y * dt
		local ground = math.min(ride.startHeight, ride.theirHeight) -- they can be over lower ground by now
		if height < ground then
			height = ground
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

	local function startKicks()
		ride.sweeping, ride.sweep = true, nil
		height, speed, history = ride.nextPosition.Y, ride.nextSpeed, {}
		learned = 0
	end

	-- Spreads what the kicks still do to them over the time you will see it in.
	local function startContact()
		ride.sweeping = false
		sent, expected = {}, {}
		local parts = 10
		for part = 1, parts do
			table.insert(sent, {
				at = ride.now - liftDelay * (1 - part / parts),
				dt = liftDelay / parts,
				up = (speed.Y - ride.theirSpeed.Y) / liftDelay,
			})
		end
	end

	local function chooseGrip()
		if ride.walk.Magnitude > 1 then ride.walkedAt = ride.now end
		local walks = ride.walkedAt and ride.now - ride.walkedAt < WALK_MEMORY
		if ride.sweeping then
			if not walks and flat(ride.theirSpeed).Magnitude < STEADY_SPEED then startContact() end
		elseif walks then
			startKicks()
		end
	end

	local function step(dt)
		if finished or not theirRoot.Parent then return end
		ride.now, ride.dt = os.clock(), math.max(dt, 1e-3)
		ride.theirHeight = theirRoot.Position.Y
		ride.theirSpeed = theirRoot.AssemblyLinearVelocity
		if teleported(dt) then
			ride.startHeight, ride.height = standingHeight(theirRoot, fit.feet), nil
			ride.nextPosition, ride.nextSpeed = theirRoot.Position, Vector3.zero
			sent, expected, history = {}, {}, {}
			height, speed = ride.theirHeight, Vector3.zero
		end
		readWalk(ride.dt)
		if not ride.sweeping then predict() end
		chooseGrip()
		if ride.sweeping then
			predictKicks(ride.dt)
			ride.nextHeight, ride.nextSpeed = height, speed
		else
			predict()
		end

		local text = LIFT_MODES[mode](ride, dt)
		if text ~= lastText then
			lastText = text
			setLiftStatus(text .. " " .. player.Name)
		end
	end

	eachFrame(showTruePosition, hold, function(dt)
		local ok, err = pcall(function()
			step(dt)
			hold()
		end)
		if not ok then
			failure = failure or err
			finished = "error"
		end
	end, function()
		if not stillWanted() or finished or rootOf(LocalPlayer) ~= myRoot then return true end
		if rootOf(player) ~= theirRoot then
			-- Characters this far away are no longer loaded on your side.
			local tooFar = player.Parent == Players and ride.theirHeight and ride.theirHeight - ride.startHeight > OUT_OF_SIGHT
			finished = tooFar and (mode == "launch" and "rocketed" or "too high up to hold on to, let go of") or "lost"
		elseif theirRoot:IsGrounded() then
			finished = "cannot lift someone seated or frozen:"
		end
	end)
	if failure then error(failure, 0) end
	return (finished or "let go of") .. " " .. player.Name
end

-- Keeps pushing after they are out of sight: the lock still works, you just cannot see them any more.
local function flingAway(player, myRoot, stillWanted, setStatus)
	local theirRoot = rootOf(player)
	local fit = fitTo(theirRoot, myRoot)
	local started, frame = os.clock(), 0
	local result, fast
	local offset = CFrame.new()

	local function hold()
		if not myRoot.Parent then return end
		frame += 1
		local height = FLING_LOWEST + frame % 4 * FLING_STEP + fit.under
		offset = CFrame.new(math.sin(frame) * FLING_CIRCLE, height, math.cos(frame) * FLING_CIRCLE)
			* CFrame.Angles(-math.pi / 2, 0, 0)
		placeMe(myRoot, offset, Vector3.new(0, FLING_SPEED, 0))
		lockTo(myRoot, theirRoot)
	end
	local function showTruePosition()
		if myRoot.Parent then placeMe(myRoot, theirRoot.CFrame * offset) end
	end

	setStatus("flinging " .. player.Name)
	eachFrame(showTruePosition, hold, hold, function()
		if not stillWanted() or result or rootOf(LocalPlayer) ~= myRoot then return true end
		local root = rootOf(player)
		if theirRoot.Parent and theirRoot.AssemblyLinearVelocity.Magnitude > FLUNG_SPEED and not fast then
			fast = true
			setStatus("flung, still speeding up " .. player.Name)
		end
		if theirRoot.Parent and theirRoot:IsGrounded() then
			result = "cannot fling someone seated or frozen:"
		elseif player.Parent ~= Players or (root and root ~= theirRoot) or (not root and not fast) then
			result = fast and "flung" or "lost"
		elseif not fast and os.clock() - started > FLING_PATIENCE then
			result = "could not move"
		elseif os.clock() - started > FLING_HOLD then
			result = "flung"
		end
	end)
	return (result or fast and "flung" or "let go of") .. " " .. player.Name
end

-- Your own character jumps around under them, so the camera looks at them instead. Returns how to undo it.
local function spectate(player)
	local camera = workspace.CurrentCamera
	local before = camera.CameraSubject
	local theirHumanoid = player.Character:FindFirstChildOfClass("Humanoid")
	camera.CameraSubject = theirHumanoid
	return function()
		-- The game or you may have picked something else to look at in the meantime.
		local current = workspace.CurrentCamera
		if current.CameraSubject ~= nil and current.CameraSubject ~= theirHumanoid then return end
		local mine = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
		current.CameraSubject = before and before.Parent and before or mine
	end
end

local latestRuns = {} -- per status label, so a run never overwrites what a newer one says there
-- use = { move, setStatus, spectate }: move holds on to them until it is done and returns what happened.
local function lockOnto(player, use)
	liftRun += 1
	local run = liftRun
	latestRuns[use.setStatus] = run
	local function stillWanted() return running() and liftRun == run end
	if not player then
		use.setStatus("pick a player first")
		return
	end
	if type(sethiddenproperty) ~= "function" then
		use.setStatus("your executor cannot do this")
		return
	end
	if not waitUntil(5, function() return not busy or not stillWanted() end) then
		use.setStatus("still returning you, try again")
		return
	end
	if not stillWanted() then
		if latestRuns[use.setStatus] == run then use.setStatus("off") end
		return
	end

	busy = true
	local result, myRoot, myHumanoid, stopSpectating, couldSit
	home, placedAt = nil, nil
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
		couldSit = myHumanoid:GetStateEnabled(Enum.HumanoidStateType.Seated)
		myHumanoid:SetStateEnabled(Enum.HumanoidStateType.Seated, false)
		myHumanoid.PlatformStand = true
		if use.spectate then stopSpectating = spectate(player) end
		result = use.move(player, myRoot, stillWanted)
	end)

	if myHumanoid then
		myHumanoid.PlatformStand = false
	end
	if myRoot and myRoot.Parent then pcall(lockTo, myRoot, nil) end
	local homeOk, homeError = pcall(returnHome, myRoot, home)
	if stopSpectating then pcall(stopSpectating) end
	if couldSit then myHumanoid:SetStateEnabled(Enum.HumanoidStateType.Seated, true) end
	busy = false
	if not ok or not homeOk then
		warn("[Andys Weld Hub]: " .. tostring(ok and homeError or err))
		result = "error, see console"
	end
	if latestRuns[use.setStatus] == run then use.setStatus(result) end
end

local LiftTarget = LiftSection:CreateDropdown({ Name = "Player to lift", Players = true })
local liftToggles = {}
local activeLift -- the toggle that is on; only one player can be lifted at a time

local function switchLift(toggle, target, use, on)
	if not on then
		if activeLift and activeLift.toggle == toggle then
			activeLift = nil
			liftRun += 1
		end
		return
	end
	local lift = { toggle = toggle }
	activeLift = lift
	for _, other in liftToggles do
		if other ~= toggle then other:Set(false, true) end
	end
	lockOnto(target:Get(), use)
	-- It ended by itself: lost, seated or nobody picked.
	if activeLift == lift then
		activeLift = nil
		if running() then toggle:Set(false, true) end
	end
end

for _, entry in {
	{ "Elevator", "elevator" },
	{ "Launch up", "launch" },
	{ "Control player", "control" },
	{ "Super jump", "superJump" },
	{ "Infinite jump", "infiniteJump" },
	{ "No jump", "noJump" },
} do
	local toggle
	local use = {
		setStatus = setLiftStatus,
		spectate = entry[2] == "control",
		move = function(player, myRoot, stillWanted) return carryPlayer(player, myRoot, entry[2], stillWanted) end,
	}
	toggle = LiftSection:CreateToggle({
		Name = entry[1],
		Callback = function(on) task.spawn(switchLift, toggle, LiftTarget, use, on) end,
	})
	table.insert(liftToggles, toggle)
end
FitAvatar = LiftSection:CreateToggle({
	Name = "Fit to avatar",
	Description = "For R6 players, jumps and the fling. R15 lifts always measure",
	Default = true,
	Flag = "FitAvatar",
})
LiftHeight = LiftSection:CreateSlider({
	Name = "Elevator height",
	Min = 10, Max = 500, Default = 50, Step = 10, Suffix = " studs",
	Flag = "LiftHeight",
})
ControlSpeed = LiftSection:CreateSlider({
	Name = "Control speed",
	Min = 5, Max = 40, Default = 10, Step = 1, Suffix = " studs/s",
	Flag = "ControlSpeed",
})
LaunchPower = LiftSection:CreateSlider({
	Name = "Super jump power",
	Min = 60, Max = 1000, Default = 150, Step = 10, Suffix = " studs/s",
	Flag = "LaunchPower",
})
LiftStatus = LiftSection:CreateLabel("Player lift: locks your character to them")

do
	local FlingSection = LiftTab:CreateSection("Mega fling")
	local FlingStatus
	local function setFlingStatus(text)
		if running() then FlingStatus:SetText("Mega fling: " .. text) end
	end
	local FlingTarget = FlingSection:CreateDropdown({ Name = "Player to fling", Players = true })
	local use = {
		setStatus = setFlingStatus,
		move = function(player, myRoot, stillWanted) return flingAway(player, myRoot, stillWanted, setFlingStatus) end,
	}
	local toggle
	toggle = FlingSection:CreateToggle({
		Name = "Mega fling",
		Description = "Up to 10 seconds, then you are back",
		Callback = function(on) task.spawn(switchLift, toggle, FlingTarget, use, on) end,
	})
	table.insert(liftToggles, toggle)
	FlingStatus = FlingSection:CreateLabel("Mega fling: sends them so far away the map is gone")
end

Window:CreateTab({ Name = "Settings", Icon = "settings" }):CreateSettingsSection()
Window:LoadConfig()
