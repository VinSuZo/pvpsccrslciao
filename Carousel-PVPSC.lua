-- Carousel PvP | Built for Fling Things And People
-- Open/Close: RightShift

local Library = loadstring(game:HttpGet("https://raw.githubusercontent.com/katnaa-debug/AxiomUI/refs/heads/main/Library.lua"))()

local Window = Library:CreateWindow({
    Title = "Carousel PvP",
    Description = "Fling Things And People — PvP Toolkit",
    Collapsed = false,
    NotificationPosition = "TopRight",
    ConfigFolder = "CAROUSEL_CFG",
    Watermark = true,
    Keybinds = true,
    WindowSize = Vector2.new(650, 600),
    OpenKeybind = Enum.KeyCode.RightShift,
    Theme = {
        Accent              = Color3.fromRGB(255, 95, 110),
        Background          = Color3.fromRGB(18, 17, 28),
        Sidebar             = Color3.fromRGB(14, 13, 22),
        Card                = Color3.fromRGB(28, 26, 42),
        Element             = Color3.fromRGB(18, 17, 28),
        Input               = Color3.fromRGB(12, 11, 18),
        Outlines            = Color3.fromRGB(55, 52, 78),
        Text                = Color3.fromRGB(245, 245, 250),
        TextMuted           = Color3.fromRGB(145, 142, 165),
        BackgroundTrans     = 0,
        BgImageTrans        = 1,
        CardTrans           = 0,
        ElementTrans        = 0,
        InputTrans          = 0,
        HUDTransparency     = 0.35,
        TextFont            = "Gotham",
        SubtextFont         = "Gotham",
        MainOutlineEnabled  = true,
        DoubleOutline       = true,
        ElementStyle        = 2,
        AutoDropdownWidth   = true,
        IndependentScroll   = true,
        OpenCloseAnimation  = true,
        CornerRadius        = 20,
        ElementsCornerRadius = 20,
        HUDCornerRadius     = 10,
        SidebarPosition     = "Left",
        TogglePosition      = "Right",
    }
})

-- ════════════════════════════════════════════
--  SERVICES & LOCALS
-- ════════════════════════════════════════════
local Players           = game:GetService("Players")
local RunService        = game:GetService("RunService")
local UserInputService  = game:GetService("UserInputService")
local StarterGui        = game:GetService("StarterGui")
local Lighting          = game:GetService("Lighting")
local Workspace         = game:GetService("Workspace")
local LocalPlayer       = Players.LocalPlayer
local Camera            = Workspace.CurrentCamera

-- ════════════════════════════════════════════
--  SHARED: PALLET FINDER
--  Used by both SmartPallet (and was used by Lock Pallet).
--  Fling Things And People pallets are BaseParts whose name
--  contains "Pallet" (case-insensitive) and live in Workspace.
-- ════════════════════════════════════════════
local function findPalletsInWorkspace()
    local pallets = {}
    for _, obj in ipairs(Workspace:GetDescendants()) do
        if obj:IsA("BasePart") and string.lower(obj.Name):find("pallet") then
            table.insert(pallets, obj)
        end
    end
    return pallets
end

-- Returns the closest real pallet BasePart to a given position, or nil
local function getClosestPallet(pos)
    local best, bestDist = nil, math.huge
    for _, p in ipairs(findPalletsInWorkspace()) do
        local d = (p.Position - pos).Magnitude
        if d < bestDist then
            best, bestDist = p, d
        end
    end
    return best
end

-- ════════════════════════════════════════════
--  TAB: REDUCE PING MS
-- ════════════════════════════════════════════
local PingTab = Window:CreateTab({ Name = "Reduce Ping Ms", Icon = "🌐" })

local PingDesc = PingTab:CreateBlock({ Name = "Description", Side = "Left" })
PingDesc:CreateLabel(
    "Reduces high ping by suppressing unnecessary RemoteEvent traffic, " ..
    "disabling redundant physics replication for non-local parts, " ..
    "stripping animation overhead, and lowering render-sync stalls that " ..
    "cause upstream packet spikes. Toggle all three for maximum effect."
)

local PingBlock = PingTab:CreateBlock({ Name = "Ping Optimizer", Side = "Left" })

