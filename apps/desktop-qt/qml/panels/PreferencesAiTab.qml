// PreferencesAiTab.qml — 偏好设置：AI 配置中心（大模型 API / 本地离线 AI / 整理与安全）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

ColumnLayout {
    id: aiTab
    spacing: 0

    // 二级分区：models（大模型 API）| local（本地离线 AI）| tools（整理与安全）
    property string activeSection: "models"

    property string selectedProviderId: AiMcpController.providers.length > 0
        ? String(AiMcpController.providers[0].id) : ""
    readonly property bool isBuiltinProvider: aiTab.selectedProviderId === "openai-compatible"
        || aiTab.selectedProviderId === "ollama-local"
        || aiTab.selectedProviderId === "gemini-native"
        || aiTab.selectedProviderId === "comfyui-local"
    readonly property bool isComfyProvider: aiTab.protoValue === "comfyui"
    readonly property bool isOllamaProvider: aiTab.selectedProviderId === "ollama-local"

    property string protoValue: "openai-compatible"
    property bool enabledFlag: true
    property string testedProviderId: ""
    property string editingSlotKey: ""
    property bool comfySectionExpanded: false
    property bool comfyImportExpanded: false
    property bool _selectAddedProvider: false
    property int _prevProviderCount: 0

    readonly property var slotDefinitions: [
        {
            key: "vlm",
            //: AI 功能槽位的名称：视觉理解模型（看图打标、描述、带图提问）
            title: qsTr("看图"),
            hint: qsTr("打标、描述、带图提问"),
            comfyOnly: false,
            modelPlaceholder: "gemini-helium / gpt-5.6-luna"
        },
        {
            key: "llm",
            //: AI 功能槽位的名称：聊天对话模型
            title: qsTr("对话"),
            hint: qsTr("侧边栏对话与整理指令"),
            comfyOnly: false,
            modelPlaceholder: "gpt-5.6-luna / gemini-helium"
        },
        {
            key: "embedding",
            title: qsTr("云端搜图"),
            hint: qsTr("需向量模型（如 text-embedding-3-small）"),
            comfyOnly: false,
            modelPlaceholder: "text-embedding-3-small / gemini-embedding-001"
        },
        {
            key: "imageGen",
            title: qsTr("云端生图"),
            hint: qsTr("文生图与参考图重绘"),
            comfyOnly: false,
            modelPlaceholder: "gemini-3.1-flash-image"
        },
        {
            key: "comfyui",
            title: "ComfyUI",
            hint: qsTr("本机工作流生图与修图"),
            comfyOnly: true,
            modelPlaceholder: ""
        }
    ]

    function currentProvider(): var {
        for (let i = 0; i < AiMcpController.providers.length; ++i) {
            if (String(AiMcpController.providers[i].id) === aiTab.selectedProviderId)
                return AiMcpController.providers[i]
        }
        return AiMcpController.providers.length > 0 ? AiMcpController.providers[0] : null
    }

    function providerById(pid: string): var {
        for (let i = 0; i < AiMcpController.providers.length; ++i) {
            if (String(AiMcpController.providers[i].id) === pid)
                return AiMcpController.providers[i]
        }
        return null
    }

    function providerNameById(pid: string): string {
        const p = aiTab.providerById(pid)
        return p ? String(p.name || pid) : pid
    }

    function protocolLabel(proto: string): string {
        if (proto === "gemini") return "Gemini"
        if (proto === "comfyui") return "ComfyUI"
        return qsTr("OpenAI 兼容")
    }

    function urlPlaceholderForCurrent(): string {
        if (aiTab.selectedProviderId === "ollama-local") return "http://127.0.0.1:11434/v1"
        if (aiTab.protoValue === "gemini") return "https://generativelanguage.googleapis.com/v1beta"
        if (aiTab.protoValue === "comfyui") return "http://127.0.0.1:8188"
        return "https://api.openai.com/v1"
    }

    function modelPlaceholderForCurrent(): string {
        if (aiTab.selectedProviderId === "ollama-local") return "qwen3-vl:8b / gemma4:e4b"
        if (aiTab.protoValue === "gemini") return "gemini-helium / gemini-4-neon"
        return "gpt-5.6-luna / gpt-5.6-terra"
    }

    function defaultEndpointForProtocol(proto: string): var {
        switch (proto) {
        case "gemini":
            return { url: "https://generativelanguage.googleapis.com/v1beta", model: "gemini-helium" }
        case "comfyui":
            return { url: "http://127.0.0.1:8188", model: "" }
        default:
            return { url: "https://api.openai.com/v1", model: "gpt-5.6-luna" }
        }
    }

    function applyCustomProtocol(nextProto: string): void {
        const prevDefaults = aiTab.defaultEndpointForProtocol(aiTab.protoValue)
        const nextDefaults = aiTab.defaultEndpointForProtocol(nextProto)
        aiTab.protoValue = nextProto
        const curUrl = urlInput.text.trim()
        if (curUrl.length === 0 || curUrl === prevDefaults.url) {
            urlInput.text = nextDefaults.url
        }
        const curModel = modelInput.text.trim()
        if (nextProto === "comfyui") {
            if (curModel === prevDefaults.model) modelInput.text = ""
        } else if (curModel.length === 0 || curModel === prevDefaults.model) {
            modelInput.text = nextDefaults.model
        }
    }

    function syncEditorFromProvider(): void {
        const p = aiTab.currentProvider()
        if (!p) return
        aiTab.selectedProviderId = String(p.id)
        nameInput.text = String(p.name || "")
        urlInput.text = String(p.baseUrl || "")
        modelInput.text = String(p.defaultModel || "")
        aiTab.protoValue = String(p.protocol || "openai-compatible")
        aiTab.enabledFlag = Boolean(p.enabled)
        apiKeyInput.text = ""
    }

    function slotBinding(slotKey: string): var {
        const sc = AiMcpController.slotsConfig
        if (!sc || !sc[slotKey]) return null
        const b = sc[slotKey]
        if (!b || !b.providerId || String(b.providerId).trim().length === 0) return null
        return b
    }

    function slotDisplayText(slotKey: string): string {
        const b = aiTab.slotBinding(slotKey)
        if (!b) return qsTr("未配置")
        const pname = aiTab.providerNameById(String(b.providerId))
        const mdl = String(b.model || "").trim()
        return mdl.length > 0 ? (pname + " · " + mdl) : pname
    }

    function canAssignCurrentToSlot(comfyOnly: bool): bool {
        if (aiTab.selectedProviderId.length === 0) return false
        return comfyOnly ? aiTab.isComfyProvider : !aiTab.isComfyProvider
    }

    function assignCurrentToSlot(slotKey: string, slotTitle: string, comfyOnly: bool): void {
        if (!aiTab.canAssignCurrentToSlot(comfyOnly)) return
        const cur = aiTab.currentProvider()
        const pname = cur ? String(cur.name || aiTab.selectedProviderId) : aiTab.selectedProviderId
        const mdl = comfyOnly ? "" : (modelInput.text.trim() || String(cur ? (cur.defaultModel || "") : ""))
        AiMcpController.setSlotBinding(slotKey, aiTab.selectedProviderId, mdl, 1024)
        aiTab.editingSlotKey = ""
        AppShellController.showToast(
            mdl.length > 0
                ? qsTr("已将「%1 · %2」设为%3").arg(String(pname)).arg(String(mdl)).arg(String(slotTitle))
                : qsTr("已将「%1」设为%2").arg(String(pname)).arg(String(slotTitle)),
            "ok"
        )
    }

    property double _lastRefreshMs: 0
    function refreshIfVisible(): void {
        if (!visible) return
        const now = Date.now()
        if (now - _lastRefreshMs < 1500) return
        _lastRefreshMs = now
        AiMcpController.loadConfig()
        AiMcpController.refreshComfyTemplates()
        AiMcpController.refreshSemanticStats()
        AiMcpController.refreshSuggestedTags("pending")
    }

    Component.onCompleted: {
        aiTab.syncEditorFromProvider()
        aiTab.refreshIfVisible()
    }
    onVisibleChanged: aiTab.refreshIfVisible()

    Connections {
        target: AiMcpController
        function onConfigChanged(): void {
            if (aiTab._selectAddedProvider && AiMcpController.providers.length > aiTab._prevProviderCount) {
                aiTab._selectAddedProvider = false
                aiTab.selectedProviderId = String(AiMcpController.providers[AiMcpController.providers.length - 1].id)
            } else if (aiTab.selectedProviderId.length === 0 && AiMcpController.providers.length > 0) {
                aiTab.selectedProviderId = String(AiMcpController.providers[0].id)
            }
            aiTab.syncEditorFromProvider()
        }
    }

    // ═══════════════════════ 顶部二级分区导航 ═══════════════════════
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: 4
        Layout.bottomMargin: 12
        spacing: 10

        MOptionChipsRow {
            model: [
                { id: "models", label: qsTr("大模型 API") },
                { id: "local",  label: qsTr("本地离线 AI") },
                {
                    id: "tools",
                    label: AiMcpController.suggestedTagCount > 0
                        ? qsTr("整理与安全 (%1)").arg(String(AiMcpController.suggestedTagCount))
                        : qsTr("整理与安全")
                }
            ]
            currentValue: aiTab.activeSection
            onSelected: (v) => { aiTab.activeSection = String(v) }
        }

        Item { Layout.fillWidth: true }
    }

    // ═══════════════════════ 分区 1：大模型 API ═══════════════════════
    ColumnLayout {
        visible: aiTab.activeSection === "models"
        Layout.fillWidth: true
        spacing: 0

        // 1. 服务商选择与详情编辑
        MSettingsRow {
            title: qsTr("模型服务商")
            description: qsTr("密钥本机加密保存 · 绿点表示已存密钥")

            MButton {
                text: qsTr("+ 添加")
                variant: "ghost"
                compact: true
                pill: true
                onClicked: {
                    aiTab._prevProviderCount = AiMcpController.providers.length
                    aiTab._selectAddedProvider = true
                    //: 新增 AI 模型服务商时的默认名称
                    AiMcpController.addProvider(qsTr("自定义服务"), "openai-compatible", "https://api.openai.com/v1", "gpt-5.6-luna")
                }
            }

            footer: [
                Flow {
                    Layout.fillWidth: true
                    spacing: 6

                    Repeater {
                        model: AiMcpController.providers
                        delegate: Rectangle {
                            id: provChip
                            required property var modelData
                            readonly property bool isSel: String(provChip.modelData.id) === aiTab.selectedProviderId
                            readonly property bool hasKey: Boolean(provChip.modelData.hasApiKey)

                            implicitWidth: chipRow.implicitWidth + 20
                            implicitHeight: Theme.controlHeightSm
                            radius: Math.round(height * 0.5)
                            antialiasing: true
                            color: provChip.isSel
                                ? Theme.accentSoft
                                : (chipArea.pressed ? Theme.bgPressed : (chipArea.containsMouse ? Theme.bgHover : Theme.bgChip))
                            border.width: provChip.isSel ? 1 : 0
                            border.color: Theme.accentRing
                            scale: chipArea.pressed ? 0.97 : 1.0

                            Behavior on color { ColorAnimation { duration: Theme.animMicro } }
                            Behavior on scale { NumberAnimation { duration: Theme.animInstant; easing.type: Easing.OutCubic } }

                            RowLayout {
                                id: chipRow
                                anchors.centerIn: parent
                                spacing: 6

                                Rectangle {
                                    visible: provChip.hasKey
                                    Layout.alignment: Qt.AlignVCenter
                                    implicitWidth: 6
                                    implicitHeight: 6
                                    radius: 3
                                    color: Theme.statusOk
                                }

                                MText {
                                    Layout.alignment: Qt.AlignVCenter
                                    text: String(provChip.modelData.name || "")
                                    color: provChip.isSel ? Theme.accentText : (chipArea.containsMouse ? Theme.textPrimary : Theme.textBody)
                                    fontSize: Theme.fontSizeXs
                                    fontWeight: provChip.isSel ? Theme.weightEmphasis : Theme.weightRegular
                                }
                            }

                            MouseArea {
                                id: chipArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    aiTab._selectAddedProvider = false
                                    aiTab.selectedProviderId = String(provChip.modelData.id)
                                    aiTab.editingSlotKey = ""
                                    aiTab.syncEditorFromProvider()
                                }
                            }
                        }
                    }
                },

                // 当前选中服务商编辑卡片
                Rectangle {
                    Layout.fillWidth: true
                    Layout.topMargin: 2
                    implicitHeight: editCol.implicitHeight + 30
                    radius: Theme.radiusCard
                    color: Theme.bgSurfaceSubtle
                    border.width: 1
                    border.color: Theme.borderSubtle

                    ColumnLayout {
                        id: editCol
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 15 }
                        spacing: 10

                        // 卡片顶栏：服务商类型标签 + 状态
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            MPill {
                                label: aiTab.isBuiltinProvider ? qsTr("内置") : qsTr("自定义")
                                active: false
                            }
                            MPill {
                                label: aiTab.protocolLabel(aiTab.protoValue)
                                active: false
                            }
                            MPill {
                                visible: Boolean(aiTab.currentProvider() && aiTab.currentProvider().hasApiKey)
                                label: qsTr("已存密钥")
                                dotColor: Theme.statusOk
                                active: false
                            }
                            MPill {
                                visible: aiTab.isOllamaProvider || aiTab.isComfyProvider
                                label: qsTr("免密钥")
                                active: false
                            }
                            Item { Layout.fillWidth: true }
                        }

                        MText {
                            visible: aiTab.isComfyProvider
                            Layout.fillWidth: true
                            text: qsTr("通过下方工作流运行，无需填写模型与 API Key")
                            color: Theme.textMuted
                            fontSize: Theme.fontSizeXs
                            wrap: true
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            MText {
                                text: qsTr("名称")
                                Layout.preferredWidth: 56
                                color: Theme.textMuted
                                fontSize: Theme.fontSizeXs
                            }
                            MTextField {
                                id: nameInput
                                Layout.fillWidth: true
                                placeholder: "DeepSeek / Ollama / Gemini"
                            }
                        }

                        RowLayout {
                            visible: aiTab.selectedProviderId.length > 0 && !aiTab.isBuiltinProvider
                            Layout.fillWidth: true
                            spacing: 8
                            MText {
                                text: qsTr("协议")
                                Layout.preferredWidth: 56
                                color: Theme.textMuted
                                fontSize: Theme.fontSizeXs
                            }
                            MOptionChipsRow {
                                model: [
                                    { id: "openai-compatible", label: qsTr("OpenAI 兼容") },
                                    { id: "gemini", label: "Gemini" },
                                    { id: "comfyui", label: "ComfyUI" }
                                ]
                                currentValue: aiTab.protoValue
                                onSelected: (v) => aiTab.applyCustomProtocol(String(v))
                            }
                            Item { Layout.fillWidth: true }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            MText {
                                //: 表单标签：服务商接口的 Base URL
                                text: qsTr("地址")
                                Layout.preferredWidth: 56
                                color: Theme.textMuted
                                fontSize: Theme.fontSizeXs
                            }
                            MTextField {
                                id: urlInput
                                Layout.fillWidth: true
                                monospace: true
                                placeholder: aiTab.urlPlaceholderForCurrent()
                            }
                        }

                        RowLayout {
                            visible: !aiTab.isComfyProvider
                            Layout.fillWidth: true
                            spacing: 8
                            MText {
                                text: qsTr("模型")
                                Layout.preferredWidth: 56
                                color: Theme.textMuted
                                fontSize: Theme.fontSizeXs
                            }
                            MTextField {
                                id: modelInput
                                Layout.fillWidth: true
                                monospace: true
                                placeholder: aiTab.modelPlaceholderForCurrent()
                            }
                        }

                        RowLayout {
                            visible: !aiTab.isComfyProvider
                            Layout.fillWidth: true
                            spacing: 8
                            MText {
                                text: "API Key"
                                Layout.preferredWidth: 56
                                color: Theme.textMuted
                                fontSize: Theme.fontSizeXs
                            }
                            MTextField {
                                id: apiKeyInput
                                Layout.fillWidth: true
                                secret: true
                                placeholder: (aiTab.currentProvider() && aiTab.currentProvider().hasApiKey)
                                    ? qsTr("已保存（留空不变）")
                                    : (aiTab.isOllamaProvider ? qsTr("本地可留空") : qsTr("输入 API Key"))
                            }
                            MButton {
                                visible: Boolean(aiTab.currentProvider() && aiTab.currentProvider().hasApiKey)
                                //: 按钮：清除已保存的 API Key
                                text: qsTr("清除")
                                variant: "ghost"
                                compact: true
                                onClicked: AiMcpController.clearProviderApiKey(aiTab.selectedProviderId)
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.topMargin: 2
                            spacing: 8

                            MButton {
                                text: AiMcpController.testingProvider ? qsTr("测试中...") : qsTr("测试连接")
                                compact: true
                                enabled: !AiMcpController.testingProvider && aiTab.selectedProviderId.length > 0
                                onClicked: {
                                    aiTab.testedProviderId = aiTab.selectedProviderId
                                    AiMcpController.saveProvider(
                                        aiTab.selectedProviderId, nameInput.text, aiTab.protoValue,
                                        urlInput.text, aiTab.isComfyProvider ? "" : modelInput.text,
                                        aiTab.enabledFlag, aiTab.isComfyProvider ? "" : apiKeyInput.text
                                    )
                                    apiKeyInput.text = ""
                                    AiMcpController.testProvider(aiTab.selectedProviderId)
                                }
                            }
                            MButton {
                                text: qsTr("保存")
                                variant: "primary"
                                compact: true
                                enabled: aiTab.selectedProviderId.length > 0
                                onClicked: {
                                    AiMcpController.saveProvider(
                                        aiTab.selectedProviderId, nameInput.text, aiTab.protoValue,
                                        urlInput.text, aiTab.isComfyProvider ? "" : modelInput.text,
                                        aiTab.enabledFlag, aiTab.isComfyProvider ? "" : apiKeyInput.text
                                    )
                                    apiKeyInput.text = ""
                                }
                            }
                            Item { Layout.fillWidth: true }
                            MButton {
                                visible: aiTab.selectedProviderId.indexOf("custom-") === 0
                                text: qsTr("删除")
                                variant: "danger"
                                compact: true
                                onClicked: AiMcpController.removeProvider(aiTab.selectedProviderId)
                            }
                        }

                        // 测试结果仅在对应服务商下展示，避免串行误导
                        RowLayout {
                            visible: aiTab.testedProviderId === aiTab.selectedProviderId
                                && AiMcpController.lastTestSummary.length > 0
                            Layout.fillWidth: true
                            spacing: 7

                            Rectangle {
                                Layout.alignment: Qt.AlignVCenter
                                implicitWidth: 7
                                implicitHeight: 7
                                radius: 4
                                color: AiMcpController.testingProvider
                                    ? Theme.accent
                                    : (AiMcpController.lastTestOk ? Theme.statusOk : Theme.statusError)
                            }
                            MText {
                                Layout.fillWidth: true
                                text: AiMcpController.lastTestSummary
                                color: AiMcpController.testingProvider
                                    ? Theme.textSecondary
                                    : (AiMcpController.lastTestOk ? Theme.statusOk : Theme.statusError)
                                fontSize: Theme.fontSizeXs
                                wrap: true
                            }
                        }
                    }
                }
            ]
        }

        // 2. 功能模型分配（结构化 5 行槽位对照表 + 支持单独改模型与清空）
        MSettingsRow {
            title: qsTr("功能分配")

            footer: [
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: slotsCol.implicitHeight + 12
                    radius: Theme.radiusCard
                    color: Theme.bgSurfaceSubtle
                    border.width: 1
                    border.color: Theme.borderSubtle

                    ColumnLayout {
                        id: slotsCol
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 }
                        spacing: 0

                        Repeater {
                            model: aiTab.slotDefinitions
                            delegate: ColumnLayout {
                                id: slotRow
                                required property var modelData
                                required property int index
                                readonly property string sKey: String(slotRow.modelData.key)
                                readonly property string sTitle: String(slotRow.modelData.title)
                                readonly property string sHint: String(slotRow.modelData.hint)
                                readonly property bool comfyOnly: Boolean(slotRow.modelData.comfyOnly)
                                readonly property var binding: aiTab.slotBinding(slotRow.sKey)
                                readonly property bool isBound: slotRow.binding !== null
                                readonly property bool canAssign: aiTab.canAssignCurrentToSlot(slotRow.comfyOnly)
                                readonly property bool editingModel: aiTab.editingSlotKey === slotRow.sKey

                                Layout.fillWidth: true
                                spacing: 0

                                Rectangle {
                                    visible: slotRow.index > 0
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 10
                                    Layout.rightMargin: 10
                                    implicitHeight: 1
                                    color: Theme.borderSubtle
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 10
                                    Layout.rightMargin: 10
                                    Layout.topMargin: 9
                                    Layout.bottomMargin: 9
                                    spacing: 6

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            spacing: 2

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 6
                                                MText {
                                                    text: slotRow.sTitle
                                                    color: Theme.textPrimary
                                                    fontSize: Theme.fontSizeXs
                                                    fontWeight: Theme.weightEmphasis
                                                }
                                                Rectangle {
                                                    implicitWidth: Math.min(boundLbl.implicitWidth, 210) + 12
                                                    implicitHeight: 19
                                                    radius: 9
                                                    color: slotRow.isBound ? Theme.accentSoft : Theme.bgChip

                                                    MText {
                                                        id: boundLbl
                                                        anchors.centerIn: parent
                                                        text: aiTab.slotDisplayText(slotRow.sKey)
                                                        color: slotRow.isBound ? Theme.accentText : Theme.textMuted
                                                        fontSize: Theme.fontSizeXs
                                                        fontWeight: slotRow.isBound ? Theme.weightEmphasis : Theme.weightRegular
                                                        elideRight: true
                                                        width: Math.min(implicitWidth, 210)
                                                    }
                                                }
                                                Item { Layout.fillWidth: true }
                                            }

                                            MText {
                                                Layout.fillWidth: true
                                                text: slotRow.sHint
                                                color: Theme.textMuted
                                                fontSize: Theme.fontSizeXs
                                                wrap: true
                                            }
                                        }

                                        MButton {
                                            visible: slotRow.isBound && !slotRow.comfyOnly
                                            text: slotRow.editingModel ? qsTr("收起") : qsTr("改模型")
                                            variant: "ghost"
                                            compact: true
                                            onClicked: {
                                                if (slotRow.editingModel) {
                                                    aiTab.editingSlotKey = ""
                                                } else {
                                                    aiTab.editingSlotKey = slotRow.sKey
                                                    slotModelField.text = String(slotRow.binding.model || "")
                                                }
                                            }
                                        }

                                        MButton {
                                            //: 按钮：把上方当前选中的服务商（及其模型）指定给这一项功能
                                            text: qsTr("设为当前")
                                            variant: "default"
                                            compact: true
                                            pill: true
                                            enabled: slotRow.canAssign
                                            onClicked: aiTab.assignCurrentToSlot(slotRow.sKey, slotRow.sTitle, slotRow.comfyOnly)
                                        }

                                        MButton {
                                            visible: slotRow.isBound
                                            //: 按钮：清空这一项功能的服务商与模型分配
                                            text: qsTr("清空")
                                            variant: "ghost"
                                            compact: true
                                            onClicked: {
                                                aiTab.editingSlotKey = ""
                                                AiMcpController.setSlotBinding(slotRow.sKey, "", "", 1024)
                                                AppShellController.showToast(qsTr("已清空「%1」配置").arg(String(slotRow.sTitle)), "info")
                                            }
                                        }
                                    }

                                    // 单槽位独立改模型（不覆盖服务商默认模型，适合单独指定 Embedding / ImageGen 模型）
                                    RowLayout {
                                        visible: slotRow.editingModel && slotRow.isBound
                                        Layout.fillWidth: true
                                        spacing: 6

                                        MTextField {
                                            id: slotModelField
                                            Layout.fillWidth: true
                                            monospace: true
                                            fieldHeight: 28
                                            placeholder: String(slotRow.modelData.modelPlaceholder || qsTr("输入该用途专用的模型名称"))
                                            onAccepted: {
                                                const m = text.trim()
                                                if (m.length === 0 || !slotRow.binding) return
                                                AiMcpController.setSlotBinding(slotRow.sKey, String(slotRow.binding.providerId), m, 1024)
                                                aiTab.editingSlotKey = ""
                                                AppShellController.showToast(qsTr("已更新「%1」模型为 %2").arg(String(slotRow.sTitle)).arg(String(m)), "ok")
                                            }
                                        }
                                        MButton {
                                            //: 按钮，动词：应用刚输入的模型名称
                                            text: qsTr("应用")
                                            variant: "primary"
                                            compact: true
                                            enabled: slotModelField.text.trim().length > 0
                                            onClicked: {
                                                const m = slotModelField.text.trim()
                                                if (m.length === 0 || !slotRow.binding) return
                                                AiMcpController.setSlotBinding(slotRow.sKey, String(slotRow.binding.providerId), m, 1024)
                                                aiTab.editingSlotKey = ""
                                                AppShellController.showToast(qsTr("已更新「%1」模型为 %2").arg(String(slotRow.sTitle)).arg(String(m)), "ok")
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            ]
        }

        // 3. 云端语义搜图索引
        MSettingsRow {
            title: qsTr("云端以文搜图")
            description: {
                const base = qsTr("已索引 %1 / %2 项").arg(String(Number(AiMcpController.semanticStats.indexedAssets || 0)))
                    .arg(String(Number(AiMcpController.semanticStats.totalAssets || 0)))
                    //: 「?」是搜索栏里触发以文搜图的前缀，必须原样保留；「描述」示意用户在这里输入画面描述
                    + " · " + qsTr("搜索栏输入「?描述」")
                return aiTab.slotBinding("embedding")
                    ? base
                    : qsTr("%1（需先配置「云端搜图」）").arg(String(base))
            }

            RowLayout {
                spacing: 6
                MButton {
                    text: AiMcpController.aiTaskRunning ? qsTr("更新中...") : qsTr("更新索引")
                    variant: "primary"
                    compact: true
                    enabled: LibraryController.libraryOpen && !LibraryController.readOnly && !AiMcpController.aiTaskRunning
                    onClicked: AiMcpController.buildSemanticIndex([])
                }
                MButton {
                    text: qsTr("刷新")
                    variant: "ghost"
                    compact: true
                    onClicked: AiMcpController.refreshSemanticStats()
                }
            }
        }

        // 4. ComfyUI 工作流模板（可折叠收纳）
        MSettingsRow {
            showDivider: false
            title: qsTr("ComfyUI 工作流")
            //: 数量指已加载的 ComfyUI 工作流模板
            description: qsTr("已加载 %n 个", "", AiMcpController.comfyTemplates.length) + " · " + qsTr("导入 API 格式 JSON")

            RowLayout {
                spacing: 6
                MButton {
                    text: aiTab.comfyImportExpanded ? qsTr("取消") : qsTr("+ 导入")
                    variant: "ghost"
                    compact: true
                    onClicked: {
                        aiTab.comfyImportExpanded = !aiTab.comfyImportExpanded
                        if (aiTab.comfyImportExpanded) aiTab.comfySectionExpanded = true
                    }
                }
                MButton {
                    text: aiTab.comfySectionExpanded ? qsTr("收起") : qsTr("管理")
                    variant: "default"
                    compact: true
                    onClicked: aiTab.comfySectionExpanded = !aiTab.comfySectionExpanded
                }
            }

            footer: [
                ColumnLayout {
                    visible: aiTab.comfySectionExpanded || aiTab.comfyImportExpanded
                    Layout.fillWidth: true
                    spacing: 8

                    Rectangle {
                        visible: aiTab.comfyImportExpanded
                        Layout.fillWidth: true
                        implicitHeight: comfyImpCol.implicitHeight + 24
                        radius: Theme.radiusSm
                        color: Theme.bgSurfaceSubtle
                        border.width: 1
                        border.color: Theme.borderSubtle

                        ColumnLayout {
                            id: comfyImpCol
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                            spacing: 8

                            MTextField {
                                id: comfyTplName
                                Layout.fillWidth: true
                                placeholder: qsTr("工作流名称")
                            }
                            MTextField {
                                id: comfyTplJson
                                Layout.fillWidth: true
                                monospace: true
                                placeholder: qsTr("粘贴 API JSON...")
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                Item { Layout.fillWidth: true }
                                MButton {
                                    text: qsTr("保存")
                                    variant: "primary"
                                    compact: true
                                    enabled: comfyTplJson.text.trim().length > 0
                                    onClicked: {
                                        AiMcpController.importComfyTemplate(comfyTplName.text, "general", "", comfyTplJson.text)
                                        comfyTplName.text = ""
                                        comfyTplJson.text = ""
                                        aiTab.comfyImportExpanded = false
                                    }
                                }
                            }
                        }
                    }

                    ColumnLayout {
                        visible: aiTab.comfySectionExpanded
                        Layout.fillWidth: true
                        spacing: 4

                        MText {
                            visible: AiMcpController.comfyTemplates.length === 0
                            text: qsTr("暂无模板")
                            color: Theme.textMuted
                            fontSize: Theme.fontSizeXs
                        }

                        Repeater {
                            model: AiMcpController.comfyTemplates
                            delegate: Rectangle {
                                id: tplCard
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: 38
                                radius: Theme.radiusSm
                                color: tplHover.hovered ? Theme.bgHover : Theme.bgSurfaceSubtle

                                Behavior on color { ColorAnimation { duration: Theme.animMicro } }
                                HoverHandler { id: tplHover }

                                RowLayout {
                                    anchors { fill: parent; leftMargin: 12; rightMargin: 8 }
                                    spacing: 8
                                    MText {
                                        Layout.fillWidth: true
                                        text: String(tplCard.modelData.name || "")
                                        color: Theme.textEmphasis
                                        fontSize: Theme.fontSizeXs
                                        elideRight: true
                                    }
                                    MPill {
                                        visible: Boolean(tplCard.modelData.isBuiltin)
                                        label: qsTr("内置")
                                        active: false
                                    }
                                    MButton {
                                        visible: !Boolean(tplCard.modelData.isBuiltin)
                                        text: qsTr("删除")
                                        compact: true
                                        variant: "danger"
                                        onClicked: AiMcpController.deleteComfyTemplate(String(tplCard.modelData.id))
                                    }
                                }
                            }
                        }
                    }
                }
            ]
        }
    }

    // ═══════════════════════ 分区 2：本地离线 AI（首次切换到该分区才挂载并常驻缓存） ═══════════════════════
    Loader {
        id: localAiSectionLoader
        property bool mounted: false
        visible: aiTab.activeSection === "local"
        Layout.fillWidth: true
        active: aiTab.activeSection === "local" || mounted
        onActiveChanged: if (active) mounted = true
        source: active ? "PreferencesLocalAiSection.qml" : ""
    }

    // ═══════════════════════ 分区 3：整理与安全（首次切换到该分区才挂载并常驻缓存） ═══════════════════════
    Loader {
        id: toolsSectionLoader
        property bool mounted: false
        visible: aiTab.activeSection === "tools"
        Layout.fillWidth: true
        active: aiTab.activeSection === "tools" || mounted
        onActiveChanged: if (active) mounted = true
        sourceComponent: Component {
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

        // 1. 批量修改前确认阈值
        MSettingsRow {
            title: qsTr("批量修改前确认")
            description: qsTr("AI 单次修改超阈值时弹窗确认")

            MOptionChipsRow {
                model: [
                    { id: 10, label: qsTr("%n 项", "", 10) },
                    { id: 20, label: qsTr("%n 项", "", 20) },
                    { id: 50, label: qsTr("%n 项", "", 50) },
                    { id: 100, label: qsTr("%n 项", "", 100) }
                ]
                currentValue: Number(AiMcpController.limitsConfig.maxBatchItemsWithoutConfirm || 20)
                onSelected: (v) => { AiMcpController.setBatchConfirmThreshold(Number(v)) }
            }
        }

        // 2. 受控词表（新标签审核）
        MSettingsRow {
            title: qsTr("新标签先审核")
            description: !LibraryController.libraryOpen
                ? qsTr("请先打开素材库")
                : (!AiMcpController.allowAiFreeTags
                    ? qsTr("AI 新标签先入待审池，不直接入库")
                    : qsTr("允许 AI 直接创建新标签"))

            MToggleSwitch {
                enabled: LibraryController.libraryOpen && !LibraryController.readOnly
                checked: !AiMcpController.allowAiFreeTags
                onToggled: (next) => AiMcpController.setAllowAiFreeTags(!next)
            }
        }

        // 3. 常用 AI 辅助整理工具入口
        MSettingsRow {
            showDivider: false
            title: qsTr("AI 整理工具")
            description: LibraryController.libraryOpen ? qsTr("也可按 Ctrl+K 快速打开") : qsTr("请先打开素材库")

            footer: [
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: toolListCol.implicitHeight + 12
                    radius: Theme.radiusCard
                    color: Theme.bgSurfaceSubtle
                    border.width: 1
                    border.color: Theme.borderSubtle

                    ColumnLayout {
                        id: toolListCol
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 }
                        spacing: 0

                        // 工具 1：AI 建议标签
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.margins: 10
                            spacing: 10
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 2
                                RowLayout {
                                    spacing: 6
                                    MText {
                                        text: qsTr("AI 建议标签")
                                        color: Theme.textPrimary
                                        fontSize: Theme.fontSizeXs
                                        fontWeight: Theme.weightEmphasis
                                    }
                                    MPill {
                                        visible: AiMcpController.suggestedTagCount > 0
                                        label: qsTr("%n 项", "", AiMcpController.suggestedTagCount)
                                        active: true
                                    }
                                }
                                MText {
                                    Layout.fillWidth: true
                                    text: qsTr("审核、合并或忽略 AI 推荐的新标签")
                                    color: Theme.textMuted
                                    fontSize: Theme.fontSizeXs
                                    wrap: true
                                }
                            }
                            MButton {
                                //: 按钮，动词：打开对应的 AI 整理工具
                                text: qsTr("打开")
                                variant: AiMcpController.suggestedTagCount > 0 ? "primary" : "default"
                                compact: true
                                pill: true
                                enabled: LibraryController.libraryOpen
                                onClicked: AiMcpController.setSuggestedTagsModalOpen(true)
                            }
                        }

                        Rectangle { Layout.fillWidth: true; Layout.leftMargin: 10; Layout.rightMargin: 10; implicitHeight: 1; color: Theme.borderSubtle }

                        // 工具 2：近似废片选优
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.margins: 10
                            spacing: 10
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 2
                                MText {
                                    text: qsTr("近似废片选优")
                                    color: Theme.textPrimary
                                    fontSize: Theme.fontSizeXs
                                    fontWeight: Theme.weightEmphasis
                                }
                                MText {
                                    Layout.fillWidth: true
                                    text: qsTr("聚类相似图，对比清晰度叠放")
                                    color: Theme.textMuted
                                    fontSize: Theme.fontSizeXs
                                    wrap: true
                                }
                            }
                            MButton {
                                //: 按钮，动词：打开对应的 AI 整理工具
                                text: qsTr("打开")
                                variant: "default"
                                compact: true
                                pill: true
                                enabled: LibraryController.libraryOpen
                                onClicked: AiMcpController.setCullingModalOpen(true)
                            }
                        }

                        Rectangle { Layout.fillWidth: true; Layout.leftMargin: 10; Layout.rightMargin: 10; implicitHeight: 1; color: Theme.borderSubtle }

                        // 工具 3：多模态参考包
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.margins: 10
                            spacing: 10
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 2
                                MText {
                                    text: qsTr("多模态参考包")
                                    color: Theme.textPrimary
                                    fontSize: Theme.fontSizeXs
                                    fontWeight: Theme.weightEmphasis
                                }
                                MText {
                                    Layout.fillWidth: true
                                    text: qsTr("打包参考图与提示词，发往 ComfyUI")
                                    color: Theme.textMuted
                                    fontSize: Theme.fontSizeXs
                                    wrap: true
                                }
                            }
                            MButton {
                                //: 按钮，动词：打开对应的 AI 整理工具
                                text: qsTr("打开")
                                variant: "default"
                                compact: true
                                pill: true
                                enabled: LibraryController.libraryOpen
                                onClicked: AiMcpController.openReferencePackModal("")
                            }
                        }

                        Rectangle { Layout.fillWidth: true; Layout.leftMargin: 10; Layout.rightMargin: 10; implicitHeight: 1; color: Theme.borderSubtle }

                        // 工具 4：外部目录自动入库
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.margins: 10
                            spacing: 10
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 2
                                MText {
                                    text: qsTr("外部目录自动入库")
                                    color: Theme.textPrimary
                                    fontSize: Theme.fontSizeXs
                                    fontWeight: Theme.weightEmphasis
                                }
                                MText {
                                    Layout.fillWidth: true
                                    text: qsTr("监听生图输出目录自动收录")
                                    color: Theme.textMuted
                                    fontSize: Theme.fontSizeXs
                                    wrap: true
                                }
                            }
                            MButton {
                                //: 按钮，动词：打开对应的 AI 整理工具
                                text: qsTr("打开")
                                variant: "default"
                                compact: true
                                pill: true
                                enabled: LibraryController.libraryOpen
                                onClicked: AiMcpController.setWatchInboxModalOpen(true)
                            }
                        }
                    }
                }
            ]
        }
            }
        }
    }
}
