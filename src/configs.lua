-- Load user settings and default to internal settings
-- Should be easily accessible from code

local utils = require("utils")
local config = require("utils.config")
local fileLocations = require("file_locations")

local configs = config.readConfig(fileLocations.getSettingsPath())
local defaultConfigData = require("default_config")

-- Split the legacy color before merging so explicit new values win.
local editor = configs.editor
local migrateSelection = editor and editor.selectionColor ~= nil
if migrateSelection then
    local legacy = editor.selectionColor
    if type(legacy) == "string" and utils.parseHexColor(legacy) then
        local hex = legacy:gsub("^#", "")
        if editor.selectionOutlineColor == nil then
            editor.selectionOutlineColor = hex:sub(1, 6)
        end
        if editor.selectionFillColor == nil then
            editor.selectionFillColor = #hex == 8 and hex or hex .. defaultConfigData.editor.selectionFillColor:sub(7)
        end
    end
    editor.selectionColor = nil
end

local mergedDefaults = utils.mergeTables(defaultConfigData, configs) or migrateSelection

-- The first version of the previous-tool hotkey used Tab, which also became the toolbar toggle
-- default. Old settings files therefore contain the same key twice; split them once.
if configs.hotkeys
    and configs.hotkeys.togglePreviousTool == "tab"
    and configs.hotkeys.toggleToolbar == "tab" then
    configs.hotkeys.togglePreviousTool = "x"
    mergedDefaults = true
end

-- The ghost toggles took over X, so the previous-tool hotkey now defaults to S. Settings that
-- still carry the old X default are migrated once; picking X again later is left alone.
if configs.hotkeys
    and configs.hotkeys.togglePreviousTool == "x"
    and not configs.hotkeys.previousToolHotkeyMigrated then
    configs.hotkeys.togglePreviousTool = "s"
    configs.hotkeys.previousToolHotkeyMigrated = true
    mergedDefaults = true
end

if mergedDefaults then
    config.writeConfig(configs, true)
end

-- Remove obsolete or no-longer-bundled font paths from older settings.
local fontOptions = require("ui.font_options")

if configs.ui and configs.ui.theme and not fontOptions.isValidUIFont(configs.ui.theme.labelFontPath) then
    configs.ui.theme.labelFontPath = ""
end

if configs.font and not fontOptions.isValidTriggerFont(configs.font.triggerFontPath) then
    configs.font.triggerFontPath = ""
end

return configs