-- Removals leave as a trickle (server/removals.lua), and server/main.lua sends its own through it.
-- Standalone: lua tests/removals_test.lua (Lua 5.4, from the resource directory).
local passed, failed = 0, 0
local function check(ok, what)
    if ok then passed = passed + 1 else failed = failed + 1; print("FAIL: " .. what) end
end

dofile("server/removals.lua")
local now, gone, at = 100, {}, {}
local function new(over)
    local config = { perTick = 3, tickMs = 100, backlogS = 10, jumpM = 500, holdS = 8, areaM = 200 }
    for key, value in pairs(over or {}) do config[key] = value end
    gone, at = {}, {}
    return Open77PedestrianRemovals.new(config, {
        now = function() return now end,
        remove = function(id) gone[#gone + 1] = id; return true end,
        position = function(id) local p = at[id]; if p then return p.x, p.y, p.bucket end end,
    })
end

local r = new()
for id = 1, 26 do check(r:remove(id) == true, "a removal is accepted") end
check(#gone == 0 and r:count() == 26, "a burst of 26 is queued, nothing removed yet")
check(r:waiting(1) and r:waiting("1") and not r:waiting(99), "waiting, whichever type the id has")
r:remove(1)
check(r:count() == 26, "asked twice, queued once")
r:drain()
check(#gone == 3 and gone[1] == 1 and gone[3] == 3 and not r:waiting(1), "three a tick, in order")
for _ = 1, 9 do r:drain() end
check(#gone == 26 and r:count() == 0, "all gone within nine ticks")

r = new()
for id = 1, 3000 do r:remove(id) end
local ticks = 0
while r:count() > 300 and ticks < 1000 do r:drain(); ticks = ticks + 1 end
check(ticks <= 300, "a long queue goes faster, it cannot grow without end (" .. ticks .. " ticks)")

r = new({ perTick = 0 })
r:remove(5)
check(#gone == 1 and r:count() == 0, "perTick 0: removed at once")

-- a teleport: the place left behind is held, the rest of the server is not
r = new()
at[1], at[2], at[3], at[4] = { x = 10, y = 0, bucket = 0 }, { x = 3000, y = 0, bucket = 0 }, { x = 10, y = 0, bucket = 1 }, nil
r:players({ { id = 7, x = 0, y = 0, bucket = 0 } })
r:players({ { id = 7, x = 300, y = 0, bucket = 0 } })
check(#r.areas == 0, "300 m between two passes is no jump")
r:players({ { id = 7, x = 0, y = 0, bucket = 0 } })
r:players({ { id = 7, x = 4000, y = 0, bucket = 0 } })
for id = 1, 4 do r:remove(id) end
r:drain()
check(#gone == 3 and r:waiting(1), "held where the player left; elsewhere, in another bucket and without a position it goes on")
now = now + 7; r:drain()
check(r:waiting(1), "still held after 7 s")
now = now + 1.1; r:drain()
check(not r:waiting(1) and #gone == 4, "gone after 8 s")
r:players({}); r:players({ { id = 7, x = 0, y = 0, bucket = 0 } })
check(#r.areas == 0, "a player who left and came back has not jumped")

-- server/main.lua: its schedulers' removals go through the queue, and a queued NPC is out of the read
local captured, threads = nil, {}
local rows, removed = {}, {}
GetConvar = function(_, default) return default end
GetConvarInt, GetConvarBool = GetConvar, GetConvar
GetCurrentResourceName = function() return "open77_pedestrians" end
GetInvokingResource = function() end
AddEventHandler, RegisterNetEvent, RegisterCommand = function() end, function() end, function() end
CreateThread = function(fn) threads[#threads + 1] = coroutine.create(fn) end
Wait = function(ms) coroutine.yield(ms) end
exports = function() end
Open77 = {
    time = { monotonic = function() return now end },
    players = { positions = function() return {} end, getLifeState = function() end },
    ready = { isReady = function() return true end },
    environment = { getState = function() end },
    animations = { get = function() end },
    npcs = { ai = {}, damage = {}, flags = { alive = 1 }, tasks = {},
        get = function(id) return { id = id, x = 0, y = 0, z = 0 } end,
        all = function() return rows end,
        remove = function(id) removed[#removed + 1] = id; return true end },
}
dofile("server/config.lua")
dofile("server/seatguard.lua")
dofile("server/exclusions.lua")
Open77PedestrianScheduler = { new = function(_, _, api) captured = api; return {} end }
Open77CrowdScheduler = { new = function() return {} end }
dofile("server/main.lua")
rows = { { id = 1 }, { id = 2 }, { id = 3 }, { id = 4 }, { id = 5 } }
for id = 1, 4 do captured.remove(id) end
check(#removed == 0, "main.lua queues them")
local left = captured.npcs()
check(#left == 1 and left[1].id == 5, "a queued NPC is out of the full read")
Open77.npcs.positions = function()
    local flat, count = {}, 0
    for id = #removed + 1, 5 do
        count = count + 1
        for _, value in ipairs({ id, id * 10, 0, 0, 0, 1, 0 }) do flat[#flat + 1] = value end
    end
    return flat, count
end
left = captured.npcs()
check(#left == 1 and left[1].id == 5 and left[1].x == 50, "and out of the flat read")
local drain = threads[#threads]
coroutine.resume(drain); coroutine.resume(drain)
check(#removed == 3, "its thread removes three a tick")
check(#captured.npcs() == 1, "the fourth still waits, still left out")

print(("removals: %d passed, %d failed"):format(passed, failed))
assert(failed == 0)
