pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import MiaoPic

MContextMenu {
    id: folderMenu

    property var targetAssetIds: []
    property bool inFolderView: false

    //: 素材右键菜单里的子菜单标题，展开后是「添加到文件夹 / 移动到文件夹」
    title: qsTr("分组")
    leadingIconName: "folder"
    autoFitWidth: true
    implicitWidth: 184

    // 三级文件夹选择器：顶部实时搜索框 + 默认仅展示最近查看过的最多 10 个文件夹
    component FolderAssignSubMenu: MContextMenu {
        id: subMenu
        property string assignMode: "add"
        implicitWidth: 240

        Item {
            id: pickerRoot
            property string searchQuery: ""

            readonly property bool searching: pickerRoot.searchQuery.trim().length > 0
            readonly property var folders: {
                if (!subMenu.visible) return []
                return pickerRoot.searching
                    ? LibraryController.searchFolders(pickerRoot.searchQuery, 30)
                    : LibraryController.recentFolders
            }
            readonly property int rowCount: pickerRoot.folders ? pickerRoot.folders.length : 0
            readonly property int listHeight: pickerRoot.rowCount === 0 ? 34 : Math.min(320, pickerRoot.rowCount * 32)

            function commitFolder(fid: string): void {
                if (!fid || fid.length === 0) return
                OrganizeController.assignFolders(folderMenu.targetAssetIds, [fid], subMenu.assignMode)
                LibraryController.recordRecentFolder(fid)
                subMenu.dismiss()
            }

            implicitWidth: 232
            implicitHeight: 36 + 22 + pickerRoot.listHeight
            width: implicitWidth
            height: implicitHeight

            Connections {
                target: subMenu
                function onVisibleChanged(): void {
                    pickerRoot.searchQuery = ""
                    searchInput.text = ""
                    if (subMenu.visible) {
                        folderListView.positionViewAtBeginning()
                        Qt.callLater(() => { if (subMenu.visible) searchInput.forceInputFocus() })
                    } else {
                        searchInput.inputItem.focus = false
                    }
                }
            }

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 36

                    MTextField {
                        id: searchInput
                        anchors { fill: parent; leftMargin: 4; rightMargin: 4; topMargin: 3; bottomMargin: 3 }
                        radius: Theme.radiusXs
                        fieldHeight: 30
                        bgColor: Theme.bgInput
                        focusBgColor: Theme.bgInputFocus
                        leadingIconName: "search"
                        clearable: true
                        placeholder: qsTr("搜索文件夹...")
                        onEdited: (t) => pickerRoot.searchQuery = t
                        onAccepted: {
                            if (pickerRoot.rowCount > 0 && pickerRoot.folders[0]) {
                                pickerRoot.commitFolder(String(pickerRoot.folders[0].id || ""))
                            }
                        }
                        onEscapePressed: {
                            if (pickerRoot.searchQuery.length > 0) {
                                pickerRoot.searchQuery = ""
                                searchInput.text = ""
                            } else {
                                subMenu.close()
                            }
                        }
                    }
                }

                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 22

                    MText {
                        anchors { left: parent.left; leftMargin: 10; right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        text: pickerRoot.searching ? qsTr("搜索结果 (%1)").arg(String(pickerRoot.rowCount)) : qsTr("最近查看")
                        color: Theme.textMuted
                        fontSize: Theme.fontSizeXs
                        elideRight: true
                    }
                }

                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: pickerRoot.listHeight

                    MText {
                        visible: pickerRoot.rowCount === 0
                        anchors { left: parent.left; leftMargin: 10; right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        text: pickerRoot.searching ? qsTr("未找到匹配的文件夹") : qsTr("暂无最近查看，可上方搜索")
                        color: Theme.textMuted
                        fontSize: Theme.fontSizeXs
                        elideRight: true
                    }

                    ListView {
                        id: folderListView
                        visible: pickerRoot.rowCount > 0
                        anchors.fill: parent
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: pickerRoot.folders
                        ScrollBar.vertical: MScrollBar { id: pickerVBar }

                        delegate: Rectangle {
                            id: fRow
                            required property var modelData
                            readonly property string dotColor: (fRow.modelData && fRow.modelData.color) ? String(fRow.modelData.color) : ""

                            width: Math.max(0, folderListView.width - (pickerVBar.visible ? 8 : 0))
                            height: 32
                            radius: Theme.radiusXs
                            color: rowMouse.containsMouse ? Theme.bgHover : "transparent"

                            Rectangle {
                                id: fDot
                                anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                                width: 6; height: 6; radius: 3
                                color: fRow.dotColor.length > 0 ? fRow.dotColor : Theme.textMuted
                            }

                            MText {
                                anchors { left: fDot.right; leftMargin: 8; right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                text: String(fRow.modelData.name || "")
                                color: Theme.textBody
                                fontSize: Theme.fontSizeMd
                                fontWeight: Theme.weightRegular
                                elideRight: true
                            }

                            MouseArea {
                                id: rowMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: pickerRoot.commitFolder(String(fRow.modelData.id || ""))
                            }
                        }
                    }
                }
            }
        }
    }

    FolderAssignSubMenu { title: qsTr("添加到文件夹"); leadingIconName: "folder-plus"; assignMode: "add" }
    FolderAssignSubMenu { title: qsTr("移动到文件夹"); assignMode: "replace" }

    MContextSeparator { visible: folderMenu.inFolderView }
    MContextMenuItem {
        visible: folderMenu.inFolderView
        leadingIconName: "folder-minus"
        text: qsTr("从当前文件夹移除")
        onTriggered: OrganizeController.assignFolders(folderMenu.targetAssetIds, [LibraryController.activeFolderId], "remove")
    }
}
