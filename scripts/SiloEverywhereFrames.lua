-- Silo Everywhere: "Mietenrahmen" (virtual silo frame)
-- A rectangle around a heap that keeps chaff / grass inside:
--  * invisible walls that only block heap material (collision group GROUND_TIP_BLOCKING, vehicles and players drive through)
--  * plus a pull-back pass: material that still ends up outside the frame is put back along the inner edge (server)
-- Ctrl+R starts editing (fits the frame to the nearest heap; without a heap nearby a 30 x 10 m frame is put in front of the player), numpad changes it, numpad Enter confirms, numpad , deletes.

SiloEverywhereFrames = {}
local F = SiloEverywhereFrames
F.modDirectory = g_currentModDirectory

F.WALL_FILE = "frameWall.i3d"
F.WALL_STEP = 1.0              -- one wall segment per metre
F.WALL_THICK = 1.2             -- segment thickness (frameWall.i3d), the wall sits completely outside the line
F.MARGIN = 0.75                -- free space around the heap when the frame is fitted
F.PULL_INTERVAL = 1000         -- ms between pull-back passes
F.PULL_DEPTH = 2.5             -- strip outside the frame that is checked (m)
F.DEEP_DEPTH = 4               -- once after a frame was set / changed: material up to 4 m outside goes back in (never further: neighbour silos)
F.PULL_MIN = 5                 -- litres below which nothing is moved
F.pending = {}                 -- [frame id][fill type] = litres taken from outside that could not be tipped inside yet (never lost)
F.stats = { moved = 0, held = 0 }
F.CHECK_INTERVAL = 10000       -- ms between "frame still has a heap" checks
F.DRAW_RADIUS = 40
F.LEN_SPEED = 4                -- m/s while a key is held
F.ROT_SPEED = 30               -- deg/s
F.MOVE_SPEED = 3               -- m/s
F.MIN_SIZE = 4
F.MAX_SIZE = 120

F.frames = {}
F.nextId = 1
F.edit = nil
F.autoFrame = false
F.showFrames = true            -- confirmed frames as a line (client setting, console seShowFrames)
F.SETTINGS_FILE = "FS25_SiloEverywhere.xml"
F.pullTimer = 0
F.checkTimer = 0
F.autoTimer = 0
F.wallRoot = nil
F.wallTemplate = nil
F.actionIds = {}
F.actionContext = nil
F.dt = 16

local EDIT_ACTIONS = {
    { "SE_FRAME_LEN_UP", "len", 1 }, { "SE_FRAME_LEN_DOWN", "len", -1 },
    { "SE_FRAME_WID_UP", "wid", 1 }, { "SE_FRAME_WID_DOWN", "wid", -1 },
    { "SE_FRAME_ROT_LEFT", "rot", 1 }, { "SE_FRAME_ROT_RIGHT", "rot", -1 },
    { "SE_FRAME_MOVE_FWD", "move", 1 }, { "SE_FRAME_MOVE_BACK", "move", -1 },
    { "SE_FRAME_SIDE_LEFT", "side", 1 }, { "SE_FRAME_SIDE_RIGHT", "side", -1 },
    { "SE_FRAME_FIT", "fit", 0 }, { "SE_FRAME_CONFIRM", "confirm", 0 }, { "SE_FRAME_DELETE", "delete", 0 },
}

local function getText(name)
    return g_i18n:getText(name, SiloEverywhere.modName)
end

local flushPending
local heapTop

local function frameAxes(f)
    local ux, uz = math.cos(f.ry), math.sin(f.ry)
    return ux, uz, -uz, ux
end

-- corners in order around the rectangle
function F.getCorners(f)
    local ux, uz, vx, vz = frameAxes(f)
    local hl, hw = f.len / 2, f.wid / 2
    return {
        { f.x - ux * hl - vx * hw, f.z - uz * hl - vz * hw },
        { f.x + ux * hl - vx * hw, f.z + uz * hl - vz * hw },
        { f.x + ux * hl + vx * hw, f.z + uz * hl + vz * hw },
        { f.x - ux * hl + vx * hw, f.z - uz * hl + vz * hw },
    }
end

function F.isInside(f, x, z, grow)
    local ux, uz, vx, vz = frameAxes(f)
    local dx, dz = x - f.x, z - f.z
    local a = dx * ux + dz * uz
    local b = dx * vx + dz * vz
    grow = grow or 0
    return math.abs(a) <= f.len / 2 + grow and math.abs(b) <= f.wid / 2 + grow
end

function F.getFrameAt(x, z, grow)
    for id, f in pairs(F.frames) do
        if F.isInside(f, x, z, grow) then
            return id, f
        end
    end
    return nil
end

