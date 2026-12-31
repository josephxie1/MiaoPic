// BatchExportModal.qml — MiaoPic v3 Rust 并行批量转码、缩放与模板重命名导出工作室
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Dialogs
import QtQuick.Layouts
import MiaoPic

MModal {
    id: expModal

    title: qsTr("批量导出")
    dialogWidth: 540

    property var pendingAssetIds: []
    property string destDir: ""
    property string targetFormat: "webp"
    property int quality: 90
    property int maxEdge: 0
    property string renamePattern: "{name}"

    function openForAssets(ids: var): void {
        if (!ids || ids.length === 0) { AppShellController.showToast(qsTr("请先选择要导出的素材"), "info"); return }
        expModal.pendingAssetIds = ids
        expModal.open = true
    }

    function previewFileName(): string {
        const ext = expModal.targetFormat === "original" ? "png" : expModal.targetFormat
        const pat = expModal.renamePattern.trim().length > 0 ? expModal.renamePattern.trim() : "{name}"
        const stem = pat.replace(/\{name\}/g, "concept_art").replace(/\{w\}/g, "3840").replace(/\{h\}/g, "2160")
            .replace(/\{index\}/g, "001").replace(/\{ext\}/g, ext)
        const suffix = "." + ext
        return stem.toLowerCase().endsWith(suffix.toLowerCase()) ? stem : (stem + suffix)
    }

    FolderDialog {
        id: destPicker
        title: qsTr("选择导出目录")
        onAccepted: expModal.destDir = StudioController.urlToLocalPath(selectedFolder)
    }

    // 1. 待导出数量与目标目录
    RowLayout {
        Layout.fillWidth: true; spacing: 8
        MPill { label: qsTr("待导出 %n 项", "", expModal.pendingAssetIds ? expModal.pendingAssetIds.length : 0); active: true }
        MText {
            Layout.fillWidth: true
            text: expModal.destDir.length > 0 ? expModal.destDir : qsTr("请选择导出目录...")
            color: expModal.destDir.length > 0 ? Theme.textPrimary : Theme.textMuted
            fontSize: Theme.fontSizeXs; elideRight: true
        }
        MButton { text: qsTr("选择目录..."); compact: true; onClicked: destPicker.open() }
    }

    Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderSubtle }

    // 2. 输出格式
    RowLayout {
        Layout.fillWidth: true; spacing: 8
        MText { text: qsTr("输出格式"); color: Theme.textSecondary; fontSize: Theme.fontSizeSm }
        Item { Layout.fillWidth: true }
        MOptionChipsRow {
            model: [{ id: "original", label: qsTr("原格式") }, { id: "webp", label: "WebP" }, { id: "png", label: "PNG" }, { id: "jpg", label: "JPEG" }]
            currentValue: expModal.targetFormat
            onSelected: (v) => expModal.targetFormat = String(v)
        }
    }

    // 3. 长边缩放（Lanczos3）
    RowLayout {
        Layout.fillWidth: true; spacing: 8
        MText { text: qsTr("尺寸限制"); color: Theme.textSecondary; fontSize: Theme.fontSizeSm }
        Item { Layout.fillWidth: true }
        MOptionChipsRow {
            model: [{ px: 0, label: qsTr("原尺寸") }, { px: 3840, label: "4K" }, { px: 2048, label: "2K" }, { px: 1920, label: "1920px" }, { px: 1024, label: "1024px" }]
            currentValue: expModal.maxEdge
            onSelected: (v) => expModal.maxEdge = Number(v)
        }
    }

    // 4. 压缩质量（JPG / WebP）
    RowLayout {
        visible: expModal.targetFormat === "webp" || expModal.targetFormat === "jpg"
        Layout.fillWidth: true; spacing: 8
        MText { text: qsTr("编码质量"); color: Theme.textSecondary; fontSize: Theme.fontSizeSm }
        Item { Layout.fillWidth: true }
        MOptionChipsRow {
            model: [75, 85, 90, 96, 100]
            labelSuffix: "%"
            currentValue: expModal.quality
            onSelected: (v) => expModal.quality = Number(v)
        }
    }

    // 5. 命名模板与实时预览
    ColumnLayout {
        Layout.fillWidth: true; spacing: 6

        RowLayout {
            Layout.fillWidth: true; spacing: 6
            MText { text: qsTr("命名模板"); color: Theme.textSecondary; fontSize: Theme.fontSizeSm }
            Item { Layout.fillWidth: true }
            MOptionChipsRow {
                model: ["{name}", "{name}_{w}x{h}", "{index}_{name}"]
                buttonVariant: "ghost"
                onSelected: (v) => expModal.renamePattern = String(v)
            }
        }

        MTextField {
            id: patternInput
            fieldHeight: 32
            bgColor: Theme.bgInputFocus
            borderColor: Theme.borderStrong
            textColor: Theme.textBody
            monospace: true
            fontSize: Theme.fontSizeXs
            onEdited: (txt) => expModal.renamePattern = txt

            Binding {
                target: patternInput
                property: "text"
                value: expModal.renamePattern
                when: !patternInput.inputFocused
                restoreMode: Binding.RestoreNone
            }
        }

        MText {
            Layout.fillWidth: true
            text: expModal.previewFileName()
            color: Theme.textMuted; fontFamily: Theme.fontMono; fontSize: Theme.fontSizeXs; elideRight: true
        }
    }

    Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderSubtle }

    RowLayout {
        Layout.fillWidth: true; spacing: 8
        MText { Layout.fillWidth: true; text: StudioController.lastExportSummary; color: Theme.textSecondary; fontSize: Theme.fontSizeXs; elideRight: true }
        MButton { text: qsTr("取消"); compact: true; pill: true; variant: "ghost"; onClicked: expModal.closed() }
        MButton {
            text: StudioController.exportRunning ? qsTr("导出中…") : qsTr("开始导出")
            compact: true; pill: true; variant: "primary"
            enabled: !StudioController.exportRunning && expModal.destDir.length > 0 && expModal.pendingAssetIds.length > 0
            onClicked: StudioController.runBatchExport(
                expModal.pendingAssetIds, expModal.destDir, expModal.targetFormat,
                expModal.quality, expModal.maxEdge, expModal.renamePattern
            )
        }
    }
}
