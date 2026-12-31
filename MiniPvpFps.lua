-- MiniPvpFps.lua — Standalone: Boost FPS + Highlight ESP + Hitbox + Logo Toggle
-- Lightweight, zero external UI/key dependencies.

local genv = typeof(getgenv) == "function" and getgenv() or _G
if type(genv.__MINI_PVP_FPS_CLEANUP) == "function" then
    pcall(genv.__MINI_PVP_FPS_CLEANUP)
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local Stats = game:GetService("Stats")
local UserInputService = game:GetService("UserInputService")
local Lighting = game:GetService("Lighting")
local TeleportService = game:GetService("TeleportService")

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
local CONFIG_FILE = "MiniPvpFpsConfig.json"

local State = {
    BoostMode = "OFF", -- "OFF" | "Normal" | "Ultra"
    BoostRunId = 0,
    EspPlayer = false,
    ShowUsername = false,
    Hitbox = false,
    HitboxSize = 6,
    HitboxTransparency = 0.5,
    HitboxKey = "",
    HitboxFloatVisible = false,
    AimEnabled = false,
    AimTargetName = "Nearest",
    AimKey = "Ctrl",
    AimFloatVisible = false,
    BindingTarget = nil,
    Destroyed = false,
    Connections = {},
    PlayerCharConns = {},
    EspEntries = {},
    NameTagEntries = {},
    OriginalRoots = {},
    WorkspaceBoostConn = nil,
    ServerListCache = nil,
    HopTried = {},
    HopBusy = false,
}

local function saveConfig()
    if typeof(writefile) ~= "function" then
        return
    end
    pcall(function()
        local data = {
            BoostMode = State.BoostMode,
            EspPlayer = State.EspPlayer,
            ShowUsername = State.ShowUsername,
            Hitbox = State.Hitbox,
            HitboxSize = State.HitboxSize,
            HitboxTransparency = State.HitboxTransparency,
            HitboxKey = State.HitboxKey,
            HitboxFloatVisible = State.HitboxFloatVisible,
            AimKey = State.AimKey,
            AimFloatVisible = State.AimFloatVisible,
        }
        writefile(CONFIG_FILE, HttpService:JSONEncode(data))
    end)
end

local function loadConfig()
    if typeof(readfile) ~= "function" or typeof(isfile) ~= "function" then
        return
    end
    pcall(function()
        if not isfile(CONFIG_FILE) then
            return
        end
        local raw = readfile(CONFIG_FILE)
        local data = HttpService:JSONDecode(raw)
        if type(data) ~= "table" then
            return
        end
        if data.BoostMode == "OFF" or data.BoostMode == "Normal" or data.BoostMode == "Ultra" then
            State.BoostMode = data.BoostMode
        end
        if type(data.EspPlayer) == "boolean" then
            State.EspPlayer = data.EspPlayer
        end
        if type(data.ShowUsername) == "boolean" then
            State.ShowUsername = data.ShowUsername
        end
        if type(data.Hitbox) == "boolean" then
            State.Hitbox = data.Hitbox
        end
        if type(data.HitboxSize) == "number" then
            State.HitboxSize = math.clamp(math.floor(data.HitboxSize), 1, 50)
        end
        if type(data.HitboxTransparency) == "number" then
            State.HitboxTransparency = math.clamp(data.HitboxTransparency, 0, 1)
        end
        if type(data.HitboxKey) == "string" then
            State.HitboxKey = data.HitboxKey
        end
        if type(data.HitboxFloatVisible) == "boolean" then
            State.HitboxFloatVisible = data.HitboxFloatVisible
        end
        if type(data.AimKey) == "string" then
            State.AimKey = data.AimKey
        end
        if type(data.AimFloatVisible) == "boolean" then
            State.AimFloatVisible = data.AimFloatVisible
        end
    end)
end

loadConfig()

local function addConn(conn)
    if conn then
        table.insert(State.Connections, conn)
    end
    return conn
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

-- Boost FPS implementation (Normal & Ultra modes, fully reversible when set to OFF)
local function newBoostBackup()
    return {
        Lighting = nil,
        Terrain = nil,
        QualityLevel = nil,
        Clouds = {},
        Atmospheres = {},
        Enabled = {},
        Particles = {},
        Trails = {},
        Explosions = {},
        Decals = {},
        Parts = {},
        Stashed = {}, -- inst -> original Parent (Sky, SurfaceAppearance, Shirt/Pants/etc.)
    }
end

State.BoostBackup = nil

local function ensureBackup()
    if not State.BoostBackup then
        State.BoostBackup = newBoostBackup()
    end
    return State.BoostBackup
end

local function disconnectBoostConn()
    if State.WorkspaceBoostConn then
        pcall(function()
            State.WorkspaceBoostConn:Disconnect()
        end)
        State.WorkspaceBoostConn = nil
    end
end

local function stashInstance(inst)
    local b = ensureBackup()
    if not b.Stashed[inst] and inst.Parent then
        b.Stashed[inst] = inst.Parent
        inst.Parent = nil
    end
end

local function backupPart(inst, includeTransparency, includeLocalTrans, includeTextureId)
    local b = ensureBackup()
    local rec = b.Parts[inst]
    if not rec then
        rec = {
            Material = inst.Material,
            Reflectance = inst.Reflectance,
            CastShadow = inst.CastShadow,
        }
        b.Parts[inst] = rec
    end
    if includeTransparency and rec.Transparency == nil then
        rec.Transparency = inst.Transparency
    end
    if includeLocalTrans and rec.LocalTransparencyModifier == nil then
        rec.LocalTransparencyModifier = inst.LocalTransparencyModifier
    end
    if includeTextureId and rec.TextureID == nil then
        pcall(function()
            rec.TextureID = inst.TextureID
        end)
    end
end

local function restoreBoostFps(runId)
    local b = State.BoostBackup
    if not b then
        return
    end
    State.BoostBackup = nil

    task.spawn(function()
        pcall(function()
            local ps = LocalPlayer:FindFirstChild("PlayerScripts")
            local actor = ps and ps:FindFirstChild("OptimizerClientActor")
            if actor then
                actor:SendMessage("Optimize", false)
            end
        end)

        if b.QualityLevel ~= nil then
            pcall(function()
                settings().Rendering.QualityLevel = b.QualityLevel
            end)
        end

        if b.Lighting then
            pcall(function()
                local l = b.Lighting
                Lighting.GlobalShadows = l.GlobalShadows
                Lighting.FogEnd = l.FogEnd
                Lighting.Brightness = l.Brightness
                Lighting.ClockTime = l.ClockTime
                Lighting.OutdoorAmbient = l.OutdoorAmbient
                if l.EnvironmentDiffuseScale ~= nil then
                    pcall(function()
                        Lighting.EnvironmentDiffuseScale = l.EnvironmentDiffuseScale
                    end)
                end
                if l.EnvironmentSpecularScale ~= nil then
                    pcall(function()
                        Lighting.EnvironmentSpecularScale = l.EnvironmentSpecularScale
                    end)
                end
            end)
        end

        if b.Terrain then
            pcall(function()
                local t = b.Terrain
                local terrain = workspace:FindFirstChildOfClass("Terrain")
                if terrain then
                    terrain.WaterWaveSize = t.WaterWaveSize
                    terrain.WaterWaveSpeed = t.WaterWaveSpeed
                    terrain.WaterReflectance = t.WaterReflectance
                    terrain.WaterTransparency = t.WaterTransparency
                    if t.Decoration ~= nil and typeof(sethiddenproperty) == "function" then
                        pcall(sethiddenproperty, terrain, "Decoration", t.Decoration)
                    end
                end
            end)
        end

        for clouds, en in pairs(b.Clouds) do
            if clouds and clouds.Parent then
                pcall(function()
                    clouds.Enabled = en
                end)
            end
        end

        for atm, rec in pairs(b.Atmospheres) do
            if atm and atm.Parent then
                pcall(function()
                    atm.Density = rec.Density
                    atm.Glare = rec.Glare
                    atm.Haze = rec.Haze
                end)
            end
        end

        for inst, origParent in pairs(b.Stashed) do
            if inst and origParent and origParent.Parent then
                pcall(function()
                    inst.Parent = origParent
                end)
            end
        end

        for inst, en in pairs(b.Enabled) do
            if inst and inst.Parent then
                pcall(function()
                    inst.Enabled = en
                end)
            end
        end

        for inst, rec in pairs(b.Particles) do
            if inst and inst.Parent then
                pcall(function()
                    inst.Enabled = rec.Enabled
                    inst.Rate = rec.Rate
                    inst.Lifetime = rec.Lifetime
                end)
            end
        end

        for inst, rec in pairs(b.Trails) do
            if inst and inst.Parent then
                pcall(function()
                    inst.Enabled = rec.Enabled
                    inst.Lifetime = rec.Lifetime
                end)
            end
        end

        for inst, rec in pairs(b.Explosions) do
            if inst and inst.Parent then
                pcall(function()
                    inst.BlastPressure = rec.BlastPressure
                    inst.BlastRadius = rec.BlastRadius
                    inst.Visible = rec.Visible
                end)
            end
        end

        local count = 0
        for inst, tr in pairs(b.Decals) do
            if State.BoostRunId ~= runId or State.Destroyed then
                return
            end
            if inst and inst.Parent then
                pcall(function()
                    inst.Transparency = tr
                end)
            end
            count += 1
            if count % 450 == 0 then
                task.wait()
            end
        end

        for inst, rec in pairs(b.Parts) do
            if State.BoostRunId ~= runId or State.Destroyed then
                return
            end
            if inst and inst.Parent then
                -- Skip parts currently managed by Hitbox so Hitbox stays intact
                if not (State.Hitbox and State.OriginalRoots[inst]) then
                    pcall(function()
                        inst.Material = rec.Material
                        inst.Reflectance = rec.Reflectance
                        inst.CastShadow = rec.CastShadow
                        if rec.Transparency ~= nil then
                            inst.Transparency = rec.Transparency
                        end
                        if rec.LocalTransparencyModifier ~= nil then
                            inst.LocalTransparencyModifier = rec.LocalTransparencyModifier
                        end
                        if rec.TextureID ~= nil and inst:IsA("MeshPart") then
                            inst.TextureID = rec.TextureID
                        end
                    end)
                end
            end
            count += 1
            if count % 450 == 0 then
                task.wait()
            end
        end
    end)
