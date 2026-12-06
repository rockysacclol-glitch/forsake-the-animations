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
gui.Parent = guiParent
table.insert(Core.Cleanup, function()
	gui:Destroy()
end)

local function bar(y, color)
	local bg = Instance.new("Frame")
	bg.Size = UDim2.fromOffset(260, 10)
	bg.Position = UDim2.new(0, 20, 1, y)
	bg.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
	bg.BorderSizePixel = 0
	bg.Active = false
	bg.Parent = gui
	local f = Instance.new("Frame")
	f.Size = UDim2.fromScale(1, 1)
	f.BackgroundColor3 = color
	f.BorderSizePixel = 0
	f.Active = false
	f.Parent = bg
	return f
end

local hpBar = bar(-60, Color3.fromRGB(190, 60, 60))
local stBar = bar(-44, Color3.fromRGB(170, 170, 170))
-- ability bar (rebuilt from Frame_AbilityContainer: horizontal list of icon buttons)
local container = Instance.new("Frame")
container.Name = "AbilityContainer"
container.AnchorPoint = Vector2.new(0.5, 1)
container.Position = UDim2.new(0.5, 0, 1, -20)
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
	hpBar.Size = UDim2.fromScale(math.clamp(L.Health / L.MaxHealth, 0, 1), 1)
	stBar.Size = UDim2.fromScale(math.clamp(stamina / def.MaxStamina, 0, 1), 1)
	for id, s in pairs(slots) do
		local left = Core.CooldownLeft(id)
		s.Cd.Text = left > 0 and string.format("%.1f", left) or ""
		s.Button.ImageColor3 = left > 0 and Color3.fromRGB(90, 90, 90) or Color3.new(1, 1, 1)
	end
end)
