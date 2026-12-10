repeat task.wait() until (game:IsLoaded());
for i,v in pairs(getconnections(game:GetService('Players').LocalPlayer.Idled)) do
    v:Disable();
end;


-- StarterPlayerScripts/PerfectAutoGems.client.lua
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

-- State & Cleanup
local enabled = true
local unloaded = false
local storyLosses = 0
local infRunsLeft = 0
local lastStoryStart = 0
local lastRaidStart = 0
local currentRaidBoss = nil
local currentRaidDiff = nil
local connections: { RBXScriptConnection } = {}

-- Minimal Control UI (created first so it always shows above HUD/TopBar)
local existingGui = playerGui:FindFirstChild("AutoGemsControlUI")
if existingGui then
	existingGui:Destroy()
end

local gui = Instance.new("ScreenGui")
gui.Name = "AutoGemsControlUI"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 999
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = playerGui

local frame = Instance.new("Frame")
frame.Size = UDim2.fromOffset(210, 44)
frame.Position = UDim2.new(0.5, -105, 0, 56)
frame.BackgroundColor3 = Color3.fromRGB(22, 24, 34)
frame.BorderSizePixel = 0
frame.Active = true
frame.Parent = gui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 8)
corner.Parent = frame

local toggleBtn = Instance.new("TextButton")
toggleBtn.Size = UDim2.fromOffset(115, 34)
toggleBtn.Position = UDim2.fromOffset(5, 5)
toggleBtn.Font = Enum.Font.GothamBold
toggleBtn.TextSize = 14
toggleBtn.TextColor3 = Color3.new(1, 1, 1)
toggleBtn.Active = true
toggleBtn.Parent = frame

local toggleCorner = Instance.new("UICorner")
toggleCorner.CornerRadius = UDim.new(0, 6)
toggleCorner.Parent = toggleBtn

local unloadBtn = Instance.new("TextButton")
unloadBtn.Size = UDim2.fromOffset(80, 34)
unloadBtn.Position = UDim2.fromOffset(125, 5)
unloadBtn.BackgroundColor3 = Color3.fromRGB(185, 55, 65)
unloadBtn.Font = Enum.Font.GothamBold
unloadBtn.TextSize = 14
unloadBtn.TextColor3 = Color3.new(1, 1, 1)
unloadBtn.Text = "UNLOAD"
unloadBtn.Active = true
unloadBtn.Parent = frame

local unloadCorner = Instance.new("UICorner")
unloadCorner.CornerRadius = UDim.new(0, 6)
unloadCorner.Parent = unloadBtn

local function refreshUI()
	toggleBtn.Text = enabled and "AUTO: ON" or "AUTO: OFF"
	toggleBtn.BackgroundColor3 = enabled and Color3.fromRGB(45, 165, 95) or Color3.fromRGB(95, 100, 115)
end
refreshUI()

local TOGGLE_KEY = Enum.KeyCode.F6
local StoryUI, UI = nil, nil
local origStoryOnEnd = nil
local origUIDefeat = nil

local function unload()
	if unloaded then
		return
	end
	unloaded = true
	enabled = false
	if StoryUI and origStoryOnEnd then
		StoryUI.OnEnd = origStoryOnEnd
	end
	if UI and origUIDefeat then
		UI.Defeat = origUIDefeat
	end
	for _, conn in ipairs(connections) do
		conn:Disconnect()
	end
	table.clear(connections)
	if gui then
		gui:Destroy()
	end
end

-- Drag support (PC & Mobile touch)
local dragging = false
local dragStart, startPos
table.insert(connections, frame.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		dragging = true
		dragStart = input.Position
		startPos = frame.Position
	end
end))
table.insert(connections, UserInputService.InputChanged:Connect(function(input)
	if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
		local delta = input.Position - dragStart
		frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
	end
end))
table.insert(connections, UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		dragging = false
	end
end))

table.insert(connections, toggleBtn.Activated:Connect(function()
	enabled = not enabled
	refreshUI()
end))

table.insert(connections, unloadBtn.Activated:Connect(unload))

table.insert(connections, UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if not gameProcessed and input.KeyCode == TOGGLE_KEY then
		enabled = not enabled
		refreshUI()
	end
end))

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Client = ReplicatedStorage:WaitForChild("Client")

local Net = require(Shared:WaitForChild("Net"))
local Defs = require(Shared:WaitForChild("Defs"))
local Meta = require(Shared:WaitForChild("Meta"))
local Balance = require(Shared:WaitForChild("Balance"))
local Tavern = require(Shared:WaitForChild("Tavern"))
local Elements = require(Shared:WaitForChild("Elements"))
local Pets = require(Shared:WaitForChild("Pets"))
local Story = require(Shared:WaitForChild("Story"))
local Equip = require(Shared:WaitForChild("Equip"))
local Raid = require(Shared:WaitForChild("Raid"))
local Crests = require(Shared:WaitForChild("Crests"))
local BannerUI = require(Client:WaitForChild("BannerUI"))
local TutorialUI = require(Client:WaitForChild("TutorialUI"))
StoryUI = require(Client:WaitForChild("StoryUI"))
local RaidUI = require(Client:WaitForChild("RaidUI"))
UI = require(Client:WaitForChild("UI"))

-- External config override (_G.AutoConfig or getgenv().AutoConfig)
local userCfg = {}
pcall(function()
	local env = (typeof(getgenv) == "function" and getgenv()) or _G
	if type(env.AutoConfig) == "table" then
		userCfg = env.AutoConfig
	end
end)
local function cfg(key: string, default: any): any
	if userCfg[key] ~= nil then
		return userCfg[key]
	end
	return default
end

-- Config toggles
local LOOP_INTERVAL = cfg("LOOP_INTERVAL", 2)
local ENABLE_AUTO_INF = cfg("ENABLE_AUTO_INF", true)
local ENABLE_AUTO_STORY = cfg("ENABLE_AUTO_STORY", true)
local ENABLE_AUTO_RAID = cfg("ENABLE_AUTO_RAID", true)
local RAID_DIFFICULTY: any = cfg("RAID_DIFFICULTY", "auto") -- "auto" | 1 (Normal) | 2 (Nightmare) | 3 (Abyss)
local MIN_PLAYER_LEVEL_FOR_RAID = cfg("MIN_PLAYER_LEVEL_FOR_RAID", 25)
local RAID_POWER_MULT = cfg("RAID_POWER_MULT", 1.0)
local STORY_AUTO_MODE: any = cfg("STORY_AUTO_MODE", true) -- true | "repeat"
local MAX_STORY_LOSSES = cfg("MAX_STORY_LOSSES", 2)
local storyWaitPower = 0 -- Nếu > 0: đi Infinite tới khi TeamPower >= storyWaitPower mới quay lại Story

