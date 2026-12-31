// InspectorAiMetaPanel.qml — 内置检查器：结构化 AI 参数、正/负向提示词、LoRA、C2PA 版权溯源与工作流复制
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import MiaoPic

ColumnLayout {
    id: panelRoot

    property string assetId: ""
    property var aiMeta: null
    property var stackInfo: null
    property bool readOnly: false

    readonly property bool hasAiMeta: panelRoot.aiMeta !== null && panelRoot.aiMeta !== undefined
    readonly property string provenance: hasAiMeta && panelRoot.aiMeta.provenanceType ? String(panelRoot.aiMeta.provenanceType) : "unknown"
    readonly property string generator: hasAiMeta && panelRoot.aiMeta.generator ? String(panelRoot.aiMeta.generator) : ""
    readonly property string baseModel: hasAiMeta && panelRoot.aiMeta.baseModel ? String(panelRoot.aiMeta.baseModel) : ""
    readonly property string modelHash: hasAiMeta && panelRoot.aiMeta.modelHash ? String(panelRoot.aiMeta.modelHash) : ""
    readonly property string positivePrompt: hasAiMeta && panelRoot.aiMeta.positivePrompt ? String(panelRoot.aiMeta.positivePrompt) : ""
    readonly property string negativePrompt: hasAiMeta && panelRoot.aiMeta.negativePrompt ? String(panelRoot.aiMeta.negativePrompt) : ""
    readonly property string sampler: hasAiMeta && panelRoot.aiMeta.sampler ? String(panelRoot.aiMeta.sampler) : ""
    readonly property string scheduler: hasAiMeta && panelRoot.aiMeta.scheduler ? String(panelRoot.aiMeta.scheduler) : ""
    readonly property var stepsVal: hasAiMeta && panelRoot.aiMeta ? panelRoot.aiMeta.steps : null
    readonly property bool hasSteps: stepsVal !== null && stepsVal !== undefined
    readonly property var cfgVal: hasAiMeta && panelRoot.aiMeta ? panelRoot.aiMeta.cfgScale : null
    readonly property bool hasCfg: cfgVal !== null && cfgVal !== undefined
    readonly property var clipSkipVal: hasAiMeta && panelRoot.aiMeta ? panelRoot.aiMeta.clipSkip : null
    readonly property bool hasClipSkip: clipSkipVal !== null && clipSkipVal !== undefined
    readonly property string vae: hasAiMeta && panelRoot.aiMeta.vae ? String(panelRoot.aiMeta.vae) : ""
    readonly property string seed: hasAiMeta && panelRoot.aiMeta.seed ? String(panelRoot.aiMeta.seed) : ""
    readonly property string rawWorkflowJson: hasAiMeta && panelRoot.aiMeta.rawWorkflowJson ? String(panelRoot.aiMeta.rawWorkflowJson) : ""
    readonly property string extraParamsJson: hasAiMeta && panelRoot.aiMeta.extraParamsJson ? String(panelRoot.aiMeta.extraParamsJson) : ""
    readonly property string ocrText: hasAiMeta && panelRoot.aiMeta.ocrText ? String(panelRoot.aiMeta.ocrText) : ""
    readonly property var loras: (hasAiMeta && panelRoot.aiMeta.loras) ? panelRoot.aiMeta.loras : []
    readonly property string c2paRaw: hasAiMeta && panelRoot.aiMeta.c2paJson ? String(panelRoot.aiMeta.c2paJson) : ""
    readonly property bool hasStack: panelRoot.stackInfo !== null && panelRoot.stackInfo !== undefined && Number(panelRoot.stackInfo.itemCount || 0) > 1
    readonly property bool hasAiFields: panelRoot.generator.length > 0 || panelRoot.baseModel.length > 0
        || panelRoot.sampler.length > 0 || panelRoot.scheduler.length > 0 || panelRoot.hasSteps
        || panelRoot.hasCfg || panelRoot.hasClipSkip || panelRoot.vae.length > 0
        || panelRoot.seed.length > 0 || panelRoot.positivePrompt.length > 0
        || panelRoot.negativePrompt.length > 0 || panelRoot.loras.length > 0

    readonly property var provenanceOptions: [
        //: 素材版权 / 来源标记的选项：还没有标记来源
        { id: "unknown", label: qsTr("未标记") },
        { id: "ai_generated", label: qsTr("AI 生成") },
        //: 素材版权 / 来源标记的选项（original_commercial）：可商用的原始素材
        { id: "original_commercial", label: qsTr("商用原片") },
        //: 素材版权 / 来源标记的选项（reference_only）：只能当参考，不能直接商用
        { id: "reference_only", label: qsTr("仅参考") }
    ]

    function parseC2paSummary(): string {
        if (panelRoot.c2paRaw.length === 0) return ""
        try {
            const obj = JSON.parse(panelRoot.c2paRaw)
            const parts = []
            if (obj.claimGenerator) parts.push(String(obj.claimGenerator))
            if (obj.digitalSourceType) parts.push(String(obj.digitalSourceType))
            return parts.length > 0 ? parts.join(" · ") : qsTr("含 C2PA 内容凭证")
        } catch (e) {
            return qsTr("含 C2PA 内容凭证")
        }
    }

    function extraParamsSummary(): string {
        const items = []
        if (panelRoot.modelHash.length > 0) items.push("Hash: " + panelRoot.modelHash)
        if (panelRoot.extraParamsJson.length > 0) {
            try {
                const obj = JSON.parse(panelRoot.extraParamsJson)
                if (obj.size) items.push("Size: " + String(obj.size))
                if (obj.denoising) items.push("Denoising: " + String(obj.denoising))
                if (obj.hiresUpscale) items.push("Hires: " + String(obj.hiresUpscale) + "x")
                if (obj.hiresUpscaler) items.push("Upscaler: " + String(obj.hiresUpscaler))
                if (obj.hiresSteps) items.push("Hires steps: " + String(obj.hiresSteps))
                if (obj.distilledCfg) items.push("Distilled CFG: " + String(obj.distilledCfg))
                if (obj.ar) items.push("AR: " + String(obj.ar))
                if (obj.stylize) items.push("Stylize: " + String(obj.stylize))
                if (obj.chaos) items.push("Chaos: " + String(obj.chaos))
                if (obj.style) items.push("Style: " + String(obj.style))
                if (obj.quality) items.push("Quality: " + String(obj.quality))
                if (obj.version) items.push("Ver: " + String(obj.version))
            } catch (e) {}
        }
        return items.join(" · ")
    }

    function formatAllAiParams(): string {
        const lines = []
        if (panelRoot.positivePrompt.length > 0) lines.push(panelRoot.positivePrompt)
        if (panelRoot.negativePrompt.length > 0) lines.push("Negative prompt: " + panelRoot.negativePrompt)
        const kv = []
        if (panelRoot.hasSteps) kv.push("Steps: " + String(panelRoot.stepsVal))
        if (panelRoot.sampler.length > 0) kv.push("Sampler: " + panelRoot.sampler)
        if (panelRoot.scheduler.length > 0) kv.push("Schedule type: " + panelRoot.scheduler)
        if (panelRoot.hasCfg) kv.push("CFG scale: " + String(panelRoot.cfgVal))
        if (panelRoot.seed.length > 0) kv.push("Seed: " + panelRoot.seed)
        if (panelRoot.baseModel.length > 0) kv.push("Model: " + panelRoot.baseModel)
        if (panelRoot.modelHash.length > 0) kv.push("Model hash: " + panelRoot.modelHash)
        if (panelRoot.hasClipSkip) kv.push("Clip skip: " + String(panelRoot.clipSkipVal))
        if (panelRoot.vae.length > 0) kv.push("VAE: " + panelRoot.vae)
        if (panelRoot.loras.length > 0) {
            kv.push("LoRA: " + panelRoot.loras.map((l) => String(l.name) + ":" + Number(l.weight || 1).toFixed(2)).join(", "))
        }
        if (kv.length > 0) lines.push(kv.join(", "))
        return lines.join("\n")
    }

    Layout.fillWidth: true
    Layout.minimumWidth: 0
    spacing: 10

    // 素材叠放卡片（当素材属于某叠时置顶展示）
    Rectangle {
        visible: panelRoot.hasStack
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        implicitHeight: stackRow.implicitHeight + 14
        radius: Theme.radiusSm
        color: Theme.accentSoft
        border.width: 1
        border.color: Theme.accentRing

        RowLayout {
            id: stackRow
            anchors { fill: parent; margins: 7 }
            spacing: 6
            ColumnLayout {
                Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 2
                MText {
                    Layout.fillWidth: true; elideRight: true
                    text: (panelRoot.stackInfo && panelRoot.stackInfo.kind === "lineage" ? qsTr("衍生血缘叠") : qsTr("素材叠"))
                        + " · " + qsTr("%n 项", "", Number(panelRoot.stackInfo ? panelRoot.stackInfo.itemCount : 0))
                    color: Theme.accentText; fontSize: Theme.fontSizeXs; fontWeight: Theme.weightEmphasis
                }
                MText {
                    visible: Boolean(panelRoot.stackInfo && panelRoot.stackInfo.title && String(panelRoot.stackInfo.title).length > 0)
                    Layout.fillWidth: true; elideRight: true
                    text: panelRoot.stackInfo ? String(panelRoot.stackInfo.title || "") : ""
                    color: Theme.textSecondary; fontSize: Theme.fontSizeXs
                }
            }
            MButton {
                text: qsTr("展开叠放"); compact: true; variant: "primary"
                onClicked: if (panelRoot.stackInfo && panelRoot.stackInfo.id) AiMcpController.openStackDrawer(String(panelRoot.stackInfo.id))
            }
        }
    }

    // 标题行 + 内置 EXIF/AI 重新解析按钮
    RowLayout {
        Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 6
        MText {
            Layout.fillWidth: true; Layout.minimumWidth: 0; elideRight: true
            text: qsTr("AI 与溯源")
            color: Theme.textSecondary; fontSize: Theme.fontSizeXs; fontWeight: Theme.weightEmphasis
        }
        MButton {
            text: AiMcpController.aiMetaRescanning ? qsTr("解析中…") : qsTr("重新解析")
            compact: true; pill: true; variant: "ghost"
            enabled: !panelRoot.readOnly && !AiMcpController.aiMetaRescanning && panelRoot.assetId.length > 0
            onClicked: AiMcpController.rescanAiMetadata([panelRoot.assetId])
        }
    }

    // 版权/来源快捷切换胶囊
    Flow {
        Layout.fillWidth: true
        spacing: 5
        Repeater {
            model: panelRoot.provenanceOptions
            delegate: Rectangle {
                id: pChip
                required property var modelData
                readonly property bool active: panelRoot.provenance === String(pChip.modelData.id)
                implicitWidth: pLbl.implicitWidth + 16
                implicitHeight: 24
                radius: 12
                color: active ? Theme.accentSoft : (pMouse.containsMouse ? Theme.bgHover : Theme.bgChip)
                scale: pMouse.pressed ? 0.96 : 1.0
                Behavior on color { ColorAnimation { duration: Theme.animMicro } }
                Behavior on scale { NumberAnimation { duration: Theme.animInstant; easing.type: Easing.OutCubic } }
                MText {
                    id: pLbl
                    anchors.centerIn: parent
                    text: String(pChip.modelData.label)
                    color: pChip.active ? Theme.accentText : Theme.textSecondary
                    fontSize: Theme.fontSizeXs
                    fontWeight: pChip.active ? Theme.weightEmphasis : Theme.weightRegular
                }
                MouseArea {
                    id: pMouse
                    anchors.fill: parent; hoverEnabled: true
                    enabled: !panelRoot.readOnly && panelRoot.assetId.length > 0
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: AiMcpController.setAssetProvenance(panelRoot.assetId, String(pChip.modelData.id))
                }
            }
        }
    }

    // C2PA 凭证徽条
    Rectangle {
        visible: panelRoot.c2paRaw.length > 0
        Layout.fillWidth: true; Layout.minimumWidth: 0
        implicitHeight: c2paText.implicitHeight + 10
        radius: Theme.radiusXs
        color: Theme.bgSurfaceSubtle
        border.width: 1; border.color: Theme.accentRing
        MText {
            id: c2paText
            anchors { fill: parent; margins: 5 }
            text: "C2PA · " + panelRoot.parseC2paSummary()
            color: Theme.accentText; fontSize: Theme.fontSizeXs; wrap: true
        }
    }

    // 生成器 / 模型 / 采样器 / 调度器 / 步数 / CFG / Clip Skip / VAE / Seed 胶囊
    ColumnLayout {
        visible: panelRoot.generator.length > 0 || panelRoot.baseModel.length > 0 || panelRoot.sampler.length > 0
            || panelRoot.scheduler.length > 0 || panelRoot.hasSteps || panelRoot.hasCfg
            || panelRoot.hasClipSkip || panelRoot.vae.length > 0 || panelRoot.seed.length > 0
        Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 4

        Flow {
            Layout.fillWidth: true; spacing: 4
            MPill {
                visible: panelRoot.generator.length > 0
                label: panelRoot.generator
                maxLabelWidth: 248
                active: true
                onClicked: LibraryController.setSearchQuery("GEN=" + panelRoot.generator)
            }
            MPill {
                visible: panelRoot.baseModel.length > 0
                label: panelRoot.baseModel
                maxLabelWidth: 248
                onClicked: LibraryController.setSearchQuery("MODEL=" + panelRoot.baseModel)
            }
            MPill {
                visible: panelRoot.sampler.length > 0
                label: panelRoot.sampler
                maxLabelWidth: 248
                onClicked: LibraryController.setSearchQuery("SAMPLER=" + panelRoot.sampler)
            }
            MPill {
                visible: panelRoot.scheduler.length > 0
                interactive: false
                maxLabelWidth: 248
                label: panelRoot.scheduler
            }
            MPill {
                visible: panelRoot.hasSteps
                monospace: true
                label: panelRoot.hasSteps ? ("Steps " + String(panelRoot.stepsVal)) : ""
                onClicked: if (panelRoot.hasSteps) LibraryController.setSearchQuery("STEPS=" + String(panelRoot.stepsVal))
            }
            MPill {
                visible: panelRoot.hasCfg
                monospace: true
                label: panelRoot.hasCfg ? ("CFG " + String(panelRoot.cfgVal)) : ""
                onClicked: if (panelRoot.hasCfg) LibraryController.setSearchQuery("CFG=" + String(panelRoot.cfgVal))
            }
            MPill {
                visible: panelRoot.hasClipSkip
                interactive: false
                monospace: true
                label: panelRoot.hasClipSkip ? ("Clip Skip " + String(panelRoot.clipSkipVal)) : ""
            }
            MPill {
                visible: panelRoot.vae.length > 0
                interactive: false
                maxLabelWidth: 248
                label: "VAE " + panelRoot.vae
            }
            MPill {
                visible: panelRoot.seed.length > 0
                monospace: true
                label: "Seed " + panelRoot.seed
                onClicked: OrganizeController.copyTextToClipboard(panelRoot.seed, "Seed")
            }
        }
    }

    // LoRA 列表（点击按 LORA= 检索）
    ColumnLayout {
        visible: panelRoot.loras.length > 0
        Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 4
        MText { text: "LoRA (" + panelRoot.loras.length + ")"; color: Theme.textMuted; fontSize: Theme.fontSizeXs; tabularNums: true }
        Flow {
            Layout.fillWidth: true; spacing: 4
            Repeater {
                model: panelRoot.loras
                delegate: MPill {
                    id: lPill
                    required property var modelData
                    maxLabelWidth: 248
                    tabularNums: true
                    label: String(lPill.modelData.name) + " · " + Number(lPill.modelData.weight || 1).toFixed(2)
                    onClicked: LibraryController.setSearchQuery("LORA=" + String(lPill.modelData.name))
                }
            }
        }
    }

    // 正向提示词预览与一键复制（支持滚动与选词复制）
    ColumnLayout {
        visible: panelRoot.positivePrompt.length > 0
        Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 3
        RowLayout {
            Layout.fillWidth: true
            MText { Layout.fillWidth: true; text: qsTr("正向提示词"); color: Theme.textMuted; fontSize: Theme.fontSizeXs }
            MButton {
                text: qsTr("复制"); compact: true; pill: true; variant: "ghost"
                onClicked: OrganizeController.copyTextToClipboard(panelRoot.positivePrompt, qsTr("正向提示词"))
            }
        }
        Rectangle {
            Layout.fillWidth: true; implicitHeight: Math.min(136, Math.max(44, promptTxt.contentHeight + 18))
            radius: Theme.radiusSm; color: Theme.bgSurfaceSubtle; border.width: 1; border.color: Theme.borderSubtle
            clip: true
            Flickable {
                id: posPromptFlick
                anchors { fill: parent; margins: 8 }
                contentWidth: width
                contentHeight: promptTxt.contentHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: MScrollBar {}
                TextEdit {
                    id: promptTxt
                    width: posPromptFlick.width
                    readOnly: true; selectByMouse: true
                    wrapMode: TextEdit.WrapAtWordBoundaryOrAnywhere
                    text: panelRoot.positivePrompt
                    color: Theme.textBody; selectionColor: Theme.textSelectionBg; selectedTextColor: Theme.textSelectionFg
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontSizeXs; font.hintingPreference: Font.PreferNoHinting
                }
            }
        }
    }

    // 负向提示词预览与一键复制（支持滚动与选词复制）
    ColumnLayout {
        visible: panelRoot.negativePrompt.length > 0
        Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 3
        RowLayout {
            Layout.fillWidth: true
            MText { Layout.fillWidth: true; text: qsTr("负向提示词"); color: Theme.textMuted; fontSize: Theme.fontSizeXs }
            MButton {
                text: qsTr("复制"); compact: true; pill: true; variant: "ghost"
                onClicked: OrganizeController.copyTextToClipboard(panelRoot.negativePrompt, qsTr("负向提示词"))
            }
        }
        Rectangle {
            Layout.fillWidth: true; implicitHeight: Math.min(108, Math.max(40, negPromptTxt.contentHeight + 18))
            radius: Theme.radiusSm; color: Theme.bgSurfaceSubtle; border.width: 1; border.color: Theme.borderSubtle
            clip: true
            Flickable {
                id: negPromptFlick
                anchors { fill: parent; margins: 8 }
                contentWidth: width
                contentHeight: negPromptTxt.contentHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: MScrollBar {}
                TextEdit {
                    id: negPromptTxt
                    width: negPromptFlick.width
                    readOnly: true; selectByMouse: true
                    wrapMode: TextEdit.WrapAtWordBoundaryOrAnywhere
                    text: panelRoot.negativePrompt
                    color: Theme.textSecondary; selectionColor: Theme.textSelectionBg; selectedTextColor: Theme.textSelectionFg
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontSizeXs; font.hintingPreference: Font.PreferNoHinting
                }
            }
        }
    }

    // 扩展参数摘要与快捷操作（复制全部参数 / 复制工作流 JSON）
    MText {
        readonly property string extraText: panelRoot.extraParamsSummary()
        visible: extraText.length > 0
        Layout.fillWidth: true; Layout.minimumWidth: 0
        text: extraText
        color: Theme.textMuted; fontSize: Theme.fontSizeXs; wrap: true
    }

    Flow {
        visible: panelRoot.hasAiFields || panelRoot.rawWorkflowJson.length > 0
        Layout.fillWidth: true; spacing: 6
        MButton {
            visible: panelRoot.hasAiFields
            text: qsTr("复制全部参数"); compact: true; pill: true; variant: "ghost"
            onClicked: OrganizeController.copyTextToClipboard(panelRoot.formatAllAiParams(), qsTr("AI 生成参数"))
        }
        MButton {
            visible: panelRoot.rawWorkflowJson.length > 0
            text: qsTr("复制工作流"); compact: true; pill: true; variant: "ghost"
            onClicked: OrganizeController.copyTextToClipboard(panelRoot.rawWorkflowJson, qsTr("工作流 JSON"))
        }
    }

    // OCR 图内文字（支持滚动与选词复制）
    ColumnLayout {
        visible: panelRoot.ocrText.length > 0
        Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 3
        RowLayout {
            Layout.fillWidth: true
            MText { Layout.fillWidth: true; text: qsTr("OCR 文字"); color: Theme.textMuted; fontSize: Theme.fontSizeXs }
            MButton {
                text: qsTr("复制"); compact: true; pill: true; variant: "ghost"
                onClicked: OrganizeController.copyTextToClipboard(panelRoot.ocrText, qsTr("OCR 文本"))
            }
        }
        Rectangle {
            Layout.fillWidth: true; implicitHeight: Math.min(108, Math.max(40, ocrTxt.contentHeight + 18))
            radius: Theme.radiusSm; color: Theme.bgSurfaceSubtle; border.width: 1; border.color: Theme.borderSubtle
            clip: true
            Flickable {
                id: ocrFlick
                anchors { fill: parent; margins: 8 }
                contentWidth: width
                contentHeight: ocrTxt.contentHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: MScrollBar {}
                TextEdit {
                    id: ocrTxt
                    width: ocrFlick.width
                    readOnly: true; selectByMouse: true
                    wrapMode: TextEdit.WrapAtWordBoundaryOrAnywhere
                    text: panelRoot.ocrText
                    color: Theme.textBody; selectionColor: Theme.textSelectionBg; selectedTextColor: Theme.textSelectionFg
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontSizeXs; font.hintingPreference: Font.PreferNoHinting
                }
            }
        }
    }
}
