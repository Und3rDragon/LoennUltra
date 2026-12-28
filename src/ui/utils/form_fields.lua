local configs = require("configs")

local languageRegistry = require("language_registry")
local formUtils = require("ui.utils.forms")
local uiElements = require("ui.elements")

local formFieldsUtils = {}

function formFieldsUtils.translateFieldLanguage(fieldName, key, language)
    if type(fieldName) ~= "string" then
        return nil
    end

    language = language or languageRegistry.getLanguage()

    for _, group in ipairs({"entities", "triggers"}) do
        local root = language and language[group]
        local default = root and root.default
        local attributes = default and default.attributes
        local map = attributes and attributes[key]

        if map then
            local entry = map[fieldName]

            if entry and entry._exists then
                return tostring(entry)
            end
        end
    end
end

function formFieldsUtils.getLabel(name, options)
    local function caption(language, displayName, isFallback)
        if displayName and not isFallback then
            return displayName
        end

        local translated = not options.skipEntityTranslation and formFieldsUtils.translateFieldLanguage(name, "name", language)

        return translated or displayName or name
    end

    local label = uiElements.label(caption(languageRegistry.getLanguage(), options.displayName, options._displayNameIsFallback))
    local englishName, englishNameIsFallback = formUtils.getPreparedEnglishPropertyName(options)

    if englishName then
        label._englishCaption = caption(formUtils.getEnglishLanguage(), englishName, englishNameIsFallback)
    end

    return label
end

function formFieldsUtils.getMinMaxWidth(options)
    local uiScale = configs.ui.theme.uiScale or 1
    local minWidth = (options.minWidth or options.width or 160) * uiScale
    local maxWidth = (options.maxWidth or options.width or 160) * uiScale

    return minWidth, maxWidth
end

return formFieldsUtils
