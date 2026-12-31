// PreferencesAppearanceTab.qml — Atelier 外观设置（可视化明暗主题画室预览卡 + 触感强调色色盘）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

ColumnLayout {
    id: appearanceTab
    spacing: 4

    readonly property var themeCards: [
        { id: "light",  label: qsTr("明室浅色"), mode: "light" },
        { id: "dark",   label: qsTr("暗室深色"), mode: "dark" },
        { id: "system", label: qsTr("跟随系统"), mode: "system" }
    ]

    // 界面语言选项：第一项「跟随系统」，其后是本构建带的全部语言。
    // 语言列表由 C++ 从嵌入的译文资源里枚举（AppShellController.uiLanguageOptions），新增语言不用改这里。
    // 语言名用各自语言书写、不随当前界面语言翻译，保证任何语言下用户都能认出自己的那一项。
    readonly property var languageOptions:
        [{ id: "system", label: qsTr("跟随系统") }].concat(AppShellController.uiLanguageOptions)
    readonly property string currentLanguageLabel: {
        for (const option of appearanceTab.languageOptions) {
            if (String(option.id) === AppShellController.uiLanguage) return String(option.label)
        }
        return ""
    }

    readonly property var accentSwatches: [
        { id: "orange",  label: qsTr("焦橙"),   lightHex: "#E04A14", darkHex: "#FF642B" },
        { id: "cobalt",  label: qsTr("冰川蓝"), lightHex: "#2563EB", darkHex: "#4C8DFF" },
        { id: "emerald", label: qsTr("翡翠绿"), lightHex: "#059669", darkHex: "#22C993" },
        { id: "mono",    label: qsTr("极简"),   lightHex: "#18181D", darkHex: "#EAEAEF" }
    ]

    readonly property var iconStyleCards: [
        { id: "outline",     label: qsTr("描边纯色"), hint: qsTr("极简线性 · 主题自适应") },
        { id: "solid-color", label: qsTr("实心彩色"), hint: qsTr("多色实心 · 语义分区") }
    ]

    readonly property var iconPreviewNames: ["all", "folder", "star", "board", "palette", "smart"]

    // 1. 可视化主题选择画廊（所见即所得，无需冗长描述）
    ColumnLayout {
        Layout.fillWidth: true
        Layout.topMargin: 8
        Layout.bottomMargin: 12
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            MText {
                text: qsTr("外观主题")
                color: Theme.textPrimary
                fontSize: Theme.fontSizeMd
                fontWeight: Theme.weightEmphasis
            }
            Rectangle {
                implicitWidth: keyLbl.implicitWidth + 12
                implicitHeight: 20
                radius: 6
                color: Theme.bgChip
                MText {
                    id: keyLbl
                    anchors.centerIn: parent
                    text: ShortcutRegistry.formatDisplay(ShortcutRegistry.seqToggleTheme)
                    color: Theme.textMuted
                    fontFamily: Theme.fontMono
                    fontSize: Theme.fontSizeXs
                }
            }
            Item { Layout.fillWidth: true }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            Repeater {
                model: appearanceTab.themeCards
                delegate: Item {
                    id: tCard
                    required property var modelData
                    readonly property string cardId: String(tCard.modelData.id)
                    readonly property bool active: Theme.themeMode === cardId
                    readonly property bool isSplit: cardId === "system"
                    readonly property bool cardDark: cardId === "dark"

                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    implicitHeight: 112

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 8

                        // 微缩画室预览框
                        Rectangle {
                            id: previewBox
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: Theme.radiusCard
                            color: tCard.cardDark ? "#111113" : "#F5F5F7"
                            border.width: tCard.active ? 2 : 1
                            border.color: tCard.active ? Theme.accent : (cardMouse.containsMouse ? Theme.borderStrong : Theme.borderSubtle)
                            clip: true
                            scale: cardMouse.pressed ? 0.97 : 1.0

                            Behavior on border.color { ColorAnimation { duration: Theme.animFast } }
                            Behavior on scale { NumberAnimation { duration: Theme.animInstant; easing.type: Easing.OutCubic } }

                            transform: Translate {
                                y: cardMouse.containsMouse && !cardMouse.pressed ? -2 : 0
                                Behavior on y { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutQuart } }
                            }

                            // 左侧微缩浅/深侧栏
                            Rectangle {
                                anchors { left: parent.left; top: parent.top; bottom: parent.bottom; margins: 2 }
                                width: Math.round(parent.width * 0.28)
                                radius: Theme.radiusSm
                                color: tCard.cardDark ? "#0C0C0E" : "#ECECEF"

                                Column {
                                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 7 }
                                    spacing: 5
                                    Rectangle { width: parent.width * 0.72; height: 5; radius: 2.5; color: Theme.accent }
                                    Rectangle { width: parent.width * 0.9; height: 4; radius: 2; color: tCard.cardDark ? "#28FFFFFF" : "#22121218" }
                                    Rectangle { width: parent.width * 0.65; height: 4; radius: 2; color: tCard.cardDark ? "#1BFFFFFF" : "#18121218" }
                                    Rectangle { width: parent.width * 0.8; height: 4; radius: 2; color: tCard.cardDark ? "#1BFFFFFF" : "#18121218" }
                                }
                            }

                            // 右侧微缩画廊卡片阵列（浅或深）
                            Item {
                                anchors { left: parent.left; right: parent.right; top: parent.top; bottom: parent.bottom; leftMargin: Math.round(parent.width * 0.30) + 4; margins: 6 }
                                // 微缩顶栏胶囊
                                Rectangle {
                                    anchors { top: parent.top; horizontalCenter: parent.horizontalCenter }
                                    width: parent.width * 0.68; height: 7; radius: 3.5
                                    color: tCard.cardDark ? "#24FFFFFF" : "#18121218"
                                }
                                // 2×2 微缩作品卡
                                Grid {
                                    anchors { left: parent.left; right: parent.right; top: parent.top; bottom: parent.bottom; topMargin: 13 }
                                    columns: 2; spacing: 5
                                    readonly property real cw: (width - 5) * 0.5
                                    readonly property real ch: (height - 5) * 0.5
                                    Rectangle { width: parent.cw; height: parent.ch; radius: 4; color: tCard.cardDark ? "#1F1F24" : "#FFFFFF"; border.width: 1; border.color: tCard.cardDark ? "#18FFFFFF" : "#12121218" }
                                    Rectangle { width: parent.cw; height: parent.ch; radius: 4; color: tCard.cardDark ? "#24242A" : "#FFFFFF"; border.width: 1; border.color: tCard.cardDark ? "#18FFFFFF" : "#12121218" }
                                    Rectangle { width: parent.cw; height: parent.ch; radius: 4; color: tCard.cardDark ? "#24242A" : "#FFFFFF"; border.width: 1; border.color: tCard.cardDark ? "#18FFFFFF" : "#12121218" }
                                    Rectangle { width: parent.cw; height: parent.ch; radius: 4; color: tCard.cardDark ? "#1F1F24" : "#FFFFFF"; border.width: 1; border.color: tCard.cardDark ? "#18FFFFFF" : "#12121218" }
                                }
                            }

                            // 跟随系统卡片：右半区叠盖暗室画廊切面，直观呈现日夜双态
                            Item {
                                visible: tCard.isSplit
                                anchors { right: parent.right; top: parent.top; bottom: parent.bottom; margins: 2 }
                                width: parent.width * 0.5 - 2
                                clip: true

                                Rectangle {
                                    anchors.fill: parent
                                    color: "#111113"
                                    topLeftRadius: 0
                                    bottomLeftRadius: 0
                                    topRightRadius: Theme.radiusCard - 2
                                    bottomRightRadius: Theme.radiusCard - 2
                                    antialiasing: true
                                    Rectangle {
                                        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                                        width: 1
                                        color: "#2EFFFFFF"
                                    }
                                    Rectangle {
                                        anchors { top: parent.top; right: parent.right; left: parent.left; topMargin: 4; leftMargin: 6; rightMargin: 10 }
                                        height: 7; radius: 3.5; color: "#26FFFFFF"
                                    }
                                    Column {
                                        anchors { fill: parent; topMargin: 17; leftMargin: 6; rightMargin: 6; bottomMargin: 4 }
                                        spacing: 5
                                        Rectangle { width: parent.width; height: (parent.height - 5) * 0.5; radius: 4; color: "#1E1E24"; border.width: 1; border.color: "#1BFFFFFF" }
                                        Rectangle { width: parent.width; height: (parent.height - 5) * 0.5; radius: 4; color: "#23232A"; border.width: 1; border.color: "#1BFFFFFF" }
                                    }
                                }
                            }

                            // 激活角标圆点
                            Rectangle {
                                anchors { right: parent.right; top: parent.top; margins: 7 }
                                width: 18; height: 18; radius: 9
                                color: Theme.accent
                                opacity: tCard.active ? 1.0 : 0.0
                                scale: tCard.active ? 1.0 : 0.6
                                Behavior on opacity { NumberAnimation { duration: Theme.animFast } }
                                Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                                MIcon { anchors.centerIn: parent; name: "check"; size: 11; color: Theme.textOnAccent; forceMonochrome: true }
                            }

                            MouseArea {
                                id: cardMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Theme.setThemeMode(tCard.cardId)
                            }
                        }

                        MText {
                            Layout.alignment: Qt.AlignHCenter
                            text: String(tCard.modelData.label)
                            color: tCard.active ? Theme.textPrimary : Theme.textSecondary
                            fontSize: Theme.fontSizeXs
                            fontWeight: tCard.active ? Theme.weightEmphasis : Theme.weightRegular
                        }
                    }
                }
            }
        }
    }

    Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderSubtle }

    // 1b. 界面语言（切换后即时生效，无需重启）
    MSettingsRow {
        title: qsTr("界面语言")
        description: qsTr("切换后立即生效；选择「跟随系统」时按系统的首选语言显示")

        // 下拉列表而不是分段按钮：语言数量会增长，列表放得下任意多项
        MButton {
            id: languageBtn
            objectName: "uiLanguageButton"
            text: appearanceTab.currentLanguageLabel + "  ▾"
            compact: true
            Accessible.name: qsTr("界面语言")
            Accessible.description: appearanceTab.currentLanguageLabel
            onClicked: languageMenu.popup(languageBtn, 0, languageBtn.height + 4)
        }
    }

    MContextMenu {
        id: languageMenu
        objectName: "uiLanguageMenu"
        autoFitWidth: true

        Instantiator {
            model: appearanceTab.languageOptions
            delegate: MContextMenuItem {
                id: langItem
                required property var modelData
                text: String(langItem.modelData.label)
                checkedIndicator: String(langItem.modelData.id) === AppShellController.uiLanguage
                // 切换语言会让 languageOptions 重新求值、菜单项随之重建；当前这一项正在处理自己的触发信号，
                // 所以等菜单收起、本次事件处理结束后再切换，避免在信号处理中途销毁发出信号的对象。
                onTriggered: {
                    const chosen = String(langItem.modelData.id)
                    Qt.callLater(() => { AppShellController.uiLanguage = chosen })
                }
            }
            onObjectAdded: (index, object) => languageMenu.insertItem(index, object)
            onObjectRemoved: (index, object) => languageMenu.removeItem(object)
        }
    }

    // 2. 主题强调色（触感圆点色盘）
    MSettingsRow {
        title: qsTr("强调色")
        controlSpacing: 8

        Repeater {
            model: appearanceTab.accentSwatches
            delegate: Rectangle {
                id: swPill
                required property var modelData
                readonly property string swId: String(swPill.modelData.id)
                readonly property bool active: AppShellController.accentPreset === swId
                readonly property color swColor: Theme.isDark ? String(swPill.modelData.darkHex) : String(swPill.modelData.lightHex)

                implicitWidth: swRow.implicitWidth + 16
                implicitHeight: 30
                radius: 15
                color: swPill.active ? Theme.accentSoft : (swMouse.containsMouse ? Theme.bgHover : Theme.bgChip)
                border.width: swPill.active ? 1 : 0
                border.color: Theme.accentRing
                scale: swMouse.pressed ? 0.95 : 1.0
                Behavior on color { ColorAnimation { duration: Theme.animMicro } }
                Behavior on scale { NumberAnimation { duration: Theme.animInstant; easing.type: Easing.OutCubic } }

                RowLayout {
                    id: swRow
                    anchors.centerIn: parent
                    spacing: 6

                    Rectangle {
                        Layout.alignment: Qt.AlignVCenter
                        width: 14; height: 14; radius: 7
                        color: swPill.swColor
                        border.width: swPill.active ? 2 : 1
                        border.color: swPill.active ? Theme.bgCard : Theme.borderSubtle
                    }

                    MText {
                        Layout.alignment: Qt.AlignVCenter
                        text: String(swPill.modelData.label)
                        color: swPill.active ? Theme.accentText : Theme.textBody
                        fontSize: Theme.fontSizeXs
                        fontWeight: swPill.active ? Theme.weightEmphasis : Theme.weightRegular
                    }
                }

                MouseArea {
                    id: swMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { AppShellController.accentPreset = swPill.swId }
                }
            }
        }
    }

    // 3. 图标风格（描边纯色 / 实心彩色即时切换 + 实景对比预览）
    MSettingsRow {
        title: qsTr("图标风格")
        description: qsTr("实验性测试方向 · 可随时在描边纯色与实心彩色之间切换回退")

        MOptionChipsRow {
            objectName: "iconStyleSwitch"
            model: [
                { id: "outline",     label: qsTr("描边纯色") },
                { id: "solid-color", label: qsTr("实心彩色") }
            ]
            currentValue: AppShellController.iconStyle
            onSelected: (v) => { AppShellController.iconStyle = String(v) }
        }

        footer: RowLayout {
            Layout.fillWidth: true
            spacing: 10

            Repeater {
                model: appearanceTab.iconStyleCards
                delegate: Rectangle {
                    id: styleCard
                    required property var modelData
                    readonly property string styleId: String(styleCard.modelData.id)
                    readonly property bool active: AppShellController.iconStyle === styleId

                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    implicitHeight: 74
                    radius: Theme.radiusCard
                    color: styleCard.active ? Theme.accentSoft : (styleMouse.containsMouse ? Theme.bgHover : Theme.bgChip)
                    border.width: styleCard.active ? 1.5 : 1
                    border.color: styleCard.active ? Theme.accent : (styleMouse.containsMouse ? Theme.borderStrong : Theme.borderSubtle)
                    scale: styleMouse.pressed ? 0.98 : 1.0
                    Behavior on color { ColorAnimation { duration: Theme.animMicro } }
                    Behavior on border.color { ColorAnimation { duration: Theme.animFast } }
                    Behavior on scale { NumberAnimation { duration: Theme.animInstant; easing.type: Easing.OutCubic } }

                    ColumnLayout {
                        anchors { fill: parent; leftMargin: 12; rightMargin: 12; topMargin: 10; bottomMargin: 10 }
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            MText {
                                text: String(styleCard.modelData.label)
                                color: styleCard.active ? Theme.accentText : Theme.textPrimary
                                fontSize: Theme.fontSizeXs
                                fontWeight: Theme.weightEmphasis
                            }
                            MText {
                                Layout.fillWidth: true
                                text: String(styleCard.modelData.hint)
                                color: Theme.textMuted
                                fontSize: Theme.fontSizeXs
                                elideRight: true
                            }
                            Rectangle {
                                width: 16; height: 16; radius: 8
                                color: Theme.accent
                                opacity: styleCard.active ? 1.0 : 0.0
                                scale: styleCard.active ? 1.0 : 0.6
                                Behavior on opacity { NumberAnimation { duration: Theme.animFast } }
                                Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                                MIcon { anchors.centerIn: parent; name: "check"; size: 10; color: Theme.textOnAccent; forceMonochrome: true }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 0

                            Repeater {
                                model: appearanceTab.iconPreviewNames
                                delegate: Item {
                                    id: prevSlot
                                    required property string modelData
                                    Layout.fillWidth: true
                                    implicitHeight: 24

                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: 24; height: 24; radius: Theme.radiusXs
                                        color: Theme.bgCard
                                        border.width: 1
                                        border.color: Theme.borderSubtle

                                        MIcon {
                                            anchors.centerIn: parent
                                            name: prevSlot.modelData
                                            size: 15
                                            styleOverride: styleCard.styleId
                                            color: Theme.textPrimary
                                        }
                                    }
                                }
                            }
                        }
                    }

                    MouseArea {
                        id: styleMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { AppShellController.iconStyle = styleCard.styleId }
                    }
                }
            }
        }
    }

    // 4. 动效偏好（遵循 Windows 动画效果设置，可按需强制减弱动效）
    MSettingsRow {
        title: qsTr("界面动效")
        description: qsTr("跟随系统或减弱过渡动画，保留必要加载状态提示")
        MOptionChipsRow {
            model: [
                { id: "system",  label: qsTr("跟随系统") },
                { id: "full",    label: qsTr("完整动效") },
                { id: "reduced", label: qsTr("减弱动效") }
            ]
            currentValue: AppShellController.motionMode
            onSelected: (v) => { AppShellController.motionMode = String(v) }
        }
    }

    // 5. 侧边栏宽度
    MSettingsRow {
        title: qsTr("侧边栏宽度")
        MOptionChipsRow {
            model: [184, 220, 260, 320]
            labelSuffix: "px"
            currentValue: Math.round(AppShellController.sidebarWidth)
            onSelected: (v) => {
                AppShellController.sidebarCollapsed = false
                AppShellController.sidebarWidth = Number(v)
                AppShellController.saveState()
            }
        }
    }

    // 6. 详情面板形态
    MSettingsRow {
        title: qsTr("详情面板 (%1)").arg(String(ShortcutRegistry.formatDisplay(ShortcutRegistry.seqToggleInspector)))
        MOptionChipsRow {
            model: [
                { id: false, label: qsTr("悬浮") },
                { id: true, label: qsTr("固定") }
            ]
            currentValue: AppShellController.inspectorPinned
            onSelected: (v) => { AppShellController.inspectorPinned = Boolean(v) }
        }
    }

    // 7. 关闭窗口时最小化到系统托盘
    MSettingsRow {
        showDivider: false
        title: qsTr("关闭到托盘")
        description: AppShellController.traySupported
            ? qsTr("点击关闭按钮时隐藏至系统托盘并在后台运行，右键托盘图标可退出")
            : qsTr("当前运行环境不支持系统托盘")
        MToggleSwitch {
            objectName: "closeToTraySwitch"
            enabled: AppShellController.traySupported
            checked: AppShellController.closeToTray
            onToggled: (next) => { AppShellController.closeToTray = next }
        }
    }
}
