local ui = require("ui")
local uiElements = require("ui.elements")
local uiUtils = require("ui.utils")

local languageRegistry = require("language_registry")
local utils = require("utils")
local widgetUtils = require("ui.widgets.utils")
local form = require("ui.forms.form")
local settingsEditor = require("ui.settings_editor")
local configs = require("configs")
local defaultConfigData = require("default_config")
local config = require("utils.config")
local tabbedWindow = require("ui.widgets.tabbed_window")
local startup = require("initial_startup")
local themes = require("ui.themes")
local debugUtils = require("debug_utils")
local fontOptions = require("ui.font_options")

local windowPersister = require("ui.window_position_persister")
local windowPersisterName = "settings_window"

local settingsWindow = {}

local defaultTabForms = {
    {
        title = "ui.settings_window.tab.general",
        groups = {
            {
                title = "ui.settings_window.group.general.startup",
                fieldOrder = {
                    "celesteGameDirectory",
                    "spacer",
                    "general.persistWindowFullscreen",
                    "general.persistWindowPosition",
                    "general.persistWindowSize",
                    "spacer",
                    "general.useEverestBlacklist"
                }
            },
            {
                title = "ui.settings_window.group.general.files",
                fieldOrder = {
                    "editor.recentFilesEntryLimit",
                    "spacer",
                    "editor.checkDependenciesOnSave",
                    "editor.sortRoomsOnSave",
                    "editor.openMapPosition",
                }
            },
            {
                title = "ui.settings_window.group.general.backups",
                fieldOrder = {
                    "backups.enabled",
                    "spacer",
                    "backups.backupRate",
                    "backups.maximumFiles",
                }
            },
            {
                title = "ui.settings_window.group.general.notifications",
                fieldOrder = {
                    "general.notificationDuration"
                }
            }
        }
    },
    {
        title = "ui.settings_window.tab.editor",
        groups = {
            {
                title = "ui.settings_window.group.editor.interface",
                fieldOrder = {
                    "ui.theme.themeName",
                    "ui.theme.labelFontPath",
                    "general.language",
                    "ui.theme.uiScale",
                    "spacer",
                    "ui.lists.shrinkToFit",
                    "editor.showEnglishPropertyNames",
                }
            },
            {
                title = "ui.settings_window.group.editor.tooltips",
                fieldOrder = {
                    "editor.tooltipWaitDuration"
                }
            },
            {
                title = "ui.settings_window.group.editor.clipboard",
                fieldOrder = {
                    "editor.copyUsesClipboard",
                    "editor.pasteCentered",
                }
            },
            {
                title = "ui.settings_window.group.editor.tools",
                fieldOrder = {
                    "editor.toolsPersistUsingGroup",
                    "editor.roomRenameReferenceScope",
                }
            },
            {
                title = "ui.settings_window.group.editor.selectionAppearance",
                fieldOrder = {
                    "editor.selectionOutlineColor",
                    "editor.selectionFillColor",
                    "editor.transformHandleFillColor",
                    "editor.marqueeHighlightColor",
                }
            },
            {
                title = "ui.settings_window.group.editor.triggers",
                fieldOrder = {
                    "editor.triggersTrimModName",
                    "editor.triggersUseCategoryColors",
                    "editor.triggerFillColor",
                    "editor.triggerBorderColor",
                    "editor.extendedTriggerText",
                }
            },
            {
                title = "ui.settings_window.group.editor.search",
                fieldOrder = {
                    "ui.searching.searchCaseSensitive",
                    "spacer",
                    "ui.searching.searchFuzzy",
                    "ui.searching.sortByScore"
                }
            }
        },
    },
    {
        title = "ui.settings_window.tab.font",
        groups = {
            {
                title = "ui.settings_window.group.font.font",
                fieldOrder = {
                    "font.triggerFontPath",
                    "font.textSize"
                }
            },
            {
                title = "ui.settings_window.group.font.trigger_text",
                fieldOrder = {
                    "font.addShadowToFont",
                    "font.highlightSelectedTriggerText",
                    "font.highlightColor",
                    "font.selectTriggerByClickingText",
                    "spacer",
                    "font.extrudeOverlappingTriggerText",
                    "font.ignoreOutOfRoomTextExtruding"
                }
            }
        }
    },
    {
        title = "ui.settings_window.tab.hotkeys",
        groups = {
            {
                title = "ui.settings_window.group.hotkeys.general",
                fieldOrder = {
                    "hotkeys.new",
                    "hotkeys.open",
                    "hotkeys.save",
                    "hotkeys.saveAs",
                    "hotkeys.undo",
                    "hotkeys.redo",
                    "hotkeys.search",
                    "hotkeys.toggleFullscreen",
                    "ui.hotkeys.bypassDangerousActionWarningModifier",
                }
            },
            {
                title = "ui.settings_window.group.hotkeys.map_view",
                fieldOrder = {
                    "editor.toolActionButton",
                    "editor.canvasMoveButton",
                    "editor.contextMenuButton",
                    "spacer",
                    "hotkeys.cameraZoomIn",
                    "hotkeys.cameraZoomOut",
                    "editor.canvasZoomExtentsButton",
                    "spacer",
                    "hotkeys.toggleCoordinatePanel"
                }
            },
            {
                title = "ui.settings_window.group.hotkeys.tools",
                fieldOrder = {
                    "hotkeys.selectToolRoom",
                    "hotkeys.selectToolPlacement",
                    "hotkeys.selectToolSelection",
                    "hotkeys.selectToolBrush",
                    "hotkeys.selectToolRectangle",
                    "hotkeys.selectToolBucket",
                    "hotkeys.selectToolLine",
                    "hotkeys.selectToolCircle",
                    "hotkeys.selectToolEllipse",
                    "hotkeys.togglePreviousTool",
                    "hotkeys.toggleToolbar",
                }
            },
            {
                title = "ui.settings_window.group.hotkeys.selections",
                fieldOrder = {
                    "hotkeys.itemsCopy",
                    "hotkeys.itemsCut",
                    "hotkeys.itemsPaste",
                    "editor.selectionAddModifier",
                    "hotkeys.itemsSelectAll",
                    "hotkeys.itemsDeselect",
                    "editor.itemAddNode",
                    "spacer",
                    "editor.objectCloneButton",
                    "hotkeys.placementCloneObject",
                    "editor.itemDelete",
                    "editor.itemFlipHorizontal",
                    "editor.itemFlipVertical",
                    "editor.decalToForeground",
                    "editor.decalToBackground",
                    "editor.itemRotateLeft",
                    "editor.itemRotateRight",
                    "editor.precisionModifier",
                    "editor.movementAxisBoundModifier",
                    "editor.itemMoveUp",
                    "editor.itemMoveDown",
                    "editor.itemMoveLeft",
                    "editor.itemMoveRight",
                    "editor.itemResizeUpGrow",
                    "editor.itemResizeDownGrow",
                    "editor.itemResizeLeftGrow",
                    "editor.itemResizeRightGrow",
                    "editor.itemResizeUpShrink",
                    "editor.itemResizeDownShrink",
                    "editor.itemResizeLeftShrink",
                    "editor.itemResizeRightShrink"
                }
            },
            {
                title = "ui.settings_window.group.hotkeys.rooms",
                fieldOrder = {
                    "hotkeys.roomAddNew",
                    "hotkeys.roomDelete",
                    "hotkeys.roomConfigureCurrent",
                    "spacer",
                    "hotkeys.roomMoveUp",
                    "hotkeys.roomMoveDown",
                    "hotkeys.roomMoveLeft",
                    "hotkeys.roomMoveRight",
                    "hotkeys.roomResizeUpGrow",
                    "hotkeys.roomResizeDownGrow",
                    "hotkeys.roomResizeLeftGrow",
                    "hotkeys.roomResizeRightGrow",
                    "hotkeys.roomResizeUpShrink",
                    "hotkeys.roomResizeDownShrink",
                    "hotkeys.roomResizeLeftShrink",
                    "hotkeys.roomResizeRightShrink"
                }
            },
            {
                title = "ui.settings_window.group.hotkeys.lists",
                fieldOrder = {
                    "ui.searching.searchPreviousResultKey",
                    "ui.searching.searchNextResultKey",
                    "ui.searching.searchRearrangeModifier"
                }
            },
            {
                title = "ui.settings_window.group.hotkeys.search",
                fieldOrder = {
                    "ui.searching.searchExitKey",
                    "ui.searching.searchExitAndClearKey",
                    "ui.searching.searchSelectKey",
                    "ui.hotkeys.focusMaterialSearch"
                }
            },
            {
                title = "ui.settings_window.group.hotkeys.debug",
                fieldOrder = {
                    "hotkeys.debugReloadEntities",
                    "hotkeys.debugRedrawMap",
                    "hotkeys.debugReloadTools",
                    "spacer",
                    "hotkeys.debugReloadEverything",
                    "hotkeys.debugReloadLuaInstance",
                }
            },
        }
    },
    {
        title = "ui.settings_window.tab.graphics",
        fieldOrder = {
            "editor.displayFPS",
            "graphics.vsync",
            "spacer",
            "editor.alwaysRedrawUnselectedRooms",
            "editor.lazyLoadExternalAtlases",
            "editor.prepareRoomRenderInBackground",
            "editor.reloadChangedTexturesOnFocus",
            -- TODO - Implement these options as a dropdown
            -- "graphics.focusedDrawRate",
            -- "graphics.focusedMainLoopSleep",
            -- "graphics.focusedUpdateRate",
            -- "graphics.unfocusedDrawRate",
            -- "graphics.unfocusedMainLoopSleep",
            -- "graphics.unfocusedUpdateRate",
        }
    },
    {
        title = "ui.settings_window.tab.debug",
        fieldOrder = {
            "debug.enableDebugOptions",
            "debug.displayConsole",
            "spacer",
            "debug.logModLoading",
            "debug.logPluginLoading",
            "debug.logImageLoading",
            "editor.warnOnMissingEntityHandler",
            "editor.warnOnMissingTexture"
        }
    },
}

