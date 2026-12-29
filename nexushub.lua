-- ============================================
--  NEXUS LITE (STABLE + INSTANT FIX)
-- ============================================
local Players    = game:GetService("Players")
local RS         = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Lighting   = game:GetService("Lighting")
local LocalPlayer = Players.LocalPlayer

local Config = {
    Enabled      = false,
    Instant      = false,
    Power        = 100,
    PerfectCast  = true,
    Delay        = 1,
    SpeedEnabled = false,
    SpeedValue   = 16,
    JumpEnabled  = false,
    JumpValue    = 50,
    WaterWalk    = false,
    TPEnabled    = false,
    TPPlayer     = nil,
    TPSavedPos   = nil,
    NoClip       = false,
    InfJump      = false,
    FullBright   = false,
    Brightness   = 2,
}

local LoopThread = nil
local SpeedThread = nil
local TPThread = nil
local WaterPart = nil
local waterWalkThread = nil
local noclipConn = nil
local infJumpThread = nil
local fbConn = nil
local fbSaved = nil

-- === Сеть Fisch ===
local Net = require(RS:WaitForChild("packages"):WaitForChild("Net"))
local ReelController = require(RS:WaitForChild("client"):WaitForChild("legacyControllers"):WaitForChild("ReelController"))
local CastRemote   = Net:RemoteFunction("FishingRod/Cast")
local ResetRemote  = Net:RemoteEvent("FishingRod/Reset")
local ShakeRemote  = Net:RemoteEvent("LureShake/Shake")

local function isRod(tool)
    return tool and tool:IsA("Tool") and tool:FindFirstChild("events") ~= nil
end

local function getEquippedRod()
    local char = LocalPlayer.Character
    if not char then return nil end
    local tool = char:FindFirstChildOfClass("Tool")
    return isRod(tool) and tool or nil
end

local function getAnyRod()
    local rod = getEquippedRod()
    if rod then return rod end
    local bp = LocalPlayer:FindFirstChildOfClass("Backpack")
    if not bp then return nil end
    for _, t in ipairs(bp:GetChildren()) do
        if isRod(t) then
            local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
            if hum then
                hum:EquipTool(t)
                local t0 = os.clock()
                while os.clock() - t0 < 2 do
                    rod = getEquippedRod()
                    if rod then return rod end
                    task.wait(0.05)
                end
            end
        end
    end
    return nil
end

RunService.RenderStepped:Connect(function()
    local reel = ReelController.ActiveReel
    if reel and Config.Enabled then
        reel.frozenUntil = math.max(reel.frozenUntil, tick() + 0.25)
        reel.barPosition = reel.fishPosition
        reel.onbar = true
    end
end)

-- ============================================
--  SOLVE REEL
-- ============================================
local function solveReel(reel)
    if not reel then return end
    if Config.Instant then
        -- Моментально: ждём готовности и завершаем
        local t0 = os.clock()
        while not reel.ready and os.clock() - t0 < 2 do
            task.wait(0.01)
        end
        if ReelController.ActiveReel == reel then
            pcall(function() reel:EndMinigame(true) end)
        end
    else
        -- Обычный: не срываем, ждём окончания
        local t0 = os.clock()
        while ReelController.ActiveReel == reel and os.clock() - t0 < 180 do
            task.wait(0.1)
        end
    end
end

