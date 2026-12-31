// PreferencesShortcutsTab.qml — 偏好设置：全局与白板作用域键盘快捷键管理（支持按作用域筛选、在线录制自定义、冲突检测与一键还原）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

ColumnLayout {
    id: shortcutsTab

    property string searchQuery: ""
    property string activeScopeFilter: "all"  // "all" | "global" | "gallery" | "lightbox" | "board"
    property string recordingId: ""
    property Item hoveredKeycapItem: null
    property string hoveredKeycapTip: ""

    readonly property var scopeFilters: [
        //: 快捷键列表的生效范围筛选：不限范围，显示全部快捷键
        { id: "all",      label: qsTr("全部") },
        //: 快捷键列表的生效范围筛选：在所有界面都生效的快捷键
        { id: "global",   label: qsTr("全局") },
        //: 快捷键列表的生效范围筛选：素材画廊（主浏览界面）
        { id: "gallery",  label: qsTr("画廊") },
        //: 快捷键列表的生效范围筛选：灯箱，即全屏大图预览
        { id: "lightbox", label: qsTr("灯箱") },
        //: 快捷键列表的生效范围筛选：自由白板
        { id: "board",    label: qsTr("白板") }
    ]

    readonly property var groupOrder: [
        "全局与导航",
        "画廊与素材管理",
        "全屏灯箱预览",
        "自由白板",
        "鼠标与固定交互"
    ]

    function matchesScopeFilter(itemScope: string, filterId: string): bool {
        if (filterId === "all") return true
        if (filterId === "global") return itemScope === "global"
        return itemScope === filterId || itemScope.split("|").indexOf(filterId) >= 0
    }

    readonly property var groupedSections: {
        const q = shortcutsTab.searchQuery.trim().toLowerCase()
        const sf = shortcutsTab.activeScopeFilter
        const all = ShortcutRegistry.shortcutDefinitions || []
        const sections = []
        for (let g = 0; g < shortcutsTab.groupOrder.length; ++g) {
            const gName = shortcutsTab.groupOrder[g]
            const items = []
            for (let i = 0; i < all.length; ++i) {
                const it = all[i]
                if (String(it.group) !== gName) continue
                const scStr = String(it.scope || "")
                if (!shortcutsTab.matchesScopeFilter(scStr, sf)) continue
                if (q.length > 0) {
                    const hay = (
                        String(it.title || "") + " " +
                        String(it.desc || "") + " " +
                        String(it.key || "") + " " +
                        ShortcutRegistry.formatDisplay(String(it.key || "")) + " " +
                        ShortcutRegistry.scopeLabel(scStr) + " " +
                        ShortcutRegistry.groupLabel(gName) + " " +
                        gName
                    ).toLowerCase()
                    if (hay.indexOf(q) < 0) continue
                }
                items.push(it)
            }
            if (items.length > 0) {
                sections.push({ group: gName, items: items })
            }
        }
        return sections
    }

    function beginRecording(actionId: string): void {
        if (shortcutsTab.recordingId === actionId) {
            cancelRecording()
            return
        }
        shortcutsTab.recordingId = actionId
        AppShellController.shortcutRecording = true
        shortcutsTab.forceActiveFocus()
    }

    function cancelRecording(): void {
        if (shortcutsTab.recordingId.length === 0 && !AppShellController.shortcutRecording) return
        shortcutsTab.recordingId = ""
        AppShellController.shortcutRecording = false
    }

    function commitCapturedSequence(seq: string): void {
        if (shortcutsTab.recordingId.length === 0) return
        const id = shortcutsTab.recordingId
        const def = ShortcutRegistry.findDefinition(id)
        const res = ShortcutRegistry.applyShortcut(id, seq)
        if (!res.ok) {
            AppShellController.showToast(String(res.reason || qsTr("快捷键设置失败")), "warn")
            return
        }
        cancelRecording()
        const title = def ? String(def.title) : id
        AppShellController.showToast(qsTr("已将「%1」修改为 %2").arg(String(title)).arg(String(ShortcutRegistry.formatDisplay(seq))), "ok")
    }

    spacing: 12

    Component.onDestruction: cancelRecording()
    onVisibleChanged: {
        if (!visible) {
            cancelRecording()
            hoveredKeycapItem = null
        }
    }

    // 全页共用单个 MTooltip，避免为几十条快捷键逐行实例化 Popup 导致切页卡顿
    MTooltip {
        parent: shortcutsTab.hoveredKeycapItem ? shortcutsTab.hoveredKeycapItem : shortcutsTab
        visible: shortcutsTab.hoveredKeycapItem !== null && shortcutsTab.recordingId.length === 0 && shortcutsTab.hoveredKeycapTip.length > 0
        text: shortcutsTab.hoveredKeycapTip
    }

    // 接收来自 AppShellController 窗口级 eventFilter 的精确按键捕获（可靠支持 Tab / Alt+方向键 / F1-F12 / 组合键）
    Connections {
        target: AppShellController
        function onShortcutKeyCaptured(sequence: string): void {
            if (shortcutsTab.recordingId.length > 0) {
                shortcutsTab.commitCapturedSequence(sequence)
            }
        }
        function onShortcutRecordCancelled(): void {
            shortcutsTab.cancelRecording()
        }
    }

    // 未挂接原生窗口事件过滤器时的 QML 键盘回退捕获器
    Keys.onPressed: (ev) => {
        if (shortcutsTab.recordingId.length === 0) return
        if (ev.isAutoRepeat) { ev.accepted = true; return }
        if (ev.key === Qt.Key_Escape && (ev.modifiers & (Qt.ControlModifier | Qt.ShiftModifier | Qt.AltModifier | Qt.MetaModifier)) === 0) {
            shortcutsTab.cancelRecording()
            ev.accepted = true
            return
        }
        const seq = AppShellController.formatKeyEventSequence(ev.key, ev.modifiers)
        if (seq.length > 0) shortcutsTab.commitCapturedSequence(seq)
        ev.accepted = true
    }

    // 顶部检索与一键还原工具条
    RowLayout {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        spacing: 8

        MTextField {
            id: shortcutSearch
            Layout.fillWidth: true
            fieldHeight: 32
            radius: 16
            leadingIconName: "search"
            clearable: true
            placeholder: qsTr("搜索快捷键…")
            bgColor: Theme.bgInput
            focusBgColor: Theme.bgInputFocus
            borderColor: Theme.borderSubtle
            focusBorderColor: Theme.accent
            onEdited: (txt) => {
                shortcutsTab.cancelRecording()
                shortcutsTab.searchQuery = txt
            }
            onCleared: shortcutsTab.searchQuery = ""
        }

        MButton {
            text: ShortcutRegistry.customizedCount > 0
                //: 按钮：把所有改过的快捷键恢复为默认；%1 是已被修改的快捷键条数
                ? qsTr("恢复默认 (%1)").arg(String(ShortcutRegistry.customizedCount))
                : qsTr("恢复默认")
            compact: true
            pill: true
            variant: "ghost"
            enabled: ShortcutRegistry.customizedCount > 0
            onClicked: {
                shortcutsTab.cancelRecording()
                AppShellController.resetAllShortcuts()
            }
        }
    }

    // 作用域快速筛选（统一滑动分段控件）
    RowLayout {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        spacing: 6

        MOptionChipsRow {
            model: shortcutsTab.scopeFilters
            currentValue: shortcutsTab.activeScopeFilter
            onSelected: (v) => {
                shortcutsTab.cancelRecording()
                shortcutsTab.activeScopeFilter = String(v)
            }
        }

        Item { Layout.fillWidth: true }
    }

    // 录制引导提示条（录制中高亮显示）
    Rectangle {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        visible: shortcutsTab.recordingId.length > 0
        implicitHeight: recHintRow.implicitHeight + 14
        radius: 9
        antialiasing: true
        color: Theme.accentSoft
        border.width: 1
        border.color: Theme.accentRing

        RowLayout {
            id: recHintRow
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 10 }
            spacing: 8

            MIcon {
                Layout.alignment: Qt.AlignVCenter
                name: "keyboard"
                size: 14
                color: Theme.accentText
            }
            MText {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.alignment: Qt.AlignVCenter
                readonly property var recDef: ShortcutRegistry.findDefinition(shortcutsTab.recordingId)
                text: qsTr("正在录制「%1」— 请按下新快捷键，按 Esc 取消").arg(String(recDef ? String(recDef.title) : ""))
                color: Theme.textPrimary
                fontSize: Theme.fontSizeXs
                fontWeight: Theme.weightEmphasis
                elideRight: true
            }
            MButton {
                text: qsTr("取消")
                compact: true
                variant: "ghost"
                onClicked: shortcutsTab.cancelRecording()
            }
        }
    }

    // 分组列表：每个快捷键独立一栏
    Repeater {
        model: shortcutsTab.groupedSections
        delegate: ColumnLayout {
            id: sectionCol
            required property var modelData
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            spacing: 4

            // 分组小标题
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 16
                Layout.bottomMargin: 4
                Layout.leftMargin: 2
                spacing: 8

                MText {
                    text: ShortcutRegistry.groupLabel(String(sectionCol.modelData.group))
                    color: Theme.textSecondary
                    fontSize: Theme.fontSizeXs
                    fontWeight: Theme.weightEmphasis
                }
                MText {
                    //: 快捷键分组标题旁的计数：这个分组里的快捷键条数
                    text: qsTr("%n 项", "", sectionCol.modelData.items.length)
                    color: Theme.textMuted
                    fontSize: Theme.fontSizeXs
                    fontFamily: Theme.fontMono
                }
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 1
                    color: Theme.borderSubtle
                }
            }

            // 该分组下的独立快捷键行
            Repeater {
                model: sectionCol.modelData.items
                delegate: Rectangle {
                    id: scRow
                    required property var modelData

                    readonly property string scId: String(scRow.modelData.id || "")
                    readonly property string scScope: String(scRow.modelData.scope || "global")
                    readonly property string scTitle: String(scRow.modelData.title || "")
                    readonly property string scDesc: String(scRow.modelData.desc || "")
                    readonly property string scKey: String(scRow.modelData.key || "")
                    readonly property string scDefaultKey: String(scRow.modelData.defaultKey || "")
                    readonly property bool scEditable: scRow.modelData.editable === true
                    readonly property bool isCustomized: scRow.scEditable && scRow.scKey !== scRow.scDefaultKey
                    readonly property bool isRecording: shortcutsTab.recordingId === scRow.scId

                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    implicitHeight: 38
                    radius: Theme.radiusSm
                    antialiasing: true
                    color: {
                        if (scRow.isRecording) return Theme.accentSoft
                        if (rowHover.containsMouse) return Theme.bgHover
                        return "transparent"
                    }
                    border.width: scRow.isRecording ? 1 : 0
                    border.color: Theme.accent
                    Behavior on color { ColorAnimation { duration: Theme.animMicro } }

                    MouseArea {
                        id: rowHover
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.NoButton
                    }

                    RowLayout {
                        id: rowLayout
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 10 }
                        spacing: 10

                        // 左侧：功能名称 + 作用域徽章（仅“全部”视图下显示）+ 已修改标记
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 6

                            MText {
                                text: scRow.scTitle
                                color: scRow.isRecording ? Theme.textPrimary : Theme.textBody
                                fontSize: Theme.fontSizeSm
                                fontWeight: (scRow.isRecording || scRow.isCustomized) ? Theme.weightEmphasis : Theme.weightRegular
                                elideRight: true
                            }

                            Rectangle {
                                visible: shortcutsTab.activeScopeFilter === "all"
                                implicitWidth: scopeBadgeLbl.implicitWidth + 10
                                implicitHeight: 18
                                radius: 9
                                color: scRow.scScope === "board" ? Theme.accentSoft : Theme.bgChip
                                MText {
                                    id: scopeBadgeLbl
                                    anchors.centerIn: parent
                                    text: ShortcutRegistry.scopeLabel(scRow.scScope)
                                    color: scRow.scScope === "board" ? Theme.accentText : Theme.textMuted
                                    fontSize: Theme.fontSizeXs
                                }
                            }

                            Rectangle {
                                visible: scRow.isCustomized
                                implicitWidth: modLbl.implicitWidth + 10
                                implicitHeight: 18
                                radius: 9
                                color: Theme.accentSoft
                                MText {
                                    id: modLbl
                                    anchors.centerIn: parent
                                    //: 快捷键行上的徽章：这条快捷键已被用户改成了非默认键位
                                    text: qsTr("已修改")
                                    color: Theme.accentText
                                    fontSize: Theme.fontSizeXs
                                }
                            }

                            Item { Layout.fillWidth: true }
                        }

                        // 右侧：单键恢复默认按钮（仅自定义项按需实例化，未改项零 MButton 开销）
                        Loader {
                            active: scRow.isCustomized && !scRow.isRecording
                            visible: active
                            sourceComponent: Component {
                                MButton {
                                    //: 按钮：把这一条快捷键恢复为默认键位
                                    text: qsTr("重置")
                                    compact: true
                                    pill: true
                                    variant: "ghost"
                                    onClicked: {
                                        ShortcutRegistry.resetShortcut(scRow.scId)
                                        AppShellController.showToast(qsTr("已恢复「%1」默认快捷键").arg(String(scRow.scTitle)), "info")
                                    }
                                }
                            }
                        }

                        // 右侧：可点击录制的键帽按钮（或不可修改项的固定键帽）
                        Rectangle {
                            id: keycapBtn
                            implicitWidth: Math.max(88, keycapTxt.implicitWidth + 20)
                            implicitHeight: 26
                            radius: 7
                            antialiasing: true
                            color: {
                                if (scRow.isRecording) return Theme.accentSoft
                                if (!scRow.scEditable) return "transparent"
                                if (keycapMouse.containsMouse) return Theme.bgPressed
                                return Theme.bgChip
                            }
                            border.width: scRow.scEditable ? 1 : 0
                            border.color: {
                                if (scRow.isRecording) return Theme.accent
                                if (keycapMouse.containsMouse || scRow.isCustomized) return Theme.accentRing
                                return Theme.borderSubtle
                            }
                            Behavior on color { ColorAnimation { duration: 110 } }
                            Behavior on border.color { ColorAnimation { duration: 110 } }

                            MText {
                                id: keycapTxt
                                anchors.centerIn: parent
                                text: scRow.isRecording
                                    ? qsTr("按下新快捷键...")
                                    : ShortcutRegistry.formatDisplay(scRow.scKey)
                                color: {
                                    if (scRow.isRecording) return Theme.accentText
                                    if (!scRow.scEditable) return Theme.textMuted
                                    if (scRow.isCustomized) return Theme.accentText
                                    return Theme.textPrimary
                                }
                                fontSize: Theme.fontSizeXs
                                fontWeight: scRow.isRecording || scRow.isCustomized ? Theme.weightEmphasis : Theme.weightRegular
                                fontFamily: scRow.isRecording ? Theme.fontFamilyUI : Theme.fontMono
                            }

                            MouseArea {
                                id: keycapMouse
                                anchors.fill: parent
                                enabled: scRow.scEditable
                                hoverEnabled: true
                                cursorShape: scRow.scEditable ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onEntered: {
                                    shortcutsTab.hoveredKeycapItem = keycapBtn
                                    shortcutsTab.hoveredKeycapTip = scRow.scEditable
                                        ? (scRow.isCustomized
                                            ? qsTr("点击修改（默认：%1）").arg(String(ShortcutRegistry.formatDisplay(scRow.scDefaultKey)))
                                            : qsTr("点击修改"))
                                        : qsTr("不可修改")
                                }
                                onExited: {
                                    if (shortcutsTab.hoveredKeycapItem === keycapBtn) {
                                        shortcutsTab.hoveredKeycapItem = null
                                    }
                                }
                                onClicked: shortcutsTab.beginRecording(scRow.scId)
                            }
                        }
                    }
                }
            }
        }
    }

    // 搜索无结果提示
    Item {
        Layout.fillWidth: true
        visible: shortcutsTab.groupedSections.length === 0
        implicitHeight: 84

        MText {
            anchors.centerIn: parent
            text: qsTr("未找到匹配的快捷键")
            color: Theme.textMuted
            fontSize: Theme.fontSizeSm
        }
    }
}
