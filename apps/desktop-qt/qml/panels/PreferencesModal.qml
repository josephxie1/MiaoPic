// PreferencesModal.qml — Monolith Glass 左右分栏磨砂偏好设置中心（基于 MGlassSplitModal + MSlidingNavGroup，按 Tab Loader 懒加载）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import MiaoPic

MGlassSplitModal {
    id: prefModal

    property string activeTab: "appearance"
    signal tabSelected(string tabId)

    splitLayout: true
    sidebarIcon: "settings"
    sidebarTitle: qsTr("偏好设置")

    readonly property var tabMap: ({
        appearance: "PreferencesAppearanceTab.qml",
        browse: "PreferencesBrowseTab.qml",
        color: "PreferencesColorTab.qml",
        performance: "PreferencesPerformanceTab.qml",
        workflow: "PreferencesWorkflowTab.qml",
        ai: "PreferencesAiTab.qml",
        mcp: "PreferencesMcpTab.qml",
        shortcuts: "PreferencesShortcutsTab.qml",
        search: "PreferencesSearchTab.qml",
        about: "PreferencesAboutTab.qml"
    })

    readonly property var navItems: [
        { id: "appearance",  icon: "sun",      label: qsTr("常规与外观") },
        { id: "browse",      icon: "masonry",  label: qsTr("画廊与灯箱") },
        { id: "color",       icon: "palette",  label: qsTr("色彩管理") },
        { id: "performance", icon: "cpu",      label: qsTr("性能与缓存") },
        { id: "workflow",    icon: "import",   label: qsTr("导入与编辑器") },
        { id: "ai",          icon: "smart",    label: qsTr("AI 设置") },
        { id: "mcp",         icon: "plugins",  label: qsTr("MCP 服务") },
        { id: "shortcuts",   icon: "keyboard", label: qsTr("快捷键") },
        { id: "search",      icon: "search",   label: qsTr("搜索指令") },
        { id: "about",       icon: "info",     label: qsTr("关于"), dot: UpdateController.updateAvailable }
    ]

    readonly property var currentNavItem: {
        for (let i = 0; i < prefModal.navItems.length; ++i) {
            if (prefModal.navItems[i].id === prefModal.activeTab) return prefModal.navItems[i]
        }
        return prefModal.navItems[0]
    }

    onActiveTabChanged: {
        AppShellController.shortcutRecording = false
        settingsFlick.contentY = 0
    }
    onOpenChanged: {
        AppShellController.shortcutRecording = false
        navGroup.resetHover()
        if (open) {
            settingsFlick.contentY = 0
            prewarmStepTimer.stop()
            prewarmDelayTimer.restart()
        } else {
            prewarmDelayTimer.stop()
            prewarmStepTimer.stop()
        }
    }

    // 进场动画落定后按帧异步静默预热其余 Tab（单次只孵化 1 页），保证所有分页切换零卡顿
    Timer {
        id: prewarmDelayTimer
        interval: Theme.animModal + 50
        repeat: false
        onTriggered: if (prefModal.open) prewarmStepTimer.start()
    }

    Timer {
        id: prewarmStepTimer
        interval: 35
        repeat: true
        onTriggered: {
            if (!prefModal.open || !prefModal.visible) {
                stop()
                return
            }
            // 若当前有 Tab 正在异步孵化，等待下一拍再开启下一页，避免并发抢占主线程
            for (let i = 0; i < tabRepeater.count; ++i) {
                const l = tabRepeater.itemAt(i) as Loader
                if (l && l.status === Loader.Loading) return
            }
            for (let i = 0; i < tabRepeater.count; ++i) {
                const l = tabRepeater.itemAt(i) as Loader
                if (l && !l.warmed) {
                    l.warmed = true
                    return
                }
            }
            stop()
        }
    }

    // ═══════════════════════ 左侧分类导航内容 ═══════════════════════
    sidebarContent: [
        MSlidingNavGroup {
            id: navGroup
            Layout.fillWidth: true
            Layout.margins: 10
            items: prefModal.navItems
            activeId: prefModal.activeTab
            selectable: true
            onTriggered: (tabId) => {
                if (prefModal.activeTab === tabId) return
                prefModal.tabSelected(tabId)
                if (prefModal.activeTab !== tabId) prefModal.activeTab = tabId
            }
        },

        Item { Layout.fillHeight: true }
    ]

    // ═══════════════════════ 右侧设置主内容区 ═══════════════════════
    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // 1. 顶部当前分类标题栏（54px，与 MGlassSplitModal 左侧栏顶栏严格对齐）
        Item {
            Layout.fillWidth: true
            implicitHeight: 54

            RowLayout {
                anchors { fill: parent; leftMargin: 24; rightMargin: 16 }
                spacing: 12

                MText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.alignment: Qt.AlignVCenter
                    text: String(prefModal.currentNavItem.label)
                    color: Theme.textPrimary
                    fontSize: Theme.fontSizeLg
                    fontWeight: Theme.weightEmphasis
                    elideRight: true
                }

                MIconButton {
                    iconName: "close"
                    tooltipText: qsTr("关闭 (Esc)")
                    buttonSize: 26
                    iconSize: 13
                    circular: true
                    onClicked: prefModal.closed()
                }
            }
        }

        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderSubtle }

        // 2. 滚动内容视口：按 Tab 常驻缓存 + 后台异步预热，切页仅切换可见性，零重建延迟
        Flickable {
            id: settingsFlick
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumWidth: 0
            Layout.leftMargin: 24
            Layout.rightMargin: 16
            Layout.topMargin: 10
            Layout.bottomMargin: 14
            contentWidth: Math.max(0, width - 8)
            readonly property Item loadedTabItem: tabLoader.item
            contentHeight: (loadedTabItem ? loadedTabItem.implicitHeight : 0) + 18
            onContentHeightChanged: {
                const maxY = Math.max(0, contentHeight - height)
                if (contentY > maxY) contentY = maxY
            }
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: MScrollBar { id: settingsVBar }

            Item {
                id: tabLoader
                objectName: "preferencesTabLoader"
                width: settingsFlick.contentWidth
                implicitHeight: item ? item.implicitHeight : 0

                readonly property Loader activeLoader: {
                    const targetId = prefModal.activeTab
                    const count = tabRepeater.count
                    for (let i = 0; i < count; ++i) {
                        const l = tabRepeater.itemAt(i) as Loader
                        if (l && l.tabId === targetId) return l
                    }
                    return null
                }
                readonly property Item item: activeLoader ? (activeLoader.item as Item) : null
                readonly property int status: activeLoader ? activeLoader.status : Loader.Null

                Repeater {
                    id: tabRepeater
                    model: prefModal.navItems
                    delegate: Loader {
                        id: tabSlot
                        required property var modelData
                        required property int index

                        readonly property string tabId: String(tabSlot.modelData.id || "")
                        readonly property bool isActive: prefModal.activeTab === tabSlot.tabId
                        property bool warmed: false

                        width: settingsFlick.contentWidth
                        visible: tabSlot.isActive
                        active: prefModal.visible && (tabSlot.isActive || tabSlot.warmed)
                        asynchronous: !tabSlot.isActive
                        source: active ? String(prefModal.tabMap[tabSlot.tabId] || "PreferencesAppearanceTab.qml") : ""

                        onIsActiveChanged: {
                            if (tabSlot.isActive && prefModal.visible) {
                                tabSlot.warmed = true
                            }
                        }
                        Component.onCompleted: {
                            if (tabSlot.isActive && prefModal.visible) {
                                tabSlot.warmed = true
                            }
                        }
                    }
                }
            }
        }

        // 3. 底栏（Theme.modalFooterHeight = 44px 与插件管理器底栏等高对齐）
        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderSubtle }

        Item {
            id: prefFooter
            property bool confirmResetArmed: false
            Layout.fillWidth: true
            implicitHeight: Theme.modalFooterHeight

            Timer {
                id: resetArmTimer
                interval: 4500
                repeat: false
                onTriggered: prefFooter.confirmResetArmed = false
            }

            RowLayout {
                anchors { fill: parent; leftMargin: 24; rightMargin: 18 }
                spacing: 8

                Item { Layout.fillWidth: true }
                MButton {
                    visible: prefFooter.confirmResetArmed
                    text: qsTr("取消")
                    variant: "ghost"
                    compact: true
                    pill: true
                    onClicked: {
                        resetArmTimer.stop()
                        prefFooter.confirmResetArmed = false
                    }
                }
                MButton {
                    text: prefFooter.confirmResetArmed ? qsTr("确认恢复全部默认") : qsTr("恢复默认…")
                    variant: prefFooter.confirmResetArmed ? "danger" : "ghost"
                    compact: true
                    pill: true
                    onClicked: {
                        if (!prefFooter.confirmResetArmed) {
                            prefFooter.confirmResetArmed = true
                            resetArmTimer.restart()
                        } else {
                            resetArmTimer.stop()
                            prefFooter.confirmResetArmed = false
                            AppShellController.resetUiDefaults()
                        }
                    }
                }
                MButton {
                    text: qsTr("完成")
                    variant: "primary"
                    compact: true
                    pill: true
                    onClicked: prefModal.closed()
                }
            }
        }
    }
}
