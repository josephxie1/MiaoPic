// BoardContextMenu.qml — 自由白板统一右键菜单宿主（按单图 / 多选 / 文字便签 / 小画板 / 空白画布精准分流）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Dialogs
import MiaoPic

Item {
    id: ctxRoot

    property var summary: ({})
    property real menuWorldX: 0.0
    property real menuWorldY: 0.0
    property bool canPasteNow: false
    readonly property bool canWrite: !LibraryController.readOnly

    readonly property var primaryNode: summary.primaryNode || ({})
    readonly property string primaryId: String(summary.primaryId || "")
    readonly property bool primaryLocked: Boolean(primaryNode.locked)
    readonly property bool primaryInFrame: String(primaryNode.parentId || "").length > 0
    readonly property string primaryVariant: String(primaryNode.textVariant || "sticky")
    readonly property string primaryAlign: String(primaryNode.textAlign || "left")
    readonly property string primaryBgColor: String(primaryNode.bgColor || "")
    readonly property string overlappingFrameId: String(summary.overlappingFrameId || "")
    readonly property int frameChildCount: Number(summary.frameChildCount || 0)

    signal requestLightbox(string assetId, var nodeMeta)
    signal requestLocateInLibrary(string assetId)
    signal requestCompare(var assetIds)
    signal requestStartCrop(string nodeId)
    signal requestReplaceAsset(string nodeId)
    signal requestRelocateOffline()
    signal requestStartNodeEdit(string nodeId)
    signal requestFitAllViewport()
    signal requestResetZoom100()

    function openAt(anchorItem: Item, sx: real, sy: real, wx: real, wy: real): void {
        if (!BoardController.boardOpen) return
        ctxRoot.menuWorldX = wx
        ctxRoot.menuWorldY = wy
        ctxRoot.summary = BoardController.selectionSummary()
        ctxRoot.canPasteNow = BoardController.canPaste()

        const mode = String(ctxRoot.summary.mode || "empty")
        let targetMenu = emptyMenu
        if (mode === "single_image") targetMenu = imageMenu
        else if (mode === "multi_image" || mode === "multi_mixed") targetMenu = multiMenu
        else if (mode === "single_text") targetMenu = textMenu
        else if (mode === "single_frame") targetMenu = frameMenu

        // 视口边界钳制：popup() 前子项 visible 因父菜单未打开恒为 false，改按菜单内容隐式高度与各模式实测下限估算
        const modeMinH = (mode === "single_image") ? 460
            : (mode === "multi_image" || mode === "multi_mixed") ? 320
            : (mode === "single_frame") ? 280
            : (mode === "single_text") ? 220 : 180
        const contentH = targetMenu.contentItem ? (targetMenu.contentItem.implicitHeight + targetMenu.topPadding + targetMenu.bottomPadding) : 0
        const estW = Math.max(220, targetMenu.implicitWidth)
        const estH = Math.max(targetMenu.implicitHeight, contentH, modeMinH)
        const maxX = Math.max(8, anchorItem.width - estW - 8)
        const maxY = Math.max(8, anchorItem.height - estH - 8)
        const clampedX = Math.max(8, Math.min(maxX, sx))
        const clampedY = Math.max(8, Math.min(maxY, sy))
        targetMenu.popup(anchorItem, clampedX, clampedY)
    }

    function openCollageExport(ids: var): void {
        if (!ids || ids.length === 0) return
        collageDialog.pendingNodeIds = ids
        collageDialog.open()
    }

    FileDialog {
        id: collageDialog
        property var pendingNodeIds: []
        title: qsTr("导出为拼图 PNG")
        fileMode: FileDialog.SaveFile
        //: 文件对话框的类型筛选项；括号里的通配符（*.png、*.exe、*）由程序解析，必须原样保留
        nameFilters: [qsTr("PNG 图片 (*.png)")]
        onAccepted: BoardController.exportNodesAsCollagePng(collageDialog.pendingNodeIds, selectedFile.toString(), 2.0)
    }

    FileDialog {
        id: editorPicker
        property string pendingAssetId: ""
        title: qsTr("选择外部应用")
        //: 文件对话框的类型筛选项；括号里的通配符（*.png、*.exe、*）由程序解析，必须原样保留
        nameFilters: [qsTr("应用程序 (*.exe)"), qsTr("所有文件 (*)")]
        onAccepted: {
            const p = AssetContextController.normalizePathOrUrl(selectedFile.toString())
            if (p.length > 0) {
                AssetContextController.addExternalEditor("", p)
                if (editorPicker.pendingAssetId.length > 0) {
                    AssetContextController.openWithEditor(editorPicker.pendingAssetId, p)
                }
            }
        }
    }

    // 1) 单图节点右键菜单
    BoardImageMenu {
        id: imageMenu
        summary: ctxRoot.summary
        canWrite: ctxRoot.canWrite
        onRequestLightbox: (aid, meta) => ctxRoot.requestLightbox(aid, meta)
        onRequestLocateInLibrary: (aid) => ctxRoot.requestLocateInLibrary(aid)
        onRequestPickEditor: (aid) => { editorPicker.pendingAssetId = aid; editorPicker.open() }
        onRequestStartCrop: (nid) => ctxRoot.requestStartCrop(nid)
        onRequestReplaceAsset: (nid) => ctxRoot.requestReplaceAsset(nid)
        onRequestRelocateOffline: ctxRoot.requestRelocateOffline()
    }

    // 2) 多图与混合多选右键菜单
    BoardMultiMenu {
        id: multiMenu
        summary: ctxRoot.summary
        canWrite: ctxRoot.canWrite
        onRequestCompare: (ids) => ctxRoot.requestCompare(ids)
        onRequestExportCollage: (ids) => ctxRoot.openCollageExport(ids)
    }

    // 3) 文字 / 便签节点右键菜单
    MContextMenu {
        id: textMenu
        implicitWidth: 268

        MContextMenuItem {
            enabled: ctxRoot.canWrite && !ctxRoot.primaryLocked
            leadingIconName: "edit"
            text: qsTr("编辑文字")
            shortcutHint: ShortcutRegistry.formatDisplay(ShortcutRegistry.seqBoardEditText)
            onTriggered: ctxRoot.requestStartNodeEdit(ctxRoot.primaryId)
        }
        MContextMenuItem {
            leadingIconName: "copy"
            text: qsTr("复制纯文本")
            //: 复制成功提示里对所复制内容的称呼，会拼进「已复制 注释文本：…」
            onTriggered: OrganizeController.copyTextToClipboard(String(ctxRoot.primaryNode.text || ""), qsTr("注释文本"))
        }
        MContextMenuItem {
            enabled: ctxRoot.canWrite
            text: qsTr("复制副本")
            shortcutHint: ShortcutRegistry.formatDisplay(ShortcutRegistry.seqBoardClone)
            onTriggered: BoardController.cloneSelectedNodes()
        }

        MContextSeparator {}

        MContextMenuItem {
            enabled: ctxRoot.canWrite && !ctxRoot.primaryLocked
            leadingIconName: "swap"
            text: ctxRoot.primaryVariant === "plain" ? qsTr("切换为便签") : qsTr("切换为纯文本")
            onTriggered: BoardController.toggleTextVariant(ctxRoot.primaryId)
        }
        BoardMenuSwatchBar {
            menuInnerWidth: textMenu.implicitWidth - 10
            label: qsTr("便签底色")
            currentColor: ctxRoot.primaryBgColor
            barEnabled: ctxRoot.canWrite && !ctxRoot.primaryLocked
            onSwatchChosen: (hex, _) => {
                BoardController.updateTextStyle([ctxRoot.primaryId], {
                    variant: "sticky",
                    bgColor: hex,
                    bgOpacity: 1.0
                })
                textMenu.close()
            }
        }
        MContextMenu {
            id: textFmtSub
            title: qsTr("字号与对齐")
            leadingIconName: "type"
            enabled: ctxRoot.canWrite && !ctxRoot.primaryLocked
            autoFitWidth: true
            implicitWidth: 184

            MContextMenuItem {
                leadingIconName: "type"
                text: qsTr("标题 (18px)")
                onTriggered: BoardController.setSelectedTextFontSize(18)
            }
            MContextMenuItem {
                text: qsTr("正文 (13px)")
                onTriggered: BoardController.setSelectedTextFontSize(13)
            }
            MContextMenuItem {
                //: 文字节点的字号预设：最小一档，用于标注说明文字
                text: qsTr("标注 (11px)")
                onTriggered: BoardController.setSelectedTextFontSize(11)
            }
            MContextSeparator {}
            MContextMenuItem {
                leadingIconName: "align-left"
                checkedIndicator: ctxRoot.primaryAlign === "left"
                accent: ctxRoot.primaryAlign === "left"
                text: qsTr("左对齐")
                onTriggered: BoardController.setTextAlign([ctxRoot.primaryId], "left")
            }
            MContextMenuItem {
                checkedIndicator: ctxRoot.primaryAlign === "center"
                accent: ctxRoot.primaryAlign === "center"
                text: qsTr("居中对齐")
                onTriggered: BoardController.setTextAlign([ctxRoot.primaryId], "center")
            }
            MContextMenuItem {
                checkedIndicator: ctxRoot.primaryAlign === "right"
                accent: ctxRoot.primaryAlign === "right"
                text: qsTr("右对齐")
                onTriggered: BoardController.setTextAlign([ctxRoot.primaryId], "right")
            }
        }

        MContextSeparator {}

        MContextMenuItem {
            visible: ctxRoot.primaryInFrame || ctxRoot.overlappingFrameId.length > 0
            enabled: ctxRoot.canWrite
            leadingIconName: "board"
            text: ctxRoot.primaryInFrame ? qsTr("移出当前小画板") : qsTr("附着至下方小画板")
            onTriggered: {
                if (ctxRoot.primaryInFrame) BoardController.detachSelectedFromFrame()
                else BoardController.attachNodeToOverlappingFrame(ctxRoot.primaryId)
            }
        }
        BoardLayerOrderRow {
            menuInnerWidth: textMenu.implicitWidth - 10
            barEnabled: ctxRoot.canWrite
            onMenuCloseRequested: textMenu.close()
        }
        MContextMenuItem {
            enabled: ctxRoot.canWrite
            leadingIconName: ctxRoot.primaryLocked ? "unlock" : "lock"
            text: ctxRoot.primaryLocked ? qsTr("解锁节点") : qsTr("锁定节点")
            shortcutHint: ShortcutRegistry.formatDisplay(ShortcutRegistry.seqBoardToggleLock)
            onTriggered: BoardController.toggleLockSelected()
        }

        MContextSeparator {}

        MContextMenuItem {
            danger: true
            enabled: ctxRoot.canWrite
            leadingIconName: "trash"
            text: qsTr("删除注释")
            shortcutHint: ShortcutRegistry.formatDisplay(ShortcutRegistry.seqDelete)
            onTriggered: BoardController.deleteSelectedNodes()
        }
    }

    // 4) 小画板（Frame）右键菜单
    MContextMenu {
        id: frameMenu
        implicitWidth: 276

        MContextMenuItem {
            enabled: ctxRoot.canWrite && !ctxRoot.primaryLocked
            leadingIconName: "edit"
            text: qsTr("重命名小画板")
            shortcutHint: ShortcutRegistry.formatDisplay(ShortcutRegistry.seqRename)
            onTriggered: ctxRoot.requestStartNodeEdit(ctxRoot.primaryId)
        }
        BoardMenuSwatchBar {
            menuInnerWidth: frameMenu.implicitWidth - 10
            label: qsTr("画板配色")
            showReset: true
            currentColor: ctxRoot.primaryBgColor
            barEnabled: ctxRoot.canWrite && !ctxRoot.primaryLocked
            onSwatchChosen: (hex, borderHex) => {
                BoardController.setFrameColors(ctxRoot.primaryId, hex, borderHex)
                frameMenu.close()
            }
        }
        MContextMenuItem {
            enabled: ctxRoot.canWrite && !ctxRoot.primaryLocked && ctxRoot.frameChildCount > 0
            leadingIconName: "maximize"
            text: qsTr("适应内容尺寸")
            onTriggered: BoardController.fitFrameToContent(ctxRoot.primaryId, 24.0)
        }
        MContextMenuItem {
            enabled: ctxRoot.canWrite && ctxRoot.frameChildCount > 0
            leadingIconName: "package"
            text: qsTr("同步/打包为参考包")
            onTriggered: AiMcpController.syncReferencePackFromBoardFrame(BoardController.boardId, ctxRoot.primaryId)
        }
        MContextMenuItem {
            enabled: ctxRoot.canWrite
            leadingIconName: "ungroup"
            text: qsTr("解散小画板")
            shortcutHint: ShortcutRegistry.formatDisplay(ShortcutRegistry.seqBoardUngroupFrame)
            onTriggered: BoardController.ungroupFrame(ctxRoot.primaryId)
        }

        MContextSeparator {}

        MContextMenuItem {
            leadingIconName: "export"
            text: qsTr("导出为拼图...")
            onTriggered: ctxRoot.openCollageExport([ctxRoot.primaryId])
        }
        BoardLayerOrderRow {
            menuInnerWidth: frameMenu.implicitWidth - 10
            barEnabled: ctxRoot.canWrite
            onMenuCloseRequested: frameMenu.close()
        }
        MContextMenuItem {
            enabled: ctxRoot.canWrite
            leadingIconName: ctxRoot.primaryLocked ? "unlock" : "lock"
            text: ctxRoot.primaryLocked ? qsTr("解锁小画板") : qsTr("锁定小画板")
            shortcutHint: ShortcutRegistry.formatDisplay(ShortcutRegistry.seqBoardToggleLock)
            onTriggered: BoardController.toggleLockSelected()
        }

        MContextSeparator {}

        MContextMenuItem {
            danger: true
            enabled: ctxRoot.canWrite
            leadingIconName: "trash"
            text: qsTr("删除小画板及内容")
            shortcutHint: ShortcutRegistry.formatDisplay(ShortcutRegistry.seqDelete)
            onTriggered: BoardController.deleteFrameWithChildren(ctxRoot.primaryId)
        }
    }

    // 5) 空白画布右键菜单
    MContextMenu {
        id: emptyMenu
        implicitWidth: 248

        MContextMenuItem {
            enabled: ctxRoot.canWrite && ctxRoot.canPasteNow
            leadingIconName: "clipboard"
            text: qsTr("粘贴")
            shortcutHint: ShortcutRegistry.formatDisplay(ShortcutRegistry.seqPasteImport)
            onTriggered: BoardController.pasteAtWorld(ctxRoot.menuWorldX, ctxRoot.menuWorldY)
        }

        MContextSeparator {}

        MContextMenuItem {
            enabled: ctxRoot.canWrite
            leadingIconName: "plus"
            text: qsTr("新建文字")
            shortcutHint: ShortcutRegistry.formatDisplay(ShortcutRegistry.seqBoardNewText)
            //: 新建文字节点时预填的占位内容
            onTriggered: BoardController.addTextNode(qsTr("双击编辑文字..."), ctxRoot.menuWorldX - 120, ctxRoot.menuWorldY - 55, 240, 110)
        }
        MContextMenuItem {
            enabled: ctxRoot.canWrite
            text: qsTr("新建小画板")
            shortcutHint: ShortcutRegistry.formatDisplay(ShortcutRegistry.seqBoardNewFrame)
            //: 新建小画板（Frame）时的默认名称
            onTriggered: BoardController.addFrameNode(qsTr("小画板"), ctxRoot.menuWorldX - 280, ctxRoot.menuWorldY - 200, 560, 400)
        }

        MContextSeparator {}

        MContextMenu {
            id: bgSub
            title: qsTr("画布背景")
            leadingIconName: "palette"
            enabled: ctxRoot.canWrite
            autoFitWidth: true
            implicitWidth: 176

            MContextMenuItem {
                leadingIconName: "palette"
                checkedIndicator: BoardController.bgStyle === "plain"
                accent: BoardController.bgStyle === "plain"
                text: qsTr("纯色")
                onTriggered: BoardController.setBgStyle("plain")
            }
            MContextMenuItem {
                checkedIndicator: BoardController.bgStyle === "dots"
                accent: BoardController.bgStyle === "dots"
                text: qsTr("点阵")
                onTriggered: BoardController.setBgStyle("dots")
            }
            MContextMenuItem {
                checkedIndicator: BoardController.bgStyle === "grid"
                accent: BoardController.bgStyle === "grid"
                text: qsTr("网格")
                onTriggered: BoardController.setBgStyle("grid")
            }
        }
        MContextMenuItem {
            enabled: BoardController.nodeCount > 0
            leadingIconName: "maximize"
            text: qsTr("适应全部内容")
            shortcutHint: ShortcutRegistry.formatDisplay(ShortcutRegistry.seqBoardFitAll)
            onTriggered: ctxRoot.requestFitAllViewport()
        }
        MContextMenuItem {
            text: qsTr("缩放至 100%")
            shortcutHint: ShortcutRegistry.formatDisplay(ShortcutRegistry.seqBoardZoom100)
            onTriggered: ctxRoot.requestResetZoom100()
        }

        MContextSeparator {}

        MContextMenuItem {
            enabled: BoardController.nodeCount > 0
            leadingIconName: "select-all"
            text: qsTr("全选节点")
            shortcutHint: ShortcutRegistry.formatDisplay(ShortcutRegistry.seqSelectAll)
            onTriggered: BoardController.selectAllNodes()
        }
    }
}
