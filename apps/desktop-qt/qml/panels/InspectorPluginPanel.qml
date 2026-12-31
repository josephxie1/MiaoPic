pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

ColumnLayout {
    id: panelRoot

    property string assetId: ""
    property string assetExt: ""
    property bool readOnly: false

    // 显式依赖 PluginController.plugins 以便插件启停/导入刷新后自动重算扩展名过滤结果
    readonly property var actions: {
        const _dep = PluginController.plugins
        return PluginController.inspectorActionsFor(panelRoot.assetExt)
    }
    readonly property var metaItems: PluginController.activeAssetMeta
    readonly property bool hasContent: panelRoot.actions.length > 0 || panelRoot.metaItems.length > 0 || PluginController.running

    Layout.fillWidth: true
    Layout.minimumWidth: 0
    spacing: 8

    RowLayout {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        spacing: 6

        MText {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            text: qsTr("插件与扩展信息")
            color: Theme.textSecondary
            fontSize: Theme.fontSizeXs
            fontWeight: Theme.weightEmphasis
            elideRight: true
        }

        MText {
            visible: PluginController.running
            text: qsTr("执行中…")
            color: Theme.accentText
            fontSize: Theme.fontSizeXs
        }

        MButton {
            visible: PluginController.running
            //: 按钮，中止正在执行的插件动作
            text: qsTr("中止")
            compact: true
            variant: "danger"
            onClicked: PluginController.cancelRunningAction()
        }
    }

    // 检查器快捷插件动作按钮（按当前素材格式自动过滤）
    Flow {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        spacing: 6
        visible: panelRoot.actions.length > 0

        Repeater {
            model: panelRoot.actions
            delegate: MButton {
                id: actBtn
                required property var modelData
                text: String(actBtn.modelData.title)
                compact: true
                enabled: panelRoot.assetId.length > 0 && !PluginController.running && !panelRoot.readOnly
                onClicked: PluginController.runAction(
                    String(actBtn.modelData.pluginId),
                    String(actBtn.modelData.id),
                    [panelRoot.assetId],
                    ({}),
                    "inspector"
                )
            }
        }
    }

    // 声明式扩展元数据展示区（兼容官方 EXIF/AI 与所有第三方插件的 metaLabels）
    Rectangle {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        visible: panelRoot.metaItems.length > 0
        implicitHeight: metaCol.implicitHeight + 20
        radius: Theme.radiusSm
        color: Theme.bgSurfaceSubtle
        border.width: 0

        ColumnLayout {
            id: metaCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 10
            spacing: 8

            Repeater {
                model: panelRoot.metaItems
                delegate: ColumnLayout {
                    id: mRow
                    required property int index
                    required property var modelData
                    readonly property string mKey: String(mRow.modelData.metaKey || "")
                    readonly property string mVal: String(mRow.modelData.metaValue || "")
                    readonly property string mPid: String(mRow.modelData.pluginId || "")
                    readonly property string mPName: String(mRow.modelData.pluginName || mPid)
                    readonly property bool showPluginHeader: index === 0
                        || String(panelRoot.metaItems[index - 1].pluginId || "") !== mPid
                    readonly property bool longField: mKey === "ai.prompt" || mKey === "ai.negative_prompt" || mVal.length > 48
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 4

                    MText {
                        visible: mRow.showPluginHeader && mRow.mPName.length > 0
                        Layout.fillWidth: true
                        Layout.topMargin: mRow.index > 0 ? 4 : 0
                        text: mRow.mPName
                        color: Theme.textMuted
                        fontSize: Theme.fontSizeXs
                        fontWeight: Theme.weightEmphasis
                        elideRight: true
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 6

                        MText {
                            Layout.fillWidth: mRow.longField
                            Layout.minimumWidth: 0
                            Layout.preferredWidth: mRow.longField ? 0 : Theme.inspectorKeyWidth
                            text: String(mRow.modelData.label || mRow.mKey)
                            color: Theme.textSecondary
                            fontSize: Theme.fontSizeXs
                            elideRight: true
                        }

                        MIconButton {
                            visible: mRow.longField
                            iconName: "copy"
                            iconSize: 12
                            circular: true
                            tooltipText: qsTr("复制此字段")
                            buttonSize: 24
                            onClicked: OrganizeController.copyTextToClipboard(mRow.mVal, String(mRow.modelData.label || mRow.mKey))
                        }

                        TextEdit {
                            visible: !mRow.longField
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.preferredWidth: 0
                            readOnly: true
                            selectByMouse: true
                            text: mRow.mVal
                            color: Theme.textBody
                            selectionColor: Theme.textSelectionBg
                            selectedTextColor: Theme.textSelectionFg
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.fontSizeXs
                            font.weight: Theme.weightRegular
                            font.hintingPreference: Font.PreferNoHinting
                            clip: true
                        }
                    }

                    TextEdit {
                        visible: mRow.longField
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        Layout.preferredWidth: 0
                        readOnly: true
                        selectByMouse: true
                        wrapMode: TextEdit.WrapAtWordBoundaryOrAnywhere
                        text: mRow.mVal
                        color: Theme.textBody
                        selectionColor: Theme.textSelectionBg
                        selectedTextColor: Theme.textSelectionFg
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.fontSizeXs
                        font.weight: Theme.weightRegular
                        font.hintingPreference: Font.PreferNoHinting
                        clip: true
                    }
                }
            }
        }
    }

    MText {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        Layout.preferredWidth: 0
        visible: panelRoot.metaItems.length === 0 && panelRoot.assetId.length > 0
        text: panelRoot.actions.length > 0
            ? qsTr("点击上方按钮提取扩展信息")
            : qsTr("暂无扩展信息")
        color: Theme.textMuted
        fontSize: Theme.fontSizeXs
        wrap: true
    }
}
