// AiChatSidebar.qml — Atelier 右侧悬浮 AI 助手面板（流畅滑入滑出 + 布局直观区分对话角色 + 快捷视觉动作）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import MiaoPic

Item {
    id: sidebarRoot

    property bool open: true
    property Item backdropSource: null
    property bool throttleActive: false
    property bool backdropFrozen: false
    property var selectedAssetIds: []
    property bool attachImages: true
    property bool _appeared: false
    property int glassEpoch: 0
    readonly property bool visualOpen: sidebarRoot.open && sidebarRoot._appeared

    signal requestOpenAiSettings()

    Component.onCompleted: {
        Qt.callLater(() => { sidebarRoot._appeared = true })
        openSettleTimer.restart()
    }
    onOpenChanged: {
        sidebarRoot.glassEpoch += 1
        if (sidebarRoot.open) openSettleTimer.restart()
        else openSettleTimer.stop()
    }
    onWidthChanged: sidebarRoot.glassEpoch += 1
    onHeightChanged: sidebarRoot.glassEpoch += 1

    Timer {
        id: openSettleTimer
        interval: Theme.animNormal + 30
        repeat: false
        onTriggered: if (sidebarRoot.open) sidebarRoot.glassEpoch += 1
    }

    opacity: sidebarRoot.visualOpen ? 1.0 : 0.0
    Behavior on opacity { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }

    transform: Translate {
        id: slideTransform
        x: sidebarRoot.visualOpen ? 0 : 28
        Behavior on x { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutQuart } }
    }

    GlassSurface {
        objectName: "aiChatGlass"
        anchors.fill: parent
        backdropSource: sidebarRoot.backdropSource
        captureEpoch: sidebarRoot.glassEpoch + Math.round(slideTransform.x * 10)
        throttleActive: sidebarRoot.throttleActive
        freezeBackdrop: sidebarRoot.backdropFrozen
        tintColor: Theme.glassAiPanel
        luminosityOpacity: Theme.glassAiLuminosity
        borderColor: Theme.borderHud
        cornerRadius: Theme.radiusInspector
        enableShadow: true
        shadowOffsetY: Theme.isDark ? 10 : 6
        shadowBlur: Theme.isDark ? 24 : 16
    }

    // 拦截点击与滚轮穿透至下层画廊/白板
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
        onWheel: (w) => { w.accepted = true }
    }

    ColumnLayout {
        anchors { fill: parent; leftMargin: 14; rightMargin: 14; topMargin: 12; bottomMargin: 12 }
        spacing: 10

        // 1. 顶部标题栏
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Rectangle {
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: 26
                implicitHeight: 26
                radius: 13
                color: Theme.accentSoft

                MIcon {
                    anchors.centerIn: parent
                    name: "smart"
                    size: 14
                    color: Theme.accentText
                }
            }

            MText {
                Layout.alignment: Qt.AlignVCenter
                Layout.fillWidth: true
                text: qsTr("AI 助手")
                color: Theme.textPrimary
                fontSize: Theme.fontSizeMd
                fontWeight: Theme.weightEmphasis
                elideRight: true
            }

            MButton {
                Layout.alignment: Qt.AlignVCenter
                text: qsTr("新对话")
                variant: "ghost"
                compact: true
                pill: true
                onClicked: AiMcpController.createChatSession(qsTr("新对话"))
            }

            MIconButton {
                Layout.alignment: Qt.AlignVCenter
                iconName: "settings"
                iconSize: 14
                buttonSize: 28
                circular: true
                tooltipText: qsTr("AI 设置")
                onClicked: sidebarRoot.requestOpenAiSettings()
            }

            MIconButton {
                Layout.alignment: Qt.AlignVCenter
                iconName: "close"
                iconSize: 14
                buttonSize: 28
                circular: true
                //: AI 助手面板右上角关闭按钮的提示，指把面板收起来
                tooltipText: qsTr("收起")
                onClicked: AiMcpController.setChatSidebarOpen(false)
            }
        }

        // 2. 会话快速切换条（支持悬停显示极简删除图标清理历史会话）
        Flickable {
            visible: AiMcpController.chatSessions.length > 0
            Layout.fillWidth: true
            implicitHeight: 28
            contentWidth: sessRow.implicitWidth
            clip: true

            Row {
                id: sessRow
                spacing: 4
                Repeater {
                    model: AiMcpController.chatSessions
                    delegate: Rectangle {
                        id: sessChip
                        required property var modelData
                        readonly property string sid: String(sessChip.modelData.id || "")
                        readonly property bool isCur: sessChip.sid === AiMcpController.activeSessionId
                        readonly property bool canDelete: !LibraryController.readOnly
                            && !(AiMcpController.chatBusy && sessChip.isCur)

                        height: 26
                        width: sessInner.implicitWidth + 12
                        radius: 13
                        color: sessChip.isCur
                            ? Theme.accentSoft
                            : (sessHover.hovered ? Theme.bgHover : Theme.bgChip)
                        border.width: sessChip.isCur ? 1 : 0
                        border.color: Theme.accentRing
                        Behavior on color { ColorAnimation { duration: Theme.animMicro } }

                        HoverHandler { id: sessHover }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: AiMcpController.selectChatSession(sessChip.sid)
                        }

                        RowLayout {
                            id: sessInner
                            anchors.centerIn: parent
                            spacing: 4

                            MText {
                                Layout.maximumWidth: 132
                                //: AI 会话没有标题时显示的占位名称
                                text: String(sessChip.modelData.title || qsTr("对话"))
                                color: sessChip.isCur ? Theme.accentText : Theme.textSecondary
                                fontSize: Theme.fontSizeXs
                                fontWeight: sessChip.isCur ? Theme.weightEmphasis : Theme.weightRegular
                                elideRight: true
                            }

                            MIconButton {
                                visible: sessChip.canDelete
                                opacity: sessHover.hovered ? 1.0 : 0.0
                                enabled: sessHover.hovered && sessChip.canDelete
                                iconName: "trash"
                                iconSize: 11
                                buttonSize: 18
                                danger: true
                                circular: true
                                tooltipText: qsTr("删除会话")
                                Behavior on opacity { NumberAnimation { duration: Theme.animMicro } }
                                onClicked: AiMcpController.deleteChatSession(sessChip.sid)
                            }
                        }
                    }
                }
            }
        }

        // 3. 后台批量视觉/语义任务进度条
        Rectangle {
            visible: AiMcpController.aiTaskRunning
            Layout.fillWidth: true
            implicitHeight: taskCol.implicitHeight + 14
            radius: Theme.radiusMd
            color: Theme.accentSoft
            border.width: 1
            border.color: Theme.accentRing

            ColumnLayout {
                id: taskCol
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 10; rightMargin: 8 }
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    MText {
                        Layout.fillWidth: true
                        text: AiMcpController.aiTaskLabel + " · " + AiMcpController.aiTaskDone + "/" + Math.max(1, AiMcpController.aiTaskTotal)
                        color: Theme.accentText
                        fontSize: Theme.fontSizeXs
                        fontWeight: Theme.weightEmphasis
                        tabularNums: true
                        elideRight: true
                    }
                    MButton {
                        //: 按钮：中止正在后台运行的 AI 批量任务
                        text: qsTr("中止")
                        compact: true
                        pill: true
                        variant: "danger"
                        onClicked: AiMcpController.cancelAiTask()
                    }
                }
                MText {
                    visible: AiMcpController.aiTaskCurrentItem.length > 0
                    Layout.fillWidth: true
                    text: AiMcpController.aiTaskCurrentItem
                    color: Theme.textSecondary
                    fontSize: Theme.fontSizeXs
                    elideRight: true
                }
            }
        }

        // 4. 对话消息流（贴底自动跟随，用户上翻阅读时不强制拉回）
        ListView {
            id: msgList
            property bool stickToBottom: true
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 10
            model: AiMcpController.chatMessages
            onMovementEnded: msgList.stickToBottom = (msgList.contentHeight <= msgList.height + 24)
                || (msgList.contentY + msgList.height >= msgList.contentHeight - 36)
            onCountChanged: if (msgList.stickToBottom) Qt.callLater(() => msgList.positionViewAtEnd())
            onContentHeightChanged: if (msgList.stickToBottom && AiMcpController.chatBusy) Qt.callLater(() => msgList.positionViewAtEnd())
            ScrollBar.vertical: MScrollBar {}

            // 极简空态（雕塑感图标 + 索引进度徽章，无冗长说明文案）
            ColumnLayout {
                visible: msgList.count === 0
                anchors.centerIn: parent
                width: Math.min(parent.width - 24, 240)
                spacing: 12

                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    implicitWidth: 52
                    implicitHeight: 52
                    radius: 26
                    color: Theme.bgSurfaceSubtle
                    border.width: 1
                    border.color: Theme.borderSubtle

                    MIcon {
                        anchors.centerIn: parent
                        name: "smart"
                        size: 22
                        color: Theme.accentText
                    }
                }

                MText {
                    Layout.fillWidth: true
                    text: qsTr("画室 AI 助手")
                    color: Theme.textPrimary
                    fontSize: Theme.fontSizeMd
                    fontWeight: Theme.weightEmphasis
                    horizontalAlignment: Text.AlignHCenter
                }

                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    implicitWidth: indexRow.implicitWidth + 16
                    implicitHeight: 24
                    radius: 12
                    color: Theme.bgChip

                    RowLayout {
                        id: indexRow
                        anchors.centerIn: parent
                        spacing: 6
                        Rectangle {
                            implicitWidth: 6
                            implicitHeight: 6
                            radius: 3
                            color: Number(AiMcpController.semanticStats.indexedAssets || 0) > 0 ? Theme.statusOk : Theme.textMuted
                        }
                        MText {
                            text: qsTr("语义索引 %1 / %2").arg(String(Number(AiMcpController.semanticStats.indexedAssets || 0)))
                                .arg(String(Number(AiMcpController.semanticStats.totalAssets || 0)))
                            color: Theme.textSecondary
                            fontFamily: Theme.fontMono
                            tabularNums: true
                            fontSize: Theme.fontSizeXs
                        }
                    }
                }
            }

            delegate: Item {
                id: msgItem
                required property var modelData
                readonly property bool isUser: String(msgItem.modelData.role) === "user"
                readonly property var traces: msgItem.modelData.toolCalls || []
                readonly property string batchId: String(msgItem.modelData.batchId || "")

                width: msgList.width
                implicitHeight: msgBubble.implicitHeight

                // 通过左右布局 + 表面色阶直接区分用户与助手，无需每条重复"你/AI"标签
                Rectangle {
                    id: msgBubble
                    width: msgItem.isUser ? Math.min(parent.width * 0.88, Math.max(88, bubbleCol.implicitWidth + 24)) : parent.width
                    anchors.right: msgItem.isUser ? parent.right : undefined
                    anchors.left: msgItem.isUser ? undefined : parent.left
                    implicitHeight: bubbleCol.implicitHeight + 20
                    radius: Theme.radiusCard
                    color: msgItem.isUser ? Theme.accentSoft : Theme.bgChatAssistant
                    border.width: 1
                    border.color: msgItem.isUser ? Theme.accentRing : Theme.borderSubtle

                    ColumnLayout {
                        id: bubbleCol
                        anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 12; rightMargin: 12; topMargin: 10 }
                        spacing: 7

                        // 工具调用轨迹胶囊
                        Flow {
                            visible: msgItem.traces.length > 0
                            Layout.fillWidth: true
                            spacing: 4
                            Repeater {
                                model: msgItem.traces
                                delegate: Rectangle {
                                    id: traceChip
                                    required property var modelData
                                    implicitWidth: trRow.implicitWidth + 12
                                    implicitHeight: 20
                                    radius: Math.round(implicitHeight * 0.5)
                                    color: traceChip.modelData.ok ? Theme.statusOkSoft : Theme.dangerSoft
                                    RowLayout {
                                        id: trRow
                                        anchors.centerIn: parent
                                        spacing: 4
                                        MIcon {
                                            Layout.alignment: Qt.AlignVCenter
                                            name: traceChip.modelData.ok ? "check" : "close"
                                            size: 10
                                            color: traceChip.modelData.ok ? Theme.statusOkText : Theme.statusError
                                        }
                                        MText {
                                            Layout.alignment: Qt.AlignVCenter
                                            text: String(traceChip.modelData.toolName || "")
                                            fontFamily: Theme.fontMono
                                            fontSize: Theme.fontSize2xs
                                            color: traceChip.modelData.ok ? Theme.statusOkText : Theme.statusError
                                        }
                                    }
                                }
                            }
                        }

                        TextEdit {
                            Layout.fillWidth: true
                            text: String(msgItem.modelData.content || "")
                            color: Theme.textPrimary
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.fontSizeSm
                            font.hintingPreference: Font.PreferNoHinting
                            wrapMode: TextEdit.Wrap
                            readOnly: true
                            selectByMouse: true
                            selectionColor: Theme.textSelectionBg
                            selectedTextColor: Theme.textSelectionFg
                        }

                        // 助手回复操作行：一键复制 + 写库批次原位撤销
                        RowLayout {
                            visible: !msgItem.isUser && (String(msgItem.modelData.content || "").length > 0 || msgItem.batchId.length > 0)
                            Layout.fillWidth: true
                            spacing: 6
                            MText {
                                visible: msgItem.batchId.length > 0
                                text: "#" + msgItem.batchId.slice(0, 8)
                                color: Theme.textMuted
                                fontFamily: Theme.fontMono
                                fontSize: Theme.fontSize2xs
                            }
                            Item { Layout.fillWidth: true }
                            MButton {
                                visible: msgItem.batchId.length > 0
                                //: 按钮：撤销 AI 助手这条回复所做的一批写库修改
                                text: qsTr("撤销")
                                compact: true
                                pill: true
                                variant: "ghost"
                                enabled: !LibraryController.readOnly
                                onClicked: AiMcpController.undoBatch(msgItem.batchId)
                            }
                            MIconButton {
                                visible: String(msgItem.modelData.content || "").length > 0
                                iconName: "copy"
                                iconSize: 12
                                buttonSize: 22
                                circular: true
                                tooltipText: qsTr("复制回复")
                                onClicked: OrganizeController.copyTextToClipboard(String(msgItem.modelData.content || ""), qsTr("AI 回复"))
                            }
                        }
                    }
                }
            }
        }

        // 5. 思考/工具执行实时脉冲指示
        RowLayout {
            visible: AiMcpController.chatBusy
            Layout.fillWidth: true
            spacing: 7

            Rectangle {
                implicitWidth: 7
                implicitHeight: 7
                radius: 4
                color: Theme.accent
                SequentialAnimation on opacity {
                    running: AiMcpController.chatBusy
                    loops: Animation.Infinite
                    NumberAnimation { to: 0.25; duration: Theme.animPulse; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 1.0; duration: Theme.animPulse; easing.type: Easing.InOutSine }
                }
            }

            MText {
                Layout.fillWidth: true
                text: AiMcpController.chatStatusText.length > 0 ? AiMcpController.chatStatusText : qsTr("思考中…")
                color: Theme.accentText
                fontSize: Theme.fontSizeXs
                elideRight: true
            }
        }

        // 6. 快捷视觉动作胶囊（携带当前选中数上下文）
        Flow {
            Layout.fillWidth: true
            spacing: 5
            readonly property string selSuffix: sidebarRoot.selectedAssetIds.length > 0
                ? (" (" + sidebarRoot.selectedAssetIds.length + ")") : ""

            MButton {
                text: qsTr("打标 + OCR") + parent.selSuffix
                compact: true
                pill: true
                enabled: !AiMcpController.aiTaskRunning && !LibraryController.readOnly
                onClicked: AiMcpController.runVisionBatch("tag_ocr", sidebarRoot.selectedAssetIds)
            }
            MButton {
                text: qsTr("图钉批注") + parent.selSuffix
                compact: true
                pill: true
                enabled: !AiMcpController.aiTaskRunning && !LibraryController.readOnly
                onClicked: AiMcpController.runVisionBatch("pins", sidebarRoot.selectedAssetIds)
            }
            MButton {
                text: qsTr("反推提示词") + parent.selSuffix
                compact: true
                pill: true
                enabled: !AiMcpController.aiTaskRunning && !LibraryController.readOnly
                onClicked: AiMcpController.runVisionBatch("reverse_prompt", sidebarRoot.selectedAssetIds)
            }
            MButton {
                text: qsTr("更新索引")
                compact: true
                pill: true
                enabled: !AiMcpController.aiTaskRunning && !LibraryController.readOnly
                onClicked: AiMcpController.buildSemanticIndex([])
            }
            MButton {
                text: qsTr("AI 生图")
                compact: true
                pill: true
                variant: "default"
                active: genPanel.open
                enabled: !LibraryController.readOnly
                onClicked: {
                    genPanel.open = !genPanel.open
                    if (genPanel.open) AiMcpController.refreshComfyTemplates()
                }
            }
        }

        // 6b. 快捷生图 / ComfyUI 面板（平滑展开收起）
        Rectangle {
            id: genPanel
            property bool open: false
            property string genEngine: "comfyui"
            property string genWorkflowId: "builtin.comfy.txt2img"

            visible: open || implicitHeight > 1
            Layout.fillWidth: true
            implicitHeight: open ? (genCol.implicitHeight + 18) : 0
            opacity: open ? 1.0 : 0.0
            radius: Theme.radiusCard
            color: Theme.bgChatAssistant
            border.width: 1
            border.color: Theme.borderSubtle
            clip: true

            Behavior on implicitHeight { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutQuart } }
            Behavior on opacity { NumberAnimation { duration: Theme.animMicro; easing.type: Easing.OutCubic } }

            ColumnLayout {
                id: genCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 9 }
                spacing: 7

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    MOptionChipsRow {
                        model: [
                            { id: "comfyui", label: "ComfyUI" },
                            //: AI 生图引擎选项：使用云端服务生成（与本地 ComfyUI 相对）
                            { id: "cloud", label: qsTr("云端") }
                        ]
                        currentValue: genPanel.genEngine
                        onSelected: (v) => { genPanel.genEngine = String(v) }
                    }
                    Item { Layout.fillWidth: true }
                    MText {
                        text: BoardController.boardOpen ? qsTr("落位至白板") : qsTr("自动入库")
                        color: Theme.textMuted
                        fontSize: Theme.fontSizeXs
                    }
                }

                Flow {
                    visible: genPanel.genEngine === "comfyui" && AiMcpController.comfyTemplates.length > 0
                    Layout.fillWidth: true
                    spacing: 4
                    Repeater {
                        model: AiMcpController.comfyTemplates
                        delegate: MButton {
                            id: wfChip
                            required property var modelData
                            text: String(wfChip.modelData.name)
                            compact: true
                            pill: true
                            variant: "ghost"
                            active: String(wfChip.modelData.id) === genPanel.genWorkflowId
                            onClicked: genPanel.genWorkflowId = String(wfChip.modelData.id)
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    MTextField {
                        id: genPromptInput
                        Layout.fillWidth: true
                        fieldHeight: 30
                        radius: 15
                        placeholder: qsTr("描述画面…")
                    }
                    MButton {
                        //: AI 生图面板的按钮：「生成中」是正在出图时的文字，「生成」是开始出图
                        text: AiMcpController.generatingImage ? qsTr("生成中") : qsTr("生成")
                        variant: "primary"
                        compact: true
                        pill: true
                        enabled: !AiMcpController.generatingImage && genPromptInput.text.trim().length > 0
                        onClicked: {
                            AiMcpController.generateImage(
                                genPanel.genEngine,
                                genPanel.genWorkflowId,
                                genPromptInput.text,
                                "",
                                sidebarRoot.selectedAssetIds,
                                BoardController.boardOpen
                            )
                        }
                    }
                }
            }
        }

        // 7. 上下文状态条 + 输入栏
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Rectangle {
                implicitWidth: Math.min(ctxLbl.implicitWidth + 14, 180)
                implicitHeight: 22
                radius: 11
                color: Theme.bgChip
                MText {
                    id: ctxLbl
                    anchors { verticalCenter: parent.verticalCenter; left: parent.left; right: parent.right; leftMargin: 7; rightMargin: 7 }
                    text: BoardController.boardOpen
                        ? qsTr("白板 · %1").arg(String(BoardController.boardName))
                        : (sidebarRoot.selectedAssetIds.length > 0
                            ? qsTr("已选 %n 项", "", sidebarRoot.selectedAssetIds.length)
                            : qsTr("全部素材"))
                    color: Theme.textSecondary
                    fontSize: Theme.fontSizeXs
                    elideRight: true
                }
            }

            Item { Layout.fillWidth: true }

            MToggleSwitch {
                compact: true
                label: qsTr("附带图片")
                labelPosition: "left"
                checked: sidebarRoot.attachImages
                onToggled: (next) => { sidebarRoot.attachImages = next }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            MTextField {
                id: chatInput
                Layout.fillWidth: true
                fieldHeight: 34
                radius: Theme.radiusSearch
                placeholder: qsTr("输入指令、搜图或排版白板…")
                enabled: !AiMcpController.chatBusy
                onAccepted: {
                    const q = chatInput.text.trim()
                    if (q.length > 0 && !AiMcpController.chatBusy) {
                        msgList.stickToBottom = true
                        chatInput.text = ""
                        AiMcpController.sendChatMessage(q, sidebarRoot.attachImages)
                    }
                }
            }
            MButton {
                text: AiMcpController.chatBusy ? qsTr("思考中…") : qsTr("发送")
                variant: "primary"
                compact: true
                pill: true
                enabled: !AiMcpController.chatBusy && chatInput.text.trim().length > 0
                onClicked: {
                    const q = chatInput.text.trim()
                    msgList.stickToBottom = true
                    chatInput.text = ""
                    AiMcpController.sendChatMessage(q, sidebarRoot.attachImages)
                }
            }
        }
    }
}
