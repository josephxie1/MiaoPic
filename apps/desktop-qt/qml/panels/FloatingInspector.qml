// FloatingInspector.qml — Atelier 极境画室右侧悬浮详情面板（视觉主次清晰：大图预览 > 标题星标与快捷操作 > 主色调 > 组织与参数）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import MiaoPic

Item {
    id: inspectorRoot

    property bool open: AppShellController.inspectorOpen
    property Item backdropSource: null
    property bool scrollThrottled: false
    property bool backdropFrozen: false
    property real externalReveal: -1
    property real externalSlideDistance: Theme.inspectorWidth + 16
    readonly property bool usingExternalReveal: inspectorRoot.externalReveal >= 0
    property int selectedCount: 0
    property string previewImageUrl: ""
    property string assetTitle: qsTr("未选中")
    property string assetDimensions: "—"
    property string assetFormat: "—"

    signal requestOpenLightbox()

    property string hoveredHex: ""
    readonly property var paletteExportModes: [{ id: "css", lbl: "CSS" }, { id: "json", lbl: "JSON" }, { id: "hex", lbl: "HEX" }]
    readonly property var hdrLabels: ({ pq: "HDR (PQ)", hlg: "HDR (HLG)", scene_linear: qsTr("HDR (线性)"), gain_map: qsTr("HDR (增益图)") })

    readonly property var detail: OrganizeController.activeDetail
    readonly property bool hasDetail: inspectorRoot.selectedCount === 1 && detail && detail.id !== undefined && String(detail.id).length > 0
    readonly property string detailId: hasDetail ? String(detail.id) : ""
    readonly property bool detailOffline: hasDetail && detail.isOffline === true
    readonly property int detailRating: hasDetail && detail.rating !== undefined ? Number(detail.rating) : 0
    readonly property var detailPalettes: (hasDetail && detail.palettes) ? detail.palettes : []
    readonly property var detailFolders: (hasDetail && detail.folders) ? detail.folders : []
    readonly property var detailTags: (hasDetail && detail.tags) ? detail.tags : []
    readonly property string resolvedThumbRaw: hasDetail && detail.thumbUrl ? String(detail.thumbUrl) : (inspectorRoot.selectedCount === 1 ? inspectorRoot.previewImageUrl : "")
    readonly property string resolvedThumb: {
        if (resolvedThumbRaw.length === 0) return ""
        if (resolvedThumbRaw.indexOf("image://miaopic-thumb/") === 0 && resolvedThumbRaw.indexOf("edge=") < 0) {
            return resolvedThumbRaw + (resolvedThumbRaw.indexOf("?") >= 0 ? "&" : "?") + "edge=512&prio=med"
        }
        return resolvedThumbRaw
    }

    function isSafeHttpUrl(raw: string): bool {
        return /^https?:\/\/[^\/\s]+/i.test(String(raw || "").trim())
    }

    function monoMatrixCards(): var {
        if (inspectorRoot.hasDetail) {
            const d = inspectorRoot.detail
            const cm = d.colorMode ? String(d.colorMode) : "RGB"
            const bd = d.bitDepth ? (" " + qsTr("%1位").arg(String(d.bitDepth))) : ""
            return [
                { k: qsTr("分辨率"), v: d.dimensions ? String(d.dimensions) : "—" },
                //: 详情面板规格卡的标题，下面显示素材文件的体积
                { k: qsTr("大小"), v: d.fileSizeText ? String(d.fileSizeText) : "—" },
                { k: qsTr("格式"), v: (d.extUpper ? String(d.extUpper) : qsTr("图像")) + " · " + cm + bd },
                //: 详情面板规格卡的标题，下面显示素材的导入时间
                { k: qsTr("导入"), v: d.importedAtText ? String(d.importedAtText) : "—" }
            ]
        }
        return [
            //: 详情面板规格卡的标题，下面显示当前选中的素材数量
            { k: qsTr("已选"), v: inspectorRoot.selectedCount > 0 ? qsTr("%n 项", "", inspectorRoot.selectedCount) : "—" },
            { k: qsTr("分辨率"), v: inspectorRoot.assetDimensions },
            { k: qsTr("格式"), v: inspectorRoot.assetFormat },
            //: 详情面板规格卡的标题，下面显示当前素材库里的素材总数；「未打开」指还没有打开任何素材库
            { k: qsTr("图库"), v: LibraryController.libraryOpen ? qsTr("%n 项", "", LibraryController.currentAssetCount) : qsTr("未打开") }
        ]
    }

    readonly property var cachedExtraMetaRows: {
        if (!inspectorRoot.hasDetail) return []
        const d = inspectorRoot.detail
        const rows = []
        const hLbl = inspectorRoot.hdrLabels[d.hdrType ? String(d.hdrType) : ""] || ""
        if (hLbl.length > 0) rows.push({ k: qsTr("动态范围"), v: hLbl })
        if (d.iccProfile && String(d.iccProfile).length > 0) rows.push({ k: qsTr("色彩配置"), v: String(d.iccProfile) })
        if (d.rootName && String(d.rootName).length > 0) rows.push({ k: qsTr("所属卷"), v: String(d.rootName) })
        if (d.absPath && String(d.absPath).length > 0) rows.push({ k: qsTr("路径"), v: String(d.absPath) })
        return rows
    }

    implicitWidth: Theme.inspectorWidth
    width: Theme.inspectorWidth
    visible: inspectorRoot.usingExternalReveal
        ? (inspectorRoot.open || inspectorRoot.externalReveal > 0.005)
        : (inspectorRoot.open || opacity > 0.01)
    enabled: inspectorRoot.open
    opacity: inspectorRoot.usingExternalReveal
        ? Math.min(1.0, inspectorRoot.externalReveal * 1.6)
        : (inspectorRoot.open ? 1.0 : 0.0)
    transform: Translate {
        x: inspectorRoot.usingExternalReveal
            ? ((1.0 - inspectorRoot.externalReveal) * inspectorRoot.externalSlideDistance)
            : (inspectorRoot.open ? 0 : 28)
        Behavior on x { enabled: !inspectorRoot.usingExternalReveal; NumberAnimation { duration: inspectorRoot.open ? Theme.animNormal : Theme.animExit; easing.type: Easing.OutQuart } }
    }
    Behavior on opacity { enabled: !inspectorRoot.usingExternalReveal; NumberAnimation { duration: inspectorRoot.open ? Theme.animFast : Theme.animExit; easing.type: Easing.OutCubic } }

    // 磨砂玻璃悬浮底板（画廊退避模式下与缩略图零重叠，复用系统原生 Acrylic 玻璃免除整屏空白 FBO 抓拍；灯箱叠层模式下按需启用实时穿透模糊）
    GlassSurface {
        anchors.fill: parent
        backdropSource: inspectorRoot.backdropSource
        enableBackdropBlur: inspectorRoot.backdropSource !== null
        throttleActive: inspectorRoot.scrollThrottled
        freezeBackdrop: inspectorRoot.backdropFrozen
        tintColor: Theme.glassDrawer
        luminosityOpacity: Theme.glassDrawerLuminosity
        borderColor: Theme.borderHud
        cornerRadius: Theme.radiusInspector
        enableShadow: true
        shadowOffsetY: Theme.isDark ? 6.0 : 4.5
        shadowBlur: Theme.isDark ? 14.0 : 12.0
    }

    // 拦截空白区点击、悬停与滚轮穿透
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        onWheel: (w) => { w.accepted = true }
    }

    Flickable {
        id: inspFlick
        anchors { fill: parent; leftMargin: 16; rightMargin: 12; topMargin: 12; bottomMargin: 14 }
        contentWidth: width
        contentHeight: contentCol.implicitHeight + 16
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: MScrollBar { id: inspVBar }

        ColumnLayout {
            id: contentCol
            width: Math.max(0, inspFlick.width - 10)
            spacing: 14

            // 顶栏（极简标题 + 圆形图钉/关闭）
            RowLayout {
                Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 4
                MText {
                    Layout.fillWidth: true; Layout.minimumWidth: 0
                    text: inspectorRoot.selectedCount > 1 ? qsTr("已选 %n 项", "", inspectorRoot.selectedCount) : qsTr("详情")
                    color: Theme.textPrimary; fontSize: Theme.fontSizeMd; fontWeight: Theme.weightEmphasis; elideRight: true
                }
                MIconButton {
                    iconName: "pin"; buttonSize: 28; iconSize: 15; circular: true
                    active: AppShellController.inspectorPinned
                    tooltipText: AppShellController.inspectorPinned ? qsTr("取消固定") : qsTr("固定面板")
                    onClicked: AppShellController.toggleInspectorPinned()
                }
                MIconButton {
                    iconName: "close"; iconSize: 14; buttonSize: 28; circular: true
                    tooltipText: qsTr("关闭 (I)")
                    onClicked: AppShellController.inspectorOpen = false
                }
            }

            // 视觉焦点：作品缩略图画框
            Rectangle {
                Layout.fillWidth: true; Layout.minimumWidth: 0; implicitHeight: 158
                radius: Theme.radiusCard; color: Theme.bgCardMedia
                border.width: 1; border.color: previewMouse.containsMouse && inspectorRoot.resolvedThumb.length > 0 ? Theme.borderStrong : Theme.borderSubtle
                clip: true
                Behavior on border.color { ColorAnimation { duration: Theme.animMicro } }

                Image {
                    anchors { fill: parent; margins: 6 }
                    asynchronous: true; cache: false; fillMode: Image.PreserveAspectFit; smooth: true; mipmap: false
                    sourceSize: Qt.size(512, 512)
                    visible: inspectorRoot.visible && inspectorRoot.resolvedThumb.length > 0
                    source: inspectorRoot.visible ? inspectorRoot.resolvedThumb : ""
                    scale: previewMouse.containsMouse ? 1.02 : 1.0
                    Behavior on scale { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutQuart } }
                }

                Column {
                    anchors.centerIn: parent
                    visible: inspectorRoot.resolvedThumb.length === 0
                    spacing: 6
                    MIcon {
                        anchors.horizontalCenter: parent.horizontalCenter
                        name: inspectorRoot.selectedCount > 1 ? "layers" : "all"
                        size: 22
                        color: Theme.textMuted
                    }
                    MText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: inspectorRoot.selectedCount > 1 ? qsTr("已选 %n 项", "", inspectorRoot.selectedCount) : qsTr("未选中")
                        color: Theme.textMuted; fontSize: Theme.fontSizeXs
                    }
                }

                // 悬停轻盈大图触发徽章
                Rectangle {
                    anchors { right: parent.right; bottom: parent.bottom; margins: 8 }
                    implicitWidth: previewHintLbl.implicitWidth + 14; implicitHeight: 22; radius: 11
                    color: Theme.glassBadge; border.width: 1; border.color: Theme.borderHud
                    opacity: (previewMouse.containsMouse && inspectorRoot.resolvedThumb.length > 0) ? 1.0 : 0.0
                    scale: opacity > 0.5 ? 1.0 : 0.92
                    Behavior on opacity { NumberAnimation { duration: Theme.animMicro; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutQuart } }
                    MText { id: previewHintLbl; anchors.centerIn: parent; /*: 鼠标悬停在详情面板缩略图上时出现的小徽章，表示点击可打开大图查看 */ text: qsTr("大图"); color: Theme.textPrimary; fontSize: Theme.fontSizeXs; fontWeight: Theme.weightEmphasis }
                }

                MouseArea {
                    id: previewMouse
                    anchors.fill: parent; hoverEnabled: true; enabled: inspectorRoot.resolvedThumb.length > 0
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: inspectorRoot.requestOpenLightbox()
                }
            }

            // 标题 + 星标与快捷操作 + 来源链接
            ColumnLayout {
                objectName: "inspectorPrimaryActionsSection"
                Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 8

                Rectangle {
                    Layout.fillWidth: true; Layout.minimumWidth: 0; implicitHeight: 32
                    radius: Theme.radiusSm
                    color: inlineTitleInput.activeFocus ? Theme.bgInputFocus : (titleHover.hovered && inspectorRoot.hasDetail && !LibraryController.readOnly ? Theme.bgSurfaceSubtle : "transparent")
                    border.width: 1
                    border.color: inlineTitleInput.activeFocus ? Theme.accent : (titleHover.hovered && inspectorRoot.hasDetail && !LibraryController.readOnly ? Theme.borderSubtle : "transparent")
                    Behavior on color { ColorAnimation { duration: Theme.animMicro } }
                    Behavior on border.color { ColorAnimation { duration: Theme.animMicro } }

                    HoverHandler { id: titleHover }

                    RowLayout {
                        anchors { fill: parent; leftMargin: 6; rightMargin: 6 }
                        spacing: 4
                        TextInput {
                            id: inlineTitleInput
                            property string editingAssetId: ""
                            property string editingOrigName: ""
                            property bool renamingCommitGuard: false
                            Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumWidth: 0; Layout.preferredWidth: 0
                            verticalAlignment: TextInput.AlignVCenter
                            readOnly: !inspectorRoot.hasDetail || LibraryController.readOnly; selectByMouse: true
                            color: Theme.textPrimary; selectionColor: Theme.textSelectionBg; selectedTextColor: Theme.textSelectionFg
                            font.family: Theme.fontSans; font.pixelSize: Theme.fontSizeMd; font.weight: Theme.weightEmphasis; font.hintingPreference: Font.PreferNoHinting; clip: true
                            Binding {
                                target: inlineTitleInput; property: "text"
                                value: inspectorRoot.hasDetail ? String(inspectorRoot.detail.fileName)
                                    : (inspectorRoot.selectedCount > 1 ? qsTr("已选 %n 项", "", inspectorRoot.selectedCount) : inspectorRoot.assetTitle)
                                when: !inlineTitleInput.activeFocus; restoreMode: Binding.RestoreNone
                            }
                            onActiveFocusChanged: {
                                if (activeFocus && inspectorRoot.hasDetail && !LibraryController.readOnly) {
                                    editingAssetId = inspectorRoot.detailId
                                    editingOrigName = String(inspectorRoot.detail.fileName || "")
                                } else if (!activeFocus && !renamingCommitGuard) {
                                    editingAssetId = ""
                                    editingOrigName = ""
                                }
                            }
                            function commitInlineRename(): void {
                                if (renamingCommitGuard || !LibraryController.libraryOpen || LibraryController.readOnly) return
                                const targetId = editingAssetId
                                if (targetId.length === 0) return
                                const origName = editingOrigName
                                const next = text.trim()
                                renamingCommitGuard = true
                                editingAssetId = ""
                                editingOrigName = ""
                                Qt.callLater(() => { inlineTitleInput.renamingCommitGuard = false })
                                if (next.length > 0 && next !== origName) {
                                    AssetContextController.renameSingle(targetId, next)
                                } else if (inspectorRoot.hasDetail && inspectorRoot.detailId === targetId) {
                                    text = origName
                                }
                            }
                            onAccepted: {
                                commitInlineRename()
                                focus = false
                            }
                            onEditingFinished: commitInlineRename()
                            Keys.onEscapePressed: (ev) => {
                                renamingCommitGuard = true
                                const origName = editingOrigName
                                editingAssetId = ""
                                editingOrigName = ""
                                if (inspectorRoot.hasDetail) text = String(inspectorRoot.detail.fileName || origName)
                                focus = false
                                AppShellController.requestCanvasFocus()
                                Qt.callLater(() => { inlineTitleInput.renamingCommitGuard = false })
                                ev.accepted = true
                            }
                        }
                        MIcon {
                            Layout.alignment: Qt.AlignVCenter
                            visible: inspectorRoot.hasDetail && !LibraryController.readOnly
                            name: "edit"; size: 13
                            color: inlineTitleInput.activeFocus ? Theme.accentText : Theme.textSecondary
                            opacity: (inlineTitleInput.activeFocus || titleHover.hovered) ? 1.0 : 0.0
                            Behavior on opacity { NumberAnimation { duration: Theme.animMicro } }
                        }
                    }
                }

                RowLayout {
                    objectName: "inspectorRatingActionsRow"
                    Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 4
                    MStarRatingRow {
                        objectName: "inspectorStarRatingRow"
                        rating: inspectorRoot.detailRating
                        interactive: inspectorRoot.hasDetail && !LibraryController.readOnly
                        buttonSize: 26; iconSize: 16; spacing: 2
                        onStarClicked: (stars) => OrganizeController.setRating([inspectorRoot.detailId], stars === inspectorRoot.detailRating ? 0 : stars)
                    }
                    Item { Layout.fillWidth: true; Layout.minimumWidth: 0 }
                    Rectangle {
                        visible: inspectorRoot.detailOffline
                        implicitWidth: offlineLbl.implicitWidth + 12; implicitHeight: 20; radius: 10
                        color: Theme.statusBusySoft; border.width: 1; border.color: Theme.statusBusyRing
                        MText { id: offlineLbl; anchors.centerIn: parent; /*: 状态徽章：这张素材所在的磁盘卷当前处于离线状态 */ text: qsTr("离线卷"); color: Theme.statusBusy; fontSize: Theme.fontSizeXs; fontWeight: Theme.weightEmphasis }
                    }
                    RowLayout {
                        visible: inspectorRoot.hasDetail
                        spacing: 2
                        MIconButton {
                            objectName: "inspectorFetchOriginalBtn"
                            visible: SyncController.isManagedLibrary && SyncController.remotePath.length > 0
                            iconName: "download"; iconSize: 14
                            tooltipText: qsTr("下载远端原图")
                            buttonSize: 26; circular: true
                            enabled: inspectorRoot.detailId.length > 0 && !SyncController.syncing
                            onClicked: SyncController.fetchOriginal(inspectorRoot.detailId)
                        }
                        MIconButton {
                            objectName: "inspectorRevealInExplorerBtn"
                            iconName: "folder"; iconSize: 14
                            tooltipText: qsTr("在文件夹中显示")
                            buttonSize: 26; circular: true
                            enabled: !inspectorRoot.detailOffline
                            onClicked: TransferController.revealInExplorer(inspectorRoot.detailId)
                        }
                        MIconButton {
                            objectName: "inspectorOpenDefaultAppBtn"
                            iconName: "external"; iconSize: 13
                            tooltipText: qsTr("默认应用打开")
                            buttonSize: 26; circular: true
                            enabled: !inspectorRoot.detailOffline
                            onClicked: TransferController.openWithDefaultApp(inspectorRoot.detailId)
                        }
                    }
                }

                RowLayout {
                    visible: inspectorRoot.hasDetail
                    Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 4

                    MTextField {
                        id: urlInput
                        property string editingAssetId: ""
                        property string editingOrigUrl: ""
                        property bool urlCommitGuard: false
                        fieldHeight: 28; radius: Theme.radiusSm; bgColor: Theme.bgInput
                        focusBorderColor: Theme.accentRing; textColor: Theme.syntaxText
                        monospace: true; fontSize: Theme.fontSizeXs; readOnly: LibraryController.readOnly
                        placeholder: qsTr("来源链接…")
                        Binding {
                            target: urlInput; property: "text"
                            value: inspectorRoot.hasDetail && inspectorRoot.detail.sourceUrl ? String(inspectorRoot.detail.sourceUrl) : ""
                            when: !urlInput.inputFocused; restoreMode: Binding.RestoreNone
                        }
                        onInputFocusedChanged: {
                            if (inputFocused && inspectorRoot.hasDetail && !LibraryController.readOnly) {
                                editingAssetId = inspectorRoot.detailId
                                editingOrigUrl = inspectorRoot.detail.sourceUrl ? String(inspectorRoot.detail.sourceUrl) : ""
                            } else if (!inputFocused && !urlCommitGuard) {
                                editingAssetId = ""
                                editingOrigUrl = ""
                            }
                        }
                        function commitSourceUrl(): void {
                            if (urlCommitGuard || !LibraryController.libraryOpen || LibraryController.readOnly) return
                            const targetId = editingAssetId
                            if (targetId.length === 0) return
                            const origUrl = editingOrigUrl
                            const next = urlInput.text.trim()
                            urlCommitGuard = true
                            editingAssetId = ""
                            editingOrigUrl = ""
                            Qt.callLater(() => { urlInput.urlCommitGuard = false })
                            if (next !== origUrl) {
                                OrganizeController.updateSourceUrl(targetId, next)
                            }
                        }
                        onAccepted: { urlInput.commitSourceUrl(); urlInput.inputItem.focus = false }
                        onEditingFinished: urlInput.commitSourceUrl()
                        onEscapePressed: {
                            urlInput.urlCommitGuard = true
                            const origUrl = urlInput.editingOrigUrl
                            urlInput.editingAssetId = ""
                            urlInput.editingOrigUrl = ""
                            urlInput.text = (inspectorRoot.hasDetail && inspectorRoot.detail.sourceUrl) ? String(inspectorRoot.detail.sourceUrl) : origUrl
                            urlInput.inputItem.focus = false
                            AppShellController.requestCanvasFocus()
                            Qt.callLater(() => { urlInput.urlCommitGuard = false })
                        }
                    }
                    MIconButton {
                        objectName: "inspectorOpenSourceUrlBtn"
                        visible: inspectorRoot.hasDetail && inspectorRoot.detail.sourceUrl && String(inspectorRoot.detail.sourceUrl).length > 0
                        iconName: "globe"; iconSize: 14; tooltipText: qsTr("打开链接"); buttonSize: 26; circular: true
                        onClicked: {
                            const rawUrl = String((inspectorRoot.detail && inspectorRoot.detail.sourceUrl) || "").trim()
                            if (!inspectorRoot.isSafeHttpUrl(rawUrl)) {
                                AppShellController.showToast(qsTr("已拦截非网页链接（仅支持 http:// 或 https://）"), "warn")
                                return
                            }
                            Qt.openUrlExternally(rawUrl)
                        }
                    }
                    Connections {
                        target: OrganizeController
                        function onDetailChanged(): void {
                            const activeId = OrganizeController.activeDetailAssetId
                            if (inlineTitleInput.activeFocus && inlineTitleInput.editingAssetId.length > 0 && activeId !== inlineTitleInput.editingAssetId) {
                                inlineTitleInput.commitInlineRename()
                                inlineTitleInput.focus = false
                            }
                            if (urlInput.inputFocused && urlInput.editingAssetId.length > 0 && activeId !== urlInput.editingAssetId) {
                                urlInput.commitSourceUrl()
                                urlInput.inputItem.focus = false
                            }
                        }
                    }
                }
            }

            // 未选中素材时的简洁引导态（隐藏无意义的占位色条与空白规格卡）
            Rectangle {
                visible: !inspectorRoot.hasDetail && inspectorRoot.selectedCount === 0
                Layout.fillWidth: true; Layout.minimumWidth: 0
                implicitHeight: 96
                radius: Theme.radiusCard
                color: Theme.bgSurfaceSubtle
                border.width: 1; border.color: Theme.borderSubtle

                ColumnLayout {
                    anchors.centerIn: parent
                    width: parent.width - 28
                    spacing: 6

                    MIcon { Layout.alignment: Qt.AlignHCenter; name: "inspector"; size: 18; color: Theme.textMuted }
                    MText {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: qsTr("选择素材查看色彩、EXIF 与规格")
                        color: Theme.textSecondary
                        fontSize: Theme.fontSizeXs
                        wrap: true
                    }
                }
            }

            // 交互式主色调色谱带
            ColumnLayout {
                visible: inspectorRoot.hasDetail
                Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 6

                RowLayout {
                    Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 4
                    MText { Layout.fillWidth: true; Layout.minimumWidth: 0; text: qsTr("主色调"); color: Theme.textSecondary; fontSize: Theme.fontSizeXs; fontWeight: Theme.weightEmphasis; elideRight: true }
                    MText { visible: inspectorRoot.hoveredHex.length > 0; text: inspectorRoot.hoveredHex; color: Theme.accentText; fontFamily: Theme.fontMono; tabularNums: true; fontSize: Theme.fontSizeXs }
                    Repeater {
                        model: inspectorRoot.paletteExportModes
                        delegate: Rectangle {
                            id: cpChip
                            required property var modelData
                            visible: inspectorRoot.detailPalettes.length > 0 && inspectorRoot.hoveredHex.length === 0
                            implicitWidth: cpLbl.implicitWidth + 10; implicitHeight: 20; radius: Math.round(implicitHeight * 0.5)
                            color: cpMouse.pressed ? Theme.accentRing : (cpMouse.containsMouse ? Theme.accentSoft : "transparent")
                            Behavior on color { ColorAnimation { duration: Theme.animMicro } }
                            MText { id: cpLbl; anchors.centerIn: parent; text: String(cpChip.modelData.lbl); color: cpMouse.containsMouse ? Theme.accentText : Theme.textMuted; fontSize: Theme.fontSizeXs }
                            MouseArea { id: cpMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: StudioController.copyPaletteAs(inspectorRoot.detailPalettes, String(cpChip.modelData.id)) }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true; Layout.minimumWidth: 0; implicitHeight: 24
                    visible: inspectorRoot.detailPalettes.length > 0
                    radius: Theme.radiusSm
                    color: "transparent"
                    border.width: 1; border.color: Theme.borderSubtle
                    clip: true

                    RowLayout {
                        anchors.fill: parent
                        spacing: 1
                        Repeater {
                            model: inspectorRoot.detailPalettes
                            delegate: Rectangle {
                                id: swRect
                                required property var modelData
                                Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumWidth: 0
                                Layout.preferredWidth: swMouse.containsMouse ? 48 : 20
                                color: swRect.modelData.hex ? String(swRect.modelData.hex) : Theme.bgChip
                                Behavior on Layout.preferredWidth { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutQuart } }
                                MouseArea {
                                    id: swMouse
                                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onEntered: {
                                        const pct = Math.round(Number(swRect.modelData.ratio || 0) * 100)
                                        inspectorRoot.hoveredHex = String(swRect.modelData.hex) + (pct > 0 ? (" · " + pct + "%") : "")
                                    }
                                    onExited: inspectorRoot.hoveredHex = ""
                                    onClicked: OrganizeController.copyTextToClipboard(String(swRect.modelData.hex), qsTr("色值"))
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true; Layout.minimumWidth: 0; implicitHeight: 14
                    visible: inspectorRoot.detailPalettes.length === 0
                    radius: 7; color: "transparent"; border.width: 1; border.color: Theme.borderSubtle; clip: true
                    RowLayout {
                        anchors.fill: parent; spacing: 1
                        Repeater {
                            model: Theme.placeholderPalette
                            delegate: Rectangle { required property string modelData; Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumWidth: 0; color: modelData }
                        }
                    }
                }
            }

            Rectangle { visible: inspectorRoot.hasDetail; Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderSubtle; opacity: 0.7 }

            // 组织归档区：文件夹 / 标签 / 备注
            InspectorFolders { visible: inspectorRoot.hasDetail; assetId: inspectorRoot.detailId; folders: inspectorRoot.detailFolders; readOnly: LibraryController.readOnly; inspectorItem: inspectorRoot }
            TagEditor { visible: inspectorRoot.hasDetail; assetId: inspectorRoot.detailId; tags: inspectorRoot.detailTags; readOnly: LibraryController.readOnly }
            NoteEditor { visible: inspectorRoot.hasDetail; assetId: inspectorRoot.detailId; noteText: inspectorRoot.hasDetail && inspectorRoot.detail.note ? String(inspectorRoot.detail.note) : ""; readOnly: LibraryController.readOnly }

            Rectangle { visible: inspectorRoot.hasDetail; Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderSubtle; opacity: 0.7 }

            // 专业信息区：EXIF / AI / 插件
            InspectorExifPanel {
                id: exifPanel
                visible: inspectorRoot.hasDetail && exifPanel.hasExif
                exifMeta: inspectorRoot.hasDetail ? inspectorRoot.detail.exifMeta : null
            }
            InspectorAiMetaPanel {
                visible: inspectorRoot.hasDetail
                assetId: inspectorRoot.detailId
                aiMeta: inspectorRoot.hasDetail ? inspectorRoot.detail.aiMeta : null
                stackInfo: inspectorRoot.hasDetail ? inspectorRoot.detail.stack : null
                readOnly: LibraryController.readOnly
            }
            InspectorPluginPanel {
                id: pluginPanel
                visible: inspectorRoot.hasDetail && pluginPanel.hasContent
                assetId: inspectorRoot.detailId
                assetExt: inspectorRoot.hasDetail && inspectorRoot.detail.ext ? String(inspectorRoot.detail.ext) : ""
                readOnly: LibraryController.readOnly
            }

            Rectangle { visible: inspectorRoot.hasDetail || inspectorRoot.selectedCount > 0; Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderSubtle; opacity: 0.7 }

            // 2×2 Bento 核心规格卡片（等宽数字优先）
            GridLayout {
                visible: inspectorRoot.hasDetail || inspectorRoot.selectedCount > 0
                Layout.fillWidth: true; Layout.minimumWidth: 0; columns: 2; columnSpacing: 8; rowSpacing: 8
                Repeater {
                    model: inspectorRoot.monoMatrixCards()
                    delegate: Rectangle {
                        id: mCell
                        required property var modelData
                        Layout.fillWidth: true; Layout.minimumWidth: 0; Layout.preferredWidth: 1; implicitHeight: 54
                        radius: Theme.radiusMd; color: Theme.bgSurfaceSubtle; border.width: 1; border.color: Theme.borderSubtle
                        Column {
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 10; rightMargin: 10 }
                            spacing: 3
                            MText { width: parent.width; text: String(mCell.modelData.k); color: Theme.textMuted; fontSize: Theme.fontSize2xs; elideRight: true }
                            MText { width: parent.width; text: String(mCell.modelData.v); color: Theme.textPrimary; fontFamily: Theme.fontMono; tabularNums: true; fontSize: Theme.fontSizeSm; fontWeight: Theme.weightEmphasis; elideRight: true }
                        }
                    }
                }
            }

            // 扩展路径 / 色彩配置 / HDR 明细
            ColumnLayout {
                visible: inspectorRoot.cachedExtraMetaRows.length > 0
                Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 7
                Repeater {
                    model: inspectorRoot.cachedExtraMetaRows
                    delegate: RowLayout {
                        id: extRow
                        required property var modelData
                        Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 6
                        MText { Layout.preferredWidth: Theme.inspectorKeyWidth; Layout.minimumWidth: Theme.inspectorKeyWidth; Layout.alignment: Qt.AlignTop; text: String(extRow.modelData.k); color: Theme.textMuted; fontSize: Theme.fontSizeXs }
                        TextEdit {
                            Layout.fillWidth: true; Layout.minimumWidth: 0; Layout.preferredWidth: 0; Layout.alignment: Qt.AlignTop
                            readOnly: true; selectByMouse: true; wrapMode: TextEdit.WrapAtWordBoundaryOrAnywhere
                            text: String(extRow.modelData.v); color: Theme.textSecondary; selectionColor: Theme.textSelectionBg; selectedTextColor: Theme.textSelectionFg
                            font.family: Theme.fontMono; font.pixelSize: Theme.fontSizeXs; font.weight: Theme.weightRegular; font.hintingPreference: Font.PreferNoHinting; clip: true
                        }
                    }
                }
            }
        }
    }
}
