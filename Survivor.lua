--// FORSAKEN SURVIVOR

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ContextActionService = game:GetService("ContextActionService")
local StarterGui = game:GetService("StarterGui")
local Debris = game:GetService("Debris")
local ContentProvider = game:GetService("ContentProvider")

local player = Players.LocalPlayer
local PlayerGui = player:WaitForChild("PlayerGui")

--------------------------------------------------
-- CORE HOOK (everything connects through ForsakenCore)
--------------------------------------------------
local Core = getgenv().ForsakenCore
assert(Core, "run core.lua first")

Core.RegisterCharacter({
	Name = "Survivor",
	Role = "Survivor",
	Health = 100,
	Abilities = {
		-- add more survivor abilities here (Id, Key, Cooldown, Damage, Use = function(ab, ctx) ... end)
		{ Id = "Punch", Name = "Punch", Cooldown = 1.2, Damage = 5, Windup = 0.25, Linger = 0.2,
		  Range = 5.5, Width = 4, Targets = "Opposite" },
	},
})
Core.SetCharacter("Survivor")
Core.EnableTerrorRadius()

--------------------------------------------------
-- SETTINGS
--------------------------------------------------

local WALK_SPEED = 12
local SPRINT_SPEED = 26
local RUN_ANIM_SPEED = 1.9

--------------------------------------------------
-- STAMINA SETTINGS
--------------------------------------------------

local MAX_STAMINA = 100

local STAMINA_DRAIN = 10
local STAMINA_REGEN = 20

-- Matches the stamina timing in the supplied Forsaken stamina module.
local STAMINA_RECOVERY_MIN = 0.2
local STAMINA_RECOVERY_MAX = 3
local STAMINA_RECOVERY_BUILD_RATE = 0.05
local STAMINA_RELEASE_PENALTY = 0.1
local EXHAUSTION_RECOVERY_DELAY = 2
local MOVEMENT_THRESHOLD = 0.4

local EXHAUST_SOUND_ID = "rbxassetid://9118823102"

--------------------------------------------------
-- ANIMATIONS
--------------------------------------------------

local IDLE_ANIM = 106598348469482
local WALK_ANIM = 87493540718854
local RUN_ANIM  = 127998320083590
local PUNCH_ANIM = 83509299779732
local JUMP_ANIM = 14124
local TAUNT_ANIM = 119641433612039

local LOW_IDLE_ANIM = 90685886162807
local LOW_WALK_ANIM = 101924559363550
local LOW_RUN_ANIM  = 101924559363550
local LOW_PUNCH_ANIM = 83509299779732
local LOW_JUMP_ANIM = 123334
local LOW_TAUNT_ANIM = 119641433612039

--------------------------------------------------
-- FOOTSTEP SETTINGS
--------------------------------------------------

local FOOTSTEP_VOLUME = 0.25         -- base volume (walking)
local SPRINT_VOLUME_MULT = 1.25      -- sprint steps are a bit louder
local FOOTSTEP_PITCH_VARIANCE = 0.05 -- random pitch +/- so steps don't sound identical
local FOOTSTEP_MIN_DIST = 40
local FOOTSTEP_MAX_DIST = 80

-- Mute Roblox's default walking sound ("Running" inside HumanoidRootPart).
-- Applies to you and to every other player detected running this script.
local DISABLE_DEFAULT_WALK_SOUND = true

-- Marker name inside the animations (KeyframeMarker called "footstep")
local FOOTSTEP_MARKER = "footstep"

-- Sounds per surface
local FOOTSTEP_SOUNDS = {
	Cement = {
		"rbxassetid://116333282594557",
		"rbxassetid://95658385583476",
		"rbxassetid://116172848105972",
		"rbxassetid://86651626846231",
	},
	Grass = {
		"rbxassetid://75734105264256",
		"rbxassetid://87331369075376",
		"rbxassetid://93874009863248",
		"rbxassetid://75879799368766",
	},
	Metal = {
		"rbxassetid://97900679433981",
		"rbxassetid://137349145944372",
		"rbxassetid://84618807465809",
		"rbxassetid://132231253338297",
	},
	Wood = {
		"rbxassetid://124250725440313",
		"rbxassetid://79401728900295",
		"rbxassetid://140225120492585",
		"rbxassetid://138349559881818",
	},
	-- NOTE: in the Footsteps model all 4 carpet sounds use the SAME id,
	-- swap in different ids here if you get more carpet variations.
	Carpet = {
		"rbxassetid://72853333665424",
		"rbxassetid://72853333665424",
		"rbxassetid://72853333665424",
		"rbxassetid://72853333665424",
	},
}

-- Material -> surface. ANYTHING not listed here (Plastic, Concrete, Brick,
-- Glass, Neon, Sand, Ice, etc.) falls back to Cement.
local MATERIAL_TO_SURFACE = {
	[Enum.Material.Grass]      = "Grass",
	[Enum.Material.LeafyGrass] = "Grass",
	[Enum.Material.Snow]       = "Grass", -- snow uses grass steps

	[Enum.Material.Wood]       = "Wood",
	[Enum.Material.WoodPlanks] = "Wood",

	[Enum.Material.Metal]          = "Metal",
	[Enum.Material.DiamondPlate]   = "Metal",
	[Enum.Material.Foil]           = "Metal",

	[Enum.Material.Fabric] = "Carpet",
}
local DEFAULT_SURFACE = "Cement"

-- Marker times (seconds) taken from the animations you sent. These are only
-- used as a FALLBACK if an animation (e.g. the low health set) has no
-- "footstep" markers published on it. Loop length = 1.9667s.
local ANIM_LOOP_LENGTH = 1.9667
local WALK_STEP_TIMES = { 0, 0.6, 1.0667, 1.55 }
local RUN_STEP_TIMES  = { 0.1333, 0.4667, 0.7833, 1.1167, 1.4333, 1.7667 }

-- Hearing other players' footsteps (other people running this script)
local HEAR_OTHER_PLAYERS = true
local REMOTE_VOLUME_MULT = 1         -- volume multiplier for other players' steps
local REMOTE_CULL_DISTANCE = FOOTSTEP_MAX_DIST + 10 -- don't even create sounds past this
local REMOTE_RUN_SPEED = (WALK_SPEED + SPRINT_SPEED) / 2 -- above this = counted as sprinting

-- Which animation ids count as a "script user" walking / running.
-- Other players are detected purely by the animations they are playing.
local ANIM_KIND = {}
ANIM_KIND[tostring(WALK_ANIM)] = "Walk"
ANIM_KIND[tostring(LOW_WALK_ANIM)] = "Walk"
ANIM_KIND[tostring(RUN_ANIM)] = "Run"
if LOW_RUN_ANIM ~= LOW_WALK_ANIM then
	ANIM_KIND[tostring(LOW_RUN_ANIM)] = "Run"
end

--------------------------------------------------
-- VARIABLES
--------------------------------------------------

local punchTrack, idleTrack, walkTrack, runTrack
local jumpTrack, tauntTrack

local debouncePunch = false
local tauntDebounce = false
local sprintEnabled = false
local usingLowHealthSet = false

local currentSpeed = WALK_SPEED
local targetSpeed = WALK_SPEED

local stamina = MAX_STAMINA
local regenCooldown = 0
local staminaPenaltyActive = false

local animConnections = {} -- disconnected every time animations are (re)loaded
local loadedTracks = {}
local stepRecords = {}     -- per walk/run track footstep data
local lastVariant = {}

--------------------------------------------------
-- REMOVE OLD GUI
--------------------------------------------------

local existing = PlayerGui:FindFirstChild("ForsakenUI")
if existing then
	existing:Destroy()
end

--------------------------------------------------
-- CREATE GUI
--------------------------------------------------

local gui = Instance.new("ScreenGui")
gui.Name = "ForsakenUI"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 2147483647                 -- draw above every other ScreenGui
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = PlayerGui

-- Click-through: nothing in this UI captures mouse/touch input, so you can
-- still click buttons and other UI that sits underneath it.
local function makeClickThrough(inst)
	if inst:IsA("GuiObject") then
		inst.Active = false
		inst.Interactable = false
	end
end

for _, d in ipairs(gui:GetDescendants()) do
	makeClickThrough(d)
