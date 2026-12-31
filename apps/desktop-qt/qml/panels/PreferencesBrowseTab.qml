// PreferencesBrowseTab.qml — Atelier 偏好设置：画廊与灯箱（精简冗余描述，以控件自身清晰传达）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

ColumnLayout {
    id: browseTab
    spacing: 0

    MText {
        Layout.leftMargin: 4
        Layout.topMargin: 6
        Layout.bottomMargin: 2
        text: qsTr("画廊")
        color: Theme.textMuted
        fontSize: Theme.fontSizeXs
        fontWeight: Theme.weightEmphasis
    }

    MSettingsRow {
        title: qsTr("布局")
        MOptionChipsRow {
            model: [
                { id: "masonry", label: qsTr("瀑布流") },
                { id: "grid", label: qsTr("网格") },
                { id: "adaptive", label: qsTr("等高行") }
            ]
            currentValue: AppShellController.activeViewMode
            onSelected: (v) => { AppShellController.activeViewMode = String(v) }
        }
    }

    MSettingsRow {
        title: qsTr("每行列数")
        controlSpacing: 6

        MIconButton {
            iconName: "minus"
            iconSize: 13
            tooltipText: qsTr("减少列数")
            buttonSize: 26
            circular: true
            enabled: AppShellController.galleryColumns > 2
            onClicked: AppShellController.galleryColumns = AppShellController.galleryColumns - 1
        }
        MOptionChipsRow {
            model: [3, 5, 7, 9]
            //: 列数选项的单位后缀，接在数字后面组成「3 列」「5 列」；开头的空格是数字和单位之间的间隔
            labelSuffix: qsTr(" 列")
            currentValue: AppShellController.galleryColumns
            onSelected: (v) => { AppShellController.galleryColumns = Number(v) }
        }
        MIconButton {
            iconName: "plus"
            iconSize: 13
            tooltipText: qsTr("增加列数")
            buttonSize: 26
            circular: true
            enabled: AppShellController.galleryColumns < 12
            onClicked: AppShellController.galleryColumns = AppShellController.galleryColumns + 1
        }
    }

    MSettingsRow {
        title: qsTr("卡片底部信息")
        MToggleSwitch {
            checked: AppShellController.showCardMeta
            onToggled: (next) => { AppShellController.showCardMeta = next }
        }
    }

    MSettingsRow {
        title: qsTr("子文件夹内容")
        MOptionChipsRow {
            model: [
                { id: true, label: qsTr("含子目录") },
                { id: false, label: qsTr("仅当前层") }
            ]
            currentValue: AppShellController.showSubfolderContents
            onSelected: (v) => { AppShellController.showSubfolderContents = Boolean(v) }
        }
    }

    MSettingsRow {
        showDivider: false
        title: qsTr("子文件夹卡片")
        controlSpacing: 6

        MIconButton {
            iconName: "minus"
            iconSize: 13
            //: 按钮提示：把子文件夹卡片调小一档
            tooltipText: qsTr("缩小")
            buttonSize: 26
            circular: true
            enabled: AppShellController.folderIconSize > 120
            onClicked: AppShellController.folderIconSize = AppShellController.folderIconSize - 16
        }
        MOptionChipsRow {
            model: [
                //: 子文件夹卡片的尺寸档位
                { id: 136, label: qsTr("小") },
                //: 子文件夹卡片的尺寸档位
                { id: 184, label: qsTr("中") },
                //: 子文件夹卡片的尺寸档位
                { id: 232, label: qsTr("大") },
                //: 子文件夹卡片的尺寸档位
                { id: 280, label: qsTr("特大") }
            ]
            currentValue: AppShellController.folderIconSize
            onSelected: (v) => { AppShellController.folderIconSize = Number(v) }
        }
        MIconButton {
            iconName: "plus"
            iconSize: 13
            //: 按钮提示：把子文件夹卡片调大一档
            tooltipText: qsTr("放大")
            buttonSize: 26
            circular: true
            enabled: AppShellController.folderIconSize < 328
            onClicked: AppShellController.folderIconSize = AppShellController.folderIconSize + 16
        }
    }

    MText {
        Layout.leftMargin: 4
        Layout.topMargin: 18
        Layout.bottomMargin: 2
        text: qsTr("灯箱")
        color: Theme.textMuted
        fontSize: Theme.fontSizeXs
        fontWeight: Theme.weightEmphasis
    }

    MSettingsRow {
        title: qsTr("默认背景")
        MOptionChipsRow {
            model: [
                //: 灯箱默认背景的选项：跟随当前外观主题（深色主题用深黑，浅色主题用浅白）
                { id: "auto", label: qsTr("跟随") },
                { id: "dark", label: qsTr("深黑") },
                { id: "mid", label: qsTr("中灰") },
                { id: "light", label: qsTr("浅白") },
                { id: "checker", label: qsTr("棋盘") }
            ]
            currentValue: AppShellController.lightboxDefaultBg
            onSelected: (v) => { AppShellController.lightboxDefaultBg = String(v) }
        }
    }

    MSettingsRow {
        showDivider: false
        title: qsTr("幻灯片间隔 (%1)").arg(String(ShortcutRegistry.formatDisplay(ShortcutRegistry.seqLightboxSlideshow)))
        MOptionChipsRow {
            model: [2, 3, 5, 8]
            labelSuffix: "s"
            currentValue: AppShellController.slideshowIntervalSec
            onSelected: (v) => { AppShellController.slideshowIntervalSec = Number(v) }
        }
    }
}
