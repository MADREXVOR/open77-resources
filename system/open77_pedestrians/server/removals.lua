-- Removals go out as a trickle, not as a burst.
--
-- When a player travels fast or teleports, everything the schedulers had around them is retired in
-- one pass: a hundred bodies and more. Clients were seen to crash inside the game's own entity
-- removal right after such a burst (Cyberpunk2077.exe+0x39067D2, reading a freed entity). A removal
-- is queued here instead, and `drain`, called every REMOVAL_TICK_MS, works the queue `perTick` at a
-- time, or faster when more is waiting than `backlogS` would clear, so the queue cannot grow without
-- end on a full server.
--
-- A player whose position jumps further than `jumpM` leaves an area behind while its game swaps
-- worlds. The bodies it had loaded there (`areaM` round the place it left) wait `holdS`; bodies
-- elsewhere are not held, so one teleport does not stop a whole server's removals.
--
-- This spreads the load the crash was seen under. It does not repair the crash itself.

Open77PedestrianRemovals = {}
Open77PedestrianRemovals.__index = Open77PedestrianRemovals

-- config: perTick, tickMs, backlogS, jumpM, holdS, areaM (perTick 0: remove at once)
-- api: now() in seconds, remove(id), position(id) -> x, y, bucket or nil
function Open77PedestrianRemovals.new(config, api)
    return setmetatable({ config = config, api = api, queue = {}, queued = {}, last = {}, areas = {} },
        Open77PedestrianRemovals)
end

-- Queues one NPC. Returns what the platform's remove returns: true when it will be (or was) removed.
function Open77PedestrianRemovals:remove(id)
    if id == nil then return false end
    if self.config.perTick <= 0 then return self.api.remove(id) end
    local key = tostring(id)
    if self.queued[key] then return true end
    self.queued[key] = true
    local x, y, bucket = self.api.position(id)
    self.queue[#self.queue + 1] = { id = id, key = key, x = x, y = y, bucket = bucket or 0 }
    return true
end

-- Whether an NPC is waiting here: its owner has let it go, so it no longer counts as one of the crowd.
function Open77PedestrianRemovals:waiting(id)
    return self.queued[tostring(id)] == true
end

function Open77PedestrianRemovals:count() return #self.queue end

-- The players' rows of one pass (id, x, y, bucket): notices the ones that jumped since the last pass.
function Open77PedestrianRemovals:players(rows)
    local config, now, last = self.config, self.api.now(), {}
    for _, row in ipairs(rows) do
        local was = self.last[row.id]
        if was and config.holdS > 0 then
            local dx, dy = row.x - was.x, row.y - was.y
            if dx * dx + dy * dy > config.jumpM * config.jumpM then
                self.areas[#self.areas + 1] = { x = was.x, y = was.y, bucket = was.bucket, till = now + config.holdS }
            end
        end
        last[row.id] = { x = row.x, y = row.y, bucket = row.bucket or 0 }
    end
    -- A player who left is forgotten with the old table: the next one with that id has not jumped.
    self.last = last
end

function Open77PedestrianRemovals:held(entry)
    if not entry.x then return false end
    local reach = self.config.areaM * self.config.areaM
    for _, area in ipairs(self.areas) do
        local dx, dy = entry.x - area.x, entry.y - area.y
        if area.bucket == entry.bucket and dx * dx + dy * dy <= reach then return true end
    end
    return false
end

-- One tick of the queue. Returns how many were removed.
function Open77PedestrianRemovals:drain()
    local config, now = self.config, self.api.now()
    local areas = {}
    for _, area in ipairs(self.areas) do
        if area.till > now then areas[#areas + 1] = area end
    end
    self.areas = areas
    if #self.queue == 0 then return 0 end
    local allowed = math.max(config.perTick, math.ceil(#self.queue * config.tickMs / (config.backlogS * 1000)))
    local kept, done = {}, 0
    for _, entry in ipairs(self.queue) do
        if done < allowed and not self:held(entry) then
            done = done + 1
            self.queued[entry.key] = nil
            pcall(self.api.remove, entry.id)
        else
            kept[#kept + 1] = entry
        end
    end
    self.queue = kept
    return done
end
