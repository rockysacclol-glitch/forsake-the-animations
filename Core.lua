--// core.lua  -  the ONE connection point.
-- Everything (killers, survivors, abilities, statuses, networking) plugs into getgenv().ForsakenCore.
-- Run this first, then character modules (slasher.lua, ...), then killer.lua OR survivor.lua.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local Debris = game:GetService("Debris")
local SoundService = game:GetService("SoundService")
local LP = Players.LocalPlayer
local env = getgenv()

if env.ForsakenCore and env.ForsakenCore.Destroy then
	pcall(env.ForsakenCore.Destroy)
end

local Core = { Conns = {}, Characters = {}, Peers = {}, StatusTypes = {}, LocalCasts = {}, Cleanup = {} }
env.ForsakenCore = Core

--------------------------------------------------
-- CONFIG (override with getgenv().ForsakenConfig = {...} BEFORE running core.lua)
--------------------------------------------------
Core.Config = {
	Server = "https://ntfy.sh", -- use your own self-hosted ntfy for real combat (see README)
	Topic = "CHANGE-ME-forsaken-secret", -- anyone who knows this can read/spoof messages
	FlushInterval = 0.25,
	HelloInterval = 10,
	PeerTimeout = 30,
	HitSlack = 8, -- extra studs the victim tolerates on top of the ability range
	KillOnDeath = true, -- Humanoid:ChangeState(Dead) when virtual health reaches 0
	LungeBase = 18, -- studs/sec per "Lunge.Mult"
	AllowFriendlyFire = false,
	Debug = false,
}
for k, v in pairs(env.ForsakenConfig or {}) do
	Core.Config[k] = v
end
local Cfg = Core.Config

local function log(...)
	if Cfg.Debug then
		print("[ForsakenCore]", ...)
	end
end

local function connect(signal, fn)
	local c = signal:Connect(fn)
	table.insert(Core.Conns, c)
	return c
end

--------------------------------------------------
-- EVENT BUS
--------------------------------------------------
local handlers = {}

function Core.On(name, fn)
	handlers[name] = handlers[name] or {}
	table.insert(handlers[name], fn)
	return {
		Disconnect = function()
			local list = handlers[name]
			if list then
				local i = table.find(list, fn)
				if i then
					table.remove(list, i)
				end
			end
		end,
	}
end

function Core.Emit(name, ...)
	local list = handlers[name]
	if not list then
		return
	end
	for _, fn in ipairs(table.clone(list)) do
		task.spawn(fn, ...)
	end
end

--------------------------------------------------
-- LOCAL STATE (virtual health / statuses live here)
--------------------------------------------------
local L = {
	UserId = LP.UserId,
	Role = nil,
	Def = nil,
	Health = 100,
	MaxHealth = 100,
	Dead = false,
	Busy = false,
	Invincible = false,
	NoSprint = false,
	State = nil, -- e.g. "Enraged"; abilities can define Variants[State]
	StaminaCap = nil,
	Statuses = {},
	Cooldowns = {},
	CooldownLen = {},
}
Core.Local = L

local function myRoot()
	local ch = LP.Character
	return ch and ch:FindFirstChild("HumanoidRootPart")
end

local function resetLocal()
	L.Health = L.MaxHealth
	L.Dead = false
	L.Busy = false
	L.Invincible = false
	L.NoSprint = false
	L.State = nil
	L.StaminaCap = nil
	L.Statuses = {}
	L.Cooldowns = {}
	Core.Emit("healthChanged", L.Health, L.MaxHealth, 0)
	Core.Emit("respawn")
end

--------------------------------------------------
-- REGISTRY
--------------------------------------------------
function Core.RegisterCharacter(def)
	assert(def.Name and def.Role, "RegisterCharacter needs Name and Role ('Killer' / 'Survivor' / anything you like)")
	def.Abilities = def.Abilities or {}
	def.AbilityMap = {}
	for _, ab in ipairs(def.Abilities) do
		assert(ab.Id, "every ability needs an Id")
		def.AbilityMap[ab.Id] = ab
	end
	Core.Characters[def.Name] = def
	return def
end

function Core.SetCharacter(name)
	local def = Core.Characters[name]
	assert(def, "unknown character: " .. tostring(name))
	L.Def = def
	L.Role = def.Role
	L.MaxHealth = def.Health or 100
	resetLocal()
	Core.Hello()
	Core.Emit("characterSet", def)
	return def
end

