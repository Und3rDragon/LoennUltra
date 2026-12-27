-- Layout of trigger labels: the text rectangle, stretching so whole words stay
-- visible, moving overlapping labels apart and hit testing clicks on them.
--
-- Ported from FontLoennPlugin so the editor does not need the mod anymore.

local configs = require("configs")
local fonts = require("fonts")
local textLayout = require("text_layout")

local triggerText = {}

local PADDING = 3
local MAX_ITERATIONS = 16
local CENTER_TOLERANCE = 7
local NEIGHBOUR_PADDING = 3
local NEIGHBOUR_PADDING_MAX = 6

-- Room names can be reused across documents. Neither the room nor its
-- trigger objects should be kept alive by the label cache.
local roomLayouts = setmetatable({}, {__mode = "k"})

-- --------------------------------------------------------------------------
-- Text rectangle
-- --------------------------------------------------------------------------

function triggerText.getRect(text, x, y, width, height, font, fontSize)
    return textLayout.getRect(text, x, y, width, height, font, fontSize)
end

function triggerText.stretchRect(x, y, width, height, text, fontSize, font)
    return textLayout.stretchRect(x, y, width, height, text, fontSize, font)
end

-- --------------------------------------------------------------------------
-- Overlap extrusion (small separation solver, ported from the plugin)
-- --------------------------------------------------------------------------

local function center(rect)
    return rect.x + rect.width / 2, rect.y + rect.height / 2
end

local function isOutsideRoom(rect, roomRect)
    if not roomRect or not configs.font.ignoreOutOfRoomTextExtruding then
        return false
    end

    return rect.x + rect.width < roomRect.x
        or rect.x > roomRect.x + roomRect.width
        or rect.y + rect.height < roomRect.y
        or rect.y > roomRect.y + roomRect.height
end

local function isOverlapping(a, b, padding)
    return not (a.x + a.width <= b.x - 2 * padding
        or a.x >= b.x + b.width + 2 * padding
        or a.y + a.height <= b.y - 2 * padding
        or a.y >= b.y + b.height + 2 * padding)
end

local function getOverlap(a, b, padding)
    local overlapX = math.min(a.x + a.width, b.x + b.width) - math.max(a.x, b.x) + 2 * padding
    local overlapY = math.min(a.y + a.height, b.y + b.height) - math.max(a.y, b.y) + 2 * padding

    return overlapX, overlapY
end

local function centersClose(a, b)
    local ax, ay = center(a)
    local bx, by = center(b)

    return math.abs(ax - bx) <= CENTER_TOLERANCE and math.abs(ay - by) <= CENTER_TOLERANCE
end

local function sign(value)
    return value > 0 and 1 or value < 0 and -1 or 0
end

-- --------------------------------------------------------------------------
-- Spatial grid
--
-- The solver only ever compares labels that are close to each other, so a
-- uniform grid keeps it from testing every pair in the room (which made big
-- rooms with many triggers very slow).
-- --------------------------------------------------------------------------

local GRID_CELL_SIZE = 64

local function gridKey(gx, gy)
    return gx * 100003 + gy
end

