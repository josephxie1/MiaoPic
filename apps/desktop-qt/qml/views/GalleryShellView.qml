// GalleryShellView.qml — Atelier 全高沉浸缩略图画廊（精炼状态胶囊 + 雕塑感空态 + 呼吸滚动条）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Dialogs
import QtQuick.Layouts
import MiaoPic

Item {
    id: galleryRoot
    clip: true

    property real topSafeInset: Theme.galleryTopSafe
    property real bottomSafeInset: Theme.galleryBottomSafe
    property bool galleryPaused: false
    property bool detailLoadActive: false
    property bool transitionFrozen: false
    property bool inspectorTransitionActive: false
    property real inspectorTransitionProgress: 1.0
    property real pendingTransitionTargetWidth: 0

    signal openImportModal()
    signal openPerformanceSettings()
    signal requestSaveSmartFolder(string query)
    signal requestClearSearch()
    signal requestOpenLightbox(int index)
    signal requestContextAction(string action, var payload)

    property int selectedCardIndex: viewport.selectedIndex
    property int selectedCount: viewport.selectedCount
    property int selectionVersion: viewport.selectionVersion
    readonly property bool marqueeActive: viewport.marqueeActive
    readonly property bool scrolling: viewport.scrolling
    property var selectedAssetIds: []
    property string selectedCardImage: ""
    property string selectedCardTitle: qsTr("未选中素材")
    property string selectedCardDims: "—"
    property string selectedCardFormat: "—"
    property int selectedCardRating: 0
    property int ctrlWheelFallbackAccum: 0
    property bool suppressNextSelectionPredecode: false
    property int layoutUpdateTick: 0

    readonly property bool hasSubfolders: LibraryController.currentSubfolderCount > 0
    readonly property real baseTopPadding: galleryRoot.topSafeInset + (topBanners.visible ? (topBanners.implicitHeight + 8) : 0)
    readonly property bool hasInfoBanner: LibraryController.activeSection === "trash"
        || LibraryController.similarActive || LibraryController.searchActive
        || LibraryController.activeTagIds.length > 0 || LibraryController.minRating > 0
        || LibraryController.snapshotTruncated
    readonly property bool hasStatusBanner: galleryRoot.hasInfoBanner || LibraryController.offlineRootCount > 0

    function applyGalleryZoomSteps(steps: int): void {
        if (steps === 0) return
        const nextCols = Math.max(2, Math.min(12, AppShellController.galleryColumns - steps))
        if (nextCols === AppShellController.galleryColumns) return
        const scrollRatio = viewport.maxScrollY > 0 ? (viewport.scrollY / viewport.maxScrollY) : 0
        AppShellController.galleryColumns = nextCols
        if (scrollRatio > 0) Qt.callLater(() => viewport.scrollToRatio(scrollRatio))
    }

    function clearSelection(): void { viewport.clearSelection() }
    function selectAll(): void { viewport.selectAll() }
    function scrollToAndSelectIndex(idx: int): void { viewport.scrollToIndex(idx) }
    function scrollToAndSelectIndexSilent(idx: int): void {
        galleryRoot.suppressNextSelectionPredecode = true
        selectionPredecodeTimer.stop()
        viewport.scrollToIndex(idx)
        galleryRoot.suppressNextSelectionPredecode = false
    }
    function openExportDialog(ids: var): void { assetCtxMenu.openExportPicker(ids) }

    function cardMediaRectIn(idx: int, targetItem: Item): var {
        if (!targetItem || idx < 0 || !galleryRoot.visible || viewport.width <= 1 || viewport.height <= 1) return null
        const r = viewport.cardRect(idx)
        if (!r || Number(r.w) <= 4 || Number(r.h) <= 4) return null
        const localX = Number(r.x) + 1
        const localY = Number(r.y) + viewport.topPadding - viewport.scrollY + 1
        const footerH = AppShellController.showCardMeta ? 50.0 : 0.0
        const mediaW = Math.max(4, Number(r.w) - 2)
        const mediaH = Math.max(4, Number(r.h) - footerH - (footerH > 0 ? 1 : 2))
        if (localY + mediaH < -40 || localY > viewport.height + 40) return null
        const pt = viewport.mapToItem(targetItem, localX, localY)
        return { x: pt.x, y: pt.y, w: mediaW, h: mediaH }
    }

    function openSubfolderById(fid: string): void {
        if (!fid || fid.length === 0) return
        viewport.clearSelection()
        viewport.resetScrollOnNextLayout()
        LibraryController.openSubfolder(fid)
    }

    function syncSelectionState(): void {
        if (viewport.marqueeActive) return
        const idx = viewport.selectedIndex
        if (viewport.selectedCount <= 0 || idx < 0) {
            if (galleryRoot.selectedAssetIds.length > 0) galleryRoot.selectedAssetIds = []
            galleryRoot.selectedCardImage = ""
            galleryRoot.selectedCardTitle = qsTr("未选中素材")
            galleryRoot.selectedCardDims = "—"
            galleryRoot.selectedCardFormat = "—"
            galleryRoot.selectedCardRating = 0
            OrganizeController.clearAssetDetail()
            selectionPredecodeTimer.stop()
            return
        }
        const ids = LibraryController.assetIdsForIndices(viewport.selectedIndices)
        galleryRoot.selectedAssetIds = ids
        if (ids.length === 0) {
            galleryRoot.selectedCardImage = ""
            galleryRoot.selectedCardTitle = qsTr("未选中素材")
            galleryRoot.selectedCardDims = "—"
            galleryRoot.selectedCardFormat = "—"
            galleryRoot.selectedCardRating = 0
            OrganizeController.clearAssetDetail()
            selectionPredecodeTimer.stop()
            return
        }
        const meta = LibraryController.assetAt(idx)
        if (meta && meta.id) {
            galleryRoot.selectedCardImage = meta.thumbUrl || ""
            galleryRoot.selectedCardTitle = meta.fileName || ("#" + idx)
            galleryRoot.selectedCardDims = meta.dimensions || "—"
            //: 检查器「格式」一栏：素材所在的磁盘卷当前未连接；后面会接上扩展名
            galleryRoot.selectedCardFormat = meta.isOffline ? (qsTr("离线卷") + " · " + (meta.ext || "")) : (meta.ext || qsTr("图像"))
            galleryRoot.selectedCardRating = meta.rating !== undefined ? Number(meta.rating) : 0
        } else {
            galleryRoot.selectedCardRating = 0
        }
        if (ids.length === 1) {
            if (galleryRoot.detailLoadActive) OrganizeController.loadAssetDetail(ids[0])
        } else {
            OrganizeController.clearAssetDetail()
        }
        if (galleryRoot.suppressNextSelectionPredecode) {
            galleryRoot.suppressNextSelectionPredecode = false
            selectionPredecodeTimer.stop()
        } else {
            selectionPredecodeTimer.targetAssetId = ids[0]
            selectionPredecodeTimer.restart()
        }
    }

    function triggerLayout(immediate: bool): void {
        if (!galleryRoot.visible || viewport.width <= 100) { relayoutTimer.stop(); return }
        const targetW = (galleryRoot.inspectorTransitionActive && galleryRoot.pendingTransitionTargetWidth > 100)
            ? galleryRoot.pendingTransitionTargetWidth : viewport.width
        if (immediate) {
            relayoutTimer.stop()
            LibraryController.recomputeLayout(targetW, AppShellController.galleryColumns, AppShellController.activeViewMode, AppShellController.showCardMeta ? 50.0 : 0.0)
        } else {
            relayoutTimer.restart()
        }
    }

    function beginInspectorTransition(targetViewportWidth: real): void {
        if (!galleryRoot.visible || targetViewportWidth <= 100) return
        relayoutTimer.stop()
        galleryRoot.inspectorTransitionActive = true
        galleryRoot.pendingTransitionTargetWidth = targetViewportWidth
        const beforeTick = galleryRoot.layoutUpdateTick
        viewport.beginLayoutTransition()
        LibraryController.recomputeLayout(targetViewportWidth, AppShellController.galleryColumns, AppShellController.activeViewMode, AppShellController.showCardMeta ? 50.0 : 0.0)
        if (galleryRoot.layoutUpdateTick === beforeTick || !viewport.layoutTransitionActive) {
            viewport.finishLayoutTransition()
        }
    }

    function finishInspectorTransition(): void {
        viewport.finishLayoutTransition()
        galleryRoot.inspectorTransitionActive = false
        if (galleryRoot.visible && viewport.width > 100 && Math.abs(viewport.width - galleryRoot.pendingTransitionTargetWidth) > 1.5) {
            galleryRoot.triggerLayout(true)
        }
    }

    function statusBannerText(): string {
        const truncTip = LibraryController.snapshotTruncated
            //: 画廊状态条：结果太多只加载了一部分，%1 是已加载的数量，%2 是匹配的总数
            ? (" · " + qsTr("已加载 %1 / %2").arg(String(LibraryController.currentAssetCount)).arg(String(LibraryController.snapshotMatchedTotal)))
            : ""
        if (LibraryController.activeSection === "trash") return qsTr("回收站") + " · " + qsTr("%n 项", "", LibraryController.countTrashed) + truncTip
        if (LibraryController.similarActive) {
            const countStr = LibraryController.snapshotTruncated
                //: 画廊状态条：%1 是已加载的数量，%2 是匹配的总数
                ? qsTr("%1 / %2 项").arg(String(LibraryController.currentAssetCount)).arg(String(LibraryController.snapshotMatchedTotal))
                : qsTr("%n 项", "", LibraryController.currentAssetCount)
            if (LibraryController.similarMode === "visual-text")
                //: 画廊状态条上的搜索模式名：用文字描述按画面内容搜图
                return qsTr("视觉搜图") + " · " + LibraryController.similarLabel + " · " + countStr
            if (LibraryController.similarMode === "visual-image")
                //: 画廊状态条上的搜索模式名：拿一张图片去搜画面相近的图
                return qsTr("以图搜图") + " · " + LibraryController.similarLabel + " · " + countStr
            if (LibraryController.similarMode === "visual-similar")
                //: 画廊状态条上的搜索模式名：查找与某个素材画面内容相似的图
                return qsTr("视觉相似") + " · " + LibraryController.similarLabel + " · " + countStr
            //: 画廊状态条上的搜索模式名：查找与某个素材相似的图片
            return qsTr("相似图") + " · " + LibraryController.similarLabel + " · " + countStr
        }
        if (LibraryController.searchActive) {
            if (LibraryController.searchError.length > 0) return qsTr("语法错误：%1").arg(String(LibraryController.searchError))
            const scope = LibraryController.searchScopeLabel.length > 0 ? (LibraryController.searchScopeLabel + " · ") : ""
            const issueTip = LibraryController.searchIssues.length > 0 ? (" · " + qsTr("已忽略 %1").arg(String(LibraryController.searchIssues.join(/*: 并列的几条提示之间的分隔符。英语填分号加一个空格 */ qsTr("；"))))) : ""
            return scope + qsTr("%n 项", "", LibraryController.searchTotal) + issueTip + truncTip
        }
        if (LibraryController.minRating > 0) return "≥ " + LibraryController.minRating + "★ · " + qsTr("%n 项", "", LibraryController.currentAssetCount) + truncTip
        //: 画廊状态条：当前按标签筛选；%n 是选中的标签个数，%1 是匹配方式「且」或「或」
        if (LibraryController.activeTagIds.length > 0) return qsTr("标签 (%n · %1)", "", LibraryController.activeTagIds.length).arg(String(LibraryController.tagMatchMode === "and"
            //: 多标签筛选的匹配方式：素材要同时带有所有选中的标签（AND）
            ? qsTr("且")
            //: 多标签筛选的匹配方式：素材带有任意一个选中的标签即可（OR）
            : qsTr("或"))) + " · " + qsTr("%n 项", "", LibraryController.currentAssetCount) + truncTip
        //: 画廊状态条：%1 是已加载的数量，%2 是匹配的总数
        return qsTr("已加载 %1 / %2 项").arg(String(LibraryController.currentAssetCount)).arg(String(LibraryController.snapshotMatchedTotal))
    }

    // 视图感知的离散量化显示边长（与退避动画解耦冻结，按 1/0.72 短边下限反推名义桶，杜绝 1:1 网格与竖图欠采样发糊）
    property int galleryThumbEdge: 0
    Binding {
        target: galleryRoot
        property: "galleryThumbEdge"
        when: !galleryRoot.inspectorTransitionActive && !galleryRoot.transitionFrozen && viewport.width > 100
        restoreMode: Binding.RestoreNone
        value: {
            const cols = Math.max(1, AppShellController.galleryColumns)
            const gap = cols >= 7 ? 10 : 14
            const colW = Math.max(64, (viewport.width - (cols - 1) * gap) / cols)
            const dpr = AppShellController.windowDpr
            const mode = AppShellController.activeViewMode
            // adaptive 等高行下基准行高封顶 340 逻辑像素（横图物理短边）；grid/masonry 下单列宽即方图/竖图物理短边
            const baseShortPhys = (mode === "adaptive" ? Math.min(340, colW) : colW) * dpr
            const qualityHeadroom = AppShellController.thumbMode === "quality" ? 1.15 : 1.0
            const reqNominal = (baseShortPhys / 0.72) * qualityHeadroom
            const bucket = AppShellController.recommendedThumbBucket
            let edge = 768
            if (reqNominal <= 384) edge = 384
            else if (reqNominal <= 512) edge = 512
            return edge >= bucket ? 0 : edge
        }
    }
    onGalleryThumbEdgeChanged: LibraryController.displayThumbEdge = galleryRoot.galleryThumbEdge

    Component.onCompleted: {
        LibraryController.displayThumbEdge = galleryRoot.galleryThumbEdge
        galleryRoot.triggerLayout(true)
    }
    onVisibleChanged: galleryRoot.visible ? galleryRoot.triggerLayout(true) : relayoutTimer.stop()
    onGalleryPausedChanged: if (galleryPaused) selectionPredecodeTimer.stop()
    onDetailLoadActiveChanged: {
        if (galleryRoot.detailLoadActive && galleryRoot.selectedAssetIds.length === 1) {
            const targetId = String(galleryRoot.selectedAssetIds[0])
            if (OrganizeController.activeDetailAssetId !== targetId) {
                OrganizeController.loadAssetDetail(targetId)
            }
        }
    }

    Connections {
        target: AppShellController
        function onGalleryColumnsChanged(): void { galleryRoot.triggerLayout(true) }
        function onActiveViewModeChanged(): void { galleryRoot.triggerLayout(true) }
        function onShowCardMetaChanged(): void { galleryRoot.triggerLayout(true) }
    }

    Connections {
        target: LibraryController
        function onFilterChanged(): void { viewport.clearSelection(); viewport.resetScrollOnNextLayout() }
        function onLayoutUpdated(): void { galleryRoot.layoutUpdateTick += 1 }
        function onSnapshotChanged(): void {
            if (viewport.selectedIndex >= LibraryController.currentAssetCount) viewport.clearSelection()
            galleryRoot.triggerLayout(true)
            galleryRoot.syncSelectionState()
        }
        function onSingleCardDataChanged(itemIndex: int): void { if (itemIndex === galleryRoot.selectedCardIndex) galleryRoot.syncSelectionState() }
    }

    Connections {
        target: OrganizeController
        function onAssetsRemoved(removedIds: var, mode: string): void {
            if (mode === "restore" || !removedIds || removedIds.length === 0 || galleryRoot.selectedAssetIds.length === 0) return
            for (let i = 0; i < galleryRoot.selectedAssetIds.length; ++i) {
                if (removedIds.indexOf(galleryRoot.selectedAssetIds[i]) >= 0) {
                    viewport.clearSelection()
                    return
                }
            }
        }
    }

    Timer { id: relayoutTimer; interval: 16; repeat: false; onTriggered: galleryRoot.triggerLayout(true) }
    Timer {
        id: selectionPredecodeTimer
        property string targetAssetId: ""
        interval: 45; repeat: false
        onTriggered: if (targetAssetId.length > 0 && !galleryRoot.galleryPaused) TransferController.preloadGallerySelection(targetAssetId)
    }

    Component {
        id: galleryCardComp
        MasonryCardItem {
            galleryActive: galleryRoot.visible
            galleryPaused: galleryRoot.galleryPaused
            displayThumbEdge: galleryRoot.galleryThumbEdge
            gridLutSource: galleryGridLutTex
            gridLutEnabled: ColorController.gridLutActive
        }
    }

    Image {
        id: galleryGridLutTex
        width: 1089; height: 33; z: -20; opacity: 0.001
        visible: ColorController.gridLutActive
        asynchronous: true; cache: false; smooth: true; mipmap: false
        source: ColorController.gridLutActive ? ColorController.gridLutUrl : ""
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.windowGlassActive ? "transparent" : Theme.bgCanvas
        Behavior on color { ColorAnimation { duration: Theme.animNormal } }
    }

    FolderCardAtlas {
        id: folderCardAtlas
        active: galleryRoot.hasSubfolders && galleryRoot.visible && subfolderSection.visible
        Binding on cardWidth {
            value: subfolderSection.cardWidth
            when: !galleryRoot.inspectorTransitionActive && !galleryRoot.transitionFrozen
            restoreMode: Binding.RestoreNone
        }
    }

    // 空白区域 Ctrl+滚轮缩放兜底
    MouseArea {
        anchors.fill: parent; z: -1; acceptedButtons: Qt.NoButton
        onWheel: (wheel) => {
            if ((wheel.modifiers & Qt.ControlModifier) !== 0) {
                const dy = wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : (wheel.pixelDelta.y * 2)
                if (dy !== 0) {
                    if ((galleryRoot.ctrlWheelFallbackAccum > 0 && dy < 0) || (galleryRoot.ctrlWheelFallbackAccum < 0 && dy > 0)) galleryRoot.ctrlWheelFallbackAccum = 0
                    galleryRoot.ctrlWheelFallbackAccum += dy
                    const steps = Math.trunc(galleryRoot.ctrlWheelFallbackAccum / 120)
                    if (steps !== 0) { galleryRoot.ctrlWheelFallbackAccum -= steps * 120; galleryRoot.applyGalleryZoomSteps(steps) }
                    wheel.accepted = true
                    return
                }
            }
            galleryRoot.ctrlWheelFallbackAccum = 0
            wheel.accepted = false
        }
    }

    // 全高穿透滚动虚拟瀑布流视口（交由外层 galleryRoot 统一裁切，左右保留 14px 阴影呼吸区避免首末列卡片投影被裁）
    MasonryViewportItem {
        id: viewport
        objectName: "galleryViewport"
        clip: false
        anchors { top: parent.top; bottom: parent.bottom; left: parent.left; right: parent.right; leftMargin: 14; rightMargin: 14 }
        visible: LibraryController.currentAssetCount > 0 || galleryRoot.hasSubfolders
        controller: LibraryController
        cardDelegate: galleryCardComp
        overscan: 360
        displayThumbEdge: galleryRoot.galleryThumbEdge
        topPadding: 0
        Binding {
            target: viewport
            property: "topPadding"
            value: galleryRoot.baseTopPadding + (galleryRoot.hasSubfolders ? (subfolderSection.estimatedHeight + 14) : 0)
            when: !galleryRoot.inspectorTransitionActive
            restoreMode: Binding.RestoreNone
        }
        bottomPadding: galleryRoot.bottomSafeInset
        layoutTransitionProgress: galleryRoot.inspectorTransitionProgress

        onFastScrollingChanged: AppShellController.galleryFastScrolling = viewport.fastScrolling
        onScrollYChanged: {
            if (galleryRoot.inspectorTransitionActive) return
            if (LibraryController.hasMoreAssets && !LibraryController.loadingMoreAssets
                && viewport.maxScrollY > 0 && (viewport.maxScrollY - viewport.scrollY) < 1800) {
                LibraryController.loadMoreAssets()
            }
        }
        Component.onDestruction: AppShellController.galleryFastScrolling = false
        onWidthChanged: if (galleryRoot.visible && viewport.width > 100 && !galleryRoot.inspectorTransitionActive) galleryRoot.triggerLayout(LibraryController.currentAssetCount === 0)
        onSelectionChanged: galleryRoot.syncSelectionState()
        onMarqueeActiveChanged: if (!viewport.marqueeActive) galleryRoot.syncSelectionState()
        onCardDragStarted: (indices, sx, sy, gx, gy) => {
            const ids = LibraryController.assetIdsForIndices(indices)
            viewport.adoptNativeCardDrag()
            if (ids.length > 0) TransferController.startGalleryCardDrag(ids, viewport)
        }
        onCardDragMoved: (sx, sy, gx, gy) => OrganizeController.updateCardDragAt(sx, sy, gx, gy)
        onCardDragFinished: (sx, sy, gx, gy) => { OrganizeController.updateCardDragAt(sx, sy, gx, gy); OrganizeController.finishCardDrag() }
        onCardDragCancelled: OrganizeController.cancelCardDrag()
        onCardDoubleClicked: (idx) => galleryRoot.requestOpenLightbox(idx)
        onZoomWheelRequested: (steps) => galleryRoot.applyGalleryZoomSteps(steps)
        onCardContextMenuRequested: (hitIdx, lx, ly, sx, sy) => {
            if (galleryRoot.galleryPaused) return
            galleryRoot.syncSelectionState()
            assetCtxMenu.openForSelection(viewport, lx, ly, hitIdx, galleryRoot.selectedAssetIds)
        }

        SubfolderGridSection {
            id: subfolderSection
            visible: galleryRoot.hasSubfolders && (galleryRoot.baseTopPadding - viewport.scrollY + subfolderSection.estimatedHeight) > -240
            x: 0; y: galleryRoot.baseTopPadding - viewport.scrollY; width: viewport.width; z: 500
            viewportScrollY: viewport.scrollY; viewportHeight: viewport.height; sectionBaseY: galleryRoot.baseTopPadding
            scrolling: viewport.scrolling; transitionFrozen: galleryRoot.inspectorTransitionActive || galleryRoot.transitionFrozen
            galleryActive: galleryRoot.visible; folderAtlas: folderCardAtlas
            subfolders: LibraryController.currentSubfolders; assetCount: LibraryController.currentAssetCount
            onOpenSubfolder: (fid) => galleryRoot.openSubfolderById(fid)
            onSubfolderContextMenuRequested: (fid, fname, fcolor, anchorItem, lx, ly) => {
                if (galleryRoot.galleryPaused) return
                subfolderCtxMenu.targetFolderId = fid
                subfolderCtxMenu.targetFolderName = fname
                subfolderCtxMenu.targetFolderColor = fcolor || ""
                subfolderCtxMenu.popup(anchorItem, lx, ly)
            }
        }

        Rectangle {
            z: 1000; visible: viewport.marqueeActive
            x: viewport.marqueeRect.x; y: viewport.marqueeRect.y; width: viewport.marqueeRect.width; height: viewport.marqueeRect.height
            radius: Theme.radiusXs; color: Theme.accentSoft; border.width: 1; border.color: Theme.accent
        }
    }

    // 顶部精简状态横幅
    ColumnLayout {
        id: topBanners
        visible: galleryRoot.hasStatusBanner
        anchors { top: parent.top; left: parent.left; right: parent.right; topMargin: galleryRoot.topSafeInset; leftMargin: 14; rightMargin: 14 }
        spacing: 6; z: 10

        OfflineBanner { Layout.fillWidth: true }

        Rectangle {
            Layout.fillWidth: true; implicitHeight: 34; visible: galleryRoot.hasInfoBanner
            radius: Math.round(implicitHeight * 0.5); color: Theme.glassPopover; border.width: 1
            border.color: LibraryController.searchError.length > 0 ? Theme.statusError : (LibraryController.searchIssues.length > 0 ? Theme.statusBusy : Theme.borderSubtle)
            Behavior on color { ColorAnimation { duration: Theme.animNormal } }

            RowLayout {
                anchors { fill: parent; leftMargin: 14; rightMargin: 8 }
                spacing: 8

                MText {
                    Layout.fillWidth: true
                    text: galleryRoot.statusBannerText()
                    color: LibraryController.searchError.length > 0 ? Theme.statusError : (LibraryController.searchIssues.length > 0 ? Theme.statusBusy : Theme.textSecondary)
                    fontSize: Theme.fontSizeXs; tabularNums: true; elideRight: true
                }
                MButton {
                    visible: LibraryController.hasMoreAssets
                    enabled: !LibraryController.loadingMoreAssets
                    text: {
                        if (LibraryController.loadingMoreAssets) return qsTr("加载中…")
                        if (LibraryController.similarActive) {
                            const rem = LibraryController.similarRemainingCount
                            //: 「加载更多」按钮：相似图结果里还没加载的剩余数量
                            return (rem > 0 && rem < 500) ? qsTr("剩余 %n", "", rem) : "+500"
                        }
                        return qsTr("加载更多")
                    }
                    compact: true; pill: true; variant: "ghost"
                    onClicked: LibraryController.loadMoreAssets()
                }
                MButton { visible: LibraryController.searchActive && LibraryController.activeSection !== "smart" && LibraryController.searchError.length === 0 && !LibraryController.readOnly; text: qsTr("存为智能文件夹"); compact: true; pill: true; variant: "ghost"; onClicked: galleryRoot.requestSaveSmartFolder(LibraryController.activeSearchQuery) }
                MButton {
                    visible: LibraryController.similarActive
                    //: 画廊状态条上的按钮：清除当前的搜索 / 相似图 / 星级 / 标签筛选
                    text: qsTr("清除")
                    compact: true; pill: true; variant: "ghost"
                    onClicked: {
                        if (LibraryController.similarMode === "visual-text") galleryRoot.requestClearSearch()
                        else LibraryController.clearSimilarFilter()
                    }
                }
                MButton { visible: LibraryController.searchActive && !LibraryController.similarActive; text: qsTr("清除"); compact: true; pill: true; variant: "ghost"; onClicked: galleryRoot.requestClearSearch() }
                MButton { visible: !LibraryController.searchActive && !LibraryController.similarActive && LibraryController.minRating > 0; text: qsTr("清除"); compact: true; pill: true; variant: "ghost"; onClicked: LibraryController.setMinRating(0) }
                MButton { visible: !LibraryController.searchActive && !LibraryController.similarActive && LibraryController.activeTagIds.length > 0; text: qsTr("清除"); compact: true; pill: true; variant: "ghost"; onClicked: LibraryController.clearTagFilters() }
            }
        }
    }

    // 右侧丝滑呼吸滚动条
    Rectangle {
        id: track
        visible: (LibraryController.currentAssetCount > 0 || galleryRoot.hasSubfolders) && viewport.maxScrollY > 1
        anchors { top: parent.top; bottom: parent.bottom; right: parent.right; topMargin: galleryRoot.topSafeInset; bottomMargin: 20; rightMargin: 3 }
        width: 10; radius: 5; color: "transparent"; z: 12

        readonly property real totalVirtualH: viewport.maxScrollY + viewport.height
        readonly property real thumbH: totalVirtualH > 0 ? Math.max(36, Math.min(height, height * (viewport.height / totalVirtualH))) : height
        readonly property real maxThumbY: Math.max(1, height - thumbH)
        readonly property real ratio: viewport.maxScrollY > 0 ? (viewport.scrollY / viewport.maxScrollY) : 0
        readonly property bool hot: dragArea.pressed || dragArea.containsMouse

        Rectangle {
            anchors.right: parent.right; anchors.rightMargin: 2
            width: track.hot ? 6 : 4
            height: track.thumbH; y: track.ratio * track.maxThumbY
            radius: width * 0.5
            color: dragArea.pressed ? Theme.accent : (dragArea.containsMouse ? Theme.textSecondary : Theme.textMuted)
            opacity: track.hot ? 0.88 : (viewport.scrolling ? 0.55 : 0.25)
            Behavior on width { NumberAnimation { duration: Theme.animMicro; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
            Behavior on color { ColorAnimation { duration: Theme.animMicro } }
        }
        MouseArea {
            id: dragArea
            anchors.fill: parent; hoverEnabled: true
            function jump(my: real): void { viewport.scrollToRatio(Math.max(0, Math.min(1, (my - track.thumbH * 0.5) / track.maxThumbY))) }
            onPressed: (m) => { viewport.setScrollbarDragging(true); jump(m.y) }
            onPositionChanged: (m) => { if (pressed) jump(m.y) }
            onReleased: viewport.setScrollbarDragging(false)
            onCanceled: viewport.setScrollbarDragging(false)
        }
    }

    // 雕塑感极简空态（区分筛选无结果、回收站为空、空素材库，提供直达恢复动作）
    ColumnLayout {
        id: emptyStateCol
        readonly property bool isFilterEmpty: LibraryController.libraryOpen
            && LibraryController.activeSection !== "trash"
            && (LibraryController.searchActive || LibraryController.similarActive
                || LibraryController.activeTagIds.length > 0 || LibraryController.minRating > 0
                || LibraryController.activeFacetCount > 0)
        anchors.centerIn: parent
        visible: LibraryController.currentAssetCount === 0 && !galleryRoot.hasSubfolders
        spacing: Theme.spacingMd

        Rectangle {
            Layout.alignment: Qt.AlignHCenter
            implicitWidth: 52; implicitHeight: 52; radius: Math.round(implicitHeight * 0.5)
            color: Theme.bgSurfaceSubtle
            MIcon {
                anchors.centerIn: parent
                name: LibraryController.activeSection === "trash" ? "trash"
                    : (emptyStateCol.isFilterEmpty ? "search" : "all")
                size: 22; color: Theme.textMuted
            }
        }

        MText {
            Layout.alignment: Qt.AlignHCenter
            text: !LibraryController.libraryOpen ? qsTr("尚未打开素材库")
                : (LibraryController.activeSection === "trash" ? qsTr("回收站为空")
                    : (emptyStateCol.isFilterEmpty ? qsTr("暂无匹配素材")
                        : (LibraryController.activeSection === "all" ? qsTr("拖入图片开始整理") : qsTr("此分类暂无素材"))))
            color: Theme.textPrimary; fontSize: Theme.fontSizeXl; fontWeight: Theme.weightEmphasis
        }

        MText {
            Layout.alignment: Qt.AlignHCenter
            visible: emptyStateCol.isFilterEmpty
            text: qsTr("可尝试放宽关键词、星级或颜色筛选条件")
            color: Theme.textMuted; fontSize: Theme.fontSizeSm
        }

        RowLayout {
            Layout.alignment: Qt.AlignHCenter; spacing: Theme.spacingSm
            visible: LibraryController.activeSection !== "trash" && emptyStateCol.isFilterEmpty
            MButton {
                text: qsTr("清除全部筛选")
                variant: "primary"; pill: true
                onClicked: {
                    galleryRoot.requestClearSearch()
                    LibraryController.resetAllFilters()
                }
            }
        }

        RowLayout {
            Layout.alignment: Qt.AlignHCenter; spacing: Theme.spacingSm
            visible: LibraryController.activeSection !== "trash" && !emptyStateCol.isFilterEmpty
            MButton { text: qsTr("导入素材"); variant: "primary"; pill: true; onClicked: galleryRoot.openImportModal() }
            MButton { text: qsTr("粘贴 (Ctrl+V)"); pill: true; enabled: LibraryController.libraryOpen && !LibraryController.readOnly; onClicked: ImportController.pasteFromClipboard() }
        }
    }

    AssetContextMenu {
        id: assetCtxMenu
        onRequestOpenLightbox: (idx) => galleryRoot.requestOpenLightbox(idx)
        onRequestCompare: (ids) => galleryRoot.requestContextAction("compare", ids)
        onRequestPinnedPreview: (aid) => galleryRoot.requestContextAction("pin", aid)
        onRequestEditTags: (ids) => galleryRoot.requestContextAction("editTags", ids)
        onRequestRename: (ids) => galleryRoot.requestContextAction("rename", ids)
        onRequestConvertFormat: (ids, fmt) => galleryRoot.requestContextAction("convertFormat", { ids: ids, format: fmt })
        onRequestBoardRefs: (aid) => galleryRoot.requestContextAction("boardRefs", aid)
        onRequestCreateBoardForAssets: (ids) => galleryRoot.requestContextAction("createBoard", ids)
        onRequestSystemTrashConfirm: (ids) => galleryRoot.requestContextAction("sysTrash", ids)
        onRequestRelocateOffline: galleryRoot.requestContextAction("relocate", "")
        onRequestClearSelection: galleryRoot.clearSelection()
    }

    FolderDialog {
        id: subfolderExportDirDialog
        property string targetFolderId: ""
        property string targetFolderName: ""
        title: targetFolderName.length > 0 ? qsTr("选择「%1」的导出目标目录").arg(String(targetFolderName)) : qsTr("选择文件夹导出目标目录")
        onAccepted: if (targetFolderId.length > 0) OrganizeController.exportFolder(targetFolderId, selectedFolder.toString())
    }

    FileDialog {
        id: subfolderExportPackDialog
        property string targetFolderId: ""
        property string targetFolderName: ""
        title: targetFolderName.length > 0 ? qsTr("导出「%1」为素材包 (.miaopack)").arg(String(targetFolderName)) : qsTr("导出文件夹为素材包 (.miaopack)")
        fileMode: FileDialog.SaveFile
        defaultSuffix: "miaopack"
        //: 文件对话框的类型筛选项；括号里的 (*.miaopack)、(*) 是匹配模式，必须原样保留
        nameFilters: [qsTr("MiaoPic 素材包 (*.miaopack)"), qsTr("所有文件 (*)")]
        onAccepted: if (targetFolderId.length > 0) OrganizeController.exportFolderToPack(targetFolderId, selectedFile.toString(), targetFolderName)
    }

    FileDialog {
        id: subfolderImportPackDialog
        property string targetParentId: ""
        property string targetParentName: ""
        title: targetParentName.length > 0 ? qsTr("导入素材包到「%1」").arg(String(targetParentName)) : qsTr("导入素材包")
        fileMode: FileDialog.OpenFile
        //: 文件对话框的类型筛选项；括号里的 (*.miaopack)、(*) 是匹配模式，必须原样保留
        nameFilters: [qsTr("MiaoPic 素材包 (*.miaopack)"), qsTr("所有文件 (*)")]
        onAccepted: ImportController.importMiaoPack(selectedFile.toString(), targetParentId)
    }

    MContextMenu {
        id: subfolderCtxMenu
        autoFitWidth: true

        property string targetFolderId: ""
        property string targetFolderName: ""
        property string targetFolderColor: ""
        readonly property bool canWrite: LibraryController.libraryOpen && !LibraryController.readOnly

        MContextMenuItem { enabled: false; text: subfolderCtxMenu.targetFolderName }
        MContextSeparator {}
        MContextMenuItem { leadingIconName: "folder-open"; /*: 子文件夹卡片右键菜单项：进入这个文件夹 */ text: qsTr("打开"); onTriggered: galleryRoot.openSubfolderById(subfolderCtxMenu.targetFolderId) }
        MContextMenuItem { enabled: subfolderCtxMenu.canWrite; leadingIconName: "folder-plus"; text: qsTr("新建子文件夹"); onTriggered: if (subfolderCtxMenu.targetFolderId.length > 0) galleryRoot.requestContextAction("createSubfolder", subfolderCtxMenu.targetFolderId) }
        MContextMenuItem { enabled: subfolderCtxMenu.canWrite; leadingIconName: "edit"; text: qsTr("重命名"); onTriggered: if (subfolderCtxMenu.targetFolderId.length > 0) galleryRoot.requestContextAction("renameSubfolder", { id: subfolderCtxMenu.targetFolderId, name: subfolderCtxMenu.targetFolderName }) }
        FolderMoveSubMenu {
            menuVisible: subfolderCtxMenu.targetFolderId.length > 0
            enabled: subfolderCtxMenu.canWrite
            sourceFolderId: subfolderCtxMenu.targetFolderId
        }
        MContextMenuItem {
            enabled: subfolderCtxMenu.canWrite && !ImportController.importing; leadingIconName: "package"; text: qsTr("导入素材包 (子文件夹)…")
            onTriggered: if (subfolderCtxMenu.targetFolderId.length > 0) { subfolderImportPackDialog.targetParentId = subfolderCtxMenu.targetFolderId; subfolderImportPackDialog.targetParentName = subfolderCtxMenu.targetFolderName; subfolderImportPackDialog.open() }
        }
        MContextMenuItem {
            enabled: LibraryController.libraryOpen; leadingIconName: "export"; text: qsTr("导出文件夹…")
            onTriggered: if (subfolderCtxMenu.targetFolderId.length > 0) { subfolderExportDirDialog.targetFolderId = subfolderCtxMenu.targetFolderId; subfolderExportDirDialog.targetFolderName = subfolderCtxMenu.targetFolderName; subfolderExportDirDialog.open() }
        }
        MContextMenuItem {
            enabled: LibraryController.libraryOpen && !OrganizeController.exporting; leadingIconName: "package"; text: qsTr("导出为素材包…")
            onTriggered: if (subfolderCtxMenu.targetFolderId.length > 0) {
                subfolderExportPackDialog.targetFolderId = subfolderCtxMenu.targetFolderId
                subfolderExportPackDialog.targetFolderName = subfolderCtxMenu.targetFolderName
                const suggested = OrganizeController.suggestedPackSaveUrl(subfolderCtxMenu.targetFolderName)
                if (suggested.toString().length > 0) subfolderExportPackDialog.selectedFile = suggested
                subfolderExportPackDialog.open()
            }
        }
        MContextMenuItem { danger: true; enabled: subfolderCtxMenu.canWrite; leadingIconName: "ungroup"; text: qsTr("解散文件夹"); onTriggered: if (subfolderCtxMenu.targetFolderId.length > 0) OrganizeController.requestDissolveFolder(subfolderCtxMenu.targetFolderId) }
        MContextSeparator {}
        FolderColorMenuRow {
            writable: subfolderCtxMenu.canWrite; currentColor: subfolderCtxMenu.targetFolderColor
            onColorSelected: (hex) => { subfolderCtxMenu.close(); if (subfolderCtxMenu.targetFolderId.length > 0) OrganizeController.setFolderColor(subfolderCtxMenu.targetFolderId, hex) }
            onCustomColorRequested: {
                const payload = { id: subfolderCtxMenu.targetFolderId, name: subfolderCtxMenu.targetFolderName, color: subfolderCtxMenu.targetFolderColor }
                subfolderCtxMenu.close()
                if (payload.id.length > 0) galleryRoot.requestContextAction("customFolderColor", payload)
            }
        }
        MContextSeparator {}
        MContextMenuItem { enabled: subfolderCtxMenu.canWrite; leadingIconName: "trash"; text: qsTr("删除文件夹(保留素材)"); onTriggered: if (subfolderCtxMenu.targetFolderId.length > 0) OrganizeController.deleteFolder(subfolderCtxMenu.targetFolderId) }
        MContextMenuItem { danger: true; enabled: subfolderCtxMenu.canWrite; text: qsTr("删除文件夹(删除素材)"); onTriggered: if (subfolderCtxMenu.targetFolderId.length > 0) OrganizeController.requestDeleteFolderWithAssets(subfolderCtxMenu.targetFolderId) }
    }

    ImportProgressBar { anchors { left: parent.left; bottom: parent.bottom; leftMargin: 16; bottomMargin: 70 } z: 25 }

    // 插件长耗时任务（如素材库转换）悬浮进度条
    Item {
        id: pluginProgressBar
        visible: PluginController.running && PluginController.progressMessage.length > 0
        anchors {
            left: parent.left
            bottom: parent.bottom
            leftMargin: 16
            bottomMargin: ImportController.barVisible ? 168 : 70
        }
        z: 25
        implicitWidth: 360
        implicitHeight: pluginProgCol.implicitHeight + 20

        GlassSurface {
            anchors.fill: parent
            enableBackdropBlur: false
            tintColor: Theme.bgPopover
            borderColor: Theme.accentRing
            cornerRadius: Theme.radiusCard
            enableShadow: true
            enableHighlight: true
            shadowOffsetY: Theme.isDark ? 8.0 : 6.0
            shadowBlur: Theme.isDark ? 18.0 : 14.0
        }

        ColumnLayout {
            id: pluginProgCol
            anchors.fill: parent
            anchors.margins: 10
            spacing: 6

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                MText {
                    Layout.fillWidth: true
                    text: PluginController.progressPercent >= 0
                        ? qsTr("插件任务执行中 · %1%").arg(String(Math.round(PluginController.progressPercent)))
                        : qsTr("插件任务执行中…")
                    color: Theme.textEmphasis
                    fontSize: Theme.fontSizeSm
                    fontWeight: Theme.weightEmphasis
                    tabularNums: true
                    elideRight: true
                }
                MButton {
                    //: 插件任务进度条上的按钮：中止正在执行的插件任务
                    text: qsTr("中止")
                    compact: true
                    pill: true
                    variant: "danger"
                    onClicked: PluginController.cancelRunningAction()
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 5
                radius: 3
                color: Theme.bgTrack
                clip: true
                Rectangle {
                    anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                    width: PluginController.progressPercent >= 0
                        ? parent.width * (Math.min(100, Math.max(0, PluginController.progressPercent)) / 100.0)
                        : parent.width * 0.25
                    radius: 3
                    color: Theme.accent
                    Behavior on width { NumberAnimation { duration: Theme.animInstant; easing.type: Easing.OutCubic } }
                }
            }

            MText {
                Layout.fillWidth: true
                text: PluginController.progressMessage
                color: Theme.textSecondary
                fontSize: Theme.fontSizeXs
                elideRight: true
            }
        }
    }

    // 后台缩略图预生成轻胶囊
    Rectangle {
        visible: MediaLabController.thumbPregenActive && MediaLabController.thumbPregenTotal > 0 && !ImportController.barVisible
        anchors { left: parent.left; bottom: parent.bottom; leftMargin: 16; bottomMargin: 18 }
        z: 24; implicitWidth: Math.min(260, pregenPillRow.implicitWidth + 22); implicitHeight: 30; radius: 15
        color: pregenPillHover.containsMouse ? Theme.bgElevated : Theme.glassPopover
        border.width: 1; border.color: pregenPillHover.containsMouse ? Theme.accentRing : Theme.borderHud; clip: true
        Behavior on color { ColorAnimation { duration: Theme.animFast } }

        RowLayout {
            id: pregenPillRow
            anchors.centerIn: parent; spacing: 7
            Rectangle { implicitWidth: 6; implicitHeight: 6; radius: 3; color: MediaLabController.thumbPregenPaused ? Theme.statusBusy : Theme.accent }
            MText {
                text: MediaLabController.thumbPregenPaused
                    //: 后台缩略图预生成已暂停时的进度胶囊：%1 是已完成数，%2 是总数
                    ? qsTr("已暂停 %1/%2").arg(String(MediaLabController.thumbPregenDone)).arg(String(MediaLabController.thumbPregenTotal))
                    //: 后台缩略图预生成的进度胶囊：%1 是已完成数，%2 是总数
                    : qsTr("缩略图 %1/%2").arg(String(MediaLabController.thumbPregenDone)).arg(String(MediaLabController.thumbPregenTotal))
                color: Theme.textSecondary; fontSize: Theme.fontSizeXs; fontFamily: Theme.fontMono; elideRight: true
            }
        }
        Rectangle {
            anchors { left: parent.left; bottom: parent.bottom }
            height: 2; width: parent.width * MediaLabController.thumbPregenRatio
            color: MediaLabController.thumbPregenPaused ? Theme.statusBusy : Theme.accent
            Behavior on width { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
        }
        MouseArea { id: pregenPillHover; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: galleryRoot.openPerformanceSettings() }
        MTooltip { visible: pregenPillHover.containsMouse; text: qsTr("性能与缓存设置") }
    }

    DropArea {
        id: dropArea
        anchors.fill: parent; z: 40
        onEntered: (drag) => {
            if (TransferController.externalDragActive || drag.formats.indexOf("application/x-miaopic-asset-ids") >= 0) {
                drag.accepted = false
                return
            }
            if (drag.hasUrls) drag.acceptProposedAction()
            else drag.accepted = false
        }
        onDropped: (drop) => {
            if (TransferController.externalDragActive || drop.formats.indexOf("application/x-miaopic-asset-ids") >= 0) {
                drop.accepted = false
                return
            }
            if (drop.hasUrls) { ImportController.importUrls(drop.urls); drop.acceptProposedAction() }
        }
    }

    Rectangle {
        anchors { fill: parent; margins: 14; topMargin: galleryRoot.topSafeInset }
        z: 39; visible: dropArea.containsDrag; radius: Theme.radiusInspector
        color: Theme.accentSoft; border { width: 2; color: Theme.accent }
        MText {
            anchors.centerIn: parent
            //: 把文件拖进画廊时的提示；%1 是当前的导入方式（本地索引 / 托管复制）
            text: qsTr("松开导入（%1）").arg(String(ImportController.importMode === "indexed"
                //: 导入方式名：文件留在原位置，只在素材库里建立索引
                ? qsTr("本地索引")
                //: 导入方式名：把文件复制到素材库目录里统一管理
                : qsTr("托管复制")))
            color: Theme.textPrimary; fontSize: Theme.fontSizeLg; fontWeight: Theme.weightEmphasis
        }
    }
}
