local STATE = STATE or {
    alive = function() return true end,
    onCleanup = function() end,
}

local RunService = game:GetService("RunService")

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
        local t = math.clamp((p.x - px) * dx + (p.z - pz) * dz, 0, maxT)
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

local MAX_L = 32
-- Shadows are created first so they render underneath the coloured lines
local dShadow = {}
for i = 1, MAX_L do
    local l = track(Drawing.new("Line"))
    l.Color = Color3.new(0, 0, 0)
    l.Visible = false
    dShadow[i] = l
end
local dLines = {}
for i = 1, MAX_L do
    local l = track(Drawing.new("Line"))
    l.Thickness = 2
    l.Visible = false
    dLines[i] = l
end

local pDots = {}
for i = 1, #Pockets do
    local c = track(Drawing.new("Circle"))
    c.Radius = 7
    c.Thickness = 2
    c.Filled = false
    c.Color = Color3.fromRGB(80, 220, 80)
    c.Visible = false
    pDots[i] = c
end

local pktHits = {}
for i = 1, 3 do
    local c = track(Drawing.new("Circle"))
    c.Radius = 16
    c.Thickness = 4
    c.Filled = false
    c.Color = Color3.new(0, 1, 0)
    c.Visible = false
    pktHits[i] = c
end

local scratchC = track(Drawing.new("Circle"))
scratchC.Radius = 16
scratchC.Thickness = 4
scratchC.Filled = false
scratchC.Color = Color3.new(1, 0, 0)
scratchC.Visible = false

local ghostC = track(Drawing.new("Circle"))
ghostC.Radius = 10
ghostC.Thickness = 3
ghostC.Filled = false
ghostC.Color = Color3.fromRGB(0, 255, 255)
ghostC.Visible = false

local status = track(Drawing.new("Text"))
status.Size = 34
status.Center = true
status.Outline = true
status.Visible = false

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

local conn = RunService.RenderStepped:Connect(function()
    if not STATE.alive() then hideAll() return end
    Camera = workspace.CurrentCamera
    hideAll()
    li = 0

    local bl = workspace:FindFirstChild("BilliardLocal")
    local cue = bl and bl:FindFirstChild("BilliardCue")
    if not cue or cue.Transparency >= 1 then return end

    local model = activeTable(cue)
    if not model then return end
    local tcf, balls = readTable(model)
    if not tcf then return end

    local cueBall
    for _, b in balls do if b.n == 0 then cueBall = b break end end
    if not cueBall then return end

    -- Exact aim comes from the game's own guide parts; the cue mesh is offset by a degree or two
    local dx, dz
    local gLine, gGhost = bl:FindFirstChild("Line"), bl:FindFirstChild("Ghost")
    local gameGuide = gGhost ~= nil and gGhost.Transparency < 1
    if gLine and gLine.Transparency < 1 and gLine.Size.Z > 0.02 then
        local v = tcf:VectorToObjectSpace(gLine.CFrame.LookVector)
        dx, dz = v.X, v.Z
    elseif gGhost and gGhost.Transparency < 1 then
        local g = tcf:PointToObjectSpace(gGhost.Position)
        dx, dz = g.X - cueBall.x, g.Z - cueBall.z
    else
        local tip = tcf:PointToObjectSpace(cue.CFrame:PointToWorldSpace(CUE_TIP))
        local butt = tcf:PointToObjectSpace(cue.CFrame:PointToWorldSpace(CUE_BUTT))
        dx, dz = tip.X - butt.X, tip.Z - butt.Z
        local toBallX, toBallZ = cueBall.x - tip.X, cueBall.z - tip.Z
        local mm = math.sqrt(dx*dx + dz*dz)
        if mm < 1e-4 or math.abs(toBallX * dz - toBallZ * dx) / mm > 0.2 then return end
    end
    local m = math.sqrt(dx*dx + dz*dz)
    if m < 1e-4 then return end
    dx, dz = dx / m, dz / m

    local hit, tB = castBalls(balls, cueBall.x, cueBall.z, dx, dz, {[0] = true})
    local tW = wallDist(cueBall.x, cueBall.z, dx, dz)
    local text, textCol = "Tidak kena bola", WHITE
    local pred = {}
    getgenv().__bespPred = pred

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

        -- Measured: the object ball leaves ~2.5 deg further from the cue's tangent than the line of centres
        local cutDeg = math.deg(math.acos(math.clamp(cut, -1, 1)))
        local th = math.rad(THROW_DEG) * math.min(1, cutDeg / 15)
        local tox, toz = ox * math.cos(th) - tx * math.sin(th), oz * math.cos(th) - tz * math.sin(th)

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

        -- Cue ball after impact: starts along the tangent, then its roll pulls it forward (2/7 rule)
        local V = CUE_IMPACT_SPEED
        local dv = FOLLOW * c0 * V
        local T = dv / SLIDE_DECEL
        local cuePts = {{x = ghost.x, z = ghost.z}}
        local lx, lz = ghost.x, ghost.z
        for i = 1, 8 do
            local t = T * i / 8
            local px = ghost.x + tx * rm * V * t + ox * 0.5 * SLIDE_DECEL * t * t
            local pz = ghost.z + tz * rm * V * t + oz * 0.5 * SLIDE_DECEL * t * t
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
    status.Text = text
    status.Color = textCol
    status.Visible = true
end)

STATE.onCleanup(function()
    conn:Disconnect()
    for _, o in objs do pcall(function() o:Remove() end) end
end)

print("[BilliardESP] loaded")
