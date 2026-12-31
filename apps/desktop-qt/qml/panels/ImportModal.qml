pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Dialogs
import QtQuick.Layouts
import MiaoPic

MModal {
    id: importModal

    property string manualEaglePath: ""
    property string manualLibraryDir: ""

    title: qsTr("导入素材")
    dialogWidth: 520

    onOpenChanged: if (!open) { manualEaglePath = ""; eagleInput.text = "" }

    FolderDialog {
        id: eagleFolderDialog
        title: qsTr("选择 Eagle 素材库 (*.library)")
        onAccepted: {
            const path = LibraryController.urlToLocalPath(eagleFolderDialog.selectedFolder)
            importModal.manualEaglePath = path
            eagleInput.text = path
            ImportController.importEagleLibrary(path)
            importModal.closed()
        }
    }

    FolderDialog {
        id: importDirDialog
        title: qsTr("选择要导入的文件夹")
        onAccepted: { ImportController.importPaths([LibraryController.urlToLocalPath(importDirDialog.selectedFolder)]); importModal.closed() }
    }

    FileDialog {
        id: importFilesDialog
        title: qsTr("选择要导入的文件")
        fileMode: FileDialog.OpenFiles
        nameFilters: [
            qsTr("全部支持图像与设计/工程格式 (%1)").arg("*.png *.apng *.jpg *.jpeg *.uhdr *.webp *.gif *.bmp *.ico *.qoi *.tiff *.tif *.svg *.psd *.psb *.pdf *.ai *.eps *.sketch *.fig *.afdesign *.afphoto *.afpub *.blend *.c4d *.kra *.ora *.exr *.hdr *.pic *.rgbe *.jxr *.wdp *.hdp *.avif *.heic *.heif *.hif *.jxl *.dng *.cr2 *.cr3 *.nef *.nrw *.arw *.raf *.orf *.rw2 *.pef *.srw *.3fr *.iiq *.raw"),
            qsTr("设计矢量与工程包 (%1)").arg("*.psd *.psb *.pdf *.ai *.eps *.svg *.sketch *.fig *.afdesign *.afphoto *.afpub *.blend *.c4d *.kra *.ora"),
            qsTr("HDR 与相机 RAW (%1)").arg("*.exr *.hdr *.pic *.rgbe *.jxr *.wdp *.hdp *.avif *.heic *.heif *.hif *.jxl *.uhdr *.tif *.tiff *.png *.dng *.cr2 *.cr3 *.nef *.arw *.raf *.orf *.rw2 *.pef *.raw"),
            qsTr("所有文件 (*)")
        ]
        onAccepted: { ImportController.importUrls(importFilesDialog.selectedFiles); importModal.closed() }
    }

    FileDialog {
        id: importPackDialog
        title: qsTr("选择 MiaoPic 素材包 (.miaopack)")
        fileMode: FileDialog.OpenFile
        nameFilters: [qsTr("MiaoPic 素材包 (*.miaopack)"), qsTr("所有文件 (*)")]
        onAccepted: { ImportController.importMiaoPack(importPackDialog.selectedFile.toString(), ""); importModal.closed() }
    }

    FolderDialog {
        id: switchLibDialog
        title: qsTr("选择或新建 MiaoPic 素材库目录")
        onAccepted: {
            const dir = LibraryController.urlToLocalPath(switchLibDialog.selectedFolder)
            importModal.manualLibraryDir = dir
            LibraryController.openLibraryDir(dir)
            importModal.closed()
        }
    }

    MText { text: qsTr("当前素材库"); color: Theme.textEmphasis; fontSize: Theme.fontSizeXs; fontWeight: Theme.weightEmphasis }

    MSettingsRow {
        surfaceCard: true
        showDivider: false
        cardColor: Theme.bgSurfaceSubtle
        title: LibraryController.readOnly ? qsTr("%1（只读）").arg(String(LibraryController.libraryName)) : LibraryController.libraryName
        titleColor: Theme.textPrimary
        titleBold: true
        description: LibraryController.currentDbPath
        MButton { text: qsTr("切换 / 新建库..."); compact: true; onClicked: switchLibDialog.open() }
    }

    Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderDivider }

    MText { text: qsTr("导入 Eagle 库"); color: Theme.textSecondary; fontSize: Theme.fontSizeXs; fontWeight: Theme.weightEmphasis }

    RowLayout {
        Layout.fillWidth: true; spacing: 8

        MTextField {
            id: eagleInput
            monospace: true
            fontSize: Theme.fontSizeXs
            textColor: Theme.textBody
            placeholder: qsTr(".library 目录路径…")
            onEdited: (txt) => importModal.manualEaglePath = txt
            Binding { target: eagleInput; property: "text"; value: importModal.manualEaglePath; when: !eagleInput.inputFocused; restoreMode: Binding.RestoreNone }
        }
        MButton { text: qsTr("浏览…"); compact: true; pill: true; enabled: !LibraryController.readOnly && !ImportController.importing; onClicked: eagleFolderDialog.open() }
        MButton {
            text: qsTr("导入"); compact: true; pill: true; variant: "primary"
            enabled: !LibraryController.readOnly && !ImportController.importing && importModal.manualEaglePath.trim().length > 0
            onClicked: { ImportController.importEagleLibrary(importModal.manualEaglePath); importModal.closed() }
        }
    }

    Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderDivider }

    RowLayout {
        Layout.fillWidth: true; spacing: 8
        MText { text: qsTr("导入方式"); color: Theme.textSecondary; fontSize: Theme.fontSizeXs; fontWeight: Theme.weightEmphasis }
        Item { Layout.fillWidth: true }
        MPill {
            visible: LibraryController.libraryKind.length > 0
            active: true
            label: LibraryController.libraryKind === "nas_shared"
                ? qsTr("NAS 共享模式（写入共享目录并同步）")
                : (LibraryController.libraryKind === "indexed"
                    ? qsTr("索引库模式（原位索引 / 归入目标目录）")
                    : qsTr("托管复制（复制到本素材库目录）"))
        }
        MOptionChipsRow {
            visible: LibraryController.libraryKind.length === 0
            model: [{ id: "managed", label: qsTr("托管复制") }, { id: "indexed", label: qsTr("本地索引") }]
            currentValue: ImportController.importMode
            onSelected: (v) => { ImportController.importMode = String(v) }
        }
    }

    RowLayout {
        Layout.fillWidth: true; spacing: 8
        MButton { Layout.fillWidth: true; text: qsTr("选择文件…"); compact: true; pill: true; enabled: !LibraryController.readOnly && !ImportController.importing; onClicked: importFilesDialog.open() }
        MButton { Layout.fillWidth: true; text: qsTr("选择文件夹…"); compact: true; pill: true; enabled: !LibraryController.readOnly && !ImportController.importing; onClicked: importDirDialog.open() }
        MButton { Layout.fillWidth: true; text: qsTr("导入素材包…"); compact: true; pill: true; enabled: !LibraryController.readOnly && !ImportController.importing; onClicked: importPackDialog.open() }
        MButton {
            Layout.fillWidth: true; text: qsTr("粘贴 (Ctrl+V)"); compact: true; pill: true
            enabled: !LibraryController.readOnly && !ImportController.importing
            onClicked: { ImportController.pasteFromClipboard(); importModal.closed() }
        }
    }
}
