-- MiniPvpFps.lua — Standalone: Boost FPS + Auto Aimbot (Select Player) + ESP Player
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

local State = {
    BoostFps = false,
    AutoAimbot = false,
    AimMethod = "Select Player", -- "Select Player" | "Target nearest Player" | "Target lowest HP Player"
    LowHpRange = 350,
    SelectedPlayer = nil,
    EspPlayer = false,
    Destroyed = false,
    Connections = {},
    EspEntries = {},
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
            Lighting.Brightness = 0
            for _, child in ipairs(Lighting:GetChildren()) do
                if child:IsA("BlurEffect") or child:IsA("SunRaysEffect") or child:IsA("ColorCorrectionEffect")
                    or child:IsA("BloomEffect") or child:IsA("DepthOfFieldEffect")
                then
                    child.Enabled = false
                end
            end
        end)

        pcall(function()
            settings().Rendering.QualityLevel = Enum.QualityLevel.Level01
        end)

        local smoothPlastic = Enum.Material.SmoothPlastic
        local plastic = Enum.Material.Plastic
        local count = 0

        local function simplifyInstance(inst)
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

-- ESP Player implementation
local function clearAllEsp()
    for plr, entry in pairs(State.EspEntries) do
        if entry.Gui then
            pcall(function()
                entry.Gui:Destroy()
            end)
        end
        State.EspEntries[plr] = nil
    end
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
            local root = char and char:FindFirstChild("HumanoidRootPart")
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            local entry = State.EspEntries[plr]

            if root and hum and hum.Health > 0 then
                if not entry or not entry.Gui or not entry.Gui.Parent or entry.Adornee ~= root then
                    if entry and entry.Gui then
                        pcall(function()
                            entry.Gui:Destroy()
                        end)
                    end
                    local bb = Instance.new("BillboardGui")
                    bb.Name = "MiniPlayerEsp"
                    bb.AlwaysOnTop = true
                    bb.Size = UDim2.new(0, 220, 0, 44)
                    bb.StudsOffset = Vector3.new(0, 2.5, 0)
                    bb.Adornee = root

                    local lbl = Instance.new("TextLabel")
                    lbl.BackgroundTransparency = 1
                    lbl.Size = UDim2.new(1, 0, 1, 0)
                    lbl.TextStrokeTransparency = 0
                    lbl.Font = Enum.Font.GothamBold
                    lbl.TextSize = 14
                    lbl.TextColor3 = Color3.fromRGB(255, 255, 255)
                    lbl.Parent = bb

                    bb.Parent = GuiRoot
                    entry = { Gui = bb, Label = lbl, Adornee = root }
                    State.EspEntries[plr] = entry
                end

                local dist = math.round(LocalPlayer:DistanceFromCharacter(root.Position))
                local isSelected = (State.SelectedPlayer == plr.Name)
                entry.Label.TextColor3 = isSelected and Color3.fromRGB(255, 215, 64) or Color3.fromRGB(255, 255, 255)
                entry.Label.Text = string.format(
                    "%s (%dm)\n%d / %d",
                    plr.Name,
                    dist,
                    math.round(hum.Health),
                    math.round(hum.MaxHealth)
                )
            elseif entry then
                if entry.Gui then
                    pcall(function()
                        entry.Gui:Destroy()
                    end)
                end
                State.EspEntries[plr] = nil
            end
        end
    end

    for plr, entry in pairs(State.EspEntries) do
        if not activePlayers[plr] then
            if entry.Gui then
                pcall(function()
                    entry.Gui:Destroy()
                end)
            end
            State.EspEntries[plr] = nil
        end
    end
end

-- Build compact UI
local gui = Instance.new("ScreenGui")
gui.Name = "MiniPvpFpsGui"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = GuiRoot

local main = Instance.new("Frame")
main.Size = UDim2.new(0, 290, 0, 360)
main.Position = UDim2.new(0, 20, 0.5, -180)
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

-- Dragging
do
    local dragging, dragStart, startPos
    addConn(topBar.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = main.Position
        end
    end))
    addConn(UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            local delta = input.Position - dragStart
            main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
        end
    end))
    addConn(UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end))
end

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
    btn.Size = UDim2.new(1, 0, 0, 30)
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

-- 2. ESP Player toggle
makeToggle("ESP Player", 2, function(v)
    State.EspPlayer = v
    if not v then
        clearAllEsp()
    end
end)

-- 3. Auto Aimbot toggle
makeToggle("Auto Aimbot", 3, function(v)
    State.AutoAimbot = v
    if not v then
        genv.AimPos = nil
    end
end)

-- 4. Aimbot Method cycle button
local methods = { "Select Player", "Target nearest Player", "Target lowest HP Player" }
local methodIdx = 1
local methodBtn = Instance.new("TextButton")
methodBtn.LayoutOrder = 4
methodBtn.Size = UDim2.new(1, 0, 0, 28)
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

-- 5. Selected player header + Refresh
local selRow = Instance.new("Frame")
selRow.LayoutOrder = 5
selRow.Size = UDim2.new(1, 0, 0, 26)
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

-- 6. Player list ScrollingFrame
local listFrame = Instance.new("ScrollingFrame")
listFrame.LayoutOrder = 6
listFrame.Size = UDim2.new(1, 0, 0, 142)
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
addConn(Players.PlayerAdded:Connect(refreshPlayerList))
addConn(Players.PlayerRemoving:Connect(function(plr)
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
    main.Size = hidden and UDim2.new(0, 290, 0, 32) or UDim2.new(0, 290, 0, 360)
    hideBtn.Text = hidden and "Show" or "Hide"
end)

-- Cleanup / Destroy UI
local function cleanup()
    State.Destroyed = true
    State.AutoAimbot = false
    State.EspPlayer = false
    State.BoostFps = false
    genv.AimPos = nil
    clearAllEsp()
    for _, c in ipairs(State.Connections) do
        pcall(function()
            c:Disconnect()
        end)
    end
    State.Connections = {}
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