-- ============================================
--  AUTOFISH
-- ============================================
local function autofishLoop()
    while Config.Enabled do
        local rod = getAnyRod()
        if not rod then task.wait(0.5) continue end

        -- === INSTANT MODE ===
        if Config.Instant then
            pcall(function() ResetRemote:FireServer() end)
            task.wait(0.05)

            local ok, res = pcall(function()
                return CastRemote:InvokeServer(math.clamp(Config.Power, 0, 100), Config.PerfectCast)
            end)

            if ok and res == true then
                local t0 = os.clock()
                while Config.Enabled and os.clock() - t0 < 3 do
                    if ReelController.ActiveReel then break end
                    task.wait(0.01)
                end

                local reel = ReelController.ActiveReel
                if reel then
                    solveReel(reel)
                end

                pcall(function() ResetRemote:FireServer() end)
                task.wait(0.05)
            else
                task.wait(0.2)
            end
            continue
        end

        -- === ОБЫЧНЫЙ РЕЖИМ ===
        if rod:FindFirstChild("bobber") or (rod.values and rod.values.casted.Value) then
            pcall(function() ResetRemote:FireServer() end)
            task.wait(0.3)
        end

        local ok, res = pcall(function()
            return CastRemote:InvokeServer(math.clamp(Config.Power, 0, 100), Config.PerfectCast)
        end)

        if ok and res == true then
            local t0 = os.clock()
            while Config.Enabled do
                if ReelController.ActiveReel then break end
                if os.clock() - t0 > 150 then break end
                if not getEquippedRod() then break end
                if LocalPlayer.PlayerGui:FindFirstChild("shakeui") then
                    pcall(function() ShakeRemote:FireServer() end)
                    task.wait(0.3)
                else
                    task.wait(0.1)
                end
            end

            solveReel(ReelController.ActiveReel)
            task.wait(Config.Delay + math.random() * 0.5)
        else
            task.wait(2)
        end
    end
end

local function setEnabled(state)
    Config.Enabled = state
    if state then
        if not LoopThread or coroutine.status(LoopThread) == "dead" then
            LoopThread = task.spawn(autofishLoop)
        end
    end
end

-- ============================================
--  SPEED + JUMP
-- ============================================
local function applyMove()
    local char = LocalPlayer.Character
    if not char then return end
    local hum = char:FindFirstChildOfClass("Humanoid")
    if not hum then return end
    if Config.SpeedEnabled then hum.WalkSpeed = Config.SpeedValue else hum.WalkSpeed = 16 end
    if Config.JumpEnabled then
        hum.UseJumpPower = true
        hum.JumpPower = Config.JumpValue
    else
        hum.UseJumpPower = false
        hum.JumpHeight = 7.2
    end
end

local function startMoveLoop()
    if SpeedThread and coroutine.status(SpeedThread) ~= "dead" then return end
    SpeedThread = task.spawn(function()
        while Config.SpeedEnabled or Config.JumpEnabled do
            pcall(applyMove)
            task.wait(0.1)
        end
        local char = LocalPlayer.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if hum then
            pcall(function()
                hum.WalkSpeed = 16
                hum.UseJumpPower = false
                hum.JumpHeight = 7.2
            end)
        end
    end)
end

-- ============================================
--  INFINITE JUMP
-- ============================================
local function startInfJump()
    if infJumpThread and coroutine.status(infJumpThread) ~= "dead" then return end
    infJumpThread = task.spawn(function()
        while Config.InfJump do
            local char = LocalPlayer.Character
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            local root = char and char:FindFirstChild("HumanoidRootPart")
            if hum and root then
                local state = hum:GetState()
                if (state == Enum.HumanoidStateType.Freefall
                   or state == Enum.HumanoidStateType.Jumping)
                   and root.Position.Y < 200 then
                    hum:ChangeState(Enum.HumanoidStateType.Jumping)
                end
            end
            task.wait(0.05)
        end
    end)
end

local function stopInfJump()
    Config.InfJump = false
end

-- ============================================
--  NOCLIP
-- ============================================
local function startNoClip()
    if noclipConn then return end
    noclipConn = RunService.Stepped:Connect(function()
        if not Config.NoClip then return end
        local char = LocalPlayer.Character
        if not char then return end
        for _, v in ipairs(char:GetDescendants()) do
            if v:IsA("BasePart") and v.CanCollide then
                v.CanCollide = false
            end
        end
    end)
end