-- fit an oriented rectangle around a heap (cells of SiloEverywhere.getPile, or a list of {ix, iz} cells)
function F.fitToPile(startKey, cells)
    local pile = cells or SiloEverywhere.getPile(startKey)
    if #pile == 0 then
        return nil
    end
    local c = SiloEverywhere.CELL
    local mx, mz = 0, 0
    for _, cell in ipairs(pile) do
        mx = mx + (cell.ix + 0.5) * c
        mz = mz + (cell.iz + 0.5) * c
    end
    mx, mz = mx / #pile, mz / #pile
    local sxx, szz, sxz = 0, 0, 0
    for _, cell in ipairs(pile) do
        local dx, dz = (cell.ix + 0.5) * c - mx, (cell.iz + 0.5) * c - mz
        sxx, szz, sxz = sxx + dx * dx, szz + dz * dz, sxz + dx * dz
    end
    local ry = 0.5 * math.atan2(2 * sxz, sxx - szz)
    local ux, uz = math.cos(ry), math.sin(ry)
    local vx, vz = -uz, ux
    local a0, a1, b0, b1 = math.huge, -math.huge, math.huge, -math.huge
    for _, cell in ipairs(pile) do
        for _, o in ipairs({ { 0, 0 }, { c, 0 }, { 0, c }, { c, c } }) do
            local dx, dz = cell.ix * c + o[1] - mx, cell.iz * c + o[2] - mz
            local a, b = dx * ux + dz * uz, dx * vx + dz * vz
            a0, a1, b0, b1 = math.min(a0, a), math.max(a1, a), math.min(b0, b), math.max(b1, b)
        end
    end
    local ca, cb = (a0 + a1) / 2, (b0 + b1) / 2
    return {
        x = mx + ux * ca + vx * cb, z = mz + uz * ca + vz * cb, ry = ry,
        len = math.clamp(a1 - a0 + 2 * F.MARGIN, F.MIN_SIZE, F.MAX_SIZE),
        wid = math.clamp(b1 - b0 + 2 * F.MARGIN, F.MIN_SIZE, F.MAX_SIZE)
    }
end

local function nearestCellKey(x, z, radius)
    local c = SiloEverywhere.CELL
    local best, bestDist = nil, radius
    for key, cell in pairs(SiloEverywhere.cells) do
        local d = MathUtil.vector2Length((cell.ix + 0.5) * c - x, (cell.iz + 0.5) * c - z)
        if d < bestDist then
            best, bestDist = key, d
        end
    end
    return best
end

local function getReference()
    local player = g_localPlayer
    if player == nil then
        return nil
    end
    local vehicle = player.getCurrentVehicle ~= nil and player:getCurrentVehicle() or nil
    local node = vehicle ~= nil and vehicle.rootNode or player.rootNode
    if node == nil or node == 0 then
        return nil
    end
    local x, _, z = getWorldTranslation(node)
    local dx, _, dz = localDirectionToWorld(node, 0, 0, 1)
    return x, z, math.atan2(dz, dx)
end

------------------------------------------------------------------------------------------------ walls (server)

local function getWallTemplate()
    if F.wallTemplate ~= nil then
        return F.wallTemplate
    end
    local path = Utils.getFilename(F.WALL_FILE, F.modDirectory)
    local root = loadI3DFile(path, false, false, false)
    if root == nil or root == 0 then
        Logging.warning("SiloEverywhere: could not load %s - frames work with the pull-back only", tostring(path))
        F.wallTemplate = 0
        return 0
    end
    F.wallTemplate = getChildAt(root, 0)
    unlink(F.wallTemplate)
    delete(root)
    return F.wallTemplate
end

local function markTipCollisionDirty(f, grow)
    local manager = g_densityMapHeightManager
    if manager == nil then
        return
    end
    local x0, z0, x1, z1 = math.huge, math.huge, -math.huge, -math.huge
    for _, p in ipairs(F.getCorners(f)) do
        x0, z0, x1, z1 = math.min(x0, p[1]), math.min(z0, p[2]), math.max(x1, p[1]), math.max(z1, p[2])
    end
    grow = grow or 2
    if manager.setCollisionMapAreaDirty ~= nil then
        manager:setCollisionMapAreaDirty(x0 - grow, z0 - grow, x1 + grow, z1 + grow, true)
    end
end

function F.createWalls(f)
    F.deleteWalls(f)
    local template = getWallTemplate()
    if template == 0 then
        return
    end
    if F.wallRoot == nil then
        F.wallRoot = createTransformGroup("siloEverywhereFrames")
        link(getRootNode(), F.wallRoot)
    end
    f.walls = {}
    local corners = F.getCorners(f)
    for i = 1, 4 do
        local a, b = corners[i], corners[i % 4 + 1]
        local ex, ez = b[1] - a[1], b[2] - a[2]
        local length = MathUtil.vector2Length(ex, ez)
        -- outward normal of this edge; walls go half their thickness outside so the inner face is on the line, and run past the corners
        local ox, oz = ez / length, -ex / length
        local mx, mz = (a[1] + b[1]) / 2, (a[2] + b[2]) / 2
        if (mx + ox - f.x) * ox + (mz + oz - f.z) * oz < 0 then
            ox, oz = -ox, -oz
        end
        local half = F.WALL_THICK / 2
        local ux, uz = ex / length, ez / length
        local sx, sz = a[1] - ux * F.WALL_THICK + ox * half, a[2] - uz * F.WALL_THICK + oz * half
        local total = length + 2 * F.WALL_THICK
        local n = math.max(1, math.ceil(total / F.WALL_STEP))
        local rotY = math.atan2(-ez, ex)
        for k = 0, n - 1 do
            local t = (k + 0.5) / n * total
            local x, z = sx + ux * t, sz + uz * t
            local y = getTerrainHeightAtWorldPos(g_terrainNode, x, 0, z)
            local node = clone(template, false, false, false)
            link(F.wallRoot, node)
            setTranslation(node, x, y - 1, z)
            setRotation(node, 0, rotY, 0)
            addToPhysics(node)                                         -- template was loaded without physics: add the placed copy
            table.insert(f.walls, node)
        end
    end
    markTipCollisionDirty(f)
