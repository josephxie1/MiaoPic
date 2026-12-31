pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

Item {
    id: barRoot

    visible: ImportController.barVisible || opacity > 0.01
    enabled: ImportController.barVisible
    opacity: ImportController.barVisible ? 1.0 : 0.0
    implicitWidth: 360
    implicitHeight: barCol.implicitHeight + 20

    transform: Translate {
        y: ImportController.barVisible ? 0 : 8
        Behavior on y { NumberAnimation { duration: ImportController.barVisible ? Theme.animFast : Theme.animExit; easing.type: Easing.OutQuart } }
    }
    Behavior on opacity { NumberAnimation { duration: ImportController.barVisible ? Theme.animFast : Theme.animExit; easing.type: Easing.OutCubic } }

    GlassSurface {
        anchors.fill: parent
        enableBackdropBlur: false
        tintColor: Theme.bgPopover
        borderColor: ImportController.importStatus === "failed"
            ? Theme.dangerRing
            : (ImportController.importStatus === "completed" ? Theme.statusOkRing : Theme.borderHud)
        cornerRadius: Theme.radiusCard
        enableShadow: true
        enableHighlight: true
        shadowOffsetY: Theme.isDark ? 8.0 : 6.0
        shadowBlur: Theme.isDark ? 18.0 : 14.0
    }

    ColumnLayout {
        id: barCol
        anchors.fill: parent
        anchors.margins: 10
        spacing: 6

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            MText {
                Layout.fillWidth: true
                text: {
                    if (ImportController.importing) {
                        return ImportController.totalCount > 0
                            ? qsTr("导入中 %1 / %2").arg(String(ImportController.doneCount)).arg(String(ImportController.totalCount))
                            : qsTr("正在准备导入…")
                    }
                    if (ImportController.importStatus === "cancelled") return qsTr("已取消（已导入项已保留）")
                    if (ImportController.importStatus === "failed") return qsTr("导入失败")
                    return qsTr("导入完成")
                }
                color: Theme.textEmphasis
                fontSize: Theme.fontSizeSm
                fontWeight: Theme.weightEmphasis
                tabularNums: true
                elideRight: true
            }

            MButton {
                visible: ImportController.importing
                text: qsTr("取消")
                compact: true
                pill: true
                variant: "danger"
                onClicked: ImportController.cancelImport()
            }

            MIconButton {
                visible: !ImportController.importing
                iconName: "close"
                iconSize: 12
                circular: true
                tooltipText: qsTr("关闭进度条")
                buttonSize: 24
                onClicked: ImportController.dismissBar()
            }
        }

        // 100ms 节流确定性进度轨
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 5
            radius: Math.round(implicitHeight * 0.5)
            color: Theme.bgTrack
            clip: true

            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: ImportController.totalCount > 0
                    ? parent.width * ImportController.progressRatio
                    : (ImportController.importing ? parent.width * 0.25 : parent.width)
                radius: Math.round(height * 0.5)
                color: {
                    if (ImportController.importStatus === "failed") return Theme.statusError
                    if (ImportController.importStatus === "cancelled") return Theme.statusBusy
                    if (ImportController.importStatus === "completed") return Theme.statusOk
                    return Theme.accent
                }

                Behavior on width {
                    NumberAnimation { duration: Theme.animInstant; easing.type: Easing.OutCubic }
                }
            }
        }

        MText {
            Layout.fillWidth: true
            text: ImportController.importing
                ? (ImportController.currentFile.length > 0 ? ImportController.currentFile : qsTr("处理中…"))
                : ImportController.lastSummary
            color: Theme.textSecondary
            fontSize: Theme.fontSizeXs
            elideRight: true
        }

        MText {
            visible: ImportController.duplicateCount > 0 || ImportController.failedCount > 0
            Layout.fillWidth: true
            text: qsTr("重复跳过：%1").arg(String(ImportController.duplicateCount)) + " · " + qsTr("跳过/失败：%1").arg(String(ImportController.failedCount))
            color: Theme.textMuted
            fontSize: Theme.fontSizeXs
            tabularNums: true
            elideRight: true
        }
    }
}
