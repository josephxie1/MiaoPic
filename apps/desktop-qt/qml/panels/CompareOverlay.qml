// CompareOverlay.qml — MiaoPic v3 三模式专业对比工作室（并排同步缩放平移 / 卷帘擦除 / 叠图透视）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

Item {
    id: cmpRoot

    property bool open: false
    property var assetIds: []
    property string compareMode: "side" // "side" | "curtain" | "overlay"
    property real syncZoom: 1.0
    property real syncPanX: 0.0
    property real syncPanY: 0.0
    property bool linkZoom: true
    property real splitRatio: 0.5
    property real overlayAlpha: 0.5
    property int snapshotRev: 0
    property var metaCache: ({})

    function resolveMeta(aid: string): var {
        if (!aid || aid.length === 0) return ({})
        const _rev = cmpRoot.snapshotRev
        const live = LibraryController.assetById(aid)
        if (_rev >= 0 && live && live.id) return live
        if (cmpRoot.metaCache && cmpRoot.metaCache[aid]) return cmpRoot.metaCache[aid]
        return {
            id: aid,
            fileName: "",
            dimensions: "",
            previewUrl: "image://miaopic-preview/asset/" + aid
        }
    }

    readonly property var metaA: (cmpRoot.open && cmpRoot.assetIds && cmpRoot.assetIds.length >= 1)
        ? cmpRoot.resolveMeta(String(cmpRoot.assetIds[0])) : ({})
    readonly property var metaB: (cmpRoot.open && cmpRoot.assetIds && cmpRoot.assetIds.length >= 2)
        ? cmpRoot.resolveMeta(String(cmpRoot.assetIds[1])) : ({})

    signal closed()
    signal closeFinished()

    function openWithAssets(ids: var): void {
        if (!ids || ids.length < 2) return
        closeUnloadTimer.stop()
        const sliced = ids.slice(0, 4)
        const cache = {}
        for (let i = 0; i < sliced.length; ++i) {
            const aid = String(sliced[i])
            const live = LibraryController.assetById(aid)
            cache[aid] = (live && live.id) ? live : {
                id: aid,
                fileName: "",
                dimensions: "",
                previewUrl: "image://miaopic-preview/asset/" + aid
            }
        }
        cmpRoot.metaCache = cache
        cmpRoot.assetIds = sliced
        resetView()
        cmpRoot.splitRatio = 0.5
        cmpRoot.overlayAlpha = 0.5
        cmpRoot.compareMode = sliced.length === 2 ? "curtain" : "side"
        cmpRoot.open = true
    }

    function resetView(): void {
        cmpRoot.syncZoom = 1.0
        cmpRoot.syncPanX = 0.0
        cmpRoot.syncPanY = 0.0
    }

    function zoomFactor(angleDeltaY: real): real { return angleDeltaY > 0 ? 1.16 : (1.0 / 1.16) }

    function applySyncWheel(angleDeltaY: real): void {
        cmpRoot.syncZoom = Math.max(0.5, Math.min(10.0, cmpRoot.syncZoom * zoomFactor(angleDeltaY)))
        if (cmpRoot.syncZoom <= 1.01) { cmpRoot.syncPanX = 0; cmpRoot.syncPanY = 0 }
    }

    function close(): void {
        if (!cmpRoot.open) return
        cmpRoot.open = false
        cmpRoot.closed()
        closeUnloadTimer.restart()
    }

    Timer {
        id: closeUnloadTimer
        interval: 160
        repeat: false
        onTriggered: if (!cmpRoot.open) cmpRoot.closeFinished()
    }

    Connections {
        target: LibraryController
        function onSnapshotChanged(): void {
            if (!cmpRoot.open) return
            const src = cmpRoot.assetIds || []
            let nextCache = null
            for (let i = 0; i < src.length; ++i) {
                const aid = String(src[i])
                const m = LibraryController.assetById(aid)
                if (m && m.id && String(m.id).length > 0) {
                    if (!nextCache) nextCache = Object.assign({}, cmpRoot.metaCache)
                    nextCache[aid] = m
                }
            }
            if (nextCache) cmpRoot.metaCache = nextCache
            cmpRoot.snapshotRev += 1
        }
        function onLibraryAboutToSwitch(): void {
            if (cmpRoot.open) cmpRoot.close()
        }
    }

    Connections {
        target: OrganizeController
        function onAssetsRemoved(removedIds: var, mode: string): void {
            if (!cmpRoot.open || mode === "restore" || !removedIds || removedIds.length === 0) return
            const src = cmpRoot.assetIds || []
            const valid = []
            for (let i = 0; i < src.length; ++i) {
                const aid = String(src[i])
                if (removedIds.indexOf(aid) < 0) valid.push(aid)
            }
            if (valid.length < 2) {
                cmpRoot.close()
            } else if (valid.length !== src.length) {
                cmpRoot.assetIds = valid
            }
        }
    }

    component StageImage: Image {
        property Item stageRef: null
        x: stageRef ? ((stageRef.width - width) * 0.5 + cmpRoot.syncPanX) : 0
        y: stageRef ? ((stageRef.height - height) * 0.5 + cmpRoot.syncPanY) : 0
        width: stageRef ? stageRef.width * cmpRoot.syncZoom : 0
        height: stageRef ? stageRef.height * cmpRoot.syncZoom : 0
        asynchronous: true
        cache: false
        smooth: true
        fillMode: Image.PreserveAspectFit
    }

    component CornerBadge: Rectangle {
        id: cornerBadge
        property string labelText: ""
        z: 12
        width: badgeLbl.implicitWidth + 16
        height: 24
        radius: Theme.radiusXs
        color: Theme.glassPopover
        border.width: 1
        border.color: Theme.borderHud
        MText {
            id: badgeLbl
            anchors.centerIn: parent
            text: cornerBadge.labelText
            color: Theme.textEmphasis
            fontSize: Theme.fontSizeXs
            fontWeight: Theme.weightEmphasis
        }
    }

    visible: cmpRoot.open || opacity > 0.01
    enabled: cmpRoot.open
    opacity: cmpRoot.open ? 1.0 : 0.0
    Behavior on opacity { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }

    Rectangle {
        anchors.fill: parent
        color: Theme.bgStage

        ColumnLayout {
            anchors { fill: parent; margins: 12 }
            spacing: 10

            // 顶部专业对比控制栏（统一悬浮胶囊底板，深浅双主题均保证清晰对比度）
            Item {
                Layout.fillWidth: true
                implicitHeight: 44

                GlassSurface {
                    anchors.fill: parent
                    enableBackdropBlur: false
                    tintColor: Theme.glassHud
                    borderColor: Theme.borderHud
                    cornerRadius: Theme.radiusDock
                    enableShadow: true
                    enableHighlight: true
                    shadowOffsetY: Theme.isDark ? 5.0 : 4.0
                    shadowBlur: Theme.isDark ? 14.0 : 11.0
                }

                RowLayout {
                    anchors { fill: parent; leftMargin: 12; rightMargin: 10 }
                    spacing: 8

                    MText {
                        text: qsTr("图片对比（%n 张）", "", cmpRoot.assetIds ? cmpRoot.assetIds.length : 0)
                        color: Theme.textPrimary; fontSize: Theme.fontSizeMd; fontWeight: Theme.weightEmphasis
                    }

                    MOptionChipsRow {
                        spacing: 6
                        model: [
                            //: 图片对比模式：多张图并排显示、同步缩放平移
                            { id: "side", label: qsTr("并排") },
                            //: 图片对比模式：两张图叠在一起，拖动分割线像拉帘子一样擦除对比
                            { id: "curtain", label: qsTr("卷帘") },
                            //: 图片对比模式：把 B 图半透明叠在 A 图上对比
                            { id: "overlay", label: qsTr("叠图") }
                        ]
                        currentValue: cmpRoot.compareMode
                        onSelected: (v) => cmpRoot.compareMode = String(v)
                    }

                    MPill { label: Math.round(cmpRoot.syncZoom * 100) + "%" }

                    MButton {
                        visible: cmpRoot.compareMode === "side"
                        text: cmpRoot.linkZoom ? qsTr("✓ 同步缩放") : qsTr("独立缩放")
                        compact: true; active: cmpRoot.linkZoom
                        onClicked: cmpRoot.linkZoom = !cmpRoot.linkZoom
                    }

                    // 叠图透明度滑轨
                    RowLayout {
                        visible: cmpRoot.compareMode === "overlay"
                        spacing: 6
                        MText { text: qsTr("B图透明度"); color: Theme.textSecondary; fontSize: Theme.fontSizeXs }
                        Rectangle {
                            id: alphaTrack
                            implicitWidth: 110; implicitHeight: 20; color: "transparent"
                            Rectangle {
                                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                                height: 4; radius: 2; color: Theme.borderStrong
                                Rectangle {
                                    anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                                    width: parent.width * cmpRoot.overlayAlpha; radius: 2; color: Theme.accent
                                }
                            }
                            Rectangle {
                                x: Math.round((alphaTrack.width - width) * cmpRoot.overlayAlpha)
                                anchors.verticalCenter: parent.verticalCenter
                                width: alphaMouse.pressed ? 14 : (alphaMouse.containsMouse ? 13 : 12)
                                height: width; radius: width * 0.5
                                color: Theme.isDark ? "#F4F4F7" : "#FFFFFF"
                                border.width: 2; border.color: Theme.accent
                                Behavior on width { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }

                                Rectangle {
                                    anchors { fill: parent; margins: -3 }
                                    z: -1; radius: width * 0.5; color: Theme.accentSoft
                                    opacity: alphaMouse.pressed ? 1.0 : 0.0
                                    Behavior on opacity { NumberAnimation { duration: Theme.animMicro; easing.type: Easing.OutCubic } }
                                }
                            }
                            MouseArea {
                                id: alphaMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                function updateAlpha(mx: real): void { cmpRoot.overlayAlpha = Math.max(0, Math.min(1, mx / alphaTrack.width)) }
                                onPressed: (m) => updateAlpha(m.x)
                                onPositionChanged: (m) => { if (pressed) updateAlpha(m.x) }
                            }
                        }
                        MText { text: Math.round(cmpRoot.overlayAlpha * 100) + "%"; color: Theme.accentText; fontSize: Theme.fontSizeXs; fontWeight: Theme.weightEmphasis }
                    }

                    MButton { text: qsTr("重置视图"); compact: true; onClicked: cmpRoot.resetView() }
                    Item { Layout.fillWidth: true }
                    MButton { text: qsTr("关闭 (Esc)"); compact: true; variant: "ghost"; onClicked: cmpRoot.close() }
                }
            }

            // 模式 1：2~4 栏并排同步缩放 + 同步拖拽平移
            RowLayout {
                visible: cmpRoot.compareMode === "side"
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 8

                Repeater {
                    model: (cmpRoot.open && cmpRoot.compareMode === "side") ? cmpRoot.assetIds : []
                    delegate: Rectangle {
                        id: pane
                        required property string modelData
                        readonly property var meta: cmpRoot.resolveMeta(pane.modelData)
                        property real localZoom: 1.0
                        property real localPanX: 0.0
                        property real localPanY: 0.0
                        readonly property real effZoom: cmpRoot.linkZoom ? cmpRoot.syncZoom : pane.localZoom
                        readonly property real effPanX: cmpRoot.linkZoom ? cmpRoot.syncPanX : pane.localPanX
                        readonly property real effPanY: cmpRoot.linkZoom ? cmpRoot.syncPanY : pane.localPanY
                        // 粗粒度单调升档：3~4 栏未缩放默认 1280px（约降 75% 显存），2 栏或缩放 >1.05x 单调锁定 2560px（命中 96MB 预览缓存零闪烁）
                        property bool upgradedToFull: cmpRoot.assetIds.length <= 2
                        readonly property int targetSourceEdge: (pane.upgradedToFull || pane.effZoom > 1.05) ? 2560 : 1280
                        onEffZoomChanged: if (pane.effZoom > 1.05 && !pane.upgradedToFull) pane.upgradedToFull = true

                        Layout.fillWidth: true; Layout.fillHeight: true
                        radius: Theme.radiusSm; color: Theme.bgChrome
                        border.width: 1; border.color: Theme.borderSubtle; clip: true

                        ColumnLayout {
                            anchors.fill: parent
                            spacing: 0

                            Item {
                                Layout.fillWidth: true; Layout.fillHeight: true; clip: true

                                Image {
                                    x: (parent.width - width) * 0.5 + pane.effPanX
                                    y: (parent.height - height) * 0.5 + pane.effPanY
                                    width: parent.width * pane.effZoom
                                    height: parent.height * pane.effZoom
                                    asynchronous: true; cache: false; smooth: true
                                    sourceSize: Qt.size(pane.targetSourceEdge, pane.targetSourceEdge)
                                    fillMode: Image.PreserveAspectFit
                                    source: (pane.meta && pane.meta.previewUrl) ? String(pane.meta.previewUrl) : ""
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: pane.effZoom > 1.01 ? (pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor) : Qt.ArrowCursor
                                    property real sx: 0; property real sy: 0; property real px0: 0; property real py0: 0
                                    onPressed: (m) => { sx = m.x; sy = m.y; px0 = pane.effPanX; py0 = pane.effPanY }
                                    onPositionChanged: (m) => {
                                        if (!pressed || pane.effZoom <= 1.01) return
                                        const nx = px0 + (m.x - sx); const ny = py0 + (m.y - sy)
                                        if (cmpRoot.linkZoom) { cmpRoot.syncPanX = nx; cmpRoot.syncPanY = ny }
                                        else { pane.localPanX = nx; pane.localPanY = ny }
                                    }
                                    onWheel: (w) => {
                                        if (cmpRoot.linkZoom) cmpRoot.applySyncWheel(w.angleDelta.y)
                                        else {
                                            pane.localZoom = Math.max(0.5, Math.min(10.0, pane.localZoom * cmpRoot.zoomFactor(w.angleDelta.y)))
                                            if (pane.localZoom <= 1.01) { pane.localPanX = 0; pane.localPanY = 0 }
                                        }
                                    }
                                    onDoubleClicked: {
                                        if (cmpRoot.linkZoom) cmpRoot.resetView()
                                        else { pane.localZoom = 1.0; pane.localPanX = 0; pane.localPanY = 0 }
                                    }
                                }
                            }

                            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderDivider }

                            RowLayout {
                                Layout.fillWidth: true; Layout.margins: 8; spacing: 6
                                MText {
                                    Layout.fillWidth: true
                                    text: pane.meta && pane.meta.fileName ? String(pane.meta.fileName) : ""
                                    color: Theme.textBody; fontSize: Theme.fontSizeXs; elideRight: true
                                }
                                MText {
                                    text: pane.meta && pane.meta.dimensions ? String(pane.meta.dimensions) : ""
                                    color: Theme.textMuted; fontSize: Theme.fontSizeXs
                                }
                                MButton {
                                    //: 按钮，把这张图片复制到剪贴板
                                    text: qsTr("复制"); compact: true; variant: "ghost"
                                    onClicked: TransferController.copyBitmapToClipboard(pane.modelData)
                                }
                            }
                        }
                    }
                }
            }

            // 模式 2 & 3：卷帘擦除对比（Curtain Wipe）与 叠图透视对比（Onion-Skin Overlay）
            Rectangle {
                id: abStage
                visible: cmpRoot.compareMode === "curtain" || cmpRoot.compareMode === "overlay"
                Layout.fillWidth: true; Layout.fillHeight: true
                radius: Theme.radiusSm; color: Theme.bgChrome
                border.width: 1; border.color: Theme.borderSubtle; clip: true

                // 叠图模式底图 A（先于图 B 绘制，绝不可用 z: -1 否则被父 Rectangle 遮挡）
                StageImage {
                    stageRef: abStage
                    visible: cmpRoot.compareMode === "overlay"
                    source: (cmpRoot.open && cmpRoot.compareMode === "overlay" && cmpRoot.metaA && cmpRoot.metaA.previewUrl)
                        ? String(cmpRoot.metaA.previewUrl) : ""
                }

                // 图 B（卷帘模式作为右侧底层 / 叠图模式作为半透明上层）
                StageImage {
                    stageRef: abStage
                    opacity: cmpRoot.compareMode === "overlay" ? cmpRoot.overlayAlpha : 1.0
                    source: (cmpRoot.open && abStage.visible && cmpRoot.metaB && cmpRoot.metaB.previewUrl)
                        ? String(cmpRoot.metaB.previewUrl) : ""
                }

                // 卷帘裁切图 A（左侧，宽度严格跟随 splitRatio）
                Item {
                    visible: cmpRoot.compareMode === "curtain"
                    anchors { top: parent.top; bottom: parent.bottom; left: parent.left }
                    width: Math.round(abStage.width * cmpRoot.splitRatio)
                    clip: true

                    StageImage {
                        stageRef: abStage
                        source: (cmpRoot.open && cmpRoot.compareMode === "curtain" && cmpRoot.metaA && cmpRoot.metaA.previewUrl)
                            ? String(cmpRoot.metaA.previewUrl) : ""
                    }
                }

                // 画布缩放平移交互
                MouseArea {
                    anchors.fill: parent
                    property real sx: 0; property real sy: 0; property real px0: 0; property real py0: 0
                    onPressed: (m) => { sx = m.x; sy = m.y; px0 = cmpRoot.syncPanX; py0 = cmpRoot.syncPanY }
                    onPositionChanged: (m) => {
                        if (!pressed || cmpRoot.syncZoom <= 1.01) return
                        cmpRoot.syncPanX = px0 + (m.x - sx)
                        cmpRoot.syncPanY = py0 + (m.y - sy)
                    }
                    onWheel: (w) => cmpRoot.applySyncWheel(w.angleDelta.y)
                    onDoubleClicked: cmpRoot.resetView()
                }

                // 可拖拽卷帘分割线与发光抓手
                Item {
                    visible: cmpRoot.compareMode === "curtain"
                    x: Math.round(abStage.width * cmpRoot.splitRatio) - 14; y: 0
                    width: 28; height: abStage.height; z: 10

                    Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 2; height: parent.height; color: Theme.accent }
                    Rectangle {
                        anchors.centerIn: parent; width: 26; height: 26; radius: 13
                        color: Theme.accent; border.width: 2; border.color: Theme.bgCanvas
                        MIcon { anchors.centerIn: parent; name: "swap"; size: 14; color: Theme.textOnAccent; forceMonochrome: true }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.SizeHorCursor
                        onPositionChanged: (m) => {
                            if (!pressed || abStage.width <= 1) return
                            cmpRoot.splitRatio = Math.max(0.02, Math.min(0.98, mapToItem(abStage, m.x, m.y).x / abStage.width))
                        }
                    }
                }

                CornerBadge {
                    anchors { top: parent.top; left: parent.left; margins: 10 }
                    labelText: "A · " + (cmpRoot.metaA && cmpRoot.metaA.fileName ? String(cmpRoot.metaA.fileName) : "")
                }
                CornerBadge {
                    anchors { top: parent.top; right: parent.right; margins: 10 }
                    labelText: "B · " + (cmpRoot.metaB && cmpRoot.metaB.fileName ? String(cmpRoot.metaB.fileName) : "")
                }
            }
        }
    }
}
