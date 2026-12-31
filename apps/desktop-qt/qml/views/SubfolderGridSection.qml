// SubfolderGridSection.qml — 预览图画廊顶部的玻璃文件夹子目录分区（与下方瀑布流共享统一滚动）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

Item {
    id: sectionRoot

    property var subfolders: []
    property int assetCount: 0
    property bool collapsed: false
    property real viewportScrollY: 0
    property real viewportHeight: 900
    property real sectionBaseY: 0
    property bool scrolling: false
    property bool transitionFrozen: false
    property bool galleryActive: true
    property var folderAtlas: null

    signal openSubfolder(string folderId)
    signal subfolderContextMenuRequested(string folderId, string folderName, string folderColor, Item anchorItem, real localX, real localY)

    readonly property bool hasSubfolders: sectionRoot.subfolders && sectionRoot.subfolders.length > 0
    readonly property int subfolderCount: sectionRoot.subfolders ? sectionRoot.subfolders.length : 0
    readonly property bool gridExpanded: !sectionRoot.collapsed && sectionRoot.subfolderCount > 0

    property string lastScopeKey: ""

    Connections {
        target: LibraryController
        function onFilterChanged(): void {
            const nextKey = LibraryController.activeSection + "|" + LibraryController.activeFolderId
            if (nextKey !== sectionRoot.lastScopeKey) {
                sectionRoot.lastScopeKey = nextKey
                sectionRoot.collapsed = false
            }
        }
    }

    // 退避/侧栏过渡期间冻结计算宽度，避免子文件夹网格中途列数跳变、高度抖动与卡片反复重建
    property real layoutWidth: 0
    Binding {
        target: sectionRoot
        property: "layoutWidth"
        value: sectionRoot.width
        when: !sectionRoot.transitionFrozen
        restoreMode: Binding.RestoreNone
    }

    // 根据用户「文件夹图标大小」设置与画廊可用宽度计算列数与精确虚拟行高（与 GlassFolderCard.implicitHeight 保持一致）
    readonly property real targetCardWidth: AppShellController.folderIconSize
    readonly property real gapX: targetCardWidth <= 156 ? 12 : 16
    readonly property real gapY: targetCardWidth <= 156 ? 12 : 16
    readonly property real effectiveWidth: sectionRoot.layoutWidth > 100 ? sectionRoot.layoutWidth : sectionRoot.width
    readonly property real cardWidth: Math.min(Math.max(100, Math.floor(Math.max(100, effectiveWidth))), targetCardWidth)
    readonly property int folderCols: Math.max(1, Math.floor((Math.max(cardWidth, effectiveWidth) + gapX) / (cardWidth + gapX)))
    readonly property real cardScale: Math.max(0.25, cardWidth / 340.0)
    readonly property real cardHeight: Math.round(268 * cardScale)
    readonly property real rowStride: cardHeight + gapY
    readonly property int totalRows: sectionRoot.subfolderCount > 0 ? Math.ceil(sectionRoot.subfolderCount / folderCols) : 0
    readonly property real virtualGridHeight: totalRows > 0 ? (totalRows * cardHeight + (totalRows - 1) * gapY) : 0
    // 纯几何估算高度（不依赖 visible 或 ColumnLayout polish 输出），供外部视口剔除使用以杜绝布局↔可见性循环依赖
    readonly property real estimatedHeight: {
        if (!sectionRoot.hasSubfolders) return 0
        let h = 26
        if (sectionRoot.gridExpanded) {
            h += 8 + sectionRoot.virtualGridHeight
        }
        if (sectionRoot.assetCount > 0) {
            h += 8 + (sectionRoot.collapsed ? 2 : 6) + 20
        }
        return h
    }

    // 环形固定槽位池（超大子目录时仅回收滚出缓冲区的槽位，在屏卡片永不移位、零重建；普通目录滚动期间零 JS 重算）
    readonly property int maxVisibleRows: Math.max(2, Math.ceil(Math.max(240, sectionRoot.viewportHeight) / Math.max(1, rowStride)) + 2)
    readonly property int poolCapacity: Math.max(folderCols * 2, maxVisibleRows * folderCols)
    readonly property bool needsWindowing: !sectionRoot.collapsed && sectionRoot.subfolderCount > sectionRoot.poolCapacity
    readonly property int poolCount: sectionRoot.collapsed
        ? 0
        : (sectionRoot.needsWindowing ? sectionRoot.poolCapacity : sectionRoot.subfolderCount)

    readonly property real gridTopInViewport: sectionRoot.needsWindowing
        ? (sectionRoot.sectionBaseY + 34 - sectionRoot.viewportScrollY)
        : 0
    readonly property int windowStartRow: {
        if (!sectionRoot.needsWindowing || sectionRoot.totalRows <= 0 || sectionRoot.rowStride <= 0) return 0
        const maxStart = Math.max(0, sectionRoot.totalRows - sectionRoot.maxVisibleRows)
        const raw = Math.floor((-gridTopInViewport - rowStride) / rowStride)
        return Math.max(0, Math.min(maxStart, raw))
    }
    readonly property int windowStartIdx: windowStartRow * folderCols

    implicitHeight: sectionRoot.hasSubfolders ? contentCol.implicitHeight : 0
    height: implicitHeight

    ColumnLayout {
        id: contentCol
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 8

        // 分区标题行（子文件夹计数 + 展开/收起 + 子文件夹内容显示状态快捷切换）
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Rectangle {
                implicitWidth: titleRow.implicitWidth + 14
                implicitHeight: 26
                radius: Theme.radiusXs
                color: toggleMouse.containsMouse ? Theme.bgHover : "transparent"

                RowLayout {
                    id: titleRow
                    anchors.centerIn: parent
                    spacing: 5

                    MIcon {
                        Layout.alignment: Qt.AlignVCenter
                        name: "chevron-down"
                        size: 12
                        color: Theme.textSecondary
                        rotation: sectionRoot.collapsed ? -90 : 0
                        Behavior on rotation { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                    }

                    MText {
                        Layout.alignment: Qt.AlignVCenter
                        text: qsTr("子文件夹")
                        color: Theme.textEmphasis
                        fontSize: Theme.fontSizeSm
                        fontWeight: Theme.weightEmphasis
                    }

                    MText {
                        Layout.alignment: Qt.AlignVCenter
                        text: String(sectionRoot.subfolders ? sectionRoot.subfolders.length : 0)
                        color: Theme.textMuted
                        fontSize: Theme.fontSizeXs
                        fontFamily: Theme.fontMono
                    }
                }

                MouseArea {
                    id: toggleMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: sectionRoot.collapsed = !sectionRoot.collapsed
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                implicitHeight: 1
                color: Theme.borderSubtle
            }

            // 快捷状态胶囊：一键切换「显示子文件夹内容」与设置项完全同步
            Rectangle {
                implicitWidth: modePillRow.implicitWidth + 16
                implicitHeight: 24
                radius: 12
                color: AppShellController.showSubfolderContents
                    ? Theme.accentSoft
                    : (modePillMouse.containsMouse ? Theme.bgHover : Theme.bgChip)
                Behavior on color { ColorAnimation { duration: Theme.animMicro } }

                RowLayout {
                    id: modePillRow
                    anchors.centerIn: parent
                    spacing: 4

                    MText {
                        Layout.alignment: Qt.AlignVCenter
                        text: AppShellController.showSubfolderContents ? qsTr("含子目录") : qsTr("仅本层")
                        color: AppShellController.showSubfolderContents ? Theme.accentText : Theme.textSecondary
                        fontSize: Theme.fontSizeXs
                        fontWeight: AppShellController.showSubfolderContents ? Theme.weightEmphasis : Theme.weightRegular
                    }
                }

                MouseArea {
                    id: modePillMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: AppShellController.toggleShowSubfolderContents()
                }

                MTooltip {
                    visible: modePillMouse.containsMouse
                    text: AppShellController.showSubfolderContents
                        ? qsTr("当前包含子文件夹内容，点击仅看当前层")
                        : qsTr("当前仅看本层，点击包含子文件夹")
                }
            }
        }

        // 玻璃文件夹卡片固定槽位虚拟化网格（共享外部瀑布流滚动与单一共享矢量图集）
        // 严禁读取 effective visible 计算高度：父级因滚出视口隐藏时会导致 implicitHeight 跌为 0 并回退旧 height，引发 ColumnLayout polish 死循环
        Item {
            id: folderGrid
            visible: sectionRoot.gridExpanded
            Layout.fillWidth: true
            implicitHeight: sectionRoot.gridExpanded ? sectionRoot.virtualGridHeight : 0
            Layout.preferredHeight: sectionRoot.gridExpanded ? sectionRoot.virtualGridHeight : 0

            Repeater {
                model: sectionRoot.poolCount

                delegate: GlassFolderCard {
                    id: folderCard
                    required property int index

                    readonly property int actualIndex: {
                        if (!sectionRoot.needsWindowing) return folderCard.index
                        const cap = Math.max(1, sectionRoot.poolCount)
                        const start = sectionRoot.windowStartIdx
                        const base = start - (start % cap)
                        const cand = base + folderCard.index
                        return cand < start ? (cand + cap) : cand
                    }
                    readonly property var itemData: (actualIndex >= 0 && actualIndex < sectionRoot.subfolderCount)
                        ? sectionRoot.subfolders[actualIndex]
                        : null
                    readonly property int colIdx: actualIndex % sectionRoot.folderCols
                    readonly property int rowIdx: Math.floor(actualIndex / sectionRoot.folderCols)

                    visible: itemData !== null
                    x: colIdx * (sectionRoot.cardWidth + sectionRoot.gapX)
                    y: rowIdx * sectionRoot.rowStride
                    width: sectionRoot.cardWidth
                    folderAtlas: sectionRoot.folderAtlas
                    scrolling: sectionRoot.scrolling || sectionRoot.transitionFrozen
                    galleryActive: sectionRoot.galleryActive
                    folderId: (itemData && itemData.id) ? String(itemData.id) : ""
                    folderName: (itemData && itemData.name) ? String(itemData.name) : qsTr("文件夹")
                    folderColor: (itemData && itemData.color) ? String(itemData.color) : ""
                    assetCount: (itemData && itemData.assetCount !== undefined) ? Number(itemData.assetCount) : 0
                    totalCount: (itemData && itemData.totalCount !== undefined) ? Number(itemData.totalCount) : 0
                    childFolderCount: (itemData && itemData.childFolderCount !== undefined) ? Number(itemData.childFolderCount) : 0
                    samples: (itemData && itemData.samples) ? itemData.samples : []

                    onClicked: (fid) => sectionRoot.openSubfolder(fid)
                    onContextMenuRequested: (fid, fname, fcolor, anchorItem, lx, ly) => {
                        sectionRoot.subfolderContextMenuRequested(fid, fname, fcolor, anchorItem, lx, ly)
                    }
                }
            }
        }

        // 若下方还有素材卡片，补一条精致分区分隔线
        RowLayout {
            visible: sectionRoot.assetCount > 0
            Layout.fillWidth: true
            Layout.topMargin: sectionRoot.collapsed ? 2 : 6
            spacing: 8

            MText {
                text: AppShellController.showSubfolderContents
                    //: 子文件夹区下方素材分区的小标题（包含子文件夹里的素材），括号里是素材个数
                    ? qsTr("全部素材 (%n)", "", sectionRoot.assetCount)
                    //: 子文件夹区下方素材分区的小标题（只算当前这一层的素材），括号里是素材个数
                    : qsTr("当前层素材 (%n)", "", sectionRoot.assetCount)
                color: Theme.textSecondary
                fontSize: Theme.fontSizeXs
                fontWeight: Theme.weightEmphasis
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                implicitHeight: 1
                color: Theme.borderSubtle
            }
        }
    }
}
