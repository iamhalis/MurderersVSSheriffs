-- MiniPvpFps.lua — Standalone: Boost FPS + Auto Aimbot (Select Player) + Hitbox + Highlight ESP + Logo Toggle
-- Clean, lightweight, zero external UI/key dependencies.

local genv = typeof(getgenv) == "function" and getgenv() or _G
if type(genv.__MINI_PVP_FPS_CLEANUP) == "function" then
    pcall(genv.__MINI_PVP_FPS_CLEANUP)
end

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Lighting = game:GetService("Lighting")

local LocalPlayer = Players.LocalPlayer
while not LocalPlayer do
    task.wait()
    LocalPlayer = Players.LocalPlayer
end

local GuiRoot = (typeof(gethui) == "function" and pcall(gethui) and gethui()) or game:GetService("CoreGui")

local LOGO_IMAGE = "rbxassetid://93595762651250"
local HITBOX_COLOR = Color3.fromRGB(0, 170, 255)
local HITBOX_MATERIAL = Enum.Material.Neon
local ESP_COLOR = Color3.fromRGB(255, 80, 80)
local ESP_SELECTED_COLOR = Color3.fromRGB(255, 215, 64)

local State = {
    BoostFps = false,
    AutoAimbot = false,
    AimMethod = "Select Player", -- "Select Player" | "Target nearest Player" | "Target lowest HP Player"
    LowHpRange = 350,
    SelectedPlayer = nil,
    EspPlayer = false,
    Hitbox = false,
    HitboxSize = 6,
    HitboxTransparency = 0.5,
    Destroyed = false,
    Connections = {},
    PlayerCharConns = {},
    EspEntries = {},
    OriginalRoots = {},
    WorldOriginConn = nil,
}

genv.__MINI_AIMBOT_STATE = State

local function addConn(conn)
    if conn then
        table.insert(State.Connections, conn)
    end
    return conn
end

local function getLocalRoot()
    local char = LocalPlayer.Character
    return char and char:FindFirstChild("HumanoidRootPart")
end

local function getPlayerCharacter(player)
    if not player then
        return nil
    end
    local chars = workspace:FindFirstChild("Characters")
    local char = chars and chars:FindFirstChild(player.Name)
    if not char then
        char = player.Character
    end
    return char
end

local function isEnemyPlayer(player)
    if not player or player == LocalPlayer then
        return false
    end
    local myTeam = LocalPlayer.Team
    local theirTeam = player.Team
    local marines = game:GetService("Teams"):FindFirstChild("Marines")
    if marines and myTeam == marines and theirTeam == marines then
        return false
    end
    return true
end

local function getAimbotTarget()
    if State.AimMethod == "Select Player" then
        if not State.SelectedPlayer or State.SelectedPlayer == "" then
            return nil
        end
        local plr = Players:FindFirstChild(State.SelectedPlayer)
        local char = getPlayerCharacter(plr)
        if not char then
            return nil
        end
        local root = char:FindFirstChild("HumanoidRootPart")
        local hum = char:FindFirstChildOfClass("Humanoid")
        if root and hum and hum.Health > 0 then
            return char, root, hum
        end
        return nil
    end

    local localRoot = getLocalRoot()
    if not localRoot then
        return nil
    end

    local lowestMode = (State.AimMethod == "Target lowest HP Player")
    local bestNearestDist = math.huge
    local nearestChar, nearestRoot, nearestHum
    local bestLowHp = math.huge
    local lowChar, lowRoot, lowHum

    for _, plr in ipairs(Players:GetPlayers()) do
        if isEnemyPlayer(plr) then
            local char = getPlayerCharacter(plr)
            local root = char and char:FindFirstChild("HumanoidRootPart")
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            if root and hum and hum.Health > 0 then
                local dist = (localRoot.Position - root.Position).Magnitude
                if dist < bestNearestDist then
                    bestNearestDist = dist
                    nearestChar, nearestRoot, nearestHum = char, root, hum
                end
                if lowestMode and dist <= State.LowHpRange and hum.Health < bestLowHp then
                    bestLowHp = hum.Health
                    lowChar, lowRoot, lowHum = char, root, hum
                end
            end
        end
    end

    if lowChar then
        return lowChar, lowRoot, lowHum
    end
    return nearestChar, nearestRoot, nearestHum
end

