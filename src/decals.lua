local atlases = require("atlases")
local drawableSprite = require("structs.drawable_sprite")
local utils = require("utils")
local mods = require("mods")
local modificationWarner = require("modification_warner")
local subLayers = require("sub_layers")

local languageRegistry = require("language_registry")

local decals = {}

local filenamesCache = {}
local filenamesNoAnimationsCache = {}

local decalsPrefix = "decals/"
local gameplayPath = "Graphics/Atlases/Gameplay"
local decalsPath = "Graphics/Atlases/Gameplay/decals"

local missingTextureName = mods.internalModContent .. "/missing_image"

-- A frame should only be kept if it has no trailing number
-- Or if the trailing number is 0, 00, 000, ... etc
-- Using manual byte checks for performance reasons
local function keepFrame(name, removeAnimationFrames)
    if removeAnimationFrames then
        for i = #name, 1, -1 do
            local byte = name:byte(i, i)
            local isNumber = byte >= 48 and byte <= 57

            if isNumber then
                local isZero = byte == 48

                if not isZero then
                    return false
                end

            else
                return true
            end
        end
    end

    return true
end

function decals.getDecalNamesFromMod(modFolder, removeAnimationFrames, yield, names, associatedMods, added)
    names = names or {}
    associatedMods = associatedMods or {}

    local modInfo = mods.loadedMods[modFolder]
    local canCache = modInfo.zipFile and mods.canCacheFiletype(modFolder, "png")
    local cachableNames = {}
    local cacheTarget = removeAnimationFrames and filenamesCache or filenamesNoAnimationsCache

    local filenames = mods.findModFolderFiletype(modFolder, {}, decalsPath, "png")
    local decalPathLength = #decalsPath

    local modSpecificPath = string.format(mods.specificModContent, modFolder)
    local modMetadata = mods.getModMetadataFromPath(modSpecificPath)
    local modAssociatedMods = false

    if modMetadata then
        modAssociatedMods = mods.getModNamesFromMetadata(modMetadata)
    end

    if canCache and cacheTarget[modFolder] then
        local cachedNames = cacheTarget[modFolder]

        for _, name in ipairs(cachedNames) do
            if not added[name] then
                added[name] = true

                table.insert(names, name)
                table.insert(associatedMods, modAssociatedMods)
            end
        end

        return names, associatedMods
    end

    if yield then
        coroutine.yield()
    end

    for i, name in ipairs(filenames) do
        if not added[name] then
            local nameNoExt = utils.splitExtension(name)
            local shouldKeepFrame = keepFrame(nameNoExt, removeAnimationFrames)

            if shouldKeepFrame then
                -- Remove mod specific path, keep decals/ prefix
                local firstSlashIndex = utils.findCharacter(nameNoExt, "/")
                local resourceName = nameNoExt:sub(firstSlashIndex + decalPathLength - 5)

                if not added[resourceName] then
                    added[resourceName] = true

                    table.insert(names, resourceName)
                    table.insert(associatedMods, modAssociatedMods)

                    if canCache then
                        table.insert(cachableNames, resourceName)
                    end
                end
            end

            if yield and i % 100 == 0 then
                coroutine.yield()
            end
        end
    end

    if canCache then
        cacheTarget[modFolder] = cachableNames
    end

    return names, associatedMods
end

