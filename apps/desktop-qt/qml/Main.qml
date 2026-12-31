// Main.qml — Atelier 极境画室主壳（一体化可折叠建筑侧栏 + 通栏磨砂顶栏 + 全高画廊/白板 + 流畅动效编排）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

Window {
    id: root

    property string lastFocusScope: "gallery"
    property alias preferencesModalOpen: modalsHost.preferencesModalOpen
    property alias preferencesModalTab: modalsHost.preferencesModalTab
    property bool boardLoaderWarm: false
    property bool inspectorLoaderWarm: false
    property bool boardSpaceHeld: false
    property bool boardSpacePanned: false

    readonly property bool editingText: root.activeFocusItem !== null
        && (root.activeFocusItem instanceof TextInput || root.activeFocusItem instanceof TextEdit)
    readonly property int currentPageIndex: AppShellController.activePage === "board" ? 1 : 0
    readonly property bool anyModalOpen: modalsHost.anyModalOpen

    function boardCall(act: string): void {
        if (boardLoader.item) boardLoader.item.handleBoardAction(act)
    }

    function openBoardEmbedded(bid: string): void {
        if (!bid || bid.length === 0) return
        if (AppShellController.boardDetached) {
            AppShellController.blurActiveTextInput()
            if (boardWindowLoader.item) boardWindowLoader.item.prepareDockToMain()
            BoardController.flushDirtyPatchSync()
            AppShellController.boardDetached = false
        }
        AppShellController.activePage = "board"
        BoardController.openBoard(bid)
    }

    function openBoardDetached(bid: string): void {
        const targetId = (bid && bid.length > 0) ? bid : BoardController.boardId
        if (targetId && targetId.length > 0 && BoardController.boardId !== targetId) {
            BoardController.openBoard(targetId)
        }
        AppShellController.boardDetached = true
        if (AppShellController.activePage === "board") {
            AppShellController.activePage = "gallery"
        }
        Qt.callLater(() => AppShellController.raiseBoardWindow())
    }

    function dockBoardToMain(): void {
        AppShellController.blurActiveTextInput()
        if (boardWindowLoader.item) {
            boardWindowLoader.item.prepareDockToMain()
            boardWindowLoader.item.hide()
        }
        BoardController.flushDirtyPatchSync()
        AppShellController.attachBoardWindow(null)
        Qt.callLater(() => {
            AppShellController.boardDetached = false
            AppShellController.activePage = "board"
            AppShellController.raiseMainWindow()
        })
    }

    function prepareForAppQuit(): void {
        AppShellController.blurActiveTextInput()
        OrganizeController.flushNoteSync()
        BoardController.flushDirtyPatchSync()
        if (boardWindowLoader.item) boardWindowLoader.item.prepareDockToMain()
        AppShellController.boardDetached = false
        modalsHost.closeAllPopups()
    }

    onClosing: (close) => {
        if (AppShellController.shouldHideToTrayOnClose()) {
            close.accepted = false
            AppShellController.hideMainWindowToTray(true)
            OrganizeController.flushNoteSync()
            BoardController.flushDirtyPatchSync()
            return
        }
        root.prepareForAppQuit()
        AppShellController.notifyMainWindowClosing()
    }
    onActiveChanged: if (!active) root.boardSpaceHeld = false

    function resetAllFilters(): void {
        AppShellController.activePage = "gallery"
        AppShellController.hueExplorerOpen = false
        AppShellController.filterBarOpen = false
        topSearchHud.clearOmniBar()
        LibraryController.resetAllFilters()
    }

    function applyQuickRating(stars: int): void {
        if (LibraryController.readOnly) return
        if (lightbox.open && lightbox.currentAssetId.length > 0) {
            OrganizeController.setRating([lightbox.currentAssetId], stars)
            return
        }
        if (root.currentPageIndex !== 0 || LibraryController.activeSection === "trash") return
        if (galleryView.selectedAssetIds && galleryView.selectedAssetIds.length > 0) OrganizeController.setRating(galleryView.selectedAssetIds, stars)
    }

    function openLightboxAtSelection(): void {
        if (root.currentPageIndex !== 0 || LibraryController.currentAssetCount <= 0) return
        lightbox.openAt(galleryView.selectedCardIndex >= 0 ? galleryView.selectedCardIndex : 0)
    }

    function handleGalleryContextAction(act: string, payload: var): void {
        if (act === "compare") modalsHost.openCompare(payload)
        else if (act === "pin") modalsHost.openPinnedPreview(String(payload))
        else if (act === "editTags") AppShellController.inspectorOpen = true
        else if (act === "rename") modalsHost.openRename(payload)
        else if (act === "convertFormat") modalsHost.openConvertFormat(payload.ids, String(payload.format || "webp"))
        else if (act === "boardRefs") modalsHost.openBoardRefs(String(payload))
        else if (act === "createBoard") modalsHost.openCreateBoardWithAssets(payload)
        else if (act === "sysTrash") modalsHost.openSystemTrashConfirm(payload)
        else if (act === "relocate") modalsHost.openRelocateOffline()
        else if (act === "createSubfolder") modalsHost.openFolderAction("createFolder", String(payload), "", "")
        else if (act === "renameSubfolder") modalsHost.openFolderAction("renameFolder", String(payload.id), String(payload.name), "")
        else if (act === "customFolderColor") modalsHost.openFolderColorPicker(String(payload.id), String(payload.name), String(payload.color || ""))
    }

    function handleEscape(): void {
        if (modalsHost.dismissTopModal()) return
        if (LibraryController.inlineFolderCreateActive) { LibraryController.cancelInlineCreateFolder(); return }
        if (appSidebar.isInlineRenaming()) { appSidebar.cancelInlineRename(); return }
        if (root.editingText) { topSearchHud.blurOmniBar(); shellRoot.forceActiveFocus(); return }
        if (boardLoader.item && boardLoader.item.cropOverlayActive) { boardLoader.item.cancelCrop(); return }
        if (boardLoader.item && boardLoader.item.dismissFloatingPopovers()) return
        if (lightbox.open) {
            if (lightbox.item && lightbox.item.dismissActiveTool()) return
            lightbox.close()
            return
        }
        if (galleryView.selectedCount > 0) { galleryView.clearSelection(); return }
        if (bottomDock.popoverOpen) { bottomDock.closePopovers(); return }
        if (AppShellController.filterBarOpen) { AppShellController.filterBarOpen = false; return }
        if (AppShellController.hueExplorerOpen) { AppShellController.hueExplorerOpen = false; return }
        if (AiMcpController.chatSidebarOpen) { AiMcpController.setChatSidebarOpen(false); return }
        if (AppShellController.inspectorOpen) AppShellController.inspectorOpen = false
    }

    width: AppShellController.defaultWindowWidth
    height: AppShellController.defaultWindowHeight
    minimumWidth: 900
    minimumHeight: 540
    visible: false
    color: Theme.windowGlassActive ? "transparent" : Theme.bgCanvas
    //: 主窗口标题（显示在任务栏 / 窗口切换器里）；「喵图」是产品的中文名
    title: qsTr("MiaoPic 喵图 v3")

    Timer {
        id: boardUnloadTimer
        interval: 5000
        repeat: false
        onTriggered: if (root.currentPageIndex !== 1) root.boardLoaderWarm = false
    }

    Timer {
        id: inspectorUnloadTimer
        interval: 15000
        repeat: false
        onTriggered: if (!AppShellController.inspectorOpen) root.inspectorLoaderWarm = false
    }

    // 前台停滚 20 秒后温和回收非可视像素与 SQLite/Rust 堆碎片（保留 48 MiB 热像素池 + 压缩 WebP 池，零回滚卡顿）
    Timer {
        id: fgIdleTrimTimer
        interval: 20000
        repeat: false
        onTriggered: {
            if (!galleryView.scrolling && !lightbox.open) {
                MediaLabController.trimMemory(48)
            }
        }
    }

    Connections {
        target: AppShellController
        function onActivePageChanged(): void {
            if (AppShellController.activePage === "board") { boardUnloadTimer.stop(); root.boardLoaderWarm = true }
            else if (root.boardLoaderWarm) boardUnloadTimer.restart()
        }
        function onInspectorOpenChanged(): void {
            if (AppShellController.inspectorOpen) {
                inspectorUnloadTimer.stop()
                root.inspectorLoaderWarm = true
            } else if (root.inspectorLoaderWarm) {
                inspectorUnloadTimer.restart()
            }
        }
        function onCanvasFocusRequested(): void { shellRoot.forceActiveFocus() }
        function onNavigationBackRequested(): void { if (!lightbox.open && !root.anyModalOpen && root.currentPageIndex === 0) LibraryController.goBack() }
        function onNavigationForwardRequested(): void { if (!lightbox.open && !root.anyModalOpen && root.currentPageIndex === 0) LibraryController.goForward() }
        function onOpenPreferencesRequested(tabId: string): void { modalsHost.openPreferences(tabId) }
        function onAppQuitRequested(): void { root.prepareForAppQuit() }
    }

    Connections {
        target: LibraryController
        function onAssetLocateReady(idx: int, assetId: string): void {
            AppShellController.activePage = "gallery"
            Qt.callLater(() => {
                if (idx >= 0) galleryView.scrollToAndSelectIndex(idx)
            })
        }
    }

    GlobalShortcuts {
        id: globalShortcuts
        anyModalOpen: root.anyModalOpen
        commandPaletteOpen: modalsHost.commandPaletteOpen
        editingText: root.editingText
        pageIndex: root.currentPageIndex
        boardCropActive: boardLoader.item !== null && Boolean(boardLoader.item.cropOverlayActive)
        lightboxOpen: lightbox.open
        lightboxAssetId: lightbox.currentAssetId
        gallerySelectedIds: galleryView.selectedAssetIds
        lastFocusScope: root.lastFocusScope
        onOpenCommandPalette: modalsHost.openCommandPalette()
        onFocusSearchBar: topSearchHud.focusOmniBar()
        onCloseLightboxRequested: lightbox.close()
        onOpenLightboxRequested: root.openLightboxAtSelection()
        onLightboxCall: (fn) => lightbox.lbCall(fn)
        onLightboxToggle: (prop) => lightbox.lbToggle(prop)
        onBoardAction: (act) => root.boardCall(act)
        onSelectAllGallery: galleryView.selectAll()
        onClearGallerySelection: galleryView.clearSelection()
        onExportGallerySelection: (ids) => galleryView.openExportDialog(ids)
        onOpenTrashConfirm: (ids) => modalsHost.openTrashConfirm(ids)
        onOpenSystemTrashConfirm: (ids) => modalsHost.openSystemTrashConfirm(ids)
        onOpenRenameAssets: (ids) => modalsHost.openRename(ids)
        onInlineRenameActiveFolder: {
            if (AppShellController.sidebarCollapsed) AppShellController.sidebarCollapsed = false
            appSidebar.beginInlineRenameActiveFolder()
        }
        onDeleteActiveFolder: {
            if (LibraryController.inlineFolderCreateActive || appSidebar.isInlineRenaming() || appSidebar.isFolderDragActive()) return
            if (LibraryController.activeSection === "folder" && LibraryController.activeFolderId.length > 0) {
                OrganizeController.requestDeleteFolderChoice(LibraryController.activeFolderId)
            }
        }
        onQuickRating: (stars) => root.applyQuickRating(stars)
        onEscapePressed: root.handleEscape()
    }

    Item {
        id: shellRoot
        objectName: "shellBackdropRoot"
        anchors.fill: parent
        focus: true

        Keys.onPressed: (ev) => {
            if (ev.key === Qt.Key_Space && !ev.isAutoRepeat && root.currentPageIndex === 1 && !root.editingText && !lightbox.open
                && !(boardLoader.item && boardLoader.item.cropOverlayActive)) {
                root.boardSpaceHeld = true
                root.boardSpacePanned = false
            }
        }
        Keys.onReleased: (ev) => {
            if (ev.key === Qt.Key_Space && !ev.isAutoRepeat) {
                const wasHeld = root.boardSpaceHeld
                const panned = root.boardSpacePanned || (boardLoader.item && boardLoader.item.canvasPanning)
                root.boardSpaceHeld = false
                root.boardSpacePanned = false
                if (wasHeld && !panned && globalShortcuts.boardOk && boardLoader.item) {
                    boardLoader.item.openSelectedImageLightbox()
                }
            }
        }

        // ---- 极境画室双区骨架：一体化可折叠建筑侧栏 + 全高主画布 ----
        RowLayout {
            id: workspaceBackdrop
            objectName: "workspaceBackdropRoot"
            anchors.fill: parent
            spacing: 0

            AppSidebar {
                id: appSidebar
                Layout.fillHeight: true
                onOpenLibraryManager: modalsHost.libraryManagerModalOpen = true
                onOpenImportModal: modalsHost.importModalOpen = true
                onOpenDuplicateStudio: modalsHost.duplicateStudioOpen = true
                onOpenSyncModal: modalsHost.syncModalOpen = true
                onOpenPluginModal: modalsHost.pluginModalOpen = true
                onOpenPreferencesModal: modalsHost.openPreferences("appearance")
                onResetAllFilters: root.resetAllFilters()
                onRequestRenameTag: (tid, cur) => modalsHost.openFolderAction("renameTag", tid, cur, "")
                onRequestCreateSmartFolder: (q) => modalsHost.openFolderAction("createSmartFolder", "", "", q)
                onRequestCreateBoard: modalsHost.openFolderAction("createBoard", "", "", "")
                onRequestOpenBoardDetached: (bid) => root.openBoardDetached(bid)
                onRequestOpenBoardEmbedded: (bid) => root.openBoardEmbedded(bid)
                onRequestCustomFolderColor: (fid, fname, fcol) => modalsHost.openFolderColorPicker(fid, fname, fcol)
                onFolderSelected: (fid) => { root.lastFocusScope = "folder" }
            }

            // 全高主工作区（通栏 52px 顶栏始终满宽贴边，下方内容区随检查器开合平滑退避重排）
            Item {
                id: canvasArea
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true

                readonly property real inspectorFullReservedWidth: Theme.inspectorWidth + 16
                property real aiDockReservedWidth: aiChatSidebarLoader.shouldShow ? (aiChatSidebarLoader.width + 16) : 0
                Behavior on aiDockReservedWidth { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutQuart } }
                readonly property real bottomDockCenterOffset: -Math.max(canvasArea.inspectorReservedWidth, canvasArea.aiDockReservedWidth) * 0.5
                readonly property bool hudBackdropFrozen: inspectorTransitionPreparing
                    || inspectorWidthAnim.running
                    || appSidebar.resizingOrAnimating
                readonly property bool hudScrollThrottled: (root.currentPageIndex === 0 && galleryView.scrolling)
                    || (root.currentPageIndex === 1 && boardLoader.item !== null && Boolean(boardLoader.item.viewportMoving))
                    || canvasArea.hudBackdropFrozen

                property real inspectorTargetReservedWidth: AppShellController.inspectorOpen
                    ? inspectorFullReservedWidth : 0
                Binding {
                    target: canvasArea
                    property: "inspectorTargetReservedWidth"
                    value: AppShellController.inspectorOpen ? canvasArea.inspectorFullReservedWidth : 0
                    when: !lightbox.open && !lightbox.closing
                    restoreMode: Binding.RestoreNone
                }
                property real inspectorReservedWidth: 0
                property real inspectorTransitionStart: 0
                property real inspectorTransitionEnd: 0
                property bool inspectorTransitionPreparing: false
                property bool inspectorAnimCancelled: false
                property bool inspectorSlideSynced: false
                readonly property real inspectorTransitionProgress: {
                    const span = inspectorTransitionEnd - inspectorTransitionStart
                    if ((!inspectorWidthAnim.running && !inspectorTransitionPreparing) || Math.abs(span) < 0.5) return 1.0
                    return Math.max(0.0, Math.min(1.0, (inspectorReservedWidth - inspectorTransitionStart) / span))
                }

                function syncInspectorSlideMode(): void {
                    if (lightbox.open || lightbox.closing) {
                        canvasArea.inspectorSlideSynced = false
                        return
                    }
                    const aligned = AppShellController.inspectorOpen
                        ? Math.abs(canvasArea.inspectorReservedWidth - canvasArea.inspectorFullReservedWidth) < 0.5
                        : canvasArea.inspectorReservedWidth < 0.5
                    if (aligned) canvasArea.inspectorSlideSynced = true
                }

                Component.onCompleted: {
                    canvasArea.inspectorReservedWidth = canvasArea.inspectorTargetReservedWidth
                    canvasArea.syncInspectorSlideMode()
                }

                Connections {
                    target: lightbox
                    function onOpenChanged(): void {
                        if (lightbox.open) canvasArea.inspectorSlideSynced = false
                        else if (!lightbox.closing) canvasArea.syncInspectorSlideMode()
                    }
                    function onClosingChanged(): void {
                        if (lightbox.closing) canvasArea.inspectorSlideSynced = false
                        else if (!lightbox.open) canvasArea.syncInspectorSlideMode()
                    }
                }

                // 准备帧与动画起跑解耦：先完成目标布局计算、可视区新卡片挂载与首帧 SceneGraph 同步，
                // 下一帧再启动 OutQuart 缓动，避免首帧同步耗时被动画时钟吞掉导致开局跳帧卡顿
                Timer {
                    id: inspectorAnimKickTimer
                    interval: 16
                    repeat: false
                    onTriggered: {
                        if (!canvasArea.inspectorTransitionPreparing) return
                        const targetW = canvasArea.inspectorTransitionEnd
                        if (Math.abs(canvasArea.inspectorReservedWidth - targetW) < 0.5) {
                            canvasArea.inspectorTransitionPreparing = false
                            canvasArea.inspectorReservedWidth = targetW
                            galleryView.finishInspectorTransition()
                            canvasArea.syncInspectorSlideMode()
                            return
                        }
                        inspectorWidthAnim.from = canvasArea.inspectorReservedWidth
                        inspectorWidthAnim.to = targetW
                        inspectorWidthAnim.start()
                        canvasArea.inspectorTransitionPreparing = false
                    }
                }

                NumberAnimation {
                    id: inspectorWidthAnim
                    target: canvasArea
                    property: "inspectorReservedWidth"
                    duration: Theme.animNormal
                    easing.type: Easing.OutQuart
                    onFinished: if (!canvasArea.inspectorAnimCancelled) {
                        galleryView.finishInspectorTransition()
                        canvasArea.syncInspectorSlideMode()
                    }
                }

                onInspectorTargetReservedWidthChanged: {
                    const targetW = canvasArea.inspectorTargetReservedWidth
                    inspectorAnimKickTimer.stop()
                    if (Math.abs(canvasArea.inspectorReservedWidth - targetW) < 0.5) {
                        canvasArea.inspectorTransitionPreparing = false
                        canvasArea.inspectorAnimCancelled = true
                        inspectorWidthAnim.stop()
                        canvasArea.inspectorAnimCancelled = false
                        canvasArea.inspectorReservedWidth = targetW
                        galleryView.finishInspectorTransition()
                        canvasArea.syncInspectorSlideMode()
                        return
                    }
                    canvasArea.inspectorAnimCancelled = true
                    inspectorWidthAnim.stop()
                    canvasArea.inspectorAnimCancelled = false
                    canvasArea.inspectorTransitionPreparing = true
                    canvasArea.inspectorTransitionStart = canvasArea.inspectorReservedWidth
                    canvasArea.inspectorTransitionEnd = targetW
                    galleryView.beginInspectorTransition(Math.max(100, canvasArea.width - targetW - 28))
                    inspectorAnimKickTimer.restart()
                }

                // 主画布玻璃着色层置于 stageBackdrop 背后且在顶栏下方起绘，避免顶栏与底色二次叠加造成顶栏偏深
                Rectangle {
                    anchors {
                        left: parent.left; right: parent.right; bottom: parent.bottom
                        top: parent.top
                        topMargin: (Theme.windowGlassActive && topSearchHud.visible) ? topSearchHud.height : 0
                    }
                    color: Theme.bgCanvasSurface
                    Behavior on color { ColorAnimation { duration: Theme.animNormal } }
                }

                // 外层裁切视口从顶栏底边起绘，避免未模糊的原始文件夹/缩略图在顶栏背后穿透重影或锁死为 100% 不透明，
                // 内部 stageBackdrop 维持全高供 TopSearchHud 的 GlassSurface 完整抓拍 y=0..52 区域做自适应柔焦合成
                Item {
                    id: stageClipViewport
                    anchors {
                        left: parent.left; right: parent.right; bottom: parent.bottom
                        top: parent.top
                        topMargin: topSearchHud.visible ? topSearchHud.height : 0
                    }
                    clip: true

                    Item {
                        id: stageBackdrop
                        x: 0
                        y: topSearchHud.visible ? -topSearchHud.height : 0
                        width: canvasArea.width
                        height: canvasArea.height

                        StackLayout {
                            id: stageContent
                            anchors { top: parent.top; bottom: parent.bottom; left: parent.left; right: parent.right; rightMargin: canvasArea.inspectorReservedWidth }
                            currentIndex: root.currentPageIndex

                            GalleryShellView {
                                id: galleryView
                                objectName: "galleryView"
                                galleryPaused: lightbox.open || modalsHost.compareOpen
                                detailLoadActive: AppShellController.inspectorOpen || lightbox.open
                                transitionFrozen: canvasArea.hudScrollThrottled
                                inspectorTransitionProgress: canvasArea.inspectorTransitionProgress
                                onScrollingChanged: scrolling ? fgIdleTrimTimer.stop() : fgIdleTrimTimer.restart()
                                onSelectedCountChanged: if (selectedCount > 0) root.lastFocusScope = "gallery"
                                topSafeInset: Theme.galleryTopSafe
                                    + (AppShellController.filterBarOpen ? 50 : 0)
                                    + (AppShellController.hueExplorerOpen ? 46 : 0)
                                bottomSafeInset: Theme.galleryBottomSafe
                                onOpenImportModal: modalsHost.importModalOpen = true
                                onOpenPerformanceSettings: modalsHost.openPreferences("performance")
                                onRequestSaveSmartFolder: (q) => modalsHost.openFolderAction("createSmartFolder", "", "", q)
                                onRequestClearSearch: topSearchHud.clearOmniBar()
                                onRequestOpenLightbox: (idx) => lightbox.openAt(idx)
                                onRequestContextAction: (act, payload) => root.handleGalleryContextAction(act, payload)
                            }

                            Loader {
                                id: boardLoader
                                active: !AppShellController.boardDetached && (root.boardLoaderWarm || root.currentPageIndex === 1)
                                sourceComponent: Component {
                                    BoardView {
                                        topHudOffset: Theme.topHudHeight + 12
                                        inDetachedWindow: false
                                        viewDpr: AppShellController.windowDpr
                                        spaceHeld: root.boardSpaceHeld
                                        onCanvasPanningChanged: if (canvasPanning && root.boardSpaceHeld) root.boardSpacePanned = true
                                        onRequestDetachWindow: root.openBoardDetached(BoardController.boardId)
                                        onRequestOpenLightboxAsset: (aid, meta) => lightbox.openAssetFromBoard(aid, meta)
                                        onRequestLocateInLibrary: (aid) => LibraryController.locateAssetInLibrary(aid)
                                        onRequestCompareAssets: (ids) => modalsHost.openCompare(ids)
                                        onRequestRelocateOffline: modalsHost.openRelocateOffline()
                                    }
                                }
                            }
                        }
                    }
                }

                // 通栏 52px 磨砂架构顶栏（始终满宽贴边，窗控三键紧贴右上角）
                TopSearchHud {
                    id: topSearchHud
                    objectName: "topSearchHud"
                    visible: !lightbox.fullyOpaque && !modalsHost.compareOpen
                    enabled: !lightbox.open
                    anchors { top: parent.top; left: parent.left; right: parent.right }
                    z: 30
                    backdropSource: stageBackdrop
                    scrollThrottled: canvasArea.hudScrollThrottled
                    backdropFrozen: canvasArea.hudBackdropFrozen
                    windowRoot: shellRoot
                    onOmniSubmitted: (q) => {
                        if (q.length > 0 && /(?:^|\s)[?？]/.test(q)) {
                            AppShellController.activePage = "gallery"
                            AiMcpController.runNlSearch(q)
                        } else if (q.length > 0) {
                            AiMcpController.cancelNlSearch()
                            AppShellController.activePage = "gallery"
                            LibraryController.setSearchQuery(q)
                        } else {
                            AiMcpController.cancelNlSearch()
                            LibraryController.clearSearchQuery()
                        }
                    }
                    onOmniSaveSmartFolder: (q) => { topSearchHud.blurOmniBar(); modalsHost.openFolderAction("createSmartFolder", "", "", q) }
                    onResetBreadcrumb: root.resetAllFilters()
                    onOpenCommandPalette: modalsHost.openCommandPalette()
                }

                // 多维筛选条（两阶段流畅滑出/收起卸载）
                Loader {
                    id: visualFilterBar
                    readonly property bool shouldShow: root.currentPageIndex === 0 && !lightbox.fullyOpaque && AppShellController.filterBarOpen
                    property bool mounted: false
                    onShouldShowChanged: {
                        if (shouldShow) { filterUnmountTimer.stop(); mounted = true }
                        else if (mounted) filterUnmountTimer.restart()
                    }
                    Timer {
                        id: filterUnmountTimer
                        interval: Theme.animFast + 40; repeat: false
                        onTriggered: if (!visualFilterBar.shouldShow) visualFilterBar.mounted = false
                    }
                    active: visualFilterBar.mounted
                    visible: active
                    enabled: !lightbox.open && visualFilterBar.shouldShow
                    anchors { top: topSearchHud.bottom; left: parent.left; right: parent.right; topMargin: 8; leftMargin: 14; rightMargin: 14 + Math.max(canvasArea.inspectorReservedWidth, canvasArea.aiDockReservedWidth) }
                    height: item ? item.implicitHeight : 0
                    z: 29
                    sourceComponent: Component {
                        VisualFilterBar {
                            anchors { left: parent.left; right: parent.right }
                            open: visualFilterBar.shouldShow
                            backdropSource: stageBackdrop
                            scrollThrottled: canvasArea.hudScrollThrottled
                            backdropFrozen: canvasArea.hudBackdropFrozen
                        }
                    }
                }

                // 色相探索悬浮胶囊条（两阶段流畅滑出/收起卸载）
                Loader {
                    id: hueBar
                    readonly property bool shouldShow: root.currentPageIndex === 0 && !lightbox.fullyOpaque && AppShellController.hueExplorerOpen
                    property bool mounted: false
                    onShouldShowChanged: {
                        if (shouldShow) { hueUnmountTimer.stop(); mounted = true }
                        else if (mounted) hueUnmountTimer.restart()
                    }
                    Timer {
                        id: hueUnmountTimer
                        interval: Theme.animFast + 40; repeat: false
                        onTriggered: if (!hueBar.shouldShow) hueBar.mounted = false
                    }
                    active: hueBar.mounted
                    visible: active
                    enabled: !lightbox.open && hueBar.shouldShow
                    anchors {
                        top: topSearchHud.bottom
                        topMargin: visualFilterBar.shouldShow ? 58 : 8
                        horizontalCenter: parent.horizontalCenter
                        horizontalCenterOffset: canvasArea.bottomDockCenterOffset
                    }
                    Behavior on anchors.topMargin { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutQuart } }
                    width: item ? Math.min(item.implicitWidth, Math.max(260, canvasArea.width - Math.max(canvasArea.inspectorReservedWidth, canvasArea.aiDockReservedWidth) - 28)) : 0
                    height: item ? item.implicitHeight : 0
                    z: 28
                    sourceComponent: Component {
                        HueExplorerBar {
                            anchors.fill: parent
                            open: hueBar.shouldShow
                            backdropSource: stageBackdrop
                            scrollThrottled: canvasArea.hudScrollThrottled
                            backdropFrozen: canvasArea.hudBackdropFrozen
                            onColorChosen: (tok) => { topSearchHud.applyOmniHint(tok); topSearchHud.blurOmniBar(); shellRoot.forceActiveFocus() }
                            onClearRequested: topSearchHud.clearOmniBar()
                        }
                    }
                }

                // 多选批处理 HUD（两阶段退场卸载）
                Loader {
                    id: multiSelectBar
                    readonly property bool shouldShow: root.currentPageIndex === 0 && !lightbox.fullyOpaque
                        && ((LibraryController.activeSection === "trash" && galleryView.selectedCount >= 1) || galleryView.selectedCount >= 2)
                    property bool mounted: false
                    onShouldShowChanged: {
                        if (shouldShow) {
                            multiSelectUnmountTimer.stop()
                            mounted = true
                        } else if (mounted) {
                            multiSelectUnmountTimer.restart()
                        }
                    }
                    Timer {
                        id: multiSelectUnmountTimer
                        interval: Theme.animFast + 40
                        repeat: false
                        onTriggered: if (!multiSelectBar.shouldShow) multiSelectBar.mounted = false
                    }
                    active: multiSelectBar.mounted
                    visible: active
                    enabled: !lightbox.open && multiSelectBar.shouldShow
                    anchors { horizontalCenter: parent.horizontalCenter; horizontalCenterOffset: canvasArea.bottomDockCenterOffset; bottom: parent.bottom; bottomMargin: 66 }
                    width: item ? item.implicitWidth : 0
                    height: item ? item.implicitHeight : 0
                    z: 24
                    sourceComponent: Component {
                        MultiSelectBar {
                            backdropSource: stageBackdrop
                            scrollThrottled: canvasArea.hudScrollThrottled
                            backdropFrozen: canvasArea.hudBackdropFrozen
                            selectedAssetIds: galleryView.selectedAssetIds
                            onRequestClearSelection: galleryView.clearSelection()
                            onRequestSelectAll: galleryView.selectAll()
                            onRequestOpenTrashConfirm: (ids) => modalsHost.openTrashConfirm(ids)
                            onRequestCompare: (ids) => modalsHost.openCompare(ids)
                            onRequestBatchExport: (ids) => modalsHost.openBatchExport(ids)
                        }
                    }
                }

                // 底部 Dock 上方导出成功轻提示
                Loader {
                    id: dockNoticeBanner
                    property bool mounted: false
                    active: dockNoticeBanner.mounted
                    visible: active
                    anchors {
                        horizontalCenter: parent.horizontalCenter
                        horizontalCenterOffset: canvasArea.bottomDockCenterOffset
                        bottom: parent.bottom
                        bottomMargin: multiSelectBar.visible ? (66 + multiSelectBar.height + 10) : (bottomDock.visible ? (16 + bottomDock.height + 10) : 24)
                    }
                    width: item ? item.implicitWidth : 0
                    height: item ? item.implicitHeight : 0
                    z: 32
                    Behavior on anchors.bottomMargin { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutQuart } }

                    Timer {
                        id: dockNoticeUnloadTimer
                        interval: 3800
                        repeat: false
                        onTriggered: dockNoticeBanner.mounted = false
                    }

                    Connections {
                        target: AppShellController
                        function onDockNoticeChanged(): void {
                            if (AppShellController.dockNoticeSeq > 0 && AppShellController.dockNoticeText.length > 0) {
                                dockNoticeBanner.mounted = true
                                dockNoticeUnloadTimer.restart()
                            }
                        }
                    }

                    sourceComponent: Component {
                        DockNoticeBanner {
                            backdropSource: stageBackdrop
                            maxWidth: Math.max(240, Math.min(560, canvasArea.width - Math.max(canvasArea.inspectorReservedWidth, canvasArea.aiDockReservedWidth) - 48))
                            message: AppShellController.dockNoticeText
                            triggerSeq: AppShellController.dockNoticeSeq
                        }
                    }
                }

                // 底部精炼悬浮控制胶囊 Dock
                BottomDock {
                    id: bottomDock
                    visible: root.currentPageIndex === 0 && !lightbox.fullyOpaque
                    enabled: !lightbox.open
                    anchors { horizontalCenter: parent.horizontalCenter; horizontalCenterOffset: canvasArea.bottomDockCenterOffset; bottom: parent.bottom; bottomMargin: 16 }
                    z: bottomDock.popoverOpen ? 26 : 20
                    backdropSource: stageBackdrop
                    scrollThrottled: canvasArea.hudScrollThrottled
                    backdropFrozen: canvasArea.hudBackdropFrozen
                    selectedCount: galleryView.selectedCount
                    selectedAssetIds: galleryView.selectedAssetIds
                    currentRating: (OrganizeController.activeDetail && OrganizeController.activeDetail.id
                        && galleryView.selectedAssetIds.length === 1
                        && String(OrganizeController.activeDetail.id) === String(galleryView.selectedAssetIds[0])
                        && OrganizeController.activeDetail.rating !== undefined)
                        ? Number(OrganizeController.activeDetail.rating)
                        : galleryView.selectedCardRating
                    onRequestOpenLightbox: root.openLightboxAtSelection()
                }

                // 右侧内置 AI 对话抽屉（与属性检查器互斥 + 两阶段流畅滑入滑出）
                Connections {
                    target: AiMcpController
                    function onChatSidebarOpenChanged(): void {
                        if (AiMcpController.chatSidebarOpen && AppShellController.inspectorOpen) {
                            AppShellController.inspectorOpen = false
                        }
                    }
                }
                Connections {
                    target: AppShellController
                    function onInspectorOpenChanged(): void {
                        if (AppShellController.inspectorOpen && AiMcpController.chatSidebarOpen) {
                            AiMcpController.chatSidebarOpen = false
                        }
                    }
                }
                Loader {
                    id: aiChatSidebarLoader
                    readonly property bool shouldShow: AiMcpController.chatSidebarOpen && !lightbox.fullyOpaque
                    property bool mounted: false
                    onShouldShowChanged: {
                        if (shouldShow) { aiChatUnmountTimer.stop(); mounted = true }
                        else if (mounted) aiChatUnmountTimer.restart()
                    }
                    Timer {
                        id: aiChatUnmountTimer
                        interval: Theme.animNormal + 40; repeat: false
                        onTriggered: if (!aiChatSidebarLoader.shouldShow) aiChatSidebarLoader.mounted = false
                    }
                    active: aiChatSidebarLoader.mounted
                    visible: active
                    enabled: aiChatSidebarLoader.shouldShow
                    anchors {
                        top: topSearchHud.bottom
                        right: parent.right
                        bottom: parent.bottom
                        topMargin: 8
                        rightMargin: 8
                        bottomMargin: 8
                    }
                    width: 348
                    z: 35
                    sourceComponent: Component {
                        AiChatSidebar {
                            anchors.fill: parent
                            open: aiChatSidebarLoader.shouldShow
                            backdropSource: stageBackdrop
                            throttleActive: canvasArea.hudScrollThrottled
                            backdropFrozen: canvasArea.hudBackdropFrozen
                            selectedAssetIds: galleryView.selectedAssetIds
                            onRequestOpenAiSettings: modalsHost.openPreferences("ai")
                        }
                    }
                }
            }
        }

        Timer {
            id: lightboxUnloadTimer
            interval: 5000
            repeat: false
            onTriggered: if (!lightbox.open && !lightbox.closing) lightbox.active = false
        }

        // 全屏沉浸式灯箱预览
        Loader {
            id: lightbox
            objectName: "lightboxLoader"
            anchors.fill: parent
            z: 55
            active: false

            readonly property bool open: item ? Boolean(item.open) : false
            readonly property bool closing: item ? Boolean(item.closing) : false
            readonly property bool fullyOpaque: item ? (Boolean(item.open) && Number(item.revealProgress) >= 0.98) : false
            readonly property int currentIndex: item ? Number(item.currentIndex) : -1
            readonly property string currentAssetId: item ? String(item.currentAssetId) : ""
            readonly property string currentThumbUrl: item ? String(item.currentThumbUrl) : ""

            function openAt(idx: int): void {
                lightboxUnloadTimer.stop()
                const originRect = (root.currentPageIndex === 0) ? galleryView.cardMediaRectIn(idx, shellRoot) : null
                if (!active) active = true
                if (item) item.openAt(idx, originRect)
            }
            function openAssetFromBoard(assetId: string, nodeMeta: var): void {
                if (!assetId || assetId.length === 0) return
                const idx = LibraryController.indexForAssetId(assetId)
                if (idx >= 0) { lightbox.openAt(idx); return }
                lightboxUnloadTimer.stop()
                if (!active) active = true
                const libMeta = LibraryController.assetById(assetId)
                if (libMeta && libMeta.id) {
                    if (item) item.openStandalone(libMeta)
                    return
                }
                const meta = nodeMeta || ({})
                const fileName = String(meta.fileName || "")
                let ext = String(meta.ext || meta.assetExt || "").trim().toUpperCase()
                if (ext.length === 0 && fileName.lastIndexOf(".") > 0) {
                    ext = fileName.slice(fileName.lastIndexOf(".") + 1).trim().toUpperCase()
                }
                let absPath = meta.absPath ? String(meta.absPath) : ""
                if (absPath.length === 0 && meta.fileUrl && String(meta.fileUrl).length > 0) {
                    absPath = AssetContextController.normalizePathOrUrl(String(meta.fileUrl))
                }
                const nw = Number(meta.naturalWidth || 0)
                const nh = Number(meta.naturalHeight || 0)
                const fallbackMeta = {
                    id: assetId,
                    fileName: fileName,
                    ext: ext,
                    absPath: absPath,
                    thumbUrl: String(meta.thumbUrl || ("image://miaopic-thumb/asset/" + assetId)),
                    previewUrl: String(meta.previewUrl || ("image://miaopic-preview/asset/" + assetId)),
                    naturalWidth: nw,
                    naturalHeight: nh,
                    dimensions: (nw > 0 && nh > 0) ? (nw + "×" + nh + " px") : "—",
                    isOffline: Boolean(meta.isOffline)
                }
                if (item) item.openStandalone(fallbackMeta)
            }
            function close(): void {
                if (!item || !item.open) return
                const landed = Number(item.currentIndex)
                if (landed >= 0 && landed !== galleryView.selectedCardIndex) galleryView.scrollToAndSelectIndexSilent(landed)
                const targetRect = (landed >= 0 && root.currentPageIndex === 0) ? galleryView.cardMediaRectIn(landed, shellRoot) : null
                item.close(targetRect)
            }
            function lbCall(fn: string): void { if (item && typeof item[fn] === "function") item[fn]() }
            function lbToggle(prop: string): void { if (item) item[prop] = !item[prop] }

            sourceComponent: Component {
                LightboxOverlay {
                    anchors.fill: parent
                    occludedByOverlay: root.anyModalOpen || topSearchHud.omniFocused || toastBanner.visible
                    onRequestClose: lightbox.close()
                    onCloseFinished: if (!lightbox.open) lightboxUnloadTimer.restart()
                }
            }
        }

        // 右侧属性检查器面板（与缩略图列宽收缩逐帧同步，紧邻顶栏下方优雅悬浮）
        Loader {
            id: floatingInspector
            width: Theme.inspectorWidth
            anchors {
                top: shellRoot.top; topMargin: Theme.topHudHeight + 8
                bottom: shellRoot.bottom; bottomMargin: 8
                right: shellRoot.right; rightMargin: 8
            }
            z: 65
            active: root.inspectorLoaderWarm || AppShellController.inspectorOpen
            sourceComponent: Component {
                FloatingInspector {
                    objectName: "floatingInspectorPanel"
                    anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
                    backdropSource: lightbox.open ? lightbox : null
                    scrollThrottled: canvasArea.hudScrollThrottled
                    backdropFrozen: canvasArea.hudBackdropFrozen
                    externalReveal: (canvasArea.inspectorSlideSynced && !lightbox.open && !lightbox.closing)
                        ? Math.max(0.0, Math.min(1.0, canvasArea.inspectorReservedWidth / Math.max(1, canvasArea.inspectorFullReservedWidth)))
                        : -1
                    externalSlideDistance: canvasArea.inspectorFullReservedWidth
                    selectedCount: lightbox.open ? 1 : galleryView.selectedCount
                    previewImageUrl: lightbox.open ? lightbox.currentThumbUrl : galleryView.selectedCardImage
                    assetTitle: galleryView.selectedCardTitle
                    assetDimensions: galleryView.selectedCardDims
                    assetFormat: galleryView.selectedCardFormat
                    onRequestOpenLightbox: root.openLightboxAtSelection()
                }
            }
        }

        // Omni-Bar 实时语法与色彩提示浮层
        Loader {
            id: omniHintLoader
            readonly property bool shouldShow: topSearchHud.omniFocused && !lightbox.open
            property bool mounted: false
            onShouldShowChanged: {
                if (shouldShow) { omniHintUnmountTimer.stop(); mounted = true }
                else if (mounted) omniHintUnmountTimer.restart()
            }
            Timer {
                id: omniHintUnmountTimer
                interval: Theme.animFast + 30; repeat: false
                onTriggered: if (!omniHintLoader.shouldShow) omniHintLoader.mounted = false
            }
            active: omniHintLoader.mounted
            visible: active
            z: 75
            width: Math.max(440, topSearchHud.omniBarWidth + 40)
            x: Math.max(12, Math.min(shellRoot.width - width - 12, topSearchHud.omniSceneX + (topSearchHud.omniBarWidth - width) * 0.5))
            y: topSearchHud.omniSceneY + 8
            sourceComponent: Component {
                OmniHintPopover {
                    open: omniHintLoader.shouldShow
                    backdropSource: stageBackdrop
                    scrollThrottled: canvasArea.hudScrollThrottled
                    backdropFrozen: canvasArea.hudBackdropFrozen
                    width: parent.width
                    pendingText: topSearchHud.omniPendingText
                    fullQuery: topSearchHud.omniFullQuery
                    onHintChosen: (ins) => topSearchHud.applyOmniHint(ins)
                    onSaveSmartFolderRequested: (q) => { topSearchHud.blurOmniBar(); modalsHost.openFolderAction("createSmartFolder", "", "", q) }
                    onRequestImageFileSearch: { topSearchHud.blurOmniBar(); topSearchHud.openImageSearchPicker() }
                    onRequestClipboardImageSearch: { topSearchHud.blurOmniBar(); topSearchHud.runClipboardImageSearch() }
                }
            }
        }

        // 全局弹窗与浮层宿主
        AppModalsHost {
            id: modalsHost
            anchors.fill: parent
            z: 80
            backdropSource: workspaceBackdrop
            selectedAssetIds: galleryView.selectedAssetIds
            lightboxOpen: lightbox.open
            onClearGallerySelection: galleryView.clearSelection()
            onCloseLightboxRequested: lightbox.close()
            onResetAllFiltersRequested: root.resetAllFilters()
            onSelectedAssetIdsChanged: AiMcpController.syncUiSelection(
                lightbox.open ? "lightbox" : (AppShellController.activePage === "board" ? "board" : "gallery"),
                galleryView.selectedAssetIds
            )
            onLightboxOpenChanged: AiMcpController.syncUiSelection(
                lightbox.open ? "lightbox" : (AppShellController.activePage === "board" ? "board" : "gallery"),
                galleryView.selectedAssetIds
            )
        }

        // 卡片拖拽跟随提示胶囊（原生 OS QDrag 进行中由高 DPI 缩略图随行预览替代，避免双重浮层）
        Rectangle {
            visible: OrganizeController.cardDragActive && !OrganizeController.cardDragOverBoardWindow && !TransferController.externalDragActive
            z: 90
            x: Math.max(8, Math.min(shellRoot.width - width - 8, OrganizeController.cardDragSceneX + 14))
            y: Math.max(8, Math.min(shellRoot.height - height - 8, OrganizeController.cardDragSceneY + 14))
            width: dragHintText.implicitWidth + 24
            height: 30
            radius: 15
            color: Theme.bgPopover
            border.width: 1
            border.color: (OrganizeController.hoveredDropFolderId.length > 0 || OrganizeController.hoveredDropBoardId.length > 0) ? Theme.accent : Theme.borderHud

            MText {
                id: dragHintText
                anchors.centerIn: parent
                text: {
                    const cnt = OrganizeController.cardDragCount
                    if (OrganizeController.hoveredDropBoardId.length > 0) {
                        const bn = OrganizeController.hoveredDropBoardName
                        //: 拖拽素材悬停在白板上时的跟随提示；%1 是白板名，末尾的 %n 是正在拖拽的素材个数
                        return qsTr("放入「%1」· %n", "", cnt).arg(String(bn.length > 0 ? bn : qsTr("白板")))
                    }
                    if (OrganizeController.hoveredDropFolderId.length > 0) {
                        return qsTr("归类 %n 项", "", cnt)
                    }
                    return qsTr("拖拽 %n 项 → 文件夹 / 白板", "", cnt)
                }
                color: Theme.textEmphasis; fontSize: Theme.fontSizeXs; fontWeight: Theme.weightEmphasis
            }
        }

        // 独立白板窗口
        Loader {
            id: boardWindowLoader
            active: AppShellController.boardDetached
            sourceComponent: Component {
                BoardWindow {
                    onRequestDockToMain: root.dockBoardToMain()
                    onRequestOpenLightboxAsset: (aid, meta) => {
                        AppShellController.raiseMainWindow()
                        lightbox.openAssetFromBoard(aid, meta)
                    }
                    onRequestLocateInLibrary: (aid) => {
                        AppShellController.raiseMainWindow()
                        LibraryController.locateAssetInLibrary(aid)
                    }
                    onRequestCompareAssets: (ids) => {
                        AppShellController.raiseMainWindow()
                        modalsHost.openCompare(ids)
                    }
                    onRequestRelocateOffline: {
                        AppShellController.raiseMainWindow()
                        modalsHost.openRelocateOffline()
                    }
                }
            }
        }

        MToast {
            id: toastBanner
            anchors { top: parent.top; horizontalCenter: parent.horizontalCenter; topMargin: Theme.topHudHeight + 12 }
            maxWidth: Math.max(240, parent.width - 32)
            z: 95
            message: AppShellController.toastTarget !== "board" ? AppShellController.toastText : ""
            tone: AppShellController.toastTone
            triggerSeq: AppShellController.toastTarget !== "board" ? AppShellController.toastSeq : 0
        }
    }
}
