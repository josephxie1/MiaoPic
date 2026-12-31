// MToggleSwitch.qml — Atelier 精密药丸开关（支持键盘焦点、无障碍语义与无弹跳顺滑过渡）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

Item {
    id: switchRoot

    property bool checked: false
    property bool compact: false
    property string label: ""
    // "right" | "left"
    property string labelPosition: "right"

    signal toggled(bool nextChecked)

    readonly property int trackWidth: switchRoot.compact ? 32 : 38
    readonly property int trackHeight: switchRoot.compact ? 18 : 22
    readonly property int knobSize: switchRoot.compact ? 12 : 16
    readonly property int knobInset: 3

    implicitWidth: row.implicitWidth
    implicitHeight: Math.max(switchRoot.trackHeight, row.implicitHeight)
    opacity: switchRoot.enabled ? 1.0 : Theme.disabledOpacity
    activeFocusOnTab: switchRoot.enabled

    Accessible.role: Accessible.CheckBox
    //: 没有文字标签的开关控件给读屏器用的名称（名词，指「开关」这种控件）
    Accessible.name: switchRoot.label.length > 0 ? switchRoot.label : qsTr("开关")
    Accessible.checked: switchRoot.checked

    Keys.onSpacePressed: (ev) => {
        if (!switchRoot.enabled) return
        switchRoot.toggled(!switchRoot.checked)
        ev.accepted = true
    }
    Keys.onReturnPressed: (ev) => {
        if (!switchRoot.enabled) return
        switchRoot.toggled(!switchRoot.checked)
        ev.accepted = true
    }

    RowLayout {
        id: row
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.spacingSm

        MText {
            visible: switchRoot.label.length > 0 && switchRoot.labelPosition === "left"
            Layout.alignment: Qt.AlignVCenter
            text: switchRoot.label
            color: switchRoot.checked ? Theme.textPrimary : Theme.textSecondary
            fontSize: switchRoot.compact ? Theme.fontSizeXs : Theme.fontSizeSm
            fontWeight: Theme.weightRegular
            Behavior on color { ColorAnimation { duration: Theme.animMicro } }
        }

        Rectangle {
            id: track
            Layout.alignment: Qt.AlignVCenter
            Layout.preferredWidth: switchRoot.trackWidth
            Layout.preferredHeight: switchRoot.trackHeight
            implicitWidth: switchRoot.trackWidth
            implicitHeight: switchRoot.trackHeight
            radius: Math.round(height * 0.5)
            antialiasing: true
            color: {
                if (switchRoot.checked) {
                    return switchMouse.containsMouse && switchRoot.enabled ? Theme.accentHover : Theme.accent
                }
                return switchMouse.containsMouse && switchRoot.enabled ? Theme.switchTrackOffHover : Theme.switchTrackOff
            }

            Behavior on color { ColorAnimation { duration: Theme.animFast } }

            Rectangle {
                anchors { fill: parent; margins: -2 }
                z: -1
                radius: Math.round(height * 0.5)
                color: "transparent"
                border.width: Theme.focusRingWidth
                border.color: Theme.focusRingColor
                opacity: switchRoot.activeFocus ? 0.85 : 0.0
                Behavior on opacity { NumberAnimation { duration: Theme.animMicro; easing.type: Easing.OutCubic } }
            }

            Rectangle {
                id: knob
                readonly property real stretchedW: (switchMouse.pressed && switchRoot.enabled)
                    ? (switchRoot.knobSize + 3) : switchRoot.knobSize
                width: stretchedW
                height: switchRoot.knobSize
                radius: switchRoot.knobSize * 0.5
                y: switchRoot.knobInset
                x: switchRoot.checked
                    ? (track.width - width - switchRoot.knobInset)
                    : switchRoot.knobInset
                color: switchRoot.checked ? Theme.textOnAccent : Theme.switchKnob
                antialiasing: true

                Behavior on width { NumberAnimation { duration: Theme.animInstant; easing.type: Easing.OutCubic } }
                Behavior on x { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutQuart } }
            }
        }

        MText {
            visible: switchRoot.label.length > 0 && switchRoot.labelPosition !== "left"
            Layout.alignment: Qt.AlignVCenter
            text: switchRoot.label
            color: switchRoot.checked ? Theme.textPrimary : Theme.textSecondary
            fontSize: switchRoot.compact ? Theme.fontSizeXs : Theme.fontSizeSm
            fontWeight: Theme.weightRegular
            Behavior on color { ColorAnimation { duration: Theme.animMicro } }
        }
    }

    MouseArea {
        id: switchMouse
        anchors.fill: parent
        enabled: switchRoot.enabled
        hoverEnabled: true
        cursorShape: switchRoot.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: (mouse) => {
            mouse.accepted = true
            switchRoot.toggled(!switchRoot.checked)
        }
    }
}
