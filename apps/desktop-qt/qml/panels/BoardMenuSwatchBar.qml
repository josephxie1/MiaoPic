// BoardMenuSwatchBar.qml — 白板右键菜单行内低饱和色点选择行（便签底色 / 小画板底色与边框色）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

Item {
    id: swatchRoot

    property string label: qsTr("便签底色")
    property string leadingIconName: "palette"
    property int leadingIconSize: 14
    property bool reserveLeadingIconSpace: true
    property string currentColor: ""
    property bool barEnabled: true
    property bool showReset: false
    property int menuInnerWidth: 248

    // 6 个明暗双态自适应低饱和色点（暗室护眼深调 / 明室柔纸浅调，确保文字对比度 ≥ 7:1）
    readonly property var presets: Theme.isDark ? [
        { name: qsTr("中性灰"), hex: "#2A2A2A", border: "#484848" },
        { name: qsTr("暖黄"),   hex: "#4A4226", border: "#786B3E" },
        { name: qsTr("灰蓝"),   hex: "#25364A", border: "#3E5A7A" },
        { name: qsTr("灰绿"),   hex: "#243D32", border: "#3B6653" },
        { name: qsTr("暗紫"),   hex: "#392947", border: "#5E4575" },
        { name: qsTr("暗红"),   hex: "#4A2628", border: "#783E42" }
    ] : [
        { name: qsTr("柔纸灰"), hex: "#ECECEF", border: "#C8C8D2" },
        { name: qsTr("暖米黄"), hex: "#F6EED9", border: "#D6C59A" },
        { name: qsTr("晴雾蓝"), hex: "#E4EEF8", border: "#B0C8E2" },
        { name: qsTr("薄荷绿"), hex: "#E2F1EA", border: "#A8D0BD" },
        { name: qsTr("淡烟紫"), hex: "#EFE8F7", border: "#C9B6E0" },
        { name: qsTr("浅绯红"), hex: "#F8E6E7", border: "#DFB2B5" }
    ]

    signal swatchChosen(string hex, string borderHex)

    implicitWidth: menuInnerWidth
    implicitHeight: visible ? 32 : 0
    width: menuInnerWidth
    height: visible ? implicitHeight : 0

    RowLayout {
        anchors {
            fill: parent
            leftMargin: 11
            rightMargin: 10
        }
        spacing: 0

        Item {
            visible: swatchRoot.reserveLeadingIconSpace || swatchRoot.leadingIconName.length > 0
            Layout.preferredWidth: swatchRoot.leadingIconSize + 7
            Layout.preferredHeight: swatchRoot.leadingIconSize

            MIcon {
                visible: swatchRoot.leadingIconName.length > 0
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                name: swatchRoot.leadingIconName
                size: swatchRoot.leadingIconSize
                color: swatchRoot.barEnabled ? Theme.textSecondary : Theme.textMuted
            }
        }

        MText {
            text: swatchRoot.label
            color: swatchRoot.barEnabled ? Theme.textBody : Theme.textMuted
            fontSize: Theme.fontSizeSm
        }

        Item { Layout.fillWidth: true }

        RowLayout {
            spacing: 5

            // 可选重置默认色圆点（用于小画板恢复默认中性灰）
            Rectangle {
                visible: swatchRoot.showReset
                implicitWidth: 16
                implicitHeight: 16
                radius: 8
                color: Theme.bgChrome
                border.width: swatchRoot.currentColor.length === 0 ? 2 : 1
                border.color: swatchRoot.currentColor.length === 0 ? Theme.accent : Theme.borderStrong

                Rectangle {
                    anchors.centerIn: parent
                    width: 10
                    height: 1.5
                    rotation: -45
                    color: Theme.textMuted
                }

                MouseArea {
                    id: resetMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: swatchRoot.barEnabled
                    cursorShape: Qt.PointingHandCursor
                    onClicked: swatchRoot.swatchChosen("", "")
                }
                MTooltip { visible: resetMouse.containsMouse; text: qsTr("默认中性灰") }
            }

            Repeater {
                model: swatchRoot.presets
                delegate: Rectangle {
                    id: dot
                    required property var modelData
                    readonly property string hex: String(dot.modelData.hex)
                    readonly property string bHex: String(dot.modelData.border)
                    readonly property bool selected: swatchRoot.currentColor.toUpperCase() === hex.toUpperCase()

                    implicitWidth: 16
                    implicitHeight: 16
                    radius: 8
                    color: hex
                    border.width: dot.selected ? 2 : 1
                    border.color: dot.selected ? Theme.accent : (dotMouse.containsMouse ? Theme.textPrimary : bHex)

                    MouseArea {
                        id: dotMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: swatchRoot.barEnabled
                        cursorShape: Qt.PointingHandCursor
                        onClicked: swatchRoot.swatchChosen(dot.hex, dot.bHex)
                    }

                    MTooltip {
                        visible: dotMouse.containsMouse
                        text: String(dot.modelData.name) + " (" + dot.hex + ")"
                    }
                }
            }
        }
    }
}
