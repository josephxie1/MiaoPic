// BoardSidebarPanel.qml — Atelier 可折叠自由白板侧栏区块（零冗余空态描述）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

ColumnLayout {
    id: boardPanel

    property bool collapsed: false
    signal toggleCollapsed()
    signal requestCreateBoard()
    signal requestOpenBoardDetached(string boardId)
    signal requestOpenBoardEmbedded(string boardId)

    property string editingBoardId: ""
    property Item clipBoundsItem: null

    function cancelInlineRename(): void { boardPanel.editingBoardId = "" }

    function syncBoardDragHover(): void {
        if (!OrganizeController.cardDragActive || TransferController.externalDragActive) return
        if (!boardPanel.visible || boardPanel.collapsed || OrganizeController.cardDragOverBoardWindow || LibraryController.activeSection === "trash") {
            OrganizeController.setHoveredDropBoard("", "")
            return
        }
        if (boardPanel.clipBoundsItem !== null) {
            const clipPt = boardPanel.clipBoundsItem.mapFromItem(null, OrganizeController.cardDragSceneX, OrganizeController.cardDragSceneY)
            if (clipPt.x < 0 || clipPt.x > boardPanel.clipBoundsItem.width || clipPt.y < 0 || clipPt.y > boardPanel.clipBoundsItem.height) {
                OrganizeController.setHoveredDropBoard("", "")
                return
            }
        }
        const pt = boardPanel.mapFromItem(null, OrganizeController.cardDragSceneX, OrganizeController.cardDragSceneY)
        if (pt.x < 0 || pt.x > boardPanel.width || pt.y < 0 || pt.y > boardPanel.height) {
            OrganizeController.setHoveredDropBoard("", "")
            return
        }
        for (let i = 0; i < boardRepeater.count; ++i) {
            const rowItem = boardRepeater.itemAt(i)
            if (!rowItem || !rowItem.visible) continue
            const localPt = rowItem.mapFromItem(null, OrganizeController.cardDragSceneX, OrganizeController.cardDragSceneY)
            if (localPt.x >= 0 && localPt.x <= rowItem.width && localPt.y >= 0 && localPt.y <= rowItem.height) {
                OrganizeController.setHoveredDropBoard(String(rowItem.bid), String(rowItem.displayName))
                return
            }
        }
        OrganizeController.setHoveredDropBoard("", "")
    }

    Connections {
        target: OrganizeController
        function onCardDragChanged(): void {
            if (OrganizeController.cardDragActive) boardPanel.syncBoardDragHover()
        }
    }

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
                    rotation: boardPanel.collapsed ? -90 : 0
                    Behavior on rotation { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                }
                MText {
                    Layout.fillWidth: true; Layout.minimumWidth: 0; Layout.alignment: Qt.AlignVCenter
                    text: qsTr("自由白板")
                    color: headerMouse.containsMouse ? Theme.textSecondary : Theme.textMuted
                    fontSize: Theme.fontSizeXs; fontWeight: Theme.weightEmphasis; elideRight: true
                }
                MText {
                    visible: LibraryController.boards.length > 0
                    Layout.alignment: Qt.AlignVCenter
                    text: String(LibraryController.boards.length)
                    color: Theme.textMuted; fontSize: Theme.fontSizeXs; fontFamily: Theme.fontMono; tabularNums: true
                }
            }
            MouseArea {
                id: headerMouse
                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: boardPanel.toggleCollapsed()
            }
        }

        MIconButton {
            id: createBoardBtn
            objectName: "createBoardPlusBtn"
            visible: !LibraryController.readOnly; enabled: LibraryController.libraryOpen
            Layout.preferredWidth: 22; Layout.preferredHeight: 22; Layout.alignment: Qt.AlignVCenter
            iconName: "plus"; iconSize: 13; tooltipText: qsTr("新建白板"); buttonSize: 22; circular: true
            onClicked: boardPanel.requestCreateBoard()
        }
    }

    Repeater {
        id: boardRepeater
        model: boardPanel.collapsed ? [] : LibraryController.boards
        delegate: Rectangle {
            id: bRow
            required property var modelData
            readonly property string bid: String(bRow.modelData.id)
            readonly property string bname: String(bRow.modelData.name)
            readonly property string displayName: bRow.bname === "新建情绪板" ? qsTr("新建白板") : bRow.bname
            readonly property int ncount: Number(bRow.modelData.nodeCount || 0)
            readonly property bool detachedActive: AppShellController.boardDetached && BoardController.boardId === bRow.bid
            readonly property bool active: (AppShellController.activePage === "board" && BoardController.boardId === bRow.bid) || bRow.detachedActive
            readonly property bool isInlineRenaming: boardPanel.editingBoardId.length > 0 && boardPanel.editingBoardId === bRow.bid
            readonly property bool dropHovered: OrganizeController.cardDragActive && OrganizeController.hoveredDropBoardId === bRow.bid

            Layout.fillWidth: true; implicitHeight: 30; radius: Theme.radiusSm
            color: bRow.dropHovered ? Theme.accentSoft : (bRow.active ? Theme.bgActive : ((bHover.hovered && !bRow.isInlineRenaming) ? Theme.bgHover : "transparent"))
            border.width: bRow.dropHovered ? 1.5 : 0
            border.color: Theme.accent
            Behavior on color { ColorAnimation { duration: Theme.animMicro } }

            HoverHandler { id: bHover }

            DropArea {
                anchors.fill: parent
                enabled: !LibraryController.readOnly && LibraryController.activeSection !== "trash"
                keys: ["application/x-miaopic-asset-ids"]
                onEntered: (drag) => {
                    if (!TransferController.externalDragActive) { drag.accepted = false; return }
                    if (boardPanel.clipBoundsItem !== null) {
                        const clipPt = bRow.mapToItem(boardPanel.clipBoundsItem, drag.x, drag.y)
                        if (clipPt.x < 0 || clipPt.x > boardPanel.clipBoundsItem.width
                            || clipPt.y < 0 || clipPt.y > boardPanel.clipBoundsItem.height) {
                            drag.accepted = false
                            return
                        }
                    }
                    OrganizeController.setHoveredDropBoard(bRow.bid, bRow.displayName)
                    drag.accept(Qt.CopyAction)
                }
                onExited: {
                    if (OrganizeController.hoveredDropBoardId === bRow.bid)
                        OrganizeController.setHoveredDropBoard("", "")
                }
                onDropped: (drop) => {
                    if (!TransferController.externalDragActive) { drop.accepted = false; return }
                    const ids = TransferController.activeDragAssetIds
                    OrganizeController.setHoveredDropBoard("", "")
                    if (ids && ids.length > 0) {
                        TransferController.markInternalDropHandled()
                        OrganizeController.dropAssetsOnSidebarBoard(bRow.bid, ids)
                    }
                    drop.accept(Qt.CopyAction)
                }
            }

            MouseArea {
                visible: !bRow.isInlineRenaming; anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: (m) => {
                    boardPanel.editingBoardId = ""
                    if (m.button === Qt.RightButton) {
                        boardRowMenu.targetBoardId = bRow.bid
                        boardRowMenu.targetBoardName = bRow.displayName
                        boardRowMenu.popup(bRow, m.x, m.y)
                        return
                    }
                    if (AppShellController.boardDetached) {
                        BoardController.openBoard(bRow.bid)
                        AppShellController.raiseBoardWindow()
                    } else {
                        boardPanel.requestOpenBoardEmbedded(bRow.bid)
                    }
                }
            }

            RowLayout {
                anchors { fill: parent; leftMargin: 10; rightMargin: 8 }
                spacing: 8

                MIcon { Layout.alignment: Qt.AlignVCenter; Layout.preferredWidth: 15; Layout.preferredHeight: 15; name: "board-item"; size: 15; color: (bRow.active || bRow.dropHovered) ? Theme.accentText : Theme.textSecondary }
                MText {
                    visible: !bRow.isInlineRenaming; Layout.fillWidth: true; Layout.alignment: Qt.AlignVCenter
                    text: bRow.displayName; color: (bRow.active || bRow.dropHovered) ? Theme.accentText : Theme.textBody
                    fontSize: Theme.fontSizeSm; fontWeight: (bRow.active || bRow.dropHovered) ? Theme.weightEmphasis : Theme.weightRegular; elideRight: true
                }

                MInlineRenameBox {
                    visible: bRow.isInlineRenaming
                    Layout.fillWidth: true; Layout.alignment: Qt.AlignVCenter
                    activeEditing: bRow.isInlineRenaming
                    initialText: bRow.displayName
                    onCommitted: (nextName) => {
                        const targetId = bRow.bid, orig = bRow.bname
                        boardPanel.editingBoardId = ""
                        if (nextName.length > 0 && nextName !== orig) BoardController.renameBoard(targetId, nextName)
                    }
                    onCancelled: boardPanel.editingBoardId = ""
                }

                RowLayout {
                    visible: bHover.hovered && !bRow.isInlineRenaming && !OrganizeController.cardDragActive
                    Layout.alignment: Qt.AlignVCenter; spacing: 2
                    MIconButton {
                        iconName: "external"; iconSize: 13; /*: 侧栏白板行上按钮的提示，指「在独立窗口中打开这个白板」 */ tooltipText: qsTr("独立窗口"); buttonSize: 22; circular: true
                        onClicked: boardPanel.requestOpenBoardDetached(bRow.bid)
                    }
                    MIconButton { visible: !LibraryController.readOnly; iconName: "edit"; iconSize: 11; tooltipText: qsTr("重命名"); buttonSize: 22; circular: true; onClicked: boardPanel.editingBoardId = bRow.bid }
                    MIconButton {
                        id: delBoardBtn
                        property bool armed: false
                        visible: !LibraryController.readOnly
                        iconName: armed ? "trash" : "close"
                        iconSize: 11
                        danger: true
                        active: armed
                        tooltipText: armed ? qsTr("再次点击确认删除白板") : qsTr("删除白板")
                        buttonSize: 22; circular: true
                        Timer { id: delBoardArmTimer; interval: 3500; repeat: false; onTriggered: delBoardBtn.armed = false }
                        onClicked: {
                            if (!armed) { armed = true; delBoardArmTimer.restart(); return }
                            delBoardArmTimer.stop()
                            armed = false
                            BoardController.deleteBoard(bRow.bid)
                        }
                    }
                }

                MIcon {
                    visible: bRow.detachedActive && !bRow.isInlineRenaming && (!bHover.hovered || OrganizeController.cardDragActive)
                    Layout.alignment: Qt.AlignVCenter; Layout.preferredWidth: 12; Layout.preferredHeight: 12
                    name: "external"; size: 12; color: Theme.accentText
                }

                MText {
                    visible: !bRow.isInlineRenaming && !bRow.detachedActive && (!bHover.hovered || OrganizeController.cardDragActive) && bRow.ncount > 0
                    Layout.alignment: Qt.AlignVCenter; text: String(bRow.ncount); color: Theme.textMuted; fontSize: Theme.fontSizeXs; fontFamily: Theme.fontMono; tabularNums: true
                }
            }
        }
    }

    MContextMenu {
        id: boardRowMenu
        property string targetBoardId: ""
        property string targetBoardName: ""
        autoFitWidth: true
        implicitWidth: 196

        MContextMenuItem {
            leadingIconName: "board-item"
            text: qsTr("在当前窗口打开")
            onTriggered: if (boardRowMenu.targetBoardId.length > 0) boardPanel.requestOpenBoardEmbedded(boardRowMenu.targetBoardId)
        }
        MContextMenuItem {
            text: qsTr("独立窗口打开")
            onTriggered: if (boardRowMenu.targetBoardId.length > 0) boardPanel.requestOpenBoardDetached(boardRowMenu.targetBoardId)
        }
        MContextSeparator { visible: !LibraryController.readOnly }
        MContextMenuItem {
            visible: !LibraryController.readOnly
            leadingIconName: "edit"
            text: qsTr("重命名")
            onTriggered: if (boardRowMenu.targetBoardId.length > 0) boardPanel.editingBoardId = boardRowMenu.targetBoardId
        }
        MContextMenuItem {
            visible: !LibraryController.readOnly
            danger: true
            leadingIconName: "trash"
            text: qsTr("删除白板")
            onTriggered: if (boardRowMenu.targetBoardId.length > 0) BoardController.deleteBoard(boardRowMenu.targetBoardId)
        }
    }
}
