// LibraryInsightsModal.qml — MiaoPic v3 素材库健康度、存储分布与创作资产洞察仪表盘
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

MModal {
    id: insModal

    title: qsTr("素材库统计")
    dialogWidth: 680

    signal jumpToSection(string section)
    signal openDuplicateStudio()

    readonly property var d: StudioController.insights || ({})

    function openInsights(): void { insModal.open = true; StudioController.loadInsights() }
    Component.onCompleted: if (insModal.open) StudioController.loadInsights()

    component DistBarColumn: ColumnLayout {
        id: distCol
        property string heading: ""
        property var entries: []
        property int labelWidth: 42
        property color barColor: Theme.accent

        Layout.fillWidth: true
        Layout.alignment: Qt.AlignTop
        spacing: 6

        MText {
            text: distCol.heading
            color: Theme.textEmphasis
            fontSize: Theme.fontSizeXs
            fontWeight: Theme.weightEmphasis
        }

        Repeater {
            model: distCol.entries ? distCol.entries : []
            delegate: RowLayout {
                id: distRow
                required property var modelData
                readonly property real ratio: Math.max(0.03, Math.min(1.0,
                    Number(distRow.modelData.count || 0) / Math.max(1, Number(insModal.d.totalAssets || 1))))
                Layout.fillWidth: true
                spacing: 6

                MText {
                    Layout.preferredWidth: distCol.labelWidth
                    text: String(distRow.modelData.label)
                    color: Theme.textBody; fontSize: Theme.fontSizeXs
                }
                Rectangle {
                    Layout.fillWidth: true; implicitHeight: 8; radius: 4; color: Theme.bgChip
                    Rectangle {
                        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                        width: Math.max(4, parent.width * distRow.ratio); radius: 4
                        color: distCol.barColor
                        Behavior on width { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }
                    }
                }
                MText {
                    Layout.preferredWidth: 42; horizontalAlignment: Qt.AlignRight
                    text: String(distRow.modelData.count)
                    color: Theme.textSecondary; fontFamily: Theme.fontMono; fontSize: Theme.fontSizeXs
                }
            }
        }
    }

    // 1. 顶部 4 枚核心指标卡片
    GridLayout {
        Layout.fillWidth: true
        columns: 4; columnSpacing: 8; rowSpacing: 8

        Repeater {
            model: [
                //: 统计卡片的标题，卡片上显示素材总数和总容量
                { k: qsTr("素材"), v: String(insModal.d.totalAssets || 0), sub: String(insModal.d.totalBytesText || "0 B") },
                { k: "HDR / CMYK", v: String(insModal.d.hdrCount || 0) + " / " + String(insModal.d.cmykCount || 0), sub: "" },
                { k: qsTr("五星精选"), v: String(insModal.d.fiveStarCount || 0), sub: qsTr("已评分 %1").arg(String(insModal.d.ratedCount || 0)) },
                { k: qsTr("白板 / 批注"), v: String(insModal.d.totalBoards || 0) + " / " + String(insModal.d.totalAnnotations || 0), sub: "" }
            ]
            delegate: Rectangle {
                id: kpiCard
                required property var modelData
                Layout.fillWidth: true; implicitHeight: 72; radius: Theme.radiusCard
                color: Theme.bgSurfaceSubtle; border.width: 1; border.color: Theme.borderSubtle

                Column {
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 12 }
                    spacing: 3
                    MText { text: String(kpiCard.modelData.k); color: Theme.textMuted; fontSize: Theme.fontSizeXs }
                    MText { text: String(kpiCard.modelData.v); color: Theme.textPrimary; fontFamily: Theme.fontMono; tabularNums: true; fontSize: Theme.fontSizeXl; fontWeight: Theme.weightEmphasis }
                    MText { visible: String(kpiCard.modelData.sub).length > 0; text: String(kpiCard.modelData.sub); color: Theme.textSecondary; fontFamily: Theme.fontMono; tabularNums: true; fontSize: Theme.fontSizeXs }
                }
            }
        }
    }

    // 2. 素材库健康度一键整理入口
    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        MButton {
            Layout.fillWidth: true; compact: true
            text: qsTr("未分类 %n 项", "", Number(insModal.d.orphanCount || 0))
            onClicked: { insModal.jumpToSection("orphans"); insModal.closed() }
        }
        MButton {
            Layout.fillWidth: true; compact: true
            text: qsTr("未打标 %n 项", "", Number(insModal.d.untaggedCount || 0))
            onClicked: { insModal.jumpToSection("untagged"); insModal.closed() }
        }
        MButton {
            Layout.fillWidth: true; compact: true
            //: %n 是多余的重复图数量，%1 是清理后可回收的磁盘空间（如 1.2 GB）
            text: qsTr("重复图 %n 项 (%1)", "", Number(insModal.d.duplicateExtraCount || 0))
                .arg(String(insModal.d.duplicateReclaimableText || "0 B"))
            active: Number(insModal.d.duplicateExtraCount || 0) > 0
            onClicked: { insModal.openDuplicateStudio(); insModal.closed() }
        }
    }

    Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderSubtle }

    // 3. 左右双栏分布条形图：格式分布 + 分辨率分层
    RowLayout {
        Layout.fillWidth: true
        spacing: 12

        DistBarColumn { heading: qsTr("格式分布"); entries: insModal.d.formats; labelWidth: 42; barColor: Theme.accent }
        DistBarColumn { heading: qsTr("分辨率分层"); entries: insModal.d.resolutions; labelWidth: 56; barColor: Theme.statusOk }
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: 4
        MText {
            Layout.fillWidth: true
            text: qsTr("文件夹 %1").arg(String(insModal.d.totalFolders || 0))
                + " · " + qsTr("标签 %1").arg(String(insModal.d.totalTags || 0))
                + " · " + qsTr("智能文件夹 %1").arg(String(insModal.d.totalSmartFolders || 0))
                + " · " + qsTr("回收站 %1").arg(String(insModal.d.trashedCount || 0))
            color: Theme.textMuted; fontSize: Theme.fontSizeXs; tabularNums: true
        }
        MButton { text: qsTr("刷新"); compact: true; pill: true; variant: "ghost"; onClicked: StudioController.loadInsights() }
        MButton { text: qsTr("完成"); compact: true; pill: true; variant: "primary"; onClicked: insModal.closed() }
    }
}
