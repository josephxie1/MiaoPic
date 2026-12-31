pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

Item {
    id: barRoot

    property Item backdropSource: null
    property bool throttleActive: false
    property bool drawerOpen: false
    property bool inDetachedWindow: false
    property real canvasZoom: 1.0
    property int glassEpoch: 0

    signal addFrameRequested()
    signal addTextRequested()
    signal toggleDrawerRequested()
    signal resetViewportRequested()
    signal detachWindowRequested()
    signal exportRequested()

    property string openMenu: ""  // "" | "align" | "normalize"

    onVisibleChanged: if (visible) barRoot.glassEpoch += 1
    onOpenMenuChanged: if (openMenu.length > 0) barRoot.glassEpoch += 1
    onWidthChanged: if (visible) barRoot.glassEpoch += 1

    Connections {
        target: AppShellController
        function onThemeChanged(): void { if (barRoot.visible) barRoot.glassEpoch += 1 }
        function onAccentPresetChanged(): void { if (barRoot.visible) barRoot.glassEpoch += 1 }
    }

    function bgLabel(): string {
        //: 白板背景样式切换按钮上的当前样式名：网格线背景
        if (BoardController.bgStyle === "grid") return qsTr("网格")
        //: 白板背景样式切换按钮上的当前样式名：无纹理的纯色背景
        if (BoardController.bgStyle === "plain") return qsTr("纯色")
        //: 白板背景样式切换按钮上的当前样式名：点阵背景
        return qsTr("点阵")
    }

    implicitWidth: Math.min(1100, mainCapsule.implicitWidth)
    implicitHeight: mainCapsule.implicitHeight + (openMenu.length > 0 ? 44 : 0)

    // 主悬浮磨砂胶囊工具条（42px 全圆角胶囊，与 BottomDock / LightboxBottomBar 统一）
    Item {
        id: mainCapsule
        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        implicitWidth: barRow.implicitWidth + 22
        implicitHeight: Theme.dockHeight
        width: implicitWidth
        height: implicitHeight

        GlassSurface {
            objectName: "boardToolbarGlass"
            anchors.fill: parent
            backdropSource: barRoot.backdropSource
            enableBackdropBlur: barRoot.backdropSource !== null
            liveBackdrop: true
            throttleActive: barRoot.throttleActive
            captureEpoch: barRoot.glassEpoch
            tintColor: Theme.glassHud
            borderColor: Theme.borderHud
            cornerRadius: Theme.radiusDock
            enableShadow: true
            enableHighlight: true
            shadowOffsetY: Theme.isDark ? 8.0 : 5.0
            shadowBlur: Theme.isDark ? 18.0 : 14.0
            blurMax: Theme.glassChromeBlurMax
            blurStrength: Theme.glassChromeBlurStrength
            blurMultiplier: Theme.glassChromeBlurMultiplier
            backdropCaptureScale: Theme.glassChromeCaptureScale
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
        }

        RowLayout {
            id: barRow
            anchors.centerIn: parent
            spacing: 4

            MButton {
                //: 白板工具条按钮：新建一个小画板（可以把图片和文字框在一起的分组框）
                text: qsTr("小画板")
                compact: true
                pill: true
                variant: "ghost"
                enabled: !LibraryController.readOnly
                onClicked: barRoot.addFrameRequested()
            }

            MButton {
                //: 白板工具条按钮：新建一个文字节点
                text: qsTr("文字")
                compact: true
                pill: true
                variant: "ghost"
                enabled: !LibraryController.readOnly
                onClicked: barRoot.addTextRequested()
            }

            MButton {
                text: barRoot.drawerOpen ? qsTr("收起素材") : qsTr("素材库")
                compact: true
                pill: true
                variant: "ghost"
                active: barRoot.drawerOpen
                enabled: !LibraryController.readOnly
                onClicked: barRoot.toggleDrawerRequested()
            }

            Rectangle { implicitWidth: 1; implicitHeight: 16; color: Theme.borderSubtle }

            MButton {
                //: 白板工具条按钮，点击展开对齐方式子菜单；▾ 是下拉箭头
                text: qsTr("对齐 ▾")
                compact: true
                pill: true
                variant: "ghost"
                active: barRoot.openMenu === "align"
                enabled: BoardController.selectedCount >= 2 && !LibraryController.readOnly
                onClicked: barRoot.openMenu = (barRoot.openMenu === "align" ? "" : "align")
            }

            MButton {
                //: 白板工具条按钮，点击展开「统一宽度 / 高度 / 面积 / 比例」子菜单；▾ 是下拉箭头
                text: qsTr("规格化 ▾")
                compact: true
                pill: true
                variant: "ghost"
                active: barRoot.openMenu === "normalize"
                enabled: BoardController.selectedCount >= 1 && !LibraryController.readOnly
                onClicked: barRoot.openMenu = (barRoot.openMenu === "normalize" ? "" : "normalize")
            }

            MIconButton {
                iconName: "layer-top"
                tooltipText: qsTr("置顶图层（上移一层：%1）").arg(String(ShortcutRegistry.formatDisplay(ShortcutRegistry.seqBoardLayerUp)))
                buttonSize: 28
                iconSize: 15
                circular: true
                enabled: BoardController.selectedCount >= 1 && !LibraryController.readOnly
                onClicked: BoardController.bringSelectedToFront()
            }

            MIconButton {
                iconName: "layer-bottom"
                tooltipText: qsTr("置底图层（下移一层：%1）").arg(String(ShortcutRegistry.formatDisplay(ShortcutRegistry.seqBoardLayerDown)))
                buttonSize: 28
                iconSize: 15
                circular: true
                enabled: BoardController.selectedCount >= 1 && !LibraryController.readOnly
                onClicked: BoardController.sendSelectedToBack()
            }

            MIconButton {
                iconName: "trash"
                danger: true
                tooltipText: qsTr("删除 (%1)").arg(String(ShortcutRegistry.formatDisplay(ShortcutRegistry.seqDelete)))
                buttonSize: 28
                iconSize: 15
                circular: true
                enabled: BoardController.selectedCount >= 1 && !LibraryController.readOnly
                onClicked: BoardController.deleteSelectedNodes()
            }

            Rectangle { implicitWidth: 1; implicitHeight: 16; color: Theme.borderSubtle }

            MIconButton {
                iconName: "undo"
                tooltipText: qsTr("撤销 (%1)").arg(String(ShortcutRegistry.formatDisplay(ShortcutRegistry.seqBoardUndo)))
                buttonSize: 28
                iconSize: 15
                circular: true
                enabled: BoardController.canUndo && !LibraryController.readOnly
                onClicked: BoardController.undo()
            }

            MIconButton {
                iconName: "redo"
                tooltipText: qsTr("重做 (%1)").arg(String(ShortcutRegistry.formatDisplay(ShortcutRegistry.seqBoardRedo)))
                buttonSize: 28
                iconSize: 15
                circular: true
                enabled: BoardController.canRedo && !LibraryController.readOnly
                onClicked: BoardController.redo()
            }

            MButton {
                text: barRoot.bgLabel()
                compact: true
                pill: true
                variant: "ghost"
                enabled: !LibraryController.readOnly
                onClicked: BoardController.cycleBgStyle()
            }

            MButton {
                id: zoomResetBtn
                text: Math.round(barRoot.canvasZoom * 100) + "%"
                compact: true
                pill: true
                variant: "ghost"
                onClicked: barRoot.resetViewportRequested()
                MTooltip { visible: zoomResetBtn.hovered; text: qsTr("重置白板视图与缩放 (100%)") }
            }

            MIconButton {
                visible: !barRoot.inDetachedWindow
                iconName: "external"
                //: 白板工具条按钮提示：把白板拆到一个独立窗口里显示
                tooltipText: qsTr("独立窗口")
                buttonSize: 28
                iconSize: 14
                circular: true
                onClicked: barRoot.detachWindowRequested()
            }

            MButton {
                //: 白板工具条按钮：导出当前白板
                text: qsTr("导出")
                compact: true
                pill: true
                variant: "primary"
                onClicked: barRoot.exportRequested()
            }
        }
    }

    // 二级子菜单磨砂胶囊（对齐 / 规格化，丝滑展开）
    Item {
        id: subCapsule
        readonly property bool menuOpen: barRoot.openMenu.length > 0
        readonly property bool transformSettled: menuOpen && scale >= 0.999 && Math.abs(subTranslate.y) < 0.5
        visible: menuOpen || opacity > 0.01
        enabled: menuOpen
        opacity: menuOpen ? 1.0 : 0.0
        scale: menuOpen ? 1.0 : 0.96
        transform: Translate {
            id: subTranslate
            y: subCapsule.menuOpen ? 0 : -6
            Behavior on y { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutQuart } }
        }
        Behavior on opacity { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutQuart } }

        anchors.top: mainCapsule.bottom
        anchors.topMargin: 6
        anchors.horizontalCenter: parent.horizontalCenter
        implicitWidth: subRow.implicitWidth + 18
        implicitHeight: 36
        width: implicitWidth
        height: implicitHeight

        GlassSurface {
            objectName: "boardToolbarSubGlass"
            anchors.fill: parent
            backdropSource: barRoot.backdropSource
            enableBackdropBlur: barRoot.backdropSource !== null
            liveBackdrop: true
            throttleActive: barRoot.throttleActive
            captureEpoch: barRoot.glassEpoch + (subCapsule.transformSettled ? 1 : 0)
            tintColor: Theme.glassPopover
            luminosityOpacity: Theme.glassPopoverLuminosity
            borderColor: Theme.borderHud
            cornerRadius: 18
            enableShadow: true
            enableHighlight: true
            shadowOffsetY: Theme.isDark ? 6.0 : 4.0
            shadowBlur: Theme.isDark ? 16.0 : 12.0
        }

        MouseArea {
            anchors.fill: parent
            enabled: subCapsule.menuOpen
            acceptedButtons: Qt.AllButtons
        }

        RowLayout {
            id: subRow
            anchors.centerIn: parent
            spacing: 3

            Repeater {
                model: barRoot.openMenu === "align"
                    ? [
                        { op: "left", label: qsTr("左对齐") },
                        { op: "centerX", label: qsTr("水平居中") },
                        { op: "right", label: qsTr("右对齐") },
                        { op: "top", label: qsTr("顶对齐") },
                        { op: "centerY", label: qsTr("垂直居中") },
                        { op: "bottom", label: qsTr("底对齐") },
                        { op: "distributeH", label: qsTr("水平等距") },
                        { op: "distributeV", label: qsTr("垂直等距") }
                    ]
                    : [
                        { op: "same_width", label: qsTr("统一宽度") },
                        { op: "same_height", label: qsTr("统一高度") },
                        { op: "same_area", label: qsTr("统一面积") },
                        { op: "same_scale", label: qsTr("统一比例") }
                    ]
                delegate: MButton {
                    id: subBtn
                    required property var modelData
                    text: String(subBtn.modelData.label)
                    compact: true
                    pill: true
                    variant: "ghost"
                    onClicked: {
                        if (barRoot.openMenu === "align") {
                            BoardController.alignSelected(String(subBtn.modelData.op))
                        } else {
                            BoardController.normalizeSelected(String(subBtn.modelData.op), 0)
                        }
                        barRoot.openMenu = ""
                    }
                }
            }
        }
    }
}
