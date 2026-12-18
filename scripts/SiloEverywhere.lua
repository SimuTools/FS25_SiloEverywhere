SiloEverywhere = {}

SiloEverywhere.CELL = 1
SiloEverywhere.GAIN = 0.1
SiloEverywhere.SIZE_REF = 1000
SiloEverywhere.SIZE_MIN = 0.5
SiloEverywhere.SIZE_MAX = 5
SiloEverywhere.FRINGE_LEVEL = 30
SiloEverywhere.FACTOR_MIN = 0.5
SiloEverywhere.FACTOR_MAX = 3
SiloEverywhere.GOOD = 0.8
SiloEverywhere.MID = 0.4
SiloEverywhere.DRAW_RADIUS = 25
SiloEverywhere.MIN_LEVEL = 1
SiloEverywhere.SCAN_INTERVAL = 500
SiloEverywhere.SCAN_BATCH = 40
SiloEverywhere.TIP_REACH = 3
SiloEverywhere.INFO_RADIUS = 12
SiloEverywhere.ACTION_REACH = 2.5      -- m from the nearest heap cell: cover / open / uncover only this close (on foot)
SiloEverywhere.ACTION_REACH_MAX = 4.5  -- tall heaps: + half the heap height, up to this
SiloEverywhere.ACTION_FRAME_GROW = 1.5 -- with a frame: inside the frame or up to this far outside its line
SiloEverywhere.INFO_HOLD = 1500
SiloEverywhere.INFO_INTERVAL = 500
SiloEverywhere.INFO_MAX_CELLS = 5000
SiloEverywhere.INFO_GAP = 2            -- help text: gaps up to 2 m still count as one heap
SiloEverywhere.COVER_MIN = 0.98
SiloEverywhere.COVER_MIN_HEIGHT = 1.0  -- m: without a frame a heap must be at least this high before "cover" is offered (swaths are lower)
SiloEverywhere.COVER_MIN_VOLUME = 10   -- m3 (visible volume): smaller heaps can't be covered
SiloEverywhere.GROUND_SCALE = {}       -- liters -> visible height per fill type (fillToGroundScale of the density map height type)
SiloEverywhere.AST = "FS25_AdvancedSilageTypes"

-- what ferments into what. A line is only used if its output fill type exists (base game, Advanced Silage Types,
-- MaizePlus, map fill types); input types that don't exist are skipped. Without these mods only CHAFF and
-- GRASS_WINDROW -> SILAGE are left, like before. The table of Advanced Silage Types (g_bunkerSiloExtension.luaMappings)
-- is merged on top, so its own additions work here as well.
SiloEverywhere.SILAGE_MAPPINGS = {
    { inputs = { "CHAFF" }, output = "SILAGE" },
    { inputs = { "GRASS_WINDROW", "SILO_GRASS" }, output = "GRASS_FERMENTED", fallback = "SILAGE" },
    { inputs = { "ALFALFA_WINDROW", "SILO_ALFALFA" }, output = "ALFALFA_FERMENTED" },
    { inputs = { "CLOVER_WINDROW", "SILO_CLOVER" }, output = "CLOVER_FERMENTED" },
    { inputs = { "CHOPPEDMAIZE" }, output = "CHOPPEDMAIZE_FERMENTED" },
    { inputs = { "CCMRAW" }, output = "CCM" },
    { inputs = { "COMPOSTRAW" }, output = "COMPOST" },
}
SiloEverywhere.inputTypes = nil        -- list of input fill type indices (built on first use)
SiloEverywhere.outputOf = {}           -- input fill type index -> output fill type index
SiloEverywhere.SYNC_INTERVAL = 2000
SiloEverywhere.SYNC_RESEND = 10000
SiloEverywhere.SYNC_MAX_CELLS = 4000
SiloEverywhere.SILO_MARGIN = 0.5
SiloEverywhere.INHERIT = 0.9
SiloEverywhere.LATERAL = 0.25          -- per scan visit: open cell moves this share towards its best compacted neighbour
SiloEverywhere.SACKS_PER_METER = 1.5
SiloEverywhere.SACK_SEARCH_EXTRA = 20
SiloEverywhere.SACK_MAX_USES = 3
SiloEverywhere.SPOIL_FULL = 0.3
SiloEverywhere.SPOIL_NONE = 0.8
SiloEverywhere.STATE_OPEN = 0
SiloEverywhere.STATE_COVERED = 1
SiloEverywhere.STATE_FERMENTED = 2
SiloEverywhere.STATE_SILAGE = 3
SiloEverywhere.modName = g_currentModName
SiloEverywhere.REAL_SILAGE = "FS25_RealSilage"
SiloEverywhere.fileName = "siloEverywhere.xml"
SiloEverywhere.groups = {}
SiloEverywhere.nextGroup = 1
SiloEverywhere.wear = {}

SiloEverywhere.cells = {}
SiloEverywhere.keys = {}
SiloEverywhere.keysDirty = false
SiloEverywhere.scanIndex = 1
SiloEverywhere.scanTimer = 0
SiloEverywhere.pendingTips = {}
SiloEverywhere.last = setmetatable({}, { __mode = "k" })
SiloEverywhere.silos = {}
SiloEverywhere.loaded = false
SiloEverywhere.info = nil
SiloEverywhere.infoTimer = 0
SiloEverywhere.infoHold = 0
SiloEverywhere.activatable = nil
SiloEverywhere.activatableAdded = false
SiloEverywhere.syncDirty = false
SiloEverywhere.syncTimer = 0
SiloEverywhere.syncResend = 0

function SiloEverywhere.isRealSilageActive()
    return g_modIsLoaded ~= nil and g_modIsLoaded[SiloEverywhere.REAL_SILAGE] == true
end

function SiloEverywhere.getRealSilageSetting(name, default)
    local env = _G[SiloEverywhere.REAL_SILAGE]
    local realSilage = env ~= nil and env.RealSilage or nil
    if realSilage ~= nil and realSilage[name] ~= nil then
        return realSilage[name]
    end
    return default
end

function SiloEverywhere.getWear()
    local env = _G[SiloEverywhere.REAL_SILAGE]
    local realSilage = env ~= nil and env.RealSilage or nil
    if realSilage ~= nil and realSilage.wear ~= nil then
        return realSilage.wear
    end
    return SiloEverywhere.wear
end

function SiloEverywhere.isMultiplayer()
    local info = g_currentMission ~= nil and g_currentMission.missionDynamicInfo or nil
    return info ~= nil and info.isMultiplayer == true
end

local function markDirty()
    SiloEverywhere.syncDirty = true
end

local function cellKey(ix, iz)
    return (ix + 50000) * 100000 + (iz + 50000)
end
SiloEverywhere.cellKey = cellKey

local function toCell(x, z)
    local c = SiloEverywhere.CELL
    return math.floor(x / c), math.floor(z / c)
end

local function getFillLevel(fillType, ix, iz)
    local c = SiloEverywhere.CELL
    local x0, z0 = ix * c, iz * c
    local level = DensityMapHeightUtil.getFillLevelAtArea(fillType, x0, z0, x0 + c, z0, x0, z0 + c)
    return level or 0
end

local function getFillTypeIndex(name)
    if type(name) ~= "string" or name == "" or g_fillTypeManager == nil then
        return nil
    end
    return g_fillTypeManager:getFillTypeIndexByName(string.upper(name))
end

-- Who decides what ferments into what (first claim wins, in this order):
--   1 "ast"   Advanced Silage Types (g_bunkerSiloExtension.luaMappings) - it rebuilds the silos itself
--   2 "silo"  bunker silos of the map / placed silos: a type the silo takes directly as its inputFillType -> outputFillType
--   3 "fest"  SILAGE_MAPPINGS above
--   4 "name"  map fill types found by name: X_WINDROW / CHOPPEDX -> SILO_X, X_FERMENTED, X_SILAGE
--      (then the fallbacks of the built-in table, e.g. GRASS_WINDROW -> SILAGE)
--   5 "silo~" types a silo only accepts and converts to its input first (vanilla: grass -> chaff -> silage), fill gaps only
-- A fill type that is the output of a line is never used as an input (maps where SILO_GRASS is the fermented grass).
-- Dry material (hay, straw) never ferments.
SiloEverywhere.mappingSource = {}
SiloEverywhere.mappingText = nil

local function isDryName(name)
    return name == nil or name:sub(1, 3) == "DRY" or name:find("STRAW", 1, true) ~= nil or name:find("HAY", 1, true) ~= nil
