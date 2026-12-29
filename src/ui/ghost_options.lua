local form = require("ui.forms.form")
local uiElements = require("ui.elements")
local widgetUtils = require("ui.widgets.utils")
local persister = require("ui.window_position_persister")
local ghost = require("ghost")

local options = {}
local active

local function dropdown(label, help, labels, values)
    local choices = {}
    for _, value in ipairs(values) do
        table.insert(choices, {tostring(labels["v" .. value]), tostring(value)})
    end

    return {
        fieldType = "string", editable = false, width = 286,
        skipEntityTranslation = true, displayName = tostring(label),
        tooltipText = tostring(help), options = choices
    }
end

function options.show()
    local parent = require("ui.ui_root").getWindowGroup()
    if not parent then
        return
    end

    if active and active.parent == parent and active.isRooted then
        active:onPress(0, 0, 1, false)
        return active
    end

    local language = require("language_registry").getLanguage().ui
    local text = language.ghost_options
    local title = tostring(text.title)
    local frames, ms = ghost.getPlayerTiming()
    local body, fields = form.getForm({{
        text = tostring(language.settings_window.save_changes),
        formMustBeValid = true,
        callback = function(items)
            local data = form.getFormData(items)
            ghost.setPlayerTiming(tonumber(data.sampleFrames), tonumber(data.refreshMs))
            form.formDataSaved(items)
        end
    }}, {
        sampleFrames = tostring(frames), refreshMs = tostring(ms)
    }, {
        columns = 2,
        fieldOrder = {"sampleFrames", "refreshMs"},
        fields = {
            sampleFrames = dropdown(text.sample, text.sample_help, text.frames, {1, 3, 5, 15}),
            refreshMs = dropdown(text.refresh, text.refresh_help, text.ms, {100, 250, 500, 1000, 2000})
        }
    })

    for _, field in ipairs(fields) do
        field.dropdown.tooltipText = field.label.tooltipText
    end

    local window = uiElements.window(title, body)
    active = window
    persister.trackWindow("ghostOptions", window)
    parent:addChild(window)
    local close = persister.getWindowCloseCallback("ghostOptions")
    widgetUtils.addWindowCloseButton(window, function()
        active = nil
        close(window)
    end)
    widgetUtils.preventOutOfBoundsMovement(window)
    widgetUtils.consumeKeyboardEvents(window)
    form.prepareScrollableWindow(window)
    form.addTitleChangeHandler(window, title, fields)
    form.focusFirstElement(body)
    return window
end

return options