-- Hook StoryUI.OnEnd & UI.Defeat to track Story deaths & Infinite runs
origStoryOnEnd = StoryUI.OnEnd
origUIDefeat = UI.Defeat

StoryUI.OnEnd = function(res, ...)
	if enabled and not unloaded and type(res) == "table" then
		lastStoryStart = os.clock() -- Give storyAuto time to auto-advance without restarting
		if res.win then
			storyLosses = 0
			storyWaitPower = 0
		else
			storyLosses += 1
			if storyLosses >= MAX_STORY_LOSSES then
				local d = UI and UI.Data and UI.Data()
				local curP = (type(d) == "table") and Meta.TeamPower(d) or 0
				-- Farm Infinite until TeamPower grows at least +10% (min +500)
				storyWaitPower = math.floor(curP * 1.1) + 500
			end
		end
	end
	return origStoryOnEnd(res, ...)
end

UI.Defeat = function(res, ...)
	return origUIDefeat(res, ...)
end
local ENABLE_GUILD_QUESTS = cfg("ENABLE_GUILD_QUESTS", true)
local ENABLE_DAILY_CLAIMS = cfg("ENABLE_DAILY_CLAIMS", true)
local ENABLE_TEAM_OPTIMIZE = cfg("ENABLE_TEAM_OPTIMIZE", true)
local ENABLE_TAVERN = cfg("ENABLE_TAVERN", true)
local ENABLE_OPEN_PETS = cfg("ENABLE_OPEN_PETS", true)
local AUTO_FUSE_PETS = cfg("AUTO_FUSE_PETS", true)
local ENABLE_EQUIP_BEST_PET = cfg("ENABLE_EQUIP_BEST_PET", true)
local ENABLE_EQUIP_BEST_GEAR = cfg("ENABLE_EQUIP_BEST_GEAR", true)
local AUTO_UPGRADE_EQUIPPED_GEAR = cfg("AUTO_UPGRADE_EQUIPPED_GEAR", true)
local ENABLE_AUTO_REFORGE = cfg("ENABLE_AUTO_REFORGE", true) -- Tự dùng Ore để Reforge đồ Legendary+ đang mặc trên team lên hạng S (hoặc X)
local REFORGE_TARGET_TIER = cfg("REFORGE_TARGET_TIER", "S") -- "S" | "X"
local ENABLE_AUTO_CREST = cfg("ENABLE_AUTO_CREST", true)
local CREST_MIN_RARITY = cfg("CREST_MIN_RARITY", 3) -- 3 = Legendary, 4 = Mythic, 5 = Secret
local AUTO_SALVAGE_GEAR = cfg("AUTO_SALVAGE_GEAR", true)
local KEEP_MIN_GEAR_RARITY = cfg("KEEP_MIN_GEAR_RARITY", 3) -- 1=Common, 2=Rare, 3=Epic, 4=Legendary
local KEEP_MIN_GEAR_GRADE = cfg("KEEP_MIN_GEAR_GRADE", nil) -- nil = chỉ lọc theo rarity; "S" = chỉ giữ hạng S / X (salvage A, B, C, D)
local GEAR_FULL_SALVAGE_EPICS = cfg("GEAR_FULL_SALVAGE_EPICS", 50)
local AUTO_SELL_JUNK_PETS = cfg("AUTO_SELL_JUNK_PETS", true)
local SELL_MAX_RARITY = cfg("SELL_MAX_RARITY", 3)
local AUTO_UPGRADE_DUPE = cfg("AUTO_UPGRADE_DUPE", true)
local AUTO_AWAKEN = cfg("AUTO_AWAKEN", true)
local ENABLE_AUTO_FEED_SCROLLS = cfg("ENABLE_AUTO_FEED_SCROLLS", true)
local ENABLE_STARTER_SUMMON = cfg("ENABLE_STARTER_SUMMON", true)
local STARTER_MIN_RARITY = cfg("STARTER_MIN_RARITY", 3)
local BALANCED_ROLES = cfg("BALANCED_ROLES", true)
local RANK_BY_BASE_STATS = cfg("RANK_BY_BASE_STATS", true)
local MAX_TEAM = Balance.MaxTeam or 4

-- Remotes
local LevelFunc = Net.Func("Level")
local EvolveFunc = Net.Func("Evolve")
local TavernFunc = Net.Func("Tavern")
local ClaimFunc = Net.Func("Claim")
local GuildFunc = Net.Func("Guild")
local PetFunc = Net.Func("Pet")
local StoryFunc = Net.Func("Story")
local GearFunc = Net.Func("Gear")
local RaidFunc = Net.Func("Raid")
local CrestFunc = Net.Func("Crest")
local RollFunc = Net.Func("Roll")
local TutorialFunc = Net.Func("Tutorial")
local SetTeamEvent = Net.Event("SetTeam")
local SettingEvent = Net.Event("Setting")

local function safeInvoke(fn: RemoteFunction, ...)
	local ok, res = pcall(fn.InvokeServer, fn, ...)
	return ok and res or nil
end

local function waitForData()
	local data = UI.Data()
	while not unloaded and (type(data) ~= "table" or type(data.owned) ~= "table") do
		task.wait(0.25)
		data = UI.Data()
	end
	return data
end

-- 1. Starter Summon (roll x10 until 1 Tank + 1 Healer + 2 DPS >= Legendary, then stop forever)
local function hasFullStarterRoles(data): boolean
	local tanks, healers, dps = 0, 0, 0
	for key in pairs(data.owned) do
		local def = Defs.Chars[key]
		local r = (Defs.IsSecret and Defs.IsSecret(key)) and 5 or (def and def.rarity or 1)
		if r >= STARTER_MIN_RARITY then
			local cls = def and def.class or "fighter"
			if cls == "tank" then
				tanks += 1
			elseif cls == "healer" then
				healers += 1
			else
				dps += 1
			end
		end
	end
	return tanks >= 1 and healers >= 1 and dps >= 2
