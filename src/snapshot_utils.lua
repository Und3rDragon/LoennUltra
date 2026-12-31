local layerHandlers = require("layer_handlers")
local utils = require("utils")
local toolUtils = require("tool_utils")
local state = require("loaded_state")
local snapshot = require("structs.snapshot")
local roomStruct = require("structs.room")
local celesteRender = require("celeste_render")
local tiles = require("tiles")
local sceneHandler = require("scene_handler")

local snapshotUtils = {}

local function redrawLayer(room, layer)
    local selected = state.isItemSelected(room)

    if selected then
        if layer == "sceneryObj" then
            toolUtils.redrawTargetLayer(room, {"sceneryObj", "canvas"})

        else
            toolUtils.redrawTargetLayer(room, layer)
        end

    else
        celesteRender.forceRedrawRoom(room, state, false)
    end
end

local function copyDecalReferences(layer, items)
    if layer == "decalsFg" or layer == "decalsBg" then
        local references = {}
        for index, item in ipairs(items) do
            references[index] = item
        end
        return references
    end
end

-- Decal commands can retain a live item table across delete, paste, and layer transfer.
-- Restore that identity along with the saved values so adjacent edits still replay on it.
local function restoreLayer(room, layer, saved, references)
    local items = utils.deepcopy(saved)
    if references then
        for index, item in ipairs(references) do
            for key in pairs(item) do
                item[key] = nil
            end
            for key, value in pairs(items[index]) do
                item[key] = value
            end
            items[index] = item
        end
    end
    roomStruct.setLayer(room, layer, items)
    if references and room == state.getSelectedRoom() then
        local liveItems = {}
        for _, item in ipairs(items) do
            liveItems[item] = true
        end
        local handler = layerHandlers.getHandler(layer)
        for _, selections in ipairs({state.selectionToolTargets, state.selectionToolPreviews}) do
            for _, selection in ipairs(selections) do
                if liveItems[selection.item] then
                    local bounds = handler.getSelection(room, selection.item)
                    selection.layer = layer
                    selection.x, selection.y = bounds.x, bounds.y
                    selection.width, selection.height = bounds.width, bounds.height
                end
            end
        end
    end
end

local function getRoomLayerSnapshot(room, layer, description, itemsBefore, itemsAfter, refsBefore, refsAfter)
    local function forward(data)
        local targetRoom = state.getRoomByName(data.room)

        if targetRoom then
            restoreLayer(targetRoom, layer, itemsAfter, refsAfter)

            redrawLayer(targetRoom, layer)
        end
    end

    local function backward(data)
        local targetRoom = state.getRoomByName(data.room)

        if targetRoom then
            restoreLayer(targetRoom, layer, itemsBefore, refsBefore)

            redrawLayer(targetRoom, layer)
        end
    end

    local data = {
        room = room.name
    }

    return snapshot.create(description, data, backward, forward)
end

function snapshotUtils.roomLayerValueSnapshot(room, layer, description, before, after)
    return getRoomLayerSnapshot(room, layer, description, before, after)
end

function snapshotUtils.roomLayerSnapshot(callback, room, layer, description)
    local handler = layerHandlers.getHandler(layer)
    local targetItems = handler.getRoomItems(room, layer)
    local targetsBefore = utils.deepcopy(targetItems)
    local refsBefore = copyDecalReferences(layer, targetItems)

    local res = {callback()}

    local targetsAfter = utils.deepcopy(targetItems)
    local snapshotFunction = tiles.tileLayers[layer] and snapshotUtils.roomTilesSnapshot or getRoomLayerSnapshot

    return snapshotFunction(room, layer, description, targetsBefore, targetsAfter,
        refsBefore, copyDecalReferences(layer, targetItems)), unpack(res)
end

function snapshotUtils.roomLayersSnapshot(callback, room, layers, description)
    local targets = {}
    local befores = {}
    local refsBefore = {}
    local snapshots = {}

    for _, layer in ipairs(layers) do
        local handler = layerHandlers.getHandler(layer)
        local targetItems = handler.getRoomItems(room, layer)
        local targetsBefore = utils.deepcopy(targetItems)

        targets[layer] = targetItems
        befores[layer] = targetsBefore
        refsBefore[layer] = copyDecalReferences(layer, targetItems)
    end

    local res = {callback()}

    for _, layer in ipairs(layers) do
        local targetItems = targets[layer]
        local targetsBefore = befores[layer]
        local targetsAfter = utils.deepcopy(targetItems)
        local snapshotFunction = tiles.tileLayers[layer] and snapshotUtils.roomTilesSnapshot or getRoomLayerSnapshot
        local snapshot = snapshotFunction(room, layer, description, targetsBefore, targetsAfter,
            refsBefore[layer], copyDecalReferences(layer, targetItems))

        table.insert(snapshots, snapshot)
    end

    return snapshotUtils.multiSnapshot(description, snapshots), unpack(res)