function Core.Resolve(ab, key)
	local v = L.State and ab.Variants and ab.Variants[L.State]
	if v and v[key] ~= nil then
		return v[key]
	end
	return ab[key]
end

--------------------------------------------------
-- STATUSES (add your own: Core.StatusTypes.Name = {...})
--------------------------------------------------
Core.StatusTypes.Bleeding = {
	Interval = 1,
	OnTick = function(level)
		Core.Damage(2 * level, nil, "Bleeding")
	end,
}
Core.StatusTypes.Helpless = { BlockSprint = true, BlockAbilities = true }
Core.StatusTypes.Slowness = {
	SpeedMult = function(level)
		return math.max(1 - 0.25 * level, 0.3)
	end,
}

function Core.AddStatus(name, level, duration)
	if not Core.StatusTypes[name] then
		return
	end
	level = level or 1
	duration = math.clamp(duration or 1, 0, 30)
	local now = os.clock()
	local cur = L.Statuses[name]
	if not cur or level > cur.Level then
		L.Statuses[name] = { Level = level, Expires = now + duration, Acc = 0 }
	else
		cur.Expires = math.max(cur.Expires, now + duration)
	end
	Core.Emit("statusAdded", name, level)
end

function Core.HasStatus(name)
	return L.Statuses[name] ~= nil
end

function Core.GetSpeedMultiplier()
	local m = 1
	for name, s in pairs(L.Statuses) do
		local t = Core.StatusTypes[name]
		if t and t.SpeedMult then
			m *= t.SpeedMult(s.Level)
		end
	end
	return m
end

local function anyStatus(flag)
	for name in pairs(L.Statuses) do
		local t = Core.StatusTypes[name]
		if t and t[flag] then
			return true
		end
	end
	return false
end

function Core.CanSprint()
	return not L.NoSprint and not anyStatus("BlockSprint")
end

function Core.CanUseAbilities()
	return not anyStatus("BlockAbilities")
end

--------------------------------------------------
-- DAMAGE / HEAL
--------------------------------------------------
function Core.Damage(amount, sourceId, abilityId)
	if L.Invincible or L.Dead or amount <= 0 then
		return false
	end
	L.Health = math.max(L.Health - amount, 0)
	Core.Emit("healthChanged", L.Health, L.MaxHealth, -amount)
	if L.Health <= 0 then
		L.Dead = true
		Core.Emit("died", sourceId, abilityId)
		return true
	end
	return false
end

function Core.Heal(amount)
	if L.Dead then
		return
	end
	L.Health = math.min(L.Health + amount, L.MaxHealth)
	Core.Emit("healthChanged", L.Health, L.MaxHealth, amount)
end

Core.On("died", function()
	if Cfg.KillOnDeath then
		local ch = LP.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if hum then
			hum:ChangeState(Enum.HumanoidStateType.Dead)
		end
	end
end)

--------------------------------------------------
-- ANIMATION / SOUND HELPERS
--------------------------------------------------
local trackCache = setmetatable({}, { __mode = "k" })

function Core.GetTrack(id, props)
	local ch = LP.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if not hum or not id then
		return nil
	end
	if type(id) == "number" then
		id = "rbxassetid://" .. id
	end
	local cache = trackCache[ch]
	if not cache then
		cache = {}
		trackCache[ch] = cache
	end
	local track = cache[id]
	if not track then
		local animator = hum:FindFirstChildOfClass("Animator") or Instance.new("Animator", hum)
		local a = Instance.new("Animation")
		a.AnimationId = id
		local ok, t = pcall(animator.LoadAnimation, animator, a)
		if not ok then
			return nil
		end
		track = t
		cache[id] = t
	end
	if props then
		for k, v in pairs(props) do
			track[k] = v
		end
	end
	return track
end

function Core.PlayAnimation(id, props, fade)
	local t = Core.GetTrack(id, props)
	if t then
		t:Play(fade or 0.1)
	end
	return t
end

function Core.PlaySound(id, parent, volume, broadcast)
	if not id then
		return
	end
	parent = parent or myRoot()
	if not parent then
		return
	end
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume or 1
	s.RollOffMaxDistance = 120
	s.Parent = parent
	s:Play()
	Debris:AddItem(s, 6)
	if broadcast then
		Core.Send("sfx", { id = id, v = volume })
	end
end