-- Setup Blox Fruits Mouse & Remote/CombatUtil hooks once
local MouseModule
pcall(function()
    local m = ReplicatedStorage:FindFirstChild("Mouse")
    if m then
        MouseModule = require(m)
    end
end)

if not genv.__MINI_AIMBOT_HOOKED then
    genv.__MINI_AIMBOT_HOOKED = true

    if typeof(getrawmetatable) == "function" and typeof(setreadonly) == "function"
        and typeof(newcclosure) == "function" and typeof(getnamecallmethod) == "function"
    then
        pcall(function()
            local mt = getrawmetatable(game)
            local oldNamecall = mt.__namecall
            setreadonly(mt, false)
            mt.__namecall = newcclosure(function(self, ...)
                local method = getnamecallmethod()
                local curState = genv.__MINI_AIMBOT_STATE
                if method == "FireServer" and self and self.Name == "RemoteEvent"
                    and curState and not curState.Destroyed and curState.AutoAimbot
                    and genv.AimPos and tostring(genv.AimPos.X) ~= "nan"
                then
                    local args = { ... }
                    if #args == 1 then
                        if typeof(args[1]) == "Vector3" then
                            args[1] = genv.AimPos.Position
                            return oldNamecall(self, unpack(args))
                        elseif typeof(args[1]) == "CFrame" then
                            args[1] = genv.AimPos
                            return oldNamecall(self, unpack(args))
                        end
                    end
                end
                return oldNamecall(self, ...)
            end)
            setreadonly(mt, true)
        end)
    end

    task.spawn(function()
        local modules = ReplicatedStorage:FindFirstChild("Modules")
        local cuMod = modules and modules:FindFirstChild("CombatUtil")
        if cuMod then
            pcall(function()
                local CombatUtil = require(cuMod)
                if type(CombatUtil) == "table" and type(CombatUtil.GetTargetPosition) == "function" then
                    local oldGetTarget = CombatUtil.GetTargetPosition
                    CombatUtil.GetTargetPosition = function(...)
                        local curState = genv.__MINI_AIMBOT_STATE
                        if curState and not curState.Destroyed and curState.AutoAimbot then
                            local _, root = getAimbotTarget()
                            if root then
                                return root.Position
                            end
                        end
                        return oldGetTarget(...)
                    end
                end
            end)
        end
    end)
end

