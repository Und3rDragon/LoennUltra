local roomReferences = {}

-- These handlers resolve this field against the current map.
local knownRoomFields = {
    ["ChroniaHelper/TeleportPositionTrigger"] = "targetRoom",
    ["ChroniaHelper/TeleportTargetTrigger"] = "targetRoom",
    ["MultiheartHelper/Elevator"] = "targetRoom",
    ["DJMapHelper/teleportTrigger"] = "room",
    ["XaphanHelper/TeleportTrigger"] = "room",
    ["XaphanHelper/TeleportStrawberry"] = "destinationRoom",
    ["FemtoHelper/GloriousPassage"] = "roomName",
    ["GrogsGarage/Ports/DeathRedirectController"] = "room",
    ["SantasGifts25/DeathRedirectController"] = "room",
    ["KoseiHelper/CreateSpawnPointTrigger"] = "room",
    ["KoseiHelper/CustomPlayerSeeker"] = "nextRoom",
    ["KoseiHelper/ReturnToRoomController"] = "roomName",
    ["ArphimigonHelper/WarpZone"] = "targetRoom",
    ["ArphimigonHelper/WarpZoneTrigger"] = "targetRoom",
    ["VivHelper/ITPT1Way"] = "RoomName",
    ["VivHelper/BasicInstantTeleportTrigger"] = "WarpRoom",
    ["VivHelper/MainInstantTeleportTrigger"] = "WarpRoom",
    ["VivHelper/CustomInstantTeleportTrigger"] = "WarpRoom",
    ["SJ2021/BasicInstantTeleportTrigger"] = "WarpRoom",
    ["SJ2021/MainInstantTeleportTrigger"] = "WarpRoom",
    ["SJ2021/CustomInstantTeleportTrigger"] = "WarpRoom"
}

-- Each of these installed field providers enumerates loadedState.map.rooms.
local currentMapPickers = {
    ["VivHelper.room_names"] = true,
    ["LuckyHelper.room_names"] = true,
    ["MaxAlHelper.room_names"] = true,
    ["DoonvHelper.room_name_or_empty"] = true
}

local knownRoomLists = {
    ["XaphanHelper/AddRoomInGameMapTrigger"] = "rooms"
}

local knownRoomFilters = {
    ["FrostHelper/GlobalEntityMarker"] = "rooms"
}

local knownRoomFiltersWithExclusions = {
    ["Bitsbolts/GlobalRoomLoaderController"] = "rooms"
}

-- ContortHelper registers both classes under these exact aliases. The dream
-- variant inherits the same destination fields from TeleportationTrigger.
local contortRoomFields = {}
for _, variant in ipairs({"TeleportationTrigger", "DreamTeleportationTrigger"}) do
    for _, suffix in ipairs({"", "Level1", "Level2", "Level3", "Level4", "Level5", "Minimal", "Simple", "Detailed"}) do
        contortRoomFields["ContortHelper/" .. variant .. suffix] = true
    end
end

local function isKnownRoomField(itemName, key)
    return key == knownRoomFields[itemName]
        or (contortRoomFields[itemName] and (key == "roomName" or key == "roomNameForGolden"))
end

local function isVivTeleportTargetId(itemName, key)
    return key == "TargetID" and (itemName == "VivHelper/ITPT1Way" or itemName == "VivHelper/TeleportTarget")
end

local function referenceKind(field, fieldTypes)
    if type(field) ~= "table" then
        return nil
    end

    local fieldType = field.fieldType
    local provider = fieldTypes and fieldTypes[fieldType]
    if field.roomReference ~= nil then
        return field.roomReference
    elseif provider and provider.roomReference ~= nil then
        return provider.roomReference
    elseif currentMapPickers[fieldType] then
        return "currentMap"
    end
end

local function gameRoomName(name)
    return name:match("^lvl_(.*)") or name
end

local function makeNames(map, renamedRoom, oldName, newName)
    local names = {
        old = oldName, new = newName,
        oldGame = gameRoomName(oldName), newGame = gameRoomName(newName)
    }
    for _, room in ipairs(map.rooms) do
        local gameName = gameRoomName(room.name)
        if room ~= renamedRoom and (gameName == names.oldGame or gameName == names.newGame) then
            names.ambiguous = true
            break
        end
    end
    return names
end