function Core.Lunge(root, speed, dur)
	local look = root.CFrame.LookVector
	look = Vector3.new(look.X, 0, look.Z)
	if look.Magnitude < 0.01 then
		return
	end
	look = look.Unit
	local t0 = os.clock()
	local c
	c = RunService.Heartbeat:Connect(function()
		if os.clock() - t0 >= dur or not root.Parent then
			c:Disconnect()
			return
		end
		root.AssemblyLinearVelocity = Vector3.new(look.X * speed, root.AssemblyLinearVelocity.Y, look.Z * speed)
	end)
end

--------------------------------------------------
-- NETWORK (ntfy): publish = POST, subscribe = WebSocket (poll fallback)
--------------------------------------------------
local Net = { Queue = {}, Seen = {}, LastId = nil, Backoff = 0, Alive = true, Polling = false }
Core.Net = Net

local request = (syn and syn.request) or (http and http.request) or http_request or request
local topic = (Cfg.Topic .. "-" .. (game.JobId ~= "" and game.JobId or "local")):gsub("[^%w%-_]", "")
local base = (Cfg.Server:gsub("/+$", ""))
local pubUrl = base .. "/" .. topic

local function dispatch(payload)
	if type(payload) ~= "table" or type(payload.m) ~= "table" then
		return
	end
	local from = payload.f
	if from == LP.UserId or not Players:GetPlayerByUserId(from) then
		return
	end
	for _, m in ipairs(payload.m) do
		if type(m) == "table" and type(m.t) == "string" then
			Core.Emit("net:" .. m.t, type(m.d) == "table" and m.d or {}, from)
		end
	end
end

local function onRaw(raw)
	local ok, ev = pcall(HttpService.JSONDecode, HttpService, raw)
	if not ok or type(ev) ~= "table" or ev.event ~= "message" then
		return
	end
	if ev.id then
		if Net.Seen[ev.id] then
			return
		end
		Net.Seen[ev.id] = true
		Net.LastId = ev.id
	end
	local ok2, payload = pcall(HttpService.JSONDecode, HttpService, ev.message or "")
	if ok2 then
		dispatch(payload)
	end
end

function Core.Send(t, d)
	if #Net.Queue > 60 then
		table.remove(Net.Queue, 1)
	end
	table.insert(Net.Queue, { t = t, d = d or {}, ts = os.clock() })
end

local function flush()
	if #Net.Queue == 0 or not request or os.clock() < Net.Backoff then
		return
	end
	local batch, size = {}, 0
	while #Net.Queue > 0 do
		local m = Net.Queue[1]
		local enc = HttpService:JSONEncode(m)
		if size + #enc > 3000 and #batch > 0 then
			break
		end
		table.remove(Net.Queue, 1)
		if os.clock() - m.ts < 4 then -- drop stale events
			table.insert(batch, { t = m.t, d = m.d })
			size += #enc
		end
	end
	if #batch == 0 then
		return
	end
	local body = HttpService:JSONEncode({ f = LP.UserId, m = batch })
	task.spawn(function()
		local ok, res = pcall(request, {
			Url = pubUrl,
			Method = "POST",
			Body = body,
			Headers = { ["Content-Type"] = "text/plain" },
		})
		if not ok or not res or res.StatusCode == 429 then
			Net.Backoff = os.clock() + 5
			log("publish failed / rate limited", ok and res and res.StatusCode or "error")
		end
	end)
end

local startSub
local function pollLoop()
	if Net.Polling then
		return
	end
	Net.Polling = true
	while Net.Alive and not Net.Socket do
		local url = pubUrl .. "/json?poll=1&since=" .. (Net.LastId or "3s")
		local ok, res = pcall(request, { Url = url, Method = "GET" })
		if ok and res and res.StatusCode == 200 and res.Body then
			for line in res.Body:gmatch("[^\n]+") do
				onRaw(line)
			end
		end
		task.wait(1)
	end
	Net.Polling = false
end

startSub = function()
	if not Net.Alive then
		return
	end
	local WS = WebSocket and WebSocket.connect
	if WS then
		local wsUrl = (base:gsub("^http", "ws")) .. "/" .. topic .. "/ws"
		local ok, sock = pcall(WS, wsUrl)
		if ok and sock then
			Net.Socket = sock
			sock.OnMessage:Connect(onRaw)
			sock.OnClose:Connect(function()
				Net.Socket = nil
				if Net.Alive then
					task.delay(3, startSub)
				end
			end)
			return
		end
	end
	task.spawn(pollLoop)
end

function Core.Hello()
	if L.Def then
		Core.Send("hello", { r = L.Role, n = L.Def.Name })
	end
end

if not request then
	warn("[ForsakenCore] your executor has no request/http_request function - multiplayer is disabled")
end
startSub()

