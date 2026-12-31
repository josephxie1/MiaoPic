// PreferencesWorkflowTab.qml — 偏好设置：导入与外部编辑器标签页
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Dialogs
import QtQuick.Layouts
import MiaoPic

ColumnLayout {
    id: workflowTab
    spacing: 0

    property double _lastRefreshMs: 0
    function refreshIfVisible(): void {
        if (!visible) return
        if (!LibraryController.libraryOpen || LibraryController.libraryKind !== "indexed") return
        const now = Date.now()
        if (now - _lastRefreshMs < 1500) return
        _lastRefreshMs = now
        ImportController.refreshIgnoredPaths()
    }
    Component.onCompleted: refreshIfVisible()
    onVisibleChanged: refreshIfVisible()

    function openAddEditorPicker(): void {
        if (!addEditorPickerLoader.active) addEditorPickerLoader.active = true
        if (addEditorPickerLoader.item) addEditorPickerLoader.item.open()
    }

    Loader {
        id: addEditorPickerLoader
        active: false
        sourceComponent: Component {
            FileDialog {
                title: qsTr("选择外部编辑器")
                //: 文件对话框的类型筛选项；括号里的通配符（*.png、*.exe、*）由程序解析，必须原样保留
                nameFilters: [qsTr("应用程序 (*.exe)"), qsTr("所有文件 (*)")]
                onAccepted: {
                    const p = AssetContextController.normalizePathOrUrl(selectedFile.toString())
                    if (p.length > 0) {
                        AssetContextController.addExternalEditor("", p)
                        AppShellController.showToast(qsTr("已添加外部编辑器"), "ok")
                    }
                }
            }
        }
    }

    // 1. 默认导入模式
    MSettingsRow {
        title: qsTr("默认导入方式")
        description: ImportController.importMode === "indexed"
            ? qsTr("仅记录原文件路径，不复制文件")
            : qsTr("复制原图入库，支持多设备同步")
        MOptionChipsRow {
            model: [
                { id: "indexed", label: qsTr("本地索引") },
                { id: "managed", label: qsTr("托管复制") }
            ]
            currentValue: ImportController.importMode
            onSelected: (v) => { ImportController.importMode = String(v) }
        }
    }

    // 2. 重复文件策略
    MSettingsRow {
        title: qsTr("重复文件")
        MOptionChipsRow {
            model: [
                { id: "skip", label: qsTr("跳过重复") },
                { id: "keep", label: qsTr("保留副本") }
            ]
            currentValue: ImportController.duplicatePolicy
            onSelected: (v) => { ImportController.duplicatePolicy = String(v) }
        }
    }

    // 2.5 索引库 / NAS 拖拽归入文件夹默认策略
    MSettingsRow {
        title: qsTr("索引库拖入文件夹")
        description: AppShellController.indexedDropPolicy === "move"
            ? qsTr("拖拽素材到文件夹时，直接将硬盘原文件移动到目标目录")
            : (AppShellController.indexedDropPolicy === "reference"
                ? qsTr("保持原文件不动，在目标文件夹中仅创建引用")
                : qsTr("每次弹窗选择：移动原文件 / 仅引用 / 复制副本"))
        MOptionChipsRow {
            model: [
                { id: "ask", label: qsTr("每次询问") },
                { id: "move", label: qsTr("默认移动") },
                { id: "reference", label: qsTr("默认仅引用") }
            ]
            currentValue: AppShellController.indexedDropPolicy
            onSelected: (v) => { AppShellController.indexedDropPolicy = String(v) }
        }
    }

    // 2.6 本地索引库忽略名单（仅本地索引库展示）
    MSettingsRow {
        visible: LibraryController.libraryOpen && LibraryController.libraryKind === "indexed"
        title: qsTr("索引库忽略名单")
        description: ImportController.ignoredPaths.length > 0
            ? qsTr("已忽略 %n 个「仅移除索引」的文件，扫盘与目录监听将跳过它们", "", ImportController.ignoredPaths.length)
            : qsTr("执行「仅从图库移除索引」的文件会记录在此，避免被重扫重新收录")

        RowLayout {
            spacing: 6
            MButton {
                text: qsTr("刷新")
                variant: "ghost"
                compact: true
                pill: true
                onClicked: ImportController.refreshIgnoredPaths()
            }
            MButton {
                visible: ImportController.ignoredPaths.length > 0 && !LibraryController.readOnly
                //: 忽略名单的按钮：把所有文件移出忽略名单，重新允许收录
                text: qsTr("全部恢复")
                variant: "ghost"
                compact: true
                pill: true
                onClicked: ImportController.restoreIgnoredPaths([])
            }
        }

        footer: [
            Repeater {
                model: ImportController.ignoredPaths
                delegate: Rectangle {
                    id: ignRow
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    implicitHeight: 34
                    radius: Theme.radiusSm
                    color: ignHover.hovered ? Theme.bgHover : "transparent"

                    HoverHandler { id: ignHover }

                    RowLayout {
                        anchors { fill: parent; leftMargin: 10; rightMargin: 6 }
                        spacing: 8
                        MText {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: String(ignRow.modelData.relKey || "")
                            color: Theme.textSecondary
                            fontSize: Theme.fontSizeXs
                            fontFamily: Theme.fontMono
                            elideRight: true
                        }
                        MButton {
                            visible: !LibraryController.readOnly
                            //: 忽略名单里单个文件的按钮：把它移出忽略名单，重新允许收录
                            text: qsTr("恢复")
                            variant: "ghost"
                            compact: true
                            onClicked: ImportController.restoreIgnoredPaths([String(ignRow.modelData.relKey || "")])
                        }
                    }
                }
            }
        ]
    }

    // 3. 常用外部编辑器管理
    MSettingsRow {
        showDivider: false
        title: qsTr("外部编辑器")

        MButton {
            text: qsTr("添加…")
            variant: "ghost"
            compact: true
            pill: true
            onClicked: workflowTab.openAddEditorPicker()
        }

        footer: [
            Repeater {
                model: AssetContextController.externalEditors
                delegate: Rectangle {
                    id: edRowCard
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    implicitHeight: 40
                    radius: Theme.radiusSm
                    color: edRowHover.hovered ? Theme.bgHover : "transparent"
                    border.width: 0

                    Behavior on color { ColorAnimation { duration: Theme.animMicro } }
                    HoverHandler { id: edRowHover }

                    RowLayout {
                        anchors { fill: parent; leftMargin: 10; rightMargin: 6 }
                        spacing: 8

                        MText {
                            text: String(edRowCard.modelData.name)
                            color: Theme.textEmphasis
                            fontSize: Theme.fontSizeXs
                            fontWeight: Theme.weightEmphasis
                        }
                        MText {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: String(edRowCard.modelData.path)
                            color: Theme.textMuted
                            fontSize: Theme.fontSizeXs
                            elideRight: true
                        }
                        MIconButton {
                            iconName: "close"
                            iconSize: 12
                            tooltipText: qsTr("移除")
                            buttonSize: 24
                            circular: true
                            danger: true
                            onClicked: AssetContextController.removeExternalEditor(String(edRowCard.modelData.path))
                        }
                    }
                }
            },
            MText {
                visible: AssetContextController.externalEditors.length === 0
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: qsTr("暂未添加外部编辑器")
                color: Theme.textMuted
                fontSize: Theme.fontSizeXs
                wrap: true
            }
        ]
    }
}
