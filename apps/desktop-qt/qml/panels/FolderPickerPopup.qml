// FolderPickerPopup.qml — 属性检查器多选文件夹树弹出框（顶部实时搜索 + 可折叠树 + 复选框多选）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import MiaoPic

Popup {
    id: popupRoot

    objectName: "inspectorFolderPickerPopup"

    signal selectionConfirmed(var selectedIds, var addedIds, var removedIds)

    property string searchQuery: ""
    property var initialMap: ({})
    property var selectedMap: ({})
    property int selectedCount: 0
    property var collapsedMap: ({})
    property real lastClosedMs: 0
    property Item hostInspector: null
    property Item anchorControl: null

    readonly property int indentStep: 16
    readonly property int baseLeftMargin: 6
    readonly property int arrowSlotWidth: 16
    readonly property int arrowIconSize: 12

    readonly property bool searching: popupRoot.searchQuery.trim().length > 0
    readonly property int totalFolderCount: (LibraryController.flatFolders && LibraryController.flatFolders.length)
        ? LibraryController.flatFolders.length
        : 0

    readonly property var visibleRows: {
        if (!popupRoot.visible) return []
        const flat = LibraryController.flatFolders || []
        if (flat.length === 0) return []

        const byId = {}
        const childrenByParent = {}
        for (let i = 0; i < flat.length; ++i) {
            const raw = flat[i]
            if (!raw || !raw.id) continue
            const fid = String(raw.id)
            const pid = raw.parentId ? String(raw.parentId) : ""
            const item = {
                id: fid,
                parentId: pid,
                name: String(raw.name || ""),
                color: raw.color ? String(raw.color) : "",
                totalCount: Number(raw.totalCount || 0)
            }
            byId[fid] = item
            if (!childrenByParent[pid]) childrenByParent[pid] = []
            childrenByParent[pid].push(item)
        }

        const q = popupRoot.searchQuery.trim().toLowerCase()
        const isSearching = q.length > 0
        const directMatch = {}
        const included = {}
        if (isSearching) {
            const ids = Object.keys(byId)
            for (let i = 0; i < ids.length; ++i) {
                const node = byId[ids[i]]
                if (node.name.toLowerCase().indexOf(q) >= 0) {
                    directMatch[node.id] = true
                    let cur = node
                    while (cur && !included[cur.id]) {
                        included[cur.id] = true
                        cur = cur.parentId.length > 0 ? byId[cur.parentId] : null
                    }
                }
            }
        }

        const collapsed = popupRoot.collapsedMap || ({})
        const out = []
        function walk(parentId, depth, ancestorMask) {
            const rawKids = childrenByParent[parentId] || []
            const kids = isSearching ? rawKids.filter((n) => Boolean(included[n.id])) : rawKids
            for (let i = 0; i < kids.length; ++i) {
                const n = kids[i]
                const subRaw = childrenByParent[n.id] || []
                const subKids = isSearching ? subRaw.filter((c) => Boolean(included[c.id])) : subRaw
                const hasKids = subKids.length > 0
                const isExpanded = hasKids && (isSearching || !collapsed[n.id])
                const isLast = (i === kids.length - 1)
                out.push({
                    id: n.id,
                    parentId: n.parentId,
                    name: n.name,
                    color: n.color,
                    depth: depth,
                    totalCount: n.totalCount,
                    hasChildren: hasKids,
                    expanded: isExpanded,
                    isLastSibling: isLast,
                    ancestorGuideMask: ancestorMask,
                    matched: !isSearching || Boolean(directMatch[n.id])
                })
                if (isExpanded) {
                    const nextMask = (!isLast && depth < 30) ? (ancestorMask | (1 << depth)) : ancestorMask
                    walk(n.id, depth + 1, nextMask)
                }
            }
        }
        walk("", 0, 0)
        return out
    }

    function syncGeometry(): void {
        const anchorItem = popupRoot.anchorControl
        const ov = anchorItem ? anchorItem.Overlay.overlay : null
        if (!ov) return
        popupRoot.parent = ov

        const popW = popupRoot.width
        const insp = popupRoot.hostInspector
        if (insp && insp.height > 0) {
            const inspPt = insp.mapToItem(ov, 0, 0)
            const popH = Math.max(200, Math.min(Math.round(insp.height), Math.max(200, Math.round(ov.height - 24))))
            let targetX = inspPt.x - popW - 8
            if (targetX < 12) {
                targetX = Math.max(12, Math.min(inspPt.x + insp.width - popW, ov.width - popW - 12))
            }
            const targetY = Math.max(12, Math.min(inspPt.y, ov.height - popH - 12))
            popupRoot.height = popH
            popupRoot.x = Math.round(targetX)
            popupRoot.y = Math.round(targetY)
            return
        }

        const pt = anchorItem.mapToItem(ov, 0, 0)
        const popH = Math.max(220, Math.min(420, Math.round(ov.height - 24)))
        let targetX = Math.max(12, Math.min(pt.x + anchorItem.width - popW, ov.width - popW - 12))
        let targetY = pt.y + anchorItem.height + 6
        if (targetY + popH > ov.height - 12) {
            const aboveY = pt.y - popH - 6
            targetY = aboveY >= 12 ? aboveY : Math.max(12, ov.height - popH - 12)
        }
        popupRoot.height = popH
        popupRoot.x = Math.round(targetX)
        popupRoot.y = Math.round(targetY)
    }

    function openNear(anchorItem: Item, inspectorItem: Item, currentFolderIds: var): void {
        if (!anchorItem) return
        popupRoot.anchorControl = anchorItem
        popupRoot.hostInspector = inspectorItem

        const initMap = {}
        const selMap = {}
        let count = 0
        if (currentFolderIds && currentFolderIds.length > 0) {
            for (let i = 0; i < currentFolderIds.length; ++i) {
                const fid = String(currentFolderIds[i] || "")
                if (fid.length > 0 && !selMap[fid]) {
                    initMap[fid] = true
                    selMap[fid] = true
                    count += 1
                }
            }
        }
        popupRoot.initialMap = initMap
        popupRoot.selectedMap = selMap
        popupRoot.selectedCount = count
        popupRoot.collapsedMap = ({})
        popupRoot.searchQuery = ""
        searchInput.text = ""

        popupRoot.syncGeometry()
        popupRoot.open()
        Qt.callLater(() => {
            if (popupRoot.visible) {
                treeListView.positionViewAtBeginning()
                searchInput.forceInputFocus()
            }
        })
    }

    function toggleFolder(fid: string): void {
        if (!fid || fid.length === 0) return
        const next = Object.assign({}, popupRoot.selectedMap)
        if (next[fid]) delete next[fid]
        else next[fid] = true
        popupRoot.selectedMap = next
        popupRoot.selectedCount = Object.keys(next).length
    }

    function toggleCollapsed(fid: string): void {
        if (!fid || fid.length === 0 || popupRoot.searching) return
        const next = Object.assign({}, popupRoot.collapsedMap)
        if (next[fid]) delete next[fid]
        else next[fid] = true
        popupRoot.collapsedMap = next
    }

    function commitSelection(): void {
        const selectedIds = []
        const addedIds = []
        const removedIds = []
        const flat = LibraryController.flatFolders || []
        const seen = {}
        for (let i = 0; i < flat.length; ++i) {
            const fid = String(flat[i].id || "")
            if (!fid) continue
            seen[fid] = true
            const isSel = Boolean(popupRoot.selectedMap[fid])
            const wasInit = Boolean(popupRoot.initialMap[fid])
            if (isSel) selectedIds.push(fid)
            if (isSel && !wasInit) addedIds.push(fid)
            if (!isSel && wasInit) removedIds.push(fid)
        }
        const initKeys = Object.keys(popupRoot.initialMap)
        for (let j = 0; j < initKeys.length; ++j) {
            const k = initKeys[j]
            if (!seen[k] && !popupRoot.selectedMap[k]) removedIds.push(k)
        }
        popupRoot.close()
        popupRoot.selectionConfirmed(selectedIds, addedIds, removedIds)
    }

    width: 284
    padding: 0
    modal: false
    focus: true
    popupType: Popup.Item
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    enter: Transition {
        NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Theme.animMicro; easing.type: Easing.OutCubic }
    }
    exit: Transition {
        NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 85; easing.type: Easing.OutQuad }
    }

    onClosed: {
        popupRoot.lastClosedMs = Date.now()
        searchInput.inputItem.focus = false
    }

    Connections {
        target: popupRoot.hostInspector
        enabled: popupRoot.visible && popupRoot.hostInspector !== null
        function onHeightChanged(): void { popupRoot.syncGeometry() }
        function onWidthChanged(): void { popupRoot.syncGeometry() }
    }

    Connections {
        target: popupRoot.parent
        enabled: popupRoot.visible && popupRoot.parent !== null
        function onWidthChanged(): void { popupRoot.syncGeometry() }
        function onHeightChanged(): void { popupRoot.syncGeometry() }
    }

    background: GlassSurface {
        enableBackdropBlur: false
        tintColor: Theme.bgPopover
        borderColor: Theme.borderHud
        cornerRadius: Theme.radiusInspector
        enableShadow: true
        enableHighlight: true
        shadowOffsetY: Theme.isDark ? 6.0 : 4.0
        shadowBlur: Theme.isDark ? 16.0 : 12.0
    }

    contentItem: ColumnLayout {
        spacing: 0

        // 顶部搜索框
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 44

            MTextField {
                id: searchInput
                objectName: "folderPickerSearchInput"
                anchors { fill: parent; leftMargin: 8; rightMargin: 8; topMargin: 8; bottomMargin: 6 }
                radius: Theme.radiusXs
                fieldHeight: 30
                bgColor: Theme.bgInput
                focusBgColor: Theme.bgInputFocus
                borderColor: Theme.borderSubtle
                focusBorderColor: Theme.borderStrong
                showFocusRing: false
                focusIconColor: Theme.textSecondary
                leadingIconName: "search"
                clearable: true
                placeholder: qsTr("搜索文件夹...")
                onEdited: (t) => popupRoot.searchQuery = t
                onEscapePressed: {
                    if (popupRoot.searchQuery.length > 0) {
                        popupRoot.searchQuery = ""
                        searchInput.text = ""
                    } else {
                        popupRoot.close()
                    }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 1
            color: Theme.borderDivider
        }

        // 文件夹树（每项前带复选方框）
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 80
            clip: true

            ListView {
                id: treeListView
                objectName: "folderPickerTreeListView"
                anchors { fill: parent; topMargin: 4; bottomMargin: 4; leftMargin: 4; rightMargin: 4 }
                clip: true
                spacing: 0
                boundsBehavior: Flickable.StopAtBounds
                visible: popupRoot.visibleRows.length > 0
                model: popupRoot.visibleRows
                ScrollBar.vertical: MScrollBar { id: treeVBar }

                delegate: Rectangle {
                    id: fRow
                    required property var modelData
                    readonly property string folderId: String(fRow.modelData.id || "")
                    readonly property string folderName: String(fRow.modelData.name || "")
                    readonly property string folderColor: String(fRow.modelData.color || "")
                    readonly property int depth: Number(fRow.modelData.depth || 0)
                    readonly property int totalCount: Number(fRow.modelData.totalCount || 0)
                    readonly property bool hasChildren: Boolean(fRow.modelData.hasChildren)
                    readonly property bool expanded: Boolean(fRow.modelData.expanded)
                    readonly property bool isLastSibling: Boolean(fRow.modelData.isLastSibling)
                    readonly property int ancestorGuideMask: Number(fRow.modelData.ancestorGuideMask || 0)
                    readonly property bool matched: Boolean(fRow.modelData.matched)
                    readonly property bool checked: Boolean(popupRoot.selectedMap[fRow.folderId])

                    readonly property int visDepth: Math.min(fRow.depth, 6)
                    readonly property int arrowLeftX: popupRoot.baseLeftMargin + fRow.visDepth * popupRoot.indentStep
                    readonly property int guideMidX: popupRoot.baseLeftMargin + (fRow.visDepth - 1) * popupRoot.indentStep + Math.floor(popupRoot.arrowSlotWidth / 2)

                    width: Math.max(0, treeListView.width - (treeVBar.visible ? 8 : 0))
                    height: 30
                    radius: Theme.radiusXs
                    color: fRow.checked
                        ? (rowHover.hovered ? Theme.accentRing : Theme.accentSoft)
                        : (rowHover.hovered ? Theme.bgHover : "transparent")
                    Behavior on color { ColorAnimation { duration: Theme.animMicro } }

                    HoverHandler { id: rowHover }

                    // 层级引导连线
                    Repeater {
                        model: Math.max(0, fRow.visDepth - 1)
                        delegate: Rectangle {
                            required property int index
                            visible: (fRow.ancestorGuideMask & (1 << index)) !== 0
                            x: popupRoot.baseLeftMargin + index * popupRoot.indentStep + Math.floor(popupRoot.arrowSlotWidth / 2)
                            y: 0
                            width: 1
                            height: fRow.height
                            color: Theme.borderSubtle
                        }
                    }
                    Rectangle {
                        visible: fRow.visDepth > 0
                        x: fRow.guideMidX
                        y: 0
                        width: 1
                        height: fRow.isLastSibling ? Math.floor(fRow.height / 2) : fRow.height
                        color: Theme.borderSubtle
                    }
                    Rectangle {
                        visible: fRow.visDepth > 0
                        x: fRow.guideMidX
                        y: Math.floor(fRow.height / 2)
                        width: fRow.hasChildren ? 8 : 14
                        height: 1
                        color: Theme.borderSubtle
                    }
                    Rectangle {
                        visible: fRow.expanded && fRow.hasChildren
                        x: fRow.arrowLeftX + Math.floor(popupRoot.arrowSlotWidth / 2)
                        y: fRow.height - 6
                        width: 1
                        height: 6
                        color: Theme.borderSubtle
                    }

                    // 整行点击切换复选框（避开左侧折叠箭头）
                    MouseArea {
                        anchors {
                            fill: parent
                            leftMargin: (fRow.hasChildren && !popupRoot.searching)
                                ? (fRow.arrowLeftX + popupRoot.arrowSlotWidth)
                                : 0
                        }
                        cursorShape: Qt.PointingHandCursor
                        onClicked: popupRoot.toggleFolder(fRow.folderId)
                    }

                    RowLayout {
                        anchors { fill: parent; leftMargin: fRow.arrowLeftX; rightMargin: 6 }
                        spacing: 5

                        // 展开/折叠箭头槽
                        Item {
                            Layout.alignment: Qt.AlignVCenter
                            implicitWidth: popupRoot.arrowSlotWidth
                            implicitHeight: 22

                            MIcon {
                                anchors.centerIn: parent
                                visible: fRow.hasChildren
                                name: fRow.expanded ? "chevron-down" : "chevron-right"
                                size: popupRoot.arrowIconSize
                                color: arrowMouse.containsMouse ? Theme.textPrimary : Theme.textSecondary
                            }

                            MouseArea {
                                id: arrowMouse
                                anchors.fill: parent
                                visible: fRow.hasChildren && !popupRoot.searching
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: popupRoot.toggleCollapsed(fRow.folderId)
                            }
                        }

                        // 复选方框
                        Rectangle {
                            Layout.alignment: Qt.AlignVCenter
                            implicitWidth: 15
                            implicitHeight: 15
                            radius: 3.5
                            color: fRow.checked ? Theme.accent : "transparent"
                            border.width: 1.5
                            border.color: fRow.checked
                                ? Theme.accent
                                : (rowHover.hovered ? Theme.borderStrong : Theme.textMuted)
                            Behavior on color { ColorAnimation { duration: Theme.animMicro } }
                            Behavior on border.color { ColorAnimation { duration: Theme.animMicro } }

                            MIcon {
                                anchors.centerIn: parent
                                visible: fRow.checked
                                name: "check"
                                size: 12
                                color: Theme.textOnAccent
                                forceMonochrome: true
                            }
                        }

                        // 文件夹图标
                        MIcon {
                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: 16
                            Layout.preferredHeight: 16
                            name: (fRow.hasChildren && fRow.expanded) ? "folder-open" : "folder"
                            size: 16
                            solidTint: fRow.folderColor
                            color: fRow.folderColor.length > 0
                                ? fRow.folderColor
                                : (fRow.checked ? Theme.accentText : Theme.textSecondary)
                        }

                        // 文件夹名称
                        MText {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.alignment: Qt.AlignVCenter
                            text: fRow.folderName
                            color: fRow.checked
                                ? Theme.textPrimary
                                : (fRow.matched ? Theme.textBody : Theme.textMuted)
                            fontSize: Theme.fontSizeSm
                            fontWeight: fRow.checked ? Theme.weightEmphasis : Theme.weightRegular
                            elideRight: true
                        }

                        // 素材数
                        MText {
                            Layout.alignment: Qt.AlignVCenter
                            text: String(fRow.totalCount)
                            color: Theme.textMuted
                            fontSize: Theme.fontSizeXs
                        }
                    }
                }
            }

            MText {
                anchors.centerIn: parent
                visible: popupRoot.visibleRows.length === 0
                text: popupRoot.searching ? qsTr("未找到匹配的文件夹") : qsTr("暂无文件夹")
                color: Theme.textMuted
                fontSize: Theme.fontSizeXs
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 1
            color: Theme.borderDivider
        }

        // 底部已选统计与确认按钮
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 42

            RowLayout {
                anchors { fill: parent; leftMargin: 10; rightMargin: 8 }
                spacing: 6

                MText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: popupRoot.selectedCount > 0 ? qsTr("已选 %n 项", "", popupRoot.selectedCount) : qsTr("选择文件夹")
                    color: popupRoot.selectedCount > 0 ? Theme.accentText : Theme.textMuted
                    fontSize: Theme.fontSizeXs
                    fontWeight: popupRoot.selectedCount > 0 ? Theme.weightEmphasis : Theme.weightRegular
                    elideRight: true
                }

                MButton {
                    text: qsTr("取消")
                    compact: true
                    variant: "ghost"
                    onClicked: popupRoot.close()
                }

                MButton {
                    objectName: "folderPickerConfirmBtn"
                    text: qsTr("确定")
                    compact: true
                    variant: "primary"
                    enabled: popupRoot.totalFolderCount > 0
                    onClicked: popupRoot.commitSelection()
                }
            }
        }
    }
}
