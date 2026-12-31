// IndexedFolderActionModal.qml — 索引素材库多文件夹归类（副本/引用）与真实路径删除迁移询问弹窗
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

MModal {
    id: actionModal

    property var plan: ({})
    property string selectedTargetFolderId: ""

    readonly property string planKind: plan && plan.kind ? String(plan.kind) : ""
    readonly property bool isDeleteKind: planKind === "delete"
    readonly property bool isImportDupKind: planKind === "import_dup"
    readonly property bool canMoveOption: !isImportDupKind && Boolean(plan && plan.canMove)
    readonly property int uncategorizedCount: plan && plan.uncategorizedCount ? Number(plan.uncategorizedCount) : 0
    readonly property int multiFolderCount: plan && plan.multiFolderCount ? Number(plan.multiFolderCount) : 0
    readonly property bool pureUncategorized: uncategorizedCount > 0 && multiFolderCount === 0
    readonly property string actionType: plan && plan.actionType ? String(plan.actionType) : ""
    readonly property int itemCount: isDeleteKind
        ? (plan && plan.affectedCount ? Number(plan.affectedCount) : 1)
        : (plan && plan.conflictCount ? Number(plan.conflictCount) : 1)
    readonly property string sampleName: plan && plan.sampleFileName ? String(plan.sampleFileName) : qsTr("所选素材")
    readonly property string itemPrefix: itemCount > 1
        //: 作为句子开头的素材描述，后面会接「已在其他文件夹中…」之类的谓语。%1 是其中一个文件名，%n 是素材总数
        ? qsTr("「%1」等 %n 项素材", "", itemCount).arg(String(sampleName))
        //: 作为句子开头的素材描述（只有一项素材时），%1 是文件名；各语言按自己的习惯换引号
        : qsTr("「%1」").arg(String(sampleName))
    readonly property string targetFolderName: plan && plan.targetFolderName ? String(plan.targetFolderName) : qsTr("目标文件夹")
    readonly property string sourceFolderId: plan && plan.sourceFolderId ? String(plan.sourceFolderId) : ""
    readonly property string sourceFolderName: plan && plan.sourceFolderName ? String(plan.sourceFolderName) : qsTr("当前文件夹")
    readonly property var candidateFolders: (plan && plan.candidateFolders) ? plan.candidateFolders : []

    readonly property string selectedTargetFolderName: {
        for (let i = 0; i < candidateFolders.length; ++i) {
            if (String(candidateFolders[i].id) === selectedTargetFolderId) return String(candidateFolders[i].name)
        }
        return candidateFolders.length > 0 ? String(candidateFolders[0].name) : ""
    }

    signal selectionCleared()
    signal proceedSystemTrash(var assetIds)

    title: isDeleteKind ? qsTr("原图正被其他文件夹引用")
         : (isImportDupKind ? qsTr("导入的素材已在库中")
         : (pureUncategorized ? qsTr("归入文件夹") : qsTr("添加到目标文件夹")))
    dialogWidth: 480

    function openWithPlan(nextPlan: var): void {
        actionModal.plan = nextPlan || ({})
        const cands = (actionModal.plan && actionModal.plan.candidateFolders) ? actionModal.plan.candidateFolders : []
        actionModal.selectedTargetFolderId = cands.length > 0 ? String(cands[0].id) : ""
        actionModal.open = true
    }

    function cancelAndClose(): void {
        if (actionModal.planKind === "import_dup") ImportController.cancelPendingIndexedImport()
        actionModal.open = false
    }

    function commitAssign(strategy: string): void {
        const p = actionModal.plan
        actionModal.open = false
        if (String(p.kind) === "import_dup") ImportController.confirmPendingIndexedImport(strategy)
        else OrganizeController.confirmIndexedAssign(p.assetIds, p.folderIds, strategy)
    }

    onClosed: cancelAndClose()

    component ChoiceOptionCard: Rectangle {
        id: optCard
        property string titleText: ""
        property string descText: ""
        property bool recommended: false
        signal chosen()

        Layout.fillWidth: true; Layout.minimumWidth: 0
        implicitHeight: optCol.implicitHeight + 20
        radius: Theme.radiusSm
        color: optMouse.containsMouse ? (optCard.recommended ? Theme.accentSoft : Theme.bgHover) : Theme.bgInput
        border.width: 1
        border.color: optCard.recommended
            ? (optMouse.containsMouse ? Theme.accent : Theme.accentRing)
            : (optMouse.containsMouse ? Theme.borderStrong : Theme.borderSubtle)

        Behavior on color { ColorAnimation { duration: Theme.animFast } }

        ColumnLayout {
            id: optCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
            spacing: 4

            RowLayout {
                Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 6
                MText {
                    text: optCard.titleText; color: Theme.textPrimary
                    fontSize: Theme.fontSizeMd; fontWeight: Theme.weightEmphasis
                }
                MPill { visible: optCard.recommended; /*: 选项卡片标题旁的角标，表示这是推荐的选项 */ label: qsTr("推荐"); active: true }
                Item { Layout.fillWidth: true }
            }

            MText {
                Layout.fillWidth: true; Layout.minimumWidth: 0
                text: optCard.descText; color: Theme.textMuted; fontSize: Theme.fontSizeXs; wrap: true
            }
        }

        MouseArea {
            id: optMouse
            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: optCard.chosen()
        }
    }

    // ═════════ 模式 A：归入目标文件夹（3 选 1：移动 / 仅引用 / 复制副本） ═════════
    ColumnLayout {
        visible: !actionModal.isDeleteKind
        Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 10

        MText {
            Layout.fillWidth: true; Layout.minimumWidth: 0
            text: actionModal.isImportDupKind
                //: %1 是素材描述（「文件名」或「文件名」等 N 项素材），%2 是目标文件夹名
                ? qsTr("%1已在索引库其他目录中。导入「%2」时，请选择文件保存方式：").arg(String(actionModal.itemPrefix)).arg(String(actionModal.targetFolderName))
                : (actionModal.pureUncategorized
                    //: %1 是素材描述（「文件名」或「文件名」等 N 项素材），%2 是目标文件夹名
                    ? qsTr("%1当前位于「未分类」。归入「%2」时，请选择磁盘文件处理方式：").arg(String(actionModal.itemPrefix)).arg(String(actionModal.targetFolderName))
                    //: %1 是素材描述（「文件名」或「文件名」等 N 项素材），%2 是目标文件夹名
                    : qsTr("%1已在其他文件夹中。归入「%2」时，请选择文件保存方式：").arg(String(actionModal.itemPrefix)).arg(String(actionModal.targetFolderName)))
            color: Theme.textSecondary; fontSize: Theme.fontSizeSm; wrap: true
        }

        ChoiceOptionCard {
            visible: actionModal.canMoveOption
            recommended: true
            titleText: qsTr("移动到目标文件夹")
            descText: qsTr("将硬盘上的原文件直接移入「%1」目录并切换归属（可在偏好设置中设为默认）。").arg(String(actionModal.targetFolderName))
            onChosen: actionModal.commitAssign("move")
        }

        ChoiceOptionCard {
            recommended: !actionModal.canMoveOption
            titleText: qsTr("只保留一份（仅引用）")
            descText: qsTr("文件留在原目录，在「%1」中仅建立引用，不占额外空间。").arg(String(actionModal.targetFolderName))
            onChosen: actionModal.commitAssign("reference")
        }

        ChoiceOptionCard {
            titleText: qsTr("额外复制一份")
            descText: qsTr("将文件复制到「%1」目录，作为独立副本保存。").arg(String(actionModal.targetFolderName))
            onChosen: actionModal.commitAssign("copy")
        }

        RowLayout {
            Layout.fillWidth: true; Layout.topMargin: 2
            Item { Layout.fillWidth: true }
            MButton { text: qsTr("取消"); variant: "ghost"; compact: true; onClicked: actionModal.cancelAndClose() }
        }
    }

    // ═════════ 模式 B：删除/移除真实路径那一张，询问是否迁入其他引用文件夹 ═════════
    ColumnLayout {
        visible: actionModal.isDeleteKind
        Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 10

        MText {
            Layout.fillWidth: true; Layout.minimumWidth: 0
            //: %1 是素材描述（「文件名」或「文件名」等 N 项素材），%2 是原文件所在的文件夹名
            text: qsTr("%1的原文件在「%2」中，且正被其他文件夹引用。是否先将文件移至其他文件夹？").arg(String(actionModal.itemPrefix)).arg(String(actionModal.sourceFolderName))
            color: Theme.textSecondary; fontSize: Theme.fontSizeSm; wrap: true
        }

        Rectangle {
            Layout.fillWidth: true; Layout.minimumWidth: 0
            implicitHeight: candCol.implicitHeight + 18
            radius: Theme.radiusSm; color: Theme.bgInput; border.width: 1; border.color: Theme.borderSubtle

            ColumnLayout {
                id: candCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                spacing: 6

                MText { text: qsTr("移入目标文件夹："); color: Theme.textEmphasis; fontSize: Theme.fontSizeXs; fontWeight: Theme.weightEmphasis }

                Flow {
                    Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 6
                    Repeater {
                        model: actionModal.candidateFolders
                        delegate: MButton {
                            id: candBtn
                            required property var modelData
                            text: String(candBtn.modelData.name); compact: true
                            active: actionModal.selectedTargetFolderId === String(candBtn.modelData.id)
                            onClicked: actionModal.selectedTargetFolderId = String(candBtn.modelData.id)
                        }
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true; Layout.topMargin: 2; spacing: 8

            MButton { text: qsTr("取消"); variant: "ghost"; compact: true; onClicked: actionModal.cancelAndClose() }
            Item { Layout.fillWidth: true }

            MButton {
                text: actionModal.actionType === "remove_from_folder" ? qsTr("保持原文件，仅移出分组")
                    : (actionModal.actionType === "system_trash" ? qsTr("不迁移，直接删除") : qsTr("不迁移，直接移除"))
                variant: actionModal.actionType === "remove_from_folder" ? "default" : "danger"
                compact: true
                onClicked: {
                    const p = actionModal.plan; const act = actionModal.actionType
                    actionModal.open = false
                    if (act === "remove_from_folder") OrganizeController.forceAssignFolders(p.assetIds, p.folderIds, "remove")
                    else if (act === "system_trash") actionModal.proceedSystemTrash(p.assetIds)
                    else { OrganizeController.removeAssets(p.assetIds, act.length > 0 ? act : "index_only"); actionModal.selectionCleared() }
                }
            }

            MButton {
                text: actionModal.selectedTargetFolderName.length > 0 ? qsTr("移至「%1」").arg(String(actionModal.selectedTargetFolderName)) : qsTr("移至引用文件夹")
                variant: "primary"; compact: true; enabled: actionModal.selectedTargetFolderId.length > 0
                onClicked: {
                    const p = actionModal.plan
                    const targetFid = actionModal.selectedTargetFolderId
                    const detachFid = (p.contextFolderId && String(p.contextFolderId).length > 0) ? String(p.contextFolderId) : actionModal.sourceFolderId
                    actionModal.open = false
                    OrganizeController.confirmIndexedRelocateAndDetach(p.assetIds, targetFid, detachFid)
                    if (actionModal.actionType !== "remove_from_folder") actionModal.selectionCleared()
                }
            }
        }
    }
}
