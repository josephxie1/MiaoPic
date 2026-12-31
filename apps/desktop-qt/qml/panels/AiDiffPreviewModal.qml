// AiDiffPreviewModal.qml — E3: MCP / AI 变更先审后改 Diff 预览与逐项勾选审批弹窗
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import MiaoPic

MModal {
    id: diffModal

    title: qsTr("AI 变更预览（先审后改）")
    dialogWidth: 780
    open: AiMcpController.diffPreviewOpen

    property var activeProposal: AiMcpController.activeProposal
    property var selectedMap: ({})

    function rebuildSelection(): void {
        const next = {}
        const ops = (diffModal.activeProposal && diffModal.activeProposal.ops) ? diffModal.activeProposal.ops : []
        for (let i = 0; i < ops.length; ++i) {
            const op = ops[i]
            next[Number(op.index)] = op.selected !== false
        }
        diffModal.selectedMap = next
    }

    function selectedIndicesList(): var {
        const res = []
        const ops = (diffModal.activeProposal && diffModal.activeProposal.ops) ? diffModal.activeProposal.ops : []
        for (let i = 0; i < ops.length; ++i) {
            const idx = Number(ops[i].index)
            if (diffModal.selectedMap[idx] === true) res.push(idx)
        }
        return res
    }

    function toggleItem(idx: int): void {
        const next = Object.assign({}, diffModal.selectedMap)
        next[idx] = !Boolean(next[idx])
        diffModal.selectedMap = next
    }

    function setAllSelected(val: bool): void {
        const next = {}
        const ops = (diffModal.activeProposal && diffModal.activeProposal.ops) ? diffModal.activeProposal.ops : []
        for (let i = 0; i < ops.length; ++i) {
            next[Number(ops[i].index)] = val
        }
        diffModal.selectedMap = next
    }

    function formatValueSummary(obj: var): string {
        if (!obj || typeof obj !== "object") return "—"
        const parts = []
        if (Array.isArray(obj.tags)) {
            parts.push(qsTr("标签: [%1]").arg(String(obj.tags.join(", "))))
        }
        if (obj.rating !== undefined && obj.rating !== null) {
            parts.push(qsTr("星标: %1★").arg(String(Number(obj.rating))))
        }
        if (obj.fileName !== undefined) {
            parts.push(qsTr("文件名: %1").arg(String(obj.fileName)))
        }
        if (Array.isArray(obj.folderNames)) {
            parts.push(qsTr("目录: %1").arg(String(obj.folderNames.length > 0 ? obj.folderNames.join(" / ") : qsTr("未分类"))))
        }
        if (obj.name !== undefined && obj.parentId !== undefined) {
            parts.push(qsTr("目录名: %1").arg(String(obj.name)))
        }
        if (obj.action !== undefined) {
            parts.push(qsTr("叠放动作: %1").arg(String(obj.action)))
        }
        if (obj.note !== undefined && String(obj.note).length > 0) {
            const n = String(obj.note)
            parts.push(qsTr("备注: %1").arg(String(n.length > 48 ? n.slice(0, 48) + "…" : n)))
        }
        return parts.length > 0 ? parts.join(" · ") : JSON.stringify(obj)
    }

    onActiveProposalChanged: rebuildSelection()
    Component.onCompleted: rebuildSelection()
    onClosed: AiMcpController.setDiffPreviewOpen(false)

    // 顶部提案切换条（存在多条待审提案时可切换）
    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        MText {
            text: AiMcpController.pendingProposals.length > 0
                ? qsTr("待审提案 %n 项", "", AiMcpController.pendingProposals.length)
                : qsTr("暂无待审变更提案")
            color: Theme.textEmphasis
            fontSize: Theme.fontSizeSm
            fontWeight: Theme.weightEmphasis
        }

        Item { Layout.fillWidth: true }

        MButton {
            text: qsTr("全选")
            variant: "ghost"
            compact: true
            visible: diffModal.activeProposal && diffModal.activeProposal.id
            onClicked: diffModal.setAllSelected(true)
        }
        MButton {
            text: qsTr("全不选")
            variant: "ghost"
            compact: true
            visible: diffModal.activeProposal && diffModal.activeProposal.id
            onClicked: diffModal.setAllSelected(false)
        }
        MButton {
            text: qsTr("刷新")
            variant: "ghost"
            compact: true
            onClicked: AiMcpController.refreshProposals("pending")
        }
    }

    // 多提案快速切换芯片条
    Flow {
        Layout.fillWidth: true
        spacing: 6
        visible: AiMcpController.pendingProposals.length > 1
        Repeater {
            model: AiMcpController.pendingProposals
            delegate: MPill {
                id: propPill
                required property var modelData
                label: String(propPill.modelData.title || qsTr("提案")) + " (" + Number(propPill.modelData.affectedCount || 0) + ")"
                active: diffModal.activeProposal && String(diffModal.activeProposal.id) === String(propPill.modelData.id)
                onClicked: diffModal.activeProposal = propPill.modelData
            }
        }
    }

    // 提案摘要横幅
    Rectangle {
        Layout.fillWidth: true
        visible: Boolean(diffModal.activeProposal && diffModal.activeProposal.id)
        implicitHeight: propHdrCol.implicitHeight + 16
        radius: Theme.radiusSm
        color: Theme.bgSurfaceSubtle
        border.width: 1
        border.color: Theme.borderSubtle

        ColumnLayout {
            id: propHdrCol
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 12 }
            spacing: 4

            MText {
                Layout.fillWidth: true
                text: String(diffModal.activeProposal.title || qsTr("AI 变更提案"))
                color: Theme.textEmphasis
                fontSize: Theme.fontSizeSm
                fontWeight: Theme.weightEmphasis
                elideRight: true
            }
            MText {
                Layout.fillWidth: true
                text: qsTr("来源：%1").arg(String(diffModal.activeProposal.clientName || diffModal.activeProposal.source || "MCP"))
                    + " · " + String(diffModal.activeProposal.summary || "")
                color: Theme.textSecondary
                fontSize: Theme.fontSizeXs
                wrap: true
            }
        }
    }

    // 空状态占位
    Item {
        Layout.fillWidth: true
        Layout.preferredHeight: 140
        visible: !(diffModal.activeProposal && diffModal.activeProposal.id)

        MText {
            anchors.centerIn: parent
            text: qsTr("当前没有等待审批的 AI / MCP 变更提案")
            color: Theme.textMuted
            fontSize: Theme.fontSizeSm
        }
    }

    // 逐项 Before / After Diff 列表
    ListView {
        id: diffList
        visible: Boolean(diffModal.activeProposal && diffModal.activeProposal.id)
        Layout.fillWidth: true
        Layout.preferredHeight: 360
        spacing: 10
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: MScrollBar {}
        model: (diffModal.activeProposal && diffModal.activeProposal.ops) ? diffModal.activeProposal.ops : []

        delegate: Rectangle {
            id: opCard
            required property var modelData
            readonly property int opIdx: Number(opCard.modelData.index)
            readonly property bool isChecked: diffModal.selectedMap[opCard.opIdx] === true
            readonly property var warningsList: Array.isArray(opCard.modelData.warnings) ? opCard.modelData.warnings : []

            width: Math.max(0, diffList.width - 10)
            height: opCol.implicitHeight + 24
            radius: Theme.radiusSm
            color: Theme.bgCard
            border.width: 1
            border.color: opCard.isChecked ? Theme.accent : Theme.borderSubtle

            ColumnLayout {
                id: opCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    MButton {
                        text: opCard.isChecked
                            //: AI 变更预览里每条变更前的勾选按钮：这一条已勾选，提交时会应用
                            ? qsTr("已选")
                            //: AI 变更预览里每条变更前的勾选按钮：这一条未勾选，提交时会被跳过（表示状态，不是动作）
                            : qsTr("跳过")
                        compact: true
                        pill: true
                        active: opCard.isChecked
                        onClicked: diffModal.toggleItem(opCard.opIdx)
                    }

                    MPill {
                        label: String(opCard.modelData.opType || "op")
                        interactive: false
                        monospace: true
                        active: false
                    }

                    MText {
                        Layout.fillWidth: true
                        text: String(opCard.modelData.targetLabel || opCard.modelData.targetId || "")
                            + " · " + String(opCard.modelData.summary || "")
                        color: Theme.textEmphasis
                        fontSize: Theme.fontSizeXs
                        fontWeight: Theme.weightEmphasis
                        elideRight: true
                    }
                }

                // Before vs After 彩色对比块
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        implicitHeight: beforeTxt.implicitHeight + 20
                        radius: Theme.radiusXs
                        color: Theme.dangerSoft
                        border.width: 1
                        border.color: Theme.dangerRing

                        MText {
                            id: beforeTxt
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 10 }
                            text: qsTr("变更前：%1").arg(String(diffModal.formatValueSummary(opCard.modelData.before)))
                            color: Theme.textSecondary
                            fontSize: Theme.fontSizeXs
                            wrap: true
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        implicitHeight: afterTxt.implicitHeight + 20
                        radius: Theme.radiusXs
                        color: Theme.statusOkSoft
                        border.width: 1
                        border.color: Theme.statusOkRing

                        MText {
                            id: afterTxt
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 10 }
                            text: qsTr("变更后：%1").arg(String(diffModal.formatValueSummary(opCard.modelData.after)))
                            color: Theme.textEmphasis
                            fontSize: Theme.fontSizeXs
                            wrap: true
                        }
                    }
                }

                // 词表硬拦截或冲突警告
                Repeater {
                    model: opCard.warningsList
                    delegate: RowLayout {
                        id: warnRow
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 5
                        MIcon { Layout.alignment: Qt.AlignTop; Layout.topMargin: 2; name: "info"; size: 12; color: Theme.statusBusy }
                        MText {
                            Layout.fillWidth: true
                            text: String(warnRow.modelData)
                            color: Theme.statusBusy
                            fontSize: Theme.fontSizeXs
                            wrap: true
                        }
                    }
                }
            }
        }
    }

    // 底部审批操作栏
    RowLayout {
        Layout.fillWidth: true
        spacing: 8
        visible: Boolean(diffModal.activeProposal && diffModal.activeProposal.id)

        MText {
            Layout.fillWidth: true
            text: qsTr("已勾选 %n 项", "", diffModal.selectedIndicesList().length) + " · " + qsTr("提交后记录完整审计日志，可随时一键撤销")
            color: Theme.textMuted
            fontSize: Theme.fontSizeXs
        }

        MButton {
            text: qsTr("拒绝提案")
            variant: "danger"
            onClicked: {
                const pid = String(diffModal.activeProposal.id || "")
                if (pid.length > 0) AiMcpController.rejectProposal(pid)
            }
        }

        MButton {
            text: qsTr("提交选中变更")
            variant: "primary"
            enabled: !LibraryController.readOnly && diffModal.selectedIndicesList().length > 0
            onClicked: {
                const pid = String(diffModal.activeProposal.id || "")
                const picked = diffModal.selectedIndicesList()
                if (pid.length > 0 && picked.length > 0) {
                    AiMcpController.approveProposal(pid, picked)
                }
            }
        }
    }
}