end

local function applyBoostFps(mode)
    State.BoostRunId += 1
    local runId = State.BoostRunId
    if mode == "OFF" or State.Destroyed then
        disconnectBoostConn()
        if not State.Destroyed then
            restoreBoostFps(runId)
        end
        return
    end
    local isUltra = (mode == "Ultra")
    local b = ensureBackup()

    task.spawn(function()
        local smoothPlastic = Enum.Material.SmoothPlastic
        local plastic = Enum.Material.Plastic
        local myChar = LocalPlayer.Character

        local function isOtherPlayerCosmetic(inst)
            if not inst or not inst.Parent then
                return false
            end
            local model = inst:FindFirstAncestorOfClass("Model")
            if not model or model == myChar then
                return false
            end
            return model:FindFirstChildOfClass("Humanoid") ~= nil and Players:FindFirstChild(model.Name) ~= nil
        end

        local function simplifyInstance(inst)
            if inst:IsA("BasePart") and inst.Name == "HumanoidRootPart" and State.Hitbox then
                return
            end
            if inst:IsA("SurfaceAppearance") then
                pcall(stashInstance, inst)
                return
            end
            if isUltra and (inst:IsA("Shirt") or inst:IsA("Pants") or inst:IsA("ShirtGraphic") or inst:IsA("CharacterMesh")) then
                if isOtherPlayerCosmetic(inst) then
                    pcall(stashInstance, inst)
                end
                return
            end
            if inst:IsA("MeshPart") then
                local hideAcc = isUltra and inst:FindFirstAncestorOfClass("Accessory") and isOtherPlayerCosmetic(inst)
                backupPart(inst, false, hideAcc, isUltra)
                inst.Material = plastic
                inst.Reflectance = 0
                inst.CastShadow = false
                if isUltra then
                    pcall(function()
                        inst.TextureID = ""
                    end)
                    if hideAcc then
                        inst.LocalTransparencyModifier = 1
                    end
                end
            elseif inst:IsA("BasePart") then
                local hideAcc = isUltra and inst:FindFirstAncestorOfClass("Accessory") and isOtherPlayerCosmetic(inst)
                backupPart(inst, false, hideAcc, false)
                inst.Material = smoothPlastic
                inst.Reflectance = 0
                inst.CastShadow = false
                if hideAcc then
                    inst.LocalTransparencyModifier = 1
                end
            elseif inst:IsA("Decal") or inst:IsA("Texture") then
                if inst:GetAttribute("Offset") then
                    return
                end
                if b.Decals[inst] == nil then
                    b.Decals[inst] = inst.Transparency
                end
                inst.Transparency = 1
            elseif inst:IsA("ParticleEmitter") then
                if inst.Parent and inst.Parent.Name ~= "RelicFire" then
                    if not b.Particles[inst] then
                        b.Particles[inst] = { Enabled = inst.Enabled, Rate = inst.Rate, Lifetime = inst.Lifetime }
                    end
                    inst.Enabled = false
                    inst.Rate = 0
                    inst.Lifetime = NumberRange.new(0)
                end
            elseif inst:IsA("Trail") then
                if inst.Parent and inst.Parent.Name ~= "RelicFire" then
                    if not b.Trails[inst] then
                        b.Trails[inst] = { Enabled = inst.Enabled, Lifetime = inst.Lifetime }
                    end
                    inst.Enabled = false
                    inst.Lifetime = NumberRange.new(0)
                end
            elseif inst:IsA("Beam") then
                if b.Enabled[inst] == nil then
                    b.Enabled[inst] = inst.Enabled
                end
                inst.Enabled = false
            elseif inst:IsA("Explosion") then
                if not b.Explosions[inst] then
                    b.Explosions[inst] = {
                        BlastPressure = inst.BlastPressure,
                        BlastRadius = inst.BlastRadius,
                        Visible = inst.Visible,
                    }
                end
                inst.BlastPressure = 1
                inst.BlastRadius = 1
                inst.Visible = false
            elseif inst:IsA("Fire") or inst:IsA("Smoke") or inst:IsA("Sparkles")
                or inst:IsA("PointLight") or inst:IsA("SpotLight") or inst:IsA("SurfaceLight")
            then
                if b.Enabled[inst] == nil then
                    b.Enabled[inst] = inst.Enabled
                end
                inst.Enabled = false
            end
        end

        pcall(function()
            local terrain = workspace:FindFirstChildOfClass("Terrain")
            if terrain then
                if not b.Terrain then
                    local origDeco = nil
                    if typeof(gethiddenproperty) == "function" then
                        local okD, valD = pcall(gethiddenproperty, terrain, "Decoration")
                        if okD then
                            origDeco = valD
                        end
                    end
                    b.Terrain = {
                        WaterWaveSize = terrain.WaterWaveSize,
                        WaterWaveSpeed = terrain.WaterWaveSpeed,
                        WaterReflectance = terrain.WaterReflectance,
                        WaterTransparency = terrain.WaterTransparency,
                        Decoration = origDeco,
                    }
                end
                terrain.WaterWaveSize = 0
                terrain.WaterWaveSpeed = 0
                terrain.WaterReflectance = 0
                terrain.WaterTransparency = 0
                local clouds = terrain:FindFirstChildOfClass("Clouds")
                if clouds then
                    if b.Clouds[clouds] == nil then
                        b.Clouds[clouds] = clouds.Enabled
                    end
                    clouds.Enabled = false
                end
                if isUltra and typeof(sethiddenproperty) == "function" then
                    pcall(sethiddenproperty, terrain, "Decoration", false)
                end
            end

            if not b.Lighting then
                local envDiff, envSpec = nil, nil
                pcall(function()
                    envDiff = Lighting.EnvironmentDiffuseScale
                    envSpec = Lighting.EnvironmentSpecularScale
                end)
                b.Lighting = {
                    GlobalShadows = Lighting.GlobalShadows,
                    FogEnd = Lighting.FogEnd,
                    Brightness = Lighting.Brightness,
                    ClockTime = Lighting.ClockTime,
                    OutdoorAmbient = Lighting.OutdoorAmbient,
                    EnvironmentDiffuseScale = envDiff,
                    EnvironmentSpecularScale = envSpec,
                }
            end

            Lighting.GlobalShadows = false
            Lighting.FogEnd = 9000000000
            Lighting.Brightness = 1
            Lighting.ClockTime = 14
            Lighting.OutdoorAmbient = Color3.fromRGB(128, 128, 128)
            pcall(function()
                Lighting.EnvironmentDiffuseScale = 0
                Lighting.EnvironmentSpecularScale = 0
            end)

            for _, child in ipairs(Lighting:GetChildren()) do
                if child:IsA("Sky") then
                    pcall(stashInstance, child)
                elseif child:IsA("Atmosphere") then
                    if not b.Atmospheres[child] then
                        b.Atmospheres[child] = { Density = child.Density, Glare = child.Glare, Haze = child.Haze }
                    end
                    child.Density = 0
                    child.Glare = 0
                    child.Haze = 0
                elseif child:IsA("BlurEffect") or child:IsA("SunRaysEffect") or child:IsA("ColorCorrectionEffect")
                    or child:IsA("BloomEffect") or child:IsA("DepthOfFieldEffect")
                then
                    if b.Enabled[child] == nil then
                        b.Enabled[child] = child.Enabled
                    end
                    child.Enabled = false
                end
            end
        end)

        pcall(function()
            if b.QualityLevel == nil then
                b.QualityLevel = settings().Rendering.QualityLevel
            end
            settings().Rendering.QualityLevel = Enum.QualityLevel.Level01
        end)

        -- Attach lightweight listener for newly spawned skill effects anywhere in workspace
        disconnectBoostConn()
        if not State.Destroyed and State.BoostRunId == runId then
            local worldOrigin = workspace:FindFirstChild("_WorldOrigin")
            State.WorkspaceBoostConn = addConn(workspace.DescendantAdded:Connect(function(desc)
                if State.Destroyed or State.BoostMode == "OFF" then
                    return
                end
                pcall(function()
                    local ultraNow = (State.BoostMode == "Ultra")
                    if desc:IsA("ParticleEmitter") then
                        if desc.Parent and desc.Parent.Name ~= "RelicFire" then
                            if not b.Particles[desc] then
                                b.Particles[desc] = { Enabled = desc.Enabled, Rate = desc.Rate, Lifetime = desc.Lifetime }
                            end
                            desc.Enabled = false
                            desc.Rate = 0
                        end
                    elseif desc:IsA("Trail") then
                        if desc.Parent and desc.Parent.Name ~= "RelicFire" then
                            if not b.Trails[desc] then
                                b.Trails[desc] = { Enabled = desc.Enabled, Lifetime = desc.Lifetime }
                            end
                            desc.Enabled = false
                        end
                    elseif desc:IsA("Beam") or desc:IsA("Fire") or desc:IsA("Smoke") or desc:IsA("Sparkles")
                        or desc:IsA("PointLight") or desc:IsA("SpotLight") or desc:IsA("SurfaceLight")
                    then
                        if b.Enabled[desc] == nil then
                            b.Enabled[desc] = desc.Enabled
                        end
                        desc.Enabled = false
                    elseif desc:IsA("SurfaceAppearance") then
                        stashInstance(desc)
                    elseif desc:IsA("Explosion") then
                        if not b.Explosions[desc] then
                            b.Explosions[desc] = {
                                BlastPressure = desc.BlastPressure,
                                BlastRadius = desc.BlastRadius,
                                Visible = desc.Visible,
                            }
                        end
                        desc.Visible = false
                    elseif desc:IsA("Decal") or desc:IsA("Texture") then
                        if not desc:GetAttribute("Offset") then
                            if b.Decals[desc] == nil then
                                b.Decals[desc] = desc.Transparency
                            end
                            desc.Transparency = 1
                        end
                    elseif worldOrigin and desc:IsDescendantOf(worldOrigin) and desc:IsA("BasePart") then
                        backupPart(desc, true, false, false)
                        desc.Transparency = 1
                        desc.Material = plastic
                        desc.Reflectance = 0
                        desc.CastShadow = false
                    elseif ultraNow and (desc:IsA("Shirt") or desc:IsA("Pants") or desc:IsA("ShirtGraphic") or desc:IsA("CharacterMesh")) then
                        if isOtherPlayerCosmetic(desc) then
                            stashInstance(desc)
                        end
                    elseif ultraNow and desc:IsA("BasePart") and desc:FindFirstAncestorOfClass("Accessory") and isOtherPlayerCosmetic(desc) then
                        backupPart(desc, false, true, false)
                        desc.LocalTransparencyModifier = 1
                    end
                end)
            end))
        end

        -- Scan workspace and ReplicatedStorage.Unloaded ONCE (no duplicate Map pass)
        local count = 0
        for _, container in ipairs({ workspace, ReplicatedStorage:FindFirstChild("Unloaded") }) do
            if container and not State.Destroyed and State.BoostRunId == runId then
                for _, desc in ipairs(container:GetDescendants()) do
                    if State.Destroyed or State.BoostRunId ~= runId then
                        return
                    end
                    pcall(simplifyInstance, desc)
                    count += 1
                    if count % 450 == 0 then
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
    end)
