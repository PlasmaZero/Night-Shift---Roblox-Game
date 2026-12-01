local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local lookDirection = remotes:WaitForChild("LookDirection")
local decoyRequest = remotes:WaitForChild("DecoyRequest")
local hintVersion = 0

decoyRequest.OnClientEvent:Connect(function()
	hintVersion += 1
	local version = hintVersion
	player:SetAttribute("DecoyAimHint", true)
	task.delay(1.6, function()
		if hintVersion == version then
			player:SetAttribute("DecoyAimHint", nil)
		end
	end)
end)

local function deploy(_, inputState)
	if inputState == Enum.UserInputState.Begin and player:GetAttribute("DecoyReady") == true then
		decoyRequest:FireServer()
	end
	return Enum.ContextActionResult.Sink
end

local function updateControl()
	if player:GetAttribute("RoundRole") == "Crew" then
		ContextActionService:BindAction("NightShiftDecoy", deploy, true, Enum.KeyCode.G, Enum.KeyCode.DPadUp)
		ContextActionService:SetTitle("NightShiftDecoy", "DECOY")
		ContextActionService:SetPosition("NightShiftDecoy", UDim2.new(1, -90, 1, -205))
	else
		ContextActionService:UnbindAction("NightShiftDecoy")
	end
end

player:GetAttributeChangedSignal("RoundRole"):Connect(updateControl)
updateControl()

local sinceSample = 0
RunService:BindToRenderStep("NightShiftLook", Enum.RenderPriority.Camera.Value + 1, function(dt)
	sinceSample += dt
	local camera = workspace.CurrentCamera
	if sinceSample >= 0.1 and camera and player:GetAttribute("RoundRole") == "Crew" then
		sinceSample %= 0.1
		lookDirection:FireServer(camera.CFrame.LookVector)
	end
end)
