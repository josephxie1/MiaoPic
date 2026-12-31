// OmniBarShell.qml — Atelier 胶囊命令行搜索栏（支持词法胶囊、色点预览、? 视觉搜图、以图搜图）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Dialogs
import QtQuick.Layouts
import MiaoPic

Rectangle {
    id: bar

    property bool omniBarFocusContainer: true
    property string scopeRaw: ""
    property string scopeLabel: ""
    property var committedTokens: []
    property bool syncingExternal: false

    readonly property bool inputFocused: input.activeFocus
    readonly property string pendingText: input.text
    readonly property bool visualQueryMode: bar.isVisualText(input.text)
    readonly property bool visualBusy: AiMcpController.nlSearching || AiMcpController.imageSearching
    readonly property bool hasQuery: bar.scopeRaw.length > 0
        || bar.committedTokens.length > 0
        || input.text.trim().length > 0

    signal submitted(string fullQuery)
    signal requestSaveSmartFolder(string fullQuery)

    function isVisualText(s: string): bool {
        const t = (s || "").trim()
        return t.startsWith("?") || t.startsWith("？")
    }

    function currentOmniFilterText(): string {
        const parts = []
        if (bar.scopeRaw.length > 0) parts.push(bar.scopeRaw)
        for (let i = 0; i < bar.committedTokens.length; ++i) {
            parts.push(bar.committedTokens[i].raw)
        }
        return parts.join(" ")
    }

    function openImageSearchPicker(): void { imageSearchFileDialog.open() }
    function runClipboardImageSearch(): void { AiMcpController.runClipboardImageSearch(bar.currentOmniFilterText()) }
    function focusInput(): void { input.forceActiveFocus() }
    function blurInput(): void { input.focus = false }

    function hasUnclosedQuote(s: string): bool {
        let count = 0
        for (let i = 0; i < s.length; ++i) {
            if (s.charAt(i) === "\"") count++
        }
        return (count % 2) === 1
    }

    function fullQueryText(): string {
        const parts = []
        if (bar.scopeRaw.length > 0) parts.push(bar.scopeRaw)
        for (let i = 0; i < bar.committedTokens.length; ++i) parts.push(bar.committedTokens[i].raw)
        const pending = input.text.trim()
        if (pending.length > 0) parts.push(pending)
        return parts.join(" ")
    }

    function scheduleLiveSearch(immediate: bool): void {
        if (bar.syncingExternal) return
        if (immediate) {
            liveSearchTimer.stop()
            bar.dispatchSearch()
        } else {
            liveSearchTimer.restart()
        }
    }

    function dispatchSearch(): void {
        const q = bar.fullQueryText().trim()
        if (q.length === 0) {
            LibraryController.clearSearchQuery()
        } else {
            AppShellController.activePage = "gallery"
            LibraryController.setSearchQuery(q)
        }
    }

    function commitCurrent(forceCommit: bool): void {
        if (input.preeditText.length > 0) return
        const raw = input.text.trim()
        if (raw.length === 0) { input.text = ""; return }
        if (!forceCommit && bar.hasUnclosedQuote(raw)) return
        input.text = ""

        const parsed = SearchController.parseQuery(raw)
        if (parsed && parsed.scopeRaw && String(parsed.scopeRaw).length > 0) {
            bar.scopeRaw = String(parsed.scopeRaw)
            bar.scopeLabel = String(parsed.scopeLabel || "")
        }
        const newTerms = (parsed && parsed.terms) ? parsed.terms : []
        if (newTerms.length > 0) {
            const list = bar.committedTokens.slice()
            for (let i = 0; i < newTerms.length; ++i) list.push(newTerms[i])
            bar.committedTokens = list
        }
        bar.scheduleLiveSearch(forceCommit)
    }

    function applyHint(insertText: string): void {
        const val = insertText.trim()
        if (val.length === 0) return
        if (val === "?" || val === "？") {
            if (!bar.isVisualText(input.text)) input.text = "?" + input.text.trimStart()
            input.cursorPosition = input.text.length
            input.forceActiveFocus()
            return
        }
        if (val.endsWith("=")) {
            input.text = val
            input.cursorPosition = val.length
            input.forceActiveFocus()
            return
        }
        if (bar.visualQueryMode) {
            const parsed = SearchController.parseQuery(val)
            if (parsed && parsed.scopeRaw && String(parsed.scopeRaw).length > 0) {
                bar.scopeRaw = String(parsed.scopeRaw)
                bar.scopeLabel = String(parsed.scopeLabel || "")
            }
            const newTerms = (parsed && parsed.terms) ? parsed.terms : []
            if (newTerms.length > 0) {
                const list = bar.committedTokens.slice()
                for (let i = 0; i < newTerms.length; ++i) list.push(newTerms[i])
                bar.committedTokens = list
            }
            input.forceActiveFocus()
            return
        }
        input.text = val
        bar.commitCurrent(true)
        input.forceActiveFocus()
    }

    function loadQueryText(queryText: string): void {
        bar.syncingExternal = true
        liveSearchTimer.stop()
        const q = (queryText || "").trim()
        if (q.length === 0) {
            bar.scopeRaw = ""
            bar.scopeLabel = ""
            bar.committedTokens = []
            input.text = ""
        } else {
            const parsed = SearchController.parseQuery(q)
            bar.scopeRaw = (parsed && parsed.scopeRaw) ? String(parsed.scopeRaw) : ""
            bar.scopeLabel = (parsed && parsed.scopeLabel) ? String(parsed.scopeLabel) : ""
            bar.committedTokens = (parsed && parsed.terms) ? parsed.terms : []
            input.text = ""
        }
        bar.syncingExternal = false
    }

    function removeTokenAt(index: int): void {
        if (index < 0 || index >= bar.committedTokens.length) return
        const list = bar.committedTokens.slice()
        list.splice(index, 1)
        bar.committedTokens = list
        input.forceActiveFocus()
        bar.scheduleLiveSearch(true)
    }

    function clearScope(): void {
        bar.scopeRaw = ""
        bar.scopeLabel = ""
        input.forceActiveFocus()
        bar.scheduleLiveSearch(true)
    }

    function clearAll(): void {
        liveSearchTimer.stop()
        bar.scopeRaw = ""
        bar.scopeLabel = ""
        bar.committedTokens = []
        input.text = ""
        AiMcpController.cancelNlSearch()
        if (LibraryController.similarActive) LibraryController.clearSimilarFilter()
        LibraryController.clearSearchQuery()
    }

    Timer {
        id: liveSearchTimer
        interval: 160; repeat: false
        onTriggered: bar.dispatchSearch()
    }

    property string lastSmartFolderId: ""

    Connections {
        target: LibraryController
        function onFilterChanged(): void {
            if (LibraryController.activeSection === "smart" && LibraryController.activeSmartFolderId.length > 0) {
                if (LibraryController.activeSmartFolderId !== bar.lastSmartFolderId) {
                    bar.lastSmartFolderId = LibraryController.activeSmartFolderId
                    bar.loadQueryText(LibraryController.smartFolderQuery(LibraryController.activeSmartFolderId))
                }
            } else {
                bar.lastSmartFolderId = ""
                if (!LibraryController.searchActive && bar.hasQuery && !input.activeFocus
                    && !(LibraryController.similarActive && LibraryController.similarMode === "visual-text")) {
                    bar.loadQueryText("")
                }
            }
        }
    }

    implicitHeight: 34
    radius: 17
    antialiasing: true
    color: input.activeFocus ? Theme.bgInputFocus : (omniHover.hovered ? Theme.bgInputHover : Theme.bgInput)
    border.width: 1
    border.color: input.activeFocus ? Theme.accent : (omniHover.hovered ? Theme.borderStrong : Theme.borderSubtle)

    Behavior on color { ColorAnimation { duration: Theme.animMicro } }
    Behavior on border.color { ColorAnimation { duration: Theme.animMicro } }

    HoverHandler { id: omniHover }

    // 聚焦态柔和外环
    Rectangle {
        anchors { fill: parent; margins: -2 }
        z: -1
        radius: bar.radius + 2
        color: "transparent"
        border.width: 2
        border.color: Theme.accentRing
        opacity: input.activeFocus ? 0.55 : 0.0
        Behavior on opacity { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
    }

    RowLayout {
        anchors { fill: parent; leftMargin: 12; rightMargin: 8 }
        spacing: 6

        MIcon {
            Layout.alignment: Qt.AlignVCenter
            name: (bar.visualQueryMode || bar.visualBusy) ? "smart" : "search"
            size: 15
            color: (bar.visualQueryMode || bar.visualBusy || input.activeFocus) ? Theme.accentText : Theme.textMuted
        }

        MPill {
            Layout.alignment: Qt.AlignVCenter
            visible: bar.scopeRaw.length > 0
            //: 搜索栏里「搜索范围」胶囊的前缀，意为范围 / 作用域
            prefix: qsTr("域")
            //: 搜索范围胶囊的取值：全局 = 整个素材库；本层 = 只搜当前文件夹这一层（不含子文件夹）；白板 = 只搜已加入白板的素材
            label: bar.scopeRaw === "A/" ? qsTr("全局") : (bar.scopeRaw === "./" ? qsTr("本层") : qsTr("白板"))
            removable: true
            active: true
            onRemoved: bar.clearScope()
        }

        Flickable {
            id: tokenScroll
            Layout.alignment: Qt.AlignVCenter
            Layout.preferredWidth: Math.min(tokenRow.implicitWidth, Math.max(88, Math.round(bar.width * 0.50)))
            Layout.preferredHeight: 24
            visible: bar.committedTokens.length > 0
            contentWidth: tokenRow.implicitWidth
            contentHeight: 24
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.HorizontalFlick

            WheelHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: (ev) => {
                    const delta = ev.angleDelta.x !== 0 ? ev.angleDelta.x : ev.angleDelta.y
                    const maxX = Math.max(0, tokenScroll.contentWidth - tokenScroll.width)
                    tokenScroll.contentX = Math.max(0, Math.min(maxX, tokenScroll.contentX - delta * 0.5))
                    ev.accepted = true
                }
            }

            Row {
                id: tokenRow
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4

                Repeater {
                    model: bar.committedTokens
                    delegate: Rectangle {
                        id: cap
                        required property var modelData
                        required property int index
                        readonly property bool isIssue: cap.modelData.kind === "issue"
                        readonly property string swatchHex: cap.modelData.colorHex ? String(cap.modelData.colorHex) : ""

                        implicitWidth: capRow.implicitWidth + 12
                        implicitHeight: 22
                        radius: Math.round(height * 0.5)
                        color: cap.isIssue ? Theme.statusBusySoft : Theme.accentSoft

                        RowLayout {
                            id: capRow
                            anchors.centerIn: parent
                            spacing: 4

                            Rectangle {
                                visible: cap.swatchHex.length > 0
                                implicitWidth: 8; implicitHeight: 8; radius: 4
                                color: cap.swatchHex.length > 0 ? cap.swatchHex : "transparent"
                                border.width: 1; border.color: Theme.borderSubtle
                            }

                            MText {
                                visible: cap.modelData.prefix && String(cap.modelData.prefix).length > 0
                                text: cap.modelData.prefix ? String(cap.modelData.prefix) : ""
                                color: cap.isIssue ? Theme.statusBusy : Theme.syntaxText
                                fontSize: Theme.fontSizeXs
                            }

                            MText {
                                text: cap.modelData.label ? String(cap.modelData.label) : String(cap.modelData.raw || "")
                                color: cap.isIssue ? Theme.statusBusy : Theme.textPrimary
                                fontSize: Theme.fontSizeXs
                                fontWeight: Theme.weightEmphasis
                            }

                            Item {
                                implicitWidth: 12; implicitHeight: 12
                                MIcon {
                                    anchors.centerIn: parent
                                    name: "close"; size: 9
                                    color: rmCap.containsMouse ? Theme.textPrimary : Theme.textMuted
                                }
                                MouseArea {
                                    id: rmCap
                                    anchors { fill: parent; margins: -3 }
                                    hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: bar.removeTokenAt(cap.index)
                                }
                            }
                        }
                    }
                }
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.minimumWidth: 84
            Layout.fillHeight: true

            TextInput {
                id: input
                anchors.fill: parent
                verticalAlignment: TextInput.AlignVCenter
                selectByMouse: true
                color: Theme.textPrimary
                selectionColor: Theme.textSelectionBg
                selectedTextColor: Theme.textSelectionFg
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeMd
                font.weight: Theme.weightRegular
                font.hintingPreference: Font.PreferNoHinting
                clip: true

                onTextEdited: {
                    if (input.preeditText.length > 0) return
                    if (bar.visualQueryMode) { liveSearchTimer.stop(); return }
                    if (input.text.endsWith(" ") && !bar.hasUnclosedQuote(input.text.trim())) {
                        bar.commitCurrent(false)
                    } else {
                        bar.scheduleLiveSearch(false)
                    }
                }

                Keys.onSpacePressed: (event) => {
                    if (bar.visualQueryMode) return
                    if (input.preeditText.length === 0 && input.text.trim().length > 0 && !bar.hasUnclosedQuote(input.text.trim())) {
                        bar.commitCurrent(false)
                        event.accepted = true
                    }
                }

                Keys.onPressed: (event) => {
                    if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_V
                        && LibraryController.libraryOpen
                        && AiMcpController.clipboardHasImageOrImageFile()) {
                        event.accepted = true
                        input.focus = false
                        AppShellController.requestCanvasFocus()
                        bar.runClipboardImageSearch()
                        return
                    }
                    if (event.key === Qt.Key_Backspace && input.text.length === 0 && input.preeditText.length === 0) {
                        if (bar.committedTokens.length > 0) {
                            const list = bar.committedTokens.slice()
                            const last = list.pop()
                            bar.committedTokens = list
                            input.text = String(last.raw || "")
                            input.cursorPosition = input.text.length
                            bar.scheduleLiveSearch(false)
                            event.accepted = true
                        } else if (bar.scopeRaw.length > 0) {
                            bar.clearScope()
                            event.accepted = true
                        }
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        if (input.preeditText.length === 0) {
                            if (!bar.visualQueryMode) bar.commitCurrent(true)
                            else liveSearchTimer.stop()
                            const q = bar.fullQueryText().trim()
                            bar.submitted(q)
                            input.focus = false
                            AppShellController.requestCanvasFocus()
                            event.accepted = true
                        }
                    } else if (event.key === Qt.Key_Escape) {
                        input.focus = false
                        AppShellController.requestCanvasFocus()
                        event.accepted = true
                    }
                }
            }

            MText {
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                visible: input.text.length === 0 && input.preeditText.length === 0
                    && bar.committedTokens.length === 0 && bar.scopeRaw.length === 0
                //: 搜索栏占位提示。「?」是触发按画面描述搜图的前缀字符，译文里保留这个半角问号
                text: qsTr("搜索素材、颜色或 ?描述画面…")
                color: Theme.textMuted
                fontSize: Theme.fontSizeSm
                elideRight: true
            }
        }

        // 视觉搜图状态胶囊
        Rectangle {
            Layout.alignment: Qt.AlignVCenter
            visible: bar.visualQueryMode || bar.visualBusy
            implicitWidth: Math.ceil(visualModeLbl.implicitWidth) + 12
            implicitHeight: 20
            radius: Math.round(height * 0.5)
            color: Theme.accentSoft

            MText {
                id: visualModeLbl
                anchors.centerIn: parent
                text: bar.visualBusy ? qsTr("搜图中…") : qsTr("↵ 搜图")
                color: Theme.accentText
                fontSize: Theme.fontSizeXs
                fontWeight: Theme.weightEmphasis
            }
        }

        // 静默快捷键徽标（同步用户自定义快捷键）
        MText {
            Layout.alignment: Qt.AlignVCenter
            visible: !bar.hasQuery && !input.activeFocus && !bar.visualBusy
            text: ShortcutRegistry.formatDisplay(ShortcutRegistry.seqCommandPalette)
            color: Theme.textMuted
            fontSize: Theme.fontSize2xs
            fontFamily: Theme.fontMono
            tabularNums: true
            opacity: 0.78
        }

        MIconButton {
            id: imageSearchBtn
            Layout.alignment: Qt.AlignVCenter
            visible: LibraryController.libraryOpen
            iconName: "image-search"
            iconSize: 15
            buttonSize: 24
            circular: true
            tooltipText: qsTr("以图搜图")
            onClicked: imageSearchMenu.popup(imageSearchBtn, 0, imageSearchBtn.height + 6)
        }

        MIconButton {
            Layout.alignment: Qt.AlignVCenter
            visible: bar.hasQuery && !bar.visualQueryMode && LibraryController.libraryOpen && !LibraryController.readOnly
            iconName: "smart"
            iconSize: 14
            buttonSize: 24
            circular: true
            tooltipText: qsTr("存为智能文件夹")
            onClicked: bar.requestSaveSmartFolder(bar.fullQueryText())
        }

        MIconButton {
            Layout.alignment: Qt.AlignVCenter
            visible: bar.hasQuery
            iconName: "close"
            iconSize: 12
            buttonSize: 24
            circular: true
            //: 搜索栏右侧按钮：清空搜索栏里的全部搜索条件
            tooltipText: qsTr("清空")
            onClicked: bar.clearAll()
        }
    }

    MContextMenu {
        id: imageSearchMenu
        autoFitWidth: true

        MContextMenuItem {
            leadingIconName: "image-search"
            text: qsTr("选择图片搜图…")
            onTriggered: imageSearchFileDialog.open()
        }
        MContextMenuItem {
            leadingIconName: "copy"
            text: qsTr("剪贴板图片搜图")
            shortcutHint: "Ctrl+V"
            onTriggered: bar.runClipboardImageSearch()
        }
    }

    FileDialog {
        id: imageSearchFileDialog
        title: qsTr("选择用于以图搜图的图片")
        nameFilters: [
            qsTr("图片文件 (%1)").arg("*.png *.jpg *.jpeg *.webp *.bmp *.gif *.tif *.tiff *.psd *.psb *.heic *.heif *.avif *.jxl *.dng *.cr2 *.arw *.nef *.hdr *.exr *.tga *.ico *.qoi"),
            qsTr("所有文件 (*)")
        ]
        onAccepted: AiMcpController.runImageFileSearch(String(selectedFile), bar.currentOmniFilterText())
    }
}
