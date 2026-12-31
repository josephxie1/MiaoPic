pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Dialogs
import MiaoPic

Item {
    id: hostRoot

    signal selectionCleared()

    property bool renameOpen: false
    property bool convertOpen: false
    property bool refsOpen: false
    property bool sysTrashOpen: false
    property var sysTrashAssetIds: []
    property bool compareOpenState: false
    property bool compareMounted: false
    property bool pinWindowActive: false

    readonly property bool anyModalOpen: hostRoot.renameOpen || hostRoot.convertOpen
        || hostRoot.refsOpen || hostRoot.sysTrashOpen || hostRoot.compareOpenState
    readonly property bool compareOpen: hostRoot.compareOpenState
    readonly property bool pinnedPreviewOpen: hostRoot.pinWindowActive
    readonly property bool hasLiveOverlay: hostRoot.anyModalOpen || hostRoot.compareMounted
        || hostRoot.pinWindowActive || relocatePicker.visible

    function dismissTop(): bool {
        if (hostRoot.sysTrashOpen) { hostRoot.sysTrashOpen = false; return true }
        if (hostRoot.convertOpen) { hostRoot.convertOpen = false; return true }
        if (hostRoot.renameOpen) { hostRoot.renameOpen = false; return true }
        if (hostRoot.refsOpen) { hostRoot.refsOpen = false; return true }
        if (hostRoot.compareOpenState) {
            if (compareLoader.item) compareLoader.item.close()
            hostRoot.compareOpenState = false
            return true
        }
        return false
    }

    function openRename(ids: var): void {
        hostRoot.renameOpen = true
        if (renameLoader.item) renameLoader.item.openForAssets(ids)
        if (!renameLoader.item || !renameLoader.item.open) hostRoot.renameOpen = false
    }
    function openConvertFormat(ids: var, fmt: string): void {
        hostRoot.convertOpen = true
        if (convertLoader.item) convertLoader.item.openForAssets(ids, fmt)
        if (!convertLoader.item || !convertLoader.item.open) hostRoot.convertOpen = false
    }
    function openCompare(ids: var): void {
        if (!ids || ids.length < 2) return
        hostRoot.compareMounted = true
        hostRoot.compareOpenState = true
        if (compareLoader.item) compareLoader.item.openWithAssets(ids)
        if (!compareLoader.item || !compareLoader.item.open) {
            hostRoot.compareOpenState = false
            hostRoot.compareMounted = false
        }
    }
    function openPinnedPreview(assetId: string): void {
        if (!assetId || assetId.length === 0) return
        hostRoot.pinWindowActive = true
        if (pinWindowLoader.item) pinWindowLoader.item.openAsset(assetId)
    }
    function openBoardRefs(assetId: string): void {
        hostRoot.refsOpen = true
        if (refsLoader.item) refsLoader.item.openForAsset(assetId)
        if (!refsLoader.item || !refsLoader.item.open) hostRoot.refsOpen = false
    }
    function closeAllPopups(): void {
        if (pinWindowLoader.item) pinWindowLoader.item.close()
        hostRoot.pinWindowActive = false
        hostRoot.compareOpenState = false
        hostRoot.compareMounted = false
    }
    function openSystemTrashConfirm(ids: var): void {
        if (!ids || ids.length === 0) return
        hostRoot.sysTrashAssetIds = ids
        hostRoot.sysTrashOpen = true
    }
    function openRelocateOffline(): void {
        if (LibraryController.offlineRoots.length > 0) {
            relocatePicker.pendingRootId = String(LibraryController.offlineRoots[0].id)
            relocatePicker.open()
        } else {
            AppShellController.showToast(qsTr("当前未检测到可重定位的离线根目录"), "info")
        }
    }

    FolderDialog {
        id: relocatePicker
        property string pendingRootId: ""
        title: qsTr("选择离线根目录的新磁盘路径")
        onAccepted: {
            if (relocatePicker.pendingRootId.length > 0) {
                LibraryController.relocateRoot(relocatePicker.pendingRootId, selectedFolder.toString())
            }
        }
    }

    // 6 个右键衍生浮层/独立窗口均独立按需 Loader 懒加载、关闭即卸载，杜绝触发任一项即常驻全部弹窗与显存
    Loader {
        id: compareLoader
        anchors.fill: parent
        z: 58
        active: hostRoot.compareMounted
        sourceComponent: Component {
            CompareOverlay {
                anchors.fill: parent
                onClosed: hostRoot.compareOpenState = false
                onCloseFinished: if (!hostRoot.compareOpenState) hostRoot.compareMounted = false
            }
        }
    }

    Loader {
        id: pinWindowLoader
        active: hostRoot.pinWindowActive
        sourceComponent: Component {
            PinnedPreviewWindow {
                onVisibleChanged: {
                    if (!visible) Qt.callLater(() => {
                        if (!pinWindowLoader.item || !pinWindowLoader.item.visible) hostRoot.pinWindowActive = false
                    })
                }
            }
        }
    }

    Loader {
        id: renameLoader
        anchors.fill: parent
        z: 80
        active: hostRoot.renameOpen
        sourceComponent: Component {
            RenameAssetModal {
                onClosed: hostRoot.renameOpen = false
                onOpenChanged: if (!open) Qt.callLater(() => {
                    if (!renameLoader.item || !renameLoader.item.open) hostRoot.renameOpen = false
                })
            }
        }
    }

    Loader {
        id: convertLoader
        anchors.fill: parent
        z: 80
        active: hostRoot.convertOpen
        sourceComponent: Component {
            ConvertFormatModal {
                onClosed: hostRoot.convertOpen = false
                onOpenChanged: if (!open) Qt.callLater(() => {
                    if (!convertLoader.item || !convertLoader.item.open) hostRoot.convertOpen = false
                })
            }
        }
    }

    Loader {
        id: refsLoader
        anchors.fill: parent
        z: 80
        active: hostRoot.refsOpen
        sourceComponent: Component {
            BoardRefsModal {
                onClosed: hostRoot.refsOpen = false
                onOpenChanged: if (!open) Qt.callLater(() => {
                    if (!refsLoader.item || !refsLoader.item.open) hostRoot.refsOpen = false
                })
            }
        }
    }

    Loader {
        id: sysTrashLoader
        anchors.fill: parent
        z: 80
        active: hostRoot.sysTrashOpen
        sourceComponent: Component {
            SystemTrashConfirmModal {
                open: true
                pendingAssetIds: hostRoot.sysTrashAssetIds
                onConfirmed: hostRoot.selectionCleared()
                onClosed: hostRoot.sysTrashOpen = false
            }
        }
    }
}
