local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local flashlightToggle = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("FlashlightToggle")
local player = Players.LocalPlayer
local camera

local origin = Instance.new("Part")
origin.Name = "FlashlightBeamOrigin"
origin.Size = Vector3.new(0.2, 0.2, 0.2)
origin.Anchored = true
origin.CanCollide = false
origin.CanQuery = false
origin.CanTouch = false
origin.Transparency = 1
origin.Parent = workspace

local spot = Instance.new("SpotLight")
spot.Face = Enum.NormalId.Front
spot.Angle = 42
spot.Range = 48
spot.Brightness = 2.6
spot.Shadows = true
spot.Enabled = false
spot.Parent = origin

local click = Instance.new("Sound")
click.SoundId = "rbxasset://sounds/snap.mp3"
click.Volume = 0.5
click.Parent = origin

player:GetAttributeChangedSignal("FlashlightOn"):Connect(function()
	if player:GetAttribute("RoundRole") == "Crew" and origin.Parent then
		click:Play()
	end
end)

local function toggle(_, inputState)
	if inputState == Enum.UserInputState.Begin then
		flashlightToggle:FireServer(player:GetAttribute("FlashlightOn") ~= true)
	end
	return Enum.ContextActionResult.Sink
end

local function updateControl()
	if player:GetAttribute("RoundRole") == "Crew" then
		ContextActionService:BindAction("NightShiftFlashlight", toggle, true, Enum.KeyCode.F, Enum.KeyCode.ButtonY)
		ContextActionService:SetTitle("NightShiftFlashlight", "LIGHT")
		ContextActionService:SetPosition("NightShiftFlashlight", UDim2.new(1, -165, 1, -205))
	else
		ContextActionService:UnbindAction("NightShiftFlashlight")
	end
end

player:GetAttributeChangedSignal("RoundRole"):Connect(updateControl)
updateControl()

RunService:BindToRenderStep("NightShiftFlashlight", Enum.RenderPriority.Camera.Value + 1, function(dt)
	local current = workspace.CurrentCamera
	if not current then
		return
	end
	local target = current.CFrame * CFrame.new(0.7, -0.6, 0)
	if current ~= camera then
		camera = current
		origin.CFrame = target
	else
		local alpha = if GuiService.ReducedMotionEnabled then 1 else 1 - 0.5 ^ (dt * 14)
		origin.CFrame = origin.CFrame:Lerp(target, alpha)
	end

	local character = player.Character
	local head = character and character:FindFirstChild("Head")
	local shared = head and head:FindFirstChild("SharedFlashlight")
	if shared and shared.Brightness ~= 0 then
		shared.Brightness = 0 -- teammates still see their copy of this light
	end
	spot.Enabled = player:GetAttribute("FlashlightOn") == true and player:GetAttribute("RoundRole") == "Crew"
	spot.Brightness = 2.6 * math.clamp((player:GetAttribute("Battery") or 100) / 22, 0.28, 1)
end)
