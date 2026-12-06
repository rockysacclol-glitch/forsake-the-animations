--// slasher.lua  -  Slasher moveset registered into the Core.
-- Intro/Victory (outro) animations+sounds and the Chase terror theme are removed.
-- Values/asset ids come from your syn_is_save_instance dump.

local Core = getgenv().ForsakenCore
assert(Core, "run core.lua first")

local Debris = game:GetService("Debris")
local special = workspace:GetAttribute("JasonSpecialDay") -- Friday 13th numbers, read once at load
local function S(a, b)
	if special then
		return a
	end
	return b
end

local ACTION = Enum.AnimationPriority.Action

local def = {
	Name = "Slasher",
	Role = "Killer",
	RenderImage = S("rbxassetid://76124973495134", "rbxassetid://86157931388382"),
	Health = S(3000, 1250),
	Speed = S(10, 9),
	SprintSpeed = S(30, 28),
	StaminaLoss = 9.5,
	StaminaGain = 21,
	MaxStamina = S(40, 110),

	EnragedSpeed = S(26, 19),
	EnragedTime = S(8, 14),
	EnragedStartup = 0.223,
	EnragedAuraLingerTime = S(10, 2),
	EnragedStaminaCap = S(15, 70),
	EnragedStaminaCapLerpTime = 6.5,

	Animations = {
		Idle = "rbxassetid://96402937824003",
		Walk = "rbxassetid://77119109135289",
		Run = "rbxassetid://120269000031109",
		EnragedStart = "rbxassetid://137635534247670",
		EnragedIdle = "rbxassetid://85731505357291",
		EnragedWalk = "rbxassetid://82097882547093",
		EnragedRun = "rbxassetid://120269000031109",
		-- kept from the dump but NOT wired up yet (needs victim/killer rig sync):
		Execution = { KillerRig = "rbxassetid://96405601224117", PlayerRig = "rbxassetid://88377134125249" },
		Stunned = {
			Start = "rbxassetid://116384949315155",
			Loop = "rbxassetid://130153763530267",
			End = "rbxassetid://76229749778315",
		},
	},

	Sounds = {
		Footsteps = { "rbxassetid://103244146921081", "rbxassetid://98852761114513" },
		-- [6] chase theme removed on purpose
		TerrorRadiusThemes = {
			[45] = { ID = "rbxassetid://80071618988016", BPM = 72 },
			[30] = { ID = "rbxassetid://112427102389284", BPM = 72 },
			[15] = { ID = "rbxassetid://75165180047747", BPM = 72 },
		},
		Execution = "rbxassetid://80903632607907",
		Stunned = "rbxassetid://136281175461752",
		Swing = "rbxassetid://112809109188560",
		Hit = "rbxassetid://84851804266412",
		EnragedStart = "rbxassetid://112390922764994",
		GashingWoundSwing = "rbxassetid://115974479939799",
		GashingWoundMiss = "rbxassetid://84353899757208",
		GashingWoundHit = "rbxassetid://82938021269005",
	},
}

local A, Snd = def.Animations, def.Sounds