end

-- covers everything created later too (HUD, survivor cards, ...)
gui.DescendantAdded:Connect(makeClickThrough)

pcall(function()
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
end)

--------------------------------------------------
-- FOOTSTEP TEMPLATES (preloaded)
--------------------------------------------------

local footstepTemplates = Instance.new("Folder")
footstepTemplates.Name = "FootstepTemplates"
footstepTemplates.Parent = gui

local templateLookup = {} -- templateLookup[surface][index] = Sound
do
	local toPreload = {}

	for surface, ids in pairs(FOOTSTEP_SOUNDS) do
		templateLookup[surface] = {}

		for i, id in ipairs(ids) do
			local s = Instance.new("Sound")
			s.Name = surface .. i
			s.SoundId = id
			s.Volume = FOOTSTEP_VOLUME
			s.RollOffMinDistance = FOOTSTEP_MIN_DIST
			s.RollOffMaxDistance = FOOTSTEP_MAX_DIST
			s.Parent = footstepTemplates

			templateLookup[surface][i] = s
			table.insert(toPreload, s)
		end
	end

	task.spawn(function()
		pcall(function()
			ContentProvider:PreloadAsync(toPreload)
		end)
	end)
end

--------------------------------------------------
-- HUD (rebuilt from the real Forsaken UI)
--------------------------------------------------

local function new(className, props, parent)
	local inst = Instance.new(className)
	for k, v in pairs(props) do
		inst[k] = v
	end
	inst.Parent = parent
	return inst
end

