// PreferencesLocalAiSection.qml — 偏好设置：本地离线 AI（硬件自适应档位 / 按需模型包 / 显存保护 / 离线搜图与识字）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Dialogs
import QtQuick.Layouts
import MiaoPic

ColumnLayout {
    id: localSec
    spacing: 0

    readonly property var cfg: AiMcpController.localAiConfig || ({})
    readonly property var customCfg: (cfg && cfg.customModel) ? cfg.customModel : ({})
    readonly property var hw: AiMcpController.hardwareProfile || ({})
    readonly property var guard: AiMcpController.vramGuardDecision || ({})
    readonly property var worker: AiMcpController.localWorkerStatus || ({})
    readonly property var vecStats: AiMcpController.vectorStats || ({})
    readonly property var visualStats: (vecStats && vecStats.visual) ? vecStats.visual : ({})

    readonly property bool localEnabled: cfg.enabled !== false
    readonly property string activeTier: cfg.activeTier ? String(cfg.activeTier) : "auto"
    readonly property int idleSecs: Number(cfg.idleUnloadSecs || 30)
    readonly property int vramLimit: Number(cfg.vramLimitPercent || 75)
    readonly property bool yieldFg: cfg.yieldOnForegroundApps !== false
    readonly property bool fallbackCpu: cfg.fallbackToCpuOnYield !== false

    property string importTargetTier: "lite"
    property bool showDownloadSource: false
    property bool showAdvancedSource: false
    property bool showCustomEditor: false
    property bool showVramPolicy: false
    property int customImageSize: Number(customCfg.imageSize || 224)
    property string customNormMode: String(customCfg.normalizeMode || "siglip")

    function mirrorDisplayName(urlText: string): string {
        const u = String(urlText || "").trim()
        if (u.length === 0 || u.indexOf("modelscope.cn") >= 0) return qsTr("魔搭（国内推荐）")
        if (u.indexOf("hf-mirror.com") >= 0) return qsTr("HF 镜像")
        if (u.indexOf("huggingface.co") >= 0) return qsTr("官方源")
        return u
    }

    function idleLabel(secs: int): string {
        if (secs >= 60 && secs % 60 === 0) return qsTr("%n 分钟", "", secs / 60)
        return qsTr("%n 秒", "", secs)
    }

    function saveCustomModelFields(): void {
        AiMcpController.saveLocalAiConfig({
            customModel: {
                name: customNameInput.text.trim() || qsTr("自定义模型"),
                visionSource: customVisionInput.text.trim(),
                textSource: customTextInput.text.trim(),
                tokenizerSource: customTokInput.text.trim(),
                ocrDetSource: customOcrDetInput.text.trim(),
                ocrRecSource: customOcrRecInput.text.trim(),
                ocrDictSource: customOcrDictInput.text.trim(),
                imageSize: localSec.customImageSize,
                normalizeMode: localSec.customNormMode
            }
        })
    }

    function syncInputsFromConfig(): void {
        const c = localSec.cfg || ({})
        const cm = (c && c.customModel) ? c.customModel : ({})
        mirrorInput.text = String(c.mirrorBaseUrl || "https://modelscope.cn/models")
        runtimeUrlInput.text = String(c.runtimeDownloadUrl || "")
        modelsDirInput.text = String(c.modelsDir || "")
        customNameInput.text = String(cm.name || qsTr("自定义模型"))
        customVisionInput.text = String(cm.visionSource || "")
        customTextInput.text = String(cm.textSource || "")
        customTokInput.text = String(cm.tokenizerSource || "")
        customOcrDetInput.text = String(cm.ocrDetSource || "")
        customOcrRecInput.text = String(cm.ocrRecSource || "")
        customOcrDictInput.text = String(cm.ocrDictSource || "")
        localSec.customImageSize = Number(cm.imageSize || 224)
        localSec.customNormMode = String(cm.normalizeMode || "siglip")
        if (localSec.activeTier === "custom") {
            localSec.showCustomEditor = true
        }
    }

    Component.onCompleted: {
        AiMcpController.refreshLocalAiStatus()
        syncInputsFromConfig()
    }

    Connections {
        target: AiMcpController
        function onLocalAiStateChanged(): void {
            if (!mirrorInput.inputFocused && !runtimeUrlInput.inputFocused && !modelsDirInput.inputFocused
                && !customNameInput.inputFocused && !customVisionInput.inputFocused
                && !customTextInput.inputFocused && !customTokInput.inputFocused
                && !customOcrDetInput.inputFocused && !customOcrRecInput.inputFocused
                && !customOcrDictInput.inputFocused) {
                localSec.syncInputsFromConfig()
            }
        }
    }

    function openImportModelDirDialog(): void {
        if (!importModelDirDialogLoader.active) importModelDirDialogLoader.active = true
        if (importModelDirDialogLoader.item) importModelDirDialogLoader.item.open()
    }

    function openModelsRootDialog(): void {
        if (!modelsRootDialogLoader.active) modelsRootDialogLoader.active = true
        if (modelsRootDialogLoader.item) modelsRootDialogLoader.item.open()
    }

    Loader {
        id: importModelDirDialogLoader
        active: false
        sourceComponent: Component {
            FolderDialog {
                title: qsTr("选择包含本地模型文件的文件夹")
                onAccepted: AiMcpController.importLocalModelDir(localSec.importTargetTier, selectedFolder.toString())
            }
        }
    }

    Loader {
        id: modelsRootDialogLoader
        active: false
        sourceComponent: Component {
            FolderDialog {
                title: qsTr("选择离线模型保存目录")
                onAccepted: {
                    const p = LibraryController.urlToLocalPath(selectedFolder)
                    if (p.length === 0) return
                    modelsDirInput.text = p
                    AiMcpController.saveLocalAiConfig({ modelsDir: p })
                }
            }
        }
    }

    // 1. 总开关与本机显卡状态
    MSettingsRow {
        showDivider: localSec.localEnabled
        title: qsTr("本地离线 AI")
        description: localSec.localEnabled ? qsTr("离线搜图、局部框选找相似与识字") : qsTr("已停用")

        RowLayout {
            spacing: 8
            MPill {
                label: !localSec.localEnabled
                    ? qsTr("已停用")
                    : (localSec.worker.running
                        //: 本地 AI 进程的状态徽章。%1 是距离自动释放显存还剩的秒数，后面的 s 是「秒」的缩写
                        ? qsTr("运行中 · %1s 释放").arg(String(Number(localSec.worker.idleRemainingSecs || 0)))
                        //: 本地 AI 进程的状态徽章：已启用但当前没有在运行（未占用显存）
                        : qsTr("待机"))
                dotColor: !localSec.localEnabled
                    ? Theme.textMuted
                    : (localSec.worker.running ? Theme.accent : Theme.statusOk)
                active: localSec.localEnabled && Boolean(localSec.worker.running)
            }
            MToggleSwitch {
                checked: localSec.localEnabled
                onToggled: (next) => AiMcpController.saveLocalAiConfig({ enabled: next })
            }
        }

        footer: [
            Rectangle {
                visible: localSec.localEnabled
                Layout.fillWidth: true
                implicitHeight: hwCol.implicitHeight + 24
                radius: Theme.radiusCard
                color: Theme.bgSurfaceSubtle
                border.width: 1
                border.color: Theme.borderSubtle

                ColumnLayout {
                    id: hwCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        MText {
                            Layout.fillWidth: true
                            text: String(localSec.hw.gpuName || qsTr("正在检测硬件..."))
                                + (Number(localSec.hw.dedicatedVramMb || 0) > 0
                                    ? (" · " + qsTr("%1 GB 显存").arg(String((Number(localSec.hw.dedicatedVramMb) / 1024.0).toFixed(1))))
                                    : "")
                                + (Number(localSec.hw.systemRamMb || 0) > 0
                                    ? (" · " + qsTr("%1 GB 内存").arg(String((Number(localSec.hw.systemRamMb) / 1024.0).toFixed(0))))
                                    : "")
                            color: Theme.textEmphasis
                            fontSize: Theme.fontSizeXs
                            fontWeight: Theme.weightEmphasis
                            elideRight: true
                        }
                        MButton {
                            visible: Boolean(localSec.worker.running)
                            text: qsTr("释放显存")
                            variant: "ghost"
                            compact: true
                            onClicked: AiMcpController.stopLocalWorker()
                        }
                        MButton {
                            text: qsTr("刷新")
                            variant: "ghost"
                            compact: true
                            onClicked: AiMcpController.refreshLocalAiStatus()
                        }
                    }

                    // 显存占用进度条
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        visible: Number(localSec.hw.dedicatedVramMb || 0) > 0

                        MText {
                            text: qsTr("显存 %1%").arg(String(Math.round(Number(localSec.hw.vramUsagePercent || 0))))
                            color: Theme.textMuted
                            fontFamily: Theme.fontMono
                            tabularNums: true
                            fontSize: Theme.fontSizeXs
                        }
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 6
                            radius: 3
                            color: Theme.bgTrack
                            Rectangle {
                                height: parent.height
                                radius: 3
                                width: Math.max(4, parent.width * Math.min(1.0, Number(localSec.hw.vramUsagePercent || 0) / 100.0))
                                color: Number(localSec.hw.vramUsagePercent || 0) >= localSec.vramLimit
                                    ? Theme.statusBusy : Theme.accent
                            }
                        }
                        MText {
                            text: qsTr("上限 %1%").arg(String(localSec.vramLimit))
                            color: Theme.textMuted
                            fontFamily: Theme.fontMono
                            tabularNums: true
                            fontSize: Theme.fontSizeXs
                        }
                    }

                    MText {
                        Layout.fillWidth: true
                        visible: String(localSec.guard.reason || "").length > 0
                            || String(localSec.hw.recommendationReason || "").length > 0
                        text: String(localSec.guard.reason || "").trim()
                            || String(localSec.hw.recommendationReason || "").trim()
                        color: Theme.textMuted
                        fontSize: Theme.fontSizeXs
                        elideRight: true
                    }
                }
            }
        ]
    }

    // 2. 离线模型包选择与下载源
    MSettingsRow {
        visible: localSec.localEnabled
        title: qsTr("离线模型")

        MOptionChipsRow {
            model: [
                { id: "auto", label: qsTr("自动推荐") },
                { id: "lite", label: qsTr("轻量版") },
                { id: "pro", label: qsTr("高精度版") },
                //: 离线模型档位选项：使用用户自己配置的 ONNX 模型
                { id: "custom", label: qsTr("自定义") }
            ]
            currentValue: localSec.activeTier
            onSelected: (v) => {
                const t = String(v)
                if (t === "custom") localSec.showCustomEditor = true
                AiMcpController.setLocalModelTier(t)
            }
        }

        footer: [
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 8

                // 模型包卡片（默认仅展示轻量版/高精度版；选中「自定义」或已装自定义包时再显示自定义卡片）
                Repeater {
                    model: AiMcpController.modelPacks
                    delegate: Rectangle {
                        id: packCard
                        required property var modelData
                        readonly property string tierId: String(packCard.modelData.tier || "lite")
                        readonly property bool isCustom: packCard.tierId === "custom"
                        readonly property string stateStr: String(packCard.modelData.installState || "not_installed")
                        readonly property bool isReady: packCard.stateStr === "ready"
                        readonly property bool ortReady: Boolean(packCard.modelData.onnxRuntimeReady)
                        readonly property bool showCard: !packCard.isCustom
                            || localSec.activeTier === "custom"
                            || localSec.showCustomEditor
                            || packCard.stateStr !== "not_installed"

                        visible: packCard.showCard
                        Layout.fillWidth: true
                        implicitHeight: packCard.showCard ? (packCol.implicitHeight + 24) : 0
                        radius: Theme.radiusCard
                        color: Boolean(packCard.modelData.active)
                            ? Theme.accentSoft
                            : Theme.bgSurfaceSubtle
                        border.width: 1
                        border.color: Boolean(packCard.modelData.active) ? Theme.accentRing : Theme.borderSubtle

                        ColumnLayout {
                            id: packCol
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                            spacing: 6

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6

                                MText {
                                    text: String(packCard.modelData.title || "")
                                    color: Theme.textEmphasis
                                    fontSize: Theme.fontSizeMd
                                    fontWeight: Theme.weightEmphasis
                                }
                                MPill {
                                    visible: Boolean(packCard.modelData.recommended)
                                    //: 模型包卡片上的徽章，表示根据本机硬件推荐使用这个模型包
                                    label: qsTr("推荐")
                                    active: true
                                }
                                MPill {
                                    visible: Boolean(packCard.modelData.active)
                                    //: 模型包卡片上的徽章，表示当前正在使用这个模型包
                                    label: qsTr("使用中")
                                    active: false
                                }
                                Item { Layout.fillWidth: true }
                                MText {
                                    text: packCard.isReady
                                        //: 模型包安装状态：模型和推理引擎都已装好，可以使用
                                        ? (packCard.ortReady ? qsTr("已就绪")
                                            //: 模型包安装状态：模型文件已齐，但推理引擎（ONNX Runtime）还没安装
                                            : qsTr("待装引擎"))
                                        //: 模型包安装状态：模型文件只下载了一部分
                                        : (packCard.stateStr === "partial" ? qsTr("不完整")
                                            //: 模型包安装状态：自定义模型还没填写模型来源
                                            : (packCard.isCustom ? qsTr("未配置") : qsTr("未下载")))
                                    color: (packCard.isReady && packCard.ortReady) ? Theme.statusOk : Theme.textMuted
                                    fontSize: Theme.fontSizeXs
                                    fontWeight: (packCard.isReady && packCard.ortReady) ? Theme.weightEmphasis : Theme.weightRegular
                                }
                            }

                            MText {
                                Layout.fillWidth: true
                                text: String(packCard.modelData.subtitle || "")
                                color: Theme.textMuted
                                fontSize: Theme.fontSizeXs
                                wrap: true
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.topMargin: 2
                                spacing: 6

                                MText {
                                    Layout.fillWidth: true
                                    text: packCard.isCustom
                                        ? qsTr("已安装 %1 MB").arg(String((Number(packCard.modelData.installedBytes || 0) / (1024 * 1024)).toFixed(0)))
                                        //: 模型包的预计下载体积
                                        : (qsTr("约 %1 MB").arg(String(Number(packCard.modelData.estimatedDownloadMb || 0))) + " · "
                                            + qsTr("峰值显存约 %1 GB").arg(String((Number(packCard.modelData.peakVramMb || 0) / 1024.0).toFixed(1))))
                                    color: Theme.textSecondary
                                    fontSize: Theme.fontSizeXs
                                    wrap: true
                                }

                                MButton {
                                    visible: packCard.isCustom
                                    text: localSec.showCustomEditor ? qsTr("收起参数") : qsTr("配置模型")
                                    variant: "ghost"
                                    compact: true
                                    onClicked: localSec.showCustomEditor = !localSec.showCustomEditor
                                }
                                MButton {
                                    //: 按钮，从本机一个文件夹导入已下载好的模型文件
                                    text: qsTr("导入目录")
                                    variant: "ghost"
                                    compact: true
                                    enabled: !AiMcpController.aiTaskRunning
                                    onClicked: {
                                        localSec.importTargetTier = packCard.tierId
                                        localSec.openImportModelDirDialog()
                                    }
                                }
                                MButton {
                                    text: packCard.isReady
                                        ? (packCard.ortReady ? qsTr("检查更新") : qsTr("补全引擎"))
                                        : (packCard.isCustom ? qsTr("下载/加载") : qsTr("下载"))
                                    variant: (packCard.isReady && packCard.ortReady) ? "default" : "primary"
                                    compact: true
                                    enabled: !AiMcpController.aiTaskRunning
                                    onClicked: {
                                        if (packCard.isCustom) localSec.saveCustomModelFields()
                                        AiMcpController.downloadModelPack(packCard.tierId)
                                    }
                                }
                                MButton {
                                    visible: packCard.stateStr !== "not_installed"
                                    //: 按钮，删除已下载的这个模型包
                                    text: qsTr("删除")
                                    variant: "danger"
                                    compact: true
                                    enabled: !AiMcpController.aiTaskRunning
                                    onClicked: AiMcpController.uninstallModelPack(packCard.tierId)
                                }
                            }
                        }
                    }
                }

                // 自定义 ONNX 模型编辑器（按需展开）
                Rectangle {
                    visible: localSec.showCustomEditor
                    Layout.fillWidth: true
                    implicitHeight: customCol.implicitHeight + 24
                    radius: Theme.radiusCard
                    color: Theme.bgSurfaceSubtle
                    border.width: 1
                    border.color: Theme.borderSubtle

                    ColumnLayout {
                        id: customCol
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                        spacing: 8

                        MText {
                            Layout.fillWidth: true
                            text: qsTr("支持 URL、仓库路径（组织/仓库:文件）或本机路径")
                            color: Theme.textMuted
                            fontSize: Theme.fontSizeXs
                            wrap: true
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            //: 表单字段标签：自定义模型的显示名称
                            MText { text: qsTr("名称"); Layout.preferredWidth: 68; color: Theme.textMuted; fontSize: Theme.fontSizeXs }
                            MTextField { id: customNameInput; Layout.fillWidth: true; placeholder: qsTr("如：我的 SigLIP2 模型") }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            MText { text: qsTr("视觉模型"); Layout.preferredWidth: 68; color: Theme.textMuted; fontSize: Theme.fontSizeXs }
                            MTextField { id: customVisionInput; Layout.fillWidth: true; monospace: true; placeholder: qsTr("vision.onnx 下载链接 / 仓库路径 / 本机路径") }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            MText { text: qsTr("文本模型"); Layout.preferredWidth: 68; color: Theme.textMuted; fontSize: Theme.fontSizeXs }
                            MTextField { id: customTextInput; Layout.fillWidth: true; monospace: true; placeholder: qsTr("可选：text.onnx（用于离线以文搜图）") }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            MText { text: qsTr("分词文件"); Layout.preferredWidth: 68; color: Theme.textMuted; fontSize: Theme.fontSizeXs }
                            MTextField { id: customTokInput; Layout.fillWidth: true; monospace: true; placeholder: qsTr("可选：tokenizer.model 或 tokenizer.json") }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            MText { text: qsTr("OCR 检测"); Layout.preferredWidth: 68; color: Theme.textMuted; fontSize: Theme.fontSizeXs }
                            MTextField { id: customOcrDetInput; Layout.fillWidth: true; monospace: true; placeholder: qsTr("可选：ocr_det.onnx 链接或本机路径") }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            MText { text: qsTr("OCR 识别"); Layout.preferredWidth: 68; color: Theme.textMuted; fontSize: Theme.fontSizeXs }
                            MTextField { id: customOcrRecInput; Layout.fillWidth: true; monospace: true; placeholder: qsTr("可选：ocr_rec.onnx 链接或本机路径") }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            MText { text: qsTr("OCR 字典"); Layout.preferredWidth: 68; color: Theme.textMuted; fontSize: Theme.fontSizeXs }
                            MTextField { id: customOcrDictInput; Layout.fillWidth: true; monospace: true; placeholder: qsTr("可选：inference.yml 或 dict.txt") }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            //: 表单字段标签：模型输入图像的边长（像素），选项为 224 / 256 / 384 / 512
                            MText { text: qsTr("输入尺寸"); Layout.preferredWidth: 68; color: Theme.textMuted; fontSize: Theme.fontSizeXs }
                            MOptionChipsRow {
                                model: [
                                    { id: 224, label: "224" },
                                    { id: 256, label: "256" },
                                    { id: 384, label: "384" },
                                    { id: 512, label: "512" }
                                ]
                                currentValue: localSec.customImageSize
                                onSelected: (v) => { localSec.customImageSize = Number(v) }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            //: 表单字段标签：图像预处理的归一化方式（按 SigLIP 还是 CLIP 的均值 / 方差）
                            MText { text: qsTr("色彩标准"); Layout.preferredWidth: 68; color: Theme.textMuted; fontSize: Theme.fontSizeXs }
                            MOptionChipsRow {
                                model: [
                                    { id: "siglip", label: "SigLIP" },
                                    { id: "clip", label: "CLIP" }
                                ]
                                currentValue: localSec.customNormMode
                                onSelected: (v) => { localSec.customNormMode = String(v) }
                            }
                            Item { Layout.fillWidth: true }
                            MButton {
                                text: qsTr("保存")
                                compact: true
                                onClicked: localSec.saveCustomModelFields()
                            }
                            MButton {
                                text: qsTr("保存并下载")
                                variant: "primary"
                                compact: true
                                enabled: !AiMcpController.aiTaskRunning
                                onClicked: {
                                    localSec.saveCustomModelFields()
                                    AiMcpController.setLocalModelTier("custom")
                                    AiMcpController.downloadModelPack("custom")
                                }
                            }
                        }
                    }
                }

                // 下载源与存储路径（默认折叠为单行摘要，避免常驻干扰）
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: srcWrapCol.implicitHeight + 20
                    radius: Theme.radiusSm
                    color: Theme.bgSurfaceSubtle

                    ColumnLayout {
                        id: srcWrapCol
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            MText {
                                Layout.fillWidth: true
                                text: qsTr("下载源：%1").arg(String(localSec.mirrorDisplayName(mirrorInput.text)))
                                    + (modelsDirInput.text.trim().length > 0 ? (" · " + qsTr("已自定义保存目录")) : "")
                                color: Theme.textSecondary
                                fontSize: Theme.fontSizeXs
                                elideRight: true
                            }
                            MButton {
                                //: 按钮：把已展开的设置区折叠起来
                                text: localSec.showDownloadSource ? qsTr("收起") : qsTr("修改")
                                variant: "ghost"
                                compact: true
                                onClicked: localSec.showDownloadSource = !localSec.showDownloadSource
                            }
                        }

                        ColumnLayout {
                            visible: localSec.showDownloadSource
                            Layout.fillWidth: true
                            spacing: 8

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                MOptionChipsRow {
                                    model: [
                                        { id: "https://modelscope.cn/models", label: qsTr("魔搭（国内推荐）") },
                                        { id: "https://hf-mirror.com", label: qsTr("HF 镜像") },
                                        { id: "https://huggingface.co", label: qsTr("官方源") }
                                    ]
                                    currentValue: {
                                        if (mirrorInput.text.indexOf("modelscope.cn") >= 0) return "https://modelscope.cn/models"
                                        if (mirrorInput.text.indexOf("hf-mirror.com") >= 0) return "https://hf-mirror.com"
                                        if (mirrorInput.text.indexOf("huggingface.co") >= 0) return "https://huggingface.co"
                                        return ""
                                    }
                                    onSelected: (v) => {
                                        const url = String(v)
                                        mirrorInput.text = url
                                        AiMcpController.saveLocalAiConfig({ mirrorBaseUrl: url })
                                    }
                                }
                                Item { Layout.fillWidth: true }
                                MButton {
                                    //: 按钮：把「推理引擎下载地址」和「模型保存目录」这两项高级设置折叠起来
                                    text: localSec.showAdvancedSource ? qsTr("收起高级")
                                        //: 按钮：展开「推理引擎下载地址」和「模型保存目录」这两项高级设置
                                        : qsTr("引擎与目录")
                                    compact: true
                                    variant: "ghost"
                                    onClicked: localSec.showAdvancedSource = !localSec.showAdvancedSource
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                MTextField {
                                    id: mirrorInput
                                    Layout.fillWidth: true
                                    monospace: true
                                    //: {repo} 和 {path} 是程序识别的模板占位符，必须原样保留
                                    placeholder: qsTr("自定义下载源地址，支持 {repo} 和 {path} 模板")
                                }
                                MButton {
                                    text: qsTr("保存")
                                    compact: true
                                    onClicked: AiMcpController.saveLocalAiConfig({ mirrorBaseUrl: mirrorInput.text.trim() })
                                }
                            }

                            ColumnLayout {
                                visible: localSec.showAdvancedSource
                                Layout.fillWidth: true
                                spacing: 6

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    MText {
                                        //: 表单字段标签：推理引擎（ONNX Runtime 运行时）的下载地址
                                        text: qsTr("引擎源")
                                        Layout.preferredWidth: 54
                                        color: Theme.textMuted
                                        fontSize: Theme.fontSizeXs
                                    }
                                    MTextField {
                                        id: runtimeUrlInput
                                        Layout.fillWidth: true
                                        monospace: true
                                        placeholder: qsTr("留空使用微软官方 DirectML 运行时（支持 .nupkg/.zip/.dll）")
                                    }
                                    MButton {
                                        text: qsTr("保存")
                                        compact: true
                                        onClicked: AiMcpController.saveLocalAiConfig({ runtimeDownloadUrl: runtimeUrlInput.text.trim() })
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    MText {
                                        //: 表单字段标签（名词）：离线模型文件的保存目录
                                        text: qsTr("保存目录")
                                        Layout.preferredWidth: 54
                                        color: Theme.textMuted
                                        fontSize: Theme.fontSizeXs
                                    }
                                    MTextField {
                                        id: modelsDirInput
                                        Layout.fillWidth: true
                                        monospace: true
                                        placeholder: qsTr("留空默认存放在系统本地数据目录")
                                    }
                                    MButton {
                                        //: 按钮，打开文件夹选择对话框来选模型保存目录
                                        text: qsTr("选择")
                                        compact: true
                                        onClicked: localSec.openModelsRootDialog()
                                    }
                                    MButton {
                                        text: qsTr("保存")
                                        compact: true
                                        onClicked: AiMcpController.saveLocalAiConfig({ modelsDir: modelsDirInput.text.trim() })
                                    }
                                }
                            }
                        }
                    }
                }
            }
        ]
    }

    // 3. 离线搜图与识字索引
    MSettingsRow {
        visible: localSec.localEnabled
        title: qsTr("离线索引与识字")
        //: 索引进度：%1 是已建立索引的图片数，%2 是素材库图片总数
        description: qsTr("已索引 %1 / %2 张").arg(String(Number(localSec.visualStats.indexedAssets || 0)))
            .arg(String(Number(localSec.vecStats.totalAssets || 0)))

        RowLayout {
            spacing: 6
            MButton {
                text: AiMcpController.aiTaskRunning ? qsTr("处理中...") : qsTr("建立索引")
                variant: "primary"
                compact: true
                enabled: LibraryController.libraryOpen && !LibraryController.readOnly && !AiMcpController.aiTaskRunning
                onClicked: AiMcpController.buildVisualIndex([])
            }
            MButton {
                text: qsTr("识别文字")
                compact: true
                enabled: LibraryController.libraryOpen && !LibraryController.readOnly && !AiMcpController.aiTaskRunning
                onClicked: AiMcpController.runLocalOcr([])
            }
            MButton {
                visible: AiMcpController.aiTaskRunning
                text: qsTr("取消")
                variant: "danger"
                compact: true
                onClicked: AiMcpController.cancelAiTask()
            }
        }

        footer: [
            ColumnLayout {
                Layout.fillWidth: true
                visible: AiMcpController.aiTaskRunning
                spacing: 5

                MText {
                    Layout.fillWidth: true
                    text: AiMcpController.aiTaskLabel
                        + (AiMcpController.aiTaskTotal > 0
                            ? (" (" + AiMcpController.aiTaskDone + " / " + AiMcpController.aiTaskTotal + ")")
                            : "")
                        + (AiMcpController.aiTaskCurrentItem.length > 0 ? (" · " + AiMcpController.aiTaskCurrentItem) : "")
                    color: Theme.accent
                    fontSize: Theme.fontSizeXs
                    elideRight: true
                }

                Rectangle {
                    visible: AiMcpController.aiTaskTotal > 0
                    Layout.fillWidth: true
                    implicitHeight: 4
                    radius: 2
                    color: Theme.bgTrack
                    Rectangle {
                        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                        radius: 2
                        width: parent.width * Math.min(1.0, AiMcpController.aiTaskDone / Math.max(1, AiMcpController.aiTaskTotal))
                        color: Theme.accent
                        Behavior on width { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                    }
                }
            }
        ]
    }

    // 4. 显存保护（默认展示一行实时策略摘要，点击展开细调）
    MSettingsRow {
        visible: localSec.localEnabled
        showDivider: false
        title: qsTr("显存保护")
        //: 显存保护策略摘要的一段：空闲多久后自动释放显存。%1 是已带单位的时长，如「30 秒」「1 分钟」
        description: qsTr("空闲 %1释放").arg(String(localSec.idleLabel(localSec.idleSecs))) + " · " + qsTr("上限 %1%").arg(String(localSec.vramLimit))
            //: 显存保护策略摘要的一段：检测到 PS / Blender 等创作软件在前台时，自动把显卡让给它们
            + (localSec.yieldFg ? (" · " + qsTr("创作软件让出")) : "")

        MButton {
            //: 按钮：把已展开的设置区折叠起来
            text: localSec.showVramPolicy ? qsTr("收起") : qsTr("调整")
            variant: "ghost"
            compact: true
            onClicked: localSec.showVramPolicy = !localSec.showVramPolicy
        }

        footer: [
            Rectangle {
                visible: localSec.showVramPolicy
                Layout.fillWidth: true
                implicitHeight: vramCol.implicitHeight + 24
                radius: Theme.radiusCard
                color: Theme.bgSurfaceSubtle
                border.width: 1
                border.color: Theme.borderSubtle

                ColumnLayout {
                    id: vramCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        MText {
                            text: qsTr("空闲自动释放")
                            Layout.preferredWidth: 96
                            color: Theme.textMuted
                            fontSize: Theme.fontSizeXs
                        }
                        MOptionChipsRow {
                            model: [
                                { id: 15, label: qsTr("15 秒") },
                                { id: 30, label: qsTr("30 秒（推荐）") },
                                { id: 60, label: qsTr("1 分钟") },
                                { id: 120, label: qsTr("2 分钟") }
                            ]
                            currentValue: localSec.idleSecs
                            onSelected: (v) => AiMcpController.saveLocalAiConfig({ idleUnloadSecs: Number(v) })
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        MText {
                            text: qsTr("显存占用上限")
                            Layout.preferredWidth: 96
                            color: Theme.textMuted
                            fontSize: Theme.fontSizeXs
                        }
                        MOptionChipsRow {
                            model: [
                                { id: 60, label: "60%" },
                                { id: 75, label: qsTr("75%（推荐）") },
                                { id: 85, label: "85%" }
                            ]
                            currentValue: localSec.vramLimit
                            onSelected: (v) => AiMcpController.saveLocalAiConfig({ vramLimitPercent: Number(v) })
                        }
                    }

                    Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderSubtle }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        MText {
                            Layout.fillWidth: true
                            text: qsTr("使用 PS / Blender 时自动让出显卡")
                            color: Theme.textBody
                            fontSize: Theme.fontSizeXs
                        }
                        MToggleSwitch {
                            compact: true
                            checked: localSec.yieldFg
                            onToggled: (next) => AiMcpController.saveLocalAiConfig({ yieldOnForegroundApps: next })
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        MText {
                            Layout.fillWidth: true
                            text: qsTr("让出显卡时改用 CPU 继续")
                            color: Theme.textBody
                            fontSize: Theme.fontSizeXs
                        }
                        MToggleSwitch {
                            compact: true
                            checked: localSec.fallbackCpu
                            onToggled: (next) => AiMcpController.saveLocalAiConfig({ fallbackToCpuOnYield: next })
                        }
                    }
                }
            }
        ]
    }
}
