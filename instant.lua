local STATE = STATE

local genv = getgenv()
genv.__ifd = genv.__ifd or { fishCount = 0, digCount = 0 }
local S = genv.__ifd

local FISH_RARITY = {Basic=5,Common=6,Uncommon=7,Rare=8,Epic=9,Legendary=10,Mythical=13,Secret=25}
local DIG_RARITY = {Basic=5,Common=6,Uncommon=7,Rare=8,Epic=9,Legendary=10,Mythical=13,Secret=25,Prestigious=50,Exclusive=5,Limited=5}
local HIT_DELAY = 0.26

local Players = game:GetService("Players")
local LP = Players.LocalPlayer

local fishEnabled = false
local digEnabled = false
local fishToggleRef, digToggleRef

local function findTool(soundName)
    local function check(c)
        if not c then return nil end
        for _, t in c:GetChildren() do
            if t:IsA("Tool") then
                local h = t:FindFirstChild("Handle")
                if h and h:FindFirstChild(soundName) then return t end
            end
        end
    end
    return check(LP.Character) or check(LP:FindFirstChild("Backpack"))
end

local function equipTool(tool)
    if not tool then return false end
    local char = LP.Character
    if not char then return false end
    local hum = char:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health <= 0 then return false end
    if tool.Parent ~= char then
        hum:EquipTool(tool)
        task.wait(0.3)
    end
    return tool.Parent == LP.Character
end

local function cleanStaleConns(remote)
    for _, c in getconnections(remote.OnClientEvent) do
        if c.Function ~= nil then c:Disconnect() end
    end
end

local function fishLoop()
    local rod = findTool("_AlertFishSound")
    if not rod then WindUI:Notify({Title="Fish",Content="Rod tidak ditemukan!",Duration=3,Icon="alert-circle"}) return end
    local remote = rod:FindFirstChild("RemoteEvent")
    if not remote then return end
    equipTool(rod)
    cleanStaleConns(remote)

    remote:FireServer("Cancel")
    remote:FireServer("SetAutoFishing", false)
    task.wait(1)

    while fishEnabled and STATE.alive() do
        if not LP.Character or not LP.Character:FindFirstChildOfClass("Humanoid") or LP.Character:FindFirstChildOfClass("Humanoid").Health <= 0 then
            task.wait(1) continue
        end
        if rod.Parent ~= LP.Character then equipTool(rod) end
        cleanStaleConns(remote)

        local phase = "cast"
        local rarity = nil
        local debounce = 1

        local conn = remote.OnClientEvent:Connect(function(a, b)
            if a == "CastApproved" and phase == "cast" then
                phase = "cast_ok"
            elseif a == "Start" and typeof(b) == "string" then
                rarity = b
                phase = "hitting"
            elseif a == "CompleteFishing" and (phase == "wait_complete" or phase == "hitting") then
                phase = "complete"
            elseif a == "RewardRevealed" then
                if typeof(b) == "number" then debounce = b end
                phase = "done"
            elseif a == "ForceStop" or a == "Cancel" then
                phase = "fail"
            end
        end)

        remote:FireServer("RequestCast")

        local t = os.clock()
        while phase == "cast" and fishEnabled and STATE.alive() and os.clock()-t < 5 do task.wait() end

        if phase == "cast_ok" then
            task.wait(0.5)
            remote:FireServer("CastMarkerReached")

            t = os.clock()
            while phase ~= "hitting" and phase ~= "done" and phase ~= "fail" and fishEnabled and STATE.alive() and os.clock()-t < 15 do task.wait() end
        end

        if rarity and phase == "hitting" then
            local hits = FISH_RARITY[rarity] or 5
            for i = 1, hits do
                if not fishEnabled or not STATE.alive() or phase ~= "hitting" then break end
                remote:FireServer("Hit")
                if i < hits then task.wait(HIT_DELAY) end
            end
            if fishEnabled and STATE.alive() and phase == "hitting" then
                remote:FireServer("BarFilled")
                phase = "wait_complete"
            end

            t = os.clock()
            while phase ~= "done" and phase ~= "fail" and fishEnabled and STATE.alive() and os.clock()-t < 10 do task.wait() end
        end

        conn:Disconnect()

        if phase == "done" then
            remote:FireServer("FinishFishing")
            S.fishCount += 1
            WindUI:Notify({Title="Fish #"..S.fishCount,Content=tostring(rarity),Duration=2,Icon="fish"})
            task.wait(1.1)
        else
            remote:FireServer("Cancel")
            task.wait(1.5)
        end
    end

    remote:FireServer("Cancel")
end