end

-- Hitbox implementation (auto-updates over time, clears on death, reapplies on respawn)
local function restoreHitboxForRoot(root)
    if not root then
        return
    end
    local orig = State.OriginalRoots[root]
    if orig then
        if root.Parent then
            pcall(function()
                root.Size = orig.Size
                root.Transparency = orig.Transparency
                root.Color = orig.Color
                root.Material = orig.Material
                root.CanCollide = orig.CanCollide
            end)
        end
        State.OriginalRoots[root] = nil
    elseif root.Parent and root.Material == HITBOX_MATERIAL and root.Color == HITBOX_COLOR then
        pcall(function()
            root.Size = Vector3.new(2, 2, 1)
            root.Transparency = 1
        end)
    end
end

local function applyHitbox(player, character)
    if State.Destroyed or not State.Hitbox or not player or player == LocalPlayer or not character then
        return
    end
    local root = character:FindFirstChild("HumanoidRootPart")
    if not root or not root:IsA("BasePart") then
        return
    end
    local hum = character:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health <= 0 then
        restoreHitboxForRoot(root)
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
    local targetSize = Vector3.new(State.HitboxSize, State.HitboxSize, State.HitboxSize)
    if root.Size ~= targetSize then
        root.Size = targetSize
    end
    if root.Transparency ~= State.HitboxTransparency then
        root.Transparency = State.HitboxTransparency
    end
    if root.Color ~= HITBOX_COLOR then
        root.Color = HITBOX_COLOR
    end
    if root.Material ~= HITBOX_MATERIAL then
        root.Material = HITBOX_MATERIAL
    end
    if root.CanCollide then
        root.CanCollide = false
    end
end

local function restoreAllHitboxes()
    for root in pairs(State.OriginalRoots) do
        restoreHitboxForRoot(root)
    end
end

local function refreshAllHitboxes()
    if not State.Hitbox or State.Destroyed then
        restoreAllHitboxes()
        return
    end
    for root in pairs(State.OriginalRoots) do
        if not root or not root.Parent then
            State.OriginalRoots[root] = nil
        end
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
        hl.FillColor = ESP_COLOR
        hl.OutlineColor = Color3.new(1, 1, 1)
        hl.FillTransparency = 0.5
        hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
        hl.Parent = character
    end
    hl.FillColor = ESP_COLOR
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

-- Show Username (BillboardGui above player Head)
local function clearAllNameTags()
    for plr, entry in pairs(State.NameTagEntries) do
        if entry and entry.Gui then
            pcall(function()
                entry.Gui:Destroy()
            end)
        end
        State.NameTagEntries[plr] = nil
    end
end

local function applyNameTag(player, character)
    if State.Destroyed or not player or player == LocalPlayer or not character then
        return
    end
    local adornee = character:FindFirstChild("Head") or character:FindFirstChild("HumanoidRootPart")
    local hum = character:FindFirstChildOfClass("Humanoid")
    if not adornee or (hum and hum.Health <= 0) then
        if State.NameTagEntries[player] then
            pcall(function()
                State.NameTagEntries[player].Gui:Destroy()
            end)
            State.NameTagEntries[player] = nil
        end
        return
    end

    local entry = State.NameTagEntries[player]
    if entry and (not entry.Gui or not entry.Gui.Parent or entry.Gui.Adornee ~= adornee) then
        if entry.Gui then
            pcall(function()
                entry.Gui:Destroy()
            end)
        end
        entry = nil
    end

    if not entry then
        local existing = adornee:FindFirstChild("MiniPlayerNameTag")
        if existing and existing:IsA("BillboardGui") then
            existing:Destroy()
        end
        local bb = Instance.new("BillboardGui")
        bb.Name = "MiniPlayerNameTag"
        bb.Adornee = adornee
        bb.Size = UDim2.new(0, 200, 0, 24)
        bb.StudsOffset = Vector3.new(0, 2.8, 0)
        bb.AlwaysOnTop = true
        bb.MaxDistance = 3000
        bb.LightInfluence = 0
        bb.Parent = adornee

        local lbl = Instance.new("TextLabel")
        lbl.Name = "NameText"
        lbl.Size = UDim2.new(1, 0, 1, 0)
        lbl.BackgroundTransparency = 1
        lbl.Font = Enum.Font.GothamBold
        lbl.TextSize = 12
        lbl.TextColor3 = Color3.fromRGB(255, 255, 255)
        lbl.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
        lbl.TextStrokeTransparency = 0.25
        lbl.Parent = bb

        entry = { Gui = bb, Label = lbl }
        State.NameTagEntries[player] = entry
    end

    local baseName = (player.DisplayName and player.DisplayName ~= "" and player.DisplayName ~= player.Name)
        and (player.DisplayName .. " (@" .. player.Name .. ")")
        or player.Name
    local myChar = LocalPlayer.Character
    local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
    if myRoot then
        local dist = math.floor((adornee.Position - myRoot.Position).Magnitude)
        entry.Label.Text = baseName .. " [" .. tostring(dist) .. "m]"
    else
        entry.Label.Text = baseName
    end
    entry.Gui.Enabled = State.ShowUsername
end

local function updateNameTags()
    if not State.ShowUsername or State.Destroyed then
        clearAllNameTags()
        return
    end
    local activePlayers = {}
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer then
            activePlayers[plr] = true
            local char = getPlayerCharacter(plr)
            if char then
                applyNameTag(plr, char)
            elseif State.NameTagEntries[plr] then
                pcall(function()
                    State.NameTagEntries[plr].Gui:Destroy()
                end)
                State.NameTagEntries[plr] = nil
            end
        end
    end
    for plr, entry in pairs(State.NameTagEntries) do
        if not activePlayers[plr] then
            if entry and entry.Gui then
                pcall(function()
                    entry.Gui:Destroy()
                end)
            end
            State.NameTagEntries[plr] = nil
        end
    end
end

local function bindPlayerCharacter(plr)
    if plr == LocalPlayer then
        return
    end
    if State.PlayerCharConns[plr] then
        for _, c in ipairs(State.PlayerCharConns[plr]) do
            pcall(function()
                c:Disconnect()
            end)
        end
    end
    local conns = {}
    State.PlayerCharConns[plr] = conns
    local diedConn = nil

    local function onChar(char)
        if diedConn then
            pcall(function()
                diedConn:Disconnect()
            end)
            diedConn = nil
        end
        task.spawn(function()
            if State.Destroyed or not char or not char.Parent then
                return
            end
            local root = char:FindFirstChild("HumanoidRootPart") or char:WaitForChild("HumanoidRootPart", 5)
            local hum = char:FindFirstChildOfClass("Humanoid") or char:WaitForChild("Humanoid", 5)
            if State.Destroyed or not char.Parent then
                return
            end
            if hum then
                diedConn = addConn(hum.Died:Connect(function()
                    restoreHitboxForRoot(root)
                    if State.NameTagEntries[plr] then
                        pcall(function()
                            State.NameTagEntries[plr].Gui:Destroy()
                        end)
                        State.NameTagEntries[plr] = nil
                    end
                end))
                table.insert(conns, diedConn)
            end
            if State.Hitbox and hum and hum.Health > 0 then
                applyHitbox(plr, char)
            elseif root then
                restoreHitboxForRoot(root)
            end
            if State.EspPlayer then
                applyHighlightEsp(plr, char)
            end
            if State.ShowUsername and hum and hum.Health > 0 then
                applyNameTag(plr, char)
            end
        end)
    end

    local existing = getPlayerCharacter(plr)
    if existing then
        onChar(existing)
    end
    local addedConn = addConn(plr.CharacterAdded:Connect(onChar))
    table.insert(conns, addedConn)
end

for _, plr in ipairs(Players:GetPlayers()) do
    bindPlayerCharacter(plr)
end

addConn(Players.PlayerAdded:Connect(bindPlayerCharacter))
addConn(Players.PlayerRemoving:Connect(function(plr)
    if State.PlayerCharConns[plr] then
        for _, c in ipairs(State.PlayerCharConns[plr]) do
            pcall(function()
                c:Disconnect()
            end)
        end
        State.PlayerCharConns[plr] = nil
    end
    if State.EspEntries[plr] then
        pcall(function()
            State.EspEntries[plr]:Destroy()
        end)
        State.EspEntries[plr] = nil
    end
    if State.NameTagEntries[plr] then
        pcall(function()
            State.NameTagEntries[plr].Gui:Destroy()
        end)
        State.NameTagEntries[plr] = nil
    end
end))