local function stopNoClip()
    if noclipConn then
        noclipConn:Disconnect()
        noclipConn = nil
    end
    local char = LocalPlayer.Character
    if char then
        for _, v in ipairs(char:GetDescendants()) do
            if v:IsA("BasePart") then
                pcall(function() v.CanCollide = true end)
            end
        end
    end
end

-- ============================================
--  FULLBRIGHT
-- ============================================
local function applyFullBright()
    if not Config.FullBright then return end
    pcall(function()
        Lighting.Brightness = Config.Brightness
        Lighting.Ambient = Color3.fromRGB(255, 255, 255)
        Lighting.OutdoorAmbient = Color3.fromRGB(255, 255, 255)
        Lighting.FogEnd = 1000000
        Lighting.GlobalShadows = false
        Lighting.ClockTime = 12
        Lighting.GeographicLatitude = 0
    end)
    for _, v in ipairs(Lighting:GetChildren()) do
        if v:IsA("PostEffect") or v:IsA("Atmosphere") then
            pcall(function() v.Enabled = false end)
        end
    end
end

local function startFullBright()
    if fbConn then return end
    if not fbSaved then
        fbSaved = {
            Brightness = Lighting.Brightness,
            Ambient = Lighting.Ambient,
            OutdoorAmbient = Lighting.OutdoorAmbient,
            FogEnd = Lighting.FogEnd,
            GlobalShadows = Lighting.GlobalShadows,
            ClockTime = Lighting.ClockTime,
        }
    end
    applyFullBright()
    fbConn = RunService.Heartbeat:Connect(function()
        if Config.FullBright then
            pcall(applyFullBright)
        end
    end)
end

local function stopFullBright()
    Config.FullBright = false
    if fbConn then
        fbConn:Disconnect()
        fbConn = nil
    end
    if fbSaved then
        pcall(function()
            Lighting.Brightness = fbSaved.Brightness
            Lighting.Ambient = fbSaved.Ambient
            Lighting.OutdoorAmbient = fbSaved.OutdoorAmbient
            Lighting.FogEnd = fbSaved.FogEnd
            Lighting.GlobalShadows = fbSaved.GlobalShadows
            Lighting.ClockTime = fbSaved.ClockTime
        end)
        fbSaved = nil
    end
    for _, v in ipairs(Lighting:GetChildren()) do
        if v:IsA("PostEffect") or v:IsA("Atmosphere") then
            pcall(function() v.Enabled = true end)
        end
    end
end

-- ============================================
--  WATER WALK
-- ============================================
local function isWaterBelow(pos)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = { LocalPlayer.Character, WaterPart }
    local result = workspace:Raycast(pos, Vector3.new(0, -100, 0), params)
    if result and result.Instance then
        local inst = result.Instance
        if inst.Material == Enum.Material.Water then return true end
        if inst:IsA("Terrain") then return true end
    end
    return false
end

local function startWaterWalk()
    if waterWalkThread and coroutine.status(waterWalkThread) ~= "dead" then return end
    if not WaterPart then
        local part = Instance.new("Part")
        part.Name = "WaterWalkPart"
        part.Size = Vector3.new(10, 1, 10)
        part.Anchored = true
        part.CanCollide = true
        part.Transparency = 1
        part.CanTouch = false
        part.CanQuery = false
        part.Parent = workspace
        WaterPart = part
    end
    waterWalkThread = task.spawn(function()
        while Config.WaterWalk do
            local char = LocalPlayer.Character
            local root = char and char:FindFirstChild("HumanoidRootPart")
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            if root and hum and WaterPart then
                local pos = root.Position
                local state = hum:GetState()
                local inAir = (state == Enum.HumanoidStateType.Freefall or state == Enum.HumanoidStateType.Jumping)
                local water = isWaterBelow(pos - Vector3.new(0, 2, 0))
                if water and not inAir then
                    WaterPart.CanCollide = true
                    WaterPart.CFrame = CFrame.new(pos.X, pos.Y - 3.5, pos.Z)
                else
                    WaterPart.CanCollide = false
                    WaterPart.CFrame = CFrame.new(0, -500, 0)
                end
            end
            task.wait()
        end
        if WaterPart then WaterPart:Destroy(); WaterPart = nil end
    end)
