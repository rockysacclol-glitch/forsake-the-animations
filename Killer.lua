--// killer.lua  -  killer animations, movement, stamina, ability input and a small HUD.
-- Works for ANY character registered with Role = "Killer" (default: Slasher).
-- Pick another one with getgenv().ForsakenKiller = "Name" before running.

local Core = getgenv().ForsakenCore
assert(Core, "run core.lua (and a character module like slasher.lua) first")

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local CAS = game:GetService("ContextActionService")

local LP = Players.LocalPlayer
local def = Core.Characters[getgenv().ForsakenKiller or "Slasher"]
assert(def and def.Role == "Killer", "killer character not found / not a Killer")

Core.SetCharacter(def.Name)
local L = Core.Local
local A = def.Animations

local sprintHeld = false
local stamina = def.MaxStamina
local exhausted = 0
local currentSpeed = def.Speed
local loco, current = {}, nil
local stepTimer = 0

--------------------------------------------------
-- ANIMATIONS
--------------------------------------------------
local function loadLoco(char)
	loco, current = {}, nil
	local hum = char:WaitForChild("Humanoid")
	local animator = hum:WaitForChild("Animator", 5)
	local animate = char:FindFirstChild("Animate")
	if animate then
		animate.Disabled = true
	end
	if animator then
		for _, t in ipairs(animator:GetPlayingAnimationTracks()) do
			t:Stop(0)
		end
	end
	for _, n in ipairs({ "Idle", "Walk", "Run", "EnragedIdle", "EnragedWalk", "EnragedRun" }) do
		if A[n] then
			loco[n] = Core.GetTrack(A[n], { Looped = true, Priority = Enum.AnimationPriority.Movement })
		end
	end
	stamina = def.MaxStamina
	exhausted = 0
end

local function setLoco(name)
	if current == name then
		return
	end
	local old, new = loco[current], loco[name]
	if old then
		old:Stop(0.2)
	end
	if new then
		new:Play(0.2)
	end
	current = name
end

LP.CharacterAdded:Connect(loadLoco)
if LP.Character then
	task.spawn(loadLoco, LP.Character)
end

--------------------------------------------------
-- INPUT
--------------------------------------------------
for _, ab in ipairs(def.Abilities) do
	if ab.Key then
		CAS:BindAction("FM_" .. ab.Id, function(_, state)
			if state == Enum.UserInputState.Begin then
				Core.UseAbility(ab.Id)
			end
			return Enum.ContextActionResult.Pass
		end, false, ab.Key)
	end
end

CAS:BindAction("FM_Sprint", function(_, state)
	sprintHeld = state == Enum.UserInputState.Begin
	return Enum.ContextActionResult.Pass
end, false, Enum.KeyCode.LeftShift)

table.insert(Core.Cleanup, function()
	for _, ab in ipairs(def.Abilities) do
		CAS:UnbindAction("FM_" .. ab.Id)
	end
	CAS:UnbindAction("FM_Sprint")
end)

--------------------------------------------------
-- HUD
--------------------------------------------------
local guiParent = (gethui and gethui()) or LP:WaitForChild("PlayerGui")
local gui = Instance.new("ScreenGui")
gui.Name = "FM_KillerHUD"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 2147483647
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = guiParent
table.insert(Core.Cleanup, function()
	gui:Destroy()
end)

-- HUD: same health/stamina UI as the survivor script (rebuilt from the real Forsaken UI)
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
		Image = def.RenderImage or string.format("rbxthumb://type=AvatarHeadShot&id=%d&w=420&h=420", userId),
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


local ui = buildHUD(LP.UserId)

local function makeClickThrough(inst)
	if inst:IsA("GuiObject") then
		inst.Active = false
		inst.Interactable = false
	end
end
for _, d in ipairs(gui:GetDescendants()) do
	makeClickThrough(d)
end
gui.DescendantAdded:Connect(makeClickThrough)
pcall(function()
	game:GetService("StarterGui"):SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
end)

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
	local staminaTarget = math.clamp(stamina / def.MaxStamina, 0, 1)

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
		def.MaxStamina
end


