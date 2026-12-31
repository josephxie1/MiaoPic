// AppSidebar.qml — Atelier 一体化建筑级左侧边栏（品牌+库切换 / 核心视图 / 白板 / 智能视图 / 文件夹树 / 标签 / 底部工具栏）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import MiaoPic

Item {
    id: sidebarRoot

    signal openLibraryManager()
    signal openImportModal()
    signal openDuplicateStudio()
    signal openSyncModal()
    signal openPluginModal()
    signal openPreferencesModal()
    signal resetAllFilters()
    signal requestCustomFolderColor(string folderId, string folderName, string currentColor)
    signal requestRenameTag(string tagId, string currentName)
    signal requestCreateSmartFolder(string initialQuery)
    signal requestCreateBoard()
    signal requestOpenBoardDetached(string boardId)
    signal requestOpenBoardEmbedded(string boardId)
    signal folderSelected(string folderId)

    property bool dragging: false
    property real previewDragWidth: AppShellController.sidebarWidth
    readonly property bool resizingOrAnimating: sidebarRoot.dragging || sidebarWidthBehaviorAnim.running

    property bool boardsCollapsed: false
    property bool smartCollapsed: false
    property bool tagsCollapsed: false

    readonly property var quickNavItems: [
        { id: "all",      label: qsTr("全部素材"), icon: "all" },
        //: 侧边栏快捷入口：没有归入任何文件夹的素材
        { id: "orphans",  label: qsTr("未分类"),   icon: "orphans" },
        { id: "fiveStar", label: qsTr("五星精选"), icon: "star" },
        //: 侧边栏快捷入口：还没有任何标签的素材
        { id: "untagged", label: qsTr("未打标"),   icon: "tag" },
        { id: "trash",    label: qsTr("回收站"),   icon: "trash" }
    ]

    function beginInlineRenameActiveFolder(): bool {
        if (LibraryController.activeSection !== "folder" || LibraryController.activeFolderId.length === 0) return false
        return folderTreePanel.beginInlineRename(LibraryController.activeFolderId)
    }

    function isInlineRenaming(): bool {
        return folderTreePanel.editingFolderId.length > 0 || boardPanel.editingBoardId.length > 0 || smartPanel.editingSmartId.length > 0
    }

    function isFolderDragActive(): bool {
        return folderTreePanel.folderDragActive
    }

    function cancelInlineRename(): void {
        folderTreePanel.cancelInlineRename()
        boardPanel.cancelInlineRename()
        smartPanel.cancelInlineRename()
    }

    component SidebarNavRow: Item {
        id: navRow
        property string iconName: ""
        property color iconColor: navRow.active ? Theme.accentText : (navRowMouse.containsMouse ? Theme.textPrimary : Theme.textSecondary)
        property string label: ""
        property string trailingText: ""
        property bool active: false
        property int rowHeight: 32
        signal triggered()
        signal hoverEntered()
        signal hoverExited()

        Layout.fillWidth: true
        implicitHeight: navRow.rowHeight

        RowLayout {
            anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
            spacing: 9
            MIcon {
                Layout.alignment: Qt.AlignVCenter
                Layout.preferredWidth: 16; Layout.preferredHeight: 16
                name: navRow.iconName; size: 16
                color: navRow.iconColor
            }
            MText {
                Layout.fillWidth: true; Layout.alignment: Qt.AlignVCenter
                text: navRow.label
                color: navRow.active ? Theme.accentText : (navRowMouse.containsMouse ? Theme.textPrimary : Theme.textBody)
                fontSize: Theme.fontSizeMd
                fontWeight: navRow.active ? Theme.weightEmphasis : Theme.weightRegular
                elideRight: true
            }
            MText {
                visible: navRow.trailingText.length > 0
                Layout.alignment: Qt.AlignVCenter
                text: navRow.trailingText
                color: navRow.active ? Theme.accentText : Theme.textMuted
                fontSize: Theme.fontSizeXs
                fontFamily: Theme.fontMono
            }
        }
        MouseArea {
            id: navRowMouse
            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onEntered: navRow.hoverEntered()
            onExited: navRow.hoverExited()
            onClicked: navRow.triggered()
        }
    }

    implicitWidth: AppShellController.sidebarCollapsed ? 0 : AppShellController.sidebarWidth
    clip: false
    Behavior on implicitWidth {
        enabled: !sidebarRoot.dragging
        NumberAnimation { id: sidebarWidthBehaviorAnim; duration: Theme.animNormal; easing.type: Easing.OutQuart }
    }

    Rectangle {
        anchors.fill: parent
        clip: true
        color: Theme.bgSidebarSurface
        Behavior on color { ColorAnimation { duration: Theme.animNormal } }

        // 侧栏空白处支持直接拖动窗口
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            onPressed: AppShellController.startWindowMove()
        }

        // 右侧 1px 建筑发丝分隔线
        Rectangle {
            anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
            width: 1; color: Theme.borderSubtle; z: 5
            Behavior on color { ColorAnimation { duration: Theme.animNormal } }
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            // ═══════ 1. 顶部 52px 品牌与素材库头栏（与右侧通栏 52px 顶栏严格齐平） ═══════
            Item {
                Layout.fillWidth: true
                implicitHeight: Theme.topHudHeight

                RowLayout {
                    anchors { fill: parent; leftMargin: 12; rightMargin: 10 }
                    spacing: 8

                    // 品牌徽标（点击重置全部筛选）
                    Item {
                        Layout.alignment: Qt.AlignVCenter
                        implicitWidth: 26; implicitHeight: 26
                        Image {
                            anchors.centerIn: parent; width: 24; height: 24
                            source: "qrc:/qt/qml/MiaoPic/icons/app-icon-128.png"
                            sourceSize: Qt.size(96, 96); fillMode: Image.PreserveAspectFit; smooth: true; mipmap: true
                            scale: brandMouse.pressed ? 0.92 : (brandMouse.containsMouse ? 1.07 : 1.0)
                            Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                        }
                        MouseArea {
                            id: brandMouse
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: sidebarRoot.resetAllFilters()
                        }
                        MTooltip { visible: brandMouse.containsMouse; text: qsTr("重置全部筛选") }
                    }

                    // 极简一体化素材库切换器
                    LibrarySwitcher {
                        Layout.fillWidth: true
                        onOpenLibraryManager: sidebarRoot.openLibraryManager()
                    }
                }

                Rectangle {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: 1; color: Theme.borderSubtle
                }
            }

            // ═══════ 2. 主导航与工作区主体 ═══════
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.topMargin: 10
                Layout.leftMargin: 8
                Layout.rightMargin: 8
                Layout.bottomMargin: 6
                spacing: 8

                // 核心视图快捷组（共享流畅滑动活跃底块 + 悬浮胶囊）
                Item {
                    id: quickNavWrap
                    Layout.fillWidth: true
                    implicitHeight: quickNavCol.implicitHeight

                    property int hoveredIdx: -1
                    property int pillIdx: 0
                    property bool pillAnimY: false
                    readonly property int activeQuickIdx: {
                        if (AppShellController.activePage !== "gallery") return -1
                        if (LibraryController.activeSection === "all" && LibraryController.minRating >= 5) return 2
                        if (LibraryController.activeSection === "all" && LibraryController.minRating === 0) return 0
                        if (LibraryController.activeSection === "orphans") return 1
                        if (LibraryController.activeSection === "untagged") return 3
                        if (LibraryController.activeSection === "trash") return 4
                        return -1
                    }

                    Timer {
                        id: quickNavLeaveTimer
                        interval: 45; repeat: false
                        onTriggered: quickNavWrap.hoveredIdx = -1
                    }

                    // 平滑滑动活跃胶囊
                    Rectangle {
                        visible: quickNavWrap.activeQuickIdx >= 0
                        width: parent.width; height: 32; radius: Theme.radiusSm
                        y: Math.max(0, quickNavWrap.activeQuickIdx) * (32 + 2)
                        color: Theme.accentSoft
                        Behavior on y { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutQuart } }
                        Behavior on color { ColorAnimation { duration: Theme.animNormal } }
                    }

                    // 平滑滑动悬浮胶囊
                    Rectangle {
                        width: parent.width; height: 32; radius: Theme.radiusSm
                        y: quickNavWrap.pillIdx * (32 + 2)
                        opacity: (quickNavWrap.hoveredIdx >= 0 && quickNavWrap.hoveredIdx !== quickNavWrap.activeQuickIdx) ? 1.0 : 0.0
                        color: Theme.bgHover
                        Behavior on y { enabled: quickNavWrap.pillAnimY; NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                        Behavior on opacity { NumberAnimation { duration: Theme.animMicro; easing.type: Easing.OutQuad } }
                    }

                    ColumnLayout {
                        id: quickNavCol
                        anchors { left: parent.left; right: parent.right; top: parent.top }
                        spacing: 2

                        Repeater {
                            model: sidebarRoot.quickNavItems
                            delegate: SidebarNavRow {
                                id: navItem
                                required property var modelData
                                required property int index
                                readonly property string nid: String(navItem.modelData.id)

                                iconName: String(navItem.modelData.icon)
                                label: String(navItem.modelData.label)
                                trailingText: {
                                    if (nid === "all") return String(LibraryController.countAll)
                                    if (nid === "orphans") return LibraryController.countOrphans > 0 ? String(LibraryController.countOrphans) : ""
                                    if (nid === "untagged") return LibraryController.countUntagged > 0 ? String(LibraryController.countUntagged) : ""
                                    if (nid === "trash") return LibraryController.countTrashed > 0 ? String(LibraryController.countTrashed) : ""
                                    return nid === "fiveStar" ? "5★" : ""
                                }
                                active: {
                                    if (AppShellController.activePage !== "gallery") return false
                                    if (nid === "fiveStar") return LibraryController.activeSection === "all" && LibraryController.minRating >= 5
                                    if (nid === "all") return LibraryController.activeSection === "all" && LibraryController.minRating === 0
                                    return LibraryController.activeSection === nid
                                }
                                onHoverEntered: {
                                    quickNavLeaveTimer.stop()
                                    quickNavWrap.pillAnimY = (quickNavWrap.hoveredIdx >= 0 && quickNavWrap.hoveredIdx !== navItem.index)
                                    quickNavWrap.pillIdx = navItem.index
                                    quickNavWrap.hoveredIdx = navItem.index
                                }
                                onHoverExited: if (quickNavWrap.hoveredIdx === navItem.index) quickNavLeaveTimer.restart()
                                onTriggered: {
                                    AppShellController.activePage = "gallery"
                                    LibraryController.beginFilterBatch()
                                    if (navItem.nid === "fiveStar") {
                                        LibraryController.selectSection("all")
                                        LibraryController.setMinRating(LibraryController.minRating >= 5 ? 0 : 5)
                                    } else {
                                        LibraryController.setMinRating(0)
                                        LibraryController.selectSection(navItem.nid)
                                    }
                                    LibraryController.endFilterBatch()
                                }
                            }
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; Layout.leftMargin: 6; Layout.rightMargin: 6; implicitHeight: 1; color: Theme.borderSubtle }

                // 自由白板区（无多余空态文案，紧凑可折叠）
                Flickable {
                    id: boardFlick
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(108, Math.max(26, boardPanel.implicitHeight))
                    Layout.maximumHeight: 112
                    contentHeight: boardPanel.implicitHeight; clip: true; boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: MScrollBar { id: boardVBar; z: 10 }

                    MouseArea {
                        x: 0; y: boardFlick.contentY
                        width: boardFlick.width - (boardVBar.visible ? 8 : 0)
                        height: boardFlick.height
                        acceptedButtons: Qt.LeftButton
                        onPressed: AppShellController.startWindowMove()
                    }

                    BoardSidebarPanel {
                        id: boardPanel
                        width: parent.width - (boardVBar.visible ? 8 : 0)
                        clipBoundsItem: boardFlick
                        collapsed: sidebarRoot.boardsCollapsed
                        onToggleCollapsed: sidebarRoot.boardsCollapsed = !sidebarRoot.boardsCollapsed
                        onRequestCreateBoard: sidebarRoot.requestCreateBoard()
                        onRequestOpenBoardDetached: (bid) => sidebarRoot.requestOpenBoardDetached(bid)
                        onRequestOpenBoardEmbedded: (bid) => sidebarRoot.requestOpenBoardEmbedded(bid)
                    }
                }

                // 智能文件夹区（紧凑可折叠，零冗余引导文字）
                Flickable {
                    id: smartFlick
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(96, Math.max(26, smartPanel.implicitHeight))
                    Layout.maximumHeight: 100
                    contentHeight: smartPanel.implicitHeight; clip: true; boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: MScrollBar { id: smartVBar; z: 10 }

                    MouseArea {
                        x: 0; y: smartFlick.contentY
                        width: smartFlick.width - (smartVBar.visible ? 8 : 0)
                        height: smartFlick.height
                        acceptedButtons: Qt.LeftButton
                        onPressed: AppShellController.startWindowMove()
                    }

                    SmartFolderPanel {
                        id: smartPanel
                        width: parent.width - (smartVBar.visible ? 8 : 0)
                        collapsed: sidebarRoot.smartCollapsed
                        onToggleCollapsed: sidebarRoot.smartCollapsed = !sidebarRoot.smartCollapsed
                        onRequestCreateSmartFolder: (q) => sidebarRoot.requestCreateSmartFolder(q)
                    }
                }

                Rectangle { Layout.fillWidth: true; Layout.leftMargin: 6; Layout.rightMargin: 6; implicitHeight: 1; color: Theme.borderSubtle }

                // 多级文件夹树（占据侧栏核心纵向空间）
                FolderTreePanel {
                    id: folderTreePanel
                    objectName: "folderTreePanel"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    onRequestCustomFolderColor: (fid, fname, fcol) => sidebarRoot.requestCustomFolderColor(fid, fname, fcol)
                    onFolderSelected: (fid) => sidebarRoot.folderSelected(fid)
                }

                Rectangle { Layout.fillWidth: true; Layout.leftMargin: 6; Layout.rightMargin: 6; implicitHeight: 1; color: Theme.borderSubtle }

                // 标签区（可折叠，紧凑药丸流）
                Flickable {
                    id: tagFlick
                    Layout.fillWidth: true
                    Layout.preferredHeight: sidebarRoot.tagsCollapsed ? 26 : Math.min(118, Math.max(28, tagFilterPanel.implicitHeight + 2))
                    Layout.maximumHeight: sidebarRoot.tagsCollapsed ? 26 : 124
                    contentHeight: tagFilterPanel.implicitHeight; clip: true; boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: MScrollBar { id: tagVBar; z: 10 }

                    MouseArea {
                        x: 0; y: tagFlick.contentY
                        width: tagFlick.width - (tagVBar.visible ? 8 : 0)
                        height: tagFlick.height
                        acceptedButtons: Qt.LeftButton
                        onPressed: AppShellController.startWindowMove()
                    }

                    TagFilterPanel {
                        id: tagFilterPanel
                        width: parent.width - (tagVBar.visible ? 8 : 0)
                        collapsed: sidebarRoot.tagsCollapsed
                        onToggleCollapsed: sidebarRoot.tagsCollapsed = !sidebarRoot.tagsCollapsed
                        onRequestRenameTag: (tid, curName) => sidebarRoot.requestRenameTag(tid, curName)
                    }
                }
            }

            // ═══════ 3. 底部 44px 极简工具 Dock（整合原左侧导轨全部系统入口） ═══════
            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderSubtle }

            Item {
                Layout.fillWidth: true
                implicitHeight: 44

                RowLayout {
                    anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                    spacing: 2

                    MIconButton {
                        iconName: "import"; iconSize: 16; buttonSize: 32; circular: true
                        enabled: LibraryController.libraryOpen && !LibraryController.readOnly
                        tooltipText: qsTr("导入素材")
                        onClicked: sidebarRoot.openImportModal()
                    }
                    MIconButton {
                        iconName: "duplicates"; iconSize: 16; buttonSize: 32; circular: true
                        tooltipText: qsTr("去重清理")
                        onClicked: sidebarRoot.openDuplicateStudio()
                    }

                    Item { Layout.fillWidth: true }

                    Item {
                        implicitWidth: 32; implicitHeight: 32
                        MIconButton {
                            anchors.fill: parent
                            iconName: "sync"; iconSize: 16; buttonSize: 32; circular: true
                            active: SyncController.syncing
                            tooltipText: qsTr("多设备同步")
                            onClicked: sidebarRoot.openSyncModal()
                        }
                        Rectangle {
                            visible: SyncController.syncSupported && SyncController.remotePath.length > 0
                            anchors { right: parent.right; top: parent.top; rightMargin: 5; topMargin: 5 }
                            width: 6; height: 6; radius: 3
                            color: SyncController.syncing ? Theme.accent : Theme.statusOk
                        }
                    }
                    MIconButton {
                        iconName: "plugins"; iconSize: 16; buttonSize: 32; circular: true
                        tooltipText: qsTr("插件管理")
                        onClicked: sidebarRoot.openPluginModal()
                    }
                    MIconButton {
                        iconName: "settings"; iconSize: 16; buttonSize: 32; circular: true
                        tooltipText: qsTr("偏好设置")
                        onClicked: sidebarRoot.openPreferencesModal()
                    }
                }
            }
        }
    }

    // 侧边抽屉拖拽预览辅助线
    Rectangle {
        visible: sidebarRoot.dragging
        x: Math.round(sidebarRoot.previewDragWidth) - 1
        anchors { top: parent.top; bottom: parent.bottom }
        width: 2; z: 40; color: Theme.accent; opacity: 0.9
    }

    // 右边缘拖拽宽度手柄（168~360px）
    MouseArea {
        id: resizer
        visible: !AppShellController.sidebarCollapsed
        anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
        width: 5; cursorShape: Qt.SizeHorCursor; hoverEnabled: true

        property real startGlobalX: 0
        property real startWidth: Theme.drawerWidth

        Rectangle {
            anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
            width: resizer.pressed ? 2 : 1
            color: Theme.accent
            opacity: resizer.pressed ? 0.9 : (resizer.containsMouse ? 0.55 : 0.0)
            Behavior on opacity { NumberAnimation { duration: Theme.animMicro; easing.type: Easing.OutCubic } }
        }
        onPressed: (m) => {
            sidebarRoot.dragging = true
            startGlobalX = mapToGlobal(m.x, m.y).x
            startWidth = AppShellController.sidebarWidth
            sidebarRoot.previewDragWidth = startWidth
        }
        onPositionChanged: (m) => {
            if (pressed) {
                sidebarRoot.previewDragWidth = Math.max(168, Math.min(360, startWidth + (mapToGlobal(m.x, m.y).x - startGlobalX)))
            }
        }
        onReleased: {
            const committed = Math.round(sidebarRoot.previewDragWidth)
            sidebarRoot.dragging = false
            if (Math.abs(AppShellController.sidebarWidth - committed) >= 1) {
                AppShellController.sidebarWidth = committed
            }
            AppShellController.saveState()
        }
        onCanceled: { sidebarRoot.dragging = false }
    }
}
