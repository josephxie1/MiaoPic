// AiConfirmModal.qml — AI / MCP 高危操作与浏览器扩展首次连接桌面确认弹窗
pragma ComponentBehavior: Bound

import QtQuick
import MiaoPic

MConfirmModal {
    id: aiConfirm

    readonly property var info: AiMcpController.pendingConfirm
    readonly property bool isBrowserPairing: String(aiConfirm.info.kind || "") === "browser_pairing"
    readonly property bool isHighRisk: !aiConfirm.isBrowserPairing && String(aiConfirm.info.riskLevel) === "high"

    open: AiMcpController.confirmOpen
    title: String(aiConfirm.info.title || (aiConfirm.isBrowserPairing ? qsTr("允许浏览器扩展连接 MiaoPic？") : qsTr("AI 操作确认")))
    summaryText: String(aiConfirm.info.summary || "")
    warningTitle: aiConfirm.isBrowserPairing
        ? qsTr("授权范围仅限素材采集（与高权 MCP 隔离）")
        : (aiConfirm.isHighRisk
            ? qsTr("高风险操作，请确认后继续")
            : qsTr("此次操作影响较多素材，请确认"))
    cardColor: aiConfirm.isBrowserPairing
        ? Theme.accentSoft
        : (aiConfirm.isHighRisk ? Theme.dangerSoft : Theme.statusBusySoft)
    cardBorderColor: aiConfirm.isBrowserPairing
        ? Theme.accentRing
        : (aiConfirm.isHighRisk ? Theme.dangerRing : Theme.statusBusyRing)
    bullets: {
        const list = []
        if (aiConfirm.isBrowserPairing) {
            const browser = String(aiConfirm.info.browser || qsTr("浏览器扩展"))
            const origin = String(aiConfirm.info.origin || "")
            list.push(qsTr("浏览器：%1").arg(String(browser)))
            if (origin.length > 0) {
                list.push(qsTr("扩展来源：%1").arg(String(origin)))
            }
            list.push(qsTr("允许操作：读取文件夹列表、新建文件夹、导入网页图片"))
            list.push(qsTr("不可访问高权 MCP 工具，随时可在「设置 → AI 与 MCP」重置密钥撤销"))
            return list
        }
        const src = String(aiConfirm.info.source || "mcp")
        //: AI 操作确认弹窗：%1 是发起这次操作的来源标识（如 mcp）
        list.push(qsTr("来源：%1").arg(String(src)) + " · " + qsTr("预计影响 %n 项", "", Number(aiConfirm.info.affectedCount || 0)))
        const items = aiConfirm.info.previewItems || []
        for (let i = 0; i < items.length && i < 4; ++i) {
            //: AI 操作确认弹窗里列出的受影响对象预览，每行一个；%1 是素材或对象的名称
            list.push(qsTr("目标：%1").arg(String(items[i])))
        }
        return list
    }
    cancelText: aiConfirm.isBrowserPairing ? qsTr("拒绝") : qsTr("取消")
    confirmText: aiConfirm.isBrowserPairing
        ? qsTr("允许连接")
        : (aiConfirm.isHighRisk ? qsTr("确认执行") : qsTr("继续执行"))
    confirmVariant: aiConfirm.isHighRisk ? "danger" : "primary"

    onClosed: {
        if (AiMcpController.confirmOpen) {
            AiMcpController.resolveConfirm(false)
        }
    }
    onPrimaryClicked: AiMcpController.resolveConfirm(true)
}
