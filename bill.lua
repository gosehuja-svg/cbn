local STATE = STATE or {
    alive = function() return true end,
    onCleanup = function() end,
}

local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

-- Works on PC and mobile executors. getgenv is missing on some mobile executors.
local genv = (type(getgenv) == "function" and getgenv()) or _G
-- Running the script again (e.g. from a mobile executor's run button) replaces the old copy
if type(genv.__bespCleanup) == "function" then pcall(genv.__bespCleanup) end
genv.__bespCleanup = nil

local IS_MOBILE = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
-- Set getgenv().BESP_FORCE_GUI = true before running if your executor's Drawing library is broken
local FORCE_GUI = genv.BESP_FORCE_GUI == true

local hasDrawing = false
if not FORCE_GUI and Drawing ~= nil and type(Drawing.new) == "function" then
    local ok, probe = pcall(Drawing.new, "Line")
    if ok and probe then
        hasDrawing = true
        pcall(function() probe:Remove() end)
    end
end

-- Fallback renderer: the same Line / Circle / Text properties, drawn with GUI frames.
local guiRoot
local function getGuiRoot()
    if guiRoot then return guiRoot end
    local sg = Instance.new("ScreenGui")
    sg.Name = "BilliardESP"
    sg.IgnoreGuiInset = true          -- match WorldToViewportPoint coordinates
    sg.ResetOnSpawn = false
    sg.DisplayOrder = 99999
    sg.ZIndexBehavior = Enum.ZIndexBehavior.Global
    local placed = false
    if type(gethui) == "function" then placed = pcall(function() sg.Parent = gethui() end) end
    if not placed then placed = pcall(function() sg.Parent = game:GetService("CoreGui") end) end
    if not placed then sg.Parent = Players.LocalPlayer:WaitForChild("PlayerGui") end
    guiRoot = sg
    return sg
end

local guiObjs = {}
local Z_OF = {Line = 2, Circle = 3, Text = 4}
local function guiObject(kind, z)
    local st = {Visible = false, Color = Color3.new(1, 1, 1), Thickness = 1, From = Vector2.zero, To = Vector2.zero,
        Position = Vector2.zero, Radius = 5, Filled = false, Text = "", Size = 16, Center = false, Outline = false}
    local inst, stroke
    if kind == "Text" then
        inst = Instance.new("TextLabel")
        inst.BackgroundTransparency = 1
        inst.Font = Enum.Font.GothamBold
        inst.TextWrapped = true
        inst.TextYAlignment = Enum.TextYAlignment.Top
        inst.TextStrokeColor3 = Color3.new(0, 0, 0)
    else
        inst = Instance.new("Frame")
        inst.BorderSizePixel = 0
        inst.AnchorPoint = Vector2.new(0.5, 0.5)
        if kind == "Circle" then
            local corner = Instance.new("UICorner")
            corner.CornerRadius = UDim.new(1, 0)
            corner.Parent = inst
            stroke = Instance.new("UIStroke")
            stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
            stroke.Parent = inst
        end
    end
    inst.ZIndex = z or Z_OF[kind]
    inst.Visible = false
    inst.Parent = getGuiRoot()
    local applied = {}
    local function set(target, prop, val)
        local k = if target == inst then prop else "s_" .. prop
        if applied[k] ~= val then applied[k] = val; target[prop] = val end
    end
    local obj = {}
    function obj.Remove() inst:Destroy() end
    function obj.Flush()
        if not st.Visible then set(inst, "Visible", false) return end
        if kind == "Line" then
            local a, b = st.From, st.To
            local d = b - a
            set(inst, "Position", UDim2.fromOffset(math.floor((a.X + b.X) / 2 + 0.5), math.floor((a.Y + b.Y) / 2 + 0.5)))
            set(inst, "Size", UDim2.fromOffset(math.floor(d.Magnitude + 0.5), st.Thickness))
            set(inst, "Rotation", math.floor(math.deg(math.atan2(d.Y, d.X)) * 10 + 0.5) / 10)
            set(inst, "BackgroundColor3", st.Color)
        elseif kind == "Circle" then
            local r = st.Radius
            set(inst, "Position", UDim2.fromOffset(math.floor(st.Position.X + 0.5), math.floor(st.Position.Y + 0.5)))
            set(inst, "Size", UDim2.fromOffset(r * 2, r * 2))
            set(inst, "BackgroundTransparency", if st.Filled then 0 else 1)
            set(inst, "BackgroundColor3", st.Color)
            set(stroke, "Color", st.Color)
            set(stroke, "Thickness", st.Thickness)
        else
            local vp = workspace.CurrentCamera.ViewportSize
            local w = math.floor(vp.X * 0.94)
            set(inst, "AnchorPoint", Vector2.new(if st.Center then 0.5 else 0, 0))
            set(inst, "Position", UDim2.fromOffset(math.floor(st.Position.X + 0.5), math.floor(st.Position.Y + 0.5)))
            set(inst, "Size", UDim2.fromOffset(w, st.Size * 3))
            set(inst, "Text", st.Text)
            set(inst, "TextSize", st.Size)
            set(inst, "TextColor3", st.Color)
            set(inst, "TextStrokeTransparency", if st.Outline then 0 else 1)
        end
        set(inst, "Visible", true)
    end
    table.insert(guiObjs, obj)
    return setmetatable(obj, {
        __index = function(_, k) return st[k] end,
        __newindex = function(_, k, v) st[k] = v end,
    })
end

-- Shadows (z=1) sit under the coloured lines (z=2)
local function newDraw(kind, z)
    if hasDrawing then return Drawing.new(kind) end
    return guiObject(kind, z)
end

local function flushAll()
    for _, o in guiObjs do o.Flush() end
end

local BallRadius = 0.135
local HalfX = 3.7
local HalfZ = 1.855
local CenterOffsetX = 0.01
local FeltA, FeltB, FeltC = 1.1625, -0.01372, 0.0277
local CUE_TIP = Vector3.new(-0.105, 2.56, 0.125)
local CUE_BUTT = Vector3.new(0.005, -2.56, 0)

local Pockets = {
    {x = 3.72, z = 1.87, corner = true},
    {x = 3.72, z = -1.88, corner = true},
    {x = -3.7, z = 1.86, corner = true},
    {x = -3.7, z = -1.88, corner = true},
    {x = 0, z = 1.9, corner = false},
    {x = 0, z = -1.89, corner = false},
}

local MeshToBall = {
    ["SM_CueBall_PoolAccessories_0"] = 0,
    ["SM_PoolBalls_PoolAccessories_0.001"] = 1,
    ["SM_PoolBalls_PoolAccessories_0.008"] = 2,
    ["SM_PoolBalls_PoolAccessories_0.013"] = 3,
    ["SM_PoolBalls_PoolAccessories_0.002"] = 4,
    ["SM_PoolBalls_PoolAccessories_0.004"] = 5,
    ["SM_PoolBalls_PoolAccessories_0.011"] = 6,
    ["SM_PoolBalls_PoolAccessories_0.007"] = 7,
    ["SM_PoolBalls_PoolAccessories_0.005"] = 8,
    ["SM_PoolBalls_PoolAccessories_0.009"] = 9,
    ["SM_PoolBalls_PoolAccessories_0.010"] = 10,
    ["SM_PoolBalls_PoolAccessories_0.012"] = 11,
    ["SM_PoolBalls_PoolAccessories_0.014"] = 12,
    ["SM_PoolBalls_PoolAccessories_0.015"] = 13,
    ["SM_PoolBalls_PoolAccessories_0.006"] = 14,
    ["SM_PoolBalls_PoolAccessories_0.003"] = 15,
}

local function feltY(x, z) return FeltA + FeltB * x + FeltC * z end

local function bWorld(tcf, x, z)
    return tcf:PointToWorldSpace(Vector3.new(x, feltY(x, z) + BallRadius, z))
end

local function castBalls(balls, sx, sz, dx, dz, skip)
    local minD, hit = math.huge, nil
    for _, b in balls do
        if not skip[b.n] then
            local ox, oz = b.x - sx, b.z - sz
            local proj = ox * dx + oz * dz
            if proj > 0 then
                local perpSq = ox*ox + oz*oz - proj*proj
                local collSq = 4 * BallRadius * BallRadius
                if perpSq < collSq then
                    local d = proj - math.sqrt(collSq - perpSq)
                    if d < minD then minD = d; hit = b end
                end
            end
        end
    end
    return hit, minD
end

local function wallDist(px, pz, dx, dz)
    local tMin, axis = math.huge, nil
    if dx > 1e-6 then
        local t = (HalfX - BallRadius - px) / dx
        if t < tMin then tMin = t; axis = "x" end
    elseif dx < -1e-6 then
        local t = (-(HalfX - BallRadius) - px) / dx
        if t < tMin then tMin = t; axis = "x" end
    end
    if dz > 1e-6 then
        local t = (HalfZ - BallRadius - pz) / dz
        if t < tMin then tMin = t; axis = "z" end
    elseif dz < -1e-6 then
        local t = (-(HalfZ - BallRadius) - pz) / dz
        if t < tMin then tMin = t; axis = "z" end
    end
    return math.max(tMin, 0), axis
end

-- Measured capture: a ball is taken once its centre is ~0.3 (corner) / ~0.21 (side) from the pocket point.
-- It has to get there before touching the cushion line; otherwise it hits the jaw and rattles out.
-- SURE radii leave room for the remaining error so "MASUK" is only shown when it really drops.
local CAPTURE = {corner = 0.28, side = 0.20}
local SURE = {corner = 0.23, side = 0.15}

local function pocketOnSegment(px, pz, dx, dz, maxT)
    local best, bestT, bestMiss = nil, math.huge, nil
    for _, p in Pockets do
        local cr = if p.corner then CAPTURE.corner else CAPTURE.side
        local t = math.clamp((p.x - px) * dx + (p.z - pz) * dz, 0, math.max(maxT, 0))
        local miss = math.sqrt((px + dx*t - p.x)^2 + (pz + dz*t - p.z)^2)
        if t > 0 and miss < cr and t < bestT then best = p; bestT = t; bestMiss = miss end
    end
    return best, bestT, bestMiss
end

local function isSure(pt)
    return pt.miss <= (if pt.pocket.corner then SURE.corner else SURE.side)
end

-- Measured from recorded shots: cushion keeps 0.76 of the normal and 0.92 of the tangential velocity
local CUSHION_N, CUSHION_T = 0.76, 0.92
local RollDecel, Drag = 0.95, 0.16   -- BilliardConfig; confirmed: rolling loses 0.95 + 0.16*v per second

-- Ball path: straight segments, cushion bounces, stops at pocket or at another ball
local function simPath(balls, sx, sz, dx, dz, maxB, skip)
    local path = {{x = sx, z = sz}}
    local px, pz = sx, sz
    for _ = 0, maxB do
        local tW, axis = wallDist(px, pz, dx, dz)
        local hitB, tB = castBalls(balls, px, pz, dx, dz, skip)
        local limit = if hitB and tB < tW then tB else tW
        local pk, tP, miss = pocketOnSegment(px, pz, dx, dz, limit)
        if pk then
            table.insert(path, {x = px + dx * tP, z = pz + dz * tP, pocket = pk, miss = miss})
            return path
        end
        if hitB and tB < tW then
            table.insert(path, {x = px + dx * tB, z = pz + dz * tB, blocked = hitB})
            return path
        end
        if not axis then break end
        px, pz = px + dx * tW, pz + dz * tW
        table.insert(path, {x = px, z = pz})
        if axis == "x" then
            dx, dz = -dx * CUSHION_N, dz * CUSHION_T
        else
            dx, dz = dx * CUSHION_T, -dz * CUSHION_N
        end
        local m = math.sqrt(dx*dx + dz*dz)
        dx, dz = dx / m, dz / m
    end
    return path
end

-- Drawing
local objs = {}
local function track(o) table.insert(objs, o) return o end

local MAX_L = 64
-- Shadows are created first so they render underneath the coloured lines
local dShadow = {}
for i = 1, MAX_L do
    local l = track(newDraw("Line", 1))
    l.Color = Color3.new(0, 0, 0)
    l.Visible = false
    dShadow[i] = l
end
local dLines = {}
for i = 1, MAX_L do
    local l = track(newDraw("Line"))
    l.Thickness = 2
    l.Visible = false
    dLines[i] = l
end

local pDots = {}
for i = 1, #Pockets do
    local c = track(newDraw("Circle"))
    c.Radius = 7
    c.Thickness = 2
    c.Filled = false
    c.Color = Color3.fromRGB(80, 220, 80)
    c.Visible = false
    pDots[i] = c
end

local pktHits = {}
for i = 1, 3 do
    local c = track(newDraw("Circle"))
    c.Radius = 16
    c.Thickness = 4
    c.Filled = false
    c.Color = Color3.new(0, 1, 0)
    c.Visible = false
    pktHits[i] = c
end

local scratchC = track(newDraw("Circle"))
scratchC.Radius = 16
scratchC.Thickness = 4
scratchC.Filled = false
scratchC.Color = Color3.new(1, 0, 0)
scratchC.Visible = false

local ghostC = track(newDraw("Circle"))
ghostC.Radius = 10
ghostC.Thickness = 3
ghostC.Filled = false
ghostC.Color = Color3.fromRGB(0, 255, 255)
ghostC.Visible = false

-- Where each moved ball comes to rest (simulation mode)
local restC = {}
for i = 1, 16 do
    local c = track(newDraw("Circle"))
    c.Radius = 8
    c.Thickness = 2
    c.Filled = false
    c.Visible = false
    restC[i] = c
end

local status = track(newDraw("Text"))
status.Size = 34
status.Center = true
status.Outline = true
status.Visible = false

-- Small line at the bottom: shows the ESP is running and why nothing is drawn
local diag = track(newDraw("Text"))
diag.Size = 14
diag.Center = true
diag.Outline = true
diag.Visible = false
local diagUntil = os.clock() + 15

local WHITE = Color3.new(1, 1, 1)
local CYAN = Color3.fromRGB(0, 255, 255)
local ORANGE = Color3.new(1, 0.7, 0)
local GREEN = Color3.new(0, 1, 0)
local RED = Color3.new(1, 0.2, 0.2)
local BLUE = Color3.fromRGB(170, 210, 255)
local YELLOW = Color3.fromRGB(255, 230, 0)
local CHAIN_COLS = {ORANGE, Color3.fromRGB(255, 90, 255)}

-- Tuned from recorded shots
local THROW_DEG = 2.5          -- object ball leaves this much wider than the line of centres
local FOLLOW = 2 / 7           -- rolling cue ball keeps 2/7 of the normal speed as forward drift
local SLIDE_DECEL = 5.5        -- how fast that drift builds up (studs/s^2)
local CUE_IMPACT_SPEED = 6     -- shot power is unknown before the shot; assume a medium hit
local MAX_BOUNCES = 1          -- the ball usually stops before a second cushion
local STRAIGHT_LINES = true    -- keep every line straight along the game's white guide (no bend)

local Camera = workspace.CurrentCamera
local function w2s(pos)
    local sp, on = Camera:WorldToViewportPoint(pos)
    return Vector2.new(sp.X, sp.Y), on and sp.Z > 0
end

local function hideAll()
    for _, o in objs do o.Visible = false end
end

local li = 0
local function seg(tcf, a, b, col, th)
    li += 1
    if li > MAX_L then return end
    local l = dLines[li]
    local fs, fOn = w2s(bWorld(tcf, a.x, a.z))
    local ts, tOn = w2s(bWorld(tcf, b.x, b.z))
    if not fOn and not tOn then l.Visible = false return end
    th = th or 2
    local s = dShadow[li]
    s.From, s.To, s.Thickness, s.Visible = fs, ts, th + 2, true
    l.From, l.To, l.Color, l.Thickness, l.Visible = fs, ts, col, th, true
end

local function drawPath(tcf, path, col, pocketCol, th, unsureCol)
    for i = 1, #path - 1 do
        local nxt = path[i+1]
        local c = col
        if nxt.pocket then c = if unsureCol and not isSure(nxt) then unsureCol else pocketCol end
        seg(tcf, path[i], path[i+1], c, th)
    end
    return path[#path]
end

-- Drop the first `d` studs of a path so we start where the game's own guide line ends
local function trimPath(path, d)
    -- Never skip past the first bounce, or the line would start in mid-table
    if #path >= 2 then
        local sl1 = math.sqrt((path[2].x - path[1].x)^2 + (path[2].z - path[1].z)^2)
        d = math.min(d, sl1)
    end
    for i = 1, #path - 1 do
        local a, b = path[i], path[i+1]
        local sl = math.sqrt((b.x - a.x)^2 + (b.z - a.z)^2)
        if d < sl then
            local t = d / sl
            local out = {{x = a.x + (b.x - a.x) * t, z = a.z + (b.z - a.z) * t}}
            for j = i + 1, #path do table.insert(out, path[j]) end
            return out
        end
        d -= sl
    end
    return {path[#path]}
end

-- Read one of the game's white guide lines (a thin Part whose length runs along its Z axis).
-- Returns the direction from (fromX, fromZ) to the line's far end and the distance to that end,
-- so our line can continue exactly where and how the game's line goes.
local function guideLine(tcf, part, fromX, fromZ)
    if not part or not part:IsA("BasePart") or part.Transparency >= 1 or part.Size.Z < 0.02 then return nil end
    local c = part.CFrame
    local h = c.LookVector * (part.Size.Z / 2)
    local a = tcf:PointToObjectSpace(c.Position - h)
    local b = tcf:PointToObjectSpace(c.Position + h)
    if (a.X - fromX)^2 + (a.Z - fromZ)^2 > (b.X - fromX)^2 + (b.Z - fromZ)^2 then a, b = b, a end
    local dx, dz = b.X - fromX, b.Z - fromZ
    local L = math.sqrt(dx*dx + dz*dz)
    if L < 1e-3 then return nil end
    return dx / L, dz / L, L
end

-- Accept the game's direction only if it is close to ours (guards against reading the wrong part)
local function closeTo(ax, az, bx, bz, maxDeg)
    return ax * bx + az * bz >= math.cos(math.rad(maxDeg))
end

local function markAt(tcf, circle, pt)
    local sp, on = w2s(bWorld(tcf, pt.x, pt.z))
    if on then circle.Position = sp; circle.Visible = true end
end

local function readTable(model)
    local tPart = model:FindFirstChild("Pool Table")
    local folder = model:FindFirstChild("Ball")
    if not tPart or not folder then return nil end
    local tcf = tPart.CFrame * CFrame.new(CenterOffsetX, 0, 0)
    local balls = {}
    for _, part in folder:GetChildren() do
        local n = MeshToBall[part.Name]
        if n ~= nil and part:IsA("BasePart") then
            local lp = tcf:PointToObjectSpace(part.Position)
            local onFelt = math.abs(lp.Y - (feltY(lp.X, lp.Z) + BallRadius)) < 0.1
            if onFelt and math.abs(lp.X) < HalfX and math.abs(lp.Z) < HalfZ then
                table.insert(balls, {n = n, x = lp.X, z = lp.Z})
            end
        end
    end
    return tcf, balls
end

local function activeTable(cue)
    local billiard = workspace:FindFirstChild("Billiard")
    if not billiard then return nil end
    local best, bestD = nil, math.huge
    for _, m in billiard:GetChildren() do
        local tp = m:FindFirstChild("Pool Table")
        if tp then
            local d = (tp.Position - cue.Position).Magnitude
            if d < bestD then best = m; bestD = d end
        end
    end
    if bestD > 12 then return nil end
    return best
end

-- The server relays every player's aim (exact angle, power, spin) and the result of every shot
-- through each table's BilliardEvent. The aim is what the shot will really use; the cue mesh is off
-- by a degree or two. Shots are kept so the path model can be checked against real results.
local lastAim, lastState = {}, {}
local shots = genv.__bespShots or {}
genv.__bespShots = shots
local evConns = {}
local function hookTable(m)
    local ev = m:FindFirstChild("BilliardEvent")
    if not ev then return end
    table.insert(evConns, ev.OnClientEvent:Connect(function(kind, a, ...)
        if kind == "Aim" and type(a) == "table" then
            lastAim[m] = a
        elseif kind == "State" and type(a) == "table" then
            lastState[m] = a
            if a.phase ~= "Aiming" then lastAim[m] = nil end
        elseif kind == "Shot" or (type(a) == "table" and a.frames ~= nil) then
            local aim = lastAim[m]
            lastAim[m] = nil
            if #shots >= 60 then table.remove(shots, 1) end
            table.insert(shots, {t = os.clock(), table = m.Name, kind = kind, data = a, aim = aim, pred = genv.__bespPred})
        end
    end))
end
do
    local billiard = workspace:FindFirstChild("Billiard")
    if billiard then
        for _, m in billiard:GetChildren() do hookTable(m) end
        table.insert(evConns, billiard.ChildAdded:Connect(hookTable))
    end
end
genv.__bespAim = lastAim

-- Full shot simulation, matched against ~60 real shots recorded from the server (it sends the
-- frame-by-frame result of every shot): speed = 0.6 + 16.4 * power^1.3 (x1.4 on the break),
-- rolling loses 0.95 + 0.16*v per second, balls collide at their exact contact time with
-- restitution 0.95, cushions keep 0.76 of the normal and 0.92 of the along-rail speed. Rails stop
-- 0.3 short of each corner and 0.21 short of each side pocket; their rounded ends (jaws) bend balls
-- into the pocket. Pockets capture at 0.19 (corner) / 0.18 (side). Follow/draw: at the first hit
-- the cue ball gains 0.6 * spinY * e^(-0.6 t) * its incoming speed, along the original cue line. Shots without side spin
-- land within millimetres of the real result.
local SIM_DT = 1 / 480
local SIM_MAX_T = 9
local BALL_E = 0.95
local CORNER_MOUTH, SIDE_MOUTH = 0.3, 0.21
local XRAIL_END, ZRAIL_END = HalfZ - CORNER_MOUTH, HalfX - CORNER_MOUTH
local CAP_CORNER, CAP_SIDE = 0.19, 0.18
local LIP_PULL = 9
local FOLLOW_DRAW, SPIN_DECAY = 0.6, 0.6
local POWER_MIN, POWER_RANGE, POWER_EXP, BREAK_BOOST = 0.6, 16.4, 1.3, 1.4

local Jaws = {}
for _, sx in {1, -1} do
    for _, sz in {1, -1} do
        table.insert(Jaws, {x = sx * HalfX, z = sz * XRAIL_END})
        table.insert(Jaws, {x = sx * ZRAIL_END, z = sz * HalfZ})
        table.insert(Jaws, {x = sx * SIDE_MOUTH, z = sz * HalfZ})
    end
end

local function shotSpeed(power, isBreak)
    local v = POWER_MIN + POWER_RANGE * power ^ POWER_EXP
    if isBreak then v *= BREAK_BOOST end
    return v
end

-- balls: {{n, x, z}}; returns per-ball vertex paths, pocket per ball, and the first ball the cue hits
local function simulateShot(balls, vx0, vz0, spinY)
    spinY = spinY or 0
    local N = #balls
    local X, Z, VX, VZ, alive, path, pocket = {}, {}, {}, {}, {}, {}, {}
    local cueI
    for i, b in balls do
        X[i], Z[i], VX[i], VZ[i] = b.x, b.z, 0, 0
        alive[i] = true
        path[i] = {{x = b.x, z = b.z}}
        if b.n == 0 then cueI = i end
    end
    if not cueI then return nil end
    VX[cueI], VZ[cueI] = vx0, vz0
    local firstHit, R2, Rr = nil, 4 * BallRadius * BallRadius, BallRadius * BallRadius
    local xr, zr = HalfX - BallRadius, HalfZ - BallRadius
    local function mark(i) table.insert(path[i], {x = X[i], z = Z[i]}) end
    local t = 0
    while t < SIM_MAX_T do
        local moving = {}
        for i = 1, N do
            if alive[i] and (VX[i] ~= 0 or VZ[i] ~= 0) then
                local v = math.sqrt(VX[i]*VX[i] + VZ[i]*VZ[i])
                local nv = v - (RollDecel + Drag * v) * SIM_DT
                if nv <= 0.02 then
                    VX[i], VZ[i] = 0, 0
                    mark(i)
                else
                    VX[i] *= nv / v; VZ[i] *= nv / v
                    table.insert(moving, i)
                end
            end
        end
        if #moving == 0 then break end
        local rem = SIM_DT
        for _ = 1, 12 do
            local bestT, bi, bj, bJaw = rem, nil, nil, nil
            for _, i in moving do
                local xi, zi, vxi, vzi = X[i], Z[i], VX[i], VZ[i]
                for j = 1, N do
                    if j ~= i and alive[j] then
                        local jMoving = VX[j] ~= 0 or VZ[j] ~= 0
                        if not (jMoving and j < i) then
                            local px, pz = X[j] - xi, Z[j] - zi
                            local rvx, rvz = VX[j] - vxi, VZ[j] - vzi
                            local B = px * rvx + pz * rvz
                            if B < 0 then
                                local C = px*px + pz*pz - R2
                                if C < -2 * B * bestT then
                                    local A = rvx*rvx + rvz*rvz
                                    local disc = B*B - A*C
                                    if disc >= 0 then
                                        local tt = if C < 0 then 0 else (-B - math.sqrt(disc)) / A
                                        if tt <= bestT then bestT, bi, bj, bJaw = tt, i, j, nil end
                                    end
                                end
                            end
                        end
                    end
                end
                -- rounded rail ends at the pocket mouths
                for _, jw in Jaws do
                    local px, pz = jw.x - xi, jw.z - zi
                    local B = -(px * vxi + pz * vzi)
                    if B < 0 then
                        local C = px*px + pz*pz - Rr
                        if C < -2 * B * bestT then
                            local A = vxi*vxi + vzi*vzi
                            local disc = B*B - A*C
                            if disc >= 0 then
                                local tt = if C < 0 then 0 else (-B - math.sqrt(disc)) / A
                                if tt <= bestT then bestT, bi, bj, bJaw = tt, i, nil, jw end
                            end
                        end
                    end
                end
            end
            for _, i in moving do X[i] += VX[i] * bestT; Z[i] += VZ[i] * bestT end
            rem -= bestT
            if not bi then break end
            if bJaw then
                local nx, nz = X[bi] - bJaw.x, Z[bi] - bJaw.z
                local d = math.sqrt(nx*nx + nz*nz)
                nx, nz = nx / d, nz / d
                local vn = VX[bi] * nx + VZ[bi] * nz
                if vn < 0 then
                    local tx, tz = -nz, nx
                    local vt = (VX[bi] * tx + VZ[bi] * tz) * CUSHION_T
                    vn = -vn * CUSHION_N
                    VX[bi], VZ[bi] = vn * nx + vt * tx, vn * nz + vt * tz
                    mark(bi)
                end
            else
                local nx, nz = X[bj] - X[bi], Z[bj] - Z[bi]
                local d = math.sqrt(nx*nx + nz*nz)
                nx, nz = nx / d, nz / d
                local rv = (VX[bi] - VX[bj]) * nx + (VZ[bi] - VZ[bj]) * nz
                if rv > 0 then
                    local cueK = if bi == cueI then bi elseif bj == cueI then bj else nil
                    local inX, inZ = 0, 0
                    if cueK then inX, inZ = VX[cueK], VZ[cueK] end
                    local J = (1 + BALL_E) / 2 * rv
                    VX[bi] -= J * nx; VZ[bi] -= J * nz
                    VX[bj] += J * nx; VZ[bj] += J * nz
                    if cueK and not firstHit then
                        firstHit = balls[if cueK == bi then bj else bi].n
                        -- the push acts along the original cue direction, even after a cushion
                        local k = FOLLOW_DRAW * spinY * math.exp(-SPIN_DECAY * (t + SIM_DT - rem))
                            * math.sqrt(inX*inX + inZ*inZ) / math.sqrt(vx0*vx0 + vz0*vz0)
                        VX[cueK] += k * vx0; VZ[cueK] += k * vz0
                    end
                    mark(bi); mark(bj)
                    local jWasStill = true
                    for _, k in moving do if k == bj then jWasStill = false end end
                    if jWasStill then table.insert(moving, bj) end
                end
            end
            if rem <= 1e-12 then break end
        end
        for _, i in moving do
            if alive[i] then
                local x, z = X[i], Z[i]
                local captured
                for pi, p in Pockets do
                    local cr = if p.corner then CAP_CORNER else CAP_SIDE
                    local ddx, ddz = p.x - x, p.z - z
                    local dd2 = ddx*ddx + ddz*ddz
                    if dd2 < cr * cr then captured = pi break end
                    local hr = if p.corner then 0.205 else 0.235
                    if dd2 < hr * hr and dd2 > 1e-12 then
                        local dd = math.sqrt(dd2)
                        VX[i] += ddx / dd * LIP_PULL * SIM_DT
                        VZ[i] += ddz / dd * LIP_PULL * SIM_DT
                    end
                end
                if captured then
                    alive[i] = false
                    pocket[i] = Pockets[captured]
                    table.insert(path[i], {x = x, z = z, pocket = Pockets[captured], miss = 0})
                    VX[i], VZ[i] = 0, 0
                else
                    if math.abs(z) <= XRAIL_END and (x > xr and VX[i] > 0 or x < -xr and VX[i] < 0) then
                        local w = if x > 0 then xr else -xr
                        table.insert(path[i], {x = w, z = z - VZ[i] * (x - w) / VX[i]})
                        X[i] = 2 * w - x
                        VX[i] = -VX[i] * CUSHION_N; VZ[i] *= CUSHION_T
                    end
                    x, z = X[i], Z[i]
                    local ax = math.abs(x)
                    if ax >= SIDE_MOUTH and ax <= ZRAIL_END and (z > zr and VZ[i] > 0 or z < -zr and VZ[i] < 0) then
                        local w = if z > 0 then zr else -zr
                        table.insert(path[i], {x = x - VX[i] * (z - w) / VZ[i], z = w})
                        Z[i] = 2 * w - z
                        VZ[i] = -VZ[i] * CUSHION_N; VX[i] *= CUSHION_T
                    end
                    -- escaped past the mouth without being captured: treat as pocketed nearby
                    if math.abs(X[i]) > HalfX + 0.2 or math.abs(Z[i]) > HalfZ + 0.2 then
                        local best, bd
                        for _, p in Pockets do
                            local d2 = (p.x - X[i])^2 + (p.z - Z[i])^2
                            if not bd or d2 < bd then best, bd = p, d2 end
                        end
                        alive[i] = false
                        pocket[i] = best
                        table.insert(path[i], {x = X[i], z = Z[i], pocket = best, miss = 0})
                        VX[i], VZ[i] = 0, 0
                    end
                end
            end
        end
        t += SIM_DT
    end
    for i = 1, N do
        if alive[i] and (VX[i] ~= 0 or VZ[i] ~= 0) then mark(i) end
    end
    return {path = path, pocket = pocket, firstHit = firstHit, cueI = cueI, balls = balls}
end

genv.__bespSimFn = simulateShot
local simCache = {key = nil, res = nil, n = 0}
-- Phones are slower: re-run the shot simulation at most this often while the aim moves
local SIM_INTERVAL = if IS_MOBILE then 0.1 else 0.03
local lastSimAt, simCost = 0, 0

-- Sizes follow the screen so text and markers fit a phone as well as a monitor
local lastVpY
local function applyScale()
    local vpY = Camera.ViewportSize.Y
    if vpY == lastVpY then return end
    lastVpY = vpY
    local k = math.clamp(vpY / 900, 0.55, 1.3)
    status.Size = math.floor(math.clamp(vpY * 0.036, 14, 34))
    diag.Size = math.floor(math.clamp(vpY * 0.022, 11, 18))
    for _, c in pDots do c.Radius = math.max(4, math.floor(7 * k + 0.5)) end
    for _, c in pktHits do c.Radius = math.max(8, math.floor(16 * k + 0.5)); c.Thickness = if k < 0.8 then 3 else 4 end
    scratchC.Radius = math.max(8, math.floor(16 * k + 0.5))
    scratchC.Thickness = if k < 0.8 then 3 else 4
    ghostC.Radius = math.max(5, math.floor(10 * k + 0.5))
    for _, c in restC do c.Radius = math.max(4, math.floor(8 * k + 0.5)) end
end

local diagReason, diagQuiet = "", false
local function update()
    diagReason, diagQuiet = "", false
    local bl = workspace:FindFirstChild("BilliardLocal")
    -- Not at a table: say so only during the first seconds
    if not bl then diagReason, diagQuiet = "menunggu: belum main billiard", true return end
    local cue = bl:FindFirstChild("BilliardCue")
    local gLine, gGhost = bl:FindFirstChild("Line"), bl:FindFirstChild("Ghost")
    local gameGuide = gGhost ~= nil and gGhost:IsA("BasePart") and gGhost.Transparency < 1
    local cueShown = cue ~= nil and cue:IsA("BasePart") and cue.Transparency < 1
    if not cueShown and not gameGuide then diagReason, diagQuiet = "menunggu giliran (stik tidak terlihat)", true return end

    -- Table nearest to the cue, the game's ghost ball, or the player
    local anchor = if cueShown then cue elseif gameGuide then gGhost else nil
    local model = anchor and activeTable(anchor)
    if not model then
        local ch = Players.LocalPlayer.Character
        local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
        model = hrp and activeTable(hrp)
    end
    if not model then diagReason = "meja tidak ketemu" return end
    local tcf, balls = readTable(model)
    if not tcf then diagReason = "meja " .. model.Name .. " tidak terbaca" return end

    local cueBall
    for _, b in balls do if b.n == 0 then cueBall = b break end end
    if not cueBall then diagReason = "bola putih tidak ada di meja (" .. #balls .. " bola)" return end

    -- Exact aim comes from the game's own guide parts; the cue mesh is offset by a degree or two
    local dx, dz
    if gLine and gLine.Transparency < 1 and gLine.Size.Z > 0.02 then
        local v = tcf:VectorToObjectSpace(gLine.CFrame.LookVector)
        dx, dz = v.X, v.Z
    elseif gGhost and gGhost.Transparency < 1 then
        local g = tcf:PointToObjectSpace(gGhost.Position)
        dx, dz = g.X - cueBall.x, g.Z - cueBall.z
    elseif lastAim[model] and type(lastAim[model].angle) == "number" then
        -- Opponent's turn: the exact angle the server relays (same one the shot uses)
        dx, dz = math.cos(lastAim[model].angle), math.sin(lastAim[model].angle)
    elseif not cueShown then
        diagReason = "arah bidikan belum terbaca"
        return
    else
        local tip = tcf:PointToObjectSpace(cue.CFrame:PointToWorldSpace(CUE_TIP))
        local butt = tcf:PointToObjectSpace(cue.CFrame:PointToWorldSpace(CUE_BUTT))
        dx, dz = tip.X - butt.X, tip.Z - butt.Z
        local toBallX, toBallZ = cueBall.x - tip.X, cueBall.z - tip.Z
        local mm = math.sqrt(dx*dx + dz*dz)
        if mm < 1e-4 or math.abs(toBallX * dz - toBallZ * dx) / mm > 0.2 then
            diagReason = "stik tidak mengarah ke bola putih"
            return
        end
    end
    local m = math.sqrt(dx*dx + dz*dz)
    if m < 1e-4 then return end
    dx, dz = dx / m, dz / m

    -- Power: on your own turn from the power bar, on the opponent's turn from the server's aim relay
    local power, spinX, spinY, elev = 0, 0, 0, 0
    if gameGuide then
        local gui = Players.LocalPlayer:FindFirstChild("PlayerGui")
        local ctr = gui and gui:FindFirstChild("BilliardGui")
        ctr = ctr and ctr:FindFirstChild("Controls")
        local fill = ctr and ctr:FindFirstChild("Power")
        fill = fill and fill:FindFirstChild("Track")
        fill = fill and fill:FindFirstChild("Fill")
        if fill then power = math.clamp((fill.Position.Y.Scale - 0.02) / 0.88, 0, 1) end
        local dot = ctr and ctr:FindFirstChild("Spin")
        dot = dot and dot:FindFirstChild("Dot")
        if dot then
            -- setSpin: Dot = (0.5 + a1/2, 0.5 - a2/2), spin = a / 0.85
            spinX = (dot.Position.X.Scale - 0.5) * 2 / 0.85
            spinY = (0.5 - dot.Position.Y.Scale) * 2 / 0.85
        end
    elseif lastAim[model] then
        local a = lastAim[model]
        power = tonumber(a.pull) or 0
        spinX, spinY = tonumber(a.spinX) or 0, tonumber(a.spinY) or 0
        elev = tonumber(a.elevation) or 0
    end

    if genv.__bespForcePower then power = genv.__bespForcePower end
    if power >= 0.03 then
        -- Simulation mode: the whole shot as the server will play it
        local text, textCol
        local st = lastState[model]
        local simBalls = balls
        if st and st.phase == "Aiming" and type(st.balls) == "table" and #st.balls > 0 then
            simBalls = {}
            for _, b in st.balls do
                if type(b) == "table" and tonumber(b[1]) then
                    table.insert(simBalls, {n = b[1], x = b[2], z = b[3]})
                end
            end
        end
        local isBreak = st ~= nil and st.breakShot == true
        local v0 = shotSpeed(power, isBreak)
        local key = string.format("%.5f %.5f %.4f %.3f %s %d %.3f %.3f", dx, dz, power, spinY, tostring(isBreak), #simBalls, cueBall.x, cueBall.z)
        local res
        local now = os.clock()
        if simCache.key == key then
            res = simCache.res
        elseif simCache.res and simCache.n == #simBalls and now - lastSimAt < math.max(SIM_INTERVAL, simCost * 4) then
            res = simCache.res      -- still aiming: keep the last result a moment longer
        else
            res = simulateShot(simBalls, dx * v0, dz * v0, spinY)
            simCost = os.clock() - now
            lastSimAt = os.clock()
            simCache.key, simCache.res, simCache.n = key, res, #simBalls
            genv.__bespSim = res
        end
        if not res then return end

        -- Skip the parts the game's own white guide already shows
        local objSkip, deflSkip = 0, 0
        if gameGuide and res.firstHit then
            local hitB
            for _, b in simBalls do if b.n == res.firstHit then hitB = b end end
            if hitB then
                local _, _, gL = guideLine(tcf, bl:FindFirstChild("Object"), hitB.x, hitB.z)
                objSkip = gL or 0
            end
        end

        local pocketed, scratch, ri = {}, false, 0
        for i, b in res.balls do
            local p = res.path[i]
            if #p >= 2 then
                local isCue = i == res.cueI
                local col = if isCue then BLUE elseif b.n == res.firstHit then ORANGE else CHAIN_COLS[2]
                local drawP = p
                if isCue then
                    -- cue -> first contact in cyan (or left to the game's white line), the rest in blue
                    if res.firstHit and #p >= 3 then
                        if gameGuide then
                            local ghost = p[2]
                            local rest = {}
                            for k = 2, #p do table.insert(rest, p[k]) end
                            local _, _, gL = guideLine(tcf, bl:FindFirstChild("Deflect"), ghost.x, ghost.z)
                            deflSkip = gL or 0
                            drawP = if deflSkip > 0 then trimPath(rest, deflSkip) else rest
                        else
                            seg(tcf, p[1], p[2], CYAN, 3)
                            markAt(tcf, ghostC, p[2])
                            drawP = {}
                            for k = 2, #p do table.insert(drawP, p[k]) end
                        end
                    elseif not res.firstHit then
                        col = CYAN
                        if gameGuide then
                            local g = tcf:PointToObjectSpace(gGhost.Position)
                            local shown = (g.X - p[1].x) * dx + (g.Z - p[1].z) * dz
                            drawP = trimPath(p, math.max(shown, 0))
                        end
                    end
                elseif b.n == res.firstHit and objSkip > 0 then
                    drawP = trimPath(p, objSkip)
                end
                local e = drawPath(tcf, drawP, col, if isCue then RED else GREEN, if isCue then 2 else 3)
                if res.pocket[i] then
                    if isCue then
                        scratch = true
                        markAt(tcf, scratchC, res.pocket[i])
                    else
                        table.insert(pocketed, b.n)
                        if #pocketed <= #pktHits then
                            pktHits[#pocketed].Color = GREEN
                            markAt(tcf, pktHits[#pocketed], res.pocket[i])
                        end
                    end
                else
                    ri += 1
                    local rc = restC[ri]
                    if rc then
                        rc.Color = if isCue then WHITE else col
                        markAt(tcf, rc, e)
                    end
                end
            end
        end

        if not res.firstHit then
            text, textCol = "Tidak kena bola", WHITE
        elseif #pocketed > 0 then
            table.sort(pocketed)
            text, textCol = "Bola " .. table.concat(pocketed, ", ") .. " MASUK", GREEN
        else
            text, textCol = "Bola " .. res.firstHit .. " tidak masuk", ORANGE
        end
        if scratch then text, textCol = text .. "  |  AWAS SCRATCH", RED end
        text ..= string.format("  [power %d%%]", math.floor(power * 100 + 0.5))
        if math.abs(spinY) > 0.03 then text ..= string.format("  [spin %s %d%%]", if spinY > 0 then "follow" else "draw", math.floor(math.abs(spinY) * 100 + 0.5)) end
        if math.abs(spinX) > 0.03 or elev > 0.01 then text ..= "  (spin samping/elevasi: jalur cue perkiraan)" end

        for i, pk in Pockets do markAt(tcf, pDots[i], pk) end
        local vp = Camera.ViewportSize
        status.Position = Vector2.new(vp.X / 2, vp.Y * 0.2)
        status.Text = text
        status.Color = textCol
        status.Visible = true
        return
    end

    local hit, tB = castBalls(balls, cueBall.x, cueBall.z, dx, dz, {[0] = true})
    local tW = wallDist(cueBall.x, cueBall.z, dx, dz)
    local text, textCol = "Tidak kena bola", WHITE
    local pred = {}
    genv.__bespPred = pred

    -- Where the struck ball goes (and any ball it knocks on). `ghost` is the cue ball's centre at
    -- contact, (dx, dz) its direction just before. trimGuide skips the part the game already draws.
    local function objectChain(ghost, dx, dz, hit, trimGuide, prefix)
        local ox, oz = hit.x - ghost.x, hit.z - ghost.z
        local od = math.sqrt(ox*ox + oz*oz)
        ox, oz = ox / od, oz / od
        local cut = dx*ox + dz*oz
        local rx, rz = dx - ox*cut, dz - oz*cut
        local rm = math.sqrt(rx*rx + rz*rz)
        local tx, tz = 0, 0
        if rm > 1e-4 then tx, tz = rx / rm, rz / rm end
        local c0 = math.max(cut, 0)
        -- Length of the game's own Object guide line (BilliardController.updateGuide)
        local objSkip = if trimGuide then c0 * 0.9 + 0.35 else 0

        -- Measured: the object ball leaves ~2.5 deg further from the cue's tangent than the line of centres.
        -- While the game's own white guide is shown, follow it exactly so our line continues it straight.
        local cutDeg = math.deg(math.acos(math.clamp(cut, -1, 1)))
        local th = if trimGuide then 0 else math.rad(THROW_DEG) * math.min(1, cutDeg / 15)
        local tox, toz = ox * math.cos(th) - tx * math.sin(th), oz * math.cos(th) - tz * math.sin(th)

        -- Best source: the game's own white Object line. Continue from its far end, along it.
        if trimGuide then
            local gx, gz, gL = guideLine(tcf, bl:FindFirstChild("Object"), hit.x, hit.z)
            if gx and closeTo(gx, gz, ox, oz, 15) then
                tox, toz, objSkip = gx, gz, gL
            end
        end

        local text, textCol
        local skip = {[0] = true, [hit.n] = true}
        local sx, sz, cx, cz, trim = hit.x, hit.z, tox, toz, objSkip
        local label = (prefix or "") .. "Bola " .. hit.n
        local nearRail = false
        for level = 1, #CHAIN_COLS do
            local path = simPath(balls, sx, sz, cx, cz, MAX_BOUNCES, skip)
            table.insert(pred, {n = if level == 1 then hit.n else nil, pts = path})
            -- A ball sitting against the cushion rebounds straight into the cue ball (double kiss)
            local p2 = path[2]
            if level == 1 and p2 and not p2.pocket and not p2.blocked
                and math.sqrt((p2.x - path[1].x)^2 + (p2.z - path[1].z)^2) < 0.25 then
                nearRail = true
            end
            if trim > 0 then path = trimPath(path, trim) end
            local e = drawPath(tcf, path, CHAIN_COLS[level], GREEN, 3, YELLOW)
            if e.pocket then
                local sure = isSure(e)
                pktHits[level].Color = if sure then GREEN else YELLOW
                markAt(tcf, pktHits[level], e.pocket)
                if sure then
                    text, textCol = label .. " MASUK", GREEN
                else
                    text, textCol = label .. " MEPET (bisa tidak masuk)", YELLOW
                end
                break
            elseif e.blocked and level < #CHAIN_COLS then
                local b2 = e.blocked
                local nx, nz = b2.x - e.x, b2.z - e.z
                local nm = math.sqrt(nx*nx + nz*nz)
                label ..= " -> " .. b2.n
                skip[b2.n] = true
                sx, sz, cx, cz, trim = b2.x, b2.z, nx / nm, nz / nm, 0
            else
                text, textCol = label .. (if e.blocked then " nabrak bola " .. e.blocked.n else " tidak masuk"), ORANGE
                break
            end
        end
        if nearRail then
            text, textCol = text .. "  (mepet cushion: bisa nabrak cue lagi)", YELLOW
        end
        return text, textCol, {ox = ox, oz = oz, tx = tx, tz = tz, rm = rm, c0 = c0}
    end

    if hit and tB <= tW then
        local ghost = {x = cueBall.x + dx * tB, z = cueBall.z + dz * tB}
        if not gameGuide then
            seg(tcf, cueBall, ghost, CYAN, 3)
            markAt(tcf, ghostC, ghost)
        end

        local text2, col2, g = objectChain(ghost, dx, dz, hit, gameGuide)
        text, textCol = text2, col2
        local ox, oz, tx, tz, rm, c0 = g.ox, g.oz, g.tx, g.tz, g.rm, g.c0
        local cueSkip = if gameGuide then (1 - c0) * 0.6 + 0.15 else 0
        -- Best source: the game's own white Deflect line. Continue from its far end, along it.
        if gameGuide then
            local gx, gz, gL = guideLine(tcf, bl:FindFirstChild("Deflect"), ghost.x, ghost.z)
            if gx and (rm <= 1e-4 or closeTo(gx, gz, tx, tz, 25)) then
                tx, tz, cueSkip = gx, gz, gL
                if rm <= 1e-4 then rm = 1 end
            end
        end

        -- Cue ball after impact: starts along the tangent, then its roll pulls it forward (2/7 rule)
        local V = CUE_IMPACT_SPEED
        -- Straight lines only (user preference): no 2/7 roll bend, the cue ball keeps the tangent
        local dv = if STRAIGHT_LINES then 0 else FOLLOW * c0 * V
        local T = dv / SLIDE_DECEL
        local cuePts = {{x = ghost.x, z = ghost.z}}
        -- Run straight along the game's white deflect line (the tangent) to its end, then start bending,
        -- so our line continues it instead of starting off to one side
        local bx, bz = ghost.x, ghost.z
        if cueSkip > 0 and rm > 1e-4 then
            local L = math.min(cueSkip, (wallDist(ghost.x, ghost.z, tx, tz)))
            bx, bz = ghost.x + tx * L, ghost.z + tz * L
            table.insert(cuePts, {x = bx, z = bz})
        end
        local lx, lz = bx, bz
        for i = 1, (if T > 0 then 8 else 0) do
            local t = T * i / 8
            local px = bx + tx * rm * V * t + ox * 0.5 * SLIDE_DECEL * t * t
            local pz = bz + tz * rm * V * t + oz * 0.5 * SLIDE_DECEL * t * t
            if math.abs(px) > HalfX - BallRadius or math.abs(pz) > HalfZ - BallRadius then break end
            table.insert(cuePts, {x = px, z = pz})
            lx, lz = px, pz
        end
        local fx, fz = tx * rm * V + ox * dv, tz * rm * V + oz * dv
        local fm = math.sqrt(fx*fx + fz*fz)
        if fm > 1e-4 then
            local rest = simPath(balls, lx, lz, fx / fm, fz / fm, MAX_BOUNCES, {[0] = true, [hit.n] = true})
            for i = 2, #rest do table.insert(cuePts, rest[i]) end
        end
        local full = {{x = cueBall.x, z = cueBall.z}}
        for _, p in cuePts do table.insert(full, p) end
        table.insert(pred, {n = 0, pts = full})
        local cueEnd = drawPath(tcf, trimPath(cuePts, cueSkip), BLUE, RED, 2)
        if cueEnd.pocket then
            markAt(tcf, scratchC, cueEnd.pocket)
            text, textCol = text .. "  |  AWAS SCRATCH", RED
        end
    else
        local path = simPath(balls, cueBall.x, cueBall.z, dx, dz, MAX_BOUNCES + 1, {[0] = true})
        table.insert(pred, {n = 0, pts = path})
        -- The game's white line has a maximum length, so start exactly where its ghost sits
        local full = path
        local cueEnd = path[#path]
        if gameGuide then
            local g = tcf:PointToObjectSpace(gGhost.Position)
            local shown = (g.X - cueBall.x) * dx + (g.Z - cueBall.z) * dz
            path = trimPath(path, math.clamp(shown, 0, tW))
        end
        drawPath(tcf, path, CYAN, RED, 3)
        if cueEnd.pocket then
            markAt(tcf, scratchC, cueEnd.pocket)
            text, textCol = "AWAS SCRATCH", RED
        elseif cueEnd.blocked and #full >= 2 then
            -- Kick: cue ball comes off a cushion into a ball
            local a = full[#full - 1]
            local kx, kz = cueEnd.x - a.x, cueEnd.z - a.z
            local km = math.sqrt(kx*kx + kz*kz)
            if km > 1e-4 then
                text, textCol = objectChain(cueEnd, kx / km, kz / km, cueEnd.blocked, false, "Kick: ")
            end
        end
    end

    for i, pk in Pockets do markAt(tcf, pDots[i], pk) end

    local vp = Camera.ViewportSize
    status.Position = Vector2.new(vp.X / 2, vp.Y * 0.2)
    status.Text = text .. (if gameGuide then "  (tarik power: jalur persis)" else "")
    status.Color = textCol
    status.Visible = true
end

local lastErrAt, lastErr = -100, ""
local RENDER_NAME = (if hasDrawing then "Drawing" else "GUI") .. (if IS_MOBILE then ", mobile" else "")
local conn = RunService.RenderStepped:Connect(function()
    Camera = workspace.CurrentCamera
    hideAll()
    li = 0
    if STATE.alive() then
        applyScale()
        local ok, err = pcall(update)
        if not ok then
            lastErr = tostring(err)
            if os.clock() - lastErrAt > 5 then
                lastErrAt = os.clock()
                warn("[BilliardESP] " .. lastErr)
            end
        end
        -- Diagnostic line: always for the first 15 s, afterwards only while something is wrong
        local msg, col
        if not ok then
            msg, col = "Billiard ESP ERROR: " .. string.sub(lastErr, 1, 140), Color3.fromRGB(255, 80, 80)
        elseif diagReason ~= "" and (os.clock() < diagUntil or not diagQuiet) then
            msg, col = "Billiard ESP aktif - " .. diagReason, Color3.fromRGB(200, 200, 200)
        elseif os.clock() < diagUntil then
            msg, col = "Billiard ESP aktif (" .. RENDER_NAME .. ")", Color3.fromRGB(120, 255, 120)
        end
        if msg then
            local vp = Camera.ViewportSize
            diag.Text = msg
            diag.Color = col
            diag.Position = Vector2.new(vp.X / 2, vp.Y * 0.90)
            diag.Visible = true
        end
    end
    flushAll()
end)

local function cleanup()
    conn:Disconnect()
    for _, c in evConns do c:Disconnect() end
    for _, o in objs do pcall(function() o:Remove() end) end
    if guiRoot then guiRoot:Destroy() end
    if genv.__bespCleanup == cleanup then genv.__bespCleanup = nil end
end
genv.__bespCleanup = cleanup
STATE.onCleanup(cleanup)

print("[BilliardESP] loaded (" .. RENDER_NAME .. ")")
-- Native Roblox notification: visible on every device even if drawing fails
pcall(function()
    game:GetService("StarterGui"):SetCore("SendNotification", {
        Title = "Billiard ESP", Text = "Aktif (" .. RENDER_NAME .. ")", Duration = 5,
    })
end)
