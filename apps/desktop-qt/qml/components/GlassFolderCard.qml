// GlassFolderCard.qml — Atelier 精装画册透视文件夹卡片（三联/双联/单帧自适应画片扇 + 8px 亚克力磨砂前袋 + 真实解析底影）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import MiaoPic

Item {
    id: card

    property string folderId: ""
    property string folderName: qsTr("文件夹")
    property string folderColor: ""
    property int assetCount: 0
    property int totalCount: 0
    property int childFolderCount: 0
    property var samples: []
    property var folderAtlas: null
    property bool scrolling: false
    property bool galleryActive: true

    signal clicked(string folderId)
    signal contextMenuRequested(string folderId, string folderName, string folderColor, Item anchorItem, real localX, real localY)

    // 基准比例 340 × 268（与 FolderCardAtlas / SubfolderGridSection 严格锁定同步）
    readonly property real s: Math.max(0.25, width / 340.0)
    readonly property real stageW: width
    readonly property real stageH: Math.round(268 * s)
    readonly property real bottomPad: Math.round(10 * s)
    readonly property real folderBottom: Math.max(4, stageH - bottomPad)
    readonly property real backplateY: Math.round(14 * s)
    readonly property real backplateH: Math.max(2, folderBottom - backplateY)
    readonly property real frontY: Math.round(124 * s)
    readonly property real frontH: Math.max(2, folderBottom - frontY)
    readonly property real frontBotRadius: Math.min(24 * s, stageW * 0.13, frontH * 0.32)
    // 上沿外扩 16px 安全留白捕捉探出袋口的画片，让 8px 亚克力柔焦自然渗透至玻璃顶沿且零边缘拉伸
    readonly property real capturePadTop: Math.min(frontY, 16.0)
    readonly property real capturePadBot: Math.min(Math.max(0, stageH - (frontY + frontH)), 8.0)
    readonly property real captureY: frontY - capturePadTop
    readonly property real captureH: Math.max(2, frontH + capturePadTop + capturePadBot)
    readonly property vector4d captureUvRect: Qt.vector4d(
        0.0,
        capturePadTop / captureH,
        1.0,
        frontH / captureH
    )
    readonly property int blurTexW: Math.max(24, Math.round(stageW * Theme.glassCaptureScale))
    readonly property int blurTexH: Math.max(24, Math.round(captureH * Theme.glassCaptureScale))

    implicitWidth: AppShellController.folderIconSize
    implicitHeight: stageH

    property bool hoverActive: false
    property bool backdropDirty: true
    property var failedThumbs: ({})

    readonly property bool hovered: card.hoverActive && !card.scrolling && !AppShellController.galleryFastScrolling
    property real hoverProgress: card.hovered ? 1.0 : 0.0
    Behavior on hoverProgress {
        NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutQuart }
    }

    readonly property bool hoverTransitioning: card.hoverProgress > 0.004 && card.hoverProgress < 0.996
    property real pressScale: hitArea.pressed ? 0.985 : 1.0
    Behavior on pressScale {
        NumberAnimation { duration: Theme.animInstant; easing.type: Easing.OutCubic }
    }

    readonly property bool dark: Theme.isDark
    readonly property bool blurOn: AppShellController.glassBlurEnabled && card.galleryActive && card.visible && width > 10 && height > 10
    readonly property bool canCaptureNow: card.blurOn && card.visible && !card.scrolling && !AppShellController.galleryFastScrolling

    // 兼容十六进制色值与 Eagle 导入的标准色名（将刺眼原生色名映射为柔和 Atelier 建筑色阶）
    function resolveFolderColor(rawColor: string): string {
        if (!rawColor) return ""
        const trimmed = rawColor.trim()
        if (trimmed.length === 0) return ""
        if (/^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/.test(trimmed)) return trimmed
        const named = {
            "red": "#E55B5B", "crimson": "#E55B5B", "coral": "#E55B5B",
            "orange": "#E8703A", "amber": "#E88B38", "yellow": "#DCA82B", "gold": "#DCA82B",
            "lime": "#76B947", "green": "#34A86C", "emerald": "#34A86C",
            "teal": "#26A6A6", "aqua": "#26A6A6", "cyan": "#2D9CDB",
            "blue": "#3B82F6", "cobalt": "#4F5BD5", "indigo": "#5B61D6",
            "purple": "#7C5CE6", "violet": "#7C5CE6", "magenta": "#D9569B", "pink": "#D9569B", "rose": "#E25C84",
            "gray": "#7E8292", "grey": "#7E8292"
        }
        const key = trimmed.toLowerCase()
        return named[key] ? named[key] : ""
    }

    readonly property string normalizedFolderColor: card.resolveFolderColor(card.folderColor)
    readonly property bool hasFolderColor: card.normalizedFolderColor.length > 0
    readonly property color parsedFolderColor: {
        if (!card.hasFolderColor) return "#00000000"
        const c = Qt.color(card.normalizedFolderColor)
        return Qt.rgba(c.r, c.g, c.b, 1.0)
    }

    Loader {
        id: localAtlasLoader
        active: card.folderAtlas === null
        sourceComponent: Component { FolderCardAtlas { cardWidth: card.stageW; active: card.visible && card.width > 10 } }
    }

    readonly property var effectiveAtlas: card.folderAtlas !== null ? card.folderAtlas : localAtlasLoader.item
    readonly property bool atlasReady: Boolean(card.effectiveAtlas && card.effectiveAtlas.ready)

    function stopBackdropTimers(clearHover: bool): void {
        if (clearHover) card.hoverActive = false
        backdropCaptureTimer.stop()
    }

    function requestFrontBackdropUpdate(): void {
        if (frontBackdropLoader.item) frontBackdropLoader.item.scheduleUpdate()
    }

    function scheduleStaticBackdrop(immediate: bool): void {
        if (!card.blurOn) return
        if (!card.canCaptureNow) {
            card.backdropDirty = true
            backdropCaptureTimer.stop()
            return
        }
        card.backdropDirty = false
        if (immediate) {
            card.requestFrontBackdropUpdate()
        }
        backdropCaptureTimer.restart()
    }

    function markThumbFailed(url: string): void {
        if (!url || url.length === 0 || card.failedThumbs[url]) return
        const next = Object.assign({}, card.failedThumbs)
        next[url] = true
        card.failedThumbs = next
        card.scheduleStaticBackdrop(false)
    }

    Timer {
        id: backdropCaptureTimer
        interval: 32
        repeat: false
        onTriggered: {
            if (card.canCaptureNow) {
                card.backdropDirty = false
                card.requestFrontBackdropUpdate()
            } else if (card.blurOn) {
                card.backdropDirty = true
            }
        }
    }

    Component.onCompleted: card.scheduleStaticBackdrop(true)
    onScrollingChanged: {
        if (card.scrolling) {
            card.stopBackdropTimers(true)
        } else if (card.backdropDirty && card.canCaptureNow) {
            card.scheduleStaticBackdrop(true)
        }
    }
    onHoverTransitioningChanged: {
        if (!card.hoverTransitioning && card.canCaptureNow) {
            card.requestFrontBackdropUpdate()
        }
    }
    onDarkChanged: card.scheduleStaticBackdrop(false)
    onNormalizedFolderColorChanged: card.scheduleStaticBackdrop(false)
    onStageWChanged: if (card.blurOn) backdropCaptureTimer.restart()
    onStageHChanged: if (card.blurOn) backdropCaptureTimer.restart()
    onAtlasReadyChanged: if (card.atlasReady) card.scheduleStaticBackdrop(true)
    onFolderIdChanged: {
        card.hoverActive = false
        card.failedThumbs = ({})
        card.scheduleStaticBackdrop(true)
    }
    onSamplesChanged: {
        card.failedThumbs = ({})
        card.scheduleStaticBackdrop(false)
    }
    onBlurOnChanged: card.blurOn ? card.scheduleStaticBackdrop(true) : card.stopBackdropTimers(false)
    onVisibleChanged: {
        if (card.visible) { if (card.backdropDirty) card.scheduleStaticBackdrop(true) }
        else card.stopBackdropTimers(true)
    }

    Connections {
        target: AppShellController
        function onGalleryFastScrollingChanged(): void {
            if (!AppShellController.galleryFastScrolling && !card.scrolling && card.visible && card.backdropDirty) {
                card.scheduleStaticBackdrop(true)
            }
        }
    }

    // 过滤出有效非离线且未解码失败的样本缩略图（后端最多返回 4 张，前端取前 3 张自适应成扇，失败自动递补）
    readonly property var validSampleUrls: {
        const out = []
        if (!card.samples || card.samples.length === 0) return out
        for (let i = 0; i < card.samples.length && out.length < 3; ++i) {
            const item = card.samples[i]
            if (!item || item.isOffline) continue
            const base = item.thumbUrl ? String(item.thumbUrl) : ""
            if (base.length === 0) continue
            const fullUrl = base + (base.indexOf("?") >= 0 ? "&" : "?") + "edge=384&prio=med"
            if (card.failedThumbs[fullUrl]) continue
            out.push(fullUrl)
        }
        return out
    }

    // 归一化 340×268 空间内的画片编排（顶部留白完整显露经典左折耳标签，下部自然沉入玻璃前袋折射光晕）
    // 3 张：策展三联扇（最新主图居正中领衔，左右两翼对称托举且不遮挡左折耳）
    // 2 张：画册双联叠（主图居左前，副图居右后微倾）
    // 1 张：宽幅单帧展陈（附柔和衬纸，告别破损空白卡）
    readonly property var sheetSpecs: {
        const urls = card.validSampleUrls
        const n = urls.length
        if (n >= 3) {
            return [
                { thumb: urls[1], cx: 100, cy: 118, w: 106, h: 124, r: 10, angle: -8.5, hDx: -6, hDy: -6,  hAngle: -2.6, hScale: 1.015, zOrder: 2 },
                { thumb: urls[2], cx: 242, cy: 118, w: 106, h: 124, r: 10, angle:  8.5, hDx:  6, hDy: -6,  hAngle:  2.6, hScale: 1.015, zOrder: 3 },
                { thumb: urls[0], cx: 171, cy: 108, w: 128, h: 146, r: 11, angle:  0.0, hDx:  0, hDy: -10, hAngle:  0.0, hScale: 1.035, zOrder: 4 }
            ]
        }
        if (n === 2) {
            return [
                { thumb: urls[1], cx: 222, cy: 114, w: 128, h: 138, r: 11, angle:  7.5, hDx:  6, hDy: -6,  hAngle:  2.4, hScale: 1.015, zOrder: 2 },
                { thumb: urls[0], cx: 132, cy: 110, w: 138, h: 146, r: 11, angle: -4.5, hDx: -4, hDy: -9,  hAngle: -2.0, hScale: 1.028, zOrder: 3 }
            ]
        }
        if (n === 1) {
            return [
                { thumb: urls[0], cx: 170, cy: 112, w: 186, h: 140, r: 11, angle: -1.0, hDx:  0, hDy: -9,  hAngle:  1.0, hScale: 1.030, zOrder: 3 }
            ]
        }
        return []
    }

    readonly property int displaySampleCount: card.sheetSpecs.length

    readonly property string countSummary: {
        if (card.totalCount > 0) {
            if (card.childFolderCount > 0 && card.stageW >= 172) {
                //: 文件夹卡片下方的计数摘要：子文件夹个数
                return qsTr("%n 目录", "", card.childFolderCount) + " · " + qsTr("%n 项", "", card.totalCount)
            }
            return qsTr("%n 项", "", card.totalCount)
        }
        //: 文件夹卡片下方的计数摘要：子文件夹个数
        if (card.childFolderCount > 0) return qsTr("%n 目录", "", card.childFolderCount)
        //: 文件夹卡片较窄时的计数摘要，是「空文件夹」的缩写
        return card.stageW < 150 ? qsTr("空") : qsTr("空文件夹")
    }

    // Layer 0: 轻盈克制的解析接触底影 + 环境柔影（充裕 pad 与收敛扩散半径确保静止及悬停均零裁切）
    ShaderEffect {
        id: groundShadow
        readonly property real shadowPad: 24
        readonly property real insetX: Math.max(1.5, Math.round(3 * card.s))
        readonly property real insetTop: Math.round(6 * card.s)
        readonly property real effW: Math.max(4, card.stageW - insetX * 2)
        readonly property real effH: Math.max(4, card.frontH - insetTop)
        x: insetX - shadowPad
        y: card.frontY + insetTop - shadowPad
        width: effW + shadowPad * 2
        height: effH + shadowPad * 2
        z: 0
        visible: card.visible && card.stageW > 10 && card.frontH > 4
        property real boxWidth: effW
        property real boxHeight: effH
        property real pad: shadowPad
        property real cornerRadius: Math.max(2, card.frontBotRadius - 1)
        property real ambientOffsetY: 1.8 + 1.4 * card.hoverProgress
        property real ambientBlur: 5.0 + 3.0 * card.hoverProgress
        property color contactColor: card.dark
            ? Qt.rgba(0, 0, 0, 0.15 - 0.04 * card.hoverProgress)
            : Qt.rgba(0.05, 0.05, 0.08, 0.038 - 0.008 * card.hoverProgress)
        property color ambientColor: card.dark
            ? Qt.rgba(0, 0, 0, 0.14 + 0.08 * card.hoverProgress)
            : Qt.rgba(0.05, 0.05, 0.08, 0.032 + 0.024 * card.hoverProgress)
        fragmentShader: "qrc:/qt/qml/MiaoPic/shaders/glass_shadow.frag.qsb"
    }

    Item {
        id: stageRoot
        width: card.stageW
        height: card.stageH
        z: 2

        transform: [
            Scale {
                origin.x: stageRoot.width * 0.5
                origin.y: stageRoot.height * 0.5
                xScale: card.pressScale
                yScale: card.pressScale
            },
            Translate {
                y: -2.5 * card.hoverProgress
            }
        ]

        // Layer 1 + Layer 2: 建筑背板 + 内部自适应画片扇 / 极简空态衬页
        Item {
            id: behindGlassContainer
            width: card.stageW
            height: card.stageH
            z: 2

            ShaderEffect {
                id: backplateEffect
                x: 0
                y: card.backplateY
                width: card.stageW
                height: card.backplateH
                z: 1
                visible: card.atlasReady && width > 2 && height > 2
                property var source: card.atlasReady ? card.effectiveAtlas.backplateTex : null
                property real darkMode: card.dark ? 1.0 : 0.0
                property real hoverAmount: card.hoverProgress
                property real hasFolderTint: card.hasFolderColor ? 1.0 : 0.0
                property color folderTintColor: card.parsedFolderColor
                fragmentShader: "qrc:/qt/qml/MiaoPic/shaders/folder_backplate.frag.qsb"
            }

            // 空文件夹 / 纯嵌套子目录态：克制优雅的档案衬页（零假文档骨架线）
            Item {
                visible: card.displaySampleCount === 0
                anchors.fill: parent
                z: 2

                // 若含子目录，额外呈现一层错落内衬页，一眼区分「空目录」与「子目录组」
                Rectangle {
                    visible: card.childFolderCount > 0
                    width: Math.round(218 * card.s)
                    height: Math.round(104 * card.s)
                    x: Math.round((card.stageW - width) * 0.5)
                    y: Math.round(74 * card.s - 5 * card.s * card.hoverProgress)
                    radius: Math.max(4, Math.round(10 * card.s))
                    antialiasing: true
                    border.width: 1
                    border.color: card.dark ? "#18FFFFFF" : "#12121218"
                    color: card.dark ? "#202027" : "#F1F1F5"
                }

                Rectangle {
                    width: Math.round(248 * card.s)
                    height: Math.round(112 * card.s)
                    x: Math.round((card.stageW - width) * 0.5)
                    y: Math.round(86 * card.s - 3.5 * card.s * card.hoverProgress)
                    radius: Math.max(4, Math.round(11 * card.s))
                    antialiasing: true
                    border.width: 1
                    border.color: card.dark ? "#1EFFFFFF" : "#14121218"
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: card.dark ? "#282830" : "#FAFBFD" }
                        GradientStop { position: 1.0; color: card.dark ? "#1E1E24" : "#EEEEF3" }
                    }
                }
            }

            // 单图展陈时的精装裱背衬（微倾 3.8° 衬托主图纵深，不遮挡左折耳也不伪装缺失缩略图）
            Rectangle {
                visible: card.displaySampleCount === 1
                width: Math.round(176 * card.s)
                height: Math.round(132 * card.s)
                x: Math.round((card.stageW - width) * 0.5 + 8 * card.s)
                y: Math.round(46 * card.s - 4 * card.s * card.hoverProgress)
                z: 2
                radius: Math.max(4, Math.round(11 * card.s))
                antialiasing: true
                border.width: 1
                border.color: card.dark ? "#1EFFFFFF" : "#16121218"
                gradient: Gradient {
                    GradientStop { position: 0.0; color: card.dark ? "#2A2A32" : "#FBFBFE" }
                    GradientStop { position: 1.0; color: card.dark ? "#1E1E25" : "#ECECF2" }
                }
                transform: Rotation {
                    origin.x: Math.round(88 * card.s)
                    origin.y: Math.round(66 * card.s)
                    angle: 3.8 + 1.8 * card.hoverProgress
                }
            }

            // 自适应画片扇（1~3 张真实缩略图 + 解析软投影着色器）
            Repeater {
                model: card.sheetSpecs
                delegate: Item {
                    id: sheetDelegate
                    required property var modelData
                    required property int index

                    property int artRetry: 0
                    readonly property string baseThumbUrl: (modelData && modelData.thumb) ? String(modelData.thumb) : ""
                    readonly property real padPx: 10.0
                    readonly property real innerW: Math.round(modelData.w * card.s)
                    readonly property real innerH: Math.round(modelData.h * card.s)
                    readonly property real cardRadius: Math.max(4, Math.round(modelData.r * card.s))
                    readonly property real hoverScale: 1.0 + (modelData.hScale - 1.0) * card.hoverProgress

                    width: innerW + padPx * 2
                    height: innerH + padPx * 2
                    z: modelData.zOrder
                    x: Math.round((modelData.cx + modelData.hDx * card.hoverProgress) * card.s - width * 0.5)
                    y: Math.round((modelData.cy + modelData.hDy * card.hoverProgress) * card.s - height * 0.5)

                    transform: [
                        Scale {
                            origin.x: sheetDelegate.width * 0.5
                            origin.y: sheetDelegate.height * 0.5
                            xScale: sheetDelegate.hoverScale
                            yScale: sheetDelegate.hoverScale
                        },
                        Rotation {
                            origin.x: sheetDelegate.width * 0.5
                            origin.y: sheetDelegate.height * 0.5
                            angle: sheetDelegate.modelData.angle + sheetDelegate.modelData.hAngle * card.hoverProgress
                        }
                    ]

                    onBaseThumbUrlChanged: {
                        sheetDelegate.artRetry = 0
                        sheetRetryTimer.stop()
                    }

                    Timer {
                        id: sheetRetryTimer
                        interval: 260
                        repeat: false
                        onTriggered: {
                            if (card.galleryActive && sheetDelegate.baseThumbUrl.length > 0 && sheetArtImg.status === Image.Error && sheetDelegate.artRetry < 1) {
                                sheetDelegate.artRetry = 1
                            }
                        }
                    }

                    // 零 FBO 原生缩略图纹理源（滚出视口立即置空释放 RAM/VRAM）
                    Image {
                        id: sheetArtImg
                        width: 1; height: 1; z: -10; opacity: 0.001
                        asynchronous: true; cache: false; smooth: true; mipmap: AppShellController.thumbMode === "quality"
                        visible: card.galleryActive && card.visible && sheetDelegate.baseThumbUrl.length > 0 && status === Image.Ready
                        source: (card.galleryActive && card.visible && card.folderId.length > 0 && sheetDelegate.baseThumbUrl.length > 0)
                            ? (sheetDelegate.artRetry > 0 ? (sheetDelegate.baseThumbUrl + "&retry=" + sheetDelegate.artRetry) : sheetDelegate.baseThumbUrl)
                            : ""
                        onStatusChanged: {
                            if (status === Image.Ready) {
                                sheetRetryTimer.stop()
                                card.scheduleStaticBackdrop(false)
                            } else if (status === Image.Error && card.galleryActive) {
                                if (sheetDelegate.artRetry < 1) {
                                    sheetRetryTimer.restart()
                                } else {
                                    card.markThumbFailed(sheetDelegate.baseThumbUrl)
                                }
                            }
                        }
                    }

                    // 异步解码期间的柔和中性占位（解码完成后平滑淡出，无刺眼闪白）
                    Rectangle {
                        visible: sheetArtImg.status !== Image.Ready
                        x: sheetDelegate.padPx
                        y: sheetDelegate.padPx
                        width: sheetDelegate.innerW
                        height: sheetDelegate.innerH
                        radius: sheetDelegate.cardRadius
                        antialiasing: true
                        color: Theme.bgCardMedia
                        border.width: 1
                        border.color: card.dark ? "#1EFFFFFF" : "#14121218"
                    }

                    // 真实样本画片（单 Pass 解析软阴影 + Cover 裁切 + 精密内高光描边）
                    ShaderEffect {
                        anchors.fill: parent
                        visible: sheetArtImg.status === Image.Ready && width > 2 && height > 2
                        opacity: visible ? 1.0 : 0.0
                        Behavior on opacity {
                            NumberAnimation { duration: Theme.animMicro; easing.type: Easing.OutCubic }
                        }
                        onOpacityChanged: if (opacity >= 0.99 && card.canCaptureNow) card.requestFrontBackdropUpdate()
                        smooth: true; antialiasing: true
                        property var source: sheetArtImg
                        property real itemWidth: width
                        property real itemHeight: height
                        property real imgWidth: Math.max(1, sheetArtImg.implicitWidth)
                        property real imgHeight: Math.max(1, sheetArtImg.implicitHeight)
                        property real radius: sheetDelegate.cardRadius
                        property real padPx: sheetDelegate.padPx
                        property real darkMode: card.dark ? 1.0 : 0.0
                        fragmentShader: "qrc:/qt/qml/MiaoPic/shaders/folder_sheet.frag.qsb"
                    }
                }
            }
        }

        // Layer 3: 前景 8px Fluent 亚克力磨砂玻璃袋（静止/滚动零 FBO 重绘；仅单个卡片悬停过渡 185ms 实时折射）
        Item {
            id: frontGlassFlap
            x: 0
            y: card.frontY
            width: card.stageW
            height: card.frontH
            z: 6

            // 懒加载 8px 连续高斯亚克力管线：滚出视口或关闭磨砂时立即销毁释放显存与 D3D11 资源池
            Loader {
                id: frontBackdropLoader
                anchors.fill: parent
                active: card.blurOn
                onLoaded: card.scheduleStaticBackdrop(true)
                sourceComponent: Component {
                    Item {
                        id: folderBlurPipe
                        anchors.fill: parent

                        readonly property bool liveCapture: card.canCaptureNow && card.hoverTransitioning
                        readonly property alias blurTexture: folderAcrylicSource

                        function scheduleUpdate(): void {
                            folderBackdropCapture.scheduleUpdate()
                            folderAcrylicSource.scheduleUpdate()
                            if (!folderBlurPipe.liveCapture) {
                                folderBlurRelayTimer.restart()
                                folderBlurSettleTimer.restart()
                            }
                        }

                        Timer {
                            id: folderBlurRelayTimer
                            interval: 16
                            repeat: false
                            onTriggered: if (card.blurOn) folderAcrylicSource.scheduleUpdate()
                        }
                        Timer {
                            id: folderBlurSettleTimer
                            interval: 48
                            repeat: false
                            onTriggered: if (card.blurOn) folderAcrylicSource.scheduleUpdate()
                        }

                        // 阶段 A：0.5× 抓拍前袋与上沿安全留白区域
                        ShaderEffectSource {
                            id: folderBackdropCapture
                            x: 0
                            y: 0
                            width: card.blurTexW
                            height: card.blurTexH
                            sourceItem: behindGlassContainer
                            live: folderBlurPipe.liveCapture
                            hideSource: false
                            sourceRect: Qt.rect(0, card.captureY, card.stageW, card.captureH)
                            textureSize: Qt.size(card.blurTexW, card.blurTexH)
                            smooth: true
                            visible: false
                        }

                        // 阶段 B：真可分离多级高斯金字塔柔焦（0.5× 下 blurMax=24 等效屏幕 8px 亚克力模糊，零格子伪影）
                        MultiEffect {
                            id: folderBlurEffect
                            x: 0
                            y: 0
                            width: card.blurTexW
                            height: card.blurTexH
                            source: folderBackdropCapture
                            autoPaddingEnabled: false
                            blurEnabled: true
                            blurMax: Math.max(16, Math.round(Theme.folderGlassBlurMax * Theme.glassCaptureScale))
                            blur: Theme.folderGlassBlurStrength
                            blurMultiplier: Theme.folderGlassBlurMultiplier
                            saturation: Theme.glassSaturation
                        }

                        // 阶段 C：1:1 对齐柔焦纹理，供 folder_glass_front.frag 单次采样合成
                        ShaderEffectSource {
                            id: folderAcrylicSource
                            x: 0
                            y: 0
                            width: card.blurTexW
                            height: card.blurTexH
                            sourceItem: folderBlurEffect
                            hideSource: true
                            live: folderBlurPipe.liveCapture
                            smooth: true
                            textureSize: Qt.size(card.blurTexW, card.blurTexH)
                            visible: false
                        }
                    }
                }
            }

            ShaderEffect {
                anchors.fill: parent
                visible: card.atlasReady && width > 2 && height > 2
                property var backdropSource: (card.blurOn && frontBackdropLoader.item) ? frontBackdropLoader.item.blurTexture : (card.atlasReady ? card.effectiveAtlas.frontMaskTex : null)
                property var maskSource: card.atlasReady ? card.effectiveAtlas.frontMaskTex : null
                property var overlaySource: card.atlasReady ? card.effectiveAtlas.frontOverlayTex : null
                property real blurEnabled: (card.blurOn && frontBackdropLoader.item) ? 1.0 : 0.0
                property real darkMode: card.dark ? 1.0 : 0.0
                property real hoverAmount: card.hoverProgress
                property real luminosityOpacity: Theme.folderGlassLuminosity
                property real vibrancy: Theme.glassVibrancy
                property real hasFolderTint: card.hasFolderColor ? 1.0 : 0.0
                property vector4d uvRect: card.captureUvRect
                property color folderTintColor: card.parsedFolderColor
                fragmentShader: "qrc:/qt/qml/MiaoPic/shaders/folder_glass_front.frag.qsb"
            }
        }

        // Layer 4: 精密双阶排版（去除冗赘大胶囊，主标题独占满宽、次级计数克制退居下排、悬停轻现进入箭头）
        Column {
            id: labelStack
            readonly property real padH: Math.max(10, Math.round(18 * card.s))
            readonly property real padB: Math.max(7, Math.round(15 * card.s))

            x: padH
            width: Math.max(20, card.stageW - padH * 2)
            anchors.bottom: parent.bottom
            anchors.bottomMargin: card.bottomPad + padB
            spacing: card.stageW < 156 ? 1 : 2
            z: 10

            // 主层级：自定义色标圆点（可选）+ 清晰加粗文件夹名称
            Item {
                width: parent.width
                height: nameLabel.implicitHeight

                Rectangle {
                    id: colorGem
                    visible: card.hasFolderColor
                    width: card.stageW < 156 ? 6 : 7
                    height: width
                    radius: width * 0.5
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    color: card.parsedFolderColor
                    border.width: 0.75
                    border.color: Theme.borderStrong
                }

                MText {
                    id: nameLabel
                    anchors.left: colorGem.visible ? colorGem.right : parent.left
                    anchors.leftMargin: colorGem.visible ? 6 : 0
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: card.folderName
                    color: Theme.textPrimary
                    fontSize: card.stageW < 150 ? Theme.fontSizeXs : (card.stageW < 210 ? Theme.fontSizeSm : (card.stageW < 268 ? Theme.fontSizeMd : Theme.fontSizeLg))
                    fontWeight: Theme.weightEmphasis
                    elideRight: true
                }
            }

            // 次层级：静谧计数 + 悬停轻盈滑入的方向箭头
            Item {
                width: parent.width
                height: Math.max(countLabel.implicitHeight, enterChevron.height)

                MText {
                    id: countLabel
                    anchors.left: parent.left
                    anchors.right: enterChevron.left
                    anchors.rightMargin: 4
                    anchors.verticalCenter: parent.verticalCenter
                    text: card.countSummary
                    color: Theme.textSecondary
                    opacity: (card.totalCount > 0 || card.childFolderCount > 0) ? 0.88 : 0.62
                    tabularNums: true
                    fontSize: card.stageW < 220 ? Theme.fontSize2xs : Theme.fontSizeXs
                    fontWeight: Theme.weightRegular
                    elideRight: true
                }

                MIcon {
                    id: enterChevron
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    name: "chevron-right"
                    size: card.stageW < 156 ? 10 : 12
                    color: card.hasFolderColor ? card.parsedFolderColor : Theme.textSecondary
                    opacity: card.hoverProgress * 0.85
                    transform: Translate {
                        x: -4.0 * (1.0 - card.hoverProgress)
                    }
                }
            }
        }
    }

    MouseArea {
        id: hitArea
        x: 0
        y: 0
        width: card.stageW
        height: card.stageH
        z: 20
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onEntered: if (!card.scrolling && !AppShellController.galleryFastScrolling) card.hoverActive = true
        onExited: card.hoverActive = false
        onClicked: (m) => m.button === Qt.RightButton
            ? card.contextMenuRequested(card.folderId, card.folderName, card.folderColor, hitArea, m.x, m.y)
            : card.clicked(card.folderId)
    }
}
