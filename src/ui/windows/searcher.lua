local ui = require("ui")
local uiElements = require("ui.elements")
local uiUtils = require("ui.utils")
local form = require("ui.forms.form")
local state = require("loaded_state")
local viewportHandler = require("viewport_handler")
local widgetUtils = require("ui.widgets.utils")
local notifications = require("ui.notification")
local windowPersister = require("ui.window_position_persister")
local toolHandler = require("tools")
local selectionUtils = require("selections")
local tiles = require("tiles")
local uiRoot = require("ui.ui_root")
local languageRegistry = require("language_registry")

local searcher = {}

searcher.lastJumpedRoom = nil
searcher.results = {}
searcher.index = 0

searcher.lastQuery = nil
searcher.lastKind = nil
searcher.lastScope = nil

local WINDOW_NAME = "loenn_searcher_window"
local PAGE_SIZE = 200
local RESULTS_VIEW_HEIGHT = 400
local RESULTS_MIN_WIDTH = 720

local KIND_ALIASES = {
    room = "target room",
    targetroom = "target room",
    ["target room"] = "target room",
}

local KIND_OPTIONS = {
    "any", "entity", "trigger", "id", "flag", "room",
    "decal", "dialog", "lua", "sound", "sprite",
}

local KIND_LABEL_KEYS = {
    any = "kind_any",
    entity = "kind_entity",
    trigger = "kind_trigger",
    id = "kind_id",
    flag = "kind_flag",
    room = "kind_room",
    ["target room"] = "kind_room",
    decal = "kind_decal",
    dialog = "kind_dialog",
    lua = "kind_lua",
    sound = "kind_sound",
    sprite = "kind_sprite",
}

local RESULT_TYPE_LABEL_KEYS = {
    entity = "result_type_entity",
    trigger = "result_type_trigger",
}

local searchWindowGroup = uiElements.group({})
local window = nil

local function getText(key)
    return tostring(languageRegistry.getLanguage().ui.searcher[key])
end

local function getKindLabel(kind)
    local key = KIND_LABEL_KEYS[kind]
    if key then
        return getText(key)
    end
    return tostring(kind)
end

local function getResultTypeLabel(result)
    local key
    if result.type == "decal" then
        key = result.layer == "decalsBg" and "result_type_decal_bg" or "result_type_decal_fg"
    else
        key = RESULT_TYPE_LABEL_KEYS[result.type]
    end
    if key then
        return getText(key)
    end
    return tostring(result.type)
end

local function normalizeKind(raw)
    local kind = (raw or "any"):lower():gsub("^%s+", ""):gsub("%s+$", "")
    kind = KIND_ALIASES[kind] or kind

    if KIND_LABEL_KEYS[kind] then
        return kind
    end

    for _, value in ipairs(KIND_OPTIONS) do
        local label = getText(KIND_LABEL_KEYS[value]):lower()
        if kind == label then
            return KIND_ALIASES[value] or value
        end
    end

    return kind
end