-- Server Hop (Random): __ServerBrowser -> Roblox Public API -> TeleportService fallback
local function fetchPublicApiServers()
    local results = {}
    local cursor = ""
    for _ = 1, 3 do
        if State.Destroyed then
            break
        end
        local url = "https://games.roblox.com/v1/games/"
            .. tostring(game.PlaceId)
            .. "/servers/Public?sortOrder=Asc&excludeFullGames=true&limit=100"
            .. (cursor ~= "" and ("&cursor=" .. cursor) or "")
        local ok, body = pcall(function()
            local raw = game:HttpGet(url)
            return HttpService:JSONDecode(raw)
        end)
        if not ok or type(body) ~= "table" or type(body.data) ~= "table" then
            break
        end
        for _, v in ipairs(body.data) do
            if type(v) == "table"
                and type(v.id) == "string"
                and v.id ~= game.JobId
                and type(v.playing) == "number"
                and type(v.maxPlayers) == "number"
                and v.playing < v.maxPlayers
                and not v.accessCode
            then
                table.insert(results, {
                    id = v.id,
                    playing = v.playing,
                    maxPlayers = v.maxPlayers,
                    source = "api",
                })
            end
        end
        if type(body.nextPageCursor) == "string" and body.nextPageCursor ~= "" then
            cursor = body.nextPageCursor
        else
            break
        end
        if #results >= 30 then
            break
        end
    end
    return results
end

local function fetchBrowserServers()
    local sb = ReplicatedStorage:FindFirstChild("__ServerBrowser")
    if not sb then
        return {}
    end
    local done = false
    local rawList = nil
    task.spawn(function()
        local ok, res = pcall(sb.InvokeServer, sb, "list")
        if ok and type(res) == "table" and next(res) then
            rawList = res
        end
        done = true
    end)
    local t0 = os.clock()
    repeat
        task.wait(0.05)
    until done or (os.clock() - t0) > 6 or State.Destroyed
    if not rawList then
        return {}
    end
    local results = {}
    for jobId, info in pairs(rawList) do
        if type(jobId) == "string" and jobId ~= game.JobId and type(info) == "table" then
            local count = tonumber(info.Count or info.count or info.Playing)
            local maxP = tonumber(info.MaxPlayers or info.maxPlayers) or game.Players.MaxPlayers or 12
            if not count or count < maxP then
                table.insert(results, {
                    id = jobId,
                    playing = count or 0,
                    maxPlayers = maxP,
                    source = "browser",
                })
            end
        end
    end
    return results
end

local function getServerCandidates(forceRefresh)
    local now = os.clock()
    local list = nil
    if not forceRefresh and State.ServerListCache and (now - State.ServerListCache.At) < 25 and #State.ServerListCache.List > 0 then
        list = State.ServerListCache.List
    else
        -- Try Roblox Public API first (fast, reliable, handles random pagination)
        local apiList = fetchPublicApiServers()
        if #apiList > 0 then
            list = apiList
        else
            list = fetchBrowserServers()
        end
        if #list > 0 then
            State.ServerListCache = { At = now, List = list }
        end
    end

    local candidates = {}
    for _, item in ipairs(list) do
        if item.id ~= game.JobId and not State.HopTried[item.id] then
            table.insert(candidates, item)
        end
    end
    if #candidates == 0 and #list > 0 then
        table.clear(State.HopTried)
        for _, item in ipairs(list) do
            if item.id ~= game.JobId then
                table.insert(candidates, item)
            end
        end
    end
    return candidates
end

local function teleportToCandidate(item, onStatus)
    local clean = string.lower((tostring(item.id or "")):gsub("%s", ""))
    if #clean ~= 36 or not string.find(clean, "^%x+%-%x+%-%x+%-%x+%-%x+$") then
        return false
    end
    if clean == string.lower(game.JobId) then
        return false
    end

    local failedMsg = nil
    local inProgress = false
    local failConn = TeleportService.TeleportInitFailed:Connect(function(plr, tpResult, errMsg)
        if plr == LocalPlayer then
            failedMsg = tostring(errMsg or tpResult)
        end
    end)
    local tpConn = LocalPlayer.OnTeleport:Connect(function(tpState)
        if tpState == Enum.TeleportState.InProgress then
            inProgress = true
        end
    end)

    if onStatus then
        onStatus("Vao " .. string.sub(clean, 1, 8) .. " (" .. tostring(item.playing) .. "/" .. tostring(item.maxPlayers) .. ")")
    end

    local sb = ReplicatedStorage:FindFirstChild("__ServerBrowser")
    if item.source == "browser" and sb then
        task.spawn(function()
            local ok = pcall(sb.InvokeServer, sb, "teleport", clean)
            if not ok then
                pcall(function()
                    TeleportService:TeleportToPlaceInstance(game.PlaceId, clean, LocalPlayer)
                end)
            end
        end)
    else
        task.spawn(function()
            local ok, err = pcall(function()
                TeleportService:TeleportToPlaceInstance(game.PlaceId, clean, LocalPlayer)
            end)
            if not ok then
                failedMsg = tostring(err)
            end
        end)
    end

    local t0 = os.clock()
    repeat
        task.wait(0.1)
    until failedMsg or State.Destroyed or (os.clock() - t0) > (inProgress and 15 or 7)

    failConn:Disconnect()
    tpConn:Disconnect()

    if failedMsg then
        if onStatus then
            onStatus("Thu sv khac...")
        end
        return false
    elseif inProgress then
        if onStatus then
            onStatus("Dang chuyen server...")
        end
        return true
    end
    return false
end

local function hopRandomServer(onStatus)
    if onStatus then
        onStatus("Dang tim server...")
    end
    local candidates = getServerCandidates(false)
    if #candidates == 0 then
        candidates = getServerCandidates(true)
    end

    local tries = 0
    while #candidates > 0 and tries < 4 and not State.Destroyed do
        tries += 1
        local idx = math.random(#candidates)
        local item = table.remove(candidates, idx)
        State.HopTried[item.id] = true
        if teleportToCandidate(item, onStatus) then
            return true
        end
        task.wait(0.6)
    end

    -- Final fallback: let Roblox pick any random server directly
    if not State.Destroyed then
        if onStatus then
            onStatus("Fallback Roblox TP...")
        end
        local ok = pcall(function()
            TeleportService:Teleport(game.PlaceId, LocalPlayer)
        end)
        if ok then
            return true
        end
    end

    if onStatus then
        onStatus("Khong hop duoc, thu lai")
    end
    return false
end

local function getAimTargetPart()
    local myChar = LocalPlayer.Character
    local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
    if not myRoot then
        return nil
    end

    if State.AimTargetName and State.AimTargetName ~= "Nearest" then
        local targetPlr = Players:FindFirstChild(State.AimTargetName)
        if targetPlr and targetPlr ~= LocalPlayer and targetPlr.Character then
            local tHum = targetPlr.Character:FindFirstChildOfClass("Humanoid")
            local tRoot = targetPlr.Character:FindFirstChild("HumanoidRootPart")
            if tHum and tHum.Health > 0 and tRoot then
                return tRoot
            end
        end
    end

    local bestRoot = nil
    local bestDist = 2500
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer and plr.Character then
            local tHum = plr.Character:FindFirstChildOfClass("Humanoid")
            local tRoot = plr.Character:FindFirstChild("HumanoidRootPart")
            if tHum and tHum.Health > 0 and tRoot then
                local d = (tRoot.Position - myRoot.Position).Magnitude
                if d < bestDist then
                    bestDist = d
                    bestRoot = tRoot
                end
            end
        end
    end
    return bestRoot
end

-- Build Fluent-style translucent tabbed UI + circular draggable Logo toggle
local gui = Instance.new("ScreenGui")
gui.Name = "MiniPvpFpsGui"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = GuiRoot

local logoBtn = Instance.new("ImageButton")
logoBtn.Name = "LogoToggle"
logoBtn.Size = UDim2.new(0, 62, 0, 62)
logoBtn.Position = UDim2.new(0, 28, 0, 40)
logoBtn.BackgroundColor3 = Color3.fromRGB(24, 24, 28)
logoBtn.BackgroundTransparency = 0.2
logoBtn.Image = LOGO_IMAGE
logoBtn.BorderSizePixel = 0
logoBtn.ZIndex = 3
logoBtn.Parent = gui
Instance.new("UICorner", logoBtn).CornerRadius = UDim.new(1, 0)

local WIN_W, WIN_H = 470, 330
local SIDEBAR_W = 128

local main = Instance.new("Frame")
main.Name = "FluentWindow"
main.Size = UDim2.new(0, WIN_W, 0, WIN_H)
main.Position = UDim2.new(0.5, -math.floor(WIN_W / 2), 0.5, -math.floor(WIN_H / 2))
main.BackgroundColor3 = Color3.fromRGB(22, 22, 26)
main.BackgroundTransparency = 0.08
main.BorderSizePixel = 0
main.ZIndex = 2
main.ClipsDescendants = true
main.Parent = gui
Instance.new("UICorner", main).CornerRadius = UDim.new(0, 10)

local stroke = Instance.new("UIStroke")
stroke.Color = Color3.fromRGB(72, 74, 84)
stroke.Thickness = 1
stroke.Transparency = 0.25
stroke.Parent = main

-- Top title bar
local topBar = Instance.new("Frame")
topBar.Size = UDim2.new(1, 0, 0, 38)
topBar.BackgroundTransparency = 1
topBar.BorderSizePixel = 0
topBar.Parent = main

local titleLbl = Instance.new("TextLabel")
titleLbl.Size = UDim2.new(0, 92, 1, 0)
titleLbl.Position = UDim2.new(0, 14, 0, 0)
titleLbl.BackgroundTransparency = 1
titleLbl.Text = "MiniPvpFps"
titleLbl.TextColor3 = Color3.fromRGB(240, 242, 248)
titleLbl.Font = Enum.Font.GothamBold
titleLbl.TextSize = 13
titleLbl.TextXAlignment = Enum.TextXAlignment.Left
titleLbl.Parent = topBar

local creditLbl = Instance.new("TextLabel")
creditLbl.Size = UDim2.new(0, 140, 1, 0)
creditLbl.Position = UDim2.new(0, 102, 0, 0)
creditLbl.BackgroundTransparency = 1
creditLbl.Text = "by @iamhalis"
creditLbl.TextColor3 = Color3.fromRGB(140, 144, 158)
creditLbl.Font = Enum.Font.Gotham
creditLbl.TextSize = 12
creditLbl.TextXAlignment = Enum.TextXAlignment.Left
creditLbl.Parent = topBar

local function makeTopIconBtn(text, xOffset, hoverBg)
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(0, 30, 0, 24)
    b.Position = UDim2.new(1, xOffset, 0, 7)
    b.BackgroundColor3 = hoverBg
    b.BackgroundTransparency = 1
    b.Text = text
    b.TextColor3 = Color3.fromRGB(210, 214, 224)
    b.Font = Enum.Font.GothamBold
    b.TextSize = 14
    b.BorderSizePixel = 0
    b.AutoButtonColor = false
    b.Parent = topBar
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 6)
    b.MouseEnter:Connect(function()
        b.BackgroundTransparency = 0.25
    end)
    b.MouseLeave:Connect(function()
        b.BackgroundTransparency = 1
    end)
    return b
