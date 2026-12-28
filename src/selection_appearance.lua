local configs = require("configs")
local defaults = require("defaults.config.editor")
local utils = require("utils")

local appearance = {}

appearance.marqueeBorder = {192 / 255, 198 / 255, 209 / 255, 1}

local function colors(value, default)
    local valid, r, g, b, a
    if type(value) == "string" then
        valid, r, g, b, a = utils.parseHexColor(value)
    end

    if not valid then
        valid, r, g, b, a = utils.parseHexColor(default)
    elseif a == nil then
        a = select(5, utils.parseHexColor(default))
    end

    return {r, g, b, 1}, {r, g, b, a}
end

function appearance.committed()
    return colors(configs.editor.selectionColor, defaults.selectionColor)
end

function appearance.preview()
    return colors(configs.editor.marqueeHighlightColor, defaults.marqueeHighlightColor)
end

function appearance.drawMarquee(rectangle)
    local x, y, width, height = rectangle.x, rectangle.y, rectangle.width, rectangle.height
    love.graphics.setColor(192 / 255, 198 / 255, 209 / 255, 0.12)
    love.graphics.rectangle("fill", x, y, width, height)
    love.graphics.setColor(appearance.marqueeBorder)
    love.graphics.rectangle("line", x, y, width, height)
end

return appearance
