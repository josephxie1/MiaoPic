pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import QtQuick.Layouts
import MiaoPic

/// 素材库管理窗口（切换最近库、打开已有库、新建托管库、导入素材、刷新离线检测与同步入口）
MModal {
    id: managerModal

    signal openImportModal()
    signal openSyncModal()

    property bool creatingNew: false
    property string newLibName: ""

    title: qsTr("素材库管理")
    dialogWidth: 580
    topPadding: 12
    bottomPadding: 16
    sidePadding: 20
    headerDividerGap: 9
    bodyTopGap: 12

    onOpenChanged: {
        if (open) {
            creatingNew = false
            newLibName = ""
            newLibInput.text = ""
        }
    }

    FolderDialog {
        id: openLibPicker
        title: qsTr("选择已有素材库")
        onAccepted: { SyncController.openLibraryFromDir(selectedFolder.toString()); managerModal.closed() }
    }
    FolderDialog {
        id: createLibPicker
        title: qsTr("选择新托管库保存位置")
        onAccepted: {
            SyncController.createManagedLibrary(selectedFolder.toString(), managerModal.newLibName)
            managerModal.newLibName = ""
            managerModal.creatingNew = false
            managerModal.closed()
        }
    }
    FolderDialog {
        id: createIndexedLibPicker
        title: qsTr("选择索引库文件夹")
        onAccepted: {
            SyncController.createIndexedLibrary(selectedFolder.toString())
            managerModal.creatingNew = false
            managerModal.closed()
        }
    }
    FolderDialog {
        id: joinNasLibPicker
        title: qsTr("选择 NAS 共享文件夹")
        onAccepted: {
            SyncController.joinOrCreateNasSharedLibrary(selectedFolder.toString())
            managerModal.creatingNew = false
            managerModal.closed()
        }
    }
    FolderDialog {
        id: exportLibFolderPicker
        objectName: "exportLibFolderPicker"
        title: qsTr("选择素材库导出目标文件夹")
        onAccepted: {
            OrganizeController.exportLibraryToFolder(selectedFolder.toString())
            managerModal.closed()
        }
    }
    FileDialog {
        id: exportLibPackPicker
        objectName: "exportLibPackPicker"
        title: qsTr("导出素材库为素材包 (.miaopack)")
        fileMode: FileDialog.SaveFile
        defaultSuffix: "miaopack"
        //: 保存对话框的文件类型过滤器。括号里的 (*.miaopack) 是程序解析的匹配规则，必须原样保留，只翻译括号前的名称
        nameFilters: [qsTr("MiaoPic 素材包 (*.miaopack)"),
            //: 保存对话框的文件类型过滤器。括号里的 (*) 是程序解析的匹配规则，必须原样保留，只翻译括号前的名称
            qsTr("所有文件 (*)")]
        onAccepted: {
            OrganizeController.exportLibraryToPack(selectedFile.toString())
            managerModal.closed()
        }
    }

    MContextMenu {
        id: exportLibMenu
        objectName: "exportLibraryMenu"
        autoFitWidth: true

        MContextMenuItem {
            objectName: "exportLibraryAsFolderItem"
            enabled: LibraryController.libraryOpen && !OrganizeController.exporting
            leadingIconName: "folder-open"
            text: qsTr("导出为文件夹（按目录层级）…")
            onTriggered: exportLibFolderPicker.open()
        }
        MContextMenuItem {
            objectName: "exportLibraryAsPackItem"
            enabled: LibraryController.libraryOpen && !OrganizeController.exporting
            leadingIconName: "package"
            text: qsTr("导出为素材包 (.miaopack)…")
            onTriggered: {
                const suggested = OrganizeController.suggestedPackSaveUrl(LibraryController.libraryName)
                if (suggested.toString().length > 0) exportLibPackPicker.selectedFile = suggested
                exportLibPackPicker.open()
            }
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: Theme.spacingMd

        // 1. 当前素材库状态与快捷操作
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: curCol.implicitHeight + 24
            radius: Theme.radiusMd
            color: Theme.bgSurfaceSubtle
            border.width: 0

            ColumnLayout {
                id: curCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Item {
                        id: libDotWrap
                        implicitWidth: 12; implicitHeight: 12
                        readonly property color dotColor: !LibraryController.libraryOpen ? Theme.textMuted
                             : (LibraryController.offlineRootCount > 0 ? Theme.statusBusy
                             : (LibraryController.readOnly ? Theme.accent : Theme.statusOk))

                        Rectangle { anchors.centerIn: parent; width: 12; height: 12; radius: 6; color: libDotWrap.dotColor; opacity: 0.24 }
                        Rectangle { anchors.centerIn: parent; width: 8; height: 8; radius: 4; color: libDotWrap.dotColor }
                    }

                    MText {
                        Layout.fillWidth: true
                        text: LibraryController.libraryName
                        color: Theme.textPrimary
                        fontSize: Theme.fontSizeMd
                        fontWeight: Theme.weightEmphasis
                        elideRight: true
                    }

                    MPill {
                        label: LibraryController.readOnly ? qsTr("只读")
                             : (LibraryController.libraryKind === "nas_shared" || SyncController.isNasShared ? qsTr("NAS 共享库")
                             : (LibraryController.libraryKind === "indexed" ? qsTr("本地索引库") : qsTr("托管库")))
                        active: LibraryController.readOnly || LibraryController.libraryKind === "nas_shared" || SyncController.isNasShared
                    }
                }

                MText {
                    Layout.fillWidth: true
                    text: qsTr("%n 项", "", LibraryController.countAll) + " · "
                        + LibraryController.watcherSummary
                        + (SyncController.lastSyncedAt > 0
                            ? (" · " + qsTr("已同步"))
                            : (LibraryController.lastCheckpointSummary.length > 0
                                ? (" · " + LibraryController.lastCheckpointSummary) : ""))
                    color: Theme.textMuted
                    fontSize: Theme.fontSizeXs
                    elideRight: true
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    MButton {
                        text: qsTr("导入素材"); compact: true; pill: true; variant: "primary"
                        enabled: LibraryController.libraryOpen && !LibraryController.readOnly
                        onClicked: { managerModal.openImportModal(); managerModal.closed() }
                    }
                    MButton {
                        id: exportLibBtn
                        objectName: "exportLibraryBtn"
                        text: OrganizeController.exporting ? qsTr("导出中…") : qsTr("导出素材库")
                        compact: true; pill: true
                        enabled: LibraryController.libraryOpen && !OrganizeController.exporting
                        onClicked: exportLibMenu.popup(exportLibBtn, 0, exportLibBtn.height + 4)
                    }
                    MButton {
                        visible: LibraryController.libraryKind === "indexed" && !LibraryController.readOnly
                        text: ImportController.importing ? qsTr("扫描中…") : qsTr("扫描磁盘更新")
                        compact: true; pill: true
                        enabled: LibraryController.libraryOpen && !ImportController.importing
                        onClicked: { ImportController.rescanIndexedLibrary(false); managerModal.closed() }
                    }
                    MButton {
                        visible: SyncController.syncSupported && !LibraryController.readOnly
                        text: SyncController.syncing ? qsTr("同步中…") : qsTr("立即同步"); compact: true; pill: true
                        enabled: !SyncController.syncing
                        onClicked: SyncController.syncNow()
                    }
                    MButton {
                        text: qsTr("同步配置"); variant: "ghost"; compact: true; pill: true
                        onClicked: { managerModal.openSyncModal(); managerModal.closed() }
                    }
                    MButton {
                        //: 按钮，重新检测素材库里哪些文件夹 / 磁盘当前处于离线（未挂载）状态
                        text: qsTr("检测离线"); variant: "ghost"; compact: true; pill: true
                        onClicked: { LibraryController.refreshOffline(true); LibraryController.refreshSnapshot() }
                    }
                    Item { Layout.fillWidth: true }
                }
            }
        }

        // 2. 最近素材库列表（成组容器 + 清晰发丝分隔线 + 状态徽章）
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                MText {
                    text: qsTr("最近素材库")
                    color: Theme.textEmphasis
                    fontSize: Theme.fontSizeXs
                    fontWeight: Theme.weightEmphasis
                }
                Item { Layout.fillWidth: true }
                MText {
                    visible: SyncController.recentLibraries && SyncController.recentLibraries.length > 0
                    text: qsTr("%n 个库", "", SyncController.recentLibraries ? SyncController.recentLibraries.length : 0)
                    color: Theme.textMuted
                    fontSize: Theme.fontSizeXs
                    fontFamily: Theme.fontMono
                }
            }

            Rectangle {
                id: recentLibrariesCard
                objectName: "recentLibrariesCard"
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(220, Math.max(48, recentCol.implicitHeight)) + 2
                radius: Theme.radiusMd
                color: Theme.bgSurfaceSubtle
                border.width: 1
                border.color: Theme.borderSubtle
                clip: true

                Flickable {
                    anchors { fill: parent; margins: 1 }
                    contentHeight: recentCol.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: MScrollBar { id: recentVBar }

                    ColumnLayout {
                        id: recentCol
                        width: parent.width - (recentVBar.visible ? 8 : 0)
                        spacing: 0

                        Repeater {
                            model: SyncController.recentLibraries
                            delegate: Rectangle {
                                id: libRow
                                objectName: "recentLibraryRow"
                                required property var modelData
                                required property int index
                                readonly property bool isCur: libRow.modelData.isCurrent === true
                                readonly property bool isMissing: libRow.modelData.exists === false
                                readonly property bool isNas: libRow.modelData.isNasShared === true
                                readonly property bool isNasOffline: isNas && libRow.modelData.nasOnline === false
                                readonly property string rowDb: String(libRow.modelData.dbPath || "")
                                readonly property string rowDir: String(libRow.modelData.dirPath || "")

                                Layout.fillWidth: true
                                implicitHeight: 54
                                color: libRow.isCur
                                    ? Theme.accentSoft
                                    : (libRowMouse.containsMouse ? Theme.bgHover : "transparent")
                                Behavior on color { ColorAnimation { duration: Theme.animMicro } }

                                // 行间 1px 内缩发丝分隔线
                                Rectangle {
                                    objectName: "recentLibraryDivider"
                                    visible: libRow.index > 0
                                    anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 12; rightMargin: 12 }
                                    height: 1
                                    color: Theme.borderDivider
                                }

                                // 当前素材库左侧强调指示条
                                Rectangle {
                                    visible: libRow.isCur
                                    anchors { left: parent.left; verticalCenter: parent.verticalCenter; leftMargin: 4 }
                                    width: 3
                                    height: 26
                                    radius: 1.5
                                    color: Theme.accent
                                }

                                RowLayout {
                                    anchors { fill: parent; leftMargin: 12; rightMargin: 8 }
                                    spacing: 10

                                    Rectangle {
                                        Layout.alignment: Qt.AlignVCenter
                                        implicitWidth: 28
                                        implicitHeight: 28
                                        radius: Theme.radiusSm
                                        color: libRow.isCur ? Theme.accentRing : Theme.bgElevated
                                        border.width: libRow.isCur ? 0 : 1
                                        border.color: Theme.borderSubtle

                                        MIcon {
                                            anchors.centerIn: parent
                                            name: libRow.isNas ? "sync" : "folder-open"
                                            size: 14
                                            color: libRow.isCur ? Theme.accentText
                                                : ((libRow.isMissing || libRow.isNasOffline) ? Theme.statusBusy : Theme.textSecondary)
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.alignment: Qt.AlignVCenter
                                        spacing: 3

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 6

                                            MText {
                                                Layout.fillWidth: true
                                                text: String(libRow.modelData.name || qsTr("未命名库"))
                                                color: libRow.isCur ? Theme.textPrimary
                                                    : (libRow.isMissing ? Theme.textMuted : Theme.textBody)
                                                fontSize: Theme.fontSizeMd
                                                fontWeight: libRow.isCur ? Theme.weightEmphasis : Theme.weightRegular
                                                elideRight: true
                                            }
                                            MPill {
                                                visible: libRow.isCur
                                                //: 最近素材库列表里的徽章，标出当前正在使用的那个素材库
                                                label: qsTr("当前")
                                                active: true
                                            }
                                            MPill {
                                                visible: libRow.isNas
                                                label: libRow.isNasOffline ? qsTr("NAS 离线") : "NAS"
                                                active: libRow.isCur && !libRow.isNasOffline
                                            }
                                            MPill {
                                                visible: libRow.isMissing && !libRow.isCur
                                                //: 最近素材库列表里的徽章，表示这个素材库的路径当前访问不到（磁盘未挂载或目录已删除）
                                                label: qsTr("不可达")
                                                active: false
                                            }
                                        }

                                        MText {
                                            Layout.fillWidth: true
                                            text: libRow.rowDir
                                            color: Theme.textMuted
                                            fontSize: Theme.fontSizeXs
                                            elideRight: true
                                        }
                                    }

                                    MText {
                                        visible: !libRow.isCur && libRowMouse.containsMouse && !libRow.isMissing
                                        Layout.alignment: Qt.AlignVCenter
                                        //: 鼠标悬停在最近素材库列表的某一行时显示，表示点击即可切换到这个素材库
                                        text: qsTr("切换")
                                        color: Theme.accentText
                                        fontSize: Theme.fontSizeXs
                                        fontWeight: Theme.weightEmphasis
                                    }

                                    MIconButton {
                                        visible: !libRow.isCur
                                        Layout.alignment: Qt.AlignVCenter
                                        iconName: "close"; tooltipText: qsTr("从最近列表移除")
                                        buttonSize: 26; iconSize: 13; circular: true
                                        onClicked: SyncController.removeRecentLibrary(libRow.rowDb)
                                    }
                                }

                                MouseArea {
                                    id: libRowMouse
                                    anchors { fill: parent; rightMargin: libRow.isCur ? 0 : 34 }
                                    hoverEnabled: true
                                    cursorShape: libRow.isCur ? Qt.ArrowCursor : Qt.PointingHandCursor
                                    onClicked: {
                                        if (libRow.isCur) return
                                        SyncController.switchLibrary(libRow.rowDb)
                                        managerModal.closed()
                                    }
                                }

                                MTooltip {
                                    visible: libRowMouse.containsMouse && libRow.rowDir.length > 0
                                    text: libRow.rowDir
                                }
                            }
                        }

                        Item {
                            visible: !SyncController.recentLibraries || SyncController.recentLibraries.length === 0
                            Layout.fillWidth: true
                            implicitHeight: 46

                            MText {
                                anchors.centerIn: parent
                                text: qsTr("暂无历史素材库记录")
                                color: Theme.textMuted
                                fontSize: Theme.fontSizeXs
                            }
                        }
                    }
                }
            }
        }

        // 3. 新建托管库 / 打开已有库
        RowLayout {
            visible: managerModal.creatingNew
            Layout.fillWidth: true
            spacing: 6

            MTextField {
                id: newLibInput
                fieldHeight: 32
                sidePadding: 10
                fontSize: Theme.fontSizeMd
                bgColor: Theme.bgCanvas
                textColor: Theme.textBody
                placeholder: qsTr("输入新托管素材库名称...")
                onEdited: (t) => managerModal.newLibName = t
                Binding {
                    target: newLibInput
                    property: "text"
                    value: managerModal.newLibName
                    when: !newLibInput.inputFocused
                    restoreMode: Binding.RestoreNone
                }
            }

            MButton {
                text: qsTr("选择存放目录…"); compact: true; variant: "primary"
                onClicked: createLibPicker.open()
            }
        }

        GridLayout {
            Layout.fillWidth: true
            Layout.topMargin: 4
            columns: 2
            uniformCellWidths: true
            columnSpacing: 10
            rowSpacing: 10

            Repeater {
                model: [
                    { id: "nas", text: qsTr("连接 NAS 共享库") },
                    { id: "open", text: qsTr("打开已有库…") },
                    { id: "indexed", text: qsTr("新建索引库") },
                    { id: "managed", text: "" }
                ]
                delegate: MButton {
                    id: gridActBtn
                    required property var modelData
                    readonly property bool isManagedBtn: gridActBtn.modelData.id === "managed"

                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.preferredHeight: 36
                    leftPadding: 14
                    rightPadding: 14
                    text: isManagedBtn ? (managerModal.creatingNew ? qsTr("取消新建") : qsTr("新建托管库")) : String(gridActBtn.modelData.text)
                    variant: (isManagedBtn && managerModal.creatingNew) ? "ghost" : "default"
                    onClicked: {
                        const actId = String(gridActBtn.modelData.id)
                        if (actId === "nas") joinNasLibPicker.open()
                        else if (actId === "open") openLibPicker.open()
                        else if (actId === "indexed") createIndexedLibPicker.open()
                        else managerModal.creatingNew = !managerModal.creatingNew
                    }
                }
            }
        }
        MButton {
            visible: PluginController.hasEnabledAction("miaopic.library-converter", "convert-library")
            Layout.fillWidth: true
            Layout.preferredHeight: 34
            text: PluginController.running && PluginController.runningPluginId === "miaopic.library-converter"
                ? qsTr("正在转换外部素材库…")
                : qsTr("转换 Eagle / 外部素材库（托管库 / 索引库）…")
            enabled: !PluginController.running
            onClicked: {
                managerModal.closed()
                PluginController.runAction("miaopic.library-converter", "convert-library", [], ({}), "libraryManager")
            }
        }
    }
}
