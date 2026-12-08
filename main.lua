-- BLOX FRUITS :: UNIVERSAL FARM SKELETON
-- no deps. drop in executor, execute.
local Players = game:GetService("Players")
local RS      = game:GetService("ReplicatedStorage")
local WS      = game:GetService("Workspace")
local LG      = game:GetService("Lighting") -- keep if you add fog removal
local LP      = Players.LocalPlayer

--================== CONFIG ==================
local CFG = {
  farmRange  = 300,
  swingDelay = 0.12,
  teleOffset = Vector3.new(0, 4, 0),
  bringMobs  = false,      -- yank mob to you (may desync, test it)
  autoChest  = true,
  chestRange = 350,
  chestDelay = 1.2,
  autoQuest  = false,
  questName  = "Bandit",   -- change per island
  questLevel = 1,
  esp        = true,
  -- >>> snuff these from your remote spy <<<
  rem = {
    attack = nil,          -- RemoteEvent    :FireServer(mobName)
    quest  = nil,          -- RemoteFunction :InvokeServer("StartQuest", name, lvl)
    chest  = nil,          -- RemoteEvent    :FireServer()
    stat   = nil,          -- RemoteFunction :InvokeServer("AddPoint", "Melee")
  }
}
--============================================

local function log(...) print("[BF]", ...) end
local function char() return LP.Character or LP.CharacterAdded:Wait() end
local function hrp()  local c = char(); return c:FindFirstChild("HumanoidRootPart") end
local function hum()  local c = char(); return c:FindFirstChildOfClass("Humanoid") end

local function tp(pos)
  local r = hrp(); if not r then return end
  r.CFrame = CFrame.new(pos + CFG.teleOffset)
end

--=============== ENEMY SCAN ================
local function scanMobs()
  local r = hrp(); if not r then return {} end
  local here = r.Position
  local out, seen = {}, {}
  local buckets = { WS }
  local ef = WS:FindFirstChild("Enemies")
  if ef then table.insert(buckets, ef) end
  for _, b in ipairs(buckets) do
    for _, m in ipairs(b:GetChildren()) do
      if m:IsA("Model") and not seen[m] and m ~= char() then
        local h = m:FindFirstChildOfClass("Humanoid")
        local rr = m:FindFirstChild("HumanoidRootPart")
        if h and rr and h.Health > 0 then
          local d = (rr.Position - here).Magnitude
          if d <= CFG.farmRange then
            seen[m] = true
            out[#out+1] = { model = m, hum = h, root = rr, dist = d }
          end
        end
      end
    end
  end
  table.sort(out, function(a, b) return a.dist < b.dist end)
  return out
end

--=============== ATTACK ================
local function swing()
  local c = char()
  local tool = c:FindFirstChildOfClass("Tool")
  if tool then
    pcall(function() tool:Activate() end)
    task.wait(0.05)
    pcall(function() tool:Deactivate() end)
  end
  pcall(function() mouse1click() end) -- most executors expose this
end

local function attack(t)
  if CFG.rem.attack then
    pcall(function() CFG.rem.attack:FireServer(t.model.Name) end)
  end
  swing()
end

--=============== CHEST ================
local function scanChests()
  local r = hrp(); if not r then return {} end
  local here = r.Position
  local out = {}
  for _, v in ipairs(WS:GetDescendants()) do
    if v.Name == "Chest" then
      local pos
      if v:IsA("BasePart") then pos = v.Position
      elseif v:IsA("Model") and v.PrimaryPart then pos = v.PrimaryPart.Position
      elseif v:IsA("Model") then
        local p = v:FindFirstChildWhichIsA("BasePart")
        if p then pos = p.Position end
      end
      if pos then
        local d = (pos - here).Magnitude
        if d <= CFG.chestRange then out[#out+1] = { obj = v, pos = pos, dist = d } end
      end
    end
  end
  table.sort(out, function(a, b) return a.dist < b.dist end)
  return out
end

--=============== QUEST ================
local qCD = 0
local function startQuest()
  if not CFG.rem.quest then return end
  if tick() - qCD < 5 then return end
  qCD = tick()
  pcall(function() CFG.rem.quest:InvokeServer("StartQuest", CFG.questName, CFG.questLevel) end)
end

--=============== ESP ================
local esps = {}
local function espTick()
  if not CFG.esp or not Drawing then return end
  local cam = WS.CurrentCamera
  local alive = {}
  for _, m in ipairs(WS:GetChildren()) do
    local h = m:IsA("Model") and m:FindFirstChildOfClass("Humanoid")
    local rr = m:IsA("Model") and m:FindFirstChild("HumanoidRootPart")
    if h and rr and h.Health > 0 and m ~= char() then
      alive[m] = true
      local box = esps[m]
      if not box then
        box = Drawing.new("Square")
        box.Thickness = 1; box.Color = Color3.fromRGB(255, 60, 60)
        box.Filled = false; box.Transparency = 0.9
        esps[m] = box
      end
      local top = cam:WorldToViewportPoint(rr.Position + Vector3.new(0, 2.5, 0))
      local bot = cam:WorldToViewportPoint(rr.Position - Vector3.new(0, 2.5, 0))
      if top.Z > 0 and bot.Z > 0 then
        local hgt = math.abs(bot.Y - top.Y)
        local wid = hgt * 0.6
        box.Size = Vector2.new(wid, hgt)
        box.Position = Vector2.new(top.X - wid / 2, top.Y)
        box.Visible = true
      else
        box.Visible = false
      end
    end
  end
  for m, box in pairs(esps) do
    if not alive[m] then box:Remove(); esps[m] = nil end
  end
end

--=============== MAIN LOOP ================
local running = true
local function main()
  while running do
    local h = hum()
    if not h or h.Health <= 0 then
      task.wait(1)
    else
      if CFG.autoQuest then startQuest() end

      local targets = scanMobs()
      if #targets > 0 then
        local t = targets[1]
        tp(t.root.Position)
        if CFG.bringMobs then
          pcall(function() t.root.CFrame = hrp().CFrame * CFrame.new(0, 0, -3) end)
        end
        attack(t)
        task.wait(CFG.swingDelay)
      elseif CFG.autoChest then
        local cs = scanChests()
        if #cs > 0 then
          tp(cs[1].pos)
          if CFG.rem.chest then pcall(function() CFG.rem.chest:FireServer() end) end
          task.wait(CFG.chestDelay)
        else
          task.wait(0.4)
        end
      else
        task.wait(0.4)
      end
    end
  end
end

task.spawn(function()
  while running do espTick(); task.wait(0.15) end
end)
task.spawn(main)

getgenv().BF_Stop  = function() running = false; log("stopped") end
getgenv().BF_Start = function() running = true;  task.spawn(main) end
log("loaded ✌️ | stop = getgenv().BF_Stop()")