end

local function runStarterSummon(data)
	if not ENABLE_STARTER_SUMMON or hasFullStarterRoles(data) then
		return
	end

	local live = BannerUI.Live()
	local banner = live and live[1]
	if not banner then
		return
	end

	while enabled and not unloaded and not hasFullStarterRoles(data) do
		local gems = tonumber(data.gems) or 0
		if gems < 1000 then
			break
		end
		local res = safeInvoke(RollFunc, 10, banner.id, nil, nil, BannerUI.TierId())
		if not (type(res) == "table" and res.ok) then
			break
		end
		data.gems = math.max(0, gems - 1000)
		for _, item in ipairs(res.results or {}) do
			if item.key and data.owned[item.key] == nil then
				data.owned[item.key] = 0
			end
		end
		task.wait(Defs.SummonWait(10))
	end
end

-- 2. Upgrade dupes + Awaken + Equip Best Team
local function upgradeAndOptimizeTeam(data)
	for key in pairs(data.owned) do
		if not enabled or unloaded then
			return
		end
		if AUTO_UPGRADE_DUPE then
			local dupes = data.dupes and data.dupes[key] or 0
			while dupes > 0 and enabled and not unloaded do
				local res = safeInvoke(LevelFunc, "dupe", key)
				if not (type(res) == "table" and res.ok) then
					break
				end
				data.owned[key] = res.stars
				data.dupes[key] = (res.left and res.left > 0) and res.left or nil
				dupes = res.left or 0
				task.wait(0.05)
			end
		end
	end

	local candidates = {}
	for key in pairs(data.owned) do
		local def = Defs.Chars[key]
		local stats = Meta.FighterStats(data, key)
		local power = Meta.Power(stats)
		local refHp, refAtk = Defs.Stats(key, 60, true)
		local trueRarity = (Defs.IsSecret and Defs.IsSecret(key)) and 5 or (def and def.rarity or 1)
		table.insert(candidates, {
			key = key,
			class = def and def.class or "fighter",
			rarity = trueRarity,
			baseScore = (refHp or 0) + (refAtk or 0) * 10,
			stars = tonumber(data.owned[key]) or 0,
			level = stats.level or 1,
			power = power,
		})
	end
	table.sort(candidates, function(a, b)
		if RANK_BY_BASE_STATS then
			if a.rarity ~= b.rarity then
				return a.rarity > b.rarity
			end
			if math.abs(a.baseScore - b.baseScore) > 1 then
				return a.baseScore > b.baseScore
			end
			if a.stars ~= b.stars then
				return a.stars > b.stars
			end
			if a.level ~= b.level then
				return a.level > b.level
			end
		end
		if a.power ~= b.power then
			return a.power > b.power
		end
		return a.key < b.key
	end)

	local picked, used = {}, {}
	if BALANCED_ROLES then
		for _, targetClass in ipairs({ "tank", "healer" }) do
			for _, c in ipairs(candidates) do
				if not used[c.key] and c.class == targetClass then
					used[c.key] = true
					table.insert(picked, c)
					break
				end
			end
		end
	end

	for _, c in ipairs(candidates) do
		if #picked >= MAX_TEAM then
			break
		end
		if not used[c.key] then
			used[c.key] = true
			table.insert(picked, c)
		end
	end

	-- UI slot mapping: slots 1, 2 = FRONT (tank/fighter) | slots 3, 4 = BACK (healer/ranged)
	local front, back = {}, {}
	for _, c in ipairs(picked) do
		if c.class == "healer" or c.class == "ranged" then
			table.insert(back, c.key)
		else
			table.insert(front, c.key)
		end
	end

	local bestTeam = {}
	for _, k in ipairs(front) do table.insert(bestTeam, k) end
	for _, k in ipairs(back) do table.insert(bestTeam, k) end

	local cur = data.team or {}
	local changed = #bestTeam ~= #cur
	if not changed then
		for i = 1, #bestTeam do
			if bestTeam[i] ~= cur[i] then
				changed = true
				break
			end
		end
	end

	if changed and #bestTeam > 0 then
		SetTeamEvent:FireServer(bestTeam)
		data.team = table.clone(bestTeam)
	end

	-- Only Awaken the 4 active fighters in data.team (never waste Gems awakening bench units)
	if AUTO_AWAKEN and type(data.team) == "table" then
		for _, key in ipairs(data.team) do
			if not enabled or unloaded then
				return
			end
			if Defs.CanAwaken(data, key) then
				local res = safeInvoke(EvolveFunc, key)
				if type(res) == "table" and res.ok then
					data.evo = data.evo or {}
					data.evo[key] = true
					task.wait(0.05)
				end
			end
		end
	end
end

local function autoFeedScrolls(data)
	if not ENABLE_AUTO_FEED_SCROLLS or type(data.team) ~= "table" or type(data.scrolls) ~= "table" then
		return
	end

	-- Feed ONLY fighters currently in data.team that are below their Level Cap
	local scrolls = Balance.Scrolls or {}
	for _, charKey in ipairs(data.team) do
		if not enabled or unloaded then
			return
		end
		local lv, cap = Defs.LevelOf(data, charKey)
		if lv < cap then
			-- Use scrolls from largest XP to smallest XP
			for i = #scrolls, 1, -1 do
				if not enabled or unloaded then
					return
				end
				lv, cap = Defs.LevelOf(data, charKey)
				if lv >= cap then
					break
				end
				local sc = scrolls[i]
				while enabled and not unloaded do
					lv, cap = Defs.LevelOf(data, charKey)
					local have = tonumber(data.scrolls[sc.id]) or 0
					if lv >= cap or have <= 0 then
						break
					end
					-- Feed in small batches (up to 10 at a time) so we don't overshoot cap wildly
					local batch = math.min(have, 10)
					local res = safeInvoke(LevelFunc, "scroll", charKey, sc.id, batch)
					if type(res) == "table" and res.ok then
						data.lv = data.lv or {}
						data.cxp = data.cxp or {}
						data.lv[charKey] = res.lv
						data.cxp[charKey] = (res.cxp and res.cxp > 0) and res.cxp or nil
						if res.scrolls then
							data.scrolls = res.scrolls
						else
							data.scrolls[sc.id] = math.max(0, have - (res.used or batch))
						end
						task.wait(0.08)
					else
						break
					end
				end
			end
		end
	end
end