end

local hideBtn = makeTopIconBtn("—", -70, Color3.fromRGB(70, 74, 88))
local destroyBtn = makeTopIconBtn("×", -36, Color3.fromRGB(192, 57, 43))

-- Dragging helper (supports mouse & touch; tap without dragging fires onClick)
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

-- Sidebar + Content divider
local topDivider = Instance.new("Frame")
topDivider.Size = UDim2.new(1, 0, 0, 1)
topDivider.Position = UDim2.new(0, 0, 0, 38)
topDivider.BackgroundColor3 = Color3.fromRGB(58, 60, 68)
topDivider.BackgroundTransparency = 0.55
topDivider.BorderSizePixel = 0
topDivider.Parent = main

local sidebar = Instance.new("Frame")
sidebar.Size = UDim2.new(0, SIDEBAR_W, 1, -39)
sidebar.Position = UDim2.new(0, 0, 0, 39)
sidebar.BackgroundTransparency = 1
sidebar.Parent = main

local sidePad = Instance.new("UIPadding")
sidePad.PaddingTop = UDim.new(0, 10)
sidePad.PaddingLeft = UDim.new(0, 8)
sidePad.PaddingRight = UDim.new(0, 8)
sidePad.Parent = sidebar

local sideLayout = Instance.new("UIListLayout")
sideLayout.Padding = UDim.new(0, 4)
sideLayout.SortOrder = Enum.SortOrder.LayoutOrder
sideLayout.Parent = sidebar

local sideDivider = Instance.new("Frame")
sideDivider.Size = UDim2.new(0, 1, 1, -39)
sideDivider.Position = UDim2.new(0, SIDEBAR_W, 0, 39)
sideDivider.BackgroundColor3 = Color3.fromRGB(58, 60, 68)
sideDivider.BackgroundTransparency = 0.55
sideDivider.BorderSizePixel = 0
sideDivider.Parent = main

local contentArea = Instance.new("Frame")
contentArea.Size = UDim2.new(1, -(SIDEBAR_W + 1), 1, -39)
contentArea.Position = UDim2.new(0, SIDEBAR_W + 1, 0, 39)
contentArea.BackgroundTransparency = 1
contentArea.Parent = main

local pageTitleLbl = Instance.new("TextLabel")
pageTitleLbl.Size = UDim2.new(1, -28, 0, 30)
pageTitleLbl.Position = UDim2.new(0, 16, 0, 10)
pageTitleLbl.BackgroundTransparency = 1
pageTitleLbl.Text = "Aim"
pageTitleLbl.TextColor3 = Color3.fromRGB(245, 246, 250)
pageTitleLbl.Font = Enum.Font.GothamBold
pageTitleLbl.TextSize = 20
pageTitleLbl.TextXAlignment = Enum.TextXAlignment.Left
pageTitleLbl.Parent = contentArea

-- Tab system
local tabBtns = {}
local tabIndicators = {}
local tabPages = {}
local activeTabName = nil

local function selectTab(name)
    activeTabName = name
    pageTitleLbl.Text = name
    for k, page in pairs(tabPages) do
        local isActive = (k == name)
        page.Visible = isActive
        local b = tabBtns[k]
        local ind = tabIndicators[k]
        if b then
            b.BackgroundTransparency = isActive and 0.6 or 1
            b.TextColor3 = isActive and Color3.fromRGB(245, 246, 250) or Color3.fromRGB(168, 172, 184)
        end
        if ind then
            ind.Visible = isActive
        end
    end
end

local function createTab(name, icon, order)
    local btn = Instance.new("TextButton")
    btn.LayoutOrder = order
    btn.Size = UDim2.new(1, 0, 0, 32)
    btn.BackgroundColor3 = Color3.fromRGB(58, 62, 74)
    btn.BackgroundTransparency = 1
    btn.Text = "   " .. icon .. "   " .. name
    btn.TextColor3 = Color3.fromRGB(168, 172, 184)
    btn.Font = Enum.Font.GothamSemibold
    btn.TextSize = 12
    btn.TextXAlignment = Enum.TextXAlignment.Left
    btn.BorderSizePixel = 0
    btn.AutoButtonColor = false
    btn.Parent = sidebar
    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 6)

    local indicator = Instance.new("Frame")
    indicator.Size = UDim2.new(0, 3, 0, 16)
    indicator.Position = UDim2.new(0, 2, 0.5, -8)
    indicator.BackgroundColor3 = Color3.fromRGB(96, 175, 255)
    indicator.BorderSizePixel = 0
    indicator.Visible = false
    indicator.Parent = btn
    Instance.new("UICorner", indicator).CornerRadius = UDim.new(1, 0)

    local page = Instance.new("ScrollingFrame")
    page.Name = name .. "Page"
    page.Size = UDim2.new(1, -24, 1, -54)
    page.Position = UDim2.new(0, 14, 0, 44)
    page.BackgroundTransparency = 1
    page.BorderSizePixel = 0
    page.ScrollBarThickness = 3
    page.ScrollBarImageColor3 = Color3.fromRGB(95, 100, 118)
    page.AutomaticCanvasSize = Enum.AutomaticSize.Y
    page.CanvasSize = UDim2.new(0, 0, 0, 0)
    page.Visible = false
    page.Parent = contentArea

    local pLayout = Instance.new("UIListLayout")
    pLayout.Padding = UDim.new(0, 6)
    pLayout.SortOrder = Enum.SortOrder.LayoutOrder
    pLayout.Parent = page

    local pPad = Instance.new("UIPadding")
    pPad.PaddingTop = UDim.new(0, 2)
    pPad.PaddingBottom = UDim.new(0, 10)
    pPad.PaddingRight = UDim.new(0, 6)
    pPad.Parent = page

    btn.MouseButton1Click:Connect(function()
        selectTab(name)
    end)

    tabBtns[name] = btn
    tabIndicators[name] = indicator
    tabPages[name] = page
    return page
end

-- Fluent card widget builders
local function makeSection(parent, order, text)
    local lbl = Instance.new("TextLabel")
    lbl.LayoutOrder = order
    lbl.Size = UDim2.new(1, 0, 0, 18)
    lbl.BackgroundTransparency = 1
    lbl.Text = text
    lbl.TextColor3 = Color3.fromRGB(150, 156, 172)
    lbl.Font = Enum.Font.GothamBold
    lbl.TextSize = 11
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Parent = parent
    return lbl
end

local function makeCardStroke(inst)
    local st = Instance.new("UIStroke")
    st.Color = Color3.fromRGB(72, 76, 88)
    st.Thickness = 1
    st.Transparency = 0.5
    st.Parent = inst
end

local function makeToggle(parent, labelText, order, initialValue, onChanged, accentColor)
    local btn = Instance.new("TextButton")
    btn.LayoutOrder = order
    btn.Size = UDim2.new(1, 0, 0, 32)
    btn.BackgroundColor3 = Color3.fromRGB(38, 40, 48)
    btn.BackgroundTransparency = 0.2
    btn.Text = ""
    btn.BorderSizePixel = 0
    btn.AutoButtonColor = false
    btn.Parent = parent
    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 7)
    makeCardStroke(btn)

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, -64, 1, 0)
    lbl.Position = UDim2.new(0, 12, 0, 0)
    lbl.BackgroundTransparency = 1
    lbl.Text = labelText
    lbl.TextColor3 = Color3.fromRGB(235, 238, 246)
    lbl.Font = Enum.Font.GothamSemibold
    lbl.TextSize = 12
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Parent = btn

    local pill = Instance.new("Frame")
    pill.Size = UDim2.new(0, 38, 0, 18)
    pill.Position = UDim2.new(1, -48, 0.5, -9)
    pill.BorderSizePixel = 0
    pill.Parent = btn
    Instance.new("UICorner", pill).CornerRadius = UDim.new(1, 0)

    local dot = Instance.new("Frame")
    dot.Size = UDim2.new(0, 14, 0, 14)
    dot.BackgroundColor3 = Color3.new(1, 1, 1)
    dot.BorderSizePixel = 0
    dot.Parent = pill
    Instance.new("UICorner", dot).CornerRadius = UDim.new(1, 0)

    local onBg = accentColor or Color3.fromRGB(76, 165, 255)
    local offBg = Color3.fromRGB(64, 68, 80)
    local value = initialValue and true or false
    local function render()
        pill.BackgroundColor3 = value and onBg or offBg
        dot.Position = value and UDim2.new(1, -16, 0.5, -7) or UDim2.new(0, 2, 0.5, -7)
    end
    local function set(v, skipSave)
        value = v and true or false
        render()
        onChanged(value, skipSave)
    end
    render()
    btn.MouseButton1Click:Connect(function()
        set(not value, false)
    end)
    return btn, set
end