local function replacement(value, names, canonical)
    if not names.ambiguous and value ~= "" then
        if value == names.oldGame and (canonical or value ~= names.old) then
            return names.newGame
        elseif value == names.old then
            return canonical and names.newGame or names.new
        end
    end
end

function roomReferences.findRoom(map, name)
    for _, room in ipairs(map.rooms) do
        if room.name == name then
            return room
        end
    end
end

local function matchesFilter(term, name)
    if not term:find("*", 1, true) then
        return term == name
    end

    local pattern = term:gsub("([^%w*])", "%%%1"):gsub("%*", ".*")
    return name:match("^" .. pattern .. "$") ~= nil
end

local function rewriteFilter(value, names, allowExclusions, preserveStyleMatch)
    local oldMatch, newMatch, oldExcluded, newExcluded = false, false, false, false
    local ambiguousMatch = false
    local safeName = not names.newGame:find("[,*]") and (not allowExclusions or names.newGame:sub(1, 1) ~= "!")
    local updated = value:gsub("[^,]+", function(term)
        local excluded = allowExclusions and term:sub(1, 1) == "!"
        if excluded then
            term = term:sub(2)
            oldExcluded = oldExcluded or matchesFilter(term, names.oldGame)
        else
            oldMatch = oldMatch or matchesFilter(term, names.oldGame)
        end
        ambiguousMatch = ambiguousMatch or term == names.old or term == names.oldGame

        if safeName and not term:find("*", 1, true) then
            term = replacement(term, names, true) or term
        end

        if excluded then
            newExcluded = newExcluded or matchesFilter(term, names.newGame)
            return "!" .. term
        end
        newMatch = newMatch or matchesFilter(term, names.newGame)
        return term
    end)

    if preserveStyleMatch and not names.ambiguous and safeName and names.newGame ~= "" and oldMatch and not newMatch then
        updated = updated .. (updated:sub(-1) == "," and "" or ",") .. names.newGame
        newMatch = true
    end

    local membershipChanged = (oldMatch and not oldExcluded) ~= (newMatch and not newExcluded)
    return updated, membershipChanged or (names.ambiguous or not safeName) and ambiguousMatch
end

local function maybeReference(value, names)
    if type(value) ~= "string" then
        return false
    end
    if value == names.old or value == names.oldGame then
        return true
    end

    for part in value:gmatch("[^,]+") do
        local text = part:match("^%s*(.-)%s*$")
        if text:sub(1, 1) == "!" then
            text = text:sub(2)
        end
        if text == names.old or text == names.oldGame or text == "lvl_" .. names.oldGame then
            return true
        end
    end

    return false
end

local function resolveField(item, key, value, info, fieldTypes, names)
    local kind = referenceKind(info and info[key], fieldTypes)
    if kind == false or isVivTeleportTargetId(item._name, key) then
        return nil, true
    end
    if kind == nil and key == knownRoomLists[item._name] then
        kind = "currentMapList"
    elseif kind == nil and key == knownRoomFilters[item._name] then
        kind = "currentMapFilter"
    elseif kind == nil and key == knownRoomFiltersWithExclusions[item._name] then
        kind = "currentMapFilterWithExclusions"
    end
    if kind == "currentMapFilter" or kind == "currentMapFilterWithExclusions" then
        local updated, uncertain = rewriteFilter(value, names, kind == "currentMapFilterWithExclusions")
        return updated, nil, uncertain
    end
    if kind == "currentMapList" and not names.new:find(",") then
        local updated = value:gsub("[^,]+", function(part)
            return replacement(part, names, true) or part
        end)
        if updated ~= value then
            return updated
        end
    end
    if kind == "currentMap" then
        return replacement(value, names, true)
    elseif kind == nil and isKnownRoomField(item._name, key) then
        return replacement(value, names, false)
    end
end

local function hasWildcard(value)
    return type(value) == "string" and value:find("*", 1, true)
end

