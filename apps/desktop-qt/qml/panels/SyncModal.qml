pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Dialogs
import QtQuick.Layouts
import MiaoPic

MModal {
    id: modalRoot

    property string backendInput: "fs"
    property string remotePathInput: ""
    property string deviceIdInput: ""
    property bool thinClientInput: false
    property bool autoSyncInput: false
    property int nasScanIntervalInput: 120
    property bool dirty: false

    title: qsTr("多设备同步")
    dialogWidth: 600

    function syncFieldsFromController(): void {
        backendInput = SyncController.backendType.length > 0 ? SyncController.backendType : "fs"
        remotePathInput = SyncController.remotePath
        deviceIdInput = SyncController.deviceId
        if (remotePathField.text !== remotePathInput) remotePathField.text = remotePathInput
        if (deviceIdField.text !== deviceIdInput) deviceIdField.text = deviceIdInput
        thinClientInput = SyncController.thinClient
        autoSyncInput = SyncController.autoSync
        nasScanIntervalInput = SyncController.nasDiskScanIntervalSec > 0 ? SyncController.nasDiskScanIntervalSec : 120
        dirty = false
    }

    function refreshOnOpen(): void {
        if (!open) return
        dirty = false
        SyncController.refreshSyncStatus()
        if (SyncController.isNasShared) {
            SyncController.refreshNasTrashStatus()
            MediaLabController.refreshThumbCacheStats()
        }
        syncFieldsFromController()
    }

    function submitSync(runSync: bool): void {
        modalRoot.dirty = false
        if (runSync) {
            SyncController.saveAndSync(backendInput, remotePathInput, deviceIdInput, thinClientInput, autoSyncInput, nasScanIntervalInput)
        } else {
            SyncController.saveSyncConfig(backendInput, remotePathInput, deviceIdInput, thinClientInput, autoSyncInput, false, nasScanIntervalInput)
        }
    }

    Component.onCompleted: refreshOnOpen()
    onOpenChanged: refreshOnOpen()

    Connections {
        target: SyncController
        function onSyncStateChanged(): void {
            if (modalRoot.open && !SyncController.syncing && !modalRoot.dirty) modalRoot.syncFieldsFromController()
        }
    }

    FolderDialog {
        id: remoteDirPicker
        title: qsTr("选择同步目录")
        onAccepted: {
            modalRoot.remotePathInput = SyncController.normalizePathOrUrl(selectedFolder.toString())
            remotePathField.text = modalRoot.remotePathInput
            modalRoot.dirty = true
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: Theme.spacingMd

        // 架构红线与库模式状态栏
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: statusCol.implicitHeight + 24
            radius: Theme.radiusMd
            color: SyncController.syncSupported ? Theme.bgSurfaceSubtle : Theme.statusBusySoft
            border.width: SyncController.syncSupported ? 0 : 1
            border.color: Theme.statusBusyRing

            ColumnLayout {
                id: statusCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    MText {
                        text: qsTr("当前素材库：%1").arg(String(LibraryController.libraryName))
                        color: Theme.textEmphasis
                        fontSize: Theme.fontSizeMd
                        fontWeight: Theme.weightEmphasis
                    }
                    MPill {
                        label: SyncController.isNasShared ? qsTr("NAS 共享库")
                             : (SyncController.isManagedLibrary ? qsTr("托管库") : qsTr("本地索引库"))
                        active: SyncController.syncSupported
                    }
                    Item { Layout.fillWidth: true }
                }

                MText {
                    Layout.fillWidth: true
                    text: SyncController.isNasShared
                        ? (qsTr("共享目录：%1").arg(String(SyncController.nasRootPath)) + "  ·  " + qsTr("上次同步：%1").arg(String(SyncController.lastSyncedAtText)) + "  ·  "
                            //: %1 是参与同步的设备数量（整数），不是设备名
                            + qsTr("设备：%1").arg(String(SyncController.trackedDevices)))
                        : (SyncController.isManagedLibrary
                            ? (qsTr("库目录：%1").arg(String(SyncController.managedRootPath)) + "  ·  " + qsTr("上次同步：%1").arg(String(SyncController.lastSyncedAtText)) + "  ·  " + qsTr("设备：%1").arg(String(SyncController.trackedDevices)))
                            : qsTr("本地索引库专注单机零拷贝管理，不支持原地转为托管同步库。如需跨设备或团队协作，请在「素材库管理」中新建托管库并导出迁移，或直接连接 NAS 共享库。"))
                    color: Theme.textSecondary
                    fontSize: Theme.fontSizeXs
                    wrap: true
                    maxLines: 3
                }
            }
        }

        // 后端选择与远端目录配置
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                MText { Layout.preferredWidth: 82; text: qsTr("同步方式"); color: Theme.textSecondary; fontSize: Theme.fontSizeXs }
                MButton {
                    text: qsTr("本地 / NAS / 挂载盘"); compact: true; pill: true
                    active: modalRoot.backendInput === "fs"
                    onClicked: { modalRoot.backendInput = "fs"; modalRoot.dirty = true }
                }
                Item { Layout.fillWidth: true }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                MText { Layout.preferredWidth: 82; text: qsTr("同步目录"); color: Theme.textSecondary; fontSize: Theme.fontSizeXs }
                MTextField {
                    id: remotePathField
                    fieldHeight: 30
                    monospace: true
                    fontSize: Theme.fontSizeXs
                    bgColor: Theme.bgCanvas
                    readOnly: SyncController.isNasShared
                    textColor: SyncController.isNasShared ? Theme.textMuted : Theme.textBody
                    placeholder: qsTr("选择同步共享目录...")
                    onEdited: (t) => { modalRoot.remotePathInput = t; modalRoot.dirty = true }
                    Binding {
                        target: remotePathField
                        property: "text"
                        value: modalRoot.remotePathInput
                        when: !remotePathField.inputFocused
                        restoreMode: Binding.RestoreNone
                    }
                }
                MButton {
                    text: qsTr("浏览..."); compact: true; enabled: !SyncController.isNasShared
                    onClicked: remoteDirPicker.open()
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                MText { Layout.preferredWidth: 82; text: qsTr("设备 ID"); color: Theme.textSecondary; fontSize: Theme.fontSizeXs }
                MTextField {
                    id: deviceIdField
                    Layout.minimumWidth: 160
                    fieldHeight: 28
                    monospace: true
                    fontSize: Theme.fontSizeXs
                    bgColor: Theme.bgCanvas
                    textColor: Theme.textBody
                    onEdited: (t) => { modalRoot.deviceIdInput = t; modalRoot.dirty = true }
                    Binding {
                        target: deviceIdField
                        property: "text"
                        value: modalRoot.deviceIdInput
                        when: !deviceIdField.inputFocused
                        restoreMode: Binding.RestoreNone
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Item { Layout.preferredWidth: 88 }
                MToggleSwitch {
                    compact: true
                    label: SyncController.isNasShared
                        ? qsTr("自动同步元数据（局域网 UDP 实时优先 · 8 秒保底，不扫 SMB）")
                        : qsTr("自动同步（局域网 UDP 实时优先 · 10 秒保底）")
                    checked: modalRoot.autoSyncInput
                    onToggled: (next) => { modalRoot.autoSyncInput = next; modalRoot.dirty = true }
                }
                MToggleSwitch {
                    visible: !SyncController.isNasShared
                    compact: true
                    label: qsTr("按需下载原图（省空间）")
                    checked: modalRoot.thinClientInput
                    onToggled: (next) => { modalRoot.thinClientInput = next; modalRoot.dirty = true }
                }
                Item { Layout.fillWidth: true }
            }

            RowLayout {
                visible: SyncController.syncSupported && SyncController.lanRealtimeStatusText.length > 0
                Layout.fillWidth: true
                spacing: 6

                Item { Layout.preferredWidth: 88 }
                MText {
                    Layout.fillWidth: true
                    text: SyncController.lanRealtimeStatusText
                    color: SyncController.lanRealtimeActive ? Theme.accent : Theme.textSecondary
                    fontSize: Theme.fontSizeXs
                    elideRight: true
                }
            }

            RowLayout {
                visible: SyncController.isNasShared
                Layout.fillWidth: true
                spacing: 6

                MText { Layout.preferredWidth: 82; /*: 设置项标题：每隔多久把 NAS 共享目录完整扫描一遍，后面跟着时间间隔选项 */ text: qsTr("NAS 扫盘"); color: Theme.textSecondary; fontSize: Theme.fontSizeXs }
                MOptionChipsRow {
                    model: [
                        { id: 60, label: qsTr("%n 分钟", "", 1) },
                        { id: 120, label: qsTr("%n 分钟", "", 2) },
                        { id: 240, label: qsTr("%n 分钟", "", 4) },
                        { id: 600, label: qsTr("%n 分钟", "", 10) }
                    ]
                    currentValue: modalRoot.nasScanIntervalInput
                    onSelected: (v) => { modalRoot.nasScanIntervalInput = Number(v); modalRoot.dirty = true }
                }
                Item { Layout.fillWidth: true }
            }
        }

        // NAS 团队共享缩略图手动预生成（默认仅按需+L2.5水化，供主力机按需批量回传至 .miaopic-sync/thumbs）
        Rectangle {
            Layout.fillWidth: true
            visible: SyncController.isNasShared
            implicitHeight: teamPregenCol.implicitHeight + 16
            radius: Theme.radiusSm
            color: Theme.bgSurfaceSubtle
            border.width: 1
            border.color: Theme.borderSubtle

            ColumnLayout {
                id: teamPregenCol
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 10; rightMargin: 10 }
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    MText {
                        Layout.fillWidth: true
                        text: MediaLabController.thumbPregenActive
                            ? qsTr("正在为团队预生成共享缩略图：%1").arg(String(MediaLabController.thumbPregenSummary))
                            : qsTr("团队共享缩略图：默认按需生成并回传，避免多人同时拉原图占满 SMB 带宽")
                        color: Theme.textSecondary
                        fontSize: Theme.fontSizeXs
                        elideRight: true
                    }
                    MButton {
                        text: MediaLabController.thumbPregenActive ? qsTr("停止预生成") : qsTr("为团队预生成共享缩略图")
                        compact: true
                        enabled: !LibraryController.readOnly && LibraryController.libraryOpen
                        onClicked: {
                            if (MediaLabController.thumbPregenActive) {
                                MediaLabController.stopBackgroundThumbPregenNow()
                                AppShellController.showToast(qsTr("已停止团队共享缩略图预生成"), "info")
                            } else {
                                MediaLabController.triggerBackgroundThumbPregenNow()
                                AppShellController.showToast(qsTr("已开始为团队预生成共享缩略图并回传至 NAS"), "info")
                            }
                        }
                    }
                }

                Rectangle {
                    visible: MediaLabController.thumbPregenActive && MediaLabController.thumbPregenTotal > 0
                    Layout.fillWidth: true
                    implicitHeight: 4
                    radius: 2
                    color: Theme.bgTrack
                    clip: true

                    Rectangle {
                        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                        width: parent.width * MediaLabController.thumbPregenRatio
                        radius: 2
                        color: Theme.accent
                        Behavior on width { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }
                    }
                }
            }
        }

        // NAS 回收隔离区状态与清理入口
        Rectangle {
            Layout.fillWidth: true
            visible: SyncController.isNasShared
            implicitHeight: nasTrashRow.implicitHeight + 16
            radius: Theme.radiusSm
            color: Theme.bgSurfaceSubtle
            border.width: 1
            border.color: Theme.borderSubtle

            RowLayout {
                id: nasTrashRow
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 10; rightMargin: 10 }
                spacing: 8

                MText {
                    Layout.fillWidth: true
                    text: qsTr("NAS 回收隔离区（.miaopic-sync/.trash）：%1")
                        .arg(String(SyncController.nasTrashFileCount > 0
                            ? (qsTr("%n 个文件", "", SyncController.nasTrashFileCount) + " · " + SyncController.nasTrashSizeText)
                            : qsTr("当前为空")))
                    color: Theme.textSecondary
                    fontSize: Theme.fontSizeXs
                    tabularNums: true
                    elideRight: true
                }
                MButton {
                    id: emptyNasBtn
                    property bool armed: false
                    text: SyncController.nasTrashBusy ? qsTr("清空中…") : (armed ? qsTr("确认永久清空") : qsTr("清空隔离区…"))
                    compact: true
                    pill: true
                    variant: "danger"
                    enabled: !LibraryController.readOnly && !SyncController.nasTrashBusy && SyncController.nasTrashFileCount > 0
                    Timer {
                        id: nasArmTimer
                        interval: 4500
                        repeat: false
                        onTriggered: emptyNasBtn.armed = false
                    }
                    onClicked: {
                        if (!armed) { armed = true; nasArmTimer.restart(); return }
                        nasArmTimer.stop()
                        armed = false
                        SyncController.emptyNasTrash()
                    }
                }
            }
        }

        // 最近同步报告 / 错误提示
        Rectangle {
            Layout.fillWidth: true
            visible: SyncController.lastSyncSummary.length > 0 || SyncController.lastError.length > 0
            implicitHeight: repCol.implicitHeight + 14
            radius: Theme.radiusSm
            color: Theme.bgCanvas
            border.width: 1
            border.color: SyncController.lastError.length > 0 ? Theme.statusError : Theme.borderDivider

            ColumnLayout {
                id: repCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 7 }
                spacing: 4

                MText {
                    Layout.fillWidth: true
                    text: SyncController.lastError.length > 0 ? SyncController.lastError : SyncController.lastSyncSummary
                    color: SyncController.lastError.length > 0 ? Theme.statusError : Theme.textBody
                    fontSize: Theme.fontSizeXs
                    maxLines: 2
                }

                MText {
                    visible: SyncController.lastError.length === 0 && SyncController.lastReport && SyncController.lastReport.deviceId !== undefined
                    Layout.fillWidth: true
                    text: {
                        const r = SyncController.lastReport
                        if (!r || r.deviceId === undefined) return ""
                        //: 最近一次同步的报告。%1 是本次拉取的同步记录条数
                        const thumbPart = qsTr("同步记录 %1").arg(String(r.pulledSegments)) + " · "
                            //: ↑%1 是上传的缩略图数量，↓%2 是下载的缩略图数量
                            + qsTr("缩略图 ↑%1 ↓%2").arg(String(r.thumbsUploaded)).arg(String(r.thumbsDownloaded))
                        if (SyncController.isNasShared) {
                            //: %1 是本次扫描 NAS 目录新发现的图片数量
                            return qsTr("新增图 %1").arg(String(r.diskAdded || 0)) + " · "
                                //: %1 是本次扫描 NAS 目录新发现的文件夹数量
                                + qsTr("新目录 %1").arg(String(r.diskFoldersAdded || 0)) + " · " + thumbPart
                        }
                        //: ↑%1 是上传的原图数量，↓%2 是下载的原图数量
                        return thumbPart + " · " + qsTr("原图 ↑%1 ↓%2").arg(String(r.blobsUploaded)).arg(String(r.blobsDownloaded))
                            //: 同步模式：按需模式 = 原图只在需要时才下载到本机；全量模式 = 原图全部下载到本机
                            + " · " + (r.thinClient ? qsTr("按需模式") : qsTr("全量模式"))
                    }
                    color: Theme.textSecondary
                    fontSize: Theme.fontSizeXs
                }
            }
        }

        // 底部主操作栏
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Item { Layout.fillWidth: true }
            MButton {
                text: qsTr("保存"); compact: true; pill: true
                enabled: !LibraryController.readOnly && !SyncController.syncing && SyncController.syncSupported
                onClicked: modalRoot.submitSync(false)
            }
            MButton {
                text: SyncController.syncing ? qsTr("同步中…") : qsTr("立即同步"); compact: true; pill: true; variant: "primary"
                enabled: !LibraryController.readOnly && !SyncController.syncing && SyncController.syncSupported && modalRoot.remotePathInput.trim().length > 0
                onClicked: modalRoot.submitSync(true)
            }
        }
    }
}
