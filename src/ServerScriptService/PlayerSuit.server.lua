--[[
	PlayerSuit (Script -> ServerScriptService)
	Every technician wears the HELIOS-7 night-shift suit. Applied fully
	server-side on every spawn, so it is what OTHER players see of you in
	multiplayer (your own suit is hidden by forced first person anyway):

	  - avatar accessories/clothing stripped, dark hazmat body colors
	  - faceless helmet with a glowing visor strip
	  - chest lamp with a soft light so teammates are findable in the dark
	  - back-mounted power cell
	  - holographic name tag (hidden from its owner, occluded by walls —
	    no wallhack nametags in a horror game)

	Each player gets a stable accent color from their UserId (visor, lamp,
	cell, and name tag all match), so crews can tell each other apart at a
	glance. Works with both R15 and R6 rigs.
]]

local Players = game:GetService("Players")

local SUIT_COLOR = Color3.fromRGB(44, 50, 62)
local SUIT_TRIM = Color3.fromRGB(26, 30, 40)

local ACCENTS = {
	Color3.fromRGB(70, 200, 255), -- cyan
	Color3.fromRGB(120, 255, 160), -- green
	Color3.fromRGB(255, 180, 70), -- amber
	Color3.fromRGB(200, 130, 255), -- violet
	Color3.fromRGB(255, 120, 130), -- coral
	Color3.fromRGB(250, 240, 120), -- yellow
}

local function accentFor(player)
	return ACCENTS[player.UserId % #ACCENTS + 1]
end

local function isAvatarDressing(inst)
	return inst:IsA("Accessory")
		or inst:IsA("Shirt")
		or inst:IsA("Pants")
		or inst:IsA("ShirtGraphic")
end

local function weldGear(char, base, size, cframe, color, material, name)
	local p = Instance.new("Part")
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = material or Enum.Material.Metal
	p.CanCollide = false
	p.CanQuery = false
	p.Massless = true
	p.Name = name
	p.Parent = char
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = base
	weld.Part1 = p
	weld.Parent = p
	return p
end

local function dress(player, char)
	local humanoid = char:WaitForChild("Humanoid", 10)
	local head = char:WaitForChild("Head", 10)
	if not humanoid or not head or not char.Parent then
		return
	end
	local torso = char:FindFirstChild("UpperTorso") or char:FindFirstChild("Torso") -- R15 / R6
	local accent = accentFor(player)

	-- our name tags replace the default overhead display
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff

	local function applyColors()
		local colors = char:FindFirstChildOfClass("BodyColors") or Instance.new("BodyColors")
		colors.HeadColor3 = SUIT_TRIM
		colors.TorsoColor3 = SUIT_COLOR
		colors.LeftArmColor3 = SUIT_COLOR
		colors.RightArmColor3 = SUIT_COLOR
		colors.LeftLegColor3 = SUIT_TRIM
		colors.RightLegColor3 = SUIT_TRIM
		colors.Parent = char
		local face = head:FindFirstChildOfClass("Decal")
		if face then
			face:Destroy() -- the helmet is faceless
		end
	end

	-- strip avatar dressing, now and whenever the avatar appearance streams
	-- in late (appearance loading can re-add clothing and reset body colors)
	for _, inst in char:GetChildren() do
		if isAvatarDressing(inst) then
			inst:Destroy()
		end
	end
	char.ChildAdded:Connect(function(inst)
		if isAvatarDressing(inst) then
			task.defer(function()
				inst:Destroy()
			end)
		end
		if inst:IsA("BodyColors") then
			task.defer(applyColors)
		end
	end)
	head.ChildAdded:Connect(function(inst)
		if inst:IsA("Decal") then
			task.defer(function()
				inst:Destroy()
			end)
		end
	end)
	applyColors()

	if char:FindFirstChild("SuitHelmet") then
		return -- gear already fitted (re-dress calls only refresh colors)
	end

	-- helmet shell + visor strip
	local shell = weldGear(char, head, head.Size + Vector3.new(0.25, 0.2, 0.25), head.CFrame, SUIT_TRIM, Enum.Material.Metal, "SuitHelmet")
	shell.CanQuery = false
	weldGear(
		char,
		head,
		Vector3.new(head.Size.X * 0.85, 0.28, 0.12),
		head.CFrame * CFrame.new(0, 0.12, -head.Size.Z / 2 - 0.2),
		accent,
		Enum.Material.Neon,
		"SuitVisor"
	)

	if torso then
		-- chest lamp: a soft glow that marks teammates across a dark room
		local lamp = weldGear(
			char,
			torso,
			Vector3.new(0.5, 0.5, 0.12),
			torso.CFrame * CFrame.new(0.45, 0.45, -torso.Size.Z / 2 - 0.08),
			accent,
			Enum.Material.Neon,
			"SuitLamp"
		)
		local light = Instance.new("PointLight")
		light.Color = accent
		light.Range = 7
		light.Brightness = 0.35
		light.Shadows = false
		light.Parent = lamp
		-- back-mounted power cell
		local pack = weldGear(
			char,
			torso,
			Vector3.new(1.5, 1.9, 0.55),
			torso.CFrame * CFrame.new(0, 0, torso.Size.Z / 2 + 0.3),
			SUIT_TRIM,
			Enum.Material.Metal,
			"SuitPack"
		)
		weldGear(char, pack, Vector3.new(0.25, 1.4, 0.1), pack.CFrame * CFrame.new(-0.45, 0, 0.3), accent, Enum.Material.Neon, "SuitCell")
	end

	-- holographic name tag: occluded by geometry, invisible to its owner
	local tag = Instance.new("BillboardGui")
	tag.Name = "SuitNameTag"
	tag.Adornee = head
	tag.Size = UDim2.new(4, 0, 0.9, 0)
	tag.StudsOffset = Vector3.new(0, 2.1, 0)
	tag.MaxDistance = 55
	tag.AlwaysOnTop = false
	tag.LightInfluence = 0
	tag.PlayerToHideFrom = player
	tag.Parent = head
	local tagText = Instance.new("TextLabel")
	tagText.Size = UDim2.fromScale(1, 1)
	tagText.BackgroundTransparency = 1
	tagText.Font = Enum.Font.Code
	tagText.TextScaled = true
	tagText.Text = player.DisplayName
	tagText.TextColor3 = accent
	tagText.TextTransparency = 0.25
	tagText.TextStrokeTransparency = 0.85
	tagText.Parent = tag
end

local function watchPlayer(player)
	player.CharacterAdded:Connect(function(char)
		task.spawn(dress, player, char)
	end)
	player.CharacterAppearanceLoaded:Connect(function(char)
		task.spawn(dress, player, char) -- refresh colors after the avatar loads over us
	end)
	if player.Character then
		task.spawn(dress, player, player.Character)
	end
end

Players.PlayerAdded:Connect(watchPlayer)
for _, player in Players:GetPlayers() do
	watchPlayer(player)
end