end

local function stopWaterWalk()
    Config.WaterWalk = false
    if WaterPart then WaterPart:Destroy(); WaterPart = nil end
    waterWalkThread = nil
end

-- ============================================
--  TELEPORT
-- ============================================
local function getCharRoot()
    local char = LocalPlayer.Character
    return char and char:FindFirstChild("HumanoidRootPart") or nil
end

local function tpToCFrame(cf)
    local root = getCharRoot()
    if not root then return false end
    pcall(function() root.CFrame = cf end)
    return true
end

local function tpToPlayer(player)
    if not player or player == LocalPlayer then return false end
    if not player.Parent then return false end
    local char = player.Character
    if not char then return false end
    local root = char:FindFirstChild("HumanoidRootPart")
    if not root then return false end
    return tpToCFrame(root.CFrame + Vector3.new(0, 3, 0))
end

local function startTPLoop()
    if TPThread and coroutine.status(TPThread) ~= "dead" then return end
    TPThread = task.spawn(function()
        while Config.TPEnabled do
            if Config.TPPlayer and Config.TPPlayer.Parent then
                pcall(tpToPlayer, Config.TPPlayer)
            end
            task.wait(0.2)
        end
    end)
end

local function getPlayerList()
    local list = {}
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LocalPlayer then table.insert(list, p.Name) end
    end
    return list
end

local function findPlayerByName(name)
    for _, p in ipairs(Players:GetPlayers()) do
        if p.Name == name then return p end
    end
    return nil
end

-- ============================================
--  ISLANDS
-- ============================================
local ISLANDS = {
    { name = "Vertigo", cf = CFrame.new(-110, -515, 1035) },
}

local function tpToIsland(island)
    if island.cf then
        tpToCFrame(island.cf)
        print("[TP] остров: " .. island.name)
    end
end

-- ============================================
--  UI (WindUI)
-- ============================================
local WindUI = loadstring(game:HttpGet("https://raw.githubusercontent.com/Footagesus/WindUI/main/dist/main.lua"))()
local Window = WindUI:CreateWindow({
    Title  = "NEXUS LITE",
    Icon   = "zap",
    Theme  = "Dark",
    ToggleKey = Enum.KeyCode.RightShift,
    OpenButton = {
        Title = "NEXUS LITE",
        Enabled = true,
        Draggable = true,
        OnlyMobile = false,
        CornerRadius = UDim.new(1, 0),
        Color = ColorSequence.new(Color3.fromHex("#7c3aed"), Color3.fromHex("#06b6d4")),
    },
})

-- Fishing
local FishingTab = Window:Tab({ Title = "Fishing", Icon = "fish" })
FishingTab:Toggle({ Title = "Auto Fish", Value = false, Callback = setEnabled })
FishingTab:Toggle({ Title = "Instant Mode", Value = false, Callback = function(v) Config.Instant = v end })
FishingTab:Slider({ Title = "Cast Power", Step = 1, Value = { Min = 16, Max = 100, Default = 100 }, Callback = function(v) Config.Power = v end })
FishingTab:Toggle({ Title = "Perfect Cast", Value = true, Callback = function(v) Config.PerfectCast = v end })
FishingTab:Slider({ Title = "Recast Delay", Step = 0.5, Value = { Min = 0, Max = 10, Default = 1 }, Callback = function(v) Config.Delay = v end })
FishingTab:Button({ Title = "Reset Bobber", Callback = function() pcall(function() ResetRemote:FireServer() end) end })

