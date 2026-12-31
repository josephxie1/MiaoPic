pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import MiaoPic

// 文件夹右键「移动到文件夹」二级菜单：顶部实时搜索框 + 最近使用的最多 10 个可选目标文件夹
MContextMenu {
    id: subMenu

    property string sourceFolderId: ""
    property string visibleObjectName: ""

    objectName: subMenu.menuVisible ? subMenu.visibleObjectName : "hiddenSubMenu"
    title: qsTr("移动到文件夹")
    leadingIconName: "folder"
    implicitWidth: 248

    Item {
        id: pickerRoot
        objectName: subMenu.visibleObjectName.length > 0 ? (subMenu.visibleObjectName + "Picker") : ""
        property string searchQuery: ""

        readonly property bool searching: pickerRoot.searchQuery.trim().length > 0
        readonly property var folders: {
            if (!subMenu.visible) return []
            // 显式读取 recentFolders 与 totalFolderCount，确保菜单打开期间树/最近列表变更时实时刷新
            if (LibraryController.totalFolderCount < 0 || LibraryController.recentFolders.length < 0) return []
            return LibraryController.moveTargetFolders(
                subMenu.sourceFolderId,
                pickerRoot.searchQuery,
                pickerRoot.searching ? 30 : 10
            )
        }
        readonly property int rowCount: pickerRoot.folders ? pickerRoot.folders.length : 0
        readonly property int listHeight: pickerRoot.rowCount === 0 ? 34 : Math.min(320, pickerRoot.rowCount * 32)

        function commitFolder(fid: string): void {
            if (!fid || fid.length === 0 || subMenu.sourceFolderId.length === 0) return
            const srcId = subMenu.sourceFolderId
            subMenu.dismiss()
            OrganizeController.moveFolder(srcId, fid)
        }

        implicitWidth: 238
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
                    objectName: subMenu.visibleObjectName.length > 0 ? (subMenu.visibleObjectName + "SearchInput") : ""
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
                    text: pickerRoot.searching ? qsTr("搜索结果 (%1)").arg(String(pickerRoot.rowCount)) : qsTr("最近使用")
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
                    text: pickerRoot.searching ? qsTr("未找到匹配的文件夹") : qsTr("暂无最近使用，可上方搜索")
                    color: Theme.textMuted
                    fontSize: Theme.fontSizeXs
                    elideRight: true
                }

                ListView {
                    id: folderListView
                    objectName: subMenu.visibleObjectName.length > 0 ? (subMenu.visibleObjectName + "ListView") : ""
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
                        readonly property string parentHint: (fRow.modelData && fRow.modelData.parentName) ? String(fRow.modelData.parentName) : ""

                        width: Math.max(0, folderListView.width - (pickerVBar.visible ? 8 : 0))
                        height: 32
                        radius: Theme.radiusXs
                        color: rowMouse.containsMouse ? Theme.bgHover : "transparent"

                        RowLayout {
                            anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                            spacing: 8

                            Rectangle {
                                Layout.alignment: Qt.AlignVCenter
                                implicitWidth: 6; implicitHeight: 6; radius: 3
                                color: fRow.dotColor.length > 0 ? fRow.dotColor : Theme.textMuted
                            }

                            MText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                Layout.alignment: Qt.AlignVCenter
                                text: String(fRow.modelData.name || "")
                                color: Theme.textBody
                                fontSize: Theme.fontSizeMd
                                fontWeight: Theme.weightRegular
                                elideRight: true
                            }

                            MText {
                                visible: fRow.parentHint.length > 0
                                Layout.maximumWidth: 74
                                Layout.alignment: Qt.AlignVCenter
                                text: fRow.parentHint
                                color: Theme.textMuted
                                fontSize: Theme.fontSize2xs
                                elideRight: true
                            }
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
