// TagFilterPanel.qml — Atelier 可折叠标签筛选区（柔和圆润药丸流）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

ColumnLayout {
    id: tagPanel

    property bool collapsed: false
    signal toggleCollapsed()
    signal requestRenameTag(string tagId, string currentName)

    property bool showZeroCount: false
    property int renderLimit: 120
    property string ctxTagId: ""
    property string ctxTagName: ""

    onShowZeroCountChanged: tagPanel.renderLimit = 120

    readonly property var activeTagMap: {
        const m = ({})
        const ids = LibraryController.activeTagIds
        for (let i = 0; i < ids.length; ++i) {
            m[String(ids[i])] = true
        }
        return m
    }

    readonly property var matchingTags: {
        const all = LibraryController.tags
        const out = []
        for (let i = 0; i < all.length; ++i) {
            const t = all[i]
            if (tagPanel.showZeroCount || (t.assetCount && t.assetCount > 0)) out.push(t)
        }
        return out
    }

    readonly property int remainingTagCount: Math.max(0, tagPanel.matchingTags.length - tagPanel.renderLimit)

    function isTagActive(tagId: string): bool {
        return Boolean(tagPanel.activeTagMap[tagId])
    }

    Layout.fillWidth: true
    spacing: 5

    RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: 6
        Layout.rightMargin: 4
        Layout.preferredHeight: 24
        spacing: 4

        Item {
            Layout.fillWidth: true; Layout.fillHeight: true
            RowLayout {
                anchors.fill: parent; spacing: 5
                MIcon {
                    Layout.alignment: Qt.AlignVCenter
                    name: "chevron-down"; size: 11; color: Theme.textMuted
                    rotation: tagPanel.collapsed ? -90 : 0
                    Behavior on rotation { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                }
                MText {
                    Layout.fillWidth: true; Layout.minimumWidth: 0; Layout.alignment: Qt.AlignVCenter
                    //: 侧栏里可折叠的标签筛选区的标题
                    text: qsTr("标签")
                    color: tagHdrMouse.containsMouse ? Theme.textSecondary : Theme.textMuted
                    fontSize: Theme.fontSizeXs; fontWeight: Theme.weightEmphasis; elideRight: true
                }
                MText {
                    visible: LibraryController.tags.length > 0
                    Layout.alignment: Qt.AlignVCenter
                    text: String(LibraryController.tags.length)
                    color: Theme.textMuted; fontSize: Theme.fontSizeXs; fontFamily: Theme.fontMono; tabularNums: true
                }
            }
            MouseArea {
                id: tagHdrMouse
                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: tagPanel.toggleCollapsed()
            }
        }

        MButton {
            visible: !tagPanel.collapsed && LibraryController.tags.length > 0
            text: LibraryController.tagMatchMode === "and"
                //: 标签筛选的匹配方式切换按钮：选了多个标签时，素材必须同时带有全部标签（AND）
                ? qsTr("且")
                //: 标签筛选的匹配方式切换按钮：选了多个标签时，素材带有其中任意一个即可（OR）
                : qsTr("或")
            compact: true; pill: true; variant: "ghost"
            active: LibraryController.activeTagIds.length > 1
            onClicked: LibraryController.setTagMatchMode(LibraryController.tagMatchMode === "and" ? "or" : "and")
        }

        MIconButton {
            visible: LibraryController.activeTagIds.length > 0
            iconName: "close"; iconSize: 11; /*: 标签筛选区的按钮提示：取消当前选中的全部标签筛选条件（不是删除标签） */ tooltipText: qsTr("清空标签"); buttonSize: 22; circular: true
            onClicked: LibraryController.clearTagFilters()
        }

        MIconButton {
            visible: !tagPanel.collapsed
            iconName: tagPanel.showZeroCount ? "circle-dot" : "circle"
            iconSize: 12
            //: 标签筛选区的按钮提示。「空标签」指还没有任何素材使用的标签
            tooltipText: tagPanel.showZeroCount ? qsTr("隐藏空标签") : qsTr("显示空标签")
            active: tagPanel.showZeroCount
            buttonSize: 22; circular: true
            onClicked: tagPanel.showZeroCount = !tagPanel.showZeroCount
        }
    }

    Flow {
        visible: !tagPanel.collapsed && tagPanel.matchingTags.length > 0
        Layout.fillWidth: true
        Layout.leftMargin: 4
        Layout.rightMargin: 4
        spacing: 5

        Repeater {
            model: tagPanel.collapsed ? [] : tagPanel.matchingTags.slice(0, tagPanel.renderLimit)
            delegate: Rectangle {
                id: chip
                required property var modelData
                readonly property bool selected: tagPanel.isTagActive(chip.modelData.id)

                width: Math.min(chipRow.implicitWidth + 16, tagPanel.width - 12)
                height: 24
                radius: Math.round(height * 0.5)
                antialiasing: true
                color: chip.selected ? Theme.accentSoft : (chipMouse.pressed ? Theme.bgPressed : (chipHover.hovered ? Theme.bgHover : Theme.bgChip))
                Behavior on color { ColorAnimation { duration: Theme.animMicro } }

                HoverHandler { id: chipHover }

                RowLayout {
                    id: chipRow
                    anchors.centerIn: parent
                    spacing: 5

                    MText {
                        Layout.maximumWidth: Math.max(40, tagPanel.width - 56)
                        text: chip.modelData.name
                        color: chip.selected ? Theme.accentText : (chipHover.hovered ? Theme.textPrimary : Theme.textBody)
                        fontSize: Theme.fontSizeXs
                        fontWeight: chip.selected ? Theme.weightEmphasis : Theme.weightRegular
                        elideRight: true
                    }

                    MText {
                        text: String(chip.modelData.assetCount)
                        color: chip.selected ? Theme.accentText : Theme.textMuted
                        fontSize: Theme.fontSize2xs
                        fontFamily: Theme.fontMono
                        tabularNums: true
                    }
                }

                MouseArea {
                    id: chipMouse
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: (m) => {
                        if (m.button === Qt.RightButton) {
                            if (LibraryController.readOnly) return
                            tagPanel.ctxTagId = String(chip.modelData.id)
                            tagPanel.ctxTagName = String(chip.modelData.name)
                            tagCtxMenu.popup(chip, m.x, m.y)
                        } else {
                            AppShellController.activePage = "gallery"
                            LibraryController.toggleTagFilter(chip.modelData.id)
                        }
                    }
                }

                MTooltip {
                    visible: chipHover.hovered && !LibraryController.readOnly
                    text: qsTr("%1（右键可重命名或删除）").arg(String(chip.modelData.name))
                }
            }
        }

        Rectangle {
            visible: !tagPanel.collapsed && tagPanel.remainingTagCount > 0
            width: moreLbl.implicitWidth + 16
            height: 24
            radius: 12
            color: moreMouse.containsMouse ? Theme.bgHover : Theme.bgChip
            border.width: 1
            border.color: Theme.borderSubtle

            MText {
                id: moreLbl
                anchors.centerIn: parent
                //: 标签太多没全部列出时的「展开更多」按钮，%1 是还没显示出来的标签数
                text: qsTr("+%1 更多").arg(String(tagPanel.remainingTagCount))
                color: Theme.textSecondary
                fontSize: Theme.fontSize2xs
                fontFamily: Theme.fontMono
                tabularNums: true
            }

            MouseArea {
                id: moreMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: tagPanel.renderLimit += 200
            }
        }
    }

    MContextMenu {
        id: tagCtxMenu
        autoFitWidth: true

        MContextMenuItem {
            leadingIconName: "edit"
            text: qsTr("重命名标签…")
            onTriggered: if (tagPanel.ctxTagId.length > 0) tagPanel.requestRenameTag(tagPanel.ctxTagId, tagPanel.ctxTagName)
        }
        MContextSeparator {}
        MContextMenuItem {
            leadingIconName: "trash"
            danger: true
            text: qsTr("删除标签「%1」").arg(String(tagPanel.ctxTagName))
            onTriggered: if (tagPanel.ctxTagId.length > 0) OrganizeController.deleteTag(tagPanel.ctxTagId)
        }
    }
}