local function textAttrs(item)
    local out = {}
    for k, v in pairs(item) do
        if type(v) == "string" and v ~= ""
            and k ~= "_name" and k ~= "_type" and k ~= "_id" then
            out[#out + 1] = { key = k, value = v }
        end
    end
    return out
end

local function isFlagKey(key)
    return key:lower():find("flag", 1, true) ~= nil
end

local function isRoomKey(key)
    local low = key:lower()
    return low == "roomname" or low == "room" or low == "map" or low == "target"
end

local function isDialogKey(key)
    return key:lower():find("dialog", 1, true) ~= nil
end

local function isLuaCutsceneItem(item)
    local name = (item._name or ""):lower()
    if name:find("luacutscenes/", 1, true) then
        return true
    end
    if name:find("luatalker", 1, true) or name:find("luacutscene", 1, true) then
        return true
    end
    return false
end

local function matchLuaCutscene(item, query)
    if not isLuaCutsceneItem(item) then
        return {}
    end
    local q = query:lower()
    local hits = {}
    local fn = item.filename
    if type(fn) == "string" and fn ~= "" and fn:lower():find(q, 1, true) then
        hits[#hits + 1] = "filename"
    end
    return hits
end

local function isSoundKey(key)
    local low = key:lower()
    return low:find("sound", 1, true) ~= nil
        or low:find("music", 1, true) ~= nil
        or low:find("audio", 1, true) ~= nil
        or low:find("sfx", 1, true) ~= nil
end

local function isSpriteKey(key)
    local low = key:lower()
    if low:find("sprite", 1, true) then
        return true
    end
    if low:find("texture", 1, true) then
        return true
    end
    return false
end

local function matchByKeyPred(item, query, pred)
    local q = query:lower()
    local hits = {}
    for _, kv in ipairs(textAttrs(item)) do
        if pred(kv.key) and kv.value:lower():find(q, 1, true) then
            hits[#hits + 1] = kv.key
        end
    end
    return hits
end

local function matchName(name, query)
    local q = query:lower()
    if q:sub(1, 1) == "@" then
        local modQuery = q:sub(2)
        local slash = name:find("/", 1, true)
        local prefix = slash and name:sub(1, slash - 1) or name
        return prefix:lower():find(modQuery, 1, true) ~= nil
    end
    return name:find(q, 1, true) ~= nil
end

local function matchItem(item, query, kind, isEntity)
    local q = query:lower()
    local name = (item._name or ""):lower()
    local hits = {}

    if kind == "id" then
        if item._id and tostring(item._id) == q then
            hits[#hits + 1] = "id"
        end
        return hits
    end

    if kind == "entity" then
        if isEntity and matchName(name, q) then
            hits[#hits + 1] = "name"
        end
        return hits
    end

    if kind == "trigger" then
        if not isEntity and matchName(name, q) then
            hits[#hits + 1] = "name"
        end
        return hits
    end

    if kind == "flag" then
        return matchByKeyPred(item, q, isFlagKey)
    end

    if kind == "target room" then
        return matchByKeyPred(item, q, isRoomKey)
    end

    if kind == "dialog" then
        return matchByKeyPred(item, q, isDialogKey)
    end
    if kind == "lua" then
        return matchLuaCutscene(item, q)
    end
    if kind == "sound" then
        return matchByKeyPred(item, q, isSoundKey)
    end
    if kind == "sprite" then
        return matchByKeyPred(item, q, isSpriteKey)
    end

    if matchName(name, q) then
        hits[#hits + 1] = "name"
    end
    if item._id and tostring(item._id):find(q, 1, true) then
        hits[#hits + 1] = "id"
    end
    for _, kv in ipairs(textAttrs(item)) do
        local key, val = kv.key, kv.value:lower()
        if isFlagKey(key) and val:find(q, 1, true) then
            hits[#hits + 1] = key
        elseif isRoomKey(key) and val:find(q, 1, true) then
            hits[#hits + 1] = key
        elseif isDialogKey(key) and val:find(q, 1, true) then
            hits[#hits + 1] = key
        end
    end
    for _, h in ipairs(matchLuaCutscene(item, q)) do
        hits[#hits + 1] = h
    end
    return hits
end

local function matchDecal(decal, query)
    local q = query:lower()
    local tex = (decal.texture or ""):lower()
    if tex == "" then
        return {}
    end
    if tex:find(q, 1, true) then
        return { "texture" }
    end
    if q:sub(-4) == ".png" then
        local q2 = q:sub(1, -5)
        if tex:find(q2, 1, true) then
            return { "texture" }
        end
    end
    return {}
end

local function itemDisplayName(result)
    if result.type == "decal" then
        local tex = result.item.texture or "?"
        if tex:sub(1, 7) == "decals/" then
            return tex:sub(8)
        end
        return tex
    end
    return result.item._name or "?"
end

function searcher.getRooms(scope)
    if not state.map then
        return {}
    end
    if scope == "current" then
        local room = state.getSelectedRoom() or searcher.lastJumpedRoom
        return room and { room } or state.map.rooms
    end
    return state.map.rooms
end

function searcher.search(query, scope, kind)
    local results = {}
    local q = (query or ""):lower()
    if q == "" or not state.map then
        return results
    end

    for _, room in ipairs(searcher.getRooms(scope)) do
        if kind == "decal" then
            local decalLayers = {
                { name = "decalsFg", label = "decalFg" },
                { name = "decalsBg", label = "decalBg" },
            }
            for _, layer in ipairs(decalLayers) do
                for _, item in ipairs(room[layer.name] or {}) do
                    local hits = matchDecal(item, q)
                    if #hits > 0 then
                        results[#results + 1] = {
                            roomName = room.name,
                            room = room,
                            item = item,
                            type = "decal",
                            layer = layer.name,
                            id = nil,
                            hits = hits,
                        }
                    end
                end
            end
        else
            local layers = {
                { name = "entities", isEntity = true },
                { name = "triggers", isEntity = false },
            }
            for _, layer in ipairs(layers) do
                for _, item in ipairs(room[layer.name] or {}) do
                    local hits = matchItem(item, q, kind, layer.isEntity)
                    if #hits > 0 then
                        results[#results + 1] = {
                            roomName = room.name,
                            room = room,
                            item = item,
                            type = layer.isEntity and "entity" or "trigger",
                            layer = layer.name,
                            id = item._id,
                            hits = hits,
                        }
                    end
                end
            end
        end
    end

    table.sort(results, function(a, b)
        local an = itemDisplayName(a):lower()
        local bn = itemDisplayName(b):lower()
        if an ~= bn then
            return an < bn
        end
        return (a.roomName or "") < (b.roomName or "")
    end)

    return results
end

function searcher.jumpTo(result)
    if not result or not result.room then
        return
    end
    local room = result.room
    local item = result.item

    state.selectItem(room)

    toolHandler.selectTool("selection")

    toolHandler.setLayer("allLayers", 0, "selection")

    local layer = result.layer
    if not layer then
        if result.type == "trigger" then
            layer = "triggers"
        elseif result.type == "decal" then
            layer = "decalsFg"
        else
            layer = "entities"
        end
    end

    local targets = selectionUtils.getSelectionsForItem(room, layer, item) or {}
    local selectionTool = toolHandler.tools and toolHandler.tools["selection"]
    if selectionTool and selectionTool.setSelectionTargets then
        selectionTool.setSelectionTargets(targets)
    else
        state.selectionToolTargets = targets
    end
    if tiles.selectionsChanged then
        tiles.selectionsChanged(targets)
    end

    local centerX = room.x + (item.x or 0) + (item.width or 8) / 2
    local centerY = room.y + (item.y or 0) + (item.height or 8) / 2
    viewportHandler.moveToPosition(centerX, centerY, nil, true)

    searcher.lastJumpedRoom = room
end

function searcher.findNext()
    if #searcher.results == 0 then
        return false
    end
    searcher.index = searcher.index % #searcher.results + 1
    searcher.jumpTo(searcher.results[searcher.index])
    return true
end

local function flagText(item)
    local parts = {}
    for _, kv in ipairs(textAttrs(item)) do
        if isFlagKey(kv.key) and kv.value ~= "" then
            parts[#parts + 1] = { key = kv.key, value = kv.value }
        end
    end
    if #parts == 0 then
        return ""
    end
    if #parts == 1 then
        return "flag:" .. parts[1].value
    end
    local out = {}
    for _, p in ipairs(parts) do
        out[#out + 1] = p.key .. "=" .. p.value
    end
    return "flag:" .. table.concat(out, ",")
end

local function resultButtonText(index, r)
    local name = itemDisplayName(r)
    local room = r.roomName or "?"
    local id = r.id ~= nil and tostring(r.id) or "-"
    local xy = string.format("(%s,%s)", tostring(r.item.x or 0), tostring(r.item.y or 0))
    local flags = (r.type == "decal") and "" or flagText(r.item)
    if #name > 48 then
        name = name:sub(1, 45) .. "..."
    end
    if #flags > 40 then
        flags = flags:sub(1, 37) .. "..."
    end
    local typeLabel = getResultTypeLabel(r)
    return string.format("%d | %s | %s | %s | %s | %s | %s",
        index, typeLabel, name, flags, room, xy, id)
end

local function applyScrollboxWidth(scroll)
    if not scroll then
        return scroll
    end
    if scroll.hook then
        scroll:hook({
            calcWidth = function(orig, element)
                local w
                if element.inner and element.inner.width then
                    w = element.inner.width
                else
                    w = orig(element)
                end
                if type(w) ~= "number" then
                    w = RESULTS_MIN_WIDTH
                end
                if w < RESULTS_MIN_WIDTH then
                    return RESULTS_MIN_WIDTH
                end
                return w
            end,
            calcHeight = function(orig, element)
                local h = orig(element)
                if type(h) ~= "number" then
                    return RESULTS_VIEW_HEIGHT
                end
                if h > RESULTS_VIEW_HEIGHT then
                    return RESULTS_VIEW_HEIGHT
                end
                if h < 24 then
                    return 24
                end
                return h
            end,
        })
    end
    if uiUtils.fillWidth then
        scroll:with(uiUtils.fillWidth)
    end
    return scroll
end

local function buildResultsScroll(results, shownCount, onLoadMore)
    local n = #results
    local limit = math.min(n, shownCount or 0)
    local kids = {}

    for i = 1, limit do
        local result = results[i]
        local idx = i
        kids[#kids + 1] = uiElements.button(resultButtonText(idx, result), function()
            searcher.index = idx
            searcher.jumpTo(result)
            notifications.notify(string.format(
                getText("notify_jumped"), idx, n, result.item._name or "?"))
        end)
    end

    if limit == 0 then
        kids[#kids + 1] = uiElements.label(getText("no_results"))
    elseif limit < n then
        local remain = n - limit
        local nextBatch = math.min(PAGE_SIZE, remain)
        kids[#kids + 1] = uiElements.button(
            string.format(getText("show_next"), nextBatch),
            function()
                if onLoadMore then
                    onLoadMore()
                end
            end)
    end

    local col = uiElements.column(kids)
    local scroll = uiElements.scrollbox(col)
    return applyScrollboxWidth(scroll)
end

local function setStatusText(statusLabel, n)
    if not statusLabel then
        return
    end
    if n == 0 then
        statusLabel.text = getText("status_zero")
    else
        statusLabel.text = string.format(getText("status_results"), n)
    end
end

function searcher.summarize(results, shown)
    local lines = {}
    local limit = math.min(#results, shown or PAGE_SIZE)
    for i = 1, limit do
        local r = results[i]
        lines[#lines + 1] = string.format(
            "ID %s | %s | %s | %s | hit: %s",
            tostring(r.id or "-"),
            r.type,
            r.item._name or "?",
            r.roomName or "?",
            table.concat(r.hits, ","))
    end
    if #results > limit then
        lines[#lines + 1] = string.format(
            "... %d results total, log shows first %d", #results, limit)
    end
    return lines
end

local function parseFormFields(formFields, fallback)
    local current = formFields and form.getFormData(formFields) or fallback

    local kind = normalizeKind(current.kind)

    local scopeRaw = (current.scope or "all"):lower()
    local scope = "all"
    if scopeRaw:find("current", 1, true)
        or scopeRaw == getText("scope_current"):lower() then
        scope = "current"
    end

    return current.query or "", kind, scope
end

function searcher.open()
    if window and window.parent then
        return window
    end

    if not state.map then
        notifications.notify(getText("notify_open_map"))
        return
    end

    local formData = {
        query = "",
        kind = "any",
        scope = "all",
    }

    local kindOptions = {}
    for _, value in ipairs(KIND_OPTIONS) do
        kindOptions[#kindOptions + 1] = { getText(KIND_LABEL_KEYS[value]), value }
    end

    local fieldInformation = {
        query = { fieldType = "string", displayName = getText("query") },
        kind = {
            fieldType = "string",
            displayName = getText("kind"),
            options = kindOptions,
        },
        scope = {
            fieldType = "string",
            displayName = getText("scope"),
            options = {
                { getText("scope_all"), "all" },
                { getText("scope_current"), "current" },
            },
        },
    }
    local fieldOrder = { "query", "kind", "scope" }

    local statusLabel = uiElements.label(getText("status_initial"))
    local headerLabel = uiElements.label(getText("results_header"))

    local shownCount = 0

    local windowContent
    local resultsScroll

    local function replaceResultsScroll()
        local function onLoadMore()
            local n = #searcher.results
            if shownCount >= n then
                return
            end
            shownCount = math.min(n, shownCount + PAGE_SIZE)
            setStatusText(statusLabel, n)
            replaceResultsScroll()
            notifications.notify(string.format(
                getText("notify_showing"), shownCount, n))
        end

        local newScroll = buildResultsScroll(searcher.results, shownCount, onLoadMore)
        if windowContent and resultsScroll then
            if windowContent.removeChild then
                windowContent:removeChild(resultsScroll)
            end
            if windowContent.addChild then
                windowContent:addChild(newScroll)
            end
        end
        resultsScroll = newScroll
        if windowContent and windowContent.reflow then
            windowContent:reflow()
        end
        if resultsScroll and resultsScroll.reflow then
            resultsScroll:reflow()
        end
    end

    resultsScroll = buildResultsScroll({}, 0, nil)

    local function doSearch(formFields, jumpFirst)
        local query, kind, scope = parseFormFields(formFields, formData)

        searcher.lastQuery = query:lower()
        searcher.lastKind = kind
        searcher.lastScope = scope

        searcher.results = searcher.search(query, scope, kind)
        searcher.index = 0

        local n = #searcher.results
        shownCount = math.min(n, PAGE_SIZE)
        setStatusText(statusLabel, n)
        replaceResultsScroll()

        if n == 0 then
            notifications.notify(string.format(
                getText("notify_no_results"),
                query, getKindLabel(kind),
                scope == "current" and getText("scope_current") or getText("scope_all")))
            return
        end

        notifications.notify(string.format(getText("notify_found"), n))

        for _, line in ipairs(searcher.summarize(searcher.results, shownCount)) do
            print("[Loenn Searcher] " .. line)
        end

        if jumpFirst then
            searcher.findNext()
        end
    end

    local function findAll(formFields)
        doSearch(formFields, false)
    end

    local formButtons = {
        {
            text = getText("find_next"),
            callback = function(formFields)
                local query, kind, scope = parseFormFields(formFields, formData)
                local q = query:lower()
                local changed = (q ~= searcher.lastQuery)
                    or (kind ~= searcher.lastKind)
                    or (scope ~= searcher.lastScope)

                if changed or #searcher.results == 0 then
                    doSearch(formFields, true)
                else
                    searcher.findNext()
                    if #searcher.results > 0 then
                        notifications.notify(string.format(
                            getText("notify_index"), searcher.index, #searcher.results))
                    end
                end
            end,
        },
        {
            text = getText("find_all"),
            callback = findAll,
        },
    }

    local body, formFields = form.getFormBody(formData, {
        fields = fieldInformation,
        fieldOrder = fieldOrder,
        columns = 6,
    })
    for _, field in ipairs(formFields) do
        if field.name == "query" then
            field.field:hook({
                onKeyPress = function(original, self, key, scancode, isrepeat)
                    if (key == "return" or key == "kpenter") and not self.preeditText then
                        if not isrepeat then
                            findAll(formFields)
                        end
                        return true
                    end
                    return original(self, key, scancode, isrepeat)
                end,
            })
            break
        end
    end

    local buttonRow, buttonElements = form.getFormButtonRow(formButtons, formFields, {})

    if form.addTabFocusing then
        form.addTabFocusing(formFields, buttonElements, {})
    end

    windowContent = uiElements.column({
        body,
        buttonRow,
        statusLabel,
        headerLabel,
        resultsScroll,
    })

    window = uiElements.window(getText("title"), windowContent)

    local closeCallback = windowPersister.getWindowCloseCallback(WINDOW_NAME)
    local parent = uiRoot.getWindowGroup() or ui.root

    windowContent:layout()
    windowPersister.trackWindow(WINDOW_NAME, window)
    parent:addChild(window)
    widgetUtils.addWindowCloseButton(window, closeCallback)
    window:layout()
    window:layoutLate()
    widgetUtils.preventOutOfBoundsMovement(window)
    widgetUtils.consumeKeyboardEvents(window)

    return window
end

function searcher.getWindow()
    return searchWindowGroup
end

return searcher
