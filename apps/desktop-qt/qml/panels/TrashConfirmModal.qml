pragma ComponentBehavior: Bound

import QtQuick
import MiaoPic

MConfirmModal {
    id: confirmModal

    property var pendingAssetIds: []
    signal confirmed()

    function boardNamesText(): string {
        //: 给白板名加引号。英语用弯引号 “%1”
        const quoted = BoardController.reverseRefBoards.map((b) => qsTr("「%1」").arg(String(b.name)))
        //: 并列名称之间的分隔符（多个白板名）。英语填逗号加一个空格
        return quoted.join(qsTr("、"))
    }

    function executeRemove(mode: string): void {
        OrganizeController.removeAssets(confirmModal.pendingAssetIds, mode)
        confirmModal.confirmed()
        confirmModal.closed()
    }

    onOpenChanged: {
        if (open && pendingAssetIds && pendingAssetIds.length > 0) BoardController.checkAssetBoardReferences(pendingAssetIds)
        else if (!open) BoardController.clearReverseRefBoards()
    }
    Component.onDestruction: BoardController.clearReverseRefBoards()

    readonly property bool isNasShared: LibraryController.libraryKind === "nas_shared"

    title: isNasShared ? qsTr("移出共享素材库") : qsTr("永久移除素材")
    summaryText: isNasShared
        ? qsTr("将从团队共享库移出 %n 项素材，并将原文件移入 NAS 隐藏回收隔离区（.miaopic-sync/.trash/）：", "", confirmModal.pendingAssetIds ? confirmModal.pendingAssetIds.length : 0)
        : qsTr("将永久移除 %n 项素材，操作不可撤销：", "", confirmModal.pendingAssetIds ? confirmModal.pendingAssetIds.length : 0)
    cardColor: Theme.dangerSoft
    cardBorderColor: Theme.dangerRing
    bullets: isNasShared
        ? [
            { text: qsTr("• 原文件将移至 .miaopic-sync/.trash/ 隔离区，可在「多设备同步」弹窗中清空或手动找回。") }
          ]
        : [
            { text: qsTr("• 仅移出索引：仅从素材库移除，保留磁盘原文件。") },
            { text: qsTr("• 彻底删除：同时永久删除磁盘原文件，无法恢复。"), danger: true }
          ]
    cancelOnLeft: true
    compactButtons: true
    secondaryText: isNasShared ? "" : qsTr("仅移出索引")
    confirmText: isNasShared ? qsTr("移入 NAS 回收隔离区") : qsTr("彻底删除原文件")
    onSecondaryClicked: confirmModal.executeRemove("index_only")
    onPrimaryClicked: confirmModal.executeRemove("permanent")

    // Step 1.6：画廊删除前反向白板引用告警（节点保留并安全降级占位）
    MWarningCard {
        visible: BoardController.reverseRefBoards.length > 0
        cardColor: Theme.statusBusySoft
        cardBorderColor: Theme.statusBusyRing
        cardPadding: 8
        bullets: [{
            text: qsTr("已被 %n 个白板引用（%1），移除后对应位置将显示为占位图。", "", BoardController.reverseRefBoards.length)
                .arg(String(confirmModal.boardNamesText())),
            tone: "busy"
        }]
    }
}
