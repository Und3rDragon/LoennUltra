local utils = require("utils")
local languageRegistry = require("language_registry")
local configs = require("configs")

local formUtils = {}

-- Remove values that should never be available in form
local globallyFilteredKeys = {
    _type = true
}

local function getLanguageValue(entry)
    if type(entry) == "string" then
        return entry
    elseif type(entry) == "table" and entry._exists then
        return tostring(entry)
    end
end

local function getLanguageKey(key, language)
    return getLanguageValue(language and language[key])
end

function formUtils.getEnglishLanguage()
    local locale = languageRegistry.currentLanguageName or ""

    if configs.editor.showEnglishPropertyNames and locale ~= "en" and not locale:match("^en[-_]") then
        return languageRegistry.languages.en_gb or languageRegistry.languages.en
    end
end

-- Resolve the same resource in English without calling a locale-dependent handler twice.
local function getPropertyNameEntry(field, names, english)
    if not english then
        return getLanguageKey(field, names)
    end

    local entry = names and names[field]
    local path = type(entry) == "table" and rawget(entry, "_path")

    if path then
        return getLanguageValue(utils.getPath(english, path))
    end

    -- A plain handler string has no locale-independent path. A registered name map does.
    local namesPath = type(names) == "table" and rawget(names, "_path")

    if namesPath then
        return getLanguageKey(field, utils.getPath(english, namesPath))
    end
end

local function getPropertyName(field, names, fallbackNames, english)
    return getPropertyNameEntry(field, names, english)
        or getPropertyNameEntry(field, fallbackNames, english)
        or utils.humanizeVariableName(field)
end

function formUtils.setEnglishPropertyName(info, text, isFallback)
    info._englishPropertyName = text and {
        text = text,
        locale = languageRegistry.currentLanguageName,
        isFallback = isFallback
    } or nil
end

function formUtils.getPreparedEnglishPropertyName(info)
    local name = info and info._englishPropertyName

    if name and name.locale == languageRegistry.currentLanguageName and formUtils.getEnglishLanguage() then
        return name.text, name.isFallback
    end
end

local function getItemFieldOrder(handler, ...)
    local fieldOrder = utils.callIfFunction(handler and handler.fieldOrder, ...) or {}

    return utils.deepcopy(fieldOrder)
end

local function getItemFieldInformation(handler, ...)
    local fieldInformation = utils.callIfFunction(handler and handler.fieldInformation, ...) or {}

    return utils.deepcopy(fieldInformation)
end

local function getItemLanguage(handler, language, ...)
    if handler and handler.languageData then
        local itemLanguage, fallbackLanguage = handler.languageData(language, ...)

        return itemLanguage, fallbackLanguage or itemLanguage
    end

    return language, language
end

local function getItemIgnoredFields(handler, multiple, layer, item)
    local ignoredSet = {}

    if handler then
        local ignored = utils.callIfFunction(handler.ignoredFields, layer, item) or {}

        for _, name in ipairs(ignored) do
            ignoredSet[name] = true
        end

        if multiple then
            local ignoredMultiple = utils.callIfFunction(handler.ignoredFieldsMultiple, layer, item) or {}

            for _, name in ipairs(ignoredMultiple) do
                ignoredSet[name] = true
            end
        end
    end

    return ignoredSet
end

-- Prepare for entities/triggers/decals etc.
-- Sets up everything based on handler functions and options
function formUtils.prepareFormData(handler, data, options, handlerArguments)
    local language = languageRegistry.getLanguage()
    local dummyData = {}

    local tooltipPath = options.tooltipPath or {"attributes", "description"}
    local namePath = options.namePath or {"attributes", "name"}

    local addMissingToFieldOrder = options.addMissingToFieldOrder

    local fieldsAdded = {}
    local fieldInformation = getItemFieldInformation(handler, unpack(handlerArguments))
    local fieldOrderOriginal = getItemFieldOrder(handler, unpack(handlerArguments))
    local fieldIgnored = getItemIgnoredFields(handler, options.multiple, unpack(handlerArguments))

    local fieldLanguage, fallbackLanguage = getItemLanguage(handler, language, unpack(handlerArguments))
    local languageTooltips = utils.getPath(fieldLanguage, tooltipPath)
    local languageNames = utils.getPath(fieldLanguage, namePath)
    local fallbackTooltips = utils.getPath(fallbackLanguage, tooltipPath)
    local fallbackNames = utils.getPath(fallbackLanguage, namePath)

    local english = formUtils.getEnglishLanguage()

    local function setPropertyLabel(field, info, displayName)
        local entry = languageNames and languageNames[field]
        local path = type(entry) == "table" and rawget(entry, "_path")
        local languageFallback = languageRegistry.fallbackLanguage
        -- A name inherited from another locale should not hide a shared name in this locale.
        local inherited = path and languageFallback and language ~= languageFallback
            and utils.getPath(languageFallback, path) == entry

        info.displayName = displayName
        info._displayNameIsFallback = inherited or not getLanguageValue(entry)
        info.tooltipText = getLanguageKey(field, languageTooltips) or getLanguageKey(field, fallbackTooltips)

        if english then
            local specificEnglishName = getPropertyNameEntry(field, languageNames, english)
            local englishName = specificEnglishName or getPropertyName(field, languageNames, fallbackNames, english)

            formUtils.setEnglishPropertyName(info, englishName, not specificEnglishName)
        else
            formUtils.setEnglishPropertyName(info, nil)
        end
    end

    local fieldOrder = {}

    for _, field in ipairs(fieldOrderOriginal) do
        local fieldInfo = fieldInformation[field]
        local value = data[field]
        local filtered = globallyFilteredKeys[field] or fieldIgnored[field]

        if not filtered and (value ~= nil or fieldInfo) then
            local displayName = getPropertyName(field, languageNames, fallbackNames)
            if not fieldInformation[field] then
                fieldInformation[field] = {}
            end

            fieldsAdded[field] = true
            dummyData[field] = utils.deepcopy(value)
            setPropertyLabel(field, fieldInformation[field], displayName)

            table.insert(fieldOrder, field)
        end
    end

    -- Find all fields that aren't added yet and prepare them for alphabetical sorting
    -- Some fields should not be exposed automatically
    -- Any fields already added should not be added again
    local missingFields = {}

    for field, value in pairs(data) do
        if not globallyFilteredKeys[field] and not fieldIgnored[field] and not fieldsAdded[field] then
            local displayName = getPropertyName(field, languageNames, fallbackNames)

            fieldsAdded[field] = true

            table.insert(missingFields, {field, value, displayName})
        end
    end

    -- Add all fields that have options, but have not yet been added
    for field, info in pairs(fieldInformation) do
        if info.options and not globallyFilteredKeys[field] and not fieldIgnored[field] and not fieldsAdded[field] then
            local value = data[field]
            local displayName = getPropertyName(field, languageNames, fallbackNames)

            table.insert(missingFields, {field, value, displayName})
        end
    end

    if addMissingToFieldOrder then
        -- Sort by display name
        table.sort(missingFields, function(a, b)
            return a[3] < b[3]
        end)
    end

    -- Add all missing fields
    for _, missing in pairs(missingFields) do
        local field, value, displayName = unpack(missing)
        if addMissingToFieldOrder then
            table.insert(fieldOrder, field)
        end

        if not fieldInformation[field] then
            fieldInformation[field] = {}
        end

        dummyData[field] = utils.deepcopy(value)
        setPropertyLabel(field, fieldInformation[field], displayName)
    end

    return dummyData, fieldInformation, fieldOrder
end

return formUtils