task.spawn(function()
	local sinceHello = 0
	while Net.Alive do
		task.wait(Cfg.FlushInterval)
		sinceHello += Cfg.FlushInterval
		if sinceHello >= Cfg.HelloInterval then
			sinceHello = 0
			Core.Hello()
		end
		flush()
	end
end)

--------------------------------------------------
-- PEERS (other script users)
--------------------------------------------------
Core.On("net:hello", function(d, from)
	local plr = Players:GetPlayerByUserId(from)
	if not plr then
		return
	end
	local isNew = Core.Peers[from] == nil
	Core.Peers[from] = { UserId = from, Player = plr, Role = d.r, Char = d.n, Seen = os.clock() }
	if isNew then
		Core.Hello()
		Core.Emit("peerAdded", Core.Peers[from])
	end
end)

connect(Players.PlayerRemoving, function(plr)
	Core.Peers[plr.UserId] = nil
end)

function Core.GetPeers(role)
	local out = {}
	for _, p in pairs(Core.Peers) do
		if not role or p.Role == role then
			table.insert(out, p)
		end
	end
	return out
end

function Core.GetTargets(ab)
	local tg = ab.Targets or "Opposite"
	local out = {}
	for uid, p in pairs(Core.Peers) do
		local ok = tg == "Any" or (tg == "Opposite" and p.Role ~= L.Role) or (tg == "Same" and p.Role == L.Role)
		local ch = p.Player.Character
		local root = ch and ch:FindFirstChild("HumanoidRootPart")
		if ok and root then
			table.insert(out, { UserId = uid, Root = root })
		end
	end
	return out
end

--------------------------------------------------
-- RECEIVING: hits, results, sfx
--------------------------------------------------
local casts, lastCast = {}, {}

Core.On("net:hit", function(d, from)
	if d.to ~= LP.UserId or L.Dead or not L.Def then
		return
	end
	local peer = Core.Peers[from]
	if not peer then
		return
	end
	local tg = d.tg or "Opposite"
	if tg == "Opposite" and peer.Role == L.Role and not Cfg.AllowFriendlyFire then
		return
	end
	if tg == "Same" and peer.Role ~= L.Role then
		return
	end

	local mine = myRoot()
	local pch = peer.Player.Character
	local theirs = pch and pch:FindFirstChild("HumanoidRootPart")
	if not mine or not theirs then
		return
	end
	if (mine.Position - theirs.Position).Magnitude > (tonumber(d.rng) or 10) + Cfg.HitSlack then
		return
	end

	-- one cast may hit at most `mh` times; a new cast must respect the ability cooldown
	local key = from .. ":" .. tostring(d.cid)
	local c = casts[key]
	if not c then
		local ck = from .. ":" .. tostring(d.ab)
		local now = os.clock()
		if lastCast[ck] and now - lastCast[ck] < (tonumber(d.cd) or 0) * 0.5 then
			return
		end
		lastCast[ck] = now
		c = { n = 0 }
		casts[key] = c
		task.delay(10, function()
			casts[key] = nil
		end)
	end
	c.n += 1
	if c.n > (tonumber(d.mh) or 1) then
		return
	end

	local statuses = {}
	if type(d.st) == "table" then
		for _, s in ipairs(d.st) do
			if type(s) == "table" and Core.StatusTypes[s.n] then
				table.insert(statuses, { n = s.n, l = tonumber(s.l) or 1, t = tonumber(s.t) or 1 })
			end
		end
	end
	local info = {
		From = from,
		Peer = peer,
		Ability = d.ab,
		Damage = math.clamp(tonumber(d.dmg) or 0, 0, 1000),
		Statuses = statuses,
	}
	-- each character can veto / edit what is allowed to hit it
	if L.Def.OnHit and L.Def.OnHit(info) == false then
		return
	end
	if L.Invincible then
		Core.Send("hitresult", { to = from, cid = d.cid, blocked = true })
		return
	end

	Core.Emit("hitTaken", info)
	local killed = Core.Damage(info.Damage, from, d.ab)
	for _, s in ipairs(info.Statuses) do
		Core.AddStatus(s.n, s.l, s.t)
	end
	Core.Send("hitresult", { to = from, cid = d.cid, killed = killed })
end)

Core.On("net:hitresult", function(d)
	if d.to ~= LP.UserId then
		return
	end
	local cast = Core.LocalCasts[d.cid]
	if cast and d.killed then
		cast.killed = true
	end
end)