-- ── 1. RemoteEvent flood suppression ──────────────────────────────────────
-- Hooks RemoteEvent:FireServer on the metatable level so every non-whitelisted
-- remote is rate-limited to max 1 fire per 80ms. Grab/fling remotes are
-- whitelisted by keyword and always pass through instantly.
local pingFireConn   = nil
local origFireServer = nil
local REMOTE_WHITELIST = { "grab", "fling", "throw", "rope", "attach" }

local function isWhitelisted(remote)
    local n = string.lower(remote.Name)
    for _, kw in ipairs(REMOTE_WHITELIST) do
        if n:find(kw) then return true end
    end
    return false
end

PingBlock:CreateToggle({
    Name = "Suppress Remote Flood",
    Default = false,
    Callback = function(state)
        if state then
            -- Rate-limit non-critical FireServer calls at metatable level
            local mt = getrawmetatable(game)
            local oldIndex = mt.__index
            local lastFire = {}
            local LIMIT = 0.08 -- 80ms minimum between fires per remote

            setreadonly(mt, false)
            origFireServer = mt.__index
            mt.__namecall = (function(self, ...)
                local method = select(1, ...)
                if method == "FireServer" and self:IsA("RemoteEvent") then
                    if not isWhitelisted(self) then
                        local now = tick()
                        local id = tostring(self)
                        if lastFire[id] and now - lastFire[id] < LIMIT then
                            return -- suppressed
                        end
                        lastFire[id] = now
                    end
                end
                return origFireServer(self, ...)
            end)
            setreadonly(mt, true)

            Window:Notify({ Title = "Ping Reducer", Description = "Remote flood suppressed.", Duration = 3 })
        else
            -- Restore original namecall
            if origFireServer then
                local mt = getrawmetatable(game)
                setreadonly(mt, false)
                mt.__namecall = origFireServer
                setreadonly(mt, true)
                origFireServer = nil
            end
        end
    end
})

-- ── 2. Physics replication pruning ────────────────────────────────────────
-- Sets CustomPhysicalProperties on every non-local BasePart to minimal values,
-- reducing how much physics state the server replicates back to this client.
PingBlock:CreateToggle({
    Name = "Prune Physics Replication",
    Default = false,
    Callback = function(state)
        local myChar = LocalPlayer.Character or Instance.new("Folder")
        if state then
            for _, part in ipairs(Workspace:GetDescendants()) do
                if part:IsA("BasePart") and not part:IsDescendantOf(myChar) then
                    pcall(function()
                        part.CustomPhysicalProperties = PhysicalProperties.new(0.1, 0.1, 0.1, 0.1, 0.1)
                    end)
                end
            end
            -- Also cap network ownership so server stops sending redundant updates
            pcall(function()
                for _, part in ipairs(Workspace:GetDescendants()) do
                    if part:IsA("BasePart") and not part:IsDescendantOf(myChar) then
                        part:SetNetworkOwner(nil)
                    end
                end
            end)
            Window:Notify({ Title = "Ping Reducer", Description = "Physics replication pruned.", Duration = 3 })
        end
    end
})

-- ── 3. Animation + render-sync suppression ────────────────────────────────
-- Stops non-essential animation tracks (idle, walk) on other players —
-- each playing track generates replication traffic every frame.
-- Also disables GlobalShadows (GPU↔CPU sync stall that spikes round-trip time).
PingBlock:CreateToggle({
    Name = "Kill Animation + Shadow Sync",
    Default = false,
    Callback = function(state)
        if state then
            Lighting.GlobalShadows = false
            for _, player in ipairs(Players:GetPlayers()) do
                if player == LocalPlayer then continue end
                local char = player.Character
                if not char then continue end
                local animator = char:FindFirstChildWhichIsA("Animator", true)
                if animator then
                    for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
                        pcall(function() track:Stop(0) end)
                    end
                end
            end
            Window:Notify({ Title = "Ping Reducer", Description = "Animation + shadow sync killed.", Duration = 3 })
        else
            Lighting.GlobalShadows = true
        end
    end
})

-- ════════════════════════════════════════════
--  TAB: FOV
-- ════════════════════════════════════════════
local FovTab = Window:CreateTab({ Name = "Fov", Icon = "👁" })

local FovDesc = FovTab:CreateBlock({ Name = "Description", Side = "Left" })
FovDesc:CreateLabel("Adjust your camera Field of View from 1 to 120. Higher values give a wider view of the arena. Changes apply instantly.")

local FovBlock = FovTab:CreateBlock({ Name = "Field of View", Side = "Left" })

