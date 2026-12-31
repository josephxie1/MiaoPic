// BoardImageCropOverlay.qml — 白板单图画布内非破坏性裁剪编辑态（仅写入 props_json.crop 归一化坐标）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

Item {
    id: cropRoot

    property string nodeId: ""
    property var nodeMeta: ({})
    property real viewportX: 0.0
    property real viewportY: 0.0
    property real canvasZoom: 1.0

    property real cropX: 0.0
    property real cropY: 0.0
    property real cropW: 1.0
    property real cropH: 1.0
    property real initCropX: 0.0
    property real initCropY: 0.0
    property real initCropW: 1.0
    property real initCropH: 1.0
    property bool initHasCrop: false

    readonly property bool active: nodeId.length > 0
    readonly property real nodeRotation: Number(nodeMeta.rotation || 0)
    readonly property bool flipH: Boolean(nodeMeta.flipH)
    readonly property bool flipV: Boolean(nodeMeta.flipV)
    readonly property real nodeScreenX: viewportX + Number(nodeMeta.wx || 0) * canvasZoom
    readonly property real nodeScreenY: viewportY + Number(nodeMeta.wy || 0) * canvasZoom
    readonly property real nodeScreenW: Math.max(40, Number(nodeMeta.width || 200) * canvasZoom)
    readonly property real nodeScreenH: Math.max(40, Number(nodeMeta.height || 200) * canvasZoom)
    readonly property real natW: Number(nodeMeta.naturalWidth || 0) > 0
        ? Number(nodeMeta.naturalWidth)
        : (baseImg.implicitWidth > 0 ? baseImg.implicitWidth : (baseImg.sourceSize.width > 0 ? baseImg.sourceSize.width : 0))
    readonly property real natH: Number(nodeMeta.naturalHeight || 0) > 0
        ? Number(nodeMeta.naturalHeight)
        : (baseImg.implicitHeight > 0 ? baseImg.implicitHeight : (baseImg.sourceSize.height > 0 ? baseImg.sourceSize.height : 0))

    // 重建未裁剪原图尺寸与居中舞台几何：二次裁剪时按原图真实宽高比还原，绝不把整图挤进旧裁剪框
    readonly property var stageGeom: {
        const rad = cropRoot.nodeRotation * Math.PI / 180.0
        const absCos = Math.abs(Math.cos(rad))
        const absSin = Math.abs(Math.sin(rad))
        const hasNat = cropRoot.natW > 0 && cropRoot.natH > 0
        const natAspect = hasNat ? (cropRoot.natW / cropRoot.natH) : (cropRoot.nodeScreenW / Math.max(1, cropRoot.nodeScreenH))

        let fullW = cropRoot.nodeScreenW
        let fullH = cropRoot.nodeScreenH
        if (cropRoot.initHasCrop) {
            const rawW = cropRoot.nodeScreenW / Math.max(0.05, cropRoot.initCropW)
            const rawH = cropRoot.nodeScreenH / Math.max(0.05, cropRoot.initCropH)
            if (hasNat) {
                const area = rawW * rawH
                fullW = Math.max(40, Math.sqrt(area * natAspect))
                fullH = Math.max(40, fullW / natAspect)
            } else {
                fullW = Math.max(40, rawW)
                fullH = Math.max(40, rawH)
            }
        } else if (hasNat) {
            if (cropRoot.nodeScreenW / cropRoot.nodeScreenH > natAspect) {
                fullH = cropRoot.nodeScreenH
                fullW = fullH * natAspect
            } else {
                fullW = cropRoot.nodeScreenW
                fullH = fullW / natAspect
            }
        }

        // 若未裁剪展开尺寸超出可视舞台，按旋转后 AABB 等比缩小至安全区，确保四角手柄与底部工具条均可操作
        const availW = Math.max(120, cropRoot.width - 64)
        const availH = Math.max(120, cropRoot.height - 120)
        const aabbW0 = fullW * absCos + fullH * absSin
        const aabbH0 = fullW * absSin + fullH * absCos
        let fitScale = 1.0
        if (aabbW0 > availW || aabbH0 > availH) {
            fitScale = Math.min(availW / Math.max(1, aabbW0), availH / Math.max(1, aabbH0))
            fullW *= fitScale
            fullH *= fitScale
        }

        const nodeCx = cropRoot.nodeScreenX + cropRoot.nodeScreenW * 0.5
        const nodeCy = cropRoot.nodeScreenY + cropRoot.nodeScreenH * 0.5
        let stageCx = nodeCx
        let stageCy = nodeCy
        if (cropRoot.initHasCrop) {
            // 将旧裁剪框中心对齐原节点中心（经 flip + rotation 映射到屏幕空间）
            const localOffX = (cropRoot.initCropX + cropRoot.initCropW * 0.5 - 0.5) * fullW * (cropRoot.flipH ? -1 : 1)
            const localOffY = (cropRoot.initCropY + cropRoot.initCropH * 0.5 - 0.5) * fullH * (cropRoot.flipV ? -1 : 1)
            const cosR = Math.cos(rad)
            const sinR = Math.sin(rad)
            stageCx = nodeCx - (localOffX * cosR - localOffY * sinR)
            stageCy = nodeCy - (localOffX * sinR + localOffY * cosR)
        }

        const halfAabbW = (fullW * absCos + fullH * absSin) * 0.5
        const halfAabbH = (fullW * absSin + fullH * absCos) * 0.5
        if (cropRoot.width > 120 && cropRoot.height > 120) {
            const minCx = Math.min(cropRoot.width * 0.5, 32 + halfAabbW)
            const maxCx = Math.max(cropRoot.width * 0.5, cropRoot.width - 32 - halfAabbW)
            const minCy = Math.min(cropRoot.height * 0.5, 32 + halfAabbH)
            const maxCy = Math.max(cropRoot.height * 0.5, cropRoot.height - 76 - halfAabbH)
            stageCx = Math.max(minCx, Math.min(maxCx, stageCx))
            stageCy = Math.max(minCy, Math.min(maxCy, stageCy))
        }

        return {
            x: stageCx - fullW * 0.5,
            y: stageCy - fullH * 0.5,
            w: fullW,
            h: fullH,
            cx: stageCx,
            bottomY: stageCy + halfAabbH
        }
    }

    readonly property real imgX: stageGeom.x
    readonly property real imgY: stageGeom.y
    readonly property real imgW: stageGeom.w
    readonly property real imgH: stageGeom.h
    readonly property real boxX: cropX * imgW
    readonly property real boxY: cropY * imgH
    readonly property real boxW: cropW * imgW
    readonly property real boxH: cropH * imgH
    readonly property bool swapCornerCursors: {
        const rotQuarter = ((Math.round(cropRoot.nodeRotation / 90) % 4) + 4) % 4
        const flippedOdd = cropRoot.flipH !== cropRoot.flipV
        const rotatedOdd = rotQuarter === 1 || rotQuarter === 3
        return flippedOdd !== rotatedOdd
    }

    function beginCrop(nid: string): void {
        const m = BoardController.nodeById(nid)
        if (!m || !m.id || String(m.nodeType) !== "image") return
        cropRoot.nodeMeta = m
        const hasC = Boolean(m.hasCrop)
        cropRoot.initHasCrop = hasC
        cropRoot.initCropX = hasC ? Number(m.cropX) : 0.0
        cropRoot.initCropY = hasC ? Number(m.cropY) : 0.0
        cropRoot.initCropW = hasC ? Number(m.cropW) : 1.0
        cropRoot.initCropH = hasC ? Number(m.cropH) : 1.0
        cropRoot.cropX = cropRoot.initCropX
        cropRoot.cropY = cropRoot.initCropY
        cropRoot.cropW = cropRoot.initCropW
        cropRoot.cropH = cropRoot.initCropH
        cropRoot.nodeId = nid
        cropRoot.forceActiveFocus()
    }

    function applyCrop(): void {
        if (!cropRoot.active) return
        const nid = cropRoot.nodeId
        BoardController.setImageCrop(nid, cropRoot.cropX, cropRoot.cropY, cropRoot.cropW, cropRoot.cropH)
        cropRoot.nodeId = ""
    }

    function cancelCrop(): void {
        if (!cropRoot.active) return
        cropRoot.nodeId = ""
    }

    Connections {
        target: BoardController
        function onBoardStateChanged(): void {
            if (!BoardController.boardOpen && cropRoot.active) {
                cropRoot.cancelCrop()
            }
        }
        function onBoardLoaded(): void {
            if (cropRoot.active) {
                cropRoot.cancelCrop()
            }
        }
        function onNodesChanged(): void {
            if (!cropRoot.active) return
            const m = BoardController.nodeById(cropRoot.nodeId)
            if (!m || !m.id || String(m.nodeType) !== "image") {
                cropRoot.cancelCrop()
            } else {
                cropRoot.nodeMeta = m
            }
        }
        function onActiveImageStateChanged(): void {
            if (!cropRoot.active) return
            const m = BoardController.nodeById(cropRoot.nodeId)
            if (!m || !m.id || String(m.nodeType) !== "image") {
                cropRoot.cancelCrop()
            } else {
                cropRoot.nodeMeta = m
            }
        }
    }

    visible: cropRoot.active
    anchors.fill: parent
    focus: cropRoot.active

    Keys.onReturnPressed: cropRoot.applyCrop()
    Keys.onEnterPressed: cropRoot.applyCrop()
    Keys.onEscapePressed: cropRoot.cancelCrop()

    // 背景点击取消裁剪
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: cropRoot.cancelCrop()
    }

    // 图像编辑容器（外层匹配节点 rotation，内层匹配 flipH/flipV，与 BoardNodeItem 渲染管线 100% 一致）
    Item {
        id: stageOuter
        x: cropRoot.imgX
        y: cropRoot.imgY
        width: cropRoot.imgW
        height: cropRoot.imgH
        rotation: cropRoot.nodeRotation

        Item {
            id: stage
            anchors.fill: parent
            transform: Scale {
                origin.x: stage.width * 0.5
                origin.y: stage.height * 0.5
                xScale: cropRoot.flipH ? -1.0 : 1.0
                yScale: cropRoot.flipV ? -1.0 : 1.0
            }

            // 单次解码完整原图，外部四块暗色遮罩镂空高亮裁剪区（零重复解码）
            Image {
                id: baseImg
                anchors.fill: parent
                asynchronous: true
                cache: false
                smooth: true
                fillMode: Image.Stretch
                source: cropRoot.active ? String(cropRoot.nodeMeta.previewUrl || cropRoot.nodeMeta.thumbUrl || "") : ""
            }

            // 四周暗色镂空遮罩（裁剪框外变暗，框内 100% 原始亮度直出）
            Rectangle { x: 0; y: 0; width: stage.width; height: Math.max(0, cropRoot.boxY); color: "#A8000000" }
            Rectangle { x: 0; y: cropRoot.boxY + cropRoot.boxH; width: stage.width; height: Math.max(0, stage.height - cropRoot.boxY - cropRoot.boxH); color: "#A8000000" }
            Rectangle { x: 0; y: cropRoot.boxY; width: Math.max(0, cropRoot.boxX); height: cropRoot.boxH; color: "#A8000000" }
            Rectangle { x: cropRoot.boxX + cropRoot.boxW; y: cropRoot.boxY; width: Math.max(0, stage.width - cropRoot.boxX - cropRoot.boxW); height: cropRoot.boxH; color: "#A8000000" }

            // 裁剪亮区框（三分构图线 + 拖拽框选）
            Item {
                id: cropBox
                x: cropRoot.boxX
                y: cropRoot.boxY
                width: cropRoot.boxW
                height: cropRoot.boxH

                Rectangle { x: parent.width / 3; y: 0; width: 1; height: parent.height; color: "#55FFFFFF" }
                Rectangle { x: parent.width * 2 / 3; y: 0; width: 1; height: parent.height; color: "#55FFFFFF" }
                Rectangle { x: 0; y: parent.height / 3; width: parent.width; height: 1; color: "#55FFFFFF" }
                Rectangle { x: 0; y: parent.height * 2 / 3; width: parent.width; height: 1; color: "#55FFFFFF" }

                Rectangle {
                    anchors.fill: parent
                    color: "transparent"
                    border.width: 2
                    border.color: Theme.accent
                }

                // 拖拽移动裁剪框（通过 stage.mapFromGlobal 自动逆变换 rotation + flipH/flipV）
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.SizeAllCursor
                    property point startLocal: Qt.point(0, 0)
                    property real sX: 0
                    property real sY: 0
                    onPressed: (m) => {
                        const g = mapToGlobal(m.x, m.y)
                        startLocal = stage.mapFromGlobal(g.x, g.y)
                        sX = cropRoot.cropX
                        sY = cropRoot.cropY
                    }
                    onPositionChanged: (m) => {
                        if (!pressed) return
                        const g = mapToGlobal(m.x, m.y)
                        const curLocal = stage.mapFromGlobal(g.x, g.y)
                        const dx = (curLocal.x - startLocal.x) / Math.max(1, stage.width)
                        const dy = (curLocal.y - startLocal.y) / Math.max(1, stage.height)
                        cropRoot.cropX = Math.max(0.0, Math.min(1.0 - cropRoot.cropW, sX + dx))
                        cropRoot.cropY = Math.max(0.0, Math.min(1.0 - cropRoot.cropH, sY + dy))
                    }
                }
            }

            // 四角裁剪手柄
            Repeater {
                model: [
                    { dir: "nw", cur: Qt.SizeFDiagCursor },
                    { dir: "ne", cur: Qt.SizeBDiagCursor },
                    { dir: "sw", cur: Qt.SizeBDiagCursor },
                    { dir: "se", cur: Qt.SizeFDiagCursor }
                ]
                delegate: Rectangle {
                    id: hRect
                    required property var modelData
                    readonly property string d: String(modelData.dir)
                    width: 12
                    height: 12
                    radius: 2
                    color: Theme.accent
                    border.width: 1.5
                    border.color: Theme.bgCanvas
                    x: (d.indexOf("w") >= 0 ? cropBox.x : (cropBox.x + cropBox.width)) - 6
                    y: (d.indexOf("n") >= 0 ? cropBox.y : (cropBox.y + cropBox.height)) - 6

                    MouseArea {
                        anchors { fill: parent; margins: -4 }
                        cursorShape: {
                            const baseCur = hRect.modelData.cur
                            if (!cropRoot.swapCornerCursors) return baseCur
                            return baseCur === Qt.SizeFDiagCursor ? Qt.SizeBDiagCursor : Qt.SizeFDiagCursor
                        }
                        property point startLocal: Qt.point(0, 0)
                        property real sX: 0; property real sY: 0; property real sW: 1; property real sH: 1
                        onPressed: (m) => {
                            const g = mapToGlobal(m.x, m.y)
                            startLocal = stage.mapFromGlobal(g.x, g.y)
                            sX = cropRoot.cropX; sY = cropRoot.cropY; sW = cropRoot.cropW; sH = cropRoot.cropH
                        }
                        onPositionChanged: (m) => {
                            if (!pressed) return
                            const g = mapToGlobal(m.x, m.y)
                            const curLocal = stage.mapFromGlobal(g.x, g.y)
                            const dx = (curLocal.x - startLocal.x) / Math.max(1, stage.width)
                            const dy = (curLocal.y - startLocal.y) / Math.max(1, stage.height)
                            let nx = sX, ny = sY, nw = sW, nh = sH
                            if (hRect.d.indexOf("w") >= 0) {
                                nx = Math.max(0.0, Math.min(sX + sW - 0.08, sX + dx))
                                nw = sX + sW - nx
                            } else {
                                nw = Math.max(0.08, Math.min(1.0 - sX, sW + dx))
                            }
                            if (hRect.d.indexOf("n") >= 0) {
                                ny = Math.max(0.0, Math.min(sY + sH - 0.08, sY + dy))
                                nh = sY + sH - ny
                            } else {
                                nh = Math.max(0.08, Math.min(1.0 - sY, sH + dy))
                            }
                            cropRoot.cropX = nx; cropRoot.cropY = ny; cropRoot.cropW = nw; cropRoot.cropH = nh
                        }
                    }
                }
            }
        }
    }

    // 底部确认/重置/取消悬浮胶囊
    Rectangle {
        x: Math.max(12, Math.min(cropRoot.width - width - 12, cropRoot.stageGeom.cx - width * 0.5))
        y: Math.max(12, Math.min(cropRoot.height - height - 16, cropRoot.stageGeom.bottomY + 12))
        implicitWidth: barLayout.implicitWidth + 16
        implicitHeight: 34
        radius: Theme.radiusMd
        color: Theme.bgPopover
        border.width: 1
        border.color: Theme.borderStrong

        RowLayout {
            id: barLayout
            anchors.centerIn: parent
            spacing: 6

            MButton {
                text: qsTr("应用裁剪 (Enter)")
                compact: true
                variant: "primary"
                onClicked: cropRoot.applyCrop()
            }
            MButton {
                //: 裁剪叠层底部按钮，把裁剪框恢复为整张图
                text: qsTr("重置")
                compact: true
                variant: "ghost"
                onClicked: { cropRoot.cropX = 0; cropRoot.cropY = 0; cropRoot.cropW = 1; cropRoot.cropH = 1 }
            }
            MButton {
                text: qsTr("取消 (Esc)")
                compact: true
                variant: "ghost"
                onClicked: cropRoot.cancelCrop()
            }
        }
    }
}
