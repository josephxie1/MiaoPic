// MasonryCardItem.qml — Atelier 画廊缩略图卡片（无内割线纯净画框 + 丝滑浮起阴影 + 极简微角标）
pragma ComponentBehavior: Bound

import QtQuick
import MiaoPic

Item {
    id: card

    property int cardIndex: 0
    property real cardFooterHeight: 44
    property bool isHovered: false
    property bool isSelected: false
    property string cardImageUrl: ""
    property string cardTitle: ""
    property string cardSubtitle: ""
    property bool cardOffline: false
    property string cardAssetId: ""
    property string cardHdrType: ""
    property string cardColorBadge: ""
    property int cardRating: 0
    property string cardExt: ""
    property var cardColors: []
    property int cardThumbRevision: 1
    property int cardNaturalWidth: 0
    property int cardNaturalHeight: 0
    property string cardStackId: ""
    property int cardStackCount: 0
    property string cardProvenance: ""
    property bool cardLodSettled: true
    property bool cardInViewport: true
    property bool cardHydrating: false
    property bool cardFastScrolling: false
    property bool cardTransitioning: false
    property bool galleryActive: true
    property bool galleryPaused: false
    property int displayThumbEdge: 0
    property var gridLutSource: null
    property bool gridLutEnabled: false
    property string latchedPrio: "high"
    property bool cacheOnlyLoad: false
    property string loadedBaseUrl: ""

    readonly property bool shouldLoadThumb: card.galleryActive && card.visible && !card.cardHydrating && !card.cardOffline && card.cardImageUrl.length > 0 && (!card.cardFastScrolling || card.cardInViewport || thumbItem.ready)
    readonly property bool isHdrAsset: card.cardHdrType.length > 0 && card.cardHdrType !== "none"
    readonly property real physicalWidth: card.cardLodSettled
        ? (Math.max(1, mediaArea.width > 0 ? mediaArea.width : (card.width - 2)) * AppShellController.windowDpr)
        : 0
    readonly property real physicalHeight: card.cardLodSettled
        ? (Math.max(1, mediaArea.height > 0 ? mediaArea.height : Math.max(1, card.height - card.cardFooterHeight - 2)) * AppShellController.windowDpr)
        : 0
    readonly property int effectiveBucket: AppShellController.recommendedThumbBucket
    // 等高行（adaptive）按卡片实际物理尺寸对竖图/窄图按需降采样解码（如 4K 150% 3 列下 287×510 竖图仅解 512 档，省 55%+ RAM/VRAM）
    readonly property int effectiveDisplayEdge: {
        const baseEdge = card.displayThumbEdge
        if (AppShellController.activeViewMode !== "adaptive" || card.cardTransitioning
            || mediaArea.width <= 8 || mediaArea.height <= 8) {
            return baseEdge
        }
        const physW = mediaArea.width * AppShellController.windowDpr
        const physH = mediaArea.height * AppShellController.windowDpr
        const dispShort = Math.min(physW, physH)
        const natShort = Math.min(card.cardNaturalWidth, card.cardNaturalHeight)
        const natLong = Math.max(card.cardNaturalWidth, card.cardNaturalHeight)
        const aspect = (natShort > 0 && natLong > 0)
            ? Math.max(1.0, natLong / natShort)
            : Math.max(1.0, Math.max(physW, physH) / Math.max(1.0, dispShort))
        const shortRatio = Math.max(0.72, 0.88 / Math.sqrt(aspect))
        const headroom = AppShellController.thumbMode === "quality" ? 1.15 : 1.0
        const reqNominal = (dispShort / shortRatio) * headroom
        let edge = 768
        if (reqNominal <= 384) edge = 384
        else if (reqNominal <= 512) edge = 512
        const cardEdge = edge >= card.effectiveBucket ? 0 : edge
        if (baseEdge > 0 && cardEdge > 0) return Math.min(baseEdge, cardEdge)
        return cardEdge > 0 ? cardEdge : baseEdge
    }
    readonly property real requiredNaturalScale: {
        if (!card.cardLodSettled || card.physicalWidth <= 0 || card.physicalHeight <= 0) return 0
        if (card.cardNaturalWidth <= 0 || card.cardNaturalHeight <= 0) return 0
        const sx = card.physicalWidth / card.cardNaturalWidth
        const sy = card.physicalHeight / card.cardNaturalHeight
        return AppShellController.activeViewMode === "adaptive" ? Math.min(sx, sy) : Math.max(sx, sy)
    }
    readonly property int lodTargetEdge: {
        if (!card.cardLodSettled) return 512
        const natLong = Math.max(card.cardNaturalWidth, card.cardNaturalHeight)
        const rawEdge = (natLong > 0 && card.requiredNaturalScale > 0)
            ? Math.min(natLong, card.requiredNaturalScale * natLong)
            : Math.max(card.physicalWidth, card.physicalHeight)
        return Math.max(512, Math.min(2560, Math.ceil(rawEdge / 128) * 128))
    }
    readonly property bool wantLodUpgrade: {
        if (!card.shouldLoadThumb || card.galleryPaused || card.cardFastScrolling
            || AppShellController.thumbMode !== "quality" || !card.cardInViewport
            || !card.cardLodSettled || !thumbItem.ready || thumbItem.lodLoaded
            || thumbItem.decodedWidth <= 0 || thumbItem.decodedHeight <= 0) {
            return false
        }
        const natW = card.cardNaturalWidth
        const natH = card.cardNaturalHeight
        if (natW <= thumbItem.decodedWidth && natH <= thumbItem.decodedHeight) return false
        const decScale = AppShellController.activeViewMode === "adaptive"
            ? Math.min(card.physicalWidth / thumbItem.decodedWidth, card.physicalHeight / thumbItem.decodedHeight)
            : Math.max(card.physicalWidth / thumbItem.decodedWidth, card.physicalHeight / thumbItem.decodedHeight)
        if (decScale <= 1.45) return false
        const natShort = Math.min(natW, natH)
        const natLong = Math.max(natW, natH)
        const fitShort = (natShort > 0 && natLong > 0)
            ? Math.min(natShort, Math.round(card.lodTargetEdge * (natShort / natLong)))
            : card.lodTargetEdge
        const guaranteedShort = Math.min(natShort > 0 ? natShort : card.lodTargetEdge,
            Math.max(fitShort, Math.round(card.effectiveBucket * 0.72), Math.floor(card.lodTargetEdge * 0.5)))
        const curShort = Math.min(thumbItem.decodedWidth, thumbItem.decodedHeight)
        return guaranteedShort > (curShort * 1.15)
    }

    function syncLoadLatch(): void {
        if (card.cardHydrating) return
        if (thumbItem.ready && card.loadedBaseUrl.length > 0 && card.loadedBaseUrl === card.cardImageUrl) return
        card.latchedPrio = card.cardInViewport ? "high" : "med"
        card.cacheOnlyLoad = card.cardFastScrolling
    }

    Component.onCompleted: card.syncLoadLatch()
    onCardImageUrlChanged: {
        if (card.cardImageUrl.length === 0) card.loadedBaseUrl = ""
        if (!card.cardHydrating) card.syncLoadLatch()
    }
    onCardHydratingChanged: if (!card.cardHydrating) card.syncLoadLatch()
    onCardFastScrollingChanged: if (!card.cardFastScrolling && card.cacheOnlyLoad && !thumbItem.ready) card.cacheOnlyLoad = false

    // 轻盈克制环境底影（悬停时柔和微展，不厚重不越界）
    Rectangle {
        anchors {
            fill: cardSurface
            topMargin: card.isHovered ? 2 : 1
            bottomMargin: card.isHovered ? -3 : -1
            leftMargin: 0
            rightMargin: 0
        }
        radius: Theme.radiusCard + 1
        color: card.isHovered ? Theme.shadowCardHover : Theme.shadowCardColor
        z: -2
        Behavior on color { ColorAnimation { duration: Theme.animFast } }
        Behavior on anchors.topMargin { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutQuart } }
        Behavior on anchors.bottomMargin { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutQuart } }
    }

    // 选中强调色外环光晕
    Rectangle {
        opacity: card.isSelected ? 1.0 : 0.0
        visible: opacity > 0.01
        anchors { fill: cardSurface; margins: -3 }
        radius: Theme.radiusCard + 3; color: "transparent"; border.width: 2; border.color: Theme.accentRing; z: -1
        Behavior on opacity { NumberAnimation { duration: Theme.animMicro; easing.type: Easing.OutCubic } }
    }

    Rectangle {
        id: cardSurface
        anchors.fill: parent
        radius: Theme.radiusCard
        antialiasing: true
        color: (card.isHovered && !card.isSelected) ? Theme.bgCardHover : Theme.bgCard
        transform: Translate {
            y: (card.isHovered && !card.isSelected) ? -3 : 0
            Behavior on y { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutQuart } }
        }
        Behavior on color { ColorAnimation { duration: Theme.animMicro } }

        // 图像区：零 FBO 原生纹理源 + 单通道 SDF 圆角着色器
        Item {
            id: mediaArea
            anchors { top: parent.top; left: parent.left; right: parent.right; topMargin: 1; leftMargin: 1; rightMargin: 1 }
            height: Math.max(0, parent.height - card.cardFooterHeight - (card.cardFooterHeight > 0 ? 1 : 2))

            Rectangle {
                anchors.fill: parent; z: -2; radius: Math.max(1, Theme.radiusCard - 1); color: Theme.bgCardMedia
                Behavior on color { ColorAnimation { duration: Theme.animNormal } }
                Rectangle {
                    visible: card.cardFooterHeight > 0
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: Math.min(parent.height * 0.5, Theme.radiusCard + 2); color: parent.color
                }
            }

            // 单槽位零拷贝 RHI 缩略图与 LOD 组件（上传后立即释放 CPU 像素缓冲，LOD 就绪原地替换单纹理）
            MasonryThumbItem {
                id: thumbItem
                anchors.fill: parent; z: -1
                active: card.shouldLoadThumb
                sourceUrl: card.cardImageUrl
                thumbMode: AppShellController.thumbMode
                bucket: card.effectiveBucket
                thumbRevision: card.cardThumbRevision
                priority: card.latchedPrio
                displayEdge: card.effectiveDisplayEdge
                cacheOnly: card.cacheOnlyLoad
                wantLod: card.wantLodUpgrade
                lodEdge: card.lodTargetEdge
                fitMode: AppShellController.activeViewMode === "adaptive" ? 1.0 : 0.0
                topRadius: Math.max(1, Theme.radiusCard - 1)
                bottomRadius: card.cardFooterHeight > 0 ? 0 : Math.max(1, Theme.radiusCard - 1)
                lutSource: card.gridLutSource
                lutEnabled: card.gridLutEnabled && card.gridLutSource !== null
                onReadyChanged: if (ready) card.loadedBaseUrl = card.cardImageUrl
            }

            // 罕见状态与角标全部按需懒加载，常态画廊卡片彻底消除隐藏 MIcon ShaderEffect 与冗余节点
            Loader {
                anchors.centerIn: parent
                active: !card.cardOffline && !card.cacheOnlyLoad && card.shouldLoadThumb && thumbItem.failed
                sourceComponent: Component {
                    Column {
                        spacing: 3
                        MText { anchors.horizontalCenter: parent.horizontalCenter; /*: 画廊卡片上的占位提示：这张图片的缩略图解码失败 */ text: qsTr("无法解码"); color: Theme.textMuted; fontSize: Theme.fontSizeSm; fontWeight: Theme.weightEmphasis }
                        MText { anchors.horizontalCenter: parent.horizontalCenter; visible: card.cardExt.length > 0; text: card.cardExt.toUpperCase(); color: Theme.textMuted; fontSize: Theme.fontSizeXs; fontFamily: Theme.fontMono }
                    }
                }
            }

            Loader {
                anchors.centerIn: parent
                active: card.cardOffline
                sourceComponent: Component {
                    Column {
                        spacing: 4
                        MIcon { anchors.horizontalCenter: parent.horizontalCenter; name: "info"; size: 16; color: Theme.statusBusy }
                        MText { anchors.horizontalCenter: parent.horizontalCenter; /*: 画廊卡片上的占位提示：素材所在的磁盘卷当前未连接 */ text: qsTr("离线卷"); color: Theme.statusBusy; fontSize: Theme.fontSizeSm; fontWeight: Theme.weightEmphasis }
                    }
                }
            }

            Loader {
                anchors.centerIn: parent
                active: !card.cardOffline && card.cardImageUrl.length === 0
                sourceComponent: Component {
                    MText { text: "#" + card.cardIndex; color: Theme.textMuted; fontSize: Theme.fontSizeXs; fontFamily: Theme.fontMono; tabularNums: true }
                }
            }

            // 极速占位态：骨架/首批入库或后台缩略图解码期间显示轻量格式胶囊，出图后自动卸载零常驻节点
            Loader {
                anchors.centerIn: parent
                active: !card.cardOffline && card.cardImageUrl.length > 0 && !thumbItem.ready && !thumbItem.failed
                sourceComponent: Component {
                    Rectangle {
                        implicitWidth: placeholderLabel.implicitWidth + 16
                        implicitHeight: 22
                        radius: 6
                        color: Theme.bgCard
                        opacity: 0.72
                        border.width: 1
                        border.color: Theme.borderSubtle
                        MText {
                            id: placeholderLabel
                            anchors.centerIn: parent
                            text: card.cardExt.length > 0 ? card.cardExt.toUpperCase() : "···"
                            color: Theme.textMuted
                            fontSize: Theme.fontSizeXs
                            fontFamily: Theme.fontMono
                            fontWeight: Theme.weightEmphasis
                        }
                    }
                }
            }

            // 左上角：叠放角标与 AI 标识（按需实例化）
            Loader {
                anchors { top: parent.top; left: parent.left; margins: 7 }
                active: (card.cardStackCount > 1 && card.cardStackId.length > 0)
                    || (card.cardProvenance === "ai_generated" && !card.cardOffline)
                sourceComponent: Component {
                    Row {
                        spacing: 4
                        Rectangle {
                            visible: card.cardStackCount > 1 && card.cardStackId.length > 0
                            width: stackBadgeRow.implicitWidth + 12; height: 20; radius: Math.round(height * 0.5)
                            color: stackBadgeMouse.containsMouse ? Theme.accent : Theme.glassBadge
                            Behavior on color { ColorAnimation { duration: Theme.animMicro } }
                            Row {
                                id: stackBadgeRow
                                anchors.centerIn: parent; spacing: 3
                                MIcon { anchors.verticalCenter: parent.verticalCenter; name: "layers"; size: 11; color: stackBadgeMouse.containsMouse ? Theme.textOnAccent : Theme.accentText }
                                MText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: String(card.cardStackCount)
                                    color: stackBadgeMouse.containsMouse ? Theme.textOnAccent : Theme.accentText
                                    fontSize: Theme.fontSize2xs; fontWeight: Theme.weightEmphasis; fontFamily: Theme.fontMono; tabularNums: true
                                }
                            }
                            MouseArea {
                                id: stackBadgeMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: (mouse) => { mouse.accepted = true; AiMcpController.openStackDrawer(card.cardStackId) }
                            }
                        }
                        Rectangle {
                            visible: card.cardProvenance === "ai_generated" && !card.cardOffline
                            width: aiProvLbl.implicitWidth + 10; height: 18; radius: Math.round(height * 0.5)
                            color: Theme.glassBadge
                            MText { id: aiProvLbl; anchors.centerIn: parent; text: "AI"; color: Theme.textSecondary; fontSize: Theme.fontSize2xs; fontWeight: Theme.weightEmphasis; fontFamily: Theme.fontMono }
                        }
                    }
                }
            }

            // 右上角：克制微角标（星级 / HDR / 色域，按需实例化）
            Loader {
                anchors { top: parent.top; right: parent.right; margins: 7 }
                active: card.cardRating > 0
                    || (card.isHdrAsset && !card.cardOffline)
                    || (!card.isHdrAsset && !card.cardOffline && card.cardColorBadge.length > 0)
                sourceComponent: Component {
                    Row {
                        spacing: 4
                        Rectangle {
                            visible: card.cardRating > 0; width: starBadgeRow.implicitWidth + 10; height: 18; radius: Math.round(height * 0.5)
                            color: Theme.glassBadge
                            Row {
                                id: starBadgeRow
                                anchors.centerIn: parent; spacing: 2
                                MIcon { anchors.verticalCenter: parent.verticalCenter; name: "star-filled"; size: 10; color: Theme.starActive }
                                MText { anchors.verticalCenter: parent.verticalCenter; text: String(card.cardRating); color: Theme.starActive; fontSize: Theme.fontSize2xs; fontWeight: Theme.weightEmphasis; fontFamily: Theme.fontMono; tabularNums: true }
                            }
                        }
                        Rectangle {
                            visible: card.isHdrAsset && !card.cardOffline; width: hdrBadgeLbl.implicitWidth + 10; height: 18; radius: Math.round(height * 0.5)
                            color: Theme.glassBadge
                            MText { id: hdrBadgeLbl; anchors.centerIn: parent; text: "HDR"; color: Theme.accentText; fontSize: Theme.fontSize2xs; fontWeight: Theme.weightEmphasis; fontFamily: Theme.fontMono }
                        }
                        Rectangle {
                            visible: !card.isHdrAsset && !card.cardOffline && card.cardColorBadge.length > 0
                            width: colorBadgeLbl.implicitWidth + 10; height: 18; radius: Math.round(height * 0.5)
                            color: Theme.glassBadge
                            MText { id: colorBadgeLbl; anchors.centerIn: parent; text: card.cardColorBadge; color: Theme.textBody; fontSize: Theme.fontSize2xs; fontWeight: Theme.weightEmphasis; fontFamily: Theme.fontMono }
                        }
                    }
                }
            }

            // 隐藏底栏时悬停轻柔淡入元信息胶囊（按需实例化）
            Loader {
                anchors { left: parent.left; bottom: parent.bottom; margins: 7 }
                active: card.cardFooterHeight === 0 && card.isHovered && !card.isSelected && !card.cardOffline && card.cardSubtitle.length > 0
                sourceComponent: Component {
                    Rectangle {
                        width: Math.min(mediaArea.width - 14, metaBadgeText.implicitWidth + 14); height: 20; radius: Math.round(height * 0.5)
                        color: Theme.glassBadge
                        MText { id: metaBadgeText; anchors.centerIn: parent; width: parent.width - 10; horizontalAlignment: Qt.AlignHCenter; text: card.cardSubtitle; color: Theme.textPrimary; fontSize: Theme.fontSizeXs; tabularNums: true; elideRight: true }
                    }
                }
            }
        }

        // 极简画册底栏（无多余横割线，靠留白与字阶自然区隔）
        Item {
            visible: card.cardFooterHeight > 0
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: card.cardFooterHeight

            Column {
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 10; rightMargin: 10 }
                spacing: 3

                Item {
                    width: parent.width
                    height: titleText.implicitHeight
                    clip: card.cardTransitioning

                    MText {
                        id: titleText
                        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                        width: card.cardTransitioning ? implicitWidth : parent.width
                        text: card.cardTitle.length > 0 ? card.cardTitle : ("#" + card.cardIndex)
                        color: (card.isSelected || card.isHovered) ? Theme.textPrimary : Theme.textEmphasis
                        fontSize: Theme.fontSizeMd
                        fontWeight: card.isSelected ? Theme.weightEmphasis : Theme.weightRegular
                        elideRight: !card.cardTransitioning
                    }
                }

                Item {
                    width: parent.width
                    height: Math.max(subtitleText.implicitHeight, dotRow.implicitHeight)

                    Item {
                        anchors {
                            left: parent.left
                            right: dotRow.visible ? dotRow.left : parent.right
                            rightMargin: dotRow.visible ? 6 : 0
                            top: parent.top
                            bottom: parent.bottom
                        }
                        clip: card.cardTransitioning

                        MText {
                            id: subtitleText
                            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                            width: card.cardTransitioning ? implicitWidth : parent.width
                            text: card.cardSubtitle.length > 0
                                ? card.cardSubtitle
                                : ((card.cardNaturalWidth > 0 && card.cardNaturalHeight > 0)
                                    ? (card.cardNaturalWidth + "×" + card.cardNaturalHeight) : "")
                            color: card.cardOffline ? Theme.statusBusy : Theme.textMuted
                            fontSize: Theme.fontSizeXs
                            tabularNums: true
                            elideRight: !card.cardTransitioning
                        }
                    }

                    Row {
                        id: dotRow
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        visible: card.cardColors && card.cardColors.length > 0; spacing: 3
                        Rectangle { visible: card.cardColors && card.cardColors.length > 0; width: 6; height: 6; radius: 3; color: (card.cardColors && card.cardColors.length > 0) ? card.cardColors[0] : "transparent"; border.width: 0.5; border.color: Theme.borderCard }
                        Rectangle { visible: card.cardColors && card.cardColors.length > 1; width: 6; height: 6; radius: 3; color: (card.cardColors && card.cardColors.length > 1) ? card.cardColors[1] : "transparent"; border.width: 0.5; border.color: Theme.borderCard }
                        Rectangle { visible: card.cardColors && card.cardColors.length > 2; width: 6; height: 6; radius: 3; color: (card.cardColors && card.cardColors.length > 2) ? card.cardColors[2] : "transparent"; border.width: 0.5; border.color: Theme.borderCard }
                    }
                }
            }
        }

        // 暗室模式顶部 1px 柔和边缘光
        Rectangle {
            visible: Theme.isDark && !card.isSelected
            anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: Theme.radiusCard; rightMargin: Theme.radiusCard; topMargin: 1 }
            height: 1; z: 49; color: Theme.highlightTop
            opacity: card.isHovered ? 0.55 : 0.22
            Behavior on opacity { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
        }

        // 顶层圆角边框与选中强调框
        Rectangle {
            anchors.fill: parent; z: 50; radius: Theme.radiusCard; color: "transparent"
            border.width: card.isSelected ? 2 : 1
            border.color: card.isSelected ? Theme.accent : (card.cardOffline ? Theme.statusBusy : (card.isHovered ? Theme.borderStrong : Theme.borderCard))
            Behavior on border.color { ColorAnimation { duration: Theme.animMicro } }
        }
    }
}