local function buildHUD(userId)
	local PlayerInfo = new("ImageLabel", {
		Name = "PlayerInfo",
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 20, 1, -20),
		Size = UDim2.new(0.3444, 0, 0.1207, 0),
		Image = "rbxassetid://18831294483",
		ImageColor3 = Color3.fromRGB(0, 0, 0),
		ImageTransparency = 0.33,
		ScaleType = Enum.ScaleType:FromValue(1),
		SliceCenter = Rect.new(212, 136, 593, 354),
	}, gui)
	local PlayerInfo_Bars = new("Frame", {
		Name = "Bars",
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0.25, 0, 0.5, 0),
		Size = UDim2.new(0.675, 0, 0.85, 0),
	}, PlayerInfo)
	local PlayerInfo_Bars_Stamina = new("Frame", {
		Name = "Stamina",
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0.0023, 0, 1, 0),
		Size = UDim2.new(1, 0, 0.5, 0),
	}, PlayerInfo_Bars)
	local PlayerInfo_Bars_Stamina_Icon = new("ImageLabel", {
		Name = "Icon",
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0.0365, 0, 0.5, 0),
		Size = UDim2.new(0.1383, 0, 1.25, 0),
		Image = "rbxassetid://12443244342",
	}, PlayerInfo_Bars_Stamina)
	local PlayerInfo_Bars_Stamina_Icon_UIGradient = new("UIGradient", {
		Name = "UIGradient",
		Color = ColorSequence.new({ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)), ColorSequenceKeypoint.new(1, Color3.fromRGB(168, 168, 168))}),
		Rotation = 90,
	}, PlayerInfo_Bars_Stamina_Icon)
	local PlayerInfo_Bars_Stamina_Icon_UIAspectRatioConstraint = new("UIAspectRatioConstraint", {
		Name = "UIAspectRatioConstraint",
		AspectRatio = 1,
	}, PlayerInfo_Bars_Stamina_Icon)
	local PlayerInfo_Bars_Stamina_Bar = new("ImageLabel", {
		Name = "Bar",
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0.2, 0, 0.5, 0),
		Size = UDim2.new(0.55, 0, 0.1, 4),
		Image = "rbxassetid://18818548751",
		ImageColor3 = Color3.fromRGB(145, 145, 145),
	}, PlayerInfo_Bars_Stamina)
	local PlayerInfo_Bars_Stamina_Bar_Clipping = new("Frame", {
		Name = "Clipping",
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 0, 0, 0),
		Size = UDim2.new(1, 0, 1, 0),
		ClipsDescendants = true,
	}, PlayerInfo_Bars_Stamina_Bar)
	local PlayerInfo_Bars_Stamina_Bar_Clipping_Top = new("ImageLabel", {
		Name = "Top",
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 0, 0, 0),
		Size = UDim2.new(1, 0, 1, 0),
		Image = "rbxassetid://18818548751",
	}, PlayerInfo_Bars_Stamina_Bar_Clipping)
	local PlayerInfo_Bars_Stamina_Bar_Clipping_Top_UIGradient = new("UIGradient", {
		Name = "UIGradient",
		Color = ColorSequence.new({ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)), ColorSequenceKeypoint.new(1, Color3.fromRGB(168, 168, 168))}),
		Rotation = 90,
	}, PlayerInfo_Bars_Stamina_Bar_Clipping_Top)
	local PlayerInfo_Bars_Stamina_Bar_UIGradient = new("UIGradient", {
		Name = "UIGradient",
		Color = ColorSequence.new({ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)), ColorSequenceKeypoint.new(1, Color3.fromRGB(168, 168, 168))}),
		Rotation = 90,
	}, PlayerInfo_Bars_Stamina_Bar)
	local PlayerInfo_Bars_Stamina_Amount = new("TextLabel", {
		Name = "Amount",
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.new(0.225, 0, 0.3, 14),
		FontFace = Font.new("rbxasset://fonts/families/AccanthisADFStd.json", Enum.FontWeight.Bold, Enum.FontStyle.Normal),
		Text = "100/100",
		TextColor3 = Color3.fromRGB(255, 255, 255),
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment:FromValue(2),
		TextYAlignment = Enum.TextYAlignment:FromValue(1),
	}, PlayerInfo_Bars_Stamina)
	local PlayerInfo_Bars_Stamina_Amount_UIGradient = new("UIGradient", {
		Name = "UIGradient",
		Color = ColorSequence.new({ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)), ColorSequenceKeypoint.new(1, Color3.fromRGB(168, 168, 168))}),
		Rotation = 90,
	}, PlayerInfo_Bars_Stamina_Amount)
	local PlayerInfo_Bars_Stamina_Drain = new("ImageLabel", {
		Name = "Drain",
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0.2, 0, 0.5, 0),
		Size = UDim2.new(0.55, 0, 0.1, 4),
		Image = "rbxassetid://18818548751",
		ImageColor3 = Color3.fromRGB(145, 145, 145),
		ImageTransparency = 1,
	}, PlayerInfo_Bars_Stamina)
	local PlayerInfo_Bars_Stamina_Drain_Transparency = new("UIGradient", {
		Name = "Transparency",
		Color = ColorSequence.new({ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)), ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 255, 255))}),
		Transparency = NumberSequence.new({NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 1)}),
	}, PlayerInfo_Bars_Stamina_Drain)
	local PlayerInfo_Bars_Stamina_Drain_Fill = new("ImageLabel", {
		Name = "Fill",
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 0, 0, 0),
		Size = UDim2.new(1, 0, 1, 0),
		ZIndex = 2,
		Image = "rbxassetid://116438931133405",
	}, PlayerInfo_Bars_Stamina_Drain)
	local PlayerInfo_Bars_Stamina_Drain_Fill_Transparency = new("UIGradient", {
		Name = "Transparency",
		Color = ColorSequence.new({ColorSequenceKeypoint.new(0, Color3.fromRGB(0, 0, 0)), ColorSequenceKeypoint.new(1, Color3.fromRGB(0, 0, 0))}),
		Transparency = NumberSequence.new({NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 1)}),
	}, PlayerInfo_Bars_Stamina_Drain_Fill)
	local PlayerInfo_Bars_Health = new("Frame", {
		Name = "Health",
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 0, 0.0163, 0),
		Size = UDim2.new(1, 0, 0.5, 0),
	}, PlayerInfo_Bars)
	local PlayerInfo_Bars_Health_Icon = new("ImageLabel", {
		Name = "Icon",
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.1125, 0, 0.55, 0),
		Size = UDim2.new(0.175, 0, 0.8041, 0),
		Image = "rbxassetid://16181404460",
		ImageColor3 = Color3.fromRGB(255, 111, 111),
	}, PlayerInfo_Bars_Health)
	local PlayerInfo_Bars_Health_Icon_UIAspectRatioConstraint = new("UIAspectRatioConstraint", {
		Name = "UIAspectRatioConstraint",
		AspectRatio = 1,
	}, PlayerInfo_Bars_Health_Icon)
	local PlayerInfo_Bars_Health_Amount = new("TextLabel", {
		Name = "Amount",
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.new(0.225, 0, 0.3, 14),
		FontFace = Font.new("rbxasset://fonts/families/AccanthisADFStd.json", Enum.FontWeight.Bold, Enum.FontStyle.Normal),
		Text = "110/110",
		TextColor3 = Color3.fromRGB(255, 111, 111),
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment:FromValue(2),
		TextYAlignment = Enum.TextYAlignment:FromValue(1),
	}, PlayerInfo_Bars_Health)
	local PlayerInfo_Bars_Health_Amount_UIGradient = new("UIGradient", {
		Name = "UIGradient",
		Color = ColorSequence.new({ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)), ColorSequenceKeypoint.new(1, Color3.fromRGB(168, 168, 168))}),
		Rotation = 90,
	}, PlayerInfo_Bars_Health_Amount)
	local PlayerInfo_Bars_Health_HardDamage = new("ImageLabel", {
		Name = "HardDamage",
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0.2, 0, 0.5, 0),
		Size = UDim2.new(0.55, 0, 0.1, 4),
		ZIndex = 2,
		Image = "rbxassetid://18818548751",
		ImageColor3 = Color3.fromRGB(145, 0, 0),
		ImageTransparency = 1,
	}, PlayerInfo_Bars_Health)
	local PlayerInfo_Bars_Health_HardDamage_Clipping = new("Frame", {
		Name = "Clipping",
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 0, 0, 0),
		Size = UDim2.new(1, 0, 1, 0),
		ClipsDescendants = true,
	}, PlayerInfo_Bars_Health_HardDamage)
	local PlayerInfo_Bars_Health_HardDamage_Clipping_Top = new("ImageLabel", {
		Name = "Top",
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.new(0, 0, 1, 0),
		Image = "rbxassetid://87577631610763",
		ImageColor3 = Color3.fromRGB(31, 0, 1),
	}, PlayerInfo_Bars_Health_HardDamage_Clipping)
	local PlayerInfo_Bars_Health_Bar = new("ImageLabel", {
		Name = "Bar",
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0.2, 0, 0.5, 0),
		Size = UDim2.new(0.55, 0, 0.1, 4),
		Image = "rbxassetid://18818548751",
		ImageColor3 = Color3.fromRGB(145, 63, 63),
	}, PlayerInfo_Bars_Health)
	local PlayerInfo_Bars_Health_Bar_Clipping = new("Frame", {
		Name = "Clipping",
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 0, 0, 0),
		Size = UDim2.new(1, 0, 1, 0),
		ClipsDescendants = true,
	}, PlayerInfo_Bars_Health_Bar)
	local PlayerInfo_Bars_Health_Bar_Clipping_Top = new("ImageLabel", {
		Name = "Top",
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 0, 0, 0),
		Size = UDim2.new(1, 0, 1, 0),
		Image = "rbxassetid://18818548751",
		ImageColor3 = Color3.fromRGB(255, 111, 111),
	}, PlayerInfo_Bars_Health_Bar_Clipping)
	local PlayerInfo_Bars_Health_Bar_Clipping_Top_UIGradient = new("UIGradient", {
		Name = "UIGradient",
		Color = ColorSequence.new({ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)), ColorSequenceKeypoint.new(1, Color3.fromRGB(168, 168, 168))}),
		Rotation = 90,
	}, PlayerInfo_Bars_Health_Bar_Clipping_Top)
	local PlayerInfo_Bars_Health_Bar_UIGradient = new("UIGradient", {
		Name = "UIGradient",
		Color = ColorSequence.new({ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)), ColorSequenceKeypoint.new(1, Color3.fromRGB(168, 168, 168))}),
		Rotation = 90,
	}, PlayerInfo_Bars_Health_Bar)
	local PlayerInfo_Bars_Health_Overheal = new("TextLabel", {
		Name = "Overheal",
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.0832, -4),
		Size = UDim2.new(0.225, 0, 0.122, 14),
		FontFace = Font.new("rbxasset://fonts/families/AccanthisADFStd.json", Enum.FontWeight.Bold, Enum.FontStyle.Normal),
		Text = "",
		TextColor3 = Color3.fromRGB(155, 155, 255),
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment:FromValue(2),
		TextYAlignment = Enum.TextYAlignment:FromValue(1),
		TextStrokeTransparency = 0,
	}, PlayerInfo_Bars_Health)
	local PlayerInfo_Bars_Health_Overheal_UIGradient = new("UIGradient", {
		Name = "UIGradient",
		Color = ColorSequence.new({ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)), ColorSequenceKeypoint.new(1, Color3.fromRGB(168, 168, 168))}),
		Rotation = 90,
	}, PlayerInfo_Bars_Health_Overheal)
	local PlayerInfo_CurrentSurvivors = new("Frame", {
		Name = "CurrentSurvivors",
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, -0.075, 0),
		Size = UDim2.new(1, 0, 0.75, 0),
	}, PlayerInfo)
	local PlayerInfo_CurrentSurvivors_UIGridLayout = new("UIGridLayout", {
		Name = "UIGridLayout",
		CellPadding = UDim2.new(0.375, 0, 0.15, 0),
		CellSize = UDim2.new(0.125, 0, 0.54, 0),
		FillDirectionMaxCells = 2,
		StartCorner = Enum.StartCorner:FromValue(2),
		HorizontalAlignment = Enum.HorizontalAlignment:FromValue(1),
		VerticalAlignment = Enum.VerticalAlignment:FromValue(2),
		SortOrder = Enum.SortOrder:FromValue(2),
	}, PlayerInfo_CurrentSurvivors)
	local PlayerInfo_PlayerIcon = new("ImageLabel", {
		Name = "PlayerIcon",
		BorderSizePixel = 0,
		BackgroundTransparency = 0,
		BackgroundColor3 = Color3.fromRGB(0, 0, 0),
		Position = UDim2.new(0.0517, 0, 0, 0),
		Size = UDim2.new(0.1895, 0, 0.8702, 0),
		Image = string.format("rbxthumb://type=AvatarHeadShot&id=%d&w=420&h=420", userId),
	}, PlayerInfo)
	local PlayerInfo_PlayerIcon_UIAspectRatioConstraint = new("UIAspectRatioConstraint", {
		Name = "UIAspectRatioConstraint",
		AspectRatio = 1,
	}, PlayerInfo_PlayerIcon)
	local PlayerInfo_PlayerIcon_Outline = new("ImageLabel", {
		Name = "Outline",
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.4843, 0, 0.5, 0),
		Size = UDim2.new(1.1316, 0, 1.15, 0),
		ZIndex = 2,
		Image = "rbxassetid://18818132015",
	}, PlayerInfo_PlayerIcon)
	local PlayerInfo_PlayerIcon_Outline_UIGradient = new("UIGradient", {
		Name = "UIGradient",
		Color = ColorSequence.new({ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)), ColorSequenceKeypoint.new(1, Color3.fromRGB(166, 166, 166))}),
		Rotation = 90,
	}, PlayerInfo_PlayerIcon_Outline)
	local PlayerInfo_PlayerIcon_UIGradient = new("UIGradient", {
		Name = "UIGradient",
		Color = ColorSequence.new({ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)), ColorSequenceKeypoint.new(1, Color3.fromRGB(166, 166, 166))}),
		Rotation = 90,
	}, PlayerInfo_PlayerIcon)
	local PlayerInfo_PlayerIcon_UICorner = new("UICorner", {
		Name = "UICorner",
		CornerRadius = UDim.new(1, 0),
	}, PlayerInfo_PlayerIcon)
	local PlayerInfo_UIAspectRatioConstraint = new("UIAspectRatioConstraint", {
		Name = "UIAspectRatioConstraint",
		AspectRatio = 4.5,
		AspectType = Enum.AspectType:FromValue(1),
		DominantAxis = Enum.DominantAxis:FromValue(1),
	}, PlayerInfo)
	local PlayerInfo_UISizeConstraint = new("UISizeConstraint", {
		Name = "UISizeConstraint",
		MinSize = Vector2.new(46, 46),
	}, PlayerInfo)
	local PlayerInfo_HeldItemIndicator = new("Frame", {
		Name = "HeldItemIndicator",
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		Position = UDim2.new(1.0223, 0, 0.2635, 0),
		Size = UDim2.new(0.1624, 0, 0.731, 0),
	}, PlayerInfo)
	local PlayerInfo_HeldItemIndicator_UIAspectRatioConstraint = new("UIAspectRatioConstraint", {
		Name = "UIAspectRatioConstraint",
		AspectRatio = 1,
	}, PlayerInfo_HeldItemIndicator)
	local PlayerInfo_HeldItemIndicator_Amount = new("TextLabel", {
		Name = "Amount",
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1.449, 0, 0.3, 0),
		Size = UDim2.new(0.4383, 0, 0.3, 14),
		FontFace = Font.new("rbxasset://fonts/families/AccanthisADFStd.json", Enum.FontWeight.Bold, Enum.FontStyle.Normal),
		Text = "1",
		TextColor3 = Color3.fromRGB(217, 217, 217),
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment:FromValue(0),
		TextYAlignment = Enum.TextYAlignment:FromValue(1),
		TextTransparency = 1,
	}, PlayerInfo_HeldItemIndicator)
	local PlayerInfo_HeldItemIndicator_Amount_UIStroke = new("UIStroke", {
		Name = "UIStroke",
		Color = Color3.fromRGB(35, 35, 35),
		Thickness = 0.05,
		Transparency = 1,
		StrokeSizingMode = Enum.StrokeSizingMode:FromValue(1),
	}, PlayerInfo_HeldItemIndicator_Amount)
	local PlayerInfo_HeldItemIndicator_Icon = new("ImageLabel", {
		Name = "Icon",
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		Position = UDim2.new(-0.0708, 0, 0, 0),
		Size = UDim2.new(1, 0, 1, 0),
		Image = "rbxassetid://81454811776080",
		ImageTransparency = 1,
		ScaleType = Enum.ScaleType:FromValue(4),
	}, PlayerInfo_HeldItemIndicator)
	local PlayerInfo_SettingsUIScale = new("UIScale", {
		Name = "SettingsUIScale",
		Scale = 1,
	}, PlayerInfo)

	return {
		Root = PlayerInfo,
		CurrentSurvivors = PlayerInfo_CurrentSurvivors,

		HealthClip = PlayerInfo_Bars_Health_Bar_Clipping,
		HealthTop = PlayerInfo_Bars_Health_Bar_Clipping_Top,
		HealthAmount = PlayerInfo_Bars_Health_Amount,
		HealthOverheal = PlayerInfo_Bars_Health_Overheal,
		HardDamageTop = PlayerInfo_Bars_Health_HardDamage_Clipping_Top,

		StaminaClip = PlayerInfo_Bars_Stamina_Bar_Clipping,
		StaminaTop = PlayerInfo_Bars_Stamina_Bar_Clipping_Top,
		StaminaAmount = PlayerInfo_Bars_Stamina_Amount,
		DrainGradient = PlayerInfo_Bars_Stamina_Drain_Fill_Transparency,
	}
