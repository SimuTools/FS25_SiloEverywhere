SiloEverywhereSyncEvent = {}
local SiloEverywhereSyncEvent_mt = Class(SiloEverywhereSyncEvent, Event)

InitEventClass(SiloEverywhereSyncEvent, "SiloEverywhereSyncEvent")

function SiloEverywhereSyncEvent.emptyNew()
    return Event.new(SiloEverywhereSyncEvent_mt)
end

function SiloEverywhereSyncEvent.new()
    return SiloEverywhereSyncEvent.emptyNew()
end

function SiloEverywhereSyncEvent:writeStream(streamId, connection)
    local list = {}
    for _, cell in pairs(SiloEverywhere.cells) do
        if #list >= SiloEverywhere.SYNC_MAX_CELLS then
            break
        end
        list[#list + 1] = cell
    end

    streamWriteUInt16(streamId, #list)
    for _, cell in ipairs(list) do
        streamWriteInt16(streamId, cell.ix)
        streamWriteInt16(streamId, cell.iz)
        streamWriteUInt8(streamId, math.floor(cell.v * 255 + 0.5))
        streamWriteUInt8(streamId, cell.state)
        streamWriteUInt16(streamId, math.min(65535, math.floor(cell.ferm)))
        streamWriteUInt16(streamId, math.min(65535, math.floor(cell.level)))
    end
end

function SiloEverywhereSyncEvent:readStream(streamId, connection)
    local list = {}
    local count = streamReadUInt16(streamId)
    for i = 1, count do
        local ix = streamReadInt16(streamId)
        local iz = streamReadInt16(streamId)
        local v = streamReadUInt8(streamId) / 255
        local state = streamReadUInt8(streamId)
        local ferm = streamReadUInt16(streamId)
        local level = streamReadUInt16(streamId)
        list[i] = { ix = ix, iz = iz, v = v, state = state, ferm = ferm, level = level }
    end
    self.list = list
    self:run(connection)
end

function SiloEverywhereSyncEvent:run(connection)
    if g_server == nil and self.list ~= nil then
        SiloEverywhere.applySnapshot(self.list)
    end
end

SiloEverywhereActionEvent = {}
local SiloEverywhereActionEvent_mt = Class(SiloEverywhereActionEvent, Event)

InitEventClass(SiloEverywhereActionEvent, "SiloEverywhereActionEvent")

function SiloEverywhereActionEvent.emptyNew()
    return Event.new(SiloEverywhereActionEvent_mt)
end

function SiloEverywhereActionEvent.new(ix, iz, action)
    local self = SiloEverywhereActionEvent.emptyNew()
    self.ix = ix
    self.iz = iz
    self.action = action
    return self
end

function SiloEverywhereActionEvent:writeStream(streamId, connection)
    streamWriteInt16(streamId, self.ix)
    streamWriteInt16(streamId, self.iz)
    streamWriteUInt8(streamId, self.action == "cover" and 1 or 2)
end

function SiloEverywhereActionEvent:readStream(streamId, connection)
    self.ix = streamReadInt16(streamId)
    self.iz = streamReadInt16(streamId)
    self.action = streamReadUInt8(streamId) == 1 and "cover" or "open"
    self:run(connection)
end

function SiloEverywhereActionEvent:run(connection)
    if g_server ~= nil and not connection:getIsServer() then
        SiloEverywhere.requestAction(SiloEverywhere.cellKey(self.ix, self.iz), self.action, connection)
    end
end

SiloEverywhereMessageEvent = {}
local SiloEverywhereMessageEvent_mt = Class(SiloEverywhereMessageEvent, Event)

InitEventClass(SiloEverywhereMessageEvent, "SiloEverywhereMessageEvent")

function SiloEverywhereMessageEvent.emptyNew()
    return Event.new(SiloEverywhereMessageEvent_mt)
end

function SiloEverywhereMessageEvent.new(key, a, b, text)
    local self = SiloEverywhereMessageEvent.emptyNew()
    self.key = key
    self.a = a
    self.b = b
    self.text = text
    return self
end

function SiloEverywhereMessageEvent:writeStream(streamId, connection)
    streamWriteString(streamId, self.key)
    streamWriteInt32(streamId, self.a)
    streamWriteInt32(streamId, self.b)
    streamWriteString(streamId, self.text)
end

function SiloEverywhereMessageEvent:readStream(streamId, connection)
    self.key = streamReadString(streamId)
    self.a = streamReadInt32(streamId)
    self.b = streamReadInt32(streamId)
    self.text = streamReadString(streamId)
    self:run(connection)
end

function SiloEverywhereMessageEvent:run(connection)
    if g_server == nil then
        SiloEverywhere.showMessage(self.key, self.a, self.b, self.text)
    end
end
