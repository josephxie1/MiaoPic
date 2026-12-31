// LightboxCreativeOverlay.qml — MiaoPic v3 灯箱创意工具层（构图参考线 / 空间图钉批注 / 实时像素吸管）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

Item {
    id: creativeRoot

    property string assetId: ""
    property string absPath: ""
    property int gridMode: 0 // 0=关, 1=三分线, 2=黄金分割, 3=中心十字+对角, 4=4×4网格
    property bool pinsVisible: true
    property bool annotateMode: false
    property bool eyedropperMode: false
    property bool readOnly: false
    property bool mirrorX: false
    property bool mirrorY: false
    property int rotationDeg: 0

    property bool draftOpen: false
    property real draftXNorm: 0.5
    property real draftYNorm: 0.5
    property string draftColor: "#FF5A1F"
    property string selectedPinId: ""
    property var sampledColor: ({})
    property real cursorX: 0
    property real cursorY: 0
    property bool cursorInside: false

    readonly property var guideRatios: ([
        [], [1.0 / 3.0, 2.0 / 3.0], [0.381966, 0.618034], [0.5], [0.25, 0.5, 0.75]
    ])[creativeRoot.gridMode] || []

    // 逆变换：屏幕叠层归一化坐标 (nx, ny) -> 原图未翻转未旋转归一化坐标 (u, v)
    function viewToImageNorm(nx: real, ny: real): point {
        const dx = nx - 0.5
        const dy = ny - 0.5
        const rot = ((creativeRoot.rotationDeg % 360) + 360) % 360
        let mx = dx, my = dy
        if (rot === 90) { mx = dy; my = -dx }
        else if (rot === 180) { mx = -dx; my = -dy }
        else if (rot === 270) { mx = -dy; my = dx }
        const lx = creativeRoot.mirrorX ? -mx : mx
        const ly = creativeRoot.mirrorY ? -my : my
        return Qt.point(Math.max(0.0, Math.min(1.0, 0.5 + lx)),
                        Math.max(0.0, Math.min(1.0, 0.5 + ly)))
    }

    // 正变换：原图归一化坐标 (u, v) -> 屏幕叠层归一化坐标 (nx, ny)
    function imageToViewNorm(u: real, v: real): point {
        const lx = u - 0.5
        const ly = v - 0.5
        const mx = creativeRoot.mirrorX ? -lx : lx
        const my = creativeRoot.mirrorY ? -ly : ly
        const rot = ((creativeRoot.rotationDeg % 360) + 360) % 360
        let nx = 0.5 + mx, ny = 0.5 + my
        if (rot === 90) { nx = 0.5 - my; ny = 0.5 + mx }
        else if (rot === 180) { nx = 0.5 - mx; ny = 0.5 - my }
        else if (rot === 270) { nx = 0.5 + my; ny = 0.5 - mx }
        return Qt.point(Math.max(0.0, Math.min(1.0, nx)),
                        Math.max(0.0, Math.min(1.0, ny)))
    }

    function sampleAtCursor(): void {
        if (!creativeRoot.eyedropperMode || !creativeRoot.cursorInside || creativeRoot.absPath.length === 0
            || creativeRoot.width <= 1 || creativeRoot.height <= 1) return
        const pt = creativeRoot.viewToImageNorm(creativeRoot.cursorX / creativeRoot.width,
                                                creativeRoot.cursorY / creativeRoot.height)
        creativeRoot.sampledColor = StudioController.samplePixel(creativeRoot.absPath, pt.x, pt.y)
    }

    function refreshSampleImage(): void {
        if (creativeRoot.eyedropperMode && creativeRoot.absPath.length > 0) StudioController.prepareSampleImage(creativeRoot.absPath, creativeRoot.assetId)
    }

    function commitDraftAnnotation(): void {
        const txt = draftInput.text.trim()
        if (txt.length === 0) return
        StudioController.addAnnotation(creativeRoot.assetId, creativeRoot.draftXNorm, creativeRoot.draftYNorm, txt, creativeRoot.draftColor)
        creativeRoot.draftOpen = false
    }

    onAssetIdChanged: { creativeRoot.draftOpen = false; creativeRoot.selectedPinId = ""; creativeRoot.sampledColor = ({}); creativeRoot.refreshSampleImage() }
    onAbsPathChanged: creativeRoot.refreshSampleImage()
    onEyedropperModeChanged: creativeRoot.refreshSampleImage()
    onMirrorXChanged: creativeRoot.sampleAtCursor()
    onMirrorYChanged: creativeRoot.sampleAtCursor()
    onRotationDegChanged: creativeRoot.sampleAtCursor()

    Connections {
        target: StudioController
        function onSampleImageReady(readyPath: string): void {
            if (readyPath === creativeRoot.absPath) creativeRoot.sampleAtCursor()
        }
    }

    // 1. 构图辅助参考线（零 FBO 轻量矢量线，杜绝 Canvas FBO OOM）
    Item {
        id: guideLayer
        anchors.fill: parent
        visible: creativeRoot.gridMode > 0 && width > 2 && height > 2
        clip: true; z: 2

        Repeater {
            model: creativeRoot.guideRatios
            delegate: Item {
                id: vGuide
                required property real modelData
                x: Math.round(guideLayer.width * vGuide.modelData) - 1; y: 0; width: 2; height: guideLayer.height
                Rectangle { anchors.fill: parent; color: Qt.rgba(0, 0, 0, 0.38) }
                Rectangle { x: 0.5; width: 1; height: parent.height; color: Qt.rgba(1, 1, 1, 0.82) }
            }
        }
        Repeater {
            model: creativeRoot.guideRatios
            delegate: Item {
                id: hGuide
                required property real modelData
                x: 0; y: Math.round(guideLayer.height * hGuide.modelData) - 1; width: guideLayer.width; height: 2
                Rectangle { anchors.fill: parent; color: Qt.rgba(0, 0, 0, 0.38) }
                Rectangle { y: 0.5; width: parent.width; height: 1; color: Qt.rgba(1, 1, 1, 0.82) }
            }
        }
        Repeater {
            model: creativeRoot.gridMode === 3 ? [1, -1] : []
            delegate: Item {
                required property int modelData
                anchors.centerIn: parent
                width: Math.hypot(guideLayer.width, guideLayer.height); height: 2
                rotation: modelData * Math.atan2(guideLayer.height, guideLayer.width) * 180.0 / Math.PI
                Rectangle { anchors.fill: parent; color: Qt.rgba(0, 0, 0, 0.38) }
                Rectangle { y: 0.5; width: parent.width; height: 1; color: Qt.rgba(1, 1, 1, 0.82) }
            }
        }
    }

    // 2. 像素吸管 / 批注落点交互捕获层
    Timer {
        id: eyedropperThrottleTimer
        interval: 33
        repeat: false
        onTriggered: {
            creativeRoot._lastSampleMs = Date.now()
            creativeRoot.sampleAtCursor()
        }
    }
    property real _lastSampleMs: 0

    MouseArea {
        anchors.fill: parent
        visible: creativeRoot.eyedropperMode || creativeRoot.annotateMode
        z: 5; hoverEnabled: true; cursorShape: Qt.CrossCursor; acceptedButtons: Qt.LeftButton

        onPositionChanged: (m) => {
            creativeRoot.cursorX = m.x; creativeRoot.cursorY = m.y; creativeRoot.cursorInside = true
            if (!creativeRoot.eyedropperMode) return
            const now = Date.now()
            if (now - creativeRoot._lastSampleMs >= 33) {
                eyedropperThrottleTimer.stop()
                creativeRoot._lastSampleMs = now
                creativeRoot.sampleAtCursor()
            } else if (!eyedropperThrottleTimer.running) {
                eyedropperThrottleTimer.start()
            }
        }
        onExited: {
            eyedropperThrottleTimer.stop()
            creativeRoot.cursorInside = false
        }
        onClicked: (m) => {
            if (width <= 1 || height <= 1) return
            const pt = creativeRoot.viewToImageNorm(m.x / width, m.y / height)
            if (creativeRoot.eyedropperMode) {
                const s = StudioController.samplePixel(creativeRoot.absPath, pt.x, pt.y)
                creativeRoot.sampledColor = s
                if (s && s.hex) OrganizeController.copyTextToClipboard(String(s.hex), qsTr("吸管色值"))
                return
            }
            if (creativeRoot.annotateMode && !creativeRoot.readOnly) {
                creativeRoot.draftXNorm = Math.max(0.02, Math.min(0.98, pt.x))
                creativeRoot.draftYNorm = Math.max(0.02, Math.min(0.98, pt.y))
                creativeRoot.selectedPinId = ""; creativeRoot.draftOpen = true
                draftInput.text = ""; draftInput.forceInputFocus()
            }
        }
    }

    // 3. 已保存的空间图钉批注列表
    Repeater {
        model: creativeRoot.pinsVisible ? StudioController.annotations : []
        delegate: Item {
            id: pinItem
            required property int index
            required property var modelData
            readonly property string pid: String(pinItem.modelData.id)
            readonly property bool expanded: creativeRoot.selectedPinId === pid || pinMouse.containsMouse
            readonly property point viewNorm: creativeRoot.imageToViewNorm(Number(pinItem.modelData.xNorm), Number(pinItem.modelData.yNorm))

            x: pinItem.viewNorm.x * creativeRoot.width
            y: pinItem.viewNorm.y * creativeRoot.height
            z: expanded ? 18 : 10

            Rectangle {
                x: -11; y: -11; width: 22; height: 22; radius: 11
                color: String(pinItem.modelData.color || "#FF5A1F"); border.width: 2; border.color: "#FFFFFF"
                MText { anchors.centerIn: parent; text: String(pinItem.index + 1); color: "#FFFFFF"; fontSize: Theme.fontSizeXs; fontWeight: Theme.weightEmphasis }
                MouseArea {
                    id: pinMouse
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: { creativeRoot.draftOpen = false; creativeRoot.selectedPinId = (creativeRoot.selectedPinId === pinItem.pid) ? "" : pinItem.pid }
                }
            }

            Rectangle {
                visible: pinItem.expanded
                x: (pinItem.x + 210 > creativeRoot.width) ? -216 : 16; y: -14
                width: 200; height: bubbleCol.implicitHeight + 16; radius: Theme.radiusSm
                color: Theme.bgPopover; border.width: 1; border.color: String(pinItem.modelData.color || Theme.accent)

                ColumnLayout {
                    id: bubbleCol
                    anchors { fill: parent; margins: 8 }
                    spacing: 6
                    RowLayout {
                        Layout.fillWidth: true; spacing: 4
                        MText { Layout.fillWidth: true; text: qsTr("批注 #%1").arg(String(pinItem.index + 1)); color: Theme.textEmphasis; fontSize: Theme.fontSizeXs; fontWeight: Theme.weightEmphasis }
                        MButton { visible: !creativeRoot.readOnly; text: qsTr("删除"); compact: true; variant: "danger"; onClicked: { creativeRoot.selectedPinId = ""; StudioController.deleteAnnotation(pinItem.pid) } }
                    }
                    MText { Layout.fillWidth: true; text: String(pinItem.modelData.content || ""); color: Theme.textBody; fontSize: Theme.fontSizeXs; wrap: true }
                }
            }
        }
    }

    // 4. 新建图钉批注内联输入浮窗
    Rectangle {
        readonly property point draftViewNorm: creativeRoot.imageToViewNorm(creativeRoot.draftXNorm, creativeRoot.draftYNorm)
        visible: creativeRoot.draftOpen; z: 25
        x: Math.max(8, Math.min(creativeRoot.width - width - 8, draftViewNorm.x * creativeRoot.width + 14))
        y: Math.max(8, Math.min(creativeRoot.height - height - 8, draftViewNorm.y * creativeRoot.height - 14))
        width: 244; height: draftCol.implicitHeight + 18; radius: Theme.radiusSearch
        color: Theme.bgPopover; border.width: 1; border.color: Theme.accentRing

        MouseArea { anchors.fill: parent }

        ColumnLayout {
            id: draftCol
            anchors { fill: parent; margins: 9 }
            spacing: 7

            RowLayout {
                Layout.fillWidth: true; spacing: 5
                MText { Layout.fillWidth: true; text: qsTr("添加图钉批注"); color: Theme.textEmphasis; fontSize: Theme.fontSizeXs; fontWeight: Theme.weightEmphasis }
                Repeater {
                    model: ["#FF5A1F", "#38BDF8", "#10B981", "#F59E0B", "#A855F7"]
                    delegate: Rectangle {
                        id: swatchDot
                        required property string modelData
                        width: 13; height: 13; radius: 7; color: swatchDot.modelData
                        border.width: creativeRoot.draftColor === swatchDot.modelData ? 2 : 0; border.color: Theme.textPrimary
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: creativeRoot.draftColor = swatchDot.modelData }
                    }
                }
            }

            MTextField {
                id: draftInput
                radius: Theme.radiusXs; bgColor: Theme.bgInputFocus; borderColor: Theme.borderStrong
                textColor: Theme.textBody; fontSize: Theme.fontSizeXs; sidePadding: 7
                onAccepted: creativeRoot.commitDraftAnnotation()
                onEscapePressed: creativeRoot.draftOpen = false
            }

            RowLayout {
                Layout.fillWidth: true; spacing: 6
                Item { Layout.fillWidth: true }
                MButton { text: qsTr("取消"); compact: true; variant: "ghost"; onClicked: creativeRoot.draftOpen = false }
                MButton { text: qsTr("放置图钉"); compact: true; variant: "primary"; onClicked: creativeRoot.commitDraftAnnotation() }
            }
        }
    }

    // 5. 像素吸管实时悬浮取色气泡（支持 CMYK 源文件原始油墨百分比回显）
    Rectangle {
        visible: creativeRoot.eyedropperMode && creativeRoot.cursorInside && creativeRoot.sampledColor && creativeRoot.sampledColor.hex
        z: 30
        x: Math.max(8, Math.min(creativeRoot.width - width - 8, creativeRoot.cursorX + 18))
        y: Math.max(8, Math.min(creativeRoot.height - height - 8, creativeRoot.cursorY - (height + 10)))
        width: eyeRow.implicitWidth + 18; height: eyeCol.implicitHeight + 14; radius: Theme.radiusSm
        color: Theme.bgPopover; border.width: 1; border.color: Theme.borderHud

        RowLayout {
            id: eyeRow
            anchors.centerIn: parent; spacing: 8
            Rectangle { implicitWidth: 26; implicitHeight: 26; radius: Theme.radiusXs; color: creativeRoot.sampledColor.hex ? String(creativeRoot.sampledColor.hex) : "#000000"; border.width: 1; border.color: Theme.borderStrong }
            Column {
                id: eyeCol
                spacing: 1
                MText { text: (creativeRoot.sampledColor.hex ? String(creativeRoot.sampledColor.hex) : "") + " · (" + (creativeRoot.sampledColor.px || 0) + "," + (creativeRoot.sampledColor.py || 0) + ")"; color: Theme.textPrimary; fontSize: Theme.fontSizeXs; fontWeight: Theme.weightEmphasis }
                MText { text: "RGB(" + (creativeRoot.sampledColor.r || 0) + "," + (creativeRoot.sampledColor.g || 0) + "," + (creativeRoot.sampledColor.b || 0) + ") · HSL(" + (creativeRoot.sampledColor.h || 0) + "°," + (creativeRoot.sampledColor.s || 0) + "%," + (creativeRoot.sampledColor.l || 0) + "%)"; color: Theme.textMuted; fontSize: Theme.fontSizeXs }
                MText {
                    visible: creativeRoot.sampledColor.hasCmyk === true && String(creativeRoot.sampledColor.cmykText || "").length > 0
                    text: String(creativeRoot.sampledColor.cmykText || "")
                    color: Theme.accentText; fontSize: Theme.fontSizeXs; fontWeight: Theme.weightEmphasis
                }
            }
        }
    }
}
