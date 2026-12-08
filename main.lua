--[[
  BLOX FRUITS :: OMNI v2.0.0
  all-in-one: auto-farm / loot / quest / esp / spy
  executors: Delta, Fluxus, Hydrogen, Wave, Synapse
  usage: execute. tweak via getgenv().BF
]]

local VERSION = "2.0.0"

local Players    = game:GetService("Players")
local Replicated = game:GetService("ReplicatedStorage")
local Workspace  = game:GetService("Workspace")
local Http       = game:GetService("HttpService")
local Teleport   = game:GetService("TeleportService")
local LP         = Players.LocalPlayer

--=================== CONFIG ===================
local CONFIG_FILE = "bf_omni.json"
local CFG = {
  farm  = { enabled = true,  range = 300, swingDelay = 0.10, bring = false },
  loot  = { enabled = true,  range = 350, delay = 0.8 },
  quest = { enabled = false, name = "Bandit", level = 1 },
  esp   = { enabled = true,  names = true, health = true },
  misc  = { antiAfk = true, autoRejoin = false, spy = false, verbose = true },
  rem   = { attack = nil, quest = nil, chest = nil }, -- auto-bound below
}

local function persistLoad()
  if not (isfile and readfile) then return end
  pcall(function()
    if isfile(CONFIG_FILE) then
      local d = Http:JSONDecode(readfile(CONFIG_FILE))
      for k, v in pairs(d) do
        if k ~= "rem" and type(v) == "table" and type(CFG[k]) == "table" then
          for kk, vv in pairs(v) do CFG[k][kk] = vv end
        end
      end
    end
  end)
end
local function persistSave()
  if not writefile then return end
  local out = {}
  for k, v in pairs(CFG) do if k ~= "rem" then out[k] = v end end
  pcall(function() writefile(CONFIG_FILE, Http:JSONEncode(out)) end)
end
persistLoad()

--=================== LOG ===================
local Log = {}
local function stamp() return os.date("%H:%M:%S") end
function Log.info(fmt, ...)
  if CFG.misc.verbose then print(("[BF %s] "):format(stamp()) .. string.format(fmt, ...)) end
end
function Log.warn(fmt, ...)
  warn(("[BF %s] "):format(stamp()) .. string.format(fmt, ...))
end

--=================== UTIL ===================
local STATE = "IDLE"
local function char() return LP.Character or LP.CharacterAdded:Wait() end
local function root() local c = char(); return c and c:FindFirstChild("HumanoidRootPart") end
local function hum()  local c = char(); return c and c:FindFirstChildOfClass("Humanoid") end
local function alive() local h = hum(); return h and h.Health > 0 end
local function ping() 
  local ok, p = pcall(function() return LP:GetNetworkPing() end)
  return math.clamp((ok and p or 0.05) * 2, 0.05, 0.4)
end
local function tp(pos)
  local r = root()
  if r then r.CFrame = CFrame.new(pos + Vector3.new(0, 3.5, 0)) end
end
local function wrap(f) return (newcclosure or function(x) return x end)(f) end

