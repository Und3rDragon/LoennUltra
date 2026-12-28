local timeline = require("structs.timeline")
local configs = require("configs")
local sceneHandler = require("scene_handler")

local history = {}

-- Plugins and live form editors can mark an already dirty document again.
-- Keep the public property assignable while observing every such edit.
local dirty = false
history.revision = 0
setmetatable(history, {
    __index = function(_, key)
        if key == "madeChanges" then
            return dirty
        end
    end,
    __newindex = function(self, key, value)
        if key == "madeChanges" then
            dirty = value
            if value then
                self.revision += 1
                self.lastChange = os.time()
            end
        else
            rawset(self, key, value)
        end
    end
})

history.lastChange = 0
history.timeline = timeline.create()

function history.reset()
    history.madeChanges = false
    history.revision += 1
    history.lastChange = 0
    history.timeline = timeline.create(configs.editor.historyEntryLimit)
end

function history.undo()
    sceneHandler.sendEvent("editorHistoryWillReplay")
    local ok = history.timeline:backward()

    if ok then
        history.madeChanges = true

    elseif ok == false then
        sceneHandler.sendEvent("editorHistoryUndoEmpty")
    end
end

function history.redo()
    sceneHandler.sendEvent("editorHistoryWillReplay")
    local ok = history.timeline:forward()

    if ok then
        history.madeChanges = true

    elseif ok == false then
        sceneHandler.sendEvent("editorHistoryRedoEmpty")
    end
end

function history.addSnapshot(snapshot)
    history.madeChanges = true

    history.timeline:addSnapshot(snapshot)
end

return history