end

function F.deleteWalls(f)
    if f.walls ~= nil then
        for _, node in ipairs(f.walls) do
            delete(node)
        end
        f.walls = nil
        markTipCollisionDirty(f)
    end
end

------------------------------------------------------------------------------------------------ frame list (server authoritative)

function F.setFrame(id, x, z, ry, len, wid)
    if g_server == nil then
        return
    end
    if id == nil or id == 0 then
        id = F.nextId
        F.nextId = F.nextId + 1
    end
    local old = F.frames[id]
    if old ~= nil then
        F.deleteWalls(old)
    end
    local f = { id = id, x = x, z = z, ry = ry, len = math.clamp(len, F.MIN_SIZE, F.MAX_SIZE), wid = math.clamp(wid, F.MIN_SIZE, F.MAX_SIZE),
                hadCells = old ~= nil and old.hadCells or false }
    f.deep = true
    F.frames[id] = f
    F.createWalls(f)
    SiloEverywhere.syncDirty = true
    SiloEverywhere.adoptFrame(f)
    return id
end

function F.removeFrame(id)
    local f = F.frames[id]
    if f == nil then
        return
    end
    F.deleteWalls(f)
    F.frames[id] = nil
    if F.pending[id] ~= nil and g_server ~= nil then
        SiloEverywhere.isPulling = true
        flushPending(f, true)
        SiloEverywhere.isPulling = false
        F.pending[id] = nil
    end
    SiloEverywhere.syncDirty = true
end

-- client copy of the list (from the sync event)
function F.applySnapshot(list)
    if g_server ~= nil then
        return
    end
    F.frames = {}
    for _, f in ipairs(list) do
        F.frames[f.id] = f
    end
end

function F.request(id, f, del)
    if g_server ~= nil then
        if del then
            F.removeFrame(id)
        else
            F.setFrame(id, f.x, f.z, f.ry, f.len, f.wid)
        end
        return
    end
    if g_client ~= nil then
        g_client:getServerConnection():sendEvent(SiloEverywhereFrameEvent.new(id or 0, f or { x = 0, z = 0, ry = 0, len = 0, wid = 0 }, del))
    end
end

------------------------------------------------------------------------------------------------ pull-back (server)

function heapTop(x, z)
    local y = getTerrainHeightAtWorldPos(g_terrainNode, x, 0, z)
    local h = DensityMapHeightUtil.getHeightAtWorldPos(x, y, z)
    return (h ~= nil and h > y) and h or y
end

local function pullEdge(f, a, b, ox, oz, depth)
    -- strip outside the edge a->b (outward normal ox, oz), 1 m pieces; material found there goes back inside the frame
    local ex, ez = b[1] - a[1], b[2] - a[2]
    local length = MathUtil.vector2Length(ex, ez)
    local n = math.max(1, math.floor(length))
    local stepX, stepZ = ex / n, ez / n
    local d = depth or F.PULL_DEPTH
    local inner = math.min(f.len, f.wid) / 2
    -- quick check of the whole strip first: nothing outside this edge -> no per-metre queries (server load)
    local any = false
    for _, fillType in ipairs(SiloEverywhere.getInputTypes()) do
        local level = DensityMapHeightUtil.getFillLevelAtArea(fillType, a[1], a[2], b[1], b[2], a[1] + ox * d, a[2] + oz * d) or 0
        if level > F.PULL_MIN then
            any = true
            break
        end
    end
    if not any then
        return
    end
    for k = 0, n - 1 do
        local x0, z0 = a[1] + stepX * k, a[2] + stepZ * k
        -- never reach into a neighbouring frame: the strip ends where another frame (incl. its wall) begins
        local dk = d
        local mx, mz = x0 + stepX * 0.5, z0 + stepZ * 0.5
        for t = 0.25, d, 0.25 do
            local px, pz = mx + ox * t, mz + oz * t
            local hit = false
            for _, g in pairs(F.frames) do
                if g ~= f and F.isInside(g, px, pz, F.WALL_THICK + 0.25) then
                    hit = true
                    break
                end
            end
            if not hit and SiloEverywhere.isInsideBunkerSilo(px, pz) then         -- a bunker silo next to the frame keeps its material
                hit = true
            end
            if hit then
                dk = t - 0.25
                break
            end
        end
        local d = dk
        for _, fillType in ipairs(d >= 0.5 and SiloEverywhere.getInputTypes() or {}) do
            local level = DensityMapHeightUtil.getFillLevelAtArea(fillType, x0, z0, x0 + stepX, z0 + stepZ, x0 + ox * d, z0 + oz * d) or 0
            if level > F.PULL_MIN then
                local removed = DensityMapHeightUtil.removeFromGroundByArea(x0, z0, x0 + stepX, z0 + stepZ, x0 + ox * d, z0 + oz * d, fillType) or 0
                if removed > 0 then
                    local dropped = 0
                    for _, inward in ipairs({ 1.5, 4, 8, inner }) do                -- edge full (steep) -> further inside
                        if dropped >= removed - 0.01 or inward > inner + 0.01 then
                            break
                        end
                        local sx, sz = x0 - ox * inward, z0 - oz * inward
                        local tx, tz = sx + stepX, sz + stepZ
                        local y = heapTop(sx, sz)
                        dropped = dropped + (DensityMapHeightUtil.tipToGroundAroundLine(nil, removed - dropped, fillType, sx, y, sz, tx, y, tz, 0, 1.2, nil, false, nil, false) or 0)
                    end
                    F.stats.moved = F.stats.moved + dropped
                    if dropped < removed - 0.01 then
                        -- nothing gets lost: the rest is kept for this frame and tipped inside on the next passes
                        -- (never 'back outside': 1 m outside the line is the frame wall, tip collision drops nothing there)
                        F.addPending(f, fillType, removed - dropped)
                    end
                end
            end
        end
    end