Core.On("net:sfx", function(d, from)
	local peer = Core.Peers[from]
	local ch = peer and peer.Player.Character
	local root = ch and ch:FindFirstChild("HumanoidRootPart")
	local mine = myRoot()
	if root and mine and (root.Position - mine.Position).Magnitude < 150 and type(d.id) == "string" then
		Core.PlaySound(d.id, root, tonumber(d.v) or 1, false)
	end
end)

--------------------------------------------------
-- ABILITIES
--------------------------------------------------
local function sortedHits(hits)
	if not hits then
		return nil
	end
	local list = {}
	for t, h in pairs(hits) do
		table.insert(list, { At = t, H = h })
	end
	table.sort(list, function(a, b)
		return a.At < b.At
	end)
	return list
end

local function inBox(root, target, range, width)
	local rel = root.CFrame:PointToObjectSpace(target.Position)
	return math.abs(rel.X) <= width / 2 + 1.5 and math.abs(rel.Y) <= 6 and rel.Z <= 1.5 and rel.Z >= -range
end

-- Generic melee: animation -> windup -> (lunge) -> hitbox sweep -> hit packets.
-- Ability fields: Animation, Sound, HitSound, Windup, Linger, Damage, Range, Width, Cooldown,
-- Statuses={{Name,Level,Time}}, SelfStatuses={{Name,Level,Time,UnlessKilled}}, Lunge={Speed|Mult,Time},
-- Hits={[time]={DamageDivisor,Time,DoLunge}}, Pierce(default true), Targets, Variants={State={...}}
function Core.Melee(ab, ctx)
	local function R(k)
		return Core.Resolve(ab, k)
	end
	local root = ctx.Root
	local cid = ctx.Cast
	local cd = R("Cooldown") or 1
	local range, width = R("Range") or 7, R("Width") or 5
	local hitsList = sortedHits(R("Hits"))
	local lunge = R("Lunge")
	local pierce = R("Pierce") ~= false
	local statuses = {}
	for _, s in ipairs(R("Statuses") or {}) do
		table.insert(statuses, { n = s.Name, l = s.Level or 1, t = s.Time or 1 })
	end
	local cast = { killed = false }
	Core.LocalCasts[cid] = cast
	task.delay(15, function()
		Core.LocalCasts[cid] = nil
	end)

	L.Busy = true
	if R("Animation") then
		Core.PlayAnimation(R("Animation"), { Priority = Enum.AnimationPriority.Action, Looped = false }, 0.05)
	end
	if R("Sound") then
		Core.PlaySound(R("Sound"), root, 1, ab.Broadcast ~= false)
	end

	local function sendHit(t, dmg)
		Core.Send("hit", {
			to = t.UserId, ab = ab.Id, cid = cid, dmg = dmg, rng = range, cd = cd,
			mh = hitsList and #hitsList or 1, tg = ab.Targets, st = statuses,
		})
		Core.PlaySound(R("HitSound"), t.Root, 1, false)
		Core.Emit("hitDealt", t, dmg, ab)
	end

	local function sweep(dur, dmg)
		local done = {}
		local t0 = os.clock()
		repeat
			for _, t in ipairs(Core.GetTargets(ab)) do
				if not done[t.UserId] and inBox(root, t.Root, range, width) then
					done[t.UserId] = true
					sendHit(t, dmg)
					if not pierce then
						return
					end
				end
			end
			RunService.Heartbeat:Wait()
		until os.clock() - t0 >= dur
	end

	local function doLunge(defaultTime)
		if lunge then
			local speed = lunge.Speed or ((lunge.Mult or 1) * Cfg.LungeBase)
			Core.Lunge(root, speed, lunge.Time or defaultTime)
		end
	end

	if hitsList then
		local total, start = R("Damage") or 0, os.clock()
		for _, e in ipairs(hitsList) do
			local w = e.At - (os.clock() - start)
			if w > 0 then
				task.wait(w)
			end
			if L.Dead then
				break
			end
			if e.H.DoLunge then
				doLunge(0.12)
			end
			sweep(e.H.Time or 0.15, total / (e.H.DamageDivisor or 1))
		end
	else
		task.wait(R("Windup") or 0)
		if not L.Dead then
			doLunge(0.25)
			sweep(R("Linger") or 0.2, R("Damage") or 0)
		end
	end

	task.wait(0.2) -- give victims a moment to report a kill
	for _, s in ipairs(R("SelfStatuses") or {}) do
		if not (s.UnlessKilled and cast.killed) then
			Core.AddStatus(s.Name, s.Level or 1, s.Time or 1)
		end
	end
	task.wait(R("Recovery") or 0)
	L.Busy = false
