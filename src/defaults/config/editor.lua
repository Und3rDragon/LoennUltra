return {
    -- Display
    alwaysShowNodes = true,
    selectionOutlineColor = "ffffff",
    selectionFillColor = "ffffff1f",
    transformHandleFillColor = "00000000",
    marqueeHighlightColor = "ffe04b2e",
    extendedTriggerText = true,
    tooltipWaitDuration = 0,
    showEnglishPropertyNames = false,
    openMapPosition = "startRoom",
    roomRenameReferenceScope = "all",

    -- Tools and Interactions
    toolActionButton = 1,
    contextMenuButton = 2,
    canvasMoveButton = 2,
    canvasZoomExtentsButton = 3,
    objectCloneButton = 3,

    copyUsesClipboard = true,
    pasteCentered = true,

    -- Modifier Keys
    selectionAddModifier = "shift",
    movementAxisBoundModifier = "shift",
    precisionModifier = "ctrl",

    -- Item Movement
    itemAllowPixelPerfect = false,
    itemMoveLeft = "left",
    itemMoveRight = "right",
    itemMoveUp = "up",
    itemMoveDown = "down",

    itemResizeLeftGrow = false,
    itemResizeRightGrow = "e",
    itemResizeUpGrow = false,
    itemResizeDownGrow = "d",
    itemResizeLeftShrink = false,
    itemResizeRightShrink = "q",
    itemResizeUpShrink = false,
    itemResizeDownShrink = "a",

    itemRotateLeft = "l",
    itemRotateRight = "r",

    itemFlipVertical = "v",
    itemFlipHorizontal = "h",
    decalToForeground = "f",
    decalToBackground = "b",

    itemDelete = "delete",

    itemAddNode = "n",

    -- Rendering
    prepareRoomRenderInBackground = true,
    alwaysRedrawUnselectedRooms = false,
    reloadChangedTexturesOnFocus = false,

    -- Triggers
    triggersTrimModName = true,
    triggersUseCategoryColors = true,
    triggerFillColor = "",
    triggerBorderColor = "",

    -- Loading
    lazyLoadExternalAtlases = true,

    -- Mount every mod at the shared "@ModsCommon@/" namespace in addition to
    -- its own mount point. Costs one extra archive parse per mod (slow startup
    -- with many mods); off by default, shared paths are resolved by virtual_fs.
    mountSharedModView = false,
    logUnresolvedVirtualPaths = true,

    -- History
    historyEntryLimit = false,

    -- Recent Files
    recentFilesEntryLimit = 8,

    -- Debug
    displayFPS = false,
    warnOnMissingTexture = false,
    warnOnMissingEntityHandler = false,

    -- Persistence
    toolsPersistUsingGroup = true,

    -- Save sanitizers
    sortRoomsOnSave = true,
    checkDependenciesOnSave = true,
    checkDependenciesRemindMeLaterDelay = 60 * 60 * 24,
    warnOnVanillaMaps = true,
}