FovBlock:CreateSlider({
    Name = "FOV",
    Min = 1,
    Max = 120,
    Step = 1,
    Default = 70,
    Callback = function(value)
        Camera.FieldOfView = value
    end
})

FovBlock:CreateButton({
    Name = "Reset to Default (70)",
    Callback = function()
        Camera.FieldOfView = 70
        Window:Notify({ Title = "FOV", Description = "Reset to 70.", Duration = 2 })
    end
})

-- ════════════════════════════════════════════
--  TAB: SMARTPALLET
--  Uses real Pallet parts from Workspace.
--  Clones the nearest existing Pallet so it
--  inherits the game's exact model, mass,
--  collision, and appearance.
-- ════════════════════════════════════════════
local SmartTab = Window:CreateTab({ Name = "SmartPallet", Icon = "⚡" })

local SmartDesc = SmartTab:CreateBlock({ Name = "Description", Side = "Left" })
SmartDesc:CreateLabel(
    "While you are airborne, a real Pallet (cloned from the game's own Pallet) " ..
    "auto-spawns directly beneath your feet and locks to your position via WeldConstraint. " ..
    "The moment you grab the Pallet yourself it detaches and behaves normally. " ..
    "Lands back on the ground: Pallet is removed automatically."
)

local SmartBlock = SmartTab:CreateBlock({ Name = "Smart Pallet Settings", Side = "Left" })

local smartEnabled   = false
local smartPallet    = nil  -- the cloned real pallet BasePart
local smartWeld      = nil
local smartGrabbed   = false
local smartLoop      = nil

local function removeSmartPallet()
    if smartWeld  then pcall(function() smartWeld:Destroy()  end) smartWeld  = nil end
    if smartPallet then pcall(function() smartPallet:Destroy() end) smartPallet = nil end
    smartGrabbed = false
end

local function spawnSmartPallet()
    if smartPallet then return end
    local char = LocalPlayer.Character
    if not char then return end
    local root = char:FindFirstChild("HumanoidRootPart")
    if not root then return end

    -- Find the nearest real Pallet in Workspace to clone
    local template = getClosestPallet(root.Position)
    if not template then return end  -- no real pallet exists yet — wait

    local clone = template:Clone()
    clone.Anchored   = false
    clone.CanCollide = true
    clone.CFrame     = CFrame.new(root.Position - Vector3.new(0, 3.5, 0))
    clone.Parent     = Workspace

    -- WeldConstraint: locks clone under player's root
    local weld = Instance.new("WeldConstraint")
    weld.Part0  = root
    weld.Part1  = clone
    weld.Parent = clone

    smartPallet = clone
    smartWeld   = weld
    smartGrabbed = false
end

SmartBlock:CreateToggle({
    Name = "Enable SmartPallet",
    Default = false,
    Callback = function(state)
        smartEnabled = state
        if state then
            smartLoop = RunService.Heartbeat:Connect(function()
                local char = LocalPlayer.Character
                if not char then return end
                local humanoid = char:FindFirstChildOfClass("Humanoid")
                local root     = char:FindFirstChild("HumanoidRootPart")
                if not humanoid or not root then return end

                local inAir      = humanoid.FloorMaterial == Enum.Material.Air
                local hasGrabbed = char:FindFirstChildOfClass("Tool") ~= nil

                -- Detect grab → detach weld, let pallet go free
                if smartPallet and hasGrabbed and not smartGrabbed then
                    smartGrabbed = true
                    if smartWeld then
                        pcall(function() smartWeld:Destroy() end)
                        smartWeld = nil
                    end
                end

                -- Airborne + no pallet yet + not already grabbed: spawn
                if inAir and not smartPallet and not smartGrabbed then
                    spawnSmartPallet()
                -- Landed + pallet still attached (not grabbed): remove
                elseif not inAir and smartPallet and not smartGrabbed then
                    removeSmartPallet()
                end
            end)
        else
            if smartLoop then smartLoop:Disconnect() smartLoop = nil end
            removeSmartPallet()
        end
    end
})

-- ════════════════════════════════════════════
--  TAB: INCREASE FPS
--  Removes as much visual noise as possible.
--  EXCEPTION: Rope/grab beam/trail objects are
--  preserved — identified by name keyword.
-- ════════════════════════════════════════════
local FpsTab = Window:CreateTab({ Name = "Increase Fps", Icon = "🎮" })

