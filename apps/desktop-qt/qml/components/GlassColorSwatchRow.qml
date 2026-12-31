// GlassColorSwatchRow.qml — 通用玻璃/菜单配色行（恢复默认 + 预设色点 + 可选内联/外部自定义拾色入口）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

Item {
    id: swatchRoot

    property string label: qsTr("颜色")
    property string leadingIconName: ""
    property int leadingIconSize: 14
    property string currentColor: ""
    property string defaultSeedHex: "#3B82F6"
    property var swatches: []
    property bool pickerExpanded: false
    property bool inlinePickerEnabled: true
    property bool writable: true
    property bool fillSlots: true
    property int slotSize: 22
    property int dotSize: 17
    property int swatchSpacing: 0
    property bool showCheckDot: false
    property string resetTooltip: qsTr("跟随主题默认")

    signal colorSelected(string hex)
    signal customToggleRequested()
    signal dragStarted()
    signal colorPreviewed(string hex)
    signal dragFinished()
    signal colorCommitted(string hex)

    readonly property string normalizedCurrent: swatchRoot.currentColor.trim().toUpperCase()
    readonly property bool isCustomActive: {
        if (swatchRoot.normalizedCurrent.length === 0) return false
        const list = swatchRoot.swatches || []
        for (let i = 0; i < list.length; ++i) {
            if (String(list[i].hex).toUpperCase() === swatchRoot.normalizedCurrent) return false
        }
        return true
    }

    function isLightHex(h: string): bool {
        if (!h || h.length !== 7) return false
        const r = parseInt(h.slice(1, 3), 16)
        const g = parseInt(h.slice(3, 5), 16)
        const b = parseInt(h.slice(5, 7), 16)
        return (0.299 * r + 0.587 * g + 0.114 * b) > 176
    }

    onPickerExpandedChanged: {
        if (swatchRoot.inlinePickerEnabled && swatchRoot.pickerExpanded) {
            inlinePicker.syncFromExternal(swatchRoot.normalizedCurrent.length > 0 ? swatchRoot.normalizedCurrent : swatchRoot.defaultSeedHex)
        }
    }

    implicitWidth: 256
    implicitHeight: rootCol.implicitHeight

    ColumnLayout {
        id: rootCol
        anchors { left: parent.left; right: parent.right }
        spacing: 6

        RowLayout {
            Layout.fillWidth: true
            spacing: swatchRoot.leadingIconName.length > 0 ? 7 : 6

            MIcon {
                visible: swatchRoot.leadingIconName.length > 0
                Layout.preferredWidth: swatchRoot.leadingIconSize
                Layout.preferredHeight: swatchRoot.leadingIconSize
                name: swatchRoot.leadingIconName
                size: swatchRoot.leadingIconSize
                color: swatchRoot.writable ? Theme.textSecondary : Theme.textMuted
            }

            MText { text: swatchRoot.label; color: swatchRoot.writable ? Theme.textSecondary : Theme.textMuted; fontSize: Theme.fontSizeXs }
            Item { Layout.fillWidth: true }

            Rectangle {
                implicitWidth: customRow.implicitWidth + 10; implicitHeight: 20; radius: Theme.radiusXs
                color: swatchRoot.pickerExpanded ? Theme.accentSoft : ((customMouse.containsMouse && swatchRoot.writable) ? Theme.bgHover : "transparent")
                border.width: swatchRoot.pickerExpanded ? 1 : 0; border.color: Theme.accentRing

                RowLayout {
                    id: customRow
                    anchors.centerIn: parent; spacing: 4
                    Rectangle {
                        visible: swatchRoot.isCustomActive
                        Layout.preferredWidth: 9; Layout.preferredHeight: 9; radius: 5
                        color: swatchRoot.isCustomActive ? swatchRoot.normalizedCurrent : "transparent"
                        border.width: 1; border.color: Theme.borderHud
                    }
                    MText {
                        text: (swatchRoot.inlinePickerEnabled && swatchRoot.pickerExpanded) ? qsTr("收起色板") : qsTr("自定义…")
                        color: !swatchRoot.writable ? Theme.textMuted
                            : (swatchRoot.pickerExpanded || customMouse.containsMouse ? Theme.accentText : Theme.textSecondary)
                        fontSize: Theme.fontSizeXs
                    }
                }
                MouseArea {
                    id: customMouse
                    anchors.fill: parent; enabled: swatchRoot.writable; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: swatchRoot.customToggleRequested()
                }
            }
        }

        // 1 个恢复默认圆点 + 预设色点行
        RowLayout {
            Layout.fillWidth: true
            spacing: swatchRoot.swatchSpacing

            Item {
                id: resetSlot
                Layout.fillWidth: swatchRoot.fillSlots
                Layout.preferredWidth: swatchRoot.slotSize
                Layout.preferredHeight: swatchRoot.slotSize
                readonly property bool selected: swatchRoot.normalizedCurrent.length === 0

                Rectangle {
                    anchors.centerIn: parent
                    width: resetSlot.selected ? (swatchRoot.dotSize + 3) : (resetMouse.containsMouse ? (swatchRoot.dotSize + 2) : swatchRoot.dotSize)
                    height: width; radius: width * 0.5
                    color: Theme.bgChip
                    border.width: resetSlot.selected ? 2 : 1
                    border.color: resetSlot.selected ? Theme.textPrimary : Theme.borderHud
                    opacity: swatchRoot.writable ? 1.0 : Theme.disabledOpacity
                    Behavior on width { NumberAnimation { duration: Theme.animMicro; easing.type: Easing.OutCubic } }

                    Rectangle { anchors.centerIn: parent; width: 11; height: 1.5; radius: 1; rotation: -45; color: Theme.textSecondary }
                }
                MouseArea {
                    id: resetMouse
                    anchors.fill: parent; enabled: swatchRoot.writable; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: swatchRoot.colorSelected("")
                }
                MTooltip { visible: resetMouse.containsMouse; text: swatchRoot.resetTooltip }
            }

            Repeater {
                model: swatchRoot.swatches
                delegate: Item {
                    id: dotSlot
                    required property var modelData
                    readonly property string hex: String(dotSlot.modelData.hex).toUpperCase()
                    readonly property bool selected: swatchRoot.normalizedCurrent === dotSlot.hex

                    Layout.fillWidth: swatchRoot.fillSlots
                    Layout.preferredWidth: swatchRoot.slotSize
                    Layout.preferredHeight: swatchRoot.slotSize

                    Rectangle {
                        anchors.centerIn: parent
                        width: dotSlot.selected ? (swatchRoot.dotSize + 3) : (dotMouse.containsMouse ? (swatchRoot.dotSize + 2) : swatchRoot.dotSize)
                        height: width; radius: width * 0.5; color: dotSlot.hex
                        border.width: dotSlot.selected ? 2 : 1
                        border.color: dotSlot.selected
                            ? (swatchRoot.showCheckDot ? Theme.textPrimary : Theme.accent)
                            : Theme.borderStrong
                        opacity: swatchRoot.writable ? 1.0 : Theme.disabledOpacity
                        Behavior on width { NumberAnimation { duration: Theme.animMicro; easing.type: Easing.OutCubic } }

                        Rectangle {
                            visible: swatchRoot.showCheckDot && dotSlot.selected
                            anchors.centerIn: parent
                            width: 5; height: 5; radius: 2.5
                            color: swatchRoot.isLightHex(dotSlot.hex) ? "#121216" : "#FFFFFF"
                        }
                    }
                    MouseArea {
                        id: dotMouse
                        anchors.fill: parent; enabled: swatchRoot.writable; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            swatchRoot.colorSelected(dotSlot.hex)
                            if (swatchRoot.inlinePickerEnabled && swatchRoot.pickerExpanded) inlinePicker.syncFromExternal(dotSlot.hex)
                        }
                    }
                    MTooltip { visible: dotMouse.containsMouse; text: String(dotSlot.modelData.name) }
                }
            }
        }

        InlineColorPicker {
            id: inlinePicker
            visible: swatchRoot.inlinePickerEnabled && swatchRoot.pickerExpanded
            Layout.fillWidth: true
            writable: swatchRoot.writable
            hexColor: swatchRoot.normalizedCurrent.length > 0 ? swatchRoot.normalizedCurrent : swatchRoot.defaultSeedHex
            onDragStarted: swatchRoot.dragStarted()
            onColorPreviewed: (hex) => swatchRoot.colorPreviewed(hex)
            onDragFinished: swatchRoot.dragFinished()
            onColorCommitted: (hex) => swatchRoot.colorCommitted(hex)
        }
    }
}
