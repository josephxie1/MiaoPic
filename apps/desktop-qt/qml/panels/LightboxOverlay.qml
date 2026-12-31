pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import MiaoPic

Item {
    id: lightbox

    property bool open: false
    property bool closing: false
    property int currentIndex: -1
    property bool occludedByOverlay: false
    property real revealProgress: 0.0
    property var heroRect: null
    property bool pendingOpenReveal: false
    property var standaloneMeta: null
    property string trackedAssetId: ""
    property int snapshotRev: 0

    // 视图交互状态
    property real zoomScale: 1.0
    property real panX: 0.0
    property real panY: 0.0
    property bool lockZoom: false
    property int bgMode: 0       // 0: 暗黑 | 1: 中灰 | 2: 浅灰 | 3: 棋盘格透明底
    property bool mirrorX: false
    property bool mirrorY: false
    property int rotationDeg: 0
    property bool grayscaleMode: false
    property int gridMode: 0     // 0: 关 | 1: 三分 | 2: 黄金 | 3: 中心对角 | 4: 4×4
    property bool eyedropperMode: false
    property bool annotateMode: false
    property bool cropSearchMode: false
    property bool pinsVisible: true
    property bool slideshowActive: false
    property bool filmstripOpen: false
    property bool barVisible: true
    property string debouncedPreviewUrl: ""
    property int previewRetryCount: 0
    property bool previewFromRamCache: false
    property real hdrExposureEv: 0.0
    property int hdrToneMapMode: 0
    property bool rawLinearDevelop: false

    readonly property bool standaloneMode: lightbox.standaloneMeta !== null
    readonly property bool activeDisplay: lightbox.open || lightbox.closing
    readonly property int totalCount: lightbox.standaloneMode ? 1 : LibraryController.currentAssetCount
    readonly property var currentMeta: {
        const _rev = lightbox.snapshotRev
        if (!lightbox.activeDisplay) return ({})
        if (lightbox.standaloneMode) return lightbox.standaloneMeta
        if (lightbox.currentIndex >= 0 && lightbox.currentIndex < LibraryController.currentAssetCount) {
            return LibraryController.assetAt(lightbox.currentIndex)
        }
        return ({})
    }
    readonly property string currentAssetId: currentMeta && currentMeta.id ? String(currentMeta.id) : ""
    readonly property string currentThumbUrl: currentMeta && currentMeta.thumbUrl ? String(currentMeta.thumbUrl) : ""
    readonly property string currentThumbPlaceholderUrl: {
        const u = lightbox.currentThumbUrl
        if (u.length === 0) return ""
        if (u.indexOf("image://miaopic-thumb/") === 0 && u.indexOf("edge=") < 0) {
            const edge = LibraryController.displayThumbEdge
            if (edge > 0 && edge < AppShellController.recommendedThumbBucket) {
                return u + (u.indexOf("?") >= 0 ? "&" : "?") + "edge=" + edge
            }
        }
        return u
    }
    readonly property string currentPreviewUrl: currentMeta && currentMeta.previewUrl ? String(currentMeta.previewUrl) : ""
    readonly property string currentAbsPath: currentMeta && currentMeta.absPath ? String(currentMeta.absPath) : ""
    readonly property string currentExt: currentMeta && currentMeta.ext ? String(currentMeta.ext).toUpperCase() : ""
    readonly property string currentHdrType: currentMeta && currentMeta.hdrType ? String(currentMeta.hdrType) : "none"
    readonly property string currentColorMode: currentMeta && currentMeta.colorMode ? String(currentMeta.colorMode).toUpperCase() : "RGB"
    readonly property int currentBitDepth: currentMeta && currentMeta.bitDepth ? Number(currentMeta.bitDepth) : 8
    readonly property string currentIccProfile: currentMeta && currentMeta.iccProfile ? String(currentMeta.iccProfile) : ""
    readonly property string currentColorBadge: currentMeta && currentMeta.colorBadge ? String(currentMeta.colorBadge) : ""
    readonly property bool currentIsRaw: ["DNG", "CR2", "CR3", "CRW", "NEF", "NRW", "ARW", "SRF", "SR2", "RAF", "ORF", "RW2", "PEF", "SRW", "3FR", "FFF", "IIQ", "RWL", "ERF", "DCR", "KDC", "MRW", "X3F", "RAW"].indexOf(currentExt) >= 0
    readonly property bool currentIsHdr: (currentMeta && currentMeta.isHdr === true) || (currentHdrType.length > 0 && currentHdrType !== "none")
    readonly property bool currentNeedsWidePipeline: currentIsHdr || currentIsRaw
        || currentColorBadge.length > 0 || currentColorMode === "CMYK" || currentBitDepth > 8
        || (currentIccProfile.length > 0
            && currentIccProfile.toLowerCase().indexOf("srgb") < 0
            && currentIccProfile.toLowerCase() !== "grayscale")
    readonly property bool isOffline: currentMeta && currentMeta.isOffline === true
    readonly property int naturalW: currentMeta && currentMeta.naturalWidth ? Number(currentMeta.naturalWidth) : 0
    readonly property int naturalH: currentMeta && currentMeta.naturalHeight ? Number(currentMeta.naturalHeight) : 0
    readonly property bool isOversizedImage: naturalW > 8192 || naturalH > 8192 || (naturalW * naturalH) > 64000000

    function dismissActiveTool(): bool {
        if (lightbox.cropSearchMode) { lightbox.cropSearchMode = false; return true }
        if (lightbox.eyedropperMode) { lightbox.eyedropperMode = false; return true }
        if (lightbox.annotateMode) { lightbox.annotateMode = false; return true }
        return false
    }
    readonly property bool candidateAnimated: ["GIF", "PNG", "APNG", "WEBP"].indexOf(currentExt) >= 0
    readonly property bool useTiledPipeline: lightbox.activeDisplay && !lightbox.isOffline && lightbox.currentAbsPath.length > 0 && lightbox.isOversizedImage
    readonly property bool useHdrGpuPipeline: lightbox.activeDisplay && !lightbox.isOffline && lightbox.currentAbsPath.length > 0
        && !lightbox.useTiledPipeline && (lightbox.currentNeedsWidePipeline || ColorController.softProofEnabled)
    readonly property bool hdrPipelineFailed: lightbox.useHdrGpuPipeline && hdrStageItem.status === "error"
    readonly property bool tiledPipelineFailed: lightbox.useTiledPipeline && tiledStageItem.status === "error"
    readonly property bool usePreviewImgPipeline: lightbox.activeDisplay && !lightbox.isOffline
        && ((!lightbox.useHdrGpuPipeline && !lightbox.useTiledPipeline) || lightbox.hdrPipelineFailed || lightbox.tiledPipelineFailed)
    readonly property string effectivePreviewSource: {
        if (!lightbox.usePreviewImgPipeline || lightbox.debouncedPreviewUrl.length === 0) return ""
        if (lightbox.previewRetryCount <= 0) return lightbox.debouncedPreviewUrl
        const sep = lightbox.debouncedPreviewUrl.indexOf("?") >= 0 ? "&" : "?"
        return lightbox.debouncedPreviewUrl + sep + "retry=" + lightbox.previewRetryCount
    }
    readonly property bool useAnimPipeline: lightbox.activeDisplay && !lightbox.isOffline && lightbox.currentAbsPath.length > 0
        && !lightbox.useTiledPipeline && !lightbox.useHdrGpuPipeline && lightbox.candidateAnimated
    readonly property bool animActiveShowing: lightbox.useAnimPipeline && animStageItem.animated && animStageItem.hasFrame
    readonly property bool firstFrameReady: lightbox.isOffline
        || thumbImg.readyForCurrent
        || previewImg.readyForCurrent
        || (lightbox.useHdrGpuPipeline && hdrStageItem.status === "ready")
        || (lightbox.useTiledPipeline && tiledStageItem.status === "ready")
        || lightbox.animActiveShowing

    readonly property real inspectorReserve: AppShellController.inspectorOpen ? Theme.inspectorWidth : 0
    // 原生 HDR 子视口底部固定预留底栏安全区（与 barVisible 解耦），杜绝 1.8s 闲置淡隐/鼠标移动反复重建 DXGI SwapChain 且绝不遮挡底栏
    readonly property real hdrBottomReserve: lightbox.useHdrGpuPipeline ? 116 : 0
    readonly property real stageCenterY: (stageArea.height - lightbox.hdrBottomReserve) * 0.5
    readonly property real availW: Math.max(120, stageArea.width - inspectorReserve - 32)
    readonly property real availH: Math.max(120, stageArea.height - (lightbox.filmstripOpen ? 168 : (lightbox.useHdrGpuPipeline ? 132 : 124)))
    readonly property real aspect: (naturalW > 0 && naturalH > 0) ? (naturalW / naturalH) : 1.0
    readonly property real fittedW: (availW / availH > aspect) ? (availH * aspect) : availW
    readonly property real fittedH: (availW / availH > aspect) ? availH : (availW / aspect)
    readonly property real actualZoomScale: (naturalW > 0 && fittedW > 1) ? Math.max(1.0, naturalW / fittedW) : 1.0
    readonly property real maxZoomScale: Math.max(12.0, Math.min(64.0, lightbox.actualZoomScale * 2.0))
    readonly property int displayZoomPercent: Math.round((naturalW > 0 && fittedW > 1) ? ((fittedW * zoomScale / naturalW) * 100) : (zoomScale * 100))
    readonly property bool isFitMode: Math.abs(lightbox.zoomScale - 1.0) < 0.03
    readonly property bool hasHeroRect: lightbox.heroRect !== null && lightbox.heroRect !== undefined
        && Number(lightbox.heroRect.w) > 8 && Number(lightbox.heroRect.h) > 8
    readonly property real targetFrameW: lightbox.fittedW * lightbox.zoomScale
    readonly property real targetFrameH: lightbox.fittedH * lightbox.zoomScale
    readonly property real targetFrameX: (stageArea.width - lightbox.inspectorReserve - lightbox.targetFrameW) * 0.5 + lightbox.panX
    readonly property real targetFrameY: lightbox.stageCenterY - lightbox.targetFrameH * 0.5 + lightbox.panY
    readonly property real targetFrameCx: lightbox.targetFrameX + lightbox.targetFrameW * 0.5
    readonly property real targetFrameCy: lightbox.targetFrameY + lightbox.targetFrameH * 0.5
    readonly property real heroStartCx: lightbox.hasHeroRect
        ? (Number(lightbox.heroRect.x) + Number(lightbox.heroRect.w) * 0.5)
        : lightbox.targetFrameCx
    readonly property real heroStartCy: lightbox.hasHeroRect
        ? (Number(lightbox.heroRect.y) + Number(lightbox.heroRect.h) * 0.5)
        : (lightbox.targetFrameCy + 14)
    readonly property real heroStartScale: lightbox.hasHeroRect
        ? Math.max(0.12, Math.min(0.96, Math.min(Number(lightbox.heroRect.w) / Math.max(1, lightbox.targetFrameW), Number(lightbox.heroRect.h) / Math.max(1, lightbox.targetFrameH))))
        : 0.90
    readonly property real animFrameScale: lightbox.revealProgress >= 0.999 ? 1.0
        : (lightbox.heroStartScale + (1.0 - lightbox.heroStartScale) * lightbox.revealProgress)
    readonly property real animFrameOffsetX: lightbox.revealProgress >= 0.999 ? 0.0
        : ((lightbox.heroStartCx - lightbox.targetFrameCx) * (1.0 - lightbox.revealProgress))
    readonly property real animFrameOffsetY: lightbox.revealProgress >= 0.999 ? 0.0
        : ((lightbox.heroStartCy - lightbox.targetFrameCy) * (1.0 - lightbox.revealProgress))
    readonly property real chromeRevealOpacity: Math.max(0.0, Math.min(1.0, (lightbox.revealProgress - 0.30) / 0.70))

    signal requestClose()
    signal closeFinished()

    function startOpenReveal(): void {
        if (!lightbox.open || !lightbox.pendingOpenReveal) return
        lightbox.pendingOpenReveal = false
        revealFallbackTimer.stop()
        closeAnim.stop()
        openAnim.restart()
    }

    function finishCloseTeardown(): void {
        if (lightbox.open) return
        lightbox.closing = false
        lightbox.revealProgress = 0.0
        lightbox.heroRect = null
        previewRetryTimer.stop()
        lightbox.previewRetryCount = 0
        hdrStageItem.prepareForSwitch()
        tiledStageItem.prepareForSwitch()
        animStageItem.prepareForSwitch()
        thumbImg.loadedSource = ""
        previewImg.loadedSource = ""
        lightbox.debouncedPreviewUrl = ""
        lightbox.currentIndex = -1
        lightbox.standaloneMeta = null
        lightbox.trackedAssetId = ""
        lightbox.closeFinished()
    }

    onFirstFrameReadyChanged: {
        if (lightbox.firstFrameReady && lightbox.pendingOpenReveal) lightbox.startOpenReveal()
    }

    function resetFit(): void { lightbox.zoomScale = 1.0; lightbox.panX = 0.0; lightbox.panY = 0.0 }
    function setActualSize(): void { lightbox.zoomScale = Math.max(0.25, Math.min(lightbox.maxZoomScale, lightbox.actualZoomScale)); lightbox.panX = 0.0; lightbox.panY = 0.0 }
    function toggleFitAndActual(): void { lightbox.isFitMode ? lightbox.setActualSize() : lightbox.resetFit() }
    function cycleBg(): void { lightbox.bgMode = (lightbox.bgMode + 1) % 4 }
    function prev(): void { goTo(lightbox.currentIndex - 1) }
    function next(): void { goTo(lightbox.currentIndex + 1) }
    function rotateCw(): void { lightbox.rotationDeg = (lightbox.rotationDeg + 90) % 360 }
    function rotateCcw(): void { lightbox.rotationDeg = (lightbox.rotationDeg + 270) % 360 }
    function cycleGrid(): void { lightbox.gridMode = (lightbox.gridMode + 1) % 5 }
    function wakeChrome(): void { lightbox.barVisible = true; barIdleTimer.restart() }

    function toggleEyedropper(): void {
        lightbox.eyedropperMode = !lightbox.eyedropperMode
        if (lightbox.eyedropperMode) { lightbox.annotateMode = false; lightbox.cropSearchMode = false }
    }
    function toggleAnnotate(): void {
        lightbox.annotateMode = !lightbox.annotateMode
        if (lightbox.annotateMode) { lightbox.eyedropperMode = false; lightbox.cropSearchMode = false; lightbox.pinsVisible = true }
    }
    function toggleCropSearch(): void {
        lightbox.cropSearchMode = !lightbox.cropSearchMode
        if (lightbox.cropSearchMode) { lightbox.eyedropperMode = false; lightbox.annotateMode = false; lightbox.wakeChrome() }
    }
    function toggleSlideshow(): void {
        lightbox.slideshowActive = !lightbox.slideshowActive
        if (lightbox.slideshowActive) {
            slideshowTimer.restart()
            AppShellController.showToast(qsTr("已开始幻灯片播放（%n 秒/张，按 P 暂停）", "", AppShellController.slideshowIntervalSec), "info")
        } else slideshowTimer.stop()
    }

    function resetSessionForOpen(targetIndex: int, standalone: var, sourceRect: var, clearStage: bool, preloadNeighbors: bool): void {
        openAnim.stop(); closeAnim.stop(); revealFallbackTimer.stop(); previewRetryTimer.stop()
        lightbox.closing = false
        lightbox.heroRect = (sourceRect !== undefined && sourceRect !== null) ? sourceRect : null
        lightbox.revealProgress = 0.0
        lightbox.previewRetryCount = 0
        if (clearStage) {
            hdrStageItem.prepareForSwitch()
            tiledStageItem.prepareForSwitch()
            animStageItem.prepareForSwitch()
            thumbImg.loadedSource = ""
            previewImg.loadedSource = ""
            lightbox.debouncedPreviewUrl = ""
            lightbox.currentIndex = targetIndex
        }
        lightbox.standaloneMeta = standalone
        lightbox.resetFit()
        lightbox.mirrorX = false; lightbox.mirrorY = false; lightbox.rotationDeg = 0
        lightbox.grayscaleMode = false; lightbox.eyedropperMode = false; lightbox.annotateMode = false; lightbox.cropSearchMode = false; lightbox.slideshowActive = false
        lightbox.bgMode = ({ dark: 0, mid: 1, light: 2, checker: 3 })[AppShellController.lightboxDefaultBg] ?? (Theme.isDark ? 0 : 2)
        lightbox.hdrExposureEv = 0.0; lightbox.hdrToneMapMode = 0; lightbox.rawLinearDevelop = false
        lightbox.pendingOpenReveal = true
        lightbox.open = true
        lightbox.trackedAssetId = lightbox.currentAssetId
        lightbox.wakeChrome()
        previewDebounceTimer.stop()
        lightbox.previewFromRamCache = TransferController.hasCachedPreview(lightbox.currentAssetId)
        lightbox.debouncedPreviewUrl = lightbox.currentPreviewUrl
        if (preloadNeighbors) preloadTimer.restart()
        OrganizeController.loadAssetDetail(lightbox.currentAssetId)
        StudioController.loadAnnotations(lightbox.currentAssetId)
        if (lightbox.firstFrameReady) lightbox.startOpenReveal()
        else revealFallbackTimer.restart()
    }

    function openAt(index: int, sourceRect: var): void {
        if (LibraryController.currentAssetCount <= 0) return
        lightbox.standaloneMeta = null
        const clamped = Math.max(0, Math.min(LibraryController.currentAssetCount - 1, index))
        if (lightbox.open && clamped === lightbox.currentIndex) { lightbox.wakeChrome(); return }
        const sameAsPrevious = (lightbox.closing && clamped === lightbox.currentIndex)
        lightbox.resetSessionForOpen(clamped, null, sourceRect, !sameAsPrevious, true)
    }

    function openStandalone(meta: var): void {
        if (!meta || !meta.id || String(meta.id).length === 0) return
        lightbox.resetSessionForOpen(-1, meta, null, true, false)
    }

    function close(targetRect: var): void {
        if (!lightbox.open) return
        openAnim.stop(); revealFallbackTimer.stop(); previewRetryTimer.stop()
        previewDebounceTimer.stop(); preloadTimer.stop(); barIdleTimer.stop(); slideshowTimer.stop()
        lightbox.pendingOpenReveal = false
        lightbox.slideshowActive = false; lightbox.eyedropperMode = false; lightbox.annotateMode = false; lightbox.gridMode = 0
        StudioController.clearSampleCache()
        TransferController.scheduleLightboxCacheTrim()
        if (targetRect !== undefined) lightbox.heroRect = targetRect
        lightbox.closing = true
        lightbox.open = false
        if (lightbox.revealProgress <= 0.02 || hdrStageItem.nativeHdrWindowActive) {
            Qt.callLater(() => lightbox.finishCloseTeardown())
        } else {
            closeAnim.from = lightbox.revealProgress
            closeAnim.restart()
        }
    }

    function goTo(index: int): void {
        if (!lightbox.open || lightbox.standaloneMeta !== null || lightbox.totalCount <= 0) return
        const clamped = Math.max(0, Math.min(lightbox.totalCount - 1, index))
        if (clamped === lightbox.currentIndex) return
        previewRetryTimer.stop()
        lightbox.previewRetryCount = 0
        if (lightbox.pendingOpenReveal || openAnim.running) {
            lightbox.pendingOpenReveal = false
            revealFallbackTimer.stop()
            openAnim.stop()
            lightbox.revealProgress = 1.0
        }
        lightbox.heroRect = null
        const nextMeta = LibraryController.assetAt(clamped)
        if ((nextMeta && nextMeta.absPath ? String(nextMeta.absPath) : "") !== lightbox.currentAbsPath) {
            hdrStageItem.prepareForSwitch()
            tiledStageItem.prepareForSwitch()
            animStageItem.prepareForSwitch()
        }
        thumbImg.loadedSource = ""
        previewImg.loadedSource = ""
        lightbox.debouncedPreviewUrl = ""
        lightbox.currentIndex = clamped
        lightbox.trackedAssetId = lightbox.currentAssetId
        lightbox.hdrExposureEv = 0.0; lightbox.rawLinearDevelop = false
        if (!lightbox.lockZoom) lightbox.resetFit()
        if (TransferController.hasCachedPreview(lightbox.currentAssetId)) {
            previewDebounceTimer.stop(); lightbox.previewFromRamCache = true; lightbox.debouncedPreviewUrl = lightbox.currentPreviewUrl
        } else {
            lightbox.previewFromRamCache = false; previewDebounceTimer.restart()
        }
        preloadTimer.restart(); lightbox.wakeChrome()
        OrganizeController.loadAssetDetail(lightbox.currentAssetId)
        StudioController.loadAnnotations(lightbox.currentAssetId)
    }

    function zoomAt(cursorX: real, cursorY: real, factor: real): void {
        const oldScale = lightbox.zoomScale, nextScale = Math.max(0.25, Math.min(lightbox.maxZoomScale, oldScale * factor))
        if (Math.abs(nextScale - oldScale) < 0.0005) return
        const r = nextScale / oldScale - 1.0
        lightbox.panX -= (cursorX - (stageArea.width - lightbox.inspectorReserve) * 0.5 - lightbox.panX) * r
        lightbox.panY -= (cursorY - lightbox.stageCenterY - lightbox.panY) * r
        lightbox.zoomScale = nextScale
        if (nextScale <= 1.01) { lightbox.panX = 0.0; lightbox.panY = 0.0 }
    }

    Connections {
        target: LibraryController
        function onSnapshotChanged(): void {
            lightbox.snapshotRev += 1
            if (!lightbox.open) return
            if (lightbox.standaloneMode) return
            if (LibraryController.currentAssetCount <= 0) {
                hdrStageItem.prepareForSwitch()
                tiledStageItem.prepareForSwitch()
                animStageItem.prepareForSwitch()
                lightbox.close(null)
                return
            }
            const prevId = lightbox.trackedAssetId
            if (prevId.length > 0) {
                const foundIdx = LibraryController.indexForAssetId(prevId)
                if (foundIdx >= 0) {
                    if (foundIdx !== lightbox.currentIndex) {
                        lightbox.currentIndex = foundIdx
                    }
                    return
                }
                hdrStageItem.prepareForSwitch()
                tiledStageItem.prepareForSwitch()
                animStageItem.prepareForSwitch()
                lightbox.close(null)
                return
            }
            if (lightbox.currentIndex >= LibraryController.currentAssetCount) {
                lightbox.goTo(LibraryController.currentAssetCount - 1)
            }
        }
    }

    Connections {
        target: OrganizeController
        function onDetailChanged(): void {
            if (!lightbox.standaloneMode || !lightbox.standaloneMeta) return
            const d = OrganizeController.activeDetail
            if (!d || !d.id || String(d.id) !== String(lightbox.standaloneMeta.id || "")) return
            const prev = lightbox.standaloneMeta
            const nw = Number(d.naturalWidth || prev.naturalWidth || 0)
            const nh = Number(d.naturalHeight || prev.naturalHeight || 0)
            lightbox.standaloneMeta = {
                id: String(d.id),
                fileName: String(d.fileName || prev.fileName || ""),
                ext: String(d.extUpper || d.ext || prev.ext || "").toUpperCase(),
                absPath: String(d.absPath || prev.absPath || ""),
                thumbUrl: String(prev.thumbUrl || d.thumbUrl || ("image://miaopic-thumb/asset/" + String(d.id))),
                previewUrl: String(prev.previewUrl || ("image://miaopic-preview/asset/" + String(d.id))),
                naturalWidth: nw,
                naturalHeight: nh,
                dimensions: String(d.dimensions || prev.dimensions || ((nw > 0 && nh > 0) ? (nw + "×" + nh + " px") : "—")),
                hdrType: String(d.hdrType || prev.hdrType || "none"),
                isHdr: Boolean(d.isHdr === true || prev.isHdr === true),
                colorMode: String(d.colorMode || prev.colorMode || "RGB"),
                bitDepth: Number(d.bitDepth || prev.bitDepth || 8),
                iccProfile: String(d.iccProfile || prev.iccProfile || ""),
                colorBadge: String(d.colorBadge || prev.colorBadge || ""),
                isOffline: Boolean(d.isOffline === true)
            }
        }
    }

    visible: lightbox.open || lightbox.closing || lightbox.revealProgress > 0.005

    NumberAnimation {
        id: openAnim
        target: lightbox
        property: "revealProgress"
        from: 0.0
        to: 1.0
        duration: 230
        easing.type: Easing.OutQuart
    }
    NumberAnimation {
        id: closeAnim
        target: lightbox
        property: "revealProgress"
        to: 0.0
        duration: 185
        easing.type: Easing.OutCubic
        onFinished: if (lightbox.closing) Qt.callLater(() => lightbox.finishCloseTeardown())
    }
    Timer {
        id: revealFallbackTimer
        interval: 55
        repeat: false
        onTriggered: lightbox.startOpenReveal()
    }
    Timer {
        id: previewRetryTimer
        interval: 40
        repeat: false
        onTriggered: if (lightbox.open && lightbox.usePreviewImgPipeline && previewImg.status === Image.Error && lightbox.previewRetryCount < 2) lightbox.previewRetryCount += 1
    }

    Timer { id: previewDebounceTimer; interval: 55; repeat: false; onTriggered: if (lightbox.open) lightbox.debouncedPreviewUrl = lightbox.currentPreviewUrl }
    Timer {
        id: preloadTimer; interval: 120; repeat: false
        onTriggered: {
            if (!lightbox.open || lightbox.totalCount <= 1) return
            const neighbors = []
            for (const offset of [-1, 1]) {
                const idx = lightbox.currentIndex + offset
                if (idx >= 0 && idx < lightbox.totalCount) {
                    const m = LibraryController.assetAt(idx)
                    if (m && m.id) neighbors.push(String(m.id))
                }
            }
            if (neighbors.length > 0) TransferController.preloadPreviewNeighbors(neighbors)
        }
    }
    Timer {
        id: barIdleTimer; interval: 1800; repeat: false
        onTriggered: if (lightbox.open && !bottomBar.hovered && !filmstrip.hovered && !hdrControlBar.hovered && !lightbox.annotateMode && !lightbox.eyedropperMode && !lightbox.cropSearchMode) lightbox.barVisible = false
    }
    Timer {
        id: slideshowTimer; interval: Math.max(1, AppShellController.slideshowIntervalSec) * 1000; repeat: true
        running: lightbox.open && lightbox.slideshowActive
        onTriggered: lightbox.currentIndex + 1 < lightbox.totalCount ? lightbox.next() : lightbox.goTo(0)
    }

    // 4 态纯色背景（暗黑 / 中灰 / 浅灰 / 棋盘格，随 revealProgress 顺滑渐显）
    Rectangle {
        anchors.fill: parent
        opacity: lightbox.revealProgress
        color: lightbox.bgMode === 1 ? Theme.lightboxBgMid : (lightbox.bgMode === 2 ? Theme.lightboxBgLight : Theme.lightboxBgDark)

        ShaderEffect {
            id: checkerShader
            anchors.fill: parent; visible: lightbox.bgMode === 3
            property real itemWidth: checkerShader.width; property real itemHeight: checkerShader.height; property real tileSize: 16.0
            property color colorA: Theme.lightboxCheckerA; property color colorB: Theme.lightboxCheckerB
            fragmentShader: "qrc:/qt/qml/MiaoPic/shaders/checker_bg.frag.qsb"
        }
    }

    // 中心画布：Zoom-to-Cursor + 平移 + 0ms 缩略图底层 + 2560px 高清无缝叠层
    Item {
        id: stageArea
        anchors.fill: parent; clip: true

        MouseArea {
            anchors.fill: parent
            enabled: lightbox.activeDisplay
            hoverEnabled: true
            acceptedButtons: Qt.AllButtons
            cursorShape: (lightbox.open && lightbox.zoomScale > 1.01)
                ? ((pressedButtons & Qt.LeftButton) ? Qt.ClosedHandCursor : Qt.OpenHandCursor)
                : Qt.ArrowCursor
            property real dragStartX: 0; property real dragStartY: 0; property real startPanX: 0; property real startPanY: 0

            onPositionChanged: (m) => {
                if (!lightbox.open) return
                lightbox.wakeChrome()
                if ((m.buttons & Qt.LeftButton) && lightbox.zoomScale > 1.01) {
                    lightbox.panX = startPanX + (m.x - dragStartX)
                    lightbox.panY = startPanY + (m.y - dragStartY)
                }
            }
            onPressed: (m) => {
                if (!lightbox.open || m.button !== Qt.LeftButton) return
                dragStartX = m.x; dragStartY = m.y; startPanX = lightbox.panX; startPanY = lightbox.panY
            }
            onDoubleClicked: (m) => { if (lightbox.open && m.button === Qt.LeftButton) lightbox.toggleFitAndActual() }
            onWheel: (w) => { if (!lightbox.open) return; lightbox.wakeChrome(); lightbox.zoomAt(w.x, w.y, w.angleDelta.y > 0 ? 1.18 : (1.0 / 1.18)) }
        }

        Item {
            id: imageFrame
            width: lightbox.targetFrameW; height: lightbox.targetFrameH
            x: lightbox.targetFrameX + lightbox.animFrameOffsetX
            y: lightbox.targetFrameY + lightbox.animFrameOffsetY
            opacity: lightbox.hasHeroRect
                ? Math.min(1.0, lightbox.revealProgress * 3.5)
                : lightbox.revealProgress
            transform: [
                Scale {
                    origin.x: imageFrame.width * 0.5; origin.y: imageFrame.height * 0.5
                    xScale: (lightbox.mirrorX ? -1.0 : 1.0) * lightbox.animFrameScale
                    yScale: (lightbox.mirrorY ? -1.0 : 1.0) * lightbox.animFrameScale
                },
                Rotation { origin.x: imageFrame.width * 0.5; origin.y: imageFrame.height * 0.5; angle: lightbox.rotationDeg }
            ]

            Image {
                id: thumbImg
                property string loadedSource: ""
                readonly property bool readyForCurrent: lightbox.currentThumbPlaceholderUrl.length > 0
                    && thumbImg.status === Image.Ready
                    && thumbImg.source.toString().length > 0
                    && thumbImg.loadedSource === thumbImg.source.toString()
                anchors.fill: parent; asynchronous: true; cache: false; smooth: true
                mipmap: AppShellController.thumbMode === "quality"; fillMode: Image.PreserveAspectFit
                visible: lightbox.activeDisplay && !lightbox.isOffline && thumbImg.readyForCurrent
                    && !hdrStageItem.nativeHdrWindowActive && !(lightbox.useHdrGpuPipeline && hdrStageItem.status === "ready")
                    && !(lightbox.useTiledPipeline && tiledStageItem.status === "ready")
                    && !lightbox.animActiveShowing
                    && !(lightbox.usePreviewImgPipeline && previewImg.readyForCurrent)
                    && !lightbox.grayscaleMode
                source: lightbox.activeDisplay ? lightbox.currentThumbPlaceholderUrl : ""
                onSourceChanged: if (source.toString() !== loadedSource) loadedSource = ""
                onStatusChanged: loadedSource = (status === Image.Ready) ? source.toString() : ""
            }

            Image {
                id: previewImg
                property string loadedSource: ""
                readonly property bool readyForCurrent: lightbox.effectivePreviewSource.length > 0
                    && previewImg.status === Image.Ready
                    && previewImg.source.toString().length > 0
                    && previewImg.loadedSource === previewImg.source.toString()
                anchors.fill: parent; asynchronous: true; cache: false; smooth: true; fillMode: Image.PreserveAspectFit
                // 高清预览就绪后直接整帧无隙接管缩略图，避免旧的 90ms opacity 淡入导致 1-2 帧空洞闪烁
                visible: lightbox.usePreviewImgPipeline && !lightbox.animActiveShowing
                    && previewImg.readyForCurrent && !lightbox.grayscaleMode
                source: lightbox.effectivePreviewSource
                onSourceChanged: if (source.toString() !== loadedSource) loadedSource = ""
                onStatusChanged: {
                    if (status === Image.Ready) {
                        loadedSource = source.toString()
                        previewRetryTimer.stop()
                    } else {
                        loadedSource = ""
                        if (status === Image.Error && lightbox.open && lightbox.usePreviewImgPipeline && lightbox.previewRetryCount < 2) {
                            previewRetryTimer.restart()
                        }
                    }
                }
            }

            AnimatedImageItem {
                id: animStageItem
                anchors.fill: parent
                active: lightbox.useAnimPipeline
                sourcePath: lightbox.useAnimPipeline ? lightbox.currentAbsPath : ""
                grayscale: lightbox.grayscaleMode
                visible: lightbox.animActiveShowing
            }

            TiledImageItem {
                id: tiledStageItem
                anchors.fill: parent
                active: lightbox.useTiledPipeline
                sourcePath: lightbox.useTiledPipeline ? lightbox.currentAbsPath : ""
                naturalWidth: lightbox.naturalW
                naturalHeight: lightbox.naturalH
                grayscale: lightbox.grayscaleMode
                visibleRect: {
                    const fw = lightbox.targetFrameW
                    const fh = lightbox.targetFrameH
                    if (fw <= 1 || fh <= 1) return Qt.rect(0, 0, 0, 0)
                    const vpW = Math.max(0, stageArea.width - lightbox.inspectorReserve)
                    const vpH = Math.max(0, stageArea.height)
                    const cx = lightbox.targetFrameCx
                    const cy = lightbox.targetFrameCy
                    const rot = ((lightbox.rotationDeg % 360) + 360) % 360
                    const mapCorner = (sx, sy) => {
                        const ox = sx - cx
                        const oy = sy - cy
                        let rx = ox, ry = oy
                        if (rot === 90) { rx = oy; ry = -ox }
                        else if (rot === 180) { rx = -ox; ry = -oy }
                        else if (rot === 270) { rx = -oy; ry = ox }
                        const lx = (lightbox.mirrorX ? -rx : rx) + fw * 0.5
                        const ly = (lightbox.mirrorY ? -ry : ry) + fh * 0.5
                        return [lx, ly]
                    }
                    const c0 = mapCorner(0, 0)
                    const c1 = mapCorner(vpW, vpH)
                    const minX = Math.max(0, Math.min(c0[0], c1[0]))
                    const maxX = Math.min(fw, Math.max(c0[0], c1[0]))
                    const minY = Math.max(0, Math.min(c0[1], c1[1]))
                    const maxY = Math.min(fh, Math.max(c0[1], c1[1]))
                    return Qt.rect(minX, minY, Math.max(0, maxX - minX), Math.max(0, maxY - minY))
                }
                visible: lightbox.useTiledPipeline && status === "ready"
            }

            // 仅普通 QML Image（SDR 预览 / 缩略图）按需挂载灰阶 MultiEffect；HDR / Tiled / Animated 已走内置 GPU 灰阶零 FBO 渲染
            MultiEffect {
                id: grayscaleEffect
                readonly property Item targetSource: {
                    if (!lightbox.grayscaleMode || lightbox.isOffline) return null
                    if (lightbox.useHdrGpuPipeline && hdrStageItem.status === "ready") return null
                    if (lightbox.useTiledPipeline && tiledStageItem.status === "ready") return null
                    if (lightbox.animActiveShowing) return null
                    if (lightbox.usePreviewImgPipeline && previewImg.readyForCurrent) return previewImg
                    if (lightbox.activeDisplay && thumbImg.readyForCurrent && !hdrStageItem.nativeHdrWindowActive) return thumbImg
                    return null
                }
                anchors.fill: parent
                visible: grayscaleEffect.targetSource !== null
                source: grayscaleEffect.targetSource
                saturation: -1.0
            }

            HdrImageItem {
                id: hdrStageItem
                anchors.fill: parent
                active: lightbox.useHdrGpuPipeline
                sourcePath: lightbox.useHdrGpuPipeline ? lightbox.currentAbsPath : ""
                exposureEv: lightbox.hdrExposureEv; toneMapMode: lightbox.hdrToneMapMode
                hdrHeadroom: HdrDisplayMonitor.hdrHeadroom; sdrScale: HdrDisplayMonitor.sdrScale
                rawLinearDevelop: lightbox.rawLinearDevelop; bgMode: lightbox.bgMode
                mirrorX: lightbox.mirrorX; mirrorY: lightbox.mirrorY; grayscale: lightbox.grayscaleMode
                nativeHdrEnabled: lightbox.open && !lightbox.closing && lightbox.revealProgress >= 0.99
                    && lightbox.useHdrGpuPipeline && HdrDisplayMonitor.effectiveHdrOutput
                    && !lightbox.occludedByOverlay && !bottomBar.popupOpen && !lightbox.filmstripOpen
                    && !lightbox.eyedropperMode && !lightbox.annotateMode && !lightbox.cropSearchMode && lightbox.gridMode === 0
                    && lightbox.rotationDeg === 0 && lightbox.bgMode !== 3
                viewportStageRect: Qt.rect(lightbox.x, lightbox.y, Math.max(0, stageArea.width - lightbox.inspectorReserve), Math.max(0, stageArea.height - lightbox.hdrBottomReserve))
                imageTargetRect: Qt.rect(lightbox.x + lightbox.targetFrameX, lightbox.y + lightbox.targetFrameY, lightbox.targetFrameW, lightbox.targetFrameH)
                visible: lightbox.useHdrGpuPipeline && status === "ready" && !nativeHdrWindowActive
                onViewportHovered: lightbox.wakeChrome()
                onViewportDoubleClicked: lightbox.toggleFitAndActual()
                onViewportWheelZoom: (sx, sy, deltaY) => {
                    lightbox.wakeChrome()
                    const factor = Math.pow(1.12, Math.max(-4.0, Math.min(4.0, deltaY / 120.0)))
                    lightbox.zoomAt(sx - lightbox.x, sy - lightbox.y, factor)
                }
                onViewportPanDelta: (dx, dy) => { if (lightbox.zoomScale > 1.01) { lightbox.panX += dx; lightbox.panY += dy } }
            }
        }

        // 创意工具层置于 imageFrame 外部同位覆盖：镜像或 90° 旋转时文字批注/吸管气泡永不倒置
        LightboxCreativeOverlay {
            readonly property bool quarterRotated: (lightbox.rotationDeg % 180) !== 0
            x: imageFrame.x + (imageFrame.width - width) * 0.5; y: imageFrame.y + (imageFrame.height - height) * 0.5
            width: quarterRotated ? imageFrame.height : imageFrame.width; height: quarterRotated ? imageFrame.width : imageFrame.height
            z: 15; visible: lightbox.open && lightbox.revealProgress >= 0.99 && !lightbox.isOffline
            assetId: lightbox.currentAssetId; absPath: lightbox.currentAbsPath
            gridMode: lightbox.gridMode; pinsVisible: lightbox.pinsVisible
            annotateMode: lightbox.annotateMode; eyedropperMode: lightbox.eyedropperMode; readOnly: LibraryController.readOnly
            mirrorX: lightbox.mirrorX; mirrorY: lightbox.mirrorY; rotationDeg: lightbox.rotationDeg
        }

        // E2 框选局部搜图交互覆盖层 + 右侧相似结果抽屉（与 LightboxCreativeOverlay 同源同步旋转/镜像坐标）
        LightboxCropSearchOverlay {
            readonly property bool quarterRotated: (lightbox.rotationDeg % 180) !== 0
            readonly property real rotW: quarterRotated ? imageFrame.height : imageFrame.width
            readonly property real rotH: quarterRotated ? imageFrame.width : imageFrame.height
            anchors.fill: parent
            z: 22
            active: lightbox.open && lightbox.revealProgress >= 0.99 && !lightbox.isOffline && lightbox.cropSearchMode
            assetId: lightbox.currentAssetId
            frameX: imageFrame.x + (imageFrame.width - rotW) * 0.5
            frameY: imageFrame.y + (imageFrame.height - rotH) * 0.5
            frameW: rotW
            frameH: rotH
            rotationDeg: lightbox.rotationDeg
            mirrorX: lightbox.mirrorX
            mirrorY: lightbox.mirrorY
            onRequestCloseMode: lightbox.cropSearchMode = false
            onRequestLocateAsset: (aid) => {
                const idx = LibraryController.indexForAssetId(aid)
                lightbox.cropSearchMode = false
                if (idx >= 0) {
                    lightbox.goTo(idx)
                } else {
                    lightbox.requestClose()
                    LibraryController.locateAssetInLibrary(aid)
                }
            }
        }

        Rectangle {
            anchors.centerIn: parent
            visible: lightbox.isOffline
            implicitWidth: offlineRow.implicitWidth + 24
            implicitHeight: 38
            radius: Math.round(implicitHeight * 0.5)
            color: Theme.glassBadge
            border.width: 1
            border.color: Theme.statusBusyRing
            RowLayout {
                id: offlineRow
                anchors.centerIn: parent
                spacing: 8
                MIcon { Layout.alignment: Qt.AlignVCenter; name: "info"; size: 16; color: Theme.statusBusy }
                MText { Layout.alignment: Qt.AlignVCenter; text: qsTr("所在磁盘已离线，无法预览原图"); color: Theme.statusBusy; fontSize: Theme.fontSizeMd; fontWeight: Theme.weightEmphasis }
            }
        }

        GlassSurface {
            visible: lightbox.animActiveShowing && lightbox.barVisible
            anchors { left: parent.left; leftMargin: 18; top: parent.top; topMargin: 16 }
            z: 20; cornerRadius: 17; implicitHeight: 34; implicitWidth: animBarRow.implicitWidth + 20
            enableBackdropBlur: false
            tintColor: Theme.glassHud
            borderColor: Theme.borderHud
            enableShadow: true
            RowLayout {
                id: animBarRow; anchors.centerIn: parent; spacing: 6
                MButton {
                    //: 灯箱里动图（GIF 等）播放条上的按钮：暂停 / 播放
                    text: animStageItem.playing ? qsTr("暂停") : qsTr("播放")
                    variant: "ghost"; compact: true; pill: true
                    onClicked: animStageItem.togglePlay()
                }
                MButton {
                    //: 灯箱里动图播放条上的按钮：前进一帧
                    text: qsTr("+1 帧")
                    variant: "ghost"; compact: true; pill: true
                    onClicked: animStageItem.stepNext()
                }
                MText {
                    text: animStageItem.frameCount > 0
                        ? ((animStageItem.currentFrame + 1) + " / " + animStageItem.frameCount)
                        : ("#" + (animStageItem.currentFrame + 1))
                    fontSize: Theme.fontSizeXs; color: Theme.textSecondary; fontFamily: Theme.fontMono; tabularNums: true
                }
            }
        }

        // 左右圆盘玻璃切换键（自然浮现 + 悬停微放）
        Rectangle {
            id: prevNavMedallion
            anchors { left: parent.left; leftMargin: 20; verticalCenter: parent.verticalCenter }
            width: 42; height: 42; radius: 21
            visible: lightbox.open && lightbox.barVisible && !hdrStageItem.nativeHdrWindowActive && lightbox.currentIndex > 0
            opacity: lightbox.chromeRevealOpacity * (prevNavMouse.containsMouse ? 1.0 : 0.78)
            color: prevNavMouse.pressed ? Theme.bgPressed : Theme.glassHud
            border.width: 1; border.color: prevNavMouse.containsMouse ? Theme.borderStrong : Theme.borderHud
            scale: prevNavMouse.pressed ? 0.92 : (prevNavMouse.containsMouse ? 1.06 : 1.0)
            Behavior on opacity { NumberAnimation { duration: Theme.animMicro } }
            Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutQuart } }
            Behavior on color { ColorAnimation { duration: Theme.animMicro } }

            MIcon { anchors.centerIn: parent; name: "chevron-left"; size: 18; color: Theme.textPrimary }
            MouseArea {
                id: prevNavMouse
                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: lightbox.prev()
            }
            MTooltip { visible: prevNavMouse.containsMouse; text: qsTr("上一张 (←)") }
        }

        Rectangle {
            id: nextNavMedallion
            anchors { right: parent.right; rightMargin: AppShellController.inspectorOpen ? (Theme.inspectorWidth + 20) : 20; verticalCenter: parent.verticalCenter }
            width: 42; height: 42; radius: 21
            visible: lightbox.open && lightbox.barVisible && !hdrStageItem.nativeHdrWindowActive && lightbox.currentIndex + 1 < lightbox.totalCount
            opacity: lightbox.chromeRevealOpacity * (nextNavMouse.containsMouse ? 1.0 : 0.78)
            color: nextNavMouse.pressed ? Theme.bgPressed : Theme.glassHud
            border.width: 1; border.color: nextNavMouse.containsMouse ? Theme.borderStrong : Theme.borderHud
            scale: nextNavMouse.pressed ? 0.92 : (nextNavMouse.containsMouse ? 1.06 : 1.0)
            Behavior on opacity { NumberAnimation { duration: Theme.animMicro } }
            Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutQuart } }
            Behavior on color { ColorAnimation { duration: Theme.animMicro } }
            Behavior on anchors.rightMargin { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutQuart } }

            MIcon { anchors.centerIn: parent; name: "chevron-right"; size: 18; color: Theme.textPrimary }
            MouseArea {
                id: nextNavMouse
                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: lightbox.next()
            }
            MTooltip { visible: nextNavMouse.containsMouse; text: qsTr("下一张 (→)") }
        }
    }

    ColumnLayout {
        readonly property real inspectorPad: AppShellController.inspectorOpen ? (Theme.inspectorWidth + 12) : 0
        anchors { left: parent.left; right: parent.right; rightMargin: inspectorPad; bottom: parent.bottom; bottomMargin: 14 }
        spacing: 8; z: 10
        opacity: lightbox.chromeRevealOpacity
        Behavior on anchors.rightMargin { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutQuart } }

        LightboxFilmstrip {
            id: filmstrip
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: Math.min(820, Math.max(240, lightbox.width - parent.inspectorPad - 80))
            mounted: lightbox.open && lightbox.filmstripOpen && !lightbox.standaloneMode
            open: lightbox.open && lightbox.filmstripOpen && lightbox.barVisible && !lightbox.standaloneMode
            currentIndex: lightbox.standaloneMode ? 0 : lightbox.currentIndex
            totalCount: lightbox.totalCount
            standaloneMode: lightbox.standaloneMode
            standaloneMeta: lightbox.standaloneMeta
            onSelectIndex: (idx) => lightbox.goTo(idx)
        }

        LightboxHdrBar {
            id: hdrControlBar
            Layout.alignment: Qt.AlignHCenter
            visibleBar: lightbox.barVisible && lightbox.useHdrGpuPipeline
            hdrType: hdrStageItem.hdrKind !== "none" ? hdrStageItem.hdrKind : lightbox.currentHdrType
            profileLabel: hdrStageItem.profileLabel; isRaw: lightbox.currentIsRaw; rawLinearDevelop: lightbox.rawLinearDevelop
            colorBadge: lightbox.currentColorBadge
            softProofEnabled: ColorController.softProofEnabled
            softProofIntent: ColorController.softProofIntent
            softProofAvailable: ColorController.softProofAvailable
            softProofProfileName: ColorController.softProofProfileName
            exposureEv: lightbox.hdrExposureEv; toneMapMode: lightbox.hdrToneMapMode; hdrStatus: hdrStageItem.status
            hdrDisplayActive: HdrDisplayMonitor.hdrDisplayActive; simulateSdr: HdrDisplayMonitor.simulateSdr; displayStatusLabel: HdrDisplayMonitor.displayStatusLabel
            onExposureEvEdited: (ev) => { lightbox.hdrExposureEv = ev; lightbox.wakeChrome() }
            onResetExposureClicked: { lightbox.hdrExposureEv = 0.0; lightbox.wakeChrome() }
            onCycleToneMapClicked: { lightbox.hdrToneMapMode = (lightbox.hdrToneMapMode + 1) % 5; lightbox.wakeChrome() }
            onToggleRawDevelopClicked: { lightbox.rawLinearDevelop = !lightbox.rawLinearDevelop; lightbox.wakeChrome() }
            onToggleSimulateSdrClicked: { HdrDisplayMonitor.toggleSimulateSdr(); lightbox.wakeChrome() }
            onToggleSoftProofClicked: { ColorController.toggleSoftProof(); lightbox.wakeChrome() }
            onCycleSoftProofIntentClicked: { ColorController.cycleSoftProofIntent(); lightbox.wakeChrome() }
        }

        LightboxBottomBar {
            id: bottomBar
            Layout.alignment: Qt.AlignHCenter; visibleBar: lightbox.barVisible
            maxAvailableWidth: Math.max(360, lightbox.width - parent.inspectorPad - 28)
            currentIndex: lightbox.standaloneMode ? 0 : lightbox.currentIndex; totalCount: lightbox.totalCount; assetId: lightbox.currentAssetId
            assetExt: lightbox.currentMeta && lightbox.currentMeta.ext ? String(lightbox.currentMeta.ext) : ""
            fileName: lightbox.currentMeta && lightbox.currentMeta.fileName ? String(lightbox.currentMeta.fileName) : ""
            dimensions: lightbox.currentMeta && lightbox.currentMeta.dimensions ? String(lightbox.currentMeta.dimensions) : "—"
            zoomPercent: lightbox.displayZoomPercent; isFitMode: lightbox.isFitMode; lockZoom: lightbox.lockZoom
            bgMode: lightbox.bgMode; mirrorX: lightbox.mirrorX; grayscaleMode: lightbox.grayscaleMode
            gridMode: lightbox.gridMode; eyedropperMode: lightbox.eyedropperMode; annotateMode: lightbox.annotateMode
            cropSearchMode: lightbox.cropSearchMode
            pinCount: StudioController.annotations.length; slideshowActive: lightbox.slideshowActive
            filmstripOpen: lightbox.filmstripOpen; isOffline: lightbox.isOffline
            onPrevClicked: lightbox.prev(); onNextClicked: lightbox.next()
            onFitClicked: lightbox.resetFit(); onActualSizeClicked: lightbox.setActualSize()
            onToggleLockZoom: lightbox.lockZoom = !lightbox.lockZoom; onCycleBg: lightbox.cycleBg()
            onToggleMirror: lightbox.mirrorX = !lightbox.mirrorX; onRotateCwClicked: lightbox.rotateCw()
            onToggleGrayscale: lightbox.grayscaleMode = !lightbox.grayscaleMode; onCycleGrid: lightbox.cycleGrid()
            onToggleEyedropper: lightbox.toggleEyedropper(); onToggleAnnotate: lightbox.toggleAnnotate()
            onToggleCropSearch: lightbox.toggleCropSearch()
            onToggleSlideshow: lightbox.toggleSlideshow(); onToggleFilmstrip: lightbox.filmstripOpen = !lightbox.filmstripOpen
            onCloseClicked: lightbox.requestClose()
        }
    }
}