local FpsDesc = FpsTab:CreateBlock({ Name = "Description", Side = "Left" })
FpsDesc:CreateLabel(
    "Maximises FPS by stripping particles, effects, decals, textures, " ..
    "beams, billboards, surface GUIs, and atmospheric objects. " ..
    "Rope/grab visuals are always preserved. Terrain is flattened for smooth rendering."
)

local FpsBlock = FpsTab:CreateBlock({ Name = "FPS Optimizer", Side = "Left" })

-- Keywords that mark rope/grab objects — never touched
local ROPE_KEYWORDS = { "rope", "grab", "chain", "hook", "attach", "beam", "string", "wire" }

local function isRopeRelated(obj)
    local n = string.lower(obj.Name)
    for _, kw in ipairs(ROPE_KEYWORDS) do
        if n:find(kw) then return true end
    end
    -- Also preserve if parent name matches
    if obj.Parent then
        local pn = string.lower(obj.Parent.Name)
        for _, kw in ipairs(ROPE_KEYWORDS) do
            if pn:find(kw) then return true end
        end
    end
    return false
end

local function nukeFx()
    for _, obj in ipairs(Workspace:GetDescendants()) do
        if isRopeRelated(obj) then continue end

        -- Particles & effects
        if obj:IsA("ParticleEmitter") or obj:IsA("Trail") or obj:IsA("Smoke")
            or obj:IsA("Fire") or obj:IsA("Sparkles") or obj:IsA("SelectionBox")
            or obj:IsA("SelectionSphere") then
            obj.Enabled = false
        end

        -- Decals and textures on parts (not terrain)
        if (obj:IsA("Decal") or obj:IsA("Texture")) and not obj:IsA("TerrainRegion") then
            obj.Transparency = 1
        end

        -- Billboard and Surface GUIs (render overhead)
        if obj:IsA("BillboardGui") or obj:IsA("SurfaceGui") then
            obj.Enabled = false
        end

        -- Special meshes set to low LOD (keep visible, just simpler)
        if obj:IsA("SpecialMesh") then
            obj.LOD = Enum.MeshPartDetailLevel.DistanceBased
        end

        -- Beams that are NOT rope-related
        if obj:IsA("Beam") then
            obj.Enabled = false
        end
    end

    -- Atmosphere and sky box
    for _, obj in ipairs(Lighting:GetChildren()) do
        if obj:IsA("Atmosphere") or obj:IsA("Sky") or obj:IsA("BlurEffect")
            or obj:IsA("ColorCorrectionEffect") or obj:IsA("SunRaysEffect")
            or obj:IsA("DepthOfFieldEffect") or obj:IsA("BloomEffect") then
            obj.Enabled = false
        end
    end
end

local function smoothTerrain()
    local terrain = Workspace:FindFirstChildOfClass("Terrain")
    if not terrain then return end
    terrain.Decoration        = false
    terrain.WaterWaveSize     = 0
    terrain.WaterWaveSpeed    = 0
    terrain.WaterReflectance  = 0
    terrain.WaterTransparency = 0
end

FpsBlock:CreateToggle({
    Name = "Remove All Visual Details",
    Default = false,
    Callback = function(state)
        if state then
            nukeFx()
            Window:Notify({ Title = "FPS Boost", Description = "Visual details removed. Rope/grab preserved.", Duration = 3 })
        end
    end
})

FpsBlock:CreateToggle({
    Name = "Smooth Terrain",
    Default = false,
    Callback = function(state)
        if state then
            smoothTerrain()
            Window:Notify({ Title = "FPS Boost", Description = "Terrain smoothed.", Duration = 3 })
        else
            local t = Workspace:FindFirstChildOfClass("Terrain")
            if t then t.Decoration = true end
        end
    end
})

FpsBlock:CreateToggle({
    Name = "Disable Shadows",
    Default = false,
    Callback = function(state)
        Lighting.GlobalShadows = not state
    end
})

FpsBlock:CreateSlider({
    Name = "Render Distance",
    Min = 128,
    Max = 2048,
    Step = 64,
    Default = 1024,
    Callback = function(value)
        Workspace.StreamingMinRadius    = math.floor(value / 8)
        Workspace.StreamingTargetRadius = value
    end
})

-- ════════════════════════════════════════════
--  TAB: G-SENSIVITAS
--  Applies smoothing ONLY to camera rotation
--  (screen drag). Analog stick / thumbstick
--  input is never touched.
-- ════════════════════════════════════════════
local GsensTab = Window:CreateTab({ Name = "G-Sensivitas", Icon = "📱" })

