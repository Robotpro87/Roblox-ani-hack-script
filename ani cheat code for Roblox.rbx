local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

-- Configuration --
local MAX_ALLOWED_WALKSPEED = 35 -- Slightly above default 16 + potential buffs
local MAX_ALLOWED_JUMPPOWER = 70 -- Slightly above default 50 + potential buffs
local MAX_TELEPORT_DISTANCE_SQ = (100 * 100) -- Max distance squared player can move in CHECK_INTERVAL (100 studs)
local CHECK_INTERVAL = 0.5 -- How often to check (in seconds)
local VIOLATION_THRESHOLD = 10 -- How many violations before kicking
local KICK_MESSAGE = "You have been kicked for suspected cheating."
-------------------

local playerViolations = {}
local lastPlayerPositions = {}
local characterConnections = {} -- Store connections to disconnect later

local function resetViolations(player)
	if player then
		playerViolations[player] = 0
		print("AntiCheat: Reset violations for", player.Name)
	end
end

local function incrementViolations(player, amount, reason)
	if not player or not player:IsDescendantOf(Players) then return end -- Player left or invalid

	playerViolations[player] = (playerViolations[player] or 0) + amount
	print("AntiCheat: Violation for", player.Name, "-", reason, "- Total:", playerViolations[player])

	if playerViolations[player] >= VIOLATION_THRESHOLD then
		warn("AntiCheat: Kicking", player.Name, "for reaching violation threshold.")
		-- Disconnect checks before kicking to prevent errors
		if characterConnections[player] then
			for _, conn in characterConnections[player] do
				conn:Disconnect()
			end
			characterConnections[player] = nil
		end
		player:Kick(KICK_MESSAGE)
		-- No need to clean up data here, PlayerRemoving will handle it
	end
end

local function checkCharacter(player, character)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local rootPart = character:FindFirstChild("HumanoidRootPart")

	if not humanoid or not rootPart then
		-- Wait a moment in case they haven't loaded yet
		task.wait(1)
		humanoid = character:FindFirstChildOfClass("Humanoid")
		rootPart = character:FindFirstChild("HumanoidRootPart")
		if not humanoid or not rootPart then
			warn("AntiCheat: Could not find Humanoid or HumanoidRootPart for", player.Name)
			return -- Cannot monitor without these
		end
	end

	-- Initialize position tracking
	lastPlayerPositions[player] = rootPart.Position

	-- Disconnect previous connections if character respawned
	if characterConnections[player] then
		for _, conn in characterConnections[player] do
			conn:Disconnect()
		end
	end
	characterConnections[player] = {} -- Reset connections table for this character

	-- Periodic Check Loop (using task.spawn to avoid yielding PlayerAdded)
	local checkActive = true
	task.spawn(function()
		while checkActive and character and character.Parent and humanoid and humanoid.Health > 0 do
			-- Speed Check
			if humanoid.WalkSpeed > MAX_ALLOWED_WALKSPEED then
				incrementViolations(player, 2, "WalkSpeed too high")
			end
			-- More robust speed check using velocity (catches flinging/velocity exploits better)
			local currentVelocity = rootPart.AssemblyLinearVelocity
			local horizontalVelocity = Vector3.new(currentVelocity.X, 0, currentVelocity.Z)
			-- Allow slightly higher velocity than walkspeed for slopes/momentum
			if horizontalVelocity.Magnitude > (humanoid.WalkSpeed * 1.5) + 5 then
                 -- Check if player is actually moving on the ground or in a vehicle first
                 -- This basic check doesn't account for vehicles or being launched legitimately
                 -- Add more context checks here if needed
                 -- For now, only increment if WalkSpeed itself isn't also high (avoids double penalty)
                 if humanoid.WalkSpeed <= MAX_ALLOWED_WALKSPEED then
                    incrementViolations(player, 1, "Excessive horizontal velocity")
                 end
			end


			-- Jump Power Check
			if humanoid.JumpPower > MAX_ALLOWED_JUMPPOWER then
				incrementViolations(player, 2, "JumpPower too high")
			end
            -- Jump Height Check (alternative/additional)
            -- if humanoid.JumpHeight > MAX_ALLOWED_JUMPHEIGHT then
            --     incrementViolations(player, 2, "JumpHeight too high")
            -- end

			-- Teleport Check
			local currentPos = rootPart.Position
			local lastPos = lastPlayerPositions[player]
			if lastPos then
				local distanceSq = (currentPos - lastPos).Magnitude -- Using Magnitude directly is fine here
                -- Check if distance moved in CHECK_INTERVAL is suspicious
				if distanceSq > (MAX_TELEPORT_DISTANCE_SQ ^ 0.5) * CHECK_INTERVAL * 2 then -- Allow double the expected max distance per interval
                    -- Add checks here for legitimate teleports if your game has them
                    -- e.g., check if player used a teleporter pad recently
					incrementViolations(player, 3, "Suspected teleport/lag switch")
				end
			end
			lastPlayerPositions[player] = currentPos -- Update last position

			task.wait(CHECK_INTERVAL)
		end
		checkActive = false -- Stop loop if character removed or died
        print("AntiCheat: Stopped monitoring character for", player.Name)
	end)

	-- Monitor property changes directly for immediate detection
	table.insert(characterConnections[player], humanoid:GetPropertyChangedSignal("WalkSpeed"):Connect(function()
		if humanoid.WalkSpeed > MAX_ALLOWED_WALKSPEED then
			incrementViolations(player, 2, "WalkSpeed changed too high")
		end
	end))

	table.insert(characterConnections[player], humanoid:GetPropertyChangedSignal("JumpPower"):Connect(function()
		if humanoid.JumpPower > MAX_ALLOWED_JUMPPOWER then
			incrementViolations(player, 2, "JumpPower changed too high")
		end
	end))
    -- table.insert(characterConnections[player], humanoid:GetPropertyChangedSignal("JumpHeight"):Connect(function()
	-- 	if humanoid.JumpHeight > MAX_ALLOWED_JUMPHEIGHT then
	-- 		incrementViolations(player, 2, "JumpHeight changed too high")
	-- 	end
	-- end))

	-- Stop checks when character is removed or humanoid dies
	table.insert(characterConnections[player], character.AncestryChanged:Connect(function(_, parent)
		if not parent then
			checkActive = false
		end
	end))
    table.insert(characterConnections[player], humanoid.Died:Connect(function()
        checkActive = false
    end))

end

local function onPlayerAdded(player)
	print("AntiCheat: Monitoring player", player.Name)
	resetViolations(player) -- Reset violations on join/rejoin

	-- Handle character spawning
	player.CharacterAdded:Connect(function(character)
        print("AntiCheat: Character added for", player.Name)
		-- Wait a brief moment for parts to load potentially
		task.wait(0.5)
		checkCharacter(player, character)
	end)

	-- Handle initial character if already exists
	if player.Character then
        print("AntiCheat: Initial character found for", player.Name)
        task.wait(0.5)
		checkCharacter(player, player.Character)
	end
end

local function onPlayerRemoving(player)
	print("AntiCheat: Player removing", player.Name)
	-- Clean up data and connections
	if characterConnections[player] then
		for _, conn in characterConnections[player] do
			conn:Disconnect()
		end
		characterConnections[player] = nil
	end
	playerViolations[player] = nil
	lastPlayerPositions[player] = nil
end

-- Connect to player events
Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(onPlayerRemoving)

-- Handle players already in the game when the script starts
for _, player in Players:GetPlayers() do
	task.spawn(onPlayerAdded, player) -- Use task.spawn to avoid delaying script startup
end

print("AntiCheat: Server script loaded and running.")



