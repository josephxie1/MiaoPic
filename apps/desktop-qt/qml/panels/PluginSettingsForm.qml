// PluginSettingsForm.qml — 插件声明式设置表单（boolean / select / string / secret / number）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

Rectangle {
    id: formRoot

    property string pluginId: ""
    property var settingsSchema: []
    property var draftSettings: ({})
    property bool readOnly: LibraryController.readOnly

    signal draftValueChanged(string key, var value)
    signal saveRequested()

    implicitHeight: setCol.implicitHeight + 14
    radius: 0
    antialiasing: false
    color: "transparent"
    border.width: 0

    Rectangle {
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 1
        color: Theme.borderDivider
    }

    ColumnLayout {
        id: setCol
        anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: 14; leftMargin: 2; rightMargin: 2 }
        spacing: 12

        Repeater {
            model: formRoot.settingsSchema
            delegate: RowLayout {
                id: sRow
                required property var modelData
                readonly property string sKey: String(sRow.modelData.key || "")
                readonly property string sType: String(sRow.modelData.type || "string")
                readonly property var sVal: formRoot.draftSettings[sRow.sKey]

                Layout.fillWidth: true
                spacing: 8

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 3
                    MText {
                        text: String(sRow.modelData.title || sRow.sKey)
                        color: Theme.textBody
                        fontSize: Theme.fontSizeXs
                        fontWeight: Theme.weightEmphasis
                    }
                    MText {
                        visible: String(sRow.modelData.description || "").length > 0
                        Layout.fillWidth: true
                        text: String(sRow.modelData.description || "")
                        color: Theme.textMuted
                        fontSize: Theme.fontSizeXs
                        elideRight: true
                    }
                }

                MToggleSwitch {
                    visible: sRow.sType === "boolean"
                    compact: true
                    checked: Boolean(sRow.sVal)
                    onToggled: (next) => formRoot.draftValueChanged(sRow.sKey, next)
                }

                MOptionChipsRow {
                    visible: sRow.sType === "select"
                    spacing: 4
                    model: sRow.modelData.options ? sRow.modelData.options : []
                    currentValue: String(sRow.sVal || "")
                    onSelected: (v) => formRoot.draftValueChanged(sRow.sKey, String(v))
                }

                MTextField {
                    id: settingField
                    visible: sRow.sType === "string" || sRow.sType === "secret" || sRow.sType === "number"
                    Layout.fillWidth: false
                    Layout.preferredWidth: sRow.sType === "number" ? 96 : 190
                    fieldHeight: 26
                    radius: Theme.radiusXs
                    bgColor: Theme.bgInput
                    focusBgColor: Theme.bgInputFocus
                    focusBorderColor: Theme.accentRing
                    textColor: Theme.textBody
                    monospace: true
                    fontSize: Theme.fontSizeXs
                    secret: sRow.sType === "secret"
                    Binding {
                        target: settingField
                        property: "text"
                        value: sRow.sVal !== undefined && sRow.sVal !== null ? String(sRow.sVal) : ""
                        when: !settingField.inputFocused
                        restoreMode: Binding.RestoreNone
                    }
                    onEdited: (txt) => {
                        if (sRow.sType === "number") {
                            if (txt.trim().length > 0) {
                                const n = Number(txt)
                                if (!isNaN(n)) formRoot.draftValueChanged(sRow.sKey, n)
                            }
                        } else {
                            formRoot.draftValueChanged(sRow.sKey, txt)
                        }
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            MText {
                Layout.fillWidth: true
                text: formRoot.readOnly ? qsTr("只读模式不可保存") : qsTr("设置仅保存到当前素材库")
                color: Theme.textMuted
                fontSize: Theme.fontSizeXs
            }
            MButton {
                text: qsTr("保存设置")
                compact: true
                variant: "primary"
                enabled: !formRoot.readOnly
                onClicked: formRoot.saveRequested()
            }
        }
    }
}
