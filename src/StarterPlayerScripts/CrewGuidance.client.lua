local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
if playerGui:FindFirstChild("NightShiftCrewGuidance") then return end
local gui = Instance.new("ScreenGui")
gui.Name, gui.IgnoreGuiInset, gui.ResetOnSpawn = "NightShiftCrewGuidance", true, false
gui.DisplayOrder, gui.Parent = 1, playerGui

local orders = Instance.new("TextLabel")
orders.Name, orders.AnchorPoint = "RepairSites", Vector2.new(0.5, 0)
orders.Size, orders.BackgroundTransparency = UDim2.new(0.88, 0, 0, 32), 1
orders.Font, orders.TextColor3 = Enum.Font.GothamMedium, Color3.fromRGB(182, 216, 215)
orders.TextStrokeTransparency, orders.TextScaled, orders.TextWrapped = 0.4, true, true
orders.Text, orders.Visible, orders.Parent = "", false, gui
local size = Instance.new("UITextSizeConstraint")
size.MinTextSize, size.MaxTextSize, size.Parent = 10, 15, orders

-- Depth-tested door lettering only becomes visible on the last approach.
local lift = Instance.new("BillboardGui")
lift.Name, lift.Size = "OpenLiftSign", UDim2.fromOffset(108, 24)
lift.StudsOffsetWorldSpace, lift.MaxDistance = Vector3.new(0, 1.3, 0), 38
lift.AlwaysOnTop, lift.LightInfluence, lift.Enabled = false, 0, false
lift.ResetOnSpawn, lift.Parent = false, playerGui
local sign = Instance.new("TextLabel")
sign.Size, sign.BackgroundTransparency = UDim2.fromScale(1, 1), 0.22
sign.BackgroundColor3, sign.TextColor3 = Color3.fromRGB(12, 27, 26), Color3.fromRGB(172, 242, 203)
sign.BorderSizePixel, sign.Font, sign.TextSize = 0, Enum.Font.GothamBold, 14
sign.Text, sign.Parent = "LIFT OPEN", lift

local pods = {}
local phase, session, character, hiddenConnection
local pending, retrying = false, false
local queue

local function visibleOwner(root)
	local closest, distance
	for pod in pairs(pods) do
		if pod:GetAttribute("Occupied") and pod:IsDescendantOf(workspace) then
			local owner = pod:GetAttribute("OccupantUserId")
			if owner == player.UserId then return pod end
			-- Earlier places anchor the hidden avatar directly at the occupied pod.
			if owner == nil and root then
				local d = (root.Position - pod.Position).Magnitude
				if d <= 1 and (not distance or d < distance) then closest, distance = pod, d end
			end
		end
	end
	return closest
end

local function update()
	local crew = player:GetAttribute("RoundRole") == "Crew" and character ~= nil
	local hidden = character and character:GetAttribute("Hidden") == true
	local show = crew and not hidden and session == nil
	local line = workspace:GetAttribute("CrewRepairSites") or ""
	orders.Text = line
	orders.Position = UDim2.fromScale(0.5, workspace:GetAttribute("Blackout") and 0.205 or 0.158)
	orders.Visible = show and phase == "TASKS" and line ~= ""
	lift.Enabled = show and phase == "ESCAPE" and lift.Adornee ~= nil

	local own
	if crew and hidden then
		own = visibleOwner(character:FindFirstChild("HumanoidRootPart"))
		if not own and not retrying then
			retrying = true
			task.delay(0.2, function() retrying = false; queue() end)
		end
	end
	for pod, entry in pairs(pods) do
		local prompt = pod:FindFirstChild("PodPrompt")
		if prompt and prompt:IsA("ProximityPrompt") and pod:IsDescendantOf(workspace) then
			if entry.prompt ~= prompt then
				entry.prompt, entry.original = prompt, prompt.Enabled
			end
			local usable = crew and ((hidden and pod == own) or (not hidden and not pod:GetAttribute("Occupied")))
			local enabled = entry.original and usable
			if prompt.Enabled ~= enabled then prompt.Enabled = enabled end
		end
	end
end
queue = function()
	if pending then return end
	pending = true
	task.defer(function() pending = false; update() end)
end

local function track(pod)
	if pods[pod] or not pod:IsA("BasePart") then return end
	local function changed(child) if child.Name == "PodPrompt" then queue() end end
	pods[pod] = { connections = {
		pod:GetAttributeChangedSignal("Occupied"):Connect(queue),
		pod:GetAttributeChangedSignal("OccupantUserId"):Connect(queue),
		pod.ChildAdded:Connect(changed), pod.ChildRemoved:Connect(changed),
		pod.AncestryChanged:Connect(queue),
	} }
	queue()
end
local function untrack(pod)
	local entry = pods[pod]
	if not entry then return end
	for _, connection in ipairs(entry.connections) do connection:Disconnect() end
	if entry.prompt and entry.prompt.Parent then entry.prompt.Enabled = entry.original end
	pods[pod] = nil
	queue()
end

local function bindCharacter(nextCharacter)
	if hiddenConnection then hiddenConnection:Disconnect(); hiddenConnection = nil end
	character, session = nextCharacter, nil
	if character then hiddenConnection = character:GetAttributeChangedSignal("Hidden"):Connect(queue) end
	queue()
end

local function locateLift()
	local facility = workspace:FindFirstChild("Facility")
	local light = facility and facility:FindFirstChild("ElevatorLight", true)
	if light and light:IsA("BasePart") then
		lift.Adornee = light
	else
		local zone = workspace:FindFirstChild("ExitZone")
		lift.Adornee = zone and zone:IsA("BasePart") and zone or nil
	end
	queue()
end

local function readRound()
	local snapshot = workspace:GetAttribute("RoundState")
	local ok, state = pcall(HttpService.JSONDecode, HttpService, snapshot or "")
	phase = ok and type(state) == "table" and state.phase or nil
	if phase ~= "TASKS" then session = nil end
	if phase == "ESCAPE" then locateLift() else lift.Adornee = nil; queue() end
end

CollectionService:GetInstanceAddedSignal("HidingSpot"):Connect(track)
CollectionService:GetInstanceRemovedSignal("HidingSpot"):Connect(untrack)
for _, pod in ipairs(CollectionService:GetTagged("HidingSpot")) do track(pod) end
player.CharacterAdded:Connect(bindCharacter)
player.CharacterRemoving:Connect(function(leaving) if leaving == character then bindCharacter(nil) end end)
player:GetAttributeChangedSignal("RoundRole"):Connect(queue)
workspace:GetAttributeChangedSignal("RoundState"):Connect(readRound)
workspace:GetAttributeChangedSignal("CrewRepairSites"):Connect(queue)
workspace:GetAttributeChangedSignal("Blackout"):Connect(queue)
local function liftChanged(obj)
	if phase == "ESCAPE" and (obj.Name == "ElevatorLight" or obj.Name == "ExitZone") then
		task.defer(locateLift)
	end
end
workspace.DescendantAdded:Connect(liftChanged)
workspace.DescendantRemoving:Connect(liftChanged)
bindCharacter(player.Character)
readRound()

local updates = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("TaskUpdate")
updates.OnClientEvent:Connect(function(action, data)
	if type(data) ~= "table" then return end
	if action == "begin" then session = data.sessionId
	elseif (action == "done" or action == "cancel") and data.sessionId == session then session = nil end
	queue()
end)