-- 2. Auto Fuse, Sell Junk Pets & Open Pets (egg & beast)
local function fusePets(data)
	if not AUTO_FUSE_PETS or type(data.petBag) ~= "table" then
		return
	end

	local maxStars = Pets.MaxStars or 5
	local byKind = {}
	for id in pairs(data.petBag) do
		local item = Pets.Item(data, id)
		if item and item.k then
			byKind[item.k] = byKind[item.k] or {}
			table.insert(byKind[item.k], {
				id = id,
				item = item,
				equipped = (id == data.petId),
				stars = item.st or 0,
				shiny = (item.sh ~= nil or item.shiny) and 1 or 0,
				quality = Pets.Quality and Pets.Quality(item.k, item.s) or (tonumber(item.s) or 0),
			})
		end
	end

	for _, group in pairs(byKind) do
		if #group >= 2 then
			-- Sort strongest first so group[1] is the best target to upgrade
			table.sort(group, function(a, b)
				if a.equipped ~= b.equipped then
					return a.equipped
				end
				if a.stars ~= b.stars then
					return a.stars > b.stars
				end
				if a.shiny ~= b.shiny then
					return a.shiny > b.shiny
				end
				if a.quality ~= b.quality then
					return a.quality > b.quality
				end
				return a.id < b.id
			end)

			local target = group[1]
			if target.stars < maxStars then
				-- Feed weakest eligible copies first (from end of sorted list)
				for i = #group, 2, -1 do
					if not enabled or unloaded or target.stars >= maxStars then
						break
					end
					local fodder = group[i]
					if not fodder.equipped and not fodder.item.lk and fodder.shiny == 0 then
						local res = safeInvoke(PetFunc, "fuse", target.id, fodder.id)
						if type(res) == "table" and res.ok then
							target.stars = res.stars or (target.stars + 1)
							target.item.st = target.stars
							data.petBag[fodder.id] = nil
							task.wait(0.1)
						end
					end
				end
			end
		end
	end
end

local function sellJunkPets(data)
	if not AUTO_SELL_JUNK_PETS or type(data.petBag) ~= "table" then
		return 0
	end

	local toSell = {}
	for id in pairs(data.petBag) do
		local item = Pets.Item(data, id)
		local def = item and Pets.Def(item.k)
		if def and id ~= data.petId and not item.lk and not item.sh and not item.shiny then
			if (def.rarity or 1) <= SELL_MAX_RARITY then
				table.insert(toSell, id)
			end
		end
	end

	if #toSell == 0 then
		return 0
	end

	local res = safeInvoke(PetFunc, "sellmany", toSell)
	if type(res) == "table" and res.sold and res.sold > 0 then
		for _, id in ipairs(toSell) do
			data.petBag[id] = nil
		end
		return res.sold
	end
	return 0
end

local function runOpenPets(data)
	local hatchMax = Pets.HatchMany or 1
	for _, kind in ipairs({ "egg", "beast" }) do
		while enabled and not unloaded do
			local eggs = Pets.Eggs(data, kind)
			if eggs <= 0 then
				break
			end
			local room = Pets.Room(data)
			if room <= 0 then
				fusePets(data)
				room = Pets.Room(data)
				if room <= 0 then
					local sold = sellJunkPets(data)
					if sold <= 0 then
						break
					end
					room = Pets.Room(data)
				end
			end
			local count = math.min(eggs, room, hatchMax)
			if count <= 0 then
				break
			end
			local action = (kind == "beast") and "beast" or "hatch"
			local res = safeInvoke(PetFunc, action, count)
			if not (type(res) == "table" and res.results) then
				break
			end
			Pets.AddEggs(data, kind, -count)
			task.wait(0.2)
		end
	end
end

local PET_KEY_PRIORITY = {
	pet_dragon = 100,
	pet_queen = 90,
	pet_bj_ten = 85,
	pet_bj_fox = 75,
	pet_wheel = 70,
	pet_bj_horse = 65,
	pet_bj_turtle = 60,
	pet_monkey = 50, -- Monkey King (130% AoE + 30% Stun + 12% ATK + 6% SPD)
	pet_wolf = 45,
}

local function equipBestPet(data)
	if not ENABLE_EQUIP_BEST_PET or type(data.petBag) ~= "table" then
		return
	end

	local origPetId = data.petId
	local bestId = nil
	local bestRarity, bestStars, bestShiny, bestPriority, bestTeamPower, bestRoll = -1, -1, -1, -1, -1, -1

	for id in pairs(data.petBag) do
		local item = Pets.Item(data, id)
		local def = item and Pets.Def(item.k)
		if def then
			data.petId = id
			local ok, teamPower = pcall(Meta.TeamPower, data)
			local tp = ok and tonumber(teamPower) or 0

			local rarity = def.rarity or 1
			local stars = item.st or 0
			local shiny = (item.sh or item.shiny) and 1 or 0
			local prio = PET_KEY_PRIORITY[item.k] or 0
			local roll = tonumber(item.s) or 0

			local better = false
			if rarity ~= bestRarity then
				better = rarity > bestRarity
			elseif stars ~= bestStars then
				better = stars > bestStars
			elseif shiny ~= bestShiny then
				better = shiny > bestShiny
			elseif prio ~= bestPriority then
				better = prio > bestPriority
			elseif tp ~= bestTeamPower then
				better = tp > bestTeamPower
			else
				better = roll > bestRoll
			end

			if better then
				bestRarity, bestStars, bestShiny, bestPriority, bestTeamPower, bestRoll = rarity, stars, shiny, prio, tp, roll
				bestId = id
			end
		end
	end

	data.petId = origPetId

	if bestId and bestId ~= origPetId then
		local res = safeInvoke(PetFunc, "equip", bestId)
		if type(res) == "table" and res.ok then
			data.petId = bestId
		end
	end
end

local function gearScore(g)
	local def = Equip.Def(g.t)
	local tier = def and Equip.Maps[def.map] and Equip.Maps[def.map].tier or 0
	local quality = math.floor((def and Equip.Quality(g) or 0) * 100 + 0.5)
	return (g.r or 1) * 1000000 + tier * 10000 + quality * 100 + (g.l or 0) * 10
end

