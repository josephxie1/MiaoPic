pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Dialogs
import QtQuick.Layouts
import MiaoPic

Item {
    id: ctxRoot

    signal requestOpenLightbox(int index)
    signal requestCompare(var assetIds)
    signal requestPinnedPreview(string assetId)
    signal requestEditTags(var assetIds)
    signal requestRename(var assetIds)
    signal requestConvertFormat(var assetIds, string targetFormat)
    signal requestBoardRefs(string assetId)
    signal requestCreateBoardForAssets(var assetIds)
    signal requestSystemTrashConfirm(var assetIds)
    signal requestRelocateOffline()
    signal requestClearSelection()

    property int targetIndex: -1
    property var targetAssetIds: []
    property var primaryMeta: ({})
    property var pluginActions: []
    property var recentBoardList: []
    property int currentRating: 0

    readonly property int selCount: targetAssetIds ? targetAssetIds.length : 0
    readonly property bool isSingle: selCount === 1
    readonly property bool isMulti: selCount >= 2
    readonly property string primaryId: (primaryMeta && primaryMeta.id)
        ? String(primaryMeta.id)
        : (selCount > 0 ? String(targetAssetIds[0]) : "")
    readonly property bool isOffline: Boolean(primaryMeta && primaryMeta.isOffline === true)
    readonly property bool isIndexedMode: LibraryController.libraryMode === "indexed"
    readonly property bool isLocalIndexedOnly: LibraryController.libraryKind === "indexed"
    readonly property bool isNasShared: LibraryController.libraryKind === "nas_shared"
    readonly property bool inFolderView: LibraryController.activeSection === "folder" && LibraryController.activeFolderId.length > 0
    readonly property bool inTrashView: LibraryController.activeSection === "trash"
    readonly property bool canWrite: !LibraryController.readOnly
    readonly property bool collapsePlugins: Boolean(pluginActions && pluginActions.length > 3)

    function openForSelection(anchorItem: Item, lx: real, ly: real, hitIdx: int, ids: var): void {
        if (!ids || ids.length === 0) return
        ctxRoot.targetIndex = hitIdx
        ctxRoot.targetAssetIds = ids
        ctxRoot.primaryMeta = hitIdx >= 0 ? LibraryController.assetAt(hitIdx) : LibraryController.assetById(ids[0])
        ctxRoot.currentRating = (ctxRoot.primaryMeta && ctxRoot.primaryMeta.rating !== undefined)
            ? Number(ctxRoot.primaryMeta.rating) : 0
        const exts = AssetContextController.extensionsForAssetIds(ids)
        ctxRoot.pluginActions = PluginController.contextMenuActionsFor(exts, ids.length)
        ctxRoot.recentBoardList = AssetContextController.recentBoards(5)
        mainMenu.popup(anchorItem, lx, ly)
    }

    function openExportPicker(ids: var): void {
        if (!ids || ids.length === 0) return
        exportPicker.pendingIds = ids
        exportPicker.open()
    }

    function copyAssetField(field: string, label: string): void {
        const out = []
        for (let i = 0; i < ctxRoot.targetAssetIds.length; ++i) {
            const m = LibraryController.assetById(ctxRoot.targetAssetIds[i])
            if (m && m[field]) out.push(String(m[field]))
        }
        if (out.length > 0) OrganizeController.copyTextToClipboard(out.join("\n"), label)
    }

    function triggerRemove(mode: string): void {
        OrganizeController.requestRemoveAssets(
            ctxRoot.targetAssetIds,
            mode,
            ctxRoot.inFolderView ? LibraryController.activeFolderId : ""
        )
    }

    component PluginDirectItem: MContextMenuItem {
        property int slotIndex: 0
        readonly property var act: (ctxRoot.pluginActions && ctxRoot.pluginActions.length > slotIndex)
            ? ctxRoot.pluginActions[slotIndex] : null
        visible: !ctxRoot.collapsePlugins && act !== null && !ctxRoot.inTrashView
        enabled: !PluginController.running && !ctxRoot.isOffline
        leadingIconName: slotIndex === 0 ? "zap" : ""
        text: act ? String(act.title) : ""
        onTriggered: if (act) PluginController.runAction(String(act.pluginId), String(act.id), ctxRoot.targetAssetIds)
    }

    component FormatMenuItem: MContextMenuItem {
        property string fmt: ""
        reserveLeadingIconSpace: false
        onTriggered: ctxRoot.requestConvertFormat(ctxRoot.targetAssetIds, fmt)
    }

    FolderDialog {
        id: exportPicker
        property var pendingIds: []
        title: qsTr("选择原图导出目录")
        onAccepted: AssetContextController.exportAssetsToDir(exportPicker.pendingIds, selectedFolder.toString())
    }

    FileDialog {
        id: editorPicker
        property string pendingAssetId: ""
        title: qsTr("选择外部应用")
        nameFilters: [
            //: 文件选择框的类型筛选项。括号和里面的 *.exe 是给程序解析的通配符，翻译时必须原样保留（半角括号）
            qsTr("应用程序 (*.exe)"),
            //: 文件选择框的类型筛选项。括号和里面的 * 是给程序解析的通配符，翻译时必须原样保留（半角括号）
            qsTr("所有文件 (*)")
        ]
        onAccepted: {
            const p = AssetContextController.normalizePathOrUrl(selectedFile.toString())
            if (p.length > 0) {
                AssetContextController.addExternalEditor("", p)
                if (editorPicker.pendingAssetId.length > 0) AssetContextController.openWithEditor(editorPicker.pendingAssetId, p)
            }
        }
    }

    MContextMenu {
        id: mainMenu
        objectName: "assetContextMainMenu"
        implicitWidth: 264

        // 离线态置顶第一项：一键重定位根目录
        MContextMenuItem {
            visible: ctxRoot.isOffline; accent: true; enabled: ctxRoot.canWrite
            leadingIconName: "folder-open"
            text: qsTr("重新定位根目录...")
            onTriggered: ctxRoot.requestRelocateOffline()
        }
        MContextSeparator { visible: ctxRoot.isOffline }

        // ═══ 一、打开与外部流转区 ═══
        MContextMenuItem {
            leadingIconName: "eye"
            text: qsTr("大图预览"); shortcutHint: "Space"; enabled: !ctxRoot.isOffline
            onTriggered: ctxRoot.requestOpenLightbox(ctxRoot.targetIndex >= 0 ? ctxRoot.targetIndex : 0)
        }
        MContextMenuItem {
            visible: ctxRoot.isMulti; enabled: !ctxRoot.isOffline
            text: qsTr("对比图片 (%n 张)", "", Math.min(4, ctxRoot.selCount))
            onTriggered: ctxRoot.requestCompare(ctxRoot.targetAssetIds)
        }
        MContextMenuItem {
            visible: ctxRoot.isSingle; enabled: !ctxRoot.isOffline
            text: qsTr("置顶悬浮预览")
            onTriggered: ctxRoot.requestPinnedPreview(ctxRoot.primaryId)
        }
        AssetOpenWithSubMenu {
            primaryId: ctxRoot.primaryId
            enabled: ctxRoot.isSingle && !ctxRoot.isOffline
            onRequestPickEditor: (aid) => { editorPicker.pendingAssetId = aid; editorPicker.open() }
        }
        MContextMenuItem {
            visible: ctxRoot.isSingle; enabled: !ctxRoot.isOffline
            leadingIconName: "folder-open"
            text: qsTr("在文件夹中显示")
            onTriggered: TransferController.revealInExplorer(ctxRoot.primaryId)
        }

        MContextSeparator {}

        // ═══ 二、剪贴板与白板流转区 ═══
        MContextMenuItem {
            leadingIconName: "copy"
            text: qsTr("复制图片"); shortcutHint: "Ctrl+C"; enabled: !ctxRoot.isOffline
            onTriggered: TransferController.copyBitmapToClipboard(ctxRoot.primaryId)
        }
        MContextMenu {
            id: copyOtherMenu
            title: qsTr("复制其他"); autoFitWidth: true; implicitWidth: 196

            MContextMenuItem { leadingIconName: "copy"; text: qsTr("文件路径"); onTriggered: ctxRoot.copyAssetField("absPath", qsTr("文件路径")) }
            MContextMenuItem { text: qsTr("文件名"); onTriggered: ctxRoot.copyAssetField("fileName", qsTr("文件名")) }
            MContextMenuItem {
                visible: ctxRoot.isSingle
                enabled: Boolean(ctxRoot.primaryMeta && ctxRoot.primaryMeta.sourceUrl && String(ctxRoot.primaryMeta.sourceUrl).length > 0)
                text: qsTr("来源链接")
                onTriggered: OrganizeController.copyTextToClipboard(String(ctxRoot.primaryMeta.sourceUrl), qsTr("来源链接"))
            }
            MContextMenuItem {
                visible: ctxRoot.isSingle; text: qsTr("主色调 Hex")
                onTriggered: AssetContextController.copyPrimaryColorHex(ctxRoot.primaryId)
            }
        }
        MContextMenu {
            id: sendBoardMenu
            title: qsTr("发送到白板")
            leadingIconName: "board"
            menuVisible: !ctxRoot.inTrashView
            enabled: ctxRoot.canWrite && !ctxRoot.inTrashView
            autoFitWidth: true; implicitWidth: 210

            Instantiator {
                model: sendBoardMenu.visible ? ctxRoot.recentBoardList : []
                delegate: MContextMenuItem {
                    id: brdItem
                    required property int index
                    required property var modelData
                    leadingIconName: brdItem.index === 0 ? "board" : ""
                    text: String(brdItem.modelData.name)
                    onTriggered: AssetContextController.sendAssetsToBoard(String(brdItem.modelData.id), ctxRoot.targetAssetIds)
                }
                onObjectAdded: (index, object) => sendBoardMenu.insertItem(index, object)
                onObjectRemoved: (index, object) => sendBoardMenu.removeItem(object)
            }
            MContextSeparator { visible: ctxRoot.recentBoardList.length > 0 }
            MContextMenuItem {
                leadingIconName: "plus"
                text: qsTr("新建白板并发送...")
                onTriggered: ctxRoot.requestCreateBoardForAssets(ctxRoot.targetAssetIds)
            }
        }

        MContextSeparator { visible: !ctxRoot.inTrashView }

        // ═══ 三、组织与标注区 ═══
        AssetFolderSubMenu {
            menuVisible: !ctxRoot.inTrashView
            enabled: ctxRoot.canWrite
            targetAssetIds: ctxRoot.targetAssetIds
            inFolderView: ctxRoot.inFolderView
        }
        MContextMenuItem {
            visible: !ctxRoot.inTrashView; enabled: ctxRoot.canWrite
            leadingIconName: "tag"; text: qsTr("编辑标签")
            onTriggered: ctxRoot.requestEditTags(ctxRoot.targetAssetIds)
        }
        Item {
            visible: !ctxRoot.inTrashView
            width: mainMenu.implicitWidth - 10
            height: visible ? 32 : 0

            RowLayout {
                anchors { fill: parent; leftMargin: 11; rightMargin: 11 }
                spacing: 0

                Item {
                    Layout.preferredWidth: 21
                    Layout.preferredHeight: 14

                    MIcon {
                        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                        name: "star"
                        size: 14
                        color: ctxRoot.canWrite ? Theme.textSecondary : Theme.textMuted
                    }
                }

                MText { text: qsTr("评分"); color: ctxRoot.canWrite ? Theme.textBody : Theme.textMuted; fontSize: Theme.fontSizeSm }
                Item { Layout.fillWidth: true }
                MStarRatingRow {
                    rating: ctxRoot.currentRating
                    interactive: ctxRoot.canWrite
                    useGlyphText: false
                    iconSize: 14
                    buttonSize: 24
                    showTooltip: false
                    onStarClicked: (stars) => {
                        const next = (ctxRoot.isSingle && stars === ctxRoot.currentRating) ? 0 : stars
                        ctxRoot.currentRating = next
                        OrganizeController.setRating(ctxRoot.targetAssetIds, next)
                        mainMenu.close()
                    }
                }
            }
        }
        MContextMenuItem {
            visible: !ctxRoot.inTrashView; enabled: ctxRoot.canWrite && !ctxRoot.isOffline
            leadingIconName: "edit"
            text: ctxRoot.isMulti ? qsTr("批量重命名…") : qsTr("重命名…"); shortcutHint: "F2"
            onTriggered: ctxRoot.requestRename(ctxRoot.targetAssetIds)
        }

        MContextSeparator { visible: !ctxRoot.inTrashView }

        // ═══ 四、以图搜图与维护区 ═══
        MContextMenuItem {
            visible: ctxRoot.isSingle && !ctxRoot.inTrashView; enabled: !ctxRoot.isOffline
            leadingIconName: "image-search"
            text: qsTr("查找相似图")
            onTriggered: AssetContextController.findSimilarImages(ctxRoot.primaryId)
        }
        MContextMenuItem {
            visible: ctxRoot.isSingle && !ctxRoot.inTrashView; enabled: !ctxRoot.isOffline
            leadingIconName: "pinterest"
            text: qsTr("Pinterest 搜索相似图")
            onTriggered: AssetContextController.searchOnPinterest(ctxRoot.primaryId)
        }
        MContextMenuItem {
            visible: ctxRoot.isSingle && !ctxRoot.inTrashView
            text: qsTr("搜索相近色调")
            onTriggered: AssetContextController.searchSimilarColor(ctxRoot.primaryId)
        }
        MContextMenu {
            id: moreOpsMenu
            title: qsTr("更多操作"); leadingIconName: "more-horizontal"; menuVisible: !ctxRoot.inTrashView; autoFitWidth: true; implicitWidth: 206

            MContextMenuItem {
                enabled: ctxRoot.canWrite && !ctxRoot.isOffline; leadingIconName: "refresh"; text: qsTr("刷新缩略图与信息")
                onTriggered: AssetContextController.refreshThumbnails(ctxRoot.targetAssetIds)
            }
            MContextMenuItem {
                enabled: ctxRoot.canWrite && !ctxRoot.isOffline && !AiMcpController.aiMetaRescanning
                leadingIconName: "smart"; text: qsTr("解析 EXIF / AI 参数")
                onTriggered: AiMcpController.rescanAiMetadata(ctxRoot.targetAssetIds)
            }
            MContextMenuItem {
                visible: ctxRoot.isSingle; leadingIconName: "board"; text: qsTr("查看引用的白板")
                onTriggered: ctxRoot.requestBoardRefs(ctxRoot.primaryId)
            }
        }

        // ═══ 五、插件动态挂载区（1~3 项直出，>3 项自动折叠） ═══
        MContextSeparator { visible: ctxRoot.pluginActions.length > 0 && !ctxRoot.inTrashView }
        PluginDirectItem { slotIndex: 0 }
        PluginDirectItem { slotIndex: 1 }
        PluginDirectItem { slotIndex: 2 }
        MContextMenu {
            id: pluginSubMenu
            title: qsTr("插件动作 (%1)").arg(String(ctxRoot.pluginActions.length))
            leadingIconName: "zap"
            menuVisible: ctxRoot.collapsePlugins && !ctxRoot.inTrashView
            enabled: !PluginController.running && !ctxRoot.isOffline
            autoFitWidth: true
            implicitWidth: 216
            Instantiator {
                model: ctxRoot.collapsePlugins ? ctxRoot.pluginActions : []
                delegate: MContextMenuItem {
                    id: plItem
                    required property int index
                    required property var modelData
                    leadingIconName: plItem.index === 0 ? "zap" : ""
                    text: String(plItem.modelData.title)
                    onTriggered: PluginController.runAction(String(plItem.modelData.pluginId), String(plItem.modelData.id), ctxRoot.targetAssetIds)
                }
                onObjectAdded: (index, object) => pluginSubMenu.insertItem(index, object)
                onObjectRemoved: (index, object) => pluginSubMenu.removeItem(object)
            }
        }

        MContextSeparator {}

        // ═══ 六、格式转换、导出与安全删除区（强制视觉置底） ═══
        MContextMenu {
            id: convertFormatMenu
            title: qsTr("转换格式"); leadingIconName: "swap"; reserveLeadingIconSpace: false; menuVisible: !ctxRoot.inTrashView; enabled: !ctxRoot.isOffline
            autoFitWidth: true; implicitWidth: 204

            FormatMenuItem { text: "WebP"; /*: 「转换格式」子菜单里 WebP 一项右侧的特点说明：压缩率高 */ shortcutHint: qsTr("高压缩"); fmt: "webp" }
            FormatMenuItem { text: "JPEG (.jpg)"; /*: 「转换格式」子菜单里 JPEG 一项右侧的特点说明：通用、兼容性好 */ shortcutHint: qsTr("通用"); fmt: "jpg" }
            FormatMenuItem { text: "PNG"; /*: 「转换格式」子菜单里 PNG 一项右侧的特点说明：无损压缩 */ shortcutHint: qsTr("无损"); fmt: "png" }
            FormatMenuItem { text: "BMP"; /*: 「转换格式」子菜单里 BMP 一项右侧的特点说明：未压缩的位图 */ shortcutHint: qsTr("位图"); fmt: "bmp" }
            FormatMenuItem { text: "TIFF"; /*: 「转换格式」子菜单里 TIFF 一项右侧的特点说明：适合存档保存 */ shortcutHint: qsTr("归档"); fmt: "tiff" }
            FormatMenuItem { text: "GIF"; /*: 「转换格式」子菜单里 GIF 一项右侧的特点说明：最多 256 种颜色 */ shortcutHint: qsTr("256色"); fmt: "gif" }
            MContextSeparator {}
            FormatMenuItem { text: "AVIF"; /*: 「转换格式」子菜单里 AVIF、ICO 右侧的说明：属于常用格式之外的扩展格式 */ shortcutHint: qsTr("扩展"); fmt: "avif" }
            FormatMenuItem { text: qsTr("ICO 图标"); shortcutHint: qsTr("扩展"); fmt: "ico" }
        }
        MContextMenuItem {
            leadingIconName: "export"
            text: qsTr("导出图片…"); shortcutHint: "Ctrl+E"; enabled: !ctxRoot.isOffline
            onTriggered: ctxRoot.openExportPicker(ctxRoot.targetAssetIds)
        }
        MContextSeparator {}
        MContextMenuItem {
            visible: ctxRoot.inTrashView; enabled: ctxRoot.canWrite; leadingIconName: "undo"; text: qsTr("恢复到素材库")
            onTriggered: { OrganizeController.removeAssets(ctxRoot.targetAssetIds, "restore"); ctxRoot.requestClearSelection() }
        }
        MContextMenuItem {
            visible: !ctxRoot.inTrashView; enabled: ctxRoot.canWrite
            leadingIconName: "trash"
            text: qsTr("移入回收站"); shortcutHint: "Del"
            onTriggered: { ctxRoot.triggerRemove("trash"); if (!ctxRoot.isIndexedMode) ctxRoot.requestClearSelection() }
        }
        MContextMenuItem {
            visible: !ctxRoot.inTrashView && ctxRoot.isLocalIndexedOnly; enabled: ctxRoot.canWrite
            text: qsTr("仅从图库移除索引")
            onTriggered: { ctxRoot.triggerRemove("index_only"); ctxRoot.requestClearSelection() }
        }
        MContextMenuItem {
            danger: true; enabled: ctxRoot.canWrite && !ctxRoot.isOffline
            leadingIconName: ctxRoot.inTrashView ? "trash" : ""
            text: ctxRoot.isNasShared ? qsTr("移入系统回收站 / NAS 隔离区") : qsTr("移入系统回收站"); shortcutHint: "Shift+Del"
            onTriggered: {
                if (ctxRoot.isIndexedMode) ctxRoot.triggerRemove("system_trash")
                else ctxRoot.requestSystemTrashConfirm(ctxRoot.targetAssetIds)
            }
        }
    }
}
