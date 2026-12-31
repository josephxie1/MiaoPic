pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import QtQuick.Layouts
import MiaoPic

/// MiaoPic v3 插件管理器（基于 MGlassSplitModal + MSlidingNavGroup：左侧导航与导入快捷栏 + 右侧搜索/视图切换/分类胶囊/卡片列表与分页）。
MGlassSplitModal {
    id: modalRoot

    property var selectedAssetIds: []
    property var pendingImportPreview: null
    property bool hasPendingPreview: false

    property string activeSection: "all"      // "all" | "enabled" | "sidecar" | "l3"
    property string activeCategory: "all"     // "all" | "official" | "thirdparty" | "meta" | "l3"
    property string searchQuery: ""
    property string viewMode: "list"          // "list" | "grid"
    property int currentPage: 0
    readonly property int pageSize: viewMode === "grid" ? 6 : 5
    // 按插件 ID 持久保存展开态与未保存草稿，避免启停开关触发模型刷新后销毁卡片展开状态
    property var expandedDetailsMap: ({})
    property var expandedSettingsMap: ({})
    property var draftSettingsByPlugin: ({})

    splitLayout: true
    sidebarIcon: "puzzle"
    sidebarTitle: qsTr("插件管理")

    readonly property var sidecarPlugins: PluginController.plugins ? PluginController.plugins : []
    readonly property var l3Codecs: (PluginController.l3CodecStatus && PluginController.l3CodecStatus.codecs)
        ? PluginController.l3CodecStatus.codecs : []
    readonly property var l3Rejected: (PluginController.l3CodecStatus && PluginController.l3CodecStatus.rejected)
        ? PluginController.l3CodecStatus.rejected : []

    readonly property int enabledCount: {
        let count = modalRoot.l3Codecs.length
        for (let i = 0; i < modalRoot.sidecarPlugins.length; ++i) {
            if (modalRoot.sidecarPlugins[i].enabled !== false) count += 1
        }
        return count
    }

    // 将 Sidecar 插件与 L3 原生编解码插件合并为统一卡片数据集
    readonly property var allItems: {
        const list = []
        for (let i = 0; i < modalRoot.sidecarPlugins.length; ++i) {
            const p = Object.assign({}, modalRoot.sidecarPlugins[i])
            p.isL3 = false
            list.push(p)
        }
        for (let j = 0; j < modalRoot.l3Codecs.length; ++j) {
            const c = Object.assign({}, modalRoot.l3Codecs[j])
            c.isL3 = true
            c.id = "l3." + String(c.name || j)
            c.enabled = true
            c.entryResolved = true
            list.push(c)
        }
        return list
    }

    readonly property var filteredItems: {
        const q = modalRoot.searchQuery.trim().toLowerCase()
        const out = []
        for (let i = 0; i < modalRoot.allItems.length; ++i) {
            const item = modalRoot.allItems[i]
            const isL3 = item.isL3 === true

            // 1. 左侧导航分区过滤
            if (modalRoot.activeSection === "enabled" && item.enabled === false) continue
            if (modalRoot.activeSection === "sidecar" && isL3) continue
            if (modalRoot.activeSection === "l3" && !isL3) continue

            // 2. 顶部分类胶囊过滤
            if (modalRoot.activeCategory === "official" && (isL3 || item.official !== true)) continue
            if (modalRoot.activeCategory === "thirdparty" && (isL3 || item.official === true)) continue
            if (modalRoot.activeCategory === "meta") {
                const hasMeta = !isL3 && ((item.searchFields && item.searchFields.length > 0)
                    || (item.inspectorPanels && item.inspectorPanels.length > 0)
                    || String(item.id || "").toLowerCase().indexOf("exif") >= 0
                    || String(item.id || "").toLowerCase().indexOf("ai") >= 0)
                if (!hasMeta) continue
            }
            if (modalRoot.activeCategory === "l3" && !isL3) continue

            // 3. 关键词即时检索（名称 / ID / 作者 / 描述 / 编解码扩展名）
            if (q.length > 0) {
                const hay = (
                    String(item.name || "") + " " +
                    String(item.id || "") + " " +
                    String(item.author || "") + " " +
                    String(item.description || "") + " " +
                    (item.decodeExts ? item.decodeExts.join(" ") : "") + " " +
                    (item.encodeExts ? item.encodeExts.join(" ") : "")
                ).toLowerCase()
                if (hay.indexOf(q) < 0) continue
            }

            out.push(item)
        }
        return out
    }

    readonly property int totalPages: Math.max(1, Math.ceil(modalRoot.filteredItems.length / modalRoot.pageSize))
    readonly property int safePage: Math.max(0, Math.min(modalRoot.currentPage, modalRoot.totalPages - 1))
    readonly property var pagedItems: {
        const start = modalRoot.safePage * modalRoot.pageSize
        return modalRoot.filteredItems.slice(start, start + modalRoot.pageSize)
    }

    function syncFromController(): void { PluginController.refreshPlugins() }

    function clearPendingPreview(): void {
        modalRoot.hasPendingPreview = false
        modalRoot.pendingImportPreview = null
    }

    function resetPage(): void {
        modalRoot.currentPage = 0
        cardsFlick.contentY = 0
    }

    function setCardDetailsExpanded(pid: string, on: bool): void {
        if (!pid || pid.length === 0) return
        const next = Object.assign({}, modalRoot.expandedDetailsMap)
        if (on) next[pid] = true
        else delete next[pid]
        modalRoot.expandedDetailsMap = next
    }

    function setCardSettingsExpanded(pid: string, on: bool): void {
        if (!pid || pid.length === 0) return
        const next = Object.assign({}, modalRoot.expandedSettingsMap)
        if (on) next[pid] = true
        else delete next[pid]
        modalRoot.expandedSettingsMap = next
    }

    function setCardDraftSettings(pid: string, draft: var): void {
        if (!pid || pid.length === 0) return
        const next = Object.assign({}, modalRoot.draftSettingsByPlugin)
        if (draft) next[pid] = Object.assign({}, draft)
        else delete next[pid]
        modalRoot.draftSettingsByPlugin = next
    }

    Component.onCompleted: {
        if (open) syncFromController()
    }
    onOpenChanged: {
        clearPendingPreview()
        navGroup.resetHover()
        actGroup.resetHover()
        if (open) {
            searchQuery = ""
            if (searchInput.text !== "") searchInput.text = ""
            resetPage()
            syncFromController()
        } else {
            modalRoot.expandedDetailsMap = ({})
            modalRoot.expandedSettingsMap = ({})
            modalRoot.draftSettingsByPlugin = ({})
        }
    }
    onActiveSectionChanged: resetPage()
    onActiveCategoryChanged: resetPage()
    onSearchQueryChanged: resetPage()
    onViewModeChanged: resetPage()

    Connections {
        target: PluginController
        function onPluginInspectCompleted(ok: bool, preview: var, error: string): void {
            if (ok) {
                modalRoot.pendingImportPreview = preview
                modalRoot.hasPendingPreview = true
                cardsFlick.contentY = 0
            } else {
                modalRoot.clearPendingPreview()
            }
        }
        function onPluginImportCompleted(ok: bool, report: var, error: string): void {
            if (ok) modalRoot.clearPendingPreview()
        }
    }

    FileDialog {
        id: pluginArchivePicker
        title: qsTr("选择 MiaoPic 插件包或 manifest.json")
        nameFilters: [qsTr("MiaoPic 插件包 (%1)").arg("*.mplugin *.zip manifest.json"), qsTr("所有文件 (*)")]
        onAccepted: {
            const p = PluginController.urlToLocalPath(selectedFile)
            if (p.length > 0) PluginController.inspectPluginSource(p)
        }
    }

    FolderDialog {
        id: pluginFolderPicker
        title: qsTr("选择包含 manifest.json 的插件文件夹")
        onAccepted: {
            const p = PluginController.urlToLocalPath(selectedFolder)
            if (p.length > 0) PluginController.inspectPluginSource(p)
        }
    }

    // ═══════════════════════ 左侧导航栏内容 ═══════════════════════
    sidebarContent: [
        // 主视图分组
        MSlidingNavGroup {
            id: navGroup
            Layout.fillWidth: true
            Layout.margins: 10
            selectable: true
            activeId: modalRoot.activeSection
            items: [
                { id: "all",     icon: "puzzle",  label: qsTr("全部插件"),  count: modalRoot.allItems.length },
                { id: "enabled", icon: "check",   label: qsTr("已启用"),    count: modalRoot.enabledCount },
                { id: "sidecar", icon: "package", label: qsTr("功能扩展"),  count: modalRoot.sidecarPlugins.length },
                { id: "l3",      icon: "cpu",     label: qsTr("格式编解码"), count: modalRoot.l3Codecs.length }
            ]
            onTriggered: (secId) => {
                modalRoot.activeSection = secId
                modalRoot.activeCategory = "all"
            }
        },

        Rectangle {
            Layout.fillWidth: true
            Layout.leftMargin: 14
            Layout.rightMargin: 14
            implicitHeight: 1
            color: Theme.borderSubtle
        },

        // 导入与目录快捷操作区
        MSlidingNavGroup {
            id: actGroup
            Layout.fillWidth: true
            Layout.margins: 10
            selectable: false
            items: [
                { id: "pkg",     icon: "import",      label: PluginController.importing ? qsTr("导入中...") : qsTr("导入插件包"), disabled: PluginController.importing },
                { id: "dir",     icon: "folder-open", label: qsTr("导入插件目录"), disabled: PluginController.importing },
                { id: "userDir", icon: "external",    label: qsTr("打开插件目录"), chevron: true },
                { id: "l3Dir",   icon: "folder",      label: qsTr("打开编解码目录"), chevron: true }
            ]
            onTriggered: (actId) => {
                if (actId === "pkg") pluginArchivePicker.open()
                else if (actId === "dir") pluginFolderPicker.open()
                else if (actId === "userDir") PluginController.openUserPluginsDir()
                else if (actId === "l3Dir") PluginController.openL3CodecsDir()
            }
        },

        Item { Layout.fillHeight: true },

        // 左下状态提示（极简顶分割线 + 纯文字，消除多余方框）
        Rectangle {
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            implicitHeight: 1
            color: Theme.borderSubtle
        },

        MText {
            Layout.fillWidth: true
            Layout.leftMargin: 14
            Layout.rightMargin: 14
            Layout.topMargin: 10
            Layout.bottomMargin: 12
            text: qsTr("支持拖入 .mplugin / .zip")
            color: Theme.textMuted
            fontSize: Theme.fontSizeXs
            wrap: true
        }
    ]

    // ═══════════════════════ 右侧主内容区 ═══════════════════════
    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // 1. 顶部搜索框 + 网格/列表切换 + 刷新/关闭（54px 与左侧栏顶栏严格对齐）
        Item {
            Layout.fillWidth: true
            implicitHeight: 54

            // 深色模式搜索框聚焦时的柔和主题强调色底光
            Rectangle {
                visible: Theme.isDark && searchInput.inputFocused
                anchors { bottom: parent.bottom; horizontalCenter: searchWrap.horizontalCenter }
                width: Math.min(220, searchWrap.width * 0.7)
                height: 2
                radius: 1
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: "transparent" }
                    GradientStop { position: 0.5; color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.67) }
                    GradientStop { position: 1.0; color: "transparent" }
                }
            }

            RowLayout {
                anchors { fill: parent; leftMargin: 16; rightMargin: 14 }
                spacing: 10

                Item {
                    id: searchWrap
                    Layout.fillWidth: true
                    implicitHeight: 32

                    MTextField {
                        id: searchInput
                        anchors.fill: parent
                        fieldHeight: 32
                        radius: 16
                        leadingIconName: "search"
                        clearable: true
                        placeholder: qsTr("搜索插件…")
                        bgColor: Theme.bgInput
                        focusBgColor: Theme.bgInputFocus
                        borderColor: Theme.borderSubtle
                        focusBorderColor: Theme.accent
                        onEdited: (txt) => modalRoot.searchQuery = txt
                        onCleared: modalRoot.searchQuery = ""
                        onEscapePressed: {
                            if (modalRoot.searchQuery.length > 0) {
                                searchInput.text = ""
                                modalRoot.searchQuery = ""
                            } else {
                                modalRoot.closed()
                            }
                        }
                    }
                }

                // 网格 / 列表双态分段切换器（柔和无边框轨道）
                Rectangle {
                    implicitWidth: 64
                    implicitHeight: 32
                    radius: 8
                    antialiasing: true
                    color: Theme.bgChip
                    border.width: 0

                    RowLayout {
                        anchors { fill: parent; margins: 3 }
                        spacing: 2

                        Repeater {
                            model: [
                                { mode: "grid", icon: "all",  tip: qsTr("网格视图") },
                                { mode: "list", icon: "list", tip: qsTr("列表视图") }
                            ]
                            delegate: Rectangle {
                                id: vmBtn
                                required property var modelData
                                readonly property bool isCurrent: modalRoot.viewMode === String(vmBtn.modelData.mode)

                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: 5
                                color: vmBtn.isCurrent
                                    ? (Theme.isDark ? "#28FFFFFF" : "#FFFFFF")
                                    : (vmMouse.containsMouse ? Theme.bgHover : "transparent")
                                border.width: (vmBtn.isCurrent && !Theme.isDark) ? 1 : 0
                                border.color: Theme.borderSubtle

                                MIcon {
                                    anchors.centerIn: parent
                                    name: String(vmBtn.modelData.icon)
                                    size: 14
                                    color: vmBtn.isCurrent ? Theme.textPrimary : Theme.textSecondary
                                }
                                MouseArea {
                                    id: vmMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: modalRoot.viewMode = String(vmBtn.modelData.mode)
                                }
                            }
                        }
                    }
                }

                MIconButton {
                    iconName: "refresh"
                    tooltipText: qsTr("刷新")
                    buttonSize: 30
                    iconSize: 15
                    circular: true
                    onClicked: PluginController.refreshPlugins()
                }

                MIconButton {
                    iconName: "close"
                    tooltipText: qsTr("关闭 (Esc)")
                    buttonSize: 30
                    iconSize: 15
                    circular: true
                    onClicked: modalRoot.closed()
                }
            }
        }

        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderSubtle }

        // 2. 分类胶囊筛选条
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 20
            Layout.rightMargin: 20
            Layout.topMargin: 14
            Layout.bottomMargin: 10
            spacing: 8

            Repeater {
                model: [
                    //: 插件分类筛选胶囊：不限分类，显示全部插件
                    { id: "all",        label: qsTr("全部") },
                    { id: "official",   label: qsTr("官方内置") },
                    { id: "thirdparty", label: qsTr("第三方") },
                    { id: "meta",       label: qsTr("元信息 / AI") },
                    { id: "l3",         label: qsTr("格式编解码") }
                ]
                delegate: Rectangle {
                    id: catPill
                    required property var modelData
                    readonly property bool active: modalRoot.activeCategory === String(catPill.modelData.id)

                    implicitWidth: catTxt.implicitWidth + 22
                    implicitHeight: 28
                    radius: 14
                    color: {
                        if (catPill.active) return Theme.accentSoft
                        if (catMouse.containsMouse) return Theme.bgHover
                        return "transparent"
                    }
                    border.width: 0
                    Behavior on color { ColorAnimation { duration: Theme.animFast } }

                    MText {
                        id: catTxt
                        anchors.centerIn: parent
                        text: String(catPill.modelData.label)
                        color: catPill.active ? Theme.accentText : Theme.textSecondary
                        fontSize: Theme.fontSizeXs
                        fontWeight: catPill.active ? Theme.weightEmphasis : Theme.weightRegular
                    }

                    MouseArea {
                        id: catMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: modalRoot.activeCategory = String(catPill.modelData.id)
                    }
                }
            }

            Item { Layout.fillWidth: true }

            MPill {
                visible: modalRoot.l3Rejected.length > 0
                label: qsTr("已拦截 %n 个不合规库", "", modalRoot.l3Rejected.length)
            }
        }

        // 3. 主滚动卡片视口
        Flickable {
            id: cardsFlick
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.leftMargin: 20
            Layout.rightMargin: 14
            contentWidth: Math.max(0, width - 8)
            contentHeight: cardsWrap.implicitHeight + 16
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: MScrollBar { id: cardsScrollBar }

            ColumnLayout {
                id: cardsWrap
                width: cardsFlick.contentWidth
                spacing: 12

                PluginImportPreviewCard {
                    visible: modalRoot.hasPendingPreview
                    previewData: modalRoot.pendingImportPreview ? modalRoot.pendingImportPreview : ({})
                    busy: PluginController.importing
                    onConfirmImport: (srcPath, overwrite) => PluginController.importPlugin(srcPath, overwrite)
                    onCancelled: modalRoot.clearPendingPreview()
                }

                // 列表视图
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: modalRoot.viewMode === "list" && modalRoot.pagedItems.length > 0
                    spacing: 12

                    Repeater {
                        model: modalRoot.viewMode === "list" ? modalRoot.pagedItems : []
                        delegate: PluginCardItem {
                            id: listCard
                            required property var modelData
                            readonly property string cardPid: String(listCard.modelData.id || listCard.modelData.name || "")
                            pluginData: listCard.modelData
                            selectedAssetIds: modalRoot.selectedAssetIds
                            compactGrid: false
                            managedState: true
                            detailsExpanded: Boolean(modalRoot.expandedDetailsMap[listCard.cardPid])
                            settingsExpanded: Boolean(modalRoot.expandedSettingsMap[listCard.cardPid])
                            initialDraftSettings: modalRoot.draftSettingsByPlugin[listCard.cardPid] || null
                            onDetailsToggled: (pid, on) => modalRoot.setCardDetailsExpanded(pid, on)
                            onSettingsToggled: (pid, on) => modalRoot.setCardSettingsExpanded(pid, on)
                            onDraftSettingsEdited: (pid, draft) => modalRoot.setCardDraftSettings(pid, draft)
                            onDraftSettingsSaved: (pid) => modalRoot.setCardDraftSettings(pid, null)
                        }
                    }
                }

                // 2 列网格视图
                GridLayout {
                    Layout.fillWidth: true
                    visible: modalRoot.viewMode === "grid" && modalRoot.pagedItems.length > 0
                    columns: 2
                    columnSpacing: 12
                    rowSpacing: 12

                    Repeater {
                        model: modalRoot.viewMode === "grid" ? modalRoot.pagedItems : []
                        delegate: PluginCardItem {
                            id: gridCard
                            required property var modelData
                            readonly property string cardPid: String(gridCard.modelData.id || gridCard.modelData.name || "")
                            pluginData: gridCard.modelData
                            selectedAssetIds: modalRoot.selectedAssetIds
                            compactGrid: true
                            managedState: true
                            detailsExpanded: Boolean(modalRoot.expandedDetailsMap[gridCard.cardPid])
                            settingsExpanded: Boolean(modalRoot.expandedSettingsMap[gridCard.cardPid])
                            initialDraftSettings: modalRoot.draftSettingsByPlugin[gridCard.cardPid] || null
                            onDetailsToggled: (pid, on) => modalRoot.setCardDetailsExpanded(pid, on)
                            onSettingsToggled: (pid, on) => modalRoot.setCardSettingsExpanded(pid, on)
                            onDraftSettingsEdited: (pid, draft) => modalRoot.setCardDraftSettings(pid, draft)
                            onDraftSettingsSaved: (pid) => modalRoot.setCardDraftSettings(pid, null)
                        }
                    }
                }

                // 空状态引导（无框居中排版）
                Item {
                    Layout.fillWidth: true
                    visible: modalRoot.pagedItems.length === 0 && !modalRoot.hasPendingPreview
                    implicitHeight: emptyCol.implicitHeight + 64

                    ColumnLayout {
                        id: emptyCol
                        anchors.centerIn: parent
                        width: Math.min(parent.width - 32, 360)
                        spacing: 8

                        MIcon {
                            Layout.alignment: Qt.AlignHCenter
                            name: modalRoot.activeSection === "l3" || modalRoot.activeCategory === "l3" ? "cpu" : "puzzle"
                            size: 28
                            color: Theme.textMuted
                        }
                        MText {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.fillWidth: true
                            horizontalAlignment: Qt.AlignHCenter
                            text: modalRoot.searchQuery.trim().length > 0
                                ? qsTr("未找到匹配的插件")
                                : (modalRoot.activeSection === "l3" || modalRoot.activeCategory === "l3"
                                    ? qsTr("暂无格式编解码插件")
                                    : qsTr("暂无插件"))
                            color: Theme.textEmphasis
                            fontSize: Theme.fontSizeMd
                            fontWeight: Theme.weightEmphasis
                        }
                        MText {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.fillWidth: true
                            horizontalAlignment: Qt.AlignHCenter
                            text: (modalRoot.activeSection === "l3" || modalRoot.activeCategory === "l3")
                                ? qsTr("可将编解码插件 (.dll) 放入 codecs-l3 目录")
                                : qsTr("导入 .mplugin / .zip 或直接拖入插件目录")
                            color: Theme.textMuted
                            fontSize: Theme.fontSizeXs
                            wrap: true
                        }
                        RowLayout {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.topMargin: 4
                            spacing: 8
                            MButton {
                                visible: modalRoot.searchQuery.trim().length > 0 || modalRoot.activeCategory !== "all" || modalRoot.activeSection !== "all"
                                text: qsTr("查看全部")
                                compact: true
                                onClicked: {
                                    modalRoot.activeSection = "all"
                                    modalRoot.activeCategory = "all"
                                    modalRoot.searchQuery = ""
                                    searchInput.text = ""
                                }
                            }
                            MButton {
                                visible: modalRoot.activeSection === "l3" || modalRoot.activeCategory === "l3"
                                text: qsTr("打开编解码目录")
                                compact: true
                                variant: "primary"
                                onClicked: PluginController.openL3CodecsDir()
                            }
                            MButton {
                                visible: modalRoot.activeSection !== "l3" && modalRoot.activeCategory !== "l3"
                                text: qsTr("导入插件包")
                                compact: true
                                variant: "primary"
                                onClicked: pluginArchivePicker.open()
                            }
                        }
                    }
                }
            }
        }

        // 4. 底部分页与统计栏
        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderSubtle }

        Item {
            Layout.fillWidth: true
            implicitHeight: 44

            MText {
                anchors { left: parent.left; leftMargin: 16; verticalCenter: parent.verticalCenter }
                text: qsTr("%n 项", "", modalRoot.filteredItems.length)
                color: Theme.textMuted
                fontFamily: Theme.fontMono
                fontSize: Theme.fontSizeXs
            }

            // 居中分页器（< • • • >）
            RowLayout {
                anchors.centerIn: parent
                spacing: 8

                MIconButton {
                    iconName: "arrow-left"
                    buttonSize: 26
                    iconSize: 14
                    enabled: modalRoot.safePage > 0
                    tooltipText: qsTr("上一页")
                    onClicked: { modalRoot.currentPage = Math.max(0, modalRoot.safePage - 1); cardsFlick.contentY = 0 }
                }

                Row {
                    spacing: 6
                    Repeater {
                        model: modalRoot.totalPages
                        delegate: Rectangle {
                            id: pageDot
                            required property int index
                            readonly property bool isCur: pageDot.index === modalRoot.safePage
                            width: pageDot.isCur ? 14 : 6
                            height: 6
                            radius: 3
                            color: pageDot.isCur
                                ? Theme.accent
                                : (Theme.isDark ? "#3B4254" : "#CBD5E1")
                            Behavior on width { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -4
                                cursorShape: Qt.PointingHandCursor
                                onClicked: { modalRoot.currentPage = pageDot.index; cardsFlick.contentY = 0 }
                            }
                        }
                    }
                }

                MIconButton {
                    iconName: "arrow-right"
                    buttonSize: 26
                    iconSize: 14
                    enabled: modalRoot.safePage < modalRoot.totalPages - 1
                    tooltipText: qsTr("下一页")
                    onClicked: { modalRoot.currentPage = Math.min(modalRoot.totalPages - 1, modalRoot.safePage + 1); cardsFlick.contentY = 0 }
                }
            }
        }
    }

    // 全局拖入导入遮罩
    frameOverlay: Item {
        anchors.fill: parent

        DropArea {
            id: pluginDropArea
            anchors.fill: parent
            keys: ["text/uri-list"]
            onEntered: (drag) => {
                if (TransferController.externalDragActive
                    || drag.formats.indexOf("application/x-miaopic-asset-ids") >= 0) {
                    drag.accepted = false
                    return
                }
                if (drag.hasUrls) drag.acceptProposedAction()
                else drag.accepted = false
            }
            onDropped: (drop) => {
                if (TransferController.externalDragActive
                    || drop.formats.indexOf("application/x-miaopic-asset-ids") >= 0) {
                    drop.accepted = false
                    return
                }
                if (drop.hasUrls && drop.urls.length > 0) {
                    const p = PluginController.urlToLocalPath(drop.urls[0])
                    if (p.length > 0) PluginController.inspectPluginSource(p)
                }
            }
        }

        Rectangle {
            anchors.fill: parent
            visible: pluginDropArea.containsDrag
            radius: Theme.radiusInspector - 1
            antialiasing: true
            color: Theme.isDark ? "#CC121216" : "#E6F4F4F7"
            border.width: 2
            border.color: Theme.accent

            ColumnLayout {
                anchors.centerIn: parent
                spacing: 8
                MIcon { Layout.alignment: Qt.AlignHCenter; name: "import"; size: 30; color: Theme.accentText }
                MText {
                    Layout.alignment: Qt.AlignHCenter
                    text: qsTr("松手导入插件")
                    color: Theme.textPrimary
                    fontSize: Theme.fontSizeLg
                    fontWeight: Theme.weightEmphasis
                }
                MText {
                    Layout.alignment: Qt.AlignHCenter
                    text: qsTr("支持 .mplugin / .zip 或插件目录")
                    color: Theme.textSecondary
                    fontSize: Theme.fontSizeXs
                }
            }
        }
    }
}