-- Boost FPS implementation
local function applyBoostFps()
    task.spawn(function()
        pcall(function()
            local terrain = workspace:FindFirstChildOfClass("Terrain")
            if terrain then
                terrain.WaterWaveSize = 0
                terrain.WaterWaveSpeed = 0
                terrain.WaterReflectance = 0
                terrain.WaterTransparency = 0
            end
            Lighting.GlobalShadows = false
            Lighting.FogEnd = 9000000000
            Lighting.Brightness = 1
            Lighting.ClockTime = 14
            Lighting.OutdoorAmbient = Color3.fromRGB(128, 128, 128)
            for _, child in ipairs(Lighting:GetChildren()) do
                if child:IsA("Sky") then
                    child:Destroy()
                elseif child:IsA("BlurEffect") or child:IsA("SunRaysEffect") or child:IsA("ColorCorrectionEffect")
                    or child:IsA("BloomEffect") or child:IsA("DepthOfFieldEffect")
                then
                    child.Enabled = false
                end
            end
            Lighting.SkyboxBk = ""
            Lighting.SkyboxDn = ""
            Lighting.SkyboxFt = ""
            Lighting.SkyboxLf = ""
            Lighting.SkyboxRt = ""
            Lighting.SkyboxUp = ""
        end)

        pcall(function()
            settings().Rendering.QualityLevel = Enum.QualityLevel.Level01
        end)

        local smoothPlastic = Enum.Material.SmoothPlastic
        local plastic = Enum.Material.Plastic
        local count = 0

        local function simplifyInstance(inst)
            if inst:IsA("BasePart") and inst.Name == "HumanoidRootPart" and State.Hitbox then
                return
            end
            if inst:IsA("MeshPart") then
                inst.Material = plastic
                inst.Reflectance = 0
                pcall(function()
                    inst.TextureID = ""
                end)
            elseif inst:IsA("BasePart") then
                inst.Material = smoothPlastic
                inst.Reflectance = 0
            elseif inst:IsA("Decal") or inst:IsA("Texture") then
                if inst:GetAttribute("Offset") then
                    return
                end
                inst.Transparency = 1
            elseif inst:IsA("ParticleEmitter") or inst:IsA("Trail") then
                if inst.Parent and inst.Parent.Name ~= "RelicFire" then
                    inst.Lifetime = NumberRange.new(0)
                    inst.Enabled = false
                end
            elseif inst:IsA("Explosion") then
                inst.BlastPressure = 1
                inst.BlastRadius = 1
            elseif inst:IsA("Fire") or inst:IsA("SpotLight") or inst:IsA("Smoke") or inst:IsA("Sparkles") then
                inst.Enabled = false
            end
        end

        for _, container in ipairs({ workspace:FindFirstChild("Map"), ReplicatedStorage:FindFirstChild("Unloaded"), workspace }) do
            if container and not State.Destroyed and State.BoostFps then
                for _, desc in ipairs(container:GetDescendants()) do
                    if State.Destroyed or not State.BoostFps then
                        return
                    end
                    pcall(simplifyInstance, desc)
                    count += 1
                    if count % 400 == 0 then
                        task.wait()
                    end
                end
            end
        end

        pcall(function()
            local ps = LocalPlayer:FindFirstChild("PlayerScripts")
            local actor = ps and ps:FindFirstChild("OptimizerClientActor")
            if actor then
                actor:SendMessage("Optimize", true)
            end
        end)

        local worldOrigin = workspace:FindFirstChild("_WorldOrigin")
        if worldOrigin and not State.WorldOriginConn and State.BoostFps and not State.Destroyed then
            State.WorldOriginConn = addConn(worldOrigin.DescendantAdded:Connect(function(desc)
                if not State.BoostFps or State.Destroyed then
                    return
                end
                pcall(function()
                    if desc:IsA("BasePart") then
                        desc.Transparency = 1
                        desc.Material = plastic
                        desc.Reflectance = 0
                    elseif desc:IsA("Decal") or desc:IsA("Texture") then
                        desc.Transparency = 1
                    elseif (desc:IsA("ParticleEmitter") or desc:IsA("Trail")) and desc.Parent and desc.Parent.Name ~= "RelicFire" then
                        desc.Enabled = false
                    end
                end)
            end))
        end
    end)
end

-- Hitbox implementation (from user script)
local function applyHitbox(player, character)
    if State.Destroyed or not State.Hitbox or not player or player == LocalPlayer then
        return
    end
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not root or not root:IsA("BasePart") then
        return
    end
    if not State.OriginalRoots[root] then
        State.OriginalRoots[root] = {
            Size = root.Size,
            Transparency = root.Transparency,
            Color = root.Color,
            Material = root.Material,
            CanCollide = root.CanCollide,
        }
    end
    root.Size = Vector3.new(State.HitboxSize, State.HitboxSize, State.HitboxSize)
    root.Transparency = State.HitboxTransparency
    root.Color = HITBOX_COLOR
    root.Material = HITBOX_MATERIAL
    root.CanCollide = false
end

local function restoreAllHitboxes()
    for root, orig in pairs(State.OriginalRoots) do
        if root and root.Parent then
            pcall(function()
                root.Size = orig.Size
                root.Transparency = orig.Transparency
                root.Color = orig.Color
                root.Material = orig.Material
                root.CanCollide = orig.CanCollide
            end)
        end
        State.OriginalRoots[root] = nil
    end
end

local function refreshAllHitboxes()
    if not State.Hitbox then
        restoreAllHitboxes()
        return
    end
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer then
            local char = getPlayerCharacter(plr)
            if char then
                applyHitbox(plr, char)
            end
        end
    end
end

-- ESP Player implementation (Highlight style)
local function clearAllEsp()
    for plr, hl in pairs(State.EspEntries) do
        if hl then
            pcall(function()
                hl:Destroy()
            end)
        end
        State.EspEntries[plr] = nil
    end
end

local function applyHighlightEsp(player, character)
    if State.Destroyed or not player or player == LocalPlayer or not character then
        return
    end
    local hl = State.EspEntries[player]
    if hl and (not hl.Parent or hl.Parent ~= character) then
        pcall(function()
            hl:Destroy()
        end)
        hl = nil
    end
    if not hl then
        hl = character:FindFirstChild("MiniPlayerHighlight")
    end
    if not hl then
        hl = Instance.new("Highlight")
        hl.Name = "MiniPlayerHighlight"
        hl.OutlineColor = Color3.new(1, 1, 1)
        hl.FillTransparency = 0.5
        hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
        hl.Parent = character
    end
    hl.FillColor = (State.SelectedPlayer == player.Name) and ESP_SELECTED_COLOR or ESP_COLOR
    hl.Enabled = State.EspPlayer
    State.EspEntries[player] = hl