end

function F.addPending(f, fillType, amount)
    local p = F.pending[f.id]
    if p == nil then
        p = {}
        F.pending[f.id] = p
    end
    p[fillType] = (p[fillType] or 0) + amount
    F.stats.held = F.stats.held + amount
end

local function tipLine(fillType, amount, sx, sz, tx, tz)
    local y = heapTop((sx + tx) / 2, (sz + tz) / 2)
    return DensityMapHeightUtil.tipToGroundAroundLine(nil, amount, fillType, sx, y, sz, tx, y, tz, 0, 1.2, nil, false, nil, false) or 0
end

-- tip kept litres inside the frame: along the long middle line, piece by piece (the lowest spots take the most)
function flushPending(f, all)
    local p = F.pending[f.id]
    if p == nil then
        return
    end
    local ux, uz, vx, vz = frameAxes(f)
    local half = math.max(0.5, f.len / 2 - 1)
    local n = math.max(1, math.floor(half * 2 / 2))
    for fillType, amount in pairs(p) do
        local rest = amount
        for _, side in ipairs({ 0, -0.25, 0.25 }) do
            for k = 0, n - 1 do
                if rest <= 0.01 then
                    break
                end
                local t0 = -half + (k / n) * half * 2
                local t1 = -half + ((k + 1) / n) * half * 2
                local ox, oz = vx * f.wid * side, vz * f.wid * side
                local share = all and rest or math.max(rest / (n - k), math.min(rest, 50))
                local dropped = tipLine(fillType, math.min(share, rest), f.x + ux * t0 + ox, f.z + uz * t0 + oz, f.x + ux * t1 + ox, f.z + uz * t1 + oz)
                rest = rest - dropped
                F.stats.moved = F.stats.moved + dropped
            end
        end
        p[fillType] = rest > 0.01 and rest or nil
    end
    if next(p) == nil then
        F.pending[f.id] = nil
    end
end

function F.getPendingTotal()
    local total = 0
    for _, p in pairs(F.pending) do
        for _, amount in pairs(p) do
            total = total + amount
        end
    end
    return total
end

function F.pullBack()
    SiloEverywhere.isPulling = true
    for _, f in pairs(F.frames) do
        flushPending(f)
        local depth = f.deep and F.DEEP_DEPTH or F.PULL_DEPTH
        f.deep = nil
        local corners = F.getCorners(f)
        for i = 1, 4 do
            local a, b = corners[i], corners[i % 4 + 1]
            local ex, ez = b[1] - a[1], b[2] - a[2]
            local l = MathUtil.vector2Length(ex, ez)
            if l > 0 then
                -- corners run counter-clockwise in x/z -> outward normal is (ez, -ex) / l (checked against the centre)
                local ox, oz = ez / l, -ex / l
                local mx, mz = (a[1] + b[1]) / 2, (a[2] + b[2]) / 2
                if (mx + ox - f.x) * ox + (mz + oz - f.z) * oz < 0 then
                    ox, oz = -ox, -oz
                end
                pullEdge(f, a, b, ox, oz, depth)
            end
        end
    end
    SiloEverywhere.isPulling = false
end

-- remove frames whose heap is gone (only frames that had a heap once - a frame set up before tipping stays)
function F.checkFrames()
    local c = SiloEverywhere.CELL
    for id, f in pairs(F.frames) do
        local has = false
        for _, cell in pairs(SiloEverywhere.cells) do
            if F.isInside(f, (cell.ix + 0.5) * c, (cell.iz + 0.5) * c) then
                has = true
                break
            end
        end
        if has then
            f.hadCells = true                                                 -- frames stay when empty: the silo place is used again
        end
    end
end

-- automatic frame: first compaction on a heap without a frame
function F.autoCheck()
    if true then
        return                                                               -- frame-only: the player sets the frame first
    end
    local c = SiloEverywhere.CELL
    for key, cell in pairs(SiloEverywhere.cells) do
        if cell.state == SiloEverywhere.STATE_OPEN and cell.v > 0.02 and F.getFrameAt((cell.ix + 0.5) * c, (cell.iz + 0.5) * c, 0.5) == nil then
            local fit = F.fitToPile(key)
            if fit ~= nil then
                local id = F.setFrame(nil, fit.x, fit.z, fit.ry, fit.len, fit.wid)
                F.frames[id].hadCells = true
            end
            return
        end
    end