end

-- one entry of the "CurrentSurvivors" list (other players)
local function buildSurvivorCard(parent)
	local Card = new("Frame", {
		Name = "Card",
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 0, 0, 0),
		Size = UDim2.new(0, 100, 0, 100),
	}, parent)
	local Card_Outline = new("ImageLabel", {
		Name = "Outline",
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.4843, 0, 0.5, 0),
		Size = UDim2.new(1.1316, 0, 1.15, 0),
		ZIndex = 2,
		Image = "rbxassetid://18818132015",
		ImageColor3 = Color3.fromRGB(255, 255, 64),
	}, Card)
	local Card_Outline_UIGradient = new("UIGradient", {
		Name = "UIGradient",
		Color = ColorSequence.new({ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)), ColorSequenceKeypoint.new(1, Color3.fromRGB(166, 166, 166))}),
		Rotation = 90,
	}, Card_Outline)
	local Card_SurvivorName = new("TextLabel", {
		Name = "SurvivorName",
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		Position = UDim2.new(1.1, 0, 0.05, 0),
		Size = UDim2.new(4, 0, 0.55, 0),
		FontFace = Font.new("rbxasset://fonts/families/AccanthisADFStd.json", Enum.FontWeight.Bold, Enum.FontStyle.Italic),
		Text = "Guest 1337",
		TextColor3 = Color3.fromRGB(255, 255, 191),
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment:FromValue(0),
		TextYAlignment = Enum.TextYAlignment:FromValue(1),
		TextStrokeTransparency = 0.5,
	}, Card)
	local Card_Username = new("TextLabel", {
		Name = "Username",
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(1.1, 0, 0.95, 0),
		Size = UDim2.new(4, 0, 0.4, 0),
		FontFace = Font.new("rbxasset://fonts/families/AccanthisADFStd.json", Enum.FontWeight.Bold, Enum.FontStyle.Italic),
		Text = "MyBoi_305312 (You)",
		TextColor3 = Color3.fromRGB(200, 215, 255),
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment:FromValue(0),
		TextYAlignment = Enum.TextYAlignment:FromValue(1),
		TextStrokeTransparency = 0.5,
	}, Card)
	local Card_Icon = new("ImageLabel", {
		Name = "Icon",
		BorderSizePixel = 0,
		BackgroundTransparency = 0.4,
		BackgroundColor3 = Color3.fromRGB(0, 0, 0),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 0),
		Size = UDim2.new(1, 0, 1, 0),
		ClipsDescendants = true,
		Image = "rbxassetid://128543664752032",
		ScaleType = Enum.ScaleType:FromValue(4),
	}, Card)
	local Card_Icon_UICorner = new("UICorner", {
		Name = "UICorner",
		CornerRadius = UDim.new(1, 0),
	}, Card_Icon)
	local Card_Health = new("TextLabel", {
		Name = "Health",
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 0.95, 0),
		Size = UDim2.new(0.75, 0, 0.35, 0),
		FontFace = Font.new("rbxasset://fonts/families/AccanthisADFStd.json", Enum.FontWeight.Bold, Enum.FontStyle.Italic),
		Text = "110HP",
		TextColor3 = Color3.fromRGB(153, 255, 153),
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment:FromValue(2),
		TextYAlignment = Enum.TextYAlignment:FromValue(1),
		TextStrokeTransparency = 0.5,
	}, Card)
	-- "DEAD" / "LOST" text shown over the picture
	local Card_Status = new("TextLabel", {
		Name = "Status",
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 0),
		Size = UDim2.new(1, 0, 0.36, 0),
		ZIndex = 4,
		FontFace = Font.new("rbxasset://fonts/families/AccanthisADFStd.json", Enum.FontWeight.Bold, Enum.FontStyle.Italic),
		Text = "",
		TextColor3 = Color3.fromRGB(255, 255, 255),
		TextScaled = true,
		TextTransparency = 1,
		TextStrokeTransparency = 1,
	}, Card)
	local Card_UIGradient = new("UIGradient", {
		Name = "UIGradient",
		Color = ColorSequence.new({ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)), ColorSequenceKeypoint.new(1, Color3.fromRGB(166, 166, 166))}),
		Rotation = 90,
	}, Card)
	local Card_UIAspectRatioConstraint = new("UIAspectRatioConstraint", {
		Name = "UIAspectRatioConstraint",
		AspectRatio = 1,
	}, Card)

	return {
		Root = Card,
		Outline = Card_Outline,
		Status = Card_Status,
		SurvivorName = Card_SurvivorName,
		Username = Card_Username,
		Icon = Card_Icon,
		Health = Card_Health,
	}
end

local ui = buildHUD(player.UserId)

--------------------------------------------------
-- SURVIVORS LIST (other players)
--------------------------------------------------

local SURVIVOR_HEALTHY = Color3.fromRGB(153, 255, 153)
local SURVIVOR_HURT = Color3.fromRGB(255, 111, 111)

