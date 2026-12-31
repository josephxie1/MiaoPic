pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import MiaoPic

Item {
    id: barRoot

    property bool visibleBar: true
    property int currentIndex: 0
    property int totalCount: 0
    property string assetId: ""
    property string assetExt: ""
    property string fileName: ""
    property string dimensions: "—"
    property int zoomPercent: 100
    property bool isFitMode: true
    property bool lockZoom: false
    property int bgMode: 0
    property bool mirrorX: false
    property bool grayscaleMode: false
    property int gridMode: 0
    property bool eyedropperMode: false
    property bool annotateMode: false
    property bool cropSearchMode: false
    property int pinCount: 0
    property bool slideshowActive: false
    property bool filmstripOpen: false
    property bool isOffline: false

    readonly property bool popupOpen: previewPluginPopup.opened || previewPluginPopup.visible
    readonly property bool hovered: barHover.hovered || barRoot.popupOpen
    readonly property var pluginActions: {
        const _dep = PluginController.plugins
        return PluginController.previewBarActionsFor(barRoot.assetExt)
    }

    signal prevClicked()
    signal nextClicked()
    signal fitClicked()
    signal actualSizeClicked()
    signal toggleLockZoom()
    signal cycleBg()
    signal toggleMirror()
    signal rotateCwClicked()
    signal toggleGrayscale()
    signal cycleGrid()
    signal toggleEyedropper()
    signal toggleAnnotate()
    signal toggleCropSearch()
    signal toggleSlideshow()
    signal toggleFilmstrip()
    signal closeClicked()

    readonly property var gridLabels: [
        //: 灯箱底栏「构图参考线」按钮在未开启参考线时显示的名称
        qsTr("构图"),
        //: 构图参考线样式：三分法
        qsTr("三分"),
        //: 构图参考线样式：黄金分割
        qsTr("黄金"),
        //: 构图参考线样式：中心十字加对角线
        qsTr("对角"),
        "4×4"
    ]
    readonly property var bgLabels: [
        //: 灯箱看图背景：深色底
        qsTr("暗底"),
        //: 灯箱看图背景：中性灰底
        qsTr("中灰"),
        //: 灯箱看图背景：浅色底
        qsTr("亮底"),
        //: 灯箱看图背景：透明（棋盘格）底
        qsTr("透明")
    ]
    //: 灯箱底栏「构图参考线」按钮在未开启参考线时显示的名称
    function gridLabel(mode: int): string { return gridLabels[mode] || qsTr("构图") }
    //: 灯箱看图背景：深色底
    function bgLabel(mode: int): string { return bgLabels[mode] || qsTr("暗底") }

    property real maxAvailableWidth: 1320

    implicitWidth: capsule.implicitWidth
    implicitHeight: capsule.implicitHeight
    opacity: barRoot.visibleBar ? 1.0 : 0.0
    transform: Translate {
        y: barRoot.visibleBar ? 0 : 14
        Behavior on y { NumberAnimation { duration: barRoot.visibleBar ? Theme.animFast : Theme.animExit; easing.type: Easing.OutQuart } }
    }
    Behavior on opacity { NumberAnimation { duration: barRoot.visibleBar ? Theme.animFast : Theme.animExit; easing.type: Easing.OutCubic } }

    Item {
        id: capsule
        visible: barRoot.opacity > 0.01
        enabled: barRoot.visibleBar
        implicitWidth: Math.min(Math.max(360, barRoot.maxAvailableWidth), Math.min(1320, barRow.implicitWidth + 24))
        implicitHeight: Theme.dockHeight

        GlassSurface {
            anchors.fill: parent
            enableBackdropBlur: false
            tintColor: Theme.glassHud
            borderColor: Theme.borderHud
            cornerRadius: Theme.radiusDock
            enableShadow: true
            enableHighlight: true
            shadowOffsetY: Theme.isDark ? 10 : 6
            shadowBlur: Theme.isDark ? 22 : 16
        }

        HoverHandler { id: barHover }

        Flickable {
            id: barFlick
            anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
            contentWidth: barRow.implicitWidth
            contentHeight: height
            clip: true
            interactive: contentWidth > width + 2
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.HorizontalFlick

            WheelHandler {
                enabled: barFlick.contentWidth > barFlick.width + 2
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: (ev) => {
                    const delta = ev.angleDelta.x !== 0 ? ev.angleDelta.x : ev.angleDelta.y
                    const maxX = Math.max(0, barFlick.contentWidth - barFlick.width)
                    barFlick.contentX = Math.max(0, Math.min(maxX, barFlick.contentX - delta * 0.5))
                    ev.accepted = true
                }
            }

            RowLayout {
                id: barRow
                height: parent.height
                spacing: 8

                // 左段：索引 + 文件名 + 规格 + 缩放比（等宽数字防抖动）
                RowLayout {
                    spacing: 6
                    MPill { label: (barRoot.totalCount > 0 ? (barRoot.currentIndex + 1) : 0) + " / " + barRoot.totalCount; active: true; interactive: false; monospace: true }
                    MText { Layout.maximumWidth: 140; text: barRoot.fileName; color: Theme.textPrimary; fontSize: Theme.fontSizeXs; fontWeight: Theme.weightEmphasis; elideRight: true }
                    MText { text: barRoot.dimensions; color: Theme.textMuted; fontFamily: Theme.fontMono; tabularNums: true; fontSize: Theme.fontSizeXs }
                    //: 灯箱缩放状态：当前是「适应窗口」模式，%1 是缩放百分比的数值
                    MPill { label: barRoot.isFitMode ? qsTr("适应 %1%").arg(String(barRoot.zoomPercent)) : (barRoot.zoomPercent + "%"); active: !barRoot.isFitMode; interactive: false; monospace: true }
                }

            Rectangle { implicitWidth: 1; implicitHeight: 16; color: Theme.borderSubtle }

            // 中段：查看与创作工具
            RowLayout {
                spacing: 2

                MIconButton { iconName: "chevron-left"; tooltipText: qsTr("上一张 (←)"); buttonSize: 28; circular: true; enabled: barRoot.currentIndex > 0; onClicked: barRoot.prevClicked() }
                MIconButton { iconName: "chevron-right"; tooltipText: qsTr("下一张 (→)"); buttonSize: 28; circular: true; enabled: barRoot.currentIndex + 1 < barRoot.totalCount; onClicked: barRoot.nextClicked() }
                //: 灯箱底栏按钮：把图片缩放到适应窗口大小
                MButton { text: qsTr("适应"); compact: true; pill: true; variant: "ghost"; active: barRoot.isFitMode; onClicked: barRoot.fitClicked() }
                MButton { text: "100%"; compact: true; pill: true; variant: "ghost"; active: !barRoot.isFitMode; onClicked: barRoot.actualSizeClicked() }
                MIconButton { iconName: "lock"; tooltipText: qsTr("锁定缩放 (L)"); buttonSize: 28; circular: true; active: barRoot.lockZoom; onClicked: barRoot.toggleLockZoom() }
                MButton { text: barRoot.bgLabel(barRoot.bgMode); compact: true; pill: true; variant: "ghost"; onClicked: barRoot.cycleBg() }
                MIconButton { iconName: "flip-h"; tooltipText: qsTr("水平翻转 (H)"); buttonSize: 28; circular: true; active: barRoot.mirrorX; onClicked: barRoot.toggleMirror() }
                MIconButton { iconName: "rotate-cw"; tooltipText: qsTr("顺时针旋转 90° (R)"); buttonSize: 28; circular: true; onClicked: barRoot.rotateCwClicked() }
                //: 灯箱底栏按钮：切换灰度（去色）预览
                MButton { text: qsTr("灰阶"); compact: true; pill: true; variant: "ghost"; active: barRoot.grayscaleMode; onClicked: barRoot.toggleGrayscale() }
                MButton { text: barRoot.gridLabel(barRoot.gridMode); compact: true; pill: true; variant: "ghost"; active: barRoot.gridMode > 0; onClicked: barRoot.cycleGrid() }
                //: 灯箱底栏按钮：像素吸管取色工具
                MButton { text: qsTr("吸管"); compact: true; pill: true; variant: "ghost"; active: barRoot.eyedropperMode; onClicked: barRoot.toggleEyedropper() }
                //: 灯箱底栏按钮：图钉批注工具（在图片上钉一个位置写批注）；%1 是当前图片已有的批注数
                MButton { text: barRoot.pinCount > 0 ? qsTr("图钉 %1").arg(String(barRoot.pinCount)) : qsTr("图钉"); compact: true; pill: true; variant: "ghost"; active: barRoot.annotateMode; onClicked: barRoot.toggleAnnotate() }
                //: 灯箱底栏按钮：框选图片的一部分做以图搜图
                MButton { text: qsTr("局部搜图"); compact: true; pill: true; variant: "ghost"; active: barRoot.cropSearchMode; enabled: !barRoot.isOffline; onClicked: barRoot.toggleCropSearch() }
                MIconButton { iconName: barRoot.slideshowActive ? "pause" : "play"; tooltipText: qsTr("幻灯片 (P)"); buttonSize: 28; circular: true; active: barRoot.slideshowActive; onClicked: barRoot.toggleSlideshow() }
                MIconButton { iconName: "filmstrip"; /*: 灯箱底部的缩略图横条（filmstrip），括号里是快捷键 */ tooltipText: qsTr("底片条 (F)"); buttonSize: 28; circular: true; active: barRoot.filmstripOpen; onClicked: barRoot.toggleFilmstrip() }
            }

            Rectangle { implicitWidth: 1; implicitHeight: 16; color: Theme.borderSubtle }

            // 右段：流转 + 详情 + 关闭
            RowLayout {
                spacing: 3

                MIconButton {
                    iconName: "copy"; tooltipText: qsTr("复制图像 (Ctrl+C)"); buttonSize: 28; circular: true
                    enabled: !barRoot.isOffline && barRoot.assetId.length > 0 && !TransferController.busyCopy
                    onClicked: TransferController.copyBitmapToClipboard(barRoot.assetId)
                }

                Rectangle {
                    id: dragOutPill
                    implicitWidth: dragInnerRow.implicitWidth + 14; implicitHeight: 26; radius: Math.round(implicitHeight * 0.5)
                    color: dragMouse.pressed ? Theme.bgPressed : (dragMouse.containsMouse ? Theme.bgHover : Theme.bgChip)
                    opacity: barRoot.isOffline ? Theme.disabledOpacity : 1.0
                    scale: (dragMouse.pressed && !barRoot.isOffline) ? 0.96 : 1.0
                    Behavior on color { ColorAnimation { duration: Theme.animMicro } }
                    Behavior on scale { NumberAnimation { duration: Theme.animInstant; easing.type: Easing.OutCubic } }

                    RowLayout {
                        id: dragInnerRow
                        anchors.centerIn: parent
                        spacing: 4
                        MIcon { Layout.alignment: Qt.AlignVCenter; name: "external"; size: 11; color: dragMouse.containsMouse ? Theme.textPrimary : Theme.textSecondary }
                        MText { Layout.alignment: Qt.AlignVCenter; /*: 灯箱底栏的拖拽手柄：按住它可以把原图拖到其他应用 */ text: qsTr("拖出"); color: dragMouse.containsMouse ? Theme.textPrimary : Theme.textBody; fontSize: Theme.fontSizeXs }
                    }

                    MouseArea {
                        id: dragMouse
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.OpenHandCursor
                        enabled: !barRoot.isOffline && barRoot.assetId.length > 0
                        property real startX: 0; property real startY: 0; property bool dragged: false
                        onPressed: (m) => { startX = m.x; startY = m.y; dragged = false }
                        onPositionChanged: (m) => {
                            if (!pressed || dragged) return
                            if (Math.abs(m.x - startX) >= 4 || Math.abs(m.y - startY) >= 4) {
                                dragged = true
                                TransferController.startExternalFileDrag([barRoot.assetId], dragOutPill)
                            }
                        }
                        onClicked: AppShellController.showToast(qsTr("按住「拖出」可将原图拖到其他应用"), "info")
                    }
                }

                MIconButton {
                    iconName: "folder"; iconSize: 14; tooltipText: qsTr("在文件夹中显示"); buttonSize: 28; circular: true
                    enabled: !barRoot.isOffline && barRoot.assetId.length > 0
                    onClicked: TransferController.revealInExplorer(barRoot.assetId)
                }
                MIconButton {
                    iconName: "external"; iconSize: 13; tooltipText: qsTr("默认应用打开"); buttonSize: 28; circular: true
                    enabled: !barRoot.isOffline && barRoot.assetId.length > 0
                    onClicked: TransferController.openWithDefaultApp(barRoot.assetId)
                }

                MButton {
                    id: previewPluginBtn
                    visible: barRoot.pluginActions.length > 0
                    text: PluginController.running ? qsTr("运行中…") : qsTr("插件")
                    compact: true; pill: true; variant: "ghost"; active: previewPluginPopup.opened
                    enabled: !barRoot.isOffline && barRoot.assetId.length > 0 && !PluginController.running
                    onClicked: {
                        if (barRoot.pluginActions.length === 1) {
                            const act = barRoot.pluginActions[0]
                            PluginController.runAction(String(act.pluginId), String(act.id), [barRoot.assetId], ({}), "previewBar")
                        } else {
                            previewPluginPopup.opened ? previewPluginPopup.close() : previewPluginPopup.open()
                        }
                    }

                    Popup {
                        id: previewPluginPopup
                        x: Math.round((previewPluginBtn.width - width) * 0.5)
                        y: -implicitHeight - 10
                        width: 210; padding: 5; modal: false; focus: true; popupType: Popup.Item
                        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent

                        background: GlassSurface {
                            enableBackdropBlur: false
                            tintColor: Theme.bgPopover; borderColor: Theme.borderHud
                            cornerRadius: Theme.radiusMd; enableShadow: true; enableHighlight: true
                        }

                        contentItem: ColumnLayout {
                            spacing: 2
                            Repeater {
                                model: barRoot.pluginActions
                                delegate: Rectangle {
                                    id: pActRow
                                    required property var modelData
                                    Layout.fillWidth: true; implicitHeight: 28; radius: Theme.radiusSm
                                    color: pActMouse.pressed ? Theme.bgPressed : (pActMouse.containsMouse ? Theme.bgHover : "transparent")
                                    Behavior on color { ColorAnimation { duration: Theme.animMicro } }

                                    MText {
                                        anchors { verticalCenter: parent.verticalCenter; left: parent.left; right: parent.right; leftMargin: 8; rightMargin: 8 }
                                        text: String(pActRow.modelData.title)
                                        color: Theme.textBody; fontSize: Theme.fontSizeXs; elideRight: true
                                    }
                                    MouseArea {
                                        id: pActMouse
                                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            previewPluginPopup.close()
                                            PluginController.runAction(String(pActRow.modelData.pluginId), String(pActRow.modelData.id), [barRoot.assetId], ({}), "previewBar")
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                MIconButton {
                    iconName: "info"; tooltipText: qsTr("详情 (I)"); buttonSize: 28; circular: true
                    active: AppShellController.inspectorOpen
                    onClicked: AppShellController.toggleInspector()
                }
                MIconButton {
                    iconName: "close"; tooltipText: qsTr("关闭 (Space / Esc)"); buttonSize: 28; circular: true
                    onClicked: barRoot.closeClicked()
                }
            }
            }
        }
    }
}
