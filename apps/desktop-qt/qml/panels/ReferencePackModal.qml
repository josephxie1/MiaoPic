// ReferencePackModal.qml — E4 多模态参考包（ReferencePack）管理、角色编排、拼图+JSON 导出与 ComfyUI 一键投喂
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import QtQuick.Layouts
import MiaoPic

MModal {
    id: root
    title: qsTr("多模态参考包（ReferencePack）")
    dialogWidth: 820
    open: AiMcpController.referencePackModalOpen
    onClosed: AiMcpController.setReferencePackModalOpen(false)

    property string editPackId: ""
    property string editName: ""
    property string editPrompt: ""
    property string editNegative: ""
    property string editNotes: ""
    property var editItems: []
    property string selectedWorkflowId: ""

    readonly property var roleOptions: [
        //: 参考图在参考包里的用途选项：作为人物角色（character）的参考
        { id: "character", label: qsTr("角色") },
        //: 参考图在参考包里的用途选项：作为画面风格的参考
        { id: "style", label: qsTr("风格") },
        //: 参考图在参考包里的用途选项：作为光影 / 打光的参考
        { id: "lighting", label: qsTr("光影") },
        //: 参考图在参考包里的用途选项：作为构图的参考
        { id: "composition", label: qsTr("构图") },
        //: 参考图在参考包里的用途选项：不限定用途的通用参考
        { id: "reference", label: qsTr("通用") }
    ]

    function loadFromActive(): void {
        const det = AiMcpController.activeReferencePack || ({})
        const p = det.pack || ({})
        root.editPackId = String(p.id || "")
        root.editName = String(p.name || "")
        root.editPrompt = String(p.promptTemplate || "")
        root.editNegative = String(p.negativePrompt || "")
        root.editNotes = String(p.styleNotes || "")
        const rawItems = det.items || []
        const copied = []
        for (let i = 0; i < rawItems.length; ++i) {
            const it = rawItems[i]
            copied.push({
                assetId: String(it.assetId || ""),
                fileName: String(it.fileName || it.assetId || ""),
                role: String(it.role || "reference"),
                weight: Number(it.weight !== undefined ? it.weight : 1.0)
            })
        }
        root.editItems = copied
    }

    function updateItemRole(idx: int, role: string): void {
        const next = root.editItems.slice()
        if (idx < 0 || idx >= next.length) return
        next[idx] = Object.assign({}, next[idx], { role: role })
        root.editItems = next
    }

    function cycleItemWeight(idx: int): void {
        const next = root.editItems.slice()
        if (idx < 0 || idx >= next.length) return
        const cur = Number(next[idx].weight || 1.0)
        const nextW = cur < 0.8 ? 1.0 : (cur < 1.3 ? 1.5 : 0.6)
        next[idx] = Object.assign({}, next[idx], { weight: nextW })
        root.editItems = next
    }

    function removeItemAt(idx: int): void {
        const next = root.editItems.slice()
        if (idx < 0 || idx >= next.length) return
        next.splice(idx, 1)
        root.editItems = next
    }

    Connections {
        target: AiMcpController
        function onReferencePacksChanged(): void {
            root.loadFromActive()
        }
    }

    Component.onCompleted: {
        AiMcpController.refreshReferencePacks()
        AiMcpController.refreshComfyTemplates()
        root.loadFromActive()
    }

    FolderDialog {
        id: exportDirDialog
        title: qsTr("选择参考拼图与 JSON 导出目录")
        onAccepted: {
            if (root.editPackId.length > 0) {
                AiMcpController.exportReferencePack(root.editPackId, selectedFolder.toString(), "png", 512)
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.preferredHeight: 470
        spacing: 12

        // 左侧参考包列表
        Rectangle {
            Layout.preferredWidth: 228
            Layout.fillHeight: true
            radius: Theme.radiusMd
            color: Theme.bgSurfaceSubtle
            border.width: 0

            ColumnLayout {
                anchors { fill: parent; margins: 10 }
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    MText {
                        Layout.fillWidth: true
                        text: qsTr("参考包 (%1)").arg(String(AiMcpController.referencePacks.length))
                        fontSize: Theme.fontSizeSm
                        fontWeight: Theme.weightEmphasis
                        color: Theme.textEmphasis
                    }
                    MButton {
                        text: qsTr("+ 新建")
                        compact: true
                        enabled: !LibraryController.readOnly
                        onClicked: {
                            root.editPackId = ""
                            root.editName = qsTr("未命名参考包")
                            root.editPrompt = ""
                            root.editNegative = ""
                            root.editNotes = ""
                            root.editItems = []
                        }
                    }
                }

                ListView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 6
                    model: AiMcpController.referencePacks

                    delegate: Rectangle {
                        id: packRow
                        required property var modelData
                        readonly property bool selected: String(packRow.modelData.id) === root.editPackId
                        width: ListView.view.width
                        height: 50
                        radius: Theme.radiusSm
                        color: packRow.selected
                            ? Theme.accentSoft
                            : "transparent"
                        border.width: 0

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: AiMcpController.loadReferencePackDetail(String(packRow.modelData.id))
                        }

                        ColumnLayout {
                            anchors { fill: parent; leftMargin: 10; rightMargin: 10; topMargin: 6; bottomMargin: 6 }
                            spacing: 2
                            MText {
                                Layout.fillWidth: true
                                text: String(packRow.modelData.name || qsTr("未命名"))
                                fontSize: Theme.fontSizeXs
                                fontWeight: Theme.weightEmphasis
                                color: Theme.textEmphasis
                                elideRight: true
                            }
                            MText {
                                Layout.fillWidth: true
                                text: qsTr("%n 张参考图", "", Number(packRow.modelData.itemCount || 0))
                                    + (packRow.modelData.sourceBoardId ? " · " + qsTr("来自白板") : "")
                                fontSize: 11
                                color: Theme.textMuted
                                elideRight: true
                            }
                        }
                    }
                }
            }
        }

        // 右侧参考包详情与导出/投喂编辑器
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                MTextField {
                    Layout.fillWidth: true
                    placeholder: qsTr("参考包名称（如：赛博角色 A 设定集）")
                    onEdited: (t) => root.editName = t
                    Binding on text { value: root.editName; restoreMode: Binding.RestoreNone }
                }
                MButton {
                    text: qsTr("保存")
                    variant: "primary"
                    compact: true
                    enabled: !LibraryController.readOnly && root.editName.trim().length > 0
                    onClicked: AiMcpController.saveReferencePack(
                        root.editPackId, root.editName, root.editPrompt,
                        root.editNegative, root.editNotes, root.editItems
                    )
                }
                MButton {
                    text: qsTr("删除")
                    variant: "danger"
                    compact: true
                    enabled: !LibraryController.readOnly && root.editPackId.length > 0
                    onClicked: AiMcpController.deleteReferencePack(root.editPackId)
                }
            }

            MTextField {
                Layout.fillWidth: true
                placeholder: qsTr("正向 Prompt 模板（一键投喂 ComfyUI 与 MCP Agent 可直接读取）")
                onEdited: (t) => root.editPrompt = t
                Binding on text { value: root.editPrompt; restoreMode: Binding.RestoreNone }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                MTextField {
                    Layout.fillWidth: true
                    placeholder: qsTr("反向 Prompt（可选）")
                    onEdited: (t) => root.editNegative = t
                    Binding on text { value: root.editNegative; restoreMode: Binding.RestoreNone }
                }
                MTextField {
                    Layout.fillWidth: true
                    placeholder: qsTr("风格 / 配色 / 灯光说明便签")
                    onEdited: (t) => root.editNotes = t
                    Binding on text { value: root.editNotes; restoreMode: Binding.RestoreNone }
                }
            }

            MText {
                text: qsTr("参考素材与角色分配 (%n 项 · 画廊多选或白板 Frame 右键可一键打包)", "", root.editItems.length)
                fontSize: Theme.fontSizeXs
                color: Theme.textMuted
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: Theme.radiusSm
                color: Theme.bgSurfaceSubtle
                border.width: 0

                MText {
                    anchors.centerIn: parent
                    visible: root.editItems.length === 0
                    text: qsTr("暂无参考图；请在画廊多选素材点击「打包参考包」，或在白板 Frame 右键「同步为参考包」")
                    fontSize: Theme.fontSizeXs
                    color: Theme.textMuted
                }

                ListView {
                    anchors { fill: parent; margins: 8 }
                    clip: true
                    spacing: 6
                    model: root.editItems

                    delegate: Rectangle {
                        id: itemRow
                        required property int index
                        required property var modelData
                        width: ListView.view.width
                        height: 44
                        radius: Theme.radiusXs
                        color: "transparent"
                        border.width: 0

                        RowLayout {
                            anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                            spacing: 6

                            MText {
                                text: "#" + (itemRow.index + 1)
                                fontFamily: Theme.fontMono
                                fontSize: Theme.fontSizeXs
                                color: Theme.textMuted
                            }
                            MText {
                                Layout.fillWidth: true
                                text: String(itemRow.modelData.fileName || itemRow.modelData.assetId)
                                fontSize: Theme.fontSizeXs
                                color: Theme.textEmphasis
                                elideRight: true
                            }
                            MOptionChipsRow {
                                model: root.roleOptions
                                currentValue: String(itemRow.modelData.role || "reference")
                                onSelected: (v) => root.updateItemRole(itemRow.index, String(v))
                            }
                            MButton {
                                text: qsTr("权重 %1").arg(String(Number(itemRow.modelData.weight || 1.0).toFixed(1)))
                                compact: true
                                onClicked: root.cycleItemWeight(itemRow.index)
                            }
                            MIconButton {
                                iconText: "✕"
                                buttonSize: 22
                                onClicked: root.removeItemAt(itemRow.index)
                            }
                        }
                    }
                }
            }

            // 底部出库投喂动作栏
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                MButton {
                    text: qsTr("导出参考拼图 + JSON")
                    compact: true
                    enabled: root.editPackId.length > 0 && root.editItems.length > 0
                    onClicked: exportDirDialog.open()
                }
                MButton {
                    text: AiMcpController.generatingImage ? qsTr("ComfyUI 生成中...") : qsTr("一键投喂 ComfyUI")
                    variant: "primary"
                    compact: true
                    enabled: !LibraryController.readOnly && !AiMcpController.generatingImage && root.editPackId.length > 0
                    onClicked: AiMcpController.feedReferencePackToComfyUi(root.editPackId, root.selectedWorkflowId, root.editPrompt)
                }
                Item { Layout.fillWidth: true }
                MButton {
                    text: qsTr("关闭")
                    compact: true
                    onClicked: AiMcpController.setReferencePackModalOpen(false)
                }
            }
        }
    }
}
