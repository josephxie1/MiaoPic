// FolderColorMenuRow.qml — 文件夹右键菜单内置颜色快捷切换行（复用 GlassColorSwatchRow）
pragma ComponentBehavior: Bound

import QtQuick
import MiaoPic

Item {
    id: colorRowRoot

    property string currentColor: ""
    property bool writable: true

    signal colorSelected(string hex)
    signal customColorRequested()

    implicitWidth: Math.max(216, innerRow.implicitWidth + 22)
    implicitHeight: visible ? 58 : 0
    height: visible ? implicitHeight : 0

    GlassColorSwatchRow {
        id: innerRow
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 11; rightMargin: 11 }
        label: qsTr("图标颜色")
        leadingIconName: "palette"
        currentColor: colorRowRoot.currentColor
        writable: colorRowRoot.writable
        inlinePickerEnabled: false
        fillSlots: false
        slotSize: 19
        dotSize: 16
        swatchSpacing: 5
        showCheckDot: true
        resetTooltip: qsTr("默认颜色")
        swatches: Theme.folderQuickSwatches
        onColorSelected: (hex) => colorRowRoot.colorSelected(hex)
        onCustomToggleRequested: colorRowRoot.customColorRequested()
    }
}
