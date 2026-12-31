// PluginActionDialog.qml — 通用插件动作交互式参数表单与高危二次确认弹窗（Monolith Glass）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import QtQuick.Layouts
import MiaoPic

MModal {
    id: dlgRoot

    property string pluginId: ""
    property string actionId: ""
    property var actionMeta: ({})
    property var assetIds: []
    property string placement: ""
    property var pluginSettings: ({})
    property var formValues: ({})
    property int formVersion: 0
    property bool confirmStep: false
    property string validationError: ""
    property string activePickerKey: ""
    property string activePickerTitle: qsTr("选择目标文件夹")

    readonly property var inputDefs: (actionMeta && actionMeta.inputs) ? actionMeta.inputs : []
    readonly property var confirmRule: (actionMeta && actionMeta.confirmWhen) ? actionMeta.confirmWhen : null
    readonly property int assetCount: assetIds ? assetIds.length : 0
    readonly property bool isStandaloneAction: String((actionMeta && actionMeta.selection) || "").toLowerCase() === "none"
    readonly property bool needsConfirm: matchesConfirmRule(dlgRoot.formVersion)

    title: dlgRoot.confirmStep && dlgRoot.confirmRule && dlgRoot.confirmRule.title
        ? String(dlgRoot.confirmRule.title)
        : (actionMeta && actionMeta.title ? String(actionMeta.title) : qsTr("插件参数设置"))
    dialogWidth: 580

    function openForRequest(pid: string, aid: string, meta: var, ids: var, pl: string, settings: var): void {
        dlgRoot.pluginId = pid; dlgRoot.actionId = aid
        dlgRoot.actionMeta = meta ? meta : ({})
        dlgRoot.assetIds = ids ? ids : []
        dlgRoot.placement = pl
        dlgRoot.pluginSettings = settings ? settings : ({})
        dlgRoot.confirmStep = false; dlgRoot.validationError = ""

        const vals = {}, defs = (meta && meta.inputs) ? meta.inputs : []
        for (let i = 0; i < defs.length; ++i) {
            const d = defs[i], k = String(d.key)
            let v = d.default !== undefined ? d.default : ""
            if (settings) {
                if (k === "format" && settings.defaultFormat !== undefined && aid === "convert-images") v = settings.defaultFormat
                else if (k === "quality" && settings.defaultQuality !== undefined && aid === "convert-images") v = settings.defaultQuality
                else if (k === "toneMap" && settings.defaultToneMap !== undefined) v = settings.defaultToneMap
            }
            vals[k] = v
        }
        dlgRoot.formValues = vals
        dlgRoot.formVersion += 1
        dlgRoot.open = true
    }

    function setFieldValue(key: string, val: var): void {
        const next = Object.assign({}, dlgRoot.formValues)
        next[key] = val
        dlgRoot.formValues = next
        dlgRoot.formVersion += 1
        dlgRoot.validationError = ""
    }

    function isFieldVisible(defObj: var, _ver: int): bool {
        if (!defObj || !defObj.visibleWhen) return true
        const conds = defObj.visibleWhen, keys = Object.keys(conds)
        for (let i = 0; i < keys.length; ++i) {
            const allowed = conds[keys[i]], cur = dlgRoot.formValues[keys[i]]
            const curStr = cur === true ? "true" : (cur === false ? "false" : String(cur !== undefined ? cur : ""))
            if (!Array.isArray(allowed) || allowed.indexOf(curStr) < 0) return false
        }
        return true
    }

    function optionLabel(defObj: var, opt: string): string {
        return (defObj && defObj.optionLabels && defObj.optionLabels[opt]) ? String(defObj.optionLabels[opt]) : opt
    }

    function shortOptionLabel(defObj: var, opt: string): string {
        const full = optionLabel(defObj, opt), idx = full.indexOf("（")
        return idx > 0 ? full.slice(0, idx) : full
    }

    function numberPresets(defObj: var): var {
        const map = { quality: [75, 85, 88, 92, 100], exposureEv: [-1, -0.5, 0, 0.5, 1], maxEdge: [0, 3840, 2048, 1920, 1024] }
        return (defObj && map[String(defObj.key || "")]) ? map[String(defObj.key || "")] : []
    }

    function matchesConfirmRule(_ver: int): bool {
        if (!dlgRoot.confirmRule) return false
        const f = String(dlgRoot.confirmRule.field || "")
        return f.length > 0 && String(dlgRoot.formValues[f] !== undefined ? dlgRoot.formValues[f] : "") === String(dlgRoot.confirmRule.equals || "")
    }

    function affectedPreviewLines(): var {
        const lines = [], targetFmt = dlgRoot.formValues.format ? String(dlgRoot.formValues.format).toUpperCase() : ""
        const limit = Math.min(5, dlgRoot.assetCount)
        for (let i = 0; i < limit; ++i) {
            const m = LibraryController.assetById(String(dlgRoot.assetIds[i]))
            if (m && m.fileName) {
                const ext = m.ext ? String(m.ext).toUpperCase() : ""
                lines.push("• " + String(m.fileName) + (targetFmt.length > 0 ? ("  (" + ext + " → " + targetFmt + ")") : ""))
            }
        }
        if (dlgRoot.assetCount > limit) lines.push(qsTr("• … 以及其余 %n 张图片", "", dlgRoot.assetCount - limit))
        return lines
    }

    function handlePrimaryClick(): void {
        for (let i = 0; i < dlgRoot.inputDefs.length; ++i) {
            const d = dlgRoot.inputDefs[i]
            if (!isFieldVisible(d, dlgRoot.formVersion) || !d.required) continue
            const v = dlgRoot.formValues[String(d.key)]
            if (v === undefined || v === null || String(v).trim().length === 0) {
                dlgRoot.validationError = qsTr("请先填写或选择「%1」").arg(String(d.title))
                return
            }
        }
        if (dlgRoot.needsConfirm) { dlgRoot.confirmStep = true; return }
        submitAction(false)
    }

    function submitAction(confirmed: bool): void {
        const payload = Object.assign({}, dlgRoot.formValues)
        if (confirmed && dlgRoot.confirmRule && dlgRoot.confirmRule.confirmKey) payload[String(dlgRoot.confirmRule.confirmKey)] = true
        const pid = dlgRoot.pluginId, aid = dlgRoot.actionId, ids = dlgRoot.assetIds, pl = dlgRoot.placement
        dlgRoot.open = false; dlgRoot.confirmStep = false
        PluginController.runAction(pid, aid, ids, payload, pl)
    }

    FolderDialog {
        id: folderPicker
        title: dlgRoot.activePickerTitle
        onAccepted: {
            const p = PluginController.urlToLocalPath(selectedFolder)
            if (p.length > 0 && dlgRoot.activePickerKey.length > 0) dlgRoot.setFieldValue(dlgRoot.activePickerKey, p)
        }
    }

    FileDialog {
        id: saveFilePicker
        title: qsTr("另存为目标图片文件")
        fileMode: FileDialog.SaveFile
        //: 保存对话框的文件类型过滤器。括号里的 (*.webp *.jpg …) 是程序解析的匹配规则，必须原样保留，只翻译括号前的名称
        nameFilters: [qsTr("常见图片 (*.webp *.jpg *.jpeg *.png *.bmp *.tiff *.gif *.avif *.ico)"),
            //: 保存对话框的文件类型过滤器。括号里的 (*) 是程序解析的匹配规则，必须原样保留，只翻译括号前的名称
            qsTr("所有文件 (*)")]
        onAccepted: {
            const p = PluginController.urlToLocalPath(selectedFile)
            if (p.length > 0 && dlgRoot.activePickerKey.length > 0) dlgRoot.setFieldValue(dlgRoot.activePickerKey, p)
        }
    }

    // ═══ 步骤 1：参数配置表单 ═══
    ColumnLayout {
        visible: !dlgRoot.confirmStep
        Layout.fillWidth: true; spacing: Theme.spacingMd

        RowLayout {
            Layout.fillWidth: true; spacing: 8
            MPill {
                label: dlgRoot.isStandaloneAction
                    ? (dlgRoot.actionId === "convert-library" ? qsTr("素材库转换") : qsTr("全局工具"))
                    : qsTr("已选 %n 张图片", "", dlgRoot.assetCount)
                active: true
            }
            MText {
                Layout.fillWidth: true
                text: dlgRoot.actionMeta && dlgRoot.actionMeta.description ? String(dlgRoot.actionMeta.description) : ""
                color: Theme.textSecondary; fontSize: Theme.fontSizeXs; elideRight: true
            }
        }

        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderDivider }

        Flickable {
            id: formFlick
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(460, formCol.implicitHeight)
            contentWidth: width; contentHeight: formCol.implicitHeight
            clip: true; boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: MScrollBar {}

            ColumnLayout {
                id: formCol
                width: formFlick.width - 8
                spacing: 12

                Repeater {
                    model: dlgRoot.inputDefs
                    delegate: ColumnLayout {
                        id: fieldItem
                        required property var modelData
                        readonly property string fKey: String(modelData.key)
                        readonly property string fType: String(modelData.type)
                        readonly property var curVal: dlgRoot.formVersion >= 0 ? dlgRoot.formValues[fKey] : undefined

                        visible: dlgRoot.isFieldVisible(modelData, dlgRoot.formVersion)
                        Layout.fillWidth: true; spacing: 5

                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            MText { text: String(fieldItem.modelData.title); color: Theme.textPrimary; fontSize: Theme.fontSizeSm; fontWeight: Theme.weightEmphasis }
                            MText {
                                visible: fieldItem.fType === "select"; Layout.fillWidth: true
                                text: dlgRoot.optionLabel(fieldItem.modelData, String(fieldItem.curVal !== undefined ? fieldItem.curVal : ""))
                                color: Theme.textMuted; fontSize: Theme.fontSizeXs; elideRight: true
                            }
                            Item { Layout.fillWidth: fieldItem.fType !== "select" }
                            MToggleSwitch {
                                visible: fieldItem.fType === "boolean"
                                compact: true
                                checked: Boolean(fieldItem.curVal)
                                onToggled: (next) => dlgRoot.setFieldValue(fieldItem.fKey, next)
                            }
                        }

                        MText {
                            visible: Boolean(fieldItem.modelData.description && String(fieldItem.modelData.description).length > 0)
                            Layout.fillWidth: true; text: fieldItem.modelData.description ? String(fieldItem.modelData.description) : ""
                            color: Theme.textMuted; fontSize: Theme.fontSizeXs; wrap: true
                        }

                        Flow {
                            visible: fieldItem.fType === "select"
                            Layout.fillWidth: true; spacing: 6
                            Repeater {
                                model: (fieldItem.fType === "select" && fieldItem.modelData.options) ? fieldItem.modelData.options : []
                                delegate: MButton {
                                    id: optBtn
                                    required property var modelData
                                    readonly property string optVal: String(modelData)
                                    readonly property bool isDangerOpt: Boolean(dlgRoot.confirmRule && String(dlgRoot.confirmRule.field) === fieldItem.fKey && String(dlgRoot.confirmRule.equals) === optVal)
                                    readonly property bool isSelected: String(fieldItem.curVal !== undefined ? fieldItem.curVal : "") === optVal
                                    compact: true; pill: true; active: isSelected; variant: (isDangerOpt && isSelected) ? "danger" : "default"
                                    text: dlgRoot.shortOptionLabel(fieldItem.modelData, optVal)
                                    onClicked: dlgRoot.setFieldValue(fieldItem.fKey, optVal)
                                }
                            }
                        }

                        RowLayout {
                            visible: fieldItem.fType === "number"
                            Layout.fillWidth: true; spacing: 6

                            MTextField {
                                id: numInput
                                Layout.fillWidth: false; Layout.preferredWidth: 84; fieldHeight: 28
                                bgColor: Theme.bgInputFocus; monospace: true
                                text: fieldItem.curVal !== undefined ? String(fieldItem.curVal) : "0"
                                onEditingFinished: {
                                    let n = Number(numInput.text)
                                    if (isNaN(n)) n = Number(fieldItem.modelData.default || 0)
                                    if (fieldItem.modelData.min !== undefined) n = Math.max(Number(fieldItem.modelData.min), n)
                                    if (fieldItem.modelData.max !== undefined) n = Math.min(Number(fieldItem.modelData.max), n)
                                    dlgRoot.setFieldValue(fieldItem.fKey, n)
                                }
                            }

                            Repeater {
                                model: fieldItem.fType === "number" ? dlgRoot.numberPresets(fieldItem.modelData) : []
                                delegate: MButton {
                                    id: presetBtn
                                    required property var modelData
                                    readonly property real pVal: Number(modelData)
                                    compact: true; pill: true; active: Math.abs(Number(fieldItem.curVal || 0) - pVal) < 0.001
                                    //: 「最长边」数值预设里的一项，表示不缩放、保持图片原始尺寸
                                    text: (fieldItem.fKey === "maxEdge" && pVal === 0) ? qsTr("原尺寸") : (fieldItem.fKey === "exposureEv" && pVal > 0 ? ("+" + pVal) : String(pVal))
                                    onClicked: dlgRoot.setFieldValue(fieldItem.fKey, pVal)
                                }
                            }
                            Item { Layout.fillWidth: true }
                        }

                        MTextField {
                            visible: fieldItem.fType === "string"
                            bgColor: Theme.bgInputFocus
                            text: fieldItem.curVal !== undefined ? String(fieldItem.curVal) : ""
                            onEdited: (txt) => dlgRoot.setFieldValue(fieldItem.fKey, txt)
                        }

                        RowLayout {
                            visible: fieldItem.fType === "folder" || fieldItem.fType === "saveFile"
                            Layout.fillWidth: true; spacing: 6
                            MTextField {
                                id: pathInput
                                Layout.fillWidth: true
                                fieldHeight: 30
                                bgColor: Theme.bgInputFocus
                                fontSize: Theme.fontSizeXs
                                monospace: true
                                placeholder: (dlgRoot.assetCount === 1 && fieldItem.fType === "saveFile")
                                    ? qsTr("选择或输入保存路径...")
                                    : qsTr("请选择「%1」...").arg(String(fieldItem.modelData.title))
                                text: fieldItem.curVal !== undefined ? String(fieldItem.curVal) : ""
                                onEdited: (txt) => dlgRoot.setFieldValue(fieldItem.fKey, txt)
                            }
                            MButton {
                                visible: fieldItem.fType === "saveFile" && dlgRoot.assetCount === 1
                                compact: true; text: qsTr("选文件…")
                                onClicked: { dlgRoot.activePickerKey = fieldItem.fKey; saveFilePicker.open() }
                            }
                            MButton {
                                compact: true; text: qsTr("选目录…")
                                onClicked: {
                                    dlgRoot.activePickerKey = fieldItem.fKey
                                    dlgRoot.activePickerTitle = String(fieldItem.modelData.title || qsTr("选择文件夹"))
                                    folderPicker.open()
                                }
                            }
                        }
                    }
                }
            }
        }

        MWarningCard {
            visible: dlgRoot.needsConfirm; cardPadding: 7
            bullets: [{ text: qsTr("已选择「覆盖原图」，下一步需要再次确认。"), danger: true }]
        }

        MText { visible: dlgRoot.validationError.length > 0; Layout.fillWidth: true; text: dlgRoot.validationError; color: Theme.statusError; fontSize: Theme.fontSizeXs; wrap: true }

        RowLayout {
            Layout.fillWidth: true; spacing: 8
            Item { Layout.fillWidth: true }
            MButton { text: qsTr("取消"); variant: "ghost"; onClicked: dlgRoot.open = false }
            MButton {
                text: dlgRoot.needsConfirm ? qsTr("下一步") : (dlgRoot.actionId === "convert-library" ? qsTr("开始转换") : qsTr("开始执行"))
                variant: dlgRoot.needsConfirm ? "danger" : "primary"
                onClicked: dlgRoot.handlePrimaryClick()
            }
        }
    }

    // ═══ 步骤 2：高危操作二次确认视图 ═══
    ColumnLayout {
        visible: dlgRoot.confirmStep
        Layout.fillWidth: true; spacing: 12

        MWarningCard {
            heading: dlgRoot.confirmRule && dlgRoot.confirmRule.title ? String(dlgRoot.confirmRule.title) : qsTr("确认执行")
            bodyText: dlgRoot.confirmRule && dlgRoot.confirmRule.message ? String(dlgRoot.confirmRule.message) : qsTr("此操作将直接修改磁盘原文件且无法撤销。")
            previewHeader: qsTr("将影响（共 %n 张）：", "", dlgRoot.assetCount)
            previewLines: dlgRoot.confirmStep ? dlgRoot.affectedPreviewLines() : []
        }

        RowLayout {
            Layout.fillWidth: true; spacing: 8
            Item { Layout.fillWidth: true }
            MButton { text: qsTr("返回"); variant: "ghost"; onClicked: dlgRoot.confirmStep = false }
            MButton {
                text: dlgRoot.confirmRule && dlgRoot.confirmRule.confirmButton ? String(dlgRoot.confirmRule.confirmButton) : qsTr("确认覆盖")
                variant: "danger"
                onClicked: dlgRoot.submitAction(true)
            }
        }
    }
}
