--[[
  PET STUDIO SPAWNER  -  made by @Eric_adoptme on TikTok!  <3
  Client-side only (MacSploit and Delta). K = hide / show, X = close.
  Only the spawner (type a name, Mega / Neon / Ride / Fly) and the Tricks tab.

  INDEX
    1. Setup ........ services, game modules, helpers
    2. Pets ......... spawn / equip / ride / fly, router hook, tricks logic
    3. Engines ...... neon look of spawned pets
    4. Tabs ......... Pets, Tricks
    5. Extras ....... dragging
]]
-- only for ADOPTMESER30 (made by @Eric_adoptme on TikTok!)
do
    local lp = game:GetService("Players").LocalPlayer
    local nm = lp and lp.Name:lower() or ""
    if nm ~= "adoptmeser30" and nm ~= "bnvvies" then
        pcall(function() game:GetService("StarterGui"):SetCore("SendNotification", { Title = "Pet Studio", Text = "This script is private.", Duration = 4 }) end)
        return
    end
end
local __dbg = function(msg, quiet)
    msg = tostring(msg)
    print(msg)
    if quiet then return end
    pcall(function()
        game:GetService("StarterGui"):SetCore("SendNotification", {Title = "Pet Studio", Text = msg:sub(1, 200), Duration = 10})
    end)
end
__dbg("[Spawner] lean build started", true)
local __stage, __done = "start", false
task.delay(10, function() if not __done then __dbg("[Spawner] STUCK at: " .. tostring(__stage)) end end)
task.delay(30, function() if not __done then __dbg("[Spawner] STILL STUCK at: " .. tostring(__stage)) end end)