end

function snapshotUtils.roomLayerRevertableSnapshot(forward, backward, room, layer, description, callForward)
    local function snapshotForward(data)
        local targetRoom = state.getRoomByName(data.room)

        if targetRoom then
            forward(targetRoom, layer)

            redrawLayer(targetRoom, layer)
        end
    end

    local function snapshotBackward(data)
        local targetRoom = state.getRoomByName(data.room)

        if targetRoom then
            backward(targetRoom, layer)

            redrawLayer(targetRoom, layer)
        end
    end

    local data = {
        room = room.name
    }

    local res = {}

    if callForward ~= false then
        res = {forward()}
    end

    return snapshot.create(description, data, snapshotBackward, snapshotForward), unpack(res)
end

function snapshotUtils.roomTilesSnapshot(room, layer, description, tilesBefore, tilesAfter)
    local function forward(data)
        local targetRoom = state.getRoomByName(data.room)

        if targetRoom then
            targetRoom[layer].matrix = tiles.restoreRoomSnapshotValue(tilesAfter)

            redrawLayer(targetRoom, layer)
        end
    end

    local function backward(data)
        local targetRoom = state.getRoomByName(data.room)

        if targetRoom then
            targetRoom[layer].matrix = tiles.restoreRoomSnapshotValue(tilesBefore)

            redrawLayer(targetRoom, layer)
        end
    end

    local data = {
        room = room.name,
        width = tilesBefore._width,
        height = tilesBefore._height
    }

    return snapshot.create(description, data, backward, forward)
end

-- TODO - Does this always need to redraw?
local function applyRoomChanges(data, target, clearFirst)
    local targetRoom
    if data.exactName then
        targetRoom = state.map and require("room_references").findRoom(state.map, data.room)
    else
        targetRoom = state.getRoomByName(data.room)
    end

    if targetRoom then
        local oldName = targetRoom.name
        if clearFirst then
            table.clear(targetRoom)
        end

        for k, v in pairs(target) do
            targetRoom[k] = utils.deepcopy(v)
        end

        -- The next undo or redo must look up the name we just restored.
        data.room = targetRoom.name

        if oldName ~= targetRoom.name then
            celesteRender.invalidateRoomCache(oldName)
        end
        celesteRender.invalidateRoomCache(targetRoom)
        celesteRender.forceRoomBatchRender(targetRoom, state)

        return targetRoom
    end
end

function snapshotUtils.roomSnapshot(room, description, before, after, clearFirst, exactName)
    local function forward(data)
        local room = applyRoomChanges(data, after, clearFirst)

        if room then
            sceneHandler.sendEvent("editorRoomChanged", room)
        end
    end

    local function backward(data)
        local room = applyRoomChanges(data, before, clearFirst)

        if room then
            sceneHandler.sendEvent("editorRoomChanged", room)
        end
    end

    local data = {
        room = room.name,
        exactName = exactName
    }

    return snapshot.create(description, data, backward, forward)
end

local function applyFillerChanges(data, target)
    local filler = data.filler

    if filler then
        filler.x = target.x or filler.x
        filler.y = target.y or filler.y

        filler.width = target.width or filler.width
        filler.height = target.height or filler.height
    end
end

function snapshotUtils.fillerSnapshot(filler, description, before, after, clearFirst)
    local function forward(data)
        applyFillerChanges(data, after)
    end

    local function backward(data)
        applyFillerChanges(data, before)
    end

    local data = {
        filler = filler
    }

    return snapshot.create(description, data, backward, forward)
end

function snapshotUtils.multiSnapshot(description, snapshots)
    local function forward(data)
        for _, snap in ipairs(snapshots) do
            snap.forward(snap.data)
        end
    end

    local function backward(data)
        for i = #snapshots, 1, -1 do
            local snap = snapshots[i]

            snap.backward(snap.data)
        end
    end

    local data = {}

    return snapshot.create(description, data, backward, forward)
end

return snapshotUtils