end

------------------------------------------------------------------------------------------------ editing (client)

function F.startEdit()
    local x, z, heading = getReference()
    if x == nil then
        return
    end
    local id, f = F.getFrameAt(x, z, 3)
    if f ~= nil then
        F.edit = { id = id, x = f.x, z = f.z, ry = f.ry, len = f.len, wid = f.wid }
    else
        -- material already lying on the ground (no silo heap without a frame): fit the new frame around it
        local ground = SiloEverywhere.getGroundPile(x, z, 8)
        local fit = #ground > 0 and F.fitToPile(nil, ground) or nil
        if fit ~= nil then
            F.edit = { id = 0, x = fit.x, z = fit.z, ry = fit.ry, len = fit.len, wid = fit.wid }
        else
            F.edit = { id = 0, x = x + math.cos(heading) * 15, z = z + math.sin(heading) * 15, ry = heading, len = 30, wid = 10 }
        end
    end
end

function F.onEditAction(kind, sign)
    local e = F.edit
    if e == nil then
        return
    end
    local dt = (F.dt or 16) / 1000
    local ux, uz, vx, vz = frameAxes(e)
    if kind == "len" then
        e.len = math.clamp(e.len + sign * F.LEN_SPEED * dt, F.MIN_SIZE, F.MAX_SIZE)
    elseif kind == "wid" then
        e.wid = math.clamp(e.wid + sign * F.LEN_SPEED * dt, F.MIN_SIZE, F.MAX_SIZE)
    elseif kind == "rot" then
        e.ry = e.ry + sign * math.rad(F.ROT_SPEED) * dt
    elseif kind == "move" then
        e.x, e.z = e.x + ux * sign * F.MOVE_SPEED * dt, e.z + uz * sign * F.MOVE_SPEED * dt
    elseif kind == "side" then
        e.x, e.z = e.x + vx * sign * F.MOVE_SPEED * dt, e.z + vz * sign * F.MOVE_SPEED * dt
    elseif kind == "fit" then
        local ground = SiloEverywhere.getGroundPile(e.x, e.z, math.max(e.len, e.wid) / 2, e.id)
        local fit = #ground > 0 and F.fitToPile(nil, ground) or nil
        if fit ~= nil then
            e.x, e.z, e.ry, e.len, e.wid = fit.x, fit.z, fit.ry, fit.len, fit.wid
        end
    elseif kind == "confirm" then
        F.request(e.id ~= 0 and e.id or nil, e, false)
        F.edit = nil
        SiloEverywhere.showMessage("se_frameSet")
    elseif kind == "delete" then
        if e.id ~= nil and e.id ~= 0 then
            F.request(e.id, nil, true)
            SiloEverywhere.showMessage("se_frameDeleted")
        end
        F.edit = nil
    end
end

function F.onToggle()
    if F.edit ~= nil then
        F.edit = nil
    else
        F.startEdit()
    end
end

------------------------------------------------------------------------------------------------ input

function F.removeActions()
    if next(F.actionIds) ~= nil then
        g_inputBinding:beginActionEventsModification(F.actionContext or g_inputBinding.currentContextName)
        for _, id in pairs(F.actionIds) do
            g_inputBinding:removeActionEvent(id)
        end
        g_inputBinding:endActionEventsModification()
    end
    F.actionIds = {}
    F.actionContext = nil
    F.actionMode = nil
end

function F.updateActions()
    local context = g_inputBinding.currentContextName
    local isPlayer = context == PlayerInputComponent.INPUT_CONTEXT_NAME
    if not isPlayer or g_gui:getIsGuiVisible() then
        if not isPlayer then
            F.edit = nil                                             -- entering a vehicle cancels an unconfirmed edit
        end
        F.removeActions()
        return
    end
    -- Ctrl+R works everywhere on foot (a frame can be set up before anything is tipped: it is placed in front of the player).
    -- In the help box it is only shown near a heap (chaff / grass / silage cells), an existing frame or while editing.
    F.nearTimer = (F.nearTimer or 0) - (F.dt or 16)
    if F.nearTimer <= 0 then
        F.nearTimer = 500
        local x, z = getReference()
        F.near = x ~= nil and (nearestCellKey(x, z, SiloEverywhere.INFO_RADIUS + 5) ~= nil or F.getFrameAt(x, z, 5) ~= nil)
    end
    local mode = F.edit ~= nil and "edit" or (F.near and "idle" or "far")
    if F.actionContext == context and F.actionMode == mode then
        return
    end
    F.removeActions()
    g_inputBinding:beginActionEventsModification(context)
    local function add(name, callback, always, hidden)
        local action = InputAction[name]
        if action == nil then
            return
        end
        local _, id = g_inputBinding:registerActionEvent(action, F, callback, false, true, always == true, true)
        if id ~= nil then
            g_inputBinding:setActionEventTextVisibility(id, not hidden)
            g_inputBinding:setActionEventTextPriority(id, GS_PRIO_HIGH)
            F.actionIds[name] = id
        end
    end
    add("SE_FRAME", function() F.onToggle() end, false, false)              -- frame first: always shown on foot
    if mode == "edit" then
        for _, a in ipairs(EDIT_ACTIONS) do
            local kind, sign = a[2], a[3]
            local continuous = kind == "len" or kind == "wid" or kind == "rot" or kind == "move" or kind == "side"
            add(a[1], function() F.onEditAction(kind, sign) end, continuous, true)          -- shown in the key overview at the bottom
        end
    end
    g_inputBinding:endActionEventsModification()
    F.actionContext = context
    F.actionMode = mode