function decals.getDecalNames(specificMods, removeAnimationFrames, yield)
    removeAnimationFrames = removeAnimationFrames ~= false
    yield = yield ~= false

    local names = {}
    local associatedMods = {}
    local added = {}

    local specificModsLookup = {}

    if specificMods then
        specificModsLookup = table.flip(specificMods)
    end

    -- Any internal sprites, these are from vanilla
    for name, sprite in pairs(atlases.gameplay) do
        if type(sprite) == "table" and sprite.internalFile then
            if utils.startsWith(name, decalsPrefix) and keepFrame(name, removeAnimationFrames) then
                added[name] = true
                added[sprite.meta.filename] = true

                table.insert(names, name)

                -- "internalFile" is not a reliable "this is vanilla" marker: sprites parsed
                -- from a .data atlas always have it set, and a mod sprite can end up in that
                -- batch too. The atlas sprite itself knows which mods it belongs to, so prefer
                -- that over assuming vanilla; otherwise the mod association is lost and the
                -- decal shows up as a vanilla one.
                -- Must not insert nil here: names and associatedMods are parallel arrays, and a
                -- nil would shift every following entry onto the wrong mod.
                table.insert(associatedMods, sprite.associatedMods or false)
            end
        end
    end

    -- Figure out which mod folders we should load
    for modFolder, metadata in pairs(mods.modMetadata) do
        local modNames = mods.getModNamesFromMetadata(metadata)
        local useModResources = not specificMods

        if not useModResources and modNames then
            for _, modName in ipairs(modNames) do
                if specificModsLookup[modName] then
                    useModResources = true

                    break
                end
            end
        end

        if useModResources then
            decals.getDecalNamesFromMod(modFolder, removeAnimationFrames, yield, names, associatedMods, added)
        end
    end

    return names, associatedMods
end

function decals.getDrawable(texture, handler, room, decal, viewport)
    local meta = atlases.gameplay[texture]

    local scaleX = decal.scaleX or 1
    local scaleY = decal.scaleY or 1

    local rotation = math.rad(decal.rotation or 0)
    local depth = decal.depth

    if meta then
        local drawable = drawableSprite.fromTexture(texture, decal)

        drawable.rotation = rotation
        drawable:setScale(scaleX, scaleY)
        drawable:setJustification(0.5, 0.5)

        return drawable, depth
    end

    -- Texture not found, use fallback missing png
    local drawable = drawableSprite.fromTexture(missingTextureName, {x = decal.x, y = decal.y})

    drawable:setJustification(0.5, 0.5)

    return drawable, depth
end

function decals.getTransformDrawable(room, decal)
    if type(decal.texture) == "string" and atlases.gameplay[decal.texture] then
        return decals.getDrawable(decal.texture, nil, room, decal)
    end
end

function decals.getSelection(room, decal)
    local drawable = decals.getDrawable(decal.texture, nil, room, decal, nil)

    if drawable then
        return drawable:getRectangle()

    else
        return utils.rectangle(decal.x - 2, decal.y - 2, 5, 5)
    end
end

local function updateSelection(selection, room, decal, layer)
    local newSelectionRectangle = decals.getSelection(room, decal)

    selection.x = newSelectionRectangle.x
    selection.y = newSelectionRectangle.y

    selection.width = newSelectionRectangle.width
    selection.height = newSelectionRectangle.height

    selection.layer = layer or selection.layer
end

function decals.moveSelection(room, layer, selection, x, y)
    local decal = selection.item

    decal.x += x
    decal.y += y

    selection.x += x
    selection.y += y

    return true
end

function decals.canResize(room, layer, decal)
    local sprite = atlases.gameplay[decal.texture]

    if not sprite then
        return false, false
    end

    return true, true
end

