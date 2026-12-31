// MOptionChipsRow.qml — 通用可选项选择器（默认统一滑动分段控件 / chipStyle 或 multiSelect 无框胶囊 / ghost 轻量文字动作组）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

Item {
    id: chipsRoot

    property var model: []
    property var currentValue: null
    property var selectedValues: []
    property bool multiSelect: false
    property bool chipStyle: false
    property bool itemsEnabled: true
    property int chipHeight: 26
    property int chipPaddingX: 9
    property real spacing: 4
    property string labelPrefix: ""
    property string labelSuffix: ""
    property string buttonVariant: "default"

    signal selected(var value)

    readonly property bool isGhostMode: !chipsRoot.chipStyle && !chipsRoot.multiSelect && chipsRoot.buttonVariant === "ghost"
    readonly property bool isChipMode: chipsRoot.chipStyle || chipsRoot.multiSelect
    readonly property bool isSegmentMode: !chipsRoot.isChipMode && !chipsRoot.isGhostMode

    property bool pillReady: false
    Component.onCompleted: Qt.callLater(() => { chipsRoot.pillReady = true })

    function extractValue(entry: var): var {
        if (typeof entry === "object" && entry !== null) {
            if (entry.id !== undefined) return entry.id
            if (entry.value !== undefined) return entry.value
            if (entry.px !== undefined) return entry.px
            if (entry.mb !== undefined) return entry.mb
        }
        return entry
    }

    function extractLabel(entry: var): string {
        if (typeof entry === "object" && entry !== null && entry.label !== undefined) {
            return String(entry.label)
        }
        return chipsRoot.labelPrefix + String(entry) + chipsRoot.labelSuffix
    }

    function isValueActive(val: var): bool {
        if (chipsRoot.multiSelect) {
            return chipsRoot.selectedValues && chipsRoot.selectedValues.indexOf(val) >= 0
        }
        return chipsRoot.currentValue === val
    }

    function isEntryDanger(entry: var): bool {
        return typeof entry === "object" && entry !== null && entry.danger === true
    }

    function isEntryEnabled(entry: var): bool {
        return chipsRoot.itemsEnabled && !(typeof entry === "object" && entry !== null && entry.enabled === false)
    }

    readonly property int activeSegIdx: {
        if (!chipsRoot.isSegmentMode || !chipsRoot.model) return -1
        for (let i = 0; i < chipsRoot.model.length; ++i) {
            if (chipsRoot.isValueActive(chipsRoot.extractValue(chipsRoot.model[i]))) return i
        }
        return -1
    }

    readonly property Item activeSegItem: (chipsRoot.isSegmentMode && chipsRoot.activeSegIdx >= 0 && segRepeater.count > chipsRoot.activeSegIdx)
        ? segRepeater.itemAt(chipsRoot.activeSegIdx)
        : null
    readonly property bool activeSegDanger: (chipsRoot.isSegmentMode && chipsRoot.activeSegIdx >= 0 && chipsRoot.model && chipsRoot.activeSegIdx < chipsRoot.model.length)
        ? chipsRoot.isEntryDanger(chipsRoot.model[chipsRoot.activeSegIdx])
        : false

    implicitWidth: chipsRoot.isSegmentMode
        ? segTrack.implicitWidth
        : (chipsRoot.isChipMode ? chipRow.implicitWidth : ghostRow.implicitWidth)
    implicitHeight: chipsRoot.isSegmentMode
        ? segTrack.implicitHeight
        : (chipsRoot.isChipMode ? chipRow.implicitHeight : ghostRow.implicitHeight)
    width: implicitWidth
    height: implicitHeight

    // 1. 默认：统一滑动分段控件（单条柔和轨道 + 平滑滑动高亮滑块，大幅减少矩形按钮噪声）
    Rectangle {
        id: segTrack
        visible: chipsRoot.isSegmentMode
        implicitWidth: segRow.implicitWidth + 6
        implicitHeight: Math.max(30, chipsRoot.chipHeight + 4)
        radius: Theme.radiusSm
        antialiasing: true
        color: Theme.bgChip
        border.width: 0
        opacity: chipsRoot.itemsEnabled ? 1.0 : Theme.disabledOpacity

        // 共享滑动活跃滑块
        Rectangle {
            id: segPill
            visible: chipsRoot.activeSegItem !== null && chipsRoot.activeSegItem.width > 0
            x: chipsRoot.activeSegItem ? (segRow.x + chipsRoot.activeSegItem.x) : 3
            y: 3
            width: chipsRoot.activeSegItem ? chipsRoot.activeSegItem.width : 0
            height: Math.max(20, segTrack.height - 6)
            radius: Theme.radiusXs
            antialiasing: true
            color: chipsRoot.activeSegDanger
                ? Theme.dangerSoft
                : Theme.bgSegmentPill
            border.width: Theme.isDark || chipsRoot.activeSegDanger ? 0 : 1
            border.color: Theme.borderSubtle

            Behavior on x { enabled: chipsRoot.pillReady; NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutQuart } }
            Behavior on width { enabled: chipsRoot.pillReady; NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutQuart } }
            Behavior on color { ColorAnimation { duration: Theme.animFast } }

            Rectangle {
                visible: Theme.isDark && !chipsRoot.activeSegDanger
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 1 }
                height: 1
                radius: Theme.radiusXs
                color: Theme.highlightTop
                opacity: 0.35
            }
        }

        RowLayout {
            id: segRow
            anchors.centerIn: parent
            spacing: 3

            Repeater {
                id: segRepeater
                model: chipsRoot.isSegmentMode ? chipsRoot.model : []
                delegate: Rectangle {
                    id: segBtn
                    required property var modelData
                    readonly property var optVal: chipsRoot.extractValue(segBtn.modelData)
                    readonly property bool isAct: chipsRoot.isValueActive(segBtn.optVal)
                    readonly property bool isDanger: chipsRoot.isEntryDanger(segBtn.modelData)
                    readonly property bool itemEnabled: chipsRoot.isEntryEnabled(segBtn.modelData)

                    implicitWidth: Math.max(32, segLbl.implicitWidth + 20)
                    implicitHeight: Math.max(22, segTrack.height - 6)
                    radius: Theme.radiusXs
                    opacity: segBtn.itemEnabled ? 1.0 : Theme.disabledOpacity
                    color: (!segBtn.isAct && segBtn.itemEnabled && segMouse.containsMouse)
                        ? (segMouse.pressed ? Theme.bgPressed : Theme.bgHover)
                        : "transparent"

                    Accessible.role: Accessible.RadioButton
                    Accessible.name: chipsRoot.extractLabel(segBtn.modelData)
                    Accessible.checked: segBtn.isAct
                    // 读屏与辅助功能的操作入口：没有它，这个选项只能用真实鼠标点。
                    // 单选 / 复选角色在 macOS 上收到的是「切换」动作，其它平台是「按下」，两个都接。
                    Accessible.onPressAction: { if (chipsRoot.isEntryEnabled(segBtn.modelData)) chipsRoot.selected(segBtn.optVal) }
                    Accessible.onToggleAction: { if (chipsRoot.isEntryEnabled(segBtn.modelData)) chipsRoot.selected(segBtn.optVal) }

                    Behavior on color { ColorAnimation { duration: Theme.animMicro } }

                    MText {
                        id: segLbl
                        anchors.centerIn: parent
                        text: chipsRoot.extractLabel(segBtn.modelData)
                        color: {
                            if (segBtn.isDanger && segBtn.isAct) return Theme.statusError
                            if (segBtn.isAct) return Theme.textPrimary
                            return (segBtn.itemEnabled && segMouse.containsMouse) ? Theme.textPrimary : Theme.textSecondary
                        }
                        fontSize: Theme.fontSizeXs
                        fontWeight: segBtn.isAct ? Theme.weightEmphasis : Theme.weightRegular
                    }

                    MouseArea {
                        id: segMouse
                        anchors.fill: parent
                        enabled: segBtn.itemEnabled
                        hoverEnabled: true
                        cursorShape: segBtn.itemEnabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: chipsRoot.selected(segBtn.optVal)
                    }
                }
            }
        }
    }

    // 2. 无边框柔和胶囊筛选组（chipStyle / multiSelect）
    RowLayout {
        id: chipRow
        visible: chipsRoot.isChipMode
        spacing: Math.max(2, chipsRoot.spacing)

        Repeater {
            model: chipsRoot.isChipMode ? chipsRoot.model : []
            delegate: Rectangle {
                id: optChip
                required property var modelData
                readonly property var optVal: chipsRoot.extractValue(optChip.modelData)
                readonly property string swatch: (typeof optChip.modelData === "object" && optChip.modelData !== null && optChip.modelData.swatch)
                    ? String(optChip.modelData.swatch) : ""
                readonly property bool isAct: chipsRoot.isValueActive(optChip.optVal)
                readonly property bool itemEnabled: chipsRoot.isEntryEnabled(optChip.modelData)

                implicitWidth: chipInner.implicitWidth + chipsRoot.chipPaddingX * 2
                implicitHeight: chipsRoot.chipHeight
                radius: Math.round(height * 0.5)
                opacity: optChip.itemEnabled ? 1.0 : Theme.disabledOpacity
                color: {
                    if (optChip.isAct) return Theme.accentSoft
                    if (optChip.itemEnabled && chipMouse.pressed) return Theme.bgPressed
                    if (optChip.itemEnabled && chipMouse.containsMouse) return Theme.bgHover
                    return optChip.swatch.length > 0 ? Theme.bgSurfaceSubtle : "transparent"
                }
                border.width: 0
                scale: (chipMouse.pressed && optChip.itemEnabled) ? 0.97 : 1.0

                Accessible.role: chipsRoot.multiSelect ? Accessible.CheckBox : Accessible.RadioButton
                Accessible.name: chipsRoot.extractLabel(optChip.modelData)
                Accessible.checked: optChip.isAct
                Accessible.onPressAction: { if (chipsRoot.isEntryEnabled(optChip.modelData)) chipsRoot.selected(optChip.optVal) }
                Accessible.onToggleAction: { if (chipsRoot.isEntryEnabled(optChip.modelData)) chipsRoot.selected(optChip.optVal) }

                Behavior on color { ColorAnimation { duration: Theme.animMicro } }
                Behavior on scale { NumberAnimation { duration: Theme.animInstant; easing.type: Easing.OutCubic } }

                RowLayout {
                    id: chipInner
                    anchors.centerIn: parent
                    spacing: 5

                    Rectangle {
                        visible: optChip.swatch.length > 0
                        implicitWidth: 8
                        implicitHeight: 8
                        radius: 4
                        color: optChip.swatch.length > 0 ? optChip.swatch : "transparent"
                    }

                    MText {
                        text: chipsRoot.extractLabel(optChip.modelData)
                        color: optChip.isAct ? Theme.accentText : (chipMouse.containsMouse ? Theme.textPrimary : Theme.textSecondary)
                        fontSize: Theme.fontSizeXs
                        fontWeight: optChip.isAct ? Theme.weightEmphasis : Theme.weightRegular
                    }
                }

                MouseArea {
                    id: chipMouse
                    anchors.fill: parent
                    enabled: optChip.itemEnabled
                    hoverEnabled: true
                    cursorShape: optChip.itemEnabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: chipsRoot.selected(optChip.optVal)
                }
            }
        }
    }

    // 3. 轻量无框文字动作组（buttonVariant === "ghost"）
    RowLayout {
        id: ghostRow
        visible: chipsRoot.isGhostMode
        spacing: Math.max(2, chipsRoot.spacing)

        Repeater {
            model: chipsRoot.isGhostMode ? chipsRoot.model : []
            delegate: MButton {
                id: ghostBtn
                required property var modelData
                readonly property var optVal: chipsRoot.extractValue(ghostBtn.modelData)
                readonly property bool isDanger: chipsRoot.isEntryDanger(ghostBtn.modelData)
                readonly property bool isAct: chipsRoot.isValueActive(ghostBtn.optVal)

                text: chipsRoot.extractLabel(ghostBtn.modelData)
                compact: true
                enabled: chipsRoot.isEntryEnabled(ghostBtn.modelData)
                active: ghostBtn.isAct
                variant: (ghostBtn.isDanger && ghostBtn.isAct) ? "danger" : "ghost"
                onClicked: chipsRoot.selected(ghostBtn.optVal)
            }
        }
    }
}