end

------------------------------------------------------------------------------------------------ key overview (bottom centre)

local DEFAULT_KEYS = { SE_FRAME = "KEY_lctrl KEY_r", SE_FRAME_LEN_UP = "KEY_KP_6", SE_FRAME_LEN_DOWN = "KEY_KP_4", SE_FRAME_WID_UP = "KEY_KP_8",
    SE_FRAME_WID_DOWN = "KEY_KP_2", SE_FRAME_ROT_LEFT = "KEY_KP_7", SE_FRAME_ROT_RIGHT = "KEY_KP_9", SE_FRAME_MOVE_FWD = "KEY_KP_plus",
    SE_FRAME_MOVE_BACK = "KEY_KP_minus", SE_FRAME_SIDE_LEFT = "KEY_KP_1", SE_FRAME_SIDE_RIGHT = "KEY_KP_3", SE_FRAME_FIT = "KEY_KP_5",
    SE_FRAME_CONFIRM = "KEY_KP_multiply", SE_FRAME_DELETE = "KEY_KP_period" }
local KP_NAMES = { multiply = "*", divide = "/", plus = "+", minus = "-", period = ",", enter = "Enter" }

local function keyName(token)
    local kp = token:match("^KEY_KP_(.+)$")
    if kp ~= nil then
        return getText("se_kNum") .. " " .. (KP_NAMES[kp] or kp)
    end
    if token == "KEY_lctrl" or token == "KEY_rctrl" then return getText("se_kCtrl") end
    if token == "KEY_lshift" or token == "KEY_rshift" then return "Shift" end
    if token == "KEY_lalt" or token == "KEY_ralt" then return "Alt" end
    local k = token:match("^KEY_(.+)$")
    if k ~= nil then
        return #k == 1 and k:upper() or (k:sub(1, 1):upper() .. k:sub(2))
    end
    local m = token:match("^MOUSE_BUTTON_(.+)$")
    if m ~= nil then
        return "Mouse " .. m
    end
    return token
end