end

function Core.UseAbility(id)
	local def = L.Def
	if not def or L.Dead then
		return false
	end
	local ab = def.AbilityMap[id]
	if not ab then
		return false
	end
	if L.Busy and not ab.AllowWhileBusy then
		return false
	end
	if not Core.CanUseAbilities() and not ab.IgnoreStatus then
		return false
	end
	local now = os.clock()
	if (L.Cooldowns[id] or 0) > now then
		return false
	end
	local ch = LP.Character
	local root = ch and ch:FindFirstChild("HumanoidRootPart")
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if not root or not hum then
		return false
	end
	local cd = Core.Resolve(ab, "Cooldown") or 1
	L.Cooldowns[id] = now + cd
	L.CooldownLen[id] = cd
	Core.Emit("abilityUsed", ab, cd)
	local ctx = {
		Core = Core, Character = ch, Root = root, Humanoid = hum, Def = def, Ability = ab,
		Cast = HttpService:GenerateGUID(false):sub(1, 8),
	}
	task.spawn(function()
		local ok, err = pcall(ab.Use or Core.Melee, ab, ctx)
		if not ok then
			warn("[ForsakenCore] ability " .. id .. " errored: " .. tostring(err))
			L.Busy = false
		end
	end)
	return true
end

function Core.CooldownLeft(id)
	return math.max((L.Cooldowns[id] or 0) - os.clock(), 0), L.CooldownLen[id] or 1
end

--------------------------------------------------
-- TERROR RADIUS (survivor side; chase themes are skipped)
--------------------------------------------------
function Core.EnableTerrorRadius()
	local sounds = {}
	local c = RunService.Heartbeat:Connect(function(dt)
		local mine = myRoot()
		local bestDef, dist
		if mine then
			for _, p in pairs(Core.GetPeers("Killer")) do
				local d = Core.Characters[p.Char]
				local ch = p.Player.Character
				local r = ch and ch:FindFirstChild("HumanoidRootPart")
				if d and r then
					local m = (r.Position - mine.Position).Magnitude
					if not dist or m < dist then
						dist, bestDef = m, d
					end
				end
			end
		end
		local chosen, chosenR
		local themes = bestDef and bestDef.Sounds and bestDef.Sounds.TerrorRadiusThemes
		if themes then
			for radius, theme in pairs(themes) do
				if not theme.Chase and dist <= radius and (not chosenR or radius < chosenR) then
					chosen, chosenR = theme, radius
				end
			end
		end
		if chosen and not sounds[chosen.ID] then
			local s = Instance.new("Sound")
			s.SoundId = chosen.ID
			s.Looped = true
			s.Volume = 0
			s.Parent = SoundService
			s:Play()
			sounds[chosen.ID] = s
		end
		for id, s in pairs(sounds) do
			local target = (chosen and chosen.ID == id) and 0.6 or 0
			s.Volume += (target - s.Volume) * math.min(dt * 3, 1)
		end
	end)
	table.insert(Core.Conns, c)
	table.insert(Core.Cleanup, function()
		for _, s in pairs(sounds) do
			s:Destroy()
		end
	end)
end

--------------------------------------------------
-- MAIN HEARTBEAT: status ticking + peer expiry
--------------------------------------------------
connect(RunService.Heartbeat, function(dt)
	local now = os.clock()
	for name, s in pairs(L.Statuses) do
		if now >= s.Expires then
			L.Statuses[name] = nil
			Core.Emit("statusRemoved", name)
		else
			local t = Core.StatusTypes[name]
			if t and t.Interval and t.OnTick then
				s.Acc += dt
				if s.Acc >= t.Interval then
					s.Acc -= t.Interval
					t.OnTick(s.Level)
				end
			end
		end
	end
	for uid, p in pairs(Core.Peers) do
		if now - p.Seen > Cfg.PeerTimeout then
			Core.Peers[uid] = nil
		end
	end
end)

connect(LP.CharacterAdded, function()
	if L.Def then
		resetLocal()
	end
end)

function Core.Destroy()
	Net.Alive = false
	for _, c in ipairs(Core.Conns) do
		pcall(function()
			c:Disconnect()
		end)
	end
	for _, fn in ipairs(Core.Cleanup) do
		pcall(fn)
	end
	if Net.Socket then
		pcall(function()
			Net.Socket:Close()
		end)
	end
end

log("core loaded, topic:", topic)
return Core