local function equipBestGear(data)
	if not ENABLE_EQUIP_BEST_GEAR or type(data.gear) ~= "table" or type(data.team) ~= "table" then
		return
	end

	local gearSlots = Meta.GearSlots or 2
	local slotMap = {}
	local inTeam = {}
	for _, charKey in ipairs(data.team) do
		inTeam[charKey] = true
		slotMap[charKey] = {}
	end

	local allGear = {}
	for id, g in pairs(data.gear) do
		local wearer, slot = Meta.Wearer(data, id)
		if wearer and inTeam[wearer] and slot then
			slotMap[wearer][slot] = { id = id, g = g, score = gearScore(g) }
		end
		table.insert(allGear, {
			id = id,
			g = g,
			score = gearScore(g),
		})
	end

	table.sort(allGear, function(a, b)
		if a.score ~= b.score then
			return a.score > b.score
		end
		return a.id < b.id
	end)

	local usedByTeam = {}
	for _, charKey in ipairs(data.team) do
		for s = 1, gearSlots do
			local cur = slotMap[charKey][s]
			if cur then
				usedByTeam[cur.id] = true
			end
		end
	end

	for _, charKey in ipairs(data.team) do
		for s = 1, gearSlots do
			if not enabled or unloaded then
				return
			end
			local cur = slotMap[charKey][s]
			local curScore = cur and cur.score or -1
			local otherSlot = (s == 1) and 2 or 1
			local otherGear = slotMap[charKey][otherSlot]
			local otherTemplate = otherGear and otherGear.g.t or nil

			for _, cand in ipairs(allGear) do
				if not usedByTeam[cand.id] and cand.g.t ~= otherTemplate and cand.score > curScore then
					local res = safeInvoke(GearFunc, "equip", charKey, s, cand.id)
					if type(res) == "table" and res.ok then
						if cur then
							usedByTeam[cur.id] = nil
						end
						usedByTeam[cand.id] = true
						slotMap[charKey][s] = cand
						task.wait(0.05)
					end
					break
				end
			end
		end
	end

	-- Upgrade equipped Legendary+ gear when we have >= 25,000 Gems reserve
	if AUTO_UPGRADE_EQUIPPED_GEAR and (tonumber(data.gems) or 0) >= 25000 then
		for _, charKey in ipairs(data.team) do
			for s = 1, gearSlots do
				local cur = slotMap[charKey][s]
				if cur and (cur.g.r or 1) >= 4 and (cur.g.l or 0) < 5 then
					local res = safeInvoke(GearFunc, "upgrade", cur.id)
					if type(res) == "table" and res.ok then
						cur.g.l = (cur.g.l or 0) + 1
						task.wait(0.05)
					end
				end
			end
		end
	end
end

local function resolvePendingSmith(data)
	if not ENABLE_AUTO_REFORGE or type(data.smithPending) ~= "table" or type(data.gear) ~= "table" then
		return
	end
	local sp = data.smithPending
	local g = sp.id and data.gear[sp.id]
	if not g then
		return
	end
	local newQ = Equip.Quality({ t = g.t, r = g.r, l = g.l, s = sp.s })
	local oldQ = Equip.Quality(g)
	if newQ > oldQ then
		local tk = safeInvoke(GearFunc, "take")
		if type(tk) == "table" and tk.ok then
			g.s = sp.s
			data.smithPending = nil
			pcall(function()
				require(Client:WaitForChild("BlacksmithUI")).Refresh()
			end)
		end
	else
		local kp = safeInvoke(GearFunc, "keep")
		if type(kp) == "table" and kp.ok then
			data.smithPending = nil
			pcall(function()
				require(Client:WaitForChild("BlacksmithUI")).Refresh()
			end)
		end
	end
end

local function reforgeTeamGear(data)
	if not ENABLE_AUTO_REFORGE or type(data.gear) ~= "table" or type(data.team) ~= "table" then
		return
	end

	resolvePendingSmith(data)

	local targetGrade = Equip.GradeById(REFORGE_TARGET_TIER)
	if not targetGrade then
		return
	end

	local gearSlots = Meta.GearSlots or 2
	for _, charKey in ipairs(data.team) do
		local eq = type(data.equip) == "table" and data.equip[charKey] or nil
		for s = 1, gearSlots do
			if not enabled or unloaded then
				return
			end
			local wornId = eq and eq[s] or nil
			local wornG = wornId and data.gear[wornId] or nil

			if wornId and wornG and (wornG.r or 1) >= 4 and Equip.Is(wornG) then
				local curGrade = Equip.Grade(wornG)
				if not (curGrade and (curGrade.x or Equip.GradeReached(curGrade, targetGrade))) then
					while enabled and not unloaded do
						local oreCost = Meta.ReforgeCostOf(wornG).ore or 0
						if (tonumber(data.ore) or 0) < oreCost then
							return
						end
						local res = safeInvoke(GearFunc, "autoreforge", { wornId, REFORGE_TARGET_TIER })
						local extra = type(res) == "table" and res.ok and res.extra or nil
						if not extra then
							warn("[AutoReforge] failed:", wornId, type(res) == "table" and res.msg or res)
							break
						end
						data.ore = math.max(0, (tonumber(data.ore) or 0) - (extra.ore or oreCost))
						if (extra.better or extra.hit) and extra.s then
							wornG.s = extra.s
						end
						if extra.hit or extra.out then
							break
						end
						task.wait(0.25)
					end
				end
			end
		end
	end
end