-- ability bar (rebuilt from Frame_AbilityContainer: horizontal list of icon buttons)
local container = Instance.new("Frame")
container.Name = "AbilityContainer"
container.AnchorPoint = Vector2.new(1, 1)
container.Position = UDim2.new(1, -20, 1, -20)
container.Size = UDim2.fromOffset(0, 64)
container.AutomaticSize = Enum.AutomaticSize.X
container.BackgroundTransparency = 1
container.Parent = gui
local list = Instance.new("UIListLayout")
list.FillDirection = Enum.FillDirection.Horizontal
list.HorizontalAlignment = Enum.HorizontalAlignment.Center
list.SortOrder = Enum.SortOrder.LayoutOrder
list.Padding = UDim.new(0, 8)
list.Parent = container

local function label(parent, size, pos, anchor)
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1
	t.Size = size
	t.Position = pos
	t.AnchorPoint = anchor or Vector2.zero
	t.TextColor3 = Color3.new(1, 1, 1)
	t.TextStrokeTransparency = 0.3
	t.Font = Enum.Font.GothamBold
	t.TextScaled = true
	t.Active = false
	t.Parent = parent
	return t
end

local slots = {}
for i, ab in ipairs(def.Abilities) do
	local btn = Instance.new("ImageButton")
	btn.Name = ab.Id
	btn.LayoutOrder = i
	btn.Size = UDim2.fromOffset(64, 64)
	btn.BackgroundColor3 = Color3.fromRGB(15, 15, 15)
	btn.BackgroundTransparency = 0.25
	btn.BorderSizePixel = 0
	btn.AutoButtonColor = false
	btn.Image = ab.Icon or ""
	btn.Parent = container
	Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 6)
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(200, 200, 200)
	stroke.Thickness = 1.5
	stroke.Parent = btn
	local key = label(btn, UDim2.fromOffset(22, 16), UDim2.fromOffset(4, 3))
	key.Text = ab.KeyLabel or (ab.Key and ab.Key.Name) or "?"
	local cd = label(btn, UDim2.fromScale(0.8, 0.45), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5))
	btn.Active, btn.Interactable = true, true
	task.defer(function() btn.Active, btn.Interactable = true, true end)
	btn.MouseButton1Click:Connect(function()
		Core.UseAbility(ab.Id)
	end)
	slots[ab.Id] = { Button = btn, Cd = cd }
end

--------------------------------------------------
-- MAIN LOOP
--------------------------------------------------
RunService.RenderStepped:Connect(function(dt)
	local char = LP.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not hum or not root then
		return
	end

	local enraged = L.State == "Enraged"
	local moving = hum.MoveDirection.Magnitude > 0.1
	local cap = L.StaminaCap or def.MaxStamina
	exhausted = math.max(exhausted - dt, 0)

	local sprinting = sprintHeld and moving and stamina > 0 and exhausted <= 0 and Core.CanSprint()

	local base = enraged and def.EnragedSpeed or (sprinting and def.SprintSpeed or def.Speed)
	local target = base * Core.GetSpeedMultiplier()
	currentSpeed += (target - currentSpeed) * math.clamp(dt * 7, 0, 1)
	hum.WalkSpeed = currentSpeed

	if sprinting then
		stamina = math.max(stamina - def.StaminaLoss * dt, 0)
		if stamina <= 0 then
			exhausted = 1.5
		end
	else
		stamina = math.min(stamina + def.StaminaGain * dt, cap)
	end
	stamina = math.min(stamina, cap)

	local prefix = enraged and "Enraged" or ""
	if not moving then
		setLoco(prefix .. "Idle")
	elseif enraged or sprinting then
		setLoco(prefix .. "Run")
	else
		setLoco(prefix .. "Walk")
	end

	-- footsteps (local only; other players hear the terror radius theme instead)
	if moving and def.Sounds.Footsteps then
		stepTimer -= dt
		if stepTimer <= 0 then
			stepTimer = (enraged or sprinting) and 0.33 or 0.5
			local list = def.Sounds.Footsteps
			Core.PlaySound(list[math.random(#list)], root, 0.4, false)
		end
	end

	-- HUD
	updateBars(hum, dt)
	for id, s in pairs(slots) do
		local left = Core.CooldownLeft(id)
		s.Cd.Text = left > 0 and string.format("%.1f", left) or ""
		s.Button.ImageColor3 = left > 0 and Color3.fromRGB(90, 90, 90) or Color3.new(1, 1, 1)
	end
end)
		s.Cd.Text = left > 0 and string.format("%.1f", left) or ""
		s.Button.ImageColor3 = left > 0 and Color3.fromRGB(90, 90, 90) or Color3.new(1, 1, 1)
	end
end)