-- Continuous scale change used by mouse drag, anchored at the opposite edge
local function dragResizeSelection(room, layer, selection, offsetX, offsetY, directionX, directionY)
    local decal = selection.item
    local sprite = atlases.gameplay[decal.texture]
    local textureWidth = sprite and sprite.width
    local textureHeight = sprite and sprite.height

    if not textureWidth or textureWidth <= 0 or textureHeight <= 0 then
        return false
    end

    local rotation = ((decal.rotation or 0) % 360 + 360) % 360
    local swappedAxes = math.abs(rotation - 90) < 0.001 or math.abs(rotation - 270) < 0.001

    local oldScaleX = decal.scaleX or 1
    local oldScaleY = decal.scaleY or 1
    local signX = oldScaleX < 0 and -1 or 1
    local signY = oldScaleY < 0 and -1 or 1
    local absX = math.abs(oldScaleX)
    local absY = math.abs(oldScaleY)
    local madeChanges = false

    local function applyScale(offset, direction, absScale, sign, textureSize, scaleAxis, moveAxis)
        if offset == 0 or absScale <= 0 then
            return false
        end

        local newAbsScale = absScale + offset / textureSize

        if newAbsScale < 0.01 or newAbsScale > 16 then
            return false
        end

        decal["scale" .. scaleAxis] = newAbsScale * sign

        if moveAxis == "X" then
            decal.x += offset * 0.5 * direction
        else
            decal.y += offset * 0.5 * direction
        end

        return true
    end

    if swappedAxes then
        madeChanges = applyScale(offsetX, directionX, absY, signY, textureHeight, "Y", "X") or madeChanges
        madeChanges = applyScale(offsetY, directionY, absX, signX, textureWidth, "X", "Y") or madeChanges

    else
        madeChanges = applyScale(offsetX, directionX, absX, signX, textureWidth, "X", "X") or madeChanges
        madeChanges = applyScale(offsetY, directionY, absY, signY, textureHeight, "Y", "Y") or madeChanges
    end

    if madeChanges then
        updateSelection(selection, room, decal, layer)
    end

    return madeChanges
end

function decals.resizeSelection(room, layer, selection, offsetX, offsetY, directionX, directionY, mode)
    local decal = selection.item

    if mode == "drag" then
        return dragResizeSelection(room, layer, selection, offsetX, offsetY, directionX, directionY)
    end

    local absX = math.abs(decal.scaleX)
    local absY = math.abs(decal.scaleY)

    local signX = utils.sign(decal.scaleX)
    local signY = utils.sign(decal.scaleY)

    if offsetX < 0 then
        decal.scaleX = math.max(absX / 2, 1.0) * signX

    elseif offsetX > 0 then
        decal.scaleX = math.min(absX * 2, 2^4) * signX
    end

    if offsetY < 0 then
        decal.scaleY = math.max(absY / 2, 1.0) * signY

    elseif offsetY > 0 then
        decal.scaleY = math.min(absY * 2, 2^4) * signY
    end

    if offsetX ~= 0 or offsetY ~= 0 then
        updateSelection(selection, room, decal, layer)
    end

    return offsetX ~= 0 or offsetY ~= 0
end

function decals.flipSelection(room, layer, selection, horizontal, vertical)
    local decal = selection.item

    if horizontal then
        decal.scaleX *= -1
    end

    if vertical then
        decal.scaleY *= -1
    end

    if horizontal or vertical then
        updateSelection(selection, room, decal, layer)
    end

    return horizontal or vertical
end

function decals.areaFlipSelection(room, layer, selection, horizontal, vertical, area)
    local decal = selection.item

    if horizontal then
        decal.scaleX *= -1
        decal.x = 2 * area.x + area.width - decal.x
    end

    if vertical then
        decal.scaleY *= -1
        decal.y = 2 * area.y + area.height - decal.y
    end

    if horizontal or vertical then
        updateSelection(selection, room, decal, layer)
    end

    return horizontal or vertical
end

function decals.rotateSelection(room, layer, selection, direction)
    local decal = selection.item

    if direction ~= 0 then
        decal.rotation = ((decal.rotation or 0) + direction * 90) % 360

        updateSelection(selection, room, decal, layer)
    end

    return direction ~= 0
end

function decals.deleteSelection(room, layer, selection)
    local targets = decals.getRoomItems(room, layer)
    local target = selection.item

    for i, decal in ipairs(targets) do
        if decal == target then
            table.remove(targets, i)

            return true
        end
    end

    return false
end

