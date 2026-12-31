// BoardTextBoxPopover.qml — 文字底框向上弹出磨砂玻璃编辑面板（颜色 / 透明度 / 圆角大小）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

MGlassPopover {
    id: popRoot

    property int glassEpoch: 0
    property string bgColor: ""
    property int bgOpacityPercent: 100
    property int bgRadius: 8
    property bool writable: true
    property bool customPickerExpanded: false

    readonly property var bgColorPresets: [
        { name: qsTr("深炭"), hex: "#18181E" }, { name: qsTr("石墨灰"), hex: "#2A2A32" },
        { name: qsTr("柔白"), hex: "#F5F5F7" }, { name: qsTr("暖米黄"), hex: "#FEF3C7" },
        { name: qsTr("绯红底"), hex: "#4C1D24" }, { name: qsTr("深琥珀"), hex: "#452A12" },
        { name: qsTr("森绿底"), hex: "#143D2E" }, { name: qsTr("深钴蓝"), hex: "#1E3A5F" }
    ]

    onOpenChanged: if (!open) customPickerExpanded = false

    popoverWidth: 274
    contentMargins: 10
    contentSpacing: 9
    captureEpoch: popRoot.glassEpoch + (popRoot.customPickerExpanded ? 100 : 0)

    MText { text: qsTr("文字底框"); color: Theme.textPrimary; fontSize: Theme.fontSizeSm; fontWeight: Theme.weightEmphasis }

    GlassColorSwatchRow {
        Layout.fillWidth: true
        label: qsTr("底框颜色")
        currentColor: popRoot.bgColor
        defaultSeedHex: Theme.isDark ? "#2A2A32" : "#F5F5F7"
        swatches: popRoot.bgColorPresets
        pickerExpanded: popRoot.customPickerExpanded
        writable: popRoot.writable
        onCustomToggleRequested: popRoot.customPickerExpanded = !popRoot.customPickerExpanded
        onColorSelected: (hex) => BoardController.setSelectedTextBgColor(hex, false)
        onDragStarted: BoardController.beginSelectedTextStyleEdit()
        onColorPreviewed: (hex) => BoardController.setSelectedTextBgColor(hex, true)
        onDragFinished: BoardController.commitStyleEdit()
        onColorCommitted: (hex) => BoardController.setSelectedTextBgColor(hex, false)
    }

    GlassSliderRow {
        objectName: "bgOpacitySlider"
        Layout.fillWidth: true
        label: qsTr("透明度")
        valueText: popRoot.bgOpacityPercent + "%"
        minValue: 0; maxValue: 100; stepSize: 1
        value: popRoot.bgOpacityPercent
        writable: popRoot.writable
        onDragStarted: BoardController.beginSelectedTextStyleEdit()
        onValuePreviewed: (v) => BoardController.setSelectedTextBgOpacity(Math.round(v), true)
        onDragFinished: BoardController.commitStyleEdit()
    }

    GlassSliderRow {
        objectName: "bgRadiusSlider"
        Layout.fillWidth: true
        label: qsTr("圆角大小")
        valueText: popRoot.bgRadius + " px"
        minValue: 0; maxValue: 48; stepSize: 1
        value: popRoot.bgRadius
        writable: popRoot.writable
        onDragStarted: BoardController.beginSelectedTextStyleEdit()
        onValuePreviewed: (v) => BoardController.setSelectedTextBgRadius(Math.round(v), true)
        onDragFinished: BoardController.commitStyleEdit()
    }
}
