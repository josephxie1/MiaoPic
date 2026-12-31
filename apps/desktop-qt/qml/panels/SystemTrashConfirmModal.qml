pragma ComponentBehavior: Bound

import QtQuick
import MiaoPic

MConfirmModal {
    id: sysTrashModal

    property var pendingAssetIds: []
    signal confirmed()

    function boardNamesText(): string {
        //: 给白板名加引号。英语用弯引号 “%1”
        const quoted = BoardController.reverseRefBoards.map((b) => qsTr("「%1」").arg(String(b.name)))
        //: 并列名称之间的分隔符（多个白板名）。英语填逗号加一个空格
        return quoted.join(qsTr("、"))
    }

    onOpenChanged: {
        if (open && pendingAssetIds && pendingAssetIds.length > 0) BoardController.checkAssetBoardReferences(pendingAssetIds)
        else if (!open) BoardController.clearReverseRefBoards()
    }
    Component.onDestruction: BoardController.clearReverseRefBoards()

    readonly property bool isNasShared: LibraryController.libraryKind === "nas_shared"

    title: isNasShared ? qsTr("移入系统回收站 / NAS 隔离区") : qsTr("移入系统回收站")
    summaryText: isNasShared
        ? qsTr("将把选中的 %n 个原文件移入系统回收站（若 SMB/NAS 不支持则自动移入 .miaopic-sync/.trash/ 隔离区），并移出素材库。确认继续？", "",
            sysTrashModal.pendingAssetIds ? sysTrashModal.pendingAssetIds.length : 0)
        : qsTr("将把选中的 %n 个原文件移入系统回收站，并移出素材库。确认继续？", "",
            sysTrashModal.pendingAssetIds ? sysTrashModal.pendingAssetIds.length : 0)
    cancelOnLeft: true
    compactButtons: true
    secondaryText: isNasShared ? "" : qsTr("仅移出索引（保留文件）")
    confirmText: isNasShared ? qsTr("确认移入回收区") : qsTr("移入系统回收站")
    onSecondaryClicked: {
        OrganizeController.removeAssets(sysTrashModal.pendingAssetIds, "index_only")
        sysTrashModal.confirmed()
        sysTrashModal.closed()
    }
    onPrimaryClicked: {
        AssetContextController.moveAssetsToSystemTrash(sysTrashModal.pendingAssetIds)
        sysTrashModal.confirmed()
        sysTrashModal.closed()
    }

    MWarningCard {
        visible: BoardController.reverseRefBoards.length > 0
        cardColor: Theme.statusBusySoft
        cardBorderColor: Theme.statusBusyRing
        cardPadding: 8
        bullets: [{
            text: qsTr("已被 %n 个白板引用（%1），删除后对应位置将显示为占位图。", "", BoardController.reverseRefBoards.length)
                .arg(String(sysTrashModal.boardNamesText())),
            tone: "busy"
        }]
    }
}