function decals.getPlacements(layer, specificMods)
    local placements = {}
    local language = languageRegistry.getLanguage()
    local names, fromMods = decals.getDecalNames(specificMods)

    for i, name in ipairs(names) do
        local nameNoDecalsPrefix = name:sub(8)
        local displayName = nameNoDecalsPrefix
        local associatedMods = fromMods[i]
        local modsString = mods.formatAssociatedMods(language, associatedMods)
        local displayNameNoMods = displayName

        if modsString then
            displayName = string.format("%s %s", displayName, modsString)
        end

        local itemTemplate = {
            texture = name,

            x = 0,
            y = 0,

            scaleX = 1,
            scaleY = 1,

            rotation = 0,
            color = "ffffff"
        }

        placements[i] = {
            name = name,
            displayName = displayName,
            displayNameNoMods = displayNameNoMods,
            layer = layer,
            placementType = "point",
            itemTemplate = itemTemplate,
            associatedMods = associatedMods
        }
    end

    return placements
end

function decals.cloneItem(room, layer, item)
    local texture = item.texture
    local textureNoDecalPrefix = texture:sub(8)

    local placement = {
        name = texture,
        displayName = textureNoDecalPrefix,
        layer = layer,
        placementType = "point",
        itemTemplate = utils.deepcopy(item)
    }

    return placement
end

function decals.placeItem(room, layer, item)
    local items = decals.getRoomItems(room, layer)

    table.insert(items, item)

    return true
end

-- Returns all decals of room
function decals.getRoomItems(room, layer)
    return layer == "decalsFg" and room.decalsFg or room.decalsBg
end

local function selectionRenderFilterPredicate(room, layer, subLayer,  decal)
    local decalSubLayer = decal._editorLayer or 0

    if subLayer and subLayer ~= -1 then
        if subLayer ~= decalSubLayer then
            return false
        end
    end

    -- Render check
    if not subLayer then
        return subLayers.getShouldLayerRender(layer, decalSubLayer)
    end

    return true
end

function decals.selectionFilterPredicate(room, layer, subLayer, decal)
    return selectionRenderFilterPredicate(room, layer, subLayer, decal)
end

function decals.renderFilterPredicate(room, decal, fg)
    return selectionRenderFilterPredicate(room, fg and "decalsFg" or "decalsBg", nil, decal)
end

function decals.ignoredFields(layer, decal)
    return {"_editorLayer"}
end

function decals.ignoredFieldsMultiple(layer, decal)
    return {"x", "y"}
end

function decals.fieldOrder(layer, decal)
    return {"x", "y", "scaleX", "scaleY", "texture", "depth", "rotation", "color", "parallax"}
end

function decals.fieldInformation(layer, decal)
    return {
        color = {
            fieldType = "color",
            useAlpha = true,
        },
        texture = {
            fieldType = "decalTexture"
        },
        depth = {
            fieldType = "integer",
            allowEmpty = true
        },
        parallax = {
            fieldType = "number",
            allowEmpty = true
        }
    }
end

function decals.selectionsSimilar(selectionA, selectionB, strict)
    local decalA = selectionA.item
    local decalB = selectionB.item
    local sameDecalTexture = decalA.texture == decalB.texture

    if strict and sameDecalTexture then
        return decalA.scaleX == decalB.scaleX and
            decalA.scaleY == decalB.scaleY and
            decalA.rotation == decalB.rotation and
            decalA.color == decalB.color
    end

    return sameDecalTexture
end

function decals.languageData(language, layer, decal)
    return language.decals
end

function decals.associatedMods(decal, layer)
    -- Make sure we don't load the image from disk!
    local texture = decal.texture
    local sprite = rawget(atlases.gameplay, texture)

    -- Sprites that are loaded already have the associated mods data
    if sprite then
        -- Skip internal files, they don't belong to a mod
        if sprite.internalFile then
            return
        end

        return sprite.associatedMods

    else
        local fullFilename = string.format("%s/%s/%s.png", mods.commonModContent, gameplayPath, texture)
        local modMetadata = mods.getModMetadataFromPath(fullFilename)

        if modMetadata then
            return mods.getModNamesFromMetadata(modMetadata)
        end
    end
end

modificationWarner.addModificationWarner(decals)

return decals