--=================== REMOTE BINDER ===================
local Binder = {}
function Binder.scan()
  local out = {}
  for _, v in ipairs(Replicated:GetDescendants()) do
    if v:IsA("RemoteEvent") or v:IsA("RemoteFunction") then out[#out + 1] = v end
  end
  return out
end
local function findBy(...)
  local names = { ... }
  for _, r in ipairs(Binder.scan()) do
    for _, n in ipairs(names) do
      if r.Name:lower() == n then return r end
    end
  end
end
function Binder.bind()
  CFG.rem.attack = CFG.rem.attack or findBy("comme_", "swordremote", "combatre")
  CFG.rem.quest  = CFG.rem.quest  or findBy("commf_")
  CFG.rem.chest  = CFG.rem.chest  or findBy("chestremote", "openchest")
end

--=================== LIVE SPY ===================
local Spy = {}
function Spy.start()
  if not (hookmetamethod and getnamecallmethod) then
    Log.warn("spy unsupported on this executor"); return
  end
  local last = 0
  local function ser(v)
    local t = typeof(v)
    if t == "string" then return '"' .. v .. '"' end
    if t == "number" or t == "boolean" or t == "nil" then return tostring(v) end
    if t == "Instance" then return v:GetFullName() end
    return "<" .. t .. ">"
  end
  local old
  old = hookmetamethod(game, "__namecall", wrap(function(self, ...)
    local m = getnamecallmethod()
    if CFG.misc.spy and (m == "FireServer" or m == "InvokeServer") then
      local now = tick()
      if now - last > 0.25 then
        last = now
        local args, parts = { ... }, {}
        for i = 1, math.min(#args, 6) do parts[i] = ser(args[i]) end
        Log.info("SPY %s:%s(%s)", self:GetFullName(), m, table.concat(parts, ", "))
      end
    end
    return old(self, ...)
  end))
  Log.info("spy online — play ~20s and read the console for true remote signatures")
end

--=================== COMBAT ===================
local Combat, lastSwing, tracked = {}, 0, {}

local function isEnemy(m)
  if m == char() then return false end
  if Players:GetPlayerFromCharacter(m) then return false end
  local h = m:FindFirstChildOfClass("Humanoid")
  local r = m:FindFirstChild("HumanoidRootPart")
  return h and r and h.Health > 0, r
end

function Combat.nearest(maxRange)
  local r = root(); if not r then return end
  local best, bestD = nil, nil
  local function consider(m)
    if not m:IsA("Model") then return end
    local ok, mr = isEnemy(m)
    if not ok then return end
    local d = (mr.Position - r.Position).Magnitude
    if d <= maxRange and (not bestD or d < bestD) then best, bestD = m, d end
  end
  for _, m in ipairs(Workspace:GetChildren()) do
    if m:IsA("Model") then consider(m)
    elseif m:IsA("Folder") and (m.Name == "Enemies" or m.Name == "NPCs") then
      for _, c in ipairs(m:GetChildren()) do consider(c) end
    end
  end
  return best, bestD
end

function Combat.track(mob)
  if tracked[mob] then return end
  local h = mob:FindFirstChildOfClass("Humanoid")
  if not h then return end
  tracked[mob] = true
  h.Died:Connect(function()
    Stats.kills = Stats.kills + 1
    tracked[mob] = nil
  end)
end

function Combat.engage(mob)
  local r = root(); if not r then return end
  local mr = mob.HumanoidRootPart
  tp(mr.Position)
  if CFG.farm.bring then
    pcall(function() mr.CFrame = r.CFrame * CFrame.new(0, 0, -3) end)
  end
  if tick() - lastSwing < CFG.farm.swingDelay then return end
  lastSwing = tick()
  if CFG.rem.attack then
    pcall(function()
      if CFG.rem.attack:IsA("RemoteEvent") then
        CFG.rem.attack:FireServer(mob.Name)
      else
        CFG.rem.attack:InvokeServer(mob.Name)
      end
    end)
  end
  local tool = char():FindFirstChildOfClass("Tool")
  if tool then pcall(function() tool:Activate() end) end
  if mouse1click then pcall(mouse1click) end
end

--=================== LOOT ===================
local Loot = {}
function Loot.nearest(maxRange)
  local r = root(); if not r then return end
  local best, bestPart, bestD = nil, nil, nil
  for _, v in ipairs(Workspace:GetDescendants()) do
    if v:IsA("ProximityPrompt") and v.Enabled then
      local p, isChest = v.Parent, false
      for _ = 1, 3 do
        if not p then break end
        if p.Name:lower():find("chest") then isChest = true break end
        p = p.Parent
      end
      if isChest and v.Parent then
        local base
        if v.Parent:IsA("BasePart") then base = v.Parent
        else base = v.Parent:FindFirstChildWhichIsA("BasePart") end
        if base then
          local d = (base.Position - r.Position).Magnitude
          if d <= maxRange and (not bestD or d < bestD) then
            best, bestPart, bestD = v, base, d
          end
        end
      end
    end
  end
  return best, bestPart, bestD
end
function Loot.open(prompt)
  if fireproximityprompt then
    pcall(fireproximityprompt, prompt)
  else
    pcall(function()
      prompt:InputHoldBegin()
      task.wait((prompt.HoldDuration or 0) + 0.05)
      prompt:InputHoldEnd()
    end)
  end
end

--=================== QUEST ===================
local Quest, lastQuest = {}, 0
function Quest.try()
  if not CFG.rem.quest or tick() - lastQuest < 6 then return end
  lastQuest = tick()
  pcall(function()
    if CFG.rem.quest:IsA("RemoteEvent") then
      CFG.rem.quest:FireServer("StartQuest", CFG.quest.name, CFG.quest.level)
    else
      CFG.rem.quest:InvokeServer("StartQuest", CFG.quest.name, CFG.quest.level)
    end
  end)
end

--=================== ESP ===================
local ESP = { box = {}, name = {}, hp = {} }
local function espStep()
  if not (CFG.esp.enabled and Drawing) then return end
  local cam = Workspace.CurrentCamera
  local seen = {}
  for _, m in ipairs(Workspace:GetChildren()) do
    if m:IsA("Model") and m ~= char() then
      local h = m:FindFirstChildOfClass("Humanoid")
      local r = m:FindFirstChild("HumanoidRootPart")
      if h and r and h.Health > 0 and not Players:GetPlayerFromCharacter(m) then
        seen[m] = true
        local box = ESP.box[m]
        if not box then
          box = Drawing.new("Square")
          box.Thickness, box.Filled, box.Transparency = 1, false, 1
          box.Color = Color3.fromRGB(255, 70, 70)
          ESP.box[m] = box
        end
        local top = cam:WorldToViewportPoint(r.Position + Vector3.new(0, 3, 0))
        local bot = cam:WorldToViewportPoint(r.Position - Vector3.new(0, 3, 0))
        local on = top.Z > 0 and bot.Z > 0
        if on then
          local hgt = math.abs(bot.Y - top.Y)
          local wid = hgt * 0.62
          box.Size = Vector2.new(wid, hgt)
          box.Position = Vector2.new(top.X - wid / 2, top.Y)
          box.Visible = true
        else
          box.Visible = false
        end
        if CFG.esp.names then
          local lbl = ESP.name[m]
          if not lbl then
            lbl = Drawing.new("Text")
            lbl.Size, lbl.Center, lbl.Outline = 14, true, true
            lbl.Color = Color3.new(1, 1, 1)
            ESP.name[m] = lbl
          end
          if on then
            local d = math.floor((r.Position - cam.CFrame.Position).Magnitude)
            lbl.Text = ("%s [%d]"):format(m.Name, d)
            lbl.Position = Vector2.new(top.X, top.Y - 16)
            lbl.Visible = true
          else
            lbl.Visible = false
          end
        end
        if CFG.esp.health and on then
          local bar = ESP.hp[m]
          if not bar then
            bar = Drawing.new("Square")
            bar.Filled, bar.Thickness = true, 0
            ESP.hp[m] = bar
          end
          local hgt = math.abs(bot.Y - top.Y)
          local pct = math.clamp(h.Health / math.max(h.MaxHealth, 1), 0, 1)
          bar.Size = Vector2.new(3, hgt * pct)
          bar.Position = Vector2.new(top.X - (hgt * 0.62) / 2 - 6, top.Y + hgt * (1 - pct))
          bar.Color = Color3.fromRGB(60, 220, 90)
          bar.Visible = true
        elseif ESP.hp[m] then
          ESP.hp[m].Visible = false
        end
      end
    end
  end
  for m, box in pairs(ESP.box) do
    if not seen[m] then
      box:Remove(); ESP.box[m] = nil
      if ESP.name[m] then ESP.name[m]:Remove(); ESP.name[m] = nil end
      if ESP.hp[m] then ESP.hp[m]:Remove(); ESP.hp[m] = nil end
    end
  end
end

--=================== STATS ===================
Stats = { kills = 0, chests = 0, started = tick() }
function Stats.report()
  local mins = math.max((tick() - Stats.started) / 60, 0.01)
  Log.info("session %.1fm | kills %d (%.1f/min) | chests %d",
    mins, Stats.kills, Stats.kills / mins, Stats.chests)
end

--=================== MAIN LOOP ===================
local running = false
local function main()
  while running do
    local ok, err = pcall(function()
      if not alive() then STATE = "DEAD"; task.wait(1); return end

      local mob = Combat.nearest(CFG.farm.range)
      if CFG.farm.enabled and mob then
        STATE = "FARM"
        Combat.track(mob)
        Combat.engage(mob)
        task.wait(CFG.farm.swingDelay + ping() * 0.25)
        return
      end

      if CFG.loot.enabled then
        local prompt, part = Loot.nearest(CFG.loot.range)
        if prompt and part then
          STATE = "LOOT"
          tp(part.Position)
          task.wait(0.1)
          Loot.open(prompt)
          Stats.chests = Stats.chests + 1
          task.wait(CFG.loot.delay)
          return
        end
      end

      if CFG.quest.enabled then
        STATE = "QUEST"; Quest.try(); task.wait(1); return
      end

      STATE = "IDLE"; task.wait(0.5)
    end)
    if not ok then
      Log.warn("watchdog caught: %s — restarting tick", tostring(err))
      task.wait(1)
    end
  end
end

--=================== MISC DAEMONS ===================
local function bootAntiAfk()
  local vu = rawget(getgenv(), "VirtualUser") or game:GetService("VirtualUser")
  LP.Idled:Connect(function()
    if not CFG.misc.antiAfk then return end
    pcall(function()
      vu:CaptureController()
      vu:ClickButton2(Vector2.new())
    end)
  end)
end

local function bootRejoin()
  pcall(function()
    local overlay = game:GetService("CoreGui").RobloxPromptGui.promptOverlay
    overlay.ChildAdded:Connect(function(c)
      if c.Name == "ErrorPrompt" and CFG.misc.autoRejoin then
        task.wait(3)
        pcall(function() Teleport:Teleport(game.PlaceId, LP) end)
      end
    end)
  end)
end

--=================== API + BOOT ===================
getgenv().BF = {
  version = VERSION,
  cfg = CFG,
  state = function() return STATE end,
  stats = Stats.report,
  save = persistSave,
  spy = Spy.start,
  remotes = Binder.scan,
  start = function()
    if running then return end
    running = true
    task.spawn(main)
    Log.info("farm started")
  end,
  stop = function()
    running = false
    Log.info("farm stopped")
  end,
  esp = function(v) CFG.esp.enabled = v end,
}

Log.info("OMNI v%s loaded ✌️  (bf_omni.json persisted)", VERSION)
Binder.bind()
Log.info("remotes → attack:%s quest:%s chest:%s",
  CFG.rem.attack and CFG.rem.attack.Name or "nil",
  CFG.rem.quest and CFG.rem.quest.Name or "nil",
  CFG.rem.chest and CFG.rem.chest.Name or "nil")

bootAntiAfk()
bootRejoin()
if CFG.misc.spy then Spy.start() end

running = true
task.spawn(main)
task.spawn(function() while running do espStep(); task.wait(0.1) end end)
task.spawn(function() while running do task.wait(120); Stats.report() end end)