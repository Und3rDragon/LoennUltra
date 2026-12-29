-- TODO - Add history to mouse based resize and movement
-- TODO - Look into selections targets after redo/undo

local state = require("loaded_state")
local utils = require("utils")
local configs = require("configs")
local viewportHandler = require("viewport_handler")
local selectionUtils = require("selections")
local drawing = require("utils.drawing")
local colors = require("consts.colors")
local appearance = require("selection_appearance")
local selectionItemUtils = require("selection_item_utils")
local keyboardHelper = require("utils.keyboard")
local toolUtils = require("tool_utils")
local history = require("history")
local snapshotUtils = require("snapshot_utils")
local layerHandlers = require("layer_handlers")
local placementUtils = require("placement_utils")
local cursorUtils = require("utils.cursor")
local nodeStruct = require("structs.node")
local tiles = require("tiles")
local hotkeyHandler = require("hotkey_handler")
local subLayers = require("sub_layers")
local tools = require("tools")
local decals = require("decals")
local atlases = require("atlases")
local decalTransform = require("decal_transform")
local celesteRender = require("celeste_render")
local snapshot = require("structs.snapshot")
local logging = require("logging")

local tool = {}

tool._type = "tool"
tool.name = "selection"
tool.group = "placement"
tool.order = 7
tool.image = nil

-- Selection keeps its single/multi layer selection in memory across tool switches.
tool.keepLayerStateInMemory = true

tool.layer = "allLayers"
tool.subLayer = -1
tool.validLayers = {
    "allLayers",
    "tilesFg",
    "tilesBg",
    "entities",
    "triggers",
    "decalsFg",
    "decalsBg"
}

local allLayers = {
    _persistenceName = "AllLayers",

    "tilesFg",
    "tilesBg",
    "entities",
    "triggers",
    "decalsFg",
    "decalsBg"
}

local selectedLayerItems = {"allLayers"}

local dragStartX, dragStartY = nil, nil
local coverStartX, coverStartY, coverStartWidth, coverStartyHeight = nil, nil, nil, nil
local dragMovementTotalX, dragMovementTotalY = 0, 0

local selectionRectangle = nil
local selectionCompleted = true
local selectionTargets = state.selectionToolTargets
local selectionPreviews = state.selectionToolPreviews
local selectionCycleTargets = {}
local selectionCycleIndex = 1

local resizeDirection = nil
local resizeDirectionPreview = nil
local resizeLastOffsetX = nil
local resizeLastOffsetY = nil

local movementActive = false
local movementLastOffsetX = nil
local movementLastOffsetY = nil

local previousCursor = nil
local decalGesture, decalHover, legacyDecalResize, resizeItemsBefore
local runSelectionCommand, legacyDecalMove

local function cancelDecalGesture()
    if decalGesture then
        require("input_handler").cancelMouseCapture()
    end
    decalHover = nil
end

local copyTargets = nil

local selectionMovementKeys = {
    {"itemMoveLeft", -1, 0},
    {"itemMoveRight", 1, 0},
    {"itemMoveUp", 0, -1},
    {"itemMoveDown", 0, 1},
}

local selectionResizeKeys = {
    {"itemResizeLeftGrow", 1, 0, -1, 0},
    {"itemResizeRightGrow", 1, 0, 1, 0},
    {"itemResizeUpGrow", 0, 1, 0, -1},
    {"itemResizeDownGrow", 0, 1, 0, 1},
    {"itemResizeLeftShrink", -1, 0, -1, 0},
    {"itemResizeRightShrink", -1, 0, 1, 0},
    {"itemResizeUpShrink", 0, -1, 0, -1},
    {"itemResizeDownShrink", 0, -1, 0, 1}
}

local selectionFlipKeys = {
    {"itemFlipHorizontal", true, false},
    {"itemFlipVertical", false, true}
}

local selectionRotationKeys = {
    {"itemRotateLeft", -1},
    {"itemRotateRight", 1}
}

function tool.getSelectionTargets()
    return state.selectionToolTargets
end

function tool.getSelectionPreviews()
    return state.selectionToolPreviews
end

function tool.setSelectionTargets(targets)
    cancelDecalGesture()
    resizeDirectionPreview = nil
    state.selectionToolTargets = targets
    selectionTargets = targets
end

-- Selected triggers draw their label in the highlight color. Labels live inside
-- the room batch, so the trigger layer is rebuilt once the selection settled
-- (not on every update while dragging, that would rebuild the room each frame)
local function redrawTriggerLabels()
    local room = state.getSelectedRoom()

    if room and configs.font.highlightSelectedTriggerText then
        toolUtils.redrawTargetLayer(room, {"triggers"})
    end
end

function tool.setSelectionPreviews(previews)
    state.selectionToolPreviews = previews
    selectionPreviews = previews
end

local function applySelectedLayerItems()
    cancelDecalGesture()
    local hasAll = false
    local layers = {}

    for _, layer in ipairs(selectedLayerItems) do
        if layer == "allLayers" then
            hasAll = true

        else
            table.insert(layers, layer)
        end
    end

    -- All is a real, independently selectable item. It is a superset for the actual selection
    -- query, but the UI still shows exactly the entries the user selected.
    if hasAll then
        tool.layer = allLayers

    elseif #layers == 1 then
        tool.layer = layers[1]

    else
        tool.layer = layers
    end
end

local function resetSelectedLayerItems(layer)
    selectedLayerItems = {}

    if layer == "allLayers" then
        table.insert(selectedLayerItems, "allLayers")

    elseif type(layer) == "table" then
        for _, name in ipairs(layer) do
            table.insert(selectedLayerItems, name)
        end

    else
        table.insert(selectedLayerItems, layer)
    end
end

function tool.setLayer(layer, subLayer)
    resetSelectedLayerItems(layer)
    applySelectedLayerItems()

    tool.subLayer = subLayer

    toolUtils.sendLayerEvent(tool, layer, subLayer)

    if layer ~= "allLayers" then
        subLayers.setLayerForceRender(layer, subLayer, true)
    end

    return false
end

function tool.selectSingleLayer(layer, subLayer)
    resetSelectedLayerItems(layer)
    applySelectedLayerItems()

    tool.subLayer = subLayer or -1

    return true
end

-- The first time the selection tool is opened in a session, make sure the tool state and the
-- visible "All" row agree. Later switches keep the user's chosen layer(s) if still available.
local hasSelectedOnce = false

function tool.selected()
    local groups = state.subLayers and state.subLayers[tool.layer]
    local missingGroup = tool.subLayer and tool.subLayer ~= -1 and not (groups and groups[tool.subLayer])

    if not hasSelectedOnce or missingGroup then
        hasSelectedOnce = true
        tool.setLayer("allLayers", -1)
    end
end

function tool.isLayerSelected(layer)
    for _, selectedLayer in ipairs(selectedLayerItems) do
        if selectedLayer == layer then
            return true
        end
    end

    return false
end

function tool.toggleLayerSelection(layer)
    -- A single selected item cannot be toggled off by itself. Doing that used to fall back to
    -- another layer, which made the other row flash.
    if #selectedLayerItems == 1 and selectedLayerItems[1] == layer then
        return false
    end

    local found

    for index, selectedLayer in ipairs(selectedLayerItems) do
        if selectedLayer == layer then
            found = index

            break
        end
    end

    if found then
        table.remove(selectedLayerItems, found)

    else
        table.insert(selectedLayerItems, layer)
    end

    if #selectedLayerItems == 0 then
        table.insert(selectedLayerItems, "entities")
    end

    applySelectedLayerItems()

    tool.subLayer = -1

    return true
end

