--[[
	Monetization (Script -> ServerScriptService)
	The three products from the launch plan (docs/BuildGuide.md §7), fully
	wired but DISABLED until you paste real ids below — with every id at 0
	this script does nothing at all.

	  REVIVE_PASS_ID (Game Pass, ~99 R$)
	    One revive per night: the owner gets back up where they died a few
	    seconds after the kill (the jumpscare still plays). Unused on nights
	    where everyone wipes — a FAILED night restarts as usual.

	  BATTERY_PASS_ID (Game Pass, ~149 R$)
	    2x flashlight battery: sets the "BatteryX2" attribute on the player;
	    Flashlight.client.lua halves its drain when it sees it.

	  SKIP_NIGHT_PRODUCT_ID (Developer Product, ~75 R$, consumable)
	    Instantly completes the task phase via _G.SkipNight() — the buyer
	    still has to survive the escape run. Prompt it from a shop UI with
	    MarketplaceService:PromptProductPurchase(player, id); this script
	    owns the receipt. Note: buying outside the task phase grants nothing.

	Create the passes/products on your game's Creator Hub page, then paste
	the ids. Never sell "the entity can't kill you" — see the BuildGuide.
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")

local REVIVE_PASS_ID = 0 -- Game Pass id, 0 = off
local BATTERY_PASS_ID = 0 -- Game Pass id, 0 = off
local SKIP_NIGHT_PRODUCT_ID = 0 -- Developer Product id, 0 = off

local REVIVE_DELAY = 3.5 -- seconds after death (lets the jumpscare land)

local ownership = {} -- [player] = { [passId] = bool }
local lastReviveNight = {} -- [player] = night the free revive was spent on

local function gameState()
	return _G.GameState or { Night = 0, Phase = "PREP", Active = false }
end

local function ownsPass(player, passId)
	if passId == 0 then
		return false
	end
	local cache = ownership[player]
	if not cache then
		return false
	end
	if cache[passId] == nil then
		local ok, owns = pcall(function()
			return MarketplaceService:UserOwnsGamePassAsync(player.UserId, passId)
		end)
		cache[passId] = ok and owns or false
	end
	return cache[passId]
end

-- ------------------------------ revive pass --------------------------------

local function tryRevive(player, deathCFrame)
	local diedOnNight = gameState().Night
	if lastReviveNight[player] == diedOnNight or not ownsPass(player, REVIVE_PASS_ID) then
		return
	end
	lastReviveNight[player] = diedOnNight

	task.wait(REVIVE_DELAY)
	-- still the same live night? (a wipe/night-end respawns everyone anyway)
	local state = gameState()
	if not player.Parent or not state.Active or state.Night ~= diedOnNight then
		return
	end
	player:LoadCharacter()
	local char = player.Character or player.CharacterAdded:Wait()
	task.wait() -- let the character finish assembling before moving it
	char:PivotTo(deathCFrame + Vector3.new(0, 3, 0))
	print("[Monetization] Revived " .. player.Name)
end

local function watchPlayer(player)
	ownership[player] = {}

	player.CharacterAdded:Connect(function(char)
		local humanoid = char:WaitForChild("Humanoid")
		humanoid.Died:Connect(function()
			if REVIVE_PASS_ID ~= 0 then
				local root = char:FindFirstChild("HumanoidRootPart")
				task.spawn(tryRevive, player, root and root.CFrame or CFrame.new(0, 4, -44))
			end
		end)
	end)

	if BATTERY_PASS_ID ~= 0 then
		task.spawn(function()
			if ownsPass(player, BATTERY_PASS_ID) then
				player:SetAttribute("BatteryX2", true)
			end
		end)
	end
end

Players.PlayerAdded:Connect(watchPlayer)
for _, player in Players:GetPlayers() do
	watchPlayer(player)
end
Players.PlayerRemoving:Connect(function(player)
	ownership[player] = nil
	lastReviveNight[player] = nil
end)

-- grant a pass the moment it's bought in-game, no rejoin needed
MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, purchased)
	if purchased and ownership[player] then
		ownership[player][passId] = true
		if passId == BATTERY_PASS_ID then
			player:SetAttribute("BatteryX2", true)
		end
	end
end)

-- ---------------------------- skip night product ---------------------------
-- Only claim the game-wide ProcessReceipt callback when actually configured.

if SKIP_NIGHT_PRODUCT_ID ~= 0 then
	MarketplaceService.ProcessReceipt = function(receiptInfo)
		if receiptInfo.ProductId ~= SKIP_NIGHT_PRODUCT_ID then
			warn("[Monetization] Receipt for unknown product " .. receiptInfo.ProductId)
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		if not (_G.SkipNight and _G.SkipNight()) then
			warn("[Monetization] Skip Night bought outside the task phase — nothing to skip")
		end
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
end