end

local function updateEspPlayers()
    if not State.EspPlayer or State.Destroyed then
        clearAllEsp()
        return
    end

    local activePlayers = {}
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer then
            activePlayers[plr] = true
            local char = getPlayerCharacter(plr)
            if char then
                applyHighlightEsp(plr, char)
            elseif State.EspEntries[plr] then
                pcall(function()
                    State.EspEntries[plr]:Destroy()
                end)
                State.EspEntries[plr] = nil
            end
        end
    end

    for plr, hl in pairs(State.EspEntries) do
        if not activePlayers[plr] then
            if hl then
                pcall(function()
                    hl:Destroy()
                end)
            end
            State.EspEntries[plr] = nil
        end
    end
end

local function bindPlayerCharacter(plr)
    if plr == LocalPlayer then
        return
    end
    if State.PlayerCharConns[plr] then
        pcall(function()
            State.PlayerCharConns[plr]:Disconnect()
        end)
        State.PlayerCharConns[plr] = nil
    end
    local function onChar(char)
        task.defer(function()
            if State.Destroyed then
                return
            end
            if State.Hitbox then
                applyHitbox(plr, char)
            end
            if State.EspPlayer then
                applyHighlightEsp(plr, char)
            end
        end)
    end
    local existing = getPlayerCharacter(plr)
    if existing then
        onChar(existing)
    end
    State.PlayerCharConns[plr] = addConn(plr.CharacterAdded:Connect(onChar))
end

for _, plr in ipairs(Players:GetPlayers()) do
    bindPlayerCharacter(plr)
end

-- Build compact UI + circular draggable Logo toggle
local gui = Instance.new("ScreenGui")
gui.Name = "MiniPvpFpsGui"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = GuiRoot

local logoBtn = Instance.new("ImageButton")
logoBtn.Name = "LogoToggle"
logoBtn.Size = UDim2.new(0, 64, 0, 64)
logoBtn.Position = UDim2.new(0, 40, 0, 40)
logoBtn.BackgroundColor3 = Color3.fromRGB(20, 23, 30)
logoBtn.BackgroundTransparency = 0.2
logoBtn.Image = LOGO_IMAGE
logoBtn.BorderSizePixel = 0
logoBtn.Parent = gui
Instance.new("UICorner", logoBtn).CornerRadius = UDim.new(1, 0)

local main = Instance.new("Frame")
main.Size = UDim2.new(0, 290, 0, 404)
main.Position = UDim2.new(0, 120, 0.5, -202)
main.BackgroundColor3 = Color3.fromRGB(20, 23, 30)
main.BorderSizePixel = 0
main.Parent = gui
Instance.new("UICorner", main).CornerRadius = UDim.new(0, 8)

local stroke = Instance.new("UIStroke")
stroke.Color = Color3.fromRGB(58, 66, 86)
stroke.Thickness = 1
stroke.Parent = main

local topBar = Instance.new("Frame")
topBar.Size = UDim2.new(1, 0, 0, 32)
topBar.BackgroundColor3 = Color3.fromRGB(30, 34, 45)
topBar.BorderSizePixel = 0
topBar.Parent = main
Instance.new("UICorner", topBar).CornerRadius = UDim.new(0, 8)

local titleLbl = Instance.new("TextLabel")
titleLbl.Size = UDim2.new(1, -110, 1, 0)
titleLbl.Position = UDim2.new(0, 10, 0, 0)
titleLbl.BackgroundTransparency = 1
titleLbl.Text = "Mini PVP + FPS + ESP"
titleLbl.TextColor3 = Color3.fromRGB(235, 240, 250)
titleLbl.Font = Enum.Font.GothamBold
titleLbl.TextSize = 13
titleLbl.TextXAlignment = Enum.TextXAlignment.Left
titleLbl.Parent = topBar

local function makeTopBtn(text, w, xOffset, bg)
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(0, w, 0, 22)
    b.Position = UDim2.new(1, xOffset, 0, 5)
    b.BackgroundColor3 = bg
    b.Text = text
    b.TextColor3 = Color3.new(1, 1, 1)
    b.Font = Enum.Font.GothamSemibold
    b.TextSize = 11
    b.BorderSizePixel = 0
    b.Parent = topBar
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 5)
    return b
