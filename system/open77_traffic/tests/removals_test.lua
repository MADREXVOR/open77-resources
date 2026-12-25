-- Retired cars and drivers leave as a trickle (server/removals.lua).
-- Standalone: lua tests/removals_test.lua (Lua 5.4, from the resource directory).
local passed, failed = 0, 0
local function check(ok, what)
    if ok then passed = passed + 1 else failed = failed + 1; print("FAIL: " .. what) end
end

dofile("server/removals.lua")
local gone
local function new(perTick)
    gone = {}
    return TrafficRemovals.new({ perTick = perTick, tickMs = 100, backlogS = 10 }, {
        npcs = function(id) gone[#gone + 1] = "npc" .. id; return true end,
        vehicles = function(id)
            if id == 13 then error("a refusal costs that removal, not the queue") end
            gone[#gone + 1] = "car" .. id
            return true
        end,
    })
end

local r = new(3)
for id = 1, 10 do r:add("npcs", id); check(r:add("vehicles", id) == true, "accepted") end
r:add("npcs", 1)
check(#gone == 0 and r:count() == 20, "a burst of ten pairs is queued once each")
check(r:drain() == 3 and gone[1] == "npc1" and gone[2] == "car1" and gone[3] == "npc2", "three a tick, a driver before its car")
for _ = 1, 6 do r:drain() end
check(#gone == 20 and r:count() == 0, "all gone")
r:add("vehicles", 13); r:add("vehicles", 14); r:drain()
check(gone[#gone] == "car14", "one failure does not stop the rest")
for id = 100, 1099 do r:add("npcs", id) end
check(r:drain() == 10, "a long queue goes faster")
r = new(0)
r:add("vehicles", 1)
check(#gone == 1 and r:count() == 0, "perTick 0: removed at once")

print(("removals: %d passed, %d failed"):format(passed, failed))
assert(failed == 0)
