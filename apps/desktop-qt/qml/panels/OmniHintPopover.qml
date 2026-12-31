// OmniHintPopover.qml — Atelier 极简搜索联想浮层（无冗余说明，以视觉色板与语法胶囊直达）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

Item {
    id: popoverRoot

    property bool open: true
    property bool _appeared: false
    readonly property bool visualOpen: popoverRoot.open && popoverRoot._appeared
    property Item backdropSource: null
    property bool scrollThrottled: false
    property bool backdropFrozen: false

    property bool omniBarFocusContainer: true
    property string pendingText: ""
    property string fullQuery: ""

    signal hintChosen(string insertText)
    signal saveSmartFolderRequested(string queryText)
    signal requestImageFileSearch()
    signal requestClipboardImageSearch()

    readonly property var hints: SearchController.suggestHints(popoverRoot.pendingText)

    Component.onCompleted: Qt.callLater(() => { popoverRoot._appeared = true })

    implicitHeight: popCol.implicitHeight + 20
    height: implicitHeight
    opacity: popoverRoot.visualOpen ? 1.0 : 0.0
    scale: popoverRoot.visualOpen ? 1.0 : 0.98
    transform: Translate {
        id: slideTransform
        y: popoverRoot.visualOpen ? 0 : -6
        Behavior on y { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutQuart } }
    }
    Behavior on opacity { NumberAnimation { duration: Theme.animMicro; easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutQuart } }

    GlassSurface {
        anchors.fill: parent
        backdropSource: popoverRoot.backdropSource
        captureEpoch: Math.round(slideTransform.y * 10)
        throttleActive: popoverRoot.scrollThrottled
        freezeBackdrop: popoverRoot.backdropFrozen
        tintColor: Theme.glassPopover
        luminosityOpacity: Theme.glassPopoverLuminosity
        borderColor: Theme.borderHud
        cornerRadius: Theme.radiusHud
        enableShadow: true
        shadowOffsetY: Theme.isDark ? 9.0 : 6.0
        shadowBlur: Theme.isDark ? 20.0 : 16.0
    }

    ColumnLayout {
        id: popCol
        anchors { fill: parent; margins: 10 }
        spacing: 8

        // 快速色相条（无多余标题，直接呈现雕塑感色块）
        RowLayout {
            Layout.fillWidth: true
            spacing: 5

            Repeater {
                model: SearchController.colorPresets
                delegate: Rectangle {
                    id: swDot
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: 16
                    radius: 8
                    color: String(swDot.modelData.hex)
                    scale: swArea.containsMouse ? 1.08 : 1.0
                    border.width: swArea.containsMouse ? 1.5 : 1
                    border.color: swArea.containsMouse ? Theme.textPrimary : Theme.borderSubtle
                    Behavior on scale { NumberAnimation { duration: Theme.animInstant; easing.type: Easing.OutCubic } }

                    MouseArea {
                        id: swArea
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: popoverRoot.hintChosen("C=" + String(swDot.modelData.name))
                    }
                    MTooltip { visible: swArea.containsMouse; text: String(swDot.modelData.name) }
                }
            }
        }

        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderDivider }

        // 上下文指令联想列表
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            Repeater {
                model: popoverRoot.hints
                delegate: Rectangle {
                    id: hRow
                    required property var modelData
                    readonly property string hex: hRow.modelData.colorHex ? String(hRow.modelData.colorHex) : ""

                    Layout.fillWidth: true
                    implicitHeight: 28
                    radius: Theme.radiusSm
                    color: hMouse.containsMouse ? Theme.bgHover : "transparent"
                    Behavior on color { ColorAnimation { duration: Theme.animMicro } }

                    RowLayout {
                        anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                        spacing: 8

                        Rectangle {
                            visible: hRow.hex.length > 0
                            implicitWidth: 9; implicitHeight: 9; radius: 5
                            color: hRow.hex.length > 0 ? hRow.hex : "transparent"
                            border.width: 1; border.color: Theme.borderSubtle
                        }

                        MPill {
                            label: String(hRow.modelData.insertText)
                            prefix: String(hRow.modelData.badge || "")
                            active: false
                        }

                        MText {
                            Layout.fillWidth: true
                            text: String(hRow.modelData.desc || "")
                            color: Theme.textSecondary
                            fontSize: Theme.fontSizeXs
                            elideRight: true
                        }
                    }

                    MouseArea {
                        id: hMouse
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: popoverRoot.hintChosen(String(hRow.modelData.insertText))
                    }
                }
            }
        }

        // 插件扩展检索字段
        Flow {
            visible: PluginController.searchFields.length > 0
            Layout.fillWidth: true
            spacing: 5

            Repeater {
                model: PluginController.searchFields
                delegate: Rectangle {
                    id: extSfChip
                    required property var modelData
                    readonly property string fk: String(extSfChip.modelData.fieldKey || "")
                    readonly property string defaultOp: (extSfChip.modelData.valueType === "number") ? "+" : "="

                    implicitWidth: extSfLbl.implicitWidth + 14
                    implicitHeight: 22
                    radius: 11
                    color: extSfMouse.containsMouse ? Theme.accentSoft : Theme.bgChip
                    Behavior on color { ColorAnimation { duration: Theme.animMicro } }

                    MText {
                        id: extSfLbl
                        anchors.centerIn: parent
                        text: extSfChip.fk + extSfChip.defaultOp + " · " + String(extSfChip.modelData.label || "")
                        color: extSfMouse.containsMouse ? Theme.accentText : Theme.syntaxText
                        fontSize: Theme.fontSizeXs
                    }

                    MouseArea {
                        id: extSfMouse
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: popoverRoot.hintChosen(extSfChip.fk + extSfChip.defaultOp)
                    }
                }
            }
        }

        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderDivider }

        // 底部快捷动作条（直接用胶囊按钮替代长串说明文案）
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            MButton {
                visible: LibraryController.libraryOpen
                text: qsTr("以图搜图")
                compact: true; pill: true; variant: "ghost"
                onClicked: popoverRoot.requestImageFileSearch()
            }

            MButton {
                visible: LibraryController.libraryOpen
                text: qsTr("剪贴板搜图")
                compact: true; pill: true; variant: "ghost"
                onClicked: popoverRoot.requestClipboardImageSearch()
            }

            Item { Layout.fillWidth: true }

            MButton {
                visible: popoverRoot.fullQuery.trim().length > 0
                    && !/(?:^|\s)[?？]/.test(popoverRoot.fullQuery)
                    && LibraryController.libraryOpen && !LibraryController.readOnly
                text: qsTr("存为智能文件夹")
                compact: true; pill: true; variant: "primary"
                onClicked: popoverRoot.saveSmartFolderRequested(popoverRoot.fullQuery)
            }
        }
    }
}