local DEAD_COLOR = Color3.fromRGB(255, 45, 45)
local LOST_COLOR = Color3.fromRGB(150, 150, 150)
local WHITE = Color3.fromRGB(255, 255, 255)

local STATUS_HOLD = 3          -- seconds DEAD / LOST stays fully visible
local STATUS_FADE_OUT = 1.2    -- seconds to fade the card out afterwards
local STATUS_FADE_IN = 0.3     -- seconds to fade back in when detected again
local STATUS_COLOR_TIME = 0.5  -- seconds for the text/picture to turn red / gray

local survivorCards = {} -- [UserId] = card (kept after leaving so it can come back)
local survivorOrder = 0
local survivorTimer = 0

local function setCardState(card, state)

	if card.state == state then return end

	card.state = state
	card.stateAt = os.clock()

	if state == "dead" then
		card.Status.Text = "DEAD"
	elseif state == "lost" then
		card.Status.Text = "LOST"
	end
end

local function refreshCardInfo(card, plr)
	card.SurvivorName.Text = plr.DisplayName
	card.Username.Text = plr.Name
	card.Icon.Image = string.format(
		"rbxthumb://type=AvatarHeadShot&id=%d&w=420&h=420",
		plr.UserId
	)
end

local function addSurvivor(plr)

	if plr == player then return end

	-- detected again (rejoined): bring the old card back
	local card = survivorCards[plr.UserId]
	if card then
		card.plr = plr
		refreshCardInfo(card, plr)
		setCardState(card, "alive")
		return
	end

	card = buildSurvivorCard(ui.CurrentSurvivors)

	survivorOrder += 1
	card.Root.Name = plr.Name
	card.Root.LayoutOrder = survivorOrder

	card.plr = plr
	card.state = "alive"
	card.stateAt = os.clock()
	card.fade = 1

	refreshCardInfo(card, plr)

	survivorCards[plr.UserId] = card
end

local function removeSurvivor(plr)

	local card = survivorCards[plr.UserId]
	if not card or card.plr ~= plr then return end

	card.plr = nil
	setCardState(card, "lost")
end

-- per-frame visuals: status text, red / gray tint, fade out and back in
local function animateCard(card, dt)

	local age = os.clock() - card.stateAt
	local statusOn = card.state ~= "alive"

	local target = 1
	if statusOn and age > STATUS_HOLD then
		target = 0
	end

	if card.fade < target then
		card.fade = math.min(target, card.fade + dt / STATUS_FADE_IN)
	else
		card.fade = math.max(target, card.fade - dt / STATUS_FADE_OUT)
	end

	-- fully faded out: hide it so it stops taking up a slot in the list
	card.Root.Visible = not (target == 0 and card.fade <= 0.001)

	local tint = WHITE
	if statusOn then
		local goal = (card.state == "dead") and DEAD_COLOR or LOST_COLOR
		tint = WHITE:Lerp(goal, math.clamp(age / STATUS_COLOR_TIME, 0, 1))
		card.Status.TextColor3 = tint
	end
	card.Icon.ImageColor3 = tint

	local f = 1 - card.fade
	local function tr(base)
		return base + (1 - base) * f
	end

	card.Outline.ImageTransparency = tr(0)
	card.SurvivorName.TextTransparency = tr(0)
	card.SurvivorName.TextStrokeTransparency = tr(0.5)
	card.Username.TextTransparency = tr(0)
	card.Username.TextStrokeTransparency = tr(0.5)
	card.Icon.ImageTransparency = tr(0)
	card.Icon.BackgroundTransparency = tr(0.4)
	card.Health.TextTransparency = tr(0)
	card.Health.TextStrokeTransparency = tr(0.5)

	if statusOn then
		local pop = tr(1 - math.clamp(age / 0.15, 0, 1))
		card.Status.TextTransparency = pop
		card.Status.TextStrokeTransparency = pop
	else
		card.Status.TextTransparency = 1
		card.Status.TextStrokeTransparency = 1
	end
end

local function updateSurvivors(dt)

	survivorTimer += dt
	local detect = survivorTimer >= 0.1
	if detect then
		survivorTimer = 0
	end

	for _, card in pairs(survivorCards) do

		if detect and card.plr then

			local char = card.plr.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")

			if hum then
				local hp, maxHp = hum.Health, hum.MaxHealth
				local pct = maxHp > 0 and math.clamp(hp / maxHp, 0, 1) or 0

				card.Health.Text = math.ceil(hp) .. "HP"
				card.Health.TextColor3 = SURVIVOR_HURT:Lerp(SURVIVOR_HEALTHY, pct)

				if hp <= 0 then
					setCardState(card, "dead")
				else
					setCardState(card, "alive")
				end
			end
		end

		animateCard(card, dt)
	end
end

for _, plr in ipairs(Players:GetPlayers()) do
	addSurvivor(plr)
end

Players.PlayerAdded:Connect(addSurvivor)
Players.PlayerRemoving:Connect(removeSurvivor)

--------------------------------------------------
-- FUNCTIONS
--------------------------------------------------

local function setSpeedSmooth(speed)
	targetSpeed = speed
end

local function playIdle()

	if walkTrack then
		walkTrack:Stop(0.2)
	end

	if runTrack then
		runTrack:Stop(0.2)
	end

	if idleTrack and not idleTrack.IsPlaying then
		idleTrack:Play(0.2)
	end
end

-- smoothed values the bars are currently showing (nil = snap on next update)
local displayedHealth = nil
local displayedStamina = nil
local drainLag = 1
local drainHold = 0
local lastStaminaPct = 1

local function resetHUDState()
	displayedHealth = nil
	displayedStamina = nil
	drainLag = 1
	drainHold = 0
	lastStaminaPct = 1
end

-- fixed-size fill: the clip frame shrinks, the image inside keeps its full width
local function setBar(clip, top, pct)
	pct = math.clamp(pct, 0, 1)
	clip.Size = UDim2.fromScale(pct, 1)
	top.Size = UDim2.fromScale(1 / math.max(pct, 0.001), 1)
end

-- the dark "drain" trail that lingers where your stamina just was
local function setDrainMask(current, lag)

	local e = 0.002
	local from = math.clamp(current, 0.001, 0.996)
	local to = math.clamp(lag, from + 0.003, 0.999)

	if lag - current < 0.01 then
		ui.DrainGradient.Transparency = NumberSequence.new(1)
		return
	end

	ui.DrainGradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(from, 1),
		NumberSequenceKeypoint.new(from + e, 0.35),
		NumberSequenceKeypoint.new(math.max(to - e, from + e + 0.0005), 0.35),
		NumberSequenceKeypoint.new(to, 1),
		NumberSequenceKeypoint.new(1, 1),
	})
end

local function updateBars(humanoid, dt)

	local maxHealth = math.max(Core.Local.MaxHealth, 1)
	local hpTarget = math.clamp(Core.Local.Health / maxHealth, 0, 1)
	local staminaTarget = math.clamp(stamina / MAX_STAMINA, 0, 1)

	if displayedHealth == nil then displayedHealth = hpTarget end
	if displayedStamina == nil then displayedStamina = staminaTarget end

	if dt then
		displayedHealth += (hpTarget - displayedHealth) * math.clamp(dt * 14, 0, 1)

		-- stamina follows closely so it feels responsive
		displayedStamina += (staminaTarget - displayedStamina) * math.clamp(dt * 30, 0, 1)

		-- drain trail: holds briefly after a drop, then catches up
		if staminaTarget < lastStaminaPct - 0.0005 then
			drainHold = 0.25
			drainLag = math.max(drainLag, lastStaminaPct)
		end
		lastStaminaPct = staminaTarget

		if drainHold > 0 then
			drainHold -= dt
		else
			drainLag += (staminaTarget - drainLag) * math.clamp(dt * 4, 0, 1)
		end

		if staminaTarget > drainLag then
			drainLag = staminaTarget
		end
	end

	setBar(ui.HealthClip, ui.HealthTop, displayedHealth)
	setBar(ui.StaminaClip, ui.StaminaTop, displayedStamina)
	setDrainMask(displayedStamina, drainLag)

	ui.HealthAmount.Text =
		math.floor(Core.Local.Health)
		.. "/" ..
		math.floor(Core.Local.MaxHealth)

	ui.StaminaAmount.Text =
		math.floor(stamina + 0.5)
		.. "/" ..
		MAX_STAMINA
