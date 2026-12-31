// ConvertFormatModal.qml — 软件内置图片格式转换、质量控制、HDR→SDR 与三模式保存弹窗（Monolith Glass）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Dialogs
import QtQuick.Layouts
import MiaoPic

MModal {
    id: cvtModal

    property var assetIds: []
    property string targetFormat: "webp"
    property int quality: 88
    property bool lossless: false
    property int maxEdge: 0
    property bool hdrToSdr: true
    property string toneMap: "auto"
    property real exposureEv: 0.0
    property string targetColorSpace: "srgb" // "srgb" | "display_p3" | "cmyk"
    property bool stripMetadata: true
    property string saveMode: "same_dir" // "same_dir" | "save_as" | "overwrite"
    property string saveAsDir: ""
    property string customFileName: ""
    property string originalStem: ""
    property bool confirmStep: false
    property bool autoSubmitAfterPick: false
    property bool showHdrOptions: false
    property int hdrAssetCount: 0
    property string validationError: ""

    readonly property int assetCount: assetIds ? assetIds.length : 0
    readonly property bool isSingle: assetCount === 1
    readonly property bool canWrite: !LibraryController.readOnly
    readonly property bool supportsQuality: ["webp", "jpg", "ultrahdr", "avif", "ico"].indexOf(targetFormat) >= 0
    readonly property bool supportsCmyk: ["jpg", "tiff"].indexOf(targetFormat) >= 0
    readonly property bool isWebp: targetFormat === "webp"
    readonly property string targetFileExt: targetFormat === "ultrahdr" ? "jpg" : targetFormat
    readonly property var formatNames: ({ webp: "WebP", jpg: "JPEG (.jpg)", ultrahdr: "UltraHDR JPEG", png: "PNG", bmp: "BMP", tiff: "TIFF", gif: "GIF", avif: "AVIF", ico: qsTr("ICO 图标") })
    readonly property var losslessHints: ({
        png: qsTr("无损格式，保留透明通道。"),
        tiff: qsTr("无损格式，适合印刷与归档。"),
        bmp: qsTr("无压缩位图，透明区域填充为白色。")
    })

    title: cvtModal.confirmStep ? qsTr("确认覆盖原图") : qsTr("转换格式 · %1").arg(String(formatDisplayName(cvtModal.targetFormat)))
    dialogWidth: 536

    function formatDisplayName(fmt: string): string { return cvtModal.formatNames[fmt] || fmt.toUpperCase() }

    function extractStem(fileName: string): string {
        const t = fileName ? fileName.trim() : ""
        const dot = t.lastIndexOf(".")
        return dot > 0 ? t.slice(0, dot) : t
    }

    function toFileUrl(path: string): string { return "file:///" + path.replace(/\\/g, "/").replace(/^\/+/, "") }

    function splitPickedFilePath(fullPath: string): void {
        const norm = fullPath.replace(/\\/g, "/")
        const slash = norm.lastIndexOf("/")
        if (slash < 0) { cvtModal.customFileName = extractStem(norm); return }
        cvtModal.saveAsDir = slash > 0 ? norm.slice(0, slash) : "/"
        const base = norm.slice(slash + 1), dot = base.lastIndexOf(".")
        const known = ["webp", "jpg", "jpeg", "png", "bmp", "tif", "tiff", "gif", "avif", "heic", "heif", "jxl", "ico"]
        cvtModal.customFileName = (dot > 0 && known.indexOf(base.slice(dot + 1).toLowerCase()) >= 0) ? base.slice(0, dot) : base
    }

    function resolvedSaveAsOutputPath(): string {
        const dir = cvtModal.saveAsDir.trim().replace(/[\\/]+$/, "")
        if (dir.length === 0 || !cvtModal.isSingle) return dir
        const stem = cvtModal.customFileName.trim().replace(/[\\/:*?"<>|]/g, "_").replace(/[. ]+$/, "").trim()
        if (stem.length === 0) return dir
        const suffix = "." + cvtModal.targetFileExt
        return dir + "/" + (stem.toLowerCase().endsWith(suffix.toLowerCase()) ? stem : (stem + suffix))
    }

    function openForAssets(ids: var, fmt: string): void {
        if (!ids || ids.length === 0) return
        cvtModal.assetIds = ids
        cvtModal.targetFormat = fmt && fmt.length > 0 ? fmt.toLowerCase() : "webp"
        cvtModal.confirmStep = false
        cvtModal.autoSubmitAfterPick = false
        cvtModal.validationError = ""
        cvtModal.saveAsDir = ""
        cvtModal.originalStem = ""
        cvtModal.customFileName = ""
        if (cvtModal.targetColorSpace === "cmyk" && !cvtModal.supportsCmyk) cvtModal.targetColorSpace = "srgb"
        if (cvtModal.saveMode === "overwrite" && !cvtModal.canWrite) cvtModal.saveMode = "same_dir"

        let hdrCount = 0
        for (let i = 0; i < ids.length; ++i) {
            const m = LibraryController.assetById(String(ids[i]))
            if (i === 0 && ids.length === 1 && m && m.fileName) {
                cvtModal.originalStem = cvtModal.extractStem(String(m.fileName))
                cvtModal.customFileName = cvtModal.originalStem
            }
            if (m && m.hdrType && String(m.hdrType) !== "none" && String(m.hdrType) !== "") hdrCount += 1
        }
        cvtModal.hdrAssetCount = hdrCount
        cvtModal.showHdrOptions = hdrCount > 0
        cvtModal.open = true
    }

    function seedFolderDialog(picker: var): void {
        const firstId = cvtModal.assetCount > 0 ? String(cvtModal.assetIds[0]) : ""
        if (cvtModal.saveAsDir.trim().length > 0) picker.currentFolder = toFileUrl(cvtModal.saveAsDir)
        else if (firstId.length > 0) {
            const u = AssetContextController.parentFolderUrlOfAsset(firstId)
            if (u.toString().length > 0) picker.currentFolder = u
        }
    }

    function openSaveAsPicker(autoSubmit: bool): void {
        cvtModal.autoSubmitAfterPick = autoSubmit
        if (cvtModal.isSingle) {
            seedFolderDialog(saveFilePicker)
            const firstId = cvtModal.assetCount > 0 ? String(cvtModal.assetIds[0]) : ""
            if (cvtModal.saveAsDir.trim().length > 0) {
                const outPreview = cvtModal.resolvedSaveAsOutputPath()
                if (outPreview.length > 0) saveFilePicker.selectedFile = toFileUrl(outPreview)
            } else if (firstId.length > 0) {
                const suggested = AssetContextController.suggestedSaveFileUrl(firstId, cvtModal.targetFormat)
                if (suggested.toString().length > 0) saveFilePicker.selectedFile = suggested
            }
            saveFilePicker.open()
        } else {
            seedFolderDialog(saveFolderPicker)
            saveFolderPicker.open()
        }
    }

    function openSaveFolderOnly(): void {
        cvtModal.autoSubmitAfterPick = false
        seedFolderDialog(saveFolderPicker)
        saveFolderPicker.open()
    }

    function affectedPreviewLines(): var {
        const lines = [], fmtUpper = cvtModal.targetFormat.toUpperCase(), limit = Math.min(5, cvtModal.assetCount)
        for (let i = 0; i < limit; ++i) {
            const m = LibraryController.assetById(String(cvtModal.assetIds[i]))
            if (m && m.fileName) lines.push("• " + String(m.fileName) + "  (" + (m.ext ? String(m.ext).toUpperCase() : "") + " → " + fmtUpper + ")")
        }
        if (cvtModal.assetCount > limit) lines.push(qsTr("• … 以及其余 %n 张图片", "", cvtModal.assetCount - limit))
        return lines
    }

    function handlePrimaryAction(): void {
        cvtModal.validationError = ""
        if (cvtModal.saveMode === "save_as" && cvtModal.saveAsDir.trim().length === 0) { cvtModal.openSaveAsPicker(true); return }
        if (cvtModal.saveMode === "overwrite") { cvtModal.confirmStep = true; return }
        submitConversion(false)
    }

    function submitConversion(overwriteConfirmed: bool): void {
        const opts = {
            format: cvtModal.targetFormat, quality: cvtModal.quality,
            lossless: cvtModal.isWebp && cvtModal.lossless, maxEdge: cvtModal.maxEdge,
            hdrToSdr: cvtModal.hdrToSdr, toneMap: cvtModal.toneMap, exposureEv: cvtModal.exposureEv,
            colorSpace: cvtModal.targetColorSpace, stripMetadata: cvtModal.stripMetadata,
            saveMode: cvtModal.saveMode,
            outputPath: cvtModal.saveMode === "save_as" ? cvtModal.resolvedSaveAsOutputPath() : "",
            overwriteConfirmed: overwriteConfirmed
        }
        const ids = cvtModal.assetIds
        cvtModal.open = false
        cvtModal.confirmStep = false
        AssetContextController.convertAssetsFormat(ids, opts)
    }

    function finishPickedPath(): void {
        cvtModal.validationError = ""
        if (cvtModal.autoSubmitAfterPick) { cvtModal.autoSubmitAfterPick = false; cvtModal.submitConversion(false) }
    }

    FileDialog {
        id: saveFilePicker
        title: qsTr("另存为图片文件")
        fileMode: FileDialog.SaveFile
        defaultSuffix: cvtModal.targetFileExt
        //: 文件对话框的类型过滤器；括号里的 (*) 是通配符，译文必须原样保留
        nameFilters: [cvtModal.formatDisplayName(cvtModal.targetFormat) + " (*." + cvtModal.targetFileExt + ")", qsTr("所有文件 (*)")]
        onAccepted: {
            const p = AssetContextController.normalizePathOrUrl(selectedFile.toString())
            if (p.length > 0) { cvtModal.splitPickedFilePath(p); cvtModal.finishPickedPath() }
        }
        onRejected: cvtModal.autoSubmitAfterPick = false
    }

    FolderDialog {
        id: saveFolderPicker
        title: qsTr("选择另存为目标文件夹")
        onAccepted: {
            const p = AssetContextController.normalizePathOrUrl(selectedFolder.toString())
            if (p.length > 0) { cvtModal.saveAsDir = p; cvtModal.finishPickedPath() }
        }
        onRejected: cvtModal.autoSubmitAfterPick = false
    }

    // ═══ 步骤 1：格式、质量、HDR→SDR 与保存方式配置 ═══
    ColumnLayout {
        visible: !cvtModal.confirmStep
        Layout.fillWidth: true
        spacing: 12

        RowLayout {
            Layout.fillWidth: true; spacing: 6
            //: 待转换图片的总张数
            MPill { label: qsTr("共 %n 张", "", cvtModal.assetCount); active: true }
            MPill { visible: cvtModal.hdrAssetCount > 0; /*: 待转换图片里 HDR 图片的张数 */ label: qsTr("含 %n 张 HDR", "", cvtModal.hdrAssetCount); active: true }
            Item { Layout.fillWidth: true }
            //: 转换格式弹窗里的提示，%1 是目标图片格式名（如 WebP）
            MText { text: qsTr("目标：%1").arg(String(cvtModal.formatDisplayName(cvtModal.targetFormat))); color: Theme.textSecondary; fontSize: Theme.fontSizeXs; fontWeight: Theme.weightEmphasis }
        }

        // 1. 质量控制区
        ColumnLayout {
            Layout.fillWidth: true; spacing: 8

            GlassSliderRow {
                visible: cvtModal.supportsQuality
                Layout.fillWidth: true
                label: qsTr("编码质量")
                valueText: (cvtModal.isWebp && cvtModal.lossless) ? qsTr("无损") : (cvtModal.quality + "%")
                minValue: 1; maxValue: 100; stepSize: 1; value: cvtModal.quality
                showSteppers: true; writable: !(cvtModal.isWebp && cvtModal.lossless)
                onValuePreviewed: (v) => cvtModal.quality = Math.round(v)
                onValueStepped: (v) => cvtModal.quality = Math.round(v)
            }

            RowLayout {
                visible: cvtModal.supportsQuality
                Layout.fillWidth: true; spacing: 6

                MOptionChipsRow {
                    model: [75, 85, 90, 95, 100]
                    labelSuffix: "%"
                    itemsEnabled: !(cvtModal.isWebp && cvtModal.lossless)
                    currentValue: (cvtModal.isWebp && cvtModal.lossless) ? -1 : cvtModal.quality
                    onSelected: (v) => cvtModal.quality = Number(v)
                }
                Item { Layout.fillWidth: true }
                MToggleSwitch {
                    visible: cvtModal.isWebp
                    compact: true
                    label: qsTr("无损压缩")
                    labelPosition: "left"
                    checked: cvtModal.lossless
                    onToggled: (next) => cvtModal.lossless = next
                }
            }

            MText {
                visible: !cvtModal.supportsQuality
                Layout.fillWidth: true
                text: cvtModal.losslessHints[cvtModal.targetFormat] || qsTr("GIF 自动转为 256 色输出。")
                color: Theme.textSecondary; fontSize: Theme.fontSizeXs; wrap: true
            }
        }

        // 2. 长边限制与目标色域 / 隐私清洗
        RowLayout {
            Layout.fillWidth: true; spacing: 6
            MText { text: qsTr("尺寸限制"); color: Theme.textSecondary; fontSize: Theme.fontSizeSm }
            Item { Layout.fillWidth: true }
            MOptionChipsRow {
                model: [{ px: 0, label: qsTr("原尺寸") }, { px: 3840, label: "4K" }, { px: 2048, label: "2K" }, { px: 1920, label: "1920px" }, { px: 1024, label: "1024px" }]
                currentValue: cvtModal.maxEdge
                onSelected: (v) => cvtModal.maxEdge = Number(v)
            }
        }

        RowLayout {
            Layout.fillWidth: true; spacing: 6
            MText { text: qsTr("导出色域"); color: Theme.textSecondary; fontSize: Theme.fontSizeSm }
            Item { Layout.fillWidth: true }
            MOptionChipsRow {
                model: [
                    { id: "srgb", label: "sRGB" },
                    { id: "display_p3", label: "Display P3" },
                    { id: "cmyk", label: "CMYK", enabled: cvtModal.supportsCmyk }
                ]
                currentValue: cvtModal.targetColorSpace
                onSelected: (v) => cvtModal.targetColorSpace = String(v)
            }
            MToggleSwitch {
                compact: true
                label: qsTr("移除元数据")
                labelPosition: "left"
                checked: cvtModal.stripMetadata
                onToggled: (next) => cvtModal.stripMetadata = next
            }
        }

        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderDivider }

        // 3. HDR 转 SDR 色调映射控制
        ColumnLayout {
            Layout.fillWidth: true; spacing: 8

            RowLayout {
                Layout.fillWidth: true; spacing: 8
                MText { text: qsTr("HDR 转 SDR"); color: Theme.textPrimary; fontSize: Theme.fontSizeSm; fontWeight: Theme.weightEmphasis }
                MButton { compact: true; variant: "ghost"; /*: 按钮，把「HDR 转 SDR」下面展开的更多选项收起来 */ text: cvtModal.showHdrOptions ? qsTr("收起") : qsTr("更多选项"); onClicked: cvtModal.showHdrOptions = !cvtModal.showHdrOptions }
                Item { Layout.fillWidth: true }
                MToggleSwitch {
                    compact: true
                    checked: cvtModal.hdrToSdr
                    onToggled: (next) => cvtModal.hdrToSdr = next
                }
            }

            ColumnLayout {
                visible: cvtModal.showHdrOptions && cvtModal.hdrToSdr
                Layout.fillWidth: true; spacing: 6

                RowLayout {
                    Layout.fillWidth: true; spacing: 6
                    MText { text: qsTr("映射方式"); color: Theme.textSecondary; fontSize: Theme.fontSizeXs }
                    Item { Layout.fillWidth: true }
                    MOptionChipsRow {
                        model: [{ id: "auto", label: qsTr("自动") }, { id: "agx", label: "AgX" }, { id: "bt2390", label: "BT.2390" }, { id: "aces", label: "ACES" }, { id: "reinhard", label: "Reinhard" }]
                        currentValue: cvtModal.toneMap
                        onSelected: (v) => cvtModal.toneMap = String(v)
                    }
                }

                GlassSliderRow {
                    Layout.fillWidth: true; label: qsTr("曝光补偿 (EV)")
                    valueText: (cvtModal.exposureEv > 0 ? "+" : "") + cvtModal.exposureEv.toFixed(2) + " EV"
                    minValue: -3.0; maxValue: 3.0; stepSize: 0.25; value: cvtModal.exposureEv
                    onValuePreviewed: (v) => cvtModal.exposureEv = Math.round(v * 4) / 4
                }
            }
        }

        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderDivider }

        // 4. 保存方式选择
        ColumnLayout {
            Layout.fillWidth: true; spacing: 8

            RowLayout {
                Layout.fillWidth: true; spacing: 8
                MText { text: qsTr("保存方式"); color: Theme.textPrimary; fontSize: Theme.fontSizeSm; fontWeight: Theme.weightEmphasis }
                Item { Layout.fillWidth: true }
                MOptionChipsRow {
                    model: [
                        { id: "same_dir", label: qsTr("保存到原图目录") },
                        { id: "save_as", label: qsTr("另存为...") },
                        { id: "overwrite", label: qsTr("覆盖原图"), danger: true, enabled: cvtModal.canWrite }
                    ]
                    currentValue: cvtModal.saveMode
                    onSelected: (v) => {
                        const mode = String(v)
                        cvtModal.saveMode = mode
                        cvtModal.validationError = ""
                        if (mode === "save_as" && cvtModal.saveAsDir.trim().length === 0) cvtModal.openSaveAsPicker(false)
                    }
                }
            }

            MText {
                visible: cvtModal.saveMode === "same_dir"; Layout.fillWidth: true
                text: qsTr("保存在原图目录，同名时自动编号，不会覆盖原图。")
                color: Theme.textMuted; fontSize: Theme.fontSizeXs; wrap: true
            }

            ColumnLayout {
                visible: cvtModal.saveMode === "save_as"
                Layout.fillWidth: true; spacing: 6

                RowLayout {
                    Layout.fillWidth: true; spacing: 6
                    Rectangle {
                        Layout.fillWidth: true; implicitHeight: 30; radius: Theme.radiusSm; color: Theme.bgInputFocus
                        border.width: 1; border.color: cvtModal.saveAsDir.length > 0 ? Theme.accent : Theme.borderSubtle
                        MText {
                            anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                            text: cvtModal.saveAsDir.length > 0 ? cvtModal.saveAsDir
                                : (cvtModal.isSingle ? qsTr("未选择保存位置...") : qsTr("未选择目标文件夹..."))
                            color: cvtModal.saveAsDir.length > 0 ? Theme.textPrimary : Theme.textMuted
                            fontSize: Theme.fontSizeXs; elideRight: true
                        }
                    }
                    MButton { visible: cvtModal.isSingle; compact: true; text: qsTr("选文件..."); onClicked: cvtModal.openSaveAsPicker(false) }
                    MButton { compact: true; text: cvtModal.isSingle ? qsTr("选目录...") : qsTr("选择目录..."); onClicked: cvtModal.openSaveFolderOnly() }
                }

                RowLayout {
                    visible: cvtModal.isSingle; Layout.fillWidth: true; spacing: 6
                    MText { text: qsTr("文件名"); color: Theme.textSecondary; fontSize: Theme.fontSizeXs }
                    MTextField {
                        id: customNameInput
                        bgColor: Theme.bgInputFocus
                        fontSize: Theme.fontSizeXs
                        placeholder: cvtModal.originalStem.length > 0 ? qsTr("默认：%1").arg(String(cvtModal.originalStem)) : qsTr("留空保留原文件名")
                        onEdited: (txt) => cvtModal.customFileName = txt
                        Binding {
                            target: customNameInput
                            property: "text"
                            value: cvtModal.customFileName
                            when: !customNameInput.inputFocused
                            restoreMode: Binding.RestoreNone
                        }
                    }
                    MPill { label: "." + cvtModal.targetFileExt; active: false }
                }

                MText {
                    visible: !cvtModal.isSingle; Layout.fillWidth: true
                    text: qsTr("保留各自原文件名，同名时自动编号。")
                    color: Theme.textMuted; fontSize: Theme.fontSizeXs; wrap: true
                }
            }

            MWarningCard {
                visible: cvtModal.saveMode === "overwrite"
                cardPadding: 6
                bullets: [{ text: qsTr("覆盖原图将替换磁盘原文件，下一步需要再次确认。"), danger: true }]
            }
        }

        MText { visible: cvtModal.validationError.length > 0; Layout.fillWidth: true; text: cvtModal.validationError; color: Theme.statusError; fontSize: Theme.fontSizeXs; wrap: true }

        RowLayout {
            Layout.fillWidth: true; spacing: 8
            Item { Layout.fillWidth: true }
            MButton { text: qsTr("取消"); variant: "ghost"; onClicked: cvtModal.open = false }
            MButton {
                enabled: !AssetContextController.busy
                variant: cvtModal.saveMode === "overwrite" ? "danger" : "primary"
                text: cvtModal.saveMode === "overwrite" ? qsTr("下一步")
                    : (cvtModal.saveMode === "save_as" && cvtModal.saveAsDir.length === 0 ? qsTr("选择路径并转换...") : qsTr("开始转换"))
                onClicked: cvtModal.handlePrimaryAction()
            }
        }
    }

    // ═══ 步骤 2：覆盖原图高危二次确认 ═══
    ColumnLayout {
        visible: cvtModal.confirmStep
        Layout.fillWidth: true; spacing: 12

        MWarningCard {
            heading: qsTr("确认覆盖原图文件？")
            bodyText: qsTr("将以 %1 替换以下原图，旧文件会被删除且无法撤销。").arg(String(cvtModal.formatDisplayName(cvtModal.targetFormat)))
            previewHeader: qsTr("将覆盖（共 %n 张）：", "", cvtModal.assetCount)
            previewLines: cvtModal.confirmStep ? cvtModal.affectedPreviewLines() : []
        }

        RowLayout {
            Layout.fillWidth: true; spacing: 8
            Item { Layout.fillWidth: true }
            MButton { text: qsTr("返回"); variant: "ghost"; onClicked: cvtModal.confirmStep = false }
            MButton { enabled: !AssetContextController.busy; text: qsTr("确认覆盖"); variant: "danger"; onClicked: cvtModal.submitConversion(true) }
        }
    }
}
