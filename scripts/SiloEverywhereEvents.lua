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
    -- over the limit: real heap cells first, thin fringe cells only while there is room
    local max = SiloEverywhere.SYNC_MAX_CELLS
    local list, fringe = {}, {}
    for _, cell in pairs(SiloEverywhere.cells) do
        if cell.state ~= SiloEverywhere.STATE_OPEN or cell.level >= SiloEverywhere.FRINGE_LEVEL then
            if #list < max then
                list[#list + 1] = cell
            end
        elseif #fringe < max then
            fringe[#fringe + 1] = cell
        end
    end
    for _, cell in ipairs(fringe) do
        if #list >= max then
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
        streamWriteUIntN(streamId, cell.o or 0, FillTypeManager.SEND_NUM_BITS)
    end
    SiloEverywhereFrames.writeStream(streamId)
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
        local output = streamReadUIntN(streamId, FillTypeManager.SEND_NUM_BITS)
        list[i] = { ix = ix, iz = iz, v = v, state = state, ferm = ferm, level = level, o = output ~= 0 and output or nil }
    end
    self.list = list
    self.frames = SiloEverywhereFrames.readStream(streamId)
    self:run(connection)
end

function SiloEverywhereSyncEvent:run(connection)
    if g_server == nil and self.list ~= nil then
        SiloEverywhere.applySnapshot(self.list)
    end
    if g_server == nil and self.frames ~= nil then
        SiloEverywhereFrames.applySnapshot(self.frames)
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
    streamWriteUInt8(streamId, self.action == "cover" and 1 or self.action == "uncover" and 3 or 2)
end

function SiloEverywhereActionEvent:readStream(streamId, connection)
    self.ix = streamReadInt16(streamId)
    self.iz = streamReadInt16(streamId)
    local action = streamReadUInt8(streamId)
    self.action = action == 1 and "cover" or action == 3 and "uncover" or "open"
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

-- client -> server: set / change / delete a silo frame
SiloEverywhereFrameEvent = {}
local SiloEverywhereFrameEvent_mt = Class(SiloEverywhereFrameEvent, Event)

InitEventClass(SiloEverywhereFrameEvent, "SiloEverywhereFrameEvent")

function SiloEverywhereFrameEvent.emptyNew()
    return Event.new(SiloEverywhereFrameEvent_mt)
end

function SiloEverywhereFrameEvent.new(id, frame, delete)
    local self = SiloEverywhereFrameEvent.emptyNew()
    self.id = id or 0
    self.frame = frame
    self.delete = delete == true
    return self
end

function SiloEverywhereFrameEvent:writeStream(streamId, connection)
    streamWriteUInt16(streamId, self.id)
    streamWriteBool(streamId, self.delete)
    streamWriteFloat32(streamId, self.frame.x)
    streamWriteFloat32(streamId, self.frame.z)
    streamWriteFloat32(streamId, self.frame.ry)
    streamWriteFloat32(streamId, self.frame.len)
    streamWriteFloat32(streamId, self.frame.wid)
end

function SiloEverywhereFrameEvent:readStream(streamId, connection)
    self.id = streamReadUInt16(streamId)
    self.delete = streamReadBool(streamId)
    self.frame = { x = streamReadFloat32(streamId), z = streamReadFloat32(streamId), ry = streamReadFloat32(streamId),
                   len = streamReadFloat32(streamId), wid = streamReadFloat32(streamId) }
    self:run(connection)
end

function SiloEverywhereFrameEvent:run(connection)
    if g_server ~= nil and not connection:getIsServer() then
        if self.delete then
            SiloEverywhereFrames.removeFrame(self.id)
        else
            SiloEverywhereFrames.setFrame(self.id ~= 0 and self.id or nil, self.frame.x, self.frame.z, self.frame.ry, self.frame.len, self.frame.wid)
        end
    end
end
