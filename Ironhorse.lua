local VERSION = "1.0.0"
local genv = getgenv()
if type(genv.IronhorseUnload) == "function" then
	pcall(genv.IronhorseUnload)
	task.wait(0.35)
end

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")
local TeleportService = game:GetService("TeleportService")
local VirtualUser = game:GetService("VirtualUser")

local LP = Players.LocalPlayer

local okLib, AirFlow = pcall(function()
	return loadstring(game:HttpGet("https://raw.githubusercontent.com/Xyraniz/VaultUI/main/Libraries/AirFlow/source.lua"))()
end)
if not okLib or not AirFlow then
	warn("[Ironhorse] could not load the AirFlow UI library: " .. tostring(AirFlow))
	return
end

local Maid = { conns = {}, drawings = {}, instances = {}, restore = {} }
local alive = true

local function bind(signal, fn)
	local c = signal:Connect(fn)
	table.insert(Maid.conns, c)
	return c
end

local function spawnLoop(interval, fn)
	task.spawn(function()
		while alive do
			local ok, err = pcall(fn)
			if not ok then
				warn("[Ironhorse] loop error: " .. tostring(err))
			end
			task.wait(interval)
		end
	end)
end

local function dbg(text)
	pcall(function()
		if appendfile and writefile then
			if isfolder and makefolder and not isfolder("Ironhorse") then
				makefolder("Ironhorse")
			end
			local line = ("[%s] %s\n"):format(os.date("%H:%M:%S"), text)
			if isfile and isfile("Ironhorse/log.txt") then
				appendfile("Ironhorse/log.txt", line)
			else
				writefile("Ironhorse/log.txt", line)
			end
		end
	end)
end

local function notify(title, content, kind, dur)
	pcall(function()
		AirFlow:Notify({ Title = title, Content = content, Type = kind or "Info", Duration = dur or 4 })
	end)
end

local function dig(root, ...)
	local cur = root
	for _, n in ipairs({ ... }) do
		cur = cur and cur:FindFirstChild(n)
	end
	return cur
end

local function safeRequire(inst)
	if not inst then
		return nil
	end
	local ok, res = pcall(require, inst)
	return ok and res or nil
end

local G = {}
G.Remotes = safeRequire(dig(RS, "Shared", "Universe", "Remotes"))
G.world = safeRequire(dig(RS, "Shared", "Universe", "ECS", "world"))
G.comp = safeRequire(dig(RS, "Shared", "Universe", "ECS", "components"))
G.Weapon = safeRequire(dig(RS, "Client", "Game", "Controllers", "WeaponController"))
G.rep = safeRequire(dig(RS, "Client", "Universe", "Replication", "clientReplicator"))
G.pdc = safeRequire(dig(RS, "Client", "Universe", "PlayerDataController"))

local function fireRemote(name, ...)
	local r = G.Remotes and G.Remotes[name]
	if r and r.FireServer then
		return pcall(r.FireServer, r, ...)
	end
	return false
end

local function getHum()
	local c = LP.Character
	return c and c:FindFirstChildOfClass("Humanoid")
end

local function getRoot()
	local c = LP.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end

local S = {

	speedOn = false, speed = 32, speedMode = "Humanoid",
	jumpOn = false, jump = 70,
	infJump = false, noclip = false,
	fly = false, flySpeed = 70,
	autoHeal = false, healAt = 50, godMode = false, godHeal = 99, godStock = 40,
	restock = false, restockTarget = 5,

	aimbot = false, aimFov = 180, aimSmooth = 0.35, aimPart = "Head", aimWall = true, aimKey = Enum.UserInputType.MouseButton2,
	silentAim = false, silentFov = 25, silentPart = "Head", silentWall = true, silentChance = 100, silentRange = 400,
	autoReload = false, noRecoil = false, noSpread = false, instantADS = false,

	espOn = false, espStyle = "Corners", espName = true, espDist = true, espHealth = true, espTracer = false, espChams = false,
	espMaxDist = 1200, espItemDist = 250, espTextSize = 13,
	showCircle = true, circleColor = Color3.fromRGB(255, 255, 255), circleLockColor = Color3.fromRGB(90, 235, 140),
	espMobs = true, espItems = false, espBonds = true, espPlayers = false, espHorses = false, espFriendly = false,
	espTrain = false, espBanks = true,
	mobSel = {}, itemSel = {},

	fetchSel = {}, fetchFree = true, fetchRange = 1500, useHorse = false, autoSack = true, returnHome = true, fetchLoop = false,

	dupe = false, dupeMax = 30, dupeSel = { bandage = true, snake_oil = true },

	scoutDwell = 1.2, bondHorse = false, bondGod = true,

	mobCtl = false, mobMode = "Freeze", mobRange = 150, mobSel2 = {}, claimPhysics = false,

	fullbright = false, noFog = false, fov = 70, fovOn = false, clock = false, clockTime = 14,
	allowTeleport = false,
	antiAfk = true, stickTrain = false,
}

local function teleportsAllowed(what)
	if S.allowTeleport then
		return true
	end
	notify(what or "Teleport", "Teleport features are paused. Switch them on in Settings if you accept the risk.", "Warning", 5)
	return false
end

local Home = nil
do
	local r = getRoot()
	if r then
		Home = r.CFrame
	end
end