local function makeActionBtn(parent, order, text, color)
    local btn = Instance.new("TextButton")
    btn.LayoutOrder = order
    btn.Size = UDim2.new(1, 0, 0, 32)
    btn.BackgroundColor3 = color or Color3.fromRGB(48, 52, 64)
    btn.BackgroundTransparency = 0.15
    btn.TextColor3 = Color3.fromRGB(240, 242, 248)
    btn.Font = Enum.Font.GothamSemibold
    btn.TextSize = 12
    btn.BorderSizePixel = 0
    btn.Text = text
    btn.Parent = parent
    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 7)
    makeCardStroke(btn)
    return btn
end

local function formatBindKey(k)
    if k == "" or k == nil then
        return "None"
    elseif k == "LeftControl" or k == "RightControl" or k == "Ctrl" then
        return "Ctrl"
    end
    return tostring(k)
end

local function matchesBindKey(savedKey, keyCode)
    if savedKey == "" or savedKey == nil then
        return false
    end
    if savedKey == "Ctrl" then
        return keyCode == Enum.KeyCode.LeftControl or keyCode == Enum.KeyCode.RightControl
    end
    return keyCode.Name == savedKey
end

-- Create 3 clean tabs matching features
local aimPage = createTab("Aim", "◎", 1)
local visualPage = createTab("Visual", "◉", 2)
local miscPage = createTab("Misc", "•••", 3)

-- Floating draggable buttons (independent from main window)
local aimFloatBtn = Instance.new("TextButton")
aimFloatBtn.Name = "MiniAimFloatBtn"
aimFloatBtn.Size = UDim2.new(0, 88, 0, 32)
aimFloatBtn.Position = UDim2.new(1, -104, 0.5, -18)
aimFloatBtn.BackgroundColor3 = Color3.fromRGB(36, 41, 54)
aimFloatBtn.BackgroundTransparency = 0.15
aimFloatBtn.TextColor3 = Color3.fromRGB(235, 240, 250)
aimFloatBtn.Font = Enum.Font.GothamBold
aimFloatBtn.TextSize = 12
aimFloatBtn.Text = "AIM: OFF"
aimFloatBtn.BorderSizePixel = 0
aimFloatBtn.ZIndex = 3
aimFloatBtn.Visible = State.AimFloatVisible
aimFloatBtn.Parent = gui
Instance.new("UICorner", aimFloatBtn).CornerRadius = UDim.new(0, 8)
local aimFloatStroke = Instance.new("UIStroke")
aimFloatStroke.Color = Color3.fromRGB(70, 80, 105)
aimFloatStroke.Thickness = 1
aimFloatStroke.Parent = aimFloatBtn

local hbFloatBtn = Instance.new("TextButton")
hbFloatBtn.Name = "MiniHitboxFloatBtn"
hbFloatBtn.Size = UDim2.new(0, 88, 0, 32)
hbFloatBtn.Position = UDim2.new(1, -104, 0.5, 22)
hbFloatBtn.BackgroundColor3 = State.Hitbox and Color3.fromRGB(0, 140, 215) or Color3.fromRGB(36, 41, 54)
hbFloatBtn.BackgroundTransparency = 0.15
hbFloatBtn.TextColor3 = Color3.fromRGB(235, 240, 250)
hbFloatBtn.Font = Enum.Font.GothamBold
hbFloatBtn.TextSize = 12
hbFloatBtn.Text = State.Hitbox and "HB: ON" or "HB: OFF"
hbFloatBtn.BorderSizePixel = 0
hbFloatBtn.ZIndex = 3
hbFloatBtn.Visible = State.HitboxFloatVisible
hbFloatBtn.Parent = gui
Instance.new("UICorner", hbFloatBtn).CornerRadius = UDim.new(0, 8)
local hbFloatStroke = Instance.new("UIStroke")
hbFloatStroke.Color = Color3.fromRGB(70, 80, 105)
hbFloatStroke.Thickness = 1
hbFloatStroke.Parent = hbFloatBtn

-- ==================== TAB 1: AIM ====================
makeSection(aimPage, 1, "AIMBOT")

local function syncAimUi()
    local onColor = Color3.fromRGB(220, 70, 70)
    local offColor = Color3.fromRGB(36, 41, 54)
    aimFloatBtn.BackgroundColor3 = State.AimEnabled and onColor or offColor
    aimFloatBtn.Text = State.AimEnabled and "AIM: ON" or "AIM: OFF"
end

local _, setAimToggle = makeToggle(aimPage, "Aim Selected", 2, State.AimEnabled, function(v)
    State.AimEnabled = v
    syncAimUi()
end, Color3.fromRGB(220, 70, 70))

makeDraggable(aimFloatBtn, aimFloatBtn, function()
    setAimToggle(not State.AimEnabled, true)
end)

-- Collapsible Aim Target dropdown
local DROP_LIST_HEIGHT = 96
local aimDropdownOpen = false
local aimDropWrap = Instance.new("Frame")
aimDropWrap.LayoutOrder = 3
aimDropWrap.Size = UDim2.new(1, 0, 0, 30)
aimDropWrap.BackgroundTransparency = 1
aimDropWrap.ClipsDescendants = true
aimDropWrap.Parent = aimPage

local aimDropHeader = Instance.new("TextButton")
aimDropHeader.Size = UDim2.new(1, 0, 0, 30)
aimDropHeader.BackgroundColor3 = Color3.fromRGB(38, 40, 48)
aimDropHeader.BackgroundTransparency = 0.2
aimDropHeader.TextColor3 = Color3.fromRGB(235, 238, 246)
aimDropHeader.Font = Enum.Font.GothamSemibold
aimDropHeader.TextSize = 11
aimDropHeader.BorderSizePixel = 0
aimDropHeader.Text = "Target: " .. tostring(State.AimTargetName) .. "  ▾"
aimDropHeader.Parent = aimDropWrap
Instance.new("UICorner", aimDropHeader).CornerRadius = UDim.new(0, 7)
makeCardStroke(aimDropHeader)

local aimDropList = Instance.new("ScrollingFrame")
aimDropList.Size = UDim2.new(1, 0, 0, DROP_LIST_HEIGHT)
aimDropList.Position = UDim2.new(0, 0, 0, 34)
aimDropList.BackgroundColor3 = Color3.fromRGB(28, 30, 36)
aimDropList.BorderSizePixel = 0
aimDropList.ScrollBarThickness = 3
aimDropList.AutomaticCanvasSize = Enum.AutomaticSize.Y
aimDropList.CanvasSize = UDim2.new(0, 0, 0, 0)
aimDropList.Visible = false
aimDropList.Parent = aimDropWrap
Instance.new("UICorner", aimDropList).CornerRadius = UDim.new(0, 7)
makeCardStroke(aimDropList)

local aimDropPad = Instance.new("UIPadding")
aimDropPad.PaddingTop = UDim.new(0, 4)
aimDropPad.PaddingBottom = UDim.new(0, 4)
aimDropPad.PaddingLeft = UDim.new(0, 4)
aimDropPad.PaddingRight = UDim.new(0, 4)
aimDropPad.Parent = aimDropList

local aimDropLayout = Instance.new("UIListLayout")
aimDropLayout.Padding = UDim.new(0, 3)
aimDropLayout.SortOrder = Enum.SortOrder.LayoutOrder
aimDropLayout.Parent = aimDropList

local function setAimDropdownOpen(open)
    aimDropdownOpen = open and true or false
    aimDropList.Visible = aimDropdownOpen
    aimDropWrap.Size = aimDropdownOpen and UDim2.new(1, 0, 0, 34 + DROP_LIST_HEIGHT) or UDim2.new(1, 0, 0, 30)
    aimDropHeader.Text = "Target: " .. tostring(State.AimTargetName) .. (aimDropdownOpen and "  ▴" or "  ▾")
end

local function populateAimDropdown()
    for _, child in ipairs(aimDropList:GetChildren()) do
        if child:IsA("TextButton") then
            child:Destroy()
        end
    end
    local names = { "Nearest" }
    local others = {}
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer then
            table.insert(others, plr.Name)
        end
    end
    table.sort(others)
    for _, n in ipairs(others) do
        table.insert(names, n)
    end
    for idx, name in ipairs(names) do
        local itemBtn = Instance.new("TextButton")
        itemBtn.LayoutOrder = idx
        itemBtn.Size = UDim2.new(1, 0, 0, 22)
        itemBtn.BackgroundColor3 = (name == State.AimTargetName) and Color3.fromRGB(56, 130, 210) or Color3.fromRGB(42, 46, 56)
        itemBtn.TextColor3 = Color3.fromRGB(235, 240, 250)
        itemBtn.Font = Enum.Font.Gotham
        itemBtn.TextSize = 11
        itemBtn.Text = name
        itemBtn.BorderSizePixel = 0
        itemBtn.Parent = aimDropList
        Instance.new("UICorner", itemBtn).CornerRadius = UDim.new(0, 5)
        itemBtn.MouseButton1Click:Connect(function()
            State.AimTargetName = name
            setAimDropdownOpen(false)
        end)
    end
end

aimDropHeader.MouseButton1Click:Connect(function()
    if aimDropdownOpen then
        setAimDropdownOpen(false)
    else
        populateAimDropdown()
        setAimDropdownOpen(true)
    end
end)

local aimCfgRow = Instance.new("Frame")
aimCfgRow.LayoutOrder = 4
aimCfgRow.Size = UDim2.new(1, 0, 0, 28)
aimCfgRow.BackgroundTransparency = 1
aimCfgRow.Parent = aimPage

local aimKeyBtn = Instance.new("TextButton")
aimKeyBtn.Size = UDim2.new(0.5, -3, 1, 0)
aimKeyBtn.Position = UDim2.new(0, 0, 0, 0)
aimKeyBtn.BackgroundColor3 = Color3.fromRGB(44, 48, 60)
aimKeyBtn.TextColor3 = Color3.fromRGB(235, 240, 250)
aimKeyBtn.Font = Enum.Font.GothamSemibold
aimKeyBtn.TextSize = 11
aimKeyBtn.BorderSizePixel = 0
aimKeyBtn.Text = "Aim Key: " .. formatBindKey(State.AimKey)
aimKeyBtn.Parent = aimCfgRow
Instance.new("UICorner", aimKeyBtn).CornerRadius = UDim.new(0, 6)
makeCardStroke(aimKeyBtn)

