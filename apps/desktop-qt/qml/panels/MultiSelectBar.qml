// MultiSelectBar.qml — Atelier 多选批处理悬浮胶囊（精炼动词 + 流畅弹性升起）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

Item {
    id: barRoot

    property Item backdropSource: null
    property bool scrollThrottled: false
    property bool backdropFrozen: false
    property var selectedAssetIds: []
    property bool inTrashView: LibraryController.activeSection === "trash"

    signal requestClearSelection()
    signal requestSelectAll()
    signal requestOpenTrashConfirm(var assetIds)
    signal requestCompare(var assetIds)
    signal requestBatchExport(var assetIds)

    property string activeSubbar: "" // "" | "folder" | "tag" | "plugin"
    readonly property bool folderPickerOpen: activeSubbar === "folder"
    readonly property bool tagInputOpen: activeSubbar === "tag"
    readonly property bool pluginPickerOpen: activeSubbar === "plugin"
    readonly property bool subbarOpen: activeSubbar.length > 0

    readonly property int count: selectedAssetIds ? selectedAssetIds.length : 0
    readonly property bool shouldShow: (barRoot.inTrashView && barRoot.count >= 1) || barRoot.count >= 2
    property bool _appeared: false
    readonly property bool visualOpen: barRoot.shouldShow && barRoot._appeared

    Component.onCompleted: Qt.callLater(() => { barRoot._appeared = true })

    function toggleSubbar(name: string): void {
        barRoot.activeSubbar = (barRoot.activeSubbar === name) ? "" : name
        if (barRoot.activeSubbar === "tag") batchTagInput.forceActiveFocus()
    }

    onShouldShowChanged: if (!barRoot.shouldShow) barRoot.activeSubbar = ""

    visible: barRoot.shouldShow || barRoot.opacity > 0.01
    enabled: barRoot.shouldShow
    opacity: barRoot.visualOpen ? 1.0 : 0.0
    scale: barRoot.visualOpen ? 1.0 : 0.96
    transform: Translate {
        y: barRoot.visualOpen ? 0 : 12
        Behavior on y { NumberAnimation { duration: barRoot.visualOpen ? Theme.animFast : Theme.animExit; easing.type: Easing.OutQuart } }
    }
    Behavior on opacity { NumberAnimation { duration: barRoot.visualOpen ? Theme.animFast : Theme.animExit; easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: barRoot.visualOpen ? Theme.animFast : Theme.animExit; easing.type: Easing.OutQuart } }

    implicitWidth: Math.max(capsule.implicitWidth, 400)
    implicitHeight: capsule.implicitHeight + (barRoot.subbarOpen ? 46 : 0)

    // 辅助弹出条：快速分组 / 批量标签 / 插件动作
    Item {
        id: subbarBox
        visible: barRoot.subbarOpen || subbarBox.opacity > 0.01
        enabled: barRoot.subbarOpen
        opacity: barRoot.subbarOpen ? 1.0 : 0.0
        transform: Translate {
            id: subbarTransform
            y: barRoot.subbarOpen ? 0 : 8
            Behavior on y { NumberAnimation { duration: barRoot.subbarOpen ? Theme.animFast : Theme.animExit; easing.type: Easing.OutQuart } }
        }
        Behavior on opacity { NumberAnimation { duration: barRoot.subbarOpen ? Theme.animFast : Theme.animExit; easing.type: Easing.OutCubic } }
        anchors { bottom: capsule.top; bottomMargin: 6; horizontalCenter: parent.horizontalCenter }
        width: Math.min(540, Math.max(320, popoverRow.implicitWidth + 24))
        height: 36

        GlassSurface {
            anchors.fill: parent
            backdropSource: barRoot.backdropSource
            captureEpoch: Math.round(subbarTransform.y * 10)
            throttleActive: barRoot.scrollThrottled
            freezeBackdrop: barRoot.backdropFrozen
            tintColor: Theme.glassPopover
            luminosityOpacity: Theme.glassPopoverLuminosity
            borderColor: Theme.borderHud
            cornerRadius: Math.round(height * 0.5)
            enableShadow: true
            shadowOffsetY: Theme.isDark ? 6.0 : 4.0
            shadowBlur: Theme.isDark ? 14.0 : 11.0
        }

        RowLayout {
            id: popoverRow
            anchors { fill: parent; leftMargin: 12; rightMargin: 8 }
            spacing: 6

            Item {
                visible: barRoot.tagInputOpen
                Layout.fillWidth: true; Layout.fillHeight: true

                TextInput {
                    id: batchTagInput
                    anchors.fill: parent; verticalAlignment: TextInput.AlignVCenter; selectByMouse: true
                    color: Theme.textPrimary; selectionColor: Theme.textSelectionBg; selectedTextColor: Theme.textSelectionFg
                    font.family: Theme.fontSans; font.pixelSize: Theme.fontSizeXs; font.hintingPreference: Font.PreferNoHinting; clip: true
                    Keys.onEscapePressed: (ev) => {
                        batchTagInput.focus = false
                        barRoot.activeSubbar = ""
                        AppShellController.requestCanvasFocus()
                        ev.accepted = true
                    }
                    onAccepted: {
                        const names = text.split(/[,，]/).map((s) => s.trim()).filter((s) => s.length > 0)
                        if (names.length > 0) OrganizeController.addTags(barRoot.selectedAssetIds, names)
                        text = ""; barRoot.activeSubbar = ""
                    }
                }

                MText {
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                    visible: batchTagInput.text.length === 0
                    text: qsTr("输入标签，回车添加…")
                    color: Theme.textMuted; fontSize: Theme.fontSizeXs; elideRight: true
                }
            }

            Flickable {
                id: subbarPickFlick
                visible: barRoot.folderPickerOpen || barRoot.pluginPickerOpen
                Layout.fillWidth: true; Layout.fillHeight: true
                contentWidth: pickRow.implicitWidth; clip: true
                flickableDirection: Flickable.HorizontalFlick

                WheelHandler {
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onWheel: (ev) => {
                        const delta = ev.angleDelta.x !== 0 ? ev.angleDelta.x : ev.angleDelta.y
                        const maxX = Math.max(0, subbarPickFlick.contentWidth - subbarPickFlick.width)
                        subbarPickFlick.contentX = Math.max(0, Math.min(maxX, subbarPickFlick.contentX - delta * 0.5))
                        ev.accepted = true
                    }
                }

                Row {
                    id: pickRow
                    anchors.verticalCenter: parent.verticalCenter; spacing: 4

                    Repeater {
                        model: barRoot.folderPickerOpen ? LibraryController.flatFolders : []
                        delegate: MButton {
                            id: fpBtn
                            required property var modelData
                            text: fpBtn.modelData.name; compact: true; pill: true
                            onClicked: { OrganizeController.assignFolders(barRoot.selectedAssetIds, [fpBtn.modelData.id], "add"); barRoot.activeSubbar = "" }
                        }
                    }

                    Repeater {
                        model: barRoot.pluginPickerOpen ? PluginController.multiSelectActions : []
                        delegate: MButton {
                            id: paBtn
                            required property var modelData
                            text: String(paBtn.modelData.title); compact: true; pill: true
                            enabled: !PluginController.running
                            onClicked: { PluginController.runAction(String(paBtn.modelData.pluginId), String(paBtn.modelData.id), barRoot.selectedAssetIds); barRoot.activeSubbar = "" }
                        }
                    }

                    MText {
                        visible: (barRoot.folderPickerOpen && LibraryController.flatFolders.length === 0)
                              || (barRoot.pluginPickerOpen && PluginController.multiSelectActions.length === 0)
                        text: barRoot.folderPickerOpen ? qsTr("暂无文件夹") : qsTr("暂无可用动作")
                        color: Theme.textMuted; fontSize: Theme.fontSizeXs
                    }
                }
            }

            MIconButton { iconName: "close"; iconSize: 11; /*: 多选操作条上方辅助弹出条的关闭按钮提示，指把弹出条收起来 */ tooltipText: qsTr("收起"); buttonSize: 24; circular: true; onClicked: barRoot.activeSubbar = "" }
        }
    }

    // 主胶囊操作条
    Item {
        id: capsule
        anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter }
        readonly property real maxAllowedWidth: barRoot.parent ? Math.max(360, barRoot.parent.width - 28) : (mainRow.implicitWidth + 24)
        implicitWidth: Math.min(mainRow.implicitWidth + 24, maxAllowedWidth); implicitHeight: Theme.dockHeight
        width: implicitWidth; height: implicitHeight

        GlassSurface {
            anchors.fill: parent
            backdropSource: barRoot.backdropSource
            throttleActive: barRoot.scrollThrottled
            freezeBackdrop: barRoot.backdropFrozen
            tintColor: Theme.glassHud
            borderColor: Theme.accentRing
            cornerRadius: Theme.radiusDock
            enableShadow: true
            shadowOffsetY: Theme.isDark ? 9.0 : 7.0
            shadowBlur: Theme.isDark ? 20.0 : 16.0
            blurMax: Theme.glassChromeBlurMax
            blurStrength: Theme.glassChromeBlurStrength
            blurMultiplier: Theme.glassChromeBlurMultiplier
            backdropCaptureScale: Theme.glassChromeCaptureScale
        }

        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: (w) => { w.accepted = true } }

        Flickable {
            id: capsuleFlick
            anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
            contentWidth: mainRow.implicitWidth
            contentHeight: height
            clip: true
            interactive: contentWidth > width + 2
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.HorizontalFlick

            WheelHandler {
                enabled: capsuleFlick.contentWidth > capsuleFlick.width + 2
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: (ev) => {
                    const delta = ev.angleDelta.x !== 0 ? ev.angleDelta.x : ev.angleDelta.y
                    const maxX = Math.max(0, capsuleFlick.contentWidth - capsuleFlick.width)
                    capsuleFlick.contentX = Math.max(0, Math.min(maxX, capsuleFlick.contentX - delta * 0.5))
                    ev.accepted = true
                }
            }

            RowLayout {
                id: mainRow
                height: parent.height
                spacing: 6

                //: 多选操作条最左侧的徽标，表示当前选中了多少项素材
                MPill { label: qsTr("%n 项", "", barRoot.count); active: true; interactive: false; tabularNums: true }

                RowLayout {
                    visible: !barRoot.inTrashView
                    spacing: 3

                    MStarRatingRow {
                        rating: 0
                        interactive: !LibraryController.readOnly
                        useGlyphText: false
                        iconSize: 14
                        buttonSize: 24
                        //: 星级按钮提示的前半句，后面紧跟星数和「 星」，拼出来是「设为 3 星」
                        tooltipPrefix: qsTr("设为 ")
                        //: 星级按钮提示的后半句，前面是「设为 」和星数，拼出来是「设为 3 星」
                        tooltipSuffix: qsTr(" 星")
                        onStarClicked: (stars) => OrganizeController.setRating(barRoot.selectedAssetIds, stars)
                    }

                Rectangle { Layout.leftMargin: 2; Layout.rightMargin: 2; implicitWidth: 1; implicitHeight: 16; color: Theme.borderSubtle }

                //: 多选操作条按钮：把选中的素材加入某个文件夹
                MButton { text: qsTr("分组"); compact: true; pill: true; variant: "ghost"; active: barRoot.folderPickerOpen; enabled: !LibraryController.readOnly; onClicked: barRoot.toggleSubbar("folder") }
                //: 多选操作条按钮：给选中的素材批量添加标签
                MButton { text: qsTr("标签"); compact: true; pill: true; variant: "ghost"; active: barRoot.tagInputOpen; enabled: !LibraryController.readOnly; onClicked: barRoot.toggleSubbar("tag") }
                //: 多选操作条按钮：重新解析选中素材里的 AI 生成元数据；「解析中…」是正在进行时的按钮文字
                MButton { text: AiMcpController.aiMetaRescanning ? qsTr("解析中…") : qsTr("解析"); compact: true; pill: true; variant: "ghost"; enabled: !LibraryController.readOnly && !AiMcpController.aiMetaRescanning; onClicked: AiMcpController.rescanAiMetadata(barRoot.selectedAssetIds) }
                MButton {
                    visible: PluginController.multiSelectActions.length > 0 || PluginController.running
                    //: 多选操作条按钮：展开可对选中素材执行的插件动作；「运行中…」表示插件动作正在执行
                    text: PluginController.running ? qsTr("运行中…") : qsTr("插件"); compact: true; pill: true; variant: "ghost"; active: barRoot.pluginPickerOpen
                    enabled: !PluginController.running && PluginController.multiSelectActions.length > 0
                    onClicked: barRoot.toggleSubbar("plugin")
                }
                MButton { visible: barRoot.count >= 2 && barRoot.count <= 4; /*: 多选操作条按钮：并排对比选中的 2~4 张素材 */ text: qsTr("对比"); compact: true; pill: true; variant: "ghost"; onClicked: barRoot.requestCompare(barRoot.selectedAssetIds) }
                MButton {
                    visible: barRoot.count >= 2; /*: 多选操作条按钮：把选中的多张素材合并成一个叠放组（stack） */ text: qsTr("叠放"); compact: true; pill: true; variant: "ghost"; enabled: !LibraryController.readOnly
                    onClicked: { AiMcpController.createStack(barRoot.selectedAssetIds); barRoot.requestClearSelection() }
                }
                MButton {
                    visible: barRoot.count >= 1; /*: 多选操作条按钮：用选中的素材创建一个参考包 */ text: qsTr("参考包"); compact: true; pill: true; variant: "ghost"; enabled: !LibraryController.readOnly
                    onClicked: { AiMcpController.createReferencePackFromAssets(barRoot.selectedAssetIds); barRoot.requestClearSelection() }
                }
                MButton { text: qsTr("导出"); compact: true; pill: true; variant: "ghost"; onClicked: barRoot.requestBatchExport(barRoot.selectedAssetIds) }
                MButton {
                    //: 多选操作条按钮：把选中的素材移入回收站（是动作，不是位置名）
                    text: qsTr("回收站")
                    compact: true; pill: true; variant: "danger"; enabled: !LibraryController.readOnly
                    onClicked: {
                        const ctxFid = LibraryController.activeSection === "folder" ? LibraryController.activeFolderId : ""
                        OrganizeController.requestRemoveAssets(barRoot.selectedAssetIds, "trash", ctxFid)
                        barRoot.requestClearSelection()
                    }
                }
            }

            RowLayout {
                visible: barRoot.inTrashView
                spacing: 6
                MButton {
                    //: 回收站视图里的按钮：把选中的素材从回收站还原
                    text: qsTr("恢复"); compact: true; pill: true; variant: "primary"; enabled: !LibraryController.readOnly
                    onClicked: { OrganizeController.removeAssets(barRoot.selectedAssetIds, "restore"); barRoot.requestClearSelection() }
                }
                MButton {
                    text: qsTr("永久删除…"); compact: true; pill: true; variant: "danger"; enabled: !LibraryController.readOnly
                    onClicked: barRoot.requestOpenTrashConfirm(barRoot.selectedAssetIds)
                }
            }

            Rectangle { Layout.leftMargin: 2; Layout.rightMargin: 2; implicitWidth: 1; implicitHeight: 16; color: Theme.borderSubtle }

            MButton { text: qsTr("全选"); compact: true; pill: true; variant: "ghost"; onClicked: barRoot.requestSelectAll() }
            MIconButton { iconName: "close"; iconSize: 12; tooltipText: qsTr("取消选择 (Esc)"); buttonSize: 24; circular: true; onClicked: barRoot.requestClearSelection() }
        }
        }
    }
}
