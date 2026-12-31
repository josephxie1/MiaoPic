pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import QtQuick.Layouts
import MiaoPic

Item {
    id: boardView

    property bool spaceHeld: false
    property bool drawerOpen: false
    property bool inDetachedWindow: false
    property real viewDpr: AppShellController.windowDpr
    property string replacingNodeId: ""
    property real topHudOffset: Theme.galleryTopSafe
    property real settledZoom: 1.0
    property bool frameMarqueeActive: false
    property rect frameMarqueeRect: Qt.rect(0, 0, 0, 0)

    // 画布拖入统一状态（1. 主窗画廊跨窗拖拽  2. 右侧抽屉拖出  3. 外部系统文件拖入）
    property bool drawerDragActive: false
    property string drawerDragAssetId: ""
    property string drawerDragThumbUrl: ""
    property real drawerDragX: 0
    property real drawerDragY: 0
    property bool extDragActive: false
    property real extDragX: 0
    property real extDragY: 0
    property int extDragCount: 1
    property bool internalDragActive: false
    property real internalDragX: 0
    property real internalDragY: 0
    property int internalDragCount: 1
    property var dropTargetFrame: ({})

    readonly property bool cropOverlayActive: cropOverlay.active
    readonly property bool canvasPanning: canvas.panning
    readonly property bool viewportMoving: canvas.panning || zoomSettleTimer.running
    readonly property alias backdropLayer: boardBackdropLayer

    readonly property bool galleryWinDragOver: boardView.inDetachedWindow
        && OrganizeController.cardDragActive
        && OrganizeController.cardDragOverBoardWindow
        && BoardController.boardOpen
        && !LibraryController.readOnly
    readonly property bool anyDragActive: (boardView.galleryWinDragOver && boardView.canDropAt(boardView.galleryDropLocalPos.x, boardView.galleryDropLocalPos.y))
        || (boardView.drawerDragActive && boardView.canDropAt(boardView.drawerDragX, boardView.drawerDragY))
        || ((boardView.extDragActive || boardView.internalDragActive) && BoardController.boardOpen && !LibraryController.readOnly)
    readonly property point galleryDropLocalPos: {
        if (!boardView.galleryWinDragOver) return Qt.point(-1, -1)
        return boardView.mapFromItem(null, OrganizeController.cardDragBoardWinX, OrganizeController.cardDragBoardWinY)
    }
    readonly property point activeDropPos: {
        if (boardView.internalDragActive) return Qt.point(boardView.internalDragX, boardView.internalDragY)
        if (boardView.extDragActive) return Qt.point(boardView.extDragX, boardView.extDragY)
        if (boardView.drawerDragActive) return Qt.point(boardView.drawerDragX, boardView.drawerDragY)
        if (boardView.galleryWinDragOver) return boardView.galleryDropLocalPos
        return Qt.point(-1, -1)
    }
    readonly property string activeDropHintText: {
        const frameTitle = (boardView.dropTargetFrame && boardView.dropTargetFrame.id)
            ? String(boardView.dropTargetFrame.title || qsTr("小画板")) : ""
        if (boardView.extDragActive) {
            return frameTitle.length > 0
                ? qsTr("松手导入并放入「%1」").arg(String(frameTitle))
                : (boardView.extDragCount > 1 ? qsTr("松手导入并放入白板 (%n 项)", "", boardView.extDragCount) : qsTr("松手导入并放入白板"))
        }
        const cnt = boardView.drawerDragActive ? 1
            : (boardView.internalDragActive ? boardView.internalDragCount : OrganizeController.cardDragCount)
        return frameTitle.length > 0
            ? qsTr("松手将 %n 项放入「%1」", "", cnt).arg(String(frameTitle))
            : qsTr("松手将 %n 项放入白板", "", cnt)
    }

    signal requestOpenLightboxAsset(string assetId, var nodeMeta)
    signal requestLocateInLibrary(string assetId)
    signal requestCompareAssets(var assetIds)
    signal requestRelocateOffline()
    signal requestDetachWindow()

    function canDropAt(lx: real, ly: real): bool {
        if (!BoardController.boardOpen || LibraryController.readOnly) return false
        if (lx < 0 || ly < Math.max(0, boardView.topHudOffset - 8) || lx > boardView.width || ly > boardView.height) return false
        if (boardView.drawerOpen && drawerPanel.visible && lx >= drawerPanel.x - 4) return false
        return true
    }

    function screenToWorld(lx: real, ly: real): point {
        const z = Math.max(0.1, canvas.viewportZoom)
        return Qt.point((lx - canvas.viewportX) / z, (ly - canvas.viewportY) / z)
    }

    function refreshDropTargetFrame(): void {
        if (!boardView.anyDragActive) {
            boardView.dropTargetFrame = ({})
            return
        }
        const pt = boardView.activeDropPos
        if (!boardView.canDropAt(pt.x, pt.y)) {
            boardView.dropTargetFrame = ({})
            return
        }
        const w = boardView.screenToWorld(pt.x, pt.y)
        boardView.dropTargetFrame = BoardController.hitTestDropFrameAtWorld(w.x, w.y)
    }

    function handleGalleryDropAtWindowPos(assetIds: var, winX: real, winY: real): void {
        if (!assetIds || assetIds.length === 0 || !BoardController.boardOpen || LibraryController.readOnly) return
        const pt = boardView.mapFromItem(null, winX, winY)
        if (!boardView.canDropAt(pt.x, pt.y)) return
        const w = boardView.screenToWorld(pt.x, pt.y)
        BoardController.dropImageNodesAtWorld(assetIds, w.x, w.y)
    }

    onAnyDragActiveChanged: boardView.refreshDropTargetFrame()
    onActiveDropPosChanged: if (boardView.anyDragActive) boardView.refreshDropTargetFrame()
    onVisibleChanged: if (!boardView.visible && cropOverlay.active) cropOverlay.cancelCrop()

    function centerWorldPoint(): point {
        const z = Math.max(0.1, canvas.viewportZoom)
        return Qt.point(
            (boardView.width * 0.5 - canvas.viewportX) / z,
            (boardView.height * 0.5 - canvas.viewportY) / z
        )
    }

    function fitAllContent(): void {
        const vp = BoardController.computeFitAllViewport(boardView.width, boardView.height, 64.0)
        canvas.viewportX = Number(vp.vpX)
        canvas.viewportY = Number(vp.vpY)
        canvas.viewportZoom = Number(vp.zoom)
        boardView.settledZoom = canvas.viewportZoom
        BoardController.setViewportInMemory(canvas.viewportX, canvas.viewportY, canvas.viewportZoom, true)
    }

    function resetZoom100(): void {
        const c = boardView.centerWorldPoint()
        canvas.viewportZoom = 1.0
        canvas.viewportX = boardView.width * 0.5 - c.x
        canvas.viewportY = boardView.height * 0.5 - c.y
        boardView.settledZoom = 1.0
        BoardController.setViewportInMemory(canvas.viewportX, canvas.viewportY, 1.0, true)
    }

    function startEditNode(nodeId: string): void {
        if (!nodeId || nodeId.length === 0) return
        for (let i = 0; i < nodeRepeater.count; ++i) {
            const it = nodeRepeater.itemAt(i) as BoardNodeItem
            if (it && it.nodeId === nodeId) {
                it.startEdit()
                return
            }
        }
    }

    function cancelCrop(): void {
        cropOverlay.cancelCrop()
    }

    function dismissFloatingPopovers(): bool {
        if (textDockBar.openPopover.length > 0) {
            textDockBar.closePopovers()
            return true
        }
        return false
    }

    function openSelectedImageLightbox(): bool {
        const sum = BoardController.selectionSummary()
        if (String(sum.mode || "") === "single_image" && !sum.missingAsset && !sum.offlineAsset) {
            boardView.requestOpenLightboxAsset(String(sum.primaryAssetId || ""), sum.primaryNode || ({}))
            return true
        }
        return false
    }

    function handleBoardAction(act: string): void {
        if (!BoardController.boardOpen) return
        const sum = BoardController.selectionSummary()
        const c = boardView.centerWorldPoint()
        if (act === "copy") BoardController.copySelectedNodesToClipboard()
        else if (act === "paste") BoardController.pasteAtWorld(c.x - 100, c.y - 80)
        else if (act === "clone") BoardController.cloneSelectedNodes()
        else if (act === "selectAll") BoardController.selectAllNodes()
        else if (act === "wrapFrame") BoardController.wrapSelectedInFrame(qsTr("小画板"), 24.0)
        else if (act === "ungroupFrame") {
            if (String(sum.mode || "") === "single_frame") BoardController.ungroupFrame(String(sum.primaryId || ""))
        } else if (act === "toggleLock") BoardController.toggleLockSelected()
        else if (act === "flipH") {
            if (BoardController.selectedCount > 0) BoardController.toggleImageFlipH(BoardController.selectedNodeIds)
        } else if (act === "arrangeCompact") {
            if (BoardController.selectedCount >= 2) BoardController.autoArrangeSelected("compact", 12)
        } else if (act === "layerUp") BoardController.bringSelectedForward()
        else if (act === "layerDown") BoardController.sendSelectedBackward()
        else if (act === "newText") BoardController.addTextNode(qsTr("双击编辑文字..."), c.x - 120, c.y - 55, 240, 110)
        else if (act === "newFrame") BoardController.addFrameNode(qsTr("小画板"), c.x - 280, c.y - 200, 560, 400)
        else if (act === "editText") {
            if (String(sum.mode || "") === "single_text") boardView.startEditNode(String(sum.primaryId || ""))
        } else if (act === "editFrame") {
            if (String(sum.mode || "") === "single_frame") boardView.startEditNode(String(sum.primaryId || ""))
        } else if (act === "fitAll") boardView.fitAllContent()
        else if (act === "zoom100") boardView.resetZoom100()
    }

    // 缩放防抖：快速滚轮期间平滑过渡，停稳 80ms 后按真实屏幕字号重光栅化文本与升级高清图
    Timer {
        id: zoomSettleTimer
        interval: 80
        repeat: false
        onTriggered: boardView.settledZoom = canvas.viewportZoom
    }

    function syncViewportFromController(): void {
        canvas.viewportX = BoardController.viewportX
        canvas.viewportY = BoardController.viewportY
        canvas.viewportZoom = BoardController.viewportZoom
        boardView.settledZoom = canvas.viewportZoom
    }

    Component.onCompleted: {
        if (BoardController.boardOpen) {
            boardView.syncViewportFromController()
        }
    }

    Connections {
        target: BoardController
        function onBoardLoaded(): void {
            boardView.syncViewportFromController()
        }
    }

    // 底层白板画布与节点层（作为同级背景采样源，供上方悬浮磨砂玻璃 Dock 栏零循环依赖地实时模糊）
    Item {
        id: boardBackdropLayer
        anchors.fill: parent

        // 1) GPU 硬件加速点阵/网格背景 + 中键/空格平移 + 光标缩放 + 空白框选
        BoardCanvasItem {
            id: canvas
            anchors.fill: parent
            bgStyle: BoardController.bgStyle
            bgColor: boardView.inDetachedWindow
                ? Theme.bgBoardDetachedSurface
                : (Theme.windowGlassActive ? "transparent" : Theme.bgCanvas)
            dotColor: Theme.borderStrong
            spaceHeld: boardView.spaceHeld && !cropOverlay.active

            onViewportChanged: zoomSettleTimer.restart()
            onViewportInteractionEnded: (vpX, vpY, zoom) => {
                BoardController.setViewportInMemory(vpX, vpY, zoom, true)
            }
            onMarqueeFinished: (wx, wy, ww, wh, additive) => {
                BoardController.selectNodesInWorldRect(wx, wy, ww, wh, additive)
            }
            onPanningChanged: {
                if (panning) textDockBar.closePopovers()
            }
            onCanvasClicked: {
                textDockBar.closePopovers()
                BoardController.clearSelection()
            }
            onContextMenuRequested: (sx, sy, wx, wy) => {
                if (!BoardController.boardOpen) return
                textDockBar.closePopovers()
                if (cropOverlay.active) cropOverlay.cancelCrop()
                const hitId = BoardController.hitTestNodeAtWorld(wx, wy)
                BoardController.prepareContextMenuSelection(hitId)
                boardContextMenu.openAt(boardView, sx, sy, wx, wy)
            }
        }

        // 2) 屏幕空间节点层（不再对整层做 GPU scale 拉伸，确保图片高清 LOD、文字 1:1 物理像素与 1px 描边在任意缩放倍数下清晰锐利）
        Item {
            id: worldLayer
            anchors.fill: parent
            clip: true

            Repeater {
                id: nodeRepeater
                model: BoardController.nodesModel
                delegate: BoardNodeItem {
                    boardActive: boardView.visible
                    viewDpr: boardView.viewDpr
                    viewportX: canvas.viewportX
                    viewportY: canvas.viewportY
                    viewportWidth: boardView.width
                    viewportHeight: boardView.height
                    canvasZoom: canvas.viewportZoom
                    settledZoom: boardView.settledZoom
                    spaceHeld: boardView.spaceHeld && !cropOverlay.active
                    onMarqueeUpdated: (active, sx, sy, sw, sh) => {
                        boardView.frameMarqueeActive = active
                        boardView.frameMarqueeRect = active ? Qt.rect(sx, sy, sw, sh) : Qt.rect(0, 0, 0, 0)
                    }
                    onMarqueeCommitted: (sx, sy, sw, sh, additive, excludeFrameId) => {
                        boardView.frameMarqueeActive = false
                        boardView.frameMarqueeRect = Qt.rect(0, 0, 0, 0)
                        const z = Math.max(0.1, canvas.viewportZoom)
                        const wx = (sx - canvas.viewportX) / z
                        const wy = (sy - canvas.viewportY) / z
                        const ww = sw / z
                        const wh = sh / z
                        BoardController.selectNodesInWorldRect(wx, wy, ww, wh, additive, excludeFrameId)
                    }
                }
            }
        }

        // 3) 橡皮筋框选视觉矩形（同时支持画布空白处框选与小画板内部框选）
        Rectangle {
            readonly property bool active: canvas.marqueeActive || boardView.frameMarqueeActive
            readonly property rect rectData: canvas.marqueeActive ? canvas.marqueeRect : boardView.frameMarqueeRect
            visible: active
            x: rectData.x
            y: rectData.y
            width: rectData.width
            height: rectData.height
            radius: 2
            color: Theme.selectionFill
            border.width: 1
            border.color: Theme.accent
            z: 15
        }
    }

    // 3b) 选中文字框上方悬浮磨砂玻璃编辑 Dock 栏（类似画廊 BottomDock 样式）
    BoardTextDockBar {
        id: textDockBar
        visible: BoardController.boardOpen && BoardController.hasSelectedTextNode
        z: 32
        backdropSource: boardBackdropLayer
        viewportX: canvas.viewportX
        viewportY: canvas.viewportY
        canvasZoom: canvas.viewportZoom
        topSafeMargin: boardView.topHudOffset
    }

    // 3c) 选中图片上方悬浮磨砂玻璃快捷操作栏（裁剪 / 视图变换 / 重置变换 / 排列层级 / 锁定 / 移出白板）
    BoardImageDockBar {
        id: imageDockBar
        visible: BoardController.boardOpen && BoardController.hasSelectedImageDock
            && !cropOverlay.active && !boardView.anyDragActive
        z: 32
        backdropSource: boardBackdropLayer
        viewportX: canvas.viewportX
        viewportY: canvas.viewportY
        canvasZoom: canvas.viewportZoom
        topSafeMargin: boardView.topHudOffset
        onRequestStartCrop: (nid) => cropOverlay.beginCrop(nid)
    }

    // 4) 顶部悬浮工具栏
    BoardToolbar {
        objectName: "boardToolbar"
        visible: BoardController.boardOpen
        backdropSource: boardBackdropLayer
        throttleActive: boardView.viewportMoving
        anchors.top: parent.top
        anchors.topMargin: boardView.topHudOffset
        anchors.horizontalCenter: parent.horizontalCenter
        z: 30
        drawerOpen: boardView.drawerOpen
        inDetachedWindow: boardView.inDetachedWindow
        canvasZoom: canvas.viewportZoom
        onAddFrameRequested: {
            const c = boardView.centerWorldPoint()
            BoardController.addFrameNode(qsTr("小画板"), c.x - 280, c.y - 200, 560, 400)
        }
        onAddTextRequested: {
            const c = boardView.centerWorldPoint()
            BoardController.addTextNode(qsTr("双击编辑文字..."), c.x - 120, c.y - 55, 240, 110)
        }
        onToggleDrawerRequested: {
            boardView.replacingNodeId = ""
            boardView.drawerOpen = !boardView.drawerOpen
        }
        onResetViewportRequested: canvas.resetViewport()
        onDetachWindowRequested: boardView.requestDetachWindow()
        onExportRequested: exportDialog.open()
    }

    // 5) 右侧快速从主库添加素材抽屉（点击放入中心，拖拽可精准放到画布光标处或小画板内）
    Rectangle {
        id: drawerPanel
        visible: BoardController.boardOpen && boardView.drawerOpen
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        anchors.margins: 12
        anchors.topMargin: boardView.topHudOffset + 48
        width: 244
        radius: Theme.radiusInspector
        color: Theme.glassHud
        border.width: 1
        border.color: Theme.borderHud
        z: 28

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 10
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                MText {
                    Layout.fillWidth: true
                    text: boardView.replacingNodeId.length > 0 ? qsTr("选择图片替换") : qsTr("点击图片加入白板")
                    color: boardView.replacingNodeId.length > 0 ? Theme.accentText : Theme.textEmphasis
                    fontSize: Theme.fontSizeMd
                    fontWeight: Theme.weightEmphasis
                }
                MIconButton {
                    iconText: "✕"
                    buttonSize: 20
                    onClicked: { boardView.replacingNodeId = ""; boardView.drawerOpen = false }
                }
            }

            GridView {
                id: pickGrid
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                cellWidth: 108
                cellHeight: 94
                property int snapRev: 0
                Connections {
                    target: LibraryController
                    function onSnapshotChanged(): void { pickGrid.snapRev += 1 }
                }
                model: (boardView.drawerOpen && BoardController.boardOpen) ? LibraryController.currentAssetCount : 0
                ScrollBar.vertical: MScrollBar {}

                delegate: Item {
                    id: pickCell
                    required property int index
                    readonly property var meta: (pickGrid.snapRev >= 0) ? LibraryController.assetAt(pickCell.index) : ({})
                    width: 104
                    height: 90

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 2
                        radius: Theme.radiusSm
                        color: Theme.bgElevated
                        border.width: 1
                        border.color: pickMouse.containsMouse ? Theme.accent : Theme.borderSubtle
                        clip: true

                        Image {
                            anchors.fill: parent
                            anchors.margins: 2
                            asynchronous: true
                            cache: false
                            smooth: true
                            mipmap: false
                            sourceSize: Qt.size(160, 160)
                            fillMode: Image.PreserveAspectCrop
                            source: {
                                if (!boardView.drawerOpen || !pickCell.meta || !pickCell.meta.thumbUrl) return ""
                                const u = String(pickCell.meta.thumbUrl)
                                return u + (u.indexOf("?") >= 0 ? "&" : "?") + "edge=384&prio=med"
                            }
                        }

                        MouseArea {
                            id: pickMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            preventStealing: true
                            cursorShape: boardView.drawerDragActive ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                            property bool draggingItem: false
                            property real pressX: 0
                            property real pressY: 0
                            readonly property string itemThumbUrl: {
                                if (!pickCell.meta || !pickCell.meta.thumbUrl) return ""
                                const u = String(pickCell.meta.thumbUrl)
                                return u + (u.indexOf("?") >= 0 ? "&" : "?") + "edge=384&prio=med"
                            }

                            onPressed: (m) => {
                                draggingItem = false
                                pressX = m.x
                                pressY = m.y
                            }
                            onPositionChanged: (m) => {
                                if (!pressed || !pickCell.meta || !pickCell.meta.id) return
                                if (!draggingItem && boardView.replacingNodeId.length === 0
                                    && Math.hypot(m.x - pressX, m.y - pressY) >= 8) {
                                    draggingItem = true
                                    boardView.drawerDragAssetId = String(pickCell.meta.id)
                                    boardView.drawerDragThumbUrl = itemThumbUrl
                                    boardView.drawerDragActive = true
                                }
                                if (draggingItem) {
                                    const pt = pickMouse.mapToItem(boardView, m.x, m.y)
                                    boardView.drawerDragX = pt.x
                                    boardView.drawerDragY = pt.y
                                }
                            }
                            onReleased: (m) => {
                                if (draggingItem) {
                                    const pt = pickMouse.mapToItem(boardView, m.x, m.y)
                                    const aid = boardView.drawerDragAssetId
                                    draggingItem = false
                                    boardView.drawerDragActive = false
                                    boardView.drawerDragAssetId = ""
                                    boardView.drawerDragThumbUrl = ""
                                    if (aid.length > 0 && boardView.canDropAt(pt.x, pt.y)) {
                                        const w = boardView.screenToWorld(pt.x, pt.y)
                                        BoardController.dropImageNodesAtWorld([aid], w.x, w.y)
                                    }
                                    return
                                }
                                if (pickCell.meta && pickCell.meta.id) {
                                    if (boardView.replacingNodeId.length > 0) {
                                        BoardController.replaceImageNodeAsset(boardView.replacingNodeId, String(pickCell.meta.id))
                                        boardView.replacingNodeId = ""
                                        boardView.drawerOpen = false
                                    } else {
                                        const c = boardView.centerWorldPoint()
                                        BoardController.addImageNodes([String(pickCell.meta.id)], c.x - 120, c.y - 90)
                                    }
                                }
                            }
                            onCanceled: {
                                if (draggingItem) {
                                    draggingItem = false
                                    boardView.drawerDragActive = false
                                    boardView.drawerDragAssetId = ""
                                    boardView.drawerDragThumbUrl = ""
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // 空态引导（尚未打开任何白板时）
    ColumnLayout {
        anchors.centerIn: parent
        visible: !BoardController.boardOpen
        spacing: 10

        MText {
            Layout.alignment: Qt.AlignHCenter
            text: qsTr("尚未打开白板")
            color: Theme.textPrimary
            fontSize: Theme.fontSizeLg
            fontWeight: Theme.weightEmphasis
        }

        MButton {
            Layout.alignment: Qt.AlignHCenter
            text: qsTr("+ 新建白板")
            variant: "primary"
            enabled: LibraryController.libraryOpen && !LibraryController.readOnly
            //: 新建白板时的默认名称
            onClicked: BoardController.createBoard(qsTr("新建白板"), "dots", true)
        }
    }

    // 外部系统文件与跨窗画廊素材统一拖入白板画布 DropArea
    DropArea {
        id: boardExternalDropArea
        anchors {
            fill: parent
            topMargin: Math.max(0, boardView.topHudOffset - 8)
            rightMargin: (boardView.drawerOpen && drawerPanel.visible) ? (drawerPanel.width + 4) : 0
        }
        enabled: BoardController.boardOpen && !LibraryController.readOnly
        z: 34

        function isInternalAssetDrag(d: var): bool {
            return TransferController.externalDragActive
                && d.formats.indexOf("application/x-miaopic-asset-ids") >= 0
        }

        function handleDragMove(drag: var): void {
            const pt = boardExternalDropArea.mapToItem(boardView, drag.x, drag.y)
            if (isInternalAssetDrag(drag)) {
                boardView.extDragActive = false
                if (LibraryController.activeSection !== "trash" && boardView.canDropAt(pt.x, pt.y)) {
                    boardView.internalDragActive = true
                    boardView.internalDragX = pt.x
                    boardView.internalDragY = pt.y
                    boardView.internalDragCount = Math.max(1, TransferController.activeDragCount)
                    drag.accept(Qt.CopyAction)
                } else {
                    boardView.internalDragActive = false
                    drag.accepted = false
                }
                return
            }
            boardView.internalDragActive = false
            if (drag.hasUrls && boardView.canDropAt(pt.x, pt.y)) {
                boardView.extDragActive = true
                boardView.extDragX = pt.x
                boardView.extDragY = pt.y
                boardView.extDragCount = Math.max(1, drag.urls.length)
                drag.acceptProposedAction()
            } else {
                boardView.extDragActive = false
                drag.accepted = false
            }
        }

        onEntered: (drag) => handleDragMove(drag)
        onPositionChanged: (drag) => handleDragMove(drag)
        onExited: {
            boardView.extDragActive = false
            boardView.internalDragActive = false
        }
        onDropped: (drop) => {
            const pt = boardExternalDropArea.mapToItem(boardView, drop.x, drop.y)
            const internal = isInternalAssetDrag(drop)
            boardView.extDragActive = false
            boardView.internalDragActive = false
            if (internal) {
                if (LibraryController.activeSection !== "trash" && boardView.canDropAt(pt.x, pt.y)) {
                    const ids = TransferController.activeDragAssetIds
                    if (ids && ids.length > 0) {
                        const w = boardView.screenToWorld(pt.x, pt.y)
                        TransferController.markInternalDropHandled()
                        BoardController.dropImageNodesAtWorld(ids, w.x, w.y)
                        drop.accept(Qt.CopyAction)
                        return
                    }
                }
                drop.accepted = false
                return
            }
            const ok = drop.hasUrls && boardView.canDropAt(pt.x, pt.y)
            if (ok) {
                const w = boardView.screenToWorld(pt.x, pt.y)
                ImportController.importUrlsForBoard(drop.urls, BoardController.boardId, w.x, w.y)
                drop.acceptProposedAction()
            }
        }
    }

    // 统一投放目标视觉叠加层（画布强调边框 + 命中未锁定小画板高亮 + 光标提示胶囊 + 抽屉拖出缩略图）
    Item {
        anchors.fill: parent
        visible: boardView.anyDragActive || boardView.drawerDragActive
        z: 35

        Rectangle {
            visible: boardView.anyDragActive
            anchors {
                fill: parent
                leftMargin: 8
                bottomMargin: 8
                topMargin: Math.max(8, boardView.topHudOffset - 4)
                rightMargin: (boardView.drawerOpen && drawerPanel.visible) ? (drawerPanel.width + 20) : 8
            }
            radius: Theme.radiusInspector
            color: "transparent"
            border.width: 2
            border.color: Theme.accent
            opacity: 0.72
        }

        // 命中未锁定小画板实时高亮外框
        Rectangle {
            readonly property var tf: boardView.dropTargetFrame
            readonly property bool hasFrame: boardView.anyDragActive && Boolean(tf && tf.id)
            visible: hasFrame
            x: hasFrame ? (Number(tf.wx) * canvas.viewportZoom + canvas.viewportX) : 0
            y: hasFrame ? (Number(tf.wy) * canvas.viewportZoom + canvas.viewportY) : 0
            width: hasFrame ? Math.max(12, Number(tf.width) * canvas.viewportZoom) : 0
            height: hasFrame ? Math.max(12, Number(tf.height) * canvas.viewportZoom) : 0
            radius: Math.max(4, 10 * canvas.viewportZoom)
            color: Theme.accentSoft
            border.width: 2
            border.color: Theme.accent
        }

        // 右侧抽屉拖拽时跟随光标的轻量缩略预览卡
        Rectangle {
            visible: boardView.drawerDragActive
            x: boardView.drawerDragX - width * 0.5
            y: boardView.drawerDragY - height * 0.5
            width: 76
            height: 60
            radius: Theme.radiusSm
            color: Theme.bgElevated
            border.width: 1.5
            border.color: Theme.accent
            opacity: 0.9
            clip: true

            Image {
                anchors.fill: parent
                anchors.margins: 2
                asynchronous: true
                cache: false
                fillMode: Image.PreserveAspectCrop
                source: boardView.drawerDragThumbUrl
            }
        }

        // 光标附近投放提示胶囊
        Rectangle {
            visible: boardView.anyDragActive
            x: Math.max(10, Math.min(boardView.width - width - 10, boardView.activeDropPos.x + 14))
            y: Math.max(boardView.topHudOffset, Math.min(boardView.height - height - 10, boardView.activeDropPos.y + (boardView.internalDragActive ? 78 : 14)))
            width: boardDropHintLbl.implicitWidth + 20
            height: 28
            radius: Theme.radiusSearch
            color: Theme.bgPopover
            border.width: 1
            border.color: Theme.accent

            MText {
                id: boardDropHintLbl
                anchors.centerIn: parent
                text: boardView.activeDropHintText
                color: Theme.textEmphasis
                fontSize: Theme.fontSizeXs
                fontWeight: Theme.weightEmphasis
            }
        }
    }

    // 6) 画布内非破坏性图片裁剪编辑层
    BoardImageCropOverlay {
        id: cropOverlay
        z: 36
        viewportX: canvas.viewportX
        viewportY: canvas.viewportY
        canvasZoom: canvas.viewportZoom
    }

    // 7) 自由白板上下文右键菜单（单图 / 多选 / 文字便签 / 小画板 / 空白画布）
    BoardContextMenu {
        id: boardContextMenu
        onRequestLightbox: (aid, meta) => boardView.requestOpenLightboxAsset(aid, meta)
        onRequestLocateInLibrary: (aid) => boardView.requestLocateInLibrary(aid)
        onRequestCompare: (ids) => boardView.requestCompareAssets(ids)
        onRequestStartCrop: (nid) => cropOverlay.beginCrop(nid)
        onRequestReplaceAsset: (nid) => {
            boardView.replacingNodeId = nid
            boardView.drawerOpen = true
        }
        onRequestRelocateOffline: boardView.requestRelocateOffline()
        onRequestStartNodeEdit: (nid) => boardView.startEditNode(nid)
        onRequestFitAllViewport: boardView.fitAllContent()
        onRequestResetZoom100: boardView.resetZoom100()
    }

    // .mboard 分享包导出对话框
    FileDialog {
        id: exportDialog
        title: qsTr("导出白板包 (.mboard)")
        fileMode: FileDialog.SaveFile
        //: 文件对话框的类型筛选项；括号里的 (*.mboard) 是匹配模式，必须原样保留
        nameFilters: [qsTr("MiaoPic 白板包 (*.mboard)")]
        onAccepted: BoardController.exportMboard(selectedFile.toString(), true)
    }
}
