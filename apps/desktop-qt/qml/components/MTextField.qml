// MTextField.qml — Monolith Glass 通用单行文本输入框（聚焦描边、占位符、等宽/密文/清除按钮）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

Rectangle {
    id: fieldRoot

    property alias text: input.text
    readonly property bool inputFocused: input.activeFocus
    property alias inputItem: input
    property alias validator: input.validator
    property string placeholder: ""
    property bool monospace: false
    property bool centered: false
    property bool readOnly: false
    property bool secret: false
    property bool clearable: false
    property int maximumLength: 32767
    property int fontSize: Theme.fontSizeSm
    property int fieldHeight: Theme.controlHeight
    property int sidePadding: 8
    property string leadingIconName: ""
    property color bgColor: Theme.bgInput
    property color focusBgColor: Theme.bgInputFocus
    property color textColor: Theme.textPrimary
    property color borderColor: Theme.borderSubtle
    property color focusBorderColor: Theme.accent
    property bool showFocusRing: true
    property color focusIconColor: Theme.accentText
    property string accessibleLabel: ""

    signal edited(string currentText)
    signal accepted()
    signal editingFinished()
    signal escapePressed()
    signal cleared()

    function forceInputFocus(): void { input.forceActiveFocus() }
    function selectAll(): void { input.selectAll() }

    Layout.fillWidth: true
    Layout.minimumWidth: 0
    implicitHeight: fieldRoot.fieldHeight
    radius: Theme.radiusSm
    opacity: fieldRoot.enabled ? 1.0 : Theme.disabledOpacity
    color: input.activeFocus
        ? fieldRoot.focusBgColor
        : (fieldHover.hovered && !fieldRoot.readOnly && fieldRoot.enabled && fieldRoot.bgColor === Theme.bgInput ? Theme.bgInputHover : fieldRoot.bgColor)
    border.width: 1
    border.color: input.activeFocus
        ? fieldRoot.focusBorderColor
        : (fieldHover.hovered && !fieldRoot.readOnly && fieldRoot.enabled ? Theme.borderStrong : fieldRoot.borderColor)

    Behavior on opacity { NumberAnimation { duration: Theme.animMicro } }
    Behavior on color { ColorAnimation { duration: Theme.animMicro } }
    Behavior on border.color { ColorAnimation { duration: Theme.animMicro } }

    HoverHandler {
        id: fieldHover
        cursorShape: (!fieldRoot.enabled || fieldRoot.readOnly) ? Qt.ArrowCursor : Qt.IBeamCursor
    }

    // 聚焦态极细柔和外环（macOS / Linear 精度聚焦反馈）
    Rectangle {
        anchors { fill: parent; margins: -2 }
        z: -1
        radius: fieldRoot.radius + 2
        color: "transparent"
        border.width: Theme.focusRingWidth
        border.color: Theme.focusRingColor
        opacity: (fieldRoot.showFocusRing && input.activeFocus) ? 0.72 : 0.0
        Behavior on opacity { NumberAnimation { duration: Theme.animMicro; easing.type: Easing.OutCubic } }
    }

    RowLayout {
        anchors { fill: parent; leftMargin: fieldRoot.sidePadding; rightMargin: fieldRoot.clearable ? 6 : fieldRoot.sidePadding }
        spacing: 6

        MIcon {
            visible: fieldRoot.leadingIconName.length > 0
            Layout.alignment: Qt.AlignVCenter
            name: fieldRoot.leadingIconName
            size: 14
            color: input.activeFocus ? fieldRoot.focusIconColor : Theme.textMuted
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            TextInput {
                id: input
                anchors.fill: parent
                verticalAlignment: TextInput.AlignVCenter
                horizontalAlignment: fieldRoot.centered ? TextInput.AlignHCenter : TextInput.AlignLeft
                selectByMouse: true
                readOnly: fieldRoot.readOnly
                echoMode: fieldRoot.secret ? TextInput.Password : TextInput.Normal
                maximumLength: fieldRoot.maximumLength
                color: fieldRoot.textColor
                selectionColor: Theme.textSelectionBg
                selectedTextColor: Theme.textSelectionFg
                font.family: fieldRoot.monospace ? Theme.fontMono : Theme.fontSans
                font.pixelSize: fieldRoot.fontSize
                font.weight: Theme.weightRegular
                font.hintingPreference: Font.PreferNoHinting
                clip: true

                Accessible.role: Accessible.EditableText
                Accessible.name: fieldRoot.accessibleLabel.length > 0 ? fieldRoot.accessibleLabel : fieldRoot.placeholder

                onTextEdited: fieldRoot.edited(text)
                onAccepted: fieldRoot.accepted()
                onEditingFinished: fieldRoot.editingFinished()
                Keys.onEscapePressed: fieldRoot.escapePressed()
            }

            MText {
                visible: input.text.length === 0 && fieldRoot.placeholder.length > 0
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                text: fieldRoot.placeholder
                color: Theme.textMuted
                fontSize: fieldRoot.fontSize
                horizontalAlignment: fieldRoot.centered ? Qt.AlignHCenter : Qt.AlignLeft
                elideRight: true
            }
        }

        Rectangle {
            visible: fieldRoot.clearable && input.text.length > 0 && !fieldRoot.readOnly
            Layout.alignment: Qt.AlignVCenter
            implicitWidth: 16
            implicitHeight: 16
            radius: Math.round(height * 0.5)
            color: clearMouse.containsMouse ? Theme.bgHover : "transparent"

            MIcon { anchors.centerIn: parent; name: "close"; size: 10; color: clearMouse.containsMouse ? Theme.textPrimary : Theme.textSecondary }
            MouseArea {
                id: clearMouse
                anchors.fill: parent
                anchors.margins: -4
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    input.text = ""
                    fieldRoot.edited("")
                    fieldRoot.cleared()
                    input.forceActiveFocus()
                }
            }
            MTooltip { visible: clearMouse.containsMouse; /*: 输入框右侧清除按钮的悬停提示，指清空已输入的文字 */ text: qsTr("清空") }
        }
    }
}