end

function SiloEverywhere.buildMappings()
    local outputOf, order, source, isOutput = {}, {}, {}, {}
    local heightManager = g_densityMapHeightManager
    local canCheck = heightManager ~= nil and heightManager:getDensityMapHeightTypeByFillTypeIndex(FillType.CHAFF) ~= nil
    -- a silage type only counts if it can lie on the ground, otherwise opening the heap would lose the material
    local function onGround(fillTypeIndex)
        return fillTypeIndex ~= nil and (not canCheck or heightManager:getDensityMapHeightTypeByFillTypeIndex(fillTypeIndex) ~= nil)
    end
    local function nameOf(index)
        return g_fillTypeManager ~= nil and g_fillTypeManager:getFillTypeNameByIndex(index) or nil
    end
    local function addIndex(input, output, src)
        if input == nil or output == nil or input == output or outputOf[input] ~= nil or isOutput[input] then
            return
        end
        if outputOf[output] ~= nil then          -- output is already an input of a stronger line
            return
        end
        if isDryName(nameOf(input)) then
            return
        end
        order[#order + 1] = input
        outputOf[input] = output
        source[input] = src
        isOutput[output] = true
    end
    local function add(inputNames, outputName, fallbackName, src)
        local output = getFillTypeIndex(outputName)
        if not onGround(output) then
            output = getFillTypeIndex(fallbackName)
            if not onGround(output) then
                return
            end
        end
        for _, name in ipairs(inputNames) do
            addIndex(getFillTypeIndex(name), output, src)
        end
    end

    -- 1 Advanced Silage Types
    local extension = g_bunkerSiloExtension
    if type(extension) == "table" and type(extension.luaMappings) == "table" then
        for _, mapping in ipairs(extension.luaMappings) do
            if type(mapping) == "table" then
                local names = {}
                for _, name in ipairs(type(mapping.extraFillTypes) == "table" and mapping.extraFillTypes or {}) do
                    names[#names + 1] = name
                end
                names[#names + 1] = mapping.input
                add(names, mapping.output, nil, "ast")
            end
        end
    end
    -- 2 + 5 bunker silos (map and placed)
    local weak = {}
    for _, silo in ipairs(SiloEverywhere.silos) do
        local input, output = silo.inputFillType, silo.outputFillType
        if input ~= nil and onGround(output) then
            addIndex(input, output, "silo")
            for fillType, accepted in pairs(silo.acceptedFillTypes or {}) do
                if accepted and fillType ~= input then
                    weak[#weak + 1] = { fillType, output }
                end
            end
        end
    end
    -- 3 built-in table (without fallback: a map type found by name beats the plain SILAGE fallback)
    for _, mapping in ipairs(SiloEverywhere.SILAGE_MAPPINGS) do
        add(mapping.inputs, mapping.output, nil, "fest")
    end
    -- 4 map fill types by name
    if g_fillTypeManager ~= nil and g_fillTypeManager.fillTypes ~= nil then
        for _, fillType in ipairs(g_fillTypeManager.fillTypes) do
            local name = fillType.name
            local base = nil
            if type(name) == "string" then
                if name:sub(-8) == "_WINDROW" then
                    base = name:sub(1, -9)
                elseif name:sub(1, 7) == "CHOPPED" and #name > 7 then
                    base = name:sub(8)
                end
            end
            if base ~= nil and base ~= "" then
                for _, candidate in ipairs({ "SILO_" .. base, base .. "_FERMENTED", name .. "_FERMENTED", base .. "_SILAGE", base .. "SILAGE" }) do
                    local output = getFillTypeIndex(candidate)
                    if output ~= nil and onGround(output) then
                        addIndex(fillType.index, output, "name")
                        break
                    end
                end
            end
        end
    end
    -- 4b fallbacks of the built-in table (GRASS_WINDROW -> SILAGE without Advanced Silage Types)
    for _, mapping in ipairs(SiloEverywhere.SILAGE_MAPPINGS) do
        if mapping.fallback ~= nil then
            add(mapping.inputs, mapping.fallback, nil, "fest")
        end
    end
    -- 5 only accepted by a silo
    for _, w in ipairs(weak) do
        addIndex(w[1], w[2], "silo~")
    end

    SiloEverywhere.outputOf = outputOf
    SiloEverywhere.inputTypes = order
    SiloEverywhere.mappingSource = source
    -- write the table to the log when it changed (map/placed silos load after the mod)
    local lines = {}
    for _, input in ipairs(order) do
        lines[#lines + 1] = string.format("  %s -> %s (%s)", tostring(nameOf(input)), tostring(nameOf(outputOf[input])), source[input])
    end
    local text = table.concat(lines, "\n")
    if text ~= SiloEverywhere.mappingText then
        SiloEverywhere.mappingText = text
        Logging.info("SiloEverywhere: fermenting on open ground (%d silos found):\n%s", #SiloEverywhere.silos, text)
    end
end

function SiloEverywhere:consoleMappings()
    SiloEverywhere.buildMappings()
    return "SiloEverywhere mappings (ast = Advanced Silage Types, silo = bunker silo, fest = built in, name = found by name, silo~ = accepted by a silo):\n" .. tostring(SiloEverywhere.mappingText)
end

local function getInputTypes()
    if SiloEverywhere.inputTypes == nil then
        SiloEverywhere.buildMappings()
    end
    return SiloEverywhere.inputTypes
end
SiloEverywhere.getInputTypes = getInputTypes

local function isInputType(fillType)
    if SiloEverywhere.inputTypes == nil then
        SiloEverywhere.buildMappings()
    end
    return fillType ~= nil and SiloEverywhere.outputOf[fillType] ~= nil
end

-- visible volume in m3 of a fill level in liters (grass swath is loose: 1000 l of grass are 6 m3 on the ground, chaff 1 m3)
local function getGroundScale(fillType)
    local scale = SiloEverywhere.GROUND_SCALE[fillType]
    if scale == nil then
        local heightType = g_densityMapHeightManager ~= nil and g_densityMapHeightManager:getDensityMapHeightTypeByFillTypeIndex(fillType) or nil
        scale = heightType ~= nil and tonumber(heightType.fillToGroundScale) or nil
        if scale == nil or scale <= 0 then
            local name = g_fillTypeManager ~= nil and g_fillTypeManager:getFillTypeNameByIndex(fillType) or nil
            scale = (fillType == FillType.GRASS_WINDROW or (type(name) == "string" and name:sub(-8) == "_WINDROW")) and 6 or 1
        end
        SiloEverywhere.GROUND_SCALE[fillType] = scale
    end
    return scale
end
SiloEverywhere.getGroundScale = getGroundScale

-- silage type a covered / opened cell turns into (old savegames: SILAGE)
local function getCellOutput(cell)
    return cell.o or FillType.SILAGE
end
SiloEverywhere.getCellOutput = getCellOutput

-- raw material a covered cell turns back into when the tarp comes off before fermentation is done
-- (cell.i, set when covering; older saves: first input that ferments into the cell's output, else chaff)
local function getCellInput(cell)
    if cell.i ~= nil then
        return cell.i
    end
    local output = getCellOutput(cell)
    for _, input in ipairs(getInputTypes()) do
        if SiloEverywhere.outputOf[input] == output then
            return input
        end
    end
    return FillType.CHAFF
end

-- swaths laid by mowers, tedders and rakes are no silage heaps (forage harvesters / loader wagons still count)
local function isSwathVehicle(vehicle)
    return type(vehicle) == "table" and (vehicle.spec_mower ~= nil or vehicle.spec_tedder ~= nil or vehicle.spec_windrower ~= nil)
end

local function getChaffLevel(ix, iz)
    local level = 0
    for _, fillType in ipairs(getInputTypes()) do
        level = level + getFillLevel(fillType, ix, iz)
    end
    return level
end

local function getCellFillType(cell)
    if cell.state == SiloEverywhere.STATE_SILAGE then
        return getCellOutput(cell)
    elseif cell.state == SiloEverywhere.STATE_OPEN then
        return FillType.CHAFF
    end
    return FillType.TARP
end

local function changeCellFillType(cell, fromType, toType)
    local c = SiloEverywhere.CELL
    local x0, z0 = cell.ix * c, cell.iz * c
    DensityMapHeightUtil.changeFillTypeAtArea(x0, z0, x0 + c, z0, x0, z0 + c, fromType, toType)
end

function SiloEverywhere.isInsideBunkerSilo(x, z)
    local margin = SiloEverywhere.SILO_MARGIN
    for _, silo in ipairs(SiloEverywhere.silos) do
        local a = silo.bunkerSiloArea
        if a ~= nil and a.dwx ~= nil and a.dhx ~= nil then
            local wl = MathUtil.vector2Length(a.dwx, a.dwz)
            local hl = MathUtil.vector2Length(a.dhx, a.dhz)
            if wl > 0 and hl > 0 then
                local dx, dz = x - a.sx, z - a.sz
                local u = (dx * a.dwx + dz * a.dwz) / wl
                local v = (dx * a.dhx + dz * a.dhz) / hl
                if u >= -margin and u <= wl + margin and v >= -margin and v <= hl + margin then
                    return true
                end
            end
        end
    end
    return false
end

function SiloEverywhere.addCell(ix, iz, value, state, ferm)
    local key = cellKey(ix, iz)
    if SiloEverywhere.cells[key] ~= nil then
        return
    end
    local c = SiloEverywhere.CELL
    if SiloEverywhere.isInsideBunkerSilo((ix + 0.5) * c, (iz + 0.5) * c) then
        return
    end
    SiloEverywhere.cells[key] = { ix = ix, iz = iz, v = value or 0, level = 0, state = state or 0, ferm = ferm or 0 }
    SiloEverywhere.keysDirty = true
    markDirty()
end

function SiloEverywhere.removeCell(key)
    SiloEverywhere.cells[key] = nil
    SiloEverywhere.keysDirty = true
    markDirty()
end

function SiloEverywhere.rebuildKeys()
    local keys = {}
    for key in pairs(SiloEverywhere.cells) do
        keys[#keys + 1] = key
    end
    SiloEverywhere.keys = keys
    SiloEverywhere.keysDirty = false
    if SiloEverywhere.scanIndex > #keys then
        SiloEverywhere.scanIndex = 1
    end
end

function SiloEverywhere.applySnapshot(list)
    local cells = {}
    for _, entry in ipairs(list) do
        cells[cellKey(entry.ix, entry.iz)] = entry
    end
    SiloEverywhere.cells = cells
    SiloEverywhere.keysDirty = true
end

function SiloEverywhere.queueTip(x, z, fillType)
    if g_server == nil then
        return
    end
    local ix, iz = toCell(x, z)
    SiloEverywhere.pendingTips[cellKey(ix, iz)] = { ix = ix, iz = iz, fillType = fillType }
end

local originalTip = DensityMapHeightUtil.tipToGroundAroundLine
DensityMapHeightUtil.tipToGroundAroundLine = function(vehicle, amount, fillType, sx, sy, sz, ex, ey, ez, ...)
    local dropped, lineOffset = originalTip(vehicle, amount, fillType, sx, sy, sz, ex, ey, ez, ...)
    if not SiloEverywhere.isPulling and amount ~= nil and amount > 0 and dropped ~= nil and dropped > 0
        and isInputType(fillType) and not isSwathVehicle(vehicle) then
        SiloEverywhere.queueTip(ex, ez, fillType)
    end
    return dropped, lineOffset
end

function SiloEverywhere.processTips()
    local reach = SiloEverywhere.TIP_REACH
    for key, tip in pairs(SiloEverywhere.pendingTips) do
        SiloEverywhere.pendingTips[key] = nil
        for dx = -reach, reach do
            for dz = -reach, reach do
                local ix, iz = tip.ix + dx, tip.iz + dz
                local existing = SiloEverywhere.cells[cellKey(ix, iz)]
                if existing ~= nil then
                    if existing.state == SiloEverywhere.STATE_OPEN then
                        existing.fresh = true                                 -- new material on top: see scan (it is not compacted yet)
                    end
                else
                    -- only the tipped type is checked here (one density query per cell while unloading)
                    local level = tip.fillType ~= nil and getFillLevel(tip.fillType, ix, iz) or getChaffLevel(ix, iz)
                    if level >= SiloEverywhere.MIN_LEVEL then
                        SiloEverywhere.addCell(ix, iz, 0)
                    end
                end
            end
        end
    end
end

local NEIGHBOURS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }

function SiloEverywhere.scan()
    if SiloEverywhere.keysDirty then
        SiloEverywhere.rebuildKeys()
    end

    local keys = SiloEverywhere.keys
    local total = #keys
    if total == 0 then
        return
    end

    local c = SiloEverywhere.CELL
    local batch = math.min(SiloEverywhere.SCAN_BATCH, total)
    for _ = 1, batch do
        if SiloEverywhere.scanIndex > total then
            SiloEverywhere.scanIndex = 1
        end
        local key = keys[SiloEverywhere.scanIndex]
        SiloEverywhere.scanIndex = SiloEverywhere.scanIndex + 1

        local cell = SiloEverywhere.cells[key]
        if cell ~= nil then
            local level = cell.state == SiloEverywhere.STATE_OPEN and getChaffLevel(cell.ix, cell.iz)
                or getFillLevel(getCellFillType(cell), cell.ix, cell.iz)
            if level < SiloEverywhere.MIN_LEVEL or SiloEverywhere.isInsideBunkerSilo((cell.ix + 0.5) * c, (cell.iz + 0.5) * c) then
                SiloEverywhere.removeCell(key)
            elseif cell.state ~= SiloEverywhere.STATE_SILAGE then
                if math.abs(cell.level - level) >= 1 then
                    markDirty()
                end
                if cell.fresh then
                    -- freshly tipped material is loose: the compaction is the fill-weighted mean of the old (compacted) and the new (0 %) layer
                    cell.fresh = nil
                    if cell.state == SiloEverywhere.STATE_OPEN and cell.level > 0 and level > cell.level + 1 then
                        cell.v = cell.v * cell.level / level
                        markDirty()
                    end
                end
                cell.level = level
                if cell.state == SiloEverywhere.STATE_OPEN and cell.v < 1 then
                    -- lateral compaction: the edge next to the frame wall is pressed by the rolled neighbours (wheels can't reach it).
                    -- Only edge cells (a neighbour without material): inside the heap new material has to be rolled again.
                    local best, isEdge = 0, false
                    for _, n in ipairs(NEIGHBOURS) do
                        local nb = SiloEverywhere.cells[cellKey(cell.ix + n[1], cell.iz + n[2])]
                        if nb == nil then
                            isEdge = true
                        elseif nb.state == SiloEverywhere.STATE_OPEN and nb.v > best then
                            best = nb.v
                        end
                    end
                    if isEdge and best > cell.v then
                        cell.v = math.min(1, cell.v + (best - cell.v) * SiloEverywhere.LATERAL)
                        if best - cell.v < 0.005 then
                            cell.v = best
                        end
                        markDirty()
                    end
                end
                for _, n in ipairs(NEIGHBOURS) do
                    local ix, iz = cell.ix + n[1], cell.iz + n[2]
                    if SiloEverywhere.cells[cellKey(ix, iz)] == nil and getChaffLevel(ix, iz) >= SiloEverywhere.MIN_LEVEL then
                        -- material that slid off this cell (spreading while rolling) keeps its compaction instead of starting at 0
                        local inherit = cell.state == SiloEverywhere.STATE_OPEN and cell.v * SiloEverywhere.INHERIT or 0
                        SiloEverywhere.addCell(ix, iz, inherit)
                    end
                end
            end
        end
    end
end

local function addGain(x, z, gain, touched)
    local ix, iz = toCell(x, z)
    local key = cellKey(ix, iz)
    local cell = SiloEverywhere.cells[key]
    if cell ~= nil and cell.state == SiloEverywhere.STATE_OPEN and not touched[key] then
        touched[key] = true
        if cell.v < 1 then
            local size = math.clamp(SiloEverywhere.SIZE_REF / math.max(cell.level, 1), SiloEverywhere.SIZE_MIN, SiloEverywhere.SIZE_MAX)
            cell.v = math.min(1, cell.v + gain * size)
            markDirty()
        end
    end
end

local function getMovedDistance(object, x, z)
    local last = SiloEverywhere.last[object]
    if last == nil then
        SiloEverywhere.last[object] = { x = x, z = z }
        return nil
    end
    local dist = MathUtil.vector2Length(x - last.x, z - last.z)
    last.x, last.z = x, z
    if dist <= 0 or dist > 2 then
        return nil
    end
    return dist
end

local function compactWheel(wheel, amount)
    local x, _, z = getWorldTranslation(wheel.driveNode)
    local dist = getMovedDistance(wheel, x, z)
    if dist == nil then
        return
    end
    if wheel.physics.contact ~= WheelContactType.GROUND_HEIGHT then
        return
    end

    local width = wheel.physics.wheelShapeWidth or 0.5
    local ax, _, az = localDirectionToWorld(wheel.driveNode, 1, 0, 0)
    local gain = dist * amount
    local touched = {}
    local reach = width / 2 + SiloEverywhere.CELL * 0.5
    for _, offset in ipairs({ -reach, -reach / 2, 0, reach / 2, reach }) do
        addGain(x + ax * offset, z + az * offset, gain, touched)
    end
end

function SiloEverywhere.compact()
    local vehicleSystem = g_currentMission.vehicleSystem
    if vehicleSystem == nil or vehicleSystem.vehicles == nil then
        return
    end

    for _, vehicle in ipairs(vehicleSystem.vehicles) do
        if vehicle.rootNode ~= nil and vehicle:getIsActive() then
            if vehicle.getWheels ~= nil then
                local wheels = vehicle:getWheels()
                local numWheels = #wheels
                if numWheels > 0 then
                    local scale = vehicle.getBunkerSiloCompacterScale ~= nil and vehicle:getBunkerSiloCompacterScale() or 1
                    local factor = math.clamp(vehicle:getTotalMass(false) / (BunkerSilo.COMPACTING_BASE_MASS or 5) * scale,
                        SiloEverywhere.FACTOR_MIN, SiloEverywhere.FACTOR_MAX)
                    local amount = SiloEverywhere.GAIN * factor / numWheels
                    for _, wheel in ipairs(wheels) do
                        if wheel.driveNode ~= nil and wheel.physics ~= nil then
                            compactWheel(wheel, amount)
                        end
                    end
                end
            end
        end
    end
end

function SiloEverywhere.getPath()
    local info = g_currentMission ~= nil and g_currentMission.missionInfo or nil
    if info == nil or info.savegameDirectory == nil then
        return nil
    end
    return info.savegameDirectory .. "/" .. SiloEverywhere.fileName
end

function SiloEverywhere.save()
    if g_server == nil then
        return
    end
    local path = SiloEverywhere.getPath()
    if path == nil then
        return
    end

    local xml = createXMLFile("siloEverywhere", path, "siloEverywhere")
    local index = 0
    local used = {}
    for _, cell in pairs(SiloEverywhere.cells) do
        local key = string.format("siloEverywhere.cell(%d)", index)
        setXMLInt(xml, key .. "#x", cell.ix)
        setXMLInt(xml, key .. "#z", cell.iz)
        setXMLInt(xml, key .. "#v", math.floor(cell.v * 255 + 0.5))
        setXMLInt(xml, key .. "#s", cell.state)
        setXMLFloat(xml, key .. "#f", cell.ferm)
        if cell.o ~= nil then
            local fillType = g_fillTypeManager:getFillTypeByIndex(cell.o)
            if fillType ~= nil then
                setXMLString(xml, key .. "#o", fillType.name)
            end
        end
        if cell.i ~= nil and cell.state == SiloEverywhere.STATE_COVERED then
            local fillType = g_fillTypeManager:getFillTypeByIndex(cell.i)
            if fillType ~= nil then
                setXMLString(xml, key .. "#i", fillType.name)
            end
        end
        if cell.g ~= nil and SiloEverywhere.groups[cell.g] ~= nil then
            setXMLInt(xml, key .. "#g", cell.g)
            used[cell.g] = true
        end
        index = index + 1
    end
    local groupIndex = 0
    for id, group in pairs(SiloEverywhere.groups) do
        if used[id] then
            local groupKey = string.format("siloEverywhere.group(%d)", groupIndex)
            setXMLInt(xml, groupKey .. "#id", id)
            for partIndex, part in ipairs(group.parts) do
                local partKey = string.format("%s.part(%d)", groupKey, partIndex - 1)
                setXMLFloat(xml, partKey .. "#x", part.x)
                setXMLFloat(xml, partKey .. "#z", part.z)
                setXMLFloat(xml, partKey .. "#r", part.ry)
                setXMLInt(xml, partKey .. "#farm", part.farmId)
                setXMLFloat(xml, partKey .. "#amount", part.amount)
                setXMLInt(xml, partKey .. "#uses", part.uses)
                if part.id ~= nil then
                    setXMLString(xml, partKey .. "#id", part.id)
                end
            end
            groupIndex = groupIndex + 1
        end
    end
    local alive = {}
    for _, vehicle in ipairs(g_currentMission.vehicleSystem.vehicles) do
        if vehicle.uniqueId ~= nil then
            alive[vehicle.uniqueId] = true
        end
    end
    local wearIndex = 0
    for id, uses in pairs(SiloEverywhere.wear) do
        if alive[id] then
            local wearKey = string.format("siloEverywhere.wear(%d)", wearIndex)
            setXMLString(xml, wearKey .. "#id", id)
            setXMLInt(xml, wearKey .. "#uses", uses)
            wearIndex = wearIndex + 1
        end
    end
    SiloEverywhereFrames.save(xml)
    saveXMLFile(xml)
    delete(xml)
end

function SiloEverywhere.load()
    local path = SiloEverywhere.getPath()
    if path == nil or not fileExists(path) then
        return
    end

    local xml = loadXMLFile("siloEverywhere", path)
    local index = 0
    while true do
        local key = string.format("siloEverywhere.cell(%d)", index)
        local ix = getXMLInt(xml, key .. "#x")
        if ix == nil then
            break
        end
        local iz = getXMLInt(xml, key .. "#z") or 0
        local v = (getXMLInt(xml, key .. "#v") or 0) / 255
        local state = getXMLInt(xml, key .. "#s") or 0
        local ferm = getXMLFloat(xml, key .. "#f") or 0
        SiloEverywhere.addCell(ix, iz, v, state, ferm)
        local groupId = getXMLInt(xml, key .. "#g")
        local cell = SiloEverywhere.cells[cellKey(ix, iz)]
        if groupId ~= nil and cell ~= nil then
            cell.g = groupId
        end
        local outputName = getXMLString(xml, key .. "#o")
        if outputName ~= nil and cell ~= nil then
            -- silage type of a mod that is no longer active: plain silage (the tarp / ground layer stays usable)
            local output = getFillTypeIndex(outputName)
            cell.o = output ~= FillType.SILAGE and output or nil
        end
        local inputName = getXMLString(xml, key .. "#i")
        if inputName ~= nil and cell ~= nil then
            local input = getFillTypeIndex(inputName)
            cell.i = isInputType(input) and input or nil
        end
        index = index + 1
    end
    index = 0
    while true do
        local groupKey = string.format("siloEverywhere.group(%d)", index)
        local id = getXMLInt(xml, groupKey .. "#id")
        if id == nil then
            break
        end
        local group = { parts = {} }
        local partIndex = 0
        while true do
            local partKey = string.format("%s.part(%d)", groupKey, partIndex)
            local x = getXMLFloat(xml, partKey .. "#x")
            if x == nil then
                break
            end
            table.insert(group.parts, {
                x = x,
                z = getXMLFloat(xml, partKey .. "#z") or 0,
                ry = getXMLFloat(xml, partKey .. "#r") or 0,
                farmId = getXMLInt(xml, partKey .. "#farm") or 1,
                amount = getXMLFloat(xml, partKey .. "#amount") or 0,
                uses = getXMLInt(xml, partKey .. "#uses") or 1,
                id = getXMLString(xml, partKey .. "#id")
            })
            partIndex = partIndex + 1
        end
        SiloEverywhere.groups[id] = group
        SiloEverywhere.nextGroup = math.max(SiloEverywhere.nextGroup, id + 1)
        index = index + 1
    end
    index = 0
    while true do
        local wearKey = string.format("siloEverywhere.wear(%d)", index)
        local id = getXMLString(xml, wearKey .. "#id")
        if id == nil then
            break
        end
        SiloEverywhere.wear[id] = getXMLInt(xml, wearKey .. "#uses") or 0
        index = index + 1
    end
    SiloEverywhereFrames.load(xml)
    delete(xml)
end

-- cover / open / uncover only on foot, so the activate key in a vehicle (manure trigger, tipping ...) never hits a heap
local function isPlayerOnFoot()
    local player = g_localPlayer
    if player == nil then
        return false
    end
    local vehicle = player.getCurrentVehicle ~= nil and player:getCurrentVehicle() or nil
    return vehicle == nil
end
SiloEverywhere.isPlayerOnFoot = isPlayerOnFoot

local function getReferencePosition()
    local player = g_localPlayer
    if player ~= nil then
        local vehicle = player.getCurrentVehicle ~= nil and player:getCurrentVehicle() or nil
        local node = vehicle ~= nil and vehicle.rootNode or player.rootNode
        if node ~= nil and node ~= 0 then
            local x, _, z = getWorldTranslation(node)
            return x, z
        end
    end

    local camera = getCamera()
    if camera ~= nil and camera ~= 0 then
        local x, _, z = getWorldTranslation(camera)
        return x, z
    end
    return nil
end

function SiloEverywhere.getPile(startKey)
    local start = SiloEverywhere.cells[startKey]
    if start == nil then
        return {}
    end

    local visited = { [startKey] = true }
    local queue = { start }
    local head = 1
    while queue[head] ~= nil and head <= SiloEverywhere.INFO_MAX_CELLS do
        local cell = queue[head]
        head = head + 1
        for _, n in ipairs(NEIGHBOURS) do
            local key = cellKey(cell.ix + n[1], cell.iz + n[2])
            local neighbour = SiloEverywhere.cells[key]
            if neighbour ~= nil and not visited[key] then
                visited[key] = true
                queue[#queue + 1] = neighbour
            end
        end
    end
    return queue
end

-- heap for the help text: like getPile, but small gaps (up to INFO_GAP cells) are bridged, so a heap with a thin spot
-- (or a client that only got part of the cells in multiplayer) still counts as one heap
function SiloEverywhere.getInfoPile(startKey)
    local start = SiloEverywhere.cells[startKey]
    if start == nil then
        return {}
    end

    local gap = SiloEverywhere.INFO_GAP + 1                              -- reach: INFO_GAP empty cells in between
    local visited = { [startKey] = true }
    local queue = { start }
    local head = 1
    while queue[head] ~= nil and head <= SiloEverywhere.INFO_MAX_CELLS do
        local cell = queue[head]
        head = head + 1
        for dx = -gap, gap do
            for dz = -gap, gap do
                local key = cellKey(cell.ix + dx, cell.iz + dz)
                local neighbour = SiloEverywhere.cells[key]
                if neighbour ~= nil and not visited[key] then
                    visited[key] = true
                    queue[#queue + 1] = neighbour
                end
            end
        end
    end
    return queue
end

-- frame the help text belongs to: the one the player / vehicle is in, else the one around the nearest heap cell
local function getInfoFrame(refX, refZ, cellX, cellZ)
    local frames = SiloEverywhereFrames
    if frames == nil or frames.getFrameAt == nil then
        return nil
    end
    local _, frame = frames.getFrameAt(refX, refZ, 2)
    if frame == nil then
        _, frame = frames.getFrameAt(cellX, cellZ, 0.5)
    end
    return frame
end

function SiloEverywhere.getFermentHours()
    local environment = g_currentMission ~= nil and g_currentMission.environment or nil
    return 24 * ((environment ~= nil and environment.daysPerPeriod) or 1)
end

function SiloEverywhere.computeInfo()
    local refX, refZ = getReferencePosition()
    if refX == nil then
        return nil
    end
    local c = SiloEverywhere.CELL
    local nearest, nearestDist, nearestX, nearestZ = nil, SiloEverywhere.INFO_RADIUS, 0, 0
    for key, cell in pairs(SiloEverywhere.cells) do
        local cx, cz = (cell.ix + 0.5) * c, (cell.iz + 0.5) * c
        local dist = MathUtil.vector2Length(cx - refX, cz - refZ)
        if dist < nearestDist then
            nearest, nearestDist, nearestX, nearestZ = key, dist, cx, cz
        end
    end
    if nearest == nil then
        return nil
    end

    -- with a frame the whole frame is the heap: all cells inside count and the amount is measured over the frame area
    -- (independent of how the heap cells are connected - in multiplayer the client only gets part of them)
    local frame = getInfoFrame(refX, refZ, nearestX, nearestZ)
    local pile = {}
    if frame ~= nil then
        for _, cell in pairs(SiloEverywhere.cells) do
            if SiloEverywhereFrames.isInside(frame, (cell.ix + 0.5) * c, (cell.iz + 0.5) * c, 0.5) then
                pile[#pile + 1] = cell
            end
        end
    end
    if #pile == 0 then
        frame = nil
        pile = SiloEverywhere.getInfoPile(nearest)
    end

    local count = { [0] = 0, [1] = 0, [2] = 0, [3] = 0 }
    local sumV, sumFerm, countV = 0, 0, 0
    local peak = 0
    local outputs = {}
    local minX, minZ, maxX, maxZ = math.huge, math.huge, -math.huge, -math.huge
    for _, cell in ipairs(pile) do
        count[cell.state] = count[cell.state] + 1
        minX, maxX = math.min(minX, cell.ix), math.max(maxX, cell.ix)
        minZ, maxZ = math.min(minZ, cell.iz), math.max(maxZ, cell.iz)
        if cell.state == SiloEverywhere.STATE_OPEN then
            peak = math.max(peak, cell.level)
            if cell.level >= SiloEverywhere.FRINGE_LEVEL then
                sumV = sumV + cell.v * cell.level                         -- fill-weighted: thin fringe cells hardly count
                countV = countV + cell.level
            end
        else
            local output = getCellOutput(cell)
            outputs[output] = (outputs[output] or 0) + 1
            if cell.state == SiloEverywhere.STATE_COVERED then
                sumFerm = sumFerm + cell.ferm
            end
        end
    end

    -- silage type of the covered / opened part (the most common one)
    local output, outputCount = FillType.SILAGE, 0
    for fillTypeIndex, n in pairs(outputs) do
        if n > outputCount then
            output, outputCount = fillTypeIndex, n
        end
    end

    local dominant = 0
    for state = 1, 3 do
        if count[state] > count[dominant] then
            dominant = state
        end
    end

    -- measuring area: the frame (+0.5 m, the walls stand outside the line) or the bounding box of the heap cells
    local sx, sz, wx, wz, hx, hz
    if frame ~= nil then
        local corners = SiloEverywhereFrames.getCorners({ x = frame.x, z = frame.z, ry = frame.ry, len = frame.len + 1, wid = frame.wid + 1 })
        sx, sz = corners[1][1], corners[1][2]
        wx, wz = corners[2][1], corners[2][2]
        hx, hz = corners[4][1], corners[4][2]
    else
        sx, sz = minX * c, minZ * c
        wx, wz = (maxX + 1) * c, minZ * c
        hx, hz = minX * c, (maxZ + 1) * c
    end
    local function measure(fillTypeIndex)
        return DensityMapHeightUtil.getFillLevelAtArea(fillTypeIndex, sx, sz, wx, wz, hx, hz) or 0
    end

    local fillType = FillType.TARP
    local level = 0
    local volume = 0
    if dominant == SiloEverywhere.STATE_OPEN then
        local best = -1
        for _, inputType in ipairs(getInputTypes()) do
            local part = measure(inputType)
            level = level + part
            volume = volume + part / 1000 * getGroundScale(inputType)
            if part > best then
                best = part
                fillType = inputType
            end
        end
    else
        if dominant == SiloEverywhere.STATE_SILAGE then
            fillType = output
        end
        level = measure(fillType)
    end

    if dominant == SiloEverywhere.STATE_OPEN then
        output = SiloEverywhere.outputOf[fillType] or FillType.SILAGE        -- what covering would make of it
    end
    local info = { key = nearest, x = nearestX, z = nearestZ, level = level, state = dominant, fillType = fillType, output = output }
    -- dynamic reach for the actions: measured to the heap outline (nearest cell) or the frame, not a fixed circle,
    -- a bit more at tall heaps whose low fringe is cleared away
    local heapHeight = 0
    for _, cell in ipairs(pile) do
        heapHeight = math.max(heapHeight, (cell.level or 0) / 1000 * getGroundScale(cell.state == SiloEverywhere.STATE_OPEN and fillType or output))
    end
    local reach = math.min(SiloEverywhere.ACTION_REACH_MAX, SiloEverywhere.ACTION_REACH + 0.5 * heapHeight)
    info.reachable = nearestDist <= reach
        or (frame ~= nil and SiloEverywhereFrames.isInside(frame, refX, refZ, SiloEverywhere.ACTION_FRAME_GROW))
    local average = countV > 0 and sumV / countV or (count[0] > 0 and 1 or 0)
    info.percent = average >= 0.995 and 100 or math.floor(average * 100)   -- 99.5 % and more counts as fully compacted
    if count[1] > 0 then
        local percent = sumFerm / count[1] / SiloEverywhere.getFermentHours()
        info.fermenting = math.min(100, math.ceil(percent * 100))
    end

    -- small or flat piles (swath, leftovers) are no heap: no "cover" offer, so nobody covers a meadow by accident.
    -- In a frame the player built the silo on purpose, there only the volume counts.
    local height = peak / 1000 * getGroundScale(fillType)
    local isHeap = volume >= SiloEverywhere.COVER_MIN_VOLUME and (frame ~= nil or height >= SiloEverywhere.COVER_MIN_HEIGHT)
    if dominant == SiloEverywhere.STATE_OPEN and isHeap and (SiloEverywhere.isRealSilageActive() or average >= SiloEverywhere.COVER_MIN) then
        info.action = "cover"
    elseif dominant == SiloEverywhere.STATE_FERMENTED then
        info.action = "open"
    elseif dominant == SiloEverywhere.STATE_COVERED then
        info.action = "uncover"                                              -- tarp off before the end: fermentation is lost
    end
    return info
end

local function getText(name)
    return g_i18n:getText(name, SiloEverywhere.modName)
end

function SiloEverywhere.updateActivatable(info)
    local system = g_currentMission.activatableObjectsSystem
    if system == nil then
        return
    end

    if SiloEverywhere.activatable == nil then
        SiloEverywhere.activatable = SiloEverywhereActivatable.new()
    end

    local wanted = info ~= nil and info.action ~= nil and info.reachable and isPlayerOnFoot()
    if wanted then
        SiloEverywhere.activatable.activateText = getText(info.action == "cover" and "se_cover" or info.action == "uncover" and "se_uncover" or "se_open")
    end

    if wanted and not SiloEverywhere.activatableAdded then
        system:addActivatable(SiloEverywhere.activatable)
        SiloEverywhere.activatableAdded = true
    elseif not wanted and SiloEverywhere.activatableAdded then
        system:removeActivatable(SiloEverywhere.activatable)
        SiloEverywhere.activatableAdded = false
    end
end

function SiloEverywhere.updateInfo(dt)
    SiloEverywhere.infoTimer = SiloEverywhere.infoTimer - dt
    if SiloEverywhere.infoTimer <= 0 then
        SiloEverywhere.infoTimer = SiloEverywhere.INFO_INTERVAL
        local info = next(SiloEverywhere.cells) ~= nil and SiloEverywhere.computeInfo() or nil
        if info ~= nil then
            SiloEverywhere.info = info
            SiloEverywhere.infoHold = SiloEverywhere.INFO_HOLD
        elseif SiloEverywhere.info ~= nil then
            SiloEverywhere.info.reachable = false                         -- the held help text stays a moment, the action not
        end
    end

    SiloEverywhere.infoHold = SiloEverywhere.infoHold - dt
    if SiloEverywhere.infoHold <= 0 then
        SiloEverywhere.info = nil
    end

    local info = SiloEverywhere.info
    SiloEverywhere.updateActivatable(info)
    if info == nil then
        return
    end

    local fillTypeIndex = info.state == SiloEverywhere.STATE_OPEN and info.fillType or info.output or FillType.SILAGE
    local fillType = g_fillTypeManager:getFillTypeByIndex(fillTypeIndex)
    local title = fillType ~= nil and fillType.title or ""
    g_currentMission:addExtraPrintText(string.format("%s %s: %d", g_i18n:getText("info_fillLevel"), title, info.level))
    if info.state == SiloEverywhere.STATE_OPEN then
        g_currentMission:addExtraPrintText(string.format("%s %d%%", g_i18n:getText("info_compacting"), info.percent))
    elseif info.fermenting ~= nil then
        g_currentMission:addExtraPrintText(string.format("%s %d%%", g_i18n:getText("info_fermenting"), info.fermenting))
    end
end

function SiloEverywhere.showMessage(key, a, b, text)
    local message = getText(key)
    if key == "se_needSacks" then
        message = string.format(message, a or 0, b or 0)
    elseif key == "se_spoilReport" or key == "se_sacksReturned" or key == "se_sacksWorn" then
        message = string.format(message, a or 0)
    elseif key == "se_needFoil" then
        message = string.format(message, text or "")
    end
    if g_currentMission ~= nil and g_currentMission.addIngameNotification ~= nil then
        g_currentMission:addIngameNotification(FSBaseMission.INGAME_NOTIFICATION_OK, message)
    end
end

function SiloEverywhere.sendMessage(connection, key, a, b, text)
    if connection ~= nil then
        connection:sendEvent(SiloEverywhereMessageEvent.new(key, a or 0, b or 0, text or ""))
    else
        SiloEverywhere.showMessage(key, a, b, text)
    end
end

local function getPerimeter(cells)
    local members = {}
    for _, cell in ipairs(cells) do
        members[cellKey(cell.ix, cell.iz)] = true
    end
    local edges = 0
    for _, cell in ipairs(cells) do
        for _, n in ipairs(NEIGHBOURS) do
            if not members[cellKey(cell.ix + n[1], cell.iz + n[2])] then
                edges = edges + 1
            end
        end
    end
    return edges * SiloEverywhere.CELL
end

local function getSearchArea(cells)
    local c = SiloEverywhere.CELL
    local sumX, sumZ = 0, 0
    for _, cell in ipairs(cells) do
        sumX = sumX + (cell.ix + 0.5) * c
        sumZ = sumZ + (cell.iz + 0.5) * c
    end
    local cx, cz = sumX / #cells, sumZ / #cells
    local radius = 0
    for _, cell in ipairs(cells) do
        radius = math.max(radius, MathUtil.vector2Length((cell.ix + 0.5) * c - cx, (cell.iz + 0.5) * c - cz))
    end
    return cx, cz, radius + SiloEverywhere.getRealSilageSetting("SACK_SEARCH_EXTRA", SiloEverywhere.SACK_SEARCH_EXTRA)
end

local function findSackPallets(sackType, cx, cz, radius)
    local pallets, total = {}, 0
    for _, vehicle in ipairs(g_currentMission.vehicleSystem.vehicles) do
        if vehicle.spec_pallet ~= nil and vehicle.getFillUnitFillType ~= nil and vehicle:getFillUnitFillType(1) == sackType then
            local level = vehicle:getFillUnitFillLevel(1)
            if level > 0 then
                local x, _, z = getWorldTranslation(vehicle.rootNode)
                if MathUtil.vector2Length(x - cx, z - cz) <= radius then
                    local _, ry = getWorldRotation(vehicle.rootNode)
                    table.insert(pallets, {
                        vehicle = vehicle,
                        level = level,
                        x = x,
                        z = z,
                        ry = ry,
                        farmId = vehicle:getOwnerFarmId(),
                        id = vehicle.uniqueId,
                        uses = SiloEverywhere.getWear()[vehicle.uniqueId] or 0
                    })
                    total = total + level
                end
            end
        end
    end
    table.sort(pallets, function(a, b)
        return a.uses > b.uses
    end)
    return pallets, total
end

local function findFoilRack(cx, cz, radius)
    local rackFile = SiloEverywhere.getRealSilageSetting("FOIL_RACK_FILE", "siloFoilRack")
    local found = nil
    for _, vehicle in ipairs(g_currentMission.vehicleSystem.vehicles) do
        local file = vehicle.configFileName
        if file ~= nil and file:find(rackFile, 1, true) ~= nil then
            local x, _, z = getWorldTranslation(vehicle.rootNode)
            if MathUtil.vector2Length(x - cx, z - cz) <= radius then
                if vehicle:getFillUnitFillLevel(1) >= 1 and vehicle:getFillUnitFillLevel(2) >= 1 then
                    return vehicle
                end
                found = found or vehicle
            end
        end
    end
    return found
end

function SiloEverywhere.takeMaterials(cells)
    local sackType = g_fillTypeManager:getFillTypeIndexByName("SILOSACKS")
    if sackType == nil then
        return true
    end

    local group = { parts = {} }
    local cx, cz, radius = getSearchArea(cells)
    local perMeter = SiloEverywhere.getRealSilageSetting("SACKS_PER_METER", SiloEverywhere.SACKS_PER_METER)
    local needed = math.ceil(getPerimeter(cells) * perMeter)
    local pallets, total = findSackPallets(sackType, cx, cz, radius)
    if total < needed then
        return false, "se_needSacks", needed, math.floor(total)
    end

    local rack, siloFoilType, underFoilType
    if SiloEverywhere.getRealSilageSetting("FOIL_RACK_REQUIRED", false) then
        rack = findFoilRack(cx, cz, radius)
        if rack == nil then
            return false, "se_needRack"
        end
        siloFoilType = g_fillTypeManager:getFillTypeIndexByName("SILOFOIL")
        underFoilType = g_fillTypeManager:getFillTypeIndexByName("UNDERFOIL")
        local missing = {}
        if rack:getFillUnitFillLevel(1) < 1 then
            table.insert(missing, getText("se_siloFoil"))
        end
        if rack:getFillUnitFillLevel(2) < 1 then
            table.insert(missing, getText("se_underFoil"))
        end
        if #missing > 0 then
            return false, "se_needFoil", 0, 0, table.concat(missing, ", ")
        end
    end

    if rack ~= nil then
        rack:addFillUnitFillLevel(rack:getOwnerFarmId(), 1, -1, siloFoilType, ToolType.UNDEFINED, nil)
        rack:addFillUnitFillLevel(rack:getOwnerFarmId(), 2, -1, underFoilType, ToolType.UNDEFINED, nil)
    end

    local remaining = needed
    for _, entry in ipairs(pallets) do
        if remaining <= 0 then
            break
        end
        local take = math.min(entry.level, remaining)
        table.insert(group.parts, { x = entry.x, z = entry.z, ry = entry.ry, farmId = entry.farmId, id = entry.id, amount = take, uses = entry.uses + 1 })
        entry.vehicle:addFillUnitFillLevel(entry.vehicle:getOwnerFarmId(), 1, -take, sackType, ToolType.UNDEFINED, nil)
        remaining = remaining - take
    end
    return true, nil, nil, nil, nil, group
end

function SiloEverywhere.returnSacks(group, connection)
    local env = _G[SiloEverywhere.REAL_SILAGE]
    local realSilage = env ~= nil and env.RealSilage or nil
    if realSilage == nil or realSilage.returnParts == nil then
        return
    end
    local returned, worn = realSilage.returnParts(group.parts)
    if returned > 0 then
        SiloEverywhere.sendMessage(connection, "se_sacksReturned", math.floor(returned))
    end
    if worn > 0 then
        SiloEverywhere.sendMessage(connection, "se_sacksWorn", math.floor(worn))
    end
end

-- silage type of a heap: output of the input type with the most material in it (one type per heap, like a bunker silo
-- with Advanced Silage Types: a mixed heap of grass and some chaff becomes grass silage)
function SiloEverywhere.getPileOutput(cells)
    local best, bestLevel = nil, -1
    for _, inputType in ipairs(getInputTypes()) do
        local level = 0
        for _, cell in ipairs(cells) do
            level = level + getFillLevel(inputType, cell.ix, cell.iz)
        end
        if level > bestLevel then
            best, bestLevel = inputType, level
        end
    end
    return best ~= nil and SiloEverywhere.outputOf[best] or FillType.SILAGE, best
end

-- visible volume (m3) of the open material on the given cells
function SiloEverywhere.getPileVolume(cells)
    local volume = 0
    for _, cell in ipairs(cells) do
        for _, inputType in ipairs(getInputTypes()) do
            volume = volume + getFillLevel(inputType, cell.ix, cell.iz) / 1000 * getGroundScale(inputType)
        end
    end
    return volume
end

function SiloEverywhere.coverPile(key, connection)
    local cells, sumV, countV = {}, 0, 0
    local groupId = nil
    for _, cell in ipairs(SiloEverywhere.getPile(key)) do
        if cell.state == SiloEverywhere.STATE_OPEN then
            cells[#cells + 1] = cell
            if cell.level >= SiloEverywhere.FRINGE_LEVEL then
                sumV = sumV + cell.v * cell.level                         -- fill-weighted: thin fringe cells hardly count
                countV = countV + cell.level
            end
        end
    end
    if #cells == 0 or SiloEverywhere.getPileVolume(cells) < SiloEverywhere.COVER_MIN_VOLUME then
        return
    end

    if SiloEverywhere.isRealSilageActive() then
        local ok, messageKey, a, b, text, group = SiloEverywhere.takeMaterials(cells)
        if not ok then
            SiloEverywhere.sendMessage(connection, messageKey, a, b, text)
            return
        end
        if group ~= nil and #group.parts > 0 then
            groupId = SiloEverywhere.nextGroup
            SiloEverywhere.nextGroup = groupId + 1
            SiloEverywhere.groups[groupId] = group
        end
    elseif countV > 0 and sumV / countV < SiloEverywhere.COVER_MIN then
        return
    end

    local output, input = SiloEverywhere.getPileOutput(cells)
    for _, cell in ipairs(cells) do
        for _, inputType in ipairs(getInputTypes()) do
            changeCellFillType(cell, inputType, FillType.TARP)
        end
        cell.state = SiloEverywhere.STATE_COVERED
        cell.ferm = 0
        cell.g = groupId
        cell.o = output ~= FillType.SILAGE and output or nil
        cell.i = input
    end
    markDirty()
    SiloEverywhere.sendMessage(connection, "se_covered")
end

function SiloEverywhere.openPile(key, connection)
    local spoiledType = nil
    if SiloEverywhere.isRealSilageActive() then
        spoiledType = g_fillTypeManager:getFillTypeIndexByName("SILAGE_SPOILED")
    end
    local range = SiloEverywhere.getRealSilageSetting("SPOIL_NONE", SiloEverywhere.SPOIL_NONE)
        - SiloEverywhere.getRealSilageSetting("SPOIL_FULL", SiloEverywhere.SPOIL_FULL)

    local total, spoiled = 0, 0
    local openedGroups = {}
    for _, cell in ipairs(SiloEverywhere.getPile(key)) do
        if cell.state == SiloEverywhere.STATE_FERMENTED then
            total = total + 1
            if cell.g ~= nil then
                openedGroups[cell.g] = true
                cell.g = nil
            end
            local target = getCellOutput(cell)
            if spoiledType ~= nil then
                local none = SiloEverywhere.getRealSilageSetting("SPOIL_NONE", SiloEverywhere.SPOIL_NONE)
                local chance = math.clamp((none - cell.v) / range, 0, 1)
                if chance > 0 and math.random() < chance then
                    target = spoiledType
                    spoiled = spoiled + 1
                end
            end
            changeCellFillType(cell, FillType.TARP, target)
            cell.state = SiloEverywhere.STATE_SILAGE
        end
    end
    if total == 0 then
        return
    end

    for id in pairs(openedGroups) do
        local group = SiloEverywhere.groups[id]
        SiloEverywhere.groups[id] = nil
        if group ~= nil then
            SiloEverywhere.returnSacks(group, connection)
        end
    end
    markDirty()
    SiloEverywhere.sendMessage(connection, "se_opened")
    local percent = math.floor(spoiled / total * 100 + 0.5)
    if percent > 0 then
        SiloEverywhere.sendMessage(connection, "se_spoilReport", percent)
    end
end

-- take the tarp off a heap that is still fermenting: the fermentation is lost, the heap is raw material again
-- (compaction stays, the silo sacks of Real Silage go back on pallets)
function SiloEverywhere.uncoverPile(key, connection)
    local total = 0
    local openedGroups = {}
    for _, cell in ipairs(SiloEverywhere.getPile(key)) do
        if cell.state == SiloEverywhere.STATE_COVERED then
            total = total + 1
            if cell.g ~= nil then
                openedGroups[cell.g] = true
                cell.g = nil
            end
            changeCellFillType(cell, FillType.TARP, getCellInput(cell))
            cell.state = SiloEverywhere.STATE_OPEN
            cell.ferm = 0
            cell.o = nil
            cell.i = nil
            cell.fresh = nil
        end
    end
    if total == 0 then
        return
    end
    for id in pairs(openedGroups) do
        local group = SiloEverywhere.groups[id]
        SiloEverywhere.groups[id] = nil
        if group ~= nil then
            SiloEverywhere.returnSacks(group, connection)
        end
    end
    markDirty()
    SiloEverywhere.sendMessage(connection, "se_uncovered")
end

function SiloEverywhere.requestAction(key, action, connection)
    if g_server == nil or SiloEverywhere.cells[key] == nil then
        return
    end
    if action == "cover" then
        SiloEverywhere.coverPile(key, connection)
    elseif action == "open" then
        SiloEverywhere.openPile(key, connection)
    elseif action == "uncover" then
        SiloEverywhere.uncoverPile(key, connection)
    end
    SiloEverywhere.infoTimer = 0
end

function SiloEverywhere.sendAction(info)
    if g_server ~= nil then
        SiloEverywhere.requestAction(info.key, info.action, nil)
        return
    end
    local cell = SiloEverywhere.cells[info.key]
    if cell ~= nil and g_client ~= nil then
        g_client:getServerConnection():sendEvent(SiloEverywhereActionEvent.new(cell.ix, cell.iz, info.action))
    end
end

function SiloEverywhere:onHourChanged()
    if g_server == nil then
        return
    end
    local limit = SiloEverywhere.getFermentHours()
    for _, cell in pairs(SiloEverywhere.cells) do
        if cell.state == SiloEverywhere.STATE_COVERED then
            cell.ferm = cell.ferm + 1
            if cell.ferm >= limit then
                cell.state = SiloEverywhere.STATE_FERMENTED
            end
            markDirty()
        end
    end
end

SiloEverywhereActivatable = {}
local SiloEverywhereActivatable_mt = Class(SiloEverywhereActivatable)

function SiloEverywhereActivatable.new()
    local self = setmetatable({}, SiloEverywhereActivatable_mt)
    self.activateText = ""
    return self
end

function SiloEverywhereActivatable:getIsActivatable()
    local info = SiloEverywhere.info
    return info ~= nil and info.action ~= nil and info.reachable and isPlayerOnFoot() and g_gui.currentGui == nil
end

function SiloEverywhereActivatable:run()
    local info = SiloEverywhere.info
    if info == nil or info.action == nil or not info.reachable or not isPlayerOnFoot() then
        return
    end
    local request = { key = info.key, action = info.action }
    if info.action == "uncover" then
        -- tarp off before the end: the fermentation so far is lost, ask first
        YesNoDialog.show(function(yes)
            if yes and SiloEverywhere.cells[request.key] ~= nil then
                SiloEverywhere.sendAction(request)
            end
        end, nil, string.format(getText("se_uncoverConfirm"), info.fermenting or 0), getText("se_uncover"))
        return
    elseif info.action ~= "cover" then
        SiloEverywhere.sendAction(info)
        return
    end

    -- covering: ask first (taking the tarp off again before the end costs the fermentation)
    local fillType = g_fillTypeManager:getFillTypeByIndex(info.fillType)
    local output = g_fillTypeManager:getFillTypeByIndex(info.output or FillType.SILAGE)
    local text = string.format(getText("se_coverConfirm"), fillType ~= nil and fillType.title or "",
        g_i18n:formatVolume(info.level, 0), output ~= nil and output.title or "")
    YesNoDialog.show(function(yes)
        if yes and SiloEverywhere.cells[request.key] ~= nil then
            SiloEverywhere.sendAction(request)
        end
    end, nil, text, getText("se_cover"))
end

function SiloEverywhereActivatable:getDistance(x, y, z)
    local info = SiloEverywhere.info
    if info == nil then
        return math.huge
    end
    return MathUtil.vector2Length(x - info.x, z - info.z)
end

function SiloEverywhere.updateSync(dt)
    if not SiloEverywhere.isMultiplayer() then
        return
    end

    SiloEverywhere.syncTimer = SiloEverywhere.syncTimer + dt
    SiloEverywhere.syncResend = SiloEverywhere.syncResend + dt
    if SiloEverywhere.syncTimer < SiloEverywhere.SYNC_INTERVAL then
        return
    end

    if SiloEverywhere.syncDirty or SiloEverywhere.syncResend >= SiloEverywhere.SYNC_RESEND then
        SiloEverywhere.syncTimer = 0
        SiloEverywhere.syncResend = 0
        SiloEverywhere.syncDirty = false
        g_server:broadcastEvent(SiloEverywhereSyncEvent.new(), false)
    end
end

function SiloEverywhere:update(dt)
    if g_currentMission == nil then
        return
    end

    if g_currentMission:getIsClient() then
        SiloEverywhere.updateInfo(dt)
    end

    if g_server ~= nil and not SiloEverywhere.loaded then
        SiloEverywhere.loaded = true
        SiloEverywhere.load()
    end

    SiloEverywhereFrames.update(dt)

    if g_server == nil then
        return
    end

    SiloEverywhere.processTips()

    SiloEverywhere.scanTimer = SiloEverywhere.scanTimer + dt
    if SiloEverywhere.scanTimer >= SiloEverywhere.SCAN_INTERVAL then
        SiloEverywhere.scanTimer = 0
        SiloEverywhere.scan()
    end

    if next(SiloEverywhere.cells) ~= nil then
        SiloEverywhere.compact()
    end

    SiloEverywhere.updateSync(dt)
end

local function heapHeight(x, z)
    local y = getTerrainHeightAtWorldPos(g_terrainNode, x, 0, z)
    local height = DensityMapHeightUtil.getHeightAtWorldPos(x, y, z)
    if height ~= nil and height > y then
        y = height
    end
    return y + 0.05
end

local function getColor(value)
    if value >= SiloEverywhere.GOOD then
        return 0.1, 0.8, 0.2
    elseif value >= SiloEverywhere.MID then
        return 0.9, 0.8, 0.1
    end
    return 0.9, 0.15, 0.1
end

function SiloEverywhere:draw()
    if g_currentMission == nil or not g_currentMission:getIsClient() then
        return
    end
    SiloEverywhereFrames.draw()
    if not SiloEverywhere.isRealSilageActive() or not SiloEverywhere.getRealSilageSetting("showGrid", true) then
        return
    end
    if g_gui:getIsGuiVisible() or next(SiloEverywhere.cells) == nil then
        return
    end

    local camera = getCamera()
    if camera == nil or camera == 0 then
        return
    end

    local camX, _, camZ = getWorldTranslation(camera)
    local c = SiloEverywhere.CELL
    local arm = c * 0.3
    for _, cell in pairs(SiloEverywhere.cells) do
        if cell.state == SiloEverywhere.STATE_OPEN then
            local cx, cz = (cell.ix + 0.5) * c, (cell.iz + 0.5) * c
            if math.abs(cx - camX) < SiloEverywhere.DRAW_RADIUS and math.abs(cz - camZ) < SiloEverywhere.DRAW_RADIUS then
                local r, g, b = getColor(cell.v)
                local y = heapHeight(cx, cz)
                drawDebugLine(cx - arm, y, cz, r, g, b, cx + arm, y, cz, r, g, b, true)
                drawDebugLine(cx, y, cz - arm, r, g, b, cx, y, cz + arm, r, g, b, true)
            end
        end
    end
end

function SiloEverywhere:loadMap()
    SiloEverywhere.buildMappings()
    addConsoleCommand("seMappings", "Shows what ferments into what on open ground (Silo Everywhere)", "consoleMappings", SiloEverywhere)
    g_messageCenter:subscribe(MessageType.HOUR_CHANGED, SiloEverywhere.onHourChanged, SiloEverywhere)
    SiloEverywhereFrames.loadMap()
end

function SiloEverywhere:deleteMap()
    g_messageCenter:unsubscribeAll(SiloEverywhere)
    removeConsoleCommand("seMappings")
    SiloEverywhere.mappingText = nil
    SiloEverywhereFrames.deleteMap()
    SiloEverywhere.activatableAdded = false
    SiloEverywhere.cells = {}
    SiloEverywhere.keys = {}
    SiloEverywhere.pendingTips = {}
    SiloEverywhere.silos = {}
    SiloEverywhere.loaded = false
    SiloEverywhere.inputTypes = nil
    SiloEverywhere.outputOf = {}
    SiloEverywhere.GROUND_SCALE = {}
end

BunkerSilo.load = Utils.overwrittenFunction(BunkerSilo.load, function(self, superFunc, ...)
    local result = superFunc(self, ...)
    table.insert(SiloEverywhere.silos, self)
    SiloEverywhere.inputTypes = nil          -- new silo (map or bought): rebuild the mappings on next use
    return result
end)

BunkerSilo.delete = Utils.prependedFunction(BunkerSilo.delete, function(self)
    table.removeElement(SiloEverywhere.silos, self)
    SiloEverywhere.inputTypes = nil
end)

FSCareerMissionInfo.saveToXMLFile = Utils.appendedFunction(FSCareerMissionInfo.saveToXMLFile, function()
    SiloEverywhere.save()
end)

addModEventListener(SiloEverywhere)