end

local hideBtn = makeTopBtn("Hide", 44, -104, Color3.fromRGB(87, 96, 111))
local destroyBtn = makeTopBtn("Destroy", 52, -56, Color3.fromRGB(192, 57, 43))

-- Dragging helper (supports mouse & touch; returns true if dragged past threshold)
local function makeDraggable(handle, target, onClick)
    local dragging = false
    local moved = false
    local dragStart, startPos
    addConn(handle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            moved = false
            dragStart = input.Position
            startPos = target.Position
        end
    end))
    addConn(UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            local delta = input.Position - dragStart
            if math.abs(delta.X) > 5 or math.abs(delta.Y) > 5 then
                moved = true
            end
            target.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
        end
    end))
    addConn(UserInputService.InputEnded:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
            dragging = false
            if not moved and onClick then
                onClick()
            end
        end
    end))
end

makeDraggable(topBar, main)
makeDraggable(logoBtn, logoBtn, function()
    main.Visible = not main.Visible
end)

local body = Instance.new("Frame")
body.Size = UDim2.new(1, -16, 1, -40)
body.Position = UDim2.new(0, 8, 0, 36)
body.BackgroundTransparency = 1
body.Parent = main

local bodyLayout = Instance.new("UIListLayout")
bodyLayout.Padding = UDim.new(0, 6)
bodyLayout.SortOrder = Enum.SortOrder.LayoutOrder
bodyLayout.Parent = body

local function makeToggle(labelText, order, onChanged)
    local btn = Instance.new("TextButton")
    btn.LayoutOrder = order
    btn.Size = UDim2.new(1, 0, 0, 28)
    btn.BackgroundColor3 = Color3.fromRGB(36, 41, 54)
    btn.TextColor3 = Color3.fromRGB(235, 240, 250)
    btn.Font = Enum.Font.GothamSemibold
    btn.TextSize = 12
    btn.BorderSizePixel = 0
    btn.Text = labelText .. ": OFF"
    btn.Parent = body
    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 6)

    local value = false
    local function set(v)
        value = v and true or false
        btn.BackgroundColor3 = value and Color3.fromRGB(39, 174, 96) or Color3.fromRGB(36, 41, 54)
        btn.Text = labelText .. (value and ": ON" or ": OFF")
        onChanged(value)
    end
    btn.MouseButton1Click:Connect(function()
        set(not value)
    end)
    return btn, set
end

-- 1. Boost Fps toggle
makeToggle("Boost Fps", 1, function(v)
    State.BoostFps = v
    if v then
        applyBoostFps()
    elseif State.WorldOriginConn then
        pcall(function()
            State.WorldOriginConn:Disconnect()
        end)
        State.WorldOriginConn = nil
    end
end)

-- 2. ESP Highlight toggle
makeToggle("ESP Highlight", 2, function(v)
    State.EspPlayer = v
    if v then
        updateEspPlayers()
    else
        clearAllEsp()
    end
end)

-- 3. Hitbox toggle
makeToggle("Hitbox", 3, function(v)
    State.Hitbox = v
    refreshAllHitboxes()
end)

-- 4. Hitbox Size row (- / TextBox / +)
local sizeRow = Instance.new("Frame")
sizeRow.LayoutOrder = 4
sizeRow.Size = UDim2.new(1, 0, 0, 28)
sizeRow.BackgroundTransparency = 1
sizeRow.Parent = body

local minusBtn = Instance.new("TextButton")
minusBtn.Size = UDim2.new(0, 48, 1, 0)
minusBtn.Position = UDim2.new(0, 0, 0, 0)
minusBtn.BackgroundColor3 = Color3.fromRGB(45, 52, 70)
minusBtn.Text = "-"
minusBtn.TextColor3 = Color3.new(1, 1, 1)
minusBtn.Font = Enum.Font.GothamBold
minusBtn.TextSize = 15
minusBtn.BorderSizePixel = 0
minusBtn.Parent = sizeRow
Instance.new("UICorner", minusBtn).CornerRadius = UDim.new(0, 6)

