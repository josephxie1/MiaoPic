// LibrarySwitcher.qml — Atelier 极简一体化顶栏素材库切换器（无多余外框，融入侧栏 52px 头栏）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

Rectangle {
    id: switcherRoot

    signal openLibraryManager()

    Layout.fillWidth: true
    implicitHeight: 34
    radius: Theme.radiusSm
    color: cardMouse.pressed ? Theme.bgPressed : (cardMouse.containsMouse ? Theme.bgHover : "transparent")
    scale: cardMouse.pressed ? 0.985 : 1.0

    Behavior on color { ColorAnimation { duration: Theme.animMicro } }
    Behavior on scale { NumberAnimation { duration: Theme.animInstant; easing.type: Easing.OutCubic } }

    RowLayout {
        anchors { fill: parent; leftMargin: 6; rightMargin: 4 }
        spacing: 7

        MText {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            // libraryName 在没打开库时是一个固定的中文占位值，C++ 里有逻辑拿它做比较，所以不在那边翻译，在这里显示译文
            text: LibraryController.libraryOpen ? LibraryController.libraryName : qsTr("未打开素材库")
            color: Theme.textPrimary
            fontSize: Theme.fontSizeMd
            fontWeight: Theme.weightEmphasis
            elideRight: true
        }

        // 状态微点（仅离线或只读时醒目提示，悬停显示原因）
        Rectangle {
            id: statusDot
            visible: !LibraryController.libraryOpen || LibraryController.offlineRootCount > 0 || LibraryController.readOnly
            Layout.alignment: Qt.AlignVCenter
            implicitWidth: 6; implicitHeight: 6; radius: 3
            color: !LibraryController.libraryOpen ? Theme.textMuted
                : (LibraryController.offlineRootCount > 0 ? Theme.statusBusy : Theme.accent)
            HoverHandler { id: dotHover }
            MTooltip {
                visible: dotHover.hovered
                text: !LibraryController.libraryOpen ? qsTr("尚未打开素材库")
                    : (LibraryController.offlineRootCount > 0 ? qsTr("有 %n 个离线存储卷", "", LibraryController.offlineRootCount) : qsTr("当前为只读模式"))
            }
        }

        Rectangle {
            id: switchBtn
            objectName: "openLibraryManagerBtn"
            Layout.alignment: Qt.AlignVCenter
            implicitWidth: 26; implicitHeight: 26; radius: Theme.radiusXs
            color: switchMouse.pressed ? Theme.accentRing : (switchMouse.containsMouse ? Theme.accentSoft : "transparent")
            scale: switchMouse.pressed ? 0.92 : 1.0
            Behavior on color { ColorAnimation { duration: Theme.animMicro } }
            Behavior on scale { NumberAnimation { duration: Theme.animInstant; easing.type: Easing.OutCubic } }

            MIcon {
                anchors.centerIn: parent
                name: "swap"; size: 15
                color: switchMouse.containsMouse ? Theme.accentText : Theme.textSecondary
            }

            MouseArea {
                id: switchMouse
                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: switcherRoot.openLibraryManager()
            }

            MTooltip { visible: switchMouse.containsMouse; text: qsTr("切换或管理素材库") }
        }
    }

    MouseArea {
        id: cardMouse
        anchors { fill: parent; rightMargin: 30 }
        hoverEnabled: true; cursorShape: Qt.PointingHandCursor
        onClicked: switcherRoot.openLibraryManager()
    }
}
