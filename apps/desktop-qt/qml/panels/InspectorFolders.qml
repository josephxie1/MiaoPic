pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

ColumnLayout {
    id: foldersRoot

    property string assetId: ""
    property var folders: []
    property bool readOnly: false
    property Item inspectorItem: null

    function currentFolderIds(): var {
        const out = []
        if (foldersRoot.folders && foldersRoot.folders.length > 0) {
            for (let i = 0; i < foldersRoot.folders.length; ++i) {
                const item = foldersRoot.folders[i]
                if (item && item.id) out.push(String(item.id))
            }
        }
        return out
    }

    function togglePicker(): void {
        if (foldersRoot.readOnly || foldersRoot.assetId.length === 0) return
        if (folderPicker.visible) {
            folderPicker.close()
            return
        }
        if (Date.now() - folderPicker.lastClosedMs < 200) return
        folderPicker.openNear(addFolderBtn, foldersRoot.inspectorItem, foldersRoot.currentFolderIds())
    }

    function applyFolderSelection(selectedIds: var, addedIds: var, removedIds: var): void {
        if (foldersRoot.readOnly || foldersRoot.assetId.length === 0) return
        const hasAdd = addedIds && addedIds.length > 0
        const hasRemove = removedIds && removedIds.length > 0
        if (!hasAdd && !hasRemove) return

        const assets = [foldersRoot.assetId]
        if (hasAdd && !hasRemove) {
            OrganizeController.assignFolders(assets, addedIds, "add")
            if (addedIds.length === 1) LibraryController.recordRecentFolder(String(addedIds[0]))
        } else if (hasRemove && !hasAdd) {
            OrganizeController.assignFolders(assets, removedIds, "remove")
        } else if (LibraryController.libraryMode === "indexed") {
            OrganizeController.assignFolders(assets, addedIds, "add")
            OrganizeController.assignFolders(assets, removedIds, "remove")
        } else {
            OrganizeController.assignFolders(assets, selectedIds, "replace")
        }
    }

    onAssetIdChanged: folderPicker.close()
    onVisibleChanged: if (!visible) folderPicker.close()
    onReadOnlyChanged: if (readOnly) folderPicker.close()

    Connections {
        target: AppShellController
        function onInspectorOpenChanged(): void {
            if (!AppShellController.inspectorOpen) folderPicker.close()
        }
    }

    Layout.fillWidth: true
    Layout.minimumWidth: 0
    spacing: 6

    RowLayout {
        Layout.fillWidth: true
        Layout.minimumWidth: 0

        MText {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            //: 详情面板里的小节标题：这张素材所属的文件夹
            text: qsTr("文件夹")
            color: Theme.textSecondary
            fontSize: Theme.fontSizeXs
            fontWeight: Theme.weightEmphasis
            elideRight: true
        }

        MIconButton {
            id: addFolderBtn
            objectName: "inspectorAddFolderBtn"
            visible: !foldersRoot.readOnly && foldersRoot.assetId.length > 0
            Layout.preferredWidth: 22
            Layout.preferredHeight: 22
            Layout.minimumWidth: 22
            Layout.minimumHeight: 22
            Layout.alignment: Qt.AlignVCenter
            iconName: "plus"
            iconSize: 12
            buttonSize: 22
            circular: true
            active: folderPicker.visible
            tooltipText: qsTr("分配文件夹")
            onClicked: foldersRoot.togglePicker()
        }
    }

    Flow {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        spacing: 5
        visible: foldersRoot.folders && foldersRoot.folders.length > 0

        Repeater {
            model: foldersRoot.folders
            delegate: Rectangle {
                id: fChip
                required property var modelData
                width: Math.min(fChipRow.implicitWidth + 16, Math.max(48, foldersRoot.width))
                height: 24
                radius: 12
                color: fChipHover.hovered ? Theme.bgHover : Theme.bgChip
                clip: true
                Behavior on color { ColorAnimation { duration: Theme.animMicro } }

                HoverHandler { id: fChipHover }

                RowLayout {
                    id: fChipRow
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    spacing: 4

                    MText {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: fChip.modelData.name
                        color: Theme.textBody
                        fontSize: Theme.fontSizeXs
                        elideRight: true
                    }

                    MText {
                        visible: !foldersRoot.readOnly
                        text: "×"
                        color: fRmMouse.containsMouse ? Theme.statusError : Theme.textMuted
                        fontSize: Theme.fontSizeXs

                        MouseArea {
                            id: fRmMouse
                            anchors.fill: parent
                            anchors.margins: -3
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: OrganizeController.assignFolders(
                                [foldersRoot.assetId], [fChip.modelData.id], "remove"
                            )
                        }
                    }
                }
            }
        }
    }

    // 未归属时提供直接可点击的添加胶囊，省去无效静态提示词
    MButton {
        visible: (!foldersRoot.folders || foldersRoot.folders.length === 0) && !foldersRoot.readOnly && foldersRoot.assetId.length > 0
        //: 详情面板「文件夹」小节：素材还没放进任何文件夹时显示的按钮，点击后选择要加入的文件夹
        text: qsTr("+ 添加")
        compact: true
        pill: true
        variant: "ghost"
        onClicked: foldersRoot.togglePicker()
    }

    FolderPickerPopup {
        id: folderPicker
        onSelectionConfirmed: (selectedIds, addedIds, removedIds) => {
            foldersRoot.applyFolderSelection(selectedIds, addedIds, removedIds)
        }
    }
}
