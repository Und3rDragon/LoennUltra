-- Registry of the available scripts. Adding a script is one entry here.

local logging = require("logging")
local modHandler = require("mods")
local pluginLoader = require("plugin_loader")
local languageRegistry = require("language_registry")
local config = require("utils.config")
local fileLocations = require("file_locations")
local utils = require("utils")

local registry = {}

registry.scripts = {
    require("scripts/add_spikes_around_object"),
    require("scripts/add_spinners_in_area"),
    require("scripts/auto_add_filler"),
    require("scripts/auto_bg_tiles"),
    require("scripts/auto_bg_tiles_around"),
    require("scripts/change_attributes"),
    require("scripts/change_filler_to_room"),
    require("scripts/create_template_mod"),
    require("scripts/decal_credits"),
    require("scripts/export_to_zip"),
    require("scripts/flip_room"),
    require("scripts/string_replace_entity_trigger"),
    require("scripts/tile_credits"),
    require("scripts/transfer_used_decals")
}

local builtinScripts = {}

for _, script in ipairs(registry.scripts) do
    builtinScripts[script] = true
end

registry.externalScripts = {}
registry.externalByKey = {}
registry.allScripts = {}
registry.scriptsTool = {}

local EXTERNAL_INDEX_START = 15
local LEGACY_EXTERNAL_INDEX_START = 990001
local SCRIPTS_ORDER_VERSION = 1

local function compareExternalScriptNames(a, b)
    local left = tostring(a.title or a.name or ""):lower()
    local right = tostring(b.title or b.name or ""):lower()

    if left == right then
        return tostring(a.registryName or "") < tostring(b.registryName or "")
    end

    return left < right
end

local function isValidScriptIndex(value)
    return type(value) == "number" and value == math.floor(value) and value >= EXTERNAL_INDEX_START and value < math.huge
end

local function readScriptOrderRecord(path)
    if not utils.isFile(path) then
        return { entries = {} }, false
    end

    local success, data = pcall(config.readConfigData, path)

    if not success or type(data) ~= "table" then
        return nil, true
    end

    if data.version ~= nil and data.version ~= SCRIPTS_ORDER_VERSION then
        return nil, true
    end

    if data.entries == nil or type(data.entries) ~= "table" then
        return nil, true
    end

    local entries = {}

    for key, value in pairs(data.entries) do
        if type(key) == "string" and isValidScriptIndex(value) then
            entries[key] = value
        end
    end

    return { entries = entries }, true
end

local function writeScriptOrderRecord(path, entries, nextIndex)
    local data = {
        version = SCRIPTS_ORDER_VERSION,
        nextIndex = nextIndex,
        entries = entries
    }

    local success, written = pcall(config.writeConfigData, path, data, true)

    return success and written == true
end

local function applyScriptOrder(scripts)
    local path = fileLocations.getScriptsOrderPath()

    if not path then
        logging.warning("Failed to locate the script order record; using default script order")
        return false
    end

    local record, existed = readScriptOrderRecord(path)

    if not record then
        logging.warning("Failed to read script order record '" .. tostring(path) .. "'; using default script order")
        return false
    end

    local entries = record.entries
    local nextIndex = EXTERNAL_INDEX_START
    local changed = false

    if not existed then
        for index, script in ipairs(scripts) do
            entries[script.registryName] = LEGACY_EXTERNAL_INDEX_START + index - 1
        end

        changed = true
    else
        for _, value in pairs(entries) do
            if value >= EXTERNAL_INDEX_START and value < LEGACY_EXTERNAL_INDEX_START and value >= nextIndex then
                nextIndex = value + 1
            end
        end

        for _, script in ipairs(scripts) do
            local key = script.registryName

            if entries[key] == nil then
                entries[key] = nextIndex
                nextIndex = nextIndex + 1
                changed = true
            end
        end
    end

    if nextIndex < EXTERNAL_INDEX_START then
        nextIndex = EXTERNAL_INDEX_START
    end

    if changed then
        if not writeScriptOrderRecord(path, entries, nextIndex) then
            logging.warning("Failed to save script order record '" .. tostring(path) .. "'; using default script order")
            return false
        end
    end

    for _, script in ipairs(scripts) do
        script.orderIndex = entries[script.registryName]
    end

    return true
end

local function getLanguageScriptNode(script)
    local language = languageRegistry.getLanguage()
    local tools = language and language.tools
    local scripts = tools and tools.scripts

    if not scripts or not script or not script.name then
        return nil
    end

    return scripts[script.name]
end

local function getLanguageString(value)
    if value == nil then
        return nil
    end

    if type(value) == "table" and rawget(value, "_exists") == false then
        return nil
    end

    return tostring(value)
end

function registry.getScriptKey(script)
    return script.registryName or script.name
end

function registry.getScriptTitle(script)
    if builtinScripts[script] then
        local node = getLanguageScriptNode(script)
        local value = node and getLanguageString(node.name)

        if value then
            return value
        end
    end

    return script.title or script.displayName or script.name or ""
end

function registry.getModFolderError(script, reason)
    local scripts = languageRegistry.getLanguage().scripts
    local messages = scripts and scripts.modFolder or {}
    local message = type(reason) == "string" and getLanguageString(messages["error_" .. reason])

    message = message or getLanguageString(messages.invalid) or "The current map is not inside a valid, unpacked Mod folder."

    return registry.getScriptTitle(script) .. ": " .. message
