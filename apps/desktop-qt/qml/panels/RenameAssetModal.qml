pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

MModal {
    id: renameModal

    property var pendingAssetIds: []
    property string singleOldName: ""
    readonly property bool isBatch: pendingAssetIds && pendingAssetIds.length > 1

    function openForAssets(ids: var): void {
        if (!ids || ids.length === 0) return
        renameModal.pendingAssetIds = ids
        if (ids.length === 1) {
            const m = LibraryController.assetById(ids[0])
            renameModal.singleOldName = m && m.fileName ? String(m.fileName) : ""
            const dot = renameModal.singleOldName.lastIndexOf(".")
            nameInput.text = dot > 0 ? renameModal.singleOldName.slice(0, dot) : renameModal.singleOldName
        } else {
            renameModal.singleOldName = ""
            nameInput.text = "{name}_{nn}"
        }
        startInput.text = "1"
        renameModal.open = true
        nameInput.forceInputFocus()
        nameInput.selectAll()
    }

    function previewLine(idx: int): string {
        if (!pendingAssetIds || idx >= pendingAssetIds.length) return ""
        const m = LibraryController.assetById(pendingAssetIds[idx])
        const oldName = m && m.fileName ? String(m.fileName) : ("item_" + idx)
        const dot = oldName.lastIndexOf(".")
        const stem = dot > 0 ? oldName.slice(0, dot) : oldName
        const ext = dot > 0 ? oldName.slice(dot) : ""
        const n = Math.max(1, parseInt(startInput.text) || 1) + idx
        const n2 = String(n).padStart(2, "0"), n3 = String(n).padStart(3, "0")
        const pat = nameInput.text.trim() || "{name}_{nn}"
        let out = pat.replace(/\{nnn\}/g, n3).replace(/\{nn\}/g, n2).replace(/\{n\}/g, String(n)).replace(/\{name\}/g, stem)
        if (pat.indexOf("{n") < 0) out += "_" + n2
        return oldName + "  →  " + out + ext
    }

    function submit(): void {
        const val = nameInput.text.trim()
        if (val.length === 0) return
        if (renameModal.isBatch) AssetContextController.renameBatch(renameModal.pendingAssetIds, val, Math.max(1, parseInt(startInput.text) || 1))
        else if (renameModal.pendingAssetIds.length === 1) AssetContextController.renameSingle(renameModal.pendingAssetIds[0], val)
        renameModal.open = false
        renameModal.closed()
    }

    title: renameModal.isBatch ? qsTr("批量重命名（%n 项）", "", renameModal.pendingAssetIds.length) : qsTr("重命名素材")
    dialogWidth: 440

    ColumnLayout {
        Layout.fillWidth: true; spacing: 8

        MText {
            Layout.fillWidth: true
            text: renameModal.isBatch
                //: {name}、{n}、{nn}、{nnn} 是程序识别的重命名模板占位符，译文里必须原样保留
                ? qsTr("模板（{name} 原名，{n}/{nn}/{nnn} 序号，保留后缀）")
                : qsTr("原名：%1（保留后缀可省略扩展名）").arg(String(renameModal.singleOldName))
            color: Theme.textSecondary; fontSize: Theme.fontSizeXs; elideRight: true
        }

        RowLayout {
            Layout.fillWidth: true; spacing: 8
            MTextField { id: nameInput; monospace: true; onAccepted: renameModal.submit() }
            MTextField {
                id: startInput
                visible: renameModal.isBatch
                Layout.fillWidth: false; Layout.preferredWidth: 82
                monospace: true; text: "1"; /*: 批量重命名时序号从几开始的输入框占位提示 */ placeholder: qsTr("起始号")
                validator: IntValidator { bottom: 1; top: 99999 }
                onAccepted: renameModal.submit()
            }
        }

        Rectangle {
            visible: renameModal.isBatch
            Layout.fillWidth: true
            implicitHeight: prevCol.implicitHeight + 12
            radius: Theme.radiusSm; color: Theme.bgCanvas; border.width: 1; border.color: Theme.borderDivider

            ColumnLayout {
                id: prevCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 }
                spacing: 3
                MText { text: qsTr("预览（前 3 项）："); color: Theme.textMuted; fontSize: Theme.fontSizeXs }
                Repeater {
                    model: Math.min(3, renameModal.pendingAssetIds ? renameModal.pendingAssetIds.length : 0)
                    delegate: MText {
                        id: pl
                        required property int index
                        Layout.fillWidth: true; text: renameModal.previewLine(pl.index)
                        color: Theme.textSecondary; fontFamily: Theme.fontMono; tabularNums: true; fontSize: Theme.fontSizeXs; elideRight: true
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true; Layout.topMargin: 4; spacing: 8
            Item { Layout.fillWidth: true }
            MButton { text: qsTr("取消"); compact: true; pill: true; variant: "ghost"; onClicked: { renameModal.open = false; renameModal.closed() } }
            MButton { text: qsTr("重命名"); compact: true; pill: true; variant: "primary"; enabled: nameInput.text.trim().length > 0; onClicked: renameModal.submit() }
        }
    }
}
