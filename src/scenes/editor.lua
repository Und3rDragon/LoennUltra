local editorScene = {}

local config = require("utils.config")
local persistence = require("persistence")
local configs = require("configs")
local mods = require("mods")
local sceneHandler = require("scene_handler")
local drawing = require("utils.drawing")
local languageRegistry = require("language_registry")

editorScene.name = "Editor"

editorScene._displayWipe = true

local function checkForUncleanStartup()
    -- Program didn't close down as expected
    -- Could be a hard crash or killed process
    if persistence.currentlyRunning then
        sceneHandler.sendEvent("editorUncleanStartup")
    end
end

local function updateRunningStatus(status)
    persistence.currentlyRunning = status

    config.writeConfig(persistence, true)
end

function editorScene:enter()
    local viewportHandler = require("viewport_handler")

    viewportHandler.updateSize()

    -- Entering the editor is when map text starts to matter, so this is where
    -- the automatic zoom based font choice takes over
    require("fonts").applyConfig(require("configs").font)

    -- Text overlays may have been prepared while the map was loading, before the final camera and
    -- viewport were applied. Drop those stale labels so the first editor frame does not flash
    -- oversized text.
    self.celesteRender.invalidateRoomCache()

    self:propagateEvent("enter")
end

function editorScene:firstEnter()
    self.viewerState = require("loaded_state")
    self.celesteRender = require("celeste_render")
    self.fonts = require("fonts")

    local backups = require("backups")
    local inputDevice = require("input_device")
    local updater = require("updater")
    local hotkeyHandler = require("hotkey_handler")
    local toolHandler = require("tools")

    local viewportDevice = require("input_devices.viewport_device")
    local hotkeyDevice = hotkeyHandler.createHotkeyDevice()
    local backupDevice = backups.createBackupDevice()
    local userInterfaceDevice = require("ui.ui_device")
    local mapLoaderDevice = require("input_devices.map_loader")
    local roomResizeDevice = require("input_devices.room_resizer")
    local toolHandlerDevice = require("input_devices.tool_device")
    local windowDataDevice = require("input_devices.window_persister")
    self.windowDataDevice = windowDataDevice
    local graphicsDevice = require("input_devices.graphics_device")
    local inputCaptureDevice = require("input_devices.input_capture_device")
    local toolbarToggleDevice = require("input_devices.toolbar_toggle_device")
    local materialResizeDevice = require("input_devices.material_resize_device")
    local titleUpdaterDevice = require("input_devices.title_updater")
    local hudDevice = require("input_devices.hud_device")
    local ghostDevice = require("ghost")

    hotkeyHandler.addStandardHotkeys()
    toolHandler.addHotkeys(hotkeyHandler)

    inputDevice.newInputDevice(self.inputDevices, inputCaptureDevice)
    inputDevice.newInputDevice(self.inputDevices, hudDevice)
    inputDevice.newInputDevice(self.inputDevices, hotkeyDevice)
    inputDevice.newInputDevice(self.inputDevices, toolbarToggleDevice)
    inputDevice.newInputDevice(self.inputDevices, materialResizeDevice)
    inputDevice.newInputDevice(self.inputDevices, userInterfaceDevice)
    inputDevice.newInputDevice(self.inputDevices, ghostDevice)
    inputDevice.newInputDevice(self.inputDevices, viewportDevice)
    inputDevice.newInputDevice(self.inputDevices, backupDevice)
    inputDevice.newInputDevice(self.inputDevices, mapLoaderDevice)
    inputDevice.newInputDevice(self.inputDevices, roomResizeDevice)
    inputDevice.newInputDevice(self.inputDevices, toolHandlerDevice)
    inputDevice.newInputDevice(self.inputDevices, windowDataDevice)
    inputDevice.newInputDevice(self.inputDevices, graphicsDevice)
    inputDevice.newInputDevice(self.inputDevices, titleUpdaterDevice)

    -- Opening Lönn starts a fresh ghost session; also asks the game mod to drop its paths
    ghostDevice.clear()

    updater.startupUpdateCheck()
    checkForUncleanStartup()
    updateRunningStatus(true)
end

function editorScene:quit(arg)
    -- Persist the current window state before the save prompt can return early
    if self.windowDataDevice then
        self.windowDataDevice.persistNow()
    end

    if self.viewerState.requestQuit(arg) then
        return true
    end

    updateRunningStatus(false)
    mods.writeModPersistences()
end

function editorScene:draw()
    if self.viewerState.map then
        love.graphics.setLineWidth(1)
        local tool = require("tools").currentTool
        local preview = tool and tool.getDecalTransformPreview and tool.getDecalTransformPreview()

        if preview then
            -- Legacy drawMap wrappers forward only the viewer state. Scope the
            -- preview to this draw, even if a plugin raises an error.
            local viewer = self.viewerState
            local previous = viewer.decalTransformPreview
            viewer.decalTransformPreview = preview
            local ok, err = pcall(self.celesteRender.drawMap, viewer)
            viewer.decalTransformPreview = previous
            if not ok then
                error(err, 0)
            end
        else
            self.celesteRender.drawMap(self.viewerState)
        end

    else
        local windowWidth, windowHeight = self.viewerState.viewport.width, self.viewerState.viewport.height
        local language = languageRegistry.getLanguage()
        local message = tostring(language.scenes.editor.no_map_loaded)

        drawing.printCenteredText(message, 0, 0, windowWidth, windowHeight, self.fonts.font, self.fonts.fontScale * 2)
    end

    self:propagateEvent("draw")
end

function editorScene:update(dt)
    if self.viewerState.map then
        -- TODO - Find some sane values for this
        self.celesteRender.processTasks(self.viewerState, 1 / 60, math.huge, 1 / 240, math.huge)
    end

    self:propagateEvent("update", dt)
end

function editorScene:editorMapTargetChanged(item, itemType, previousItem, previousItemType)
    -- Trigger labels are bigger outside of the selected room when the setting is enabled: the
    -- cached room batches have to be rebuilt for both the previously and the newly selected room
    if previousItemType == "room" then
        -- Create a new canvas for the previous selected room and rerender it instantly
        -- If we let it be lazily rerendered it will cause flashes after a few frames
        -- Should not be done if the map target changed because of deletion, check that previous item still exists

        local map = self.viewerState.map
        local shouldForceRedraw = false

        if map and map.rooms then
            for _, room in ipairs(map.rooms) do
                if room.name == previousItem.name then
                    shouldForceRedraw = true
                end
            end
        end

        if shouldForceRedraw then
            self.celesteRender.forceRedrawRoom(previousItem, self.viewerState, false)
        end
    end

    self:propagateEvent("editorMapTargetChanged", item, itemType, previousItem, previousItemType)
end

return editorScene
