pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import MiaoPic

Item {
    id: nodeRoot

    property bool omniBarFocusContainer: true
    property bool boardActive: true
    required property string nodeId
    required property string nodeType
    required property real wx
    required property real wy
    required property real nodeWidth
    required property real nodeHeight
    required property real nodeRotation
    required property string title
    required property string nodeText
    required property real fontSize
    required property bool bold
    required property bool italic
    required property bool underline
    required property int fontWeight
    required property string textColor
    required property string bgColor
    required property real bgOpacity
    required property real bgRadius
    required property string textVariant
    required property string textAlign
    required property string borderColor
    required property bool locked
    required property bool flipH
    required property bool flipV
    required property bool grayscale
    required property real cropX
    required property real cropY
    required property real cropW
    required property real cropH
    required property bool hasCrop
    required property string thumbUrl
    required property string previewUrl
    required property string fileUrl
    required property string assetExt
    required property real naturalWidth
    required property real naturalHeight
    required property string fileName
    required property bool isOffline
    required property bool missingAsset
    required property bool isSelected
    property real viewportX: 0.0
    property real viewportY: 0.0
    property real viewportWidth: 1920.0
    property real viewportHeight: 1080.0
    property real canvasZoom: 1.0
    property real settledZoom: 1.0
    property bool spaceHeld: false
    property bool editingText: false
    property real viewDpr: AppShellController.windowDpr

    signal marqueeUpdated(bool active, real sx, real sy, real sw, real sh)
    signal marqueeCommitted(real sx, real sy, real sw, real sh, bool additive, string excludeFrameId)

    readonly property bool isFrame: nodeType === "frame"
    readonly property bool isImage: nodeType === "image"
    readonly property bool isText: nodeType === "text"
    readonly property bool isMissingAsset: nodeRoot.missingAsset
    readonly property bool isPlainImage: nodeRoot.isImage && !nodeRoot.isMissingAsset && !nodeRoot.isOffline

    readonly property real worldX: nodeRoot.wx
    readonly property real worldY: nodeRoot.wy
    readonly property real worldWidth: Math.max(40, nodeRoot.nodeWidth)
    readonly property real worldHeight: Math.max(40, nodeRoot.nodeHeight)
    readonly property real naturalMaxEdge: Math.max(nodeRoot.naturalWidth, nodeRoot.naturalHeight)

    // 渐进式三级互斥 LOD：缩略图（跟随当前活跃桶）-> 2560px 高清预览 -> 动态封顶 3072px 超清（全链路走 Rust FFI 色彩管理，零 Qt QImageReader 依赖）
    readonly property real screenMaxEdgePx: Math.max(nodeRoot.width, nodeRoot.height) * nodeRoot.viewDpr
    readonly property int thumbLodThresholdPx: Math.round(AppShellController.recommendedThumbBucket * 0.88)
    readonly property bool inViewport: {
        if (!nodeRoot.boardActive) return false
        const rad = nodeRoot.nodeRotation * Math.PI / 180.0
        const absCos = Math.abs(Math.cos(rad))
        const absSin = Math.abs(Math.sin(rad))
        const halfAabbW = (nodeRoot.width * absCos + nodeRoot.height * absSin) * 0.5
        const halfAabbH = (nodeRoot.width * absSin + nodeRoot.height * absCos) * 0.5
        const cx = nodeRoot.x + nodeRoot.width * 0.5
        const cy = nodeRoot.y + nodeRoot.height * 0.5
        return (cx + halfAabbW >= -64) && (cx - halfAabbW <= nodeRoot.viewportWidth + 64)
            && (cy + halfAabbH >= -64) && (cy - halfAabbH <= nodeRoot.viewportHeight + 64)
    }
    readonly property bool wantPreviewLod: nodeRoot.isPlainImage && nodeRoot.previewUrl.length > 0
        && nodeRoot.inViewport && nodeRoot.screenMaxEdgePx > nodeRoot.thumbLodThresholdPx
    readonly property bool wantUltraLod: nodeRoot.wantPreviewLod
        && nodeRoot.naturalMaxEdge > 2560 && nodeRoot.screenMaxEdgePx > 2200
    readonly property int ultraMaxEdge: Math.max(2560, Math.min(3072,
        Math.ceil(Math.max(nodeRoot.viewportWidth, nodeRoot.viewportHeight) * nodeRoot.viewDpr)))

    readonly property real effectiveTextZoom: Math.max(0.25, Math.min(8.0, nodeRoot.settledZoom))
    readonly property real liveTextScale: Math.max(0.25, Math.min(4.0, nodeRoot.canvasZoom / nodeRoot.effectiveTextZoom))
    readonly property real frameHeaderHeight: Math.max(20, Math.round(28 * nodeRoot.canvasZoom))

    readonly property real textFontSize: Math.max(8, Math.min(200, nodeRoot.fontSize))
    readonly property int effectiveTextWeight: nodeRoot.fontWeight > 0
        ? Math.max(100, Math.min(900, nodeRoot.fontWeight))
        : (nodeRoot.bold ? 700 : Theme.weightRegular)
    readonly property color effectiveTextColor: nodeRoot.textColor.length > 0 ? nodeRoot.textColor : Theme.textBody
    readonly property color effectiveTextBgBase: nodeRoot.bgColor.length > 0 ? nodeRoot.bgColor : Theme.bgElevated
    readonly property real textBgOpacity: Math.max(0.0, Math.min(1.0, nodeRoot.bgOpacity))
    readonly property real textBgRadius: Math.max(0.0, Math.min(64.0, nodeRoot.bgRadius))

    readonly property int textHAlign: nodeRoot.textAlign === "center"
        ? Qt.AlignHCenter : (nodeRoot.textAlign === "right" ? Qt.AlignRight : Qt.AlignLeft)
    readonly property int editHAlign: nodeRoot.textAlign === "center"
        ? TextEdit.AlignHCenter : (nodeRoot.textAlign === "right" ? TextEdit.AlignRight : TextEdit.AlignLeft)

    // 图片实际渲染矩形（裁剪态铺满节点外框，非裁剪态严格紧贴 PreserveAspectFit 后的图片像素）
    property size paintedImageSize: Qt.size(0, 0)
    readonly property size contentSize: {
        if (!nodeRoot.isPlainImage || nodeRoot.hasCrop) return Qt.size(nodeRoot.width, nodeRoot.height)
        if (nodeRoot.paintedImageSize.width > 0 && nodeRoot.paintedImageSize.height > 0) return nodeRoot.paintedImageSize
        if (nodeRoot.naturalWidth > 0 && nodeRoot.naturalHeight > 0 && nodeRoot.width > 0 && nodeRoot.height > 0) {
            const aspect = nodeRoot.naturalWidth / nodeRoot.naturalHeight
            return (nodeRoot.width / nodeRoot.height > aspect)
                ? Qt.size(nodeRoot.height * aspect, nodeRoot.height)
                : Qt.size(nodeRoot.width, nodeRoot.width / aspect)
        }
        return Qt.size(nodeRoot.width, nodeRoot.height)
    }
    readonly property real contentW: contentSize.width
    readonly property real contentH: contentSize.height
    readonly property real contentX: nodeRoot.isPlainImage ? (nodeRoot.width - nodeRoot.contentW) * 0.5 : 0
    readonly property real contentY: nodeRoot.isPlainImage ? (nodeRoot.height - nodeRoot.contentH) * 0.5 : 0

    // 统一节点拖拽交互组件（复用于文字编辑拖条 / 小画板标题栏 / 图片与文字主体）
    component NodeDragArea: MouseArea {
        id: dragArea
        property bool singleNodeOnly: false
        property bool allowDoubleClickEdit: false
        property point lastGlobal: Qt.point(0, 0)
        property bool dragged: false

        acceptedButtons: Qt.LeftButton
        cursorShape: nodeRoot.locked ? Qt.ArrowCursor : (pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor)

        onPressed: (m) => {
            if (dragArea.singleNodeOnly) {
                if (!nodeRoot.isSelected) BoardController.selectNode(nodeRoot.nodeId, false)
            } else {
                const additive = (m.modifiers & Qt.ControlModifier) !== 0 || (m.modifiers & Qt.ShiftModifier) !== 0
                if (!nodeRoot.isSelected || additive) BoardController.selectNode(nodeRoot.nodeId, additive)
            }
            if (nodeRoot.locked) { dragged = false; return }
            lastGlobal = mapToGlobal(m.x, m.y)
            dragged = false
        }
        onPositionChanged: (m) => {
            if (!pressed || LibraryController.readOnly || nodeRoot.locked) return
            const cur = mapToGlobal(m.x, m.y)
            const z = Math.max(0.1, nodeRoot.canvasZoom)
            const dxW = (cur.x - lastGlobal.x) / z, dyW = (cur.y - lastGlobal.y) / z
            if (Math.abs(dxW) > 0.01 || Math.abs(dyW) > 0.01) {
                const targetIds = dragArea.singleNodeOnly ? [nodeRoot.nodeId] : BoardController.selectedNodeIds
                if (!dragged) {
                    dragged = true
                    BoardController.beginTransform(targetIds)
                }
                lastGlobal = cur
                BoardController.moveNodesInMemory(targetIds, dxW, dyW)
            }
        }
        onReleased: {
            if (dragged) {
                dragged = false
                BoardController.finishTransform(true)
            }
        }
        onCanceled: {
            if (dragged) {
                dragged = false
                BoardController.finishTransform(false)
            }
        }
        onDoubleClicked: if (dragArea.allowDoubleClickEdit && !nodeRoot.locked) nodeRoot.startEdit()
    }

    x: nodeRoot.viewportX + nodeRoot.worldX * nodeRoot.canvasZoom
    y: nodeRoot.viewportY + nodeRoot.worldY * nodeRoot.canvasZoom
    width: Math.max(8, nodeRoot.worldWidth * nodeRoot.canvasZoom)
    height: Math.max(8, nodeRoot.worldHeight * nodeRoot.canvasZoom)
    rotation: nodeRoot.nodeRotation

    function startEdit(): void {
        if (LibraryController.readOnly || nodeRoot.locked || (!nodeRoot.isFrame && !nodeRoot.isText)) return
        nodeRoot.editingText = true
        if (nodeRoot.isFrame) {
            if (frameHeaderLoader.item) frameHeaderLoader.item.beginEdit()
        } else {
            if (textContentLoader.item) textContentLoader.item.beginEdit()
        }
    }

    function commitEdit(): void {
        if (!nodeRoot.editingText) return
        nodeRoot.editingText = false
        if (nodeRoot.isFrame) {
            if (frameHeaderLoader.item) BoardController.updateNodeText(nodeRoot.nodeId, frameHeaderLoader.item.currentDraft())
        } else if (nodeRoot.isText) {
            if (textContentLoader.item) BoardController.updateNodeText(nodeRoot.nodeId, textContentLoader.item.currentDraft())
        }
    }

    Component.onDestruction: nodeRoot.commitEdit()

    // 节点底板
    Rectangle {
        id: nodeFrameRect
        anchors.fill: parent
        radius: {
            if (nodeRoot.isImage) return 0
            if (nodeRoot.isText) return Math.max(0, Math.min(Math.min(nodeRoot.width, nodeRoot.height) * 0.5, Math.round(nodeRoot.textBgRadius * nodeRoot.canvasZoom)))
            return Math.max(2, Math.min(16, Math.round(Theme.radiusMd * Math.min(2.0, nodeRoot.canvasZoom))))
        }
        color: {
            if (nodeRoot.isFrame) return nodeRoot.bgColor.length > 0 ? nodeRoot.bgColor : Theme.bgChrome
            if (nodeRoot.isText) return Qt.rgba(nodeRoot.effectiveTextBgBase.r, nodeRoot.effectiveTextBgBase.g, nodeRoot.effectiveTextBgBase.b, nodeRoot.textBgOpacity)
            return nodeRoot.isPlainImage ? "transparent" : Theme.bgCanvas
        }
        opacity: nodeRoot.isFrame ? 0.78 : 1.0
        border.width: {
            if (nodeRoot.isPlainImage) return 0
            if (nodeRoot.isText) return (nodeRoot.isSelected || nodeRoot.editingText) ? 2 : (nodeMouseArea.containsMouse || nodeRoot.textBgOpacity > 0.01 ? 1 : 0)
            return nodeRoot.isSelected ? 2 : 1
        }
        border.color: {
            if (nodeRoot.isSelected || (nodeRoot.isText && nodeRoot.editingText)) return Theme.accent
            if (nodeRoot.isMissingAsset) return Theme.statusError
            if (nodeRoot.isFrame && nodeRoot.borderColor.length > 0) return nodeRoot.borderColor
            if (nodeRoot.isText && !nodeMouseArea.containsMouse) {
                return Qt.rgba(Theme.borderStrong.r, Theme.borderStrong.g, Theme.borderStrong.b, Theme.borderStrong.a * nodeRoot.textBgOpacity)
            }
            return Theme.borderStrong
        }
        clip: true

        // 1) Frame 小画板顶栏（按节点类型惰性挂载，非 Frame 节点零 QML 项与绑定开销）
        Loader {
            id: frameHeaderLoader
            active: nodeRoot.isFrame
            anchors { top: parent.top; left: parent.left; right: parent.right; topMargin: nodeFrameRect.border.width; leftMargin: nodeFrameRect.border.width; rightMargin: nodeFrameRect.border.width }
            height: Math.max(0, Math.min(nodeFrameRect.height - nodeFrameRect.border.width * 2, nodeRoot.frameHeaderHeight - nodeFrameRect.border.width))
            sourceComponent: Component {
                Item {
                    id: frameHeader
                    anchors.fill: parent
                    clip: true

                    function beginEdit(): void {
                        frameTitleInput.text = nodeRoot.title.length > 0 ? nodeRoot.title : qsTr("小画板")
                        frameTitleInput.forceActiveFocus()
                        frameTitleInput.selectAll()
                    }
                    function currentDraft(): string {
                        return frameTitleInput.text.trim() || qsTr("小画板")
                    }

                    Rectangle {
                        readonly property real innerR: Math.max(0, nodeFrameRect.radius - nodeFrameRect.border.width)
                        anchors { top: parent.top; left: parent.left; right: parent.right }
                        height: parent.height + innerR; radius: innerR; color: Theme.bgElevated
                    }
                    Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Theme.borderSubtle }

                    MText {
                        visible: nodeRoot.inViewport && !nodeRoot.editingText
                        x: Math.max(4, Math.round(10 * nodeRoot.canvasZoom)); y: 0
                        width: Math.max(0, (parent.width - x * 2) / nodeRoot.liveTextScale)
                        height: parent.height / nodeRoot.liveTextScale
                        transformOrigin: Item.TopLeft; scale: nodeRoot.liveTextScale
                        text: nodeRoot.title.length > 0 ? nodeRoot.title : qsTr("小画板")
                        color: Theme.textEmphasis; fontSize: Math.max(6, Math.min(120, Theme.fontSizeMd * nodeRoot.effectiveTextZoom)); fontWeight: Theme.weightEmphasis; elideRight: true
                    }

                    TextInput {
                        id: frameTitleInput
                        visible: nodeRoot.editingText
                        anchors { fill: parent; leftMargin: Math.max(4, Math.round(10 * nodeRoot.canvasZoom)); rightMargin: Math.max(4, Math.round(10 * nodeRoot.canvasZoom)) }
                        verticalAlignment: TextInput.AlignVCenter; selectByMouse: true
                        color: Theme.textEmphasis; selectionColor: Theme.textSelectionBg; selectedTextColor: Theme.textSelectionFg
                        font.family: Theme.fontFamily; font.pixelSize: Math.max(6, Math.min(120, Math.round(Theme.fontSizeMd * nodeRoot.canvasZoom))); font.weight: Theme.weightEmphasis; font.hintingPreference: Font.PreferNoHinting
                        onAccepted: nodeRoot.commitEdit()
                        onActiveFocusChanged: if (!activeFocus) nodeRoot.commitEdit()
                        Keys.onEscapePressed: nodeRoot.commitEdit()
                    }
                }
            }
        }

        // 2) Image 素材节点（按节点类型惰性挂载：三级互斥 LOD + 非破坏性镜像 / 裁切 / 灰度）
        Loader {
            id: imageMediaLoader
            active: nodeRoot.isPlainImage
            anchors.fill: parent
            onActiveChanged: if (!active) nodeRoot.paintedImageSize = Qt.size(0, 0)
            sourceComponent: Component {
                Item {
                    anchors.fill: parent

                    Item {
                        id: imageMediaViewport
                        anchors.fill: parent
                        clip: true
                        visible: !(nodeRoot.grayscale && nodeRoot.inViewport)

                        transform: Scale {
                            origin.x: imageMediaViewport.width * 0.5
                            origin.y: imageMediaViewport.height * 0.5
                            xScale: nodeRoot.flipH ? -1.0 : 1.0
                            yScale: nodeRoot.flipV ? -1.0 : 1.0
                        }

                        Item {
                            id: imageCropInner
                            readonly property real safeW: Math.max(0.05, nodeRoot.cropW)
                            readonly property real safeH: Math.max(0.05, nodeRoot.cropH)
                            x: nodeRoot.hasCrop ? (-nodeRoot.cropX * imageMediaViewport.width / safeW) : 0
                            y: nodeRoot.hasCrop ? (-nodeRoot.cropY * imageMediaViewport.height / safeH) : 0
                            width: nodeRoot.hasCrop ? (imageMediaViewport.width / safeW) : imageMediaViewport.width
                            height: nodeRoot.hasCrop ? (imageMediaViewport.height / safeH) : imageMediaViewport.height

                            Image {
                                id: thumbImg
                                readonly property bool superseded: (nodeRoot.wantPreviewLod && previewImg.status === Image.Ready) || (nodeRoot.wantUltraLod && ultraImg.status === Image.Ready)
                                visible: !superseded
                                anchors.fill: parent; asynchronous: true; cache: false; smooth: true
                                mipmap: AppShellController.thumbMode === "quality"
                                fillMode: nodeRoot.hasCrop ? Image.Stretch : Image.PreserveAspectFit
                                source: (nodeRoot.inViewport && !superseded) ? nodeRoot.thumbUrl : ""
                            }
                            Image {
                                id: previewImg
                                readonly property bool superseded: nodeRoot.wantUltraLod && ultraImg.status === Image.Ready
                                visible: nodeRoot.wantPreviewLod && status === Image.Ready && !superseded
                                anchors.fill: parent; asynchronous: true; cache: false; smooth: true; mipmap: false
                                fillMode: nodeRoot.hasCrop ? Image.Stretch : Image.PreserveAspectFit
                                source: (nodeRoot.wantPreviewLod && !superseded) ? nodeRoot.previewUrl : ""
                            }
                            Image {
                                id: ultraImg
                                visible: nodeRoot.wantUltraLod && status === Image.Ready
                                anchors.fill: parent; asynchronous: true; cache: false; smooth: true; mipmap: false
                                sourceSize: Qt.size(nodeRoot.ultraMaxEdge, nodeRoot.ultraMaxEdge)
                                fillMode: nodeRoot.hasCrop ? Image.Stretch : Image.PreserveAspectFit
                                source: nodeRoot.wantUltraLod ? nodeRoot.previewUrl : ""
                            }
                        }
                    }

                    Binding {
                        target: nodeRoot
                        property: "paintedImageSize"
                        value: {
                            if (ultraImg.visible && ultraImg.paintedWidth > 0 && ultraImg.paintedHeight > 0) return Qt.size(ultraImg.paintedWidth, ultraImg.paintedHeight)
                            if (previewImg.visible && previewImg.paintedWidth > 0 && previewImg.paintedHeight > 0) return Qt.size(previewImg.paintedWidth, previewImg.paintedHeight)
                            if (thumbImg.status === Image.Ready && thumbImg.paintedWidth > 0 && thumbImg.paintedHeight > 0) return Qt.size(thumbImg.paintedWidth, thumbImg.paintedHeight)
                            return Qt.size(0, 0)
                        }
                    }

                    // 仅在启用灰度明度视图时按需挂载 MultiEffect，默认零离屏 FBO 开销
                    Loader {
                        active: nodeRoot.grayscale && nodeRoot.inViewport
                        anchors.fill: imageMediaViewport
                        z: 2
                        sourceComponent: Component {
                            MultiEffect {
                                anchors.fill: parent
                                source: imageMediaViewport
                                saturation: -1.0
                                transform: Scale {
                                    origin.x: width * 0.5
                                    origin.y: height * 0.5
                                    xScale: nodeRoot.flipH ? -1.0 : 1.0
                                    yScale: nodeRoot.flipV ? -1.0 : 1.0
                                }
                            }
                        }
                    }
                }
            }
        }

        Rectangle {
            visible: nodeRoot.isPlainImage && nodeRoot.isSelected
            x: nodeRoot.contentX; y: nodeRoot.contentY; width: nodeRoot.contentW; height: nodeRoot.contentH
            color: "transparent"; border.width: 2; border.color: Theme.accent; z: 3
        }

        Loader {
            active: nodeRoot.isImage && (nodeRoot.isMissingAsset || nodeRoot.isOffline)
            anchors.centerIn: parent
            width: Math.max(20, parent.width - 16)
            sourceComponent: Component {
                ColumnLayout {
                    width: parent ? parent.width : 0
                    spacing: 4
                    MText { Layout.alignment: Qt.AlignHCenter; text: nodeRoot.isMissingAsset ? qsTr("⚠ 素材已移除") : qsTr("⚠ 磁盘已离线"); color: nodeRoot.isMissingAsset ? Theme.statusError : Theme.statusBusy; fontSize: Math.max(8, Math.min(36, Theme.fontSizeXs * nodeRoot.effectiveTextZoom)); fontWeight: Theme.weightEmphasis }
                    MText { Layout.fillWidth: true; horizontalAlignment: Qt.AlignHCenter; text: nodeRoot.isMissingAsset ? qsTr("右键可替换为其他图片") : nodeRoot.fileName; color: Theme.textMuted; fontSize: Math.max(8, Math.min(28, Theme.fontSizeXs * nodeRoot.effectiveTextZoom)); wrap: true; maxLines: 2 }
                }
            }
        }

        // 3) Text 文字注释节点（按节点类型惰性挂载，图片/画板节点零开销）
        Loader {
            id: textContentLoader
            active: nodeRoot.isText
            anchors.fill: parent
            sourceComponent: Component {
                Item {
                    anchors.fill: parent

                    function beginEdit(): void {
                        textNoteEdit.text = nodeRoot.nodeText
                        textNoteEdit.forceActiveFocus()
                    }
                    function currentDraft(): string {
                        return textNoteEdit.text
                    }

                    Item {
                        id: textEditDragBar
                        visible: nodeRoot.editingText
                        anchors { top: parent.top; left: parent.left; right: parent.right; topMargin: nodeFrameRect.border.width; leftMargin: nodeFrameRect.border.width; rightMargin: nodeFrameRect.border.width }
                        height: 22; clip: true

                        Rectangle {
                            readonly property real innerR: Math.max(0, nodeFrameRect.radius - nodeFrameRect.border.width)
                            anchors { top: parent.top; left: parent.left; right: parent.right }
                            height: parent.height + innerR; radius: innerR; color: Theme.bgChrome
                        }
                        RowLayout {
                            anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                            spacing: 6
                            //: 白板文字节点编辑时顶部拖条上的提示：按住这里拖动可移动该节点
                            MText { text: qsTr("⋮⋮ 拖动移动"); color: Theme.textMuted; fontSize: Theme.fontSizeXs }
                            Item { Layout.fillWidth: true }
                            //: 白板文字节点编辑时的提示：按 Esc 键结束编辑
                            MText { text: qsTr("Esc 完成"); color: Theme.textMuted; fontSize: Theme.fontSizeXs }
                        }
                        NodeDragArea { anchors.fill: parent; enabled: !nodeRoot.spaceHeld && !LibraryController.readOnly; singleNodeOnly: true }
                    }

                    MText {
                        visible: nodeRoot.inViewport && !nodeRoot.editingText
                        x: Math.max(4, Math.round(10 * nodeRoot.canvasZoom)); y: x
                        width: Math.max(0, (parent.width - x * 2) / nodeRoot.liveTextScale)
                        height: Math.max(0, (parent.height - y * 2) / nodeRoot.liveTextScale)
                        transformOrigin: Item.TopLeft; scale: nodeRoot.liveTextScale; verticalAlignment: Qt.AlignTop
                        horizontalAlignment: nodeRoot.textHAlign
                        text: nodeRoot.nodeText.length > 0 ? nodeRoot.nodeText : qsTr("双击编辑文字...")
                        color: nodeRoot.effectiveTextColor
                        fontSize: Math.max(6, Math.min(320, nodeRoot.textFontSize * nodeRoot.effectiveTextZoom))
                        fontWeight: nodeRoot.effectiveTextWeight
                        font.italic: nodeRoot.italic; font.underline: nodeRoot.underline
                        wrap: true; maxLines: 0
                    }

                    TextEdit {
                        id: textNoteEdit
                        visible: nodeRoot.editingText
                        anchors { top: textEditDragBar.bottom; left: parent.left; right: parent.right; bottom: parent.bottom; margins: Math.max(4, Math.round(8 * nodeRoot.canvasZoom)) }
                        wrapMode: TextEdit.Wrap; selectByMouse: true
                        horizontalAlignment: nodeRoot.editHAlign
                        color: nodeRoot.effectiveTextColor; selectionColor: Theme.textSelectionBg; selectedTextColor: Theme.textSelectionFg
                        font.family: Theme.fontFamily; font.pixelSize: Math.max(6, Math.min(320, Math.round(nodeRoot.textFontSize * nodeRoot.canvasZoom)))
                        font.weight: nodeRoot.effectiveTextWeight
                        font.hintingPreference: Font.PreferNoHinting
                        font.italic: nodeRoot.italic; font.underline: nodeRoot.underline
                        onActiveFocusChanged: if (!activeFocus) nodeRoot.commitEdit()
                        Keys.onEscapePressed: nodeRoot.commitEdit()
                    }
                }
            }
        }

        // 锁定状态角标（仅锁定且可见时按需挂载）
        Loader {
            active: nodeRoot.locked && (nodeRoot.isSelected || nodeRoot.isFrame)
            anchors { top: parent.top; right: parent.right; margins: 5 }
            width: 18
            height: 18
            z: 8
            sourceComponent: Component {
                Rectangle {
                    anchors.fill: parent
                    radius: 4
                    color: Theme.glassBadge
                    border.width: 1
                    border.color: Theme.borderHud

                    MIcon {
                        anchors.centerIn: parent
                        name: "lock"
                        size: 11
                        color: Theme.textEmphasis
                    }
                }
            }
        }
    }

    // 小画板交互层（仅 Frame 节点挂载：标题栏拖拽 + 空白区框选内部节点）
    Loader {
        active: nodeRoot.isFrame
        anchors.fill: parent
        z: 5
        sourceComponent: Component {
            Item {
                anchors.fill: parent

                NodeDragArea {
                    id: frameHeaderDragArea
                    anchors { top: parent.top; left: parent.left; right: parent.right }
                    height: Math.min(parent.height, nodeRoot.frameHeaderHeight); z: 2
                    enabled: !nodeRoot.spaceHeld && !nodeRoot.editingText
                    allowDoubleClickEdit: true
                }

                MouseArea {
                    anchors { top: frameHeaderDragArea.bottom; left: parent.left; right: parent.right; bottom: parent.bottom }
                    z: 1; enabled: !nodeRoot.spaceHeld && !nodeRoot.editingText
                    acceptedButtons: Qt.LeftButton; cursorShape: marqueeStarted ? Qt.CrossCursor : Qt.ArrowCursor

                    property point startScene: Qt.point(0, 0)
                    property point curScene: Qt.point(0, 0)
                    property bool marqueeStarted: false
                    property bool marqueeAdditive: false

                    onPressed: (m) => {
                        startScene = mapToItem(nodeRoot.parent, m.x, m.y)
                        curScene = startScene; marqueeStarted = false
                        marqueeAdditive = (m.modifiers & Qt.ControlModifier) !== 0 || (m.modifiers & Qt.ShiftModifier) !== 0
                    }
                    onPositionChanged: (m) => {
                        if (!pressed) return
                        curScene = mapToItem(nodeRoot.parent, m.x, m.y)
                        if (!marqueeStarted && (Math.abs(curScene.x - startScene.x) >= 4 || Math.abs(curScene.y - startScene.y) >= 4)) marqueeStarted = true
                        if (marqueeStarted) nodeRoot.marqueeUpdated(true, Math.min(startScene.x, curScene.x), Math.min(startScene.y, curScene.y), Math.abs(curScene.x - startScene.x), Math.abs(curScene.y - startScene.y))
                    }
                    onReleased: {
                        if (marqueeStarted) {
                            marqueeStarted = false
                            nodeRoot.marqueeCommitted(Math.min(startScene.x, curScene.x), Math.min(startScene.y, curScene.y), Math.abs(curScene.x - startScene.x), Math.abs(curScene.y - startScene.y), marqueeAdditive, nodeRoot.nodeId)
                        } else {
                            BoardController.selectNode(nodeRoot.nodeId, marqueeAdditive)
                        }
                    }
                    onCanceled: if (marqueeStarted) { marqueeStarted = false; nodeRoot.marqueeUpdated(false, 0, 0, 0, 0) }
                }
            }
        }
    }

    // 非小画板节点（图片/文字）选择与拖拽交互
    NodeDragArea {
        id: nodeMouseArea
        visible: !nodeRoot.isFrame
        x: nodeRoot.contentX; y: nodeRoot.contentY; width: nodeRoot.contentW; height: nodeRoot.contentH; z: 5
        enabled: !nodeRoot.isFrame && !nodeRoot.spaceHeld && !nodeRoot.editingText
        hoverEnabled: nodeRoot.isText
        allowDoubleClickEdit: true
    }

    // 八方向 60fps 尺寸调整手柄（按需 Loader 挂载：未选中或锁定零内存开销）
    Loader {
        anchors.fill: parent; z: 10
        active: nodeRoot.isSelected && !nodeRoot.locked && !LibraryController.readOnly && !nodeRoot.spaceHeld
        sourceComponent: Component {
            Item {
                anchors.fill: parent
                Repeater {
                    model: [
                        { dir: "e", corner: false, cur: Qt.SizeHorCursor }, { dir: "w", corner: false, cur: Qt.SizeHorCursor },
                        { dir: "s", corner: false, cur: Qt.SizeVerCursor }, { dir: "n", corner: false, cur: Qt.SizeVerCursor },
                        { dir: "nw", corner: true, cur: Qt.SizeFDiagCursor }, { dir: "se", corner: true, cur: Qt.SizeFDiagCursor },
                        { dir: "ne", corner: true, cur: Qt.SizeBDiagCursor }, { dir: "sw", corner: true, cur: Qt.SizeBDiagCursor }
                    ]
                    delegate: Item {
                        id: handleWrap
                        required property var modelData
                        readonly property string dir: String(modelData.dir)
                        readonly property bool isCorner: modelData.corner === true

                        z: isCorner ? 12 : 10
                        x: dir.indexOf("w") >= 0 ? (nodeRoot.contentX - 5) : (dir.indexOf("e") >= 0 ? (nodeRoot.contentX + nodeRoot.contentW - 5) : (nodeRoot.contentX + 6))
                        y: dir.indexOf("n") >= 0 ? (nodeRoot.contentY - 5) : (dir.indexOf("s") >= 0 ? (nodeRoot.contentY + nodeRoot.contentH - 5) : (nodeRoot.contentY + 6))
                        width: isCorner ? 10 : ((dir === "n" || dir === "s") ? Math.max(0, nodeRoot.contentW - 12) : 10)
                        height: isCorner ? 10 : ((dir === "w" || dir === "e") ? Math.max(0, nodeRoot.contentH - 12) : 10)

                        Rectangle {
                            visible: handleWrap.isCorner; anchors.centerIn: parent
                            width: 9; height: 9; radius: 2; color: Theme.accent; border.width: 1.5; border.color: Theme.bgCanvas
                        }

                        MouseArea {
                            anchors { fill: parent; margins: handleWrap.isCorner ? -3 : 0 }
                            cursorShape: {
                                const rad = nodeRoot.nodeRotation * Math.PI / 180.0
                                const rotatedQuarter = Math.abs(Math.sin(rad)) > 0.7071
                                const baseCur = handleWrap.modelData.cur
                                if (!rotatedQuarter) return baseCur
                                if (baseCur === Qt.SizeHorCursor) return Qt.SizeVerCursor
                                if (baseCur === Qt.SizeVerCursor) return Qt.SizeHorCursor
                                if (baseCur === Qt.SizeFDiagCursor) return Qt.SizeBDiagCursor
                                if (baseCur === Qt.SizeBDiagCursor) return Qt.SizeFDiagCursor
                                return baseCur
                            }
                            property point startGlobal: Qt.point(0, 0)
                            property real startWx: 0; property real startWy: 0; property real startW: 200; property real startH: 200
                            property bool lockAspect: false
                            property bool resized: false

                            onPressed: (m) => {
                                const z = Math.max(0.1, nodeRoot.canvasZoom)
                                startGlobal = mapToGlobal(m.x, m.y)
                                lockAspect = nodeRoot.isPlainImage && nodeRoot.contentW > 1 && nodeRoot.contentH > 1
                                startWx = lockAspect ? (nodeRoot.worldX + nodeRoot.contentX / z) : nodeRoot.worldX
                                startWy = lockAspect ? (nodeRoot.worldY + nodeRoot.contentY / z) : nodeRoot.worldY
                                startW = lockAspect ? (nodeRoot.contentW / z) : nodeRoot.worldWidth
                                startH = lockAspect ? (nodeRoot.contentH / z) : nodeRoot.worldHeight
                                resized = false
                            }
                            onPositionChanged: (m) => {
                                if (!pressed) return
                                const cur = mapToGlobal(m.x, m.y), z = Math.max(0.1, nodeRoot.canvasZoom)
                                const dxW = (cur.x - startGlobal.x) / z, dyW = (cur.y - startGlobal.y) / z
                                if (Math.abs(dxW) <= 0.01 && Math.abs(dyW) <= 0.01) return
                                if (!resized) {
                                    resized = true
                                    BoardController.beginTransform([nodeRoot.nodeId])
                                }
                                // 将世界增量逆旋转 -nodeRotation 到节点局部坐标轴
                                const rad = nodeRoot.nodeRotation * Math.PI / 180.0
                                const cosR = Math.cos(rad)
                                const sinR = Math.sin(rad)
                                const dx = dxW * cosR + dyW * sinR
                                const dy = -dxW * sinR + dyW * cosR

                                const minW = nodeRoot.isFrame ? 120 : 40, minH = nodeRoot.isFrame ? 80 : 40
                                const d = handleWrap.dir
                                let localX = 0, localY = 0, nw = startW, nh = startH

                                if (lockAspect && startH > 0.001 && startW > 0.001) {
                                    const minScale = Math.max(minW / startW, minH / startH)
                                    const sw = (d.indexOf("e") >= 0 ? (startW + dx) : (startW - dx)) / startW
                                    const sh = (d.indexOf("s") >= 0 ? (startH + dy) : (startH - dy)) / startH
                                    const scale = handleWrap.isCorner
                                        ? Math.max(minScale, Math.abs(sw - 1) >= Math.abs(sh - 1) ? sw : sh)
                                        : Math.max(minScale, (d === "e" || d === "w") ? sw : sh)
                                    nw = startW * scale; nh = startH * scale
                                    localX = d.indexOf("w") >= 0 ? (startW - nw) : ((d === "n" || d === "s") ? ((startW - nw) * 0.5) : 0)
                                    localY = d.indexOf("n") >= 0 ? (startH - nh) : ((d === "e" || d === "w") ? ((startH - nh) * 0.5) : 0)
                                } else {
                                    if (d.indexOf("e") >= 0) nw = Math.max(minW, startW + dx)
                                    if (d.indexOf("s") >= 0) nh = Math.max(minH, startH + dy)
                                    if (d.indexOf("w") >= 0) { nw = Math.max(minW, startW - dx); localX = startW - nw }
                                    if (d.indexOf("n") >= 0) { nh = Math.max(minH, startH - dy); localY = startH - nh }
                                }

                                // 旋转锚点补偿：将局部中心偏移再正旋转 +nodeRotation 回世界坐标，确保对角/对边严格锚定不动
                                const dLocalCx = (localX + nw * 0.5) - startW * 0.5
                                const dLocalCy = (localY + nh * 0.5) - startH * 0.5
                                const newCx = (startWx + startW * 0.5) + (dLocalCx * cosR - dLocalCy * sinR)
                                const newCy = (startWy + startH * 0.5) + (dLocalCx * sinR + dLocalCy * cosR)
                                const nx = newCx - nw * 0.5
                                const ny = newCy - nh * 0.5
                                BoardController.setNodeRectInMemory(nodeRoot.nodeId, nx, ny, nw, nh)
                            }
                            onReleased: {
                                if (resized) {
                                    resized = false
                                    BoardController.finishTransform(false)
                                }
                            }
                            onCanceled: {
                                if (resized) {
                                    resized = false
                                    BoardController.finishTransform(false)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
