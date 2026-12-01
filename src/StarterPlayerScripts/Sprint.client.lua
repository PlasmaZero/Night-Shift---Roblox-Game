--[[
	Sprint (LocalScript -> StarterPlayerScripts)
	Hold Shift (or the on-screen RUN button on mobile) to request sprinting.
	The server (SprintService.server.lua) owns the actual speed and stamina —
	this script only sends intent, and the HUD renders the stamina bar from
	the replicated "Stamina" attribute.
]]

local ContextActionService = game:GetService("ContextActionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SprintRequest = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("SprintRequest")

local function onSprintAction(_, inputState)
	if inputState == Enum.UserInputState.Begin then
		SprintRequest:FireServer(true)
	elseif inputState == Enum.UserInputState.End or inputState == Enum.UserInputState.Cancel then
		SprintRequest:FireServer(false)
	end
	return Enum.ContextActionResult.Pass -- don't swallow movement input
end

ContextActionService:BindAction("NightShiftSprint", onSprintAction, true, Enum.KeyCode.LeftShift, Enum.KeyCode.RightShift, Enum.KeyCode.ButtonL3)
ContextActionService:SetTitle("NightShiftSprint", "RUN")
ContextActionService:SetPosition("NightShiftSprint", UDim2.new(1, -165, 1, -132))
