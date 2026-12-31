pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

ColumnLayout {
    id: editorRoot

    property string assetId: ""
    property var tags: []
    property bool readOnly: false

    function commitInput(): void {
        const raw = tagInput.text.trim()
        if (raw.length === 0 || editorRoot.assetId.length === 0) return
        const parts = raw.split(/[,，]/).map((s) => s.trim()).filter((s) => s.length > 0)
        if (parts.length > 0) OrganizeController.addTags([editorRoot.assetId], parts)
        tagInput.text = ""
    }

    function suggestions(): var {
        const q = tagInput.text.trim().toLowerCase()
        if (q.length === 0) return []
        const all = LibraryController.tags
        const existing = {}
        for (let i = 0; i < editorRoot.tags.length; ++i) existing[String(editorRoot.tags[i].name).toLowerCase()] = true
        const out = []
        for (let j = 0; j < all.length && out.length < 5; ++j) {
            const name = String(all[j].name)
            const lower = name.toLowerCase()
            if (!existing[lower] && lower.indexOf(q) >= 0) out.push(name)
        }
        return out
    }

    Layout.fillWidth: true
    Layout.minimumWidth: 0
    spacing: 6

    MText {
        Layout.fillWidth: true; Layout.minimumWidth: 0
        text: qsTr("标签")
        color: Theme.textSecondary; fontSize: Theme.fontSizeXs; fontWeight: Theme.weightEmphasis; elideRight: true
    }

    Flow {
        Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 5
        visible: editorRoot.tags && editorRoot.tags.length > 0

        Repeater {
            model: editorRoot.tags
            delegate: Rectangle {
                id: tagChip
                required property var modelData
                width: Math.min(tagChipRow.implicitWidth + 16, Math.max(48, editorRoot.width))
                height: 24; radius: 12; clip: true
                color: tagHover.hovered ? Theme.bgHover : Theme.bgChip
                Behavior on color { ColorAnimation { duration: Theme.animMicro } }

                HoverHandler { id: tagHover }

                RowLayout {
                    id: tagChipRow
                    anchors { verticalCenter: parent.verticalCenter; left: parent.left; right: parent.right; leftMargin: 8; rightMargin: 8 }
                    spacing: 4

                    MText {
                        Layout.fillWidth: true; Layout.minimumWidth: 0
                        text: tagChip.modelData.name; color: Theme.textBody; fontSize: Theme.fontSizeXs; elideRight: true
                    }
                    MText {
                        visible: !editorRoot.readOnly
                        text: "×"; color: rmArea.containsMouse ? Theme.statusError : Theme.textMuted; fontSize: Theme.fontSizeXs
                        MouseArea {
                            id: rmArea
                            anchors.fill: parent; anchors.margins: -3; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: OrganizeController.removeTags([editorRoot.assetId], [tagChip.modelData.name])
                        }
                    }
                }
            }
        }
    }

    MTextField {
        id: tagInput
        visible: !editorRoot.readOnly && editorRoot.assetId.length > 0
        fieldHeight: 28
        radius: Theme.radiusSm
        fontSize: Theme.fontSizeXs
        bgColor: Theme.bgInput
        focusBgColor: Theme.bgInputFocus
        textColor: Theme.textBody
        placeholder: qsTr("添加标签…")
        onAccepted: editorRoot.commitInput()
    }

    Flow {
        Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 4
        visible: !editorRoot.readOnly && editorRoot.suggestions().length > 0

        Repeater {
            model: editorRoot.suggestions()
            delegate: MButton {
                id: sugBtn
                required property string modelData
                text: "+ " + sugBtn.modelData; compact: true; pill: true; variant: "ghost"
                onClicked: { OrganizeController.addTags([editorRoot.assetId], [sugBtn.modelData]); tagInput.text = "" }
            }
        }
    }
}
