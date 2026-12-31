pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

/// 统一插件卡片（同时支持 Sidecar 扩展插件与 L3 原生编解码插件；亮色精致卡片 / 深色微光描边双主题）。
Rectangle {
    id: pCard

    property var pluginData: ({})
    property var selectedAssetIds: []
    property bool compactGrid: false
    property bool detailsExpanded: false
    property bool settingsExpanded: false
    property bool uninstallConfirmOpen: false
    property bool managedState: false
    property var initialDraftSettings: null
    property var draftSettings: ({})

    signal detailsToggled(string pluginId, bool expanded)
    signal settingsToggled(string pluginId, bool expanded)
    signal draftSettingsEdited(string pluginId, var draft)
    signal draftSettingsSaved(string pluginId)

    readonly property bool isL3: pluginData.isL3 === true
    readonly property string pid: String(pluginData.id || pluginData.name || "")
    readonly property string pName: String(pluginData.name || pid)
    readonly property string pVersion: String(pluginData.version || "1.0.0")
    readonly property string pAuthor: {
        if (pCard.isL3) return qsTr("格式编解码") + " · " + String(pluginData.spdxLicense || "GPL-3.0")
        const raw = pluginData.author ? String(pluginData.author).trim() : ""
        if (raw.length > 0) return raw
        return pCard.pOfficial ? qsTr("MiaoPic 官方") : qsTr("第三方")
    }
    readonly property string pDesc: {
        if (pCard.isL3) {
            const dec = (pluginData.decodeExts || []).join(", ")
            const enc = (pluginData.encodeExts || []).join(", ")
            return qsTr("解码: %1").arg(String(dec || "—")) + (enc.length > 0 ? ("  ·  " + qsTr("编码: %1").arg(String(enc))) : "")
        }
        return String(pluginData.description || "")
    }
    readonly property bool pOfficial: pluginData.official === true
    readonly property bool pEnabled: pCard.isL3 ? true : (pluginData.enabled !== false)
    readonly property bool pResolved: pCard.isL3 ? true : (pluginData.entryResolved === true)
    readonly property string pEntryError: pluginData.entryError ? String(pluginData.entryError) : ""
    readonly property string pRuntimeLabel: pCard.isL3
        ? "Native ABI"
        : (({ python: "Python", node: "Node.js" })[String(pluginData.runtime || "")] || "Native")
    readonly property var pPerms: pluginData.permissions ? pluginData.permissions : []
    readonly property var pActions: pluginData.actions ? pluginData.actions : []
    readonly property var pSettings: pluginData.settings ? pluginData.settings : []
    readonly property var pSearchFields: pluginData.searchFields ? pluginData.searchFields : []
    readonly property bool isThisRunning: !pCard.isL3 && PluginController.running && PluginController.runningPluginId === pCard.pid
    readonly property bool isActiveVisual: pCard.pEnabled && pCard.pResolved
    readonly property bool hasWarning: !pCard.isL3 && !pCard.pResolved

    // 跟随当前主题强调色（缺少运行组件时保留语义警示琥珀色）
    readonly property color cardAccent: pCard.hasWarning ? Theme.statusBusy : Theme.accent
    readonly property color cardAccentText: pCard.hasWarning ? Theme.statusBusy : Theme.accentText
    readonly property color cardAccentSoft: pCard.hasWarning ? Theme.statusBusySoft : Theme.accentSoft
    readonly property color cardAccentRing: pCard.hasWarning ? Theme.statusBusyRing : Theme.accentRing

    readonly property string cardIconName: {
        if (pCard.isL3) return "cpu"
        if (pCard.pid.indexOf("convert") >= 0) return "import"
        if (pCard.pid.indexOf("exif") >= 0 || pCard.pid.indexOf("ai") >= 0) return "smart"
        const rt = String(pluginData.runtime || "")
        if (rt === "python" || rt === "node") return "code"
        if (pCard.pSearchFields.length > 0) return "search"
        return "package"
    }

    readonly property string statusText: {
        if (pCard.isL3) return qsTr("已加载")
        if (pCard.isThisRunning) return qsTr("运行中")
        if (pCard.hasWarning) return qsTr("缺少组件")
        return pCard.pEnabled ? qsTr("已启用") : qsTr("已停用")
    }

    readonly property string categoryHint: {
        if (pCard.isL3) return String(pluginData.spdxLicense || "GPL-3.0")
        if (pCard.hasWarning) return qsTr("需配置环境")
        if (!pCard.pEnabled) return qsTr("已停用")
        return pCard.pOfficial ? qsTr("官方内置") : pCard.pRuntimeLabel
    }

    function syncDraftSettings(): void {
        const vals = pluginData && pluginData.settingValues ? pluginData.settingValues : ({})
        const cached = pCard.initialDraftSettings
        const next = ({})
        for (let i = 0; i < pSettings.length; ++i) {
            const def = pSettings[i], k = String(def.key)
            if (cached && cached[k] !== undefined) next[k] = cached[k]
            else next[k] = (vals && vals[k] !== undefined) ? vals[k] : def.default
        }
        pCard.draftSettings = next
    }

    function setDraftValue(key: string, val: var): void {
        const next = Object.assign({}, pCard.draftSettings)
        next[key] = val
        pCard.draftSettings = next
        pCard.draftSettingsEdited(pCard.pid, next)
    }

    Component.onCompleted: syncDraftSettings()
    onPluginDataChanged: if (!settingsExpanded) syncDraftSettings()

    Layout.fillWidth: true
    Layout.alignment: Qt.AlignTop
    implicitHeight: cardCol.implicitHeight + 32
    radius: Theme.radiusCard
    antialiasing: true

    color: cardHover.containsMouse ? Theme.bgCardHover : Theme.bgCard

    border.width: 1
    border.color: (pCard.detailsExpanded || pCard.hasWarning) ? pCard.cardAccentRing : Theme.borderCard

    Behavior on color { ColorAnimation { duration: Theme.animFast } }
    Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

    // 深色模式轻盈微光渐变光晕（跟随主题强调色，保留高度通透感）
    Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        radius: Math.max(0, pCard.radius - 1)
        antialiasing: true
        visible: Theme.isDark && (pCard.isActiveVisual || pCard.hasWarning)
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Qt.rgba(pCard.cardAccent.r, pCard.cardAccent.g, pCard.cardAccent.b, 0.08) }
            GradientStop { position: 0.38; color: Qt.rgba(pCard.cardAccent.r, pCard.cardAccent.g, pCard.cardAccent.b, 0.01) }
            GradientStop { position: 1.0; color: Qt.rgba(pCard.cardAccent.r, pCard.cardAccent.g, pCard.cardAccent.b, 0.04) }
        }
    }

    // 卡片点击展开抽屉（位于内容底层，确保开关和按钮优先接收点击）
    MouseArea {
        id: cardHover
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            const next = !pCard.detailsExpanded
            if (!pCard.managedState) pCard.detailsExpanded = next
            pCard.detailsToggled(pCard.pid, next)
        }
    }

    ColumnLayout {
        id: cardCol
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
        spacing: 12

        // 主信息行：左侧圆角图标框 + 中间标题/作者/版本胶囊 + 右侧状态胶囊/动画开关
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            // 44×44 圆角图标徽章（柔和无边框色块）
            Rectangle {
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: pCard.compactGrid ? 40 : 44
                implicitHeight: pCard.compactGrid ? 40 : 44
                radius: 10
                color: (pCard.isActiveVisual || pCard.hasWarning)
                    ? pCard.cardAccentSoft
                    : Theme.bgChip
                border.width: 0

                MIcon {
                    anchors.centerIn: parent
                    name: pCard.cardIconName
                    size: pCard.compactGrid ? 18 : 20
                    color: (pCard.isActiveVisual || pCard.hasWarning) ? pCard.cardAccentText : Theme.textMuted
                }
            }

            // 中间信息列：标题 + 作者 + 底部胶囊行
            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 5

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    MText {
                        Layout.fillWidth: true
                        text: pCard.pName
                        color: pCard.pEnabled ? Theme.textPrimary : Theme.textSecondary
                        fontSize: Theme.fontSizeMd
                        fontWeight: Theme.weightEmphasis
                        elideRight: true
                    }
                }

                MText {
                    Layout.fillWidth: true
                    text: pCard.pAuthor
                    color: Theme.textMuted
                    fontSize: Theme.fontSizeXs
                    elideRight: true
                }

                // 亮色模式下展示彩色版本/状态胶囊；深色模式下展示简要描述或动作数（版本号放右下角与参考图呼应）
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 2
                    spacing: 6

                    // 统一明暗信息架构：始终展示版本胶囊 + 警告/动作胶囊 + 简介
                    Rectangle {
                        implicitWidth: verLbl.implicitWidth + 12
                        implicitHeight: 20
                        radius: Math.round(implicitHeight * 0.5)
                        color: (pCard.pEnabled || pCard.hasWarning)
                            ? pCard.cardAccentSoft
                            : Theme.bgChip
                        border.width: 0
                        MText {
                            id: verLbl
                            anchors.centerIn: parent
                            text: "v" + pCard.pVersion
                            color: (pCard.pEnabled || pCard.hasWarning) ? pCard.cardAccentText : Theme.textMuted
                            fontSize: Theme.fontSize2xs
                            fontFamily: Theme.fontMono
                            tabularNums: true
                        }
                    }

                    // 警告 / 扩展特性小胶囊
                    Rectangle {
                        visible: pCard.hasWarning || (!pCard.compactGrid && !pCard.isL3 && pCard.pActions.length > 0)
                        implicitWidth: warnBadgeTxt.implicitWidth + 12
                        implicitHeight: 20
                        radius: Theme.radiusXs
                        color: pCard.hasWarning ? Theme.statusBusySoft : Theme.bgChip
                        MText {
                            id: warnBadgeTxt
                            anchors.centerIn: parent
                            text: pCard.hasWarning ? qsTr("缺少运行组件") : qsTr("%n 项动作", "", pCard.pActions.length)
                            color: pCard.hasWarning ? Theme.statusBusy : Theme.textSecondary
                            fontSize: Theme.fontSize2xs
                            tabularNums: true
                        }
                    }

                    MText {
                        visible: !pCard.compactGrid && pCard.pDesc.length > 0
                        Layout.fillWidth: true
                        text: pCard.pDesc
                        color: Theme.textSecondary
                        fontSize: Theme.fontSizeXs
                        elideRight: true
                    }
                }
            }

            // 右侧状态与动画拨动开关列
            ColumnLayout {
                Layout.alignment: Qt.AlignVCenter
                spacing: 6

                RowLayout {
                    Layout.alignment: Qt.AlignRight
                    spacing: 8

                    // 独立全局工具类插件（selection == "none"）直接提供卡片头一键启动，无需先展开抽屉
                    MButton {
                        visible: !pCard.isL3 && pCard.pEnabled && pCard.pResolved && !pCard.isThisRunning
                            && pCard.pActions.length === 1
                            && String(pCard.pActions[0].selection || "").toLowerCase() === "none"
                        //: 按钮（动词）：插件动作自己没有标题时，用它作为「运行该动作」的按钮文字
                        text: pCard.pActions.length > 0 ? String(pCard.pActions[0].title || qsTr("运行")) : qsTr("运行")
                        compact: true
                        variant: "primary"
                        enabled: !PluginController.running
                        onClicked: PluginController.runAction(pCard.pid, String(pCard.pActions[0].id), [], ({}), "pluginManager")
                    }

                    MButton {
                        visible: pCard.isThisRunning
                        //: 按钮（动词）：中止正在运行的插件动作
                        text: qsTr("中止")
                        compact: true
                        variant: "danger"
                        onClicked: PluginController.cancelRunningAction()
                    }

                    // 状态胶囊（明暗双态统一呈现）
                    Rectangle {
                        implicitWidth: stPillTxt.implicitWidth + 14
                        implicitHeight: 22
                        radius: Math.round(implicitHeight * 0.5)
                        color: (pCard.isActiveVisual || pCard.hasWarning)
                            ? pCard.cardAccentSoft
                            : Theme.bgChip
                        border.width: 0
                        MText {
                            id: stPillTxt
                            anchors.centerIn: parent
                            text: pCard.statusText
                            color: (pCard.isActiveVisual || pCard.hasWarning) ? pCard.cardAccentText : Theme.textMuted
                            fontSize: Theme.fontSizeXs
                            fontWeight: Theme.weightEmphasis
                        }
                    }

                    // 统一药丸拨动开关（Sidecar 插件启停，跟随主题强调色）
                    MToggleSwitch {
                        visible: !pCard.isL3
                        checked: pCard.pEnabled
                        onToggled: (next) => PluginController.setPluginEnabled(pCard.pid, next)
                    }
                }

                // 右下角：统一展示分类提示 + 展开箭头
                RowLayout {
                    Layout.alignment: Qt.AlignRight
                    spacing: 4
                    MText {
                        Layout.alignment: Qt.AlignVCenter
                        text: pCard.categoryHint
                        color: Theme.textMuted
                        fontSize: Theme.fontSizeXs
                        fontFamily: Theme.fontSans
                    }
                    MIcon {
                        Layout.alignment: Qt.AlignVCenter
                        name: "chevron-down"
                        size: 12
                        color: Theme.textMuted
                        rotation: pCard.detailsExpanded ? 180 : 0
                        Behavior on rotation { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                    }
                }
            }
        }

        // 运行中实时进度条（长耗时任务如整库转换）
        ColumnLayout {
            Layout.fillWidth: true
            visible: pCard.isThisRunning && PluginController.progressMessage.length > 0
            spacing: 5

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                MText {
                    Layout.fillWidth: true
                    text: PluginController.progressMessage
                    color: Theme.textSecondary
                    fontSize: Theme.fontSizeXs
                    elideRight: true
                }
                MText {
                    visible: PluginController.progressPercent >= 0
                    text: Math.round(PluginController.progressPercent) + "%"
                    color: Theme.accentText
                    fontSize: Theme.fontSizeXs
                    fontFamily: Theme.fontMono
                    tabularNums: true
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 4
                radius: 2
                color: Theme.bgTrack
                clip: true
                Rectangle {
                    anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                    width: PluginController.progressPercent >= 0
                        ? parent.width * (Math.min(100, Math.max(0, PluginController.progressPercent)) / 100.0)
                        : parent.width * 0.25
                    radius: 2
                    color: Theme.accent
                    Behavior on width { NumberAnimation { duration: Theme.animInstant; easing.type: Easing.OutCubic } }
                }
            }
        }

        // ═════════════ 展开后的详情、动作与声明式设置抽屉 ═════════════
        ColumnLayout {
            Layout.fillWidth: true
            visible: pCard.detailsExpanded
            spacing: 12

            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderDivider }

            MText {
                Layout.fillWidth: true
                visible: pCard.pDesc.length > 0
                text: pCard.pDesc
                color: Theme.textBody
                fontSize: Theme.fontSizeXs
                wrap: true
            }

            MText {
                Layout.fillWidth: true
                visible: pCard.hasWarning && pCard.pEntryError.length > 0
                text: qsTr("诊断提示：%1").arg(String(pCard.pEntryError))
                color: Theme.statusBusy
                fontSize: Theme.fontSizeXs
                wrap: true
            }

            // L3 编解码插件路径详情
            MText {
                Layout.fillWidth: true
                visible: pCard.isL3 && String(pCard.pluginData.libraryPath || "").length > 0
                text: qsTr("动态库路径：%1").arg(String(pCard.pluginData.libraryPath || ""))
                color: Theme.textMuted
                fontSize: Theme.fontSizeXs
                fontFamily: Theme.fontMono
                elideRight: true
            }

            // Omni-Bar 搜索字段徽章
            RowLayout {
                Layout.fillWidth: true
                visible: !pCard.isL3 && pCard.pSearchFields.length > 0
                spacing: 6
                //: 插件详情里的小标题：这个插件给搜索栏新增了哪些可用的搜索字段
                MText { text: qsTr("搜索指令"); color: Theme.textMuted; fontSize: Theme.fontSizeXs }
                Flow {
                    Layout.fillWidth: true
                    spacing: 4
                    Repeater {
                        model: pCard.pSearchFields
                        delegate: Rectangle {
                            id: sfPill
                            required property var modelData
                            implicitWidth: sfTxt.implicitWidth + 12
                            implicitHeight: 20
                            radius: 10
                            color: Theme.accentSoft
                            border.width: 0
                            MText {
                                id: sfTxt
                                anchors.centerIn: parent
                                text: String(sfPill.modelData.fieldKey || "") + " (" + String(sfPill.modelData.label || "") + ")"
                                color: Theme.accentText
                                fontSize: Theme.fontSizeXs
                            }
                        }
                    }
                }
            }

            // 权限标签
            RowLayout {
                Layout.fillWidth: true
                visible: !pCard.isL3 && pCard.pPerms.length > 0
                spacing: 6
                //: 插件详情里的小标题：这个插件在清单里声明要用到的权限
                MText { text: qsTr("声明权限"); color: Theme.textMuted; fontSize: Theme.fontSizeXs }
                Flow {
                    Layout.fillWidth: true
                    spacing: 4
                    Repeater {
                        model: pCard.pPerms
                        delegate: Rectangle {
                            id: permItem
                            required property string modelData
                            implicitWidth: permTxt.implicitWidth + 12
                            implicitHeight: 20
                            radius: 10
                            color: Theme.bgChip
                            border.width: 0
                            MText {
                                id: permTxt
                                anchors.centerIn: parent
                                text: permItem.modelData
                                color: Theme.textSecondary
                                fontSize: Theme.fontSizeXs
                            }
                        }
                    }
                }
            }

            // 操作按钮栏（运行动作 / 设置 / 清理数据 / 卸载）
            Flow {
                Layout.fillWidth: true
                visible: !pCard.isL3
                spacing: 6

                MButton {
                    visible: pCard.isThisRunning
                    text: qsTr("中止运行")
                    compact: true
                    variant: "danger"
                    onClicked: PluginController.cancelRunningAction()
                }
                Repeater {
                    model: pCard.pActions
                    delegate: MButton {
                        id: runActBtn
                        required property var modelData
                        text: String(runActBtn.modelData.title)
                        compact: true
                        variant: "primary"
                        enabled: pCard.pEnabled && pCard.pResolved && !PluginController.running
                        onClicked: PluginController.runAction(pCard.pid, String(runActBtn.modelData.id), pCard.selectedAssetIds, ({}), "pluginManager")
                    }
                }
                MButton {
                    visible: pCard.pSettings.length > 0
                    text: pCard.settingsExpanded ? qsTr("收起设置") : qsTr("插件设置")
                    compact: true
                    active: pCard.settingsExpanded
                    onClicked: {
                        const next = !pCard.settingsExpanded
                        if (next) pCard.syncDraftSettings()
                        if (!pCard.managedState) pCard.settingsExpanded = next
                        pCard.settingsToggled(pCard.pid, next)
                    }
                }
                MButton {
                    id: cleanupBtn
                    property bool armed: false
                    text: armed ? qsTr("确认清理数据") : qsTr("清理数据…")
                    variant: armed ? "danger" : "ghost"
                    compact: true
                    enabled: !LibraryController.readOnly
                    Timer {
                        id: cleanupArmTimer
                        interval: 4000
                        repeat: false
                        onTriggered: cleanupBtn.armed = false
                    }
                    onClicked: {
                        if (!armed) { armed = true; cleanupArmTimer.restart(); return }
                        cleanupArmTimer.stop()
                        armed = false
                        PluginController.cleanupPluginData(pCard.pid)
                    }
                }
                MButton {
                    visible: !pCard.pOfficial
                    //: 按钮（动词）：把这个第三方插件从本机移除（uninstall），不是「卸下 / 停用」
                    text: qsTr("卸载")
                    compact: true
                    variant: "danger"
                    enabled: !PluginController.importing && !pCard.isThisRunning
                    onClicked: pCard.uninstallConfirmOpen = !pCard.uninstallConfirmOpen
                }
            }

            // 内联卸载确认条（仅第三方插件）
            Rectangle {
                Layout.fillWidth: true
                visible: pCard.uninstallConfirmOpen && !pCard.pOfficial && !pCard.isL3
                implicitHeight: uninstRow.implicitHeight + 12
                radius: Theme.radiusSm
                color: Theme.dangerSoft
                border.width: 1
                border.color: Theme.dangerRing

                RowLayout {
                    id: uninstRow
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 10; rightMargin: 10 }
                    spacing: 8
                    MText { Layout.fillWidth: true; text: qsTr("确认卸载「%1」并清理其数据？").arg(String(pCard.pName)); color: Theme.statusError; fontSize: Theme.fontSizeXs; wrap: true }
                    MButton { text: qsTr("取消"); compact: true; variant: "ghost"; onClicked: pCard.uninstallConfirmOpen = false }
                    MButton { text: qsTr("确认卸载"); compact: true; variant: "danger"; onClicked: { pCard.uninstallConfirmOpen = false; PluginController.uninstallPlugin(pCard.pid, true) } }
                }
            }

            // 声明式插件设置面板（抽离至独立组件 PluginSettingsForm）
            PluginSettingsForm {
                Layout.fillWidth: true
                visible: !pCard.isL3 && pCard.settingsExpanded && pCard.pSettings.length > 0
                pluginId: pCard.pid
                settingsSchema: pCard.pSettings
                draftSettings: pCard.draftSettings
                onDraftValueChanged: (key, val) => pCard.setDraftValue(key, val)
                onSaveRequested: {
                    pCard.draftSettingsSaved(pCard.pid)
                    PluginController.savePluginSettings(pCard.pid, pCard.draftSettings)
                }
            }
        }
    }
}