local themeOptions = {}

for themeName, theme in pairs(themes.themes) do
    table.insert(themeOptions, themeName)
end

table.sort(themeOptions, function(a, b)
    return string.lower(a) < string.lower(b)
end)

local uiScaleOptions = {
    {"50%", 0.5},
    {"75%", 0.75},
    {"100%", 1.0},
    {"125%", 1.25},
    {"150%", 1.5},
    {"175%", 1.75},
    {"200%", 2.0},
}

local defaultFieldInformation = {
    ["spacer"] = {
        fieldType = "spacer"
    },

    ["celesteGameDirectory"] = {
        fieldType = "path",
        filePickerExtensions = {"exe", "dll", "app"},
        allowEmpty = false,
        allowMissingPath = true,
        relativeToMod = false,
        useUnixSeparator = false,
        earlyValidator = function(filename)
            return startup.verifyCelesteDir(filename)
        end,
        filenameProcessor = function(filename)
            return startup.cleanupPath(filename)
        end,
    },

    ["general.language"] = {
        fieldType = "string",
        editable = false,
        options = {}
    },

    ["hotkeys.cameraZoomIn"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.cameraZoomOut"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.search"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.toggleCoordinatePanel"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.debugMode"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.debugRedrawMap"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.debugReloadEntities"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.debugReloadEverything"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.debugReloadLuaInstance"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.debugReloadTools"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.selectToolRoom"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.selectToolPlacement"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.selectToolSelection"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.selectToolBrush"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.selectToolRectangle"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.selectToolBucket"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.selectToolLine"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.selectToolCircle"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.selectToolEllipse"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.togglePreviousTool"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.toggleToolbar"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.itemsCopy"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.itemsCut"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.itemsPaste"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.placementCloneObject"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.itemsSelectAll"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.itemsDeselect"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.new"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.open"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.redo"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.roomAddNew"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.roomConfigureCurrent"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.roomDelete"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.roomMoveDown"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.roomMoveDownPrecise"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.roomMoveLeft"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.roomMoveLeftPrecise"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.roomMoveRight"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.roomMoveRightPrecise"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.roomMoveUp"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.roomMoveUpPrecise"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.roomResizeDownGrow"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.roomResizeDownShrink"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.roomResizeLeftGrow"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.roomResizeLeftShrink"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.roomResizeRightGrow"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.roomResizeRightShrink"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.roomResizeUpGrow"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.roomResizeUpShrink"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.save"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.saveAs"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.toggleFullscreen"] = {
        fieldType = "keyboard_hotkey"
    },
    ["hotkeys.undo"] = {
        fieldType = "keyboard_hotkey"
    },

    ["backups.backupRate"] = {
        fieldType = "integer",
        minimumValue = 15,
    },
    ["backups.maximumFiles"] = {
        fieldType = "integer",
        minimumValue = 1,
    },

    ["editor.recentFilesEntryLimit"] = {
        fieldType = "integer",
        minimumValue = 0,
    },
    ["editor.canvasMoveButton"] = {
        fieldType = "mouse_button"
    },
    ["editor.contextMenuButton"] = {
        fieldType = "mouse_button"
    },
    ["editor.toolActionButton"] = {
        fieldType = "mouse_button"
    },
    ["editor.objectCloneButton"] = {
        fieldType = "mouse_button"
    },
    ["editor.canvasZoomExtentsButton"] = {
        fieldType = "mouse_button"
    },

    ["editor.openMapPosition"] = {
        fieldType = "string",
        editable = false,
        options = {
            {"定位到起始房间", "startRoom"},
            {"显示整张地图", "extents"}
        }
    },
    ["editor.selectionAddModifier"] = {
        fieldType = "keyboard_modifier"
    },
    ["editor.precisionModifier"] = {
        fieldType = "keyboard_modifier"
    },
    ["editor.movementAxisBoundModifier"] = {
        fieldType = "keyboard_modifier"
    },
    ["editor.itemAddNode"] = {
        fieldType = "keyboard_hotkey"
    },
    ["editor.itemDelete"] = {
        fieldType = "keyboard_hotkey"
    },
    ["editor.itemFlipHorizontal"] = {
        fieldType = "keyboard_hotkey"
    },
    ["editor.itemFlipVertical"] = {
        fieldType = "keyboard_hotkey"
    },
    ["editor.itemMoveDown"] = {
        fieldType = "keyboard_hotkey"
    },
    ["editor.itemMoveLeft"] = {
        fieldType = "keyboard_hotkey"
    },
    ["editor.itemMoveRight"] = {
        fieldType = "keyboard_hotkey"
    },
    ["editor.itemMoveUp"] = {
        fieldType = "keyboard_hotkey"
    },
    ["editor.decalToForeground"] = {
        fieldType = "keyboard_hotkey"
    },
    ["editor.decalToBackground"] = {
        fieldType = "keyboard_hotkey"
    },
    ["editor.itemResizeDownGrow"] = {
        fieldType = "keyboard_hotkey"
    },
    ["editor.itemResizeDownShrink"] = {
        fieldType = "keyboard_hotkey"
    },
    ["editor.itemResizeLeftGrow"] = {
        fieldType = "keyboard_hotkey"
    },
    ["editor.itemResizeLeftShrink"] = {
        fieldType = "keyboard_hotkey"
    },
    ["editor.itemResizeRightGrow"] = {
        fieldType = "keyboard_hotkey"
    },
    ["editor.itemResizeRightShrink"] = {
        fieldType = "keyboard_hotkey"
    },
    ["editor.itemResizeUpGrow"] = {
        fieldType = "keyboard_hotkey"
    },
    ["editor.itemResizeUpShrink"] = {
        fieldType = "keyboard_hotkey"
    },
    ["editor.itemRotateLeft"] = {
        fieldType = "keyboard_hotkey"
    },
    ["editor.itemRotateRight"] = {
        fieldType = "keyboard_hotkey"
    },

    ["debug.loggingFlushImmediatelyLevel"] = {
        fieldType = "integer"
    },
    ["debug.loggingLevel"] = {
        fieldType = "integer"
    },

    ["ui.searching.searchExitAndClearKey"] = {
        fieldType = "keyboard_hotkey"
    },
    ["ui.searching.searchExitKey"] = {
        fieldType = "keyboard_hotkey"
    },
    ["ui.searching.searchSelectKey"] = {
        fieldType = "keyboard_hotkey"
    },
    ["ui.searching.searchNextResultKey"] = {
        fieldType = "keyboard_hotkey"
    },
    ["ui.searching.searchPreviousResultKey"] = {
        fieldType = "keyboard_hotkey"
    },
    ["ui.searching.searchRearrangeModifier"] = {
        fieldType = "keyboard_modifier"
    },
    ["ui.searching.searchCaseSensitive"] = {
        fieldType = "string",
        editable = false,
        options = {
            -- TODO - Translate with language file
            {"Contextual", "contextual"},
            {"Always", "always"},
            {"Never", "never"}
        }
    },
    ["ui.theme.themeName"] = {
        fieldType = "string",
        editable = false,
        options = themeOptions
    },
    ["ui.theme.labelFontPath"] = {
        fieldType = "string",
        editable = false,
        options = fontOptions.ui
    },
    ["ui.theme.uiScale"] = {
        fieldType = "number",
        editable = false,
        options = uiScaleOptions
    },
    ["ui.hotkeys.bypassDangerousActionWarningModifier"] = {
        fieldType = "keyboard_modifier"
    },

    ["ui.hotkeys.focusMaterialSearch"] = {
        fieldType = "keyboard_hotkey"
    },

    ["editor.selectionOutlineColor"] = {
        fieldType = "color"
    },

    ["editor.selectionFillColor"] = {
        fieldType = "color",
        showAlpha = true
    },

    ["editor.transformHandleFillColor"] = {
        fieldType = "color",
        showAlpha = true
    },

    ["editor.marqueeHighlightColor"] = {
        fieldType = "color",
        showAlpha = true
    },

    ["editor.roomRenameReferenceScope"] = {
        fieldType = "string",
        editable = false
    },

    ["editor.triggerFillColor"] = {
        fieldType = "color",
        showAlpha = true,
        allowEmpty = true
    },

    ["editor.triggerBorderColor"] = {
        fieldType = "color",
        showAlpha = true,
        allowEmpty = true
    },

    ["font.highlightColor"] = {
        fieldType = "color"
    },

    ["font.triggerFontPath"] = {
        fieldType = "string",
        editable = false,
        options = fontOptions.trigger
    },

    ["font.textSize"] = {
        fieldType = "number",
        minimumValue = 0.5,
        maximumValue = 2.0
    },

    ["editor.tooltipWaitDuration"] = {
        fieldType = "number",
        minimumValue = 0,
        slider = false,
    },

    ["general.notificationDuration"] = {
        fieldType = "integer"
    },
}

