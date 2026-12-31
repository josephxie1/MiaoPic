// AppModalsHost.qml — 全局模态弹窗与浮层统一按需懒加载宿主（从 Main.qml 拆离，保持冷启动零冗余实例化）
pragma ComponentBehavior: Bound

import QtQuick
import MiaoPic

Item {
    id: host

    property Item backdropSource: null
    property var selectedAssetIds: []
    property bool lightboxOpen: false

    property bool libraryManagerModalOpen: false
    property bool preferencesModalOpen: false
    property string preferencesModalTab: "appearance"
    property bool pluginModalOpen: false
    property bool syncModalOpen: false
    property bool importModalOpen: false
    property bool duplicateStudioOpen: false
    property bool insightsModalOpen: false
    property bool batchExportModalOpen: false
    property var batchExportAssetIds: []
    property bool trashConfirmOpen: false
    property var trashConfirmAssetIds: []
    property bool folderDeleteChoiceOpen: false
    property var folderDeleteChoicePlan: ({})
    property bool folderDeleteConfirmOpen: false
    property var folderDeletePlan: ({})
    property bool folderDissolveConfirmOpen: false
    property var folderDissolvePlan: ({})

    readonly property bool commandPaletteOpen: commandPalette.open
    readonly property bool compareOpen: ctxOverlays.compareOpen
    readonly property bool anyModalOpen: host.preferencesModalOpen || host.pluginModalOpen
        || host.syncModalOpen || host.libraryManagerModalOpen || host.importModalOpen
        || host.duplicateStudioOpen || host.insightsModalOpen || host.batchExportModalOpen
        || host.trashConfirmOpen || host.folderDeleteChoiceOpen || host.folderDeleteConfirmOpen || host.folderDissolveConfirmOpen
        || folderActionModal.open || folderColorPickerModal.open || indexedFolderActionModal.open
        || LibraryController.lockConflictOpen || commandPalette.open
        || pluginActionDialog.open || AiMcpController.confirmOpen || AiMcpController.stackDrawerOpen
        || AiMcpController.diffPreviewOpen || AiMcpController.suggestedTagsModalOpen || AiMcpController.cullingModalOpen
        || AiMcpController.referencePackModalOpen || AiMcpController.watchInboxModalOpen
        || ctxOverlays.anyModalOpen

    signal clearGallerySelection()
    signal closeLightboxRequested()
    signal resetAllFiltersRequested()

    // 两阶段延迟卸载弹窗 Loader：打开时立即同步挂载，关闭时保持挂载至退场动效结束后再安全卸载
    component ModalLoader: Loader {
        id: mLoader
        anchors.fill: parent
        z: 10
        property bool shown: false
        property bool _mounted: false
        onShownChanged: {
            if (shown) {
                unmountTimer.stop()
                _mounted = true
            } else if (_mounted) {
                unmountTimer.restart()
            }
        }
        Timer {
            id: unmountTimer
            interval: Theme.animModal + 40
            repeat: false
            onTriggered: if (!mLoader.shown) mLoader._mounted = false
        }
        active: mLoader._mounted
    }

    function openBatchExport(ids: var): void {
        if (!ids || ids.length === 0) {
            AppShellController.showToast(qsTr("请先选择要导出的素材"), "info")
            return
        }
        host.batchExportAssetIds = ids
        host.batchExportModalOpen = true
    }

    function openTrashConfirm(ids: var): void {
        host.trashConfirmAssetIds = ids
        host.trashConfirmOpen = true
    }

    function openPreferences(tabId: string): void {
        host.preferencesModalTab = tabId && tabId.length > 0 ? tabId : "appearance"
        host.preferencesModalOpen = true
    }

    function openCommandPalette(): void { commandPalette.openPalette() }
    function openFolderAction(mode: string, id: string, initialText: string, queryText: string): void {
        folderActionModal.openAction(mode, id, initialText, queryText)
    }
    function openCreateBoardWithAssets(ids: var): void { folderActionModal.openCreateBoardWithAssets(ids) }
    function openFolderColorPicker(folderId: string, folderName: string, currentColor: string): void {
        folderColorPickerModal.openForFolder(folderId, folderName, currentColor)
    }
    function openRename(ids: var): void { ctxOverlays.openRename(ids) }
    function openConvertFormat(ids: var, fmt: string): void { ctxOverlays.openConvertFormat(ids, fmt) }
    function openCompare(ids: var): void { ctxOverlays.openCompare(ids) }
    function openPinnedPreview(assetId: string): void { ctxOverlays.openPinnedPreview(assetId) }
    function openBoardRefs(assetId: string): void { ctxOverlays.openBoardRefs(assetId) }
    function openSystemTrashConfirm(ids: var): void { ctxOverlays.openSystemTrashConfirm(ids) }
    function openRelocateOffline(): void { ctxOverlays.openRelocateOffline() }
    function closeAllPopups(): void { ctxOverlays.closeAllPopups() }

    function dismissTopModal(): bool {
        // 按视觉 Z 轴从顶到底依次关闭（确认窗/插件窗 → 命令面板 → 锁冲突/上下文窗 → 常规功能窗）
        if (pluginActionDialog.open) { pluginActionDialog.open = false; return true }
        if (AiMcpController.confirmOpen) { AiMcpController.resolveConfirm(false); return true }
        if (commandPalette.open) { commandPalette.closePalette(); return true }
        if (LibraryController.lockConflictOpen) { LibraryController.dismissLockConflict(); return true }
        if (ctxOverlays.dismissTop()) return true
        if (AiMcpController.diffPreviewOpen) { AiMcpController.setDiffPreviewOpen(false); return true }
        if (AiMcpController.suggestedTagsModalOpen) { AiMcpController.setSuggestedTagsModalOpen(false); return true }
        if (AiMcpController.cullingModalOpen) { AiMcpController.setCullingModalOpen(false); return true }
        if (AiMcpController.referencePackModalOpen) { AiMcpController.setReferencePackModalOpen(false); return true }
        if (AiMcpController.watchInboxModalOpen) { AiMcpController.setWatchInboxModalOpen(false); return true }
        if (AiMcpController.stackDrawerOpen) { AiMcpController.closeStackDrawer(); return true }
        if (host.duplicateStudioOpen) { host.duplicateStudioOpen = false; return true }
        if (host.insightsModalOpen) { host.insightsModalOpen = false; return true }
        if (host.batchExportModalOpen) { host.batchExportModalOpen = false; return true }
        if (host.trashConfirmOpen) { host.trashConfirmOpen = false; return true }
        if (host.folderDeleteChoiceOpen) { host.folderDeleteChoiceOpen = false; return true }
        if (host.folderDeleteConfirmOpen) { host.folderDeleteConfirmOpen = false; return true }
        if (host.folderDissolveConfirmOpen) { host.folderDissolveConfirmOpen = false; return true }
        if (indexedFolderActionModal.open) { indexedFolderActionModal.cancelAndClose(); return true }
        if (folderColorPickerModal.open) { folderColorPickerModal.open = false; return true }
        if (folderActionModal.open) { folderActionModal.open = false; return true }
        if (host.libraryManagerModalOpen) { host.libraryManagerModalOpen = false; return true }
        if (host.importModalOpen) { host.importModalOpen = false; return true }
        if (host.pluginModalOpen) { host.pluginModalOpen = false; return true }
        if (host.syncModalOpen) { host.syncModalOpen = false; return true }
        if (host.preferencesModalOpen) { host.preferencesModalOpen = false; return true }
        return false
    }

    Connections {
        target: OrganizeController
        function onFolderDissolveConfirmRequested(plan: var): void { host.folderDissolvePlan = plan || ({}); host.folderDissolveConfirmOpen = true }
        function onFolderDeleteChoiceRequested(plan: var): void { host.folderDeleteChoicePlan = plan || ({}); host.folderDeleteChoiceOpen = true }
        function onFolderDeleteAssetsConfirmRequested(plan: var): void { host.folderDeletePlan = plan || ({}); host.folderDeleteConfirmOpen = true }
        function onIndexedMultiFolderConfirmRequested(plan: var): void { indexedFolderActionModal.openWithPlan(plan) }
        function onIndexedRealDeleteConfirmRequested(plan: var): void { indexedFolderActionModal.openWithPlan(plan) }
        function onSystemTrashProceedRequested(ids: var): void { ctxOverlays.openSystemTrashConfirm(ids) }
    }
    Connections {
        target: ImportController
        function onIndexedDuplicateImportConfirmRequested(plan: var): void { indexedFolderActionModal.openWithPlan(plan) }
    }
    Connections {
        target: PluginController
        function onActionInputRequested(pluginId: string, actionId: string, actionMeta: var, assetIds: var, placement: string, pluginSettings: var): void {
            pluginActionDialog.openForRequest(pluginId, actionId, actionMeta, assetIds, placement, pluginSettings)
        }
    }

    ModalLoader { z: 20; shown: LibraryController.lockConflictOpen; sourceComponent: Component { LibraryLockModal {} } }
    ModalLoader {
        id: libraryManagerLoader
        shown: host.libraryManagerModalOpen
        sourceComponent: Component {
            LibraryManagerModal {
                objectName: "libraryManagerModal"
                open: libraryManagerLoader.shown
                onOpenImportModal: host.importModalOpen = true
                onOpenSyncModal: host.syncModalOpen = true
                onClosed: host.libraryManagerModalOpen = false
            }
        }
    }
    ModalLoader { id: importModalLoader; shown: host.importModalOpen; sourceComponent: Component { ImportModal { open: importModalLoader.shown; onClosed: host.importModalOpen = false } } }
    ModalLoader {
        id: trashConfirmLoader
        shown: host.trashConfirmOpen
        sourceComponent: Component {
            TrashConfirmModal { open: trashConfirmLoader.shown; pendingAssetIds: host.trashConfirmAssetIds; onConfirmed: host.clearGallerySelection(); onClosed: host.trashConfirmOpen = false }
        }
    }
    ModalLoader {
        id: indexedFolderActionModal
        z: 12
        property bool open: false
        shown: open
        onOpenChanged: if (!open && item && item.open) item.cancelAndClose()
        function openWithPlan(plan: var): void { open = true; if (item) item.openWithPlan(plan); if (!item || !item.open) open = false }
        function cancelAndClose(): void { if (item) item.cancelAndClose(); open = false }
        sourceComponent: Component {
            IndexedFolderActionModal {
                onSelectionCleared: host.clearGallerySelection()
                onProceedSystemTrash: (ids) => ctxOverlays.openSystemTrashConfirm(ids)
                onClosed: indexedFolderActionModal.open = false
                onOpenChanged: if (!open) indexedFolderActionModal.open = false
            }
        }
    }
    ModalLoader {
        id: folderDeleteChoiceLoader
        z: 12
        shown: host.folderDeleteChoiceOpen
        sourceComponent: Component {
            MConfirmModal {
                objectName: "folderDeleteChoiceModal"
                readonly property string fid: host.folderDeleteChoicePlan.folderId ? String(host.folderDeleteChoicePlan.folderId) : ""
                readonly property string fname: host.folderDeleteChoicePlan.folderName ? String(host.folderDeleteChoicePlan.folderName) : ""
                readonly property int subCount: Number(host.folderDeleteChoicePlan.subfolderCount || 0)
                readonly property int exclCount: Number(host.folderDeleteChoicePlan.exclusiveCount || 0)
                readonly property int sharedCount: Number(host.folderDeleteChoicePlan.sharedCount || 0)
                readonly property int relocateCount: Number(host.folderDeleteChoicePlan.sharedRelocateCount || 0)
                readonly property string relocateTarget: host.folderDeleteChoicePlan.defaultRelocateTarget ? String(host.folderDeleteChoicePlan.defaultRelocateTarget) : ""
                readonly property bool isNas: LibraryController.libraryKind === "nas_shared" || SyncController.isNasShared

                dialogWidth: 480
                open: folderDeleteChoiceLoader.shown
                title: qsTr("删除文件夹")
                summaryText: qsTr("请选择删除该文件夹时如何处理其中的素材：")
                warningTitle: subCount > 0
                    ? qsTr("删除「%1」（含 %n 个子文件夹）", "", subCount).arg(String(fname))
                    : qsTr("删除「%1」").arg(String(fname))
                bullets: {
                    const list = [
                        {
                            text: subCount > 0
                                ? qsTr("• 保留素材：仅删除文件夹及子文件夹层级，内部素材将保留在「全部素材」中，不删除原文件。")
                                : qsTr("• 保留素材：仅删除文件夹层级，内部素材将保留在「全部素材」中，不删除原文件。")
                        }
                    ]
                    if (exclCount > 0) {
                        list.push({
                            text: isNas
                                ? (sharedCount > 0
                                    ? qsTr("• 删除素材：仅在此文件夹的 %n 项素材原文件将移入 NAS 回收隔离区；同时在其他文件夹的 %1 项素材将保留在其他文件夹中。", "", exclCount).arg(String(sharedCount))
                                    : qsTr("• 删除素材：仅在此文件夹的 %n 项素材原文件将移入 NAS 回收隔离区。", "", exclCount))
                                : (sharedCount > 0
                                    ? qsTr("• 删除素材：仅在此文件夹的 %n 项素材原文件将移入系统回收站；同时在其他文件夹的 %1 项素材将保留在其他文件夹中。", "", exclCount).arg(String(sharedCount))
                                    : qsTr("• 删除素材：仅在此文件夹的 %n 项素材原文件将移入系统回收站。", "", exclCount)),
                            danger: true
                        })
                    } else if (sharedCount > 0) {
                        list.push({
                            text: qsTr("• 删除素材：此文件夹内无独占素材，同时在其他文件夹的 %n 项素材将保留在其他文件夹中。", "", sharedCount)
                        })
                    } else {
                        list.push({
                            text: subCount > 0
                                ? qsTr("• 删除素材：当前文件夹内暂无素材，将直接删除文件夹及子文件夹。")
                                : qsTr("• 删除素材：当前文件夹内暂无素材，将直接删除文件夹。")
                        })
                    }
                    if (relocateCount > 0) {
                        list.push({
                            text: qsTr("• 若选择删除素材：其中 %n 项物理驻留于本目录的共享原图将先迁往「%1」，非受管私有文件将保留不删。", "", relocateCount)
                                .arg(String(relocateTarget.length > 0 ? relocateTarget : qsTr("其他引用文件夹")))
                        })
                    }
                    return list
                }
                cancelOnLeft: true
                cancelText: qsTr("取消")
                secondaryText: qsTr("保留素材")
                secondaryVariant: "default"
                confirmText: qsTr("删除素材")
                confirmVariant: "danger"
                onClosed: host.folderDeleteChoiceOpen = false
                onSecondaryClicked: {
                    const target = fid
                    host.folderDeleteChoiceOpen = false
                    if (target.length > 0) OrganizeController.deleteFolder(target)
                }
                onPrimaryClicked: {
                    const target = fid
                    host.folderDeleteChoiceOpen = false
                    if (target.length > 0) OrganizeController.confirmDeleteFolderWithAssets(target)
                }
            }
        }
    }
    ModalLoader {
        id: folderDeleteLoader
        z: 12
        shown: host.folderDeleteConfirmOpen
        sourceComponent: Component {
            MConfirmModal {
                objectName: "folderDeleteConfirmModal"
                readonly property string fid: host.folderDeletePlan.folderId ? String(host.folderDeletePlan.folderId) : ""
                readonly property string fname: host.folderDeletePlan.folderName ? String(host.folderDeletePlan.folderName) : ""
                readonly property int subCount: Number(host.folderDeletePlan.subfolderCount || 0)
                readonly property int exclCount: Number(host.folderDeletePlan.exclusiveCount || 0)
                readonly property int sharedCount: Number(host.folderDeletePlan.sharedCount || 0)
                readonly property int relocateCount: Number(host.folderDeletePlan.sharedRelocateCount || 0)
                readonly property string relocateTarget: host.folderDeletePlan.defaultRelocateTarget ? String(host.folderDeletePlan.defaultRelocateTarget) : ""
                readonly property bool isNas: LibraryController.libraryKind === "nas_shared" || SyncController.isNasShared

                open: folderDeleteLoader.shown
                title: qsTr("删除文件夹及素材")
                warningTitle: subCount > 0
                    ? qsTr("删除「%1」（含 %n 个子文件夹）", "", subCount).arg(String(fname))
                    : qsTr("删除「%1」").arg(String(fname))
                bullets: {
                    const list = [
                        {
                            text: isNas
                                ? qsTr("• 仅在此文件夹的 %n 项素材：原文件移入 NAS 回收隔离区。", "", exclCount)
                                : qsTr("• 仅在此文件夹的 %n 项素材：原文件移入系统回收站。", "", exclCount),
                            danger: true
                        },
                        { text: qsTr("• 同时在其他文件夹的 %n 项素材：保留在其他文件夹中。", "", sharedCount) }
                    ]
                    if (relocateCount > 0) {
                        list.push({
                            text: qsTr("• 其中 %n 项物理驻留于本目录的共享原图将先迁往「%1」，非受管私有文件将保留不删。", "", relocateCount)
                                .arg(String(relocateTarget.length > 0 ? relocateTarget : qsTr("其他引用文件夹")))
                        })
                    }
                    return list
                }
                confirmText: exclCount > 0 ? qsTr("确认删除") : qsTr("删除文件夹")
                onClosed: host.folderDeleteConfirmOpen = false
                onPrimaryClicked: {
                    const target = fid
                    host.folderDeleteConfirmOpen = false
                    if (target.length > 0) OrganizeController.confirmDeleteFolderWithAssets(target)
                }
            }
        }
    }
    ModalLoader {
        id: folderDissolveLoader
        z: 12
        shown: host.folderDissolveConfirmOpen
        sourceComponent: Component {
            MConfirmModal {
                objectName: "folderDissolveConfirmModal"
                readonly property string fid: host.folderDissolvePlan.folderId ? String(host.folderDissolvePlan.folderId) : ""
                readonly property string fname: host.folderDissolvePlan.folderName ? String(host.folderDissolvePlan.folderName) : ""
                readonly property string pname: host.folderDissolvePlan.parentName ? String(host.folderDissolvePlan.parentName) : ""
                readonly property int childCount: Number(host.folderDissolvePlan.directChildFolderCount || 0)
                readonly property int assetCount: Number(host.folderDissolvePlan.directAssetCount || 0)
                readonly property int uncatCount: Number(host.folderDissolvePlan.uncategorizedAssetCount || 0)

                open: folderDissolveLoader.shown
                title: qsTr("解散文件夹")
                warningTitle: qsTr("解散「%1」").arg(String(fname))
                bullets: [
                    {
                        text: pname.length > 0
                            ? qsTr("• %n 个子文件夹与 %1 项素材将移至「%2」。", "", childCount).arg(String(assetCount)).arg(String(pname))
                            : qsTr("• %n 个子文件夹将移至根目录，%1 项素材移至「未分类」。", "", childCount).arg(String(uncatCount)),
                        danger: true
                    },
                    {
                        text: (LibraryController.libraryKind === "indexed" || LibraryController.libraryKind === "nas_shared")
                            ? qsTr("• 同步将子目录与受管原图移至上级磁盘目录，仅在原目录彻底为空时删除（保留非受管私有文件）。")
                            : qsTr("• 仅移除文件夹层级，不会删除原图文件。")
                    }
                ]
                confirmText: qsTr("确认解散")
                onClosed: host.folderDissolveConfirmOpen = false
                onPrimaryClicked: {
                    const target = fid
                    host.folderDissolveConfirmOpen = false
                    if (target.length > 0) OrganizeController.dissolveFolder(target)
                }
            }
        }
    }
    ModalLoader {
        id: folderActionModal
        objectName: "folderActionModal"
        z: 12
        property bool open: false
        shown: open
        onOpenChanged: if (!open && item && item.open) item.open = false
        function openAction(mode: string, id: string, initialText: string, queryText: string): void {
            open = true; if (item) item.openAction(mode, id, initialText, queryText); if (!item || !item.open) open = false
        }
        function openCreateBoardWithAssets(ids: var): void {
            open = true; if (item) item.openCreateBoardWithAssets(ids); if (!item || !item.open) open = false
        }
        sourceComponent: Component {
            FolderActionModal {
                onClosed: folderActionModal.open = false
                onOpenChanged: if (!open) folderActionModal.open = false
            }
        }
    }
    ModalLoader {
        id: folderColorPickerModal
        objectName: "folderColorPickerModal"
        z: 12
        property bool open: false
        shown: open
        onOpenChanged: if (!open && item && item.open) item.open = false
        function openForFolder(folderId: string, folderName: string, currentColor: string): void {
            open = true; if (item) item.openForFolder(folderId, folderName, currentColor); if (!item || !item.open) open = false
        }
        sourceComponent: Component {
            FolderColorPickerModal {
                onClosed: folderColorPickerModal.open = false
                onOpenChanged: if (!open) folderColorPickerModal.open = false
            }
        }
    }
    ModalLoader {
        id: pluginModalLoader
        shown: host.pluginModalOpen
        sourceComponent: Component {
            PluginManagerModal {
                open: pluginModalLoader.shown
                backdropSource: host.backdropSource
                selectedAssetIds: host.selectedAssetIds
                onClosed: host.pluginModalOpen = false
            }
        }
    }
    ModalLoader { id: syncModalLoader; shown: host.syncModalOpen; sourceComponent: Component { SyncModal { open: syncModalLoader.shown; onClosed: host.syncModalOpen = false } } }
    Loader {
        id: ctxOverlays
        anchors.fill: parent
        z: 24
        active: false
        readonly property bool anyModalOpen: item ? Boolean(item.anyModalOpen) : false
        readonly property bool compareOpen: item ? Boolean(item.compareOpen) : false
        readonly property bool pinnedPreviewOpen: item ? Boolean(item.pinnedPreviewOpen) : false
        readonly property bool hasLiveOverlay: item ? Boolean(item.hasLiveOverlay) : false
        onHasLiveOverlayChanged: {
            if (hasLiveOverlay) ctxUnloadTimer.stop()
            else if (active) ctxUnloadTimer.restart()
        }
        Timer {
            id: ctxUnloadTimer
            interval: Math.max(Theme.animModal, 180) + 60
            repeat: false
            onTriggered: if (ctxOverlays.active && !ctxOverlays.hasLiveOverlay) ctxOverlays.active = false
        }
        function ensureLoaded(): void { ctxUnloadTimer.stop(); if (!active) active = true }
        function scheduleUnloadIfIdle(): void { if (active && !hasLiveOverlay) ctxUnloadTimer.restart() }
        function dismissTop(): bool { return item ? Boolean(item.dismissTop()) : false }
        function closeAllPopups(): void { if (item) item.closeAllPopups(); scheduleUnloadIfIdle() }
        function openRename(ids: var): void { ensureLoaded(); if (item) item.openRename(ids); scheduleUnloadIfIdle() }
        function openConvertFormat(ids: var, fmt: string): void { ensureLoaded(); if (item) item.openConvertFormat(ids, fmt); scheduleUnloadIfIdle() }
        function openCompare(ids: var): void { ensureLoaded(); if (item) item.openCompare(ids); scheduleUnloadIfIdle() }
        function openPinnedPreview(assetId: string): void { ensureLoaded(); if (item) item.openPinnedPreview(assetId); scheduleUnloadIfIdle() }
        function openBoardRefs(assetId: string): void { ensureLoaded(); if (item) item.openBoardRefs(assetId); scheduleUnloadIfIdle() }
        function openSystemTrashConfirm(ids: var): void { ensureLoaded(); if (item) item.openSystemTrashConfirm(ids); scheduleUnloadIfIdle() }
        function openRelocateOffline(): void { ensureLoaded(); if (item) item.openRelocateOffline(); scheduleUnloadIfIdle() }
        sourceComponent: Component { GalleryOverlaysHost { anchors.fill: parent; onSelectionCleared: host.clearGallerySelection() } }
    }
    ModalLoader {
        id: preferencesModalLoader
        shown: host.preferencesModalOpen
        sourceComponent: Component {
            PreferencesModal {
                activeTab: host.preferencesModalTab
                open: preferencesModalLoader.shown
                backdropSource: host.backdropSource
                onTabSelected: (tabId) => { host.preferencesModalTab = tabId }
                onClosed: host.preferencesModalOpen = false
            }
        }
    }
    ModalLoader { id: duplicateStudioLoader; shown: host.duplicateStudioOpen; sourceComponent: Component { DuplicateStudioModal { open: duplicateStudioLoader.shown; onClosed: host.duplicateStudioOpen = false } } }
    ModalLoader { id: batchExportLoader; shown: host.batchExportModalOpen; sourceComponent: Component { BatchExportModal { pendingAssetIds: host.batchExportAssetIds; open: batchExportLoader.shown; onClosed: host.batchExportModalOpen = false } } }
    ModalLoader {
        id: insightsModalLoader
        shown: host.insightsModalOpen
        sourceComponent: Component {
            LibraryInsightsModal {
                open: insightsModalLoader.shown
                onClosed: host.insightsModalOpen = false
                onJumpToSection: (sec) => { AppShellController.activePage = "gallery"; LibraryController.selectSection(sec) }
                onOpenDuplicateStudio: host.duplicateStudioOpen = true
            }
        }
    }
    ModalLoader {
        id: commandPalette
        z: 50
        property bool open: false
        shown: open
        onOpenChanged: if (!open && item && item.open) item.closePalette()
        function openPalette(): void { open = true; if (item) item.openPalette(); if (!item || !item.open) open = false }
        function closePalette(): void { if (item) item.closePalette(); open = false }
        sourceComponent: Component {
            CommandPaletteModal {
                anchors.fill: parent
                backdropSource: host.backdropSource
                selectedAssetIds: host.selectedAssetIds
                onClosed: commandPalette.open = false
                onOpenChanged: if (!open) commandPalette.open = false
                onTriggerAction: (act) => {
                    if (act === "closeLightbox") { if (host.lightboxOpen) host.closeLightboxRequested(); return }
                    if (act === "shuffle") { if (host.lightboxOpen) host.closeLightboxRequested(); AppShellController.activePage = "gallery"; LibraryController.shuffleGallery() }
                    else if (act === "duplicates") host.duplicateStudioOpen = true
                    else if (act === "culling") AiMcpController.setCullingModalOpen(true)
                    else if (act === "suggestedTags") AiMcpController.setSuggestedTagsModalOpen(true)
                    else if (act === "diffProposals") AiMcpController.openDiffPreview("")
                    else if (act === "referencePacks") AiMcpController.openReferencePackModal("")
                    else if (act === "watchInboxes") AiMcpController.setWatchInboxModalOpen(true)
                    else if (act === "insights") host.insightsModalOpen = true
                    else if (act === "batchExport") host.openBatchExport(host.selectedAssetIds)
                    else if (act === "rescanSelectedMeta") AiMcpController.rescanAiMetadata(host.selectedAssetIds)
                    else if (act === "rescanAllMeta") AiMcpController.rescanAiMetadata([])
                    else if (act === "toggleFilterBar") { if (host.lightboxOpen) host.closeLightboxRequested(); AppShellController.activePage = "gallery"; AppShellController.toggleFilterBar() }
                    else if (act === "toggleHue") { if (host.lightboxOpen) host.closeLightboxRequested(); AppShellController.activePage = "gallery"; AppShellController.toggleHueExplorer() }
                    else if (act === "toggleTheme") Theme.toggleTheme()
                    else if (act === "import") host.importModalOpen = true
                    else if (act === "rescanIndexedDisk") ImportController.rescanIndexedLibrary(false)
                    else if (act === "libraryManager") host.libraryManagerModalOpen = true
                    else if (act === "sync") host.syncModalOpen = true
                    else if (act === "plugins") host.pluginModalOpen = true
                    else if (act === "preferences") host.openPreferences("appearance")
                    else if (act === "quitApp") AppShellController.quitApplication()
                    else if (act === "resetFilters") { if (host.lightboxOpen) host.closeLightboxRequested(); host.resetAllFiltersRequested() }
                    else if (act.indexOf("section:") === 0) {
                        const sec = act.substring(8)
                        if (host.lightboxOpen) host.closeLightboxRequested()
                        AppShellController.activePage = "gallery"
                        LibraryController.selectSection(sec)
                    }
                }
            }
        }
    }
    ModalLoader {
        id: pluginActionDialog
        z: 25
        property bool open: false
        shown: open
        onOpenChanged: if (!open && item && item.open) item.open = false
        function openForRequest(pluginId: string, actionId: string, actionMeta: var, assetIds: var, placement: string, pluginSettings: var): void {
            open = true
            if (item) item.openForRequest(pluginId, actionId, actionMeta, assetIds, placement, pluginSettings)
            if (!item || !item.open) open = false
        }
        sourceComponent: Component {
            PluginActionDialog {
                onClosed: pluginActionDialog.open = false
                onOpenChanged: if (!open) pluginActionDialog.open = false
            }
        }
    }
    ModalLoader {
        shown: AiMcpController.confirmOpen
        z: 30
        sourceComponent: Component { AiConfirmModal {} }
    }
    ModalLoader {
        shown: AiMcpController.stackDrawerOpen
        z: 28
        sourceComponent: Component {
            StackDrawerModal {
                onRequestCompare: (ids) => host.openCompare(ids)
                onRequestLocateAsset: (aid) => LibraryController.locateAssetInLibrary(aid)
            }
        }
    }
    ModalLoader {
        shown: AiMcpController.diffPreviewOpen
        z: 32
        sourceComponent: Component { AiDiffPreviewModal {} }
    }
    ModalLoader {
        shown: AiMcpController.suggestedTagsModalOpen
        z: 29
        sourceComponent: Component { AiSuggestedTagsModal {} }
    }
    ModalLoader {
        shown: AiMcpController.cullingModalOpen
        z: 27
        sourceComponent: Component { CullingStudioModal {} }
    }
    ModalLoader {
        shown: AiMcpController.referencePackModalOpen
        z: 27
        sourceComponent: Component { ReferencePackModal {} }
    }
    ModalLoader {
        shown: AiMcpController.watchInboxModalOpen
        z: 27
        sourceComponent: Component { WatchInboxModal {} }
    }
}
