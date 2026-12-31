// FolderColorPickerModal.qml — 零延迟 Monolith Glass 主题一致自定义文件夹颜色选择器（复用 InlineColorPicker）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

MModal {
    id: pickerModal

    property string targetFolderId: ""
    property string targetFolderName: ""
    property bool syncingHexText: false

    readonly property var quickHues: [
        //: 文件夹图标颜色快选色块的名称（鼠标悬停时显示）；这一组 12 个都是颜色名
        { name: qsTr("珊瑚红"), hex: "#E55B5B" }, { name: qsTr("赤橘橙"), hex: "#E8703A" },
        { name: qsTr("琥珀橙"), hex: "#E89B38" }, { name: qsTr("暖金黄"), hex: "#DCA82B" },
        { name: qsTr("嫩芽绿"), hex: "#76B947" }, { name: qsTr("翡翠绿"), hex: "#34A86C" },
        { name: qsTr("青碧蓝"), hex: "#26A6A6" }, { name: qsTr("天青蓝"), hex: "#2D9CDB" },
        { name: qsTr("晴空蓝"), hex: "#3B82F6" }, { name: qsTr("深钴蓝"), hex: "#4F5BD5" },
        { name: qsTr("靛罗紫"), hex: "#7C5CE6" }, { name: qsTr("樱花粉"), hex: "#D9569B" }
    ]

    function syncHex(): void {
        pickerModal.syncingHexText = true
        hexField.text = hsvPicker.pickedHex
        pickerModal.syncingHexText = false
    }

    function openForFolder(folderId: string, folderName: string, currentColor: string): void {
        pickerModal.targetFolderId = folderId
        pickerModal.targetFolderName = folderName || ""
        hsvPicker.syncFromExternal(currentColor)
        pickerModal.syncHex()
        pickerModal.open = true
    }

    function commitAndClose(hex: string): void {
        if (pickerModal.targetFolderId.length > 0) OrganizeController.setFolderColor(pickerModal.targetFolderId, hex)
        pickerModal.open = false
        pickerModal.closed()
    }

    //: 文件夹图标颜色选择弹窗的标题，%1 是文件夹名称
    title: pickerModal.targetFolderName.length > 0 ? qsTr("图标颜色 · %1").arg(String(pickerModal.targetFolderName)) : qsTr("自定义文件夹图标颜色")
    dialogWidth: 368

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 12

        InlineColorPicker {
            id: hsvPicker
            Layout.fillWidth: true
            svHeight: 158
            hueBarHeight: 18
            cursorSize: 16
            contentSpacing: 12
            showFrame: false
            showHexRow: false
            onColorPreviewed: pickerModal.syncHex()
        }

        // 实时预览（侧栏图标 + 色块）与 Hex 色值输入
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: Theme.controlHeight
                radius: Theme.radiusSm
                color: Theme.bgCanvas
                border.width: 1; border.color: Theme.borderSubtle

                RowLayout {
                    anchors { fill: parent; leftMargin: 9; rightMargin: 9 }
                    spacing: 7
                    MIcon { Layout.alignment: Qt.AlignVCenter; name: "folder-open"; size: 16; solidTint: hsvPicker.pickedHex; color: hsvPicker.pickedColor }
                    MText {
                        Layout.fillWidth: true; Layout.alignment: Qt.AlignVCenter
                        text: pickerModal.targetFolderName.length > 0 ? pickerModal.targetFolderName : qsTr("文件夹预览")
                        color: Theme.textPrimary; fontSize: Theme.fontSizeSm; fontWeight: Theme.weightEmphasis; elideRight: true
                    }
                    Rectangle {
                        Layout.alignment: Qt.AlignVCenter; Layout.preferredWidth: 16; Layout.preferredHeight: 16
                        radius: 4; color: hsvPicker.pickedColor; border.width: 1; border.color: Theme.borderHud
                    }
                }
            }

            MTextField {
                id: hexField
                Layout.fillWidth: false
                Layout.preferredWidth: 106
                monospace: true
                centered: true
                maximumLength: 7
                onEdited: (txt) => { if (!pickerModal.syncingHexText) hsvPicker.parseHexToHsv(txt) }
                onAccepted: pickerModal.commitAndClose(hsvPicker.pickedHex)
            }
        }

        // 12 色相快选条
        RowLayout {
            Layout.fillWidth: true
            spacing: 0

            Repeater {
                model: pickerModal.quickHues
                delegate: Item {
                    id: qDot
                    required property var modelData
                    readonly property string hex: String(qDot.modelData.hex)
                    readonly property bool active: hsvPicker.pickedHex === qDot.hex

                    Layout.fillWidth: true
                    Layout.preferredHeight: 22

                    Rectangle {
                        anchors.centerIn: parent
                        width: qDot.active ? 20 : (qMouse.containsMouse ? 19 : 17)
                        height: width; radius: width * 0.5; color: qDot.hex
                        border.width: qDot.active ? 2 : 1
                        border.color: qDot.active ? (Theme.isDark ? "#FFFFFF" : "#18181B") : (Theme.isDark ? "#33FFFFFF" : "#22000000")
                        Behavior on width { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

                        Rectangle { visible: qDot.active; anchors.centerIn: parent; width: 5; height: 5; radius: 3; color: "#FFFFFF" }
                    }

                    MouseArea {
                        id: qMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { hsvPicker.parseHexToHsv(qDot.hex); pickerModal.syncHex() }
                    }
                    MTooltip { visible: qMouse.containsMouse; text: String(qDot.modelData.name) }
                }
            }
        }

        // 底部操作栏
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 2
            spacing: 8

            MButton { text: qsTr("恢复默认"); compact: true; variant: "ghost"; onClicked: pickerModal.commitAndClose("") }
            Item { Layout.fillWidth: true }
            MButton { text: qsTr("取消"); compact: true; variant: "ghost"; onClicked: { pickerModal.open = false; pickerModal.closed() } }
            MButton { text: qsTr("应用颜色"); compact: true; variant: "primary"; onClicked: pickerModal.commitAndClose(hsvPicker.pickedHex) }
        }
    }
}