local settingsWindowGroup = uiElements.group({}):with({
    editSettings = settingsWindow.editSettings
})

local function prepareFormData()
    local data = utils.deepcopy(rawget(configs, "data"))

    -- Drop font values that are no longer offered (for example old Regular/Tahoma paths).
    -- An empty string selects the built-in/default font.
    if data.ui and data.ui.theme and not fontOptions.isValidUIFont(data.ui.theme.labelFontPath) then
        data.ui.theme.labelFontPath = ""
    end

    if data.font and not fontOptions.isValidTriggerFont(data.font.triggerFontPath) then
        data.font.triggerFontPath = ""
    end

    return data
end

local function applyNewSettings(newSettings, oldSettings)
    local function settingChanged(key)
        local parts = $(key):split(".")()

        return utils.getPath(newSettings, parts) ~= utils.getPath(oldSettings, parts)
    end

    if settingChanged("ui.theme.themeName")
        or settingChanged("ui.theme.uiScale")
        or settingChanged("ui.theme.labelFontPath") then
        themes.useTheme(newSettings.ui.theme.themeName)

        -- Layered list rows derive their backgrounds from the theme, so rebuild the right list
        local windowsHandler = require("ui.windows")
        local toolsWindow = windowsHandler.windowHandlers.tools

        if toolsWindow and toolsWindow.refreshThemeLists then
            toolsWindow.refreshThemeLists()

        elseif toolsWindow and toolsWindow.refreshMaterialList then
            toolsWindow.refreshMaterialList()
        end
    end

    if settingChanged("general.language") then
        require("ui.notification").notify(tostring(languageRegistry.getLanguage().ui.notifications.languageChanged))
    end

    if settingChanged("editor.triggersTrimModName") or settingChanged("editor.triggersUseCategoryColors")
        or settingChanged("editor.extendedTriggerText")
        or settingChanged("editor.triggerFillColor") or settingChanged("editor.triggerBorderColor") then
        -- The display text changed, cached label layouts are stale
        require("trigger_text").clearCache()
        debugUtils.redrawMap()
    end

    local fontChanged = false

    for _, key in ipairs({"addShadowToFont",
        "triggerFontPath",
        "textSize",
        "highlightSelectedTriggerText",
        "selectTriggerByClickingText", "extrudeOverlappingTriggerText",
        "ignoreOutOfRoomTextExtruding"}) do
        fontChanged = fontChanged or settingChanged("font." .. key)
    end

    if fontChanged then
        require("fonts").applyConfig(newSettings.font)
        require("trigger_text").clearCache()
        debugUtils.redrawMap()
    end

    -- Reload hotkeys, tools and libraries
    -- These are the only things that should (hopefully) add hotkeys
    debugUtils.reloadHotkeys()
    debugUtils.reloadTools()
    debugUtils.reloadLibraries()