local __ok, __err = xpcall(function()
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local LocalPlayer = Players.LocalPlayer
local playerGui = LocalPlayer:WaitForChild("PlayerGui")

local Compat = {}
do
    local env = (getgenv and getgenv()) or _G

    local function firstFn(names)
        for _, n in ipairs(names) do
            local f = rawget(env, n) or (getfenv and getfenv()[n])
            if type(f) == "function" then return f end
            -- dotted names such as "syn.set_thread_identity"
            local obj = env
            for part in string.gmatch(n, "[^%.]+") do
                obj = type(obj) == "table" and obj[part] or nil
            end
            if type(obj) == "function" then return obj end
        end
    end

    local setId = firstFn({"set_thread_identity", "setthreadidentity", "setidentity", "set_identity", "syn.set_thread_identity"})
    local getId = firstFn({"get_thread_identity", "getthreadidentity", "getidentity", "get_identity", "syn.get_thread_identity"})
    local setRO = firstFn({"setreadonly", "make_writeable"})
    Compat.getgc = firstFn({"getgc", "get_gc_objects", "getgcobjects"})
    Compat.clip = firstFn({"setclipboard", "toclipboard", "set_clipboard", "Clipboard.set"})

    function Compat.getIdentity()
        if getId then
            local ok, v = pcall(getId)
            if ok and v then return v end
        end
        return 8
    end

    function Compat.setIdentity(n)
        if setId then pcall(setId, n) end
    end

    -- Run fn with elevated identity, always restoring afterwards
    function Compat.withIdentity(n, fn)
        local old = Compat.getIdentity()
        Compat.setIdentity(n)
        local ok, err = pcall(fn)
        Compat.setIdentity(old)
        if not ok then warn("[Compat] " .. tostring(err)) end
    end

    -- Unfreeze a module table so we can hook it
    function Compat.unfreeze(t)
        local frozen = false
        pcall(function() frozen = table.isfrozen(t) end)
        if not frozen then return end
        if setRO then
            pcall(setRO, t, false)
        else
            warn("[Compat] Module table is frozen and this executor has no setreadonly")
        end
    end
end
-- ===== ONE RUN AT A TIME =====
-- Running the script again, or closing it with the X, leaves nothing of the older run working: its loops (while Compat.alive()),
-- its connections to global signals (Compat.track / Compat.conns), its render steps and its windows (Compat.guis).
-- The game hooks kept in getgenv (router, FocusPetApp, salon helpers, weather) and the spawned pets are NOT touched: the next run adopts them.
do
    local env = (getgenv and getgenv()) or _G
    -- 1) the previous run shuts itself down, then any window an even older run left behind is removed
    if type(env.__PS_shutdown) == "function" then pcall(env.__PS_shutdown) end
    env.__PS_shutdown = nil
    do
        local stale = {PetStudio = true, PetStudioHatchOverlay = true, PetStudioPickOverlay = true, PetStudioTickets = true, PetStudioCopyPlayer = true}
        local roots = {playerGui}
        pcall(function() roots[#roots + 1] = game:GetService("CoreGui") end)
        pcall(function()
            local h = gethui and gethui()
            if h then roots[#roots + 1] = h end
        end)
        for _, root in ipairs(roots) do
            pcall(function()
                for _, ch in ipairs(root:GetChildren()) do
                    if ch:IsA("ScreenGui") and stale[ch.Name] then pcall(function() ch:Destroy() end) end
                end
            end)
        end
    end
    -- 2) this run
    env.__PS_runId = (tonumber(env.__PS_runId) or 0) + 1
    Compat.runId = env.__PS_runId
    Compat.closed = false
    Compat.alive = function() return ((getgenv and getgenv()) or _G).__PS_runId == Compat.runId and not Compat.closed end
    Compat.conns = {}        -- connections and {Disconnect = fn} clean-ups of this run
    Compat.trackedConns = {} -- connections to global signals (input, RunService, workspace, the game's own GUIs ...)
    Compat.guis = {}         -- this run's ScreenGuis (main window, hatch overlay, backpack picker)
    -- every name this script binds with BindToRenderStep (PS_EyeSync: bound by older builds only)
    Compat.renderSteps = {"SpawnerPaint", "SpawnerPaint2", "SpawnerHold", "SpawnerHold2", "SpawnerSeat", "SpawnerFakePaint", "PS_EyeSync", "PS_CamLock", "PS_RecInvis", "PS_RecPath"}
    -- ACTIONS: every feature that can be switched or run from a key lives here (Keys tab). A feature adds itself with
    -- Compat.addAction{ id, name, cat, kind = "toggle" | "button", run = fn, get = fn -> bool (toggles), tool = true (Tools tab) }.
    -- No key is bound by default; the Keys tab binds any key to any action (saved).
    Compat.actions, Compat.actionOrder = {}, {}
    Compat.addAction = function(def)
        if type(def) ~= "table" or type(def.id) ~= "string" or type(def.run) ~= "function" then return end
        if not Compat.actions[def.id] then Compat.actionOrder[#Compat.actionOrder + 1] = def.id end
        Compat.actions[def.id] = def
    end
    Compat.runAction = function(id)
        local d = Compat.actions[id]
        if not d then return end
        local okR, err = pcall(d.run)
        if not okR then warn("[Pet Studio] action " .. id .. ": " .. tostring(err)) end
        if Compat.actionsChanged then pcall(Compat.actionsChanged) end
    end
    Compat.track = function(conn)
        if conn == nil then return conn end
        local list = Compat.trackedConns
        if #list >= 256 then -- forget the ones that already disconnected themselves
            local keep = {}
            for _, c in ipairs(list) do
                local okC, live = pcall(function() return c.Connected end)
                if not okC or live ~= false then keep[#keep + 1] = c end
            end
            list = keep
            Compat.trackedConns = keep
        end
        list[#list + 1] = conn
        if Compat.closed then pcall(function() conn:Disconnect() end) end
        return conn
    end
    -- animate (optional): function(destroy) that plays the closing animation and calls destroy() when it ends (the X button)
    Compat.shutdown = function(animate)
        if Compat.closed then return end
        Compat.closed = true
        for _, c in ipairs(Compat.trackedConns) do pcall(function() c:Disconnect() end) end
        Compat.trackedConns = {}
        local conns = Compat.conns or {}
        Compat.conns = {}
        for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
        -- FASE 1: the mega paint of one pet keeps 3 extra connections (RenderStepped / Heartbeat / Stepped) in Compat.paintConns; they were
        -- only cut by stopPaint, so after closing / re-running the old run kept painting the pet every frame next to the new run.
        -- Each Disconnect is in its own pcall (an already-cut connection is harmless); the list is emptied so nothing keeps them.
        local pconns = Compat.paintConns or {}
        Compat.paintConns = {}
        for _, c in ipairs(pconns) do pcall(function() c:Disconnect() end) end
        for _, name in ipairs(Compat.renderSteps) do
            pcall(function() game:GetService("RunService"):UnbindFromRenderStep(name) end)
        end
        local function destroyGuis()
            for _, g in ipairs(Compat.guis) do pcall(function() g:Destroy() end) end
            Compat.guis = {}
        end
        if type(animate) == "function" then
            if not pcall(animate, destroyGuis) then destroyGuis() end
        else
            destroyGuis()
        end
    end
    env.__PS_shutdown = Compat.shutdown
end
-- ============ 1. SETUP - game modules ============
__stage = "loading game modules"
local Fsys = require(ReplicatedStorage:WaitForChild("Fsys"))
local Load = Fsys.load
-- Loads a game module; each attempt runs in its own thread with a timeout,
-- because Fsys.load can wait forever on a module name that no longer exists.
-- ============ FASE 1 (lag): shared cache of a model's descendants ============
-- PROBLEM: several per-frame / per-0.4 s loops called model:GetDescendants() on the same pet again and again (the "all pet mega
-- paint" refresh did it up to 5+ times per pet every 0.35 s; the held pet every 6 frames). Each call builds a new table of ~100 items.
-- FIX: the list is built once per model and only rebuilt after something is added to / removed from that model (DescendantAdded /
-- DescendantRemoving mark it dirty), so callers get exactly what GetDescendants() would return now.
-- CLEANUP: entries are weak-keyed; the 3 connections per model are disconnected when the model leaves the game (AncestryChanged ->
-- parent nil) and are tracked by Compat.track, so a re-run / shutdown disconnects them too.
do
    local cache = setmetatable({}, { __mode = "k" })
    local function drop(model)
        local e = cache[model]
        if not e then return end
        cache[model] = nil
        for _, c in ipairs(e.conns) do pcall(function() c:Disconnect() end) end
    end
    local function entry(model)
        local e = cache[model]
        if e then return e end
        e = { conns = {}, dirty = true }
        cache[model] = e
        local function dirty() e.dirty = true end
        e.conns[1] = model.DescendantAdded:Connect(dirty)
        -- DescendantRemoving fires BEFORE the object is gone: a rebuild in that same moment would still list it, so mark dirty again
        -- right after the removal finished (task.defer) - a removed / destroyed object can never stay in the list
        e.conns[2] = model.DescendantRemoving:Connect(function()
            e.dirty = true
            task.defer(function() e.dirty = true end)
        end)
        -- the model (or any ancestor) left the game: forget it and disconnect (AncestryChanged also fires for ancestor moves)
        e.conns[3] = model.AncestryChanged:Connect(function()
            if not model:IsDescendantOf(game) then drop(model) end
        end)
        if Compat.track then for _, c in ipairs(e.conns) do Compat.track(c) end end
        return e
    end
    -- every descendant (same as model:GetDescendants()); the returned table must only be read, never changed
    Compat.descOf = function(model)
        if typeof(model) ~= "Instance" then return {} end
        -- not in the game (nil parent, or inside something that is not in the game): no caching, nothing could clean it up
        if not model:IsDescendantOf(game) then return model:GetDescendants() end
        local e = entry(model)
        if e.dirty or not e.all then
            e.all = model:GetDescendants()
            e.parts = nil
            e.dirty = false
        end
        return e.all
    end
    -- only the BaseParts among them (same order)
    Compat.partsOf = function(model)
        local all = Compat.descOf(model)
        local e = cache[model]
        if e and e.parts and e.all == all then return e.parts end
        local list = {}
        for _, d in ipairs(all) do if d:IsA("BasePart") then list[#list + 1] = d end end
        if e then e.parts = list end
        return list
    end
end

local function SafeLoad(...)
    local names = {...}
    for _, name in ipairs(names) do
        __stage = "loading module: " .. name
        local done, result = false, nil
        local th = task.spawn(function()
            -- BUG FIX: loaded with the game's own permission level; from the executor's level some modules refused to load
            -- ("Cannot require a non-RobloxScript module from a RobloxScript": PetRigs, NeonVFXHelper ...)
            if Compat.setIdentity then Compat.setIdentity(2) end
            local ok, mod = pcall(Load, name)
            if ok then result = mod end
            done = true
        end)
        local t0 = os.clock()
        while not done and os.clock() - t0 < 1.5 do task.wait(0.05) end
        if done and result ~= nil then
            print("[Loader] OK: " .. name)
            return result
        end
        if not done then pcall(task.cancel, th) end
        warn("[Loader] Skipped (failed or timed out): " .. name)
    end
    return nil
end
local ClientData = SafeLoad("ClientData")
local RouterClient = SafeLoad("RouterClient")
local UIManager = SafeLoad("UIManager")
local InventoryDB = SafeLoad("InventoryDB")
local KindDB = SafeLoad("KindDB")
local DownloadClient = SafeLoad("DownloadClient")
local AnimationManager = SafeLoad("AnimationManager")
local PetEntityManager = SafeLoad("PetEntityManager")
for name, mod in pairs({ClientData=ClientData, RouterClient=RouterClient, UIManager=UIManager, InventoryDB=InventoryDB,
        KindDB=KindDB, DownloadClient=DownloadClient, AnimationManager=AnimationManager, PetEntityManager=PetEntityManager}) do
    if mod == nil then error("Required game module missing: " .. name) end
end
-- BUG FIX: a game screen (UIManager.apps.X) is loaded the first time something asks for it. When the script asked first, the load ran
-- at the executor's level and failed ("Cannot require ... from a RobloxScript" in UIManager.get_class). Loading always runs at the
-- game's level now. The original function is kept in getgenv, so running the script again does not wrap it twice.
pcall(function()
    local envU = (getgenv and getgenv()) or _G
    if type(UIManager.get_class) ~= "function" then return end
    envU.__PS_origGetClass = envU.__PS_origGetClass or UIManager.get_class
    local orig = envU.__PS_origGetClass
    Compat.unfreeze(UIManager)
    UIManager.get_class = function(...)
        local old = Compat.getIdentity()
        if old ~= 2 then Compat.setIdentity(2) end
        local r = table.pack(pcall(orig, ...))
        if old ~= 2 then Compat.setIdentity(old) end
        if r[1] then return table.unpack(r, 2, r.n) end
        error(r[2], 0)
    end
end)
local PetRigs = SafeLoad("new:PetRigs", "PetRigs")
local NeonVFXHelper = SafeLoad("NeonVFXHelper", "new:NeonVFXHelper")
local PetColorHelper = SafeLoad("PetColorHelper")
-- these two failed the quick load in some sessions (the game itself loads "new:PetRigs"): keep trying in the background, and say why it fails
local function lateLoad(label, names, assign)
    task.spawn(function()
        for _ = 1, 6 do
            if Compat.setIdentity then Compat.setIdentity(2) end
            for _, n in ipairs(names) do
                local ok, m = pcall(Load, n)
                if ok and m ~= nil then assign(m); print("[Loader] late OK: " .. n); return end
                if not ok then warn("[Loader] " .. label .. " error for " .. n .. ": " .. tostring(m):sub(1, 160)) end
            end
            task.wait(5)
        end
    end)
end
if PetRigs == nil then lateLoad("PetRigs", {"new:PetRigs", "PetRigs"}, function(m) PetRigs = m end) end
if NeonVFXHelper == nil then lateLoad("NeonVFXHelper", {"new:NeonVFXHelper", "NeonVFXHelper"}, function(m) NeonVFXHelper = m end) end

-- ============ 2. PETS - helpers ============
__stage = "pet helpers"
local HighTierPets = {
    "Bat Dragon", "Shadow Dragon", "Giraffe", "Frost Dragon", "Owl", "Parrot", "Crow",
    "Evil Unicorn", "African Wild Dog", "Balloon Unicorn", "Hedgehog", "Diamond Butterfly",
    "Blazing Lion", "Dalmatian", "Orchid Butterfly", "Arctic Reindeer", "Giant Panda",
    "Cryptid", "Cow", "Haetae", "Pelican", "Strawberry Shortcake Bat Dragon",
    "Peppermint Penguin", "Monkey King", "Turtle", "Chocolate Chip Bat Dragon", "Mini Pig",
    "Flamingo", "Dragonfruit Fox", "Hot Doggo", "Kangaroo", "Albino Monkey", "Elephant",
    "Cabbit", "Candyfloss Chick", "Goose", "Blue Dog", "Sugar Glider", "Crocodile",
    "Caterpillar", "Lion", "Border Collie", "Dango Penguins", "Undead Jousting Horse",
    "Mermicorn", "Frost Unicorn", "Irish Water Spaniel", "Fairy Bat Dragon", "Jekyll Hydra",
    "Papa Moose", "Strawberry Penguin", "Bush Elephant", "Cupid Dragon", "Winged Tiger",
    "Frostbite Bear", "Black-Chested Pheasant", "Goat", "Alpaca", "Field Mouse",
    "Pineapple Owl", "Lion Cub", "Owlbear", "Ti\u{F3} De Nadal", "Pig", "Royal Mistletroll",
    "Pirate Ghost Capuchin Monkey", "Moose Calf", "Shark Puppy", "Sheeeeep", "Jellyfish",
    "Meerkat", "Frost Fury", "Arctic Fox", "Pink Cat", "Nessie", "Vampire Dragon", "Shrew",
    "Mechapup", "Bald Eagle", "Ring-Tailed Lemur", "Tortuga De La Isla", "Hare", "Werewolf",
    "Puffin", "Fallow Deer", "Caelum Cervi", "Diamond Amazon", "Sea Slug", "Sugar Axolotl",
    "Purple Butterfly", "Many Mackerel", "Grim Dragon", "Brown Bear", "Polar Bear",
    "Zombie Buffalo", "Sakura Spirit", "Platypus", "Groundhog", "Lava Dragon", "Glacier Moth",
    "Emperor Gorilla", "2D Kitty", "Hyena", "Arctic Dusk Dragon", "Alley Cat", "Siamese Cat",
    "Phantom Dragon", "Christmas Pudding Pup", "Glacier Kitsune", "Giant Gold Scarab",
    "Diamond Albatross", "Honey Badger"
}
local NewnessGroups = {
    mega_neon_flyable_rideable = 990000, mega_neon_flyable = 980000, mega_neon_rideable = 970000, mega_neon = 960000,
    neon_flyable_rideable = 950000, neon_flyable = 940000, neon_rideable = 930000, neon = 920000,
    flyable_rideable = 910000, flyable = 900000, rideable = 890000, regular = 880000
}
local NextToyOrder = 60000
local activePets = {}
local equippedPet = nil
local equippedList = {}
local mountedPet = nil
local mountTrack = nil
local petModelCache = {}
local SpawnedItems = {}
local OriginalRouterGet
local buildTrickList

function Compat.GenerateUniquePetName()
    local prefixes = {"\u{2605}", "\u{2606}", "\u{2661}", "\u{2601}\u{FE0F}", "\u{2728}", "\u{1F353}", "\u{1F338}", "\u{1F36F}", "\u{2615}", "\u{1F319}", "\u{1F308}", "\u{2744}\u{FE0F}", "\u{1FAE7}", "\u{1F36C}", "\u{1F36A}", "\u{1F95B}"}
    local names = {"Shadow", "Blaze", "Frost", "Thunder", "Moon", "Star", "Sky", "Ocean", "River", "Storm",   
                   "Ember", "Ash", "Dusk", "Dawn", "Night", "Day", "Sun", "Wind", "Rain", "Snow", "Ice", "Fire",
                   "Nova", "Cosmo", "Galaxy", "Orbit", "Comet", "Meteor", "Aurora", "Nebula", "Crystal", "Gem",
                   "Ruby", "Sapphire", "Emerald", "Diamond", "Gold", "Silver", "Mystic", "Magic", "Enchant"}
    
    local usePrefix = math.random(1, 3) == 1
    local name = names[math.random(1, #names)]
    
    if usePrefix then
        return prefixes[math.random(1, #prefixes)] .. name
    else
        return name .. " " .. prefixes[math.random(1, #prefixes)]
    end
end
local function GetPropertyGroup(properties)
    local isMega = properties.mega_neon or false
    local isNeon = properties.neon or false
    local canFly = properties.flyable or false
    local canRide = properties.rideable or false

    if isMega then
        if canFly and canRide then return "mega_neon_flyable_rideable"
        elseif canFly then return "mega_neon_flyable"
        elseif canRide then return "mega_neon_rideable"
        else return "mega_neon" end
    elseif isNeon then
        if canFly and canRide then return "neon_flyable_rideable"
        elseif canFly then return "neon_flyable"
        elseif canRide then return "neon_rideable"
        else return "neon" end
    else
        if canFly and canRide then return "flyable_rideable"
        elseif canFly then return "flyable"
        elseif canRide then return "rideable"
        else return "regular" end
    end
end
local function GetPetByName(petName)
    for _, petInfo in pairs(InventoryDB.pets) do
        if petInfo.name:lower() == petName:lower() then
            return petInfo.id
        end
    end
    return false
end
local function genUID()
    return HttpService:GenerateGUID(false)
end
local function updateData(path, func)
    local data = ClientData.get(path)
    local cloned = table.clone(data)
    ClientData.predict(path, func(cloned))
end
local function findIndex(arr, pred)
    for i, v in pairs(arr) do
        if pred(v, i) then return i end
    end
end
local function getPetModel(kind)
    if petModelCache[kind] then return petModelCache[kind] end
    local model = DownloadClient.promise_download_copy("Pets", kind):expect()
    petModelCache[kind] = model
    return model
end
Compat.getPetModel = getPetModel
local function applyNeonToModel(petModel, petData, isMega)
    if not petModel then return end
    local pm = petModel:FindFirstChild("PetModel") or petModel
    local kindData = KindDB[petData.id]
    if not kindData then return end
    -- exactly what the game does: its own PetNeonHelper with the pet's own part list (mega_neon_parts for Mega: which layers show,
    -- their colour / material / transparency), nothing guessed
    local parts = (isMega and kindData.mega_neon_parts) or kindData.neon_parts
    if not parts then return end
    Compat.neonHelper = Compat.neonHelper or SafeLoad("PetNeonHelper")
    local PNH = Compat.neonHelper
    if PNH and type(PNH.apply_neon) == "function" and pcall(PNH.apply_neon, pm, parts) then return end
    -- fallback (helper not loaded): plain neon on the listed parts
    for partName, config in pairs(kindData.neon_parts or {}) do
        local part
        if PetRigs then
            local okRig, res = pcall(function() return PetRigs.get(pm).get_geo_part(pm, partName) end)
            if okRig then part = res end
        end
        if not part then part = pm:FindFirstChild(partName, true) end
        if part and type(config) == "table" then
            part.Material = Enum.Material.Neon
            if typeof(config.Color) == "Color3" then part.Color = config.Color end
        end
    end
end
local function playFusionEffect(petWrapper, isMega)
    if not petWrapper then return end
    
    print("Playing fusion effect for:", petWrapper.pet_id, "Mega:", isMega or false)
    
    -- Use NeonVFXHelper exactly like the document
    local success = NeonVFXHelper and pcall(function()
        if isMega then
            NeonVFXHelper.play_fusion_vfx(petWrapper, "mega_neon")
        else
            NeonVFXHelper.play_fusion_vfx(petWrapper, "neon")
        end
    end)
    
    if success then
        print("\u{2705} Fusion effect played successfully")
    else
        print("\u{274C} Failed to play fusion effect")
    end
end
local function createItem(itemId, category, properties)
    local uniqueId = genUID()
    local itemKindData = KindDB[itemId]

    if not itemKindData then
        warn("Item ID not found: " .. itemId)
        return nil
    end

    properties = properties or {}
    -- dolls (River, Pistachio, Dylan ...) can never be neon / mega / rideable / flyable
    if category == "pets" then
        local idl = tostring(itemId):lower()
        if itemKindData.is_doll or idl:find("doll", 1, true) then
            properties.neon = false
            properties.mega_neon = false
            properties.rideable = false
            properties.flyable = false
        end
    end
    local newnessOrder = NextToyOrder

    -- Use property grouping only for pets
    if category == "pets" then
        local groupKey = GetPropertyGroup(properties)
        NewnessGroups[groupKey] = NewnessGroups[groupKey] - 1
        newnessOrder = NewnessGroups[groupKey]

        -- Set ailments_completed to 0 to prevent warning (but no actual ailments)
        if not properties.ailments_completed then
            properties.ailments_completed = 0
        end

        -- Generate unique name if not provided
        -- no roleplay names: pets keep their normal name
        properties.rp_name = ""

        -- Add friendship level for mega pets
        if properties.mega_neon and not properties.friendship_level then
            properties.friendship_level = math.random(1, 5)
        end
    else
        NextToyOrder = NextToyOrder - 1
        newnessOrder = NextToyOrder
    end

    local itemData = {
        unique = uniqueId,
        category = category,
        id = itemId,
        kind = itemKindData.kind,
        newness_order = newnessOrder,
        properties = properties,
        _source = "spawner"  -- Mark as spawned by our script
    }

    local identity = Compat.getIdentity()
    Compat.setIdentity(2)
    local inventory = ClientData.get("inventory")
    if inventory and inventory[category] then
        inventory[category][uniqueId] = itemData
    end
    Compat.setIdentity(identity)

    -- Track in activePets only if it's a pet
    if category == "pets" then
        activePets[uniqueId] = {
            data = itemData,
            model = nil
        }
    end

    SpawnedItems[uniqueId] = true
    if Compat.cleanPets then pcall(Compat.cleanPets) end

    if not Compat.batch then
        task.defer(function()
            if UIManager and UIManager.apps and UIManager.apps.BackpackApp then
                UIManager.apps.BackpackApp:refresh_rendered_items()
            end
        end)
    end

    return itemData
end
Compat.createItem = createItem
local function addCharWrapper(petModel, petData)
    updateData("pet_char_wrappers", function(w)
        table.insert(w, {
            char = petModel,
            mega_neon = petData.properties.mega_neon or false,
            neon = petData.properties.neon or false,
            player = LocalPlayer,
            entity_controller = LocalPlayer,
            controller = LocalPlayer,
            rp_name = petData.properties.rp_name or "",
            pet_trick_level = petData.properties.pet_trick_level or 0,
            pet_unique = petData.unique,
            pet_id = petData.id,
            location = { full_destination_id = "housing", destination_id = "housing", house_owner = LocalPlayer },
            pet_progression = { age = petData.properties.age or 1, percentage = math.random() },
            are_colors_sealed = false,
            is_pet = true,
        })
        for idx, wrap in ipairs(w) do wrap.unique = idx; wrap.index = idx end
        return w
    end)
end
local function addStateManager(petModel)
    updateData("pet_state_managers", function(s)
        table.insert(s, { char = petModel, player = LocalPlayer, store_key = "pet_state_managers", is_sitting = false, chars_connected_to_me = {}, states = {} })
        return s
    end)
end
local function removeCharWrapper(petUnique)
    updateData("pet_char_wrappers", function(w)
        local idx = findIndex(w, function(v) return v.pet_unique == petUnique end)
        if idx then table.remove(w, idx) end
        for i, v in ipairs(w) do v.unique = i; v.index = i end
        return w
    end)
end
local function removeStateManager(petModel)
    updateData("pet_state_managers", function(s)
        local idx = findIndex(s, function(v) return v.char == petModel end)
        if idx then table.remove(s, idx) end
        return s
    end)
end
local function clearPetState(petModel)
    updateData("pet_state_managers", function(s)
        local idx = findIndex(s, function(v) return v.char == petModel end)
        if idx then
            local new = table.clone(s)
            new[idx] = table.clone(new[idx])
            new[idx].states = {}
            return new
        end
        return s
    end)
end
local function setPetState(petModel, stateId)
    updateData("pet_state_managers", function(s)
        local idx = findIndex(s, function(v) return v.char == petModel end)
        if idx then
            local new = table.clone(s)
            new[idx] = table.clone(new[idx])
            new[idx].states = { { id = stateId } }
            return new
        end
        return s
    end)
end
local function clearPlayerState()
    updateData("state_manager", function(st)
        local c = table.clone(st)
        c.states = {}; c.is_sitting = false
        return c
    end)
end
local function setPlayerState(stateId)
    updateData("state_manager", function(st)
        local c = table.clone(st)
        c.states = { { id = stateId } }; c.is_sitting = true
        return c
    end)
end
-- ============ 2. PETS - ride / equip ============
__stage = "riding / equipping"
local function attachToPet(petModel)
    local char = LocalPlayer.Character
    if not char or not char.PrimaryPart then return false end
    local ridePos = (Compat.seatForForm and Compat.seatForForm(petModel)) or petModel:FindFirstChild("RidePosition", true)
    if not ridePos then return false end
    local att = Instance.new("Attachment")
    att.Parent = ridePos
    att.Position = Vector3.new(0,1.237,0)
    att.Name = "SourceAttachment"
    -- the rigid constraint pulls the rider to the seat with huge force: from a few studs away that is what threw the rider around (velocity
    -- spikes in the recording). Put the rider exactly on the seat first and stop all movement, then connect.
    pcall(function()
        local rootAtt = char.PrimaryPart:FindFirstChild("RootAttachment")
        if rootAtt then
            char.PrimaryPart.CFrame = att.WorldCFrame * rootAtt.CFrame:Inverse()
        end
        for _, part in ipairs(char:GetDescendants()) do
            if part:IsA("BasePart") then
                part.AssemblyLinearVelocity = Vector3.zero
                part.AssemblyAngularVelocity = Vector3.zero
            end
        end
    end)
    local constraint = Instance.new("RigidConstraint")
    constraint.Name = "StateConnection"
    constraint.Attachment0 = att
    constraint.Attachment1 = char.PrimaryPart.RootAttachment
    constraint.Parent = char
    return true
end
local function mount(petUnique, playerState, petState)
    local pet = activePets[petUnique]
    if not pet or not pet.model then return end
    local char = LocalPlayer.Character
    if not char or not char.Humanoid then return end
    -- riding a second pet while one is still mounted left TWO seat constraints on the rider (both pets x2): get off the first one first
    if mountedPet and Compat.unmountNow then pcall(Compat.unmountNow) end
    pcall(function() for _, c in ipairs(char:GetChildren()) do if c.Name == 'StateConnection' then c:Destroy() end end end)
    mountedPet = petUnique
    setPetState(pet.model, petState)
    setPlayerState(playerState)
    pet.model:ScaleTo(2)
    attachToPet(pet.model)
    if mountTrack then mountTrack:Stop(); mountTrack:Destroy() end
    mountTrack = char.Humanoid.Animator:LoadAnimation(AnimationManager.get_track("PlayerRidingPet"))
    char.Humanoid.Sit = true
    for _, part in pairs(char:GetDescendants()) do
        if part:IsA("BasePart") and not part.Massless then
            part.Massless = true
            part:SetAttribute("HaveMass", true)
        end
    end
    mountTrack:Play()
end
local function unmount()
    if not mountedPet then return end
    -- every step is protected: an error half-way used to leave the pet scaled x2 and still "mounted" (the rider could not get off)
    local uid = mountedPet
    mountedPet = nil
    if Compat.dlog then Compat.dlog("unmount uid=" .. tostring(uid) .. " by: " .. tostring(debug.traceback("", 2)):gsub("\n", " | "):sub(1, 300)) end
    local pet = activePets[uid]
    pcall(function() if mountTrack then mountTrack:Stop(); mountTrack:Destroy() end end)
    mountTrack = nil
    if pet and pet.model then
        pcall(function()
            for _, d in ipairs(pet.model:GetDescendants()) do
                if d.Name == "SourceAttachment" and d:IsA("Attachment") then d:Destroy() end
            end
        end)
        pcall(function()
            local char = LocalPlayer.Character
            if char then
                for _, c in ipairs(char:GetChildren()) do
                    if c.Name == "StateConnection" then c:Destroy() end
                end
                for _, part in pairs(char:GetDescendants()) do
                    if part:IsA("BasePart") and part:GetAttribute("HaveMass") then
                        part.Massless = false
                    end
                end
            end
        end)
        pcall(clearPetState, pet.model)
        pcall(clearPlayerState)
        pcall(function() pet.model:ScaleTo(1) end)
    else
        pcall(clearPlayerState)
    end
end
Compat.unmountNow = unmount
local function ridePet(unique) mount(unique, "PlayerRidingPet", "PetBeingRidden") end
local function flyPet(unique) mount(unique, "PlayerFlyingPet", "PetBeingFlown") end
local function unequip(petData)
    -- drop it from the equipped list first so nothing can loop on it
    for i = #equippedList, 1, -1 do
        if equippedList[i].unique == petData.unique then table.remove(equippedList, i) end
    end
    if equippedPet and equippedPet.unique == petData.unique then
        equippedPet = equippedList[#equippedList]
    end
    if Compat.salonReset then pcall(Compat.salonReset, petData.unique) end
    if Compat.petOut then pcall(Compat.petOut, petData.unique) end
    -- Compat.markEquipped puts every pet equipped from code at the front of the game's equip_manager.pets and keeps the others, but
    -- nothing took a put-away pet out again: the list grew with every swap (more work for the game each time = growing lag).
    if SpawnedItems[petData.unique] then
        pcall(updateData, "equip_manager", function(em)
            if type(em) ~= "table" or type(em.pets) ~= "table" then return em end
            local np = {}
            for _, e in ipairs(em.pets) do
                if not (type(e) == "table" and e.unique == petData.unique) then np[#np + 1] = e end
            end
            em.pets = np
            return em
        end)
    end
    local pet = activePets[petData.unique]
    if pet and pet.model then
        if mountedPet == petData.unique then pcall(unmount) end
        pcall(removeCharWrapper, petData.unique)
        pcall(removeStateManager, pet.model)
        pcall(function() pet.model:Destroy() end)
        pet.model = nil
    end
    if Compat.onEquipChanged then pcall(Compat.onEquipChanged) end
end
-- the Backpack draws the green "equipped" border (and puts the pet first) from the game's own equip_manager.pets list. Tapping a pet in
-- the Backpack adds it there by itself, but a pet equipped from code (hatch, Saved looks, favourites, Apply) was never added: do it here
Compat.markEquipped = function(petData)
    if not (petData and petData.unique) then return end
    pcall(updateData, "equip_manager", function(em)
        em = em or {}
        local np = {petData}
        for _, e in ipairs(em.pets or {}) do
            if type(e) == "table" and e.unique ~= petData.unique then np[#np + 1] = e end
        end
        em.pets = np
        return em
    end)
    task.defer(function() pcall(function() UIManager.apps.BackpackApp:refresh_rendered_items() end) end)
end
local function equip(petData)
    if petData.category ~= "pets" then return end
    -- already out: just make it the active one
    local existing = activePets[petData.unique]
    if existing and existing.model then
        equippedPet = petData
        pcall(Compat.markEquipped, petData)
        if Compat.onEquipChanged then pcall(Compat.onEquipChanged) end
        return
    end
    -- two pets at a time: the oldest goes away when a third is equipped
    if Compat.sweepWrappers then pcall(Compat.sweepWrappers) end
    -- CRASH FIX: this loop could spin forever (game freezes, then crashes) when the pet limit read 0 or a pet could not be put
    -- away. Now: limit at least 1, at most one try per pet, and a pet that stays in the list is dropped from it by force.
    do
        local limit = math.max(1, tonumber(Compat.maxPets) or 1)
        local tries = 0
        while #equippedList >= limit and tries < 12 do
            tries = tries + 1
            local first = equippedList[1]
            if type(first) ~= "table" then table.remove(equippedList, 1)
            else
                pcall(unequip, first)
                if equippedList[1] == first then table.remove(equippedList, 1) end
            end
        end
    end
    -- put away the player's real pets (never send our made-up ids to the server)
    for _, w in pairs(ClientData.get("pet_char_wrappers") or {}) do
        if w.controller == LocalPlayer and not activePets[w.pet_unique] then
            pcall(function() OriginalRouterGet("ToolAPI/Unequip"):InvokeServer(w.pet_unique) end)
        end
    end
    if not activePets[petData.unique] then
        activePets[petData.unique] = { data = petData, model = nil }
    end
    local okM, base = pcall(getPetModel, petData.kind)
    if not okM or not base then okM, base = pcall(getPetModel, petData.id) end
    if not okM or not base then
        activePets[petData.unique] = nil
        warn("[Spawner] cannot load pet model: " .. tostring(petData.kind) .. " | " .. tostring(base))
        return
    end
    local model = base:Clone()
    -- the template sits wherever the game keeps it (often 50-120 studs away): put the clone next to the player BEFORE it enters the world,
    -- otherwise the pet shows up far away, jitters and then rushes / snaps to you
    pcall(function()
        local ch = LocalPlayer.Character
        local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
        local root = model.PrimaryPart or model:FindFirstChild("HumanoidRootPart")
        if hrp and root then
            local target = hrp.Position + hrp.CFrame.RightVector * 3.5 - hrp.CFrame.LookVector * 3 + Vector3.new(0, -1.5, 0)
            model:PivotTo(model:GetPivot() + (target - root.Position))
            for _, d in ipairs(model:GetDescendants()) do
                if d:IsA("BasePart") then d.AssemblyLinearVelocity = Vector3.zero; d.AssemblyAngularVelocity = Vector3.zero end
            end
        end
    end)
    local petsFolder = workspace:FindFirstChild("Pets")
    model.Parent = (petsFolder and petsFolder:IsA("Folder") or petsFolder and petsFolder:IsA("Model")) and petsFolder or workspace
    pcall(function() game:GetService("CollectionService"):AddTag(model, "Pets") end)
    -- second pet spawned on the same side as the first, then walked across and got teleported: give it its own side BEFORE the game places it
    pcall(function()
        local n = 0
        for uid2, p2 in pairs(activePets) do
            if uid2 ~= petData.unique and p2.model and p2.model.Parent then n = n + 1 end
        end
        local slot = n + 1
        local off
        if slot == 1 then off = Vector3.new(3.5, 0, 0)
        elseif slot == 2 then off = Vector3.new(-3.5, 0, 0)
        else off = Vector3.new(0, 0, 3.5 * (slot - 1)) end
        pcall(function()
            local kd = KindDB[petData.id]
            if kd and kd.follow_offset_scale then off = off * kd.follow_offset_scale end
        end)
        model:SetAttribute("FollowOffset", off)
    end)
    activePets[petData.unique].model = model

    if petData.properties.neon or petData.properties.mega_neon then
        pcall(applyNeonToModel, model, petData, petData.properties.mega_neon or false)
        if petData.properties.mega_neon then
            local PNH = Compat.neonHelper
            local pm = model:FindFirstChild("PetModel")
            local kd = KindDB[petData.id]
            if PNH and type(PNH.step_mega_neon) == "function" and pm and kd then
                local uid, state = petData.unique, {}
                local conn
                conn = Compat.track(game:GetService("RunService").Heartbeat:Connect(function()
                    if not (pm.Parent and model.Parent) then conn:Disconnect() return end -- pet put away / destroyed
                    if not model:IsDescendantOf(workspace) then return end
                    if Compat.megaPainted and Compat.megaPainted(uid) then return end
                    local mem = Compat.paintMem and Compat.paintMem[uid]
                    if mem and next(mem) then return end
                    pcall(PNH.step_mega_neon, state, pm, kd)
                end))
            end
        end
    end

    equippedPet = petData
    table.insert(equippedList, petData)
    pcall(Compat.markEquipped, petData)
    if Compat.onEquipChanged then pcall(Compat.onEquipChanged) end

    task.defer(function()
        local okW, eW = pcall(addCharWrapper, model, petData)
        if not okW then warn("[Spawner] wrapper: " .. tostring(eW)) end
        local okS, eS = pcall(addStateManager, model)
        if not okS then warn("[Spawner] state: " .. tostring(eS)) end

        if petData.properties.neon or petData.properties.mega_neon then
            task.wait(0.2)
            local wrapper = nil
            for _, w in pairs(ClientData.get("pet_char_wrappers") or {}) do
                if w.pet_unique == petData.unique then
                    wrapper = w
                    break
                end
            end
            if wrapper then
                playFusionEffect(wrapper, petData.properties.mega_neon or false)
            end
        end
    end)
end
-- ============ 2. PETS - router hook ============
__stage = "hooking RouterClient"
OriginalRouterGet = RouterClient.get
Compat.unfreeze(RouterClient)
-- re-execution: always hook the game's TRUE RouterClient.get (kept in a global), never a previous run's hook. Each run used to wrap the one
-- before, and the pets of the earlier run were only known to that earlier layer: when it failed, their salon calls reached the real server
-- ("Only Pets and Dolls can use this"). Now this run owns every spawned pet (see the adoption below) and talks to the game directly.
do
    local GGr = (getgenv and getgenv()) or _G
    GGr.__PS_runN = (GGr.__PS_runN or 0) + 1
    Compat.runN = GGr.__PS_runN
    Compat.runStamp = os.date("%Y-%m-%d %H:%M:%S")
    if type(GGr.__PS_trueRouterGet) ~= "function" then GGr.__PS_trueRouterGet = RouterClient.get end
    Compat.routerChained = (RouterClient.get ~= GGr.__PS_trueRouterGet)
    OriginalRouterGet = GGr.__PS_trueRouterGet
end
-- ADOPT the pets spawned by an earlier run of the script (still in the inventory as _source = "spawner", maybe still out):
-- they become this run's pets, so the salon, tricks, wear and paint work on them and nothing about them is ever sent to the server
Compat.adoptOrphans = function()
    local n = 0
    pcall(function()
        Compat.withIdentity(2, function()
            local inv = ClientData.get("inventory")
            local pets = inv and inv.pets
            if type(pets) ~= "table" then return end
            local wrappers = {}
            pcall(function() for _, w in ipairs(ClientData.get("pet_char_wrappers") or {}) do if w.pet_unique then wrappers[w.pet_unique] = w end end end)
            for uid, it in pairs(pets) do
                if type(it) == "table" and it._source == "spawner" and not activePets[uid] then
                    local w = wrappers[uid]
                    local model = w and w.char
                    if model and not model.Parent then model = nil end
                    activePets[uid] = { data = it, model = model }
                    SpawnedItems[uid] = true
                    if model then
                        local dup = false
                        for _, e in ipairs(equippedList) do if e.unique == uid then dup = true end end
                        if not dup then equippedList[#equippedList + 1] = it end
                        if not equippedPet then equippedPet = it end
                        pcall(Compat.markEquipped, it)
                    end
                    n = n + 1
                end
            end
            -- wear items of earlier runs: known again, so the Backpack / dresser clicks on them stay client-side too
            local acc = inv.pet_accessories
            if type(acc) == "table" then
                for uid, it in pairs(acc) do
                    if type(it) == "table" and it._source == "spawner" then SpawnedItems[uid] = true end
                end
            end
        end)
    end)
    if n > 0 and Compat.dlog then Compat.dlog("adopted " .. n .. " pets from an earlier run") end
    return n
end

local function isFake(uid) return uid ~= nil and activePets[uid] ~= nil end

-- id of a spawned pet-wear item for this unique id (nil if it is not one of ours)
local function spawnedWearId(uid)
    if type(uid) ~= "string" or not SpawnedItems[uid] then return nil end
    local okInv, inv = pcall(function() return ClientData.get("inventory") end)
    local item = okInv and inv and inv.pet_accessories and inv.pet_accessories[uid]
    return item and item.id or nil
end


-- ============ REMOTE-LEVEL SAFETY NET (salon chair / paint) ============
-- The salon told you "Only Pets and Dolls can use this" with a SPAWNED pet out, and no salon call showed in the router log: the game
-- reached the server through a path RouterClient.get does not cover (a remote it had already cached). That text is not in the game's
-- client code, so the SERVER refuses it. Here the call is caught one level lower (the remote's own InvokeServer / FireServer): a
-- HousingAPI/ActivateInteriorFurniture or PetPaintAPI/* call made while a spawned pet is out goes through the same handler as before
-- (spawned pet -> stays on the client, real pet -> redirected / passed on). One hook for the whole session; a re-run only swaps the handler.
pcall(function()
    local GGn = (getgenv and getgenv()) or _G
    if not (hookmetamethod and getnamecallmethod and setnamecallmethod and newcclosure) then return end
    local busy = setmetatable({}, {__mode = "k"})
    local function mentionsOurs(a, d)
        if a == nil then return false end
        local t = typeof(a)
        if t == "string" then return activePets[a] ~= nil end
        if t == "Instance" then
            for _, pet in pairs(activePets) do
                if pet.model and (a == pet.model or a:IsDescendantOf(pet.model)) then return true end
            end
            return false
        end
        if t == "table" and (d or 0) < 2 then
            for _, v in pairs(a) do if mentionsOurs(v, (d or 0) + 1) then return true end end
        end
        return false
    end
    GGn.__PS_ncHandler = function(remote, method, ...)
        if not Compat.alive() then return false end
        local name = remote.Name
        if type(name) ~= "string" then return false end
        if Compat.fakeBuy and Compat.isPurchaseRemote and Compat.isPurchaseRemote(name) then
            Compat.fakePurchase(name, ...)
            if method == "InvokeServer" then return true, "success" end
            return true
        end
        -- spawned stroller / vehicle / food ... equipped through an already-cached remote (RouterClient.get never sees it)
        if (name == "ToolAPI/Equip" or name == "ToolAPI/Unequip") and method == "InvokeServer"
            and (Compat.displayPicking or (Compat.displayPickedAt and os.clock() - Compat.displayPickedAt < 0.8)) then
            return true, true, { action = "none", is_server = true } -- the Display picker's tap: nothing is equipped / put away
        end
        if (name == "ToolAPI/Equip" or name == "ToolAPI/Unequip") and method == "InvokeServer" then
            local uid = select(1, ...)
            if type(uid) == "string" and SpawnedItems[uid] then
                if Compat.holdLog then Compat.holdLog("namecall " .. name .. " " .. uid) end
                if name == "ToolAPI/Equip" and Compat.holdSpawned and Compat.holdSpawned(uid) then
                    return true, true, { action = "equip", is_server = true }
                end
                if name == "ToolAPI/Unequip" and Compat.dropSpawned and Compat.dropSpawned(uid) then
                    return true, true, { action = "unequip", is_server = true }
                end
            end
        end
        if (name == "PetObjectAPI/GrabPetObject" or name == "PetObjectAPI/DropPetObject") and method == "FireServer"
            and Compat.isSpawnedPetChar and Compat.isSpawnedPetChar((select(1, ...))) then
            return true
        end
        if name == "WinterEventAPI/MeteorCutsceneSeen" and method == "FireServer" and (Compat.blockMeteorSeen or 0) > os.clock() then
            return true
        end
        if name == "PetObjectAPI/CreatePetObject" and method == "InvokeServer" then
            local o = select(2, ...)
            if type(o) == "table" and type(o.unique_id) == "string" and SpawnedItems[o.unique_id] then return true, nil end
        end
        local watched = name == "HousingAPI/ActivateInteriorFurniture" or name:sub(1, 12) == "PetPaintAPI/" or name == "AdoptAPI/FocusPet"
        if not watched or next(activePets) == nil then return false end
        local args = table.pack(...)
        for i = 1, args.n do
            if mentionsOurs(args[i]) then
                if method == "InvokeServer" then return true, false end
                return true
            end
        end
        return false
    end
    if GGn.__PS_ncInstalled then return end
    local old
    old = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
        local m = getnamecallmethod()
        if m == "InvokeServer" or m == "FireServer" then
            local h = GGn.__PS_ncHandler
            if h and typeof(self) == "Instance" then
                local res = table.pack(pcall(h, self, m, ...))
                setnamecallmethod(m)
                if res[1] and res[2] then return table.unpack(res, 3, res.n) end
            end
            setnamecallmethod(m)
        end
        return old(self, ...)
    end))
    GGn.__PS_ncInstalled = true
    if Compat.dlog then Compat.dlog("remote-level safety net installed") end
end)

-- remember which router calls the game makes (helps work out how the Backpack equips things)
local endpointLog, endpointSeen = {}, {}
local function noteEndpoint(name)
    if type(name) ~= "string" then return end
    local now = os.clock()
    if endpointSeen[name] and now - endpointSeen[name] < 3 then return end
    endpointSeen[name] = now
    table.insert(endpointLog, string.format("%.1f %s", now, name))
    if #endpointLog > 80 then table.remove(endpointLog, 1) end
end
Compat.endpointLog = endpointLog

-- readable one-line summary of a value (for the debug report)
function Compat.sumv(v, d)
    d = d or 0
    local t = typeof(v)
    if t == "string" then return '"' .. v:sub(1, 60) .. '"'
    elseif t == "number" or t == "boolean" or t == "nil" then return tostring(v)
    elseif t == "Instance" then return "<" .. v.ClassName .. " " .. v:GetFullName():sub(-60) .. ">"
    elseif t == "table" then
        if d >= 3 then return "{...}" end
        local parts, n = {}, 0
        pcall(function()
            for k, x in pairs(v) do
                n = n + 1
                if n > 14 then parts[#parts + 1] = "..." break end
                parts[#parts + 1] = tostring(k) .. "=" .. Compat.sumv(x, d + 1)
            end
        end)
        return "{" .. table.concat(parts, ", ") .. "}"
    end
    return t .. ":" .. tostring(v):sub(1, 40)
end
Compat.callLog = {}
-- passes everything through, only records the arguments of the call
function Compat.logProxy(endpoint, real)
    local function wrap(method)
        return function(_, ...)
            local packed = table.pack(...)
            pcall(function()
                local a = {}
                for i = 1, packed.n do a[#a + 1] = Compat.sumv(packed[i]) end
                table.insert(Compat.callLog, string.format("%.1f %s:%s(%s)", os.clock(), endpoint, method, table.concat(a, ", "):sub(1, 400)))
                if #Compat.callLog > 60 then table.remove(Compat.callLog, 1) end
            end)
            return real[method](real, ...)
        end
    end
    return setmetatable({}, { __index = function(_, k)
        if k == "InvokeServer" or k == "FireServer" then return wrap(k) end
        local v = real[k]
        if type(v) == "function" then return function(_, ...) return v(real, ...) end end
        return v
    end })
end

local function findSpawnedWear(v, depth)
    depth = depth or 0
    if type(v) == "string" then
        return spawnedWearId(v)
    elseif type(v) == "table" and depth < 3 then
        for _, x in pairs(v) do
            local r = findSpawnedWear(x, depth + 1)
            if r then return r end
        end
    end
end

-- wraps a router object so any call that mentions one of our spawned pet-wear items wears it locally
local function wrapWearProxy(endpoint, real)
    local function wrap(method)
        return function(_, ...)
            local wearId = findSpawnedWear({...})
            if wearId and Compat.wearOnPet then
                print("[Wear] intercepted " .. endpoint .. ":" .. method)
                task.spawn(function()
                    local ok, err = Compat.wearOnPet(wearId)
                    if not ok then __dbg("[Wear] " .. tostring(err)) end
                end)
                return true
            end
            return real[method](real, ...)
        end
    end
    return setmetatable({}, {
        __index = function(_, k)
            if k == "InvokeServer" or k == "FireServer" then return wrap(k) end
            local v = real[k]
            if type(v) == "function" then return function(_, ...) return v(real, ...) end end
            return v
        end
    })
end

-- dresser / avatar endpoints: keep spawned pets and spawned wear away from the real server
Compat.avatarProxy = function(endpoint, real)
    local function fakeIn(v, d)
        d = d or 0
        if type(v) == "string" then return isFake(v) end
        if type(v) == "table" and d < 2 then
            for _, x in pairs(v) do if fakeIn(x, d + 1) then return true end end
        end
        return false
    end
    local function wrap(method)
        return function(_, ...)
            local packed = table.pack(...)
            pcall(function()
                local a = {}
                for i = 1, packed.n do a[#a + 1] = Compat.sumv(packed[i]) end
                table.insert(Compat.callLog, string.format("%.1f %s:%s(%s)", os.clock(), endpoint, method, table.concat(a, ", "):sub(1, 400)))
                if #Compat.callLog > 60 then table.remove(Compat.callLog, 1) end
            end)
            if string.find(string.lower(endpoint), "recycl", 1, true) and Compat.recycle and Compat.recycle(endpoint, packed) then return true end
            local wearId, fakePet = nil, false
            pcall(function()
                for i = 1, packed.n do
                    wearId = wearId or findSpawnedWear(packed[i])
                    if fakeIn(packed[i]) then fakePet = true end
                end
            end)
            if wearId or fakePet then
                if endpoint == "AvatarAPI/PutOn" and Compat.wearOnPet then
                    local id = wearId
                    if not id then
                        pcall(function()
                            local inv = ClientData.get("inventory")
                            local it = inv and inv.pet_accessories and inv.pet_accessories[packed[3]]
                            id = it and it.id
                        end)
                    end
                    local now = os.clock()
                    if id and (not Compat.dresserLast or now - Compat.dresserLast > 1.5) then
                        Compat.dresserLast = now
                        task.spawn(function()
                            local okW, errW = Compat.wearOnPet(id)
                            if not okW then __dbg("[Wear] " .. tostring(errW)) end
                        end)
                    end
                end
                if endpoint == "AvatarAPI/TakeOff" then
                    pcall(function()
                        local uid = packed[3]
                        if Compat.takeOffSpawned then task.defer(Compat.takeOffSpawned, uid) end
                    end)
                end
                if endpoint == "AvatarAPI/UpdateAssetProperties" then
                    pcall(function()
                        local inv = ClientData.get("inventory")
                        local it = inv and inv.pet_accessories and inv.pet_accessories[packed[3]]
                        local props = packed[4]
                        if it and type(props) == "table" then
                            if type(it.properties) ~= "table" then it.properties = {} end
                            it.properties.accessory_properties = props
                            -- keep the game's own wearing list in step with the new values
                            local am = ClientData.get("avatar_manager")
                            if type(am) == "table" and type(am.pet) == "table" then
                                for _, cats in pairs(am.pet) do
                                    if type(cats) == "table" then
                                        for _, list in pairs(cats) do
                                            if type(list) == "table" then
                                                for _, st in ipairs(list) do
                                                    if type(st) == "table" and st.asset_id == packed[3] then
                                                        local old = type(st.properties) == "table" and st.properties or {}
                                                        st.properties = {
                                                            position = props.position or old.position,
                                                            rotation = props.rotation or old.rotation,
                                                            scale = props.scale or old.scale,
                                                            puffiness = old.puffiness or 1,
                                                        }
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                            if Compat.applyAdjustProps then Compat.applyAdjustProps(it.id, props) end
                        end
                    end)
                end
                if Compat.dlog then Compat.dlog("kept off the server: " .. endpoint .. ":" .. method) end
                return true
            end
            if string.find(string.lower(endpoint), "recycl", 1, true) then
                local res = table.pack(pcall(real[method], real, table.unpack(packed, 1, packed.n)))
                pcall(function()
                    local a = {}
                    for i = 2, res.n do a[#a + 1] = Compat.sumv(res[i]) end
                    table.insert(Compat.callLog, string.format("%.1f   -> %s ok=%s returned(%s)", os.clock(), endpoint, tostring(res[1]), table.concat(a, ", "):sub(1, 600)))
                end)
                if not res[1] then error(res[2], 0) end
                return table.unpack(res, 2, res.n)
            end
            return real[method](real, table.unpack(packed, 1, packed.n))
        end
    end
    return setmetatable({}, { __index = function(_, k)
        if k == "InvokeServer" or k == "FireServer" then return wrap(k) end
        local v = real[k]
        if type(v) == "function" then return function(_, ...) return v(real, ...) end end
        return v
    end })
end

-- only spawned TOYS (fake paints) get the fake "equip OK": pets keep their own path exactly as before
local function isSpawnedToy(uid)
    local ok, r = pcall(function()
        local inv = ClientData and ClientData.get("inventory")
        local it = inv and inv.toys and inv.toys[uid]
        -- only the spawned PAINTS (their own held-brush path); any other spawned toy is held like food (below)
        return type(it) == "table" and (it.kind == "paint_2025_pet_paint" or it.kind == "paint_2025_mega_neon_pet_paint"
            or (type(it.properties) == "table" and it.properties.paint ~= nil))
    end)
    return ok and r == true
end

-- SPAWNED STROLLERS / VEHICLES / FOOD / GIFTS / STICKERS: the real server refuses to equip an item it never gave you, so the
-- equip is answered here and the item's own model (downloaded with the game's ItemModelHelper) is attached to your character
-- on your screen only: food / gifts / stickers in your right hand, a stroller pushed in front of you, a vehicle under you
-- (with a faster walk while riding). Unequip or equipping another item removes it. Toys keep their own path (paints).
local HOLD_CATS = { strollers = true, transport = true, food = true, gifts = true, stickers = true, toys = true }
local function spawnedCatOf(uid)
    local inv = ClientData and ClientData.get("inventory")
    if type(inv) ~= "table" then return nil end
    for c in pairs(HOLD_CATS) do
        local b = inv[c]
        if type(b) == "table" and b[uid] and not (c == "toys" and isSpawnedToy(uid)) then return c, b[uid] end
    end
    return nil
end
-- the item's 3D model, tried in this order (first that works wins, each try has a short time limit):
--  1) a copy already in the game (ReplicatedStorage / the map) named like the item's model handle
--  2) the game's own ItemModelHelper.promise_download_item_model(kind)
--  3) DownloadClient.promise_download_copy(<folder>, <model handle / kind>) for the likely folders
local FOLDERS = { toys = { "Toys", "Toy" }, strollers = { "Strollers", "Stroller" }, transport = { "Transport", "Vehicles", "Vehicle" }, food = { "Food", "Foods" },
    gifts = { "Gifts", "Gift" }, stickers = { "Stickers", "Sticker" } }
local function timed(fn, secs)
    local done, ok, res = false, false, nil
    task.spawn(function() ok, res = pcall(fn) done = true end)
    local t0 = os.clock()
    while not done and os.clock() - t0 < secs do task.wait(0.05) end
    if not done then return false, "timed out" end
    return ok, res
end
local function getItemModel(cat, data)
    local kind = data.kind or data.id
    local entry
    pcall(function() entry = InventoryDB[cat][data.id] or InventoryDB[cat][kind] end)
    local handles, seen = {}, {}
    for _, h in ipairs({ entry and entry.model_handle, entry and entry.model, kind, data.id }) do
        if type(h) == "string" and not seen[h] then seen[h] = true handles[#handles + 1] = h end
    end
    local tried = {}
    for _, h in ipairs(handles) do
        for _, root in ipairs({ game:GetService("ReplicatedStorage"), workspace }) do
            local f = root:FindFirstChild(h, true)
            if f and (f:IsA("Model") or f:IsA("BasePart")) and not f:FindFirstAncestorOfClass("Player") then
                local okC, c = pcall(function() return f:Clone() end)
                if okC and c then return c, tried end
            end
        end
        tried[#tried + 1] = "local " .. h
    end
    local IMH = SafeLoad("ItemModelHelper")
    if IMH and IMH.promise_download_item_model then
        local ok, res = timed(function() return IMH.promise_download_item_model(kind):expect() end, 8)
        if ok and typeof(res) == "Instance" then return res, tried end
        tried[#tried + 1] = "ItemModelHelper: " .. tostring(res):sub(1, 60)
    else
        tried[#tried + 1] = "ItemModelHelper not loaded"
    end
    if DownloadClient and DownloadClient.promise_download_copy then
        local n = 0
        for _, folder in ipairs(FOLDERS[cat] or {}) do
            for _, h in ipairs(handles) do
                if n < 6 then
                    n = n + 1
                    local ok, res = timed(function() return DownloadClient.promise_download_copy(folder, h):expect() end, 3)
                    if ok and typeof(res) == "Instance" then return res, tried end
                    tried[#tried + 1] = folder .. "/" .. h .. ": " .. tostring(res):sub(1, 40)
                end
            end
        end
    end
    return nil, tried
end
-- step-by-step log of equipping spawned items -> PetStudio_HoldLog.txt (send it if a model does not show)
local holdLines = {}
Compat.holdLog = function(t)
    holdLines[#holdLines + 1] = os.date("%H:%M:%S ") .. tostring(t)
    if #holdLines > 80 then table.remove(holdLines, 1) end
    pcall(function() if writefile then writefile("PetStudio_HoldLog.txt", table.concat(holdLines, "\n")) end end)
end
local held = { uid = nil, model = nil, speed = nil }
local function dropHeld()
    if held.pose then pcall(function() held.pose:Disconnect() end) held.pose = nil end
    if held.model then pcall(function() held.model:Destroy() end) end
    local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
    if hum and held.speed then pcall(function() hum.WalkSpeed = held.speed end) end
    held.uid, held.model, held.speed = nil, nil, nil
end
local function holdItem(uid, cat, data)
    dropHeld()
    held.uid = uid
    local char = LocalPlayer.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not (hrp and hum) then return false, "no character" end
    local model, tried = getItemModel(cat, data)
    if held.uid ~= uid then
        if model then pcall(function() model:Destroy() end) end
        return false, "replaced" -- another item was equipped while downloading
    end
    if not model then return false, "no model found. Tried: " .. table.concat(tried, " | ") end
    Compat.holdLog("model ok: " .. model:GetFullName() .. " (" .. model.ClassName .. ", " .. #model:GetDescendants() .. " parts/children) after " .. #tried .. " failed tries")
    local m = Instance.new("Model")
    m.Name = "PS_Held_" .. tostring(data.kind or data.id)
    local pv
    pcall(function() pv = model:GetPivot() end) -- the item's own facing (front of the stroller / car)
    for _, ch in ipairs(model:GetChildren()) do ch.Parent = m end
    if model:IsA("BasePart") then model.Parent = m else pcall(function() model:Destroy() end) end
    if pv then pcall(function() m.WorldPivot = pv end) end
    local parts = {}
    for _, d in ipairs(m:GetDescendants()) do
        if d:IsA("BasePart") then
            d.Anchored, d.CanCollide, d.CanQuery, d.CanTouch, d.Massless = false, false, false, false, true
            parts[#parts + 1] = d
        end
    end
    if #parts == 0 then m:Destroy() return false, "empty model" end
    local cf, size = m:GetBoundingBox()
    local root = Instance.new("Part")
    root.Name = "PS_HeldRoot"
    root.Size, root.Transparency, root.CFrame = Vector3.new(0.2, 0.2, 0.2), 1, cf
    root.CanCollide, root.CanQuery, root.CanTouch, root.Massless = false, false, false, true
    root.Parent = m
    -- plain Welds with the offset written in (a WeldConstraint would keep the parts where they were, far away, when the root moves)
    for _, p in ipairs(parts) do
        local w = Instance.new("Weld")
        w.Part0, w.Part1, w.C0 = root, p, cf:ToObjectSpace(p.CFrame)
        w.Parent = root
    end
    m.PrimaryPart = root
    -- where it goes, relative to the root part (HRP) or the right hand
    local attachTo, offset = hrp, nil
    local legs = (hum.HipHeight or 2) + hrp.Size.Y / 2
    if cat == "strollers" then
        offset = CFrame.new(0, -legs + size.Y / 2, -(size.Z / 2 + 1.6))
    elseif cat == "transport" then
        offset = CFrame.new(0, -legs + size.Y / 2 + 0.6, 0)
        held.speed = hum.WalkSpeed
        hum.WalkSpeed = math.max(hum.WalkSpeed, 32)
    else
        local hand = char:FindFirstChild("RightHand") or char:FindFirstChild("Right Arm")
        if hand then attachTo = hand end
        local s = math.max(size.X, size.Y, size.Z)
        if s > 2.5 then pcall(function() m:ScaleTo(2.5 / s) end) end
        offset = CFrame.new(0, -(hand and hand.Size.Y / 2 or 1), -0.4)
    end
    root.CFrame = attachTo.CFrame * offset
    local w = Instance.new("Weld")
    w.Part0, w.Part1, w.C0 = attachTo, root, offset
    w.Parent = root
    m.Parent = char
    held.model = m
    held.cat, held.data, held.weld = cat, data, w
    -- pose: arms forward to push the stroller, legs bent to sit on the vehicle (written over the walk animation every frame)
    if cat == "strollers" or cat == "transport" then
        local joints = {}
        local function j(partName, motorName, ang)
            local pt = char:FindFirstChild(partName)
            local mo = pt and pt:FindFirstChild(motorName)
            if mo and mo:IsA("Motor6D") then joints[#joints + 1] = { mo, ang } end
        end
        if cat == "strollers" then
            j("RightUpperArm", "RightShoulder", CFrame.Angles(math.rad(80), 0, 0))
            j("LeftUpperArm", "LeftShoulder", CFrame.Angles(math.rad(80), 0, 0))
            j("Torso", "Right Shoulder", CFrame.Angles(0, 0, math.rad(80)))
            j("Torso", "Left Shoulder", CFrame.Angles(0, 0, math.rad(-80)))
        else
            j("RightUpperLeg", "RightHip", CFrame.Angles(math.rad(85), 0, 0))
            j("LeftUpperLeg", "LeftHip", CFrame.Angles(math.rad(85), 0, 0))
            j("Torso", "Right Hip", CFrame.Angles(0, 0, math.rad(85)))
            j("Torso", "Left Hip", CFrame.Angles(0, 0, math.rad(-85)))
        end
        held.pose = game:GetService("RunService").Stepped:Connect(function()
            for _, jt in ipairs(joints) do pcall(function() jt[1].Transform = jt[2] end) end
        end)
    end
    Compat.holdLog(("attached %s to %s at %s"):format(m.Name, attachTo.Name, tostring(root.Position)))
    task.delay(2, function()
        Compat.holdLog("2s later: " .. (m.Parent and ("still on " .. m.Parent.Name .. " at " .. tostring(root.Position)) or "REMOVED by the game"))
    end)
    return true
end
Compat.holdSpawned = function(uid)
    if not SpawnedItems[uid] then return nil end
    local cat, data = spawnedCatOf(uid)
    Compat.holdLog("equip " .. tostring(uid) .. " -> category " .. tostring(cat) .. " id " .. tostring(data and data.id))
    if not cat then return nil end
    task.spawn(function()
        local ok, err = holdItem(uid, cat, data)
        if not ok and err ~= "replaced" then
            __dbg("[Hold] " .. tostring(err))
            Compat.holdLog("FAILED: " .. tostring(err))
            pcall(function() if writefile then writefile("PetStudio_HoldError.txt", tostring(data.id) .. "\n" .. tostring(err)) end end)
            pcall(function()
                game:GetService("StarterGui"):SetCore("SendNotification", { Title = "Pet Studio", Text = "No model for " .. tostring(data.id) .. " (PetStudio_HoldError.txt)", Duration = 5 })
            end)
        end
    end)
    return cat
end
Compat.dropSpawned = function(uid)
    if held.uid == uid or uid == nil then dropHeld() return true end
    return SpawnedItems[uid] and spawnedCatOf(uid) ~= nil
end
table.insert(Compat.conns, LocalPlayer.CharacterAdded:Connect(function() held.uid, held.model, held.speed = nil, nil, nil end))

-- THROW TOYS (spawned): the game's ThrowToyTool asks the server to create the toy in the world (PetObjectAPI/CreatePetObject); the
-- server never gave you a spawned toy, so nothing was thrown. Now, while you hold a spawned throw toy (tool = ThrowToyTool), a
-- click / tap in the world throws it on your screen the same way the game does (straight ahead at 90 studs/s, +20 up, spinning),
-- and your spawned pets run after it with the game's own FetchThrowtoy performance (run, squinting eyes, smoke trail, the jump and
-- happy eyes, back to you). The pet picks it up in its mouth when it reaches it; back with you, the toy is in your hand again.
-- Everything is local: the server calls of that path (create / grab / drop the toy) are answered here for spawned pets and toys.
do
    local thrown = nil -- { uid, model, root, t, grabbedBy }
    local function throwEntry(data)
        local e
        pcall(function() e = InventoryDB.toys[data.id] or InventoryDB.toys[data.kind] end)
        return e
    end
    Compat.isSpawnedThrowToy = function(uid)
        if not (uid and SpawnedItems[uid]) then return false end
        local cat, data = spawnedCatOf(uid)
        if cat ~= "toys" or not data then return false end
        local e = throwEntry(data)
        return e ~= nil and e.tool == "ThrowToyTool"
    end
    -- is this character / model one of my spawned pets?
    Compat.isSpawnedPetChar = function(c)
        if typeof(c) ~= "Instance" then return false end
        for _, ap in pairs(activePets) do
            local m = ap.model
            if m and m.Parent and (m == c or m:IsDescendantOf(c) or c:IsDescendantOf(m)) then return true end
        end
        return false
    end
    local function spawnedPetEntities()
        local list = {}
        pcall(function()
            for _, ent in pairs(PetEntityManager.get_local_owned_pet_entities()) do
                local u = type(ent) == "table" and ent.base and ent.base.char_wrapper and ent.base.char_wrapper.pet_unique
                local ap = u and activePets[u]
                if ap and ap.model and ap.model.Parent and not (ent.base.entry and ent.base.entry.is_egg) then list[#list + 1] = ent end
            end
        end)
        return list
    end
    local function finish(rehold)
        local t = thrown
        thrown = nil
        if not t then return end
        if t.conn then pcall(function() t.conn:Disconnect() end) end
        pcall(function() t.model:Destroy() end)
        if rehold and held.uid ~= t.uid and SpawnedItems[t.uid] then pcall(Compat.holdSpawned, t.uid) end
    end
    local function throwNow()
        if thrown or not (held.uid and held.model and held.cat == "toys") then return end
        if not Compat.isSpawnedThrowToy(held.uid) then return end
        local char = LocalPlayer.Character
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        if not hrp then return end
        local m, root = held.model, held.model.PrimaryPart
        if not root then return end
        -- take it out of the hand without destroying it (dropHeld would destroy the model)
        local uid = held.uid
        if held.pose then pcall(function() held.pose:Disconnect() end) held.pose = nil end
        pcall(function() held.weld:Destroy() end)
        held.uid, held.model, held.weld = nil, nil, nil
        -- direction: from you to where the mouse points (the game's calculate_throw_direction)
        local target
        pcall(function() target = LocalPlayer:GetMouse().Hit.Position end)
        local dir = (target and (target - hrp.Position).Magnitude > 1) and CFrame.new(hrp.Position, target) or hrp.CFrame
        for _, d in ipairs(m:GetDescendants()) do
            if d:IsA("BasePart") then
                d.Anchored, d.Massless = false, false
                d.CanCollide = d ~= root
                d.CanQuery, d.CanTouch = false, false
            end
        end
        local okC = pcall(function()
            for _, d in ipairs(char:GetDescendants()) do
                if d:IsA("BasePart") then
                    for _, p in ipairs(m:GetDescendants()) do
                        if p:IsA("BasePart") then
                            local nc = Instance.new("NoCollisionConstraint")
                            nc.Part0, nc.Part1, nc.Parent = d, p, p
                        end
                    end
                end
            end
        end)
        local _ = okC
        m.Parent = workspace
        root.CFrame = CFrame.new(root.Position) * CFrame.Angles(0, math.rad(math.random(-30, 30)), 0)
        root.AssemblyLinearVelocity = dir.LookVector * 90 + Vector3.new(0, 20, 0)
        root.AssemblyAngularVelocity = Vector3.new(math.random(), math.random(), math.random()) * 12
        thrown = { uid = uid, model = m, root = root, t = os.clock() }
        -- the pets go after it (the game's FetchThrowtoy performance, as its ThrowToyReaction starts it)
        task.delay(0.15, function()
            if not thrown or thrown.model ~= m then return end
            local L = require(game:GetService("ReplicatedStorage"):WaitForChild("Fsys")).load
            local PEH = L("PetEntityHelper")
            local PPN = L("PetPerformanceName")
            for _, ent in ipairs(spawnedPetEntities()) do
                pcall(function()
                    PEH.stage_performance(ent, { name = PPN.FetchThrowtoy or "FetchThrowtoy", options = { object_model = m } })
                end)
            end
        end)
        -- the first pet that reaches the toy carries it in its mouth; when no pet is fetching any more, the toy is back in your hand
        local seenFetch = false
        thrown.conn = game:GetService("RunService").Heartbeat:Connect(function()
            local t = thrown
            if not t or not t.model.Parent then finish(true) return end
            local ents = spawnedPetEntities()
            local fetching = false
            for _, ent in ipairs(ents) do
                local ap = ent.active_performances
                if ap and ap.FetchThrowtoy then
                    fetching, seenFetch = true, true
                    if not t.grabbedBy then
                        local pr = ent.base.root
                        if pr and (pr.Position - t.root.Position).Magnitude < 4 then
                            local pm = ent.base.pet_model
                            local head = pm and (pm:FindFirstChild("Head", true) or pm.PrimaryPart) or pr
                            t.grabbedBy = ent
                            pcall(function()
                                for _, d in ipairs(t.model:GetDescendants()) do
                                    if d:IsA("BasePart") then d.CanCollide, d.Massless = false, true end
                                end
                                local off = CFrame.new(0, 0, -(head.Size.Z / 2))
                                t.root.CFrame = head.CFrame * off
                                local w = Instance.new("Weld")
                                w.Part0, w.Part1, w.C0 = head, t.root, off
                                w.Parent = t.root
                            end)
                        end
                    end
                end
            end
            -- done: the pets finished (or never started / it took too long)
            if (seenFetch and not fetching) or os.clock() - t.t > 16 or (not seenFetch and os.clock() - t.t > 3) then finish(true) end
        end)
    end
    Compat.track(UserInputService.InputBegan:Connect(function(input, gp)
        if gp then return end
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            if held.uid and held.cat == "toys" then pcall(throwNow) end
        end
    end))
    table.insert(Compat.conns, { Disconnect = function() finish(false) end })
end
table.insert(Compat.conns, { Disconnect = dropHeld }) -- closing the script removes the held item and restores the walk speed

-- FAKE PURCHASE WINDOW (pet wear shop mannequins changed with Pet Studio): while Compat.fakeBuy is set, any shop / buy / purchase
-- remote is NOT sent to the server (it could spend real bucks on a real item). The amount chosen in the game's "how many" window is
-- read from the call's arguments and that many spawned copies are given instead. Used by the router hook and the namecall net below.
local function isPurchaseRemote(name)
    if type(name) ~= "string" then return false end
    local n = name:lower()
    return n:find("shop", 1, true) ~= nil or n:find("buy", 1, true) ~= nil or n:find("purchase", 1, true) ~= nil
end
Compat.fakePurchase = function(name, ...)
    local fb = Compat.fakeBuy
    if not fb or os.clock() - fb.t > 120 then return false end
    -- the amount: a whole number 1..999 in the arguments, or a count / amount / quantity field
    local n = 1
    local function scan(v, d)
        if type(v) == "number" and v >= 1 and v <= 999 and v == math.floor(v) then n = v return true end
        if type(v) == "table" and d < 2 then
            for _, k in ipairs({ "buy_count", "count", "amount", "quantity", "qty", "number" }) do
                if type(v[k]) == "number" then n = v[k] return true end
            end
            for _, x in pairs(v) do if scan(x, d + 1) then return true end end
        end
        return false
    end
    for i = 1, select("#", ...) do if scan(select(i, ...), 0) then break end end
    fb.count = n
    fb.blocked = (fb.blocked or 0) + 1
    if Compat.dlog then Compat.dlog("fake buy: blocked " .. tostring(name) .. " x" .. n) end
    return true
end

Compat.isPurchaseRemote = isPurchaseRemote
function RouterClient.get(endpoint)
    noteEndpoint(endpoint)
    if Compat.fakeBuy and isPurchaseRemote(endpoint) then
        return {
            InvokeServer = function(_, ...) Compat.fakePurchase(endpoint, ...) return "success" end, -- the shop checks == "success"
            FireServer = function(_, ...) Compat.fakePurchase(endpoint, ...) end,
        }
    end
    -- Display "Choose pet from backpack": the tap that picks a pet must not also equip / put away a pet in the game
    local function pickingNow()
        return Compat.displayPicking or (Compat.displayPickedAt and os.clock() - Compat.displayPickedAt < 0.8)
    end
    if (endpoint == "ToolAPI/Equip" or endpoint == "ToolAPI/Unequip") and pickingNow() then
        return { InvokeServer = function() return true, { action = "none", is_server = true } end }
    end
    if endpoint == "ToolAPI/Equip" then
        return {
            InvokeServer = function(_, uid, ...)
                local pet = activePets[uid]
                if pet then
                    equip(pet.data)
                    return true, { action = "equip", is_server = true }
                end
                local wearId = spawnedWearId(uid)
                if wearId and Compat.wearOnPet then
                    task.spawn(function()
                        local okW, errW = Compat.wearOnPet(wearId)
                        if not okW then __dbg("[Wear] " .. tostring(errW)) end
                    end)
                    return true, { action = "equip", is_server = true }
                end
                -- a spawned TOY (a fake paint): the client already built the held tool (ColoredPetPaint); the real server would
                -- reject it and tear it down, so fake the success and keep it in your hand (brush always on). Local only.
                if SpawnedItems[uid] and isSpawnedToy(uid) then return true, { action = "equip", is_server = true } end
                -- a spawned stroller / vehicle / food / gift / sticker: shown on your character locally
                Compat.holdLog("router ToolAPI/Equip " .. tostring(uid) .. " spawned=" .. tostring(SpawnedItems[uid] == true))
                if Compat.holdSpawned(uid) then return true, { action = "equip", is_server = true } end
                return OriginalRouterGet("ToolAPI/Equip"):InvokeServer(uid, ...)
            end
        }
    elseif endpoint == "ToolAPI/Unequip" then
        return {
            InvokeServer = function(_, uid)
                local pet = activePets[uid]
                if pet then
                    if pet.model then
                        unequip(pet.data)
                        return true, { action = "unequip", is_server = true }
                    end
                    -- the Backpack still thinks this pet is out (it was put away by equipping another): the tap means "bring it out"
                    equip(pet.data)
                    return true, { action = "equip", is_server = true }
                end
                if spawnedWearId(uid) then return true, { action = "unequip", is_server = true } end
                if SpawnedItems[uid] and isSpawnedToy(uid) then return true, { action = "unequip", is_server = true } end
                if Compat.dropSpawned(uid) then return true, { action = "unequip", is_server = true } end
                return OriginalRouterGet("ToolAPI/Unequip"):InvokeServer(uid)
            end
        }
    elseif endpoint == "WinterEventAPI/MeteorCutsceneSeen" then
        return { FireServer = function(_, ...)
            -- our own meteor replay (Skits): do not tell the server it was seen, so the real one still plays for you
            if (Compat.blockMeteorSeen or 0) > os.clock() then return end
            return OriginalRouterGet(endpoint):FireServer(...)
        end }
    elseif endpoint == "PetObjectAPI/CreatePetObject" then
        return { InvokeServer = function(_, kindArg, opts, ...)
            -- a spawned throw toy: the server never gave it, it is thrown locally (see THROW TOYS)
            if type(opts) == "table" and type(opts.unique_id) == "string" and SpawnedItems[opts.unique_id] then return nil end
            return OriginalRouterGet(endpoint):InvokeServer(kindArg, opts, ...)
        end }
    elseif endpoint == "PetObjectAPI/GrabPetObject" or endpoint == "PetObjectAPI/DropPetObject" then
        return { FireServer = function(_, c, ...)
            -- a spawned pet picking up / dropping a toy: done on your screen only
            if Compat.isSpawnedPetChar and Compat.isSpawnedPetChar(c) then return end
            return OriginalRouterGet(endpoint):FireServer(c, ...)
        end }
    elseif endpoint == "AdoptAPI/RidePet" then
        return { InvokeServer = function(_, data)
            if data and isFake(data.pet_unique) then ridePet(data.pet_unique); return end
            return OriginalRouterGet(endpoint):InvokeServer(data)
        end }
    elseif endpoint == "AdoptAPI/FlyPet" then
        return { InvokeServer = function(_, data)
            if data and isFake(data.pet_unique) then flyPet(data.pet_unique); return end
            return OriginalRouterGet(endpoint):InvokeServer(data)
        end }
    elseif endpoint == "AdoptAPI/ExitSeatStatesYield" then
        return { InvokeServer = function() unmount() end }
    elseif endpoint == "AdoptAPI/ExitSeatStates" then
        return { FireServer = function() unmount() end }
    elseif endpoint == "PetAPI/UpdatePetTrickLevel" then
        -- never send spawned (client-only) pet ids to the real server
        return { FireServer = function(_, uid, ...)
            if isFake(uid) then return end
            return OriginalRouterGet(endpoint):FireServer(uid, ...)
        end }
    elseif type(endpoint) == "string" and (endpoint:find("^PetPaintAPI/") or endpoint == "AdoptAPI/FocusPet" or endpoint == "HousingAPI/ActivateInteriorFurniture") then
        -- salon / paint: spawned pets can NOT be painted. A call about a spawned pet does nothing (and never reaches the
        -- real server); a call about one of your real pets goes to the game as normal
        local real = OriginalRouterGet(endpoint)
        local function mentions(a, d)
            if a == nil then return false end
            local t = typeof(a)
            if t == "string" then return activePets[a] ~= nil end
            if t == "Instance" then
                for _, pet in pairs(activePets) do
                    if pet.model and (a == pet.model or a:IsDescendantOf(pet.model)) then return true end
                end
                return false
            end
            if t == "table" and (d or 0) < 2 then
                for _, v in pairs(a) do if mentions(v, (d or 0) + 1) then return true end end
            end
            return false
        end
        local function ours(...)
            if next(activePets) == nil then return false end
            local n, args = select("#", ...), {...}
            for i = 1, n do if mentions(args[i]) then return true end end
            return false
        end
        return setmetatable({
            InvokeServer = function(_, ...)
                if ours(...) then return false end
                return real:InvokeServer(...)
            end,
            FireServer = function(_, ...)
                if ours(...) then return end
                return real:FireServer(...)
            end,
        }, { __index = real })
    elseif endpoint == "PetRecyclerAPI/TicketsCollected" then
        local realTC = OriginalRouterGet(endpoint)
        return setmetatable({
            InvokeServer = function(_, ...)
                if Compat.nativeCollect and Compat.nativeCollect() then return true end
                return realTC:InvokeServer(...)
            end,
        }, { __index = realTC })
    elseif endpoint == "PetAPI/SetTransformMode" then
        -- transforming pets (Cryptid): the server doesn't know spawned pets and answers with an error string, which the game then
        -- stores as transform_mode and crashes on the next press. For spawned pets we answer with the requested mode (a number).
        local realTM = OriginalRouterGet(endpoint)
        return setmetatable({
            InvokeServer = function(_, uid, mode, ...)
                if isFake(uid) and type(mode) == "number" then
                    Compat.transformModes = Compat.transformModes or {}
                    Compat.transformModes[uid] = mode
                    return mode
                end
                return realTM:InvokeServer(uid, mode, ...)
            end,
        }, { __index = realTM })
    elseif endpoint == "SettingsAPI/SetPetRoleplayName" then
        return { InvokeServer = function(_, a, ...)
            local fake = isFake(a)
            if type(a) == "table" then
                for _, u in ipairs(a) do if isFake(u) then fake = true end end
            end
            if fake then return nil end
            return OriginalRouterGet(endpoint):InvokeServer(a, ...)
        end }
    elseif type(endpoint) == "string" and (endpoint:lower():find("hold") or endpoint:lower():find("eject") or endpoint:lower():find("pickup") or endpoint:lower():find("carry")) then
        -- the game's own "hold / pick up" option: carry a spawned pet on the client, pass everything else through
        local real = OriginalRouterGet(endpoint)
        local isEject = endpoint:lower():find("eject") ~= nil
        local function fakeArg(a, d)
            d = d or 0
            if a == nil or d > 2 then return nil end
            local t = typeof(a)
            if t == "string" then return activePets[a] and a or nil end
            if t == "Instance" then
                for uid, pet in pairs(activePets) do
                    if pet.model and (a == pet.model or a:IsDescendantOf(pet.model)) then return uid end
                end
                return nil
            end
            if t == "table" then
                for _, v in pairs(a) do
                    local r = fakeArg(v, d + 1)
                    if r then return r end
                end
            end
            return nil
        end
        local function handled(...)
            if isEject then
                if Compat.isHolding and Compat.isHolding() then Compat.dropPet(); return true end
                return false
            end
            local uid
            for _, a in ipairs({...}) do uid = uid or fakeArg(a) end
            if Compat.dlog then Compat.dlog("hold hook: endpoint=" .. tostring(endpoint) .. " fakeUid=" .. tostring(uid)) end
            -- recorded: the pet being ridden got "picked up" while riding it (the click landed on the big pet under the rider), which tore the rider
            -- off the seat and left him sitting on nothing. The real game never lets you pick up the pet you are riding: ignore it.
            if uid ~= nil and uid == mountedPet then
                pcall(function() ClientData.rollback_prediction("state_manager") end)
                if Compat.dlog then Compat.dlog("hold ignored: that pet is the one being ridden") end
                return true
            end
            return uid ~= nil and Compat.holdPet ~= nil and Compat.holdPet(uid) == true
        end
        return setmetatable({
            InvokeServer = function(_, ...)
                if handled(...) then return true end
                return real:InvokeServer(...)
            end,
            FireServer = function(_, ...)
                if handled(...) then return end
                return real:FireServer(...)
            end,
        }, { __index = real })
    else
        local real = OriginalRouterGet(endpoint)
        if type(endpoint) == "string" then
            local lnA = endpoint:lower()
            if (lnA:find("avatar") or lnA:find("accessor") or lnA:find("wear") or lnA:find("outfit") or lnA:find("hatch") or lnA:find("recycl") or lnA:find("product")) and not lnA:find("analytics") then
                real = Compat.avatarProxy(endpoint, real)
            end
        end
        if Compat.hasSpawnedWear and type(endpoint) == "string" then
            local ln = endpoint:lower()
            if ln:find("accessor") or ln:find("wear") or ln:find("equip") or ln:find("tool") or ln:find("item") or ln:find("inventory") or ln:find("pet") then
                return wrapWearProxy(endpoint, real)
            end
        end
        return real
    end
end


-- the pet the Tricks / Color / Wear / Paint tabs act on (the "active" one when two are out)
local function getTargetEntity()
    local entities = PetEntityManager.get_local_owned_pet_entities()
    if not entities or #entities == 0 then return nil end
    local pet = equippedPet and activePets[equippedPet.unique]
    local model = pet and pet.model
    if model then
        for _, e in ipairs(entities) do
            local pm = e.base and e.base.pet_model
            -- the entity's pet_model can be the inner "PetModel" while activePets[..].model is the wrapper (or the other way round)
            if pm and (pm == model or pm:IsDescendantOf(model) or model:IsDescendantOf(pm)) then return e end
        end
        for _, e in ipairs(entities) do
            local b = e.base
            local u = b and (b.unique or b.pet_unique or b.unique_id or (b.entry and b.entry.unique))
            if u and equippedPet and u == equippedPet.unique then return e end
        end
    end
    return entities[#entities]
end

-- ============ 2. PETS - tricks logic ============
__stage = "tricks logic"
-- one running trick PER PET (keyed by the pet's animator), so a trick on pet 2 no longer cuts the trick of pet 1
local tricksByAnimator = {}
local function stopTrickOf(an)
    local t = tricksByAnimator[an]
    tricksByAnimator[an] = nil
    if t then
        pcall(function() t:Stop(0.1) end)
        task.delay(0.3, function() pcall(function() t:Destroy() end) end)
    end
end
local function stopCurrentTrick()   -- stops the tricks of ALL pets
    local list = {}
    for an in pairs(tricksByAnimator) do list[#list+1] = an end
    for _, an in ipairs(list) do stopTrickOf(an) end
end

local function doTrick(animName)
    local entity = getTargetEntity()
    if not entity then
        game.StarterGui:SetCore("SendNotification", { Title = "No Pet", Text = "Equip a pet first!", Duration = 2 })
        return false
    end
    local petModel = entity.base.pet_model
    if not petModel then
        warn("[Tricks] Pet model not found")
        return false
    end
    if not AnimationManager.animations[animName] then
        warn("[Tricks] Animation not found: " .. tostring(animName))
        return false
    end
    local animator = (entity.shared_cache and entity.shared_cache.Animator) or petModel:FindFirstChildWhichIsA("Animator", true)
    if not animator then
        local ac = petModel:FindFirstChildOfClass("AnimationController")
        if not ac then
            ac = Instance.new("AnimationController")
            ac.Parent = petModel
        end
        animator = ac:FindFirstChildOfClass("Animator")
        if not animator then
            animator = Instance.new("Animator")
            animator.Parent = ac
        end
    end

    -- stop the previous trick of THIS pet (ours) so the next one plays right away
    stopTrickOf(animator)
    for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
        local n = track.Name:lower()
        if n:find("trick") or n:find("rollover") or n:find("dance") or n:find("backflip") or n:find("beg") or n:find("speak") then
            pcall(function() track:Stop(0.1) end)
        end
    end

    local ok, track = pcall(function()
        return animator:LoadAnimation(AnimationManager.get_track(animName))
    end)
    if not ok or not track then
        warn("[Tricks] Could not load animation: " .. tostring(animName))
        return false
    end
    -- higher priority so the new trick always wins over a leftover one
    pcall(function() track.Priority = Enum.AnimationPriority.Action4 end)
    -- diagnostics: does this trick animation actually load? (a trick of another form / a missing asset plays nothing)
    task.spawn(function()
        local t1 = os.clock()
        while track.Length == 0 and os.clock() - t1 < 2 do task.wait(0.1) end
        if track.Length == 0 then
            pcall(function() game:GetService("StarterGui"):SetCore("SendNotification", {Title = "Trick", Text = "This trick animation did not load (" .. tostring(animName) .. ")", Duration = 4}) end)
        end
    end)
    tricksByAnimator[animator] = track
    track.Stopped:Connect(function()
        if tricksByAnimator[animator] == track then tricksByAnimator[animator] = nil end
    end)
    track:Play(0.1)
    -- a looped trick would freeze the pose while riding: stop it only when I steer while seated
    task.spawn(function()
        local t0 = os.clock()
        while tricksByAnimator[animator] == track and os.clock() - t0 < 120 do
            task.wait(0.1)
            if os.clock() - t0 > 0.4 then
                local moving = false
                pcall(function()
                    local ch = game:GetService("Players").LocalPlayer.Character
                    local hum = ch and ch:FindFirstChildOfClass("Humanoid")
                    if hum and hum.Sit and hum.MoveDirection.Magnitude > 0.1 then moving = true end -- only while RIDING; walking around keeps the dance going
                end)
                if moving then
                    stopTrickOf(animator)
                    break
                end
            end
        end
    end)
    return true
end
-- ============ 4. TABS - window ============
__stage = "building GUI"
local FONT = Enum.Font.GothamBold
pcall(function() FONT = Enum.Font.FredokaOne end)

local function mk(class, props, parent)
    local o = Instance.new(class)
    for k, v in pairs(props) do o[k] = v end
    if parent then o.Parent = parent end
    return o
end
local function round(o, r) r = r or 10; if r > 3 and r < 40 then r = math.floor(r * 1.6 + 2) end; mk("UICorner", {CornerRadius = UDim.new(0, r)}, o) end
local function outline(o, color, th)
    mk("UIStroke", {Color = color, Thickness = th or 1.5, ApplyStrokeMode = Enum.ApplyStrokeMode.Border}, o)
end

-- pastel pink palette
local C = {
    bg = Color3.fromRGB(255, 240, 246),
    border = Color3.fromRGB(255, 170, 205),
    title = Color3.fromRGB(214, 90, 140),
    text = Color3.fromRGB(150, 70, 110),
    soft = Color3.fromRGB(190, 110, 150),
    white = Color3.fromRGB(255, 255, 255),
    input = Color3.fromRGB(255, 251, 253),
    btnOff = Color3.fromRGB(255, 208, 228),
    btnOn = Color3.fromRGB(255, 125, 172),
    spawn = Color3.fromRGB(255, 140, 185),
    high = Color3.fromRGB(205, 175, 255),
    del = Color3.fromRGB(255, 150, 160),
    mint = Color3.fromRGB(175, 235, 210),
    mintText = Color3.fromRGB(40, 110, 80),
    peach = Color3.fromRGB(255, 212, 185),
    peachText = Color3.fromRGB(150, 80, 40),
    list = Color3.fromRGB(255, 228, 239),
    item = Color3.fromRGB(255, 214, 232),
}

-- ============ COMFORT (one motion system for the whole UI) ============
-- PROBLEM: every part of the UI animated with its own timing and curve (0.16 .. 0.55 s; Quint, Back, Quad, Sine, Linear), so the window
-- felt uneven; a new TweenInfo + Tween was built on every hover / press; Back curves overshoot (the button "wobbles" past its size).
-- COMFORT: a small set of named timings shared by every component, built once:
--   press   0.10 s  - finger down: fast, so the button reacts the moment you touch it
--   release 0.28 s  - finger up / leave: settles back smoothly, no overshoot
--   hover   0.16 s  - mouse over
--   state   0.20 s  - on/off colour of toggles and the tab bar
--   page    0.30 s  - tab change (page slides 8 px and settles)
--   popIn   0.40 s / popOut 0.22 s - window / panels opening and closing (closing is faster than opening, it never makes you wait)
--   listIn  0.26 s / listOut 0.18 s - dropdown lists
-- All "Out" curves are Quint (fast start, soft landing); closing uses Quad In. No Back / bounce in everyday controls.
-- Comfort.play(obj, key, props) reuses the cached TweenInfo; when obj is not on screen it applies the values at once (no tween on an
-- invisible object, no wasted work). Tweens are cancelled by Roblox when a newer tween animates the same property, so fast repeated
-- taps never stack or flicker.
local Comfort = {}
do
    local QO, QI = Enum.EasingStyle.Quint, Enum.EasingStyle.Quad
    local OUT, IN = Enum.EasingDirection.Out, Enum.EasingDirection.In
    Comfort.info = {
        press = TweenInfo.new(0.10, QO, OUT),
        release = TweenInfo.new(0.28, QO, OUT),
        hover = TweenInfo.new(0.16, QO, OUT),
        state = TweenInfo.new(0.20, QO, OUT),
        page = TweenInfo.new(0.30, QO, OUT),
        popIn = TweenInfo.new(0.40, QO, OUT),
        popOut = TweenInfo.new(0.22, QI, IN),
        listIn = TweenInfo.new(0.26, QO, OUT),
        listOut = TweenInfo.new(0.18, QI, IN),
    }
    Comfort.play = function(obj, key, props)
        local info = Comfort.info[key] or Comfort.info.state
        if typeof(obj) ~= "Instance" or not obj:IsDescendantOf(game) then
            if typeof(obj) == "Instance" then for k, v in pairs(props) do pcall(function() obj[k] = v end) end end
            return nil
        end
        local ok, tw = pcall(function() return TweenService:Create(obj, info, props) end)
        if not ok or not tw then
            for k, v in pairs(props) do pcall(function() obj[k] = v end) end
            return nil
        end
        tw:Play()
        return tw
    end
    Compat.Comfort = Comfort
end

local function setOn(btn, on)
    local bg = on and C.btnOn or C.btnOff
    local tc = on and C.white or C.text
    -- smooth colour change (falls back to instant if the button is not on screen yet)
    Comfort.play(btn, "state", {BackgroundColor3 = bg, TextColor3 = tc}) -- COMFORT: shared timing (instant when not on screen)
end

-- saved settings (favorites, looks, last age / flags); uses the executor's file functions when present
Compat.Saved = {age = "Full Grown", flags = {M = false, N = false, R = false, F = false}, favs = {}, looks = {}}
pcall(function()
    if isfile and readfile and isfile("PetSpawner_Eric.json") then
        local d = HttpService:JSONDecode(readfile("PetSpawner_Eric.json"))
        if type(d) == "table" then
            for k, v in pairs(d) do Compat.Saved[k] = v end
        end
    end
end)
if type(Compat.Saved.flags) ~= "table" then Compat.Saved.flags = {} end
if type(Compat.Saved.favs) ~= "table" then Compat.Saved.favs = {} end
if type(Compat.Saved.looks) ~= "table" then Compat.Saved.looks = {} end
-- Settings > "Save when leaving": ON (default) writes every change (config, color codes, looks, paints) to the save file;
-- OFF keeps everything in memory only for this session (the OFF choice itself is written once so it is remembered)
Compat.saveData = function(force)
    pcall(function()
        if Compat.Saved.saveOnLeave == false and not force then return end
        if writefile then writefile("PetSpawner_Eric.json", HttpService:JSONEncode(Compat.Saved)) end
    end)
end
task.spawn(function() -- safety net for "when leaving": a periodic write, so nothing is lost if the game closes between changes
    while Compat.alive() do
        task.wait(30)
        if Compat.alive() then pcall(Compat.saveData) end -- a closed / replaced run never writes its stale data over the newer one
    end
end)

-- forward declarations used by the Color tab
local uiBusy = false -- true while the colour wheel / slider is being dragged (stops the window from moving)

-- deletes only the pets this script spawned (client-side); real pets are never touched
local function deleteAllSpawnedPets()
    local uids = {}
    for uid in pairs(activePets) do table.insert(uids, uid) end
    for _, uid in ipairs(uids) do
        local pet = activePets[uid]
        if pet and pet.model then pcall(unequip, pet.data) end
    end
    local removedWear = 0
    Compat.withIdentity(2, function()
        local inventory = ClientData.get("inventory")
        if inventory and inventory.pets then
            for _, uid in ipairs(uids) do inventory.pets[uid] = nil end
        end
        if type(inventory) == "table" then
            for _, bucket in pairs(inventory) do
                if type(bucket) == "table" then
                    for uid in pairs(SpawnedItems) do
                        if bucket[uid] ~= nil then
                            bucket[uid] = nil
                            removedWear = removedWear + 1
                        end
                    end
                end
            end
        end
    end)
    for _, uid in ipairs(uids) do
        activePets[uid] = nil
        SpawnedItems[uid] = nil
    end
    -- leftovers from PREVIOUS runs of the script: anything in the inventory marked _source = "spawner" that this run does not know
    pcall(function()
        local orphan = {}
        Compat.withIdentity(2, function()
            local inventory = ClientData.get("inventory")
            if type(inventory) ~= "table" then return end
            for cat, bucket in pairs(inventory) do
                if type(bucket) == "table" then
                    for uid, it in pairs(bucket) do
                        if type(it) == "table" and it._source == "spawner" then
                            orphan[uid] = true
                            bucket[uid] = nil
                            if cat == "pets" then uids[#uids + 1] = uid else removedWear = removedWear + 1 end
                        end
                    end
                end
            end
        end)
        if next(orphan) then
            local snap = {}
            for _, w in ipairs(ClientData.get("pet_char_wrappers") or {}) do snap[#snap + 1] = w end
            for _, w in ipairs(snap) do
                if orphan[w.pet_unique] then
                    pcall(function() if w.char then w.char:Destroy() end end)
                    pcall(removeCharWrapper, w.pet_unique)
                end
            end
            for uid in pairs(orphan) do SpawnedItems[uid] = nil; activePets[uid] = nil end
        end
    end)
    pcall(function() UIManager.apps.BackpackApp:refresh_rendered_items() end)
    return #uids, removedWear
end


-- ============ 3. ENGINES - neon look of spawned pets ============
local paintToken = 0
local activePaint = nil
local paintSaved = {}
local paintModel = nil

function Compat.petIsNeon(petData)
    local props = petData and petData.properties
    return props and (props.mega_neon or props.neon)
end

local function neonPartsOf(model, petData)
    local parts, seen = {}, {}
    local function add(p)
        if p and p:IsA("BasePart") and p.Name ~= "ShineOverlay" and not seen[p] then seen[p] = true; table.insert(parts, p) end
    end
    local pm = model:FindFirstChild("PetModel") or model
    local kindData = KindDB[petData.id]
    -- transforming pets (Cryptid): neon_parts lists the parts of ALL forms; keep only the ones of the form the pet is in right now
    local neonList = kindData and kindData.neon_parts
    pcall(function()
        local tp = kindData and kindData.transforming_pet
        if tp and tp.forms and neonList then
            -- the game stores the form on PetModel (not on the outer model)
            local form = pm:GetAttribute("TransformingPetForm") or model:GetAttribute("TransformingPetForm")
            if not form or not tp.forms[form] then
                -- infer it: the form whose body parts are visible right now
                local bestN = -1
                for fname, f in pairs(tp.forms) do
                    local n = 0
                    for _, pn in pairs(f.parts or {}) do
                        local ptt = pm:FindFirstChild(pn, true)
                        if ptt and ptt:IsA("BasePart") and ptt.Transparency < 0.99 then n = n + 1 end
                    end
                    if n > bestN then bestN = n; form = fname end
                end
                if bestN <= 0 then form = tp.default_form end
            end
            local f = tp.forms[form]
            if f and f.parts then
                local mine = {}
                for _, pn in pairs(f.parts) do mine[pn] = true; mine[(pn:gsub("_Geo$", ""))] = true end
                local filtered = {}
                for partName in pairs(neonList) do
                    if mine[partName] or mine[(partName:gsub("_Geo$", ""))] then filtered[partName] = true end
                end
                neonList = filtered
            end
        end
    end)
    if neonList then
        for partName in pairs(neonList) do
            local part
            if PetRigs then
                local okRig, res = pcall(function() return PetRigs.get(pm).get_geo_part(pm, partName) end)
                if okRig then part = res end
            end
            if not part then part = pm:FindFirstChild(partName, true) end
            -- the visible mesh is usually "<Name>_Geo"; the plain name is often an invisible helper (or missing)
            if not part or not part:IsA("BasePart") or part.Transparency >= 0.99 then
                local geo = pm:FindFirstChild(partName .. "_Geo", true) or pm:FindFirstChild(partName .. "_geo", true)
                if geo and geo:IsA("BasePart") then part = geo end
            end
            add(part)
        end
    end
    -- fallback: anything already glowing
    if #parts == 0 then
        for _, d in ipairs(model:GetDescendants()) do
            if d:IsA("BasePart") and d.Material == Enum.Material.Neon then add(d) end
        end
    end
    return parts
end


local PAINT_STEP = "SpawnerPaint"
Compat.shine = math.clamp(tonumber(Compat.Saved.shine) or 1, 0, 1) -- 0 = matte, 1 = shiny (saved value; the slider that set it lived in the removed Paint tab)
Compat.overlays = {}
local function clearOverlays()
    for _, ov in pairs(Compat.overlays) do pcall(function() ov:Destroy() end) end
    Compat.overlays = {}
end
-- a see-through neon copy of a part: its transparency blends smoothly between matte plastic and full neon glow
function Compat.makeOverlay(p)
    local ok, ov = pcall(function()
        local o = p:Clone()
        for _, ch in ipairs(o:GetChildren()) do
            if not ch:IsA("DataModelMesh") then ch:Destroy() end
        end
        o.Name = "ShineOverlay"
        o.Anchored = false
        o.CanCollide = false
        o.CanTouch = false
        o.CanQuery = false
        o.Massless = true
        o.CastShadow = false
        o.Material = Enum.Material.Neon
        o.Reflectance = 0
        o.Transparency = 1
        o.Size = p.Size * 1.01
        o.CFrame = p.CFrame
        local w = Instance.new("WeldConstraint")
        w.Part0 = p
        w.Part1 = o
        w.Parent = o
        o.Parent = p
        return o
    end)
    if ok then return ov end
    return nil
end

local function stopPaint(restore)
    clearOverlays()
    for _, cn in ipairs(Compat.paintConns or {}) do pcall(function() cn:Disconnect() end) end
    Compat.paintConns = {}
    paintToken = paintToken + 1
    activePaint = nil
    for inst, st in pairs(Compat.paintHidden or {}) do
        pcall(function()
            if st.sa then inst.Parent = st.parent elseif inst.Parent then inst.Transparency = st.t end
        end)
    end
    Compat.paintHidden = {}
    for w, v in pairs(Compat.paintWrap or {}) do pcall(function() w.mega_neon = v end) end
    Compat.paintWrap = {}
    pcall(function() game:GetService("RunService"):UnbindFromRenderStep(PAINT_STEP) end)
    pcall(function() game:GetService("RunService"):UnbindFromRenderStep(PAINT_STEP .. "2") end)
    if restore then
        for part, st in pairs(paintSaved) do
            if part.Parent then pcall(function() part.Color = st.c; part.Material = st.m; part.Reflectance = st.r or 0 end) end
        end
        paintSaved = {}
    end
end

local gui = mk("ScreenGui", {
    Name = "PetStudio", ResetOnSpawn = false, DisplayOrder = 999, IgnoreGuiInset = true,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
})
gui.Parent = playerGui
Compat.guis[#Compat.guis + 1] = gui

local main = mk("Frame", {
    Name = "Main", Size = UDim2.new(0, 320, 0, 530), AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, 0),
    BackgroundColor3 = C.bg, BorderSizePixel = 0, Active = true,
}, gui)
round(main, 10)
outline(main, C.border, 1)
-- pop animation: the window grows from its center when it appears and shrinks away when it hides
local popScale = mk("UIScale", {Scale = 0}, main)
local popBusy = false
Compat.uiScale = math.clamp(tonumber(Compat.Saved.uiScale) or 0.9, 0.6, 1.5)
local function popShow()
    main.Visible = true
    popBusy = true
    local tw = TweenService:Create(popScale, Comfort.info.popIn, {Scale = Compat.uiScale or 1}) -- COMFORT (was 0.55 s)
    tw.Completed:Connect(function() popBusy = false end)
    tw:Play()
end
local function popHide(after)
    popBusy = true
    local tw = TweenService:Create(popScale, Comfort.info.popOut, {Scale = 0}) -- COMFORT (was 0.3 s)
    tw.Completed:Connect(function()
        popBusy = false
        if after then after() end
    end)
    tw:Play()
end
popShow()

-- COMFORT: press feel for every button (TextButton and ImageButton): shrinks the moment you press, settles back smoothly.
-- Fixes vs the old version: (1) a button hidden while pressed came back still shrunk -> the scale is reset whenever it is hidden
-- or removed; (2) a button that already had its own UIScale got a second one (two UIScales fight) -> those keep their own and are
-- skipped; (3) Back curve overshoot on release ("wobble") -> soft Quint, no overshoot; (4) one shared TweenInfo instead of new ones.
do
    local function pressFeel(btn)
        if not btn:IsA("GuiButton") or btn:GetAttribute("PS_liquid") then return end
        if btn:FindFirstChildOfClass("UIScale") then return end
        btn:SetAttribute("PS_liquid", true)
        -- Roblox darkens a button on hover/press by itself (AutoButtonColor): on top of Comfort's colours that gave a grey tint
        -- (seen on the "Pet aspect" tab). Comfort gives the feedback (press scale), so the built-in darkening is switched off.
        btn.AutoButtonColor = false
        local sc = Instance.new("UIScale")
        sc.Name = "PS_PressScale"
        sc.Parent = btn
        local function to(v, key) Comfort.play(sc, key, {Scale = v}) end
        local function flatRole() local r = btn:GetAttribute("PS_role") return r == "row" or r == "danger" end
        local function reset() sc.Scale = 1 end
        btn.MouseButton1Down:Connect(function() to(flatRole() and 0.98 or 0.95, "press") end)
        btn.MouseButton1Up:Connect(function() to(1, "release") end)
        btn.MouseLeave:Connect(function() to(1, "release") end)
        btn.MouseEnter:Connect(function() if not flatRole() then to(1.02, "hover") end end)
        btn:GetPropertyChangedSignal("Visible"):Connect(function() if not btn.Visible then reset() end end)
        btn.AncestryChanged:Connect(reset)
    end
    for _, d in ipairs(gui:GetDescendants()) do pcall(pressFeel, d) end
    gui.DescendantAdded:Connect(function(d) task.defer(function() pcall(pressFeel, d) end) end)
end


local title = mk("TextLabel", {
    Size = UDim2.new(1, -50, 0, 32), Position = UDim2.new(0, 14, 0, 4), BackgroundTransparency = 1,
    Text = "Pet Studio Spawner", Font = FONT, TextSize = 22,
    TextColor3 = C.title, TextXAlignment = Enum.TextXAlignment.Left,
}, main)

local closeBtn = mk("TextButton", {
    Size = UDim2.new(0, 28, 0, 28), Position = UDim2.new(1, -38, 0, 6), Text = "x",
    Font = FONT, TextSize = 16, TextColor3 = C.white, BackgroundColor3 = C.del, BorderSizePixel = 0,
}, main)
round(closeBtn, 14)
-- X: everything of this run stops (Compat.shutdown); the window shrinks away first and is destroyed when the animation ends
table.insert(Compat.conns, {Disconnect = function()
    pcall(stopPaint, true)
    Compat.batch = false
    if Compat.cleanRestore then pcall(Compat.cleanRestore) end
end})
closeBtn.MouseButton1Click:Connect(function()
    Compat.shutdown(popHide)
end)
-- show / hide the menu (key K)
Compat.addAction({ id = "menu", name = "Show / hide menu", cat = "Pet Studio", kind = "toggle",
    get = function() return main.Visible end,
    run = function()
        if Compat.closed or popBusy or not main.Parent then return end
        if main.Visible then popHide(function() main.Visible = false end) else popShow() end
    end })

-- credit footer
mk("TextLabel", {
    Size = UDim2.new(1, 0, 0, 22), Position = UDim2.new(0, 0, 1, -28), BackgroundTransparency = 1,
    Text = "made by @Eric_adoptme on TikTok!", Font = FONT, TextSize = 13,
    TextColor3 = C.title, TextXAlignment = Enum.TextXAlignment.Center,
}, main)

-- tabs
local tabNames = {"Pets", "Tricks"}
local pages = {}
for _, name in ipairs(tabNames) do
    pages[name] = mk("Frame", {
        Size = UDim2.new(1, -20, 1, -116), Position = UDim2.new(0, 10, 0, 80),
        BackgroundTransparency = 1, Visible = false,
    }, main)
end
-- ===== tab bar: 2 fixed tabs in one row =====
-- pages keep their internal names; "Pet aspect" is ONE page (Wear + Color codes + Saved stacked in a scroll), "Map" is the old Ambience page
local showTab
local TAB_ROWS_H, PAGE_Y = 28, 74 -- one row of tabs (2 tabs)
do
local ASPECT = {}
local BAR = {{"Pets", "Pets"}, {"Tricks", "Tricks"}}
local barBtns = {}
local tabBar = mk("Frame", {
    Name = "PS_TabBar", Size = UDim2.new(1, -20, 0, TAB_ROWS_H), Position = UDim2.new(0, 10, 0, 40), BackgroundTransparency = 1, BorderSizePixel = 0,
}, main)
mk("UIGridLayout", {
    CellSize = UDim2.new(0.5, -2, 0, 26), CellPadding = UDim2.new(0, 4, 0, 4), SortOrder = Enum.SortOrder.LayoutOrder,
    FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Left, StartCorner = Enum.StartCorner.TopLeft,
}, tabBar)
for i, d in ipairs(BAR) do
    local b = mk("TextButton", {
        LayoutOrder = i, Text = d[2], Font = FONT, TextSize = 12, TextColor3 = C.text,
        BackgroundColor3 = C.btnOff, BorderSizePixel = 0, TextScaled = true,
    }, tabBar)
    round(b, 10)
    pcall(function() mk("UITextSizeConstraint", {MaxTextSize = 12, MinTextSize = 8}, b) end)
    barBtns[d[1]] = b
end
-- the pages sit under the two tab rows
for _, n in ipairs(tabNames) do
    pages[n].Position = UDim2.new(0, 10, 0, PAGE_Y)
    pages[n].Size = UDim2.new(1, -20, 1, -(PAGE_Y + 36))
end
-- a tab order saved by an older version is still respected
do
    local order = {}
    for _, d in ipairs(BAR) do order[#order + 1] = d[1] end
    local saved = Compat.Saved.tabOrder
    if type(saved) == "table" then
        local seen, list = {}, {}
        for _, k in ipairs(saved) do
            if type(k) == "string" and barBtns[k] and not seen[k] then seen[k] = true; list[#list + 1] = k end
        end
        for _, d in ipairs(BAR) do if not seen[d[1]] then list[#list + 1] = d[1] end end
        order = list
    end
    for i, k in ipairs(order) do barBtns[k].LayoutOrder = i end
end
local function highlightBar(key)
    for k, b in pairs(barBtns) do
        local on = (k == key)
        pcall(function()
            Comfort.play(b, "state", {BackgroundColor3 = on and C.btnOn or C.btnOff, TextColor3 = on and C.white or C.text}) -- COMFORT
        end)
    end
end
showTab = function(name)
    if ASPECT[name] then name = "Aspect" end
    for _, n in ipairs(tabNames) do
        if not ASPECT[n] then -- Wear / Codes / Saved live inside the Aspect page and are always visible there
            local vis = (n == name)
            local was = pages[n].Visible
            pages[n].Visible = vis
            if vis and not was then

                pcall(function()
                    -- COMFORT: shorter, smaller slide (was 10 px / 0.4 s): the new page is readable almost at once
                    pages[n].Position = UDim2.new(0, 10, 0, PAGE_Y + 8)
                    Comfort.play(pages[n], "page", {Position = UDim2.new(0, 10, 0, PAGE_Y)})
                end)
            end
        end
    end
    highlightBar(name)
    if name == "Tricks" and buildTrickList then buildTrickList() end
end
for key, b in pairs(barBtns) do
    b.MouseButton1Click:Connect(function() showTab(key) end)
end
end -- tab bar


-- which equipped pet the Tricks / Wear / Color / Paint tabs act on (when two are out)
local targetBtn = mk("TextButton", {
    Size = UDim2.new(0, 108, 0, 24), Position = UDim2.new(1, -270, 0, 12), Text = "No pet",
    Font = FONT, TextSize = 12, TextColor3 = C.text, BackgroundColor3 = C.btnOff, BorderSizePixel = 0,
}, main)
round(targetBtn, 12)
targetBtn.Visible = false

local function refreshTarget()
    local n = #equippedList
    if n == 0 or not equippedPet then
        targetBtn.Text = "No pet"
        return
    end
    local idx = 1
    for i, p in ipairs(equippedList) do
        if p.unique == equippedPet.unique then idx = i end
    end
    targetBtn.Text = "Pet " .. idx .. "/" .. n .. " (tap)"
end

targetBtn.MouseButton1Click:Connect(function()
    local n = #equippedList
    if n < 2 then return end
    local idx = 1
    for i, p in ipairs(equippedList) do
        if equippedPet and p.unique == equippedPet.unique then idx = i end
    end
    equippedPet = equippedList[(idx % n) + 1]
    refreshTarget()
    local pet = activePets[equippedPet.unique]
    if pet and pet.model then
        pcall(function()
            local h = Instance.new("Highlight")
            h.FillTransparency = 1
            h.OutlineColor = Color3.fromRGB(255, 120, 180)
            h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
            h.Adornee = pet.model
            h.Parent = pet.model
            task.delay(1.2, function() h:Destroy() end)
        end)
    end
    if pages["Tricks"].Visible and buildTrickList then buildTrickList() end
end)
-- one dispatcher for "the equipped pet changed": every feature adds its handler to the list, they run in the order they were added
Compat.equipHandlers = {}
Compat.onEquipChanged = function(...)
    for _, h in ipairs(Compat.equipHandlers) do pcall(h, ...) end
end
table.insert(Compat.equipHandlers, function()
    refreshTarget()
    if pages["Tricks"].Visible and buildTrickList then task.defer(buildTrickList) end
end)

-- ============ 4. TABS - Pets Tab ============
local petPage = pages["Pets"]
local petBox = mk("TextBox", {
    Size = UDim2.new(1, 0, 0, 28), Position = UDim2.new(0, 0, 0, 2), BackgroundColor3 = C.input,
    TextColor3 = C.text, PlaceholderText = "Pet name",
    PlaceholderColor3 = C.soft, Text = "", Font = FONT, TextSize = 14,
    ClearTextOnFocus = false, BorderSizePixel = 0,
}, petPage)
round(petBox, 10)
outline(petBox, C.border, 1.5)


local ageMapping = {
    Newborn = 1, Junior = 2, PreTeen = 3, Teen = 4,
    PostTeen = 5, ["Full Grown"] = 6, Luminous = 6, Reborn = 1,
}
local ageNames = {"Newborn", "Junior", "PreTeen", "Teen", "PostTeen", "Full Grown", "Luminous", "Reborn"}
local selectedAge = "Full Grown"

local activeFlags = {
    M = Compat.Saved.flags.M == true, N = Compat.Saved.flags.N == true,
    R = Compat.Saved.flags.R == true, F = Compat.Saved.flags.F == true, E = false,
}
if activeFlags.M and activeFlags.N then activeFlags.N = false end
local flagBtns = {}
local flagRow = mk("Frame", {Size = UDim2.new(1, 0, 0, 28), Position = UDim2.new(0, 0, 0, 38), BackgroundTransparency = 1}, petPage)
mk("UIGridLayout", {CellSize = UDim2.new(0.25, -5, 0, 28), CellPadding = UDim2.new(0, 6, 0, 0), SortOrder = Enum.SortOrder.LayoutOrder}, flagRow)
local function refreshFlagButtons()
    for letter, b in pairs(flagBtns) do setOn(b, activeFlags[letter]) end
end
for i, f in ipairs({{"M", "Mega"}, {"N", "Neon"}, {"R", "Ride"}, {"F", "Fly"}}) do
    local letter = f[1]
    local b = mk("TextButton", {
        LayoutOrder = i, Text = f[2], Font = FONT, TextSize = 12,
        TextColor3 = C.text, BackgroundColor3 = C.btnOff, BorderSizePixel = 0,
    }, flagRow)
    round(b, 10)
    flagBtns[letter] = b
    b.MouseButton1Click:Connect(function()
        -- Mega and Neon exclude each other: tapping one switches the other off (before, the tap was ignored and the pet came out Mega)
        if letter == "M" and not activeFlags.M then activeFlags.N = false end
        if letter == "N" and not activeFlags.N then activeFlags.M = false end
        activeFlags[letter] = not activeFlags[letter]
        Compat.Saved.flags = {M = activeFlags.M, N = activeFlags.N, R = activeFlags.R, F = activeFlags.F, E = activeFlags.E}
        Compat.saveData()
        refreshFlagButtons()
    end)
end
refreshFlagButtons()

local spawnBtn = mk("TextButton", {
    Size = UDim2.new(1, 0, 0, 38), Position = UDim2.new(0, 0, 0, 76), Text = "Spawn Pet",
    Font = FONT, TextSize = 17, TextColor3 = C.white, BackgroundColor3 = C.spawn, BorderSizePixel = 0,
}, petPage)
round(spawnBtn, 12)



local deleteBtn = mk("TextButton", {
    Size = UDim2.new(1, 0, 0, 28), Position = UDim2.new(0, 0, 0, 122), Text = "Delete spawned",
    Font = FONT, TextSize = 12, TextColor3 = C.white, BackgroundColor3 = C.del, BorderSizePixel = 0,
}, petPage)
round(deleteBtn, 12)

local statusLabel = mk("TextLabel", {
    Size = UDim2.new(1, 0, 0, 24), Position = UDim2.new(0, 0, 0, 156), BackgroundTransparency = 1,
    Text = "",
    Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = C.soft, TextWrapped = true,
    TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
}, petPage)
local function setStatus(t) statusLabel.Text = t end
-- QUIET STATUS: the "Spawned Tilcayo" kind of lines are not shown any more (you can see what happened). A label made quiet is
-- hidden; only when its text reports a PROBLEM it pops up as a short notification instead.
do
    local PROBLEM = { "not ", "n't", "could", "error", "fail", "first", "missing", "no ", "unknown", "nothing", "too ", "wait" }
    Compat.quietLabel = function(lbl)
        if not lbl then return end
        lbl.Visible = false
        lbl:GetPropertyChangedSignal("Visible"):Connect(function() if lbl.Visible then lbl.Visible = false end end)
        lbl:GetPropertyChangedSignal("Text"):Connect(function()
            local t = lbl.Text
            if t == "" then return end
            local low = t:lower()
            for _, w in ipairs(PROBLEM) do
                if low:find(w, 1, true) then
                    pcall(function() game:GetService("StarterGui"):SetCore("SendNotification", { Title = "Pet Studio", Text = t:sub(1, 120), Duration = 4 }) end)
                    return
                end
            end
        end)
    end
    Compat.quietLabel(statusLabel)
    -- EMPTY LISTS: a list with nothing in it shows one soft line ("No favorites yet ...") instead of a big blank box
    Compat.emptyHint = function(scroll, text)
        if not scroll then return end
        local lbl = mk("TextLabel", {
            Size = UDim2.new(1, -12, 0, 30), Position = UDim2.new(0, 6, 0, 4), BackgroundTransparency = 1, Text = text,
            Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = C.soft, TextWrapped = true, ZIndex = (scroll.ZIndex or 1) + 1,
            TextXAlignment = Enum.TextXAlignment.Center, TextYAlignment = Enum.TextYAlignment.Top,
        }, scroll.Parent)
        local function upd()
            local n = 0
            for _, ch in ipairs(scroll:GetChildren()) do
                if ch:IsA("GuiObject") and ch.Visible then n = n + 1 end
            end
            lbl.Position = UDim2.new(scroll.Position.X.Scale, scroll.Position.X.Offset + 6, scroll.Position.Y.Scale, scroll.Position.Y.Offset + 8)
            lbl.Size = UDim2.new(scroll.Size.X.Scale, scroll.Size.X.Offset - 12, 0, 30)
            lbl.Visible = n == 0 and scroll.Visible
            scroll.BackgroundTransparency = (n == 0) and 0.6 or 0
        end
        scroll.ChildAdded:Connect(function() task.defer(upd) end)
        scroll.ChildRemoved:Connect(function() task.defer(upd) end)
        scroll:GetPropertyChangedSignal("Visible"):Connect(upd)
        task.defer(upd)
    end
end


spawnBtn.MouseButton1Click:Connect(function()
    local name = petBox.Text
    if name == "" then setStatus("Type a pet name first.") return end
    local petId = GetPetByName(name)
    local isCustom = false
    -- a name-only pet created before is found by name here, so makeCustomPet never ran again and the rarity stayed on the first one: refresh it now
    if petId and tostring(petId):sub(1, 10) == "ps_custom_" then
        isCustom = true
        pcall(function() InventoryDB.pets[petId].rarity = "common" end)
    end
    if not petId then
        petId = Compat.makeCustomPet and Compat.makeCustomPet(name)
        isCustom = petId ~= nil and petId ~= false
    end
    if not petId then setStatus("Pet not found: " .. name) return end
    local item = createItem(petId, "pets", {
        pet_trick_level = 5,
        mega_neon = activeFlags.M,
        neon = activeFlags.N,
        rideable = activeFlags.R,
        flyable = activeFlags.F,
        age = ageMapping[selectedAge] or 6,
        ailments_completed = 0,
        rp_name = "",
        friendship_level = activeFlags.M and math.random(1, 5) or 1,
    })
    if item and isCustom then
        setStatus("Created '" .. name .. "' (name only, no model). Look for it in Backpack > Pets.")
        spawnBtn.Text = "Done!"
        task.wait(0.6)
        spawnBtn.Text = "Spawn Pet"
        return
    end
    if item then
        if activeFlags.E then pcall(equip, item) end
        setStatus(activeFlags.E and ("Spawned and equipped " .. name) or ("Spawned " .. name))
        spawnBtn.Text = "Done!"
        task.wait(0.6)
        spawnBtn.Text = "Spawn Pet"
    else
        setStatus("Could not spawn " .. name .. " (item data missing).")
    end
end)

xpcall(function()
    -- name frame: pastel red if the pet does not exist, pastel green if it does
    local stroke = petBox:FindFirstChildOfClass("UIStroke")
    local nameSet, allNames = nil, {}
    local function known(txt)
        if not nameSet then
            nameSet = {}
            for _, info in pairs(InventoryDB.pets) do
                if type(info) == "table" and type(info.name) == "string" and not nameSet[info.name:lower()] then
                    nameSet[info.name:lower()] = info.name
                    table.insert(allNames, info.name)
                end
            end
            table.sort(allNames)
        end
        return nameSet[txt:lower()]
    end
    local function refreshName()
        local txt = petBox.Text:gsub("^%s+", ""):gsub("%s+$", "")
        local col, bg = C.border, C.input
        if txt ~= "" then
            if known(txt) then
                col = Color3.fromRGB(170, 235, 190); bg = C.input:Lerp(col, 0.25)
            else
                col = Color3.fromRGB(255, 165, 170); bg = C.input:Lerp(col, 0.25)
            end
        end
        if stroke then stroke.Color = col; stroke.Thickness = 2.5 end
        petBox.BackgroundColor3 = bg
    end
    -- suggestions while typing
    local sugg = mk("Frame", {
        Size = UDim2.new(1, -44, 0, 0), Position = UDim2.new(0, 0, 0, 36), BackgroundColor3 = C.input,
        BorderSizePixel = 0, ZIndex = 30, Visible = false, ClipsDescendants = true,
    }, petPage)
    round(sugg, 10)
    outline(sugg, C.border, 1.5)
    mk("UIListLayout", {SortOrder = Enum.SortOrder.LayoutOrder}, sugg)
    local function updateSugg()
        for _, ch in ipairs(sugg:GetChildren()) do
            if ch:IsA("TextButton") then ch:Destroy() end
        end
        local txt = petBox.Text:gsub("^%s+", ""):gsub("%s+$", ""):lower()
        if txt == "" or known(txt) then sugg.Visible = false return end
        local n = 0
        for pass = 1, 2 do
            for _, nm in ipairs(allNames) do
                if n < 5 then
                    local l = nm:lower()
                    local isPrefix = l:sub(1, #txt) == txt
                    local hit = (pass == 1 and isPrefix) or (pass == 2 and not isPrefix and l:find(txt, 1, true) ~= nil)
                    if hit then
                        n = n + 1
                        local b = mk("TextButton", {
                            Size = UDim2.new(1, 0, 0, 26), Text = "  " .. nm, Font = FONT, TextSize = 13,
                            TextColor3 = C.text, BackgroundColor3 = C.input, BorderSizePixel = 0,
                            TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 31, LayoutOrder = n,
                        }, sugg)
                        b.MouseButton1Click:Connect(function()
                            petBox.Text = nm
                            sugg.Visible = false
                        end)
                    end
                end
            end
        end
        sugg.Size = UDim2.new(1, -44, 0, n * 26)
        sugg.Visible = n > 0
    end
    Compat.afterTheme = Compat.afterTheme or {}
    table.insert(Compat.afterTheme, refreshName)
    petBox:GetPropertyChangedSignal("Text"):Connect(function()
        refreshName()
        updateSugg()
    end)

    -- spawn (and optionally equip) a pet by name using the current age / flags
    Compat.spawnPet = function(name, equipIt)
        local petId = GetPetByName(name)
        if not petId then return nil end
        local item = createItem(petId, "pets", {
            pet_trick_level = 5, mega_neon = activeFlags.M, neon = activeFlags.N,
            rideable = activeFlags.R, flyable = activeFlags.F, age = ageMapping[selectedAge] or 6,
            ailments_completed = 0, rp_name = "", friendship_level = activeFlags.M and math.random(1, 5) or 1,
        })
        if item and equipIt then pcall(equip, item) end
        return item
    end

    -- Enter in the name box spawns (and equips) the pet; if the name is incomplete the first suggestion is used
    Compat.conns = Compat.conns or {}
    petBox.FocusLost:Connect(function(enter)
        if not enter then return end
        local txt = petBox.Text:gsub("^%s+", ""):gsub("%s+$", "")
        local canon = known(txt)
        if not canon and sugg.Visible then
            local first = sugg:FindFirstChildWhichIsA("TextButton")
            if first then canon = first.Text:gsub("^%s+", "") end
        end
        if not canon then if txt ~= "" then setStatus("Pet not found: " .. txt) end return end
        petBox.Text = canon
        local item = Compat.spawnPet(canon, activeFlags.E)
        setStatus(item and (activeFlags.E and ("Spawned and equipped " .. canon) or ("Spawned " .. canon)) or ("Could not spawn " .. canon))
    end)

end, function(e) __dbg("[Spawner] Pets extras error: " .. tostring(e)) end)

-- delete all spawned pets (asks for a second tap to confirm)
local deleteArmed = false
deleteBtn.MouseButton1Click:Connect(function()
    if not deleteArmed then
        deleteArmed = true
        deleteBtn.Text = "Tap again to confirm"
        task.delay(3, function()
            if deleteArmed then
                deleteArmed = false
                deleteBtn.Text = "Delete spawned"
            end
        end)
        return
    end
    deleteArmed = false
    deleteBtn.Text = "Delete spawned"
    local n, w = deleteAllSpawnedPets()
    if Compat.cleanRestore then pcall(Compat.cleanRestore) end
    if buildTrickList then buildTrickList() end
    setStatus("Deleted " .. n .. " spawned pets and " .. (w or 0) .. " pet wear items. Your real items were not touched.")
end)

-- ============ 4. TABS - Tricks Tab ============
local trickPage = pages["Tricks"]
local stopBtn = mk("TextButton", {
    Size = UDim2.new(0.6, -4, 0, 28), Position = UDim2.new(0, 0, 0, 0), Text = "Stop Trick",
    Font = FONT, TextSize = 13, TextColor3 = C.peachText, BackgroundColor3 = C.peach, BorderSizePixel = 0,
}, trickPage)
round(stopBtn, 10)
stopBtn.MouseButton1Click:Connect(function() stopCurrentTrick() end)
local refreshBtn = mk("TextButton", {
    Size = UDim2.new(0.4, -4, 0, 28), Position = UDim2.new(0.6, 0, 0, 0), Text = "Refresh",
    Font = FONT, TextSize = 13, TextColor3 = C.text, BackgroundColor3 = C.btnOff, BorderSizePixel = 0,
}, trickPage)
round(refreshBtn, 10)

local trickScroll = mk("ScrollingFrame", {
    Size = UDim2.new(1, 0, 1, -36), Position = UDim2.new(0, 0, 0, 36), BackgroundColor3 = C.list,
    BorderSizePixel = 0, ScrollBarThickness = 4, ScrollBarImageColor3 = C.border,
    CanvasSize = UDim2.new(0, 0, 0, 0), AutomaticCanvasSize = Enum.AutomaticSize.Y,
}, trickPage)
round(trickScroll, 12)
mk("UIListLayout", {SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4)}, trickScroll)
mk("UIPadding", {PaddingTop = UDim.new(0, 4), PaddingLeft = UDim.new(0, 4), PaddingRight = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4)}, trickScroll)

-- pet selector: one button per equipped pet, so tricks of pet 1 can be picked even when pet 2 was equipped last
local petSelRow = mk("Frame", {
    Size = UDim2.new(1, 0, 0, 28), Position = UDim2.new(0, 0, 0, 34), BackgroundTransparency = 1,
}, trickPage)
mk("UIListLayout", {FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder}, petSelRow)
local function petLabelOf(p, idx)
    local nm
    pcall(function()
        local pet = activePets[p.unique]
        nm = pet and pet.model and pet.model.Name
        if not nm and p.id and KindDB[p.id] then nm = KindDB[p.id].name end
    end)
    nm = tostring(nm or p.id or "Pet")
    if #nm > 14 then nm = nm:sub(1, 13) .. "…" end
    return idx .. ": " .. nm
end
local function refreshPetSelector()
    for _, c in ipairs(petSelRow:GetChildren()) do if c:IsA("TextButton") then c:Destroy() end end
    local n = #equippedList
    petSelRow.Visible = n >= 2
    trickScroll.Position = UDim2.new(0, 0, 0, n >= 2 and 66 or 36)
    trickScroll.Size = UDim2.new(1, 0, 1, n >= 2 and -66 or -36)
    for i, p in ipairs(equippedList) do
        local sel = equippedPet and equippedPet.unique == p.unique
        local b = mk("TextButton", {
            Size = UDim2.new(1 / math.max(n, 1), -4, 1, 0), Text = petLabelOf(p, i), Font = FONT, TextSize = 13,
            TextColor3 = sel and C.mintText or C.text, BackgroundColor3 = sel and C.mint or C.btnOff, BorderSizePixel = 0, LayoutOrder = i,
        }, petSelRow)
        round(b, 10)
        b.MouseButton1Click:Connect(function()
            equippedPet = p
            if refreshTarget then pcall(refreshTarget) end
            local pet = activePets[p.unique]
            if pet and pet.model then
                pcall(function()
                    local h = Instance.new("Highlight")
                    h.FillTransparency = 1
                    h.OutlineColor = Color3.fromRGB(255, 120, 180)
                    h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                    h.Adornee = pet.model
                    h.Parent = pet.model
                    task.delay(1.2, function() h:Destroy() end)
                end)
            end
            if buildTrickList then buildTrickList() end
        end)
    end
end

local noTrickLabel = mk("TextLabel", {
    Size = UDim2.new(1, 0, 0, 40), BackgroundTransparency = 1, Text = "No pet equipped",
    Font = FONT, TextSize = 13, TextColor3 = C.soft, LayoutOrder = 1,
}, trickScroll)

local function notify(title, text)
    pcall(function()
        game:GetService("StarterGui"):SetCore("SendNotification", {Title = title, Text = text, Duration = 3})
    end)
end

local function makeTrickButton(trickName, animName, petName)
    local btn = mk("TextButton", {
        Size = UDim2.new(1, 0, 0, 30), Text = "  " .. trickName, Font = FONT, TextSize = 14,
        TextColor3 = C.text, BackgroundColor3 = C.item,
        BorderSizePixel = 0, TextXAlignment = Enum.TextXAlignment.Left,
    }, trickScroll)
    round(btn, 10)
    btn.MouseButton1Click:Connect(function()
        if doTrick(animName) then
            notify(trickName, petName .. " performs: " .. trickName)
        else
            notify("Error", "Could not play trick. Make sure the pet is equipped.")
        end
    end)
end

buildTrickList = function()
    pcall(refreshPetSelector)
    for _, child in ipairs(trickScroll:GetChildren()) do
        if child:IsA("TextButton") then child:Destroy() end
    end
    local ok, entity = pcall(getTargetEntity)
    if not ok or not entity then
        noTrickLabel.Text = "No pet equipped"
        noTrickLabel.Visible = true
        return
    end
    local entry = entity.base and entity.base.entry
    local tricks = entry and entry.tricks
    if not tricks or #tricks == 0 then
        noTrickLabel.Text = "No tricks"
        noTrickLabel.Visible = true
        return
    end
    noTrickLabel.Visible = false
    local petName = entry.name or "Pet"
    for _, trick in ipairs(tricks) do
        local trickName, animName = trick[1], trick[2]
        if AnimationManager.animations[animName] then
            makeTrickButton(trickName, animName, petName)
        else
            warn("[Tricks] Animation not found for: " .. tostring(animName))
        end
    end
end

refreshBtn.MouseButton1Click:Connect(function() buildTrickList() end)
-- TRICKS as actions (bind keys in the Keys tab): Sit, Joyful, Beg, Jump, Trick 1, Trick 2 on the pet the Tricks tab acts on (same
-- doTrick as its buttons). Found by name in the pet's own trick list; Trick 1 / 2 fall back to the 5th / 6th trick of its list.
do
    local LIST = { { "trick_sit", "Sit", { "sit" } }, { "trick_joyful", "Joyful", { "joyful" } }, { "trick_beg", "Beg", { "beg" } },
        { "trick_jump", "Jump", { "jump" } }, { "trick_1", "Trick 1", { "trick 1", 5 } }, { "trick_2", "Trick 2", { "trick 2", 6 } } }
    local function findTrick(want)
        local okE, entity = pcall(getTargetEntity)
        local entry = okE and entity and entity.base and entity.base.entry
        local tricks = entry and entry.tricks
        if type(tricks) ~= "table" then return nil end
        for _, t in ipairs(tricks) do
            if type(t) == "table" and tostring(t[1]):lower() == want[1] then return t[1], t[2], entry.name end
        end
        local idx = want[2]
        if idx and type(tricks[idx]) == "table" then return tricks[idx][1], tricks[idx][2], entry.name end
        return nil
    end
    for _, d in ipairs(LIST) do
        Compat.addAction({ id = d[1], name = "Trick: " .. d[2], cat = "Tricks", kind = "button", run = function()
            local _, animName = findTrick(d[3])
            if not animName then notify("Tricks", "This pet has no \"" .. d[3][1] .. "\" trick (or no pet out)") return end
            if not doTrick(animName) then notify("Error", "Could not play trick. Make sure the pet is equipped.") end
        end })
    end
end

-- a transforming pet (Cryptid) gets the tricks of its CURRENT form when it transforms: the buttons must follow, otherwise a trick of
-- the old form (goat) is played on the new form (coyote) and nothing happens
task.spawn(function()
    local lastSig = nil
    while Compat.alive() do
        task.wait(0.4)
        pcall(function()
            local okE, entity = pcall(getTargetEntity)
            local entry = okE and entity and entity.base and entity.base.entry
            local sig = ""
            if entry and entry.tricks then
                for _, tr in ipairs(entry.tricks) do sig = sig .. tostring(tr[2]) .. ";" end
            end
            if lastSig ~= nil and sig ~= lastSig then
                -- (no longer stops running tricks: each pet keeps its own)
                if pages["Tricks"].Visible then buildTrickList() end
            end
            lastSig = sig
        end)
    end
end)
pcall(function()
    Compat.track(PetEntityManager.get_local_owned_pet_entity_updated_signal():Connect(function()
        if Compat.alive() and pages["Tricks"].Visible then buildTrickList() end
    end))
end)


-- ===== Hold: carry the equipped pet (used when you press the game's own Hold / pick-up option) =====
xpcall(function()
    local RS = game:GetService("RunService")
    local dropBtn = mk("TextButton", {
        Size = UDim2.new(0.28, -4, 0, 28), Position = UDim2.new(0.72, 0, 0, 0), Text = "Put down",
        Font = FONT, TextSize = 13, TextColor3 = C.white, BackgroundColor3 = C.del, BorderSizePixel = 0, Visible = false, ZIndex = 3,
    }, trickPage)
    round(dropBtn, 10)
    local adjToggle = mk("TextButton", {
        Size = UDim2.new(0.28, -4, 0, 22), Position = UDim2.new(0.72, 0, 0, 32), Text = "Adjust",
        Font = FONT, TextSize = 12, TextColor3 = C.text, BackgroundColor3 = C.btnOff, BorderSizePixel = 0, Visible = false, ZIndex = 3,
    }, trickPage)
    round(adjToggle, 8)

    -- adjust panel (shown only while a pet is carried): move / resize the carried pet by eye, values are saved and shown in the Spy
    local HS = Compat.Saved
    if type(HS.holdAdj) ~= "table" then HS.holdAdj = {x = 0, y = 0, z = 0, s = 1} end
    local adj = HS.holdAdj
    adj.x, adj.y, adj.z, adj.s = tonumber(adj.x) or 0, tonumber(adj.y) or 0, tonumber(adj.z) or 0, tonumber(adj.s) or 1
    local adjPanel = mk("Frame", {
        Size = UDim2.new(0, 190, 0, 176), Position = UDim2.new(0, 10, 0.5, -88), BackgroundColor3 = C.bg,
        BorderSizePixel = 0, Visible = false, Active = true, ZIndex = 50,
    }, main.Parent)
    round(adjPanel, 12); outline(adjPanel, C.border, 1.5)
    local adjLabel = mk("TextLabel", {
        Size = UDim2.new(1, -10, 0, 34), Position = UDim2.new(0, 5, 0, 2), BackgroundTransparency = 1, Text = "", Font = Enum.Font.Gotham,
        TextSize = 11, TextColor3 = C.text, TextWrapped = true, ZIndex = 51,
    }, adjPanel)
    local function refreshAdjLabel()
        adjLabel.Text = string.format("Hold adjust  x=%.2f y=%.2f z=%.2f size=%.2f", adj.x, adj.y, adj.z, adj.s)
    end
    refreshAdjLabel()
    local adjDirty = true
    local function adjBtn(text, col, row, fn)
        local b = mk("TextButton", {
            Size = UDim2.new(0.5, -8, 0, 26), Position = UDim2.new(col * 0.5, col == 0 and 5 or 3, 0, 38 + row * 30), Text = text,
            Font = FONT, TextSize = 12, TextColor3 = C.text, BackgroundColor3 = C.btnOff, BorderSizePixel = 0, ZIndex = 51,
        }, adjPanel)
        round(b, 8)
        b.MouseButton1Click:Connect(function()
            fn(); refreshAdjLabel(); adjDirty = true
            Compat.saveData()
        end)
    end
    adjBtn("Up", 0, 0, function() adj.y = adj.y + 0.1 end)
    adjBtn("Down", 1, 0, function() adj.y = adj.y - 0.1 end)
    adjBtn("Left", 0, 1, function() adj.x = adj.x - 0.1 end)
    adjBtn("Right", 1, 1, function() adj.x = adj.x + 0.1 end)
    adjBtn("Forward", 0, 2, function() adj.z = adj.z - 0.1 end)
    adjBtn("Back", 1, 2, function() adj.z = adj.z + 0.1 end)
    adjBtn("Smaller", 0, 3, function() adj.s = math.max(0.1, adj.s - 0.05) end)
    adjBtn("Bigger", 1, 3, function() adj.s = adj.s + 0.05 end)
    adjBtn("Reset", 0, 4, function() adj.x, adj.y, adj.z, adj.s = 0, 0, 0, 1 end)
    Compat.holdAdjust = adj
    adjToggle.MouseButton1Click:Connect(function() adjPanel.Visible = not adjPanel.Visible end)

    local holdActive, holdTrack, holdModel = false, nil, nil
    local holdInfo
    local holdAnch = {}
    local holdFrozen = {}
    local holdPetTrack
    local holdPerfEnt
    local holdRootCF
    local holdHandDelta, holdT0
    local holdCollide = {}
    local entityOf
    local holdRoot, holdRel
    local holdStateEnt
    local holdBaseScale = 1
    local STEP = "SpawnerHold"
    local watchJump
    local stopHold2
    local hold2Active = false
    local holdCollN, hold2CollN = 0, 0
    -- the game's own per-pet carry offsets (KindDB.hold_offset for one pet, hold_double_offset for two; identity when a pet has none).
    -- recorded in the game files: PetHolding.get_hold_offset = (0,0,-1) or side (+-1,0,-1), multiplied by that pet's offset
    local function kindCF(uid, key)
        local cf = CFrame.new()
        pcall(function()
            local kid = uid and activePets[uid] and activePets[uid].data and activePets[uid].data.id
            local v = kid and KindDB[kid] and KindDB[kid][key]
            if typeof(v) == "CFrame" then cf = v end
        end)
        return cf
    end
    local function stopHold(drop)
        if hold2Active and stopHold2 then stopHold2(true) end
        Compat.noTpGraceUntil = os.clock() + 4
        if Compat.dlog and holdActive then Compat.dlog("hold stop drop=" .. tostring(drop) .. " caller=" .. tostring(debug.traceback("", 2)):gsub("\n", " | "):sub(1, 220)) end
        if holdActive then pcall(function() RS:UnbindFromRenderStep(STEP) end) end
        holdActive = false
        if holdTrack then pcall(function() holdTrack:Stop(); holdTrack:Destroy() end); holdTrack = nil end
        for _, pt in ipairs(holdAnch) do pcall(function() pt.Anchored = false end) end
        holdAnch = {}
        for tr in pairs(holdFrozen) do pcall(function() tr:AdjustSpeed(1) end) end
        holdFrozen = {}
        if holdPetTrack then pcall(function() holdPetTrack:Stop(); holdPetTrack:Destroy() end); holdPetTrack = nil end
        holdRootCF = nil
        holdHandDelta = nil
        do -- recorded: a pet put down inside your body with collisions on got shoved 15+ studs. Keep it ghost for 1.5 s, still, then restore.
            local snap = holdCollide
            holdCollide = {}
            for pt in pairs(snap) do pcall(function() pt.AssemblyLinearVelocity = Vector3.zero; pt.AssemblyAngularVelocity = Vector3.zero end) end
            task.delay(1.5, function()
                for pt, was in pairs(snap) do pcall(function() pt.AssemblyLinearVelocity = Vector3.zero; pt.CanCollide = was end) end
            end)
        end
        if holdPerfEnt then
            pcall(function()
                local PEH = require(game.ReplicatedStorage:WaitForChild("Fsys")).load("PetEntityHelper")
                PEH.cancel_performance(holdPerfEnt, "ModifiersProvider")
            end)
            holdPerfEnt = nil
        end
        local m = holdModel
        holdModel = nil
        if m and Compat.releaseWrapperHold then pcall(Compat.releaseWrapperHold, m) end
        if m and m.Parent then
            pcall(function() m:ScaleTo(1) end)
            -- no teleport on drop: the pet stays where it is and the game's own follow logic runs after you from there
        end
        if m then
            local t0w = os.clock()
            local token = {}
            watchJump = token
            task.spawn(function()
                local last = nil
                while watchJump == token and os.clock() - t0w < 25 and m.Parent do
                    local okp, pos = pcall(function() return m:GetPivot().Position end)
                    if okp then
                        if last and (pos - last).Magnitude > 8 and Compat.dlog then
                            Compat.dlog(string.format("pet JUMP %.1f studs at +%.1fs after drop (from %.0f,%.0f,%.0f to %.0f,%.0f,%.0f)", (pos - last).Magnitude, os.clock() - t0w, last.X, last.Y, last.Z, pos.X, pos.Y, pos.Z))
                        end
                        last = pos
                    end
                    task.wait(0.1)
                end
            end)
        end
        dropBtn.Visible = false
        adjToggle.Visible = false
        refreshBtn.Visible = true
        adjPanel.Visible = false
        pcall(function() Compat.setHeldState(nil, false) end)
    end
    local function startHold(uid)
        local pet = (uid and activePets[uid]) or (equippedPet and activePets[equippedPet.unique])
        local model = pet and pet.model
        if not (model and model.Parent) then return false end
        local char = LocalPlayer.Character
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        if not hrp then return false end
        if holdActive then stopHold(false) end
        -- holding the OTHER pet must not end the ride / flight: only put the rider down if the held pet is the one being ridden
        if mountedPet and activePets[mountedPet] and activePets[mountedPet].model == model then pcall(unmount) end
        holdModel = model
        holdBaseScale = 1
        pcall(function() holdBaseScale = model:GetScale() end)
        adjDirty = true
        adjPanel.Visible = false
        -- the pet is a physics object that pulls itself back to its own spot every frame (that was the glitch): pin it while it is carried
        holdRoot, holdRel = nil, nil
        -- only the root part is pinned: anchored parts ignore animations, so the rest stays free and follows its joints
        holdAnch = {}
        do
            local asPart1, rootPart = {}, nil
            for _, d in ipairs(model:GetDescendants()) do
                if d:IsA("JointInstance") and d.Part1 then asPart1[d.Part1] = true end
            end
            rootPart = model.PrimaryPart
            if not (rootPart and rootPart:IsA("BasePart")) then
                local best = -1
                for _, d in ipairs(model:GetDescendants()) do
                    if d:IsA("BasePart") and not asPart1[d] then
                        local vol = d.Size.X * d.Size.Y * d.Size.Z
                        if vol > best then best, rootPart = vol, d end
                    end
                end
            end
            if rootPart then
                holdRoot = rootPart
                pcall(function() holdRel = model:GetPivot():ToObjectSpace(rootPart.CFrame) end)
                if not rootPart.Anchored then
                    holdAnch[#holdAnch + 1] = rootPart
                    pcall(function() rootPart.Anchored = true end)
                end
            end
        end
        holdInfo = { uid = tostring(uid), t = os.clock(), tried = {}, anim = nil, scaleOk = false }
        holdHandDelta, holdT0 = nil, os.clock()
        holdCollide = {}
        for _, d in ipairs(model:GetDescendants()) do
            if d:IsA("BasePart") and d.CanCollide then holdCollide[d] = true; pcall(function() d.CanCollide = false end) end
        end
        -- the game plays a one-frame "being held" pose on the pet (seen in a Spy taken while holding a real pet): play the same
        local posed = false
        -- the game animates every pet itself (PetMovementAnimator): a "ModifiersProviderPerformance" with local_anim_name makes it play that
        -- animation through its own system, the same way the sleep / sit reactions do. This is the real way to change a pet's pose.
        local okPerf, errPerf = pcall(function()
            local kindId = activePets[uid] and activePets[uid].data and activePets[uid].data.id
            local nm = kindId and KindDB[kindId] and KindDB[kindId].anims and KindDB[kindId].anims.hold
            if type(nm) ~= "string" then
                nm = "BabyBeingHeld"
                holdInfo.perfNote = "no pet hold anim -> generic BabyBeingHeld"
            end
            local ent = entityOf(uid, model)
            if not ent then holdInfo.perfNote = "no entity for this pet" return end
            -- transforming pets (Cryptid): each form has its own hold animation, use the one of the form the pet is in right now
            pcall(function()
                local def = kindId and KindDB[kindId]
                local tp = def and def.transforming_pet
                if tp and tp.forms then
                    local form = model:GetAttribute("TransformingPetForm")
                        or (ent.modifier_values_from_performances and ent.modifier_values_from_performances.current_form)
                        or tp.default_form
                    local f = tp.forms[form]
                    if f and f.anims and type(f.anims.hold) == "string" then
                        nm = f.anims.hold
                        holdInfo.perfNote = "transforming pet, form " .. tostring(form)
                    end
                end
            end)
            local L = require(game.ReplicatedStorage:WaitForChild("Fsys")).load
            local PEH = L("PetEntityHelper")
            local MP = L("ModifierPriority")
            -- the game's own API (name is the enum value "ModifiersProvider", not the module name)
            PEH.stage_performance(ent, { name = "ModifiersProvider", options = {
                -- a function is allowed: the game calls it every step. "cframe" makes the game itself pin the pet's root part there
                -- (CFrameSetter), so the game's own walking / follow-the-owner logic no longer fights with the carry position
                modifiers = function()
                    -- real game (recorded on a player carrying two pets): the pet keeps its idle / run animation and the hold pose is only an
                    -- Action overlay on top. So this only pins the position; the pose is played as an overlay track below.
                    local m = {}
                    if holdRootCF then m.cframe = holdRootCF end
                    return m
                end,
                priorities = { cframe = MP.Highest },
            } })
            holdInfo.perfApi = "PetEntityHelper.stage_performance"
            holdPerfEnt = ent
            holdInfo.perfName = nm
            posed = true
        end)
        if not okPerf then holdInfo.perfErr = tostring(errPerf):sub(1, 160) end
        holdInfo.perf = holdPerfEnt ~= nil
        pcall(function()
            for _, an in ipairs(model:GetDescendants()) do
                if an:IsA("Animator") then
                    local anim
                    pcall(function()
                        -- the game stores each pet's "being held" pose as a track name in its pet data (KindDB[kind].anims.hold)
                        local kindId = activePets[uid] and activePets[uid].data and activePets[uid].data.id
                        local nm = (type(holdInfo.perfName) == "string" and holdInfo.perfName) or (kindId and KindDB[kindId] and KindDB[kindId].anims and KindDB[kindId].anims.hold)
                        if type(nm) == "string" then
                            local a = AnimationManager.get_track(nm)
                            if a then anim = a; holdInfo.poseFrom = "KindDB.anims.hold=" .. nm end
                        end
                    end)
                    if not anim then
                        anim = Instance.new("Animation")
                        anim.AnimationId = "rbxassetid://8078889551"
                        holdInfo.poseFrom = "default 8078889551"
                    end
                    holdInfo.poseId = tostring(anim.AnimationId)
                    local tr = an:LoadAnimation(anim)
                    tr.Priority = Enum.AnimationPriority.Action
                    tr.Looped = true
                    holdPetTrack = tr
                    posed = true
                    -- the animation asset may not be downloaded yet (Length 0 = nothing plays): preload it, then play
                    task.spawn(function()
                        pcall(function() game:GetService("ContentProvider"):PreloadAsync({anim}) end)
                        local t0 = os.clock()
                        while tr.Length == 0 and os.clock() - t0 < 4 and holdPetTrack == tr do task.wait(0.1) end
                        if holdPetTrack == tr then
                            if tr.Length == 0 then
                                -- no frames (e.g. Poodle): the real game then shows only the idle / run underneath, so play nothing extra
                                pcall(function() tr:Destroy() end)
                                holdPetTrack = nil
                            else
                                pcall(function() tr:Play() end)
                                if holdInfo then holdInfo.poseLen = tr.Length end
                            end
                        end
                    end)
                    break
                end
            end
        end)
        holdInfo.posed = posed
        if not posed then
            -- fallback: fit the pet between the shoulders (never bigger than about 2.2 studs on its longest side)
            pcall(function()
                local _, sz = model:GetBoundingBox()
                local ext = math.max(sz.X, sz.Y, sz.Z)
                holdInfo.extent = ext
                if ext > 2.2 then
                    model:ScaleTo(model:GetScale() * (2.2 / ext))
                    holdInfo.scaleOk = true
                end
            end)
        end
        pcall(function()
            local hum = char:FindFirstChildOfClass("Humanoid")
            local animator = hum and hum:FindFirstChildOfClass("Animator")
            if not animator then holdInfo.noAnimator = true return end
            -- riding another pet: its ride/fly pose must stay, so the player's carry animation is not played on top of it
            if mountedPet then holdInfo.anim = "skipped (mounted)" return end
            -- the animation the game itself plays on you while a real pet is held (seen in a Spy taken while holding)
            local anim = Instance.new("Animation")
            anim.AnimationId = "rbxassetid://822087460"
            local track = animator:LoadAnimation(anim)
            track.Priority = Enum.AnimationPriority.Action
            track.Looped = true
            track:Play()
            holdTrack = track
            holdInfo.anim = "822087460"
        end)
        if Compat.dlog then Compat.dlog("hold start uid=" .. tostring(uid) .. " model=" .. model.Name .. " anim=" .. tostring(holdInfo.anim) .. " scale=" .. tostring(holdInfo.scaleOk)) end
        task.spawn(function()
            pcall(function()
                task.wait(1.5)
                if not (holdActive and holdModel == model) then return end
                local kindId = pet.data and pet.data.id
                local nm = kindId and KindDB[kindId] and KindDB[kindId].anims and KindDB[kindId].anims.hold
                local a = type(nm) == "string" and AnimationManager.get_track(nm)
                if not (a and a.AnimationId) then return end
                for _, an in ipairs(model:GetDescendants()) do
                    if an:IsA("Animator") then
                        for _, tr in ipairs(an:GetPlayingAnimationTracks()) do
                            if tr.Animation and tr.Animation.AnimationId == a.AnimationId and tr.Length == 0 then
                                Compat.emptyAnim = Compat.emptyAnim or {}
                                Compat.emptyAnim[nm] = true
                            end
                        end
                    end
                end
            end)
        end)
        holdActive = true
        RS:BindToRenderStep(STEP, Enum.RenderPriority.Last.Value + 3, function()
            local c = LocalPlayer.Character
            local root = c and c:FindFirstChild("HumanoidRootPart")
            if not (root and holdModel and holdModel.Parent) then
                stopHold(false)
                return
            end
            -- the game / the pet's animation can switch collisions back on: a carried pet that collides with you launches you into the air
            holdCollN = holdCollN + 1
            if holdCollN % 6 == 0 then
                -- FASE 1: cached part list instead of GetDescendants() every 6 frames (same parts, same check)
                for _, d in ipairs(Compat.partsOf(holdModel)) do
                    if d.CanCollide then holdCollide[d] = true; d.CanCollide = false end
                end
            end
            if adjDirty and holdModel then
                adjDirty = false
                pcall(function() holdModel:ScaleTo(holdBaseScale * adj.s) end)
            end
            local target = root.CFrame * CFrame.new(-0.05 + adj.x, 0.12 + adj.y, -0.99 + adj.z)
            -- recording of a real held pet: the game joins the pet to your UpperTorso with a rigid constraint ("StateConnection"), so the pet
            -- moves, leans and bobs exactly like your torso. Do the same: stay at a fixed offset from the UpperTorso.
            pcall(function()
                local tor = c:FindFirstChild("UpperTorso") or c:FindFirstChild("Torso")
                if tor then
                    if not holdHandDelta and os.clock() - holdT0 > 0.8 then
                        -- the real rest position (measured on a real pet standing still) expressed in torso space
                        holdHandDelta = tor.CFrame:ToObjectSpace(root.CFrame * CFrame.new(-0.05, 0.12, -0.99))
                    end
                    if holdHandDelta then
                        target = tor.CFrame * holdHandDelta * CFrame.new(adj.x + (hold2Active and -0.6 or 0), adj.y, adj.z)
                        if hold2Active and holdRel then
                            -- recorded on a real player carrying two pets: first pet's root sits exactly at (+1, 0, -1) of the torso, no rotation
                            target = tor.CFrame * CFrame.new(1, 0, -1) * kindCF(holdInfo and holdInfo.uid, "hold_double_offset") * (CFrame.new(holdRel.Position * adj.s) * holdRel.Rotation):Inverse()
                        elseif holdRel then
                            -- one pet: (0, 0, -1) of the torso times the pet's own hold_offset (plus your menu adjustments)
                            target = tor.CFrame * CFrame.new(adj.x, adj.y, -1 + adj.z) * kindCF(holdInfo and holdInfo.uid, "hold_offset") * (CFrame.new(holdRel.Position * adj.s) * holdRel.Rotation):Inverse()
                        end
                    end
                end
            end)
            holdModel:PivotTo(target)
            -- the pet's own animation can drag the model's pivot around: keep its root part exactly where the real hold puts it
            if holdRoot and holdRel and holdRoot.Parent then
                holdRootCF = target * (CFrame.new(holdRel.Position * adj.s) * holdRel.Rotation)
                holdRoot.CFrame = holdRootCF
            end
        end)
        refreshBtn.Visible = false
        dropBtn.Visible = true
        adjToggle.Visible = true
        return true
    end
    -- ===== second carried pet (the real game lets you carry two: HoldingBaby state with baby + baby2, each pet plays its own "double_hold"
    -- animation, you play HoldingTwoBabies) =====
    local hold2Model, hold2Root, hold2Rel, hold2RootCF, hold2PerfEnt, hold2UID, hold2PetTrack
    local hold2Anch, hold2Collide = {}, {}
    local STEP2 = "SpawnerHold2"
    local function doubleNameFor(uid, model)
        local kindId = activePets[uid] and activePets[uid].data and activePets[uid].data.id
        local def = kindId and KindDB[kindId]
        local nm = def and def.anims and def.anims.double_hold
        pcall(function()
            local tp = def and def.transforming_pet
            if tp and tp.forms then
                local form = model:GetAttribute("TransformingPetForm") or tp.default_form
                local f = tp.forms[form]
                if f and f.anims and type(f.anims.double_hold) == "string" then nm = f.anims.double_hold end
            end
        end)
        if type(nm) == "string" then return nm end
        return nil
    end
    -- ===== apply the pets' real "being held" pose directly =====
    -- recorded side by side (a real player carrying the same two pets vs Pet Studio): the real pets are posed (Poodle RootJoint pitched 72 deg,
    -- Neck -60, feet -66 ...) while Pet Studio's pets stayed in their idle pose, because their hold animation track never really played.
    -- So read the pose from the animation's keyframes and write it onto the pet's joints every frame, after the game's animator (Heartbeat).
    local KFSP_ = game:GetService("KeyframeSequenceProvider")
    local poseCache = {}
    local function getPoseMap(name)
        local c = poseCache[name]
        if c ~= nil then return c or nil end
        poseCache[name] = false
        task.spawn(function()
            pcall(function()
                local a = AnimationManager.get_track(name)
                local id = a and a.AnimationId
                if not id then return end
                local ks = KFSP_:GetKeyframeSequenceAsync(id)
                if not ks then return end
                local kfs = ks:GetKeyframes()
                table.sort(kfs, function(x, y) return x.Time < y.Time end)
                local kf = kfs[1]
                if not kf then return end
                local map = {}
                local function rec(p)
                    for _, ch in ipairs(p:GetChildren()) do
                        if ch:IsA("Pose") then
                            if ch.Weight > 0 then map[ch.Name] = ch.CFrame end
                            rec(ch)
                        end
                    end
                end
                rec(kf)
                if next(map) then poseCache[name] = map end
                if Compat.dlog then
                    local n = 0
                    for _ in pairs(map) do n = n + 1 end
                    Compat.dlog("hold pose " .. tostring(name) .. ": " .. n .. " joints from keyframes")
                end
            end)
        end)
        return nil
    end
    local motorCache = setmetatable({}, {__mode = "k"})
    -- REAL game (recorded): the "being held" animation plays on the pet WRAPPER's Humanoid.Animator (Workspace.Pets.<pet>.Humanoid), and the
    -- idle / run tracks on PetModel.AnimationController are all stopped while held. (Poodle's hold track reports Length 0 and still poses it.)
    local wrapTracks = setmetatable({}, {__mode = "k"})
    local function wrapperAnimator(model)
        -- REAL game (ULTRA dump of a player carrying two pets): the hold pose is an Action track on PetModel.AnimationController.Animator,
        -- on top of the pet's idle (Core), which keeps playing (that is why ears etc. still move). Humanoid.Animator has 0 tracks.
        local pm = model:FindFirstChild("PetModel") or model
        local ac = pm:FindFirstChildOfClass("AnimationController")
        local an = ac and ac:FindFirstChildOfClass("Animator")
        if an then return an end
        for _, d in ipairs(model:GetDescendants()) do
            if d:IsA("Animator") then return d end
        end
        local ctrl = Instance.new("AnimationController")
        ctrl.Name = "PS_HoldCtrl"
        ctrl.Parent = model
        return Instance.new("Animator", ctrl)
    end
    local function holdOnWrapper(model, name)
        if not name then return false end
        local e = wrapTracks[model]
        if not (e and e.name == name and e.tr and e.an and e.an.Parent) then
            if e and e.tr then pcall(function() e.tr:Stop(0) e.tr:Destroy() end) end
            e = nil
            local ok = pcall(function()
                local anim = AnimationManager.get_track(name)
                if not anim then return end
                local an = wrapperAnimator(model)
                local tr = an:LoadAnimation(anim)
                tr.Priority = Enum.AnimationPriority.Action
                tr.Looped = true
                tr:Play(0)
                e = {name = name, tr = tr, an = an, t = 0}
                wrapTracks[model] = e
                if Compat.dlog then Compat.dlog("hold on wrapper animator: " .. name .. " len=" .. tostring(tr.Length)) end
            end)
            if not ok or not e then return false end
        end
        if not e.tr.IsPlaying then pcall(function() e.tr:Play(0) end) end
        return true
    end
    local function releaseWrapper(model)
        local e = wrapTracks[model]
        if e and e.tr then pcall(function() e.tr:Stop(0) e.tr:Destroy() end) end
        wrapTracks[model] = nil
    end
    Compat.releaseWrapperHold = releaseWrapper
    -- The hold pose in the real game is a STILL pose (the hold animation tracks report Length 0 / 0.03), so it is stored as plain joint values.
    -- Built-in values recorded from a real player carrying these two pets (Transform of each Motor6D) ...
    local function PC(px, py, pz, rx, ry, rz) return CFrame.new(px, py, pz) * CFrame.fromEulerAnglesYXZ(math.rad(rx), math.rad(ry), math.rad(rz)) end
    local HARD = {
        ["Poodle:double"] = {
            RootJoint = PC(-0.35, 0.49, 0.76, 72, 0, 0), Neck = PC(0, 0, 0, -60, 0, 0), Torso2 = PC(0, 0, 0, 46, 0, 0),
            Tail = PC(0, 0, 0, 26, 0, 0), Tail2 = PC(0, 0, 0, 22, 0, 0), Tail3 = PC(0, 0, 0, 38, 0, 0),
            LeftFrontFoot = PC(0, 0.10, -0.25, -67, 0, 0), RightFrontFoot = PC(0, 0.10, -0.25, -68, 0, 0),
            LeftBackFoot = PC(0, -0.06, -0.61, -66, 0, 0), RightBackFoot = PC(0, -0.06, -0.61, -62, 0, 0),
        },
        ["Nadal:double"] = {
            RootJoint = PC(0, 0.36, 0, 26, -8, -4), Torso2 = PC(0, 0, 0, 0, 0, 0),
            FrontRightFoot = PC(0.07, 0.13, -0.08, -3, -21, 3), FrontLeftFoot = PC(-0.02, 0.12, -0.04, 3, 7, -4),
        },
    }
    -- ... plus a live recorder: whenever a real player carries a pet near you, its joint values are stored here and reused for that pet type.
    local REC = Compat.recordedHold or {}
    Compat.recordedHold = REC
    local function poseKey(model, mode)
        local n = tostring(model.Name)
        for _, k in ipairs({"Poodle", "Nadal"}) do
            if n:find(k, 1, true) then return k .. ":" .. mode end
        end
        return n .. ":" .. mode
    end
    local lastRec = 0
    local function recordRealHolds()
        if os.clock() - lastRec < 0.5 then return end
        lastRec = os.clock()
        local pets = workspace:FindFirstChild("Pets")
        if not pets then return end
        for _, pl in ipairs(game:GetService("Players"):GetPlayers()) do
            if pl ~= LocalPlayer then
                local c = pl.Character
                local tor = c and (c:FindFirstChild("UpperTorso") or c:FindFirstChild("Torso"))
                if tor then
                    for _, w in ipairs(pets:GetChildren()) do
                        if w ~= holdModel and w ~= hold2Model and w:FindFirstChild("StateConnection") then
                            local pm = w:FindFirstChild("PetModel")
                            local root = w.PrimaryPart or w:FindFirstChildWhichIsA("BasePart")
                            if pm and root then
                                local rel = tor.CFrame:ToObjectSpace(root.CFrame).Position
                                local mode = (math.abs(rel.X) > 0.8 and math.abs(rel.X) < 1.2 and math.abs(rel.Z + 1) < 0.2 and math.abs(rel.Y) < 0.3) and "double"
                                    or ((math.abs(rel.X) < 0.2 and math.abs(rel.Z + 1) < 0.3 and math.abs(rel.Y) < 0.3) and "single") or nil
                                if mode then
                                    local map = {}
                                    for _, d in ipairs(pm:GetDescendants()) do
                                        if d:IsA("Motor6D") then
                                            local tr = d.Transform
                                            if tr.Position.Magnitude > 0.005 or tr.Rotation ~= CFrame.new().Rotation then map[d.Name] = tr end
                                        end
                                    end
                                    if next(map) then REC[poseKey(w, mode)] = map end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    local function applyStill(model, mode)
        local map = REC[poseKey(model, mode)] or HARD[poseKey(model, mode)]
        if not map then return false end
        local mc = motorCache[model]
        if not mc or mc.mode ~= mode or os.clock() - mc.t > 1 then
            mc = {t = os.clock(), mode = mode, list = {}}
            local pm = model:FindFirstChild("PetModel") or model
            for _, d in ipairs(Compat.descOf(pm)) do -- FASE 1: cached descendants
                if d:IsA("Motor6D") and map[d.Name] then mc.list[#mc.list + 1] = {m = d, key = d.Name} end
            end
            motorCache[model] = mc
        end
        for _, e in ipairs(mc.list) do
            if e.m.Parent then e.m.Transform = map[e.key] end
        end
        return true
    end
    local function applyPose(model, name, mode)
        local playing = holdOnWrapper(model, name)
        if playing then return end
        if applyStill(model, mode or "double") then return end
        local map = name and getPoseMap(name)
        if not map then return end
        local mc = motorCache[model]
        if not mc or os.clock() - mc.t > 1 then
            mc = {t = os.clock(), list = {}}
            for _, d in ipairs(Compat.descOf(model)) do -- FASE 1: cached descendants
                if d:IsA("Motor6D") then
                    local key = (d.Part1 and map[d.Part1.Name] and d.Part1.Name) or d.Name
                    if map[key] then mc.list[#mc.list + 1] = {m = d, key = key} end
                end
            end
            motorCache[model] = mc
        end
        for _, e in ipairs(mc.list) do
            if e.m.Parent then e.m.Transform = map[e.key] or e.m.Transform end
        end
    end
    local function holdNameFor(uid, model)
        local kindId = activePets[uid] and activePets[uid].data and activePets[uid].data.id
        local def = kindId and KindDB[kindId]
        local nm = def and def.anims and def.anims.hold
        pcall(function()
            local tp = def and def.transforming_pet
            if tp and tp.forms then
                local form = model:GetAttribute("TransformingPetForm") or tp.default_form
                local f = tp.forms[form]
                if f and f.anims and type(f.anims.hold) == "string" then nm = f.anims.hold end
            end
        end)
        return type(nm) == "string" and nm or nil
    end
    do
        local PEMref, pemTry = nil, 0
        local function getPEM()
            if PEMref or os.clock() - pemTry < 5 then return PEMref end
            pemTry = os.clock()
            local function f() PEMref = require(game:GetService("ReplicatedStorage"):FindFirstChild("Fsys")).load("PetEntityManager") end
            if Compat.withIdentity then pcall(Compat.withIdentity, 2, f) else pcall(f) end
            return PEMref
        end
        Compat.guardStep = function()
            if Compat.tpMode ~= "off" then return end
            pcall(function()
                local frameEnts = nil -- FASE 1: the game's pet-entity list, fetched at most once per frame (was once per pet per frame)
                    if holdActive or hold2Active or mountedPet or (Compat.forceTpUntil and os.clock() < Compat.forceTpUntil) then Compat.tpGuard = nil return end
                    local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                    if not hrp then return end
                    Compat.tpGuard = Compat.tpGuard or setmetatable({}, {__mode = "k"})
                    Compat.tpGuardFixes = Compat.tpGuardFixes or {}
                    for _, pd in ipairs(equippedList) do
                        local ap = activePets[pd.unique]
                        local w = ap and ap.model
                        local root = w and w.Parent and (w.PrimaryPart or w:FindFirstChild("HumanoidRootPart"))
                        if root then
                            local g = Compat.tpGuard[w]
                            local cur = root.Position
                            if g and os.clock() - g.t < 0.25 then
                                local jump = (cur - g.pos).Magnitude
                                local ownerMove = (hrp.Position - g.owner).Magnitude
                                -- recent fixes (rate limit: if the game keeps re-teleporting, stop fighting it for 2 s)
                                local n = 0
                                for i = #Compat.tpGuardFixes, 1, -1 do
                                    if os.clock() - Compat.tpGuardFixes[i] > 1 then table.remove(Compat.tpGuardFixes, i) else n = n + 1 end
                                end
                                local dt = math.max(os.clock() - g.t, 1/60)
                                -- a real walk is ~16-20 studs/s; the game's snap is several studs in ONE frame (>> 60 studs/s)
                                -- ONLY the recorded bug signature: with 2+ own pets, one pet snaps onto the spot where the OTHER pet is standing.
                                -- (Anything else - a pet running to catch up, a far-away catch-up teleport - is left to the game: freezing those looked like glitches.)
                                local snapOnOther = false
                                if #equippedList >= 2 then
                                    for _, pd2 in ipairs(equippedList) do
                                        if pd2 ~= pd then
                                            local ap2 = activePets[pd2.unique]
                                            local w2 = ap2 and ap2.model
                                            local r2 = w2 and w2.Parent and (w2.PrimaryPart or w2:FindFirstChild("HumanoidRootPart"))
                                            if r2 then
                                                local flat = Vector3.new(cur.X - r2.Position.X, 0, cur.Z - r2.Position.Z).Magnitude
                                                local wasFlat = Vector3.new(g.pos.X - r2.Position.X, 0, g.pos.Z - r2.Position.Z).Magnitude
                                                if flat < 2.5 and wasFlat > 3.5 then snapOnOther = true end
                                            end
                                        end
                                    end
                                end
                                if snapOnOther and jump > 3 and jump / dt > 120 and jump < 40 and ownerMove < 1.5 and n < 400 and (g.pos - hrp.Position).Magnitude < 20 then
                                    -- put back the WHOLE pose (position AND facing: the game's snap also turns the pet, which looked like a random rotation)
                                    w:PivotTo(g.cf)
                                    pcall(function() root.AssemblyLinearVelocity = Vector3.zero end)
                                    cur = g.pos
                                    Compat.tpGuardFixes[#Compat.tpGuardFixes + 1] = os.clock()
                                end
                            end
                            Compat.tpGuard[w] = {pos = cur, cf = w:GetPivot(), owner = hrp.Position, t = os.clock()}
                            -- neutralise the game's teleport triggers on this pet's entity (they are re-read every frame)
                            pcall(function()
                                if frameEnts == nil then
                                    local PEMx = getPEM()
                                    frameEnts = PEMx and PEMx.get_local_owned_pet_entities and PEMx.get_local_owned_pet_entities() or {}
                                end
                                for _, en in pairs(frameEnts) do
                                    if en and en.base and en.base.char_wrapper and en.base.char_wrapper.pet_unique == pd.unique then
                                        if en.immediate_teleport then en.immediate_teleport = false; Compat.tpBlocked = (Compat.tpBlocked or 0) + 1 end
                                        if en.pathfinding and en.pathfinding.did_path_fail_this_frame then en.pathfinding.did_path_fail_this_frame = false; Compat.tpBlocked = (Compat.tpBlocked or 0) + 1 end
                                    end
                                end
                            end)
                        end
                    end
                end)
        end
        -- run the guard at EVERY step of the frame (the game may move the pets in Stepped or Heartbeat; RenderStepped below is the last word)
        pcall(function()
            -- (Stepped/Heartbeat calls removed: with a tiny time step a fast pet catching up looked like a teleport and was frozen = glitchy pets)
        end)
        local conn = RS.RenderStepped:Connect(function()
            if holdActive and holdModel and holdModel.Parent then
                local fuid = holdInfo and holdInfo.uid
                local nm = hold2Active and doubleNameFor(fuid, holdModel)
                if not nm then nm = holdNameFor(fuid, holdModel) end -- single-hold only if this pet has NO double-hold animation at all
                pcall(applyPose, holdModel, nm, hold2Active and "double" or "single")
            end
            pcall(recordRealHolds)
            -- TELEPORT GUARD (recorded with the Teleport MEGA dump): the game snapped the two follow pets onto the SAME spot (one pet jumped 6-9 studs
            -- onto the other one's slot in a single frame while the owner stood still), then it walked back = the "random teleport".
            -- Whatever calls it, undo it visually: a jump of 2.5..16 studs while the owner moved < 1.5 studs in that frame is put back.
            Compat.guardStep()
            -- stale hold pose: a one-frame Action track (Length <= 0.05) left playing on a pet that is NOT being carried keeps it curled up
            if os.clock() - (Compat.lastStale or 0) > 0.4 then
                Compat.lastStale = os.clock()
                pcall(function()
                    local pets = workspace:FindFirstChild("Pets")
                    if not pets then return end
                    for _, w in ipairs(pets:GetChildren()) do
                        local theirs = false
                        local wr = w.PrimaryPart or w:FindFirstChildWhichIsA("BasePart")
                        if wr then
                            for _, pl in ipairs(game:GetService("Players"):GetPlayers()) do
                                local c = pl.Character
                                local tor = c and (c:FindFirstChild("UpperTorso") or c:FindFirstChild("Torso"))
                                if tor and pl ~= LocalPlayer then
                                    local rel = tor.CFrame:ToObjectSpace(wr.CFrame).Position
                                    if math.abs(math.abs(rel.X) - 1) < 0.4 and math.abs(rel.Z + 1) < 0.4 and math.abs(rel.Y) < 0.5 then theirs = true end
                                end
                            end
                        end
                        if w ~= holdModel and w ~= hold2Model and not theirs then
                            local pm = w:FindFirstChild("PetModel")
                            local ac = pm and pm:FindFirstChildOfClass("AnimationController")
                            local an = ac and ac:FindFirstChildOfClass("Animator")
                            if an then
                                for _, t in ipairs(an:GetPlayingAnimationTracks()) do
                                    if t.Priority == Enum.AnimationPriority.Action and t.Length <= 0.05 then
                                        pcall(function() t:Stop(0.2) end)
                                    end
                                end
                            end
                        end
                    end
                end)
            end
            if not holdActive and holdModel and wrapTracks[holdModel] then releaseWrapper(holdModel) end
            if not hold2Active and hold2Model and wrapTracks[hold2Model] then releaseWrapper(hold2Model) end
            if hold2Active and hold2Model and hold2Model.Parent then
                local n2 = doubleNameFor(hold2UID, hold2Model)
                if not n2 then n2 = holdNameFor(hold2UID, hold2Model) end
                pcall(applyPose, hold2Model, n2, "double")
            end
        end)
        Compat.conns = Compat.conns or {}
        table.insert(Compat.conns, conn)
    end
    -- the first pet's hold overlay: its single pose, or its double pose while a second pet is carried too (as the real game does)
    local function setFirstPetPose(useDouble)
        pcall(function()
            local fm, fuid = holdModel, holdInfo and holdInfo.uid
            if not (fm and fm.Parent and fuid) then return end
            local nm
            if useDouble then nm = doubleNameFor(fuid, fm) end
            if type(nm) ~= "string" then
                local kindId = activePets[fuid] and activePets[fuid].data and activePets[fuid].data.id
                nm = (type(holdInfo.perfName) == "string" and holdInfo.perfName) or (kindId and KindDB[kindId] and KindDB[kindId].anims and KindDB[kindId].anims.hold)
            end
            local a = type(nm) == "string" and AnimationManager.get_track(nm)
            if holdPetTrack then pcall(function() holdPetTrack:Stop(); holdPetTrack:Destroy() end); holdPetTrack = nil end
            if not a then return end
            for _, an in ipairs(fm:GetDescendants()) do
                if an:IsA("Animator") then
                    local tr = an:LoadAnimation(a)
                    tr.Priority = Enum.AnimationPriority.Action
                    tr.Looped = true
                    tr:Play()
                    holdPetTrack = tr
                    break
                end
            end
        end)
    end
    stopHold2 = function(silent)
        if Compat.dlog and hold2Active then Compat.dlog("hold2 stop silent=" .. tostring(silent)) end
        Compat.noTpGraceUntil = os.clock() + 4
        pcall(function() RS:UnbindFromRenderStep(STEP2) end)
        local wasActive = hold2Active
        hold2Active = false
        for _, pt in ipairs(hold2Anch) do pcall(function() pt.Anchored = false end) end
        hold2Anch = {}
        do -- recorded: a pet put down inside your body with collisions on got shoved 15+ studs. Keep it ghost for 1.5 s, still, then restore.
            local snap = hold2Collide
            hold2Collide = {}
            for pt in pairs(snap) do pcall(function() pt.AssemblyLinearVelocity = Vector3.zero; pt.AssemblyAngularVelocity = Vector3.zero end) end
            task.delay(1.5, function()
                for pt, was in pairs(snap) do pcall(function() pt.AssemblyLinearVelocity = Vector3.zero; pt.CanCollide = was end) end
            end)
        end
        if hold2PerfEnt then
            pcall(function()
                local PEH = require(game.ReplicatedStorage:WaitForChild("Fsys")).load("PetEntityHelper")
                PEH.cancel_performance(hold2PerfEnt, "ModifiersProvider")
            end)
            hold2PerfEnt = nil
        end
        if hold2PetTrack then pcall(function() hold2PetTrack:Stop(); hold2PetTrack:Destroy() end); hold2PetTrack = nil end
        hold2RootCF = nil
        if hold2Model and Compat.releaseWrapperHold then pcall(Compat.releaseWrapperHold, hold2Model) end
        hold2Model, hold2Root, hold2Rel, hold2UID = nil, nil, nil, nil
        -- back to the single-carry pose for you (the first pet is still in your arms)
        if wasActive and not silent and holdActive then
            setFirstPetPose(false)
            pcall(function()
                if holdTrack then holdTrack:Stop(); holdTrack:Destroy(); holdTrack = nil end
                local char = LocalPlayer.Character
                local hum = char and char:FindFirstChildOfClass("Humanoid")
                local animator = hum and hum:FindFirstChildOfClass("Animator")
                if animator and not mountedPet then
                    local anim = Instance.new("Animation")
                    anim.AnimationId = "rbxassetid://822087460"
                    local track = animator:LoadAnimation(anim)
                    track.Priority = Enum.AnimationPriority.Action
                    track.Looped = true
                    track:Play()
                    holdTrack = track
                end
            end)
        end
    end
    local function startHold2(uid)
        local pet = uid and activePets[uid]
        local model = pet and pet.model
        if not (model and model.Parent and holdActive) or model == holdModel then return false end
        local char = LocalPlayer.Character
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        if not hrp then return false end
        if hold2Active then stopHold2(true) end
        if mountedPet and activePets[mountedPet] and activePets[mountedPet].model == model then pcall(unmount) end
        hold2Model, hold2UID = model, uid
        -- pin only the root part (same as the first carried pet)
        hold2Anch = {}
        do
            local asPart1, rootPart = {}, nil
            for _, d in ipairs(model:GetDescendants()) do
                if d:IsA("JointInstance") and d.Part1 then asPart1[d.Part1] = true end
            end
            rootPart = model.PrimaryPart
            if not (rootPart and rootPart:IsA("BasePart")) then
                local best = -1
                for _, d in ipairs(model:GetDescendants()) do
                    if d:IsA("BasePart") and not asPart1[d] then
                        local vol = d.Size.X * d.Size.Y * d.Size.Z
                        if vol > best then best, rootPart = vol, d end
                    end
                end
            end
            if rootPart then
                hold2Root = rootPart
                pcall(function() hold2Rel = model:GetPivot():ToObjectSpace(rootPart.CFrame) end)
                if not rootPart.Anchored then
                    hold2Anch[#hold2Anch + 1] = rootPart
                    pcall(function() rootPart.Anchored = true end)
                end
            end
        end
        hold2Collide = {}
        for _, d in ipairs(model:GetDescendants()) do
            if d:IsA("BasePart") and d.CanCollide then hold2Collide[d] = true; pcall(function() d.CanCollide = false end) end
        end
        hold2Active = true
        -- the pet's pose: its own double_hold animation (falls back to its normal hold one), played through the game's own system
        local okPerf, errPerf = pcall(function()
            local kindId = pet.data and pet.data.id
            local nm = doubleNameFor(uid, model)
            if type(nm) ~= "string" then
                nm = kindId and KindDB[kindId] and KindDB[kindId].anims and KindDB[kindId].anims.hold
                if type(nm) ~= "string" then nm = "BabyBeingHeld" end
            end
            local ent = entityOf(uid, model)
            if not ent then return end
            local L = require(game.ReplicatedStorage:WaitForChild("Fsys")).load
            local PEH = L("PetEntityHelper")
            local MP = L("ModifierPriority")
            PEH.stage_performance(ent, { name = "ModifiersProvider", options = {
                modifiers = function()
                    local m = {}
                    if hold2RootCF then m.cframe = hold2RootCF end
                    return m
                end,
                priorities = { cframe = MP.Highest },
            } })
            hold2PerfEnt = ent
            if Compat.dlog then Compat.dlog("hold2 pose " .. tostring(nm)) end
        end)
        if not okPerf and Compat.dlog then Compat.dlog("hold2 perf error: " .. tostring(errPerf):sub(1, 140)) end
        -- your own pose: two carried pets use the two-arm one
        pcall(function()
            if mountedPet then return end
            local hum = char:FindFirstChildOfClass("Humanoid")
            local animator = hum and hum:FindFirstChildOfClass("Animator")
            if not animator then return end
            if holdTrack then holdTrack:Stop(); holdTrack:Destroy(); holdTrack = nil end
            local anim = Instance.new("Animation")
            anim.AnimationId = "rbxassetid://1292214098"
            local track = animator:LoadAnimation(anim)
            track.Priority = Enum.AnimationPriority.Action
            track.Looped = true
            track:Play()
            holdTrack = track
            -- check it really loaded (Length 0 = nothing plays): if not, go back to the one-pet carry pose
            task.spawn(function()
                pcall(function() game:GetService("ContentProvider"):PreloadAsync({anim}) end)
                local t0 = os.clock()
                while track.Length == 0 and os.clock() - t0 < 3 and holdTrack == track do task.wait(0.1) end
                if holdTrack ~= track then return end
                if Compat.dlog then Compat.dlog("hold2 player anim 1292214098 length=" .. tostring(track.Length) .. " playing=" .. tostring(track.IsPlaying)) end
                if track.Length == 0 then
                    pcall(function()
                        track:Stop(); track:Destroy()
                        local a2 = Instance.new("Animation")
                        a2.AnimationId = "rbxassetid://822087460"
                        local t2 = animator:LoadAnimation(a2)
                        t2.Priority = Enum.AnimationPriority.Action
                        t2.Looped = true
                        t2:Play()
                        holdTrack = t2
                    end)
                end
            end)
        end)
        -- no entity / performance for this pet: play its double-hold animation straight on its Animator
        do
            pcall(function()
                local kindId = pet.data and pet.data.id
                local nm = doubleNameFor(uid, model)
                if type(nm) ~= "string" then nm = kindId and KindDB[kindId] and KindDB[kindId].anims and KindDB[kindId].anims.hold end
                local a = type(nm) == "string" and AnimationManager.get_track(nm)
                if not a then return end
                for _, an in ipairs(model:GetDescendants()) do
                    if an:IsA("Animator") then
                        local tr = an:LoadAnimation(a)
                        tr.Priority = Enum.AnimationPriority.Action
                        tr.Looped = true
                        tr:Play()
                        hold2PetTrack = tr
                        if Compat.dlog then Compat.dlog("hold2 direct pet anim " .. tostring(nm) .. " length=" .. tostring(tr.Length)) end
                        break
                    end
                end
            end)
        end
        setFirstPetPose(true)
        if Compat.dlog then Compat.dlog("hold2 start uid=" .. tostring(uid) .. " model=" .. model.Name) end
        task.spawn(function()
            pcall(function()
                task.wait(1.5)
                if not (hold2Active and hold2Model == model) then return end
                local nm = doubleNameFor(uid, model)
                local a = type(nm) == "string" and AnimationManager.get_track(nm)
                if not (a and a.AnimationId) then return end
                for _, an in ipairs(model:GetDescendants()) do
                    if an:IsA("Animator") then
                        for _, tr in ipairs(an:GetPlayingAnimationTracks()) do
                            if tr.Animation and tr.Animation.AnimationId == a.AnimationId and tr.Length == 0 then
                                Compat.emptyAnim = Compat.emptyAnim or {}
                                Compat.emptyAnim[nm] = true
                                if Compat.dlog then Compat.dlog("hold2: " .. nm .. " has no frames, keeping the pet's idle/run underneath like the real game") end
                            end
                        end
                    end
                end
            end)
        end)
        RS:BindToRenderStep(STEP2, Enum.RenderPriority.Last.Value + 4, function()
            local c = LocalPlayer.Character
            local root = c and c:FindFirstChild("HumanoidRootPart")
            if not (root and hold2Model and hold2Model.Parent and holdActive) then
                stopHold2(false)
                return
            end
            hold2CollN = hold2CollN + 1
            if hold2CollN % 6 == 0 then
                -- FASE 1: cached part list (see above)
                for _, dd in ipairs(Compat.partsOf(hold2Model)) do
                    if dd.CanCollide then hold2Collide[dd] = true; dd.CanCollide = false end
                end
            end
            local tor = c:FindFirstChild("UpperTorso") or c:FindFirstChild("Torso")
            local d = holdHandDelta
            local target
            if tor then
                d = d or tor.CFrame:ToObjectSpace(root.CFrame * CFrame.new(-0.05, 0.12, -0.99))
                target = tor.CFrame * d * CFrame.new(adj.x + 0.6, adj.y, adj.z)
                if hold2Rel then
                    -- real game: the second pet's root sits exactly at (-1, 0, -1) of the torso, no rotation
                    target = tor.CFrame * CFrame.new(-1, 0, -1) * kindCF(hold2UID, "hold_double_offset") * hold2Rel:Inverse()
                end
            else
                target = root.CFrame * CFrame.new(0.55 + adj.x, 0.12 + adj.y, -0.99 + adj.z)
            end
            hold2Model:PivotTo(target)
            if hold2Root and hold2Rel and hold2Root.Parent then
                hold2RootCF = target * hold2Rel
                hold2Root.CFrame = hold2RootCF
            end
        end)
        return true
    end
    -- the real game marks a held pet with entity.exclusive_state: remember that value whenever a real pet is held, and put it on spawned pets too
    local function entityLists()
        local lists = {}
        local names = {"get_local_owned_pet_entities", "get_all_pet_entities", "get_pet_entities", "get_local_pet_entities", "get_all_entities", "get_entities"}
        for _, nm in ipairs(names) do
            local f = PetEntityManager and PetEntityManager[nm]
            if type(f) == "function" then
                local ok, r = pcall(f)
                if ok and type(r) == "table" then lists[#lists + 1] = { name = nm, list = r } end
            end
        end
        return lists
    end
    entityOf = function(uid, model) -- also exported as Compat.entityOf (the ride code outside this block needs it)
        for _, L in ipairs(entityLists()) do
            for _, e in pairs(L.list) do
                if type(e) == "table" then
                    local u = e.base and e.base.char_wrapper and e.base.char_wrapper.pet_unique
                    local m = e.base and e.base.pet_model
                    if (u and u == uid) or (model and m and m == model) then return e, L.name end
                end
            end
        end
    end
    Compat.entityOf = entityOf
    task.spawn(function()
        while Compat.alive() do
            task.wait(0.4)
            pcall(function()
                for _, L in ipairs(entityLists()) do
                    for _, e in pairs(L.list) do
                        if type(e) == "table" then
                            local u = e.base and e.base.char_wrapper and e.base.char_wrapper.pet_unique
                            local v = rawget(e, "exclusive_state")
                            if v ~= nil and u and not activePets[u] and Compat.heldState ~= v then
                                Compat.heldState = v
                                if Compat.dlog then Compat.dlog("learned held state from a real pet: " .. tostring(v)) end
                            end
                        end
                    end
                end
            end)
        end
    end)
    Compat.setHeldState = function(uid, on, model)
        local e, from = entityOf(uid, model)
        if not e then return "no entity" end
        if on then
            if Compat.heldState == nil then return "no value learned yet (hold a real pet once first)" end
            holdStateEnt = e
            local okS = pcall(function() e.exclusive_state = Compat.heldState end)
            return (okS and "set" or "set failed") .. " via " .. tostring(from)
        else
            pcall(function() if holdStateEnt then holdStateEnt.exclusive_state = nil end end)
            holdStateEnt = nil
            return "cleared"
        end
    end
    -- watchdog: a spawned pet that freezes (no movement, no animation) while you run away gets nudged back to life.
    -- Seen in a recording: the pet followed fine, then stopped in mid-air and stayed there. Log what state it was in and recover it.
    task.spawn(function()
        local lastPos, lastMoved, lastFix = {}, {}, {}
        while Compat.alive() do
            task.wait(0.5)
            pcall(function()
                local c = LocalPlayer.Character
                local hrp = c and c:FindFirstChild("HumanoidRootPart")
                if not hrp then return end
                local mySpeed = hrp.AssemblyLinearVelocity.Magnitude
                for uid, pet in pairs(activePets) do
                    local m = pet and pet.model
                    if m and m.Parent and not (holdActive and holdModel == m) and not m:GetAttribute("PS_Frozen") then
                        local root = m.PrimaryPart or m:FindFirstChildWhichIsA("BasePart", true)
                        if root then
                            local pos = root.Position
                            local lp = lastPos[uid]
                            lastPos[uid] = pos
                            if lp and (pos - lp).Magnitude > 0.6 then lastMoved[uid] = os.clock() end
                            lastMoved[uid] = lastMoved[uid] or os.clock()
                            local far = (pos - hrp.Position).Magnitude
                            local stuckFor = os.clock() - lastMoved[uid]
                            if far > 15 and mySpeed > 8 and stuckFor > 2 and os.clock() - (lastFix[uid] or 0) > 6 then
                                lastFix[uid] = os.clock()
                                local ent = entityOf(uid, m)
                                local keys = {}
                                if ent then
                                    for k in pairs(ent.active_performances or {}) do keys[#keys + 1] = tostring(k) end
                                    for k in pairs(ent.staged_performances or {}) do keys[#keys + 1] = "staged:" .. tostring(k) end
                                end
                                local hum = m:FindFirstChildWhichIsA("Humanoid", true)
                                if Compat.dlog then
                                    Compat.dlog(string.format("pet FROZEN %.0fs far=%.0f entity=%s perf=[%s] anchored=%s sit=%s modCframe=%s state=%s",
                                        stuckFor, far, tostring(ent ~= nil), table.concat(keys, ","), tostring(root.Anchored),
                                        tostring(hum and hum.Sit), tostring(ent and ent.modifier_values_from_performances and ent.modifier_values_from_performances.cframe ~= nil),
                                        tostring(ent and ent.exclusive_state)))
                                end
                                -- recover: end any leftover performance, free the root part, stand up, and let the game bring it back to you
                                pcall(function()
                                    if ent then
                                        local L = require(game.ReplicatedStorage:WaitForChild("Fsys")).load
                                        pcall(function() L("PetEntityHelper").cancel_performance(ent, "ModifiersProvider") end)
                                        Compat.forceTpUntil = os.clock() + 3; pcall(function() PetEntityManager.mark_for_immediate_teleport(ent) end)
                                    end
                                    root.Anchored = false
                                    if hum then hum.Sit = false end
                                end)
                                lastMoved[uid] = os.clock()
                            end
                        end
                    end
                end
            end)
        end
    end)
    -- the pet never collides with your own character (a big Mega pet overlapping you is pushed out by physics = launched)
    task.spawn(function()
        while Compat.alive() do
            task.wait(1)
            pcall(function()
                local c = LocalPlayer.Character
                if not c then return end
                local mine = {}
                for _, d in ipairs(c:GetDescendants()) do if d:IsA("BasePart") and d.CanCollide then mine[#mine + 1] = d end end
                -- recorded: a pet whose invisible extra parts (clouds, hair, tail, floof) collide with its own body spins and speeds up on its own.
                -- Only the root part keeps its collision; every other part of the pet stops colliding and carrying mass.
                do
                    local models = {}
                    for _, pet in pairs(activePets) do if pet and pet.model and pet.model.Parent then models[pet.model] = true end end
                    pcall(function()
                        for _, w in pairs(ClientData.get("pet_char_wrappers") or {}) do
                            if w.controller == LocalPlayer and typeof(w.char) == "Instance" and w.char.Parent then models[w.char] = true end
                        end
                    end)
                    for m in pairs(models) do
                        local root = m.PrimaryPart or m:FindFirstChild("HumanoidRootPart")
                        for _, d in ipairs(m:GetDescendants()) do
                            if d:IsA("BasePart") and d ~= root and d.Name ~= "HumanoidRootPart" then
                                if d.CanCollide then d.CanCollide = false end
                                if not d.Massless then d.Massless = true end
                            end
                        end
                    end
                end
                for uid, pet in pairs(activePets) do
                    local m = pet and pet.model
                    if m and m.Parent and (pet.ncChar ~= c or not m:GetAttribute("PS_NCdone")) then
                        local n = 0
                        for _, d in ipairs(m:GetDescendants()) do
                            if d:IsA("BasePart") and d.CanCollide and n < 200 then
                                for _, cp in ipairs(mine) do
                                    local nc = Instance.new("NoCollisionConstraint")
                                    nc.Name = "PS_NoCollide"; nc.Part0 = d; nc.Part1 = cp; nc.Parent = d
                                    n = n + 1
                                end
                            end
                        end
                        pet.ncChar = c
                        m:SetAttribute("PS_NCdone", true)
                    end
                end
            end)
        end
    end)
    -- anti-fling: a pet that gets launched by physics (huge speed / spin) or ends up far away is stopped and put back next to you
    do
        local RS = game:GetService("RunService")
        local lastFix = {}
        local belowSince = {} -- when each pet was first seen far below you (keep-at-your-level check)
        Compat.track(RS.Heartbeat:Connect(function()
            pcall(function()
                local c = LocalPlayer.Character
                local hrp = c and c:FindFirstChild("HumanoidRootPart")
                if not hrp then return end
                local mySpeed = hrp.AssemblyLinearVelocity.Magnitude
                for uid, pet in pairs(activePets) do
                    local m = pet and pet.model
                    if m and m.Parent and uid ~= mountedPet and not m:GetAttribute("PS_Frozen") and not (holdActive and holdModel == m) and not (hold2Active and hold2Model == m)
                        and not (Compat.isSeated and Compat.isSeated()) then
                        local root = m.PrimaryPart or m:FindFirstChild("HumanoidRootPart")
                        if root and not root.Anchored then
                            local v, av = root.AssemblyLinearVelocity.Magnitude, root.AssemblyAngularVelocity.Magnitude
                            local dist = (root.Position - hrp.Position).Magnitude
                            local flung = v > 70 or av > 30
                            local lost = dist > 70 and mySpeed < 60 and not (Compat.forceTpUntil and os.clock() < Compat.forceTpUntil)
                            -- recorded: on a raised platform the pet is sent down to the floor 35-117 studs below you. Keep it at your level instead.
                            -- Only when you are STANDING on something (not jumping / falling) and the pet has stayed below you for 1 s: before, a
                            -- normal jump (you rise ~7 studs) already counted as "pet far below" and the pet was lifted up with you.
                            if not (flung or lost) then
                                local dy = root.Position.Y - hrp.Position.Y
                                local flat = Vector3.new(root.Position.X - hrp.Position.X, 0, root.Position.Z - hrp.Position.Z).Magnitude
                                local hum = c:FindFirstChildOfClass("Humanoid")
                                local grounded = hum and hum.FloorMaterial ~= Enum.Material.Air and math.abs(hrp.AssemblyLinearVelocity.Y) < 3
                                if dy < -6 and flat < 45 and grounded then
                                    belowSince[uid] = belowSince[uid] or os.clock()
                                    if os.clock() - belowSince[uid] > 1 then
                                        belowSince[uid] = nil
                                        root.CFrame = CFrame.new(root.Position.X, hrp.Position.Y - 1, root.Position.Z) * (root.CFrame - root.CFrame.Position)
                                        root.AssemblyLinearVelocity = Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z)
                                    end
                                else
                                    belowSince[uid] = nil
                                end
                            end
                            -- recorded: standing still at a high spot, the pet walked straight DOWN at ~47 studs/s towards the ground 117 studs below. Log what drives it.
                            if lost and os.clock() - (Compat.lastLostDiag or 0) > 8 then
                                Compat.lastLostDiag = os.clock()
                                pcall(function()
                                    local parts = {}
                                    for _, d in ipairs(m:GetDescendants()) do
                                        if d:IsA("AlignPosition") or d:IsA("LinearVelocity") or d:IsA("VectorForce") or d:IsA("BodyMover") or d:IsA("RigidConstraint") or d:IsA("AlignOrientation") then
                                            parts[#parts + 1] = d.ClassName .. ":" .. d.Name
                                        end
                                    end
                                    local hum = m:FindFirstChildWhichIsA("Humanoid", true)
                                    local rp = RaycastParams.new()
                                    rp.FilterType = Enum.RaycastFilterType.Exclude
                                    rp.FilterDescendantsInstances = {m, c}
                                    local hit = workspace:Raycast(hrp.Position, Vector3.new(0, -400, 0), rp)
                                    local ent = entityOf and entityOf(uid, m)
                                    if Compat.dlog then Compat.dlog(string.format("pet LOST dist=%.0f dy=%.0f vel=(%.0f,%.0f,%.0f) hum=%s state=%s rootCC=%s grp=%s groundBelowMe=%s entity=%s constraints=[%s]",
                                        dist, root.Position.Y - hrp.Position.Y, root.AssemblyLinearVelocity.X, root.AssemblyLinearVelocity.Y, root.AssemblyLinearVelocity.Z,
                                        tostring(hum ~= nil), tostring(hum and hum:GetState().Name), tostring(root.CanCollide), tostring(root.CollisionGroup),
                                        hit and (hit.Instance:GetFullName():sub(-40) .. "@" .. math.floor(hit.Distance)) or "none", tostring(ent ~= nil), table.concat(parts, ","):sub(1, 120))) end
                                end)
                            end
                            if (flung or lost) and os.clock() - (lastFix[uid] or 0) > 0.4 then
                                lastFix[uid] = os.clock()
                                for _, d in ipairs(m:GetDescendants()) do
                                    if d:IsA("BasePart") and not d.Anchored then
                                        d.AssemblyLinearVelocity = Vector3.zero
                                        d.AssemblyAngularVelocity = Vector3.zero
                                    end
                                end
                                local back = hrp.Position + hrp.CFrame.RightVector * 3 + Vector3.new(0, 2, 0)
                                root.CFrame = CFrame.new(back) * (root.CFrame - root.CFrame.Position)
                                if Compat.dlog then Compat.dlog(string.format("anti-fling: %s v=%.0f spin=%.0f dist=%.0f -> put back", tostring(m.Name), v, av, dist)) end
                            end
                        end
                    end
                end
            end)
        end))
    end
    Compat.holdPet = function(uid)
        local pet = uid and activePets[uid]
        if holdActive and pet and pet.model and pet.model ~= holdModel then
            if hold2Active and pet.model == hold2Model then return true end
            return startHold2(uid)
        end
        return startHold(uid)
    end
    -- drop (R / Drop button in the game's own flow): the last picked one first
    Compat.dropPet = function() if hold2Active then stopHold2(false) else stopHold(true) end end
    Compat.isHolding = function() return holdActive end
    Compat.holdModelNow = function() return holdModel end
    dropBtn.MouseButton1Click:Connect(function() stopHold(true) end)
    Compat.conns = Compat.conns or {}
    table.insert(Compat.conns, {Disconnect = function() stopHold(false) end})
end, function(e) __dbg("[Spawner] Hold error: " .. tostring(e)) end)



-- ===== one spawned pet at a time =====
-- the game's own limit (ClientData "equipped_pets_allowed") is left as it is, and the spawner keeps only ONE spawned pet out:
-- equipping another one puts the first one away
xpcall(function()
    Compat.maxPets = 1
    Compat.conns = Compat.conns or {}
    -- riding with two pets out: the other pet walks right next to the ridden one (which is scaled x2 and has the player welded to it);
    -- solid pet parts bumping into each other / the rider can throw the rider thousands of studs away and break the camera.
    -- (turning every pet part non-solid made pets lose the ground and the ride teleport, so that was removed)
    -- If the rider ends up far from the ridden pet, the ride is cancelled and the camera is reset.
    task.spawn(function()
        local wasMounted = false
        local function resetCamera()
            pcall(function()
                local cam = workspace.CurrentCamera
                local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
                if cam and hum then
                    cam.CameraType = Enum.CameraType.Custom
                    cam.CameraSubject = hum
                end
            end)
        end
        local noSit = 0
        -- recorded: when the OTHER pet runs/teleports next to the rider (it was 1 stud from the ridden pet), the two solid pets push each other and
        -- the rider is thrown 5-10 studs. While riding, the other pets simply don't collide with the rider or the ridden pet
        -- (NoCollisionConstraint: nothing else about them changes, they still stand on the ground).
        local ncc, lastSync = {}, nil
        local function clearNC()
            for op, row in pairs(ncc) do
                for _, c in pairs(row) do pcall(function() c:Destroy() end) end
                ncc[op] = nil
            end
        end
        local function solidParts(model, into)
            for _, d in ipairs(model:GetDescendants()) do
                if d:IsA("BasePart") and (d.CanCollide or d.Name == "HumanoidRootPart" or d.Name == "Head" or d.Name == "UpperTorso" or d.Name == "LowerTorso") then into[#into + 1] = d end
            end
            return into
        end
        local function syncNC()
            if not mountedPet then clearNC() return end
            local ridden = activePets[mountedPet] and activePets[mountedPet].model
            local char = LocalPlayer.Character
            if not (ridden and char) then return end
            local targets = solidParts(char, solidParts(ridden, {}))
            for uid, pet in pairs(activePets) do
                if uid ~= mountedPet and pet.model and pet.model.Parent then
                    for _, op in ipairs(solidParts(pet.model, {})) do
                        for _, tp in ipairs(targets) do
                            ncc[op] = ncc[op] or {}
                            if not (ncc[op][tp] and ncc[op][tp].Parent) then
                                local c = Instance.new("NoCollisionConstraint")
                                c.Part0 = op
                                c.Part1 = tp
                                c.Parent = op
                                ncc[op][tp] = c
                            end
                        end
                    end
                end
            end
        end
        while task.wait(0.15) and Compat.alive() do
            pcall(function()
                -- recorded: re-creating these every 0.5 s made the rider jump 5 studs every ~0.5 s. Build them once per ride (and again only if the
                -- set of equipped pets changes), never on a timer.
                local sig = mountedPet and (tostring(mountedPet) .. "#" .. #equippedList) or nil
                if sig ~= lastSync then
                    lastSync = sig
                    if sig then syncNC() else clearNC() end
                end
            end)
            pcall(function()
                if mountedPet then
                    wasMounted = true
                    -- recorded: jumping off sets Humanoid.Sit = false but the seat constraint stayed on for ~3 s, pulling the rider back to the pet
                    -- while walking away. If the rider is no longer sitting, get off properly.
                    local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
                    if hum and not hum.Sit then noSit = noSit + 1 else noSit = 0 end
                    if noSit >= 2 then
                        noSit = 0
                        pcall(unmount)
                        resetCamera()
                        return
                    end
                    local pet = activePets[mountedPet]
                    local root = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                    local pr = pet and pet.model and (pet.model:FindFirstChild("HumanoidRootPart") or pet.model.PrimaryPart)
                    if root and pr and (root.Position - pr.Position).Magnitude > 80 then
                        pcall(unmount)
                        resetCamera()
                    end
                elseif wasMounted then
                    wasMounted = false
                    resetCamera()
                end
            end)
        end
    end)
    -- the game's own rule (EquippedPets.refresh_follow_distance, normally run by the server): wrappers sorted by "unique";
    -- 1st pet -> (3.5,0,0), 2nd -> (-3.5,0,0), n-th -> (0,0,3.5*(n-1)); multiplied by KindDB[pet_id].follow_offset_scale;
    -- written to the pet's "FollowOffset" attribute, which the pet-follow code reads. Spawned pets never get it from a server, so it is done here.
    -- STABLE slots: the order is the order in which the pets were equipped (equippedList), NOT a fresh sort of whatever wrappers happen to be
    -- readable this instant. (Before, a wrapper that was missing for a moment made the other pet take slot 1 too -> both pets walked to the
    -- same spot, then back = the "random teleport" of ~7 studs = 2 x 3.5.)
    task.spawn(function()
        while task.wait(0.25) and Compat.alive() do
            pcall(function()
                local list = {}
                for _, p in ipairs(equippedList) do
                    local ap = activePets[p.unique]
                    if ap and ap.model then list[#list + 1] = {uid = p.unique, model = ap.model, id = p.id} end
                end
                for i, e in ipairs(list) do
                    local off
                    if i == 1 then off = Vector3.new(3.5, 0, 0)
                    elseif i == 2 then off = Vector3.new(-3.5, 0, 0)
                    else off = Vector3.new(0, 0, 3.5 * (i - 1)) end
                    local kd = KindDB[e.id]
                    if kd and kd.follow_offset_scale then off = off * kd.follow_offset_scale end
                    -- the game also rewrites this attribute now and then (both pets then walk/snap to the SAME slot = the random teleport):
                    -- put it back the very same frame it changes, instead of waiting for the 0.5 s loop
                    Compat.foWant = Compat.foWant or setmetatable({}, {__mode = "k"})
                    Compat.foWant[e.model] = off
                    if not (Compat.foHooked and Compat.foHooked[e.model]) then
                        Compat.foHooked = Compat.foHooked or setmetatable({}, {__mode = "k"})
                        Compat.foHooked[e.model] = true
                        local m = e.model
                        m:GetAttributeChangedSignal("FollowOffset"):Connect(function()
                            local w = Compat.foWant and Compat.foWant[m]
                            if w and m:GetAttribute("FollowOffset") ~= w then
                                m:SetAttribute("FollowOffset", w)
                            end
                        end)
                    end
                    if e.model:GetAttribute("FollowOffset") ~= off then
                        e.model:SetAttribute("FollowOffset", off)
                    end
                end
            end)
        end
    end)

    -- PERFORMANCE ANIMATIONS FOR SPAWNED PETS (BFF trace): the game's own pet code works out WHICH animation a pet should play
    -- (BFF / team-up pairs like Hooray + Boohoo, Mr + Mrs Whiskerpips, two River Otters ...) and writes it as the "anim_name"
    -- modifier; on a real pet the server then plays it. Spawned pets are unknown to the server, so the pair lined up but stayed in
    -- Idle. Here that animation is played on the spawned pet itself, in sync with its partner (same start time the game computed).
    -- Also: some new models have invisible VFX parts hung on a Bone (Hooray's "Hearts"); on a spawned copy nothing holds them, they
    -- fell ~1000 studs (the Spy saw Hooray 1031 tall). Those parts are now pinned to their bone every frame.
    do
        local playing = setmetatable({}, { __mode = "k" }) -- entity -> { name, track }
        local looseParts = setmetatable({}, { __mode = "k" }) -- model -> { t = scanned at, list = { {part, bone} } }
        local function animatorOf(ent)
            local m = ent.base and ent.base.pet_model
            return (ent.shared_cache and ent.shared_cache.Animator) or (m and m:FindFirstChildWhichIsA("Animator", true))
        end
        local function perfStart(ent)
            local b = ent.active_performances and ent.active_performances.BFF
            local st = type(b) == "table" and (b.state or b.data or b) or nil
            return st and st.trick_start_time
        end
        local function stopFor(ent)
            local p = playing[ent]
            playing[ent] = nil
            if p and p.track then pcall(function() p.track:Stop(0.25) end) task.delay(0.5, function() pcall(function() p.track:Destroy() end) end) end
        end
        local function isSpawned(ent)
            local u = ent.base and ent.base.char_wrapper and ent.base.char_wrapper.pet_unique
            local ap = u and activePets[u]
            return ap ~= nil and ap.model ~= nil
        end
        local function pinLoose(ent)
            local m = ent.base and ent.base.pet_model
            local root = ent.base and ent.base.root
            if not (m and root) then return end
            local e = looseParts[m]
            if not e or os.clock() - e.t > 2 then
                e = { t = os.clock(), list = {} }
                for _, d in ipairs(Compat.descOf(m)) do
                    if d:IsA("BasePart") and d.Parent and d.Parent:IsA("Bone") then
                        local okA, sameAssembly = pcall(function() return d.AssemblyRootPart == root.AssemblyRootPart end)
                        if not (okA and sameAssembly) or d.Anchored then e.list[#e.list + 1] = { d, d.Parent } end
                    end
                end
                looseParts[m] = e
            end
            for _, pb in ipairs(e.list) do
                local part, bone = pb[1], pb[2]
                if part.Parent and bone.Parent then
                    if not part.Anchored then pcall(function() part.Anchored = true part.CanCollide = false end) end
                    pcall(function() part.CFrame = bone.TransformedWorldCFrame end)
                end
            end
        end
        -- BFF / reaction effects (SunVFX, BFFVFX hearts, Sparkly...): the game clones them into the pet's (invisible) Head. Some effect
        -- code moves its Part itself every frame, so a fixed weld fought it and the particles glitched. Now nothing is welded: a loose
        -- effect Part is only caught if it really falls away from the pet (more than a few studs off), and then it is held on the Head
        -- at the offset it had when it appeared.
        local fxTrack = setmetatable({}, { __mode = "k" }) -- part -> { host, off, pinned }
        local function fixPart(part)
            if not (part:IsA("BasePart") and part.Parent and part.Parent:IsA("BasePart")) then return end
            local host = part.Parent
            local t = fxTrack[part]
            if not t then
                local okA, same = pcall(function() return part.AssemblyRootPart == host.AssemblyRootPart end)
                if (okA and same) or part.Anchored then return end -- held by the game: leave it
                local d = (part.Position - host.Position).Magnitude
                t = { host = host, off = (d < 6) and host.CFrame:ToObjectSpace(part.CFrame) or CFrame.new(), pinned = false }
                fxTrack[part] = t
            end
            if t.pinned then return end
            local okA, same = pcall(function() return part.AssemblyRootPart == host.AssemblyRootPart end)
            if okA and same then return end
            local far = (part.Position - host.Position).Magnitude > 6 + host.Size.Magnitude
            if far then
                t.pinned = true
                pcall(function()
                    for _, d in ipairs(part:GetDescendants()) do
                        if d:IsA("BasePart") then d.CanCollide, d.CanQuery, d.CanTouch = false, false, false end
                    end
                    part.CanCollide, part.CanQuery, part.CanTouch = false, false, false
                    part.Anchored = true
                end)
            end
        end
        local function holdPinned()
            for part, t in pairs(fxTrack) do
                if t.pinned then
                    if part.Parent and t.host.Parent and part.Parent == t.host then
                        pcall(function() part.CFrame = t.host.CFrame * t.off end)
                    else
                        fxTrack[part] = nil
                    end
                end
            end
        end
        local fxSeen = setmetatable({}, { __mode = "k" }) -- entity -> last scan
        local function fixEffects(ent)
            local last = fxSeen[ent]
            if last and os.clock() - last < 0.3 then return end
            fxSeen[ent] = os.clock()
            local ve = ent.visual_effects
            if type(ve) == "table" and type(ve.instances) == "table" then
                for _, group in pairs(ve.instances) do
                    if type(group) == "table" then
                        for _, inst in pairs(group) do
                            if typeof(inst) == "Instance" then pcall(fixPart, inst) end
                        end
                    end
                end
            end
            -- effects added some other way (content-pack modules): loose Parts right under Head / HumanoidRootPart
            local m = ent.base and ent.base.pet_model
            if m then
                for _, nm in ipairs({ "Head", "HumanoidRootPart" }) do
                    local h = m:FindFirstChild(nm, true)
                    if h and h:IsA("BasePart") then
                        for _, c in ipairs(h:GetChildren()) do
                            -- only effect parts (they carry particles / beams / trails), never eyes or other rig pieces
                            if c:IsA("BasePart") and not c.Name:lower():find("eye", 1, true)
                                and (c:FindFirstChildWhichIsA("ParticleEmitter", true) or c:FindFirstChildWhichIsA("Beam", true) or c:FindFirstChildWhichIsA("Trail", true)) then
                                pcall(fixPart, c)
                            end
                        end
                    end
                end
            end
        end
        local stepConn = game:GetService("RunService").Heartbeat:Connect(function()
            if not Compat.alive() then return end
            pcall(holdPinned)
            local okL, ents = pcall(function() return PetEntityManager.get_local_owned_pet_entities() end)
            if not okL or type(ents) ~= "table" then return end
            for _, ent in pairs(ents) do
                if type(ent) == "table" and ent.base and isSpawned(ent) then
                    pcall(pinLoose, ent)
                    pcall(fixEffects, ent)
                    local mv = ent.modifier_values_from_performances
                    local want = type(mv) == "table" and type(mv.anim_name) == "string" and mv.anim_name or nil
                    if want and not AnimationManager.animations[want] then want = nil end
                    local cur = playing[ent]
                    if (cur and cur.name) ~= want then
                        stopFor(ent)
                        if want then
                            local an = animatorOf(ent)
                            if an then
                                local okT, track = pcall(function() return an:LoadAnimation(AnimationManager.get_track(want)) end)
                                if okT and track then
                                    pcall(function() track.Priority = Enum.AnimationPriority.Action3 end)
                                    track:Play(0.25)
                                    playing[ent] = { name = want, track = track, synced = false }
                                end
                            end
                        end
                    end
                    -- both pets of a pair at the same moment of the animation (the start time the game gave the pair)
                    local p = playing[ent]
                    if p and not p.synced and p.track.Length > 0 then
                        p.synced = true
                        local t0 = perfStart(ent)
                        if t0 and os.clock() > t0 then
                            local into = os.clock() - t0
                            if p.track.Looped then into = into % p.track.Length end
                            if into < p.track.Length then pcall(function() p.track.TimePosition = into end) end
                        end
                    end
                end
            end
            -- pets put away: drop their tracks
            for ent in pairs(playing) do
                local m = ent.base and ent.base.pet_model
                if not (m and m.Parent) then playing[ent] = nil end
            end
        end)
        Compat.track(stepConn)
        table.insert(Compat.conns, { Disconnect = function()
            pcall(function() stepConn:Disconnect() end)
            for ent in pairs(playing) do stopFor(ent) end
        end })
    end
end, function(e) __dbg("[Spawner] pets setup error: " .. tostring(e)) end)


-- ===== cleaner Pets tab: main buttons first, the rest under "More" =====
xpcall(function()
    -- the Backpack keeps the green "equipped" border on a pet the game was never told about: hide it on that item
    -- (and keep it hidden), then show it again if the same pet is equipped later
    local hiddenBorder, petsBox = {}, nil
    local function isOut(uid)
        for _, d in ipairs(equippedList) do if d.unique == uid then return true end end
        return false
    end
    local function findItem(uid)
        if petsBox and petsBox.Parent then
            for _, row in ipairs(petsBox:GetChildren()) do
                local it = row:FindFirstChild(uid)
                if it then return it end
            end
        end
        local pg = LocalPlayer:FindFirstChild("PlayerGui")
        if not pg then return nil end
        local n = 0
        for _, d in ipairs(pg:GetDescendants()) do
            n = n + 1
            if d.Name == uid and d:IsA("GuiObject") then
                petsBox = d.Parent and d.Parent.Parent
                return d
            end
            if n % 4000 == 0 then task.wait() end
        end
    end
    local awaySet, awayList, watchGui, watchConn = {}, {}, nil, nil
    local function guard(uid, x)
        local st = hiddenBorder[uid] or { objs = {}, conns = {} }
        hiddenBorder[uid] = st
        x.Visible = false
        if not st.objs[x] then
            st.objs[x] = true
            table.insert(st.conns, x:GetPropertyChangedSignal("Visible"):Connect(function()
                if x.Visible and not isOut(uid) then x.Visible = false end
            end))
        end
    end
    -- the game rebuilds the item frames from time to time: catch every new border for a pet that is put away
    local function watch(item)
        local gui = item and item:FindFirstAncestorOfClass("ScreenGui")
        if not gui or gui == watchGui then return end
        if watchConn then pcall(function() watchConn:Disconnect() end) end
        watchGui = gui
        watchConn = Compat.track(gui.DescendantAdded:Connect(function(x)
            if not x:IsA("GuiObject") or not x.Name:find("^ItemBorderIndicator") then return end
            task.defer(function()
                local p = x.Parent
                while p and p ~= gui do
                    if awaySet[p.Name] then
                        if not isOut(p.Name) then guard(p.Name, x) end
                        return
                    end
                    p = p.Parent
                end
            end)
        end))
    end
    local function hideBorder(uid)
        local item = findItem(uid)
        if not item then return 0 end
        watch(item)
        local hid = 0
        for _, x in ipairs(item:GetDescendants()) do
            if x:IsA("GuiObject") and x.Name:find("^ItemBorderIndicator") then
                guard(uid, x)
                hid = hid + 1
            end
        end
        return hid
    end
    local function sweepAway()
        for _, uid in ipairs(awayList) do
            if not isOut(uid) then hideBorder(uid) end
        end
    end
    Compat.petOut = function(uid)
        -- the game's own list of "equipped pets" still holds this one (the game only removes it when you tap Unequip yourself)
        pcall(updateData, "equip_manager", function(em)
            local list = em and em.pets
            if type(list) == "table" then
                local np, changed = {}, false
                for _, e in ipairs(list) do
                    if type(e) == "table" and e.unique == uid then changed = true else np[#np + 1] = e end
                end
                if changed then em.pets = np end
            end
            return em
        end)
        if not awaySet[uid] then
            awaySet[uid] = true
            table.insert(awayList, uid)
            if #awayList > 30 then
                local old = table.remove(awayList, 1)
                awaySet[old] = nil
                local st = hiddenBorder[old]
                if st then for _, c in ipairs(st.conns) do pcall(function() c:Disconnect() end) end hiddenBorder[old] = nil end
            end
        end
        task.spawn(function()
            local hid = hideBorder(uid)
            if Compat.dlog then Compat.dlog("border hidden for " .. tostring(uid):sub(1, 8) .. ": " .. hid) end
            task.wait(0.4)
            hideBorder(uid)
            task.wait(1)
            hideBorder(uid)
        end)
    end
    local function restoreBorders()
        for uid, st in pairs(hiddenBorder) do
            if isOut(uid) then
                for _, c in ipairs(st.conns) do pcall(function() c:Disconnect() end) end
                for x in pairs(st.objs) do if x.Parent then x.Visible = true end end
                hiddenBorder[uid] = nil
            end
        end
    end
    table.insert(Compat.equipHandlers, function()
        if #awayList == 0 then return end
        task.delay(0.3, function() restoreBorders(); sweepAway() end)
        task.delay(1.2, sweepAway)
    end)

    -- small event log (kept so the pet fixes can still note what they did; nothing is shown)
    local dlogBuf = {}
    Compat.dlog = function(msg)
        dlogBuf[#dlogBuf + 1] = string.format("%.1f %s", os.clock(), tostring(msg):sub(1, 220))
        if #dlogBuf > 60 then table.remove(dlogBuf, 1) end
    end
    do
        local RSvc = game:GetService("RunService")
        -- safety net: the game moves the ridden pet from my Humanoid.MoveDirection. If I hold WASD but that stays zero
        -- (something swallowed the input), drive the pet's humanoid from the keys + camera myself. Only acts in that broken case.
        -- a transforming pet (Cryptid) has one "RidePosition" per form, each on that form's own root bone (Torso / Goat_Torso / Coyote_Torso /
        -- FinalForm_Torso). Only the bone of the CURRENT form is animated by that form's tricks, so the seat must sit on it: before, the rider was
        -- always attached to the first one found (the original form's), so in every other form the rider stayed frozen while the pet did its trick.
        Compat.seatForForm = function(petModel)
            local best
            pcall(function()
                local uid
                for u, pt in pairs(activePets) do if pt.model == petModel then uid = u break end end
                local id = uid and activePets[uid].data and activePets[uid].data.id
                local def = id and KindDB[id]
                local tp = def and def.transforming_pet
                if not (tp and tp.forms) then return end
                local pm = petModel:FindFirstChild("PetModel") or petModel
                local form = pm:GetAttribute("TransformingPetForm") or petModel:GetAttribute("TransformingPetForm") or tp.default_form
                local f = tp.forms[form]
                local bone = f and f.root_bone
                if not bone then return end
                for _, d in ipairs(Compat.descOf(petModel)) do -- FASE 1: cached descendants (checked every 0.2 s while riding)
                    if d.Name == "RidePosition" and d.Parent and d.Parent.Name == bone then best = d break end
                end
            end)
            return best
        end
        do
            local lastSeatCheck = 0
            Compat.track(RSvc.Heartbeat:Connect(function()
                if not mountedPet then return end
                local t = os.clock()
                if t - lastSeatCheck < 0.2 then return end
                lastSeatCheck = t
                pcall(function()
                    local pet = activePets[mountedPet]
                    local m = pet and pet.model
                    if not m then return end
                    local seat = Compat.seatForForm(m)
                    local att = m:FindFirstChild("SourceAttachment", true)
                    if seat and att and att.Parent ~= seat then
                        att.Parent = seat
                    end
                end)
            end))
        end
        do
            local UISf = game:GetService("UserInputService")
            local brokenSince = nil
            Compat.track(RSvc.Stepped:Connect(function()
                if not mountedPet then brokenSince = nil return end
                local pet = activePets[mountedPet]
                local m = pet and pet.model
                local c = LocalPlayer.Character
                local hum = c and c:FindFirstChildOfClass("Humanoid")
                if not (m and hum and hum.Sit) then brokenSince = nil return end
                -- seen in a deep dump: after the pet transforms while I ride it, the game leaves the pet's WalkSpeed at 0 and the pet
                -- ignores my input for good ("anchored"). The game's mount controller normally writes 22 every frame; when the pet's
                -- speed is dead but I am steering, write speed + direction myself (before physics, every frame)
                do
                    local ph0 = m:FindFirstChildWhichIsA("Humanoid", true)
                    if ph0 and hum.MoveDirection.Magnitude > 0.1 and (ph0.WalkSpeed < 5 or ph0.MoveDirection.Magnitude < 0.05) then
                        local transforming = false
                        pcall(function()
                            local ent = Compat.entityOf and Compat.entityOf(mountedPet, m)
                            local tr = ent and ent.active_performances and ent.active_performances.Transform
                            transforming = tr and tr.state and tr.state.is_transforming or false
                        end)
                        if not transforming then
                            pcall(function() ph0.WalkSpeed = 22 ph0:Move(hum.MoveDirection) end)
                            return
                        end
                    end
                end
                if UISf:GetFocusedTextBox() then brokenSince = nil return end
                local x = (UISf:IsKeyDown(Enum.KeyCode.D) and 1 or 0) - (UISf:IsKeyDown(Enum.KeyCode.A) and 1 or 0)
                local z = (UISf:IsKeyDown(Enum.KeyCode.S) and 1 or 0) - (UISf:IsKeyDown(Enum.KeyCode.W) and 1 or 0)
                if (x == 0 and z == 0) or hum.MoveDirection.Magnitude > 0.1 then brokenSince = nil return end
                brokenSince = brokenSince or os.clock()
                if os.clock() - brokenSince < 0.3 then return end
                local cam = workspace.CurrentCamera
                if not cam then return end
                local look = cam.CFrame.LookVector
                local fwd = Vector3.new(look.X, 0, look.Z)
                if fwd.Magnitude < 0.01 then return end
                fwd = fwd.Unit
                local right = Vector3.new(-fwd.Z, 0, fwd.X)
                local dir = right * x + fwd * (-z)
                if dir.Magnitude < 0.01 then return end
                local ph = m:FindFirstChildWhichIsA("Humanoid", true)
                if ph then
                    pcall(function() ph:Move(dir.Unit) end)
                end
            end))
        end
    end
    -- ===== transforming pets (Cryptid): keep the chosen form for spawned pets =====
    -- the form comes from char_wrapper.transform_mode, which is rebuilt (back to nil -> first form) whenever the game refreshes the
    -- equipped-pet data; so the mode the player picked is remembered here and written back every time the game asks for the form
    Compat.transformModes = Compat.transformModes or {}
    task.spawn(function()
        pcall(function()
            Compat.withIdentity(2, function()
                local PEH = require(game:GetService("ReplicatedStorage"):WaitForChild("Fsys")).load("new:PetEntryHelper")
                if type(PEH) ~= "table" then return end
                -- the game's own function is kept once and every run wraps THAT (never the previous run's wrapper)
                local orig = rawget(PEH, "__PS_orig_get_desired_form") or PEH.get_desired_form
                PEH.__PS_orig_get_desired_form = orig
                PEH.get_desired_form = function(a1, ...)
                    pcall(function()
                        local cw = a1.base and a1.base.char_wrapper
                        local m = cw and Compat.transformModes[cw.pet_unique]
                        if m then cw.transform_mode = m end
                    end)
                    return orig(a1, ...)
                end
            end)
        end)
    end)

    -- second safety net: the game resets wrapper.transform_mode to nil (mounting, refreshes) and the pet falls back to the first form.
    -- once a numeric mode is known, the field is moved behind a metatable that remembers it and ignores writes of nil, so the game can
    -- never clear it (a new number, e.g. from the transform button, is still accepted)
    task.spawn(function()
        pcall(function()
            local CDm = require(game:GetService("ReplicatedStorage"):WaitForChild("Fsys")).load("ClientData")
            local guarded = setmetatable({}, {__mode = "k"})
            local function guard(w, uid, mode)
                local old = getmetatable(w)
                if type(old) == "table" and old.__metatable ~= nil then return end
                local st = {mode = mode}
                local meta = {}
                if old then for k, v in pairs(old) do meta[k] = v end end
                meta.__index = function(t, k)
                    if k == "transform_mode" then return st.mode end
                    local i = old and old.__index
                    if type(i) == "function" then return i(t, k) elseif i ~= nil then return i[k] end
                end
                meta.__newindex = function(t, k, v)
                    if k == "transform_mode" then
                        if v ~= nil then
                            st.mode = v
                            if type(v) == "number" then Compat.transformModes[uid] = v end
                        end
                        return
                    end
                    local ni = old and old.__newindex
                    if type(ni) == "function" then return ni(t, k, v) elseif ni ~= nil then ni[k] = v return end
                    rawset(t, k, v)
                end
                rawset(w, "transform_mode", nil)
                setmetatable(w, meta)
                guarded[w] = true
            end
            Compat.track(game:GetService("RunService").Heartbeat:Connect(function()
                pcall(function()
                    for _, w in pairs(CDm.get("pet_char_wrappers") or {}) do
                        local uid = w.pet_unique
                        -- any transforming pet (Cryptid and the new ones), not just the Cryptid by name
                        local isTP = false
                        pcall(function() local d = KindDB[w.pet_id]; isTP = d and d.transforming_pet ~= nil end)
                        if uid and not guarded[w] and (isTP or tostring(w.pet_id or ""):find("cryptid")) then
                            local m = rawget(w, "transform_mode")
                            if type(m) ~= "number" then m = Compat.transformModes[uid] end
                            if type(m) == "number" then
                                Compat.transformModes[uid] = m
                                guard(w, uid, m)
                            end
                        end
                    end
                end)
            end))
        end)
    end)

    -- no random pet teleports: the game's own Teleporter system (follow too far / path failed / after dismount / stuck) is skipped while
    -- Compat.noTeleport is on. Kept: the rescue when a pet falls out of the world, a failed path or an impassable obstacle, and Pet Studio's own un-freeze recovery (Compat.forceTpUntil).
    Compat.noTeleport = true
    Compat.tpMode = "off"  -- off = no pet teleport at all | stuck = only if stuck | game = game default
    task.spawn(function()
        pcall(function()
            Compat.withIdentity(2, function()
                local mod
                pcall(function() mod = require(game:GetService("ReplicatedStorage"):WaitForChild("Fsys")).load("Teleporter") end)
                if type(mod) ~= "table" or type(mod.step) ~= "function" then
                    mod = nil
                    pcall(function()
                        for _, m in ipairs(getloadedmodules and getloadedmodules() or {}) do
                            if m.Name == "Teleporter" and m:GetFullName():find("PetEntitySystems", 1, true) then mod = require(m) break end
                        end
                    end)
                end
                if type(mod) ~= "table" or type(mod.step) ~= "function" then
                    if Compat.dlog then Compat.dlog("no-teleport: Teleporter module not found") end
                    return
                end
                local orig = rawget(mod, "__PS_orig_step") or mod.step
                mod.__PS_orig_step = orig
                local OT
                pcall(function() OT = require(game:GetService("ReplicatedStorage"):WaitForChild("Fsys")).load("AdoptMeEnums/PetEntities/ObstacleType") end)
                mod.step = function(a1, ...)
                    if Compat.tpMode == "off" then return end
                    if Compat.noTeleport and not (Compat.forceTpUntil and os.clock() < Compat.forceTpUntil) then
                        -- only teleport when really needed: fell out of the world, path failed, or an obstacle it cannot pass / jump
                        local needed, fell = false, false
                        pcall(function()
                            if a1.base.root.Position.Y <= workspace.FallenPartsDestroyHeight + 50 then needed = true; fell = true end
                            if a1.pathfinding and a1.pathfinding.did_path_fail_this_frame then needed = true end
                            local ot = a1.obstacle_detection and a1.obstacle_detection.obstacle_type
                            if OT and ot ~= nil and (ot == OT.Impassable or ot == OT.NotJumpable) then needed = true end
                        end)
                        if not fell then
                            -- recorded: right after putting carried pets down the game's path check failed for a frame and snapped them 6-12 studs.
                            -- So: no teleport for a few seconds after a drop, and an obstacle / failed path must last 1.5 s before it counts.
                            if Compat.noTpGraceUntil and os.clock() < Compat.noTpGraceUntil then return end
                            Compat.tpSince = Compat.tpSince or setmetatable({}, {__mode = "k"})
                            if not needed then Compat.tpSince[a1] = nil return end
                            local t0 = Compat.tpSince[a1]
                            if not t0 then Compat.tpSince[a1] = os.clock() return end
                            if os.clock() - t0 < 1.5 then return end
                        end
                        if not needed then return end
                    end
                    return orig(a1, ...)
                end
                pcall(function()
                    local PEM = require(game:GetService("ReplicatedStorage"):WaitForChild("Fsys")).load("PetEntityManager")
                    if type(PEM) == "table" and type(PEM.mark_for_immediate_teleport) == "function" then
                        local o2 = rawget(PEM, "__PS_orig_mark_for_immediate_teleport") or PEM.mark_for_immediate_teleport
                        PEM.__PS_orig_mark_for_immediate_teleport = o2
                        PEM.mark_for_immediate_teleport = function(...)
                            if Compat.tpMode == "off" then return end
                            return o2(...)
                        end
                    end
                end)
                if Compat.dlog then Compat.dlog("no-teleport: hook installed") end
            end)
        end)
    end)

    -- diagnostics: who ends a ride? (the game's own "exit seat" function is logged with its caller; behaviour is unchanged)
    task.spawn(function()
        pcall(function()
            Compat.withIdentity(2, function()
                local SMC = require(game:GetService("ReplicatedStorage"):WaitForChild("Fsys")).load("StateManagerClient")
                if type(SMC) ~= "table" or type(SMC.exit_seat_states) ~= "function" then return end
                local orig = rawget(SMC, "__PS_orig_exit_seat_states") or SMC.exit_seat_states
                SMC.__PS_orig_exit_seat_states = orig
                SMC.exit_seat_states = function(...)
                    pcall(function()
                        if Compat.dlog then Compat.dlog("game exit_seat_states called; holding=" .. tostring(Compat.isHolding and Compat.isHolding()) .. " by: " .. tostring(debug.traceback("", 2)):gsub("\n", " | "):sub(1, 300)) end
                    end)
                    return orig(...)
                end
            end)
        end)
    end)
    pcall(function()
        petBox.TextXAlignment = Enum.TextXAlignment.Left
        mk("UIPadding", {PaddingLeft = UDim.new(0, 8)}, petBox)
    end)
    -- quiet red Delete row under the solid Spawn button
    pcall(function()
        local wh = Color3.new(1, 1, 1)
        deleteBtn.BackgroundColor3 = C.del:Lerp(wh, 0.84)
        deleteBtn.TextColor3 = C.del:Lerp(Color3.new(0, 0, 0), 0.15)
    end)
    -- window height: name, Mega / Neon / Ride / Fly, Spawn, Delete
    main.Size = UDim2.new(0, 320, 0, 360)
end, function(e) __dbg("[Spawner] Pets layout error: " .. tostring(e)) end)


-- ===== stale pet wrappers: a pet that is put away (or whose model is gone) must not keep a wrapper, or the game errors and equipping stops =====
xpcall(function()
    local function liveOut(uid)
        for _, d in ipairs(equippedList) do if d.unique == uid then return true end end
        return false
    end
    Compat.sweepWrappers = function()
        local dropped = 0
        pcall(function()
            Compat.withIdentity(2, function()
                updateData("pet_char_wrappers", function(w)
                    local keep = {}
                    for _, v in ipairs(w) do
                        local u = v.pet_unique
                        local mine = type(u) == "string" and activePets[u] ~= nil
                        local bad = mine and (not liveOut(u) or not v.char or not v.char:IsDescendantOf(game))
                        if bad then dropped = dropped + 1 else keep[#keep + 1] = v end
                    end
                    for i, v in ipairs(keep) do v.unique = i; v.index = i end
                    return keep
                end)
                updateData("pet_state_managers", function(st)
                    local keep = {}
                    for _, v in ipairs(st) do
                        local ch = v.char
                        local mine = false
                        for _, pet in pairs(activePets) do if pet.model == ch or (ch and pet.model == nil and false) then mine = true break end end
                        local gone = ch == nil or (typeof(ch) == "Instance" and not ch:IsDescendantOf(game))
                        if gone and mine == false and v.store_key == "pet_state_managers" and v.is_sitting == false and #v.states == 0 then
                            dropped = dropped + 1
                        else
                            keep[#keep + 1] = v
                        end
                    end
                    return keep
                end)
            end)
        end)
        if dropped > 0 and Compat.dlog then Compat.dlog("swept " .. dropped .. " stale wrapper/state entries") end
    end
    table.insert(Compat.equipHandlers, function()
        for _, dl in ipairs({0.2, 1.0, 2.5}) do task.delay(dl, function() pcall(Compat.sweepWrappers) end) end
    end)
end, function(e) __dbg("[Spawner] wrapper sweep error: " .. tostring(e)) end)

-- ===== name-only pets: a typed name that is not in the game becomes a pet with just that name (no model) =====
xpcall(function()
    Compat.makeCustomPet = function(name)
        name = tostring(name):gsub("^%s+", ""):gsub("%s+$", "")
        if name == "" then return nil end
        local slug = "ps_custom_" .. (name:lower():gsub("[^%w]+", "_"))
        if InventoryDB.pets[slug] and KindDB[slug] then
            pcall(function() InventoryDB.pets[slug].rarity = (Compat.Saved and Compat.Saved.rarity) or "common" end)
            return slug
        end
        local base = InventoryDB.pets.dog
        if type(base) ~= "table" then
            for _, info in pairs(InventoryDB.pets) do if type(info) == "table" then base = info break end end
        end
        if type(base) ~= "table" then return nil end
        local baseKind = KindDB[base.id] or KindDB[base.kind]
        if type(baseKind) ~= "table" then return nil end
        pcall(Compat.unfreeze, InventoryDB.pets)
        pcall(Compat.unfreeze, InventoryDB)
        pcall(Compat.unfreeze, KindDB)
        local okA = pcall(function()
            local e = table.clone(base)
            e.id, e.kind, e.name = slug, slug, name
            e.rarity = (Compat.Saved and Compat.Saved.rarity) or "common"
            -- no logo: blank every image / icon field of the copy
            for k, v in pairs(e) do
                local kl = tostring(k):lower()
                if type(v) == "string" and (kl:find("image") or kl:find("icon")) then e[k] = "" end
            end
            InventoryDB.pets[slug] = e
            local k = table.clone(baseKind)
            if k.id ~= nil then k.id = slug end
            k.kind = slug
            if k.name ~= nil then k.name = name end
            for kk, v in pairs(k) do
                local kl = tostring(kk):lower()
                if type(v) == "string" and (kl:find("image") or kl:find("icon")) then k[kk] = "" end
            end
            KindDB[slug] = k
        end)
        if okA and InventoryDB.pets[slug] and KindDB[slug] then return slug end
        return nil
    end
end, function(e) __dbg("[Spawner] custom pet setup error: " .. tostring(e)) end)

-- name-only pets show no picture in the Backpack: keep their cell's image empty
xpcall(function()
    task.spawn(function()
        while Compat.alive() do
            task.wait(0.8)
            pcall(function()
                local inv = ClientData.get("inventory")
                local bucket = inv and inv.pets
                local bp = UIManager.apps and UIManager.apps.BackpackApp
                local root = bp and bp.instance
                if type(bucket) ~= "table" or not root then return end
                for uid, item in pairs(bucket) do
                    if type(item) == "table" and type(item.id) == "string" and item.id:sub(1, 10) == "ps_custom_" then
                        local cell = root:FindFirstChild(uid, true)
                        if cell then
                            for _, d in ipairs(cell:GetDescendants()) do
                                if d:IsA("ImageLabel") and d.Name:find("ItemImage") and (d.Image ~= "" or d.ImageTransparency < 1) then
                                    d.Image = ""
                                    d.ImageTransparency = 1
                                end
                            end
                        end
                    end
                end
            end)
        end
    end)
end, function(e) __dbg("[Spawner] custom icon setup error: " .. tostring(e)) end)

-- ============ 5. EXTRAS - dragging ============
local dragging, dragStart, startPos = false, nil, nil
main.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        dragging, dragStart, startPos = true, input.Position, main.Position
    end
end)
main.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        dragging = false
    end
end)
Compat.track(UserInputService.InputChanged:Connect(function(input)
    if dragging and not uiBusy and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
        local d = input.Position - dragStart
        main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
    end
end))

showTab("Pets")
-- pets left out by an earlier run of the script become this run's pets (salon / paint / wear keep working after a re-execution)
pcall(function()
    local nA = Compat.adoptOrphans and Compat.adoptOrphans() or 0
    if nA > 0 then
        if Compat.onEquipChanged then pcall(Compat.onEquipChanged) end
        pcall(notify, "Pet Studio", "Adopted " .. nA .. " pet" .. (nA > 1 and "s" or "") .. " from the previous run")
    end
end)

-- K = show / hide the menu (not while typing)
Compat.track(UserInputService.InputBegan:Connect(function(input)
    if not Compat.alive() or input.UserInputType ~= Enum.UserInputType.Keyboard then return end
    if UserInputService:GetFocusedTextBox() then return end
    if input.KeyCode == Enum.KeyCode.K then Compat.runAction("menu") end
end))

__done = true
__dbg("[Spawner] Loaded successfully - GUI is up")

-- Visibility check + rescue
task.delay(1.5, function()
    if not Compat.alive() then return end
    local function where()
        local p = gui.Parent
        return p and p:GetFullName() or "NIL (deleted)"
    end
    __dbg("[Spawner] GUI check: parent=" .. where() .. " pos=" .. tostring(main.AbsolutePosition) .. " size=" .. tostring(main.AbsoluteSize))
    if not gui.Parent or not gui:IsDescendantOf(game) then
        pcall(function() gui.Parent = game:GetService("CoreGui") end)
        if not gui:IsDescendantOf(game) then
            local okH, h = pcall(function() return gethui and gethui() end)
            if okH and typeof(h) == "Instance" then pcall(function() gui.Parent = h end) end
        end
        task.wait(0.5)
        __dbg("[Spawner] GUI now at: " .. where())
    end
end)


end, function(e) return debug.traceback(tostring(e), 2) end)
if not __ok then
    __done = true
    warn(tostring(__err))
    __dbg("[Spawner] ERROR (at " .. tostring(__stage) .. "): " .. tostring(__err))
end
