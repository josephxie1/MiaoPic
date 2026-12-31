// SmartFolderPanel.qml — Atelier 可折叠智能文件夹侧栏区块（零冗余空态提示）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

ColumnLayout {
    id: sfPanel

    property bool collapsed: false
    signal toggleCollapsed()
    signal requestCreateSmartFolder(string initialQuery)

    property string editingSmartId: ""

    function cancelInlineRename(): void { sfPanel.editingSmartId = "" }

    Layout.fillWidth: true
    spacing: 2

    RowLayout {
        Layout.fillWidth: true; Layout.leftMargin: 6; Layout.rightMargin: 4; Layout.preferredHeight: 24
        spacing: 4

        Item {
            Layout.fillWidth: true; Layout.fillHeight: true
            RowLayout {
                anchors.fill: parent; spacing: 5
                MIcon {
                    Layout.alignment: Qt.AlignVCenter
                    name: "chevron-down"; size: 11; color: Theme.textMuted
                    rotation: sfPanel.collapsed ? -90 : 0
                    Behavior on rotation { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                }
                MText {
                    Layout.fillWidth: true; Layout.minimumWidth: 0; Layout.alignment: Qt.AlignVCenter
                    text: qsTr("智能文件夹")
                    color: sfHeaderMouse.containsMouse ? Theme.textSecondary : Theme.textMuted
                    fontSize: Theme.fontSizeXs; fontWeight: Theme.weightEmphasis; elideRight: true
                }
                MText {
                    visible: LibraryController.smartFolders.length > 0
                    Layout.alignment: Qt.AlignVCenter
                    text: String(LibraryController.smartFolders.length)
                    color: Theme.textMuted; fontSize: Theme.fontSizeXs; fontFamily: Theme.fontMono; tabularNums: true
                }
            }
            MouseArea {
                id: sfHeaderMouse
                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: sfPanel.toggleCollapsed()
            }
        }

        MIconButton {
            id: createSmartFolderBtn
            objectName: "createSmartFolderPlusBtn"
            visible: !LibraryController.readOnly; enabled: LibraryController.libraryOpen
            Layout.preferredWidth: 22; Layout.preferredHeight: 22; Layout.alignment: Qt.AlignVCenter
            iconName: "plus"; iconSize: 13; tooltipText: qsTr("新建智能文件夹"); buttonSize: 22; circular: true
            onClicked: sfPanel.requestCreateSmartFolder(LibraryController.activeSearchQuery)
        }
    }

    Repeater {
        model: sfPanel.collapsed ? [] : LibraryController.smartFolders
        delegate: Rectangle {
            id: sfRow
            required property var modelData
            readonly property string sfId: String(sfRow.modelData.id)
            readonly property string sfName: String(sfRow.modelData.name)
            readonly property int sfCount: Number(sfRow.modelData.assetCount || 0)
            readonly property bool active: AppShellController.activePage === "gallery"
                && LibraryController.activeSection === "smart" && LibraryController.activeSmartFolderId === sfRow.sfId
            readonly property bool isInlineRenaming: sfPanel.editingSmartId.length > 0 && sfPanel.editingSmartId === sfRow.sfId

            Layout.fillWidth: true; implicitHeight: 30; radius: Theme.radiusSm
            color: sfRow.active ? Theme.bgActive : ((sfHover.hovered && !sfRow.isInlineRenaming) ? Theme.bgHover : "transparent")
            Behavior on color { ColorAnimation { duration: Theme.animMicro } }

            HoverHandler { id: sfHover }

            MouseArea {
                visible: !sfRow.isInlineRenaming; anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                onClicked: { sfPanel.editingSmartId = ""; AppShellController.activePage = "gallery"; LibraryController.selectSmartFolder(sfRow.sfId) }
            }

            RowLayout {
                anchors { fill: parent; leftMargin: 10; rightMargin: 8 }
                spacing: 8

                MIcon { Layout.alignment: Qt.AlignVCenter; Layout.preferredWidth: 15; Layout.preferredHeight: 15; name: "smart"; size: 15; color: sfRow.active ? Theme.accentText : Theme.textSecondary }
                MText {
                    visible: !sfRow.isInlineRenaming; Layout.fillWidth: true; Layout.alignment: Qt.AlignVCenter
                    text: sfRow.sfName; color: sfRow.active ? Theme.accentText : Theme.textBody
                    fontSize: Theme.fontSizeSm; fontWeight: sfRow.active ? Theme.weightEmphasis : Theme.weightRegular; elideRight: true
                }

                MInlineRenameBox {
                    visible: sfRow.isInlineRenaming
                    Layout.fillWidth: true; Layout.alignment: Qt.AlignVCenter
                    activeEditing: sfRow.isInlineRenaming
                    initialText: sfRow.sfName
                    onCommitted: (nextName) => {
                        const targetId = sfRow.sfId, orig = sfRow.sfName
                        sfPanel.editingSmartId = ""
                        if (nextName.length > 0 && nextName !== orig) SearchController.renameSmartFolder(targetId, nextName)
                    }
                    onCancelled: sfPanel.editingSmartId = ""
                }

                RowLayout {
                    visible: sfHover.hovered && !sfRow.isInlineRenaming && !LibraryController.readOnly
                    Layout.alignment: Qt.AlignVCenter; spacing: 2
                    MIconButton { iconName: "edit"; iconSize: 11; tooltipText: qsTr("重命名"); buttonSize: 22; circular: true; onClicked: sfPanel.editingSmartId = sfRow.sfId }
                    MIconButton { iconName: "close"; iconSize: 11; danger: true; tooltipText: qsTr("删除"); buttonSize: 22; circular: true; onClicked: SearchController.deleteSmartFolder(sfRow.sfId) }
                }

                MText {
                    visible: !sfRow.isInlineRenaming && (!sfHover.hovered || LibraryController.readOnly)
                    Layout.alignment: Qt.AlignVCenter; text: String(sfRow.sfCount); color: Theme.textMuted; fontSize: Theme.fontSizeXs; fontFamily: Theme.fontMono; tabularNums: true
                }
            }
        }
    }
}
