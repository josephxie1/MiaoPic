pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

MModal {
    id: actionModal

    property string actionMode: "createFolder"
    property string targetId: ""
    property var pendingAssetIds: []
    property string initialValue: ""
    property string initialQuery: ""

    readonly property bool isSmartCreate: actionModal.actionMode === "createSmartFolder"
    readonly property var titleMap: ({
        renameFolder: qsTr("重命名文件夹"),
        renameTag: qsTr("重命名标签"),
        createSmartFolder: qsTr("保存为智能文件夹"),
        renameSmartFolder: qsTr("重命名智能文件夹"),
        createBoard: qsTr("新建白板"),
        createBoardWithAssets: qsTr("新建白板"),
        renameBoard: qsTr("重命名白板")
    })

    function openCreateBoardWithAssets(ids: var): void {
        actionModal.pendingAssetIds = ids || []
        openAction("createBoardWithAssets", "", qsTr("新建白板"), "")
    }

    function openAction(mode: string, id: string, initialText: string, queryText: string): void {
        actionModal.actionMode = mode
        actionModal.targetId = id
        actionModal.initialValue = initialText
        actionModal.initialQuery = queryText || ""
        nameInput.text = initialText
        queryInput.text = queryText || ""
        actionModal.open = true
        nameInput.forceInputFocus()
        nameInput.selectAll()
    }

    function submit(): void {
        const val = nameInput.text.trim(), m = actionModal.actionMode, tid = actionModal.targetId
        if (val.length === 0) return
        if (m === "createFolder") OrganizeController.createFolder(tid, val, "", tid.length > 0)
        else if (m === "renameFolder") OrganizeController.renameFolder(tid, val)
        else if (m === "renameTag") OrganizeController.renameTag(tid, val)
        else if (m === "createSmartFolder") {
            const q = queryInput.text.trim()
            if (q.length === 0) return
            SearchController.createSmartFolder(val, q)
        } else if (m === "renameSmartFolder") SearchController.renameSmartFolder(tid, val)
        else if (m === "createBoard") {
            BoardController.createBoard(val, "dots", true)
            if (AppShellController.boardDetached) {
                AppShellController.raiseBoardWindow()
            } else {
                AppShellController.activePage = "board"
            }
        }
        else if (m === "createBoardWithAssets") AssetContextController.createBoardAndSendAssets(val, actionModal.pendingAssetIds)
        else if (m === "renameBoard") BoardController.renameBoard(tid, val)
        actionModal.open = false
        actionModal.closed()
    }

    title: actionModal.titleMap[actionModal.actionMode] || (actionModal.targetId.length > 0 ? qsTr("新建子文件夹") : qsTr("新建文件夹"))
    dialogWidth: isSmartCreate ? 420 : 380

    ColumnLayout {
        Layout.fillWidth: true; spacing: 8

        MText { visible: actionModal.isSmartCreate; text: qsTr("名称"); color: Theme.textSecondary; fontSize: Theme.fontSizeXs }
        MTextField {
            id: nameInput
            placeholder: actionModal.isSmartCreate ? qsTr("例如：高星暖黄海报…") : qsTr("输入名称…")
            onAccepted: actionModal.submit()
        }

        MText { visible: actionModal.isSmartCreate; /*: 括号里是搜索语法示例，A/C=暖黄、W+2000、*+4 都由程序解析；翻译时示例要保持为程序能识别的写法 */ text: qsTr("搜索条件（如 A/C=暖黄 W+2000 *+4）"); color: Theme.textSecondary; fontSize: Theme.fontSizeXs }
        MTextField {
            id: queryInput
            visible: actionModal.isSmartCreate
            monospace: true
            fontSize: Theme.fontSizeXs
            placeholder: qsTr("输入搜索条件…")
            onAccepted: actionModal.submit()
        }
    }

    RowLayout {
        Layout.fillWidth: true; Layout.topMargin: 4; spacing: 8
        Item { Layout.fillWidth: true }
        MButton { text: qsTr("取消"); compact: true; pill: true; variant: "ghost"; onClicked: { actionModal.open = false; actionModal.closed() } }
        MButton {
            text: actionModal.actionMode.indexOf("rename") === 0 ? qsTr("重命名") : (actionModal.isSmartCreate ? qsTr("保存") : qsTr("创建"))
            compact: true; pill: true; variant: "primary"
            enabled: nameInput.text.trim().length > 0 && (!actionModal.isSmartCreate || queryInput.text.trim().length > 0)
            onClicked: actionModal.submit()
        }
    }
}
