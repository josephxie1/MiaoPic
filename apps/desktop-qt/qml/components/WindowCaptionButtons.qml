// WindowCaptionButtons.qml — Windows 11 无边框窗口建筑感窗控三键
pragma ComponentBehavior: Bound

import QtQuick
import MiaoPic

Row {
    id: capRow

    property int buttonWidth: 36
    property int buttonHeight: 32
    property int iconSize: 13
    property int buttonRadius: Theme.radiusSm
    property bool maximized: false
    property bool maxHovered: false

    readonly property Item minButton: minBtn
    readonly property Item maxButton: maxBtn
    readonly property Item closeButton: closeBtn

    signal minimizeRequested()
    signal toggleMaximizeRequested()
    signal closeRequested()

    spacing: 2

    component WinCaptionBtn: Rectangle {
        id: capBtn
        property string iconName: ""
        property string accessibleName: ""
        property bool danger: false
        property bool externalHover: false
        signal triggered()

        readonly property bool isHot: capBtn.externalHover || capMouse.containsMouse

        width: capRow.buttonWidth
        height: capRow.buttonHeight
        radius: capRow.buttonRadius
        antialiasing: true
        opacity: (capBtn.danger && capMouse.pressed) ? 0.86 : 1.0
        color: capBtn.isHot
            ? (capBtn.danger ? Theme.closeHover : (capMouse.pressed ? Theme.bgPressed : Theme.bgHover))
            : "transparent"
        Behavior on color { ColorAnimation { duration: Theme.animMicro } }

        Accessible.role: Accessible.Button
        Accessible.name: capBtn.accessibleName

        MIcon {
            anchors.centerIn: parent
            name: capBtn.iconName
            size: capRow.iconSize
            color: capBtn.isHot ? (capBtn.danger ? Theme.textOnDanger : Theme.textPrimary) : Theme.textSecondary
            forceMonochrome: capBtn.isHot && capBtn.danger
        }
        MouseArea {
            id: capMouse
            anchors.fill: parent
            hoverEnabled: true
            onClicked: capBtn.triggered()
        }
    }

    WinCaptionBtn {
        id: minBtn
        iconName: "win-min"
        accessibleName: qsTr("最小化窗口")
        onTriggered: capRow.minimizeRequested()
    }
    WinCaptionBtn {
        id: maxBtn
        iconName: capRow.maximized ? "win-restore" : "win-max"
        accessibleName: capRow.maximized ? qsTr("还原窗口") : qsTr("最大化窗口")
        externalHover: capRow.maxHovered
        onTriggered: capRow.toggleMaximizeRequested()
    }
    WinCaptionBtn {
        id: closeBtn
        iconName: "close"
        accessibleName: qsTr("关闭窗口")
        danger: true
        onTriggered: capRow.closeRequested()
    }
}
