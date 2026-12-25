-- Cars and drivers the population retires leave as a trickle, not as a burst: a burst of removals
-- round one player is what clients were seen to crash after, inside the game's own entity removal
-- (see open77_pedestrians/server/removals.lua). `drain` works the queue `perTick` at a time, or
-- faster when more is waiting than `backlogS` would clear. The reset command and the resource's own
-- stop do not come here: they remove at once.

TrafficRemovals = {}
TrafficRemovals.__index = TrafficRemovals

-- config: perTick, tickMs, backlogS (perTick 0: remove at once)
-- remove: { npcs = function(id), vehicles = function(id) }
function TrafficRemovals.new(config, remove)
    return setmetatable({ config = config, remove = remove, queue = {}, queued = {} }, TrafficRemovals)
end

-- Queues one removal; a car queued after its driver leaves after it.
function TrafficRemovals:add(kind, id)
    if self.config.perTick <= 0 then return self.remove[kind](id) end
    local key = kind .. ":" .. tostring(id)
    if self.queued[key] then return true end
    self.queued[key] = true
    self.queue[#self.queue + 1] = { kind = kind, id = id, key = key }
    return true
end

function TrafficRemovals:count() return #self.queue end

function TrafficRemovals:drain()
    local size = #self.queue
    if size == 0 then return 0 end
    local config = self.config
    local allowed = math.max(config.perTick, math.ceil(size * config.tickMs / (config.backlogS * 1000)))
    local kept = {}
    for index, entry in ipairs(self.queue) do
        if index <= allowed then
            self.queued[entry.key] = nil
            pcall(self.remove[entry.kind], entry.id)
        else
            kept[#kept + 1] = entry
        end
    end
    self.queue = kept
    return math.min(allowed, size)
end