local function selectionChanged(x, y, width, height, fromClick)
    local room = state.getSelectedRoom()

    -- Clicking a trigger label selects the trigger even when the click misses the
    -- (often small) trigger rectangle itself
    if fromClick and room and configs.font.selectTriggerByClickingText and subLayers.getShouldLayerRender("triggers", -1) then
        local onTriggers = tool.isLayerSelected("allLayers") or tool.isLayerSelected("triggers")

        if onTriggers then
            local triggers = layerHandlers.getHandler("triggers")
            local trigger = require("trigger_text").findTriggerAt(room, x, y, function(item)
                return subLayers.getShouldLayerRender("triggers", item._editorLayer or 0)
                    and triggers.selectionFilterPredicate(room, "triggers", tool.subLayer, item)
            end)

            if trigger then
                local rects = {}

                selectionUtils.getSelectionsForItem(room, "triggers", trigger, rects)

                -- Keep only the main node so the context window can resize it
                for _, node in pairs(rects) do
                    if node.node == 0 then
                        rects = {node}
                        break
                    end
                end

                tool.setSelectionPreviews(rects)
                redrawTriggerLabels()

                return
            end
        end
    end

    -- Only update if needed
    if fromClick or not selectionRectangle or x ~= selectionRectangle.x or y ~= selectionRectangle.y or math.abs(width) ~= selectionRectangle.width or math.abs(height) ~= selectionRectangle.height then
        selectionRectangle = utils.rectangle(x, y, width, height)
        selectionRectangle.fromClick = fromClick

        local newSelections = selectionUtils.getSelectionsForRoomInRectangle(room, tool.layer, tool.subLayer, selectionRectangle)

        if fromClick then
            selectionUtils.orderSelectionsByScore(newSelections)

            if #newSelections > 0 and utils.equals(newSelections, selectionCycleTargets, false) then
                selectionCycleIndex = utils.mod1(selectionCycleIndex + 1, #newSelections)

            else
                selectionCycleIndex = 1
            end

            selectionCycleTargets = newSelections
            tool.setSelectionPreviews({selectionCycleTargets[selectionCycleIndex]})

        else
            tool.setSelectionPreviews(newSelections)
            selectionCycleTargets = {}
            selectionCycleIndex = 0
        end
    end
end

local function movementAttemptToActivate(cursorX, cursorY)
    if selectionTargets and #selectionTargets > 0 and not movementActive then
        local cursorRectangle = utils.rectangle(cursorX - 1, cursorY - 1, 3, 3)

        -- Can only start moving with cursor if we are currently over a existing selection
        for _, preview in ipairs(selectionTargets) do
            if utils.aabbCheck(cursorRectangle, preview) then
                movementActive = true

                return true
            end
        end
    end

    return movementActive
end

local function drawSelectionArea(room)
    if selectionRectangle and not resizeDirection and selectionRectangle.width >= 1 and selectionRectangle.height >= 1 then
        viewportHandler.drawRelativeTo(room.x, room.y, function()
            appearance.drawMarquee(selectionRectangle)
        end)
    end
end

-- Selections of hidden layers are not drawn either
local function targetIsVisible(target)
    return subLayers.getShouldLayerRender(target.layer or tool.layer, -1)
end

local function drawItemSelections(room, completeColor, previewColor)
    local drawnItems = {}

    viewportHandler.drawRelativeTo(room.x, room.y, function()
            for _, preview in ipairs(selectionPreviews) do
                local item = preview.item

                if not drawnItems[item] and targetIsVisible(preview) then
                    drawnItems[item] = true

                    selectionItemUtils.drawSelected(room, preview.layer, item, previewColor)
                end
            end

        for _, target in ipairs(selectionTargets) do
            local item = target.item

            if not drawnItems[item] and targetIsVisible(target) then
                drawnItems[item] = true

                selectionItemUtils.drawSelected(room, target.layer, item, completeColor)
            end
        end
    end)
end

local function drawSelectionRectanglesCommon(room, targets, borderColor, fillColor, alreadyDrawn, marquee)
    alreadyDrawn = alreadyDrawn or {}

    if targets then
        -- Draw all fills then borders
        -- Greatly reduces amount of setColor calls
        -- TODO - See if we can use sprite batches here
        viewportHandler.drawRelativeTo(room.x, room.y, function()
            drawing.callKeepOriginalColor(function()
                love.graphics.setColor(fillColor)

                for _, target in ipairs(targets) do
                    local x, y = target.x, target.y
                    local width, height = target.width, target.height

                    -- A tile preview describes the entire grid footprint, including empty
                    -- cells. Tinting it would mask the neutral box in All Layers mode.
                    if not (marquee and tiles.tileLayers[target.layer])
                        and not alreadyDrawn[target.item] and targetIsVisible(target) then
                        love.graphics.rectangle("fill", x, y, width, height)
                    end
                end
            end)

            drawing.callKeepOriginalColor(function()
                love.graphics.setColor(borderColor)

                for _, target in ipairs(targets) do
                    local x, y = target.x, target.y
                    local width, height = target.width, target.height

                    local item = target.item
                    local node = target.node or 0

                    alreadyDrawn[item] = alreadyDrawn[item] or {}

                    if not alreadyDrawn[item][node] and targetIsVisible(target) then
                        local tileFootprint = marquee and tiles.tileLayers[target.layer]
                        if tileFootprint then
                            love.graphics.setColor(appearance.marqueeBorder)
                        end
                        love.graphics.rectangle("line", x, y, width, height)
                        if tileFootprint then
                            love.graphics.setColor(borderColor)
                        end

                        alreadyDrawn[item][node] = true
                    end
                end
            end)
        end)
    end
end

local function drawSelectionRectangles(room, completeBorder, completeFill, previewBorder, previewFill, gizmo)
    local drawnSelections = {}

    local marquee = selectionRectangle and not selectionRectangle.fromClick
    drawSelectionRectanglesCommon(room, selectionPreviews, previewBorder, previewFill, drawnSelections, marquee)
    local targets = gizmo and gizmo.others or selectionTargets
    if targets and #targets > 0 then
        drawSelectionRectanglesCommon(room, targets, completeBorder, completeFill, drawnSelections)
    end
end

local function drawAxisBoundMovementLines(room)
    viewportHandler.drawRelativeTo(room.x, room.y, function()
        drawing.callKeepOriginalColor(function()
            local roomWidth, roomHeight = room.width, room.height
            local coverX, coverY, coverWidth, coverHeight = coverStartX, coverStartY, coverStartWidth, coverStartyHeight

            -- Make length slightly shorter to prevent overlapping at the selection area
            local lengthOffset = 1

            love.graphics.setColor(colors.selectionAxisBoundMovementLines)

            -- Draw from room borders towards selection
            -- Left
            if coverX >= 0 then
                drawing.drawDashedLine(0, coverY, coverX - lengthOffset, coverY)
                drawing.drawDashedLine(0, coverY + coverHeight, coverX - lengthOffset, coverY + coverHeight)
            end

            -- Right
            if coverX + coverWidth <= roomWidth then
                drawing.drawDashedLine(roomWidth, coverY, coverX + coverWidth + lengthOffset, coverY)
                drawing.drawDashedLine(roomWidth, coverY + coverHeight, coverX + coverWidth + lengthOffset, coverY + coverHeight)
            end

            -- Top
            if coverY >= 0 then
                drawing.drawDashedLine(coverX, 0, coverX, coverY - lengthOffset)
                drawing.drawDashedLine(coverX + coverWidth, 0, coverX + coverWidth, coverY - lengthOffset)
            end

            -- Bottom
            if coverY + coverHeight <= roomHeight then
                drawing.drawDashedLine(coverX, roomHeight, coverX, coverY + coverHeight + lengthOffset)
                drawing.drawDashedLine(coverX + coverWidth, roomHeight, coverX + coverWidth, coverY + coverHeight + lengthOffset)
            end
        end)
    end)
end

local function drawAxisBoundSelectionArea(room)
    if selectionPreviews then
        local fillColor = colors.selectionAxisBoundSelectionBackground

        local areaX, areaY, areaWidth, areaHeight = utils.coverRectangles(selectionPreviews)

        if #selectionPreviews > 1 then
            viewportHandler.drawRelativeTo(room.x, room.y, function()
                drawing.callKeepOriginalColor(function()
                    love.graphics.setColor(fillColor)

                    love.graphics.rectangle("fill", areaX, areaY, areaWidth, areaHeight)
                end)
            end)
        end
    end
end

local function drawAxisBoundMovement(room)
    if room and selectionPreviews and not resizeDirectionPreview and movementActive then
        local axisBound = keyboardHelper.modifierHeld(configs.editor.movementAxisBoundModifier)

        if axisBound then
            drawAxisBoundMovementLines(room)
            drawAxisBoundSelectionArea(room)
        end
    end
end

local function getMoveCallback(room, layer, targets, offsetX, offsetY, redrawInCallback)
    local backingMatrices = tiles.getBackingMatrices(targets)

    return function()
        local redraw = false

        tiles.beforeSelectionChanges(room, targets, backingMatrices)

        for _, item in ipairs(targets) do
            local moved = selectionItemUtils.moveSelection(room, layer, item, offsetX, offsetY)

            if moved then
                redraw = true
            end

            if redraw and redrawInCallback then
                selectionUtils.redrawTargetLayers(room, selectionTargets)
            end
        end

        return redraw
    end
end

local function getResizeCallback(room, layer, targets, offsetX, offsetY, directionX, directionY, redrawInCallback, mouseDrag)
    return function()
        local redraw = false

        for _, item in ipairs(targets) do
            local resized = selectionItemUtils.resizeSelection(room, layer, item, offsetX, offsetY, directionX, directionY, mouseDrag and "drag" or nil)

            if resized then
                redraw = true
            end

            if redraw and redrawInCallback then
                selectionUtils.redrawTargetLayers(room, selectionTargets)
            end
        end

        return redraw
    end
end

local function getRotationCallback(room, layer, targets, direction, redrawInCallback)
    local backingMatrices = tiles.getBackingMatrices(targets)

    return function()
        local redraw = false

        tiles.beforeSelectionChanges(room, targets, backingMatrices)

        for _, item in ipairs(targets) do
            local rotated = selectionItemUtils.rotateSelection(room, layer, item, direction)

            if rotated then
                redraw = true
            end
        end

        if redraw and redrawInCallback then
            selectionUtils.redrawTargetLayers(room, selectionTargets)
        end

        return redraw
    end
end

local function getAreaFlipCallback(room, layer, targets, horizontal, vertical, redrawInCallback, area)
    local backingMatrices = tiles.getBackingMatrices(targets)
    local targetArea = area or utils.rectangle(utils.coverRectangles(targets))

    return function()
        local redraw = false

        tiles.beforeSelectionChanges(room, targets, backingMatrices)

        for _, item in ipairs(targets) do
            local flipped = selectionItemUtils.areaFlipSelection(room, layer, item, horizontal, vertical, targetArea)

            if flipped then
                redraw = true
            end
        end

        if redraw and redrawInCallback then
            selectionUtils.redrawTargetLayers(room, selectionTargets)
        end

        return redraw
    end
end

local function getFlipCallback(room, layer, targets, horizontal, vertical, redrawInCallback)
    local backingMatrices = tiles.getBackingMatrices(targets)

    return function()
        local redraw = false

        tiles.beforeSelectionChanges(room, targets, backingMatrices)

        for _, item in ipairs(targets) do
            local flipped = selectionItemUtils.flipSelection(room, layer, item, horizontal, vertical)

            if flipped then
                redraw = true
            end
        end

        if redraw and redrawInCallback then
            selectionUtils.redrawTargetLayers(room, selectionTargets)
        end

        return redraw
    end
end

local function retainDecalTargets(targets)
    for _, target in ipairs(targets) do
        if target.layer == "decalsFg" or target.layer == "decalsBg" then
            -- Deletion mutates the selection list in place. Earlier decal commands
            -- still need the original set of targets after a layer is restored.
            return table.shallowcopy(targets)
        end
    end
    return targets
end

local function moveItems(room, layer, targets, offsetX, offsetY, callForward)
    targets = retainDecalTargets(targets)
    local forward = getMoveCallback(room, layer, targets, offsetX, offsetY)
    local backward = getMoveCallback(room, layer, targets, -offsetX, -offsetY, true)
    local snapshot, redraw = snapshotUtils.roomLayerRevertableSnapshot(forward, backward, room, layer, "Selection moved", callForward)

    return snapshot, redraw
end

local function resizeItems(room, layer, targets, offsetX, offsetY, directionX, directionY, callForward, mouseDrag)
    targets = retainDecalTargets(targets)
    local forward = getResizeCallback(room, layer, targets, offsetX, offsetY, directionX, directionY, false, mouseDrag)
    local backward = getResizeCallback(room, layer, targets, -offsetX, -offsetY, directionX, directionY, true, mouseDrag)
    local snapshot, redraw = snapshotUtils.roomLayerRevertableSnapshot(forward, backward, room, layer, "Selection resized", callForward)

    return snapshot, redraw
end

local function rotateItems(room, layer, targets, direction, callForward)
    targets = retainDecalTargets(targets)
    local forward = getRotationCallback(room, layer, targets, direction)
    local backward = getRotationCallback(room, layer, targets, -direction, true)
    local snapshot, redraw = snapshotUtils.roomLayerRevertableSnapshot(forward, backward, room, layer, "Selection resized", callForward)

    return snapshot, redraw
end

local function flipItems(room, layer, targets, horizontal, vertical, callForward)
    targets = retainDecalTargets(targets)
    local forward = getFlipCallback(room, layer, targets, horizontal, vertical)
    local backward = getFlipCallback(room, layer, targets, horizontal, vertical, true)
    local snapshot, redraw = snapshotUtils.roomLayerRevertableSnapshot(forward, backward, room, layer, "Selection resized", callForward)

    return snapshot, redraw
end

local function areaFlipItems(room, layer, targets, horizontal, vertical, area)
    targets = retainDecalTargets(targets)
    local forward = getAreaFlipCallback(room, layer, targets, horizontal, vertical, false, area)
    local backward = getAreaFlipCallback(room, layer, targets, horizontal, vertical, true, area)
    local snapshot, redraw = snapshotUtils.roomLayerRevertableSnapshot(forward, backward, room, layer, "Selection resized")

    return snapshot, redraw
end

local function getRelevantNodeAddSelections(layer, selections)
    -- If a entity/trigger has multiple selections
    -- Then we add the one with the highest node value
    local targetsBestNode = {}

    for _, selection in ipairs(selections) do
        local bestNode = targetsBestNode[selection.item] or 0

        if selection.node or bestNode < selection.node then
            targetsBestNode[selection.item] = selection.node
        end
    end

    local relevantSelections = {}

    for _, selection in ipairs(selections) do
        local bestNode = targetsBestNode[selection.item] or 0

        if selection.node == bestNode then
            table.insert(relevantSelections, selection)
        end
    end

    return relevantSelections
end

local function addNode(room, layer, targets)
    local relevantLayers = selectionUtils.selectionTargetLayers(selectionTargets)
    local snapshot, redraw, selectionsBefore = snapshotUtils.roomLayersSnapshot(function()
        local redraw = false
        local selectionsBefore = utils.deepcopy(selectionTargets)
        local newTargets = {}

        local relevantSelections = getRelevantNodeAddSelections(layer, targets)
        local addSelections = keyboardHelper.modifierHeld(configs.editor.selectionAddModifier)

        for _, selection in ipairs(relevantSelections) do
            local added = selectionItemUtils.addNodeToSelection(room, selection.layer, selection)

            if added then
                local item = selection.item
                local node = selection.node

                -- Make sure selection nodes for the target is correct
                for _, target in ipairs(targets) do
                    if target.item == item then
                        if target.node > node then
                            target.node += 1
                        end
                    end
                end

                if addSelections then
                    -- Add new node to selections
                    local rectangles = selectionUtils.getSelectionsForItem(room, selection.layer, item)

                    -- Nodes are off by one here since the main entity would be the first rectangle
                    -- We also insert after the target node, meaning the total offset is two
                    local nodeRectangle = rectangles[node + 2]

                    nodeRectangle.item = item
                    nodeRectangle.node = node + 1

                    table.insert(newTargets, nodeRectangle)
                end

                redraw = true
            end
        end

        for _, newTarget in ipairs(newTargets) do
            table.insert(targets, newTarget)
        end

        return redraw, selectionsBefore
    end, room, relevantLayers, "Node Added")

    return snapshot, redraw
end

local function getSelectionTargetCorners(targets)
    local tlx, tly = math.huge, math.huge
    local brx, bry = -math.huge, -math.huge

    for _, target in ipairs(targets or selectionTargets) do
        tlx = math.min(tlx, target.x)
        tly = math.min(tly, target.y)

        brx = math.max(brx, target.x + target.width)
        bry = math.max(bry, target.y + target.height)
    end

    return tlx, tly, brx, bry
end

-- TODO - Improve decal logic, currently can't copy paste between bg <-> fg
local function pasteItems(room, layer, targets)
    local pasteCentered = configs.editor.pasteCentered
    local relevantLayers = selectionUtils.selectionTargetLayers(targets)
    local snapshot = snapshotUtils.roomLayersSnapshot(function()
        local layerItems = {}
        local newTargets = {}

        local cursorX, cursorY = toolUtils.getCursorPositionInRoom(viewportHandler.getMousePosition())

        local tlx, tly, brx, bry = getSelectionTargetCorners(targets)
        local width, height = brx - tlx, bry - tly
        local widthOffset = pasteCentered and math.floor(width / 2) or 0
        local heightOffset = pasteCentered and math.floor(height / 2) or 0

        -- Make sure items that are already on the grid stay on it
        local offsetX, offsetY = cursorX - tlx - widthOffset, cursorY - tly - heightOffset
        local offsetGridX, offsetGridY = placementUtils.getGridPosition(offsetX, offsetY, false)

        for _, target in ipairs(targets) do
            local item = target.item
            local targetLayer = target.layer

            item.x += offsetGridX
            item.y += offsetGridY
            target.x += offsetGridX
            target.y += offsetGridY

            placementUtils.finalizePlacement(room, targetLayer, item)
            placementUtils.addSubLayer(item, targetLayer, tool.subLayer)

            if type(item.nodes) == "table" then
                for _, node in ipairs(item.nodes) do
                    node.x += offsetGridX
                    node.y += offsetGridY
                end
            end

            -- Add the new item to the correct layer
            -- Tiles handle this in the finalizePlacement call
            if not tiles.tileLayers[targetLayer] then
                local targetItems = layerItems[targetLayer]

                if not targetItems then
                    local handler = layerHandlers.getHandler(targetLayer)

                    if handler and handler.getRoomItems then
                        targetItems = handler.getRoomItems(room, targetLayer)
                        layerItems[targetLayer] = targetItems
                    end
                end

                if targetItems then
                    table.insert(targetItems, item)
                end
            end

            -- Special case tile layer selections
            if tiles.tileLayers[targetLayer] then
                table.insert(newTargets, target)

            else
                -- Add preview for all main and node parts of the item
                -- Makes more sense for visuals after a paste
                selectionUtils.getSelectionsForItem(room, targetLayer, item, newTargets)
            end
        end

        tool.setSelectionTargets(newTargets)
        tiles.selectionsChanged(newTargets)

        return relevantLayers
    end, room, relevantLayers, "Selection Pasted")

    return snapshot, relevantLayers
end

local function getSelectedDecalTargets()
    local targets = {}
    local seen = {}

    for _, list in ipairs({selectionTargets or {}, selectionPreviews or {}}) do
        for _, target in ipairs(list) do
            local item = target.item
            local layer = target.layer

            if item and item._type == "decal"
                and (layer == "decalsFg" or layer == "decalsBg")
                and not seen[item] then
                seen[item] = true
                table.insert(targets, target)
            end
        end
    end

    return targets
end

local function moveSelectedDecals(targetLayer)
    local room = state.getSelectedRoom()

    if not room then
        return false
    end

    local targets = getSelectedDecalTargets()
    local moving = {}

    for _, target in ipairs(targets) do
        if target.layer ~= targetLayer then
            table.insert(moving, target)
        end
    end

    if #moving == 0 then
        return false
    end

    local moved = {}
    local snapshot, redraw = snapshotUtils.roomLayersSnapshot(function()
        for _, target in ipairs(moving) do
            local item = target.item
            local source = room[target.layer]
            local destination = room[targetLayer]

            for index = #source, 1, -1 do
                if source[index] == item then
                    table.remove(source, index)
                end
            end

            table.insert(destination, item)
            target.layer = targetLayer
            moved[item] = true
        end

        for _, preview in ipairs(selectionPreviews or {}) do
            if moved[preview.item] then
                preview.layer = targetLayer
            end
        end

        return true
    end, room, {"decalsFg", "decalsBg"}, targetLayer == "decalsFg"
        and "Move Decals to Foreground" or "Move Decals to Background")

    if redraw then
        history.addSnapshot(snapshot)
        toolUtils.redrawTargetLayer(room, {"decalsFg", "decalsBg"})
    end

    return true
end

local function handleDecalLayerKeys(room, key)
    if key == configs.editor.decalToForeground then
        return moveSelectedDecals("decalsFg")

    elseif key == configs.editor.decalToBackground then
        return moveSelectedDecals("decalsBg")
    end

    return false
end

local function handleItemMovementKeys(room, key, scancode, isrepeat)
    for _, movementData in ipairs(selectionMovementKeys) do
        local configKey, offsetX, offsetY = movementData[1], movementData[2], movementData[3]
        local targetKey = configs.editor[configKey]

        if not keyboardHelper.modifierHeld(configs.editor.precisionModifier) then
            offsetX *= 8
            offsetY *= 8
        end

        if targetKey == key then
            runSelectionCommand(room, moveItems, selectionItemUtils.moveSelection, "Selection moved", offsetX, offsetY)

            return true
        end
    end

    return false
end

local function handleItemResizeKeys(room, key, scancode, isrepeat)
    for _, resizeData in ipairs(selectionResizeKeys) do
        local configKey, offsetX, offsetY, directionX, directionY = resizeData[1], resizeData[2], resizeData[3], resizeData[4], resizeData[5]
        local targetKey = configs.editor[configKey]

        if not keyboardHelper.modifierHeld(configs.editor.precisionModifier) then
            offsetX *= 8
            offsetY *= 8
        end

        if targetKey == key then
            runSelectionCommand(room, resizeItems, selectionItemUtils.resizeSelection, "Selection resized", offsetX, offsetY, directionX, directionY)

            return true
        end
    end

    return false
end

local function handleItemRotateKeys(room, key, scancode, isrepeat)
    for _, rotationData in ipairs(selectionRotationKeys) do
        local configKey, direction = rotationData[1], rotationData[2]
        local targetKey = configs.editor[configKey]

        if targetKey == key then
            runSelectionCommand(room, rotateItems, selectionItemUtils.rotateSelection, "Selection rotated", direction)

            return true
        end
    end

    return false
end

local function handleItemFlipKeys(room, key, scancode, isrepeat)
    for _, flipData in ipairs(selectionFlipKeys) do
        local configKey, horizontal, vertical = flipData[1], flipData[2], flipData[3]
        local targetKey = configs.editor[configKey]

        if targetKey == key then
            runSelectionCommand(room, flipItems, selectionItemUtils.flipSelection, "Selection flipped", horizontal, vertical)

            return true
        end
    end

    return false
end

local function handleItemDeletionKey(room, key, scancode, isrepeat)
    local targetKey = configs.editor.itemDelete

    if targetKey == key then
        local relevantLayers = selectionUtils.selectionTargetLayers(selectionTargets)
        local snapshot, redraw = selectionUtils.deleteItems(room, selectionTargets)

        if redraw then
            history.addSnapshot(snapshot)
            toolUtils.redrawTargetLayer(room, relevantLayers)
        end

        return true
    end

    return false
end

local function handleNodeAddKey(room, key, scancode, isrepeat)
    local targetKey = configs.editor.itemAddNode

    if targetKey == key and not isrepeat then
        local snapshot, redraw = addNode(room, tool.layer, selectionTargets)

        if redraw then
            history.addSnapshot(snapshot)
            selectionUtils.redrawTargetLayers(room, selectionTargets)
        end

        return true
    end

    return false
end

-- Clean up some redundant data for the clipboard
-- Remove type data and simplify nodes
local function prepareCopyForClipboard(targets)
    local items = {}

    for _, target in ipairs(targets) do
        local item = target.item
        local nodes = item.nodes

        if nodes then
            nodes._type = nil

            for _, node in ipairs(nodes) do
                node._type = nil
            end
        end

        if tiles.tileLayers[target.layer] then
            tiles.clipboardPrepareCopy(target)
        end

        target.item._fromLayer = target.layer

        table.insert(items, target.item)
    end

    return items
end

local function rebuildSelectionFromItem(room, item)
    -- We only need the first rectangle, pasting sets up the rest
    local layer = item._fromLayer
    local rectangles = selectionUtils.getSelectionsForItem(room, layer, item)
    local rectangle = rectangles[1]

    if tiles.tileLayers[layer] then
        rectangle, item = tiles.rebuildSelection(room, item)
    end

    rectangle.layer = layer
    item._fromLayer = nil
    rectangle.item = item

    local nodes = item.nodes

    if nodes then
        nodes._type = nodeStruct.nodesType

        for _, node in ipairs(nodes) do
            node._type = nodeStruct.nodeType
        end
    end

    return rectangle
end

-- Add back some of the data we need for pasting that can be infered
local function preparePasteFromClipboard(room, items)
    local targets = {}

    for _, item in ipairs(items) do
        if utils.typeof(item) == "rectangle" then
            table.insert(targets, item)

        else
            local target = rebuildSelectionFromItem(room, item)

            table.insert(targets, target)
        end
    end

    return targets
end

local function copyCommon(cut)
    local room = state.getSelectedRoom()
    local useClipboard = configs.editor.copyUsesClipboard

    if not room or not selectionTargets or #selectionTargets == 0 then
        return false
    end

    copyTargets = {}

    -- We should only handle an item once
    local handledItems = {}

    for _, target in ipairs(selectionTargets) do
        local item = target.item

        if not handledItems[item] then
            local targetCopy = utils.deepcopy(target)

            targetCopy.node = 0
            handledItems[item] = true

            table.insert(copyTargets, targetCopy)
        end
    end

    if cut then
        local relevantLayers = selectionUtils.selectionTargetLayers(selectionTargets)
        local snapshot, redraw = selectionUtils.deleteItems(room, selectionTargets)

        if redraw then
            history.addSnapshot(snapshot)
            toolUtils.redrawTargetLayer(room, relevantLayers)
        end
    end

    if useClipboard then
        local success, text = utils.serialize(prepareCopyForClipboard(copyTargets))

        if success then
            love.system.setClipboardText(text)
        end
    end

    return true
end

-- Attempt to prevent arbitrary code execution
local function validateClipboard(text)
    if not text or text:sub(1, 1) ~= "{" or text:sub(-1, -1) ~= "}" then
        return false
    end

    return true
end

local function copyItemsHotkey()
    copyCommon(false)
end

local function cutItemsHotkey()
    copyCommon(true)
end

local function pasteItemsHotkey()
    local useClipboard = configs.editor.copyUsesClipboard
    local newTargets = utils.deepcopy(copyTargets)

    local room = state.getSelectedRoom()

    if not room then
        return
    end

    if useClipboard then
        local clipboard = love.system.getClipboardText()

        if validateClipboard(clipboard) then
            local success, fromClipboard = utils.unserialize(clipboard, true, 3)

            if success then
                newTargets = preparePasteFromClipboard(room, fromClipboard)
            end
        end
    end

    if newTargets and #newTargets > 0 then
        local snapshot, usedLayers = pasteItems(room, tool.layer, newTargets)

        history.addSnapshot(snapshot)
        selectionUtils.redrawTargetLayers(room, selectionTargets)

        toolUtils.redrawTargetLayer(room, usedLayers)
    end
end

-- Cache layer indices by identity. A paste, delete or transfer can move a slot,
-- so validate it against the live layer before every use.
local decalSlots = setmetatable({}, {__mode = "k"})

local function decalMembers(room)
    if not room or not selectionTargets or #selectionTargets == 0 then
        return
    end

    local members, others, seen = {}, {}, {}
    for i, target in ipairs(selectionTargets) do
        local item, layer = target.item, target.layer
        if layer ~= "decalsFg" and layer ~= "decalsBg" then
            table.insert(others, target)
        elseif not item or target.node ~= 0 or seen[item] then
            return
        else
            local items = room[layer]
            if not items then
                return
            end
            if items[decalSlots[item]] ~= item then
                for index, decal in ipairs(items) do
                    decalSlots[decal] = index
                end
                if items[decalSlots[item]] ~= item then
                    return
                end
            end
            seen[item] = true
            members[#members + 1] = {index = i, target = target, item = item, layer = layer, slot = decalSlots[item],
                before = decalTransform.read(item)}
        end
    end
    return #members > 0 and members or nil, others
end

local function decalVisible(room, member)
    return state.getLayerShouldRender(member.layer)
        and decals.renderFilterPredicate(room, member.item, member.layer == "decalsFg")
end

-- Each layout is both the rendered geometry and the hit target. During capture
-- reuse its handle tables, updating only screen coordinates and orientation.
local function updateLayouts(gizmo, room)
    if gizmo.independent then
        for i, member in ipairs(gizmo.members) do
            local pose = member.after or member.before
            local frame = member.displayFrame or member.frame
            gizmo[i] = decalTransform.layout(frame, pose, room, state.viewport, gizmo[i])
        end
    else
        gizmo[1] = decalTransform.layout(gizmo.frame, gizmo.pose, room, state.viewport, gizmo[1])
    end
    return gizmo
end

local function decalLayout(room)
    if not state.viewport.visible then
        return
    end
    if decalGesture then
        return updateLayouts(decalGesture.gizmo, room)
    end

    local members, others = decalMembers(room)
    local all = tool.isLayerSelected("allLayers")
    if not members or not all and #others > 0 then
        return
    end
    for _, member in ipairs(members) do
        if not decalVisible(room, member) then
            return
        end
        member.drawable = decals.getTransformDrawable(room, member.item)
        member.frame = decalTransform.frame(member.drawable, member.before)
        if not member.frame then
            return
        end
    end
    local gizmo = {members = members, others = others, independent = all and #members > 1}
    if #members == 1 then
        gizmo.frame, gizmo.pose = members[1].frame, members[1].before
    elseif not all then
        gizmo.frame, gizmo.pose = decalTransform.groupFrame(members)
        if not gizmo.frame then
            return
        end
    end
    return updateLayouts(gizmo, room)
end

local function hitDecalLayout(gizmo, x, y)
    if not gizmo or x < 0 or y < 0 or x >= state.viewport.width or y >= state.viewport.height then
        return
    end

    -- Prefer visible handles over edge grabs, then the closest center.
    -- On an exact tie the last drawn handle is on top.
    local hit, driver, best, onHandle
    for i, layout in ipairs(gizmo) do
        local index, distance, handle = decalTransform.hit(layout, x, y)
        if index and (not hit or handle and not onHandle or handle == onHandle and distance <= best) then
            hit, driver, best, onHandle = index, i, distance, handle
        end
    end
    return hit, driver
end

local function decalIdentity(item)
    local identity = utils.deepcopy(item)
    decalTransform.apply(identity, {})
    return identity
end

-- Keep only immutable poses and target identity in history, never the preview
-- drawables or renderer caches. Inverse resize commands cannot recover clamping.
local function recordDecalTransform(room, members, description, otherEntry)
    local document, changes, changed = state.map, {}, false
    local layers, dirty = {"complete", "canvas"}, {}
    for i, member in ipairs(members) do
        local items = room and room[member.layer]
        if not items or items[member.slot] ~= member.item then
            return
        end
        local after = decalTransform.read(member.after or member.item)
        changed = changed or not decalTransform.equal(member.before, after)
        changes[i] = {item = member.item, layer = member.layer, slot = member.slot,
            before = member.before, after = after, identity = decalIdentity(member.item)}
        if not dirty[member.layer] then
            dirty[member.layer] = true
            table.insert(layers, member.layer)
        end
    end
    if not changed then
        if otherEntry then
            history.addSnapshot(otherEntry)
        end
        return
    end

    local function apply(key)
        local live, selections = {}, {}
        for _, change in ipairs(changes) do
            local item = room[change.layer][change.slot]
            live[change.item] = item
            change.item = item
            decalTransform.apply(item, change[key])
        end
        if state.getSelectedRoom() == room then
            for _, target in ipairs(selectionTargets) do
                if dirty[target.layer] and live[target.item] then
                    target.item = live[target.item]
                    table.insert(selections, target)
                end
            end
            selectionUtils.updateSelectionRectangles(room, selections)
        end
    end

    local function redraw()
        celesteRender.invalidateRoomCache(room, layers)
        if state.getSelectedRoom() == room then
            celesteRender.forceRoomBatchRender(room, state)
        end
    end

    local function replay(expected, nextPose)
        -- Validate the whole command before touching any member.
        local validRoom = state.map == document and state.getRoomByName(room.name) == room
        for _, change in ipairs(changes) do
            local items = validRoom and room[change.layer]
            local current = items and items[change.slot]
            if not current or (#changes > 1 and current ~= change.item)
                or not decalTransform.equivalent(current, change[expected])
                or not utils.equals(decalIdentity(current), change.identity) then
                logging.warning("Decal transform history target no longer matches its original layer slot.")
                return false
            end
        end
        if otherEntry then
            local callback = nextPose == "before" and otherEntry.backward or otherEntry.forward
            local replayed = callback(otherEntry.data)
            if otherEntry.checkedReplay and not replayed then
                return false
            end
        end
        apply(nextPose)
        redraw()
        return true
    end

    local entry = snapshot.create(description, {},
        function() return replay("after", "before") end,
        function() return replay("before", "after") end)
    entry.checkedReplay = true
    apply("after")
    history.addSnapshot(entry)
    redraw()
end

local function equivalentHistoryValues(lhs, rhs)
    if lhs == rhs then
        return true
    end
    if type(lhs) == "number" and type(rhs) == "number" then
        return lhs == lhs and rhs == rhs and math.abs(lhs - rhs) <= 1e-9
    end
    if type(lhs) ~= "table" or type(rhs) ~= "table" then
        return false
    end
    for key, value in pairs(lhs) do
        if not equivalentHistoryValues(value, rhs[key]) then
            return false
        end
    end
    for key in pairs(rhs) do
        if lhs[key] == nil then
            return false
        end
    end
    return true
end

local function findResizeItemSlot(items, item)
    for i, candidate in ipairs(items) do
        if candidate == item then
            return i
        end
    end
end

local function captureResizeItems(room, includeDecals)
    local entries, seen = {}, {}
    if not room or not selectionTargets then
        return entries
    end
    for _, target in ipairs(selectionTargets) do
        local layer, item = target.layer, target.item
        if item and layer and (includeDecals or (layer ~= "decalsFg" and layer ~= "decalsBg"))
            and (target.node or 0) == 0 and not seen[item] then
            local handler = layerHandlers.getHandler(layer)
            if handler and handler.resizeSelection and room[layer] then
                local slot = findResizeItemSlot(room[layer], item)
                if slot then
                    seen[item] = true
                    entries[#entries + 1] = {layer = layer, slot = slot, item = item, before = utils.deepcopy(item)}
                end
            end
        end
    end
    return entries
end

local function recordResizeItems(room, entries)
    if not room or not entries or #entries == 0 then
        return
    end
    local changes, layers, dirty = {}, {}, {}
    for _, entry in ipairs(entries) do
        local items = room[entry.layer]
        if not items or items[entry.slot] ~= entry.item then
            return
        end
        local after = utils.deepcopy(entry.item)
        if not utils.equals(entry.before, after) then
            changes[#changes + 1] = {layer = entry.layer, slot = entry.slot, item = entry.item,
                before = entry.before, after = after}
            if not dirty[entry.layer] then
                dirty[entry.layer] = true
                layers[#layers + 1] = entry.layer
            end
        end
    end
    if #changes == 0 then
        return
    end

    local document = state.map
    local function replay(expected, nextState)
        if state.map ~= document or state.getRoomByName(room.name) ~= room then
            return false
        end
        for _, change in ipairs(changes) do
            local items = room[change.layer]
            local current = items and items[change.slot]
            if current ~= change.item or not equivalentHistoryValues(current, change[expected]) then
                logging.warning("Resize history target no longer matches its recorded state.")
                return false
            end
        end
        local restored = {}
        for _, change in ipairs(changes) do
            local item = change.item
            for key in pairs(item) do
                item[key] = nil
            end
            for key, value in pairs(utils.deepcopy(change[nextState])) do
                item[key] = value
            end
            restored[item] = true
        end
        if state.getSelectedRoom() == room then
            local selections = {}
            for _, target in ipairs(selectionTargets) do
                if restored[target.item] then
                    selections[#selections + 1] = target
                end
            end
            if #selections > 0 then
                selectionUtils.updateSelectionRectangles(room, selections)
            end
            selectionUtils.redrawTargetLayers(room, changes)
        else
            celesteRender.invalidateRoomCache(room, layers)
        end
        return true
    end
    local entry = snapshot.create("Selection resized", {},
        function()
            return replay("after", "before")
        end,
        function()
            return replay("before", "after")
        end)
    entry.checkedReplay = true
    return entry
end

-- Mixed selections retain the normal tile/entity callbacks. Only the decal
-- subset uses exact snapshots, with both parts published as one command.
runSelectionCommand = function(room, operation, decalCallback, description, ...)
    local members, others = decalMembers(room)
    local targets = members and others or selectionTargets
    local otherEntry
    if #targets > 0 then
        local entry, redraw = operation(room, tool.layer, targets, ...)
        if redraw then
            selectionUtils.redrawTargetLayers(room, targets)
            otherEntry = entry
        end
    end
    if members then
        if operation == areaFlipItems and tool.isLayerSelected("allLayers") then
            decalCallback = selectionItemUtils.flipSelection
        end
        for _, member in ipairs(members) do
            decalCallback(room, member.layer, member.target, ...)
        end
        recordDecalTransform(room, members, description, otherEntry)
    elseif otherEntry then
        history.addSnapshot(otherEntry)
    end
end

local function validDecalGesture(gesture)
    if tools.currentTool ~= tool or state.map ~= gesture.document or state.getSelectedRoom() ~= gesture.room
        or not state.viewport.visible or not selectionTargets or #selectionTargets ~= gesture.selectionCount then
        return false
    end
    for _, member in ipairs(gesture.members) do
        local target = selectionTargets[member.index]
        local items = gesture.room[member.layer]
        if target ~= member.target or target.node ~= 0 or target.layer ~= member.layer or target.item ~= member.item
            or not items or items[member.slot] ~= member.item or not decalVisible(gesture.room, member)
            or not decalTransform.equal(member.item, member.before) then
            return false
        end
        local meta = atlases.getResource(member.item.texture, member.item.atlas)
        if not meta or meta ~= member.drawable.meta or (member.item.quad or meta.quad) ~= member.drawable.quad then
            return false
        end
    end
    return true
end

function tool.getDecalTransformPreview()
    local gesture = decalGesture
    if gesture then
        if not validDecalGesture(gesture) then
            cancelDecalGesture()
        elseif not decalTransform.equal(gesture.drag.before, gesture.pose) then
            return gesture.preview
        end
    end
end

local function updateCursor()
    local cursor = cursorUtils.getDefaultCursor()
    local cursorResizeDirection = resizeDirection or resizeDirectionPreview

    if decalHover then
        if decalHover.rotation then
            cursor = cursorUtils.getMoveCursor()
        else
            local sector = math.floor(math.atan2(decalHover.dy, decalHover.dx) / (math.pi / 4) + 0.5)
            cursor = cursorUtils.getResizeCursor(math.floor(math.cos(sector * math.pi / 4) + 0.5),
                math.floor(math.sin(sector * math.pi / 4) + 0.5))
        end

    elseif cursorResizeDirection then
        local horizontalDirection, verticalDirection = unpack(cursorResizeDirection)

        cursor = cursorUtils.getResizeCursor(horizontalDirection, verticalDirection)

    elseif movementActive then
        cursor = cursorUtils.getMoveCursor()
    end

    previousCursor = cursorUtils.setCursor(cursor, decalHover and cursorUtils.previousCursor or previousCursor)
end

local function updateSelectionTargets(x, y, targets)
    targets = targets or selectionTargets
    resizeDirectionPreview = nil
    if targets then
        local couldResize = #targets > 0

        if couldResize then
             -- TODO - Put sensitivity in config?

            local room = state.getSelectedRoom()
            local viewport = viewportHandler.viewport
            local cameraZoom = viewport.scale
            local borderThreshold = 10 / cameraZoom

            local point = utils.point(x, y)

            -- Find first selection where we are on the border
            for _, preview in ipairs(targets) do
                local mainTarget = preview.node == 0

                if mainTarget then
                    local resizeHorizontal, resizeVertical = selectionItemUtils.canResizeItem(room, tool.layer, preview)
                    local onBorder, horizontalDirection, verticalDirection = utils.onRectangleBorder(point, preview, borderThreshold)

                    if not resizeHorizontal then
                        horizontalDirection = 0
                    end

                    if not resizeVertical then
                        verticalDirection = 0
                    end

                    if onBorder and (horizontalDirection ~= 0 or verticalDirection ~= 0) and preview.node == 0 then
                        resizeDirectionPreview = {horizontalDirection, verticalDirection}

                        break
                    end
                end
            end
        end
    end
end

local function updateSelectionTargetsFromPreviews(keepExisting)
    if keepExisting then
        -- Make sure we have no duplicates
        local existingTargets = {}

        for _, target in ipairs(selectionTargets) do
            existingTargets[target.item] = existingTargets[target.item] or {}
            existingTargets[target.item][target.node] = true
        end

        for _, preview in ipairs(selectionPreviews) do
            local existing = existingTargets[preview.item]

            if not existing or not existing[preview.node] then
                table.insert(selectionTargets, preview)
            end
        end

    else
        tool.setSelectionTargets(selectionPreviews)
    end
end

local function selectionStarted(x, y)
    selectionRectangle = utils.rectangle(x, y, 0, 0)
    tool.setSelectionPreviews({})
    selectionCompleted = false
    resizeDirection = nil
    resizeDirectionPreview = nil

    dragStartX = x
    dragStartY = y
end

local function selectionFinished(x, y, fromClick)
    local addModifier = keyboardHelper.modifierHeld(configs.editor.selectionAddModifier)

    selectionRectangle = false
    selectionCompleted = true

    local doingMouseActions = movementActive or resizeDirection

    -- Special case, otherwise we lose some selections
    if not fromClick and not doingMouseActions then
        updateSelectionTargetsFromPreviews(addModifier)
        tiles.selectionsChanged(selectionTargets)

        tool.setSelectionPreviews({})
    end

    redrawTriggerLabels()
end

local function resizeStarted(x, y)
    local room = state.getSelectedRoom()
    local members, others = decalMembers(room)
    legacyDecalResize = members and {members = members, others = others}
    resizeItemsBefore = captureResizeItems(room, members == nil)
    dragStartX = x
    dragStartY = y
end

local function resizeFinished(x, y)
    local room = state.getSelectedRoom()
    local otherEntry
    if room and resizeDirection and resizeItemsBefore then
        otherEntry = recordResizeItems(room, resizeItemsBefore)
    end
    if legacyDecalResize then
        recordDecalTransform(room, legacyDecalResize.members, "Selection resized", otherEntry)
        legacyDecalResize = nil
    elseif otherEntry then
        history.addSnapshot(otherEntry)
    end
    resizeItemsBefore = nil

    resizeDirection = nil
    resizeDirectionPreview = nil
    resizeLastOffsetX = nil
    resizeLastOffsetY = nil

    updateSelectionTargets(x, y)
end

local function movementStarted(x, y)
    local members, others = decalMembers(state.getSelectedRoom())
    legacyDecalMove = members and {members = members, others = others}
    dragStartX = x
    dragStartY = y

    coverStartX, coverStartY, coverStartWidth, coverStartyHeight = utils.coverRectangles(selectionTargets)
    dragMovementTotalX, dragMovementTotalY = 0, 0
end

local function movementFinished(x, y)
    local hasMovementDelta = dragMovementTotalX and dragMovementTotalY and (dragMovementTotalX ~= 0 or dragMovementTotalY ~= 0)

    if selectionTargets and #selectionTargets > 0 and hasMovementDelta then
        -- Don't call forward function, we have already moved the items
        local room = state.getSelectedRoom()
        local targets = legacyDecalMove and legacyDecalMove.others or selectionTargets
        local entry
        if #targets > 0 then
            entry = moveItems(room, tool.layer, targets, dragMovementTotalX, dragMovementTotalY, false)
        end
        if legacyDecalMove then
            recordDecalTransform(room, legacyDecalMove.members, "Selection moved", entry)
        elseif entry then
            history.addSnapshot(entry)
        end
    end
    legacyDecalMove = nil

    movementActive = false
    movementLastOffsetX = nil
    movementLastOffsetY = nil

    dragMovementTotalX, dragMovementTotalY = 0, 0
end

local function getSimilarSelections(targetSelection, strict)
    local room = state.getSelectedRoom()
    local rectangle = utils.rectangle(-math.huge, -math.huge, math.huge, math.huge)
    local allSelections = selectionUtils.getSelectionsForRoomInRectangle(room, tool.layer, tool.subLayer, rectangle)
    local result = {}

    for _, selection in ipairs(allSelections) do
        if selectionItemUtils.selectionsSimilar(targetSelection, selection, strict) then
            table.insert(result, selection)
        end
    end

    return result
end

local function selectSimilar(strict, target)
    target = target or selectionTargets[1]

    if not target then
        return false
    end

    local similarSelections = getSimilarSelections(target, strict)

    tool.setSelectionPreviews({})
    tool.setSelectionTargets(similarSelections)
end

local function isSelectionTargetSelected(target)
    for _, selected in ipairs(selectionTargets) do
        if selected.item == target.item and selected.layer == target.layer
            and (selected.node or 0) == (target.node or 0) then
            return true
        end
    end

    return false
end

local function selectAllHotkey()
    -- Fake a infinitely large selection
    local x, y = -math.huge, -math.huge
    local width, height = math.huge, math.huge

    selectionChanged(x, y, width, height)

    selectionFinished(x, y)
    resizeFinished(x, y)
    movementFinished(x, y)
end

local function deselectHotkey()
    tool.setSelectionPreviews({})
    tool.setSelectionTargets({})
end

local function areaFlipHotkeyCommon(horizontal, vertical)
    return function()
        local room = state.getSelectedRoom()
        runSelectionCommand(room, areaFlipItems, selectionItemUtils.areaFlipSelection, "Selection flipped", horizontal, vertical, utils.rectangle(utils.coverRectangles(selectionTargets)))
    end
end

-- Modifier keys that update behavior/visuals
local behaviorUpdatingModifiersKey = {
    configs.editor.precisionModifier,
    configs.editor.movementAxisBoundModifier
}

local behaviorUpdatingModifiersKeyState = {}

local function startDecalGesture(room, gizmo, driver, hit, x, y, button)
    local members = gizmo.members
    local handle = gizmo[driver].handles[hit]
    local frame, pose = gizmo.frame, gizmo.pose
    if gizmo.independent then
        frame, pose = members[driver].frame, members[driver].before
    end
    local gesture = {
        room = room, document = state.map, members = members, pose = pose,
        preview = {room = room, members = members}, handle = hit,
        gizmo = gizmo, driver = driver, selectionCount = #selectionTargets,
        displayOffsetX = handle.x - handle.edgeX, displayOffsetY = handle.y - handle.edgeY,
        drag = decalTransform.begin(frame, pose, handle, room, state.viewport, x, y)
    }

    if gizmo.independent then
        decalTransform.beginIndependent(gesture.drag, members)
    else
        gizmo.frame = table.shallowcopy(frame)
    end
    if #members == 1 then
        gesture.preview.item, gesture.preview.drawable = members[1].item, members[1].drawable
    else
        for _, member in ipairs(members) do
            member.after = decalTransform.read(member.before)
            if gizmo.independent and gesture.drag.rotation then
                member.displayFrame = table.shallowcopy(member.frame)
            end
        end
    end

    local function move(px, py)
        if validDecalGesture(gesture) then
            local precise = keyboardHelper.modifierHeld(configs.editor.precisionModifier)
            if gesture.drag.rotation then
                precise = keyboardHelper.modifierControl()
            end
            gesture.pose = decalTransform.update(gesture.drag, room, state.viewport, px, py,
                precise, keyboardHelper.modifierShift())
            if gizmo.independent then
                decalTransform.updateIndependent(members, gesture.drag, gesture.pose)
            else
                gizmo.pose = gesture.pose
                local angle = math.rad(gesture.pose.rotation or 0)
                gizmo.frame.c, gizmo.frame.s = math.cos(angle), math.sin(angle)
                if #members == 1 then
                    members[1].after = gesture.pose
                else
                    decalTransform.updateGroup(members, gesture.drag, gesture.pose)
                end
            end
            for _, member in ipairs(members) do
                local drawable, after = member.drawable, member.after
                drawable.x, drawable.y = after.x, after.y
                drawable.scaleX, drawable.scaleY = after.scaleX or 1, after.scaleY or 1
                drawable.rotation = math.rad(after.rotation or 0)
                if member.displayFrame then
                    member.displayFrame.c, member.displayFrame.s = math.cos(drawable.rotation), math.sin(drawable.rotation)
                end
            end
        else
            cancelDecalGesture()
        end
    end

    local function release(px, py)
        if validDecalGesture(gesture) then
            move(px, py)
            recordDecalTransform(room, members,
                gesture.drag.rotation and "Decal rotated" or "Decal resized")
        end
        decalGesture, decalHover = nil, nil
        updateCursor()
    end

    local function cancel()
        decalGesture, decalHover = nil, nil
        updateCursor()
    end

    if require("input_handler").captureMouse(button, move, release, cancel) then
        gesture.move = move
        decalGesture, decalHover = gesture, handle
        resizeDirectionPreview = nil
        updateCursor()
        return true
    end
end

function tool.hitsDecalGizmo(x, y)
    return hitDecalLayout(decalLayout(state.getSelectedRoom()), x, y) ~= nil
end

function tool.mousepressed(x, y, button, istouch, presses)
    local actionButton = configs.editor.toolActionButton

    if button == actionButton then
        local room = state.getSelectedRoom()
        local gizmo = decalLayout(room)
        local hit, driver = hitDecalLayout(gizmo, x, y)

        if hit and startDecalGesture(room, gizmo, driver, hit, x, y, button) then
            return true
        end
        decalHover = nil
        local cursorX, cursorY = toolUtils.getCursorPositionInRoom(x, y)

        -- Set up in this order: resize, move, select
        if cursorX and cursorY then
            if gizmo then
                updateSelectionTargets(cursorX, cursorY, gizmo.others)
            end
            movementAttemptToActivate(cursorX, cursorY)

            if resizeDirectionPreview then
                resizeDirection = resizeDirectionPreview

                resizeStarted(cursorX, cursorY)

            elseif movementActive then
                updateCursor()
                movementStarted(cursorX, cursorY)

            else
                selectionStarted(cursorX, cursorY)
            end
        end

        updateCursor()
    end
end

local function mouseMovedSelection(cursorX, cursorY)
    if not selectionCompleted then
        if cursorX and cursorY and dragStartX and dragStartY then
            local width, height = cursorX - dragStartX, cursorY - dragStartY

            selectionChanged(dragStartX, dragStartY, width, height)
        end
    end
end

local function mouseMovedResize(cursorX, cursorY)
    local room = state.getSelectedRoom()

    if room and cursorX and cursorY and dragStartX and dragStartY then
        local precise = keyboardHelper.modifierHeld(configs.editor.precisionModifier)
        local directionX, directionY = unpack(resizeDirection)

        local width = (cursorX - dragStartX)
        local height = (cursorY - dragStartY)

        if not precise then
            width = utils.round(width / 8) * 8
            height = utils.round(height / 8) * 8
        end

        if not resizeLastOffsetX or not resizeLastOffsetY then
            resizeLastOffsetX = width
            resizeLastOffsetY = height
        end

        if width ~= resizeLastOffsetX or height ~= resizeLastOffsetY then
            local deltaX, deltaY = width - resizeLastOffsetX, height - resizeLastOffsetY

            resizeLastOffsetX = width
            resizeLastOffsetY = height

            local snapshot, redraw = resizeItems(room, tool.layer, selectionTargets, deltaX * directionX, deltaY * directionY, directionX, directionY, true, true)

            if redraw then
                selectionUtils.redrawTargetLayers(room, selectionTargets)
            end
        end
    end
end

local function mouseMovedMovement(cursorX, cursorY)
    local room = state.getSelectedRoom()

    if room and cursorX and cursorY and dragStartX and dragStartY then
        local precise = keyboardHelper.modifierHeld(configs.editor.precisionModifier)
        local axisBound = keyboardHelper.modifierHeld(configs.editor.movementAxisBoundModifier)
        local startX, startY = dragStartX, dragStartY

        if not precise then
            cursorX = utils.round(cursorX / 8) * 8
            cursorY = utils.round(cursorY / 8) * 8

            startX = utils.round(startX / 8) * 8
            startY = utils.round(startY / 8) * 8
        end

        local deltaX = cursorX - (movementLastOffsetX or cursorX)
        local deltaY = cursorY - (movementLastOffsetY or cursorY)

        if axisBound then
            local fullDeltaX = (cursorX - startX)
            local fullDeltaY = (cursorY - startY)

            if math.abs(fullDeltaX) >= math.abs(fullDeltaY) then
                deltaY = -dragMovementTotalY
                movementLastOffsetX = cursorX
                movementLastOffsetY = startY

            else
                deltaX = -dragMovementTotalX
                movementLastOffsetX = startX
                movementLastOffsetY = cursorY
            end

        else
            movementLastOffsetX = cursorX
            movementLastOffsetY = cursorY
        end

        dragMovementTotalX += deltaX
        dragMovementTotalY += deltaY

        if deltaX ~= 0 or deltaY ~= 0 then
            local snapshot, redraw = moveItems(room, tool.layer, selectionTargets, deltaX, deltaY)

            if redraw then
                selectionUtils.redrawTargetLayers(room, selectionTargets)
            end
        end
    end
end

local function behaviorModifiersChanged()
    local result = false

    for _, modifier in ipairs(behaviorUpdatingModifiersKey) do
        local held = keyboardHelper.modifierHeld(modifier)

        if held ~= behaviorUpdatingModifiersKeyState[modifier] then
            result = true
            behaviorUpdatingModifiersKeyState[modifier] = held
        end
    end

    return result
end

local function updateVisualsOnBehaviorChange(key)
    local transformKey = key == "lshift" or key == "rshift" or key == "lctrl" or key == "rctrl"
    if behaviorModifiersChanged() or (decalGesture and transformKey) then
        local x, y = viewportHandler.getMousePosition()

        -- Send mousemoved event to update visuals
        -- Using delta of (0, 0) to cause no actual change
        if decalGesture then
            decalGesture.move(x, y)
        else
            tool.mousemoved(x, y, 0, 0, false)
        end
    end
end

function tool.mousemoved(x, y, dx, dy, istouch)
    local actionButton = configs.editor.toolActionButton
    local cursorX, cursorY = toolUtils.getCursorPositionInRoom(x, y)

    if cursorX and cursorY then
        if actionButton and love.mouse.isDown(actionButton) then
            -- Try in this order: resize, move, select
            if resizeDirection then
                mouseMovedResize(cursorX, cursorY)

            elseif movementActive then
                mouseMovedMovement(cursorX, cursorY)

            else
                mouseMovedSelection(cursorX, cursorY)
            end

        else
            local gizmo = decalLayout(state.getSelectedRoom())
            local hit, driver = hitDecalLayout(gizmo, x, y)
            decalHover = hit and gizmo[driver].handles[hit] or nil
            updateSelectionTargets(cursorX, cursorY, gizmo and gizmo.others)
        end
    end

    updateCursor()
end

function tool.mousereleased(x, y, button, istouch, presses)
    local actionButton = configs.editor.toolActionButton

    if button == actionButton then
        local cursorX, cursorY = toolUtils.getCursorPositionInRoom(x, y)

        if cursorX and cursorY then
            selectionFinished(cursorX, cursorY)
            resizeFinished(cursorX, cursorY)
            movementFinished(cursorX, cursorY)
        end
    end

    updateCursor()
end

-- Special case
function tool.mouseclicked(x, y, button, istouch, presses)
    local actionButton = configs.editor.toolActionButton
    local contextMenuButton = configs.editor.contextMenuButton

    if button == actionButton then
        local cursorX, cursorY = toolUtils.getCursorPositionInRoom(x, y)

        if cursorX and cursorY then
            local room = state.getSelectedRoom()
            local handledSimilar = false

            if keyboardHelper.modifierShift() and room then
                local _, bestTarget = selectionUtils.getContextSelections(
                    room, tool.layer, tool.subLayer, cursorX, cursorY, selectionTargets)

                if bestTarget and isSelectionTargetSelected(bestTarget) then
                    local strict = keyboardHelper.modifierHeld(configs.editor.precisionModifier)

                    selectSimilar(strict, bestTarget)
                    handledSimilar = true
                end
            end

            if not handledSimilar then
                selectionChanged(cursorX - 1, cursorY - 1, 3, 3, true)

                selectionFinished(cursorX, cursorY, true)
                resizeFinished(cursorX, cursorY)
                movementFinished(cursorX, cursorY)
            end
        end

    elseif button == contextMenuButton then
        local cursorX, cursorY = toolUtils.getCursorPositionInRoom(x, y)

        if cursorX and cursorY then
            local room = state.getSelectedRoom()
            local contextSelections, bestTarget = selectionUtils.getContextSelections(room, tool.layer, tool.subLayer, cursorX, cursorY, selectionTargets)

            selectionUtils.sendContextMenuEvent(contextSelections, bestTarget, room)
        end
    end
end

function tool.keyreleased(key, scancode)
    updateVisualsOnBehaviorChange(key)
end

function tool.keypressed(key, scancode, isrepeat)
    local room = state.getSelectedRoom()
    local handled = false

    updateVisualsOnBehaviorChange(key)

    if selectionTargets and room then
        handled = handled or handleDecalLayerKeys(room, key)
        handled = handled or handleItemMovementKeys(room, key, scancode, isrepeat)
        handled = handled or handleItemResizeKeys(room, key, scancode, isrepeat)
        handled = handled or handleItemRotateKeys(room, key, scancode, isrepeat)
        handled = handled or handleItemFlipKeys(room, key, scancode, isrepeat)
        handled = handled or handleItemDeletionKey(room, key, scancode, isrepeat)
        handled = handled or handleNodeAddKey(room, key, scancode, isrepeat)
    end

    return handled
end

function tool.editorHistoryWillReplay()
    cancelDecalGesture()
end

function tool.editorMapLoaded(item, itemType)
    tool.setSelectionTargets({})
    tool.setSelectionPreviews({})
end

function tool.editorMapTargetChanged(item, itemType)
    tool.setSelectionTargets({})
    tool.setSelectionPreviews({})
end

function tool.draw()
    local room = state.getSelectedRoom()

    if room then
        love.graphics.push("all")
        love.graphics.setLineWidth(1 / viewportHandler.viewport.scale)
        drawSelectionArea(room)

        -- TODO - Improve this?
        -- Draw only border in axis drag mode?
        -- Draw no selection rectangles in axis drag mode?
        if movementActive and not resizeDirection and keyboardHelper.modifierHeld(configs.editor.movementAxisBoundModifier) then
            drawAxisBoundMovement(room)

        else
            local completeBorder, completeFill = appearance.committed()
            local previewBorder, previewFill = appearance.preview()

            local gizmo
            if selectionCompleted and #selectionPreviews == 0 and not resizeDirection then
                gizmo = decalLayout(room)
            end
            drawItemSelections(room, completeBorder, previewBorder)
            drawSelectionRectangles(room, completeBorder, completeFill, previewBorder, previewFill, gizmo)

            if gizmo then
                love.graphics.origin()
                love.graphics.intersectScissor(0, 0, state.viewport.width, state.viewport.height)
                local hover, driver
                if decalGesture then
                    hover, driver = decalGesture.handle, decalGesture.driver
                    if not decalGesture.drag.rotation then
                        local handle = gizmo[driver].handles[hover]
                        handle.x = handle.edgeX + decalGesture.displayOffsetX
                        handle.y = handle.edgeY + decalGesture.displayOffsetY
                    end
                elseif decalHover then
                    hover, driver = hitDecalLayout(gizmo, viewportHandler.getMousePosition())
                end
                local shared = not gizmo.independent and #gizmo.members > 1
                if shared then
                    decalTransform.drawGroupFill(gizmo.members, room, state.viewport, completeFill)
                end
                local fill = not shared and completeFill
                local handleFill = appearance.handleFill()
                for i, layout in ipairs(gizmo) do
                    if i ~= driver then
                        decalTransform.draw(layout, completeBorder, fill, nil, handleFill)
                    end
                end
                if driver then
                    decalTransform.draw(gizmo[driver], completeBorder, fill, hover, handleFill, decalGesture ~= nil)
                end
            end
        end
        love.graphics.pop()
    end
end

local function addHotkeys()
    local hotkeyScope = string.format("tools.%s", tool.name)

    hotkeyHandler.addHotkey(hotkeyScope, configs.hotkeys.itemAreaFlipHorizontal, areaFlipHotkeyCommon(true, false))
    hotkeyHandler.addHotkey(hotkeyScope, configs.hotkeys.itemAreaFlipVertical, areaFlipHotkeyCommon(false, true))
    hotkeyHandler.addHotkey(hotkeyScope, configs.hotkeys.itemsCopy, copyItemsHotkey)
    hotkeyHandler.addHotkey(hotkeyScope, configs.hotkeys.itemsPaste, pasteItemsHotkey)
    hotkeyHandler.addHotkey(hotkeyScope, configs.hotkeys.itemsCut, cutItemsHotkey)
    hotkeyHandler.addHotkey(hotkeyScope, configs.hotkeys.itemsSelectAll, selectAllHotkey)
    hotkeyHandler.addHotkey(hotkeyScope, configs.hotkeys.itemsDeselect, deselectHotkey)
end

function tool.load()
    tool.setSelectionTargets({})
    tool.setSelectionPreviews({})

    addHotkeys()
end

function tool.unselected()
    cancelDecalGesture()
end

function tool.unselect()
    tool.setSelectionTargets({})
    tool.setSelectionPreviews({})
end

-- Exposed so the menu bar can run the exact same code paths the hotkeys use
tool.copySelection = copyItemsHotkey
tool.cutSelection = cutItemsHotkey
tool.pasteSelection = pasteItemsHotkey
tool.selectAll = selectAllHotkey
tool.deselect = deselectHotkey
tool.flipSelectionAreaHorizontal = areaFlipHotkeyCommon(true, false)
tool.flipSelectionAreaVertical = areaFlipHotkeyCommon(false, true)
tool.handleDecalLayerKeys = handleDecalLayerKeys
tool.handleItemRotateKeys = handleItemRotateKeys
tool.handleItemFlipKeys = handleItemFlipKeys
tool.handleItemDeletionKey = handleItemDeletionKey
tool.handleNodeAddKey = handleNodeAddKey

return tool
