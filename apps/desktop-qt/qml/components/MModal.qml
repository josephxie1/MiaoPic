// MModal.qml — Atelier 居中模态弹窗（流畅微抬+缩放动效 + 清晰标题分隔层级）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

Item {
    id: modal

    property bool open: false
    property bool _appeared: false
    readonly property bool visualOpen: modal.open && modal._appeared
    property Item backdropSource: null
    property Item autoBackdropSource: null
    property bool enableBackdropBlur: true
    property int glassEpoch: 0
    property string title: ""
    property int dialogWidth: 448
    property int topPadding: 14
    property int bottomPadding: 18
    property int sidePadding: 20
    property int headerDividerGap: 10
    property int bodyTopGap: 12
    default property alias bodyContent: bodyContainer.data
    property alias headerActions: headerActionSlot.data

    signal closed()

    function resolveWorkspaceBackdrop(): Item {
        if (modal.backdropSource !== null) return modal.backdropSource
        const win = modalCard.Window.window
        const content = win ? win.contentItem : null
        if (!content) return null
        const topKids = content.children
        for (let i = 0; i < topKids.length; ++i) {
            const c = topKids[i]
            if (!c) continue
            if (c.objectName === "workspaceBackdropRoot") return c
            if (c.objectName === "shellBackdropRoot") {
                const subKids = c.children
                for (let j = 0; j < subKids.length; ++j) {
                    if (subKids[j] && subKids[j].objectName === "workspaceBackdropRoot") {
                        return subKids[j]
                    }
                }
            }
        }
        return null
    }

    function bumpGlassCapture(): void {
        if (!modal.open) return
        if (modal.backdropSource === null && modal.autoBackdropSource === null) {
            modal.autoBackdropSource = modal.resolveWorkspaceBackdrop()
        }
        modal.glassEpoch += 1
    }

    Component.onCompleted: {
        Qt.callLater(() => { modal._appeared = true })
        modal.bumpGlassCapture()
        if (modal.open) openSettleTimer.restart()
    }
    onOpenChanged: {
        modal.bumpGlassCapture()
        if (modal.open) openSettleTimer.restart()
        else openSettleTimer.stop()
    }
    onWidthChanged: modal.bumpGlassCapture()
    onHeightChanged: modal.bumpGlassCapture()

    Timer {
        id: openSettleTimer
        interval: Theme.animModal + 30
        repeat: false
        onTriggered: if (modal.open) modal.bumpGlassCapture()
    }

    Connections {
        target: AppShellController
        function onThemeChanged(): void { modal.bumpGlassCapture() }
        function onAccentPresetChanged(): void { modal.bumpGlassCapture() }
    }

    anchors.fill: parent
    visible: modal.open || scrimRect.opacity > 0.01
    enabled: modal.open
    z: 80

    Accessible.role: Accessible.Dialog
    Accessible.name: modal.title

    Keys.onEscapePressed: (ev) => {
        if (modal.open) {
            modal.closed()
            ev.accepted = true
        }
    }

    Rectangle {
        id: scrimRect
        anchors.fill: parent
        color: Theme.overlayScrim
        opacity: modal.visualOpen ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: modal.visualOpen ? Theme.animFast : Theme.animExit; easing.type: Easing.OutCubic } }

        MouseArea {
            anchors.fill: parent
            enabled: modal.open
            hoverEnabled: true
            onClicked: modal.closed()
            onWheel: (wheel) => { wheel.accepted = true }
        }
    }

    Item {
        id: modalCard
        anchors.centerIn: parent
        width: Math.min(modal.dialogWidth, parent.width - 36)
        height: Math.min(dialogCol.implicitHeight + modal.topPadding + modal.bottomPadding, parent.height - 48)
        opacity: modal.visualOpen ? 1.0 : 0.0
        scale: modal.visualOpen ? 1.0 : 0.965
        transform: Translate {
            y: modal.visualOpen ? 0 : 10
            Behavior on y { NumberAnimation { duration: modal.visualOpen ? Theme.animModal : Theme.animExit; easing.type: Easing.OutQuart } }
        }
        Behavior on opacity { NumberAnimation { duration: modal.visualOpen ? Theme.animFast : Theme.animExit; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: modal.visualOpen ? Theme.animModal : Theme.animExit; easing.type: Easing.OutQuart } }

        GlassSurface {
            id: modalGlass
            anchors.fill: parent
            readonly property Item resolvedBackdrop: modal.backdropSource !== null ? modal.backdropSource : modal.autoBackdropSource
            backdropSource: resolvedBackdrop
            enableBackdropBlur: modal.enableBackdropBlur && resolvedBackdrop !== null
            liveBackdrop: false
            captureEpoch: modal.glassEpoch
            tintColor: (modal.enableBackdropBlur && resolvedBackdrop !== null) ? Theme.glassModal : Theme.bgPopover
            luminosityOpacity: Theme.glassModalLuminosity
            borderColor: Theme.borderHud
            cornerRadius: Theme.radiusInspector
            enableShadow: true
            enableHighlight: true
            shadowOffsetY: Theme.isDark ? 12.0 : 9.0
            shadowBlur: Theme.isDark ? 24.0 : 20.0
        }

        MouseArea {
            anchors.fill: parent
            enabled: modal.open
            hoverEnabled: true
            onWheel: (wheel) => { wheel.accepted = true }
        }

        ColumnLayout {
            id: dialogCol
            anchors {
                fill: parent
                topMargin: modal.topPadding
                bottomMargin: modal.bottomPadding
                leftMargin: modal.sidePadding
                rightMargin: modal.sidePadding
            }
            spacing: 0

            RowLayout {
                id: headerRow
                objectName: "modalHeaderRow"
                Layout.fillWidth: true
                Layout.fillHeight: false
                Layout.preferredHeight: 26
                Layout.maximumHeight: 26
                spacing: 8

                MText {
                    objectName: "modalTitleText"
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    text: modal.title
                    color: Theme.textPrimary
                    fontSize: Theme.fontSizeLg
                    fontWeight: Theme.weightEmphasis
                    elideRight: true
                }

                RowLayout {
                    id: headerActionSlot
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 4
                    visible: children.length > 0
                }

                MIconButton {
                    Layout.alignment: Qt.AlignVCenter
                    iconName: "close"
                    circular: true
                    tooltipText: qsTr("关闭 (Esc)")
                    buttonSize: 26
                    iconSize: 13
                    onClicked: modal.closed()
                }
            }

            Rectangle {
                objectName: "modalHeaderDivider"
                Layout.fillWidth: true
                Layout.topMargin: modal.headerDividerGap
                Layout.bottomMargin: modal.bodyTopGap
                implicitHeight: 1
                color: Theme.borderDivider
            }

            ColumnLayout {
                id: bodyContainer
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 12
            }
        }
    }
}
