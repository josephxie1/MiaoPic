// MConfirmModal.qml — 标准二次确认弹窗（基于 MModal + MWarningCard + 取消/次要/主确认按钮）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

MModal {
    id: confirmRoot

    property string summaryText: ""
    property string warningTitle: ""
    property color warningTitleColor: Theme.textEmphasis
    property var bullets: []
    property color cardColor: Theme.dangerSoft
    property color cardBorderColor: Theme.dangerRing
    property string cancelText: qsTr("取消")
    property string secondaryText: ""
    property string secondaryVariant: "default"
    property string confirmText: qsTr("确认")
    property string confirmVariant: "danger"
    property bool confirmEnabled: true
    property string footnoteText: ""
    property bool compactButtons: false
    property bool cancelOnLeft: false

    default property alias extraBody: extraSlot.data

    signal primaryClicked()
    signal secondaryClicked()

    dialogWidth: 460

    Keys.onReturnPressed: (ev) => {
        if (confirmRoot.open && confirmRoot.confirmEnabled && confirmRoot.confirmVariant !== "danger") {
            confirmRoot.primaryClicked()
            ev.accepted = true
        }
    }
    Keys.onEnterPressed: (ev) => {
        if (confirmRoot.open && confirmRoot.confirmEnabled && confirmRoot.confirmVariant !== "danger") {
            confirmRoot.primaryClicked()
            ev.accepted = true
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 10

        MText {
            visible: confirmRoot.summaryText.length > 0
            Layout.fillWidth: true
            text: confirmRoot.summaryText
            color: Theme.textPrimary
            fontSize: Theme.fontSizeSm
            wrap: true
            maxLines: 0
        }

        ColumnLayout {
            id: extraSlot
            visible: children.length > 0
            Layout.fillWidth: true
            spacing: 8
        }

        MWarningCard {
            visible: confirmRoot.warningTitle.length > 0 || (confirmRoot.bullets && confirmRoot.bullets.length > 0)
            heading: confirmRoot.warningTitle
            headingColor: confirmRoot.warningTitleColor
            bullets: confirmRoot.bullets
            cardColor: confirmRoot.cardColor
            cardBorderColor: confirmRoot.cardBorderColor
        }

        MText {
            visible: confirmRoot.footnoteText.length > 0
            Layout.fillWidth: true
            text: confirmRoot.footnoteText
            color: Theme.textMuted
            fontSize: Theme.fontSizeXs
            wrap: true
            maxLines: 0
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 2
            spacing: 8

            MButton {
                objectName: confirmRoot.cancelOnLeft ? "confirmModalCancelBtn" : ""
                visible: confirmRoot.cancelOnLeft
                text: confirmRoot.cancelText
                compact: confirmRoot.compactButtons
                variant: "ghost"
                onClicked: confirmRoot.closed()
            }

            Item { Layout.fillWidth: true }

            MButton {
                objectName: !confirmRoot.cancelOnLeft ? "confirmModalCancelBtn" : ""
                visible: !confirmRoot.cancelOnLeft
                text: confirmRoot.cancelText
                compact: confirmRoot.compactButtons
                variant: "ghost"
                onClicked: confirmRoot.closed()
            }

            MButton {
                objectName: "confirmModalSecondaryBtn"
                visible: confirmRoot.secondaryText.length > 0
                text: confirmRoot.secondaryText
                compact: confirmRoot.compactButtons
                variant: confirmRoot.secondaryVariant
                onClicked: confirmRoot.secondaryClicked()
            }

            MButton {
                objectName: "confirmModalPrimaryBtn"
                text: confirmRoot.confirmText
                compact: confirmRoot.compactButtons
                variant: confirmRoot.confirmVariant
                enabled: confirmRoot.confirmEnabled
                onClicked: confirmRoot.primaryClicked()
            }
        }
    }
}
