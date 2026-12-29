local configs = require("configs")
local defaults = require("defaults.config.editor")
local utils = require("utils")

local appearance = {}

appearance.marqueeBorder = {192 / 255, 198 / 255, 209 / 255, 1}

local function color(value, default)
    local valid, r, g, b, a
    if type(value) == "string" then
        valid, r, g, b, a = utils.parseHexColor(value)
    end

    if not valid then
        valid, r, g, b, a = utils.parseHexColor(default)
    elseif a == nil then
        a = select(5, utils.parseHexColor(default))
    end

    return {r, g, b, a}
end

function appearance.committed()
    local outline = color(configs.editor.selectionOutlineColor, defaults.selectionOutlineColor)
    outline[4] = 1
    return outline, color(configs.editor.selectionFillColor, defaults.selectionFillColor)
end

function appearance.handleFill()
    return color(configs.editor.transformHandleFillColor, defaults.transformHandleFillColor)
end

function appearance.preview()
    local fill = color(configs.editor.marqueeHighlightColor, defaults.marqueeHighlightColor)
    return {fill[1], fill[2], fill[3], 1}, fill
end

function appearance.drawMarquee(rectangle)
    local x, y, width, height = rectangle.x, rectangle.y, rectangle.width, rectangle.height
    love.graphics.setColor(192 / 255, 198 / 255, 209 / 255, 0.12)
    love.graphics.rectangle("fill", x, y, width, height)
    love.graphics.setColor(appearance.marqueeBorder)
    love.graphics.rectangle("line", x, y, width, height)
end

return appearance
