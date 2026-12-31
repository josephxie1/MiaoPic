// BottomDock.qml — Atelier 极简悬浮画廊控制胶囊（常态静默紧凑，单选素材时流畅伸展快捷评分/预览/复制）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

Item {
    id: dockRoot

    property Item backdropSource: null
    property bool scrollThrottled: false
    property bool backdropFrozen: false
    property int selectedCount: 0
    property var selectedAssetIds: []
    property int currentRating: 0
    property bool sortMenuOpen: false
    readonly property bool popoverOpen: sortMenuOpen
    property int sortGlassEpoch: 0

    readonly property bool singleSelected: dockRoot.selectedCount === 1
        && dockRoot.selectedAssetIds && dockRoot.selectedAssetIds.length === 1

    signal requestOpenLightbox()

    function openSortMenu(): void {
        sortCloseTimer.stop()
        if (!dockRoot.sortMenuOpen) dockRoot.sortMenuOpen = true
        dockRoot.sortGlassEpoch += 1
    }
    function scheduleSortMenuClose(): void { sortCloseTimer.restart() }
    function closePopovers(): void { sortCloseTimer.stop(); dockRoot.sortMenuOpen = false }

    onVisibleChanged: if (!visible) dockRoot.closePopovers()
    onXChanged: if (dockRoot.sortMenuOpen) dockRoot.sortGlassEpoch += 1
    onYChanged: if (dockRoot.sortMenuOpen) dockRoot.sortGlassEpoch += 1

    Timer {
        id: sortCloseTimer
        interval: 160; repeat: false
        onTriggered: if (!sortBtnHover.hovered && !sortPopoverHover.hovered) dockRoot.sortMenuOpen = false
    }

    implicitWidth: dockRow.implicitWidth + 20
    implicitHeight: Theme.dockHeight
    width: implicitWidth
    height: Theme.dockHeight

    Behavior on width { NumberAnimation { id: dockWidthAnim; duration: Theme.animNormal; easing.type: Easing.OutQuart } }

    GlassSurface {
        objectName: "bottomDockGlass"
        anchors.fill: parent
        backdropSource: dockRoot.backdropSource
        throttleActive: dockRoot.scrollThrottled
        freezeBackdrop: dockRoot.backdropFrozen || dockWidthAnim.running
        tintColor: Theme.glassHud
        borderColor: Theme.borderHud
        cornerRadius: Theme.radiusDock
        enableShadow: true
        shadowOffsetY: Theme.isDark ? 9.0 : 7.0
        shadowBlur: Theme.isDark ? 20.0 : 16.0
        blurMax: Theme.glassChromeBlurMax
        blurStrength: Theme.glassChromeBlurStrength
        blurMultiplier: Theme.glassChromeBlurMultiplier
        backdropCaptureScale: Theme.glassChromeCaptureScale
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onWheel: (w) => { w.accepted = true }
    }

    RowLayout {
        id: dockRow
        anchors.centerIn: parent
        spacing: 8

        // 1. 图标化三态排版切换（瀑布流 / 网格 / 等高行 — 零冗余文字，流畅滑动指示胶囊）
        Item {
            id: modeSeg
            property bool pillReady: false
            readonly property int activeModeIndex: AppShellController.activeViewMode === "grid" ? 1
                : (AppShellController.activeViewMode === "adaptive" ? 2 : 0)
            readonly property Item activeModeItem: modeRepeater.count > activeModeIndex ? modeRepeater.itemAt(activeModeIndex) : null

            Component.onCompleted: Qt.callLater(() => { modeSeg.pillReady = true })

            implicitWidth: modeRow.implicitWidth; implicitHeight: 28

            Rectangle {
                id: activeModePill
                visible: modeSeg.activeModeItem !== null && modeSeg.activeModeItem.width > 0
                x: modeSeg.activeModeItem ? (modeRow.x + modeSeg.activeModeItem.x) : 0
                y: 0
                width: modeSeg.activeModeItem ? modeSeg.activeModeItem.width : 30
                height: 28
                radius: 14
                color: Theme.accentSoft
                Behavior on x { enabled: modeSeg.pillReady; NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutQuart } }
                Behavior on width { enabled: modeSeg.pillReady; NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutQuart } }
                Behavior on color { ColorAnimation { duration: Theme.animNormal } }
            }

            RowLayout {
                id: modeRow
                anchors.centerIn: parent; spacing: 2

                Repeater {
                    id: modeRepeater
                    model: [
                        { id: "masonry",  icon: "masonry",   tip: qsTr("瀑布流") },
                        { id: "grid",     icon: "all",       tip: qsTr("等比网格") },
                        { id: "adaptive", icon: "justified", tip: qsTr("等高行") }
                    ]
                    delegate: Rectangle {
                        id: modeChip
                        required property var modelData
                        readonly property bool active: AppShellController.activeViewMode === String(modeChip.modelData.id)

                        implicitWidth: 30; implicitHeight: 28; radius: 14
                        color: modeChip.active ? "transparent" : (modeHover.pressed ? Theme.bgPressed : (modeHover.containsMouse ? Theme.bgHover : "transparent"))
                        scale: (modeHover.pressed && !modeChip.active) ? 0.92 : 1.0
                        Behavior on color { ColorAnimation { duration: Theme.animMicro } }
                        Behavior on scale { NumberAnimation { duration: Theme.animInstant; easing.type: Easing.OutCubic } }

                        MIcon {
                            anchors.centerIn: parent
                            name: String(modeChip.modelData.icon); size: 15
                            color: modeChip.active ? Theme.accentText : (modeHover.containsMouse ? Theme.textPrimary : Theme.textSecondary)
                        }
                        MouseArea { id: modeHover; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: AppShellController.activeViewMode = String(modeChip.modelData.id) }
                        MTooltip { visible: modeHover.containsMouse; text: String(modeChip.modelData.tip) }
                    }
                }
            }
        }

        Rectangle { implicitWidth: 1; implicitHeight: 16; color: Theme.borderSubtle }

        // 2. 极简缩放滑轨（2~12 列，与 +/- 键和 Ctrl+滚轮完全一致）
        RowLayout {
            spacing: 4

            MIconButton { iconName: "minus"; iconSize: 13; tooltipText: qsTr("缩小 (Ctrl+滚轮)"); buttonSize: 24; circular: true; enabled: AppShellController.galleryColumns < 12; onClicked: AppShellController.galleryColumns = AppShellController.galleryColumns + 1 }

            Item {
                id: colSlider
                implicitWidth: 68; implicitHeight: 24
                readonly property real minC: 2
                readonly property real maxC: 12
                readonly property real norm: Math.max(0, Math.min(1, (maxC - AppShellController.galleryColumns) / (maxC - minC)))

                Rectangle {
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                    height: 3; radius: 1.5; color: Theme.sliderTrack
                    Rectangle {
                        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                        width: parent.width * colSlider.norm; radius: 1.5; color: Theme.accent
                        Behavior on width { enabled: !colMouse.pressed; NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                    }
                }
                Rectangle {
                    id: colThumb
                    x: Math.round((colSlider.width - width) * colSlider.norm); anchors.verticalCenter: parent.verticalCenter
                    width: colMouse.pressed ? 14 : (colMouse.containsMouse ? 13 : 11)
                    height: width; radius: width * 0.5
                    color: Theme.sliderThumb
                    border.width: 2; border.color: Theme.accent
                    Behavior on width { NumberAnimation { duration: Theme.animInstant; easing.type: Easing.OutCubic } }
                    Behavior on x { enabled: !colMouse.pressed; NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                }
                MouseArea {
                    id: colMouse
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    function updateFromX(mx: real): void { AppShellController.galleryColumns = Math.round(colSlider.maxC - Math.max(0, Math.min(1, mx / colSlider.width)) * (colSlider.maxC - colSlider.minC)) }
                    onPressed: (m) => updateFromX(m.x)
                    onPositionChanged: (m) => { if (pressed) updateFromX(m.x) }
                }
                MTooltip { visible: colMouse.containsMouse || colMouse.pressed; text: qsTr("%n 列", "", AppShellController.galleryColumns) }
            }

            MIconButton { iconName: "plus"; iconSize: 13; tooltipText: qsTr("放大 (Ctrl+滚轮)"); buttonSize: 24; circular: true; enabled: AppShellController.galleryColumns > 2; onClicked: AppShellController.galleryColumns = AppShellController.galleryColumns - 1 }

            MText {
                text: String(AppShellController.galleryColumns)
                color: Theme.textMuted; fontSize: Theme.fontSizeXs; fontFamily: Theme.fontMono; tabularNums: true
                Layout.minimumWidth: 16; horizontalAlignment: Text.AlignHCenter
            }
        }

        Rectangle { implicitWidth: 1; implicitHeight: 16; color: Theme.borderSubtle }

        // 3. 排序 + 随机 + 信息密度
        RowLayout {
            spacing: 2

            Rectangle {
                id: sortBtn
                implicitWidth: 28; implicitHeight: 28; radius: 14
                readonly property bool customActive: LibraryController.sortField !== "random"
                    && (LibraryController.sortField !== "importedAt" || LibraryController.sortOrder !== "desc")
                color: (dockRoot.sortMenuOpen || sortBtn.customActive) ? Theme.accentSoft : (sortBtnHover.hovered ? Theme.bgHover : "transparent")
                Behavior on color { ColorAnimation { duration: Theme.animMicro } }

                MIcon {
                    anchors.centerIn: parent
                    name: LibraryController.sortOrder === "asc" ? "sort-asc" : "sort-desc"
                    size: 15
                    color: (dockRoot.sortMenuOpen || sortBtn.customActive) ? Theme.accentText : (sortBtnHover.hovered ? Theme.textPrimary : Theme.textSecondary)
                }

                HoverHandler {
                    id: sortBtnHover
                    cursorShape: Qt.PointingHandCursor
                    onHoveredChanged: hovered ? dockRoot.openSortMenu() : dockRoot.scheduleSortMenuClose()
                }

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: (m) => {
                        if (m.button === Qt.RightButton) LibraryController.toggleSortOrder()
                        else if (dockRoot.sortMenuOpen) dockRoot.closePopovers()
                        else dockRoot.openSortMenu()
                    }
                }

                MGlassPopover {
                    id: sortPopover
                    anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.top }
                    z: 20
                    open: dockRoot.sortMenuOpen
                    backdropSource: dockRoot.backdropSource
                    captureEpoch: dockRoot.sortGlassEpoch
                    popoverWidth: 158
                    contentMargins: 6
                    contentSpacing: 2
                    cornerRadius: Theme.radiusMd
                    hoverBridgeHeight: 16

                    HoverHandler {
                        id: sortPopoverHover
                        onHoveredChanged: hovered ? sortCloseTimer.stop() : dockRoot.scheduleSortMenuClose()
                    }

                    Repeater {
                        model: [
                            { id: "importedAt", label: qsTr("导入时间") }, { id: "resolution", label: qsTr("分辨率") },
                            { id: "size", label: qsTr("文件大小") }, { id: "rating", label: qsTr("星级评分") },
                            { id: "name", label: qsTr("文件名称") }, { id: "random", label: qsTr("随机漫游") }
                        ]
                        delegate: Rectangle {
                            id: sortOptRow
                            required property var modelData
                            readonly property string optId: String(sortOptRow.modelData.id)
                            readonly property bool isActive: LibraryController.sortField === sortOptRow.optId

                            Layout.fillWidth: true; implicitHeight: 28; radius: Theme.radiusXs
                            color: sortOptRow.isActive ? Theme.accentSoft : (optMouse.containsMouse ? Theme.bgHover : "transparent")
                            Behavior on color { ColorAnimation { duration: Theme.animMicro } }

                            RowLayout {
                                anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                                spacing: 6
                                Item { Layout.alignment: Qt.AlignVCenter; implicitWidth: 14; implicitHeight: 14; MIcon { anchors.centerIn: parent; visible: sortOptRow.isActive; name: "check"; size: 13; color: Theme.accentText } }
                                MText { Layout.fillWidth: true; Layout.alignment: Qt.AlignVCenter; text: String(sortOptRow.modelData.label); color: sortOptRow.isActive ? Theme.accentText : Theme.textPrimary; fontSize: Theme.fontSizeXs; fontWeight: sortOptRow.isActive ? Theme.weightEmphasis : Theme.weightRegular }
                                MIcon { Layout.alignment: Qt.AlignVCenter; visible: sortOptRow.isActive && sortOptRow.optId === "random"; name: "shuffle"; size: 12; color: Theme.accentText }
                                MText { Layout.alignment: Qt.AlignVCenter; visible: sortOptRow.isActive && sortOptRow.optId !== "random"; text: LibraryController.sortOrder === "asc" ? "↑" : "↓"; color: Theme.accentText; fontSize: Theme.fontSizeXs; fontWeight: Theme.weightEmphasis }
                            }
                            MouseArea {
                                id: optMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (sortOptRow.optId === "random") LibraryController.shuffleGallery()
                                    else if (sortOptRow.isActive) LibraryController.toggleSortOrder()
                                    else LibraryController.setSort(sortOptRow.optId, sortOptRow.optId === "name" ? "asc" : "desc")
                                    dockRoot.closePopovers()
                                }
                            }
                        }
                    }

                    Rectangle { Layout.fillWidth: true; Layout.topMargin: 2; Layout.bottomMargin: 2; implicitHeight: 1; color: Theme.borderSubtle }

                    RowLayout {
                        Layout.fillWidth: true; spacing: 4
                        Repeater {
                            model: [{ id: "desc", label: qsTr("↓ 降序") }, { id: "asc", label: qsTr("↑ 升序") }]
                            delegate: Rectangle {
                                id: orderBtn
                                required property var modelData
                                readonly property string ordId: String(orderBtn.modelData.id)
                                readonly property bool isActive: LibraryController.sortField !== "random" && LibraryController.sortOrder === orderBtn.ordId

                                Layout.fillWidth: true; implicitHeight: 26; radius: Theme.radiusXs
                                color: orderBtn.isActive ? Theme.accentSoft : (ordMouse.containsMouse ? Theme.bgHover : Theme.bgChip)
                                Behavior on color { ColorAnimation { duration: Theme.animMicro } }

                                MText { anchors.centerIn: parent; text: String(orderBtn.modelData.label); color: orderBtn.isActive ? Theme.accentText : Theme.textSecondary; fontSize: Theme.fontSizeXs; fontWeight: orderBtn.isActive ? Theme.weightEmphasis : Theme.weightRegular }
                                MouseArea {
                                    id: ordMouse
                                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        LibraryController.setSort(LibraryController.sortField === "random" ? "importedAt" : LibraryController.sortField, orderBtn.ordId)
                                        dockRoot.closePopovers()
                                    }
                                }
                            }
                        }
                    }
                }
            }

            MIconButton {
                iconName: "shuffle"; buttonSize: 28; iconSize: 15; circular: true
                active: LibraryController.sortField === "random"
                tooltipText: qsTr("随机排序")
                onClicked: LibraryController.shuffleGallery()
            }

            MIconButton {
                iconName: AppShellController.showCardMeta ? "eye" : "eye-off"
                buttonSize: 28; iconSize: 15; circular: true
                active: AppShellController.showCardMeta
                tooltipText: AppShellController.showCardMeta ? qsTr("隐藏底栏信息") : qsTr("显示底栏信息")
                onClicked: AppShellController.toggleShowCardMeta()
            }
        }

        // 4. 情境扩展区：仅单选 1 项素材时流畅展现快速评分 + 大图预览 + 复制
        RowLayout {
            visible: dockRoot.singleSelected
            spacing: 4

            Rectangle { Layout.rightMargin: 2; implicitWidth: 1; implicitHeight: 16; color: Theme.borderSubtle }

            MStarRatingRow {
                rating: dockRoot.currentRating
                interactive: !LibraryController.readOnly
                buttonSize: 24; iconSize: 15
                onStarClicked: (stars) => {
                    OrganizeController.setRating(dockRoot.selectedAssetIds, stars === dockRoot.currentRating ? 0 : stars)
                }
            }

            MIconButton {
                iconName: "maximize"; tooltipText: qsTr("大图预览 (Space)"); buttonSize: 28; iconSize: 15; circular: true
                onClicked: dockRoot.requestOpenLightbox()
            }
            MIconButton {
                iconName: "copy"; tooltipText: qsTr("复制图片 (Ctrl+C)"); buttonSize: 28; iconSize: 15; circular: true
                enabled: !TransferController.busyCopy
                onClicked: TransferController.copyBitmapToClipboard(dockRoot.selectedAssetIds[0])
            }
        }
    }
}
