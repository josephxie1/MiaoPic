pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

MModal {
    id: refsModal

    property string targetAssetId: ""
    property string targetFileName: ""

    function openForAsset(assetId: string): void {
        if (!assetId || assetId.length === 0) return
        const m = LibraryController.assetById(assetId)
        refsModal.targetAssetId = assetId
        refsModal.targetFileName = m && m.fileName ? String(m.fileName) : assetId
        BoardController.checkAssetBoardReferences([assetId])
        refsModal.open = true
    }

    onOpenChanged: if (!open) BoardController.clearReverseRefBoards()
    Component.onDestruction: BoardController.clearReverseRefBoards()

    title: qsTr("引用此素材的白板")
    dialogWidth: 420

    ColumnLayout {
        Layout.fillWidth: true; spacing: 8

        MText { Layout.fillWidth: true; text: qsTr("素材：%1").arg(String(refsModal.targetFileName)); color: Theme.textSecondary; fontSize: Theme.fontSizeXs; elideRight: true }

        Repeater {
            model: BoardController.reverseRefBoards
            delegate: Rectangle {
                id: refRow
                required property var modelData
                Layout.fillWidth: true; implicitHeight: 34; radius: Theme.radiusSm
                color: Theme.bgElevated; border.width: 1; border.color: Theme.borderSubtle

                RowLayout {
                    anchors { fill: parent; leftMargin: 10; rightMargin: 8 }
                    spacing: 8
                    MIcon { Layout.alignment: Qt.AlignVCenter; name: "board"; size: 16; color: Theme.textSecondary }
                    MText { Layout.fillWidth: true; Layout.alignment: Qt.AlignVCenter; text: String(refRow.modelData.name); color: Theme.textPrimary; fontSize: Theme.fontSizeSm; elideRight: true }
                    MButton {
                        text: qsTr("打开白板"); compact: true; pill: true; variant: "default"
                        onClicked: {
                            const bid = String(refRow.modelData.id)
                            BoardController.openBoard(bid)
                            if (AppShellController.boardDetached) {
                                AppShellController.raiseBoardWindow()
                            } else {
                                AppShellController.activePage = "board"
                            }
                            refsModal.open = false; refsModal.closed()
                        }
                    }
                }
            }
        }

        MText { visible: BoardController.reverseRefBoards.length === 0; Layout.fillWidth: true; text: qsTr("暂无白板引用此素材。"); color: Theme.textMuted; fontSize: Theme.fontSizeSm }

        RowLayout {
            Layout.fillWidth: true
            Item { Layout.fillWidth: true }
            MButton { text: qsTr("关闭"); compact: true; variant: "ghost"; onClicked: { refsModal.open = false; refsModal.closed() } }
        }
    }
}
