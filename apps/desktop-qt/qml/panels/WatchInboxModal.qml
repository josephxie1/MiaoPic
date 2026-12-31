// WatchInboxModal.qml — E4 外部输出目录监听（Watch Inbox：自动入库 ComfyUI / A1111 产图并解析 AI 参数与批次成叠）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import QtQuick.Layouts
import MiaoPic

MModal {
    id: root
    title: qsTr("外部目录自动入库（Watch Inbox）")
    dialogWidth: 740
    open: AiMcpController.watchInboxModalOpen
    onClosed: AiMcpController.setWatchInboxModalOpen(false)

    property string newName: ""
    property string newPath: ""
    property string newMode: "copy"
    //: 新建监听规则时预填的默认标签；这是逗号分隔的标签列表，逗号必须保留
    property string newTags: qsTr("ComfyUI, 自动入库")
    property bool newAutoParse: true
    property bool newAutoStack: true

    function statusForRule(ruleId: string): var {
        const list = AiMcpController.watchInboxStatuses || []
        for (let i = 0; i < list.length; ++i) {
            if (String(list[i].ruleId) === ruleId) return list[i]
        }
        return null
    }

    function modeLabel(mode: string): string {
        if (mode === "move") return qsTr("移动入库")
        if (mode === "index_in_place") return qsTr("就地索引")
        return qsTr("拷贝入库")
    }

    readonly property bool allowIndexInPlace: LibraryController.libraryKind === "indexed"

    onOpenChanged: {
        if (open && !allowIndexInPlace && newMode === "index_in_place") newMode = "copy"
    }
    onAllowIndexInPlaceChanged: {
        if (!allowIndexInPlace && newMode === "index_in_place") newMode = "copy"
    }

    Component.onCompleted: AiMcpController.refreshWatchInboxes()

    FolderDialog {
        id: watchDirDialog
        title: qsTr("选择要监听的外部输出目录（如 ComfyUI/output）")
        onAccepted: {
            const p = LibraryController.urlToLocalPath(selectedFolder)
            if (p.length > 0) root.newPath = p
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 10

        MText {
            Layout.fillWidth: true
            text: qsTr("挂载 ComfyUI / A1111 / Blender 等外部输出目录：落盘后自动进行 300ms 体积稳定检测再安全入库、解析 Prompt/LoRA/C2PA，并可自动批次成叠。")
            fontSize: Theme.fontSizeXs
            color: Theme.textMuted
            wrap: true
        }

        // 新增规则表单
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: addCol.implicitHeight + 18
            radius: Theme.radiusMd
            color: Theme.bgSurfaceSubtle
            border.width: 0

            ColumnLayout {
                id: addCol
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 10 }
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    MTextField {
                        Layout.preferredWidth: 180
                        placeholder: qsTr("规则名称（如 ComfyUI）")
                        onEdited: (t) => root.newName = t
                        Binding on text { value: root.newName; restoreMode: Binding.RestoreNone }
                    }
                    MTextField {
                        Layout.fillWidth: true
                        placeholder: qsTr("外部输出目录路径...")
                        onEdited: (t) => root.newPath = t
                        Binding on text { value: root.newPath; restoreMode: Binding.RestoreNone }
                    }
                    MButton {
                        text: qsTr("浏览...")
                        compact: true
                        onClicked: watchDirDialog.open()
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    MOptionChipsRow {
                        model: root.allowIndexInPlace
                            ? [
                                { id: "copy", label: qsTr("拷贝入库") },
                                { id: "move", label: qsTr("移动入库") },
                                { id: "index_in_place", label: qsTr("就地索引") }
                              ]
                            : [
                                { id: "copy", label: qsTr("拷贝入库") },
                                { id: "move", label: qsTr("移动入库") }
                              ]
                        currentValue: root.newMode
                        onSelected: (v) => root.newMode = String(v)
                    }
                    MTextField {
                        Layout.fillWidth: true
                        placeholder: qsTr("默认标签（逗号分隔）")
                        onEdited: (t) => root.newTags = t
                        Binding on text { value: root.newTags; restoreMode: Binding.RestoreNone }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    MToggleSwitch {
                        compact: true
                        label: qsTr("自动解析 AI/C2PA 参数")
                        checked: root.newAutoParse
                        onToggled: (next) => root.newAutoParse = next
                    }
                    MToggleSwitch {
                        compact: true
                        label: qsTr("同批产图自动成叠")
                        checked: root.newAutoStack
                        onToggled: (next) => root.newAutoStack = next
                    }
                    Item { Layout.fillWidth: true }
                    MButton {
                        text: qsTr("+ 添加并启用监听")
                        variant: "primary"
                        compact: true
                        enabled: !LibraryController.readOnly && root.newName.trim().length > 0 && root.newPath.trim().length > 0
                        onClicked: {
                            AiMcpController.saveWatchInbox(
                                "", root.newName, root.newPath, root.newMode, "",
                                root.newTags, root.newAutoParse, root.newAutoStack, true
                            )
                            root.newName = ""
                            root.newPath = ""
                        }
                    }
                }
            }
        }

        // 已配置的监听规则列表
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 260

            MText {
                anchors.centerIn: parent
                visible: AiMcpController.watchInboxes.length === 0
                text: qsTr("尚未配置 Watch Inbox 外部目录规则")
                fontSize: Theme.fontSizeXs
                color: Theme.textMuted
            }

            ListView {
                anchors { fill: parent; margins: 8 }
                clip: true
                spacing: 6
                model: AiMcpController.watchInboxes

                delegate: Rectangle {
                    id: ruleRow
                    required property var modelData
                    readonly property var st: root.statusForRule(String(ruleRow.modelData.id))
                    readonly property bool isActive: Boolean(st && st.active)
                    readonly property string errText: st && st.error ? String(st.error) : ""
                    width: ListView.view.width
                    height: 76
                    radius: Theme.radiusSm
                    color: Theme.bgSurfaceSubtle
                    border.width: ruleRow.errText.length > 0 ? 1 : 0
                    border.color: Theme.statusError

                    RowLayout {
                        anchors { fill: parent; leftMargin: 12; rightMargin: 10 }
                        spacing: 10

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 4
                            RowLayout {
                                spacing: 6
                                MText {
                                    text: String(ruleRow.modelData.name || qsTr("未命名规则"))
                                    fontSize: Theme.fontSizeSm
                                    fontWeight: Theme.weightEmphasis
                                    color: Theme.textEmphasis
                                }
                                MPill {
                                    label: ruleRow.errText.length > 0 ? qsTr("目录不可达")
                                        : (ruleRow.isActive ? qsTr("监听中") : (ruleRow.modelData.enabled ? qsTr("待重载") : qsTr("已暂停")))
                                    active: ruleRow.isActive
                                }
                                MPill { label: root.modeLabel(String(ruleRow.modelData.importMode || "copy")) }
                            }
                            MText {
                                Layout.fillWidth: true
                                text: String(ruleRow.modelData.watchPath || "")
                                fontFamily: Theme.fontMono
                                fontSize: Theme.fontSizeXs
                                color: Theme.textMuted
                                elideRight: true
                            }
                            MText {
                                Layout.fillWidth: true
                                text: (ruleRow.modelData.autoParseAi ? qsTr("自动 AI 解析") : qsTr("不解析 AI"))
                                    + " · " + (ruleRow.modelData.autoStackBatch ? qsTr("批次成叠") : qsTr("平铺入库"))
                                    + ((ruleRow.modelData.autoTags && ruleRow.modelData.autoTags.length > 0)
                                        ? (" · " + qsTr("标签: %1").arg(String(ruleRow.modelData.autoTags.join(", ")))) : "")
                                fontSize: Theme.fontSizeXs
                                color: Theme.textMuted
                                elideRight: true
                            }
                        }

                        MButton {
                            text: qsTr("立即扫描")
                            compact: true
                            enabled: !LibraryController.readOnly
                            onClicked: AiMcpController.scanWatchInboxNow(String(ruleRow.modelData.id))
                        }
                        MButton {
                            text: ruleRow.modelData.enabled ? qsTr("暂停") : qsTr("启用")
                            compact: true
                            enabled: !LibraryController.readOnly
                            onClicked: {
                                const tags = (ruleRow.modelData.autoTags || []).join(", ")
                                AiMcpController.saveWatchInbox(
                                    String(ruleRow.modelData.id),
                                    String(ruleRow.modelData.name || ""),
                                    String(ruleRow.modelData.watchPath || ""),
                                    String(ruleRow.modelData.importMode || "copy"),
                                    String(ruleRow.modelData.targetFolderId || ""),
                                    tags,
                                    Boolean(ruleRow.modelData.autoParseAi),
                                    Boolean(ruleRow.modelData.autoStackBatch),
                                    !Boolean(ruleRow.modelData.enabled)
                                )
                            }
                        }
                        MButton {
                            text: qsTr("删除")
                            variant: "danger"
                            compact: true
                            enabled: !LibraryController.readOnly
                            onClicked: AiMcpController.deleteWatchInbox(String(ruleRow.modelData.id))
                        }
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            MButton {
                text: qsTr("重载监听器")
                compact: true
                onClicked: AiMcpController.reloadWatchInboxes()
            }
            Item { Layout.fillWidth: true }
            MButton {
                text: qsTr("关闭")
                compact: true
                onClicked: AiMcpController.setWatchInboxModalOpen(false)
            }
        }
    }
}
