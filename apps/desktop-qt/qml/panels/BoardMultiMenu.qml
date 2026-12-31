// BoardMultiMenu.qml — 白板多图与混合多选右键菜单（PureRef 规格化 / 自动排列 / 跨组对齐分布 / 拼图导出）
pragma ComponentBehavior: Bound

import QtQuick
import MiaoPic

MContextMenu {
    id: multiMenu

    property var summary: ({})
    property bool canWrite: true

    readonly property bool isPureImages: String(summary.mode || "") === "multi_image"
    readonly property int selCount: Number(summary.count || 0)
    readonly property bool allInFrame: Boolean(summary.allInFrame)
    readonly property bool anyUnlocked: Boolean(summary.anyUnlocked)
    readonly property bool canDistribute: Boolean(summary.canDistribute)
    readonly property var imageAssetIds: summary.imageAssetIds || []
    readonly property var selectedIds: summary.selectedIds || []

    signal requestCompare(var assetIds)
    signal requestExportCollage(var nodeIds)

    implicitWidth: 272

    // ═══ 一、规格化与自动排版 ═══
    MContextMenu {
        id: normSub
        //: 白板多选菜单的子菜单标题：把选中的图片统一成相同宽度 / 高度 / 面积 / 缩放比例
        title: qsTr("规格化")
        leadingIconName: "maximize"
        menuVisible: multiMenu.isPureImages
        enabled: multiMenu.canWrite
        autoFitWidth: true
        implicitWidth: 196

        MContextMenuItem {
            leadingIconName: "maximize"
            text: qsTr("统一宽度")
            onTriggered: BoardController.normalizeSelected("same_width", 0)
        }
        MContextMenuItem {
            text: qsTr("统一高度")
            onTriggered: BoardController.normalizeSelected("same_height", 0)
        }
        MContextMenuItem {
            text: qsTr("统一面积")
            onTriggered: BoardController.normalizeSelected("same_area", 0)
        }
        MContextMenuItem {
            text: qsTr("统一缩放比例")
            onTriggered: BoardController.normalizeSelected("same_scale", 1.0)
        }
    }
    MContextMenu {
        id: arrangeSub
        title: qsTr("自动排列")
        leadingIconName: "masonry"
        enabled: multiMenu.canWrite
        autoFitWidth: true
        implicitWidth: 196

        MContextMenuItem {
            leadingIconName: "masonry"
            text: qsTr("紧凑拼贴")
            shortcutHint: ShortcutRegistry.formatDisplay(ShortcutRegistry.seqBoardAutoArrangeCompact)
            onTriggered: BoardController.autoArrangeSelected("compact", 12)
        }
        MContextMenuItem {
            text: qsTr("网格排列")
            onTriggered: BoardController.autoArrangeSelected("grid", 16)
        }
        MContextMenuItem {
            text: qsTr("单行横排")
            onTriggered: BoardController.autoArrangeSelected("row", 16)
        }
        MContextMenuItem {
            text: qsTr("单列竖排")
            onTriggered: BoardController.autoArrangeSelected("column", 16)
        }
    }

    MContextSeparator {}

    // ═══ 二、跨小画板对齐与分布（行内图标栏） ═══
    BoardMenuIconBar {
        menuInnerWidth: multiMenu.implicitWidth - 10
        //: 白板多选菜单里一行对齐按钮的行标题（左对齐、居中、右对齐……）
        label: qsTr("对齐")
        leadingIconName: "align-left"
        barEnabled: multiMenu.canWrite && multiMenu.selCount >= 2
        buttons: [
            { op: "left", icon: "align-left", tip: qsTr("左对齐") },
            { op: "centerX", icon: "align-center-h", tip: qsTr("水平居中") },
            { op: "right", icon: "align-right", tip: qsTr("右对齐") },
            { op: "top", icon: "align-top", tip: qsTr("顶对齐") },
            { op: "centerY", icon: "align-center-v", tip: qsTr("垂直居中") },
            { op: "bottom", icon: "align-bottom", tip: qsTr("底对齐") }
        ]
        onActionTriggered: (op) => {
            BoardController.alignSelected(op)
            multiMenu.close()
        }
    }
    BoardMenuIconBar {
        menuInnerWidth: multiMenu.implicitWidth - 10
        //: 白板多选菜单里一行等距分布按钮的行标题（水平等距、垂直等距）
        label: qsTr("分布")
        leadingIconName: "distribute-h"
        barEnabled: multiMenu.canWrite && multiMenu.canDistribute
        buttons: [
            { op: "distributeH", icon: "distribute-h", tip: qsTr("水平等距（≥3项）") },
            { op: "distributeV", icon: "distribute-v", tip: qsTr("垂直等距（≥3项）") }
        ]
        onActionTriggered: (op) => {
            BoardController.alignSelected(op)
            multiMenu.close()
        }
    }

    MContextSeparator {}

    // ═══ 三、分组与层级 ═══
    MContextMenuItem {
        enabled: multiMenu.canWrite
        leadingIconName: "board"
        text: qsTr("编组为小画板")
        shortcutHint: ShortcutRegistry.formatDisplay(ShortcutRegistry.seqBoardWrapFrame)
        onTriggered: BoardController.wrapSelectedInFrame(qsTr("小画板"), 24.0)
    }
    MContextMenuItem {
        visible: multiMenu.allInFrame
        enabled: multiMenu.canWrite
        text: qsTr("移出当前小画板")
        onTriggered: BoardController.detachSelectedFromFrame()
    }
    BoardLayerOrderRow {
        menuInnerWidth: multiMenu.implicitWidth - 10
        barEnabled: multiMenu.canWrite
        onMenuCloseRequested: multiMenu.close()
    }
    MContextMenuItem {
        enabled: multiMenu.canWrite
        leadingIconName: multiMenu.anyUnlocked ? "lock" : "unlock"
        text: multiMenu.anyUnlocked ? qsTr("批量锁定") : qsTr("批量解锁")
        shortcutHint: ShortcutRegistry.formatDisplay(ShortcutRegistry.seqBoardToggleLock)
        onTriggered: BoardController.toggleLockSelected()
    }

    MContextSeparator {}

    // ═══ 四、流转与移除 ═══
    MContextMenuItem {
        visible: multiMenu.isPureImages
        enabled: multiMenu.imageAssetIds.length >= 2
        leadingIconName: "eye"
        text: qsTr("对比图片 (%n 张)", "", Math.min(4, multiMenu.imageAssetIds.length))
        onTriggered: multiMenu.requestCompare(multiMenu.imageAssetIds)
    }
    MContextMenuItem {
        leadingIconName: "export"
        text: qsTr("导出为拼图...")
        onTriggered: multiMenu.requestExportCollage(multiMenu.selectedIds)
    }
    MContextMenuItem {
        danger: true
        enabled: multiMenu.canWrite
        leadingIconName: "trash"
        text: qsTr("全部移出白板")
        shortcutHint: ShortcutRegistry.formatDisplay(ShortcutRegistry.seqDelete)
        onTriggered: BoardController.deleteSelectedNodes()
    }
}