-- current keyboard binding of an action (the player can rebind them), default key as fallback
local function bindingText(actionName)
    local inputString = nil
    local ib = g_inputBinding
    local action = ib ~= nil and ib.nameActions ~= nil and ib.nameActions[actionName] or nil
    if action ~= nil and action.bindings ~= nil then
        for _, b in ipairs(action.bindings) do
            local isKeyboard = b.deviceCategory == nil or InputDevice == nil or InputDevice.CATEGORY == nil or b.deviceCategory == InputDevice.CATEGORY.KEYBOARD_MOUSE
            if isKeyboard then
                if type(b.axisNames) == "table" and #b.axisNames > 0 then
                    inputString = table.concat(b.axisNames, " ")
                elseif type(b.inputString) == "string" and b.inputString ~= "" then
                    inputString = b.inputString
                end
                if inputString ~= nil then
                    break
                end
            end
        end
    end
    inputString = inputString or DEFAULT_KEYS[actionName] or ""
    local parts = {}
    for token in inputString:gmatch("%S+") do
        parts[#parts + 1] = keyName(token)
    end
    return table.concat(parts, "+")
end

-- "Num 4 / Num 6" -> "Num 4/6"
local function pair(a, b)
    local ka, kb = bindingText(a), bindingText(b)
    local pa, ra = ka:match("^(.-)(%S+)$")
    local pb, rb = kb:match("^(.-)(%S+)$")
    if pa ~= nil and pa == pb then
        return pa .. ra .. "/" .. rb
    end
    return ka .. " / " .. kb
end

function F.drawKeyOverview()
    local e = F.edit
    local lines = {
        string.format(getText("se_hTitle"), e.len, e.wid),
        string.format("%s %s   %s %s   %s %s   %s %s   %s %s",
            pair("SE_FRAME_LEN_DOWN", "SE_FRAME_LEN_UP"), getText("se_hLen"), pair("SE_FRAME_WID_DOWN", "SE_FRAME_WID_UP"), getText("se_hWid"),
            pair("SE_FRAME_ROT_LEFT", "SE_FRAME_ROT_RIGHT"), getText("se_hRot"), pair("SE_FRAME_MOVE_BACK", "SE_FRAME_MOVE_FWD"), getText("se_hMove"),
            pair("SE_FRAME_SIDE_LEFT", "SE_FRAME_SIDE_RIGHT"), getText("se_hSide")),
        string.format("%s %s   %s %s   %s %s   %s %s",
            bindingText("SE_FRAME_FIT"), getText("se_hFit"), bindingText("SE_FRAME_CONFIRM"), getText("se_hConfirm"),
            bindingText("SE_FRAME_DELETE"), getText("se_hDelete"), bindingText("SE_FRAME"), getText("se_hCancel")),
    }
    local size = 0.016
    local lineH = size * 1.45
    local x, y = 0.5, 0.11
    local w = 0
    for _, t in ipairs(lines) do
        w = math.max(w, getTextWidth(size, t))
    end
    local h = lineH * #lines + size * 0.6
    if drawFilledRect ~= nil then
        drawFilledRect(x - w / 2 - 0.01, y - size * 0.45, w + 0.02, h, 0, 0, 0, 0.55)
    end
    setTextAlignment(RenderText.ALIGN_CENTER)
    for i, t in ipairs(lines) do
        setTextBold(i == 1)
        if i == 1 then
            setTextColor(1, 0.85, 0.1, 1)
        else
            setTextColor(1, 1, 1, 1)
        end
        renderText(x, y + (#lines - i) * lineH, size, t)
    end
    setTextBold(false)
    setTextColor(1, 1, 1, 1)
    setTextAlignment(RenderText.ALIGN_LEFT)
end

------------------------------------------------------------------------------------------------ update / draw / save

function F.update(dt)
    F.dt = dt
    if g_currentMission:getIsClient() and g_localPlayer ~= nil then
        F.updateActions()
    end
    if g_server == nil then
        return
    end
    F.pullTimer = F.pullTimer + dt
    if F.pullTimer >= F.PULL_INTERVAL then
        F.pullTimer = 0
        if next(F.frames) ~= nil then
            -- only while somebody works at a heap (tipping, rolling, an action) or right after a frame was set
            local active = (g_time or 0) - (SiloEverywhere.lastActivity or 0) <= SiloEverywhere.IDLE_AFTER
            if not active then
                for _, f in pairs(F.frames) do
                    if f.deep or F.pending[f.id] ~= nil then
                        active = true
                        break
                    end
                end
            end
            if active then
                F.pullBack()
            end
        end
    end
    F.checkTimer = F.checkTimer + dt
    if F.checkTimer >= F.CHECK_INTERVAL then
        F.checkTimer = 0
        F.checkFrames()
        F.autoCheck()
    end
end

local function heapY(x, z)
    local y = getTerrainHeightAtWorldPos(g_terrainNode, x, 0, z)
    local h = DensityMapHeightUtil.getHeightAtWorldPos(x, y, z)
    if h ~= nil and h > y then
        y = h
    end
    return y
end

local function drawFrame(f, r, g, b, posts)
    local corners = F.getCorners(f)
    for i = 1, 4 do
        local a, c = corners[i], corners[i % 4 + 1]
        local length = MathUtil.vector2Length(c[1] - a[1], c[2] - a[2])
        local n = math.max(1, math.ceil(length / 2))
        for k = 0, n - 1 do
            local x0, z0 = a[1] + (c[1] - a[1]) * k / n, a[2] + (c[2] - a[2]) * k / n
            local x1, z1 = a[1] + (c[1] - a[1]) * (k + 1) / n, a[2] + (c[2] - a[2]) * (k + 1) / n
            local y0, y1 = heapY(x0, z0) + 0.15, heapY(x1, z1) + 0.15
            drawDebugLine(x0, y0, z0, r, g, b, x1, y1, z1, r, g, b, true)
            if posts then
                drawDebugLine(x0, y0, z0, r, g, b, x0, y0 + 1.2, z0, r, g, b, true)
            end
        end
    end
end

function F.draw()
    if g_gui:getIsGuiVisible() then
        return
    end
    if F.edit ~= nil then
        drawFrame(F.edit, 1, 0.85, 0.1, true)
        F.drawKeyOverview()
    end
    local x, z = getReference()
    if x == nil or not F.showFrames then
        return
    end
    for id, f in pairs(F.frames) do
        if (F.edit == nil or F.edit.id ~= id) and MathUtil.vector2Length(f.x - x, f.z - z) < F.DRAW_RADIUS + math.max(f.len, f.wid) / 2 then
            drawFrame(f, 0.1, 0.8, 1.0, false)
        end
    end
end

function F.save(xml)
    setXMLBool(xml, "siloEverywhere.frames#auto", F.autoFrame)
    local i = 0
    for _, f in pairs(F.frames) do
        local key = string.format("siloEverywhere.frames.frame(%d)", i)
        setXMLInt(xml, key .. "#id", f.id)
        setXMLFloat(xml, key .. "#x", f.x)
        setXMLFloat(xml, key .. "#z", f.z)
        setXMLFloat(xml, key .. "#ry", f.ry)
        setXMLFloat(xml, key .. "#len", f.len)
        setXMLFloat(xml, key .. "#wid", f.wid)
        setXMLBool(xml, key .. "#hadCells", f.hadCells == true)
        local j = 0
        for fillType, amount in pairs(F.pending[f.id] or {}) do
            local name = g_fillTypeManager:getFillTypeNameByIndex(fillType)
            if name ~= nil and amount > 0.01 then
                local pk = string.format("%s.pending(%d)", key, j)
                setXMLString(xml, pk .. "#fillType", name)
                setXMLFloat(xml, pk .. "#liters", amount)
                j = j + 1
            end
        end
        i = i + 1
    end
end

function F.load(xml)
    F.autoFrame = Utils.getNoNil(getXMLBool(xml, "siloEverywhere.frames#auto"), F.autoFrame)
    local i = 0
    while true do
        local key = string.format("siloEverywhere.frames.frame(%d)", i)
        local id = getXMLInt(xml, key .. "#id")
        if id == nil then
            break
        end
        F.nextId = math.max(F.nextId, id + 1)
        F.setFrame(id, getXMLFloat(xml, key .. "#x") or 0, getXMLFloat(xml, key .. "#z") or 0, getXMLFloat(xml, key .. "#ry") or 0,
            getXMLFloat(xml, key .. "#len") or 20, getXMLFloat(xml, key .. "#wid") or 8)
        F.frames[id].hadCells = getXMLBool(xml, key .. "#hadCells") == true
        local j = 0
        while true do
            local pk = string.format("%s.pending(%d)", key, j)
            local name = getXMLString(xml, pk .. "#fillType")
            if name == nil then
                break
            end
            local fillType = g_fillTypeManager:getFillTypeIndexByName(name)
            local amount = getXMLFloat(xml, pk .. "#liters") or 0
            if fillType ~= nil and amount > 0.01 then
                F.addPending(F.frames[id], fillType, amount)
            end
            j = j + 1
        end
        i = i + 1
    end
end

function F.writeStream(streamId)
    local list = {}
    for _, f in pairs(F.frames) do
        list[#list + 1] = f
    end
    streamWriteUInt8(streamId, math.min(#list, 255))
    for i = 1, math.min(#list, 255) do
        local f = list[i]
        streamWriteUInt16(streamId, f.id)
        streamWriteFloat32(streamId, f.x)
        streamWriteFloat32(streamId, f.z)
        streamWriteFloat32(streamId, f.ry)
        streamWriteFloat32(streamId, f.len)
        streamWriteFloat32(streamId, f.wid)
    end
end

function F.readStream(streamId)
    local list = {}
    for i = 1, streamReadUInt8(streamId) do
        list[i] = { id = streamReadUInt16(streamId), x = streamReadFloat32(streamId), z = streamReadFloat32(streamId), ry = streamReadFloat32(streamId),
                    len = streamReadFloat32(streamId), wid = streamReadFloat32(streamId) }
    end
    return list
end

function F.deleteMap()
    removeConsoleCommand("seShowFrames")
    removeConsoleCommand("seFrameStats")
    F.removeActions()
    F.pending = {}
    F.stats = { moved = 0, held = 0 }
    for _, f in pairs(F.frames) do
        F.deleteWalls(f)
    end
    F.frames = {}
    F.edit = nil
    F.nextId = 1
    if F.wallRoot ~= nil then
        delete(F.wallRoot)
        F.wallRoot = nil
    end
    if F.wallTemplate ~= nil and F.wallTemplate ~= 0 then
        delete(F.wallTemplate)
    end
    F.wallTemplate = nil
end

local function parseBool(value, current)
    if value == nil or value == "" then
        return not current
    end
    value = string.lower(value)
    return value == "true" or value == "1" or value == "on"
end

-- client setting, kept in modSettings (not in the savegame)
local function settingsPath()
    if g_modSettingsDirectory == nil then
        return nil
    end
    return g_modSettingsDirectory .. F.SETTINGS_FILE
end

function F.loadSettings()
    local path = settingsPath()
    if path == nil or not fileExists(path) then
        return
    end
    local xml = loadXMLFile("siloEverywhereSettings", path)
    if xml ~= nil and xml ~= 0 then
        F.showFrames = Utils.getNoNil(getXMLBool(xml, "siloEverywhere#showFrames"), F.showFrames)
        delete(xml)
    end
end

function F.saveSettings()
    local path = settingsPath()
    if path == nil then
        return
    end
    createFolder(g_modSettingsDirectory)
    local xml = createXMLFile("siloEverywhereSettings", path, "siloEverywhere")
    if xml ~= nil and xml ~= 0 then
        setXMLBool(xml, "siloEverywhere#showFrames", F.showFrames)
        saveXMLFile(xml)
        delete(xml)
    end
end

function F.consoleShow(_, value)
    F.showFrames = parseBool(value, F.showFrames)
    F.saveSettings()
    return "Silo Everywhere: show frames " .. tostring(F.showFrames)
end

-- the automatic frame is set by the server (single player / host); saved with the savegame
function F.consoleAuto(_, value)
    if g_server == nil then
        return "Silo Everywhere: seAutoFrame only works on the host / server"
    end
    F.autoFrame = parseBool(value, F.autoFrame)
    return "Silo Everywhere: automatic frame " .. tostring(F.autoFrame)
end

function F.consoleStats()
    return string.format("Silo Everywhere: %.0f l put back into frames, %.0f l kept for later, %.0f l waiting now",
        F.stats.moved, F.stats.held, F.getPendingTotal())
end

function F.loadMap()
    F.loadSettings()
    addConsoleCommand("seShowFrames", "Silo Everywhere: show the line of confirmed silo frames (true/false)", "consoleShow", F)
    addConsoleCommand("seFrameStats", "Silo Everywhere: litres put back into frames since loading, litres still waiting", "consoleStats", F)
end