local function scanStyles(map, side, names, changes, warnings, schema)
    local path = {}

    local function visit(styles)
        for index, style in ipairs(styles or {}) do
            path[#path + 1] = index
            local location = side .. "/" .. table.concat(path, "/")

            for _, key in ipairs({"only", "exclude"}) do
                local value = style[key]
                if type(value) == "string" then
                    local updated, uncertain = rewriteFilter(value, names, false, true)
                    if updated ~= value then
                        changes[#changes + 1] = {
                            side = side, path = {unpack(path)}, key = key,
                            before = value, after = updated
                        }
                    end
                    if uncertain then
                        warnings[#warnings + 1] = location .. "." .. key .. " = " .. value
                    end
                end
            end
            local info
            for key, value in pairs(style) do
                local possible = maybeReference(value, names)
                if type(key) == "string" and key:sub(1, 1) ~= "_" and key ~= "only" and key ~= "exclude"
                    and (possible or hasWildcard(value)) then
                    if info == nil then
                        info = schema.fieldInformation and schema.fieldInformation("style", style) or {}
                    end
                    local updated, ignored, uncertain = resolveField(style, key, value, info, schema.fieldTypes, names)
                    if updated and updated ~= value then
                        changes[#changes + 1] = {
                            side = side, path = {unpack(path)}, key = key, before = value, after = updated
                        }
                    end
                    if uncertain or possible and not updated and not ignored then
                        warnings[#warnings + 1] = location .. "." .. key .. " = " .. value
                    end
                end
            end

            visit(style.children)
            path[#path] = nil
        end
    end

    visit(map[side])
end

function roomReferences.collect(map, renamedRoom, oldName, newName, schema, scope)
    local changes, localChanges, warnings = {}, {}, {}
    if oldName == newName or scope == "off" then
        return changes, localChanges, warnings
    end

    schema = schema or {}
    local names = makeNames(map, renamedRoom, oldName, newName)
    if scope ~= "objects" then
        scanStyles(map, "stylesFg", names, changes, warnings, schema)
        scanStyles(map, "stylesBg", names, changes, warnings, schema)
    end

    if scope == "styles" then
        table.sort(warnings)
        return changes, localChanges, warnings
    end

    local side = schema.side
    local mode = side and side.map == map and side.meta and side.meta.mode
    if scope ~= "objects" and mode and maybeReference(mode.StartLevel, names) then
        local updated = replacement(mode.StartLevel, names, true)
        if updated and updated ~= mode.StartLevel then
            changes[#changes + 1] = {startLevel = true, before = mode.StartLevel, after = updated}
        elseif not updated then
            warnings[#warnings + 1] = "mode.StartLevel = " .. mode.StartLevel
        end
    end

    for _, room in ipairs(map.rooms) do
        for _, layer in ipairs({"entities", "triggers"}) do
            for index, item in ipairs(room[layer] or {}) do
                local info
                for key, value in pairs(item) do
                    local possible = maybeReference(value, names)
                    if type(key) == "string" and key:sub(1, 1) ~= "_" and (possible or hasWildcard(value)) then
                        if info == nil then
                            info = schema.fieldInformation and schema.fieldInformation(layer, item) or {}
                        end
                        local updated, ignored, uncertain = resolveField(item, key, value, info, schema.fieldTypes, names)
                        if updated and updated ~= value then
                            local list = room == renamedRoom and localChanges or changes
                            list[#list + 1] = {
                                room = room.name, layer = layer, index = index, key = key,
                                before = value, after = updated
                            }
                        end
                        if uncertain or possible and not updated and not ignored then
                            local name = item._name or layer
                            warnings[#warnings + 1] = string.format(
                                "%s / %s #%s / %s = %s", room.name, name, tostring(item._id or item.id or index), key, value)
                        end
                    end
                end
            end
        end
    end

    table.sort(warnings)
    return changes, localChanges, warnings
end

function roomReferences.apply(map, changes, direction, side)
    local roomsByName, affectedRooms = {}, {}
    local stylesChanged = false

    for _, room in ipairs(map.rooms) do
        roomsByName[room.name] = room
    end

    for _, change in ipairs(changes) do
        if change.startLevel then
            local mode = side and side.meta and side.meta.mode
            local previous = direction == "before" and change.after or change.before
            if mode and mode.StartLevel == previous then
                mode.StartLevel = change[direction]
            end
        elseif change.side then
            local styles = map[change.side]
            local style
            for _, index in ipairs(change.path) do
                style = styles[index]
                styles = style.children
            end
            style[change.key] = change[direction]
            stylesChanged = true
        else
            local room = roomsByName[change.room]
            room[change.layer][change.index][change.key] = change[direction]
            affectedRooms[room] = true
        end
    end

    return affectedRooms, stylesChanged
end

return roomReferences