local aimFloatToggleBtn = Instance.new("TextButton")
aimFloatToggleBtn.Size = UDim2.new(0.5, -3, 1, 0)
aimFloatToggleBtn.Position = UDim2.new(0.5, 3, 0, 0)
aimFloatToggleBtn.BackgroundColor3 = State.AimFloatVisible and Color3.fromRGB(39, 174, 96) or Color3.fromRGB(38, 40, 48)
aimFloatToggleBtn.TextColor3 = Color3.fromRGB(235, 240, 250)
aimFloatToggleBtn.Font = Enum.Font.GothamSemibold
aimFloatToggleBtn.TextSize = 11
aimFloatToggleBtn.BorderSizePixel = 0
aimFloatToggleBtn.Text = State.AimFloatVisible and "Float Aim: ON" or "Float Aim: OFF"
aimFloatToggleBtn.Parent = aimCfgRow
Instance.new("UICorner", aimFloatToggleBtn).CornerRadius = UDim.new(0, 6)
makeCardStroke(aimFloatToggleBtn)

aimFloatToggleBtn.MouseButton1Click:Connect(function()
    State.AimFloatVisible = not State.AimFloatVisible
    aimFloatBtn.Visible = State.AimFloatVisible
    aimFloatToggleBtn.BackgroundColor3 = State.AimFloatVisible and Color3.fromRGB(39, 174, 96) or Color3.fromRGB(38, 40, 48)
    aimFloatToggleBtn.Text = State.AimFloatVisible and "Float Aim: ON" or "Float Aim: OFF"
    saveConfig()
end)

-- HITBOX controls in Aim tab
makeSection(aimPage, 5, "HITBOX")

local function syncHitboxFloat()
    hbFloatBtn.BackgroundColor3 = State.Hitbox and Color3.fromRGB(0, 140, 215) or Color3.fromRGB(36, 41, 54)
    hbFloatBtn.Text = State.Hitbox and "HB: ON" or "HB: OFF"
end

local _, setHitboxToggle = makeToggle(aimPage, "Hitbox", 6, State.Hitbox, function(v, skipSave)
    State.Hitbox = v
    refreshAllHitboxes()
    syncHitboxFloat()
    if not skipSave then
        saveConfig()
    end
end, Color3.fromRGB(0, 155, 235))

makeDraggable(hbFloatBtn, hbFloatBtn, function()
    setHitboxToggle(not State.Hitbox, false)
end)

local hbCfgRow = Instance.new("Frame")
hbCfgRow.LayoutOrder = 7
hbCfgRow.Size = UDim2.new(1, 0, 0, 28)
hbCfgRow.BackgroundTransparency = 1
hbCfgRow.Parent = aimPage

local hbKeyBtn = Instance.new("TextButton")
hbKeyBtn.Size = UDim2.new(0.5, -3, 1, 0)
hbKeyBtn.Position = UDim2.new(0, 0, 0, 0)
hbKeyBtn.BackgroundColor3 = Color3.fromRGB(44, 48, 60)
hbKeyBtn.TextColor3 = Color3.fromRGB(235, 240, 250)
hbKeyBtn.Font = Enum.Font.GothamSemibold
hbKeyBtn.TextSize = 11
hbKeyBtn.BorderSizePixel = 0
hbKeyBtn.Text = "HB Key: " .. formatBindKey(State.HitboxKey)
hbKeyBtn.Parent = hbCfgRow
Instance.new("UICorner", hbKeyBtn).CornerRadius = UDim.new(0, 6)
makeCardStroke(hbKeyBtn)

local hbFloatToggleBtn = Instance.new("TextButton")
hbFloatToggleBtn.Size = UDim2.new(0.5, -3, 1, 0)
hbFloatToggleBtn.Position = UDim2.new(0.5, 3, 0, 0)
hbFloatToggleBtn.BackgroundColor3 = State.HitboxFloatVisible and Color3.fromRGB(39, 174, 96) or Color3.fromRGB(38, 40, 48)
hbFloatToggleBtn.TextColor3 = Color3.fromRGB(235, 240, 250)
hbFloatToggleBtn.Font = Enum.Font.GothamSemibold
hbFloatToggleBtn.TextSize = 11
hbFloatToggleBtn.BorderSizePixel = 0
hbFloatToggleBtn.Text = State.HitboxFloatVisible and "Float HB: ON" or "Float HB: OFF"
hbFloatToggleBtn.Parent = hbCfgRow
Instance.new("UICorner", hbFloatToggleBtn).CornerRadius = UDim.new(0, 6)
makeCardStroke(hbFloatToggleBtn)

hbFloatToggleBtn.MouseButton1Click:Connect(function()
    State.HitboxFloatVisible = not State.HitboxFloatVisible
    hbFloatBtn.Visible = State.HitboxFloatVisible
    hbFloatToggleBtn.BackgroundColor3 = State.HitboxFloatVisible and Color3.fromRGB(39, 174, 96) or Color3.fromRGB(38, 40, 48)
    hbFloatToggleBtn.Text = State.HitboxFloatVisible and "Float HB: ON" or "Float HB: OFF"
    saveConfig()
end)

local sizeRow = Instance.new("Frame")
sizeRow.LayoutOrder = 8
sizeRow.Size = UDim2.new(1, 0, 0, 28)
sizeRow.BackgroundTransparency = 1
sizeRow.Parent = aimPage

local minusBtn = Instance.new("TextButton")
minusBtn.Size = UDim2.new(0, 48, 1, 0)
minusBtn.Position = UDim2.new(0, 0, 0, 0)
minusBtn.BackgroundColor3 = Color3.fromRGB(44, 48, 60)
minusBtn.Text = "-"
minusBtn.TextColor3 = Color3.new(1, 1, 1)
minusBtn.Font = Enum.Font.GothamBold
minusBtn.TextSize = 15
minusBtn.BorderSizePixel = 0
minusBtn.Parent = sizeRow
Instance.new("UICorner", minusBtn).CornerRadius = UDim.new(0, 6)
makeCardStroke(minusBtn)

local sizeBox = Instance.new("TextBox")
sizeBox.Size = UDim2.new(1, -108, 1, 0)
sizeBox.Position = UDim2.new(0, 54, 0, 0)
sizeBox.BackgroundColor3 = Color3.fromRGB(30, 32, 40)
sizeBox.Text = tostring(State.HitboxSize)
sizeBox.ClearTextOnFocus = false
sizeBox.PlaceholderText = "Hitbox Size (1-50)"
sizeBox.TextColor3 = Color3.new(1, 1, 1)
sizeBox.Font = Enum.Font.GothamBold
sizeBox.TextSize = 12
sizeBox.BorderSizePixel = 0
sizeBox.Parent = sizeRow
Instance.new("UICorner", sizeBox).CornerRadius = UDim.new(0, 6)
makeCardStroke(sizeBox)

local plusBtn = Instance.new("TextButton")
plusBtn.Size = UDim2.new(0, 48, 1, 0)
plusBtn.Position = UDim2.new(1, -48, 0, 0)
plusBtn.BackgroundColor3 = Color3.fromRGB(44, 48, 60)
plusBtn.Text = "+"
plusBtn.TextColor3 = Color3.new(1, 1, 1)
plusBtn.Font = Enum.Font.GothamBold
plusBtn.TextSize = 15
plusBtn.BorderSizePixel = 0
plusBtn.Parent = sizeRow
Instance.new("UICorner", plusBtn).CornerRadius = UDim.new(0, 6)
makeCardStroke(plusBtn)

minusBtn.MouseButton1Click:Connect(function()
    State.HitboxSize = math.max(1, State.HitboxSize - 1)
    sizeBox.Text = tostring(State.HitboxSize)
    refreshAllHitboxes()
    saveConfig()
end)

plusBtn.MouseButton1Click:Connect(function()
    State.HitboxSize = math.min(50, State.HitboxSize + 1)
    sizeBox.Text = tostring(State.HitboxSize)
    refreshAllHitboxes()
    saveConfig()
end)

sizeBox.FocusLost:Connect(function()
    local val = tonumber(sizeBox.Text)
    if val then
        State.HitboxSize = math.clamp(math.floor(val), 1, 50)
        sizeBox.Text = tostring(State.HitboxSize)
        refreshAllHitboxes()
        saveConfig()
    else
        sizeBox.Text = tostring(State.HitboxSize)
    end
end)

local sliderWrap = Instance.new("Frame")
sliderWrap.LayoutOrder = 9
sliderWrap.Size = UDim2.new(1, 0, 0, 34)
sliderWrap.BackgroundColor3 = Color3.fromRGB(38, 40, 48)
sliderWrap.BackgroundTransparency = 0.2
sliderWrap.BorderSizePixel = 0
sliderWrap.Parent = aimPage
Instance.new("UICorner", sliderWrap).CornerRadius = UDim.new(0, 7)
makeCardStroke(sliderWrap)

local transLbl = Instance.new("TextLabel")
transLbl.Size = UDim2.new(1, -20, 0, 16)
transLbl.Position = UDim2.new(0, 10, 0, 2)
transLbl.BackgroundTransparency = 1
transLbl.Text = string.format("Hitbox Transparency: %.2f", State.HitboxTransparency)
transLbl.TextColor3 = Color3.fromRGB(205, 210, 224)
transLbl.Font = Enum.Font.Gotham
transLbl.TextSize = 11
transLbl.TextXAlignment = Enum.TextXAlignment.Left
transLbl.Parent = sliderWrap

local sliderBar = Instance.new("Frame")
sliderBar.Size = UDim2.new(1, -20, 0, 6)
sliderBar.Position = UDim2.new(0, 10, 0, 22)
sliderBar.BackgroundColor3 = Color3.fromRGB(62, 66, 78)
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
sliderKnob.Size = UDim2.new(0, 12, 0, 12)
sliderKnob.Position = UDim2.new(1 - State.HitboxTransparency, -6, 0.5, -6)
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
        sliderKnob.Position = UDim2.new(rel, -6, 0.5, -6)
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
        if draggingSlider and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
            draggingSlider = false
            saveConfig()
        end
    end))
    addConn(UserInputService.InputChanged:Connect(function(input)
        if draggingSlider and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            updateSliderFromX(input.Position.X)
        end
    end))