local sizeBox = Instance.new("TextBox")
sizeBox.Size = UDim2.new(1, -108, 1, 0)
sizeBox.Position = UDim2.new(0, 54, 0, 0)
sizeBox.BackgroundColor3 = Color3.fromRGB(26, 30, 39)
sizeBox.Text = tostring(State.HitboxSize)
sizeBox.ClearTextOnFocus = false
sizeBox.PlaceholderText = "Hitbox Size (1-50)"
sizeBox.TextColor3 = Color3.new(1, 1, 1)
sizeBox.Font = Enum.Font.GothamBold
sizeBox.TextSize = 12
sizeBox.BorderSizePixel = 0
sizeBox.Parent = sizeRow
Instance.new("UICorner", sizeBox).CornerRadius = UDim.new(0, 6)

local plusBtn = Instance.new("TextButton")
plusBtn.Size = UDim2.new(0, 48, 1, 0)
plusBtn.Position = UDim2.new(1, -48, 0, 0)
plusBtn.BackgroundColor3 = Color3.fromRGB(45, 52, 70)
plusBtn.Text = "+"
plusBtn.TextColor3 = Color3.new(1, 1, 1)
plusBtn.Font = Enum.Font.GothamBold
plusBtn.TextSize = 15
plusBtn.BorderSizePixel = 0
plusBtn.Parent = sizeRow
Instance.new("UICorner", plusBtn).CornerRadius = UDim.new(0, 6)

minusBtn.MouseButton1Click:Connect(function()
    State.HitboxSize = math.max(1, State.HitboxSize - 1)
    sizeBox.Text = tostring(State.HitboxSize)
    refreshAllHitboxes()
end)

plusBtn.MouseButton1Click:Connect(function()
    State.HitboxSize = math.min(50, State.HitboxSize + 1)
    sizeBox.Text = tostring(State.HitboxSize)
    refreshAllHitboxes()
end)

sizeBox.FocusLost:Connect(function()
    local val = tonumber(sizeBox.Text)
    if val then
        State.HitboxSize = math.clamp(math.floor(val), 1, 50)
        sizeBox.Text = tostring(State.HitboxSize)
        refreshAllHitboxes()
    else
        sizeBox.Text = tostring(State.HitboxSize)
    end
end)

-- 5. Hitbox Transparency Slider
local sliderWrap = Instance.new("Frame")
sliderWrap.LayoutOrder = 5
sliderWrap.Size = UDim2.new(1, 0, 0, 30)
sliderWrap.BackgroundTransparency = 1
sliderWrap.Parent = body

local transLbl = Instance.new("TextLabel")
transLbl.Size = UDim2.new(1, 0, 0, 14)
transLbl.BackgroundTransparency = 1
transLbl.Text = string.format("Hitbox Transparency: %.2f", State.HitboxTransparency)
transLbl.TextColor3 = Color3.fromRGB(190, 200, 220)
transLbl.Font = Enum.Font.Gotham
transLbl.TextSize = 11
transLbl.TextXAlignment = Enum.TextXAlignment.Left
transLbl.Parent = sliderWrap

local sliderBar = Instance.new("Frame")
sliderBar.Size = UDim2.new(1, -12, 0, 8)
sliderBar.Position = UDim2.new(0, 6, 0, 18)
sliderBar.BackgroundColor3 = Color3.fromRGB(50, 56, 72)
sliderBar.BorderSizePixel = 0
sliderBar.Parent = sliderWrap
Instance.new("UICorner", sliderBar).CornerRadius = UDim.new(1, 0)

local sliderFill = Instance.new("Frame")
sliderFill.Size = UDim2.new(1 - State.HitboxTransparency, 0, 1, 0)
sliderFill.BackgroundColor3 = HITBOX_COLOR
sliderFill.BorderSizePixel = 0
sliderFill.Parent = sliderBar
Instance.new("UICorner", sliderFill).CornerRadius = UDim.new(1, 0)

local sliderKnob = Instance.new("Frame")
sliderKnob.Size = UDim2.new(0, 14, 0, 14)
sliderKnob.Position = UDim2.new(1 - State.HitboxTransparency, -7, 0.5, -7)
sliderKnob.BackgroundColor3 = Color3.new(1, 1, 1)
sliderKnob.BorderSizePixel = 0
sliderKnob.Parent = sliderBar
Instance.new("UICorner", sliderKnob).CornerRadius = UDim.new(1, 0)

