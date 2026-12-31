// BoardWindow.qml — 独立自由白板窗口（Win32 无边框玻璃标题栏 + 置顶 / 切板 / 收回主窗 + 完整白板交互与跨窗拖入接收）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

Window {
    id: boardWin

    property bool boardSpaceHeld: false
    property bool boardSpacePanned: false
    property bool dockingToMain: false
    property bool geometryReady: false
    property bool boardMenuOpen: false

    readonly property bool editingText: boardWin.activeFocusItem !== null
        && (boardWin.activeFocusItem instanceof TextInput || boardWin.activeFocusItem instanceof TextEdit)
    readonly property bool boardOk: !boardWin.editingText && !AppShellController.shortcutRecording
        && BoardController.boardOpen && !detachedBoardView.cropOverlayActive
    readonly property string currentBoardTitle: {
        const bn = BoardController.boardName === "新建情绪板" ? qsTr("新建白板") : BoardController.boardName
        return bn.length > 0 ? bn : qsTr("自由白板")
    }

    signal requestDockToMain()
    signal requestOpenLightboxAsset(string assetId, var nodeMeta)
    signal requestLocateInLibrary(string assetId)
    signal requestCompareAssets(var assetIds)
    signal requestRelocateOffline()

    function prepareDockToMain(): void {
        AppShellController.blurActiveTextInput()
        boardWin.dockingToMain = true
    }

    function syncHitTestRegions(): void {
        if (!boardWin.visible) return
        AppShellController.setBoardTitleBarHeight(titleBar.height)
        const maxPos = captionButtons.maxButton.mapToItem(winRoot, 0, 0)
        AppShellController.setBoardMaximizeButtonRect(maxPos.x, maxPos.y, captionButtons.maxButton.width, captionButtons.maxButton.height)

        const items = [switcherBtn, rightControls, captionButtons.minButton, captionButtons.closeButton]
        const rects = []
        for (let i = 0; i < items.length; ++i) {
            const it = items[i]
            if (!it || !it.visible) continue
            const p = it.mapToItem(winRoot, 0, 0)
            rects.push({ x: p.x, y: p.y, w: it.width, h: it.height })
        }
        AppShellController.setBoardTitleBarInteractiveRects(rects)
    }

    function handleBoardEscape(): void {
        if (boardSwitcherMenu.visible) { boardSwitcherMenu.close(); return }
        if (boardWin.editingText) { winRoot.forceActiveFocus(); return }
        if (detachedBoardView.cropOverlayActive) { detachedBoardView.cancelCrop(); return }
        if (detachedBoardView.dismissFloatingPopovers()) return
        if (BoardController.selectedCount > 0) { BoardController.clearSelection(); return }
        if (detachedBoardView.drawerOpen) { detachedBoardView.drawerOpen = false; return }
    }

    minimumWidth: 640
    minimumHeight: 440
    width: 1120
    height: 740
    visible: false
    color: Theme.boardWindowGlassActive ? "transparent" : Theme.bgCanvas
    title: qsTr("白板 · %1 — MiaoPic").arg(String(boardWin.currentBoardTitle))

    Component.onCompleted: {
        const g = AppShellController.resolveBoardWindowGeometry()
        if (g && Number(g.width) >= 640 && Number(g.height) >= 440) {
            boardWin.width = Number(g.width)
            boardWin.height = Number(g.height)
            boardWin.x = Number(g.x)
            boardWin.y = Number(g.y)
        }
        boardWin.geometryReady = true
        AppShellController.attachBoardWindow(boardWin)
        boardWin.visible = true
        Qt.callLater(() => syncHitTimer.restart())
    }

    Component.onDestruction: {
        saveGeoTimer.stop()
        if (boardWin.geometryReady && boardWin.visibility === Window.Windowed) {
            AppShellController.saveBoardWindowGeometry(boardWin.x, boardWin.y, boardWin.width, boardWin.height)
        }
        AppShellController.attachBoardWindow(null)
    }

    onActiveChanged: if (!active) boardWin.boardSpaceHeld = false
    onXChanged: if (boardWin.geometryReady && boardWin.visibility === Window.Windowed) saveGeoTimer.restart()
    onYChanged: if (boardWin.geometryReady && boardWin.visibility === Window.Windowed) saveGeoTimer.restart()
    onWidthChanged: {
        if (boardWin.geometryReady && boardWin.visibility === Window.Windowed) saveGeoTimer.restart()
        syncHitTimer.restart()
    }
    onHeightChanged: if (boardWin.geometryReady && boardWin.visibility === Window.Windowed) saveGeoTimer.restart()

    onClosing: {
        if (boardWin.dockingToMain) return
        AppShellController.blurActiveTextInput()
        if (boardWin.geometryReady && boardWin.visibility === Window.Windowed) {
            AppShellController.saveBoardWindowGeometry(boardWin.x, boardWin.y, boardWin.width, boardWin.height)
        }
        BoardController.flushDirtyPatchSync()
        AppShellController.attachBoardWindow(null)
        Qt.callLater(() => {
            AppShellController.boardDetached = false
            BoardController.closeBoard()
        })
    }

    Timer {
        id: saveGeoTimer
        interval: 250
        repeat: false
        onTriggered: {
            if (boardWin.visible && boardWin.visibility === Window.Windowed) {
                AppShellController.saveBoardWindowGeometry(boardWin.x, boardWin.y, boardWin.width, boardWin.height)
            }
        }
    }

    Timer {
        id: syncHitTimer
        interval: 35
        repeat: false
        onTriggered: boardWin.syncHitTestRegions()
    }

    Connections {
        target: AppShellController
        function onBoardWindowStateChanged(): void { syncHitTimer.restart() }
    }

    Connections {
        target: OrganizeController
        function onBoardCanvasDropRequested(assetIds: var, winX: real, winY: real): void {
            detachedBoardView.handleGalleryDropAtWindowPos(assetIds, winX, winY)
        }
    }

    // ---- 独立白板窗口作用域快捷键（复用 BoardShortcuts 单一真相源） ----
    BoardShortcuts {
        boardOk: boardWin.boardOk
        shortcutContext: Qt.WindowShortcut
        includeStandaloneEditShortcuts: true
        onBoardAction: (act) => detachedBoardView.handleBoardAction(act)
    }
    Shortcut { sequence: ShortcutRegistry.seqEscape; context: Qt.WindowShortcut; enabled: !AppShellController.shortcutRecording; onActivated: boardWin.handleBoardEscape() }

    Item {
        id: winRoot
        objectName: "shellBackdropRoot"
        anchors.fill: parent
        focus: true

        Keys.onPressed: (ev) => {
            if (ev.key === Qt.Key_Space && !ev.isAutoRepeat && !boardWin.editingText && !detachedBoardView.cropOverlayActive) {
                boardWin.boardSpaceHeld = true
                boardWin.boardSpacePanned = false
            }
        }
        Keys.onReleased: (ev) => {
            if (ev.key === Qt.Key_Space && !ev.isAutoRepeat) {
                const wasHeld = boardWin.boardSpaceHeld
                const panned = boardWin.boardSpacePanned || detachedBoardView.canvasPanning
                boardWin.boardSpaceHeld = false
                boardWin.boardSpacePanned = false
                if (wasHeld && !panned && boardWin.boardOk) {
                    detachedBoardView.openSelectedImageLightbox()
                }
            }
        }

        // 白板主体视口（满铺窗口，顶部为标题栏与浮动工具条预留安全距离）
        BoardView {
            id: detachedBoardView
            anchors.fill: parent
            topHudOffset: 54
            inDetachedWindow: true
            viewDpr: AppShellController.boardWindowDpr
            spaceHeld: boardWin.boardSpaceHeld
            onCanvasPanningChanged: if (canvasPanning && boardWin.boardSpaceHeld) boardWin.boardSpacePanned = true
            onRequestOpenLightboxAsset: (aid, meta) => boardWin.requestOpenLightboxAsset(aid, meta)
            onRequestLocateInLibrary: (aid) => boardWin.requestLocateInLibrary(aid)
            onRequestCompareAssets: (ids) => boardWin.requestCompareAssets(ids)
            onRequestRelocateOffline: boardWin.requestRelocateOffline()
        }

        // 顶部 44px Atelier 通栏无边框标题栏
        Item {
            id: titleBar
            anchors { top: parent.top; left: parent.left; right: parent.right }
            height: 44
            z: 40

            GlassSurface {
                objectName: "boardWindowTitleGlass"
                anchors.fill: parent
                backdropSource: detachedBoardView.backdropLayer
                liveBackdrop: true
                throttleActive: detachedBoardView.viewportMoving
                tintColor: Theme.glassHeader
                luminosityOpacity: Theme.glassHeaderLuminosity
                borderColor: "transparent"
                cornerRadius: 0
                enableShadow: false
                enableHighlight: false
                blurMax: Theme.glassChromeBlurMax
                blurStrength: Theme.glassChromeBlurStrength
                blurMultiplier: Theme.glassChromeBlurMultiplier
                backdropCaptureScale: Theme.glassChromeCaptureScale
            }
            Rectangle {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: 1
                color: Theme.borderSubtle
            }

            RowLayout {
                anchors { fill: parent; leftMargin: 12; rightMargin: 0 }
                spacing: 8

                // 左段：白板切换器（用 TextMetrics 测量完整未省略宽度，消除省略反馈压缩并按窗口宽度自适应展开）
                Rectangle {
                    id: switcherBtn
                    objectName: "boardWindowSwitcherBtn"
                    readonly property real maxSwitcherWidth: Math.max(220, Math.min(520, titleBar.width - 310))
                    readonly property real desiredTitleWidth: Math.ceil(Math.max(switcherTitleMetrics.advanceWidth, switcherTitleMetrics.boundingRect.width)) + 4
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredWidth: switcherBtn.implicitWidth
                    Layout.maximumWidth: switcherBtn.maxSwitcherWidth
                    implicitWidth: Math.min(switcherBtn.maxSwitcherWidth, switcherBtn.desiredTitleWidth + 59)
                    implicitHeight: 30
                    radius: 15
                    color: (switcherMouse.containsMouse || boardSwitcherMenu.visible) ? Theme.bgHover : "transparent"
                    Behavior on color { ColorAnimation { duration: Theme.animMicro } }
                    onWidthChanged: syncHitTimer.restart()

                    TextMetrics {
                        id: switcherTitleMetrics
                        font: switcherTitleText.font
                        text: boardWin.currentBoardTitle
                    }

                    RowLayout {
                        id: switcherRow
                        anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                        spacing: 6

                        MIcon {
                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: 15
                            Layout.preferredHeight: 15
                            name: "board"
                            size: 15
                            color: Theme.accentText
                        }
                        MText {
                            id: switcherTitleText
                            objectName: "boardWindowTitleText"
                            Layout.fillWidth: true
                            Layout.minimumWidth: 40
                            Layout.alignment: Qt.AlignVCenter
                            text: boardWin.currentBoardTitle
                            color: Theme.textPrimary
                            fontSize: Theme.fontSizeMd
                            fontWeight: Theme.weightEmphasis
                            elideRight: true
                        }
                        MIcon {
                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: 12
                            Layout.preferredHeight: 12
                            name: "chevron-down"
                            size: 12
                            color: Theme.textSecondary
                            rotation: boardSwitcherMenu.visible ? 180 : 0
                            Behavior on rotation { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutQuart } }
                        }
                    }

                    MouseArea {
                        id: switcherMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (boardSwitcherMenu.visible) boardSwitcherMenu.close()
                            else boardSwitcherMenu.popup(switcherBtn, 0, switcherBtn.height + 4)
                        }
                    }

                    MTooltip {
                        visible: switcherMouse.containsMouse && !boardSwitcherMenu.visible
                        text: switcherTitleText.truncated ? qsTr("%1（切换白板）").arg(String(boardWin.currentBoardTitle)) : qsTr("切换白板")
                    }
                }

                // 弹性空白拖拽区（Win32 HTCAPTION）
                Item { Layout.fillWidth: true; Layout.minimumWidth: 16; implicitHeight: 24 }

                // 右段：置顶 + 收回主窗口
                RowLayout {
                    id: rightControls
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 4

                    MIconButton {
                        iconName: "pin"
                        iconSize: 15
                        buttonSize: 30
                        circular: true
                        active: AppShellController.boardWindowAlwaysOnTop
                        tooltipText: AppShellController.boardWindowAlwaysOnTop ? qsTr("取消置顶") : qsTr("窗口置顶")
                        onClicked: AppShellController.setBoardWindowAlwaysOnTop(!AppShellController.boardWindowAlwaysOnTop)
                    }

                    MIconButton {
                        iconName: "dock-in"
                        iconSize: 15
                        buttonSize: 30
                        circular: true
                        tooltipText: qsTr("收回主窗口")
                        onClicked: boardWin.requestDockToMain()
                    }
                }

                Rectangle { Layout.alignment: Qt.AlignVCenter; implicitWidth: 1; implicitHeight: 16; color: Theme.borderSubtle }

                // Windows 11 无边框矢量窗控三键（贴顶右边缘对齐）
                WindowCaptionButtons {
                    id: captionButtons
                    Layout.alignment: Qt.AlignVCenter
                    buttonWidth: 42
                    buttonHeight: 44
                    iconSize: 13
                    maximized: AppShellController.boardWindowMaximized
                    maxHovered: AppShellController.boardWindowMaxHovered
                    onMinimizeRequested: AppShellController.minimizeBoardWindow()
                    onToggleMaximizeRequested: AppShellController.toggleMaximizeBoardWindow()
                    onCloseRequested: AppShellController.closeBoardWindow()
                }
            }
        }

        // 白板切换下拉菜单
        MContextMenu {
            id: boardSwitcherMenu
            autoFitWidth: true
            implicitWidth: 260
            onVisibleChanged: boardWin.boardMenuOpen = visible

            Instantiator {
                model: boardSwitcherMenu.visible ? LibraryController.boards : []
                delegate: MContextMenuItem {
                    id: swItem
                    required property var modelData
                    readonly property string bid: String(swItem.modelData.id)
                    readonly property string rawName: String(swItem.modelData.name)
                    readonly property string label: swItem.rawName === "新建情绪板" ? qsTr("新建白板") : swItem.rawName
                    readonly property int ncount: Number(swItem.modelData.nodeCount || 0)
                    readonly property bool isCurrent: BoardController.boardId === swItem.bid

                    leadingIconName: swItem.isCurrent ? "check" : "board-item"
                    accent: swItem.isCurrent
                    text: swItem.label
                    shortcutHint: String(swItem.ncount)
                    onTriggered: {
                        if (BoardController.boardId !== swItem.bid) BoardController.openBoard(swItem.bid)
                    }
                }
                onObjectAdded: (index, object) => boardSwitcherMenu.insertItem(index, object)
                onObjectRemoved: (index, object) => boardSwitcherMenu.removeItem(object)
            }

            MContextSeparator { visible: LibraryController.boards.length > 0 }
            MContextMenuItem {
                enabled: LibraryController.libraryOpen && !LibraryController.readOnly
                leadingIconName: "plus"
                text: qsTr("新建白板")
                onTriggered: BoardController.createBoard(qsTr("新建白板"), "dots", true)
            }
        }

        // 独立窗口内 Toast（仅接收 target === "board" 的提示）
        MToast {
            anchors { top: parent.top; horizontalCenter: parent.horizontalCenter; topMargin: 52 }
            maxWidth: Math.max(220, parent.width - 32)
            z: 95
            message: AppShellController.toastTarget === "board" ? AppShellController.toastText : ""
            tone: AppShellController.toastTone
            triggerSeq: AppShellController.toastTarget === "board" ? AppShellController.toastSeq : 0
        }
    }
}