end

function registry.getScriptDescription(script)
    if builtinScripts[script] then
        local node = getLanguageScriptNode(script)
        local value = node and getLanguageString(node.description)

        if value then
            return value
        end
    end

    return script.description or script.tooltip or ""
end

function registry.refresh()
    local allScripts = {}

    for _, script in ipairs(registry.scripts) do
        table.insert(allScripts, script)
    end

    for _, script in ipairs(registry.externalScripts) do
        table.insert(allScripts, script)
    end

    registry.allScripts = allScripts
end

function registry.normalizeScript(handler, sourceName)
    if type(handler) ~= "table" then
        return nil
    end

    if not handler.name and sourceName then
        handler.name = utils.filename(utils.stripExtension(sourceName), "/")
    end

    if not handler.title then
        handler.title = handler.displayName or handler.name or "Script"
    end

    if handler.description == nil and handler.tooltip ~= nil then
        handler.description = handler.tooltip
    end

    local fieldOrder = handler.fieldOrder

    if type(fieldOrder) == "function" then
        fieldOrder = fieldOrder()
    end

    if type(handler.fieldInformation) == "function" then
        handler.fieldInformation = handler.fieldInformation()
    end

    local parameters = handler.parameters

    if type(parameters) == "table" then
        if type(handler.defaultData) ~= "table" then
            handler.defaultData = utils.deepcopy(parameters)
        end

        local ignoredFields = handler.ignoredFields

        if type(ignoredFields) == "function" then
            ignoredFields = ignoredFields()
        end

        local ignored = {}

        if type(ignoredFields) == "table" then
            for _, field in ipairs(ignoredFields) do
                ignored[field] = true
            end
        end

        local order = {}
        local added = {}

        if type(fieldOrder) == "table" then
            for _, field in ipairs(fieldOrder) do
                if not added[field] and parameters[field] ~= nil then
                    table.insert(order, field)
                    added[field] = true
                end
            end
        end

        for field in pairs(parameters) do
            if field ~= "_type" and not added[field] and not ignored[field] then
                table.insert(order, field)
                added[field] = true
            end
        end

        handler.fieldOrder = order
    end

    return handler
end

local function getModNameFromFilename(filename)
    local modFolder = string.match(filename, "^%$([^%$]+)%$")

    if not modFolder then
        return "Mod", "Mod"
    end

    local modName = utils.humanizeVariableName(modFolder)
    modName = modName:gsub(" Zip$", "")

    return modFolder, modName
end

local function registerExternalScript(filename)
    local pathNoExt = utils.stripExtension(filename)
    local handler = registry.normalizeScript(utils.rerequire(pathNoExt), filename)

    if not handler then
        logging.warning(string.format("Failed to load script from '%s'", filename))
        return
    end

    local modFolder, modName = getModNameFromFilename(filename)

    handler.title = tostring(handler.title) .. " [" .. modName .. "]"
    handler.sourceFilename = filename

    local baseName = tostring(handler.name)
    local key = "external:" .. modFolder .. ":" .. baseName
    local suffix = 2

    while registry.externalByKey[key] do
        key = "external:" .. modFolder .. ":" .. baseName .. ":" .. suffix
        suffix = suffix + 1
    end

    handler.registryName = key

    table.insert(registry.externalScripts, handler)
    registry.externalByKey[key] = handler
end

function registry.resetExternalScripts()
    registry.externalScripts = {}
    registry.externalByKey = {}
    registry.refresh()
end

function registry.loadExternalScripts()
    registry.externalScripts = {}
    registry.externalByKey = {}

    local filenames = modHandler.findPlugins("scripts")
    pluginLoader.loadPlugins(filenames, nil, registerExternalScript, false)

    table.sort(registry.externalScripts, compareExternalScriptNames)

    if applyScriptOrder(registry.externalScripts) then
        table.sort(registry.externalScripts, function(a, b)
            local left = a.orderIndex or math.huge
            local right = b.orderIndex or math.huge

            if left == right then
                return compareExternalScriptNames(a, b)
            end

            return left < right
        end)
    end

    registry.refresh()
end

function registry.getScripts()
    return registry.allScripts
end

function registry.getByName(name)
    for _, script in ipairs(registry.allScripts) do
        if registry.getScriptKey(script) == name or script.name == name then
            return script
        end
    end
end

function registry.scriptsTool.useScript(scriptOrName, contextTable)
    local script = scriptOrName

    if type(script) == "string" then
        script = registry.getByName(script)
    end

    script = registry.normalizeScript(script)

    if type(script) ~= "table" then
        return
    end

    local context = contextTable or {}
    local tool = require("tools.scripts")

    if script.open then
        script.open(context)
        return
    end

    if script.fieldOrder and #script.fieldOrder > 0 then
        local scriptsPanel = require("ui.windows.scripts_panel")

        scriptsPanel.open(script, context, function(args)
            return tool.executeScript(script, args, context)
        end, {
            keepOpenOnRun = true
        })
    else
        tool.executeScript(script, {}, context)
    end
end

function registry.scriptsTool.reset(load)
    registry.resetExternalScripts()

    if load then
        registry.loadExternalScripts()
    end
end

registry.refresh()

return registry
