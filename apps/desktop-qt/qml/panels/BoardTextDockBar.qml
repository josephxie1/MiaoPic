// BoardTextDockBar.qml — 白板文字选中态上方悬浮磨砂玻璃 Dock 栏（对标 BottomDock 视觉语言）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

Item {
    id: dockRoot

    property Item backdropSource: null
    property real viewportX: 0.0
    property real viewportY: 0.0
    property real canvasZoom: 1.0
    property real topSafeMargin: 72.0

    property string openPopover: "" // "" | "weight" | "textColor" | "bgBox"
    property bool textColorCustomExpanded: false
    property int glassEpoch: 0

    readonly property bool writable: !LibraryController.readOnly && BoardController.hasSelectedTextNode
    readonly property int curFontSize: BoardController.activeTextFontSize
    readonly property bool curBold: BoardController.activeTextBold
    readonly property bool curItalic: BoardController.activeTextItalic
    readonly property bool curUnderline: BoardController.activeTextUnderline
    readonly property int curWeight: BoardController.activeTextFontWeight
    readonly property string curTextColor: BoardController.activeTextColor
    readonly property string curBgColor: BoardController.activeTextBgColor
    readonly property int curBgOpacityPercent: BoardController.activeTextBgOpacityPercent
    readonly property int curBgRadius: BoardController.activeTextBgRadius
    readonly property color effectiveTextColor: curTextColor.length > 0 ? curTextColor : Theme.textPrimary
    readonly property color effectiveBgBase: curBgColor.length > 0 ? curBgColor : Theme.bgElevated
    readonly property color effectiveBgPreview: Qt.rgba(effectiveBgBase.r, effectiveBgBase.g, effectiveBgBase.b, Math.max(0.0, Math.min(1.0, curBgOpacityPercent / 100.0)))

    //: 字重名称，按 100–900 从细到粗依次为 极细 / 纤细 / 细体 / 常规 / 中等 / 半粗 / 粗体 / 特粗 / 黑体，显示在白板文字工具条的字重按钮上
    readonly property var weightNames: [qsTr("极细"), qsTr("纤细"), qsTr("细体"), qsTr("常规"), qsTr("中等"), qsTr("半粗"), qsTr("粗体"), qsTr("特粗"),
        //: 字重 900（最粗一档，Black），不是「黑体」这种字体
        qsTr("黑体")]
    readonly property var textColorPresets: [
        { name: qsTr("纯白"), hex: "#F4F4F7" }, { name: qsTr("雾灰"), hex: "#A1A1AA" },
        { name: qsTr("炭黑"), hex: "#18181B" }, { name: qsTr("珊瑚红"), hex: "#EF4444" },
        { name: qsTr("琥珀橙"), hex: "#F59E0B" }, { name: qsTr("翡翠绿"), hex: "#10B981" },
        { name: qsTr("晴空蓝"), hex: "#3B82F6" }, { name: qsTr("靛罗紫"), hex: "#8B5CF6" }
    ]

    function weightShortName(w: int): string {
        return dockRoot.weightNames[Math.max(0, Math.min(8, Math.round(w / 100) - 1))]
    }

    function togglePopover(name: string): void {
        if (dockRoot.openPopover === name) { dockRoot.closePopovers(); return }
        BoardController.commitStyleEdit()
        dockRoot.textColorCustomExpanded = false
        dockRoot.openPopover = name
        dockRoot.glassEpoch += 1
    }

    function closePopovers(): void {
        if (dockRoot.openPopover.length > 0) BoardController.commitStyleEdit()
        dockRoot.openPopover = ""
        dockRoot.textColorCustomExpanded = false
    }

    function commitFontSizeInput(): void {
        const parsed = parseInt(fontSizeInput.text.trim(), 10)
        if (!isNaN(parsed)) {
            const clamped = Math.max(8, Math.min(200, parsed))
            if (clamped !== dockRoot.curFontSize) BoardController.setSelectedTextFontSize(clamped)
            fontSizeInput.text = String(clamped)
        } else {
            fontSizeInput.text = String(dockRoot.curFontSize)
        }
    }

    function syncFontSizeInput(): void {
        if (!fontSizeInput.activeFocus) fontSizeInput.text = String(dockRoot.curFontSize)
    }

    // 合并视口与几何变化为单次 120ms 防抖重采，杜绝平移/缩放期间每帧多次 FBO 重绘
    Timer {
        id: glassRecaptureTimer
        interval: 120
        repeat: false
        onTriggered: if (dockRoot.visible) dockRoot.glassEpoch += 1
    }
    function scheduleGlassRecapture(): void {
        if (dockRoot.visible) glassRecaptureTimer.restart()
    }

    Component.onCompleted: if (dockRoot.visible) dockRoot.glassEpoch += 1
    onCurFontSizeChanged: syncFontSizeInput()
    onVisibleChanged: {
        if (!visible) { glassRecaptureTimer.stop(); dockRoot.closePopovers() }
        else { glassRecaptureTimer.stop(); dockRoot.syncFontSizeInput(); dockRoot.glassEpoch += 1 }
    }
    onXChanged: scheduleGlassRecapture()
    onYChanged: scheduleGlassRecapture()
    onViewportXChanged: scheduleGlassRecapture()
    onViewportYChanged: scheduleGlassRecapture()
    onCanvasZoomChanged: scheduleGlassRecapture()

    Connections {
        target: AppShellController
        function onThemeChanged(): void { if (dockRoot.visible) dockRoot.glassEpoch += 1 }
        function onAccentPresetChanged(): void { if (dockRoot.visible) dockRoot.glassEpoch += 1 }
    }

    Connections {
        target: BoardController
        function onActiveTextStyleChanged(): void { dockRoot.syncFontSizeInput() }
    }

    implicitWidth: dockRow.implicitWidth + 22
    implicitHeight: 46
    width: implicitWidth
    height: implicitHeight

    // 实时跟随选中文字框（默认悬浮于文字框正上方 12px，顶部空间不足时自动翻转至下方）
    readonly property rect worldBox: BoardController.selectedTextWorldRect
    readonly property real screenLeft: dockRoot.viewportX + worldBox.x * dockRoot.canvasZoom
    readonly property real screenTop: dockRoot.viewportY + worldBox.y * dockRoot.canvasZoom
    readonly property real screenWidth: worldBox.width * dockRoot.canvasZoom
    readonly property real screenHeight: worldBox.height * dockRoot.canvasZoom
    readonly property real minY: dockRoot.topSafeMargin + 48

    x: parent ? Math.max(12, Math.min(Math.max(12, parent.width - dockRoot.width - 12), Math.round(screenLeft + (screenWidth - dockRoot.width) * 0.5))) : 0
    y: {
        if (!parent) return 0
        const maxY = Math.max(dockRoot.minY, parent.height - dockRoot.height - 12)
        const topY = screenTop - dockRoot.height - 12
        return Math.max(dockRoot.minY, Math.min(maxY, Math.round(topY >= dockRoot.minY ? topY : (screenTop + screenHeight + 12))))
    }

    GlassSurface {
        anchors.fill: parent
        backdropSource: dockRoot.backdropSource
        liveBackdrop: false
        captureEpoch: dockRoot.glassEpoch
        tintColor: Theme.glassHud
        borderColor: Theme.borderHud
        cornerRadius: Theme.radiusDock
        enableShadow: true
        enableHighlight: true
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onPressed: (m) => {
            if (fontSizeInput.activeFocus) { dockRoot.commitFontSizeInput(); dockRoot.forceActiveFocus() }
            m.accepted = true
        }
    }

    RowLayout {
        id: dockRow
        anchors.centerIn: parent
        spacing: 7

        // 1. 字号可编辑数字输入组（− / 输入数字 / +）
        Rectangle {
            implicitWidth: sizeRow.implicitWidth + 6
            implicitHeight: 30
            radius: Theme.radiusSm
            color: fontSizeInput.activeFocus ? Theme.bgInputFocus : Theme.bgChip
            border.width: 1
            border.color: fontSizeInput.activeFocus ? Theme.accent : Theme.borderSubtle
            Behavior on color { ColorAnimation { duration: Theme.animMicro } }
            Behavior on border.color { ColorAnimation { duration: Theme.animMicro } }

            RowLayout {
                id: sizeRow
                anchors.centerIn: parent
                spacing: 2

                MIconButton {
                    iconName: "minus"; iconSize: 12; buttonSize: 24; circular: true
                    tooltipText: qsTr("减小字号")
                    enabled: dockRoot.writable && dockRoot.curFontSize > 8
                    onClicked: BoardController.setSelectedTextFontSize(dockRoot.curFontSize - 1)
                }

                Item {
                    implicitWidth: 44; implicitHeight: 24
                    TextInput {
                        id: fontSizeInput
                        objectName: "fontSizeInput"
                        anchors { fill: parent; rightMargin: 12 }
                        horizontalAlignment: TextInput.AlignHCenter
                        verticalAlignment: TextInput.AlignVCenter
                        selectByMouse: true
                        readOnly: !dockRoot.writable
                        maximumLength: 3
                        color: Theme.textPrimary
                        selectionColor: Theme.textSelectionBg
                        selectedTextColor: Theme.textSelectionFg
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.fontSizeXs
                        font.weight: Theme.weightEmphasis
                        font.hintingPreference: Font.PreferNoHinting
                        validator: IntValidator { bottom: 8; top: 200 }
                        clip: true

                        property bool cancelling: false
                        Binding { target: fontSizeInput; property: "text"; value: String(dockRoot.curFontSize); when: !fontSizeInput.activeFocus; restoreMode: Binding.RestoreNone }
                        onAccepted: { cancelling = false; dockRoot.commitFontSizeInput(); focus = false }
                        onEditingFinished: {
                            if (cancelling) { cancelling = false; return }
                            dockRoot.commitFontSizeInput()
                        }
                        Keys.onEscapePressed: (ev) => {
                            cancelling = true
                            text = String(dockRoot.curFontSize)
                            focus = false
                            ev.accepted = true
                        }
                        Keys.onUpPressed: BoardController.setSelectedTextFontSize(dockRoot.curFontSize + 1)
                        Keys.onDownPressed: BoardController.setSelectedTextFontSize(dockRoot.curFontSize - 1)
                    }
                    MText { anchors { right: parent.right; verticalCenter: parent.verticalCenter } text: "px"; color: Theme.textMuted; fontFamily: Theme.fontMono; fontSize: Theme.fontSize2xs }
                }

                MIconButton {
                    iconName: "plus"; iconSize: 12; buttonSize: 24; circular: true
                    tooltipText: qsTr("增大字号")
                    enabled: dockRoot.writable && dockRoot.curFontSize < 200
                    onClicked: BoardController.setSelectedTextFontSize(dockRoot.curFontSize + 1)
                }
            }
        }

        Rectangle { implicitWidth: 1; implicitHeight: 20; color: Theme.borderSubtle }

        // 2. 字重按钮 + 向上弹出磨砂菜单（带视口边界钳位防裁切）
        Rectangle {
            id: weightBtn
            objectName: "weightMenuBtn"
            readonly property bool isOpen: dockRoot.openPopover === "weight"

            implicitWidth: weightBtnRow.implicitWidth + 14; implicitHeight: 30; radius: Theme.radiusSm
            color: weightBtn.isOpen ? Theme.accentSoft : ((weightBtnMouse.containsMouse && dockRoot.writable) ? Theme.bgHover : Theme.bgChip)
            border.width: 1; border.color: weightBtn.isOpen ? Theme.accentRing : Theme.borderSubtle
            Behavior on color { ColorAnimation { duration: Theme.animFast } }

            RowLayout {
                id: weightBtnRow
                anchors.centerIn: parent; spacing: 4
                MText { id: weightBtnLabel; objectName: "weightBtnLabel"; text: dockRoot.weightShortName(dockRoot.curWeight) + " " + dockRoot.curWeight; color: weightBtn.isOpen ? Theme.accentText : Theme.textPrimary; fontSize: Theme.fontSizeXs; fontWeight: Theme.weightEmphasis; tabularNums: true }
                MIcon {
                    name: "chevron-down"; size: 10
                    color: weightBtn.isOpen ? Theme.accentText : Theme.textSecondary
                    rotation: weightBtn.isOpen ? 180 : 0
                    Behavior on rotation { NumberAnimation { duration: Theme.animMicro; easing.type: Easing.OutCubic } }
                }
            }
            MouseArea { id: weightBtnMouse; anchors.fill: parent; enabled: dockRoot.writable; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: dockRoot.togglePopover("weight") }
            MTooltip { visible: weightBtnMouse.containsMouse && !weightBtn.isOpen; text: qsTr("调整字重") }

            BoardTextWeightPopover {
                id: weightPopover
                objectName: "weightPopover"
                x: {
                    if (!dockRoot.parent) return Math.round((parent.width - width) * 0.5)
                    const btnInView = dockRoot.x + dockRow.x + parent.x
                    const ideal = btnInView + (parent.width - width) * 0.5
                    const clamped = Math.max(12, Math.min(dockRoot.parent.width - width - 12, ideal))
                    return Math.round(clamped - btnInView)
                }
                y: (dockRoot.y >= weightPopover.implicitHeight + 12) ? (-weightPopover.implicitHeight - 2) : (parent.height + 6)
                z: 25
                open: weightBtn.isOpen
                backdropSource: dockRoot.backdropSource
                glassEpoch: dockRoot.glassEpoch
                currentWeight: dockRoot.curWeight
                writable: dockRoot.writable
                onPresetChosen: (w) => { BoardController.setSelectedTextFontWeight(w, false); dockRoot.closePopovers() }
                onDragStarted: BoardController.beginSelectedTextStyleEdit()
                onWeightPreviewed: (w) => BoardController.setSelectedTextFontWeight(w, true)
                onDragFinished: BoardController.commitStyleEdit()
            }
        }

        Rectangle { implicitWidth: 1; implicitHeight: 20; color: Theme.borderSubtle }

        // 3. 加粗 B / 斜体 I / 下划线 U
        RowLayout {
            spacing: 4
            Repeater {
                model: [
                    { id: "bold", glyph: "B", tip: qsTr("加粗"), weight: 750, italic: false, underline: false },
                    { id: "italic", glyph: "I", tip: qsTr("斜体"), weight: 600, italic: true, underline: false },
                    { id: "underline", glyph: "U", tip: qsTr("下划线"), weight: 600, italic: false, underline: true }
                ]
                delegate: Rectangle {
                    id: fmtBtn
                    required property var modelData
                    readonly property string fid: String(fmtBtn.modelData.id)
                    readonly property bool isAct: fid === "bold" ? dockRoot.curBold : (fid === "italic" ? dockRoot.curItalic : dockRoot.curUnderline)

                    implicitWidth: 28; implicitHeight: 28; radius: Theme.radiusSm
                    color: fmtBtn.isAct ? Theme.accentSoft : ((fmtMouse.containsMouse && dockRoot.writable) ? Theme.bgHover : "transparent")
                    border.width: fmtBtn.isAct ? 1 : 0; border.color: Theme.accentRing
                    Behavior on color { ColorAnimation { duration: Theme.animFast } }

                    MText {
                        anchors.centerIn: parent
                        text: String(fmtBtn.modelData.glyph)
                        color: fmtBtn.isAct ? Theme.accentText : Theme.textPrimary
                        fontSize: Theme.fontSizeSm
                        fontWeight: Number(fmtBtn.modelData.weight)
                        font.italic: Boolean(fmtBtn.modelData.italic)
                        font.underline: Boolean(fmtBtn.modelData.underline)
                    }
                    MouseArea {
                        id: fmtMouse
                        anchors.fill: parent; enabled: dockRoot.writable; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (fmtBtn.fid === "bold") BoardController.toggleSelectedTextBold()
                            else if (fmtBtn.fid === "italic") BoardController.toggleSelectedTextItalic()
                            else BoardController.toggleSelectedTextUnderline()
                        }
                    }
                    MTooltip { visible: fmtMouse.containsMouse; text: String(fmtBtn.modelData.tip) }
                }
            }
        }

        Rectangle { implicitWidth: 1; implicitHeight: 20; color: Theme.borderSubtle }

        // 4. 文字颜色按钮 + 向上弹出磨砂色板
        Rectangle {
            id: textColorBtn
            readonly property bool isOpen: dockRoot.openPopover === "textColor"

            implicitWidth: 30; implicitHeight: 30; radius: Theme.radiusSm
            color: textColorBtn.isOpen ? Theme.accentSoft : ((textColorMouse.containsMouse && dockRoot.writable) ? Theme.bgHover : "transparent")
            border.width: textColorBtn.isOpen ? 1 : 0; border.color: Theme.accentRing
            Behavior on color { ColorAnimation { duration: Theme.animFast } }

            Column {
                anchors.centerIn: parent; spacing: 1
                MText { anchors.horizontalCenter: parent.horizontalCenter; text: "A"; color: textColorBtn.isOpen ? Theme.accentText : Theme.textPrimary; fontSize: Theme.fontSizeSm; fontWeight: Theme.weightEmphasis }
                Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 14; height: 3; radius: 1.5; color: dockRoot.effectiveTextColor; border.width: 0.5; border.color: Theme.borderSubtle }
            }
            MouseArea { id: textColorMouse; anchors.fill: parent; enabled: dockRoot.writable; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: dockRoot.togglePopover("textColor") }
            MTooltip { visible: textColorMouse.containsMouse && !textColorBtn.isOpen; text: qsTr("文字颜色") }

            MGlassPopover {
                id: textColorPopover
                x: {
                    if (!dockRoot.parent) return Math.round((parent.width - width) * 0.5)
                    const btnInView = dockRoot.x + dockRow.x + parent.x
                    const ideal = btnInView + (parent.width - width) * 0.5
                    const clamped = Math.max(12, Math.min(dockRoot.parent.width - width - 12, ideal))
                    return Math.round(clamped - btnInView)
                }
                y: (dockRoot.y >= textColorPopover.implicitHeight + 12) ? (-textColorPopover.implicitHeight - 2) : (parent.height + 6)
                z: 25
                open: textColorBtn.isOpen
                popoverWidth: 274
                backdropSource: dockRoot.backdropSource
                captureEpoch: dockRoot.glassEpoch + (dockRoot.textColorCustomExpanded ? 200 : 0)

                GlassColorSwatchRow {
                    Layout.fillWidth: true
                    label: qsTr("文字颜色")
                    currentColor: dockRoot.curTextColor
                    defaultSeedHex: Theme.isDark ? "#F4F4F7" : "#18181B"
                    swatches: dockRoot.textColorPresets
                    pickerExpanded: dockRoot.textColorCustomExpanded
                    writable: dockRoot.writable
                    onCustomToggleRequested: dockRoot.textColorCustomExpanded = !dockRoot.textColorCustomExpanded
                    onColorSelected: (hex) => BoardController.setSelectedTextColor(hex, false)
                    onDragStarted: BoardController.beginSelectedTextStyleEdit()
                    onColorPreviewed: (hex) => BoardController.setSelectedTextColor(hex, true)
                    onDragFinished: BoardController.commitStyleEdit()
                    onColorCommitted: (hex) => BoardController.setSelectedTextColor(hex, false)
                }
            }
        }

        Rectangle { implicitWidth: 1; implicitHeight: 20; color: Theme.borderSubtle }

        // 5. 文字底框按钮 + 向上弹出磨砂面板
        Rectangle {
            id: bgBoxBtn
            objectName: "bgBoxMenuBtn"
            readonly property bool isOpen: dockRoot.openPopover === "bgBox"

            implicitWidth: bgBtnRow.implicitWidth + 14; implicitHeight: 30; radius: Theme.radiusSm
            color: bgBoxBtn.isOpen ? Theme.accentSoft : ((bgBoxMouse.containsMouse && dockRoot.writable) ? Theme.bgHover : Theme.bgChip)
            border.width: 1; border.color: bgBoxBtn.isOpen ? Theme.accentRing : Theme.borderSubtle
            Behavior on color { ColorAnimation { duration: Theme.animFast } }

            RowLayout {
                id: bgBtnRow
                anchors.centerIn: parent; spacing: 5
                Rectangle { implicitWidth: 14; implicitHeight: 14; radius: Math.min(7, Math.round(dockRoot.curBgRadius * 0.28)); color: dockRoot.effectiveBgPreview; border.width: 1; border.color: Theme.borderStrong }
                //: 白板文字工具条上的按钮，指文字背后的底色框（背景框），点开可调底框颜色 / 不透明度 / 圆角
                MText { text: qsTr("底框"); color: bgBoxBtn.isOpen ? Theme.accentText : Theme.textPrimary; fontSize: Theme.fontSizeXs; fontWeight: Theme.weightEmphasis }
                MIcon {
                    name: "chevron-down"; size: 10
                    color: bgBoxBtn.isOpen ? Theme.accentText : Theme.textSecondary
                    rotation: bgBoxBtn.isOpen ? 180 : 0
                    Behavior on rotation { NumberAnimation { duration: Theme.animMicro; easing.type: Easing.OutCubic } }
                }
            }
            MouseArea { id: bgBoxMouse; anchors.fill: parent; enabled: dockRoot.writable; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: dockRoot.togglePopover("bgBox") }
            MTooltip { visible: bgBoxMouse.containsMouse && !bgBoxBtn.isOpen; text: qsTr("文字底框样式") }

            BoardTextBoxPopover {
                id: bgBoxPopover
                objectName: "bgBoxPopover"
                x: {
                    if (!dockRoot.parent) return Math.round((parent.width - width) * 0.5)
                    const btnInView = dockRoot.x + dockRow.x + parent.x
                    const ideal = btnInView + (parent.width - width) * 0.5
                    const clamped = Math.max(12, Math.min(dockRoot.parent.width - width - 12, ideal))
                    return Math.round(clamped - btnInView)
                }
                y: (dockRoot.y >= bgBoxPopover.implicitHeight + 12) ? (-bgBoxPopover.implicitHeight - 2) : (parent.height + 6)
                z: 25
                open: bgBoxBtn.isOpen
                backdropSource: dockRoot.backdropSource
                glassEpoch: dockRoot.glassEpoch
                bgColor: dockRoot.curBgColor
                bgOpacityPercent: dockRoot.curBgOpacityPercent
                bgRadius: dockRoot.curBgRadius
                writable: dockRoot.writable
            }
        }

        Rectangle { implicitWidth: 1; implicitHeight: 20; color: Theme.borderSubtle }

        MIconButton {
            iconName: "refresh"
            iconSize: 14
            circular: true
            tooltipText: qsTr("恢复默认样式")
            buttonSize: 28
            enabled: dockRoot.writable
            onClicked: { dockRoot.closePopovers(); BoardController.resetSelectedTextStyle() }
        }
    }
}
