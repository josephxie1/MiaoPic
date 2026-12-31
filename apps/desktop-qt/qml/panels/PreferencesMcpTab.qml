// PreferencesMcpTab.qml — 偏好设置：MCP 服务中心（本机服务与接入 / 权限与操作记录 / 外部 MCP 扩展）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

ColumnLayout {
    id: mcpTab
    spacing: 0

    // 二级分区：server（本机服务与接入）| security（权限与操作记录）| external（外部 MCP 扩展）
    property string activeSection: "server"
    property bool showMcpDetails: false
    property bool showIngestManual: false
    property bool showExternalAddForm: false

    readonly property var permissionRows: [
        {
            key: "read",
            fallback: true,
            title: qsTr("查询与看图"),
            desc: qsTr("搜索素材、标签、目录与图片")
        },
        {
            key: "organize",
            fallback: true,
            title: qsTr("整理标签与文件夹"),
            desc: qsTr("改标签、评分、移动与建目录")
        },
        {
            key: "board",
            fallback: true,
            title: qsTr("编辑白板"),
            desc: qsTr("添加、排列与修改白板节点")
        },
        {
            key: "generateExport",
            fallback: false,
            title: qsTr("生图与导出"),
            desc: qsTr("调用生图或导出（需确认）")
        }
    ]

    function permBool(key: string, fallback: bool): bool {
        const p = AiMcpController.mcpPermissions
        if (!p || p[key] === undefined) return fallback
        return Boolean(p[key])
    }

    function togglePerm(key: string, nextVal: bool): void {
        const p = Object.assign({
            read: true,
            organize: true,
            board: true,
            generateExport: false,
            maxBatchItemsWithoutConfirm: Number(AiMcpController.limitsConfig.maxBatchItemsWithoutConfirm || 20),
            allowedExportDirs: []
        }, AiMcpController.mcpPermissions || {})
        p[key] = nextVal
        AiMcpController.updateMcpSettings(AiMcpController.mcpPort, AiMcpController.mcpAutoStart, p)
    }

    property double _lastRefreshMs: 0
    function refreshIfVisible(): void {
        if (!visible) return
        const now = Date.now()
        if (now - _lastRefreshMs < 1500) return
        _lastRefreshMs = now
        AiMcpController.loadConfig()
        AiMcpController.refreshBatches()
        AiMcpController.refreshProposals("pending")
    }

    Component.onCompleted: refreshIfVisible()
    onVisibleChanged: refreshIfVisible()

    // ═══════════════════════ 顶部二级分区导航 ═══════════════════════
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: 4
        Layout.bottomMargin: 12
        spacing: 10

        MOptionChipsRow {
            model: [
                { id: "server", label: qsTr("本机服务与接入") },
                {
                    id: "security",
                    label: AiMcpController.pendingProposalCount > 0
                        ? qsTr("权限与操作记录 (%1)").arg(String(AiMcpController.pendingProposalCount))
                        : qsTr("权限与操作记录")
                },
                {
                    id: "external",
                    label: AiMcpController.externalMcpServers.length > 0
                        ? qsTr("外部 MCP 扩展 (%1)").arg(String(AiMcpController.externalMcpServers.length))
                        : qsTr("外部 MCP 扩展")
                }
            ]
            currentValue: mcpTab.activeSection
            onSelected: (v) => { mcpTab.activeSection = String(v) }
        }

        Item { Layout.fillWidth: true }
    }

    // ═══════════════════════ 分区 1：本机服务与接入（外部工具连入 MiaoPic） ═══════════════════════
    ColumnLayout {
        visible: mcpTab.activeSection === "server"
        Layout.fillWidth: true
        spacing: 0

        // 1. 本机服务总开关
        MSettingsRow {
            title: qsTr("本机服务")
            description: AiMcpController.mcpRunning
                ? ("127.0.0.1:" + AiMcpController.mcpPort + " · " + qsTr("仅本机可连"))
                : qsTr("已停止 · 仅本机 127.0.0.1")

            RowLayout {
                spacing: 8
                MPill {
                    label: AiMcpController.mcpRunning ? qsTr("运行中") : qsTr("已停止")
                    dotColor: AiMcpController.mcpRunning ? Theme.statusOk : Theme.textMuted
                    active: AiMcpController.mcpRunning
                }
                MToggleSwitch {
                    checked: AiMcpController.mcpRunning
                    onToggled: (next) => {
                        if (next) AiMcpController.startMcpServer()
                        else AiMcpController.stopMcpServer()
                    }
                }
            }

            footer: [
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: autoStartRow.implicitHeight + 16
                    radius: Theme.radiusSm
                    color: Theme.bgSurfaceSubtle

                    RowLayout {
                        id: autoStartRow
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 12 }
                        spacing: 8
                        MText {
                            Layout.fillWidth: true
                            text: qsTr("启动时自动开启")
                            color: Theme.textBody
                            fontSize: Theme.fontSizeXs
                        }
                        MToggleSwitch {
                            compact: true
                            checked: AiMcpController.mcpAutoStart
                            onToggled: (next) => AiMcpController.updateMcpSettings(
                                AiMcpController.mcpPort,
                                next,
                                AiMcpController.mcpPermissions
                            )
                        }
                    }
                }
            ]
        }

        // 2. 外部 AI 客户端一键接入（双卡对比 HTTP vs Stdio）
        MSettingsRow {
            title: qsTr("外部 AI 接入")
            description: qsTr("复制 JSON 粘贴到外部 AI 客户端配置")

            footer: [
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        // HTTP 模式卡片
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            Layout.fillHeight: true
                            implicitHeight: httpCardCol.implicitHeight + 24
                            radius: Theme.radiusCard
                            color: Theme.bgSurfaceSubtle
                            border.width: 1
                            border.color: Theme.borderSubtle

                            ColumnLayout {
                                id: httpCardCol
                                anchors.fill: parent
                                anchors.margins: 12
                                spacing: 7

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    MText {
                                        text: qsTr("HTTP 模式")
                                        color: Theme.textPrimary
                                        fontSize: Theme.fontSizeXs
                                        fontWeight: Theme.weightEmphasis
                                    }
                                    MPill { label: qsTr("推荐"); active: true }
                                    Item { Layout.fillWidth: true }
                                }

                                MText {
                                    Layout.fillWidth: true
                                    text: qsTr("Cursor / Windsurf / Antigravity，需开启本机服务")
                                    color: Theme.textMuted
                                    fontSize: Theme.fontSizeXs
                                    wrap: true
                                }

                                Item { Layout.fillHeight: true }

                                MButton {
                                    Layout.topMargin: 2
                                    text: qsTr("复制 HTTP 配置")
                                    variant: "primary"
                                    compact: true
                                    onClicked: AiMcpController.copyHttpMcpConfig()
                                }
                            }
                        }

                        // Stdio 模式卡片
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            Layout.fillHeight: true
                            implicitHeight: stdioCardCol.implicitHeight + 24
                            radius: Theme.radiusCard
                            color: Theme.bgSurfaceSubtle
                            border.width: 1
                            border.color: Theme.borderSubtle

                            ColumnLayout {
                                id: stdioCardCol
                                anchors.fill: parent
                                anchors.margins: 12
                                spacing: 7

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    MText {
                                        text: qsTr("Stdio 桥接")
                                        color: Theme.textPrimary
                                        fontSize: Theme.fontSizeXs
                                        fontWeight: Theme.weightEmphasis
                                    }
                                    //: Stdio 桥接方式的特点标签：外部客户端需要时才自动启动桥接程序
                                    MPill { label: qsTr("按需拉起"); active: false }
                                    Item { Layout.fillWidth: true }
                                }

                                MText {
                                    Layout.fillWidth: true
                                    text: qsTr("Claude Desktop 等命令行客户端，自动拉起")
                                    color: Theme.textMuted
                                    fontSize: Theme.fontSizeXs
                                    wrap: true
                                }

                                Item { Layout.fillHeight: true }

                                MButton {
                                    Layout.topMargin: 2
                                    text: qsTr("复制 Stdio 配置")
                                    variant: "default"
                                    compact: true
                                    onClicked: AiMcpController.copyStdioMcpConfig()
                                }
                            }
                        }
                    }

                    // 连接地址、桥接程序路径与密钥重置（默认收起）
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: mcpDetailWrap.implicitHeight + 18
                        radius: Theme.radiusSm
                        color: Theme.bgSurfaceSubtle

                        ColumnLayout {
                            id: mcpDetailWrap
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 9 }
                            spacing: 6

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                MText {
                                    Layout.fillWidth: true
                                    //: 本机 MCP 服务的连接地址（URL），%1 是地址
                                    text: qsTr("地址：%1").arg(String(AiMcpController.mcpEndpoint))
                                    fontFamily: Theme.fontMono
                                    fontSize: Theme.fontSizeXs
                                    color: Theme.textSecondary
                                    elideRight: true
                                }
                                MButton {
                                    text: mcpTab.showMcpDetails ? qsTr("收起") : qsTr("详情")
                                    variant: "ghost"
                                    compact: true
                                    onClicked: mcpTab.showMcpDetails = !mcpTab.showMcpDetails
                                }
                            }

                            ColumnLayout {
                                visible: mcpTab.showMcpDetails
                                Layout.fillWidth: true
                                spacing: 6

                                MText {
                                    Layout.fillWidth: true
                                    //: Stdio 桥接程序在本机的文件路径，%1 是路径
                                    text: qsTr("桥接：%1").arg(String(AiMcpController.mcpBridgePath))
                                    fontFamily: Theme.fontMono
                                    fontSize: Theme.fontSizeXs
                                    color: Theme.textMuted
                                    elideRight: true
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    MText {
                                        Layout.fillWidth: true
                                        text: qsTr("重置后需重新复制配置")
                                        color: Theme.textMuted
                                        fontSize: Theme.fontSizeXs
                                        wrap: true
                                    }
                                    MButton {
                                        text: qsTr("重置密钥")
                                        variant: "danger"
                                        compact: true
                                        onClicked: AiMcpController.rotateMcpToken()
                                    }
                                }
                            }
                        }
                    }
                }
            ]
        }

        // 3. 浏览器采集插件配对
        MSettingsRow {
            showDivider: false
            title: qsTr("浏览器采集插件")
            description: qsTr("安装插件后自动发现本机 MiaoPic，首次连接弹窗点「允许」即可（也可手动配对）")

            RowLayout {
                spacing: 6
                MButton {
                    text: qsTr("复制配对码")
                    variant: "default"
                    compact: true
                    onClicked: AiMcpController.copyIngestPairingCode()
                }
                MButton {
                    text: mcpTab.showIngestManual ? qsTr("收起") : qsTr("手动配置")
                    variant: "ghost"
                    compact: true
                    onClicked: mcpTab.showIngestManual = !mcpTab.showIngestManual
                }
            }

            footer: [
                ColumnLayout {
                    visible: !AiMcpController.mcpRunning || mcpTab.showIngestManual
                    Layout.fillWidth: true
                    spacing: 8

                    MText {
                        visible: !AiMcpController.mcpRunning
                        Layout.fillWidth: true
                        text: qsTr("需先开启上方「本机服务」")
                        color: Theme.statusBusy
                        fontSize: Theme.fontSizeXs
                        wrap: true
                    }

                    Rectangle {
                        visible: mcpTab.showIngestManual
                        Layout.fillWidth: true
                        implicitHeight: ingCol.implicitHeight + 22
                        radius: Theme.radiusSm
                        color: Theme.bgSurfaceSubtle

                        ColumnLayout {
                            id: ingCol
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 11 }
                            spacing: 8

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                MText {
                                    Layout.fillWidth: true
                                    text: qsTr("采集地址：%1").arg(String(AiMcpController.ingestEndpointBase + "/ingest/web-capture"))
                                    fontFamily: Theme.fontMono
                                    fontSize: Theme.fontSizeXs
                                    color: Theme.textEmphasis
                                    elideRight: true
                                }
                                MButton {
                                    text: qsTr("复制地址")
                                    variant: "ghost"
                                    compact: true
                                    onClicked: AiMcpController.copyIngestEndpoint()
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                MText {
                                    Layout.fillWidth: true
                                    text: qsTr("采集密钥：%1").arg(String(AiMcpController.ingestToken.length > 14
                                        ? (AiMcpController.ingestToken.slice(0, 12) + "••••••••" + AiMcpController.ingestToken.slice(-4))
                                        : qsTr("尚未生成")))
                                    fontFamily: Theme.fontMono
                                    fontSize: Theme.fontSizeXs
                                    color: Theme.textMuted
                                    elideRight: true
                                }
                                MButton {
                                    text: qsTr("复制密钥")
                                    variant: "ghost"
                                    compact: true
                                    onClicked: AiMcpController.copyIngestToken()
                                }
                                MButton {
                                    //: 按钮：作废并重新生成浏览器采集密钥
                                    text: qsTr("重置")
                                    variant: "danger"
                                    compact: true
                                    onClicked: AiMcpController.rotateIngestToken()
                                }
                            }
                        }
                    }
                }
            ]
        }
    }

    // ═══════════════════════ 分区 2：权限与操作记录（按需挂载并常驻缓存） ═══════════════════════
    Loader {
        id: securitySectionLoader
        property bool mounted: false
        visible: mcpTab.activeSection === "security"
        Layout.fillWidth: true
        active: mcpTab.activeSection === "security" || mounted
        onActiveChanged: if (active) mounted = true
        sourceComponent: Component {
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

        // 1. 外部 AI 修改确认方式 + 待审提案快捷入口
        MSettingsRow {
            title: qsTr("修改确认方式")
            description: AiMcpController.mcpApprovalMode === "trust"
                ? qsTr("小批量直接写入，可随时撤销")
                : qsTr("修改前先预览确认（推荐）")

            MOptionChipsRow {
                model: [
                    { id: "strict_diff", label: qsTr("先预览再保存") },
                    { id: "trust", label: qsTr("自动保存") }
                ]
                currentValue: AiMcpController.mcpApprovalMode
                onSelected: (v) => AiMcpController.setMcpApprovalMode(String(v))
            }

            footer: [
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: propRow.implicitHeight + 18
                    radius: Theme.radiusSm
                    color: AiMcpController.pendingProposalCount > 0 ? Theme.accentSoft : Theme.bgSurfaceSubtle
                    border.width: AiMcpController.pendingProposalCount > 0 ? 1 : 0
                    border.color: Theme.accentRing

                    RowLayout {
                        id: propRow
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 10 }
                        spacing: 8

                        Rectangle {
                            implicitWidth: 7
                            implicitHeight: 7
                            radius: 4
                            color: AiMcpController.pendingProposalCount > 0 ? Theme.accent : Theme.statusOk
                        }
                        MText {
                            Layout.fillWidth: true
                            text: !LibraryController.libraryOpen
                                ? qsTr("请先打开素材库")
                                : (AiMcpController.pendingProposalCount > 0
                                    ? qsTr("有 %n 项待确认修改", "", AiMcpController.pendingProposalCount)
                                    : qsTr("暂无待确认修改"))
                            color: AiMcpController.pendingProposalCount > 0 ? Theme.textPrimary : Theme.textSecondary
                            fontSize: Theme.fontSizeXs
                            elideRight: true
                        }
                        MButton {
                            text: AiMcpController.pendingProposalCount > 0
                                //: 按钮：打开外部 AI 修改的预览确认窗口，%1 是待确认的提案数
                                ? qsTr("预览确认 (%1)").arg(String(AiMcpController.pendingProposalCount))
                                //: 按钮：没有待确认修改时，仍可打开预览确认窗口查看
                                : qsTr("查看")
                            variant: AiMcpController.pendingProposalCount > 0 ? "primary" : "default"
                            compact: true
                            pill: true
                            enabled: LibraryController.libraryOpen
                            onClicked: AiMcpController.openDiffPreview("")
                        }
                    }
                }
            ]
        }

        // 2. 分级权限开关（每项配清晰说明）
        MSettingsRow {
            title: qsTr("MCP 权限")
            description: qsTr("只读库禁止写入 · 默认不删原文件")

            footer: [
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: permsCol.implicitHeight + 12
                    radius: Theme.radiusCard
                    color: Theme.bgSurfaceSubtle
                    border.width: 1
                    border.color: Theme.borderSubtle

                    ColumnLayout {
                        id: permsCol
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 }
                        spacing: 0

                        Repeater {
                            model: mcpTab.permissionRows
                            delegate: ColumnLayout {
                                id: permItem
                                required property var modelData
                                required property int index
                                readonly property string pKey: String(permItem.modelData.key)
                                readonly property bool pFallback: Boolean(permItem.modelData.fallback)

                                Layout.fillWidth: true
                                spacing: 0

                                Rectangle {
                                    visible: permItem.index > 0
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 10
                                    Layout.rightMargin: 10
                                    implicitHeight: 1
                                    color: Theme.borderSubtle
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 10
                                    Layout.rightMargin: 10
                                    Layout.topMargin: 8
                                    Layout.bottomMargin: 8
                                    spacing: 10

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        spacing: 2
                                        MText {
                                            text: String(permItem.modelData.title)
                                            color: Theme.textPrimary
                                            fontSize: Theme.fontSizeXs
                                            fontWeight: Theme.weightEmphasis
                                        }
                                        MText {
                                            Layout.fillWidth: true
                                            text: String(permItem.modelData.desc)
                                            color: Theme.textMuted
                                            fontSize: Theme.fontSizeXs
                                            wrap: true
                                        }
                                    }

                                    MToggleSwitch {
                                        compact: true
                                        checked: mcpTab.permBool(permItem.pKey, permItem.pFallback)
                                        onToggled: (next) => mcpTab.togglePerm(permItem.pKey, next)
                                    }
                                }
                            }
                        }
                    }
                }
            ]
        }

        // 3. AI / MCP 批次操作历史与一键撤销
        MSettingsRow {
            showDivider: false
            title: qsTr("操作记录")
            description: qsTr("支持按批次一键撤销")

            MButton {
                text: qsTr("刷新")
                variant: "ghost"
                compact: true
                pill: true
                onClicked: AiMcpController.refreshBatches()
            }

            footer: [
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Rectangle {
                        visible: AiMcpController.actionBatches.length === 0
                        Layout.fillWidth: true
                        implicitHeight: 40
                        radius: Theme.radiusSm
                        color: Theme.bgSurfaceSubtle

                        MText {
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 12 }
                            text: LibraryController.libraryOpen ? qsTr("暂无记录") : qsTr("请先打开素材库")
                            color: Theme.textMuted
                            fontSize: Theme.fontSizeXs
                        }
                    }

                    Repeater {
                        model: AiMcpController.actionBatches
                        delegate: Rectangle {
                            id: batchRow
                            required property var modelData
                            readonly property bool isUndone: String(batchRow.modelData.status) === "undone"
                            Layout.fillWidth: true
                            implicitHeight: 50
                            radius: Theme.radiusSm
                            color: batchHover.hovered ? Theme.bgHover : Theme.bgSurfaceSubtle

                            Behavior on color { ColorAnimation { duration: Theme.animMicro } }
                            HoverHandler { id: batchHover }

                            RowLayout {
                                anchors { fill: parent; leftMargin: 12; rightMargin: 10 }
                                spacing: 8

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    spacing: 3
                                    MText {
                                        Layout.fillWidth: true
                                        text: String(batchRow.modelData.summary || qsTr("未命名批次"))
                                        color: batchRow.isUndone ? Theme.textMuted : Theme.textEmphasis
                                        fontSize: Theme.fontSizeXs
                                        fontWeight: Theme.weightEmphasis
                                        elideRight: true
                                    }
                                    MText {
                                        Layout.fillWidth: true
                                        text: String(batchRow.modelData.clientName || batchRow.modelData.source)
                                            + " · " + qsTr("影响 %n 项", "", Number(batchRow.modelData.affectedCount || 0))
                                            + (batchRow.isUndone ? " · " + qsTr("已撤销") : "")
                                        color: Theme.textMuted
                                        fontSize: Theme.fontSizeXs
                                        elideRight: true
                                    }
                                }

                                MButton {
                                    text: batchRow.isUndone ? qsTr("已撤销") : qsTr("撤销")
                                    compact: true
                                    enabled: !batchRow.isUndone && !LibraryController.readOnly
                                    onClicked: AiMcpController.undoBatch(String(batchRow.modelData.id))
                                }
                            }
                        }
                    }
                }
            ]
        }
            }
        }
    }

    // ═══════════════════════ 分区 3：外部 MCP 扩展（按需挂载并常驻缓存） ═══════════════════════
    Loader {
        id: externalSectionLoader
        property bool mounted: false
        visible: mcpTab.activeSection === "external"
        Layout.fillWidth: true
        active: mcpTab.activeSection === "external" || mounted
        onActiveChanged: if (active) mounted = true
        sourceComponent: Component {
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

        MSettingsRow {
            showDivider: false
            title: qsTr("第三方 MCP 服务")
            description: qsTr("供内置 AI 侧边栏调用 Figma、Notion 等外部工具")

            MButton {
                text: mcpTab.showExternalAddForm ? qsTr("收起") : qsTr("+ 添加")
                variant: mcpTab.showExternalAddForm ? "ghost" : "primary"
                compact: true
                pill: true
                onClicked: mcpTab.showExternalAddForm = !mcpTab.showExternalAddForm
            }

            footer: [
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    // 新增第三方 MCP 服务表单
                    Rectangle {
                        id: extMcpAddBox
                        visible: mcpTab.showExternalAddForm
                        Layout.fillWidth: true
                        implicitHeight: extFormCol.implicitHeight + 26
                        radius: Theme.radiusCard
                        color: Theme.bgSurfaceSubtle
                        border.width: 1
                        border.color: Theme.borderSubtle

                        property string extTransport: "http"

                        ColumnLayout {
                            id: extFormCol
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 13 }
                            spacing: 9

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                MText { text: qsTr("名称"); Layout.preferredWidth: 46; color: Theme.textMuted; fontSize: Theme.fontSizeXs }
                                MTextField {
                                    id: extNameInput
                                    Layout.fillWidth: true
                                    placeholder: "Figma / Notion"
                                }
                                MOptionChipsRow {
                                    model: [
                                        { id: "http", label: "HTTP" },
                                        { id: "stdio", label: "Stdio" }
                                    ]
                                    currentValue: extMcpAddBox.extTransport
                                    onSelected: (v) => { extMcpAddBox.extTransport = String(v) }
                                }
                            }

                            RowLayout {
                                visible: extMcpAddBox.extTransport === "http"
                                Layout.fillWidth: true
                                spacing: 8
                                //: 表单字段名：第三方 MCP 服务的 HTTP 接口地址（URL）
                                MText { text: qsTr("地址"); Layout.preferredWidth: 46; color: Theme.textMuted; fontSize: Theme.fontSizeXs }
                                MTextField {
                                    id: extEndpointInput
                                    Layout.fillWidth: true
                                    monospace: true
                                    placeholder: "http://127.0.0.1:3845/mcp"
                                }
                            }

                            RowLayout {
                                visible: extMcpAddBox.extTransport === "http"
                                Layout.fillWidth: true
                                spacing: 8
                                //: 表单字段名：访问第三方 MCP 服务用的鉴权令牌（Token）
                                MText { text: qsTr("令牌"); Layout.preferredWidth: 46; color: Theme.textMuted; fontSize: Theme.fontSizeXs }
                                MTextField {
                                    id: extTokenInput
                                    Layout.fillWidth: true
                                    secret: true
                                    //: 输入框里的占位提示：这一项可以不填
                                    placeholder: qsTr("可选")
                                }
                            }

                            RowLayout {
                                visible: extMcpAddBox.extTransport === "stdio"
                                Layout.fillWidth: true
                                spacing: 8
                                //: 表单字段名：启动 Stdio 类型 MCP 服务的可执行命令（如 npx、uvx）
                                MText { text: qsTr("命令"); Layout.preferredWidth: 46; color: Theme.textMuted; fontSize: Theme.fontSizeXs }
                                MTextField {
                                    id: extCmdInput
                                    Layout.preferredWidth: 130
                                    monospace: true
                                    placeholder: "npx / uvx"
                                }
                                MTextField {
                                    id: extArgsInput
                                    Layout.fillWidth: true
                                    monospace: true
                                    placeholder: qsTr("参数（空格分隔）")
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.topMargin: 2
                                spacing: 6
                                Item { Layout.fillWidth: true }
                                MButton {
                                    text: qsTr("取消")
                                    variant: "ghost"
                                    compact: true
                                    onClicked: mcpTab.showExternalAddForm = false
                                }
                                MButton {
                                    text: qsTr("保存")
                                    variant: "primary"
                                    compact: true
                                    enabled: extNameInput.text.trim().length > 0
                                        && (extMcpAddBox.extTransport === "http"
                                            ? extEndpointInput.text.trim().length > 0
                                            : extCmdInput.text.trim().length > 0)
                                    onClicked: {
                                        AiMcpController.saveExternalMcpServer(
                                            "", extNameInput.text, extMcpAddBox.extTransport,
                                            extEndpointInput.text, extCmdInput.text, extArgsInput.text,
                                            true, extTokenInput.text
                                        )
                                        extNameInput.text = ""
                                        extEndpointInput.text = ""
                                        extTokenInput.text = ""
                                        extCmdInput.text = ""
                                        extArgsInput.text = ""
                                        mcpTab.showExternalAddForm = false
                                    }
                                }
                            }
                        }
                    }

                    // 空状态提示
                    Rectangle {
                        visible: AiMcpController.externalMcpServers.length === 0 && !mcpTab.showExternalAddForm
                        Layout.fillWidth: true
                        implicitHeight: emptyExtLbl.implicitHeight + 20
                        radius: Theme.radiusSm
                        color: Theme.bgSurfaceSubtle

                        MText {
                            id: emptyExtLbl
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 12 }
                            text: qsTr("暂未添加（让外部 AI 读取本库请见「本机服务与接入」）")
                            color: Theme.textMuted
                            fontSize: Theme.fontSizeXs
                            wrap: true
                        }
                    }

                    Repeater {
                        model: AiMcpController.externalMcpServers
                        delegate: Rectangle {
                            id: extSrvRow
                            required property var modelData
                            Layout.fillWidth: true
                            implicitHeight: 54
                            radius: Theme.radiusSm
                            color: extSrvHover.hovered ? Theme.bgHover : Theme.bgSurfaceSubtle

                            Behavior on color { ColorAnimation { duration: Theme.animMicro } }
                            HoverHandler { id: extSrvHover }

                            RowLayout {
                                anchors { fill: parent; leftMargin: 12; rightMargin: 10 }
                                spacing: 8

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    spacing: 3
                                    RowLayout {
                                        spacing: 6
                                        MText {
                                            text: String(extSrvRow.modelData.name || "")
                                            color: Theme.textEmphasis
                                            fontSize: Theme.fontSizeXs
                                            fontWeight: Theme.weightEmphasis
                                            elideRight: true
                                        }
                                        MPill {
                                            label: String(extSrvRow.modelData.transport || "").toUpperCase()
                                            active: false
                                        }
                                    }
                                    MText {
                                        Layout.fillWidth: true
                                        text: String(extSrvRow.modelData.transport) === "stdio"
                                            ? String(extSrvRow.modelData.command || "")
                                            : String(extSrvRow.modelData.endpoint || "")
                                        color: Theme.textMuted
                                        fontFamily: Theme.fontMono
                                        fontSize: Theme.fontSizeXs
                                        elideRight: true
                                    }
                                }

                                MButton {
                                    text: qsTr("测试连接")
                                    variant: "ghost"
                                    compact: true
                                    onClicked: AiMcpController.testExternalMcpServer(String(extSrvRow.modelData.id))
                                }
                                MButton {
                                    text: qsTr("移除")
                                    compact: true
                                    variant: "danger"
                                    onClicked: AiMcpController.deleteExternalMcpServer(String(extSrvRow.modelData.id))
                                }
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