do
    local draggingSlider = false
    local function updateSliderFromX(posX)
        local rel = math.clamp((posX - sliderBar.AbsolutePosition.X) / math.max(1, sliderBar.AbsoluteSize.X), 0, 1)
        State.HitboxTransparency = 1 - rel
        sliderFill.Size = UDim2.new(rel, 0, 1, 0)
        sliderKnob.Position = UDim2.new(rel, -7, 0.5, -7)
        transLbl.Text = string.format("Hitbox Transparency: %.2f", State.HitboxTransparency)
        if State.Hitbox then
            refreshAllHitboxes()
        end
    end
    addConn(sliderBar.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            draggingSlider = true
            updateSliderFromX(input.Position.X)
        end
    end))
    addConn(UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            draggingSlider = false
        end
    end))
    addConn(UserInputService.InputChanged:Connect(function(input)
        if draggingSlider and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            updateSliderFromX(input.Position.X)
        end
    end))
end

-- 6. Auto Aimbot toggle
makeToggle("Auto Aimbot", 6, function(v)
    State.AutoAimbot = v
    if not v then
        genv.AimPos = nil
    end
end)

-- 7. Aimbot Method cycle button
local methods = { "Select Player", "Target nearest Player", "Target lowest HP Player" }
local methodIdx = 1
local methodBtn = Instance.new("TextButton")
methodBtn.LayoutOrder = 7
methodBtn.Size = UDim2.new(1, 0, 0, 26)
methodBtn.BackgroundColor3 = Color3.fromRGB(45, 52, 70)
methodBtn.TextColor3 = Color3.fromRGB(220, 230, 250)
methodBtn.Font = Enum.Font.GothamSemibold
methodBtn.TextSize = 12
methodBtn.BorderSizePixel = 0
methodBtn.Text = "Method: " .. State.AimMethod
methodBtn.Parent = body
Instance.new("UICorner", methodBtn).CornerRadius = UDim.new(0, 6)

methodBtn.MouseButton1Click:Connect(function()
    methodIdx = methodIdx % #methods + 1
    State.AimMethod = methods[methodIdx]
    methodBtn.Text = "Method: " .. State.AimMethod
end)

-- 8. Selected player header + Refresh
local selRow = Instance.new("Frame")
selRow.LayoutOrder = 8
selRow.Size = UDim2.new(1, 0, 0, 24)
selRow.BackgroundTransparency = 1
selRow.Parent = body

local selLabel = Instance.new("TextLabel")
selLabel.Size = UDim2.new(1, -68, 1, 0)
selLabel.BackgroundColor3 = Color3.fromRGB(28, 32, 42)
selLabel.TextColor3 = Color3.fromRGB(255, 215, 64)
selLabel.Font = Enum.Font.GothamSemibold
selLabel.TextSize = 11
selLabel.Text = "Target: (None)"
selLabel.BorderSizePixel = 0
selLabel.Parent = selRow
Instance.new("UICorner", selLabel).CornerRadius = UDim.new(0, 5)

local refreshBtn = Instance.new("TextButton")
refreshBtn.Size = UDim2.new(0, 62, 1, 0)
refreshBtn.Position = UDim2.new(1, -62, 0, 0)
refreshBtn.BackgroundColor3 = Color3.fromRGB(41, 128, 185)
refreshBtn.TextColor3 = Color3.new(1, 1, 1)
refreshBtn.Font = Enum.Font.GothamBold
refreshBtn.TextSize = 11
refreshBtn.Text = "Refresh"
refreshBtn.BorderSizePixel = 0
refreshBtn.Parent = selRow
Instance.new("UICorner", refreshBtn).CornerRadius = UDim.new(0, 5)

-- 9. Player list ScrollingFrame
local listFrame = Instance.new("ScrollingFrame")
listFrame.LayoutOrder = 9
listFrame.Size = UDim2.new(1, 0, 0, 120)
listFrame.BackgroundColor3 = Color3.fromRGB(26, 30, 39)
listFrame.BorderSizePixel = 0
listFrame.ScrollBarThickness = 4
listFrame.CanvasSize = UDim2.new(0, 0, 0, 0)
listFrame.AutomaticCanvasSize = Enum.AutomaticSize.Y
listFrame.Parent = body
Instance.new("UICorner", listFrame).CornerRadius = UDim.new(0, 6)

local listLayout = Instance.new("UIListLayout")
listLayout.Padding = UDim.new(0, 3)
listLayout.Parent = listFrame