local function salvageWeakGear(data)
	if not AUTO_SALVAGE_GEAR or type(data.gear) ~= "table" then
		return
	end

	local toSalvage = {}
	local remainingEpics = {}
	local totalCount = 0

	local GRADE_RANK = { D = 1, C = 2, B = 3, A = 4, S = 5, X = 6 }
	local minGradeRank = KEEP_MIN_GEAR_GRADE and GRADE_RANK[string.upper(tostring(KEEP_MIN_GEAR_GRADE))] or nil

	for id, g in pairs(data.gear) do
		totalCount += 1
		local wearer = Meta.Wearer(data, id)
		if not wearer and not g.lk then
			local r = g.r or 1
			local dropByRarity = r < KEEP_MIN_GEAR_RARITY
			local dropByGrade = false
			if minGradeRank and r < 5 then
				local grade = Equip.Grade(g) or Equip.Grades[#Equip.Grades]
				local gRank = grade and GRADE_RANK[grade.id] or 1
				if gRank < minGradeRank then
					dropByGrade = true
				end
			end

			if dropByRarity or dropByGrade then
				table.insert(toSalvage, id)
			elseif r == 3 then
				table.insert(remainingEpics, { id = id, score = gearScore(g) })
			end
		end
	end

	-- If bag is full (or will still be >= cap after salvaging below-Epic), also salvage weakest 50 Epics
	local bagCap = (Equip.Cap and Equip.Cap(data)) or 100
	local afterCount = totalCount - #toSalvage
	if afterCount >= bagCap and #remainingEpics > 0 then
		table.sort(remainingEpics, function(a, b)
			return a.score < b.score -- weakest first
		end)
		local limit = math.min(GEAR_FULL_SALVAGE_EPICS, #remainingEpics)
		for i = 1, limit do
			table.insert(toSalvage, remainingEpics[i].id)
		end
	end

	if #toSalvage > 0 then
		local res = safeInvoke(GearFunc, "salvagemany", toSalvage)
		if type(res) == "table" and res.ok then
			for _, id in ipairs(toSalvage) do
				data.gear[id] = nil
			end
		end
	end
end

local function crestRoleScore(charClass: string, crestId: string?): number
	if not crestId then
		return 0
	end
	local def = Crests.Def(crestId)
	if not def then
		return 0
	end
	local s = def.stats or {}
	local base = (def.r or 1) * 1000
	if charClass == "tank" then
		return base + (s.hp or 0) * 100 + (s.dr or 0) * 200 + (s.ls or 0) * 100
	elseif charClass == "healer" then
		return base + (s.en or 0) * 150 + (s.sp or 0) * 120 + (s.spd or 0) * 100 + (s.hp or 0) * 80
	else
		return base + (s.atk or 0) * 150 + (s.sp or 0) * 120 + (s.spd or 0) * 120 + (s.crit or 0) * 100
	end
end

local function resolvePendingCrest(data)
	if not ENABLE_AUTO_CREST or type(data.crestPending) ~= "table" then
		return
	end
	local p = data.crestPending
	local charKey = p.char or p.key
	local oldId = p.old
	local newId = p.new or p.crest
	if not charKey or not newId then
		return
	end

	local cDef = Defs.Chars[charKey]
	local cClass = cDef and cDef.class or "fighter"
	if crestRoleScore(cClass, newId) > crestRoleScore(cClass, oldId) then
		local rep = safeInvoke(CrestFunc, "replace")
		if type(rep) == "table" and rep.ok then
			data.crests = data.crests or {}
			data.crests[charKey] = newId
			data.crestPending = nil
		end
	else
		local kp = safeInvoke(CrestFunc, "keep")
		if type(kp) == "table" and kp.ok then
			data.crestPending = nil
		end
	end
end

local function rollTeamCrests(data)
	if not ENABLE_AUTO_CREST or type(data.team) ~= "table" then
		return
	end

	resolvePendingCrest(data)

	local cost = Crests.RollCost or 1
	for _, charKey in ipairs(data.team) do
		if not enabled or unloaded then
			return
		end
		local cDef = Defs.Chars[charKey]
		local cClass = cDef and cDef.class or "fighter"

		while (tonumber(data.crestTokens) or 0) >= cost and enabled and not unloaded do
			local curId = Crests.Of(data, charKey)
			local curDef = curId and Crests.Def(curId) or nil
			local curR = curDef and curDef.r or 0
			if curR >= CREST_MIN_RARITY then
				break
			end

			local res = safeInvoke(CrestFunc, "roll", charKey)
			if not (type(res) == "table" and res.ok and type(res.res) == "table") then
				break
			end
			data.crestTokens = math.max(0, (tonumber(data.crestTokens) or 0) - cost)

			local rollRes = res.res
			local newId = rollRes.crest or rollRes.id
			if newId and Crests.Def(newId) then
				if rollRes.pending then
					if crestRoleScore(cClass, newId) > crestRoleScore(cClass, curId) then
						local rep = safeInvoke(CrestFunc, "replace")
						if type(rep) == "table" and rep.ok then
							data.crests = data.crests or {}
							data.crests[charKey] = newId
							data.crestPending = nil
						end
					else
						local kp = safeInvoke(CrestFunc, "keep")
						if type(kp) == "table" and kp.ok then
							data.crestPending = nil
						end
					end
				else
					data.crests = data.crests or {}
					data.crests[charKey] = newId
				end
			end
			task.wait(0.15)
		end
	end
end

-- 3. Auto Tavern (collect done + send gems quests first)
local function matchesReq(key: string, req): boolean
	local def = Defs.Chars[key]
	if not def then
		return false
	end
	if req.kind == "class" then
		return def.class == req.v
	elseif req.kind == "element" then
		return Elements.Of(key) == req.v
	else
		return (def.rarity or 99) <= 2
	end
end

local function findValidParty(data, mission, busyMap)
	local pool = {}
	for key in pairs(data.owned) do
		if not busyMap[key] then
			table.insert(pool, key)
		end
	end
	if #pool < mission.size then
		return nil
	end

	local inTeam = {}
	if type(data.team) == "table" then
		for _, k in ipairs(data.team) do
			inTeam[k] = true
		end
	end

	-- Prefer fighters not in active team first, then lower rarity/power
	table.sort(pool, function(a, b)
		local at = inTeam[a] and 1 or 0
		local bt = inTeam[b] and 1 or 0
		if at ~= bt then
			return at < bt
		end
		return a < b
	end)

	local party = {}
	local used = {}
	local reqCounts = {}
	local reqs = mission.reqs or {}
	for i = 1, #reqs do
		reqCounts[i] = 0
	end

	-- Deterministically pick fighters that satisfy the most remaining requirements
	while #party < mission.size do
		local bestKey, bestGain = nil, -1
		for _, key in ipairs(pool) do
			if not used[key] then
				local gain = 0
				for i, req in ipairs(reqs) do
					if reqCounts[i] < req.n and matchesReq(key, req) then
						gain += 1
					end
				end
				if gain > bestGain then
					bestGain = gain
					bestKey = key
				end
			end
		end

		if not bestKey then
			break
		end

		used[bestKey] = true
		table.insert(party, bestKey)
		for i, req in ipairs(reqs) do
			if matchesReq(bestKey, req) then
				reqCounts[i] += 1
			end
		end
	end

	if #party == mission.size and Tavern.Met(data, mission, party).all then
		return party
	end
	return nil
end

local function runTavern(data)
	local now = Tavern.Now()
	for _, runEntry in ipairs(Tavern.Runs(data, now)) do
		if runEntry.left <= 0 then
			local res = safeInvoke(TavernFunc, "collect", runEntry.slot)
			if type(res) == "table" and res.ok and type(data.tav) == "table" and type(data.tav.run) == "table" then
				data.tav.run[runEntry.slot] = nil
			end
			task.wait(0.1)
		end
	end

	local activeRuns = Tavern.Runs(data, Tavern.Now())
	local busy = {}
	local usedSlots = 0
	local maxSlots = Tavern.SlotCount(data)
	for _, runEntry in ipairs(activeRuns) do
		if runEntry.i <= maxSlots then
			usedSlots += 1
		end
		if type(runEntry.run.f) == "table" then
			for _, fKey in ipairs(runEntry.run.f) do
				busy[fKey] = true
			end
		end
	end

	if usedSlots >= maxSlots then
		return
	end

	local day, reroll, sent = Tavern.Today(data, Tavern.Now())
	local count = Tavern.Count(data)

	-- If all quests on current board are sent and a FREE reroll is available, use it!
	if Tavern.AllSent(data, sent) and (tonumber(reroll) or 0) < (Tavern.FreeRerolls or 1) then
		local rr = safeInvoke(TavernFunc, "reroll")
		if type(rr) == "table" and rr.ok then
			day, reroll, sent = Tavern.Today(data, Tavern.Now())
			task.wait(0.1)
		end
	end

	local board = Tavern.Board(localPlayer.UserId, day, reroll)

	local order = {}
	for i = 1, count do
		local m = board[i]
		if m and not (sent and sent[tostring(i)]) then
			table.insert(order, m)
		end
	end
	table.sort(order, function(a, b)
		local ag = (a.pay == "gems") and 1 or 0
		local bg = (b.pay == "gems") and 1 or 0
		if ag ~= bg then
			return ag > bg
		end
		-- Highest gems / hours first (300k -> 120k -> 25k)
		return (a.h or 1) > (b.h or 1)
	end)

	for _, mission in ipairs(order) do
		if usedSlots >= maxSlots or not enabled or unloaded then
			break
		end
		local party = findValidParty(data, mission, busy)
		if party then
			local res = safeInvoke(TavernFunc, "send", mission.idx, party)
			if type(res) == "table" and res.ok then
				usedSlots += 1
				for _, fKey in ipairs(party) do
					busy[fKey] = true
				end
				task.wait(0.1)
			end
		end
	end
end

-- 4. Auto Claim & Guild
local function runClaims(data)
	if ENABLE_DAILY_CLAIMS then
		safeInvoke(ClaimFunc, "offline")
		safeInvoke(ClaimFunc, "daily")
		safeInvoke(ClaimFunc, "all")
		safeInvoke(ClaimFunc, "bonus")

		if type(data.missions) == "table" then
			for id, done in pairs(data.missions) do
				if done then
					safeInvoke(ClaimFunc, "mission", id)
					task.wait(0.05)
				end
			end
		end
	end

	if not ENABLE_GUILD_QUESTS then
		return
	end

	local view = safeInvoke(GuildFunc, "view")
	if type(view) == "table" and view.ok and view.guild then
		if not view.checkIn then
			safeInvoke(GuildFunc, "checkin")
		end
		if type(view.guild.quests) == "table" and type(view.guild.quests.list) == "table" then
			for _, q in ipairs(view.guild.quests.list) do
				if q.have >= q.goal and not q.got then
					safeInvoke(GuildFunc, "quest", q.id)
					task.wait(0.05)
				end
			end
		end
		if type(view.guild.milestones) == "table" then
			for _, m in ipairs(view.guild.milestones) do
				if m.have >= m.goal and not m.got then
					safeInvoke(GuildFunc, "milestone", m.id)
					task.wait(0.05)
				end
			end
		end
	end
end

-- Main loop
while not unloaded do
	if enabled then
		local data = waitForData()
		if unloaded then
			break
		end
		-- Auto-complete Tutorial on new accounts instead of waiting
		if TutorialUI.Active() or (tonumber(data.tut) or 2) < 2 then
			pcall(function()
				if (tonumber(data.tut) or 0) == 0 then
					-- Do the free tutorial pull if needed, then mark tutorial done
					safeInvoke(RollFunc, 1, "std", true)
					task.wait(0.2)
				end
				local tutRes = safeInvoke(TutorialFunc, "done")
				if type(tutRes) == "table" and tutRes.ok then
					data.tut = 2
				end
				if TutorialUI.Active() then
					pcall(TutorialUI.Skip)
					task.wait(0.1)
					pcall(TutorialUI.Go)
				end
			end)
			task.wait(0.5)
		end
		-- Check if Player Level & TeamPower are strong enough for Raid (or forced RAID_DIFFICULTY)
		local bestRaidDiff = nil
		if ENABLE_AUTO_RAID and (data.level or 1) >= MIN_PLAYER_LEVEL_FOR_RAID then
			local teamPower = Meta.TeamPower(data)
			local forcedDiff = tonumber(RAID_DIFFICULTY)
			if not forcedDiff and type(RAID_DIFFICULTY) == "string" then
				local map = { normal = 1, nightmare = 2, abyss = 3 }
				forcedDiff = map[string.lower(RAID_DIFFICULTY)]
			end

			if forcedDiff and Raid.Diffs[forcedDiff] then
				local d = Raid.Diffs[forcedDiff]
				if d.rec and teamPower >= (d.rec * RAID_POWER_MULT) then
					bestRaidDiff = forcedDiff
				end
			else
				for diff = #Raid.Diffs, 1, -1 do
					local d = Raid.Diffs[diff]
					if d and d.rec and teamPower >= (d.rec * RAID_POWER_MULT) then
						bestRaidDiff = diff
						break
					end
				end
			end
		end

		if bestRaidDiff then
			if not data.raidAuto then
				SettingEvent:FireServer("raidAuto", true)
				data.raidAuto = true
			end
			if (RaidUI.InRaid() and currentRaidBoss and (os.clock() - lastRaidStart) > 15) or (not RaidUI.InRaid() and not StoryUI.InStory() and (os.clock() - lastRaidStart) > 15) then
				pcall(function()
					if Raid.Refresh then
						Raid.Refresh()
					end
					-- If any team member needs a Raid Medal to Awaken, farm that Boss first; otherwise Gun Devil (fastest gems)
					local bossKey = nil
					for _, charKey in ipairs(data.team or {}) do
						if not (data.evo and data.evo[charKey] == true) and Defs.AwakenReq and Defs.MedalBoss then
							local req = Defs.AwakenReq(charKey)
							local haveMedals = (data.medals and data.medals[charKey]) or 0
							if req and req.medal and haveMedals < req.medal then
								local mBoss = Defs.MedalBoss(charKey)
								if mBoss then
									bossKey = mBoss
									break
								end
							end
						end
					end
					bossKey = bossKey
						or (Raid.Bosses and Raid.Bosses.raid_gun and "raid_gun")
						or (Raid.List and Raid.List[1])
						or "raid_gun"

					-- If already in a different Raid boss or lower difficulty with raidAuto on, leave to switch
					if RaidUI.InRaid() and ((currentRaidBoss and currentRaidBoss ~= bossKey) or (currentRaidDiff and currentRaidDiff ~= bestRaidDiff)) then
						safeInvoke(RaidFunc, "leave")
						currentRaidBoss = nil
						currentRaidDiff = nil
						task.wait(0.5)
					end

					if not RaidUI.InRaid() and not StoryUI.InStory() and (os.clock() - lastRaidStart) > 15 then
						-- Try from bestRaidDiff down to 1 in case higher diff isn't unlocked yet
						for tryDiff = bestRaidDiff, 1, -1 do
							local res = safeInvoke(RaidFunc, "create", tryDiff, bossKey)
							if type(res) == "table" and res.ok then
								currentRaidBoss = bossKey
								currentRaidDiff = tryDiff
								lastRaidStart = os.clock()
								task.wait(0.2)
								local startRes = safeInvoke(RaidFunc, "start")
								if not (type(startRes) == "table" and startRes.ok) then
									warn("[AutoRaid] start failed:", startRes and startRes.msg or startRes)
								end
								break
							else
								local msg = tostring(type(res) == "table" and res.msg or res)
								warn(("[AutoRaid] create diff=%d boss=%s failed: %s"):format(tryDiff, tostring(bossKey), msg))
								local lowerMsg = string.lower(msg)
								if string.find(lowerMsg, "party", 1, true) or string.find(lowerMsg, "lobby", 1, true) then
									safeInvoke(RaidFunc, "leave")
									task.wait(0.25)
									local retryRes = safeInvoke(RaidFunc, "create", tryDiff, bossKey)
									if type(retryRes) == "table" and retryRes.ok then
										currentRaidBoss = bossKey
										currentRaidDiff = tryDiff
										lastRaidStart = os.clock()
										task.wait(0.2)
										safeInvoke(RaidFunc, "start")
										break
									end
								end
							end
						end
					end
				end)
			end
		elseif ENABLE_AUTO_STORY then
			if ENABLE_AUTO_INF and not data.auto then
				SettingEvent:FireServer("auto", true)
			end
			if data.storyAuto ~= STORY_AUTO_MODE then
				SettingEvent:FireServer("storyAuto", STORY_AUTO_MODE)
				data.storyAuto = STORY_AUTO_MODE
			end
			-- If Story lost 2 times, stay in Infinite until TeamPower >= storyWaitPower
			if storyWaitPower > 0 and Meta.TeamPower(data) >= storyWaitPower then
				storyWaitPower = 0
				storyLosses = 0
			end
			-- Only start Story if not in Story, not waiting for more Power in Infinite, and past transition cooldown (15s)
			if storyWaitPower <= 0 and not StoryUI.InStory() and not RaidUI.InRaid() and (os.clock() - lastStoryStart) > 15 then
				pcall(function()
					local targetDiff, targetStage = nil, nil
					for diff = 1, #Story.Diffs do
						if Story.DiffUnlocked(data, diff) then
							local prog = Story.Prog(data, diff)
							for stage = 1, Story.Count do
								if (prog[stage] or 0) == 0 and Story.Unlocked(prog, stage) then
									targetDiff = diff
									targetStage = stage
									break
								end
							end
							if targetStage then
								break
							end
						end
					end
					if targetStage and targetDiff then
						local recPower = Story.RecPower(targetStage, targetDiff)
						if Meta.TeamPower(data) >= recPower then
							local res = safeInvoke(StoryFunc, "start", targetStage, targetDiff)
							if type(res) == "table" and res.ok then
								lastStoryStart = os.clock()
							end
						end
					end
				end)
			end
		end
		if ENABLE_STARTER_SUMMON then
			pcall(runStarterSummon, data)
		end
		if ENABLE_TEAM_OPTIMIZE then
			pcall(upgradeAndOptimizeTeam, data)
		end
		if ENABLE_AUTO_FEED_SCROLLS then
			pcall(autoFeedScrolls, data)
		end
		if ENABLE_OPEN_PETS then
			pcall(runOpenPets, data)
		end
		if AUTO_FUSE_PETS then
			pcall(fusePets, data)
		end
		if ENABLE_EQUIP_BEST_PET then
			pcall(equipBestPet, data)
		end
		if ENABLE_EQUIP_BEST_GEAR then
			pcall(equipBestGear, data)
		end
		if ENABLE_AUTO_REFORGE then
			local ok, err = pcall(reforgeTeamGear, data)
			if not ok then
				warn("[AutoReforge ERROR]", err)
			end
		end
		if AUTO_SALVAGE_GEAR then
			pcall(salvageWeakGear, data)
		end
		if ENABLE_AUTO_CREST then
			pcall(rollTeamCrests, data)
		end
		if ENABLE_TAVERN then
			pcall(runTavern, data)
		end
		if ENABLE_DAILY_CLAIMS or ENABLE_GUILD_QUESTS then
			pcall(runClaims, data)
		end
	end

	local elapsed = 0
	while not unloaded and elapsed < LOOP_INTERVAL do
		if enabled then
			local d = UI and UI.Data and UI.Data()
			if type(d) == "table" then
				if ENABLE_AUTO_CREST and type(d.crestPending) == "table" then
					pcall(resolvePendingCrest, d)
				end
				if ENABLE_AUTO_REFORGE and type(d.smithPending) == "table" then
					pcall(resolvePendingSmith, d)
				end
			end
		end
		task.wait(0.5)
		elapsed += 0.5
	end
end
