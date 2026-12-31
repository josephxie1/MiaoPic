// PreferencesAboutTab.qml — 偏好设置：面向用户的精简关于页（版本、国内镜像/官方更新源、每日自动检查、项目链接与开源协议）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import MiaoPic

ColumnLayout {
    id: aboutTab
    spacing: 4

    readonly property string updateBadgeLabel: {
        const st = UpdateController.status
        if (st === "checking") return qsTr("检查中…")
        if (st === "available") return qsTr("有新版本 v%1").arg(String(UpdateController.latestVersion))
        if (st === "downloading") return qsTr("下载中…")
        if (st === "downloaded") return qsTr("已下载，待安装")
        if (st === "up_to_date") return qsTr("已是最新")
        if (st === "error") return qsTr("检查失败")
        return ""
    }

    readonly property color updateBadgeDotColor: {
        const st = UpdateController.status
        if (st === "checking") return Theme.statusBusy
        if (st === "available" || st === "downloading") return Theme.accent
        if (st === "downloaded" || st === "up_to_date") return Theme.statusOk
        if (st === "error") return Theme.statusError
        return Theme.textMuted
    }

    readonly property string updateSourceHint: {
        if (UpdateController.updateSource === "mirror") return qsTr("优先通过国内镜像检查并下载更新")
        if (UpdateController.updateSource === "official") return qsTr("仅直接连接 GitHub 官方源")
        return qsTr("自动选择可用线路，下载优先国内镜像加速")
    }

    // ═══════════════════════ 1. 品牌与当前版本 ═══════════════════════
    Rectangle {
        Layout.fillWidth: true
        Layout.topMargin: 6
        Layout.bottomMargin: 8
        implicitHeight: heroRow.implicitHeight + 26
        radius: Theme.radiusCard
        antialiasing: true
        color: Theme.bgSurfaceSubtle
        border.width: 1
        border.color: Theme.borderSubtle

        RowLayout {
            id: heroRow
            anchors {
                left: parent.left
                right: parent.right
                verticalCenter: parent.verticalCenter
                leftMargin: 16
                rightMargin: 16
            }
            spacing: 14

            Rectangle {
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: 48
                implicitHeight: 48
                radius: 12
                antialiasing: true
                color: Theme.bgCard
                border.width: 1
                border.color: Theme.borderSubtle

                Image {
                    anchors.centerIn: parent
                    width: 36
                    height: 36
                    source: "qrc:/qt/qml/MiaoPic/icons/app-icon-64.png"
                    sourceSize.width: 64
                    sourceSize.height: 64
                    smooth: true
                    mipmap: true
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    MText {
                        text: "MiaoPic"
                        color: Theme.textPrimary
                        fontSize: Theme.fontSizeXl
                        fontWeight: Theme.weightEmphasis
                    }

                    MPill {
                        objectName: "aboutVersionPill"
                        label: "v" + UpdateController.appVersion
                        monospace: true
                        active: true
                        interactive: false
                    }

                    Item { Layout.fillWidth: true }
                }

                MText {
                    Layout.fillWidth: true
                    text: qsTr("视觉素材管理与灵感白板")
                    color: Theme.textSecondary
                    fontSize: Theme.fontSizeXs
                    elideRight: true
                }
            }

            MButton {
                Layout.alignment: Qt.AlignVCenter
                text: qsTr("复制版本信息")
                variant: "ghost"
                compact: true
                pill: true
                onClicked: UpdateController.copyDiagnostics()
            }
        }
    }

    // ═══════════════════════ 2. 版本更新 ═══════════════════════
    MSettingsRow {
        title: qsTr("检查更新")
        description: qsTr("上次检查：%1").arg(String(UpdateController.lastCheckedLabel))

        RowLayout {
            spacing: 8

            MPill {
                visible: aboutTab.updateBadgeLabel.length > 0
                label: aboutTab.updateBadgeLabel
                dotColor: aboutTab.updateBadgeDotColor
                active: UpdateController.updateAvailable || UpdateController.status === "downloaded"
                interactive: false
            }

            MButton {
                objectName: "checkUpdateButton"
                text: UpdateController.checking ? qsTr("检查中…") : qsTr("检查更新")
                variant: UpdateController.updateAvailable ? "default" : "primary"
                compact: true
                pill: true
                enabled: !UpdateController.checking && !UpdateController.downloading
                onClicked: UpdateController.checkForUpdates(true)
            }
        }

        footer: [
            ColumnLayout {
                Layout.fillWidth: true
                visible: UpdateController.updateAvailable
                    || (UpdateController.status === "error" && UpdateController.errorMessage.length > 0)
                spacing: 8

                // 错误提示卡
                Rectangle {
                    visible: UpdateController.status === "error" && UpdateController.errorMessage.length > 0
                    Layout.fillWidth: true
                    implicitHeight: errRow.implicitHeight + 16
                    radius: Theme.radiusSm
                    color: Theme.dangerSoft
                    border.width: 1
                    border.color: Theme.dangerRing

                    RowLayout {
                        id: errRow
                        anchors {
                            left: parent.left
                            right: parent.right
                            verticalCenter: parent.verticalCenter
                            leftMargin: 12
                            rightMargin: 10
                        }
                        spacing: 8

                        MText {
                            Layout.fillWidth: true
                            text: UpdateController.errorMessage
                            color: Theme.textPrimary
                            fontSize: Theme.fontSizeXs
                            wrap: true
                        }
                        MButton {
                            text: qsTr("手动下载")
                            variant: "ghost"
                            compact: true
                            pill: true
                            onClicked: UpdateController.openReleasesUrl()
                        }
                    }
                }

                // 发现新版本卡片
                Rectangle {
                    visible: UpdateController.updateAvailable
                    Layout.fillWidth: true
                    implicitHeight: relCol.implicitHeight + 22
                    radius: Theme.radiusCard
                    antialiasing: true
                    color: Theme.bgSurfaceSubtle
                    border.width: 1
                    border.color: Theme.accentRing

                    ColumnLayout {
                        id: relCol
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            MText {
                                Layout.fillWidth: true
                                text: UpdateController.releaseName.length > 0
                                    ? UpdateController.releaseName
                                    : ("MiaoPic v" + UpdateController.latestVersion)
                                color: Theme.textPrimary
                                fontSize: Theme.fontSizeSm
                                fontWeight: Theme.weightEmphasis
                                elideRight: true
                            }

                            MText {
                                visible: UpdateController.publishedAt.length > 0
                                text: UpdateController.publishedAt
                                color: Theme.textMuted
                                fontFamily: Theme.fontMono
                                fontSize: Theme.fontSize2xs
                                tabularNums: true
                            }

                            MPill {
                                visible: UpdateController.assetSizeText.length > 0
                                label: UpdateController.assetSizeText
                                monospace: true
                                interactive: false
                            }
                        }

                        // 更新说明
                        Rectangle {
                            visible: UpdateController.releaseNotes.length > 0
                            Layout.fillWidth: true
                            implicitHeight: Math.min(128, notesText.implicitHeight + 16)
                            radius: Theme.radiusSm
                            color: Theme.bgCard
                            border.width: 1
                            border.color: Theme.borderSubtle
                            clip: true

                            Flickable {
                                anchors.fill: parent
                                anchors.margins: 8
                                contentWidth: width - (notesBar.visible ? 8 : 0)
                                contentHeight: notesText.implicitHeight
                                clip: true
                                boundsBehavior: Flickable.StopAtBounds
                                ScrollBar.vertical: MScrollBar { id: notesBar }

                                MText {
                                    id: notesText
                                    width: parent.width
                                    text: UpdateController.releaseNotes
                                    color: Theme.textSecondary
                                    fontSize: Theme.fontSizeXs
                                    wrap: true
                                }
                            }
                        }

                        // 下载进度条
                        ColumnLayout {
                            visible: UpdateController.downloading
                            Layout.fillWidth: true
                            spacing: 5

                            RowLayout {
                                Layout.fillWidth: true
                                MText {
                                    Layout.fillWidth: true
                                    text: UpdateController.assetName.length > 0
                                        ? qsTr("正在下载 %1").arg(String(UpdateController.assetName))
                                        : qsTr("正在下载安装包…")
                                    color: Theme.textBody
                                    fontSize: Theme.fontSizeXs
                                    elideRight: true
                                }
                                MText {
                                    text: UpdateController.downloadProgressText
                                    color: Theme.accentText
                                    fontFamily: Theme.fontMono
                                    fontSize: Theme.fontSize2xs
                                    tabularNums: true
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 6
                                radius: 3
                                color: Theme.bgTrack
                                clip: true

                                Rectangle {
                                    anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                                    radius: 3
                                    color: Theme.accent
                                    width: UpdateController.downloadProgress >= 0
                                        ? Math.max(6, Math.round(parent.width * UpdateController.downloadProgress))
                                        : Math.round(parent.width * 0.35)
                                    Behavior on width { NumberAnimation { duration: Theme.animMicro; easing.type: Easing.OutCubic } }
                                }
                            }
                        }

                        // 操作按钮
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            MButton {
                                visible: UpdateController.status === "downloaded"
                                text: UpdateController.assetIsInstaller ? qsTr("立即安装并重启") : qsTr("打开安装包目录")
                                variant: "primary"
                                compact: true
                                pill: true
                                onClicked: UpdateController.installDownloadedUpdate()
                            }

                            MButton {
                                visible: !UpdateController.downloading && UpdateController.status !== "downloaded"
                                text: UpdateController.assetDownloadUrl.length > 0 ? qsTr("下载更新") : qsTr("前往下载")
                                variant: "primary"
                                compact: true
                                pill: true
                                onClicked: UpdateController.downloadUpdate()
                            }

                            MButton {
                                visible: UpdateController.downloading
                                text: qsTr("取消下载")
                                variant: "danger"
                                compact: true
                                pill: true
                                onClicked: UpdateController.cancelDownload()
                            }

                            MButton {
                                text: qsTr("查看详情")
                                variant: "ghost"
                                compact: true
                                pill: true
                                onClicked: UpdateController.openReleasePage()
                            }

                            Item { Layout.fillWidth: true }
                        }
                    }
                }
            }
        ]
    }

    // ═══════════════════════ 3. 自动检查与更新源 ═══════════════════════
    MSettingsRow {
        title: qsTr("自动检查更新")
        description: qsTr("每天最多自动检查一次，有新版本时提醒")

        MToggleSwitch {
            objectName: "autoCheckUpdateSwitch"
            checked: UpdateController.autoCheckEnabled
            onToggled: (next) => { UpdateController.autoCheckEnabled = next }
        }
    }

    MSettingsRow {
        title: qsTr("更新源")
        description: aboutTab.updateSourceHint

        MOptionChipsRow {
            objectName: "updateSourceChips"
            model: [
                //: 「更新源」选项：由程序自动选择可用的下载线路
                { id: "auto",     label: qsTr("自动") },
                //: 「更新源」选项：中国大陆境内的下载镜像站
                { id: "mirror",   label: qsTr("国内镜像") },
                { id: "official", label: qsTr("GitHub 官方") }
            ]
            currentValue: UpdateController.updateSource
            onSelected: (v) => { UpdateController.updateSource = String(v) }
        }
    }

    // ═══════════════════════ 4. 项目主页与反馈 ═══════════════════════
    MSettingsRow {
        title: qsTr("项目主页")
        description: qsTr("GitHub · 查看源码、历史版本或提交反馈")

        RowLayout {
            spacing: 6

            MButton {
                text: qsTr("GitHub 主页")
                variant: "default"
                compact: true
                pill: true
                onClicked: UpdateController.openRepoUrl()
            }

            MButton {
                text: qsTr("历史版本")
                variant: "ghost"
                compact: true
                pill: true
                onClicked: UpdateController.openReleasesUrl()
            }

            MButton {
                text: qsTr("反馈问题")
                variant: "ghost"
                compact: true
                pill: true
                onClicked: UpdateController.openIssuesUrl()
            }
        }
    }

    // ═══════════════════════ 5. 开源协议 ═══════════════════════
    MSettingsRow {
        showDivider: false
        title: qsTr("开源协议")
        description: qsTr("遵循 GPL-3.0 开源协议免费提供")

        RowLayout {
            spacing: 6

            MButton {
                text: qsTr("查看协议")
                variant: "default"
                compact: true
                pill: true
                onClicked: UpdateController.openLicenseFile()
            }

            MButton {
                text: qsTr("第三方致谢")
                variant: "ghost"
                compact: true
                pill: true
                onClicked: UpdateController.openThirdPartyNotices()
            }
        }
    }
}
