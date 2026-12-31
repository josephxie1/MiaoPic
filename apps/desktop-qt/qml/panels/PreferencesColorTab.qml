// PreferencesColorTab.qml — 偏好设置：色彩管理与 CMYK ICC 配置标签页
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Dialogs
import QtQuick.Layouts
import MiaoPic

ColumnLayout {
    id: colorTab
    spacing: 0

    property double _lastRefreshMs: 0
    function refreshIfVisible(): void {
        if (!visible) return
        const now = Date.now()
        if (now - _lastRefreshMs < 1500) return
        _lastRefreshMs = now
        ColorController.refreshCmykProfiles()
    }
    Component.onCompleted: refreshIfVisible()
    onVisibleChanged: refreshIfVisible()

    function sourceTagLabel(src: string): string {
        //: CMYK 色彩配置文件的来源标签：用户自己从本地导入的
        if (src === "user") return qsTr("本地导入")
        //: CMYK 色彩配置文件的来源标签：操作系统自带的
        if (src === "system") return qsTr("系统")
        //: CMYK 色彩配置文件的来源标签：本程序内置的
        return qsTr("内置")
    }

    function openCmykIccDialog(): void {
        if (!cmykIccDialogLoader.active) cmykIccDialogLoader.active = true
        if (cmykIccDialogLoader.item) cmykIccDialogLoader.item.open()
    }

    Loader {
        id: cmykIccDialogLoader
        active: false
        sourceComponent: Component {
            FileDialog {
                title: qsTr("选择 CMYK 色彩配置文件 (.icc / .icm)")
                nameFilters: [
                    //: 文件选择框的类型筛选项。括号和里面的 *.icc *.icm 是给程序解析的通配符，翻译时必须原样保留（半角括号）
                    qsTr("ICC 配置文件 (*.icc *.icm)"),
                    //: 文件选择框的类型筛选项。括号和里面的 * 是给程序解析的通配符，翻译时必须原样保留（半角括号）
                    qsTr("所有文件 (*)")
                ]
                onAccepted: ColorController.importCmykIcc(selectedFile.toString())
            }
        }
    }

    // 1. 当前显示器 ICC 与广色域防过饱和 3D LUT 校准
    MSettingsRow {
        title: qsTr("广色域防过饱和校准")
        description: ColorController.displayStatusSummary
        showFooterDivider: ColorController.displayIccPath.length > 0

        MToggleSwitch {
            enabled: !ColorController.displayOsManaged && !HdrDisplayMonitor.hdrDisplayActive
            checked: ColorController.gridLutUserEnabled
            onToggled: (next) => {
                ColorController.gridLutUserEnabled = next
                AppShellController.showToast(
                    next ? qsTr("已开启广色域校准") : qsTr("已关闭广色域校准"),
                    "info"
                )
            }
        }

        MButton {
            text: qsTr("重新检测")
            variant: "ghost"
            compact: true
            onClicked: {
                ColorController.refreshDisplayProfile()
                AppShellController.showToast(qsTr("已重新检测显示器色彩配置"), "info")
            }
        }

        footer: [
            RowLayout {
                visible: ColorController.displayIccPath.length > 0
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 8

                Rectangle {
                    implicitWidth: 7
                    implicitHeight: 7
                    radius: 4
                    color: {
                        if (ColorController.gridLutActive) return Theme.statusOk
                        if (ColorController.displayOsManaged || HdrDisplayMonitor.hdrDisplayActive) return Theme.accent
                        return Theme.textMuted
                    }
                }

                MText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: qsTr("屏幕配置文件：%1").arg(String(ColorController.displayIccPath))
                    color: Theme.textMuted
                    fontSize: Theme.fontSizeXs
                    elideRight: true
                }
            }
        ]
    }

    // 2. CMYK 印刷兜底配置（未内嵌 ICC 的 PSD / JPEG / TIFF）
    MSettingsRow {
        showDivider: false
        title: qsTr("默认 CMYK 印刷配置")
        description: qsTr("用于无内嵌配置的图片 · 当前：%1").arg(String(ColorController.activeCmykName.length > 0 ? ColorController.activeCmykName : qsTr("内置配置")))
        showFooterDivider: true
        controlSpacing: 6

        MButton {
            text: qsTr("导入 ICC...")
            variant: "primary"
            compact: true
            onClicked: colorTab.openCmykIccDialog()
        }

        MButton {
            text: qsTr("刷新")
            variant: "ghost"
            compact: true
            onClicked: {
                ColorController.refreshCmykProfiles()
                AppShellController.showToast(qsTr("已刷新 CMYK 配置列表"), "info")
            }
        }

        footer: [
            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 6

                Repeater {
                    model: ColorController.cmykProfiles
                    delegate: Rectangle {
                        id: profRow
                        required property var modelData
                        readonly property bool isActive: Boolean(profRow.modelData.active)
                        readonly property string profId: String(profRow.modelData.id || "")
                        readonly property string profName: String(profRow.modelData.name || "")
                        readonly property string profSource: String(profRow.modelData.source || "builtin")
                        readonly property string profPath: String(profRow.modelData.path || "")
                        readonly property bool canSoftProof: Boolean(profRow.modelData.canSoftProof)

                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        implicitHeight: 40
                        radius: Theme.radiusMd
                        color: profRow.isActive ? Theme.accentSoft : (profMouse.containsMouse ? Theme.bgHover : "transparent")
                        border.width: 0
                        Behavior on color { ColorAnimation { duration: Theme.animFast } }

                        RowLayout {
                            anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                            spacing: 8

                            Rectangle {
                                implicitWidth: 7
                                implicitHeight: 7
                                radius: 4
                                color: profRow.isActive ? Theme.accent : Theme.borderStrong
                            }

                            MText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: profRow.profName
                                color: profRow.isActive ? Theme.textPrimary : Theme.textBody
                                fontSize: Theme.fontSizeXs
                                fontWeight: profRow.isActive ? Theme.weightEmphasis : Theme.weightRegular
                                elideRight: true
                            }

                            Rectangle {
                                visible: profRow.canSoftProof
                                implicitWidth: spTagLbl.implicitWidth + 12
                                implicitHeight: 20
                                radius: 10
                                color: Theme.accentSoft
                                border.width: 0

                                MText {
                                    id: spTagLbl
                                    anchors.centerIn: parent
                                    text: qsTr("支持软打样")
                                    color: Theme.accentText
                                    fontSize: Theme.fontSizeXs
                                }
                            }

                            Rectangle {
                                implicitWidth: srcTagLbl.implicitWidth + 12
                                implicitHeight: 20
                                radius: 10
                                color: Theme.bgChip
                                border.width: 0

                                MText {
                                    id: srcTagLbl
                                    anchors.centerIn: parent
                                    text: colorTab.sourceTagLabel(profRow.profSource)
                                    color: Theme.textSecondary
                                    fontSize: Theme.fontSizeXs
                                }
                            }
                        }

                        MouseArea {
                            id: profMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (!profRow.isActive) {
                                    ColorController.selectCmykProfile(profRow.profId, profRow.profPath, profRow.profSource)
                                }
                            }
                        }

                        MTooltip {
                            visible: profMouse.containsMouse && profRow.profPath.length > 0
                            text: profRow.profPath
                        }
                    }
                }
            }
        ]
    }
}
