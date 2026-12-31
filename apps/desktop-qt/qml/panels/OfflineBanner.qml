pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Dialogs
import QtQuick.Layouts
import MiaoPic

Rectangle {
    id: bannerRoot

    property string pendingRelocateRootId: ""

    visible: LibraryController.offlineRootCount > 0
    implicitHeight: visible ? (bannerCol.implicitHeight + 16) : 0
    radius: Theme.radiusCard
    color: Theme.glassPopover
    border.width: 1
    border.color: Theme.statusBusyRing

    FolderDialog {
        id: relocateDialog
        title: qsTr("选择新的素材库根目录")
        onAccepted: {
            if (bannerRoot.pendingRelocateRootId.length > 0) {
                LibraryController.relocateRoot(
                    bannerRoot.pendingRelocateRootId,
                    LibraryController.urlToLocalPath(relocateDialog.selectedFolder)
                )
                bannerRoot.pendingRelocateRootId = ""
            }
        }
    }

    ColumnLayout {
        id: bannerCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        spacing: 6

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Rectangle {
                implicitWidth: 8
                implicitHeight: 8
                radius: 4
                color: Theme.statusBusy
            }

            MText {
                Layout.fillWidth: true
                text: qsTr("%n 个存储目录离线（数据已保留）", "", LibraryController.offlineRootCount)
                color: Theme.textEmphasis
                fontSize: Theme.fontSizeMd
                fontWeight: Theme.weightEmphasis
                elideRight: true
            }

            MButton {
                text: qsTr("重新检测")
                compact: true
                variant: "default"
                onClicked: LibraryController.refreshOffline(true)
            }
        }

        Repeater {
            model: LibraryController.offlineRoots
            delegate: RowLayout {
                id: rootRow
                required property var modelData
                Layout.fillWidth: true
                spacing: 8

                MText {
                    Layout.fillWidth: true
                    text: rootRow.modelData.name + "  ·  " + rootRow.modelData.rootPath
                    color: Theme.textSecondary
                    fontFamily: Theme.fontMono
                    fontSize: Theme.fontSizeXs
                    elideRight: true
                }

                MButton {
                    text: qsTr("重新定位…")
                    compact: true
                    pill: true
                    variant: "primary"
                    enabled: !LibraryController.readOnly
                    onClicked: {
                        bannerRoot.pendingRelocateRootId = rootRow.modelData.id
                        relocateDialog.open()
                    }
                }
            }
        }
    }
}