-- Movement
local MoveTab = Window:Tab({ Title = "Movement", Icon = "running" })
MoveTab:Toggle({ Title = "Speed Hack", Value = false, Callback = function(v) Config.SpeedEnabled = v; if v then startMoveLoop() else pcall(applyMove) end end })
MoveTab:Slider({ Title = "WalkSpeed", Step = 1, Value = { Min = 16, Max = 200, Default = 16 }, Callback = function(v) Config.SpeedValue = v; if Config.SpeedEnabled then pcall(applyMove) end end })
MoveTab:Toggle({ Title = "Jump Hack", Value = false, Callback = function(v) Config.JumpEnabled = v; if v then startMoveLoop() else pcall(applyMove) end end })
MoveTab:Slider({ Title = "JumpPower", Step = 5, Value = { Min = 50, Max = 500, Default = 50 }, Callback = function(v) Config.JumpValue = v; if Config.JumpEnabled then pcall(applyMove) end end })
MoveTab:Toggle({ Title = "Infinite Jump", Value = false, Callback = function(v) Config.InfJump = v; if v then startInfJump() else stopInfJump() end end })
MoveTab:Toggle({ Title = "NoClip", Value = false, Callback = function(v) Config.NoClip = v; if v then startNoClip() else stopNoClip() end end })
MoveTab:Toggle({ Title = "Water Walk", Value = false, Callback = function(v) Config.WaterWalk = v; if v then startWaterWalk() else stopWaterWalk() end end })

-- Visuals
local VisualsTab = Window:Tab({ Title = "Visuals", Icon = "sun" })
VisualsTab:Toggle({ Title = "Full Bright", Value = false, Callback = function(v) Config.FullBright = v; if v then startFullBright() else stopFullBright() end end })
VisualsTab:Slider({ Title = "Brightness", Step = 0.5, Value = { Min = 0, Max = 10, Default = 2 }, Callback = function(v) Config.Brightness = v; if Config.FullBright then pcall(applyFullBright) end end })

-- Islands
local IslandsTab = Window:Tab({ Title = "Islands", Icon = "map" })
for _, island in ipairs(ISLANDS) do
    IslandsTab:Button({
        Title = island.name,
        Callback = function() tpToIsland(island) end,
    })
end
IslandsTab:Button({
    Title = "Запомнить текущую позицию",
    Callback = function()
        local root = getCharRoot()
        if root then
            local p = root.CFrame.Position
            print(string.format("Текущая позиция: %.1f, %.1f, %.1f", p.X, p.Y, p.Z))
        end
    end,
})

-- TP
local TPTab = Window:Tab({ Title = "TP", Icon = "map-pin" })
TPTab:Toggle({ Title = "Авто-ТП к игроку", Value = false, Callback = function(v) Config.TPEnabled = v; if v then startTPLoop() end end })
TPTab:Dropdown({ Title = "Выбрать игрока", Values = getPlayerList(), Value = nil, Callback = function(v) local p = findPlayerByName(v); Config.TPPlayer = p; if p then tpToPlayer(p); print("[TP] телепорт к " .. p.Name) end end })
TPTab:Button({ Title = "Обновить список игроков", Callback = function() print("[TP] игроки: " .. table.concat(getPlayerList(), ", ")) end })
TPTab:Button({ Title = "Телепорт к выбранному", Callback = function() if Config.TPPlayer then tpToPlayer(Config.TPPlayer); print("[TP] телепорт к " .. Config.TPPlayer.Name) else warn("[TP] игрок не выбран") end end })
TPTab:Button({ Title = "Сохранить позицию", Callback = function() local root = getCharRoot(); if root then Config.TPSavedPos = root.CFrame; print("[TP] сохранено") end end })
TPTab:Button({ Title = "Вернуться к сохранённой", Callback = function() if Config.TPSavedPos then tpToCFrame(Config.TPSavedPos); print("[TP] вернулся") else warn("[TP] не сохранено") end end })
TPTab:Button({ Title = "Выключить авто-ТП", Callback = function() Config.TPEnabled = false; print("[TP] выкл")