def.Abilities = {
	{
		Id = "Slash", Icon = "rbxassetid://97183429269286", Name = "Slash", Key = Enum.UserInputType.MouseButton1, KeyLabel = "M1",
		Cooldown = S(3.5, 1.9), Damage = S(40, 20), Windup = 0.2, Linger = 0.25,
		Range = 7.5, Width = 5, -- Range from the dump; Width is my guess
		Animation = "rbxassetid://87102411502888", -- same id is used for Slash and EnragedSlash
		Sound = Snd.Swing, HitSound = Snd.Hit,
		Statuses = { { Name = "Bleeding", Level = 1, Time = 5 } },
		Variants = {
			Enraged = {
				Cooldown = S(1.5, 0.8), Damage = S(50, 25),
				Lunge = { Speed = S(85, 65), Time = 0.15 },
			},
		},
	},
	{
		Id = "Behead", Icon = "rbxassetid://115283980500353", Name = "Behead", Key = Enum.KeyCode.Q,
		Cooldown = S(24, 18), Damage = S(50, 20), Windup = 0.45, Linger = 0.15,
		Range = 7, Width = 5,
		Animation = "rbxassetid://99807527585716",
		Sound = Snd.Swing, HitSound = Snd.Hit,
		Lunge = { Mult = S(1.7, 1.3), Time = 0.25 },
		Statuses = { { Name = "Helpless", Level = 1, Time = 8 } },
		SelfStatuses = { { Name = "Slowness", Level = 1, Time = 2, UnlessKilled = true } },
		Variants = {
			Enraged = {
				Cooldown = S(18, 12), Damage = S(75, 35),
				Lunge = { Mult = S(2.2, 2), Time = 0.25 },
			},
		},
	},
	{
		Id = "GashingWound", Icon = "rbxassetid://96900331272883", Name = "Gashing Wound", Key = Enum.KeyCode.E,
		Cooldown = S(60, 32), Damage = S(150, 50),
		Range = 7, Width = 5,
		Animation = A.GashingWound and A.GashingWound.KillerRig or "rbxassetid://73516297160050",
		Sound = Snd.GashingWoundSwing, HitSound = Snd.GashingWoundHit,
		Lunge = { Speed = 30, Time = 0.12 },
		-- time since animation start -> hit (total of all divisors = 1)
		Hits = {
			[0.333] = { DamageDivisor = 5, Time = 0.15, DoLunge = true },
			[0.75] = { DamageDivisor = 5, Time = 0.15, DoLunge = true },
			[1.533] = { DamageDivisor = 5, Time = 0.15, DoLunge = true },
			[1.966] = { DamageDivisor = 10, Time = 0.15, DoLunge = true },
			[2.333] = { DamageDivisor = 10, Time = 0.15 },
			[2.983] = { DamageDivisor = 5, Time = 0.15, DoLunge = true },
		},
		Recovery = 0.3,
		Variants = { Enraged = { Cooldown = S(50, 24), Damage = S(250, 70) } },
	},
	{
		Id = "RagingPace", Icon = "rbxassetid://86530225037587", Name = "Raging Pace", Key = Enum.KeyCode.R,
		Cooldown = S(55, 30), AllowWhileBusy = false,
		Use = function(ab, ctx)
			local L = Core.Local
			local root = ctx.Root
			L.Busy, L.NoSprint, L.Invincible = true, true, true
			Core.PlayAnimation(A.EnragedStart, { Priority = ACTION, Looped = false }, 0.05)
			Core.PlaySound(Snd.EnragedStart, root, 1, true)
			task.wait(def.EnragedStartup)
			L.State = "Enraged"
			L.Busy = false

			-- reveal the nearest survivor for 16s
			local best, bd
			for _, t in ipairs(Core.GetTargets({ Targets = "Opposite" })) do
				local d = (t.Root.Position - root.Position).Magnitude
				if not bd or d < bd then
					best, bd = t, d
				end
			end
			if best and best.Root.Parent then
				local h = Instance.new("Highlight")
				h.FillColor = Color3.fromRGB(255, 40, 40)
				h.FillTransparency = 0.5
				h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
				h.Adornee = best.Root.Parent
				h.Parent = best.Root.Parent
				Debris:AddItem(h, 16)
			end

			-- stamina cap slowly drops to EnragedStaminaCap
			local t0 = os.clock()
			local conn
			conn = game:GetService("RunService").Heartbeat:Connect(function()
				if L.State ~= "Enraged" then
					conn:Disconnect()
					return
				end
				local a = math.clamp((os.clock() - t0) / def.EnragedStaminaCapLerpTime, 0, 1)
				L.StaminaCap = def.MaxStamina + (def.EnragedStaminaCap - def.MaxStamina) * a
			end)

			task.wait(def.EnragedTime)
			L.State, L.NoSprint, L.StaminaCap = nil, false, nil
			L.Invincible = false
		end,
	},
}

-- the Slasher can be hit by survivor punches and anything else Core says is "Opposite";
-- add per-character rules here, e.g. def.OnHit = function(info) return info.Ability ~= "SomeAbility" end

Core.RegisterCharacter(def)
return def