end

local function saveSettings(formFields)

    local newSettings = form.getFormData(formFields)
    local oldSettings = rawget(configs, "data")

    utils.mergeTables(oldSettings, newSettings)

    rawset(configs, "data", newSettings)
    config.writeConfig(configs, true)

    applyNewSettings(newSettings, oldSettings)
end

local function prepareTabForm(language, tabData, fieldInformation, formData, buttons)
    local tab = {}
    local fieldNames = {}

    local titleParts = tabData.title:split(".")()
    local titleLanguage = utils.getPath(language, titleParts)
    local title = tostring(titleLanguage)

    local fieldGroups = tabData.groups
    local fieldOrder = tabData.fieldOrder

    for _, name in ipairs(fieldOrder or {}) do
        table.insert(fieldNames, name)
    end

    for _, group in ipairs(fieldGroups or {}) do
        -- Use title name as language path
        if group.title then
            local groupTitleParts = group.title:split(".")()
            local groupLanguageName = utils.getPath(language, groupTitleParts)

            group.title = tostring(groupLanguageName)
        end

        for _, name in ipairs(group.fieldOrder) do
            table.insert(fieldNames, name)
        end
    end

    for _, field in ipairs(fieldNames) do
        if not fieldInformation[field] then
            fieldInformation[field] = {}
        end

        local baseLanguage = language.settings
        local nameParts = form.getNameParts(field)
        local fieldLanguageKey = nameParts[#nameParts]

        -- Go down every part besides the last
        for i = 1, #nameParts - 1 do
            baseLanguage = baseLanguage[nameParts[i]]
        end

        local settingsAttributes = baseLanguage.attribute
        local settingsDescriptions = baseLanguage.description

        local displayName = tostring(settingsAttributes[fieldLanguageKey])
        local tooltipText = tostring(settingsDescriptions[fieldLanguageKey])

        local fieldDefault = utils.getPath(defaultConfigData, nameParts)

        if fieldDefault then
            local settingsWindowLanguage = language.ui.settings_window
            local defaultFormatString = tostring(settingsWindowLanguage.defaultTooltipFormat)

            if type(fieldDefault) == "boolean" then
                fieldDefault = fieldDefault and tostring(settingsWindowLanguage.defaultValueEnabled) or tostring(settingsWindowLanguage.defaultValueDisabled)
            end

            tooltipText = string.format(defaultFormatString, tooltipText, fieldDefault)
        end

        fieldInformation[field].displayName = displayName
        fieldInformation[field].tooltipText = tooltipText
    end

    local tabForm, tabFields = form.getForm(buttons, formData, {
        fields = fieldInformation,
        groups = fieldGroups,
        fieldOrder = fieldOrder,
        ignoreUnordered = true,
    })

    tab.title = title
    tab.content = tabForm
    tab.fields = tabFields
    tab.fieldNames = fieldNames

    return tab
end

function settingsWindow.editSettings()
    local language = languageRegistry.getLanguage()
    local windowTitle = tostring(language.ui.settings_window.window_title)

    -- Pick up fonts the user added to the Fonts folder while the editor was running
    fontOptions.refreshCustomFonts()

    local formData = prepareFormData()
    local fieldInformation = utils.deepcopy(defaultFieldInformation)
    local searchOptions = language.settings.ui.searching.option

    local function searchOptionLabel(key, default)
        local value = searchOptions and searchOptions[key]

        return value and value._exists and tostring(value) or default
    end

    fieldInformation["general.language"].options = languageRegistry.getLanguageOptions()
    local roomRenameOptions = language.settings.editor.roomRenameReferenceOption
    fieldInformation["editor.roomRenameReferenceScope"].options = {
        {tostring(roomRenameOptions.all), "all"},
        {tostring(roomRenameOptions.objects), "objects"},
        {tostring(roomRenameOptions.styles), "styles"},
        {tostring(roomRenameOptions.off), "off"}
    }
    fieldInformation["ui.searching.searchCaseSensitive"].options = {
        {searchOptionLabel("contextual", "Contextual"), "contextual"},
        {searchOptionLabel("always", "Always"), "always"},
        {searchOptionLabel("never", "Never"), "never"}
    }

    local tabs = {}
    local allFields = {}

    local buttons = {
        {
            text = tostring(language.ui.settings_window.save_changes),
            formMustBeValid = true,
            callback = function()
                saveSettings(allFields)
            end
        }
    }

    for _, tabData in ipairs(defaultTabForms) do
        local tab = prepareTabForm(language, utils.deepcopy(tabData), fieldInformation, formData, buttons)

        table.insert(tabs, tab)
    end

    for _, tab in ipairs(tabs) do
        for _, field in ipairs(tab.fields) do
            table.insert(allFields, field)
        end
    end

    local window = tabbedWindow.createWindow(windowTitle, tabs)
    local windowCloseCallback = windowPersister.getWindowCloseCallback(windowPersisterName)

    windowPersister.trackWindow(windowPersisterName, window)

    -- The group is normally attached to the UI root, but during startup or after a UI reload it
    -- can temporarily have no usable parent. Fall back to the current window group.
    local parentGroup = settingsWindowGroup.parent

    if type(parentGroup) ~= "table" then
        local success, uiRoot = pcall(require, "ui.ui_root")
        parentGroup = success and uiRoot.getWindowGroup() or nil
    end

    if parentGroup then
        parentGroup:addChild(window)
    end

    widgetUtils.addWindowCloseButton(window, windowCloseCallback)
    widgetUtils.preventOutOfBoundsMovement(window)
    widgetUtils.consumeKeyboardEvents(window)
    tabbedWindow.prepareScrollableWindow(window)
    form.addTitleChangeHandler(window, windowTitle, allFields)
    form.focusFirstElement(tabs[1].content)

    return window
end

-- Group to get access to the main group and sanely inject windows in it
function settingsWindow.getWindow()
    settingsEditor.settingsWindow = settingsWindow

    return settingsWindowGroup
end

return settingsWindow
