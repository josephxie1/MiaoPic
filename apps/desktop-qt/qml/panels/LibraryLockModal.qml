pragma ComponentBehavior: Bound

import QtQuick
import MiaoPic

MConfirmModal {
    id: lockModal

    readonly property var owner: LibraryController.lockConflictOwner

    function formatOwnerSummary(): string {
        if (!lockModal.owner || !lockModal.owner.host) {
            return qsTr("未知占用来源（可能是上次异常退出残留）。")
        }
        const ts = lockModal.owner.lockedAt ? new Date(lockModal.owner.lockedAt).toLocaleString() : qsTr("未知时间")
        return qsTr("设备：%1").arg(String(lockModal.owner.host)) + " · " + qsTr("进程 %1").arg(String(lockModal.owner.pid)) + " · " + ts
    }

    open: LibraryController.lockConflictOpen
    title: qsTr("素材库正被占用")
    dialogWidth: 480
    summaryText: (lockModal.owner && lockModal.owner.host)
        ? qsTr("素材库正被「%1」占用。多人共用 NAS 建议使用「连接 NAS 共享库」。").arg(String(lockModal.owner.host))
        : (LibraryController.lockConflictMessage.length > 0
            ? LibraryController.lockConflictMessage
            : qsTr("素材库可能正被另一窗口或其他设备占用。为避免同时写入损坏数据，请选择打开方式："))
    cardColor: Theme.bgElevated
    cardBorderColor: Theme.borderSubtle
    bullets: [
        { text: qsTr("路径：%1").arg(String(LibraryController.lockConflictPath)) },
        { text: lockModal.formatOwnerSummary(), tone: "busy" }
    ]
    cancelOnLeft: true
    compactButtons: true
    secondaryText: qsTr("强制接管")
    secondaryVariant: "danger"
    confirmText: qsTr("只读打开")
    confirmVariant: "primary"
    footnoteText: qsTr("• 只读打开：仅浏览，不可修改。\n• 强制接管：确认无其他程序使用时接管写入权限。")
    onClosed: LibraryController.dismissLockConflict()
    onSecondaryClicked: LibraryController.forceTakeoverAfterConflict()
    onPrimaryClicked: LibraryController.openReadOnlyAfterConflict()
}
