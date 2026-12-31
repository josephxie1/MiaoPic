// BoardTextWeightPopover.qml — 字重向上弹出磨砂玻璃菜单（9 档预设字重 + 100~900 连续滑块）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

MGlassPopover {
    id: popRoot

    property alias glassEpoch: popRoot.captureEpoch
    property int currentWeight: 400
    property bool writable: true

    signal presetChosen(int weight)
    signal dragStarted()
    signal weightPreviewed(int weight)
    signal dragFinished()

    readonly property var weightPresets: [
        { weight: 100, name: qsTr("极细") }, { weight: 200, name: qsTr("纤细") }, { weight: 300, name: qsTr("细体") },
        { weight: 400, name: qsTr("常规") }, { weight: 500, name: qsTr("中等") }, { weight: 600, name: qsTr("半粗") },
        { weight: 700, name: qsTr("粗体") }, { weight: 800, name: qsTr("特粗") },
        //: 字重预设名（900，最粗的一档，对应 Black），不是「黑体」这种字体
        { weight: 900, name: qsTr("黑体") }
    ]

    popoverWidth: 214
    contentMargins: 8
    contentSpacing: 2

    Repeater {
        model: popRoot.weightPresets
        delegate: Rectangle {
            id: optRow
            required property var modelData
            readonly property int optWeight: Number(optRow.modelData.weight)
            readonly property bool isActive: popRoot.currentWeight === optRow.optWeight

            Layout.fillWidth: true
            implicitHeight: 26
            radius: Theme.radiusXs
            color: optRow.isActive ? Theme.accentSoft : ((optMouse.containsMouse && popRoot.writable) ? Theme.bgHover : "transparent")
            Behavior on color { ColorAnimation { duration: Theme.animFast } }

            RowLayout {
                anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                spacing: 6

                Item {
                    implicitWidth: 14; implicitHeight: 14
                    MIcon { anchors.centerIn: parent; visible: optRow.isActive; name: "check"; size: 14; color: Theme.accentText }
                }
                MText {
                    Layout.fillWidth: true
                    text: String(optRow.modelData.name)
                    color: optRow.isActive ? Theme.accentText : Theme.textPrimary
                    fontSize: Theme.fontSizeXs; fontWeight: optRow.optWeight
                }
                MText {
                    text: String(optRow.optWeight)
                    color: optRow.isActive ? Theme.accentText : Theme.textMuted
                    fontSize: Theme.fontSizeXs
                }
            }

            MouseArea {
                id: optMouse
                anchors.fill: parent
                enabled: popRoot.writable
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: popRoot.presetChosen(optRow.optWeight)
            }
        }
    }

    Rectangle { Layout.fillWidth: true; Layout.topMargin: 4; Layout.bottomMargin: 4; implicitHeight: 1; color: Theme.borderDivider }

    GlassSliderRow {
        id: weightSlider
        objectName: "weightPopoverSlider"
        Layout.fillWidth: true
        label: qsTr("滑动字重")
        valueText: String(popRoot.currentWeight)
        minValue: 100; maxValue: 900; stepSize: 10
        value: popRoot.currentWeight
        writable: popRoot.writable
        onDragStarted: popRoot.dragStarted()
        onValuePreviewed: (v) => popRoot.weightPreviewed(Math.round(v))
        onDragFinished: popRoot.dragFinished()
    }
}
