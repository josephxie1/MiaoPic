// CommandPaletteModal.qml — Atelier 聚光灯级全局快跳与命令面板（Ctrl+P / J）：无冗余副标题，单行精密高扫读效率
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import MiaoPic

MGlassSplitModal {
    id: palRoot

    property string query: ""
    property int activeIdx: 0
    property var selectedAssetIds: []

    signal triggerAction(string actionId)

    splitLayout: false
    z: 92
    maxModalWidth: 600
    maxModalHeight: 520
    horizontalMargin: 40
    topOffset: Math.max(58, palRoot.height * 0.13)
    explicitHeight: col.implicitHeight + 16
    fallbackTintColor: Theme.bgPopover

    onClosed: palRoot.open = false

    // 动态构建当前上下文有效命令（保留完整搜索词 extraSearch，但视觉上移除复述标题的冗余副文案）
    function currentBuiltInActions(): var {
        const list = []
        const selCount = palRoot.selectedAssetIds ? palRoot.selectedAssetIds.length : 0
        const libOpen = LibraryController.libraryOpen
        const readOnly = LibraryController.readOnly

        if (selCount > 0) {
            list.push({ id: "batchExport", icon: "export", title: qsTr("批量导出已选"), meta: qsTr("%n 项", "", selCount), badge: qsTr("导出"), kw: qsTr("转码 缩放 重命名") })
            if (!readOnly) {
                list.push({ id: "rescanSelectedMeta", icon: "refresh", title: qsTr("解析已选 EXIF / AI 参数"), meta: qsTr("%n 项", "", selCount), badge: qsTr("解析"), kw: qsTr("相机 提示词 LoRA C2PA") })
            }
        }
        if (libOpen && LibraryController.countAll > 0) {
            list.push({ id: "shuffle", icon: "shuffle", title: qsTr("随机浏览"), meta: "", badge: qsTr("视图"), kw: qsTr("打乱 顺序") })
        }
        if (libOpen) {
            if (!readOnly) {
                list.push({ id: "rescanAllMeta", icon: "refresh", title: qsTr("全库补扫 EXIF / AI 参数"), meta: "", badge: qsTr("解析"), kw: qsTr("扫描 RAW 相机 提示词") })
            }
            list.push({ id: "duplicates", icon: "duplicates", title: qsTr("重复与相似图清理"), meta: "", badge: qsTr("工具"), kw: qsTr("去重 相似 清理") })
            list.push({ id: "culling", icon: "duplicates", title: qsTr("近似废片选优"), meta: "", badge: "AI", kw: qsTr("聚类 清晰度 筛选 清理") })
            list.push({ id: "suggestedTags", icon: "tag", title: qsTr("AI 建议标签审核"), meta: "", badge: "AI", kw: qsTr("受控词表 候选标签") })
            list.push({ id: "diffProposals", icon: "check", title: qsTr("AI 变更预览"), meta: "", badge: "AI", kw: qsTr("MCP 审批 提案") })
            list.push({ id: "referencePacks", icon: "folder", title: qsTr("多模态参考包"), meta: "", badge: "AI", kw: qsTr("ReferencePack 风格 角色 拼图 ComfyUI") })
            list.push({ id: "watchInboxes", icon: "import", title: qsTr("外部目录自动入库"), meta: "", badge: "AI", kw: qsTr("Watch Inbox ComfyUI A1111 监听") })
            list.push({ id: "insights", icon: "chart", title: qsTr("素材库统计"), meta: "", badge: qsTr("工具"), kw: qsTr("格式 分辨率 存储 分布") })
        }

        list.push({ id: "toggleFilterBar", icon: "filter", title: qsTr("视觉筛选条"), meta: ShortcutRegistry.formatDisplay(ShortcutRegistry.seqToggleFilterBar), badge: qsTr("筛选"), kw: qsTr("格式 画幅 分辨率 星级") })
        list.push({ id: "toggleHue", icon: "palette", title: qsTr("色相探索条"), meta: "", badge: qsTr("筛选"), kw: qsTr("颜色 主色调 色系") })
        list.push({ id: "toggleTheme", icon: Theme.isDark ? "sun" : "moon", title: Theme.isDark ? qsTr("切换浅色主题") : qsTr("切换深色主题"), meta: ShortcutRegistry.formatDisplay(ShortcutRegistry.seqToggleTheme), badge: qsTr("外观"), kw: qsTr("深色 浅色 暗黑 明亮 主题") })
        if (libOpen && !readOnly) {
            list.push({ id: "import", icon: "import", title: qsTr("导入素材"), meta: "", badge: qsTr("导入"), kw: qsTr("图片 文件夹 Eagle") })
            if (LibraryController.libraryKind === "indexed") {
                list.push({ id: "rescanIndexedDisk", icon: "refresh", title: qsTr("扫描磁盘更新"), meta: "", badge: qsTr("索引库"), kw: qsTr("重扫 同步 外部 移动 新增 离线") })
            }
        }
        list.push({ id: "libraryManager", icon: "folder", title: qsTr("素材库管理"), meta: "", badge: qsTr("素材库"), kw: qsTr("打开 新建 切换") })
        if (libOpen && SyncController.syncSupported) {
            list.push({ id: "sync", icon: "sync", title: qsTr("多设备同步"), meta: "", badge: qsTr("同步"), kw: qsTr("NAS 共享 目录") })
        }
        list.push({ id: "plugins", icon: "plugins", title: qsTr("插件管理"), meta: "", badge: qsTr("插件"), kw: qsTr("扩展 编解码") })
        list.push({ id: "preferences", icon: "settings", title: qsTr("偏好设置"), meta: "", badge: qsTr("设置"), kw: qsTr("外观 画廊 色彩 AI 快捷键 搜索指令 语法 关于 更新 版本 托盘 关闭") })
        list.push({ id: "quitApp", icon: "close", title: qsTr("退出 MiaoPic"), meta: "", badge: qsTr("应用"), kw: qsTr("退出 关闭 结束 托盘 quit exit") })
        list.push({ id: "resetFilters", icon: "refresh", title: qsTr("重置全部筛选"), meta: "", badge: qsTr("重置"), kw: qsTr("清空 搜索 标签") })
        if (libOpen) {
            //: 命令面板里跳转到侧栏「未分类」视图的命令：没有归入任何文件夹的素材
            list.push({ id: "section:orphans", icon: "orphans", title: qsTr("未分类"), meta: String(LibraryController.countOrphans), badge: qsTr("视图"), kw: qsTr("未分组 孤儿") })
            //: 命令面板里跳转到侧栏「未打标」视图的命令：还没有任何标签的素材
            list.push({ id: "section:untagged", icon: "tag", title: qsTr("未打标"), meta: String(LibraryController.countUntagged), badge: qsTr("视图"), kw: qsTr("无标签") })
            list.push({ id: "section:trash", icon: "trash", title: qsTr("回收站"), meta: String(LibraryController.countTrashed), badge: qsTr("视图"), kw: qsTr("删除") })
        }
        return list
    }

    function openPalette(): void {
        palRoot.query = ""
        palRoot.activeIdx = 0
        searchField.text = ""
        palRoot.open = true
        palRoot.bumpGlassCapture()
        searchField.forceActiveFocus()
    }

    function closePalette(): void {
        if (!palRoot.open) return
        palRoot.open = false
        palRoot.closed()
    }

    function filteredItems(): var {
        const q = palRoot.query.trim().toLowerCase()
        const out = []
        const selCount = palRoot.selectedAssetIds ? palRoot.selectedAssetIds.length : 0

        function pushIfMatch(kind, id, icon, title, meta, badge, extra) {
            const hay = (title + " " + meta + " " + badge + " " + (extra && extra.extraSearch ? extra.extraSearch : "")).toLowerCase()
            if (q.length === 0 || hay.indexOf(q) >= 0) {
                const entry = { kind: kind, id: id, icon: icon, title: title, meta: meta, badge: badge }
                if (extra) {
                    if (extra.pluginId) entry.pluginId = extra.pluginId
                    if (extra.actionId) entry.actionId = extra.actionId
                }
                out.push(entry)
            }
        }

        const actions = palRoot.currentBuiltInActions()
        for (let i = 0; i < actions.length; ++i) {
            const a = actions[i]
            pushIfMatch("action", a.id, a.icon, a.title, a.meta || "", a.badge, { extraSearch: a.kw || "" })
        }

        const pActions = PluginController.commandPaletteActions || []
        for (let i = 0; i < pActions.length; ++i) {
            const pa = pActions[i]
            const selReq = String(pa.selection || "any").toLowerCase()
            if ((selReq === "single" || selReq === "multiple") && selCount === 0) continue
            if (selReq === "single" && selCount > 1) continue
            const pid = String(pa.pluginId || "")
            const aid = String(pa.id || "")
            //: 命令面板结果行右侧的分类徽标：该项是插件提供的动作
            pushIfMatch("pluginAction", pid + "::" + aid, "plugins", String(pa.title || aid), String(pa.pluginName || pid), qsTr("插件"), {
                pluginId: pid, actionId: aid, extraSearch: pid + " " + String(pa.description || "")
            })
        }

        const folders = LibraryController.flatFolders || []
        for (let i = 0; i < folders.length; ++i) {
            const f = folders[i]
            //: 命令面板结果行右侧的分类徽标：该项是一个文件夹
            pushIfMatch("folder", String(f.id), "folder", String(f.name), String(Number(f.totalCount || 0)), qsTr("文件夹"), null)
        }
        const smarts = LibraryController.smartFolders || []
        for (let i = 0; i < smarts.length; ++i) {
            const sf = smarts[i]
            //: 命令面板结果行右侧的分类徽标：该项是一个智能文件夹（「智能文件夹」的简称）
            pushIfMatch("smart", String(sf.id), "smart", String(sf.name), String(sf.queryText || ""), qsTr("智能"), null)
        }
        const boards = LibraryController.boards || []
        for (let i = 0; i < boards.length; ++i) {
            const b = boards[i]
            //: 命令面板结果行右侧的分类徽标：该项是一块白板
            pushIfMatch("board", String(b.id), "board", String(b.name), String(Number(b.nodeCount || 0)), qsTr("白板"), null)
        }
        const tags = LibraryController.tags || []
        for (let i = 0; i < tags.length; ++i) {
            const t = tags[i]
            //: 命令面板结果行右侧的分类徽标：该项是一个标签
            pushIfMatch("tag", String(t.id), "tag", "#" + String(t.name), String(Number(t.assetCount || 0)), qsTr("标签"), null)
        }

        return out.slice(0, 40)
    }

    function executeItem(item: var): void {
        if (!item) return
        const k = String(item.kind)
        const id = String(item.id)
        const pluginId = item.pluginId ? String(item.pluginId) : ""
        const actionId = item.actionId ? String(item.actionId) : ""
        const assetIds = palRoot.selectedAssetIds ? palRoot.selectedAssetIds.slice() : []

        if (k === "folder") {
            palRoot.triggerAction("closeLightbox")
            AppShellController.activePage = "gallery"
            LibraryController.selectSection("folder", id)
            palRoot.closePalette()
        } else if (k === "smart") {
            palRoot.triggerAction("closeLightbox")
            AppShellController.activePage = "gallery"
            LibraryController.selectSmartFolder(id)
            palRoot.closePalette()
        } else if (k === "board") {
            palRoot.triggerAction("closeLightbox")
            if (!AppShellController.boardDetached) {
                AppShellController.activePage = "board"
            }
            BoardController.openBoard(id)
            palRoot.closePalette()
        } else if (k === "tag") {
            palRoot.triggerAction("closeLightbox")
            AppShellController.activePage = "gallery"
            LibraryController.toggleTagFilter(id)
            palRoot.closePalette()
        } else if (k === "pluginAction") {
            PluginController.runAction(pluginId, actionId, assetIds, ({}), "commandPalette")
            palRoot.closePalette()
        } else if (k === "action") {
            palRoot.triggerAction(id)
            palRoot.closePalette()
        }
    }

    readonly property var items: palRoot.open ? palRoot.filteredItems() : []

    onActiveIdxChanged: {
        const rowH = 42
        const topY = palRoot.activeIdx * rowH
        const botY = topY + 40
        if (topY < resultFlick.contentY) {
            resultFlick.contentY = Math.max(0, topY)
        } else if (botY > resultFlick.contentY + resultFlick.height) {
            resultFlick.contentY = Math.min(Math.max(0, resultFlick.contentHeight - resultFlick.height), botY - resultFlick.height)
        }
    }

    ColumnLayout {
        id: col
        anchors { fill: parent; topMargin: 4; bottomMargin: 8 }
        spacing: 0

        // 顶部 Spotlight 无框搜索区
        Item {
            Layout.fillWidth: true
            implicitHeight: 48

            RowLayout {
                anchors { fill: parent; leftMargin: 16; rightMargin: 16 }
                spacing: 10

                MIcon {
                    Layout.alignment: Qt.AlignVCenter
                    name: "search"
                    size: 17
                    color: Theme.accentText
                }

                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    TextInput {
                        id: searchField
                        anchors.fill: parent
                        verticalAlignment: TextInput.AlignVCenter
                        selectByMouse: true
                        color: Theme.textPrimary
                        selectionColor: Theme.textSelectionBg
                        selectedTextColor: Theme.textSelectionFg
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.fontSizeMd
                        font.weight: Theme.weightRegular
                        font.hintingPreference: Font.PreferNoHinting
                        clip: true
                        Binding {
                            target: searchField
                            property: "text"
                            value: palRoot.query
                            when: !searchField.activeFocus
                            restoreMode: Binding.RestoreNone
                        }
                        onTextEdited: { palRoot.query = text; palRoot.activeIdx = 0 }
                        Keys.onUpPressed: if (palRoot.items.length > 0) palRoot.activeIdx = (palRoot.activeIdx - 1 + palRoot.items.length) % palRoot.items.length
                        Keys.onDownPressed: if (palRoot.items.length > 0) palRoot.activeIdx = (palRoot.activeIdx + 1) % palRoot.items.length
                        Keys.onReturnPressed: if (palRoot.activeIdx >= 0 && palRoot.activeIdx < palRoot.items.length) palRoot.executeItem(palRoot.items[palRoot.activeIdx])
                        Keys.onEnterPressed: if (palRoot.activeIdx >= 0 && palRoot.activeIdx < palRoot.items.length) palRoot.executeItem(palRoot.items[palRoot.activeIdx])
                        Keys.onEscapePressed: palRoot.closePalette()
                    }

                    MText {
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                        visible: searchField.text.length === 0
                        text: qsTr("跳转文件夹、标签、白板或执行命令…")
                        color: Theme.textMuted
                        fontSize: Theme.fontSizeMd
                        elideRight: true
                    }
                }

                MText {
                    Layout.alignment: Qt.AlignVCenter
                    text: "↑↓ ↵"
                    color: Theme.textMuted
                    fontSize: Theme.fontSizeXs
                    fontFamily: Theme.fontMono
                }
            }
        }

        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderSubtle }

        // 结果列表（单行精密排列，左侧图标+名称，右侧元数据+分类）
        Flickable {
            id: resultFlick
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.topMargin: 6
            Layout.leftMargin: 8
            Layout.rightMargin: 8
            Layout.preferredHeight: Math.min(412, listCol.implicitHeight)
            contentWidth: width - (resultVBar.visible ? 8 : 0)
            contentHeight: listCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: MScrollBar { id: resultVBar }

            ColumnLayout {
                id: listCol
                width: resultFlick.contentWidth
                spacing: 2

                Repeater {
                    model: palRoot.items
                    delegate: Rectangle {
                        id: rowItem
                        required property int index
                        required property var modelData
                        readonly property bool isCurrent: index === palRoot.activeIdx
                        readonly property string metaText: String(rowItem.modelData.meta || "")

                        Layout.fillWidth: true
                        implicitHeight: 40
                        radius: Theme.radiusSm
                        antialiasing: true
                        color: rowItem.isCurrent ? Theme.accentSoft : "transparent"
                        Behavior on color { ColorAnimation { duration: Theme.animInstant } }

                        RowLayout {
                            anchors { fill: parent; leftMargin: 12; rightMargin: 10 }
                            spacing: 10

                            MIcon {
                                Layout.alignment: Qt.AlignVCenter
                                name: String(rowItem.modelData.icon || "command")
                                size: 15
                                color: rowItem.isCurrent ? Theme.accentText : Theme.textSecondary
                            }

                            MText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: String(rowItem.modelData.title)
                                color: rowItem.isCurrent ? Theme.textPrimary : Theme.textBody
                                fontSize: Theme.fontSizeSm
                                fontWeight: rowItem.isCurrent ? Theme.weightEmphasis : Theme.weightRegular
                                elideRight: true
                            }

                            MText {
                                visible: rowItem.metaText.length > 0
                                Layout.maximumWidth: 140
                                text: rowItem.metaText
                                color: rowItem.isCurrent ? Theme.accentText : Theme.textMuted
                                fontFamily: Theme.fontMono
                                fontSize: Theme.fontSizeXs
                                elideRight: true
                            }

                            Rectangle {
                                implicitWidth: badgeLbl.implicitWidth + 12
                                implicitHeight: 20
                                radius: 10
                                color: rowItem.isCurrent ? (Theme.isDark ? "#24FFFFFF" : "#12121218") : Theme.bgChip
                                MText {
                                    id: badgeLbl
                                    anchors.centerIn: parent
                                    text: String(rowItem.modelData.badge)
                                    color: rowItem.isCurrent ? Theme.textPrimary : Theme.textMuted
                                    fontSize: Theme.fontSizeXs
                                }
                            }
                        }

                        MouseArea {
                            id: rowMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: palRoot.activeIdx = rowItem.index
                            onClicked: palRoot.executeItem(rowItem.modelData)
                        }
                    }
                }

                MText {
                    visible: palRoot.items.length === 0
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: 24
                    Layout.bottomMargin: 24
                    text: qsTr("无匹配结果")
                    color: Theme.textMuted
                    fontSize: Theme.fontSizeXs
                }
            }
        }
    }
}