end

-- Keybind handlers (shared between Aim and Hitbox)
local function resetKeyBtnLabels()
    aimKeyBtn.Text = "Aim Key: " .. formatBindKey(State.AimKey)
    aimKeyBtn.BackgroundColor3 = Color3.fromRGB(44, 48, 60)
    hbKeyBtn.Text = "HB Key: " .. formatBindKey(State.HitboxKey)
    hbKeyBtn.BackgroundColor3 = Color3.fromRGB(44, 48, 60)
end

hbKeyBtn.MouseButton1Click:Connect(function()
    resetKeyBtnLabels()
    State.BindingTarget = "hitbox"
    hbKeyBtn.Text = "Press key... (Esc=Off)"
    hbKeyBtn.BackgroundColor3 = Color3.fromRGB(115, 75, 195)
end)

aimKeyBtn.MouseButton1Click:Connect(function()
    resetKeyBtnLabels()
    State.BindingTarget = "aim"
    aimKeyBtn.Text = "Press key... (Esc=Off)"
    aimKeyBtn.BackgroundColor3 = Color3.fromRGB(115, 75, 195)
end)

addConn(UserInputService.InputBegan:Connect(function(input, gameProcessed)
    if State.Destroyed then
        return
    end
    if State.BindingTarget then
        if input.UserInputType == Enum.UserInputType.Keyboard then
            local val = ""
            if input.KeyCode == Enum.KeyCode.Escape then
                val = ""
            elseif input.KeyCode == Enum.KeyCode.LeftControl or input.KeyCode == Enum.KeyCode.RightControl then
                val = "Ctrl"
            else
                val = input.KeyCode.Name
            end
            if State.BindingTarget == "aim" then
                State.AimKey = val
            elseif State.BindingTarget == "hitbox" then
                State.HitboxKey = val
            end
            State.BindingTarget = nil
            resetKeyBtnLabels()
            saveConfig()
        end
        return
    end
    if not gameProcessed and input.UserInputType == Enum.UserInputType.Keyboard then
        if matchesBindKey(State.AimKey, input.KeyCode) then
            setAimToggle(not State.AimEnabled, true)
        end
        if matchesBindKey(State.HitboxKey, input.KeyCode) then
            setHitboxToggle(not State.Hitbox, false)
        end
    end
end))

addConn(RunService.RenderStepped:Connect(function()
    if State.Destroyed or not State.AimEnabled then
        return
    end
    local cam = workspace.CurrentCamera
    local targetPart = getAimTargetPart()
    if cam and targetPart then
        cam.CFrame = CFrame.lookAt(cam.CFrame.Position, targetPart.Position)
    end
end))

-- ==================== TAB 2: VISUAL ====================
makeSection(visualPage, 1, "PLAYER ESP")

makeToggle(visualPage, "ESP Highlight", 2, State.EspPlayer, function(v, skipSave)
    State.EspPlayer = v
    if v then
        updateEspPlayers()
    else
        clearAllEsp()
    end
    if not skipSave then
        saveConfig()
    end
end, Color3.fromRGB(235, 85, 85))

makeToggle(visualPage, "Show Username", 3, State.ShowUsername, function(v, skipSave)
    State.ShowUsername = v
    if v then
        updateNameTags()
    else
        clearAllNameTags()
    end
    if not skipSave then
        saveConfig()
    end
end, Color3.fromRGB(76, 165, 255))

-- ==================== TAB 3: MISC ====================
makeSection(miscPage, 1, "PERFORMANCE")

local boostModes = { "OFF", "Normal", "Ultra" }
local boostColors = {
    OFF = Color3.fromRGB(42, 46, 56),
    Normal = Color3.fromRGB(39, 174, 96),
    Ultra = Color3.fromRGB(230, 126, 34),
}
local boostIdx = table.find(boostModes, State.BoostMode) or 1
local boostBtn = makeActionBtn(miscPage, 2, "Boost Fps: " .. State.BoostMode, boostColors[State.BoostMode] or boostColors.OFF)
boostBtn.MouseButton1Click:Connect(function()
    boostIdx = boostIdx % #boostModes + 1
    local mode = boostModes[boostIdx]
    State.BoostMode = mode
    boostBtn.BackgroundColor3 = boostColors[mode]
    boostBtn.Text = "Boost Fps: " .. mode
    applyBoostFps(mode)
    saveConfig()
end)

makeSection(miscPage, 3, "SERVER")

local hopBtn = makeActionBtn(miscPage, 4, "Hop Server (Random)", Color3.fromRGB(41, 128, 185))
hopBtn.MouseButton1Click:Connect(function()
    if State.HopBusy or State.Destroyed then
        return
    end
    State.HopBusy = true
    hopBtn.BackgroundColor3 = Color3.fromRGB(70, 90, 125)
    task.spawn(function()
        local ok = hopRandomServer(function(msg)
            if not State.Destroyed and hopBtn and hopBtn.Parent then
                pcall(function()
                    hopBtn.Text = msg
                end)
            end
        end)
        if not ok and not State.Destroyed then
            task.wait(2.5)
            if not State.Destroyed and hopBtn and hopBtn.Parent then
                pcall(function()
                    hopBtn.Text = "Hop Server (Random)"
                    hopBtn.BackgroundColor3 = Color3.fromRGB(41, 128, 185)
                end)
            end
        elseif ok and not State.Destroyed then
            task.wait(4)
            if not State.Destroyed and hopBtn and hopBtn.Parent then
                pcall(function()
                    hopBtn.Text = "Hop Server (Random)"
                    hopBtn.BackgroundColor3 = Color3.fromRGB(41, 128, 185)
                end)
            end
        end
        State.HopBusy = false
    end)
end)

-- Default tab
selectTab("Aim")

-- Mini FPS / Ping Counter badge (draggable, stays visible when menu is hidden)
local statsBadge = Instance.new("Frame")
statsBadge.Name = "MiniStatsBadge"
statsBadge.Size = UDim2.new(0, 166, 0, 26)
statsBadge.Position = UDim2.new(1, -178, 0, 10)
statsBadge.BackgroundColor3 = Color3.fromRGB(20, 23, 30)
statsBadge.BackgroundTransparency = 0.2
statsBadge.BorderSizePixel = 0
statsBadge.ZIndex = 3
statsBadge.Parent = gui
Instance.new("UICorner", statsBadge).CornerRadius = UDim.new(0, 6)

local statsStroke = Instance.new("UIStroke")
statsStroke.Color = Color3.fromRGB(58, 66, 86)
statsStroke.Thickness = 1
statsStroke.Parent = statsBadge

local statsLbl = Instance.new("TextLabel")
statsLbl.Size = UDim2.new(1, -10, 1, 0)
statsLbl.Position = UDim2.new(0, 5, 0, 0)
statsLbl.BackgroundTransparency = 1
statsLbl.Font = Enum.Font.GothamBold
statsLbl.TextSize = 11
statsLbl.TextColor3 = Color3.fromRGB(80, 220, 120)
statsLbl.Text = "FPS: --  |  Ping: --ms"
statsLbl.Parent = statsBadge

makeDraggable(statsBadge, statsBadge)

do
    local frameCount = 0
    local elapsed = 0
    local function getPingMs()
        local ok, val = pcall(function()
            return Stats.Network.ServerStatsItem["Data Ping"]:GetValue()
        end)
        if ok and type(val) == "number" then
            return math.round(val)
        end
        local ok2, val2 = pcall(function()
            return LocalPlayer:GetNetworkPing() * 1000
        end)
        if ok2 and type(val2) == "number" then
            return math.round(val2)
        end
        return 0
    end

    addConn(RunService.RenderStepped:Connect(function(dt)
        if State.Destroyed then
            return
        end
        frameCount += 1
        elapsed += dt
        if elapsed >= 0.5 then
            local fps = math.floor((frameCount / elapsed) + 0.5)
            local ping = getPingMs()
            statsLbl.Text = string.format("FPS: %d  |  Ping: %dms", fps, ping)
            if fps >= 50 then
                statsLbl.TextColor3 = Color3.fromRGB(80, 220, 120)
            elseif fps >= 30 then
                statsLbl.TextColor3 = Color3.fromRGB(255, 210, 70)
            else
                statsLbl.TextColor3 = Color3.fromRGB(255, 95, 95)
            end
            frameCount = 0
            elapsed = 0
        end
    end))
end

-- Hide / Minimize button (toggles main window; reopen via circular logo)
hideBtn.MouseButton1Click:Connect(function()
    if aimDropdownOpen then
        setAimDropdownOpen(false)
    end
    main.Visible = false
end)

-- Cleanup / Destroy UI
local function cleanup()
    State.Destroyed = true
    State.EspPlayer = false
    State.ShowUsername = false
    State.Hitbox = false
    State.AimEnabled = false
    State.BindingTarget = nil
    State.BoostMode = "OFF"
    State.BoostRunId += 1
    disconnectBoostConn()
    clearAllEsp()
    clearAllNameTags()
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
end

genv.__MINI_PVP_FPS_CLEANUP = cleanup
destroyBtn.MouseButton1Click:Connect(cleanup)

-- Apply loaded config states on startup
if State.BoostMode ~= "OFF" then
    applyBoostFps(State.BoostMode)
end
if State.EspPlayer then
    task.defer(updateEspPlayers)
end
if State.ShowUsername then
    task.defer(updateNameTags)
end
if State.Hitbox then
    task.defer(refreshAllHitboxes)
end

-- Periodic ESP Highlight, Username & Hitbox sync loop
task.spawn(function()
    while not State.Destroyed do
        if State.EspPlayer then
            pcall(updateEspPlayers)
        end
        if State.ShowUsername then
            pcall(updateNameTags)
        end
        if State.Hitbox then
            pcall(refreshAllHitboxes)
        end
        task.wait(0.35)
    end
end)