local function digLoop()
    local shovel = findTool("Digging")
    if not shovel then WindUI:Notify({Title="Dig",Content="Shovel tidak ditemukan!",Duration=3,Icon="alert-circle"}) return end
    local handle = shovel:FindFirstChild("Handle")
    if not handle or not handle:FindFirstChild("Digging") or not handle.Digging:IsA("Sound") then return end
    local remote = shovel:FindFirstChild("RemoteEvent")
    if not remote then return end
    equipTool(shovel)
    cleanStaleConns(remote)

    remote:FireServer("Cancel")
    remote:FireServer("SetAutoDigging", false)
    task.wait(1)

    while digEnabled and STATE.alive() do
        if not LP.Character or not LP.Character:FindFirstChildOfClass("Humanoid") or LP.Character:FindFirstChildOfClass("Humanoid").Health <= 0 then
            task.wait(1) continue
        end
        if shovel.Parent ~= LP.Character then equipTool(shovel) end
        cleanStaleConns(remote)

        local hum = LP.Character:FindFirstChildOfClass("Humanoid")
        local floor = hum and hum.FloorMaterial or Enum.Material.Ground

        local phase = "activate"
        local rarity = nil
        local debounce = 1

        local conn = remote.OnClientEvent:Connect(function(a, b)
            if a == "Start" and typeof(b) == "string" and phase == "activate" then
                rarity = b
                phase = "hitting"
            elseif a == "CompleteDigging" and (phase == "wait_complete" or phase == "hitting") then
                phase = "complete"
            elseif a == "RewardRevealed" then
                if typeof(b) == "number" then debounce = b end
                phase = "done"
            elseif a == "ForceStop" or a == "Failed" then
                phase = "fail"
            end
        end)

        remote:FireServer("Activated", floor)

        local t = os.clock()
        while not rarity and digEnabled and STATE.alive() and os.clock()-t < 10 do task.wait() end

        if rarity and phase == "hitting" then
            local hits = DIG_RARITY[rarity] or 5
            for i = 1, hits do
                if not digEnabled or not STATE.alive() or phase ~= "hitting" then break end
                remote:FireServer("Hit")
                if i < hits then task.wait(HIT_DELAY) end
            end
            if digEnabled and STATE.alive() and phase == "hitting" then
                remote:FireServer("BarFilled")
                phase = "wait_complete"
            end

            t = os.clock()
            while phase ~= "done" and phase ~= "fail" and digEnabled and STATE.alive() and os.clock()-t < 10 do task.wait() end
        end

        conn:Disconnect()

        if phase == "done" then
            remote:FireServer("FinishDigging")
            S.digCount += 1
            WindUI:Notify({Title="Dig #"..S.digCount,Content=tostring(rarity),Duration=2,Icon="pickaxe"})
            task.wait(1.1)
        else
            remote:FireServer("Cancel")
            task.wait(1.5)
        end
    end

    remote:FireServer("Cancel")
end

local WindUI = loadstring(game:HttpGet("https://github.com/Footagesus/WindUI/releases/latest/download/main.lua"))()

local Window = WindUI:CreateWindow({
    Title = "Instant F&D",
    Icon = "zap",
    Author = "MCP",
    Size = UDim2.fromOffset(420, 320),
    ToggleKey = Enum.KeyCode.RightControl,
    Theme = "Dark",
})

local Tab = Window:Tab({ Title = "Main", Icon = "zap" })

fishToggleRef = Tab:Toggle({
    Title = "Auto Fish",
    Icon = "fish",
    Desc = "0.26s/hit | skip cast anim | 1.1s cycle gap",
    Value = false,
    Callback = function(v)
        fishEnabled = v
        if v then
            digEnabled = false
            if digToggleRef then pcall(function() digToggleRef:Set(false) end) end
            task.spawn(fishLoop)
            WindUI:Notify({Title="Fish",Content="Started — pastikan di dekat air!",Duration=3,Icon="fish"})
        else
            WindUI:Notify({Title="Fish",Content="Stopped | Total: "..S.fishCount,Duration=2,Icon="circle-stop"})
        end
    end,
})

digToggleRef = Tab:Toggle({
    Title = "Auto Dig",
    Icon = "pickaxe",
    Desc = "0.26s/hit | skip anim | 1.1s cycle gap",
    Value = false,
    Callback = function(v)
        digEnabled = v
        if v then
            fishEnabled = false
            if fishToggleRef then pcall(function() fishToggleRef:Set(false) end) end
            task.spawn(digLoop)
            WindUI:Notify({Title="Dig",Content="Started",Duration=2,Icon="pickaxe"})
        else
            WindUI:Notify({Title="Dig",Content="Stopped | Total: "..S.digCount,Duration=2,Icon="circle-stop"})
        end
    end,
})

Tab:Button({
    Title = "Reset Counter",
    Icon = "rotate-ccw",
    Callback = function()
        S.fishCount = 0
        S.digCount = 0
        WindUI:Notify({Title="Reset",Content="Counter direset ke 0",Duration=2})
    end,
})

STATE.onCleanup(function()
    fishEnabled = false
    digEnabled = false
    pcall(function() WindUI:Destroy() end)
end)

WindUI:Notify({
    Title = "Instant F&D v7",
    Content = "RightControl toggle | fastest server rate",
    Duration = 3,
    Icon = "check",
})
