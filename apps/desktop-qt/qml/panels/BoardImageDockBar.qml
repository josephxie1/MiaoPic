// BoardImageDockBar.qml — 白板图片选中态上方悬浮磨砂玻璃纯图标快捷栏（无二级菜单、无文字标签）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

Item {
    id: dockRoot

    property Item backdropSource: null
    property real viewportX: 0.0
    property real viewportY: 0.0
    property real canvasZoom: 1.0
    property real topSafeMargin: 72.0
    property int glassEpoch: 0

    signal requestStartCrop(string nodeId)

    readonly property var selectedIds: BoardController.selectedImageNodeIds
    readonly property int selectedCount: BoardController.selectedImageCount
    readonly property bool isSingleImage: dockRoot.selectedCount === 1
    readonly property string primaryNodeId: BoardController.activeImageNodeId
    readonly property bool isMissing: BoardController.activeImageMissing
    readonly property bool isOffline: BoardController.activeImageOffline
    readonly property bool isLocked: BoardController.activeImageLocked
    readonly property bool isFlipH: BoardController.activeImageFlipH
    readonly property bool isFlipV: BoardController.activeImageFlipV
    readonly property real curRotation: BoardController.activeImageRotation
    readonly property bool isGrayscale: BoardController.activeImageGrayscale
    readonly property bool hasCrop: BoardController.activeImageHasCrop
    readonly property bool hasTransform: BoardController.activeImageHasTransform

    readonly property bool writable: !LibraryController.readOnly && BoardController.hasSelectedImageDock
    readonly property bool canCrop: dockRoot.writable && dockRoot.isSingleImage && !dockRoot.isMissing && !dockRoot.isOffline && !dockRoot.isLocked
    readonly property bool canTransform: dockRoot.writable && !dockRoot.isMissing && !dockRoot.isOffline && !dockRoot.isLocked
    readonly property bool canReset: dockRoot.writable && !dockRoot.isMissing && !dockRoot.isLocked
    readonly property bool canReorder: dockRoot.writable && !dockRoot.isLocked
    readonly property bool canRemove: dockRoot.writable && !dockRoot.isLocked

    // 合并视口与几何变化为单次 120ms 防抖重采，杜绝平移/缩放期间每帧 4~5 次 FBO 重绘
    Timer {
        id: glassRecaptureTimer
        interval: 120
        repeat: false
        onTriggered: if (dockRoot.visible) dockRoot.glassEpoch += 1
    }
    function scheduleGlassRecapture(): void {
        if (dockRoot.visible) glassRecaptureTimer.restart()
    }

    Component.onCompleted: if (dockRoot.visible) dockRoot.glassEpoch += 1
    onVisibleChanged: {
        if (visible) { glassRecaptureTimer.stop(); dockRoot.glassEpoch += 1 }
        else glassRecaptureTimer.stop()
    }
    onXChanged: scheduleGlassRecapture()
    onYChanged: scheduleGlassRecapture()
    onViewportXChanged: scheduleGlassRecapture()
    onViewportYChanged: scheduleGlassRecapture()
    onCanvasZoomChanged: scheduleGlassRecapture()

    Connections {
        target: AppShellController
        function onThemeChanged(): void { if (dockRoot.visible) dockRoot.glassEpoch += 1 }
        function onAccentPresetChanged(): void { if (dockRoot.visible) dockRoot.glassEpoch += 1 }
    }

    implicitWidth: dockRow.implicitWidth + 16
    implicitHeight: Theme.dockHeight
    width: implicitWidth
    height: implicitHeight

    // 实时跟随选中图片（默认悬浮于可视包围盒正上方 12px，顶部空间不足时自动翻转至下方）
    readonly property rect worldBox: BoardController.selectedImageWorldRect
    readonly property real screenLeft: dockRoot.viewportX + worldBox.x * dockRoot.canvasZoom
    readonly property real screenTop: dockRoot.viewportY + worldBox.y * dockRoot.canvasZoom
    readonly property real screenWidth: worldBox.width * dockRoot.canvasZoom
    readonly property real screenHeight: worldBox.height * dockRoot.canvasZoom
    readonly property real minY: dockRoot.topSafeMargin + 48

    x: parent ? Math.max(12, Math.min(Math.max(12, parent.width - dockRoot.width - 12), Math.round(screenLeft + (screenWidth - dockRoot.width) * 0.5))) : 0
    y: {
        if (!parent) return 0
        const maxY = Math.max(dockRoot.minY, parent.height - dockRoot.height - 12)
        const topY = screenTop - dockRoot.height - 12
        return Math.max(dockRoot.minY, Math.min(maxY, Math.round(topY >= dockRoot.minY ? topY : (screenTop + screenHeight + 12))))
    }

    GlassSurface {
        anchors.fill: parent
        backdropSource: dockRoot.backdropSource
        liveBackdrop: false
        captureEpoch: dockRoot.glassEpoch
        tintColor: Theme.glassHud
        borderColor: Theme.borderHud
        cornerRadius: Theme.radiusDock
        enableShadow: true
        enableHighlight: true
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
    }

    RowLayout {
        id: dockRow
        anchors.centerIn: parent
        spacing: 5

        // 1. 裁剪图片
        MIconButton {
            objectName: "imageDockCropBtn"
            iconName: "crop"
            iconSize: 15
            buttonSize: 28
            circular: true
            active: dockRoot.hasCrop && dockRoot.isSingleImage
            enabled: dockRoot.canCrop
            tooltipText: dockRoot.hasCrop ? qsTr("裁剪图片（已裁剪）") : qsTr("裁剪图片")
            onClicked: dockRoot.requestStartCrop(dockRoot.primaryNodeId)
        }

        Rectangle { implicitWidth: 1; implicitHeight: 18; color: Theme.borderSubtle }

        // 2. 视图变换（水平镜像 / 垂直翻转 / 顺时针旋转 90° / 灰度显示）
        RowLayout {
            spacing: 2

            MIconButton {
                objectName: "imageDockFlipHBtn"
                iconName: "flip-h"
                iconSize: 15
                buttonSize: 28
                circular: true
                active: dockRoot.isFlipH
                enabled: dockRoot.canTransform
                tooltipText: qsTr("水平镜像 (%1)").arg(String(ShortcutRegistry.formatDisplay(ShortcutRegistry.seqBoardFlipH)))
                onClicked: BoardController.toggleImageFlipH(dockRoot.selectedIds)
            }

            MIconButton {
                objectName: "imageDockFlipVBtn"
                iconName: "flip-v"
                iconSize: 15
                buttonSize: 28
                circular: true
                active: dockRoot.isFlipV
                enabled: dockRoot.canTransform
                tooltipText: qsTr("垂直翻转")
                onClicked: BoardController.toggleImageFlipV(dockRoot.selectedIds)
            }

            MIconButton {
                objectName: "imageDockRotateBtn"
                iconName: "rotate-cw"
                iconSize: 15
                buttonSize: 28
                circular: true
                active: Math.abs(dockRoot.curRotation) > 0.1
                enabled: dockRoot.canTransform
                tooltipText: Math.abs(dockRoot.curRotation) > 0.1
                    ? qsTr("顺时针旋转 90°（当前 %1°）").arg(String(Math.round(dockRoot.curRotation)))
                    : qsTr("顺时针旋转 90°")
                onClicked: BoardController.rotateImageCw90(dockRoot.selectedIds)
            }

            MIconButton {
                objectName: "imageDockGrayscaleBtn"
                iconName: "grayscale"
                iconSize: 15
                buttonSize: 28
                circular: true
                active: dockRoot.isGrayscale
                enabled: dockRoot.canTransform
                tooltipText: qsTr("灰度显示")
                onClicked: BoardController.toggleImageGrayscale(dockRoot.selectedIds)
            }
        }

        Rectangle { implicitWidth: 1; implicitHeight: 18; color: Theme.borderSubtle }

        // 3. 重置变换（恢复原始尺寸 1:1 / 清除裁剪 / 重置全部变换）
        RowLayout {
            spacing: 2

            MIconButton {
                objectName: "imageDockResetSizeBtn"
                iconName: "size-1to1"
                iconSize: 15
                buttonSize: 28
                circular: true
                enabled: dockRoot.canReset
                tooltipText: qsTr("恢复原始尺寸 (1:1)")
                onClicked: BoardController.resetSelectedImagesSize1to1()
            }

            MIconButton {
                objectName: "imageDockClearCropBtn"
                iconName: "crop-off"
                iconSize: 15
                buttonSize: 28
                circular: true
                enabled: dockRoot.canReset && dockRoot.hasCrop
                tooltipText: qsTr("清除裁剪")
                onClicked: BoardController.clearSelectedImagesCrop()
            }

            MIconButton {
                objectName: "imageDockResetTransformBtn"
                iconName: "rotate-ccw"
                iconSize: 15
                buttonSize: 28
                circular: true
                enabled: dockRoot.canReset && dockRoot.hasTransform
                tooltipText: qsTr("重置全部变换")
                onClicked: BoardController.resetSelectedImagesTransforms()
            }
        }

        Rectangle { implicitWidth: 1; implicitHeight: 18; color: Theme.borderSubtle }

        // 4. 排列层级（置顶 / 上移一层 / 下移一层 / 置底）
        RowLayout {
            spacing: 2

            MIconButton {
                objectName: "imageDockLayerTopBtn"
                iconName: "layer-top"
                iconSize: 15
                buttonSize: 28
                circular: true
                enabled: dockRoot.canReorder
                tooltipText: qsTr("置顶图层")
                onClicked: BoardController.bringSelectedToFront()
            }

            MIconButton {
                objectName: "imageDockLayerUpBtn"
                iconName: "layer-up"
                iconSize: 15
                buttonSize: 28
                circular: true
                enabled: dockRoot.canReorder
                tooltipText: qsTr("上移一层 (%1)").arg(String(ShortcutRegistry.formatDisplay(ShortcutRegistry.seqBoardLayerUp)))
                onClicked: BoardController.bringSelectedForward()
            }

            MIconButton {
                objectName: "imageDockLayerDownBtn"
                iconName: "layer-down"
                iconSize: 15
                buttonSize: 28
                circular: true
                enabled: dockRoot.canReorder
                tooltipText: qsTr("下移一层 (%1)").arg(String(ShortcutRegistry.formatDisplay(ShortcutRegistry.seqBoardLayerDown)))
                onClicked: BoardController.sendSelectedBackward()
            }

            MIconButton {
                objectName: "imageDockLayerBottomBtn"
                iconName: "layer-bottom"
                iconSize: 15
                buttonSize: 28
                circular: true
                enabled: dockRoot.canReorder
                tooltipText: qsTr("置底图层")
                onClicked: BoardController.sendSelectedToBack()
            }
        }

        Rectangle { implicitWidth: 1; implicitHeight: 18; color: Theme.borderSubtle }

        // 5. 锁定与移出白板
        RowLayout {
            spacing: 2

            MIconButton {
                objectName: "imageDockLockBtn"
                iconName: dockRoot.isLocked ? "lock" : "unlock"
                iconSize: 15
                buttonSize: 28
                circular: true
                active: dockRoot.isLocked
                enabled: dockRoot.writable
                tooltipText: (dockRoot.isLocked ? qsTr("解锁节点 (%1)") : qsTr("锁定节点 (%1)"))
                    .arg(ShortcutRegistry.formatDisplay(ShortcutRegistry.seqBoardToggleLock))
                onClicked: BoardController.toggleLockSelected()
            }

            MIconButton {
                objectName: "imageDockDeleteBtn"
                iconName: "trash"
                iconSize: 15
                buttonSize: 28
                circular: true
                danger: true
                enabled: dockRoot.canRemove
                tooltipText: (dockRoot.isSingleImage ? qsTr("移出白板 (%1)") : qsTr("全部移出白板 (%1)"))
                    .arg(ShortcutRegistry.formatDisplay(ShortcutRegistry.seqDelete))
                onClicked: BoardController.deleteSelectedNodes()
            }
        }
    }
}