local listPad = Instance.new("UIPadding")
listPad.PaddingTop = UDim.new(0, 4)
listPad.PaddingBottom = UDim.new(0, 4)
listPad.PaddingLeft = UDim.new(0, 4)
listPad.PaddingRight = UDim.new(0, 4)
listPad.Parent = listFrame

local function refreshPlayerList()
    for _, child in ipairs(listFrame:GetChildren()) do
        if child:IsA("TextButton") then
            child:Destroy()
        end
    end
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer then
            local b = Instance.new("TextButton")
            b.Size = UDim2.new(1, -6, 0, 24)
            b.BorderSizePixel = 0
            b.Font = Enum.Font.Gotham
            b.TextSize = 12
            b.TextXAlignment = Enum.TextXAlignment.Left
            b.Text = "  " .. plr.Name
            local isSel = (State.SelectedPlayer == plr.Name)
            b.BackgroundColor3 = isSel and Color3.fromRGB(41, 128, 185) or Color3.fromRGB(35, 40, 52)
            b.TextColor3 = isSel and Color3.new(1, 1, 1) or Color3.fromRGB(220, 226, 238)
            b.Parent = listFrame
            Instance.new("UICorner", b).CornerRadius = UDim.new(0, 4)
            b.MouseButton1Click:Connect(function()
                State.SelectedPlayer = plr.Name
                selLabel.Text = "Target: " .. plr.Name
                refreshPlayerList()
            end)
        end
    end
    if State.SelectedPlayer and not Players:FindFirstChild(State.SelectedPlayer) then
        State.SelectedPlayer = nil
        selLabel.Text = "Target: (None)"
    end
end

refreshBtn.MouseButton1Click:Connect(refreshPlayerList)
addConn(Players.PlayerAdded:Connect(function(plr)
    bindPlayerCharacter(plr)
    refreshPlayerList()
end))
addConn(Players.PlayerRemoving:Connect(function(plr)
    if State.PlayerCharConns[plr] then
        pcall(function()
            State.PlayerCharConns[plr]:Disconnect()
        end)
        State.PlayerCharConns[plr] = nil
    end
    if State.EspEntries[plr] then
        pcall(function()
            State.EspEntries[plr]:Destroy()
        end)
        State.EspEntries[plr] = nil
    end
    if State.SelectedPlayer == plr.Name then
        State.SelectedPlayer = nil
        selLabel.Text = "Target: (None)"
    end
    task.defer(refreshPlayerList)
end))
refreshPlayerList()

-- Hide / Show button
local hidden = false
hideBtn.MouseButton1Click:Connect(function()
    hidden = not hidden
    body.Visible = not hidden
    main.Size = hidden and UDim2.new(0, 290, 0, 32) or UDim2.new(0, 290, 0, 404)
    hideBtn.Text = hidden and "Show" or "Hide"
end)

-- Cleanup / Destroy UI
local function cleanup()
    State.Destroyed = true
    State.AutoAimbot = false
    State.EspPlayer = false
    State.Hitbox = false
    State.BoostFps = false
    genv.AimPos = nil
    clearAllEsp()
    restoreAllHitboxes()
    for _, c in ipairs(State.Connections) do
        pcall(function()
            c:Disconnect()
        end)
    end
    State.Connections = {}
    State.PlayerCharConns = {}
    if gui and gui.Parent then
        gui:Destroy()
    end
    if genv.__MINI_AIMBOT_STATE == State then
        genv.__MINI_AIMBOT_STATE = nil
    end
end

genv.__MINI_PVP_FPS_CLEANUP = cleanup
destroyBtn.MouseButton1Click:Connect(cleanup)

-- Main Aimbot + ESP loops
addConn(RunService.Heartbeat:Connect(function()
    if State.Destroyed or not State.AutoAimbot then
        return
    end
    local _, root = getAimbotTarget()
    if root then
        local cf = root.CFrame
        local vel = root.AssemblyLinearVelocity or root.Velocity or Vector3.zero
        if MouseModule then
            pcall(function()
                MouseModule.Hit = cf
                MouseModule.Target = root.Parent
            end)
        end
        genv.AimPos = CFrame.new(cf.Position, cf.Position + vel / 0.5)
    else
        genv.AimPos = nil
    end
end))

task.spawn(function()
    while not State.Destroyed do
        if State.EspPlayer then
            pcall(updateEspPlayers)
        end
        task.wait(0.25)
    end
end)
