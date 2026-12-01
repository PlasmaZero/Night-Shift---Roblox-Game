local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")

local REVIVE_PASS_ID = 0
local BATTERY_PASS_ID = 0
local passes = { { id = REVIVE_PASS_ID, attribute = "HasRevive" }, { id = BATTERY_PASS_ID, attribute = "BatteryX2" } }
local Entitlements = {}

local function load(player)
	for _, pass in passes do
		if pass.id ~= 0 then
			task.spawn(function()
				for attempt = 1, 3 do
					if player.Parent ~= Players then
						return
					end
					local ok, owns = pcall(function()
						return MarketplaceService:UserOwnsGamePassAsync(player.UserId, pass.id)
					end)
					if ok then
						if owns and player.Parent == Players then
							player:SetAttribute(pass.attribute, true)
						end
						return
					end
					task.wait(attempt)
				end
			end)
		end
	end
end

function Entitlements.Start()
	if REVIVE_PASS_ID == 0 and BATTERY_PASS_ID == 0 then
		return
	end
	Players.PlayerAdded:Connect(load)
	for _, player in Players:GetPlayers() do
		load(player)
	end
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, id, purchased)
		if not purchased or player.Parent ~= Players then
			return
		end
		for _, pass in passes do
			if pass.id ~= 0 and id == pass.id then
				player:SetAttribute(pass.attribute, true)
			end
		end
	end)
end

function Entitlements.CanRevive(player)
	return REVIVE_PASS_ID ~= 0 and player:GetAttribute("HasRevive") == true
end

return Entitlements
