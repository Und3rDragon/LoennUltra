local layerHandlers = require("layer_handlers")
local utils = require("utils")

local selectionItemUtils = {}

local function callHandlerFunction(func, room, layer, item, ...)
    if type(layer) == "table" then
        local result = false

        for _, l in ipairs(layer) do
            result = result or callHandlerFunction(func, room, l, item, ...)
        end

        return result

    else
        local correctLayer = item.layer or layer
        local handler = layerHandlers.getHandler(correctLayer)

        if room and handler and handler[func] then
            return handler[func](room, correctLayer, item, ...)
        end
    end

    return false
end

function selectionItemUtils.canResize(room, layer, target)
    local correctLayer = target.layer or layer

    if type(correctLayer) == "table" then
        local resizeHorizontal, resizeVertical = false, false

        for _, l in ipairs(correctLayer) do
            local horizontal, vertical = selectionItemUtils.canResize(room, l, target)
            resizeHorizontal = resizeHorizontal or horizontal
            resizeVertical = resizeVertical or vertical
        end

        return resizeHorizontal, resizeVertical
    end

    local handler = layerHandlers.getHandler(correctLayer)

    if room and handler and handler.canResize then
        return handler.canResize(room, correctLayer, target.item or target)
    end

    return false, false
end

function selectionItemUtils.canResizeItem(room, layer, item)
    return selectionItemUtils.canResize(room, layer, item)
end

function selectionItemUtils.drawSelected(room, layer, item, color)
    return callHandlerFunction("drawSelected", room, layer, item, color)
end

function selectionItemUtils.moveSelection(room, layer, item, offsetX, offsetY)
    return callHandlerFunction("moveSelection", room, layer, item, offsetX, offsetY)
end

function selectionItemUtils.resizeSelection(room, layer, item, offsetX, offsetY, directionX, directionY, mode)
    return callHandlerFunction("resizeSelection", room, layer, item, offsetX, offsetY, directionX, directionY, mode)
end

function selectionItemUtils.rotateSelection(room, layer, item, direction)
    return callHandlerFunction("rotateSelection", room, layer, item, direction)
end

function selectionItemUtils.areaFlipSelection(room, layer, item, horizontal, vertical, area)
    return callHandlerFunction("areaFlipSelection", room, layer, item, horizontal, vertical, area)
end

function selectionItemUtils.flipSelection(room, layer, item, horizontal, vertical)
    return callHandlerFunction("flipSelection", room, layer, item, horizontal, vertical)
end

function selectionItemUtils.deleteSelection(room, layer, item)
    return callHandlerFunction("deleteSelection", room, layer, item)
end

function selectionItemUtils.addNodeToSelection(room, layer, item)
    return callHandlerFunction("addNodeToSelection", room, layer, item)
end

function selectionItemUtils.selectionsSimilar(selectionA, selectionB, strict)
    local layerA = selectionA.layer
    local layerB = selectionB.layer

    if layerA ~= layerB then
        return false
    end

    local handler = layerHandlers.getHandler(layerA)

    if handler and handler.selectionsSimilar then
        return handler.selectionsSimilar(selectionA, selectionB, strict)
    end

    return false
end

return selectionItemUtils