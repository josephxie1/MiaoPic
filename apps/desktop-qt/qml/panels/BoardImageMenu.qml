// BoardImageMenu.qml — 白板单图节点右键菜单（含缺失原图与离线卷异常态动态降级）
pragma ComponentBehavior: Bound

import QtQuick
import MiaoPic

MContextMenu {
    id: imgMenu

    property var summary: ({})
    property bool canWrite: true

    readonly property var node: summary.primaryNode || ({})
    readonly property string nodeId: String(summary.primaryId || "")
    readonly property string assetId: String(summary.primaryAssetId || "")
    readonly property bool isMissing: Boolean(summary.missingAsset)
    readonly property bool isOffline: Boolean(summary.offlineAsset)
    readonly property bool isLocked: Boolean(node.locked)
    readonly property bool inFrame: String(node.parentId || "").length > 0
    readonly property bool hasCrop: Boolean(node.hasCrop)
    readonly property bool isGrayscale: Boolean(node.grayscale)
    readonly property bool isFlipH: Boolean(node.flipH)
    readonly property bool isFlipV: Boolean(node.flipV)

    signal requestLightbox(string assetId, var nodeMeta)
    signal requestLocateInLibrary(string assetId)
    signal requestPickEditor(string assetId)
    signal requestStartCrop(string nodeId)
    signal requestReplaceAsset(string nodeId)
    signal requestRelocateOffline()

    implicitWidth: 268

    // 异常态置顶项
    MContextMenuItem {
        visible: imgMenu.isMissing
        accent: true
        enabled: imgMenu.canWrite
        leadingIconName: "swap"
        text: qsTr("替换为其他素材...")
        onTriggered: imgMenu.requestReplaceAsset(imgMenu.nodeId)
    }
    MContextMenuItem {
        visible: !imgMenu.isMissing && imgMenu.isOffline
        accent: true
        enabled: imgMenu.canWrite
        leadingIconName: "folder-open"
        text: qsTr("重新定位根目录...")
        onTriggered: imgMenu.requestRelocateOffline()
    }
    MContextSeparator { visible: imgMenu.isMissing || imgMenu.isOffline }

    // ═══ 一、预览与主库联动 ═══
    MContextMenuItem {
        visible: !imgMenu.isMissing
        enabled: !imgMenu.isOffline
        leadingIconName: "eye"
        text: qsTr("大图预览")
        shortcutHint: ShortcutRegistry.formatDisplay(ShortcutRegistry.seqOpenLightbox)
        onTriggered: imgMenu.requestLightbox(imgMenu.assetId, imgMenu.node)
    }
    MContextMenuItem {
        visible: !imgMenu.isMissing
        leadingIconName: "locate"
        text: qsTr("在素材库中定位")
        onTriggered: imgMenu.requestLocateInLibrary(imgMenu.assetId)
    }
    MContextMenu {
        id: openWithSub
        title: qsTr("打开方式")
        leadingIconName: "external"
        menuVisible: !imgMenu.isMissing
        enabled: !imgMenu.isOffline
        autoFitWidth: true
        implicitWidth: 224

        Instantiator {
            model: AssetContextController.externalEditors
            delegate: MContextMenuItem {
                id: edDel
                required property int index
                required property var modelData
                leadingIconName: edDel.index === 0 ? "external" : ""
                text: String(edDel.modelData.name)
                onTriggered: AssetContextController.openWithEditor(imgMenu.assetId, String(edDel.modelData.path))
            }
            onObjectAdded: (index, object) => openWithSub.insertItem(index, object)
            onObjectRemoved: (index, object) => openWithSub.removeItem(object)
        }
        MContextSeparator { visible: AssetContextController.externalEditors.length > 0 }
        MContextMenuItem {
            leadingIconName: "external"
            text: qsTr("默认应用")
            onTriggered: TransferController.openWithDefaultApp(imgMenu.assetId)
        }
        MContextMenuItem {
            text: qsTr("选择应用...")
            onTriggered: AssetContextController.openWithSystemPicker(imgMenu.assetId)
        }
        MContextMenuItem {
            leadingIconName: "folder-open"
            text: qsTr("在文件夹中显示")
            onTriggered: TransferController.revealInExplorer(imgMenu.assetId)
        }
        MContextMenuItem {
            leadingIconName: "plus"
            text: qsTr("添加外部编辑器...")
            onTriggered: imgMenu.requestPickEditor(imgMenu.assetId)
        }
    }
    MContextMenuItem {
        visible: !imgMenu.isMissing
        enabled: !imgMenu.isOffline
        leadingIconName: "copy"
        //: 白板图片右键菜单：把图片位图复制到系统剪贴板
        text: qsTr("复制图片")
        shortcutHint: ShortcutRegistry.formatDisplay(ShortcutRegistry.seqCopyBitmap)
        onTriggered: BoardController.copySelectedNodesToClipboard()
    }
    MContextMenuItem {
        visible: !imgMenu.isMissing
        enabled: imgMenu.canWrite
        //: 白板图片右键菜单：在白板上原地克隆一份该节点（不是复制到剪贴板）
        text: qsTr("复制副本")
        shortcutHint: ShortcutRegistry.formatDisplay(ShortcutRegistry.seqBoardClone)
        onTriggered: BoardController.cloneSelectedNodes()
    }

    MContextSeparator { visible: !imgMenu.isMissing }

    // ═══ 二、非破坏性变换 ═══
    MContextMenuItem {
        visible: !imgMenu.isMissing
        enabled: imgMenu.canWrite && !imgMenu.isOffline && !imgMenu.isLocked
        leadingIconName: "crop"
        text: qsTr("裁剪图片")
        onTriggered: imgMenu.requestStartCrop(imgMenu.nodeId)
    }
    MContextMenu {
        id: transformSub
        title: qsTr("视图变换")
        leadingIconName: "rotate-cw"
        menuVisible: !imgMenu.isMissing
        enabled: imgMenu.canWrite && !imgMenu.isOffline && !imgMenu.isLocked
        autoFitWidth: true
        implicitWidth: 204

        MContextMenuItem {
            leadingIconName: "flip-h"
            checkedIndicator: imgMenu.isFlipH
            accent: imgMenu.isFlipH
            text: qsTr("水平镜像")
            shortcutHint: ShortcutRegistry.formatDisplay(ShortcutRegistry.seqBoardFlipH)
            onTriggered: BoardController.toggleImageFlipH([imgMenu.nodeId])
        }
        MContextMenuItem {
            checkedIndicator: imgMenu.isFlipV
            accent: imgMenu.isFlipV
            text: qsTr("垂直翻转")
            onTriggered: BoardController.toggleImageFlipV([imgMenu.nodeId])
        }
        MContextMenuItem {
            leadingIconName: "rotate-cw"
            text: qsTr("顺时针旋转 90°")
            onTriggered: BoardController.rotateImageCw90([imgMenu.nodeId])
        }
        MContextSeparator {}
        MContextMenuItem {
            leadingIconName: "grayscale"
            checkedIndicator: imgMenu.isGrayscale
            accent: imgMenu.isGrayscale
            text: qsTr("灰度显示")
            onTriggered: BoardController.toggleImageGrayscale([imgMenu.nodeId])
        }
    }
    MContextMenu {
        id: resetSub
        title: qsTr("重置变换")
        leadingIconName: "undo"
        menuVisible: !imgMenu.isMissing
        enabled: imgMenu.canWrite && !imgMenu.isLocked
        autoFitWidth: true
        implicitWidth: 224

        MContextMenuItem {
            leadingIconName: "undo"
            text: qsTr("恢复原始尺寸")
            onTriggered: BoardController.resetImageSize1to1(imgMenu.nodeId)
        }
        MContextMenuItem {
            enabled: imgMenu.hasCrop
            text: qsTr("清除裁剪")
            onTriggered: BoardController.clearImageCrop(imgMenu.nodeId)
        }
        MContextMenuItem {
            text: qsTr("重置全部变换")
            onTriggered: BoardController.resetImageTransforms(imgMenu.nodeId)
        }
    }

    MContextSeparator { visible: !imgMenu.isMissing }

    // ═══ 三、层级与分组 ═══
    BoardLayerOrderRow {
        visible: !imgMenu.isMissing
        menuInnerWidth: imgMenu.implicitWidth - 10
        barEnabled: imgMenu.canWrite
        onMenuCloseRequested: imgMenu.close()
    }
    MContextMenuItem {
        visible: !imgMenu.isMissing
        enabled: imgMenu.canWrite
        leadingIconName: "board"
        text: imgMenu.inFrame ? qsTr("移出当前小画板") : qsTr("用小画板包裹")
        shortcutHint: imgMenu.inFrame ? "" : ShortcutRegistry.formatDisplay(ShortcutRegistry.seqBoardWrapFrame)
        onTriggered: {
            if (imgMenu.inFrame) BoardController.detachSelectedFromFrame()
            else BoardController.wrapSelectedInFrame(qsTr("小画板"), 24.0)
        }
    }
    MContextMenuItem {
        visible: !imgMenu.isMissing
        enabled: imgMenu.canWrite
        leadingIconName: imgMenu.isLocked ? "unlock" : "lock"
        text: imgMenu.isLocked ? qsTr("解锁节点") : qsTr("锁定节点")
        shortcutHint: ShortcutRegistry.formatDisplay(ShortcutRegistry.seqBoardToggleLock)
        onTriggered: BoardController.toggleLockSelected()
    }

    MContextSeparator { visible: !imgMenu.isMissing }

    // ═══ 四、移除（严格仅移出白板，不动主库原图） ═══
    MContextMenuItem {
        danger: true
        enabled: imgMenu.canWrite
        leadingIconName: "trash"
        text: qsTr("移出白板")
        shortcutHint: ShortcutRegistry.formatDisplay(ShortcutRegistry.seqDelete)
        onTriggered: BoardController.deleteSelectedNodes()
    }
}