local function addToGrid(grid, index, rect)
    local firstX = math.floor(rect.x / GRID_CELL_SIZE)
    local firstY = math.floor(rect.y / GRID_CELL_SIZE)
    local lastX = math.floor((rect.x + rect.width) / GRID_CELL_SIZE)
    local lastY = math.floor((rect.y + rect.height) / GRID_CELL_SIZE)

    for gx = firstX, lastX do
        for gy = firstY, lastY do
            local key = gridKey(gx, gy)
            local cell = grid[key]

            if not cell then
                cell = {}
                grid[key] = cell
            end

            cell[#cell + 1] = index
        end
    end
end

local function buildGrid(rects)
    local grid = {}

    for index, rect in ipairs(rects) do
        addToGrid(grid, index, rect)
    end

    return grid
end

-- Calls the callback for every pair of labels that share a grid cell, each pair
-- exactly once
local function forEachNearbyPair(grid, callback)
    local seen = {}

    for _, cell in pairs(grid) do
        local count = #cell

        for i = 1, count - 1 do
            local a = cell[i]

            for j = i + 1, count do
                local b = cell[j]
                local low, high = a, b

                if low > high then
                    low, high = high, low
                end

                local key = low * 100003 + high

                if not seen[key] then
                    seen[key] = true

                    callback(low, high)
                end
            end
        end
    end
end

-- Rectangles whose centers are close are arranged in a row or column instead of
-- being pushed around
local function disperseGroups(rects, roomRect)
    local grid = {}
    local processed = {}

    for i = 1, #rects do
        if not isOutsideRoom(rects[i], roomRect) then
            local cx, cy = center(rects[i])

            local key = gridKey(math.floor(cx / GRID_CELL_SIZE), math.floor(cy / GRID_CELL_SIZE))
            local cell = grid[key]

            if not cell then
                cell = {}
                grid[key] = cell
            end

            cell[#cell + 1] = i
        end
    end

    for _, cell in pairs(grid) do
        local count = #cell

        for i = 1, count - 1 do
            local firstIndex = cell[i]

            if not processed[firstIndex] then
                processed[firstIndex] = true

                local group = {firstIndex}

                for j = i + 1, count do
                    local otherIndex = cell[j]

                    if not processed[otherIndex] and centersClose(rects[firstIndex], rects[otherIndex]) then
                        group[#group + 1] = otherIndex
                        processed[otherIndex] = true
                    end
                end

                if #group > 1 then
                    local base = rects[group[1]]
                    local baseX, baseY = center(base)
                    local totalWidth = (PADDING + base.width) * #group - PADDING
                    local totalHeight = (PADDING + base.height) * #group - PADDING
                    local startX = baseX - totalWidth / 2
                    local startY = baseY - totalHeight / 2

                    for position, rectIndex in ipairs(group) do
                        local rect = rects[rectIndex]
                        local newX, newY

                        if rect.height > rect.width then
                            newX = startX + (position - 1) * (PADDING + base.width)
                            newY = baseY - rect.height / 2

                        else
                            newY = startY + (position - 1) * (PADDING + base.height)
                            newX = baseX - rect.width / 2
                        end

                        rect.offsetX = (rect.offsetX or 0) + newX - rect.x
                        rect.offsetY = (rect.offsetY or 0) + newY - rect.y
                        rect.x = newX
                        rect.y = newY
                    end
                end
            end
        end
    end
end

local function separate(rects, roomRect, neighbourCount, outOfRoom)
    local moves = {}

    for i = 1, #rects do
        moves[i] = {dx = 0, dy = 0, count = 0}
    end

    local grid = buildGrid(rects)

    forEachNearbyPair(grid, function(i, j)
        if outOfRoom[i] or outOfRoom[j] then
            return
        end

        local density = (neighbourCount[i] + neighbourCount[j]) / 2
        local padding = math.min(PADDING * density / NEIGHBOUR_PADDING_MAX, PADDING)
        local overlapX, overlapY = getOverlap(rects[i], rects[j], padding)

        if overlapX > 0 and overlapY > 0 then
            local ax, ay = center(rects[i])
            local bx, by = center(rects[j])
            local dx, dy = bx - ax, by - ay
            local distance = math.sqrt(dx * dx + dy * dy)

            if distance < 0.001 then
                dx, dy = 0, 1
                distance = 1
            end

            local directionX, directionY = dx / distance, dy / distance
            local separation = math.min(overlapX, overlapY) / 2

            if overlapX < overlapY then
                directionX = sign(directionX)
                directionY = 0

            else
                directionX = 0
                directionY = sign(directionY)
            end

            moves[i].dx = moves[i].dx - directionX * separation
            moves[i].dy = moves[i].dy - directionY * separation
            moves[i].count = moves[i].count + 1

            moves[j].dx = moves[j].dx + directionX * separation
            moves[j].dy = moves[j].dy + directionY * separation
            moves[j].count = moves[j].count + 1
        end
    end)

    for i = 1, #rects do
        local move = moves[i]

        if move.count > 0 then
            local dx, dy = move.dx / move.count, move.dy / move.count

            rects[i].offsetX = (rects[i].offsetX or 0) + dx
            rects[i].offsetY = (rects[i].offsetY or 0) + dy
            rects[i].x = rects[i].x + dx
            rects[i].y = rects[i].y + dy
        end
    end
end

-- Moves overlapping labels apart and returns nothing, the result is stored in
-- the rects themselves as offsetX/offsetY
local function extrude(rects, roomRect)
    local neighbourCount = {}
    local outOfRoom = {}

    for i = 1, #rects do
        neighbourCount[i] = 0
        outOfRoom[i] = isOutsideRoom(rects[i], roomRect)
    end

    forEachNearbyPair(buildGrid(rects), function(i, j)
        if isOverlapping(rects[i], rects[j], NEIGHBOUR_PADDING) then
            neighbourCount[i] = neighbourCount[i] + 1
            neighbourCount[j] = neighbourCount[j] + 1
        end
    end)

    disperseGroups(rects, roomRect)

    for _ = 1, MAX_ITERATIONS do
        separate(rects, roomRect, neighbourCount, outOfRoom)
    end
end

-- --------------------------------------------------------------------------
-- Per room cache
-- --------------------------------------------------------------------------

-- A handler can derive its label from arbitrary fields or language data.
-- Compare the actual displayed text and ordered geometry before solving.
function triggerText.updateRoom(room, triggerList)
    local triggers = require("triggers")
    local fontSize = fonts.size(triggers.getTriggerFontSize(room))
    local font = fonts.font
    local settings = configs.font
    local layout = roomLayouts[room]

    if not layout or #layout.inputs ~= #triggerList or layout.font ~= font or layout.size ~= fontSize
        or layout.lineHeight ~= font:getLineHeight() or layout.width ~= room.width or layout.height ~= room.height
        or layout.extrude ~= settings.extrudeOverlappingTriggerText
        or layout.ignoreOutside ~= settings.ignoreOutOfRoomTextExtruding then
        layout = {
            inputs = {}, font = font, size = fontSize, lineHeight = font:getLineHeight(),
            width = room.width, height = room.height,
            extrude = settings.extrudeOverlappingTriggerText,
            ignoreOutside = settings.ignoreOutOfRoomTextExtruding
        }
    end

    local byTrigger = layout.byTrigger
    for index, trigger in ipairs(triggerList) do
        local text = triggers.triggerText(room, trigger)
        local x, y = trigger.x or 0, trigger.y or 0
        local width, height = trigger.width or 16, trigger.height or 16
        local input = layout.inputs[index]

        if not input or input.text ~= text or input.x ~= x or input.y ~= y
            or input.width ~= width or input.height ~= height then
            layout.inputs[index] = {text = text, x = x, y = y, width = width, height = height}
            layout.rects = nil
        end

        if layout.rects and byTrigger and byTrigger[trigger] ~= layout.rects[index] then
            byTrigger = nil
        end
    end

    if not layout.rects then
        local rects = {}
        for index, input in ipairs(layout.inputs) do
            local x, y, width, height = triggerText.stretchRect(input.x, input.y, input.width, input.height, input.text, fontSize)
            rects[index] = triggerText.getRect(input.text, x, y, width, height, font, fontSize)
        end

        if layout.extrude then
            extrude(rects, {x = 0, y = 0, width = room.width or 0, height = room.height or 0})
        end
        layout.rects = rects
        byTrigger = nil
    end

    -- Replacements and swaps with identical layout inputs only need rebinding.
    if not byTrigger then
        byTrigger = setmetatable({}, {__mode = "k"})
        for index, trigger in ipairs(triggerList) do
            byTrigger[trigger] = layout.rects[index]
        end
        layout.byTrigger = byTrigger
        roomLayouts[room] = layout
    end
end

function triggerText.invalidate(room)
    if room then
        roomLayouts[room] = nil
    end
end

function triggerText.getOffset(trigger, room)
    local layout = roomLayouts[room]
    local rect = layout and layout.byTrigger[trigger]

    if not rect then
        return 0, 0
    end

    return rect.offsetX or 0, rect.offsetY or 0
end

-- A click can arrive after a mutation but before the next batch rebuild.
function triggerText.findTriggerAt(room, x, y, filter)
    if not room.triggers then
        return nil
    end

    triggerText.updateRoom(room, room.triggers)
    for trigger, rect in pairs(roomLayouts[room].byTrigger) do
        if x >= rect.x and x < rect.x + rect.width and y >= rect.y and y < rect.y + rect.height
            and (not filter or filter(trigger)) then
            return trigger
        end
    end
end

function triggerText.clearCache()
    textLayout.clearCache()
    roomLayouts = setmetatable({}, {__mode = "k"})
end

-- Text metrics change with the font, and so do the cached label rectangles
fonts.addOnChanged(function()
    triggerText.clearCache()

    local success, celesteRender = pcall(require, "celeste_render")

    if success then
        celesteRender.clearBatchingTasks()
        celesteRender.invalidateRoomCache()
    end
end)

return triggerText