end

--------------------------------------------------
-- FOOTSTEPS
--------------------------------------------------

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude

-- other players' FloorMaterial isn't reliable on our client, so raycast down instead
local function getRemoteFloorMaterial(humanoid, root)

	local ignore = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Character then
			table.insert(ignore, plr.Character)
		end
	end
	rayParams.FilterDescendantsInstances = ignore

	local reach = humanoid.HipHeight + root.Size.Y / 2 + 2
	local result = workspace:Raycast(root.Position, Vector3.new(0, -reach, 0), rayParams)

	if result then
		return result.Material
	end

	return Enum.Material.Air
end

local function playFootstep(humanoid, isRun, remote)

	if not humanoid or humanoid.Health <= 0 then return end

	local root = humanoid.RootPart
	if not root then return end

	local material
	if remote then
		local cam = workspace.CurrentCamera
		if cam and (cam.CFrame.Position - root.Position).Magnitude > REMOTE_CULL_DISTANCE then
			return
		end
		material = getRemoteFloorMaterial(humanoid, root)
	else
		material = humanoid.FloorMaterial
	end

	-- no steps while in the air
	if material == Enum.Material.Air then return end

	local surface = MATERIAL_TO_SURFACE[material] or DEFAULT_SURFACE
	local templates = templateLookup[surface] or templateLookup[DEFAULT_SURFACE]
	if not templates or #templates == 0 then return end

	-- random variation, never the same one twice in a row
	local index = math.random(#templates)
	if #templates > 1 and index == lastVariant[surface] then
		index = index % #templates + 1
	end
	lastVariant[surface] = index

	local volume = FOOTSTEP_VOLUME * (isRun and SPRINT_VOLUME_MULT or 1)
	if remote then
		volume *= REMOTE_VOLUME_MULT
	end

	local sound = templates[index]:Clone()
	sound.Volume = volume
	sound.PlaybackSpeed = 1 + (math.random() * 2 - 1) * FOOTSTEP_PITCH_VARIANCE
	sound.Parent = root
	sound:Play()

	Debris:AddItem(sound, 3)
end

local function remoteIsRunning(root)
	local v = root.AssemblyLinearVelocity
	return Vector3.new(v.X, 0, v.Z).Magnitude > REMOTE_RUN_SPEED
end

-- never play two steps for the same character within this many seconds
-- (the instant start-step, the timing fallback and real markers can overlap)
local STEP_DEDUPE = 0.09
local lastStepClock = setmetatable({}, { __mode = "k" })

local function stepForRecord(record)

	local now = os.clock()
	local last = lastStepClock[record.humanoid]
	if last and now - last < STEP_DEDUPE then return end
	lastStepClock[record.humanoid] = now

	if record.remote then
		local root = record.humanoid.RootPart
		playFootstep(record.humanoid, root and remoteIsRunning(root) or false, true)
	else
		playFootstep(record.humanoid, sprintEnabled, false)
	end
end

-- FIX: the old code dropped any marker that fired while the track's weight was
-- still below 0.25. When a walk/run track starts it fades in over 0.2s, so the
-- first markers of the FIRST loop were thrown away and footsteps only began
-- after one full playback. Now a step is only skipped if another walk/run track
-- of the same character is currently winning the blend (walk <-> run crossfade).
local function isDominant(record)

	local track = record.track
	local weight = track.WeightCurrent

	for _, other in ipairs(record.group) do
		if other ~= record and not other.dead then
			local otherTrack = other.track
			if otherTrack.IsPlaying and otherTrack.WeightCurrent > weight then
				return false
			end
		end
	end

	return true
end

-- Default Roblox walking sound. RbxCharacterSounds creates a "Running" Sound in
-- every character's HumanoidRootPart on every client, so muting it on OUR client
-- is enough to silence it for any character we choose (ours + script users).
local mutedCharacters = setmetatable({}, { __mode = "k" })

local function muteDefaultSound(sound)

	if not sound:IsA("Sound") then return end

	sound.Volume = 0
	sound.Playing = false

	sound:GetPropertyChangedSignal("Volume"):Connect(function()
		if sound.Volume ~= 0 then
			sound.Volume = 0
		end
	end)

	sound:GetPropertyChangedSignal("Playing"):Connect(function()
		if sound.Playing then
			sound.Playing = false
		end
	end)
end

local function silenceDefaultWalkSound(character)

	if not DISABLE_DEFAULT_WALK_SOUND then return end
	if not character or mutedCharacters[character] then return end

	mutedCharacters[character] = true

	task.spawn(function()

		local root = character:WaitForChild("HumanoidRootPart", 15)
		if not root then return end

		local existing = root:FindFirstChild("Running")
		if existing then
			muteDefaultSound(existing)
		end

		-- the default script may create it after us
		root.ChildAdded:Connect(function(child)
			if child.Name == "Running" then
				muteDefaultSound(child)
			end
		end)
	end)
end

-- Registers a walk/run track so its footsteps are synced to the animation.
-- Uses the "footstep" KeyframeMarkers. If the track never fires one
-- (marker missing on the published animation), it falls back to the
-- known marker times so it still stays in sync.
local function registerFootsteps(track, humanoid, stepTimes)

	local record = {
		track = track,
		humanoid = humanoid,
		times = stepTimes,
		seen = false,
		playedFor = 0,
		last = nil,
		remote = false,
		dead = false,
		group = stepRecords,
	}

	table.insert(stepRecords, record)

	local conn = track:GetMarkerReachedSignal(FOOTSTEP_MARKER):Connect(function()
		record.seen = true

		-- while blending walk <-> run both tracks fire, only let the dominant one through
		if not isDominant(record) then return end

		stepForRecord(record)
	end)

	table.insert(animConnections, conn)
end

-- Footstep timing that does not depend on markers:
--  * the moment a walk/run track starts playing, one step plays immediately
--  * until a real "footstep" marker has fired on the track, steps are driven
--    by the known marker times (no more waiting a whole loop for markers)
--  * once real markers are seen, they take over
local function runFallback(record, dt)

	local track = record.track

	if not track.IsPlaying then
		record.wasPlaying = false
		record.last = nil
		return
	end

	-- track just started: step right away
	if not record.wasPlaying then
		record.wasPlaying = true
		record.last = track.TimePosition

		if isDominant(record) then
			stepForRecord(record)
		end
		return
	end

	if record.seen then
		return
	end

	-- animation not loaded yet, can't scale the times
	if track.Length <= 0 then
		record.last = nil
		return
	end

	local cur = track.TimePosition
	local prev = record.last
	record.last = cur

	if prev == nil then return end

	local scale = track.Length / ANIM_LOOP_LENGTH

	for _, t in ipairs(record.times) do
		local m = t * scale

		local crossed
		if cur >= prev then
			crossed = prev < m and m <= cur
		else -- looped around
			crossed = m > prev or m <= cur
		end

		if crossed and isDominant(record) then
			stepForRecord(record)
		end
	end
end

--------------------------------------------------
-- OTHER PLAYERS' FOOTSTEPS (tracked by animation)
--------------------------------------------------

local remoteRecords = {}
local remoteState = {} -- [player] = { conns = {}, tracks = {}, records = {} }

local function animNumber(animId)
	return string.match(tostring(animId), "%d+") or ""
end

local function attachRemoteTrack(state, humanoid, track)

	if state.tracks[track] then return end

	local animation = track.Animation
	if not animation then return end

	-- only tracks using OUR walk/run animations => that player runs the script
	local kind = ANIM_KIND[animNumber(animation.AnimationId)]
	if not kind then return end

	state.tracks[track] = true

	-- they run the script => they use our footsteps, so mute their default ones
	silenceDefaultWalkSound(humanoid.Parent)

	local record = {
		track = track,
		humanoid = humanoid,
		times = (kind == "Run") and RUN_STEP_TIMES or WALK_STEP_TIMES,
		seen = false,
		playedFor = 0,
		last = nil,
		remote = true,
		dead = false,
		group = state.records,
	}

	table.insert(remoteRecords, record)
	table.insert(state.records, record)

	local ok, signal = pcall(function()
		return track:GetMarkerReachedSignal(FOOTSTEP_MARKER)
	end)

	if ok and signal then
		table.insert(state.conns, signal:Connect(function()
			record.seen = true

			if not isDominant(record) then return end

			stepForRecord(record)
		end))
	end

	table.insert(state.conns, track.Destroying:Connect(function()
		record.dead = true
		state.tracks[track] = nil
	end))
end

local function cleanupRemote(plr)

	local state = remoteState[plr]
	if not state then return end

	remoteState[plr] = nil

	for _, c in ipairs(state.conns) do
		c:Disconnect()
	end

	for _, record in ipairs(state.records) do
		record.dead = true
	end
end

local function setupRemoteCharacter(plr, character)

	cleanupRemote(plr)

	local state = { conns = {}, tracks = {}, records = {} }
	remoteState[plr] = state

	task.spawn(function()

		local humanoid = character:WaitForChild("Humanoid", 15)
		if not humanoid or remoteState[plr] ~= state then return end

		local animator = humanoid:WaitForChild("Animator", 15)
		if not animator or remoteState[plr] ~= state then return end

		for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
			attachRemoteTrack(state, humanoid, track)
		end

		table.insert(state.conns, animator.AnimationPlayed:Connect(function(track)
			attachRemoteTrack(state, humanoid, track)
		end))
	end)
end

local function trackPlayer(plr)

	if plr == player then return end

	plr.CharacterAdded:Connect(function(character)
		setupRemoteCharacter(plr, character)
	end)

	if plr.Character then
		setupRemoteCharacter(plr, plr.Character)
	end
end

if HEAR_OTHER_PLAYERS then

	for _, plr in ipairs(Players:GetPlayers()) do
		trackPlayer(plr)
	end

	Players.PlayerAdded:Connect(trackPlayer)
	Players.PlayerRemoving:Connect(cleanupRemote)
end

RunService.Heartbeat:Connect(function(dt)

	for _, record in ipairs(stepRecords) do
		runFallback(record, dt)
	end

	for i = #remoteRecords, 1, -1 do
		local record = remoteRecords[i]

		if record.dead then
			table.remove(remoteRecords, i)
		else
			runFallback(record, dt)
		end
	end
end)

--------------------------------------------------
-- LOAD ANIMATIONS
--------------------------------------------------

local function clearAnimations()

	for _, c in ipairs(animConnections) do
		c:Disconnect()
	end
	table.clear(animConnections)

	for _, t in ipairs(loadedTracks) do
		pcall(function()
			t:Stop(0)
			t:Destroy()
		end)
	end
	table.clear(loadedTracks)
	table.clear(stepRecords)
end

--------------------------------------------------
-- OTHER ANIMATIONS (dances / emotes) vs DEFAULT MOVEMENT
--------------------------------------------------

-- Roblox's default "Animate" script keeps its movement animations in folders
-- with these names. Tracks coming from them are blocked, so only THIS script
-- controls idle / walk / run / jump / etc. Everything else (dances, emotes,
-- other scripts' animations) is allowed to play.
local BLOCKED_DEFAULT_SETS = {
	idle = true, walk = true, run = true, jump = true, fall = true,
	climb = true, sit = true, swim = true, swimidle = true, toolnone = true,
}

local emoteTracks = setmetatable({}, { __mode = "k" })

local function isOwnTrack(track)
	return table.find(loadedTracks, track) ~= nil
end

local function isDefaultMovementTrack(track)

	local anim = track.Animation
	if not anim then return false end

	local set = anim.Parent
	local animate = set and set.Parent

	return animate ~= nil
		and animate.Name == "Animate"
		and BLOCKED_DEFAULT_SETS[string.lower(set.Name)] == true
end

local function handleForeignTrack(track)

	if isOwnTrack(track) then return end

	if isDefaultMovementTrack(track) then
		track:Stop(0)
		return
	end

	-- an emote / dance: lift it above our idle so it is actually visible
	track.Priority = Enum.AnimationPriority.Action
	emoteTracks[track] = true
end

-- walking / jumping cancels a dance, like normal Roblox emotes
local function stopEmotes()
	for track in pairs(emoteTracks) do
		emoteTracks[track] = nil
		pcall(function()
			track:Stop(0.2)
		end)
	end
end

local function loadAnimations(character, useLow)

	local humanoid = character:WaitForChild("Humanoid")

	-- clean up previous set (stops handlers from stacking on every reload)
	clearAnimations()

	silenceDefaultWalkSound(character)

	usingLowHealthSet = useLow

	-- block default movement animations, let everything else play
	task.spawn(function()

		local animator = humanoid:FindFirstChildOfClass("Animator")
			or humanoid:WaitForChild("Animator", 10)
		if not animator then return end

		-- the character may have been reloaded while we waited
		if usingLowHealthSet ~= useLow then return end

		table.insert(animConnections, animator.AnimationPlayed:Connect(handleForeignTrack))

		for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
			handleForeignTrack(track)
		end
	end)

	-- make sure the animation assets are downloaded so tracks start (and
	-- their markers fire) right away instead of after the first loop
	local preloadList = {}
	for _, id in ipairs({
		useLow and LOW_IDLE_ANIM or IDLE_ANIM,
		useLow and LOW_WALK_ANIM or WALK_ANIM,
		useLow and LOW_RUN_ANIM or RUN_ANIM,
	}) do
		local a = Instance.new("Animation")
		a.AnimationId = "rbxassetid://" .. id
		table.insert(preloadList, a)
	end
	task.spawn(function()
		pcall(function()
			ContentProvider:PreloadAsync(preloadList)
		end)
	end)

	local idleId = useLow and LOW_IDLE_ANIM or IDLE_ANIM
	local walkId = useLow and LOW_WALK_ANIM or WALK_ANIM
	local runId = useLow and LOW_RUN_ANIM or RUN_ANIM
	local punchId = useLow and LOW_PUNCH_ANIM or PUNCH_ANIM
	local jumpId = useLow and LOW_JUMP_ANIM or JUMP_ANIM
	local tauntId = useLow and LOW_TAUNT_ANIM or TAUNT_ANIM

	--------------------------------------------------
	-- IDLE
	--------------------------------------------------

	local idleAnim = Instance.new("Animation")
	idleAnim.AnimationId = "rbxassetid://" .. idleId

	idleTrack = humanoid:LoadAnimation(idleAnim)
	idleTrack.Looped = true
	idleTrack.Priority = Enum.AnimationPriority.Idle
	table.insert(loadedTracks, idleTrack)
	idleTrack:Play()

	--------------------------------------------------
	-- WALK
	--------------------------------------------------

	local walkAnim = Instance.new("Animation")
	walkAnim.AnimationId = "rbxassetid://" .. walkId

	walkTrack = humanoid:LoadAnimation(walkAnim)
	walkTrack.Looped = true
	walkTrack.Priority = Enum.AnimationPriority.Movement
	table.insert(loadedTracks, walkTrack)

	registerFootsteps(walkTrack, humanoid, WALK_STEP_TIMES)

	--------------------------------------------------
	-- RUN
	--------------------------------------------------

	local runAnim = Instance.new("Animation")
	runAnim.AnimationId = "rbxassetid://" .. runId

	runTrack = humanoid:LoadAnimation(runAnim)
	runTrack.Looped = true
	runTrack.Priority = Enum.AnimationPriority.Movement
	table.insert(loadedTracks, runTrack)

	-- if run uses the same animation as walk (low health set), use the walk timings
	registerFootsteps(runTrack, humanoid, (runId == walkId) and WALK_STEP_TIMES or RUN_STEP_TIMES)

	--------------------------------------------------
	-- PUNCH
	--------------------------------------------------

	local punchAnim = Instance.new("Animation")
	punchAnim.AnimationId = "rbxassetid://" .. punchId

	punchTrack = humanoid:LoadAnimation(punchAnim)
	punchTrack.Priority = Enum.AnimationPriority.Action
	table.insert(loadedTracks, punchTrack)

	table.insert(animConnections, punchTrack.Stopped:Connect(function()
		debouncePunch = false
		playIdle()
	end))

	--------------------------------------------------
	-- JUMP
	--------------------------------------------------

	local jumpAnim = Instance.new("Animation")
	jumpAnim.AnimationId = "rbxassetid://" .. jumpId

	jumpTrack = humanoid:LoadAnimation(jumpAnim)
	table.insert(loadedTracks, jumpTrack)

	table.insert(animConnections, humanoid.StateChanged:Connect(function(_, state)

		if state == Enum.HumanoidStateType.Jumping then
			stopEmotes()
			jumpTrack:Play(0.1)
		end
	end))

	--------------------------------------------------
	-- TAUNT
	--------------------------------------------------

	local tauntAnim = Instance.new("Animation")
	tauntAnim.AnimationId = "rbxassetid://" .. tauntId

	tauntTrack = humanoid:LoadAnimation(tauntAnim)
	table.insert(loadedTracks, tauntTrack)

	table.insert(animConnections, tauntTrack.Stopped:Connect(function()
		tauntDebounce = false
		playIdle()
	end))

	--------------------------------------------------
	-- MOVEMENT
	--------------------------------------------------

	table.insert(animConnections, humanoid.Running:Connect(function(speed)

		if speed > 2 then

			stopEmotes()
			idleTrack:Stop(0.2)

			if sprintEnabled then

				if not runTrack.IsPlaying then
					walkTrack:Stop(0.2)
					runTrack:Play(0.2)
				end

				runTrack:AdjustSpeed(
					(speed / SPRINT_SPEED)
					* RUN_ANIM_SPEED
				)

			else

				if not walkTrack.IsPlaying then
					runTrack:Stop(0.2)
					walkTrack:Play(0.2)
				end

				walkTrack:AdjustSpeed(speed / WALK_SPEED)
			end

		else
			playIdle()
		end
	end))

	--------------------------------------------------
	-- HEALTH CHANGED
	--------------------------------------------------

	table.insert(animConnections, humanoid.HealthChanged:Connect(function(health)

		updateBars(humanoid)

		local shouldUseLow = health < 50

		if shouldUseLow ~= usingLowHealthSet then
			task.defer(loadAnimations, character, shouldUseLow)
		end
	end))

	updateBars(humanoid)
end

--------------------------------------------------
-- CHARACTER SETUP
--------------------------------------------------

player.CharacterAdded:Connect(function(character)

	stamina = MAX_STAMINA
	sprintEnabled = false
	staminaPenaltyActive = false
	regenCooldown = 0
	resetHUDState()

	local humanoid = character:WaitForChild("Humanoid")

	loadAnimations(character, false) -- respawn = full health
end)

if player.Character then
	local humanoid = player.Character:WaitForChild("Humanoid")
	loadAnimations(player.Character, Core.Local.Health < 50)
end

--------------------------------------------------
-- MAIN LOOP
--------------------------------------------------

RunService.RenderStepped:Connect(function(dt)

	local character = player.Character
	if not character then return end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then return end

	--------------------------------------------------
	-- SMOOTH SPEED
	--------------------------------------------------

	currentSpeed =
		currentSpeed
		+ (targetSpeed - currentSpeed)
		* math.clamp(dt * 7, 0, 1)

	humanoid.WalkSpeed = currentSpeed * Core.GetSpeedMultiplier()

	if sprintEnabled and not Core.CanSprint() then
		sprintEnabled = false
		setSpeedSmooth(WALK_SPEED)
		if runTrack and runTrack.IsPlaying then runTrack:Stop(0.2) end
		if walkTrack and not walkTrack.IsPlaying then walkTrack:Play(0.2) end
	end

	--------------------------------------------------
	-- STAMINA SYSTEM
	--------------------------------------------------

	local root = character:FindFirstChild("HumanoidRootPart")
	local horizontalVelocity = root and Vector3.new(
		root.AssemblyLinearVelocity.X,
		0,
		root.AssemblyLinearVelocity.Z
	).Magnitude or 0
	local moving = horizontalVelocity > MOVEMENT_THRESHOLD

	if sprintEnabled and moving and stamina > 0 then
		stamina = math.max(stamina - STAMINA_DRAIN * dt, 0)
		regenCooldown = math.clamp(
			regenCooldown + dt * STAMINA_RECOVERY_BUILD_RATE,
			STAMINA_RECOVERY_MIN,
			STAMINA_RECOVERY_MAX
		)

		if stamina <= 0 then
			stamina = 0
			sprintEnabled = false
			setSpeedSmooth(WALK_SPEED)
			regenCooldown = EXHAUSTION_RECOVERY_DELAY
			staminaPenaltyActive = true

			local sound = Instance.new("Sound")
			sound.SoundId = EXHAUST_SOUND_ID
			sound.Volume = 1
			sound.Parent = workspace
			sound:Play()
			Debris:AddItem(sound, 3)
		end
	else
		regenCooldown = math.clamp(regenCooldown - dt, 0, STAMINA_RECOVERY_MAX)

		if staminaPenaltyActive then
			if regenCooldown <= 0 then
				staminaPenaltyActive = false
			end
		elseif regenCooldown <= 0 then
			stamina = math.min(stamina + STAMINA_REGEN * dt, MAX_STAMINA)
		end
	end

	stamina = math.clamp(stamina, 0, MAX_STAMINA)

	updateBars(humanoid, dt)
	updateSurvivors(dt)
end)

--------------------------------------------------
-- PUNCH
--------------------------------------------------

ContextActionService:BindAction(
	"ClassicFlingerPunch",

	function(_, state)

		if state == Enum.UserInputState.Begin
			and punchTrack
			and not debouncePunch
			and Core.CanUseAbilities() then

			debouncePunch = true

			if walkTrack then
				walkTrack:Stop(0.1)
			end

			if runTrack then
				runTrack:Stop(0.1)
			end

			if idleTrack then
				idleTrack:Stop(0.1)
			end

			punchTrack:Play(0.1)
			Core.UseAbility("Punch")
		end
	end,

	false,
	Enum.KeyCode.F
)

--------------------------------------------------
-- SPRINT
--------------------------------------------------

ContextActionService:BindAction(
	"ClassicFlingerSprint",

	function(_, state)

		if state == Enum.UserInputState.Begin then

			if stamina <= 0 or not Core.CanSprint() then
				return
			end

			sprintEnabled = true

			setSpeedSmooth(SPRINT_SPEED)

			if walkTrack and walkTrack.IsPlaying then
				walkTrack:Stop(0.2)
			end

			if runTrack and not runTrack.IsPlaying then
				runTrack:Play(0.2)
			end

		elseif state == Enum.UserInputState.End then

			local wasSprinting = sprintEnabled
			sprintEnabled = false

			if wasSprinting then
				if regenCooldown > 0.1 then
					regenCooldown = math.clamp(regenCooldown + STAMINA_RELEASE_PENALTY, 0, STAMINA_RECOVERY_MAX)
				else
					regenCooldown = STAMINA_RELEASE_PENALTY
				end
			end

			setSpeedSmooth(WALK_SPEED)

			if runTrack and runTrack.IsPlaying then
				runTrack:Stop(0.2)
			end

			if walkTrack and not walkTrack.IsPlaying then
				walkTrack:Play(0.2)
			end
		end
	end,

	false,
	Enum.KeyCode.LeftShift
)

--------------------------------------------------
-- TAUNT
--------------------------------------------------

ContextActionService:BindAction(
	"ClassicFlingerTaunt",

	function(_, state)

		if state == Enum.UserInputState.Begin
			and tauntTrack
			and not tauntDebounce then

			tauntDebounce = true

			if walkTrack then
				walkTrack:Stop(0.2)
			end

			if runTrack then
				runTrack:Stop(0.2)
			end

			if idleTrack then
				idleTrack:Stop(0.2)
			end

			tauntTrack:Play(0.2)
		end
	end,

	false,
	Enum.KeyCode.G
)

print("✅ FORSAKEN UPGRADE FULLY LOADED")
--------------------------------------------------
-- CORE EVENTS
--------------------------------------------------
do
	local low = false
	Core.On("healthChanged", function(hp)
		local nowLow = hp < 50
		if nowLow ~= low then
			low = nowLow
			if player.Character then
				loadAnimations(player.Character, low)
			end
		end
	end)
	Core.On("respawn", function()
		low = false
	end)
end
