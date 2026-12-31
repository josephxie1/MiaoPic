// StackDrawerModal.qml — E1 素材叠放与衍生血缘 DAG / 时间轴抽屉弹窗
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import MiaoPic

MModal {
    id: drawerModal

    property var stackDetail: AiMcpController.activeStackDetail
    property string activeTab: "timeline" // "timeline" | "dag"

    signal requestCompare(var assetIds)
    signal requestLocateAsset(string assetId)

    readonly property var stackMeta: (stackDetail && stackDetail.stack) ? stackDetail.stack : ({})
    readonly property var stackItems: (stackDetail && stackDetail.items) ? stackDetail.items : []
    readonly property var lineageEdges: (stackDetail && stackDetail.lineageEdges) ? stackDetail.lineageEdges : []
    readonly property string stackId: stackMeta.id ? String(stackMeta.id) : ""
    readonly property string coverId: stackMeta.coverAssetId ? String(stackMeta.coverAssetId) : ""
    readonly property string kindLabel: {
        const k = stackMeta.kind ? String(stackMeta.kind) : "manual"
        //: 素材叠的类型：按 AI 衍生关系（生图 / 重绘 / 超分产生的父子血缘）自动归成的一叠
        if (k === "lineage") return qsTr("衍生血缘叠")
        //: 素材叠的类型：同一批 AI 生图（俗称「抽卡」）的结果归成的一叠
        if (k === "batch") return qsTr("抽卡批次叠")
        //: 素材叠的类型：用户手动把几张素材叠放在一起
        return qsTr("手动素材叠")
    }

    function fileNameForId(aid: string): string {
        for (let i = 0; i < stackItems.length; ++i) {
            if (String(stackItems[i].id) === aid) return String(stackItems[i].fileName || aid)
        }
        return aid
    }

    function compareTopIds(): var {
        const out = []
        for (let i = 0; i < Math.min(4, stackItems.length); ++i) {
            out.push(String(stackItems[i].id))
        }
        return out
    }

    open: AiMcpController.stackDrawerOpen
    dialogWidth: 760
    //: 素材叠详情弹窗标题的后半段（前面会拼上素材叠类型）：%1 是素材叠名称，%n 是成员数量
    title: drawerModal.kindLabel + " · " + qsTr("%1 (%n 项)", "", drawerModal.stackItems.length).arg(String(drawerModal.stackMeta.title && String(drawerModal.stackMeta.title).length > 0
        ? String(drawerModal.stackMeta.title) : qsTr("素材叠详情")))
    onClosed: AiMcpController.closeStackDrawer()

    ColumnLayout {
        Layout.fillWidth: true
        Layout.preferredHeight: 460
        spacing: 12

        // 顶栏：视图切换 + 解散/对比
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            MOptionChipsRow {
                model: [
                    //: 素材叠详情里的视图切换项：以卡片网格列出这一叠里的全部成员图片
                    { id: "timeline", label: qsTr("成员变体") },
                    //: 素材叠详情里的视图切换项：衍生关系图（DAG），%1 是衍生关系的条数
                    { id: "dag", label: qsTr("衍生 DAG (%1)").arg(String(drawerModal.lineageEdges.length)) }
                ]
                currentValue: drawerModal.activeTab
                onSelected: (v) => drawerModal.activeTab = String(v)
            }
            Item { Layout.fillWidth: true }
            MButton {
                visible: drawerModal.stackItems.length >= 2
                text: qsTr("并排对比"); compact: true
                onClicked: {
                    const ids = drawerModal.compareTopIds()
                    drawerModal.requestCompare(ids)
                    AiMcpController.closeStackDrawer()
                }
            }
            MButton {
                id: dissolveBtn
                property bool armed: false
                text: armed ? qsTr("确认解散叠放") : qsTr("解散叠放…")
                compact: true; pill: true; variant: "danger"
                enabled: !LibraryController.readOnly && drawerModal.stackId.length > 0
                Timer {
                    id: dissolveArmTimer
                    interval: 4000
                    repeat: false
                    onTriggered: dissolveBtn.armed = false
                }
                onClicked: {
                    if (!armed) { armed = true; dissolveArmTimer.restart(); return }
                    dissolveArmTimer.stop()
                    armed = false
                    AiMcpController.dissolveStack(drawerModal.stackId)
                }
            }
        }

        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderSubtle }

        // Tab 1: 成员卡片时间轴网格
        GridView {
            visible: drawerModal.activeTab === "timeline"
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            cellWidth: Math.floor(width / 3)
            cellHeight: 224
            model: drawerModal.stackItems
            ScrollBar.vertical: MScrollBar {}

            delegate: Item {
                id: mWrap
                required property var modelData
                width: GridView.view.cellWidth
                height: GridView.view.cellHeight

                readonly property string itemId: String(modelData.id || "")
                readonly property bool isCover: itemId === drawerModal.coverId

                Rectangle {
                    anchors { fill: parent; margins: 6 }
                    radius: Theme.radiusCard
                    color: Theme.bgCard
                    border.width: mWrap.isCover ? 2 : 1
                    border.color: mWrap.isCover ? Theme.accentRing : Theme.borderSubtle

                    ColumnLayout {
                        anchors { fill: parent; margins: 8 }
                        spacing: 6

                        Rectangle {
                            Layout.fillWidth: true; Layout.fillHeight: true
                            radius: Theme.radiusSm; color: Theme.bgCardMedia; clip: true

                            Image {
                                anchors.fill: parent
                                asynchronous: true; cache: false; fillMode: Image.PreserveAspectFit
                                source: drawerModal.open && mWrap.itemId.length > 0
                                    ? ("image://miaopic-thumb/asset/" + mWrap.itemId + "?edge=384&prio=med") : ""
                            }
                            Rectangle {
                                visible: mWrap.isCover
                                anchors { top: parent.top; left: parent.left; margins: 6 }
                                width: covLbl.implicitWidth + 10; height: 20; radius: Theme.radiusXs
                                color: Theme.accent; border.width: 1; border.color: Theme.accentRing
                                MText { id: covLbl; anchors.centerIn: parent; /*: 素材叠成员卡片上的角标：这张图是该素材叠的封面 */ text: qsTr("封面"); color: Theme.textOnAccent; fontSize: Theme.fontSize2xs; fontWeight: Theme.weightEmphasis }
                            }
                        }

                        MText {
                            Layout.fillWidth: true; elideRight: true
                            text: String(mWrap.modelData.fileName || "")
                            color: Theme.textPrimary; fontSize: Theme.fontSizeXs; fontWeight: Theme.weightEmphasis
                        }

                        RowLayout {
                            Layout.fillWidth: true; spacing: 4
                            MButton {
                                visible: !mWrap.isCover
                                text: qsTr("设封面"); compact: true; enabled: !LibraryController.readOnly
                                onClicked: AiMcpController.setStackCover(drawerModal.stackId, mWrap.itemId)
                            }
                            MButton {
                                //: 素材叠成员卡片上的按钮：关闭弹窗并在素材网格里跳转、选中这张图
                                text: qsTr("定位"); compact: true; variant: "ghost"
                                onClicked: {
                                    const targetId = mWrap.itemId
                                    drawerModal.requestLocateAsset(targetId)
                                    AiMcpController.closeStackDrawer()
                                }
                            }
                            Item { Layout.fillWidth: true }
                            MButton {
                                //: 素材叠成员卡片上的按钮：把这张图移出当前素材叠（不删除文件）
                                text: qsTr("移出"); compact: true; variant: "ghost"
                                enabled: !LibraryController.readOnly
                                onClicked: AiMcpController.removeAssetsFromStacks([mWrap.itemId])
                            }
                        }
                    }
                }
            }
        }

        // Tab 2: 衍生血缘 DAG 关系链
        ListView {
            visible: drawerModal.activeTab === "dag"
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 8
            model: drawerModal.lineageEdges
            ScrollBar.vertical: MScrollBar {}

            MText {
                anchors.centerIn: parent
                visible: drawerModal.lineageEdges.length === 0
                text: qsTr("当前素材叠暂无父子衍生血缘记录（由 AI 生图/重绘/超分产生的衍生图将自动记录血缘 DAG）")
                color: Theme.textMuted; fontSize: Theme.fontSizeSm; wrap: true
                width: Math.min(implicitWidth, parent.width - 40); horizontalAlignment: Qt.AlignHCenter
            }

            delegate: Rectangle {
                id: edgeCard
                required property var modelData
                width: ListView.view.width
                height: edgeCol.implicitHeight + 16
                radius: Theme.radiusSm
                color: Theme.bgSurfaceSubtle
                border.width: 1; border.color: Theme.borderSubtle

                ColumnLayout {
                    id: edgeCol
                    anchors { fill: parent; margins: 8 }
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true; spacing: 8
                        MPill { label: drawerModal.fileNameForId(String(edgeCard.modelData.parentAssetId || "")) }
                        MText {
                            text: "── " + String(edgeCard.modelData.relationType || "derived") + " ──▶"
                            color: Theme.accentText; fontSize: Theme.fontSizeXs; fontWeight: Theme.weightEmphasis
                        }
                        MPill { label: drawerModal.fileNameForId(String(edgeCard.modelData.childAssetId || "")); active: true }
                        Item { Layout.fillWidth: true }
                        MText {
                            visible: edgeCard.modelData.model && String(edgeCard.modelData.model).length > 0
                            text: String(edgeCard.modelData.model || "")
                            color: Theme.textMuted; fontSize: Theme.fontSizeXs
                        }
                    }

                    MText {
                        visible: edgeCard.modelData.prompt && String(edgeCard.modelData.prompt).length > 0
                        Layout.fillWidth: true; wrap: true
                        text: "Prompt: " + String(edgeCard.modelData.prompt || "")
                        color: Theme.textSecondary; fontSize: Theme.fontSizeXs
                    }
                }
            }
        }
    }
}
