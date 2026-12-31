// LightboxCropSearchOverlay.qml — E2 灯箱交互式框选局部搜图覆盖层 + 相似素材结果抽屉
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import MiaoPic

Item {
    id: cropRoot

    property bool active: false
    property string assetId: ""
    property real frameX: 0
    property real frameY: 0
    property real frameW: 0
    property real frameH: 0
    property int rotationDeg: 0
    property bool mirrorX: false
    property bool mirrorY: false

    // 归一化裁剪框（相对于 imageFrame）
    property real normX: 0.25
    property real normY: 0.25
    property real normW: 0.50
    property real normH: 0.50
    property bool hasSelection: false
    property bool dragging: false

    signal requestLocateAsset(string assetId)
    signal requestCloseMode()

    onActiveChanged: {
        if (!active) {
            hasSelection = false
            dragging = false
            AiMcpController.clearCropSearchResults()
        }
    }

    onAssetIdChanged: {
        hasSelection = false
        dragging = false
        AiMcpController.clearCropSearchResults()
    }

    function mapScreenNormToSource(nx: real, ny: real): var {
        const rot = ((cropRoot.rotationDeg % 360) + 360) % 360
        const ox = nx - 0.5
        const oy = ny - 0.5
        let rx = ox, ry = oy
        if (rot === 90) { rx = oy; ry = -ox }
        else if (rot === 180) { rx = -ox; ry = -oy }
        else if (rot === 270) { rx = -oy; ry = ox }
        const ux = Math.max(0.0, Math.min(1.0, (cropRoot.mirrorX ? -rx : rx) + 0.5))
        const uy = Math.max(0.0, Math.min(1.0, (cropRoot.mirrorY ? -ry : ry) + 0.5))
        return [ux, uy]
    }

    function triggerSearch(): void {
        if (cropRoot.assetId.length === 0 || !cropRoot.hasSelection) return
        const p0 = cropRoot.mapScreenNormToSource(cropRoot.normX, cropRoot.normY)
        const p1 = cropRoot.mapScreenNormToSource(cropRoot.normX + cropRoot.normW, cropRoot.normY + cropRoot.normH)
        const sx = Math.min(p0[0], p1[0])
        const sy = Math.min(p0[1], p1[1])
        const sw = Math.max(0.02, Math.abs(p1[0] - p0[0]))
        const sh = Math.max(0.02, Math.abs(p1[1] - p0[1]))
        AiMcpController.runCropVisualSearch(
            cropRoot.assetId,
            sx,
            sy,
            Math.min(1.0 - sx, sw),
            Math.min(1.0 - sy, sh),
            ""
        )
    }

    // 1. 图片区域上的交互式框选画布
    Item {
        id: boxCanvas
        visible: cropRoot.active && cropRoot.frameW > 2 && cropRoot.frameH > 2
        x: cropRoot.frameX
        y: cropRoot.frameY
        width: cropRoot.frameW
        height: cropRoot.frameH
        z: 1

        // 半透明四边遮罩（高亮选框内部）
        readonly property real selPxX: cropRoot.normX * width
        readonly property real selPxY: cropRoot.normY * height
        readonly property real selPxW: cropRoot.normW * width
        readonly property real selPxH: cropRoot.normH * height

        Rectangle {
            visible: cropRoot.hasSelection
            x: 0; y: 0; width: parent.width; height: Math.max(0, boxCanvas.selPxY)
            color: Theme.cropMaskScrim
        }
        Rectangle {
            visible: cropRoot.hasSelection
            x: 0; y: boxCanvas.selPxY + boxCanvas.selPxH
            width: parent.width; height: Math.max(0, parent.height - (boxCanvas.selPxY + boxCanvas.selPxH))
            color: Theme.cropMaskScrim
        }
        Rectangle {
            visible: cropRoot.hasSelection
            x: 0; y: boxCanvas.selPxY
            width: Math.max(0, boxCanvas.selPxX); height: boxCanvas.selPxH
            color: Theme.cropMaskScrim
        }
        Rectangle {
            visible: cropRoot.hasSelection
            x: boxCanvas.selPxX + boxCanvas.selPxW; y: boxCanvas.selPxY
            width: Math.max(0, parent.width - (boxCanvas.selPxX + boxCanvas.selPxW)); height: boxCanvas.selPxH
            color: Theme.cropMaskScrim
        }

        // 未框选时的温和引导提示
        Rectangle {
            visible: !cropRoot.hasSelection
            anchors.centerIn: parent
            width: hintLbl.implicitWidth + 28
            height: 36
            radius: Math.round(height * 0.5)
            color: Theme.glassHud
            border.width: 1
            border.color: Theme.accentRing
            MText {
                id: hintLbl
                anchors.centerIn: parent
                text: qsTr("在画面上按住拖拽框选局部材质 / 光影 / 构图，松手即搜相似素材")
                color: Theme.textPrimary
                fontSize: Theme.fontSizeSm
            }
        }

        // 选框边框与四角标识（对齐 Atelier 强调色）
        Rectangle {
            visible: cropRoot.hasSelection
            x: boxCanvas.selPxX
            y: boxCanvas.selPxY
            width: Math.max(8, boxCanvas.selPxW)
            height: Math.max(8, boxCanvas.selPxH)
            color: Theme.accentSoft
            border.width: 2
            border.color: Theme.accent
            radius: 2

            Rectangle { anchors { left: parent.left; top: parent.top; margins: -3 } width: 8; height: 8; radius: 2; color: Theme.accent }
            Rectangle { anchors { right: parent.right; top: parent.top; margins: -3 } width: 8; height: 8; radius: 2; color: Theme.accent }
            Rectangle { anchors { left: parent.left; bottom: parent.bottom; margins: -3 } width: 8; height: 8; radius: 2; color: Theme.accent }
            Rectangle { anchors { right: parent.right; bottom: parent.bottom; margins: -3 } width: 8; height: 8; radius: 2; color: Theme.accent }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.CrossCursor
            acceptedButtons: Qt.LeftButton
            property real startX: 0
            property real startY: 0

            onPressed: (m) => {
                startX = Math.max(0, Math.min(parent.width, m.x))
                startY = Math.max(0, Math.min(parent.height, m.y))
                cropRoot.dragging = true
                cropRoot.hasSelection = true
                cropRoot.normX = startX / Math.max(1, parent.width)
                cropRoot.normY = startY / Math.max(1, parent.height)
                cropRoot.normW = 0.02
                cropRoot.normH = 0.02
            }
            onPositionChanged: (m) => {
                if (!pressed) return
                const curX = Math.max(0, Math.min(parent.width, m.x))
                const curY = Math.max(0, Math.min(parent.height, m.y))
                const x0 = Math.min(startX, curX)
                const y0 = Math.min(startY, curY)
                const w = Math.max(12, Math.abs(curX - startX))
                const h = Math.max(12, Math.abs(curY - startY))
                cropRoot.normX = x0 / Math.max(1, parent.width)
                cropRoot.normY = y0 / Math.max(1, parent.height)
                cropRoot.normW = Math.min(1.0 - cropRoot.normX, w / Math.max(1, parent.width))
                cropRoot.normH = Math.min(1.0 - cropRoot.normY, h / Math.max(1, parent.height))
            }
            onReleased: {
                cropRoot.dragging = false
                if (cropRoot.normW >= 0.02 && cropRoot.normH >= 0.02) {
                    cropRoot.triggerSearch()
                }
            }
        }
    }

    // 2. 右侧相似匹配结果悬浮抽屉（自动避让已展开的属性检查器）
    GlassSurface {
        id: resultPanel
        visible: cropRoot.active && (AiMcpController.cropSearching || AiMcpController.cropSearchHits.length > 0 || (cropRoot.hasSelection && AiMcpController.cropSearchTotalIndexed === 0))
        anchors {
            right: parent.right
            rightMargin: AppShellController.inspectorOpen ? (Theme.inspectorWidth + 24) : 18
            top: parent.top
            topMargin: 18
            bottom: parent.bottom
            bottomMargin: 92
        }
        Behavior on anchors.rightMargin { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutQuart } }
        width: 300
        z: 5
        cornerRadius: Theme.radiusCard
        tintColor: Theme.glassHud
        borderColor: Theme.borderHud
        enableShadow: true

        ColumnLayout {
            anchors { fill: parent; margins: 12 }
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                MText {
                    Layout.fillWidth: true
                    text: AiMcpController.cropSearching
                        ? qsTr("正在计算局部视觉特征...")
                        : qsTr("局部相似结果 (%1)").arg(String(AiMcpController.cropSearchHits.length))
                    color: Theme.textEmphasis
                    fontSize: Theme.fontSizeSm
                    fontWeight: Theme.weightEmphasis
                    elideRight: true
                }
                MButton {
                    //: 灯箱「框选局部搜图」结果面板的按钮：用当前选框重新搜索一次
                    text: qsTr("重搜")
                    compact: true
                    enabled: cropRoot.hasSelection && !AiMcpController.cropSearching
                    onClicked: cropRoot.triggerSearch()
                }
                MButton {
                    //: 灯箱「框选局部搜图」结果面板的按钮：退出框选搜图模式（不是退出程序）
                    text: qsTr("退出")
                    compact: true
                    onClicked: cropRoot.requestCloseMode()
                }
            }

            MText {
                visible: AiMcpController.cropSearchEngine.length > 0
                Layout.fillWidth: true
                text: qsTr("引擎：%1").arg(String(AiMcpController.cropSearchEngine))
                    + " · " + qsTr("视觉索引库 %n 项", "", AiMcpController.cropSearchTotalIndexed)
                color: Theme.textMuted
                fontSize: Theme.fontSizeXs
                elideRight: true
            }

            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderSubtle }

            // 视觉索引为空时的引导卡片
            ColumnLayout {
                visible: !AiMcpController.cropSearching && AiMcpController.cropSearchHits.length === 0
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 10

                Item { Layout.fillHeight: true }
                MText {
                    Layout.fillWidth: true
                    text: AiMcpController.cropSearchTotalIndexed === 0
                        ? qsTr("当前素材库尚未构建本地视觉向量索引，构建后即可毫秒级框选搜图。")
                        : qsTr("当前区域未匹配到相似素材，可尝试框选更大的视觉主体。")
                    color: Theme.textSecondary
                    fontSize: Theme.fontSizeXs
                    wrap: true
                    horizontalAlignment: Text.AlignHCenter
                }
                MButton {
                    visible: AiMcpController.cropSearchTotalIndexed === 0 && !LibraryController.readOnly
                    Layout.alignment: Qt.AlignHCenter
                    text: AiMcpController.aiTaskRunning ? qsTr("正在构建索引...") : qsTr("立即构建本地视觉索引")
                    variant: "primary"
                    compact: true
                    enabled: !AiMcpController.aiTaskRunning
                    onClicked: AiMcpController.buildVisualIndex([])
                }
                Item { Layout.fillHeight: true }
            }

            // 结果网格列表
            GridView {
                visible: !AiMcpController.cropSearching && AiMcpController.cropSearchHits.length > 0
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                cellWidth: Math.floor(width / 2)
                cellHeight: 142
                model: AiMcpController.cropSearchHits
                ScrollBar.vertical: MScrollBar {}

                delegate: Item {
                    id: hitWrap
                    required property var modelData
                    readonly property var card: modelData.card || ({})
                    readonly property string hitId: card.id ? String(card.id) : ""
                    readonly property int pct: Math.round(Math.max(0, Math.min(1, Number(modelData.score || 0))) * 100)

                    width: GridView.view.cellWidth
                    height: GridView.view.cellHeight

                    Rectangle {
                        anchors { fill: parent; margins: 4 }
                        radius: Theme.radiusSm
                        color: Theme.bgCard
                        border.width: 1
                        border.color: hitMouse.containsMouse ? Theme.accentRing : Theme.borderSubtle

                        ColumnLayout {
                            anchors { fill: parent; margins: 5 }
                            spacing: 4

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: Theme.radiusXs
                                color: Theme.bgCardMedia
                                clip: true

                                Image {
                                    anchors.fill: parent
                                    asynchronous: true
                                    cache: false
                                    fillMode: Image.PreserveAspectCrop
                                    source: hitWrap.hitId.length > 0
                                        ? ("image://miaopic-thumb/asset/" + hitWrap.hitId + "?edge=384&prio=med")
                                        : ""
                                }

                                Rectangle {
                                    anchors { right: parent.right; top: parent.top; margins: 4 }
                                    width: pctLbl.implicitWidth + 8
                                    height: 18
                                    radius: Theme.radiusXs
                                    color: Theme.glassBadge
                                    MText {
                                        id: pctLbl
                                        anchors.centerIn: parent
                                        text: hitWrap.pct + "%"
                                        color: Theme.accentText
                                        fontFamily: Theme.fontMono
                                        tabularNums: true
                                        fontSize: Theme.fontSize2xs
                                        fontWeight: Theme.weightEmphasis
                                    }
                                }
                            }

                            MText {
                                Layout.fillWidth: true
                                text: String(hitWrap.card.fileName || "")
                                color: Theme.textBody
                                fontSize: Theme.fontSize2xs
                                elideRight: true
                            }
                        }

                        MouseArea {
                            id: hitMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (hitWrap.hitId.length > 0) {
                                    cropRoot.requestLocateAsset(hitWrap.hitId)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
