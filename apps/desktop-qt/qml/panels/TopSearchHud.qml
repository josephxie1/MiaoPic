// TopSearchHud.qml — Atelier 52px 通栏磨砂架构顶栏（左：侧栏/历史/焦点标题 | 中：胶囊检索+快筛 | 右：工具+明暗切换+窗控）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

Item {
    id: hudRoot

    property Item backdropSource: null
    property Item windowRoot: null
    property bool scrollThrottled: false
    property bool backdropFrozen: false

    signal omniSubmitted(string query)
    signal omniSaveSmartFolder(string query)
    signal resetBreadcrumb()
    signal openCommandPalette()

    readonly property bool omniFocused: omniBar.inputFocused
    readonly property string omniPendingText: omniBar.pendingText
    readonly property string omniFullQuery: omniBar.fullQueryText()
    readonly property real omniSceneX: {
        const _d = hudRoot.x + hudRoot.width + omniBar.x + omniBar.width
        return (_d !== _d || !hudRoot.windowRoot) ? (hudRoot.x + omniBar.x) : omniBar.mapToItem(hudRoot.windowRoot, 0, 0).x
    }
    readonly property real omniSceneY: {
        const _d = hudRoot.y + hudRoot.height + omniBar.y + omniBar.height
        return (_d !== _d || !hudRoot.windowRoot) ? (hudRoot.y + hudRoot.height) : (omniBar.mapToItem(hudRoot.windowRoot, 0, 0).y + omniBar.height)
    }
    readonly property real omniBarWidth: omniBar.width

    readonly property bool isFiltered: AppShellController.activePage !== "gallery"
        || LibraryController.activeSection !== "all" || LibraryController.minRating > 0
        || LibraryController.activeTagIds.length > 0 || LibraryController.searchActive || LibraryController.similarActive

    readonly property var sectionLabels: ({
        smart: qsTr("智能文件夹"),
        //: 顶栏的当前视图标题：还没放进任何文件夹的素材
        orphans: qsTr("未分类"),
        //: 顶栏的当前视图标题：还没打任何标签的素材
        untagged: qsTr("未打标"),
        trash: qsTr("回收站")
    })
    readonly property string breadcrumbText: {
        if (AppShellController.activePage === "board") {
            const bn = BoardController.boardName === "新建情绪板" ? qsTr("新建白板") : BoardController.boardName
            return bn.length > 0 ? bn : qsTr("自由白板")
        }
        if (LibraryController.similarActive) {
            //: 顶栏的当前视图标题：用文字描述做视觉搜索得到的结果
            if (LibraryController.similarMode === "visual-text") return qsTr("视觉搜图")
            //: 顶栏的当前视图标题：拿一张图片去搜相似图得到的结果
            if (LibraryController.similarMode === "visual-image") return qsTr("以图搜图")
            //: 顶栏的当前视图标题：与库里某张素材视觉上相似的结果
            if (LibraryController.similarMode === "visual-similar") return qsTr("视觉相似")
            //: 顶栏的当前视图标题：相似图片结果（其它查找相似图的方式）
            return qsTr("相似图")
        }
        if (LibraryController.searchActive && LibraryController.activeSection !== "smart") return qsTr("检索结果")
        if (hudRoot.sectionLabels[LibraryController.activeSection]) return hudRoot.sectionLabels[LibraryController.activeSection]
        if (LibraryController.activeSection === "folder") {
            const _snapDep = LibraryController.totalFolderCount
            const name = LibraryController.folderNameById(LibraryController.activeFolderId)
            return (_snapDep >= 0 && name.length > 0) ? name : qsTr("文件夹")
        }
        if (LibraryController.minRating >= 5) return qsTr("五星精选")
        //: 顶栏的当前视图标题：按最低星级筛选，%1 是星数（1–4）
        if (LibraryController.minRating > 0) return qsTr("%1★ 以上").arg(String(LibraryController.minRating))
        if (LibraryController.activeTagIds.length > 0) return qsTr("标签筛选")
        return qsTr("全部素材")
    }

    function focusOmniBar(): void { omniBar.focusInput() }
    function blurOmniBar(): void { omniBar.blurInput() }
    function applyOmniHint(insertText: string): void { omniBar.applyHint(insertText) }
    function clearOmniBar(): void { omniBar.clearAll() }
    function openImageSearchPicker(): void { omniBar.openImageSearchPicker() }
    function runClipboardImageSearch(): void { omniBar.runClipboardImageSearch() }

    function syncHitTestRegions(): void {
        if (!hudRoot.windowRoot) return
        AppShellController.setTitleBarHeight(hudRoot.y + hudRoot.height + 2)
        const maxPos = captionButtons.maxButton.mapToItem(hudRoot.windowRoot, 0, 0)
        AppShellController.setMaximizeButtonRect(maxPos.x, maxPos.y, captionButtons.maxButton.width, captionButtons.maxButton.height)

        const items = [leftGroup, centerGroup, rightTools, captionButtons.minButton, captionButtons.closeButton]
        const sideW = AppShellController.sidebarCollapsed ? 0 : AppShellController.sidebarWidth
        const rects = sideW > 0 ? [{ x: 0, y: 0, w: sideW, h: hudRoot.height }] : []
        for (let i = 0; i < items.length; ++i) {
            const it = items[i]
            if (!it || !it.visible) continue
            const p = it.mapToItem(hudRoot.windowRoot, 0, 0)
            rects.push({ x: p.x, y: p.y, w: it.width, h: it.height })
        }
        AppShellController.setTitleBarInteractiveRects(rects)
    }

    component HudIconChip: Rectangle {
        id: chipBtn
        property string iconName: ""
        property string tip: ""
        property bool active: false
        property int badgeCount: 0
        signal triggered()

        implicitWidth: chipBtn.badgeCount > 0 ? 48 : 32
        implicitHeight: 32
        radius: 16
        antialiasing: true
        color: chipBtn.active ? Theme.accentSoft : (chipMouse.pressed ? Theme.bgPressed : (chipMouse.containsMouse ? Theme.bgHover : "transparent"))
        scale: chipMouse.pressed ? 0.92 : 1.0

        Behavior on color { ColorAnimation { duration: Theme.animMicro } }
        Behavior on scale { NumberAnimation { duration: Theme.animInstant; easing.type: Easing.OutCubic } }

        RowLayout {
            anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; bottom: parent.bottom }
            spacing: 4
            MIcon {
                Layout.alignment: Qt.AlignVCenter
                name: chipBtn.iconName; size: 16
                color: chipBtn.active ? Theme.accentText : (chipMouse.containsMouse ? Theme.textPrimary : Theme.textSecondary)
            }
            MText {
                visible: chipBtn.badgeCount > 0
                Layout.alignment: Qt.AlignVCenter
                text: String(chipBtn.badgeCount)
                color: Theme.accentText; fontSize: Theme.fontSizeXs; fontWeight: Theme.weightEmphasis; fontFamily: Theme.fontMono
            }
        }
        MouseArea { id: chipMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: chipBtn.triggered() }
        MTooltip { visible: chipMouse.containsMouse; text: chipBtn.tip }
    }

    implicitHeight: Theme.topHudHeight
    height: Theme.topHudHeight

    onXChanged: syncTimer.restart()
    onYChanged: syncTimer.restart()
    onWidthChanged: syncTimer.restart()
    Component.onCompleted: syncTimer.restart()

    Connections {
        target: AppShellController
        function onWindowStateChanged(): void { syncTimer.restart() }
        function onSidebarChanged(): void { syncTimer.restart() }
    }

    Timer { id: syncTimer; interval: 35; repeat: false; onTriggered: hudRoot.syncHitTestRegions() }

    // 通栏半透明高强磨砂顶栏（底下无内容时维持原着色，滚动出现文件夹/缩略图时逐像素提高透明度、消除闷灰）
    GlassSurface {
        objectName: "topSearchGlass"
        anchors.fill: parent
        backdropSource: hudRoot.backdropSource
        throttleActive: hudRoot.scrollThrottled
        freezeBackdrop: hudRoot.backdropFrozen
        tintColor: Theme.glassHeader
        adaptiveContentTint: true
        contentTintColor: Theme.glassHeaderContent
        contentBackdropOpacity: Theme.glassHeaderContentBackdropOpacity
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

    // 底端 1px 建筑发丝分割线（与侧栏顶栏 52px 处严丝合缝连通）
    Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: 1; color: Theme.borderSubtle
        Behavior on color { ColorAnimation { duration: Theme.animNormal } }
    }

    RowLayout {
        anchors { fill: parent; leftMargin: 10; rightMargin: 8 }
        spacing: hudRoot.width < 760 ? 4 : 8

        // ═══ 左区：侧栏开关 + 前进/后退 + 视觉焦点视图标题 ═══
        RowLayout {
            id: leftGroup
            spacing: 4

            MIconButton {
                iconName: "sidebar"; iconSize: 16; buttonSize: 32; circular: true
                active: !AppShellController.sidebarCollapsed
                tooltipText: AppShellController.sidebarCollapsed ? qsTr("展开侧栏 (B)") : qsTr("收起侧栏 (B)")
                onClicked: AppShellController.toggleSidebar()
            }
            MIconButton {
                iconName: "arrow-left"; iconSize: 15; buttonSize: 30; circular: true
                enabled: LibraryController.canGoBack; tooltipText: qsTr("后退 (Alt+←)")
                onClicked: LibraryController.goBack()
            }
            MIconButton {
                iconName: "arrow-right"; iconSize: 15; buttonSize: 30; circular: true
                enabled: LibraryController.canGoForward; tooltipText: qsTr("前进 (Alt+→)")
                onClicked: LibraryController.goForward()
            }

            // 焦点标题 + 计数 + 筛选重置键
            RowLayout {
                Layout.leftMargin: 4
                spacing: 6

                MText {
                    id: crumbLabel
                    Layout.alignment: Qt.AlignVCenter
                    Layout.maximumWidth: hudRoot.width < 760 ? 64 : 168
                    text: hudRoot.breadcrumbText
                    color: Theme.textPrimary
                    fontSize: Theme.fontSizeLg
                    fontWeight: Theme.weightEmphasis
                    elideRight: true

                    HoverHandler { id: crumbHover }
                    MTooltip { visible: crumbHover.hovered && crumbLabel.truncated; text: hudRoot.breadcrumbText }
                }

                MText {
                    visible: AppShellController.activePage === "gallery"
                    Layout.alignment: Qt.AlignVCenter
                    text: String(LibraryController.currentAssetCount)
                    color: Theme.textMuted
                    fontSize: Theme.fontSizeXs
                    fontFamily: Theme.fontMono
                    tabularNums: true
                }

                Rectangle {
                    Layout.alignment: Qt.AlignVCenter
                    visible: hudRoot.isFiltered
                    implicitWidth: 20; implicitHeight: 20; radius: Math.round(height * 0.5)
                    color: crumbClearMouse.pressed ? Theme.accentRing : (crumbClearMouse.containsMouse ? Theme.accentSoft : Theme.bgChip)
                    scale: crumbClearMouse.pressed ? 0.90 : 1.0
                    Behavior on color { ColorAnimation { duration: Theme.animMicro } }
                    Behavior on scale { NumberAnimation { duration: Theme.animInstant; easing.type: Easing.OutCubic } }

                    MIcon {
                        anchors.centerIn: parent
                        name: "close"; size: 10
                        color: crumbClearMouse.containsMouse ? Theme.accentText : Theme.textSecondary
                    }
                    MouseArea {
                        id: crumbClearMouse
                        anchors { fill: parent; margins: -3 }
                        hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: hudRoot.resetBreadcrumb()
                    }
                    MTooltip { visible: crumbClearMouse.containsMouse; text: qsTr("返回全部素材") }
                }
            }
        }

        // 左侧弹性拖拽空白区
        Item { Layout.fillWidth: true; Layout.minimumWidth: 0; implicitHeight: 24 }

        // ═══ 中区：核心搜索胶囊 + 筛选与色相探索 ═══
        RowLayout {
            id: centerGroup
            Layout.fillWidth: true
            Layout.maximumWidth: 560
            spacing: hudRoot.width < 760 ? 4 : 6

            OmniBarShell {
                id: omniBar
                Layout.fillWidth: true
                Layout.minimumWidth: 100
                Layout.alignment: Qt.AlignVCenter
                onSubmitted: (q) => hudRoot.omniSubmitted(q)
                onRequestSaveSmartFolder: (q) => hudRoot.omniSaveSmartFolder(q)
            }

            HudIconChip {
                iconName: "filter"
                badgeCount: LibraryController.activeFacetCount
                active: AppShellController.filterBarOpen || LibraryController.activeFacetCount > 0
                tip: qsTr("筛选 (F)")
                onTriggered: AppShellController.toggleFilterBar()
            }
            HudIconChip {
                iconName: "palette"
                active: AppShellController.hueExplorerOpen
                tip: qsTr("按颜色筛选")
                onTriggered: AppShellController.toggleHueExplorer()
            }
        }

        // 右侧弹性拖拽空白区
        Item { Layout.fillWidth: true; Layout.minimumWidth: 0; implicitHeight: 24 }

        // ═══ 右区：命令面板 / AI / 检查器 + 动效明暗切换 + 窗控三键 ═══
        RowLayout {
            id: rightTools
            objectName: "topSearchRightTools"
            spacing: 4

            HudIconChip {
                iconName: "command"
                tip: qsTr("命令面板 (%1)").arg(String(ShortcutRegistry.formatDisplay(ShortcutRegistry.seqCommandPalette)))
                onTriggered: hudRoot.openCommandPalette()
            }
            HudIconChip {
                iconName: "smart"
                active: AiMcpController.chatSidebarOpen
                tip: qsTr("AI 助手")
                onTriggered: AiMcpController.toggleChatSidebar()
            }
            HudIconChip {
                iconName: "inspector"
                active: AppShellController.inspectorOpen
                tip: qsTr("属性检查器 (I)")
                onTriggered: AppShellController.toggleInspector()
            }

            Rectangle { Layout.leftMargin: 3; Layout.rightMargin: 3; implicitWidth: 1; implicitHeight: 16; color: Theme.borderSubtle }

            // 精致动效浅色 / 深色主题切换按钮（旋转交叉淡入，无弹跳）
            Rectangle {
                id: themeToggleBtn
                implicitWidth: 32; implicitHeight: 32; radius: Math.round(height * 0.5)
                antialiasing: true
                color: themeMouse.pressed ? Theme.bgPressed : (themeMouse.containsMouse ? Theme.bgHover : "transparent")
                scale: themeMouse.pressed ? 0.93 : 1.0
                Behavior on color { ColorAnimation { duration: Theme.animMicro } }
                Behavior on scale { NumberAnimation { duration: Theme.animInstant; easing.type: Easing.OutCubic } }

                Accessible.role: Accessible.Button
                Accessible.name: Theme.isDark ? qsTr("切换浅色主题") : qsTr("切换深色主题")

                MIcon {
                    anchors.centerIn: parent
                    name: "sun"; size: 16
                    color: themeMouse.containsMouse ? Theme.accentText : Theme.textSecondary
                    opacity: Theme.isDark ? 1.0 : 0.0
                    rotation: Theme.isDark ? 0 : -75
                    scale: Theme.isDark ? 1.0 : 0.65
                    Behavior on opacity { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                    Behavior on rotation { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                }

                MIcon {
                    anchors.centerIn: parent
                    name: "moon"; size: 16
                    color: themeMouse.containsMouse ? Theme.accentText : Theme.textSecondary
                    opacity: Theme.isDark ? 0.0 : 1.0
                    rotation: Theme.isDark ? 75 : 0
                    scale: Theme.isDark ? 0.65 : 1.0
                    Behavior on opacity { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                    Behavior on rotation { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                }

                MouseArea {
                    id: themeMouse
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: Theme.toggleTheme()
                }
                MTooltip { visible: themeMouse.containsMouse; text: Theme.isDark ? qsTr("切换浅色 (T)") : qsTr("切换深色 (T)") }
            }
        }

        Rectangle { implicitWidth: 1; implicitHeight: 16; color: Theme.borderSubtle }

        WindowCaptionButtons {
            id: captionButtons
            buttonWidth: 34
            buttonHeight: 30
            iconSize: 13
            maximized: AppShellController.windowMaximized
            maxHovered: AppShellController.maxButtonHovered
            onMinimizeRequested: AppShellController.minimizeWindow()
            onToggleMaximizeRequested: AppShellController.toggleMaximizeWindow()
            onCloseRequested: AppShellController.closeWindow()
        }
    }
}