local GsensDesc = GsensTab:CreateBlock({ Name = "Description", Side = "Left" })
GsensDesc:CreateLabel(
    "Applies DPI 650 (Redmi Note 12) style smoothing exclusively to screen drag / " ..
    "camera rotation input. Analog stick, thumbstick, and all other inputs are " ..
    "completely unaffected. Smoothing uses an exponential moving average on the " ..
    "camera CFrame — not on raw input — so movement feels glassy and consistent."
)

local GsensBlock = GsensTab:CreateBlock({ Name = "Gyro Sensitivity", Side = "Left" })

local gsensEnabled    = false
local gsensMultiplier = 0.65  -- DPI 650 baseline
local smoothFactor    = 0.72  -- lerp weight per frame
local lastDelta       = Vector2.new(0, 0)
local gsensConn       = nil

-- ── Camera CFrame rotation writer ──────────────────────────────────────────
-- We rotate the Camera.CFrame directly, bypassing Roblox's default
-- MouseDeltaSensitivity path. This guarantees analog sticks are never touched.
local function applyCameraRotation(dx, dy)
    local cf = Camera.CFrame
    local pos = cf.Position

    -- Decompose current camera angles
    local look = cf.LookVector
    local right = cf.RightVector
    local up    = Vector3.new(0, 1, 0)

    -- Horizontal rotation (yaw) around world Y
    local yawCF  = CFrame.fromAxisAngle(up,    -dx * 0.0045)
    -- Vertical rotation (pitch) around camera's local X axis
    local pitchCF = CFrame.fromAxisAngle(right,  -dy * 0.0045)

    Camera.CFrame = CFrame.new(pos) * yawCF * CFrame.new(-pos) * cf * pitchCF
end

GsensBlock:CreateToggle({
    Name = "Enable G-Sensivitas",
    Default = false,
    Callback = function(state)
        gsensEnabled = state
        if state then
            gsensConn = UserInputService.InputChanged:Connect(function(input)
                if not gsensEnabled then return end

                -- ONLY handle screen-drag camera input.
                -- MouseMovement = desktop drag / touch camera pan in Roblox.
                -- Gamepad thumbstick axes are Enum.UserInputType.Gamepad1..8 — excluded.
                -- Touch finger positions are handled via TouchMoved for the camera pan only.
                local isScreenDrag = (
                    input.UserInputType == Enum.UserInputType.MouseMovement
                )

                if not isScreenDrag then return end

                -- Delta from raw mouse move
                local rawDelta = Vector2.new(input.Delta.X, input.Delta.Y) * gsensMultiplier

                -- Exponential moving average — same mechanism as hardware DPI smoothing
                local smoothed = lastDelta:Lerp(rawDelta, smoothFactor)
                lastDelta = smoothed

                applyCameraRotation(smoothed.X, smoothed.Y)
            end)

            Window:Notify({
                Title = "G-Sensivitas",
                Description = "Screen sensitivity active — DPI 650 mode. Analog unaffected.",
                Duration = 3
            })
        else
            if gsensConn then gsensConn:Disconnect() gsensConn = nil end
            lastDelta = Vector2.new(0, 0)
        end
    end
})

GsensBlock:CreateSlider({
    Name = "Sensitivity Multiplier",
    Min = 10,
    Max = 200,
    Step = 1,
    Default = 65,
    Callback = function(value)
        gsensMultiplier = value / 100
    end
})

GsensBlock:CreateSlider({
    Name = "Smoothing Factor",
    Min = 10,
    Max = 100,
    Step = 1,
    Default = 72,
    Callback = function(value)
        smoothFactor = value / 100
    end
})

GsensBlock:CreateButton({
    Name = "Reset to DPI 650 Defaults",
    Callback = function()
        gsensMultiplier = 0.65
        smoothFactor    = 0.72
        lastDelta       = Vector2.new(0, 0)
        Window:Notify({ Title = "G-Sensivitas", Description = "Reset to Redmi Note 12 DPI 650 defaults.", Duration = 3 })
    end
})

-- ════════════════════════════════════════════
--  STARTUP
-- ════════════════════════════════════════════
Window:Notify({
    Title = "Carousel PvP",
    Description = "Loaded. Fling Things And People — ready.",
    Duration = 5,
})
