pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

/// 导入插件前的清单与权限预检确认卡片（供 PluginManagerModal 嵌入）。
Rectangle {
    id: previewRoot

    property var previewData: ({})
    property bool busy: false

    signal confirmImport(string sourcePath, bool overwrite)
    signal cancelled()

    readonly property var manifest: previewData && previewData.manifest ? previewData.manifest : ({})
    readonly property string pluginId: String(manifest.id || "")
    readonly property string pluginName: String(manifest.name || pluginId)
    readonly property string version: String(manifest.version || "1.0.0")
    readonly property string existingVersion: previewData && previewData.existingVersion ? String(previewData.existingVersion) : ""
    readonly property bool alreadyInstalled: previewData && previewData.alreadyInstalled === true
    readonly property bool conflictsOfficial: previewData && previewData.conflictsOfficial === true
    readonly property string runtimeLabel: ({ python: "Python", node: "Node.js" })[previewData && previewData.runtime ? String(previewData.runtime) : ""] || "Native"
    readonly property var perms: manifest && manifest.permissions ? manifest.permissions : []
    readonly property var actions: manifest && manifest.contributes && manifest.contributes.actions ? manifest.contributes.actions : []
    readonly property string entryWarning: previewData && previewData.entryWarning ? String(previewData.entryWarning) : ""
    readonly property string sourcePath: previewData && previewData.sourcePath ? String(previewData.sourcePath) : ""

    function isHighRiskPerm(perm: string): bool {
        return perm === "library:write" || perm === "fs:write" || perm === "network" || perm === "clipboard"
    }

    function formatSize(bytes: real): string {
        if (bytes >= 1024 * 1024) return (bytes / (1024 * 1024)).toFixed(1) + " MB"
        if (bytes >= 1024) return (bytes / 1024).toFixed(1) + " KB"
        return String(Math.round(bytes)) + " B"
    }

    Layout.fillWidth: true
    implicitHeight: bodyCol.implicitHeight + 20
    radius: 12
    antialiasing: true
    color: Theme.isDark ? "#18FFFFFF" : "#80FFFFFF"
    border.width: 1
    border.color: previewRoot.conflictsOfficial ? Theme.statusError : Theme.accentRing

    ColumnLayout {
        id: bodyCol
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            MIcon { Layout.alignment: Qt.AlignVCenter; name: "package"; size: 16; color: previewRoot.conflictsOfficial ? Theme.statusError : Theme.accentText }
            MText {
                Layout.alignment: Qt.AlignVCenter
                text: previewRoot.alreadyInstalled ? qsTr("准备覆盖更新插件") : qsTr("准备导入插件")
                color: Theme.textPrimary; fontSize: Theme.fontSizeMd; fontWeight: Theme.weightEmphasis
            }
            MPill {
                label: (previewRoot.alreadyInstalled && previewRoot.existingVersion.length > 0)
                    ? ("v" + previewRoot.existingVersion + " → v" + previewRoot.version)
                    : ("v" + previewRoot.version)
                active: !previewRoot.conflictsOfficial
            }
            MPill { label: previewRoot.runtimeLabel }
            Item { Layout.fillWidth: true }
            MText {
                text: qsTr("%n 个文件", "", Number(previewRoot.previewData.fileCount || 0)) + " · "
                    + previewRoot.formatSize(Number(previewRoot.previewData.totalBytes || 0))
                color: Theme.textMuted; fontSize: Theme.fontSizeXs
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                MText { text: previewRoot.pluginName; color: Theme.textEmphasis; fontSize: Theme.fontSizeMd; fontWeight: Theme.weightEmphasis }
                MText { text: previewRoot.pluginId; color: Theme.textMuted; fontSize: Theme.fontSizeXs }
                MText {
                    visible: previewRoot.manifest.author !== undefined && String(previewRoot.manifest.author).length > 0
                    text: "· " + String(previewRoot.manifest.author || "")
                    color: Theme.textMuted; fontSize: Theme.fontSizeXs
                }
            }

            MText {
                Layout.fillWidth: true
                visible: previewRoot.manifest.description !== undefined && String(previewRoot.manifest.description).length > 0
                text: String(previewRoot.manifest.description || "")
                color: Theme.textSecondary; fontSize: Theme.fontSizeXs; wrap: true
            }
        }

        // 申请权限审查区
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            MText { text: qsTr("申请权限："); color: Theme.textMuted; fontSize: Theme.fontSizeXs }

            Flow {
                Layout.fillWidth: true
                spacing: 4

                Repeater {
                    model: previewRoot.perms
                    delegate: Rectangle {
                        id: permBadge
                        required property string modelData
                        readonly property bool risky: previewRoot.isHighRiskPerm(permBadge.modelData)

                        implicitWidth: pbTxt.implicitWidth + 12; implicitHeight: 20; radius: 10
                        color: permBadge.risky ? Theme.accentSoft : Theme.bgChip
                        border.width: 0

                        MText {
                            id: pbTxt; anchors.centerIn: parent; text: permBadge.modelData
                            color: permBadge.risky ? Theme.accentText : Theme.textSecondary; fontSize: Theme.fontSizeXs
                        }
                    }
                }

                MText { visible: previewRoot.perms.length === 0; text: qsTr("无特殊权限"); color: Theme.textMuted; fontSize: Theme.fontSizeXs }
            }
        }

        MText {
            Layout.fillWidth: true
            visible: previewRoot.actions.length > 0
            text: qsTr("提供动作：%1").arg(String(previewRoot.actions.map((a) => String(a.title || a.id)).join(" / ")))
            color: Theme.textSecondary; fontSize: Theme.fontSizeXs; elideRight: true
        }

        // 警告或冲突提示条
        Rectangle {
            Layout.fillWidth: true
            visible: previewRoot.conflictsOfficial || previewRoot.entryWarning.length > 0
            implicitHeight: warnTxt.implicitHeight + 12
            radius: Theme.radiusXs; color: Theme.bgElevated
            border.width: 1; border.color: previewRoot.conflictsOfficial ? Theme.statusError : Theme.statusBusy

            MText {
                id: warnTxt
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 8; rightMargin: 8 }
                text: previewRoot.conflictsOfficial
                    ? qsTr("冲突：插件 ID「%1」与官方内置插件重名，禁止覆盖导入。").arg(String(previewRoot.pluginId))
                    : qsTr("提示：%1").arg(String(previewRoot.entryWarning))
                color: previewRoot.conflictsOfficial ? Theme.statusError : Theme.statusBusy
                fontSize: Theme.fontSizeXs; wrap: true
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Item { Layout.fillWidth: true }
            MButton { text: qsTr("取消"); compact: true; variant: "ghost"; enabled: !previewRoot.busy; onClicked: previewRoot.cancelled() }
            MButton {
                text: previewRoot.busy ? qsTr("导入中...") : (previewRoot.alreadyInstalled ? qsTr("确认覆盖更新") : qsTr("确认导入插件"))
                compact: true; variant: "primary"
                enabled: !previewRoot.busy && !previewRoot.conflictsOfficial && previewRoot.sourcePath.length > 0
                onClicked: previewRoot.confirmImport(previewRoot.sourcePath, true)
            }
        }
    }
}
