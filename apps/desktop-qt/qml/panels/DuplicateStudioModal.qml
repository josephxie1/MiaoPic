// DuplicateStudioModal.qml — MiaoPic v3 全库精确重复（BLAKE3）与视觉相似（pHash）清理工作室
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import MiaoPic

MModal {
    id: dupModal

    title: qsTr("重复与相似图清理")
    dialogWidth: 780

    property string scanMode: "exact" // "exact" | "similar"
    property int hammingDist: 8

    function rescan(): void { StudioController.scanDuplicates(dupModal.scanMode, dupModal.hammingDist) }
    function removeMode(): string { return "trash" }
    function openStudio(): void { dupModal.open = true; rescan() }

    Component.onCompleted: if (dupModal.open) rescan()
    Component.onDestruction: StudioController.clearDuplicates()
    onOpenChanged: if (!open) StudioController.clearDuplicates()

    // 顶栏：模式切换 + 相似度阈值 + 一键智能清理
    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        MOptionChipsRow {
            spacing: 8
            model: [
                { id: "exact", label: qsTr("完全重复") },
                { id: "similar", label: qsTr("视觉相似") }
            ]
            currentValue: dupModal.scanMode
            onSelected: (v) => { dupModal.scanMode = String(v); dupModal.rescan() }
        }

        MOptionChipsRow {
            visible: dupModal.scanMode === "similar"
            spacing: 4
            model: [4, 8, 12]
            labelPrefix: "≤"
            currentValue: dupModal.hammingDist
            onSelected: (v) => { dupModal.hammingDist = Number(v); dupModal.rescan() }
        }

        Item { Layout.fillWidth: true }

        MButton {
            text: StudioController.duplicateScanning ? qsTr("扫描中…") : qsTr("重新扫描")
            compact: true
            pill: true
            enabled: !StudioController.duplicateScanning
            onClicked: dupModal.rescan()
        }
    }

    // 汇总横幅
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: 40
        radius: Theme.radiusSm
        color: Theme.bgSurfaceSubtle
        border.width: 0

        RowLayout {
            anchors { fill: parent; leftMargin: 12; rightMargin: 10 }
            spacing: 10

            Rectangle {
                implicitWidth: 7; implicitHeight: 7; radius: 3.5
                color: StudioController.duplicateScanning ? Theme.statusBusy
                    : (StudioController.duplicateGroupCount > 0 ? Theme.accent : Theme.statusOk)
            }

            MText {
                Layout.fillWidth: true
                text: StudioController.duplicateScanning
                    ? qsTr("正在扫描重复素材…")
                    : (StudioController.duplicateGroupCount > 0
                        //: 重复扫描结果汇总的第一段：发现的重复分组数
                        ? (qsTr("发现 %n 组", "", StudioController.duplicateGroupCount) + " · "
                            //: 重复扫描结果汇总的第二段：多余的重复素材项数
                            + qsTr("%n 项重复", "", StudioController.duplicateRedundantCount) + " · "
                            //: %1 是可释放的磁盘空间（已带单位，如 12.3 MB）
                            + qsTr("可释放 %1").arg(String(StudioController.duplicateReclaimableText)))
                        : qsTr("未发现重复素材"))
                color: StudioController.duplicateGroupCount > 0 ? Theme.textEmphasis : Theme.statusOkText
                fontSize: Theme.fontSizeXs
                fontWeight: Theme.weightEmphasis
                tabularNums: true
            }

            MButton {
                id: bulkCleanBtn
                property bool armed: false
                visible: StudioController.duplicateRedundantCount > 0 && !LibraryController.readOnly
                text: armed
                    ? qsTr("确认清理 %n 项", "", StudioController.duplicateRedundantCount)
                    : qsTr("清理其余 %n 项…", "", StudioController.duplicateRedundantCount)
                compact: true; pill: true
                variant: armed ? "danger" : "default"
                Timer {
                    id: dupArmTimer
                    interval: 4500
                    repeat: false
                    onTriggered: bulkCleanBtn.armed = false
                }
                onClicked: {
                    if (!armed) {
                        armed = true
                        dupArmTimer.restart()
                        return
                    }
                    dupArmTimer.stop()
                    armed = false
                    const ids = StudioController.recommendedRedundantIds()
                    if (ids.length > 0) {
                        OrganizeController.removeAssets(ids, dupModal.removeMode())
                        AppShellController.showToast(qsTr("已清理 %n 项重复素材", "", ids.length), "ok")
                        Qt.callLater(dupModal.rescan)
                    }
                }
            }
        }
    }

    // 清晰空态（消除 0 组重复时的 390px 空白区域）
    Rectangle {
        visible: !StudioController.duplicateScanning && StudioController.duplicateGroupCount === 0
        Layout.fillWidth: true
        Layout.preferredHeight: 168
        radius: Theme.radiusCard
        color: Theme.bgSurfaceSubtle
        border.width: 1
        border.color: Theme.borderSubtle

        ColumnLayout {
            anchors.centerIn: parent
            width: parent.width - 32
            spacing: 8

            Rectangle {
                Layout.alignment: Qt.AlignHCenter
                implicitWidth: 40; implicitHeight: 40; radius: 20
                color: Theme.statusOkSoft
                MIcon { anchors.centerIn: parent; name: "check"; size: 18; color: Theme.statusOkText }
            }
            MText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: qsTr("当前素材库中未发现重复文件")
                color: Theme.textPrimary; fontSize: Theme.fontSizeSm; fontWeight: Theme.weightEmphasis
            }
            MText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: qsTr("已按文件哈希与视觉特征核验完毕，可随时重新扫描")
                color: Theme.textMuted; fontSize: Theme.fontSizeXs; wrap: true
            }
        }
    }

    // 分组列表（虚拟化 ListView 仅实例化视口内分组，关闭时自动清空）
    ListView {
        id: groupsList
        visible: StudioController.duplicateGroupCount > 0
        Layout.fillWidth: true
        Layout.preferredHeight: 390
        spacing: 10
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: MScrollBar {}
        model: dupModal.open ? StudioController.duplicateGroups : []

        delegate: Rectangle {
            id: grpCard
            required property int index
            required property var modelData

            width: Math.max(0, groupsList.width - 10)
            height: grpCol.implicitHeight + 16
            radius: Theme.radiusCard
            color: Theme.bgCard
            border.width: 1
            border.color: Theme.borderCard

            ColumnLayout {
                id: grpCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 8 }
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    //: 重复素材分组的序号标签，%1 是从 1 开始的组号
                    MPill { label: qsTr("组 #%1").arg(String(grpCard.index + 1)); active: true; interactive: false; tabularNums: true }
                    MText {
                        Layout.fillWidth: true
                        //: 一组重复素材里的图片张数
                        text: qsTr("%n 张", "", grpCard.modelData.items ? grpCard.modelData.items.length : 0)
                            //: %1 是这一组可释放的磁盘空间（已带单位，如 12.3 MB）
                            + " · " + qsTr("可释放 %1").arg(String(grpCard.modelData.reclaimableText || "0 B"))
                        color: Theme.textSecondary; fontSize: Theme.fontSizeXs; tabularNums: true
                    }
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 8

                    Repeater {
                        model: grpCard.modelData.items ? grpCard.modelData.items : []
                        delegate: Rectangle {
                            id: itemTile
                            required property var modelData
                            readonly property bool keep: itemTile.modelData.recommendedKeep === true

                            width: 170; height: 162; radius: Theme.radiusSm; clip: true
                            color: Theme.bgInput
                            border.width: itemTile.keep ? 2 : 1
                            border.color: itemTile.keep ? Theme.statusOk : Theme.borderSubtle

                            ColumnLayout {
                                anchors { fill: parent; margins: 6 }
                                spacing: 4

                                Item {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 92
                                    Image {
                                        anchors.fill: parent
                                        asynchronous: true; cache: false; smooth: true; mipmap: false
                                        fillMode: Image.PreserveAspectFit
                                        sourceSize: Qt.size(340, 200)
                                        source: {
                                            if (!dupModal.open) return ""
                                            const raw = String(itemTile.modelData.thumbUrl || "")
                                            return raw.length > 0 ? (raw + (raw.indexOf("?") >= 0 ? "&" : "?") + "edge=384&prio=med") : ""
                                        }
                                    }
                                    Rectangle {
                                        visible: itemTile.keep
                                        anchors { top: parent.top; left: parent.left }
                                        width: keepLbl.implicitWidth + 10; height: 20; radius: Theme.radiusXs
                                        color: Theme.statusOk
                                        MText {
                                            id: keepLbl; anchors.centerIn: parent; text: qsTr("推荐保留")
                                            color: Theme.textOnStatusOk; fontSize: Theme.fontSize2xs; fontWeight: Theme.weightEmphasis
                                        }
                                    }
                                }

                                MText {
                                    Layout.fillWidth: true
                                    text: String(itemTile.modelData.fileName || "")
                                    color: Theme.textBody; fontSize: Theme.fontSizeXs; elideRight: true
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 4
                                    MText {
                                        Layout.fillWidth: true
                                        text: String(itemTile.modelData.dimensions || "—") + " · " + String(itemTile.modelData.fileSizeText || "")
                                        color: Theme.textMuted; fontSize: Theme.fontSize2xs; tabularNums: true; elideRight: true
                                    }
                                    MButton {
                                        visible: !itemTile.keep && !LibraryController.readOnly
                                        text: dupModal.removeMode() === "trash" ? qsTr("移入回收站") : qsTr("移除索引"); compact: true; variant: "danger"
                                        onClicked: {
                                            OrganizeController.removeAssets([String(itemTile.modelData.id)], dupModal.removeMode())
                                            Qt.callLater(dupModal.rescan)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Item { Layout.fillWidth: true }
        MButton { text: qsTr("关闭"); compact: true; pill: true; onClicked: dupModal.closed() }
    }
}