local MOB_TYPES = {
	"Zombie", "ZombieMiner", "ZombieSwordOfficer", "ZombieUnarmedSoldier", "BoxerZombie",
	"Skeleton", "SkeletonMiner", "AcidSkeleton",
	"Werewolf", "AlphaWerewolf", "Vampire", "Wolf", "Outlaw",
	"GhostPrisoner", "GhostScientist", "GhostSheriff",
	"MeleeAlien", "Alien", "Acolyte", "Summoner",
	"Goliath", "Krampus", "NikolaTesla", "EdisonPrime", "CaptainPrescott",
	"EasterBunny", "Elf", "Other",
}
local MOB_LOWER = {}
for _, n in ipairs(MOB_TYPES) do
	MOB_LOWER[#MOB_LOWER + 1] = { n, n:lower() }
end
table.sort(MOB_LOWER, function(a, b)
	return #a[2] > #b[2]
end)

local CATS = {
	{ "Boss", { "goliath", "krampus", "tesla", "edison", "prescott", "summoner", "acolyte", "necromancer" }, Color3.fromRGB(255, 60, 60) },
	{ "Werewolf", { "werewolf" }, Color3.fromRGB(235, 140, 50) },
	{ "Vampire", { "vampire", "dracula" }, Color3.fromRGB(205, 40, 85) },
	{ "Skeleton", { "skeleton" }, Color3.fromRGB(232, 232, 232) },
	{ "Ghost", { "ghost" }, Color3.fromRGB(120, 220, 255) },
	{ "Alien", { "alien", "ufo" }, Color3.fromRGB(185, 105, 255) },
	{ "Zombie", { "zombie", "boxer", "undead" }, Color3.fromRGB(120, 205, 90) },
	{ "Wolf", { "wolf" }, Color3.fromRGB(150, 170, 200) },
	{ "Outlaw", { "outlaw", "bandit", "cowboy", "gunslinger", "robber" }, Color3.fromRGB(225, 175, 95) },
}
local OTHER_COLOR = Color3.fromRGB(255, 120, 200)
local MobColors = {}

local FRIENDLY_WORDS = { "turret", "horse", "merchant", "trader", "conductor", "wanderer", "unicorn" }

local function mobKey(model)
	local n = model.Name:gsub("^Model_", "")
	return n, n:lower():gsub("[^%a]", "")
end

local function classifyMob(model)
	local raw, low = mobKey(model)
	local typeName
	for _, pair in ipairs(MOB_LOWER) do
		if pair[2] ~= "other" and low:find(pair[2], 1, true) then
			typeName = pair[1]
			break
		end
	end
	local catColor = OTHER_COLOR
	for _, c in ipairs(CATS) do
		for _, w in ipairs(c[2]) do
			if low:find(w, 1, true) then
				catColor = c[3]
				break
			end
		end
		if catColor ~= OTHER_COLOR then
			break
		end
	end
	typeName = typeName or "Other"
	return typeName, raw, MobColors[typeName] or catColor
end

local ITEM_LIST = {
	"bond", "gold_bar", "silver_bar", "money_bag",
	"ammo_light", "ammo_medium", "ammo_heavy", "ammo_shells", "ammo_arrow", "ammo_kerosene",
	"ammo_cannon_balls", "ammo_ballista_bolts", "ammo_firework", "ammo_ray",
	"bandage", "snake_oil", "coal", "rock",
	"revolver", "navy_revolver", "rifle", "bolt_action_rifle", "springfield", "mauser", "thompson",
	"shotgun", "sawed_off_shotgun", "blunderbuss", "flintlock", "crossbow", "elephant_rifle",
	"flamethrower", "firework_gun", "electrocutioner", "ray_pistol", "ray_rifle", "revolver_rifle",
	"maxim_gun", "cannon", "ballista", "tesla_cannon", "bottle_rocket_launcher",
	"axe", "pickaxe", "shovel", "sword", "cavalry_sword", "spear", "tomahawk", "hammer", "jade_sword", "vampire_knife",
	"molotov", "frost_grenade", "holy_water", "holy_hand_grenade", "skeleton_grenade",
	"dynamite", "landmine", "bear_trap", "gunpowder_barrel", "barbed_wire",
	"lantern", "torch", "camera", "banjo", "crucifix", "holy_wrench", "skeleton_key", "bank_combo_note",
	"horse_whistle", "horse_feed", "saddle", "sheet_metal", "canteen", "bucket", "crate",
}
local ALL_ITEMS_LABEL = "* Everything loose"

local function asSet(v)
	local set = {}
	if type(v) == "table" then
		for k, x in pairs(v) do
			if type(k) == "number" then
				set[x] = true
			elseif x then
				set[k] = true
			end
		end
	elseif v ~= nil then
		set[v] = true
	end
	return set
end

local function setCount(set)
	local n = 0
	for _ in pairs(set) do
		n += 1
	end
	return n
end

local function serverEntity(m)
	return m:GetAttribute("ServerEntityId") or m:GetAttribute("serverEntity") or m:GetAttribute("entity_server")
end

local function isShopItem(m)
	local ce = m:GetAttribute("entity_client")
	if not (ce and G.world and G.comp and G.comp.ShopProperty) then
		return false
	end
	local ok, r = pcall(function()
		return G.world:target(ce, G.comp.ShopProperty) ~= nil
	end)
	return ok and r or false
end

local function hasComp(m, name)
	local ce = m:GetAttribute("entity_client")
	if not (ce and G.world and G.comp and G.comp[name]) then
		return nil
	end
	local ok, r = pcall(function()
		return G.world:has(ce, G.comp[name])
	end)
	if ok then
		return r
	end
	return nil
end

local function pivotPos(m)
	local ok, cf = pcall(m.GetPivot, m)
	return ok and cf.Position or nil
end

local Scan = { items = {}, mobs = {}, friendly = {}, horses = {}, banks = {}, train = nil, seenItemNames = {} }

local function isCharacterOfPlayer(m)
	return Players:GetPlayerFromCharacter(m) ~= nil
end

local function scanItems()
	local out, names = {}, {}
	local ok, res = pcall(function()
		return Workspace:QueryDescendants("Model[$ServerEntityId]")
	end)
	if ok and res then
		for _, m in ipairs(res) do
			if not m:FindFirstChildOfClass("Humanoid") and not m:FindFirstChild("RequiredComponents") and not m.Name:find("^Model_") then
				out[#out + 1] = m
				names[m.Name] = true
			end
		end
	end
	Scan.items = out
	Scan.seenItemNames = names
end

local MOB_FOLDERS = { "RuntimeEnemies", "NightEnemies", "RuntimeEntities", "RandomEvents" }

local function scanMobs()
	local mobs, friendly, horses = {}, {}, {}
	local function consider(m)
		if not m:IsA("Model") or isCharacterOfPlayer(m) then
			return
		end
		local h = m:FindFirstChildOfClass("Humanoid")
		if not h then
			return
		end
		local low = m.Name:lower()
		if low:find("horse", 1, true) then
			horses[#horses + 1] = m
			return
		end
		for _, w in ipairs(FRIENDLY_WORDS) do
			if low:find(w, 1, true) then
				friendly[#friendly + 1] = m
				return
			end
		end
		if h.Health > 0 then
			mobs[#mobs + 1] = m
		end
	end
	for _, fname in ipairs(MOB_FOLDERS) do
		local f = Workspace:FindFirstChild(fname)
		if f then
			for _, m in ipairs(f:GetChildren()) do
				consider(m)
			end
		end
	end
	for _, m in ipairs(Workspace:GetChildren()) do
		if m:IsA("Model") and m ~= LP.Character and m:FindFirstChildOfClass("Humanoid") then
			consider(m)
		end
	end

	local seen = {}
	local function uniq(list)
		local r = {}
		for _, m in ipairs(list) do
			if not seen[m] then
				seen[m] = true
				r[#r + 1] = m
			end
		end
		return r
	end
	Scan.mobs, Scan.friendly, Scan.horses = uniq(mobs), uniq(friendly), uniq(horses)
end

local function findTrain()
	for _, m in ipairs(Workspace:GetChildren()) do
		if m:IsA("Model") and m:FindFirstChild("RequiredComponents") and m:FindFirstChild("Platform") then
			return m
		end
	end
	return nil
end

local function scanBanks()
	local out, n = {}, 0
	for _, d in ipairs(Workspace:GetDescendants()) do
		n += 1
		if n % 2500 == 0 then
			task.wait()
		end
		if d:IsA("Model") then
			local low = d.Name:lower()
			if (low:find("bank", 1, true) or low:find("vault", 1, true)) and not low:find("safezone", 1, true) and not d:GetAttribute("ServerEntityId") then
				out[#out + 1] = d
			end
		end
	end
	Scan.banks = out
end

local Travel = { horse = nil, anchoredByUs = false }
local Bonds = { running = false, cancel = false, total = 0 }

local function nearestHorse()
	local root = getRoot()
	if not root then
		return nil
	end
	local best, bd = nil, math.huge
	for _, m in ipairs(Scan.horses) do
		local seat = m:FindFirstChildWhichIsA("VehicleSeat", true)
		if seat and (seat.Occupant == nil or seat.Occupant == getHum()) then
			local d = (seat.Position - root.Position).Magnitude
			if d < bd then
				best, bd = m, d
			end
		end
	end
	return best
end

local function raiseSimRadius()
	if sethiddenproperty then
		pcall(sethiddenproperty, LP, "SimulationRadius", 1e8)
		pcall(sethiddenproperty, LP, "MaximumSimulationRadius", 1e8)
	end
end

local function horseOwned(seat)
	local part = seat.AssemblyRootPart
	if not part then
		return false
	end
	local ok, owned = pcall(isnetworkowner, part)
	return ok and owned
end

local function mountHorse()
	if not S.allowTeleport then
		return false
	end
	local hum, root = getHum(), getRoot()
	if not (hum and root) then
		return false
	end
	local horse = Travel.horse
	if not (horse and horse.Parent) then
		horse = nearestHorse()
		Travel.horse = horse
	end
	local seat = horse and horse:FindFirstChildWhichIsA("VehicleSeat", true)
	if not seat then
		return false
	end
	if hum.SeatPart ~= seat then
		root.CFrame = seat.CFrame * CFrame.new(0, 2, 0)
		task.wait(0.2)
		pcall(seat.Sit, seat, hum)
		task.wait(0.4)
	end
	if hum.SeatPart ~= seat then
		return false
	end
	if not horseOwned(seat) then
		raiseSimRadius()
		local t = os.clock()
		while os.clock() - t < 1.2 and not horseOwned(seat) do
			task.wait(0.1)
		end
		if not horseOwned(seat) then
			hum.Sit = false
			hum.Jump = true
			Travel.horse = nil
			return false
		end
	end
	return true
end

local function dismount()
	local hum = getHum()
	if hum and hum.SeatPart then
		hum.Sit = false
		hum.Jump = true
	end
end

local function groundAt(pos)
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	rp.FilterDescendantsInstances = { LP.Character, Workspace:FindFirstChild("RuntimeItems"), Workspace:FindFirstChild("ObjectModels") }
	local hit = Workspace:Raycast(pos + Vector3.new(0, 300, 0), Vector3.new(0, -700, 0), rp)
	return hit and hit.Position or nil
end

local function waitOwner(timeout)
	local t = os.clock()
	while os.clock() - t < timeout do
		local r, h = getRoot(), getHum()
		if r and h and not h.SeatPart and isnetworkowner(r) then
			return true
		end
		task.wait(0.1)
	end
	return false
end

local function travelTo(cf, useHorse)
	if not S.allowTeleport then
		local r = getRoot()
		if not r or (r.Position - cf.Position).Magnitude > 12 then
			return false
		end
	end
	local root = getRoot()
	if not root then
		return false
	end
	if useHorse and Travel.horse and Travel.horse.Parent and getHum() and getHum().SeatPart then
		Travel.horse:PivotTo(cf * CFrame.new(0, 1.5, 0))
		task.wait(0.05)
		root = getRoot()
		if root and (root.Position - cf.Position).Magnitude > 40 then
			Travel.horse = nil
			local h = getHum()
			if h then
				h.Sit = false
				h.Jump = true
			end
			dbg("horse did not move us, continuing on foot")
			waitOwner(2.5)
			root = getRoot()
			if root then
				root.CFrame = cf
			end
		end
	else
		root.CFrame = cf
		if Bonds.running then
			task.wait(0.08)
			root = getRoot()
			if root and (root.Position - cf.Position).Magnitude > 60 then
				Travel.refused = (Travel.refused or 0) + 1
				if Travel.refused >= 3 then
					Bonds.cancel = true
					dbg("teleports are being refused by the server, sweep stopped")
					notify("Auto Bonds", "The game is refusing teleports right now, sweep stopped.", "Error", 6)
				end
			else
				Travel.refused = 0
			end
		end
	end
	return true
end

local function hasSack()
	local c = LP.Character
	return (LP.Backpack and LP.Backpack:FindFirstChild("Sack")) or (c and c:FindFirstChild("Sack"))
end

local function ensureSackHeld()
	local c, hum = LP.Character, getHum()
	if not (c and hum) then
		return false
	end
	local held = c:FindFirstChildOfClass("Tool")
	if held and held.Name == "Sack" then
		return true
	end
	local sack = LP.Backpack:FindFirstChild("Sack")
	if sack then
		hum:EquipTool(sack)
		task.wait(0.4)
		return true
	end
	return false
end

local function itemMethods(m)
	local isAct, isStore, isPick = hasComp(m, "Actionable"), hasComp(m, "Storable"), hasComp(m, "Pickupable")
	if isAct == nil then
		if m.Name == "bond" or m.Name:find("^ammo_") then
			return { "Actionable" }
		end
		return { "Store", "Pickup" }
	end
	if isAct then
		return { "Actionable" }
	end
	local seq = {}
	if isStore and hasSack() then
		seq[#seq + 1] = "Store"
	end
	if isPick then
		seq[#seq + 1] = "Pickup"
	end
	return seq
end

local function gone(m)
	return (not m.Parent) or not m:IsDescendantOf(Workspace)
end

local function collectModel(m, autoSack)
	local se = serverEntity(m)
	if not se then
		return false
	end
	for _, method in ipairs(itemMethods(m)) do
		if method == "Store" and autoSack then
			ensureSackHeld()
		end
		fireRemote(method, se)
		local t = os.clock()
		while os.clock() - t < 0.9 do
			if gone(m) then
				return true, method
			end
			task.wait(0.05)
		end
	end
	return false
end

local Fetch = { running = false, cancel = false, collected = 0, failed = 0, status = "Idle" }
local statusLabel

local function setStatus(text)
	Fetch.status = text
	if statusLabel then
		pcall(function()
			statusLabel:Set(text)
		end)
	end
end

local function collectTargets(filterFn, opts)
	opts = opts or {}
	local root = getRoot()
	if not root then
		return 0
	end
	local pending = {}
	for _, m in ipairs(Scan.items) do
		if m.Parent and filterFn(m) then
			local p = pivotPos(m)
			if p and (p - root.Position).Magnitude <= (opts.range or math.huge) then
				pending[#pending + 1] = m
			end
		end
	end
	local done = 0
	local cursor = root.Position
	while #pending > 0 and not Fetch.cancel do

		local bi, bd = 1, math.huge
		for i, m in ipairs(pending) do
			local p = pivotPos(m)
			local d = p and (p - cursor).Magnitude or math.huge
			if d < bd then
				bi, bd = i, d
			end
		end
		local m = table.remove(pending, bi)
		local p = pivotPos(m)
		if p and m.Parent then
			cursor = p
			travelTo(CFrame.new(p + Vector3.new(0, 3, 0)), opts.useHorse)
			task.wait(0.2)
			local ok = collectModel(m, opts.autoSack)
			if ok then
				done += 1
				Fetch.collected += 1
				if opts.onCollected then
					opts.onCollected(m)
				end
			else
				Fetch.failed += 1
			end
		end
	end
	return done
end

local function goHome(useHorse)
	if not Home then
		return false
	end
	for attempt = 1, 5 do
		travelTo(Home, attempt == 1 and useHorse)
		task.wait(0.6)
		local r, h = getRoot(), getHum()
		if r and (r.Position - Home.Position).Magnitude < 60 then
			return true
		end
		if h and h.SeatPart then
			h.Sit = false
			h.Jump = true
		end
		waitOwner(2.5)
	end
	return false
end

local function runFetch()
	if not teleportsAllowed("Item fetch") then
		return
	end
	if Fetch.running then
		notify("Item fetch", "Already running.", "Warning")
		return
	end
	local want = asSet(S.fetchSel)
	if setCount(want) == 0 then
		notify("Item fetch", "Pick at least one item in the dropdown.", "Warning")
		return
	end
	Fetch.running, Fetch.cancel = true, false
	task.spawn(function()
		scanItems()
		local useHorse = S.useHorse and mountHorse()
		if S.useHorse and not useHorse then
			notify("Item fetch", "No free horse nearby, travelling on foot.", "Warning")
		end
		local all = want[ALL_ITEMS_LABEL]
		setStatus("Fetching...")
		local total = collectTargets(function(m)
			if not (all or want[m.Name]) then
				return false
			end
			if S.fetchFree and isShopItem(m) then
				return false
			end
			return true
		end, { range = S.fetchRange, useHorse = useHorse, autoSack = S.autoSack })
		if S.returnHome then
			goHome(useHorse)
		end
		if useHorse then
			task.wait(0.3)
			dismount()
		end
		setStatus(("Done: %d collected, %d failed this session"):format(Fetch.collected, Fetch.failed))
		notify("Item fetch", ("Collected %d item(s)."):format(total), total > 0 and "Success" or "Warning")
		Fetch.running = false
	end)
end

local Dupe = { running = false, taken = 0, status = "Idle" }
local dupeLabel, dupeToggle

local function setDupeStatus(text)
	Dupe.status = text
	if dupeLabel then
		pcall(dupeLabel.Set, dupeLabel, text)
	end
end

local function takeShopItems(want, limit, keepGoing, onTaken)
	local fired, taken, idle = {}, 0, 0
	while taken < limit and keepGoing() do
		scanItems()
		local root = getRoot()
		if not root then
			break
		end
		local now, cands = os.clock(), {}
		for _, m in ipairs(Scan.items) do
			if m.Parent and want[m.Name] and isShopItem(m) then
				local se = serverEntity(m)
				if se and (not fired[se] or now - fired[se] > 1.6) then
					cands[#cands + 1] = m
				end
			end
		end
		table.sort(cands, function(a, b)
			return (pivotPos(a) - root.Position).Magnitude < (pivotPos(b) - root.Position).Magnitude
		end)
		local n = 0
		for _, m in ipairs(cands) do
			if taken >= limit or not keepGoing() then
				break
			end
			local p, se = pivotPos(m), serverEntity(m)
			root = getRoot()
			if p and se and root and m.Parent then
				local method = hasComp(m, "Pickupable") == false and hasComp(m, "Actionable") and "Actionable" or "Pickup"
				fired[se] = os.clock()
				fireRemote(method, se)
				taken += 1
				n += 1
				if onTaken then
					onTaken(taken)
				end
				task.wait(0.1)
			end
		end
		if n == 0 then
			idle += 1
			if idle > 100 then
				break
			end
			task.wait(0.15)
		else
			idle = 0
		end
	end
	return taken
end

local function runDupe()
	if Dupe.running then
		return
	end
	local want = asSet(S.dupeSel)
	if next(want) == nil then
		notify("Dupe", "Pick at least one shop item first.", "Warning")
		if dupeToggle then
			dupeToggle:Set(false, true)
		end
		return
	end
	Dupe.running = true
	task.spawn(function()
		Dupe.taken = takeShopItems(want, S.dupeMax, function()
			return S.dupe and alive
		end, function(n)
			setDupeStatus(("Taken %d of %d"):format(n, S.dupeMax))
		end)
		Dupe.running = false
		S.dupe = false
		if dupeToggle then
			pcall(dupeToggle.Set, dupeToggle, false, true)
		end
		setDupeStatus(("Done: %d items taken"):format(Dupe.taken))
	end)
end

local function heldTool()
	local c = LP.Character
	return c and c:FindFirstChildOfClass("Tool")
end

local function bandageTools()
	local list = {}
	for _, container in ipairs({ LP.Backpack, LP.Character }) do
		for _, t in ipairs(container and container:GetChildren() or {}) do
			if t:IsA("Tool") and t.Name == "Bandage" then
				list[#list + 1] = t
			end
		end
	end
	return list
end

local function countTool(pattern)
	local n = 0
	for _, container in ipairs({ LP.Backpack, LP.Character }) do
		for _, t in ipairs(container and container:GetChildren() or {}) do
			if t:IsA("Tool") and t.Name:lower():find(pattern) then
				n += 1
			end
		end
	end
	return n
end

local Heal = { busy = false, used = 0, slow = false, ok = false }

local function useBandage()
	if Heal.busy then
		return false
	end
	local hum, tools = getHum(), bandageTools()
	local tool = tools[1]
	local use = tool and tool:FindFirstChild("Use")
	if not (hum and use) or hum.Health <= 0 then
		return false
	end
	Heal.busy = true
	local prev = heldTool()
	hum:EquipTool(tool)
	task.wait(Heal.ok and 0.12 or 0.3)
	local hp0 = hum.Health
	if Heal.slow then
		task.wait(3.7)
	end
	use:FireServer()
	Heal.used += 1
	local t = os.clock()
	while os.clock() - t < (Heal.ok and 0.35 or 2.5) do
		if hum.Health > hp0 + 0.5 then
			Heal.ok = true
			break
		end
		task.wait(0.05)
	end
	if not Heal.ok and hp0 < hum.MaxHealth - 1 then
		Heal.slow = true
	end
	if prev and prev ~= tool and prev.Parent then
		hum:EquipTool(prev)
	end
	Heal.busy = false
	return true
end

local bondLabel, bondStatus, bondToggle

local function isBond(m)
	return m.Name == "bond" or m.Name:lower():find("^bond") ~= nil
end

local BOND_SITES = {

	Vector3.new(-362, 16, 22112), Vector3.new(-409, 16, 21946),
	Vector3.new(-553, 16, 14043),
	Vector3.new(210, 16, 6247), Vector3.new(209, 16, 6031), Vector3.new(-377, 16, 5386),
	Vector3.new(-536, 16, -1879),
	Vector3.new(355, 30, -8348),

	Vector3.new(70, 16, -17781),
	Vector3.new(-137, 16, -23108),
	Vector3.new(-813, 16, -25517),
	Vector3.new(361, 30, -30466),
	Vector3.new(433, 16, -33516),
	Vector3.new(-100, 14, -47620),

	Vector3.new(-300, 16, 21960),
	Vector3.new(191, 26, 15496),
	Vector3.new(-467, 16, 7184),
	Vector3.new(105, 16, -17544),
	Vector3.new(15, 16, -25500),
	Vector3.new(-428, 16, -25698),
}

local vaultSeen = {}

local function bondGone(m)
	return (not m.Parent) or not m:IsDescendantOf(Workspace)
end

local function bondsLoaded(skip)
	local list = {}
	local ok, res = pcall(function()
		return Workspace:QueryDescendants("#bond")
	end)
	if ok and res then
		for _, m in ipairs(res) do
			if m:IsA("Model") and m.Parent and serverEntity(m) and not (skip and skip[m]) then
				list[#list + 1] = m
			end
		end
	end
	return list
end

local function countBond(n)
	Bonds.total += n
	if bondLabel then
		pcall(function()
			bondLabel:Set("Bonds collected this session: " .. Bonds.total)
		end)
	end
end

local function collectBondsHere(useHorse, deadline)
	local taken, skip = 0, {}
	while not Bonds.cancel and alive and (not deadline or os.clock() < deadline) do
		local list = bondsLoaded(skip)
		if #list == 0 then
			break
		end
		local root = getRoot()
		if not root then
			break
		end
		table.sort(list, function(a, b)
			return (pivotPos(a) - root.Position).Magnitude < (pivotPos(b) - root.Position).Magnitude
		end)
		local p0 = pivotPos(list[1])
		local group, sum = {}, Vector3.zero
		for _, m in ipairs(list) do
			local p = pivotPos(m)
			if p and (p - p0).Magnitude <= 9 then
				group[#group + 1] = m
				sum += p
			end
		end
		travelTo(CFrame.new(sum / #group + Vector3.new(0, 3, 0)), useHorse)
		task.wait(0.05)
		for _, m in ipairs(group) do
			fireRemote("Actionable", serverEntity(m))
			task.wait(0.1)
		end
		local t = os.clock()
		while os.clock() - t < 0.6 do
			local all = true
			for _, m in ipairs(group) do
				if not bondGone(m) then
					all = false
					break
				end
			end
			if all then
				break
			end
			task.wait(0.03)
		end
		local left = {}
		for _, m in ipairs(group) do
			if bondGone(m) then
				taken += 1
				countBond(1)
			else
				left[#left + 1] = m
			end
		end
		for _, m in ipairs(left) do
			local p = pivotPos(m)
			if p and m.Parent then
				travelTo(CFrame.new(p + Vector3.new(0, 2, 0)), useHorse)
				task.wait(0.06)
				fireRemote("Actionable", serverEntity(m))
				local t2 = os.clock()
				while os.clock() - t2 < 0.6 and not bondGone(m) do
					task.wait(0.03)
				end
			end
			if bondGone(m) then
				taken += 1
				countBond(1)
			else
				skip[m] = true
			end
			task.wait(0.1)
		end
	end
	return taken
end

local function vaultNear(pos)
	local ok, res = pcall(function()
		return Workspace:QueryDescendants("#Vault")
	end)
	if ok and res then
		for _, v in ipairs(res) do
			local p = v:IsA("Model") and pivotPos(v)
			if p and (p - pos).Magnitude < 700 then
				return true
			end
		end
	end
	return false
end

local function visitVaults(center, useHorse, deadline)
	local got = 0
	for _ = 1, 4 do
		local ok, res = pcall(function()
			return Workspace:QueryDescendants("#Vault")
		end)
		local list = {}
		if ok and res then
			for _, v in ipairs(res) do
				local p = v:IsA("Model") and pivotPos(v)
				if p and (p - center).Magnitude < 900 then
					local key = math.floor(p.X / 30) .. "," .. math.floor(p.Z / 30)
					if not vaultSeen[key] then
						list[#list + 1] = { key = key, p = p }
					end
				end
			end
		end
		if #list == 0 or Bonds.cancel or os.clock() > deadline then
			break
		end
		table.sort(list, function(a, b)
			return (a.p - center).Magnitude < (b.p - center).Magnitude
		end)
		for _, e in ipairs(list) do
			if Bonds.cancel or os.clock() > deadline then
				break
			end
			vaultSeen[e.key] = true
			travelTo(CFrame.new(e.p + Vector3.new(0, 12, 0)), useHorse)
			local t = os.clock()
			while os.clock() - t < 1.2 and #bondsLoaded() == 0 do
				task.wait(0.05)
			end
			got += collectBondsHere(useHorse, deadline)
		end
	end
	return got
end

local function visitSite(site, useHorse)
	travelTo(CFrame.new(site.pos), useHorse)
	local anchorRoot = (not useHorse) and getRoot()
	if anchorRoot then
		anchorRoot.Anchored = true
		Travel.anchoredByUs = true
	end
	local t = os.clock()
	local limit, extended = S.scoutDwell, false
	while os.clock() - t < limit and #bondsLoaded() == 0 do

		if not extended and vaultNear(site.pos) then
			extended = true
			limit = math.max(limit, (os.clock() - t) + 1.6)
		end
		task.wait(0.05)
	end
	if anchorRoot then
		anchorRoot.Anchored = false
		Travel.anchoredByUs = false
	end
	local deadline = os.clock() + 25
	local at = getRoot()
	if at and (at.Position - site.pos).Magnitude > 120 and #bondsLoaded() == 0 then
		Travel.refused = (Travel.refused or 0) + 1
		if Travel.refused >= 2 then
			Bonds.cancel = true
			notify("Auto Bonds", "Teleports are being reverted, sweep stopped.", "Error", 6)
		end
	else
		Travel.refused = 0
	end
	local got = collectBondsHere(useHorse, deadline)
	got += visitVaults(site.pos, useHorse, deadline)

	local t2 = os.clock()
	while os.clock() - t2 < 0.4 and not Bonds.cancel and os.clock() < deadline do
		if #bondsLoaded() > 0 then
			got += collectBondsHere(useHorse, deadline)
			t2 = os.clock()
		end
		task.wait(0.05)
	end
	return got
end

local function bondIdsLeft()
	local ids = {}
	if G.world and G.comp and G.rep and G.comp.ObjectId then
		for e, id in G.world:query(G.comp.ObjectId) do
			if id == "bond" then
				local ok, se = pcall(G.rep.get_server_entity, G.rep, e)
				if ok and se then
					ids[#ids + 1] = se % 16777216
				end
			end
		end
	end
	table.sort(ids)
	return ids
end

local function setBondStatus(text)
	if bondStatus then
		pcall(bondStatus.Set, bondStatus, text)
	end
end

local function canTeleport()
	local root = getRoot()
	if not root or root.Anchored then
		return false
	end
	local start = root.CFrame
	root.CFrame = start + Vector3.new(0, 0, -400)
	task.wait(0.9)
	root = getRoot()
	local stuck = root and (root.Position - start.Position).Magnitude > 300
	if root then
		root.CFrame = start
	end
	task.wait(0.4)
	return stuck == true
end

local function bondSweep()
	if not teleportsAllowed("Auto bonds") then
		if bondToggle then
			pcall(bondToggle.Set, bondToggle, false, true)
		end
		return
	end
	if Bonds.running then
		return
	end
	Bonds.running, Bonds.cancel = true, false
	vaultSeen = {}
	local started, got = os.clock(), 0
	local useHorse = false
	dbg("bond sweep start")
	local ok, err = pcall(function()
		setBondStatus("Checking that teleports work")
		if not canTeleport() then
			Bonds.cancel = true
			notify("Auto Bonds", "The server is reverting teleports in this match. Rejoin and switch Auto bonds on first thing.", "Error", 8)
			setBondStatus("Teleports are being reverted, rejoin and try again")
			return
		end
		if S.bondGod then
			local hum0 = getHum()
			if hum0 and hum0.SeatPart then
				hum0.Sit = false
				hum0.Jump = true
				task.wait(0.9)
			end
			local have = countTool("bandage")
			if have < S.godStock then
				setBondStatus("Stocking bandages")
				takeShopItems({ bandage = true }, S.godStock - have, function()
					return alive and not Bonds.cancel
				end)
			end
		end
		if Bonds.cancel then
			return
		end
		useHorse = S.bondHorse and mountHorse()
		if not useHorse then
			local hum0 = getHum()
			if hum0 and hum0.SeatPart then
				hum0.Sit = false
				hum0.Jump = true
				task.wait(0.9)
			end
		end
		got += collectBondsHere(useHorse)
		for i, pos in ipairs(BOND_SITES) do
			if Bonds.cancel or not alive or #bondIdsLeft() == 0 then
				break
			end
			local site = { id = i, pos = pos }
			setBondStatus(("Site %d of %d  |  %d bonds"):format(i, #BOND_SITES, got))
			local okVisit, n = pcall(visitSite, site, useHorse)
			if not okVisit then
				dbg(("site %d error: %s"):format(site.id, tostring(n)))
				n = 0
			end
			local here = getRoot()
			local hum1 = getHum()
			dbg(("site %d took %d bonds at %.0fs, %d studs from the site, hp %d"):format(site.id, n, os.clock() - started, here and (here.Position - site.pos).Magnitude or -1, hum1 and hum1.Health or -1))
			got += n
		end
	end)
	if not ok then
		dbg("sweep error: " .. tostring(err))
	end
	local home = goHome(useHorse)
	if useHorse then
		task.wait(0.3)
		dismount()
	end
	if not home then
		dbg("could not get home")
		notify("Auto Bonds", "Could not teleport you home, the server blocked it. Leave the match or walk back.", "Warning", 8)
	end
	Bonds.running = false
	local left = #bondIdsLeft()
	local text = ("Done: %d bonds in %.0f s, %d left on the map"):format(got, os.clock() - started, left)
	dbg(text)
	setBondStatus(text)
	notify("Auto Bonds", text, got > 0 and "Success" or "Warning", 6)
	if bondToggle then
		pcall(bondToggle.Set, bondToggle, false, true)
	end
end

local ESP = {
	list = {},
	objs = {},
	chams = {},
	colors = {
		bond = Color3.fromRGB(255, 215, 80),
		item = Color3.fromRGB(110, 200, 255),
		player = Color3.fromRGB(255, 255, 255),
		horse = Color3.fromRGB(190, 140, 90),
		friendly = Color3.fromRGB(90, 235, 140),
		train = Color3.fromRGB(255, 160, 60),
		bank = Color3.fromRGB(255, 90, 90),
	},
}

local hasDrawing = type(Drawing) == "table" or type(Drawing) == "userdata"

local function newDraw(kind, props)
	local d = Drawing.new(kind)
	for k, v in pairs(props or {}) do
		d[k] = v
	end
	Maid.drawings[#Maid.drawings + 1] = d
	return d
end

local function newObj()
	local o = {
		text = newDraw("Text", { Center = true, Outline = true, Size = 13, Visible = false }),
		dot = newDraw("Circle", { Radius = 3, NumSides = 12, Filled = true, Visible = false }),
		box = newDraw("Square", { Thickness = 1, Filled = false, Visible = false }),
		tracer = newDraw("Line", { Thickness = 1, Transparency = 0.6, Visible = false }),
		hpBg = newDraw("Line", { Thickness = 3, Color = Color3.new(0, 0, 0), Transparency = 0.55, Visible = false }),
		hp = newDraw("Line", { Thickness = 1, Visible = false }),
		corners = {},
	}
	for i = 1, 8 do
		o.corners[i] = newDraw("Line", { Thickness = 1.5, Visible = false })
	end
	return o
end

local function hideObj(o)
	o.text.Visible, o.dot.Visible, o.box.Visible, o.tracer.Visible, o.hpBg.Visible, o.hp.Visible =
		false, false, false, false, false, false
	for _, l in ipairs(o.corners) do
		l.Visible = false
	end
end

local function killObj(o)
	for k, d in pairs(o) do
		if k == "corners" then
			for _, l in ipairs(d) do
				pcall(l.Remove, l)
			end
		else
			pcall(d.Remove, d)
		end
	end
end

local corners = {}
for x = -1, 1, 2 do
	for y = -1, 1, 2 do
		for z = -1, 1, 2 do
			corners[#corners + 1] = Vector3.new(x, y, z)
		end
	end
end

local function projectBox(inst, cam)
	local ok, cf, size = pcall(inst.GetBoundingBox, inst)
	if not ok then
		return nil
	end
	local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
	local any = false
	for _, c in ipairs(corners) do
		local v = cam:WorldToViewportPoint((cf * CFrame.new(size * 0.5 * c)).Position)
		if v.Z > 0 then
			any = true
			minX, minY = math.min(minX, v.X), math.min(minY, v.Y)
			maxX, maxY = math.max(maxX, v.X), math.max(maxY, v.Y)
		end
	end
	if not any then
		return nil
	end
	return minX, minY, maxX, maxY
end

local function mobSelected(typeName)
	local set = asSet(S.mobSel)
	return set["* All mobs"] or set[typeName]
end

local function itemSelected(name)
	local set = asSet(S.itemSel)
	return set[ALL_ITEMS_LABEL] or set[name]
end

local function rebuildTargets()
	local list = {}
	local root = getRoot()
	local myPos = root and root.Position or Workspace.CurrentCamera.CFrame.Position
	local function add(inst, kind, label, color, range, marker)
		local p = pivotPos(inst)
		if not p then
			return
		end
		local d = (p - myPos).Magnitude
		if d <= range then
			list[#list + 1] = {
				inst = inst,
				kind = kind,
				label = label,
				color = color,
				range = range,
				marker = marker,
				hum = not marker and inst:FindFirstChildOfClass("Humanoid") or nil,
				d = d,
			}
		end
	end
	local range = S.espMaxDist
	if S.espMobs then
		for _, m in ipairs(Scan.mobs) do
			local ty, raw, col = classifyMob(m)
			if mobSelected(ty) then
				add(m, "mob", raw, col, range)
			end
		end
	end
	if S.espFriendly then
		for _, m in ipairs(Scan.friendly) do
			add(m, "friendly", (m.Name:gsub("^Model_", "")), ESP.colors.friendly, range)
		end
	end
	if S.espHorses then
		for _, m in ipairs(Scan.horses) do
			add(m, "horse", "Horse", ESP.colors.horse, range)
		end
	end
	if S.espPlayers then
		for _, p in ipairs(Players:GetPlayers()) do
			if p ~= LP and p.Character then
				add(p.Character, "player", p.Name, ESP.colors.player, range)
			end
		end
	end
	if S.espBonds or S.espItems then
		for _, m in ipairs(Scan.items) do
			if m.Parent then
				if S.espBonds and isBond(m) then
					add(m, "bond", "Bond", ESP.colors.bond, range, true)
				elseif S.espItems and itemSelected(m.Name) then
					add(m, "item", (m.Name:gsub("_", " ")), ESP.colors.item, S.espItemDist, true)
				end
			end
		end
	end
	if S.espBanks then
		for _, b in ipairs(Scan.banks) do
			if b.Parent then
				add(b, "bank", "Bank", ESP.colors.bank, range)
			end
		end
	end
	if S.espTrain and Scan.train and Scan.train.Parent then
		add(Scan.train, "train", "Train", ESP.colors.train, range)
	end
	table.sort(list, function(a, b)
		return a.d < b.d
	end)
	ESP.list = list
end

local chamsFolder

local function clearChams()
	for inst, h in pairs(ESP.chams) do
		pcall(h.Destroy, h)
		ESP.chams[inst] = nil
	end
end

local function updateChams()
	if not S.espChams then
		if next(ESP.chams) then
			clearChams()
		end
		return
	end
	if not (chamsFolder and chamsFolder.Parent) then
		chamsFolder = Instance.new("Folder")
		chamsFolder.Name = "IronhorseChams"
		pcall(function()
			chamsFolder.Parent = (gethui and gethui()) or game:GetService("CoreGui")
		end)
		Maid.instances[#Maid.instances + 1] = chamsFolder
	end
	local keep, n = {}, 0
	for _, e in ipairs(ESP.list) do
		if e.kind == "mob" and e.inst.Parent then
			n += 1
			if n > 20 then
				break
			end
			keep[e.inst] = true
			local h = ESP.chams[e.inst]
			if not h then
				h = Instance.new("Highlight")
				h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
				h.FillTransparency = 0.85
				h.OutlineTransparency = 0.1
				h.Adornee = e.inst
				h.Parent = chamsFolder
				ESP.chams[e.inst] = h
			end
			h.FillColor, h.OutlineColor = e.color, e.color
		end
	end
	for inst, h in pairs(ESP.chams) do
		if not keep[inst] then
			pcall(h.Destroy, h)
			ESP.chams[inst] = nil
		end
	end
end

local function drawCorners(o, x0, y0, x1, y1, col)
	local len = math.clamp(math.min(x1 - x0, y1 - y0) * 0.28, 5, 16)
	local pts = {
		x0, y0, x0 + len, y0,
		x0, y0, x0, y0 + len,
		x1, y0, x1 - len, y0,
		x1, y0, x1, y0 + len,
		x0, y1, x0 + len, y1,
		x0, y1, x0, y1 - len,
		x1, y1, x1 - len, y1,
		x1, y1, x1, y1 - len,
	}
	for i = 1, 8 do
		local l, k = o.corners[i], (i - 1) * 4
		l.From, l.To, l.Color, l.Visible = Vector2.new(pts[k + 1], pts[k + 2]), Vector2.new(pts[k + 3], pts[k + 4]), col, true
	end
end

local function renderESP()
	local cam = Workspace.CurrentCamera
	if not (S.espOn and hasDrawing and cam) then
		for _, o in pairs(ESP.objs) do
			hideObj(o)
		end
		if not S.espOn and next(ESP.chams) then
			clearChams()
		end
		return
	end
	local vp = cam.ViewportSize
	local root = getRoot()
	local myPos = root and root.Position or cam.CFrame.Position
	local style = S.espStyle
	local used, markers = {}, 0
	local textSize = S.espTextSize
	for i = 1, math.min(#ESP.list, 90) do
		local e = ESP.list[i]
		local inst = e.inst
		local o
		if inst.Parent then
			local p = pivotPos(inst)
			local d = p and (p - myPos).Magnitude
			if d and d <= e.range and (not e.marker or markers < 22) then
				o = ESP.objs[inst] or newObj()
				ESP.objs[inst] = o
				used[inst] = true
				hideObj(o)
				local col = e.color
				local label = S.espName and e.label or ""
				if S.espDist then
					label = label == "" and ("%dm"):format(math.floor(d)) or ("%s  %dm"):format(label, math.floor(d))
				end
				local fade = math.clamp(1 - 0.5 * d / e.range, 0.5, 1)
				if e.marker then
					local v = cam:WorldToViewportPoint(p + Vector3.new(0, 1.5, 0))
					if v.Z > 0 then
						markers += 1
						o.dot.Position, o.dot.Color, o.dot.Visible = Vector2.new(v.X, v.Y), col, true
						if label ~= "" then
							o.text.Text, o.text.Size, o.text.Color, o.text.Transparency = label, textSize, col, fade
							o.text.Position, o.text.Visible = Vector2.new(v.X, v.Y - textSize - 6), true
						end
						if S.espTracer then
							o.tracer.From, o.tracer.To, o.tracer.Color = Vector2.new(vp.X / 2, vp.Y), Vector2.new(v.X, v.Y), col
							o.tracer.Visible = true
						end
					end
				else
					local x0, y0, x1, y1 = projectBox(inst, cam)
					if x0 then
						if style == "Corners" then
							drawCorners(o, x0, y0, x1, y1, col)
						elseif style == "Box" then
							o.box.Position, o.box.Size, o.box.Color = Vector2.new(x0, y0), Vector2.new(x1 - x0, y1 - y0), col
							o.box.Visible = true
						end
						if label ~= "" then
							o.text.Text, o.text.Size, o.text.Color, o.text.Transparency = label, textSize, col, fade
							o.text.Position, o.text.Visible = Vector2.new((x0 + x1) / 2, y0 - textSize - 4), true
						end
						local hum = e.hum
						if S.espHealth and style ~= "Text only" and hum and hum.MaxHealth > 0 then
							local r = math.clamp(hum.Health / hum.MaxHealth, 0, 1)
							o.hpBg.From, o.hpBg.To = Vector2.new(x0 - 5, y1), Vector2.new(x0 - 5, y0)
							o.hp.From, o.hp.To = Vector2.new(x0 - 5, y1), Vector2.new(x0 - 5, y1 - (y1 - y0) * r)
							o.hp.Color = Color3.fromHSV(0.33 * r, 0.8, 1)
							o.hpBg.Visible, o.hp.Visible = true, true
						end
						if S.espTracer then
							o.tracer.From, o.tracer.To, o.tracer.Color = Vector2.new(vp.X / 2, vp.Y), Vector2.new((x0 + x1) / 2, y1), col
							o.tracer.Visible = true
						end
					end
				end
			end
		end
	end
	for inst, obj in pairs(ESP.objs) do
		if not used[inst] then
			killObj(obj)
			ESP.objs[inst] = nil
		end
	end
	updateChams()
end

local Combat = { origConfig = {} }

local function applyConfigMods()
	local tool = heldTool()
	local cfg = tool and tool:FindFirstChild("WeaponConfiguration")
	if not cfg then
		return
	end
	local function mod(name, enabled, value)
		local v = cfg:FindFirstChild(name)
		if not (v and v:IsA("ValueBase")) then
			return
		end
		Combat.origConfig[v] = Combat.origConfig[v] == nil and v.Value or Combat.origConfig[v]
		v.Value = enabled and value or Combat.origConfig[v]
	end
	mod("RecoilAmount", S.noRecoil, 0)
	mod("SpreadAngle", S.noSpread, 0)
	mod("MaxSpreadAngle", S.noSpread, 0)
	mod("MoveSpreadAngle", S.noSpread, 0)
	mod("BloomPerShot", S.noSpread, 0)
	mod("ADSTime", S.instantADS, 0.01)
	mod("EquipTime", S.instantADS, 0.01)
end

local function restoreConfig()
	for v, orig in pairs(Combat.origConfig) do
		pcall(function()
			v.Value = orig
		end)
	end
	Combat.origConfig = {}
end

local function visibleFrom(cam, part, model)
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	rp.FilterDescendantsInstances = { LP.Character, model, Workspace:FindFirstChild("ViewmodelContainer"), Workspace:FindFirstChild("BulletFolder") }
	local dir = part.Position - cam.CFrame.Position
	return Workspace:Raycast(cam.CFrame.Position, dir, rp) == nil
end

local function aimStep()
	local cam = Workspace.CurrentCamera
	if not S.aimbot or not mousemoverel then
		return
	end
	local held = S.aimKey.EnumType == Enum.UserInputType and UIS:IsMouseButtonPressed(S.aimKey) or UIS:IsKeyDown(S.aimKey)
	if not held then
		return
	end
	local center = cam.ViewportSize / 2
	local best, bd = nil, S.aimFov
	for _, m in ipairs(Scan.mobs) do
		local h = m:FindFirstChildOfClass("Humanoid")
		local part = m:FindFirstChild(S.aimPart) or m:FindFirstChild("HumanoidRootPart")
		if h and h.Health > 0 and part then
			local v, vis = cam:WorldToViewportPoint(part.Position)
			if vis then
				local d = (Vector2.new(v.X, v.Y) - center).Magnitude
				if d < bd and (not S.aimWall or visibleFrom(cam, part, m)) then
					best, bd = part, d
				end
			end
		end
	end
	if best then
		local v = cam:WorldToViewportPoint(best.Position)
		mousemoverel((v.X - center.X) * S.aimSmooth, (v.Y - center.Y) * S.aimSmooth)
	end
end

local function reloadStep()
	if not S.autoReload or not (G.Weapon and G.Weapon.ReloadGun) then
		return
	end
	local tool = heldTool()
	local st = tool and tool:FindFirstChild("ClientWeaponState")
	if st and st:FindFirstChild("CurrentAmmo") and st.CurrentAmmo.Value <= 0 and not st.IsReloading.Value then
		pcall(G.Weapon.ReloadGun, tool)
	end
end

local Silent = { shots = 0, redirected = 0, last = "none", lock = nil, lockPart = nil }

local function silentTarget(originCF)
	local cam = Workspace.CurrentCamera
	local look = originCF.LookVector
	local best, bestAng, bestPart = nil, math.rad(S.silentFov), nil
	for _, m in ipairs(Scan.mobs) do
		local h = m:FindFirstChildOfClass("Humanoid")
		local part = m:FindFirstChild(S.silentPart) or m:FindFirstChild("HumanoidRootPart") or m.PrimaryPart
		if h and h.Health > 0 and part then
			local to = part.Position - originCF.Position
			local dist = to.Magnitude
			if dist <= S.silentRange and dist > 1 then
				local ang = math.acos(math.clamp(look:Dot(to.Unit), -1, 1))
				if ang < bestAng and (not S.silentWall or visibleFrom(cam, part, m)) then
					best, bestAng, bestPart = m, ang, part
				end
			end
		end
	end
	return best, bestPart
end

local function silentRewrite(self, ...)
	if not (alive and S.silentAim) or typeof(self) ~= "Instance" or self.Name ~= "Shoot" or checkcaller() then
		return nil
	end
	local parent = self.Parent
	if not (parent and parent.Name == "Weapon") then
		return nil
	end
	Silent.shots += 1
	local args = table.pack(...)
	local origin = args[3]
	if typeof(origin) ~= "CFrame" or math.random(1, 100) > S.silentChance then
		return nil
	end
	local m, part = silentTarget(origin)
	if not (m and part) then
		return nil
	end
	args[3] = CFrame.lookAt(origin.Position, part.Position)

	local hits = args[4]
	if type(hits) == "table" and next(hits) ~= nil then
		local tool = args[2]
		local cfg = typeof(tool) == "Instance" and tool:FindFirstChild("WeaponConfiguration")
		local pv = cfg and cfg:FindFirstChild("PelletsPerBullet")
		local pellets = pv and math.max(1, pv.Value) or 1
		local hum = m:FindFirstChildOfClass("Humanoid")
		local tags = {}
		for i = 1, pellets do
			tags[tostring(i)] = hum
		end
		args[4] = tags
	end
	Silent.redirected += 1
	Silent.last = m.Name
	return args
end

local function installSilentAim()
	genv.IronhorseSilentFn = silentRewrite
	if genv.IronhorseSilentHooked then
		return
	end
	local ok, err = pcall(function()
		local orig = Instance.new("RemoteEvent").FireServer
		local old
		old = hookfunction(orig, newcclosure(function(self, ...)
			local f = genv.IronhorseSilentFn
			if f then
				local args = f(self, ...)
				if args then
					return old(self, table.unpack(args, 1, args.n))
				end
			end
			return old(self, ...)
		end))
	end)
	if ok then
		genv.IronhorseSilentHooked = true
	else
		warn("[Ironhorse] silent aim hook failed: " .. tostring(err))
	end
end
installSilentAim()

local circles

local function circleStep()
	local cam = Workspace.CurrentCamera
	if not (hasDrawing and cam) then
		return
	end
	if not circles then
		circles = {
			shadow = newDraw("Circle", { Thickness = 4, NumSides = 80, Filled = false, Color = Color3.new(0, 0, 0), Transparency = 0.45, Visible = false }),
			silent = newDraw("Circle", { Thickness = 1.5, NumSides = 80, Filled = false, Visible = false }),
			aim = newDraw("Circle", { Thickness = 1, NumSides = 80, Filled = false, Visible = false }),
			dot = newDraw("Circle", { Radius = 4, NumSides = 16, Filled = true, Visible = false }),
		}
	end
	local vp = cam.ViewportSize
	local center = vp / 2
	local silent, aim, dot, shadow = circles.silent, circles.aim, circles.dot, circles.shadow
	silent.Visible = S.showCircle and S.silentAim
	shadow.Visible = silent.Visible
	if silent.Visible then
		local r = math.tan(math.rad(math.min(S.silentFov, 85))) / math.tan(math.rad(cam.FieldOfView) / 2) * vp.Y / 2
		silent.Radius, silent.Position = math.min(r, vp.Y), center
		shadow.Radius, shadow.Position = silent.Radius, center
		silent.Color = Silent.lock and S.circleLockColor or S.circleColor
	end
	aim.Visible = S.showCircle and S.aimbot
	if aim.Visible then
		aim.Radius, aim.Position, aim.Color = S.aimFov, center, S.circleColor
	end
	dot.Visible = false
	if S.showCircle and S.silentAim and Silent.lockPart and Silent.lockPart.Parent then
		local v, onScreen = cam:WorldToViewportPoint(Silent.lockPart.Position)
		if onScreen then
			dot.Position, dot.Color, dot.Visible = Vector2.new(v.X, v.Y), S.circleLockColor, true
		end
	end
end

local function updateSilentLock()
	local cam = Workspace.CurrentCamera
	if S.silentAim and cam then
		Silent.lock, Silent.lockPart = silentTarget(cam.CFrame)
	else
		Silent.lock, Silent.lockPart = nil, nil
	end
end

local Player = { origSpeed = nil, origJump = nil, noclipParts = {}, flyBV = nil }

local function speedStep(dt)
	local hum, root = getHum(), getRoot()
	if not (hum and root) then
		return
	end
	if S.speedOn then
		Player.origSpeed = Player.origSpeed or hum.WalkSpeed
		if S.speedMode == "Humanoid" then
			hum.WalkSpeed = S.speed
		else
			local dir = hum.MoveDirection
			if dir.Magnitude > 0 then
				root.CFrame += dir.Unit * (S.speed - 16) * dt
			end
		end
	elseif Player.origSpeed then
		hum.WalkSpeed = Player.origSpeed
		Player.origSpeed = nil
	end
	if S.jumpOn then
		Player.origJump = Player.origJump or { hum.UseJumpPower, hum.JumpPower }
		hum.UseJumpPower = true
		hum.JumpPower = S.jump
	elseif Player.origJump then
		hum.UseJumpPower, hum.JumpPower = Player.origJump[1], Player.origJump[2]
		Player.origJump = nil
	end
end

local function noclipStep()
	local c = LP.Character
	if not c then
		return
	end
	if S.noclip then
		for _, p in ipairs(c:GetDescendants()) do
			if p:IsA("BasePart") and p.CanCollide then
				Player.noclipParts[p] = true
				p.CanCollide = false
			end
		end
	elseif next(Player.noclipParts) then
		for p in pairs(Player.noclipParts) do
			if p.Parent then
				p.CanCollide = true
			end
		end
		Player.noclipParts = {}
	end
end

local function flyStep()
	local hum, root = getHum(), getRoot()
	if not (hum and root) then
		return
	end
	if S.fly then
		local cam = Workspace.CurrentCamera
		local dir = Vector3.zero
		if UIS:IsKeyDown(Enum.KeyCode.W) then dir += cam.CFrame.LookVector end
		if UIS:IsKeyDown(Enum.KeyCode.S) then dir -= cam.CFrame.LookVector end
		if UIS:IsKeyDown(Enum.KeyCode.D) then dir += cam.CFrame.RightVector end
		if UIS:IsKeyDown(Enum.KeyCode.A) then dir -= cam.CFrame.RightVector end
		if UIS:IsKeyDown(Enum.KeyCode.Space) then dir += Vector3.yAxis end
		if UIS:IsKeyDown(Enum.KeyCode.LeftShift) then dir -= Vector3.yAxis end
		hum.PlatformStand = true
		root.AssemblyLinearVelocity = dir.Magnitude > 0 and dir.Unit * S.flySpeed or Vector3.zero
		Player.flying = true
	elseif Player.flying then
		hum.PlatformStand = false
		root.AssemblyLinearVelocity = Vector3.zero
		Player.flying = false
	end
end

local function healStep()
	if not S.autoHeal then
		return
	end
	local hum = getHum()
	if hum and hum.Health > 0 and hum.Health < hum.MaxHealth * S.healAt / 100 then
		task.spawn(useBandage)
	end
end

local function restock(target, keepGoing, onDone)
	if Dupe.running or Bonds.running then
		return false
	end
	local have = countTool("bandage")
	if have >= target then
		return false
	end
	local root = getRoot()
	scanItems()
	for _, m in ipairs(Scan.items) do
		local p = m.Name == "bandage" and isShopItem(m) and pivotPos(m)
		if p and root and (p - root.Position).Magnitude < 250 then
			Dupe.running = true
			task.spawn(function()
				takeShopItems({ bandage = true }, target - have, keepGoing)
				task.wait(0.8)
				Dupe.running = false
				if onDone then
					onDone(countTool("bandage") - have)
				end
			end)
			return true
		end
	end
	return false
end

local function restockStep()
	if S.restock then
		restock(S.restockTarget, function()
			return alive and S.restock
		end)
	end
end

local lastRescue, lastRestock, restockPause = 0, 0, 0

local function godStep()
	if not (S.godMode or (Bonds.running and S.bondGod)) then
		return
	end
	local hum = getHum()
	if not hum or hum.Health <= 0 then
		return
	end
	local frac = hum.Health / hum.MaxHealth
	if frac < S.godHeal / 100 then
		task.spawn(useBandage)
	end
	if Bonds.running and not Bonds.cancel and frac < 0.35 then
		Bonds.cancel = true
		notify("Auto Bonds", "Health is low, heading home.", "Warning", 6)
	end
	local have = countTool("bandage")
	if frac < 0.3 and have == 0 and Home and os.clock() - lastRescue > 8 then
		lastRescue = os.clock()
		local root = getRoot()
		if S.allowTeleport and root and not Bonds.running and (root.Position - Home.Position).Magnitude > 60 then
			root.CFrame = Home
		end
	end
	if have < S.godStock - 3 and os.clock() > restockPause and os.clock() - lastRestock > 5 then
		lastRestock = os.clock()
		restock(S.godStock, function()
			return alive and S.godMode
		end, function(gained)
			if gained <= 0 then
				restockPause = os.clock() + 30
			end
		end)
	end
end

local Ctl = { possessed = nil, ownedCount = 0, totalCount = 0 }
local mobStatus

local function mobRoot(m)
	return m:FindFirstChild("HumanoidRootPart") or m.PrimaryPart
end

local function ownsPart(p)
	local ok, r = pcall(isnetworkowner, p)
	return ok and r
end

local function claimPhysics()
	if S.claimPhysics then
		raiseSimRadius()
	end
end

local function controllerStep(dt)
	local root = getRoot()
	local owned, total = 0, 0
	local sel = asSet(S.mobSel2)
	local all = sel["* All mobs"]
	local cam = Workspace.CurrentCamera
	for _, m in ipairs(Scan.mobs) do
		local ty = classifyMob(m)
		if all or sel[ty] then
			local mr = mobRoot(m)
			if mr and root and (mr.Position - root.Position).Magnitude <= S.mobRange then
				total += 1
				if ownsPart(mr) then
					owned += 1
					if S.mobCtl and m ~= Ctl.possessed then
						local mode = S.mobMode
						if mode == "Freeze" then
							mr.AssemblyLinearVelocity = Vector3.zero
							mr.AssemblyAngularVelocity = Vector3.zero
						elseif mode == "Bring to me" then
							mr.CFrame = root.CFrame * CFrame.new(0, 0, -6)
						elseif mode == "Pull to crosshair" then
							mr.CFrame = CFrame.new(cam.CFrame.Position + cam.CFrame.LookVector * 40)
						elseif mode == "Send to void" then
							mr.CFrame = CFrame.new(mr.Position.X, -480, mr.Position.Z)
						elseif mode == "Orbit me" then
							local a = os.clock() * 1.5 + total
							mr.CFrame = CFrame.new(root.Position + Vector3.new(math.cos(a) * 14, 3, math.sin(a) * 14))
							mr.AssemblyLinearVelocity = Vector3.zero
						end
					end
				end
			end
		end
	end
	Ctl.ownedCount, Ctl.totalCount = owned, total

	local p = Ctl.possessed
	if p then
		local pr = p.Parent and mobRoot(p)
		local ph = p:FindFirstChildOfClass("Humanoid")
		if not pr or not ph or ph.Health <= 0 then
			Ctl.possessed = nil
			Workspace.CurrentCamera.CameraSubject = getHum()
		elseif ownsPart(pr) then
			local dir = Vector3.zero
			local look = Workspace.CurrentCamera.CFrame
			local flat = function(v)
				return Vector3.new(v.X, 0, v.Z).Unit
			end
			if UIS:IsKeyDown(Enum.KeyCode.W) then dir += flat(look.LookVector) end
			if UIS:IsKeyDown(Enum.KeyCode.S) then dir -= flat(look.LookVector) end
			if UIS:IsKeyDown(Enum.KeyCode.D) then dir += flat(look.RightVector) end
			if UIS:IsKeyDown(Enum.KeyCode.A) then dir -= flat(look.RightVector) end
			local vy = pr.AssemblyLinearVelocity.Y
			if UIS:IsKeyDown(Enum.KeyCode.Space) then vy = 40 end
			if dir.Magnitude > 0 then
				pr.CFrame = CFrame.lookAt(pr.Position, pr.Position + dir.Unit)
				pr.AssemblyLinearVelocity = dir.Unit * 28 + Vector3.new(0, vy, 0)
			else
				pr.AssemblyLinearVelocity = Vector3.new(0, vy, 0)
			end
		end
	end
	if mobStatus then
		mobStatus:Set(("In range: %d   |   physics owned by you: %d%s"):format(total, owned, Ctl.possessed and "   |   POSSESSING" or ""))
	end
end

local World = { saved = nil }

local function worldStep()
	local cam = Workspace.CurrentCamera
	if S.fovOn and cam then
		cam.FieldOfView = S.fov
	end
	if S.fullbright or S.noFog or S.clock then
		World.saved = World.saved
			or {
				Brightness = Lighting.Brightness,
				Ambient = Lighting.Ambient,
				OutdoorAmbient = Lighting.OutdoorAmbient,
				FogEnd = Lighting.FogEnd,
				FogStart = Lighting.FogStart,
				ClockTime = Lighting.ClockTime,
				GlobalShadows = Lighting.GlobalShadows,
			}
		if S.fullbright then
			Lighting.Brightness = 2
			Lighting.Ambient = Color3.fromRGB(190, 190, 190)
			Lighting.OutdoorAmbient = Color3.fromRGB(190, 190, 190)
			Lighting.GlobalShadows = false
		end
		if S.noFog then
			Lighting.FogEnd = 1e6
			Lighting.FogStart = 1e6
			for _, a in ipairs(Lighting:GetChildren()) do
				if a:IsA("Atmosphere") then
					a.Density = 0
					a.Haze = 0
				end
			end
		end
		if S.clock then
			Lighting.ClockTime = S.clockTime
		end
	elseif World.saved then
		for k, v in pairs(World.saved) do
			pcall(function()
				Lighting[k] = v
			end)
		end
		World.saved = nil
	end
end

local function trainText(path)
	local train = Scan.train
	local inst = train
	for _, n in ipairs(path) do
		inst = inst and inst:FindFirstChild(n)
	end
	if inst then
		local labels = {}
		for _, d in ipairs(inst:GetDescendants()) do
			if d:IsA("TextLabel") and d.Text ~= "" then
				labels[#labels + 1] = d.Text
			end
		end
		return table.concat(labels, " / ")
	end
	return "n/a"
end

local function trainStatus()
	local t = Scan.train
	if not (t and t.Parent) then
		return "No train found in the loaded world"
	end
	local fuel = trainText({ "RequiredComponents", "Controls", "Fuel" })
	local speed = trainText({ "RequiredComponents", "Controls", "Spedometer" })
	local dist = trainText({ "RequiredComponents", "Controls", "DistanceDial" })
	return ("Fuel: %s   |   Speed: %s   |   Distance: %s"):format(fuel, speed, dist)
end

local function tpToTrain(sit)
	if not teleportsAllowed("Train teleport") then
		return
	end
	local t = Scan.train
	local root = getRoot()
	if not (t and t.Parent and root) then
		notify("Train", "No train loaded.", "Warning")
		return
	end
	if sit then
		local seat = t:FindFirstChild("ConductorSeat", true)
		seat = seat and (seat:IsA("Seat") and seat or seat:FindFirstChildWhichIsA("Seat", true) or seat:FindFirstChildWhichIsA("VehicleSeat", true))
		if seat then
			root.CFrame = seat.CFrame * CFrame.new(0, 2, 0)
			task.wait(0.2)
			pcall(function()
				seat:Sit(getHum())
			end)
			return
		end
	end
	local p = pivotPos(t)
	if p then
		root.CFrame = CFrame.new(p + Vector3.new(0, 10, 0))
	end
end

bind(RunService.Heartbeat, function(dt)
	local ok, err = pcall(function()
		speedStep(dt)
		noclipStep()
		flyStep()
		controllerStep(dt)
		if S.allowTeleport and S.stickTrain and Scan.train and Scan.train.Parent then
			local root, p = getRoot(), pivotPos(Scan.train)
			if root and p and (root.Position - p).Magnitude > 160 then
				root.CFrame = CFrame.new(p + Vector3.new(0, 8, 0))
			end
		end
	end)
	if not ok then
		warn("[Ironhorse] heartbeat: " .. tostring(err))
	end
end)

bind(RunService.RenderStepped, function()
	local ok, err = pcall(function()
		renderESP()
		circleStep()
		aimStep()
		worldStep()
	end)
	if not ok then
		warn("[Ironhorse] render: " .. tostring(err))
	end
end)

bind(UIS.JumpRequest, function()
	if S.infJump then
		local h = getHum()
		if h then
			h:ChangeState(Enum.HumanoidStateType.Jumping)
		end
	end
end)

bind(LP.Idled, function()
	if S.antiAfk then
		pcall(function()
			VirtualUser:CaptureController()
			VirtualUser:ClickButton2(Vector2.zero)
		end)
	end
end)

bind(LP.CharacterAdded, function()
	Player.origSpeed, Player.origJump, Player.noclipParts = nil, nil, {}
	Combat.origConfig = {}
	task.wait(1)
	Player.flying = false
end)

spawnLoop(0.8, function()
	scanItems()
end)
spawnLoop(0.35, function()
	scanMobs()
	Scan.train = Scan.train and Scan.train.Parent and Scan.train or findTrain()
	rebuildTargets()
end)
spawnLoop(5, function()
	if S.espBanks then
		scanBanks()
	end
end)
spawnLoop(0.1, updateSilentLock)
spawnLoop(0.5, function()
	claimPhysics()
	applyConfigMods()
	reloadStep()
	healStep()
end)
spawnLoop(4, function()
	restockStep()
end)
spawnLoop(0.25, godStep)
spawnLoop(6, function()
	if S.fetchLoop and not Fetch.running then
		runFetch()
	end
end)

local Window = AirFlow:CreateWindow({
	Title = "Ironhorse",
	LoadingSubtitle = "Dead Rails  -  v" .. VERSION,
	ToggleUIKeybind = "RightControl",
	Size = UDim2.fromOffset(700, 520),
	Loading = false,
	ConfigurationSaving = { Enabled = true, FolderName = "Ironhorse", FileName = "DeadRails" },
})

local function T(name, desc, icon)
	return Window:Tab({ Name = name, Desc = desc, Icon = icon })
end

local function tog(tab, name, desc, flag, default, cb)
	return tab:Toggle({ Name = name, Desc = desc, Flag = flag, Default = default or false, Callback = cb })
end

local function sld(tab, name, flag, min, max, step, default, suffix, cb)
	return tab:Slider({ Name = name, Flag = flag, Min = min, Max = max, Step = step, Default = default, Suffix = suffix, Callback = cb })
end

local function mobOptions()
	local t = { "* All mobs" }
	for _, n in ipairs(MOB_TYPES) do
		t[#t + 1] = n
	end
	return t
end

local function itemOptions()
	local seen, out = {}, { ALL_ITEMS_LABEL }
	for _, n in ipairs(ITEM_LIST) do
		seen[n] = true
		out[#out + 1] = n
	end
	local extra = {}
	for n in pairs(Scan.seenItemNames) do
		if not seen[n] then
			extra[#extra + 1] = n
		end
	end
	table.sort(extra)
	for _, n in ipairs(extra) do
		out[#out + 1] = n
	end
	return out
end

local Home_ = T("Overview", "Status and quick actions", "home")
Home_:Section("Ironhorse")
Home_:Paragraph({
	Name = "Welcome",
	Content = "Dead Rails toolkit: ESP, item and bond collector, mob controller, movement and more. Toggle this window with Right Control.",
})
local homeInfo = Home_:Label({
	Text = "Loading...",
	Update = function()
		local root = getRoot()
		return ("Mobs: %d   Items loaded: %d   Horses: %d   Banks: %d   Train: %s"):format(#Scan.mobs, #Scan.items, #Scan.horses, #Scan.banks, (Scan.train and Scan.train.Parent) and "yes" or "no")
	end,
	UpdateRate = 1,
})
Home_:Button({
	Name = "Set home to my position",
	Desc = "Fetched items and bonds are delivered back here",
	Icon = "map-pin",
	Style = "Primary",
	Callback = function()
		local r = getRoot()
		if r then
			Home = r.CFrame
			notify("Home set", "New delivery location saved.", "Success")
		end
	end,
})
Home_:Button({
	Name = "Teleport home",
	Icon = "home",
	Callback = function()
		if teleportsAllowed("Teleport home") then
			goHome(false)
		end
	end,
})
Home_:Button({
	Name = "Rejoin server",
	Icon = "refresh-cw",
	Callback = function()
		pcall(function()
			TeleportService:Teleport(game.PlaceId, LP)
		end)
	end,
})

local P = T("Player", "Movement and survival", "user")
P:Section("Speed")
tog(P, "Speed boost", "Overrides your walk speed", "SpeedOn", false, function(v)
	S.speedOn = v
end)
P:Dropdown({ Name = "Speed method", Options = { "Humanoid", "CFrame" }, Default = "Humanoid", Callback = function(v)
	S.speedMode = type(v) == "table" and v[1] or v
end })
sld(P, "Walk speed", "WalkSpeed", 16, 150, 1, 32, "", function(v)
	S.speed = v
end)
tog(P, "Jump power", "Overrides jump strength", "JumpOn", false, function(v)
	S.jumpOn = v
end)
sld(P, "Jump value", "JumpPower", 50, 250, 1, 70, "", function(v)
	S.jump = v
end)
P:Section("Movement")
tog(P, "Infinite jump", nil, "InfJump", false, function(v)
	S.infJump = v
end)
local noclipT = tog(P, "Noclip", "Walk through walls", "Noclip", false, function(v)
	S.noclip = v
end)
local flyT = tog(P, "Fly", "WASD + Space / Shift", "Fly", false, function(v)
	S.fly = v
end)
sld(P, "Fly speed", "FlySpeed", 20, 250, 1, 70, "", function(v)
	S.flySpeed = v
end)
P:Keybind({ Name = "Fly hotkey", Default = Enum.KeyCode.F, Callback = function()
	flyT:Set(not S.fly)
end })
P:Keybind({ Name = "Noclip hotkey", Default = Enum.KeyCode.N, Callback = function()
	noclipT:Set(not S.noclip)
end })
P:Section("Survival")
P:Toggle({
	Name = "God mode",
	Desc = "Keeps duping bandages to fill your inventory and keeps your health topped up. Always starts off. It cannot stop a single huge hit",
	Default = false,
	Callback = function(v)
		S.godMode = v
	end,
})
sld(P, "Bandages to keep", "GodStock", 10, 80, 5, 40, "", function(v)
	S.godStock = v
end)
P:Label({
	Text = "",
	Update = function()
		return ("Bandages: %d   |   used: %d   |   healing %s"):format(countTool("bandage"), Heal.used, Heal.ok and "confirmed" or "not confirmed yet")
	end,
	UpdateRate = 1,
})
tog(P, "Auto heal", "Uses a bandage when your health is low", "AutoHeal", false, function(v)
	S.autoHeal = v
end)
sld(P, "Heal below", "HealAt", 10, 95, 5, 50, "%", function(v)
	S.healAt = v
end)
tog(P, "Auto restock bandages", "Fetches free bandages/snake oil from the map when you run low", "Restock", false, function(v)
	S.restock = v
end)
sld(P, "Keep at least", "RestockTarget", 1, 20, 1, 5, "", function(v)
	S.restockTarget = v
end)
tog(P, "Anti AFK", nil, "AntiAfk", true, function(v)
	S.antiAfk = v
end)

local C = T("Combat", "Aim and weapon tweaks", "crosshair")
C:Section("Aimbot")
tog(C, "Aimbot", "Hold the aim key, moves the mouse toward the nearest mob", "Aimbot", false, function(v)
	S.aimbot = v
end)
C:Dropdown({ Name = "Aim key", Options = { "Right mouse", "Left mouse", "Q", "E", "LeftAlt" }, Default = "Right mouse", Callback = function(v)
	v = type(v) == "table" and v[1] or v
	local map = {
		["Right mouse"] = Enum.UserInputType.MouseButton2,
		["Left mouse"] = Enum.UserInputType.MouseButton1,
		Q = Enum.KeyCode.Q, E = Enum.KeyCode.E, LeftAlt = Enum.KeyCode.LeftAlt,
	}
	S.aimKey = map[v] or S.aimKey
end })
C:Dropdown({ Name = "Aim part", Options = { "Head", "UpperTorso", "HumanoidRootPart" }, Default = "Head", Callback = function(v)
	S.aimPart = type(v) == "table" and v[1] or v
end })
sld(C, "FOV radius", "AimFov", 40, 600, 5, 180, "px", function(v)
	S.aimFov = v
end)
sld(C, "Smoothing", "AimSmooth", 5, 100, 5, 35, "%", function(v)
	S.aimSmooth = v / 100
end)
tog(C, "Wall check", "Ignore targets behind cover", "AimWall", true, function(v)
	S.aimWall = v
end)
C:Section("Silent aim")
tog(C, "Silent aim", "Redirects your shots at the nearest mob without moving your camera (untested on live enemies)", "SilentAim", false, function(v)
	S.silentAim = v
end)
sld(C, "Silent FOV", "SilentFov", 3, 60, 1, 25, " deg", function(v)
	S.silentFov = v
end)
C:Dropdown({ Name = "Silent hit part", Options = { "Head", "UpperTorso", "HumanoidRootPart" }, Default = "Head", Callback = function(v)
	S.silentPart = type(v) == "table" and v[1] or v
end })
sld(C, "Hit chance", "SilentChance", 1, 100, 1, 100, "%", function(v)
	S.silentChance = v
end)
sld(C, "Max distance", "SilentRange", 50, 800, 10, 400, " studs", function(v)
	S.silentRange = v
end)
tog(C, "Visible targets only", nil, "SilentWall", true, function(v)
	S.silentWall = v
end)
tog(C, "Show aim circle", "Draws the silent aim and aimbot ranges, turns green on a lock", "ShowCircle", true, function(v)
	S.showCircle = v
end)
C:ColorPicker({ Name = "Circle color", Color = S.circleColor, Callback = function(c)
	S.circleColor = c
end })
C:ColorPicker({ Name = "Locked color", Color = S.circleLockColor, Callback = function(c)
	S.circleLockColor = c
end })
C:Label({ Text = "", Update = function()
	return ("Shots seen: %d   redirected: %d   last target: %s"):format(Silent.shots, Silent.redirected, Silent.last)
end, UpdateRate = 1 })
C:Section("Weapon")
tog(C, "Auto reload", "Reloads the held gun when the magazine is empty", "AutoReload", false, function(v)
	S.autoReload = v
end)
tog(C, "No recoil", "Client-side", "NoRecoil", false, function(v)
	S.noRecoil = v
	if not v then
		restoreConfig()
	end
end)
tog(C, "No spread", "Client-side", "NoSpread", false, function(v)
	S.noSpread = v
	if not v then
		restoreConfig()
	end
end)
tog(C, "Instant aim and equip", "Client-side", "InstantADS", false, function(v)
	S.instantADS = v
	if not v then
		restoreConfig()
	end
end)

local V = T("Visuals", "ESP and colors", "eye")
V:Section("ESP")
tog(V, "Enable ESP", nil, "EspOn", false, function(v)
	S.espOn = v
end)
V:Dropdown({
	Name = "Style",
	Options = { "Corners", "Box", "Text only" },
	Default = "Corners",
	Callback = function(v)
		S.espStyle = type(v) == "table" and v[1] or v
	end,
})
local SHOW_KEYS = {
	Mobs = "espMobs",
	Bonds = "espBonds",
	Items = "espItems",
	Banks = "espBanks",
	Horses = "espHorses",
	["Friendly NPCs"] = "espFriendly",
	Players = "espPlayers",
	Train = "espTrain",
}
V:Dropdown({
	Name = "Show",
	Options = { "Mobs", "Bonds", "Items", "Banks", "Horses", "Friendly NPCs", "Players", "Train" },
	Multi = true,
	Default = { "Mobs", "Bonds", "Banks" },
	Callback = function(v)
		local set = asSet(v)
		for label, key in pairs(SHOW_KEYS) do
			S[key] = set[label] == true
		end
	end,
})
V:Section("Details")
tog(V, "Names", nil, "EspName", true, function(v)
	S.espName = v
end)
tog(V, "Distance", nil, "EspDist", true, function(v)
	S.espDist = v
end)
tog(V, "Health bars", nil, "EspHealth", true, function(v)
	S.espHealth = v
end)
tog(V, "Tracers", nil, "EspTracer", false, function(v)
	S.espTracer = v
end)
tog(V, "Chams", "Soft highlight on the nearest mobs", "EspChams", false, function(v)
	S.espChams = v
end)
sld(V, "Range", "EspMaxDist", 100, 3000, 50, 1200, " studs", function(v)
	S.espMaxDist = v
end)
sld(V, "Item range", "EspItemDist", 50, 1000, 10, 250, " studs", function(v)
	S.espItemDist = v
end)
sld(V, "Text size", "EspText", 10, 20, 1, 13, "", function(v)
	S.espTextSize = v
end)
V:Section("Filters")
V:Dropdown({
	Name = "Mobs to show",
	Options = mobOptions(),
	Multi = true,
	Default = { "* All mobs" },
	Callback = function(v)
		S.mobSel = v
	end,
})
S.mobSel = { "* All mobs" }
local itemEspDD = V:Dropdown({
	Name = "Items to show",
	Options = itemOptions(),
	Multi = true,
	Default = {},
	Callback = function(v)
		S.itemSel = v
	end,
})
V:Section("Colors")
local COLOR_KINDS = {
	Bonds = "bond",
	Items = "item",
	Banks = "bank",
	Horses = "horse",
	["Friendly NPCs"] = "friendly",
	Players = "player",
	Train = "train",
}
local colorOptions = { "Bonds", "Items", "Banks", "Horses", "Friendly NPCs", "Players", "Train" }
for _, n in ipairs(MOB_TYPES) do
	colorOptions[#colorOptions + 1] = n
end
local colorFor = "Bonds"
local colorPicker
local function currentColor(name)
	local kind = COLOR_KINDS[name]
	if kind then
		return ESP.colors[kind]
	end
	local _, _, col = classifyMob({ Name = name })
	return col
end
V:Dropdown({
	Name = "Color for",
	Options = colorOptions,
	Default = "Bonds",
	Callback = function(v)
		colorFor = type(v) == "table" and v[1] or v
		if colorPicker then
			pcall(colorPicker.Set, colorPicker, currentColor(colorFor), true)
		end
	end,
})
colorPicker = V:ColorPicker({
	Name = "Color",
	Color = ESP.colors.bond,
	Callback = function(c)
		local kind = COLOR_KINDS[colorFor]
		if kind then
			ESP.colors[kind] = c
		else
			MobColors[colorFor] = c
		end
	end,
})
V:Button({
	Name = "Reset colors",
	Callback = function()
		MobColors = {}
		ESP.colors = {
			bond = Color3.fromRGB(255, 215, 80),
			item = Color3.fromRGB(110, 200, 255),
			player = Color3.fromRGB(255, 255, 255),
			horse = Color3.fromRGB(190, 140, 90),
			friendly = Color3.fromRGB(90, 235, 140),
			train = Color3.fromRGB(255, 160, 60),
			bank = Color3.fromRGB(255, 90, 90),
		}
		notify("Colors", "Reset to defaults.", "Success")
	end,
})

local I = T("Item Fetcher", "Bring loose items to you", "package")
I:Section("Choose items")
local fetchDD = I:Dropdown({
	Name = "Items to fetch",
	Desc = "Everything you select is collected from the loaded map",
	Options = itemOptions(),
	Multi = true,
	Default = {},
	Callback = function(v)
		S.fetchSel = v
	end,
})
I:Button({
	Name = "Refresh item list",
	Desc = "Adds item names currently found in the world",
	Icon = "refresh-cw",
	Callback = function()
		scanItems()
		local opts = itemOptions()
		fetchDD:Refresh(opts, true)
		itemEspDD:Refresh(opts, true)
		notify("Item list", ("%d entries."):format(#opts), "Success")
	end,
})
I:Section("Behaviour")
tog(I, "Free items only", "Skips anything sold in a shop", "FetchFree", true, function(v)
	S.fetchFree = v
end)
sld(I, "Search range", "FetchRange", 100, 5000, 50, 1500, " studs", function(v)
	S.fetchRange = v
end)
tog(I, "Ride a horse", "Mounts the nearest free horse and travels on it", "UseHorse", false, function(v)
	S.useHorse = v
end)
tog(I, "Auto equip sack", "Needed for storing items", "AutoSack", true, function(v)
	S.autoSack = v
end)
tog(I, "Return home afterwards", nil, "ReturnHome", true, function(v)
	S.returnHome = v
end)
I:Section("Run")
I:Button({
	Name = "Fetch selected items",
	Style = "Primary",
	Icon = "download",
	Callback = runFetch,
})
I:Button({
	Name = "Stop",
	Icon = "square",
	Callback = function()
		Fetch.cancel = true
		Bonds.cancel = true
	end,
})
tog(I, "Auto fetch loop", "Repeats every few seconds", "FetchLoop", false, function(v)
	S.fetchLoop = v
end)
statusLabel = I:Label({ Text = "Idle" })

I:Section("Shop dupe")
I:Paragraph({
	Name = "How it works",
	Content = "Takes the selected shop items straight off the shelf without paying. The shop restocks each slot about a second later, so it keeps going until your amount is reached. Stand in or near the store.",
})
local dupeDD = I:Dropdown({
	Name = "Items to duplicate",
	Options = { "bandage", "snake_oil", "revolver", "navy_revolver", "shotgun", "blunderbuss", "lantern", "ammo_light", "ammo_medium", "ammo_shells", "ammo_arrow" },
	Multi = true,
	Default = { "bandage", "snake_oil" },
	Callback = function(v)
		S.dupeSel = v
	end,
})
sld(I, "Amount", "DupeMax", 1, 200, 1, 30, "", function(v)
	S.dupeMax = v
end)
dupeToggle = I:Toggle({
	Name = "Run dupe",
	Desc = "Switches itself off when the amount is reached",
	Default = false,
	Callback = function(v)
		S.dupe = v
		if v then
			runDupe()
		end
	end,
})
dupeLabel = I:Label({ Text = "Idle" })

local B = T("Bonds", "One switch bond farming", "gem")
B:Section("Auto bonds")
bondToggle = B:Toggle({
	Name = "Auto bonds",
	Desc = "Switch on to collect every bond on the map, switch off to stop and come home",
	Default = false,
	Callback = function(v)
		if v then
			task.spawn(bondSweep)
		else
			Bonds.cancel = true
		end
	end,
})
bondStatus = B:Label({ Text = "Idle" })
bondLabel = B:Label({
	Text = "",
	Update = function()
		return ("Bonds left on the map: %d   |   collected this session: %d"):format(#bondIdsLeft(), Bonds.total)
	end,
	UpdateRate = 1.5,
})
B:Section("Options")
tog(B, "Ride a horse", "Sits on the nearest horse if you are not on one. Walking is the more reliable choice", "BondHorse", false, function(v)
	S.bondHorse = v
end)
tog(B, "God mode while running", "Fills your bandages first and keeps your health topped up for the whole run, exactly like God mode. It does not touch the God mode checkbox", "BondGod", true, function(v)
	S.bondGod = v
end)
B:Paragraph({
	Name = "Good to know",
	Content = "Teleport features are paused by default. Switch them on in Settings to use this. It only visits the known bank vaults, bonds do not respawn during a match, and it stops and heads home if your health gets low.",
})

local MS = T("Mastery", "XP and points", "award")
MS:Section("Progress")
MS:Label({
	Text = "",
	Update = function()
		local ok, d = pcall(function()
			return G.pdc.getPlayerDataReplica().Data
		end)
		if not (ok and d) then
			return "Data not loaded"
		end
		local xp = d.masteryXP or 0
		return ("Mastery XP: %d   |   %d to the next point   |   unspent points: %d"):format(xp, 200 - xp % 200, d.masteryPoints or 0)
	end,
	UpdateRate = 2,
})
MS:Paragraph({
	Name = "How points are earned",
	Content = "Every 200 XP is one point. The server awards the XP: 1 per 100 studs the train travels, 5 per kill, 10 per horse tamed, 15 per revive, 20 per bounty, 25 per night survived and 500 for finishing a run. None of it can be set from the client, so there is no safe switch for it. A fueled train that reaches the end is the biggest source.",
})

local TR = T("Train", "Dashboard and helpers", "train-front")
TR:Section("Live status")
TR:Label({ Text = "", Update = trainStatus, UpdateRate = 0.5 })
TR:Paragraph({
	Name = "About train speed",
	Content = "Speed, acceleration and fuel burn run on the server (default train: max 65, 0.2 acceleration, 240 fuel). None of the train's physics parts are owned by your client, so a speed slider cannot work and is intentionally not offered.",
})
TR:Section("Helpers")
TR:Button({
	Name = "Teleport to train",
	Icon = "navigation",
	Callback = function()
		tpToTrain(false)
	end,
})
TR:Button({
	Name = "Sit in the conductor seat",
	Icon = "armchair",
	Callback = function()
		tpToTrain(true)
	end,
})
tog(TR, "Stay near the train", "Teleports you back if you get left behind", "StickTrain", false, function(v)
	S.stickTrain = v
end)

local M = T("Mob Controller", "Move and control mobs", "skull")
M:Paragraph({
	Name = "Read this first",
	Content = "Only mobs whose physics your client owns can be moved. The status line shows how many that is. 'Claim physics' asks the server for a huge simulation radius, which often hands you ownership of nearby mobs.",
})
mobStatus = M:Label({ Text = "In range: 0   |   physics owned by you: 0" })
tog(M, "Claim physics", "Raises your simulation radius", "ClaimPhysics", false, function(v)
	S.claimPhysics = v
end)
M:Section("Mass control")
tog(M, "Enable controller", nil, "MobCtl", false, function(v)
	S.mobCtl = v
end)
M:Dropdown({ Name = "Mode", Options = { "Freeze", "Bring to me", "Pull to crosshair", "Send to void", "Orbit me" }, Default = "Freeze", Callback = function(v)
	S.mobMode = type(v) == "table" and v[1] or v
end })
M:Dropdown({
	Name = "Affect mobs",
	Options = mobOptions(),
	Multi = true,
	Default = { "* All mobs" },
	Callback = function(v)
		S.mobSel2 = v
	end,
})
S.mobSel2 = { "* All mobs" }
sld(M, "Range", "MobRange", 20, 600, 10, 150, " studs", function(v)
	S.mobRange = v
end)
M:Section("Possess one mob")
M:Button({
	Name = "Possess nearest mob",
	Desc = "WASD to walk it, Space to jump",
	Style = "Primary",
	Icon = "ghost",
	Callback = function()
		local root = getRoot()
		local best, bd = nil, math.huge
		for _, m in ipairs(Scan.mobs) do
			local mr = mobRoot(m)
			if mr and root then
				local d = (mr.Position - root.Position).Magnitude
				if d < bd and ownsPart(mr) then
					best, bd = m, d
				end
			end
		end
		if best then
			Ctl.possessed = best
			Workspace.CurrentCamera.CameraSubject = best:FindFirstChildOfClass("Humanoid")
			notify("Possessed", best.Name, "Success")
		else
			notify("Possess", "No mob with physics owned by you in range. Try Claim physics.", "Warning")
		end
	end,
})
M:Button({
	Name = "Release",
	Icon = "log-out",
	Callback = function()
		Ctl.possessed = nil
		local h = getHum()
		if h then
			Workspace.CurrentCamera.CameraSubject = h
		end
	end,
})

local W = T("World", "Lighting and camera", "globe")
tog(W, "Fullbright", nil, "Fullbright", false, function(v)
	S.fullbright = v
end)
tog(W, "Remove fog", nil, "NoFog", false, function(v)
	S.noFog = v
end)
tog(W, "Force time of day", nil, "ClockOn", false, function(v)
	S.clock = v
end)
sld(W, "Hour", "ClockTime", 0, 24, 0.5, 14, "h", function(v)
	S.clockTime = v
end)
tog(W, "Custom field of view", nil, "FovOn", false, function(v)
	S.fovOn = v
end)
sld(W, "FOV", "Fov", 40, 120, 1, 70, "", function(v)
	S.fov = v
end)

local ST = T("Settings", "Config and unload", "settings")
ST:Section("Teleports")
ST:Toggle({
	Name = "Allow teleport features",
	Desc = "Auto bonds, item fetch, train and home teleports. Paused by default and never saved, because the game may reject or punish long teleports",
	Default = false,
	Callback = function(v)
		S.allowTeleport = v
	end,
})
ST:Section("Interface")
ST:Keybind({ Name = "Toggle UI", Default = Enum.KeyCode.RightControl, OnChanged = function(k)
	pcall(function()
		Window:SetKeybind(k)
	end)
end })
ST:Button({
	Name = "Unload Ironhorse",
	Style = "Primary",
	Icon = "power",
	Callback = function()
		if genv.IronhorseUnload then
			genv.IronhorseUnload()
		end
	end,
})
pcall(function()
	ST:ConfigManager({ Name = "Configs" })
end)
ST:Section("Credits")
ST:Label({ Text = "Ironhorse v" .. VERSION .. "   -   UI by AirFlow" })

genv.Ironhorse = {
	S = S, Scan = Scan, Fetch = Fetch, Bonds = Bonds, ESP = ESP, Ctl = Ctl, Travel = Travel,
	Silent = Silent, Heal = Heal, useBandage = useBandage, takeShopItems = takeShopItems, bondIdsLeft = bondIdsLeft, circlesRef = function() return circles end, runFetch = runFetch, runDupe = runDupe, Dupe = Dupe, bondSweep = bondSweep, collectModel = collectModel, scanItems = scanItems,
	classifyMob = classifyMob, mountHorse = mountHorse, tpToTrain = tpToTrain, trainStatus = trainStatus,
	setHome = function(cf) Home = cf end, getHome = function() return Home end, Window = Window,
}

function genv.IronhorseUnload()
	if not alive then
		return
	end
	alive = false
	S.speedOn, S.jumpOn, S.fly, S.noclip, S.fullbright, S.noFog, S.clock, S.mobCtl = false, false, false, false, false, false, false, false
	pcall(function()
		Player.flying = true
		flyStep()
		speedStep(0)
		noclipStep()
		worldStep()
	end)
	restoreConfig()
	Ctl.possessed = nil
	local h = getHum()
	if h then
		pcall(function()
			Workspace.CurrentCamera.CameraSubject = h
		end)
	end
	if Travel.anchoredByUs then
		local r = getRoot()
		if r then
			r.Anchored = false
		end
	end
	clearChams()
	for _, c in ipairs(Maid.conns) do
		pcall(function()
			c:Disconnect()
		end)
	end
	for _, d in ipairs(Maid.drawings) do
		pcall(function()
			d:Remove()
		end)
	end
	for _, i in ipairs(Maid.instances) do
		pcall(function()
			i:Destroy()
		end)
	end
	pcall(function()
		Window:Destroy()
	end)
	genv.IronhorseUnload = nil
	genv.Ironhorse = nil
	genv.IronhorseSilentFn = nil
end

notify("Ironhorse", ("Loaded v%s. Press Right Control to hide or show."):format(VERSION), "Success", 5)
return Window
