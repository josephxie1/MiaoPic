// InspectorExifPanel.qml — 内置相机 EXIF 拍摄参数面板（支持一键复制与点击反查）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

ColumnLayout {
    id: panelRoot

    property var exifMeta: null

    readonly property bool hasExifObj: panelRoot.exifMeta !== null && panelRoot.exifMeta !== undefined
    readonly property string makeStr: hasExifObj && panelRoot.exifMeta.make ? String(panelRoot.exifMeta.make).trim() : ""
    readonly property string modelStr: hasExifObj && panelRoot.exifMeta.model ? String(panelRoot.exifMeta.model).trim() : ""
    readonly property string lensMake: hasExifObj && panelRoot.exifMeta.lensMake ? String(panelRoot.exifMeta.lensMake).trim() : ""
    readonly property string lensModel: hasExifObj && panelRoot.exifMeta.lensModel ? String(panelRoot.exifMeta.lensModel).trim() : ""
    readonly property string exposureLabel: hasExifObj && panelRoot.exifMeta.exposureLabel ? String(panelRoot.exifMeta.exposureLabel).trim() : ""
    readonly property var fNumberVal: hasExifObj ? panelRoot.exifMeta.fNumber : null
    readonly property bool hasFNumber: fNumberVal !== null && fNumberVal !== undefined && Number(fNumberVal) > 0
    readonly property var isoVal: hasExifObj ? panelRoot.exifMeta.iso : null
    readonly property bool hasIso: isoVal !== null && isoVal !== undefined && Number(isoVal) > 0
    readonly property var focalVal: hasExifObj ? panelRoot.exifMeta.focalLengthMm : null
    readonly property bool hasFocal: focalVal !== null && focalVal !== undefined && Number(focalVal) > 0
    readonly property var focal35Val: hasExifObj ? panelRoot.exifMeta.focalLength35mm : null
    readonly property bool hasFocal35: focal35Val !== null && focal35Val !== undefined && Number(focal35Val) > 0
    readonly property var evVal: hasExifObj ? panelRoot.exifMeta.exposureBiasEv : null
    readonly property bool hasEv: evVal !== null && evVal !== undefined && Math.abs(Number(evVal)) >= 0.01
    readonly property string dateOrig: hasExifObj && panelRoot.exifMeta.dateTimeOriginal ? String(panelRoot.exifMeta.dateTimeOriginal).trim() : ""
    readonly property string meteringMode: hasExifObj && panelRoot.exifMeta.meteringMode ? String(panelRoot.exifMeta.meteringMode).trim() : ""
    readonly property string exposureProgram: hasExifObj && panelRoot.exifMeta.exposureProgram ? String(panelRoot.exifMeta.exposureProgram).trim() : ""
    readonly property string whiteBalance: hasExifObj && panelRoot.exifMeta.whiteBalance ? String(panelRoot.exifMeta.whiteBalance).trim() : ""
    readonly property string flashStr: hasExifObj && panelRoot.exifMeta.flash ? String(panelRoot.exifMeta.flash).trim() : ""
    readonly property string colorSpace: hasExifObj && panelRoot.exifMeta.colorSpace ? String(panelRoot.exifMeta.colorSpace).trim() : ""
    readonly property string software: hasExifObj && panelRoot.exifMeta.software ? String(panelRoot.exifMeta.software).trim() : ""
    readonly property string artist: hasExifObj && panelRoot.exifMeta.artist ? String(panelRoot.exifMeta.artist).trim() : ""
    readonly property string copyrightStr: hasExifObj && panelRoot.exifMeta.copyright ? String(panelRoot.exifMeta.copyright).trim() : ""
    readonly property bool hasGps: hasExifObj
        && panelRoot.exifMeta.gpsLat !== null && panelRoot.exifMeta.gpsLat !== undefined
        && panelRoot.exifMeta.gpsLon !== null && panelRoot.exifMeta.gpsLon !== undefined

    readonly property string cameraDisplay: {
        if (panelRoot.modelStr.length === 0) return panelRoot.makeStr
        if (panelRoot.makeStr.length === 0) return panelRoot.modelStr
        if (panelRoot.modelStr.toLowerCase().indexOf(panelRoot.makeStr.toLowerCase()) === 0) {
            return panelRoot.modelStr
        }
        return panelRoot.makeStr + " " + panelRoot.modelStr
    }
    readonly property string focalDisplay: {
        if (!panelRoot.hasFocal) return ""
        const fl = Number(panelRoot.focalVal)
        const base = (Math.abs(fl - Math.round(fl)) < 0.05 ? String(Math.round(fl)) : fl.toFixed(1)) + "mm"
        if (panelRoot.hasFocal35 && Math.round(Number(panelRoot.focal35Val)) !== Math.round(fl)) {
            //: 焦距显示，%1 是实际焦距（如 23mm），%2 是等效 35mm 全画幅的焦距数值
            return qsTr("%1 (等效 %2mm)").arg(String(base)).arg(String(Math.round(Number(panelRoot.focal35Val))))
        }
        return base
    }
    readonly property string gpsText: {
        if (!panelRoot.hasGps) return ""
        const lat = Number(panelRoot.exifMeta.gpsLat).toFixed(5)
        const lon = Number(panelRoot.exifMeta.gpsLon).toFixed(5)
        let out = lat + ", " + lon
        if (panelRoot.exifMeta.gpsAlt !== null && panelRoot.exifMeta.gpsAlt !== undefined) {
            out += " · " + Number(panelRoot.exifMeta.gpsAlt).toFixed(0) + "m"
        }
        return out
    }

    readonly property bool hasExif: panelRoot.hasExifObj && (
        panelRoot.cameraDisplay.length > 0 || panelRoot.lensModel.length > 0
        || panelRoot.hasFNumber || panelRoot.exposureLabel.length > 0
        || panelRoot.hasIso || panelRoot.hasFocal || panelRoot.dateOrig.length > 0
        || panelRoot.software.length > 0 || panelRoot.artist.length > 0
        || panelRoot.copyrightStr.length > 0 || panelRoot.hasGps
        || panelRoot.meteringMode.length > 0 || panelRoot.exposureProgram.length > 0
        || panelRoot.whiteBalance.length > 0 || panelRoot.flashStr.length > 0
    )

    function formatSummary(): string {
        const lines = []
        if (panelRoot.cameraDisplay.length > 0) lines.push(qsTr("相机: %1").arg(String(panelRoot.cameraDisplay)))
        if (panelRoot.lensModel.length > 0) lines.push(qsTr("镜头: %1").arg(String((panelRoot.lensMake.length > 0 && panelRoot.lensModel.toLowerCase().indexOf(panelRoot.lensMake.toLowerCase()) !== 0 ? (panelRoot.lensMake + " ") : "") + panelRoot.lensModel)))
        const tri = []
        if (panelRoot.hasFNumber) tri.push("f/" + Number(panelRoot.fNumberVal))
        if (panelRoot.exposureLabel.length > 0) tri.push(panelRoot.exposureLabel)
        if (panelRoot.hasIso) tri.push("ISO " + String(panelRoot.isoVal))
        if (panelRoot.focalDisplay.length > 0) tri.push(panelRoot.focalDisplay)
        if (panelRoot.hasEv) tri.push((Number(panelRoot.evVal) > 0 ? "+" : "") + Number(panelRoot.evVal).toFixed(1) + " EV")
        //: 复制到剪贴板的 EXIF 摘要里的一行，%1 是光圈 / 快门 / ISO / 焦距等拍摄参数
        if (tri.length > 0) lines.push(qsTr("参数: %1").arg(String(tri.join(" · "))))
        //: 复制到剪贴板的 EXIF 摘要里的一行，%1 是拍摄时间
        if (panelRoot.dateOrig.length > 0) lines.push(qsTr("时间: %1").arg(String(panelRoot.dateOrig)))
        //: 复制到剪贴板的 EXIF 摘要里的一行，%1 是曝光程序（如光圈优先）
        if (panelRoot.exposureProgram.length > 0) lines.push(qsTr("曝光: %1").arg(String(panelRoot.exposureProgram)))
        //: 复制到剪贴板的 EXIF 摘要里的一行，%1 是测光模式
        if (panelRoot.meteringMode.length > 0) lines.push(qsTr("测光: %1").arg(String(panelRoot.meteringMode)))
        if (panelRoot.whiteBalance.length > 0) lines.push(qsTr("白平衡: %1").arg(String(panelRoot.whiteBalance)))
        if (panelRoot.flashStr.length > 0) lines.push(qsTr("闪光灯: %1").arg(String(panelRoot.flashStr)))
        if (panelRoot.colorSpace.length > 0) lines.push(qsTr("色彩空间: %1").arg(String(panelRoot.colorSpace)))
        //: 复制到剪贴板的 EXIF 摘要里的一行，%1 是生成或处理该图片的软件名
        if (panelRoot.software.length > 0) lines.push(qsTr("软件: %1").arg(String(panelRoot.software)))
        if (panelRoot.artist.length > 0) lines.push(qsTr("作者: %1").arg(String(panelRoot.artist)))
        if (panelRoot.copyrightStr.length > 0) lines.push(qsTr("版权: %1").arg(String(panelRoot.copyrightStr)))
        if (panelRoot.gpsText.length > 0) lines.push("GPS: " + panelRoot.gpsText)
        return lines.join("\n")
    }

    function detailRows(): var {
        const rows = []
        if (panelRoot.dateOrig.length > 0) rows.push({ k: qsTr("拍摄时间"), v: panelRoot.dateOrig })
        if (panelRoot.exposureProgram.length > 0) rows.push({ k: qsTr("曝光程序"), v: panelRoot.exposureProgram })
        if (panelRoot.meteringMode.length > 0) rows.push({ k: qsTr("测光模式"), v: panelRoot.meteringMode })
        if (panelRoot.whiteBalance.length > 0) rows.push({ k: qsTr("白平衡"), v: panelRoot.whiteBalance })
        if (panelRoot.flashStr.length > 0) rows.push({ k: qsTr("闪光灯"), v: panelRoot.flashStr })
        if (panelRoot.colorSpace.length > 0) rows.push({ k: qsTr("色彩空间"), v: panelRoot.colorSpace })
        //: EXIF 明细里的字段名，指生成或处理该图片的软件
        if (panelRoot.software.length > 0) rows.push({ k: qsTr("软件"), v: panelRoot.software })
        if (panelRoot.artist.length > 0) rows.push({ k: qsTr("作者"), v: panelRoot.artist })
        if (panelRoot.copyrightStr.length > 0) rows.push({ k: qsTr("版权"), v: panelRoot.copyrightStr })
        return rows
    }

    Layout.fillWidth: true
    Layout.minimumWidth: 0
    spacing: 8

    RowLayout {
        Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 6
        MText {
            Layout.fillWidth: true; Layout.minimumWidth: 0; elideRight: true
            text: qsTr("拍摄参数")
            color: Theme.textSecondary; fontSize: Theme.fontSizeXs; fontWeight: Theme.weightEmphasis
        }
        MButton {
            text: qsTr("复制"); compact: true; pill: true; variant: "ghost"
            onClicked: OrganizeController.copyTextToClipboard(panelRoot.formatSummary(), qsTr("EXIF 参数"))
        }
    }

    // 机身 / 镜头胶囊（点击反查 CAMERA= / LENS=）
    Flow {
        visible: panelRoot.cameraDisplay.length > 0 || panelRoot.lensModel.length > 0
        Layout.fillWidth: true; spacing: 4
        MPill {
            visible: panelRoot.cameraDisplay.length > 0
            label: panelRoot.cameraDisplay
            active: true
            onClicked: LibraryController.setSearchQuery("CAMERA=" + (panelRoot.modelStr.length > 0 ? panelRoot.modelStr : panelRoot.makeStr))
        }
        MPill {
            visible: panelRoot.lensModel.length > 0
            label: panelRoot.lensModel
            onClicked: LibraryController.setSearchQuery("LENS=" + panelRoot.lensModel)
        }
    }

    // 曝光核心参数条（点击按 APERTURE= / SHUTTER= / ISO= / FOCAL= 反查）
    Flow {
        visible: panelRoot.hasFNumber || panelRoot.exposureLabel.length > 0 || panelRoot.hasIso || panelRoot.hasFocal || panelRoot.hasEv
        Layout.fillWidth: true; spacing: 4
        MPill {
            visible: panelRoot.hasFNumber
            label: panelRoot.hasFNumber ? ("f/" + Number(panelRoot.fNumberVal)) : ""
            monospace: true
            onClicked: if (panelRoot.hasFNumber) LibraryController.setSearchQuery("APERTURE=" + String(panelRoot.fNumberVal))
        }
        MPill {
            visible: panelRoot.exposureLabel.length > 0
            label: panelRoot.exposureLabel
            monospace: true
            onClicked: if (panelRoot.exposureLabel.length > 0) LibraryController.setSearchQuery("SHUTTER=" + panelRoot.exposureLabel.replace(/s$/i, ""))
        }
        MPill {
            visible: panelRoot.hasIso
            label: panelRoot.hasIso ? ("ISO " + String(panelRoot.isoVal)) : ""
            monospace: true
            onClicked: if (panelRoot.hasIso) LibraryController.setSearchQuery("ISO=" + String(panelRoot.isoVal))
        }
        MPill {
            visible: panelRoot.hasFocal
            label: panelRoot.focalDisplay
            monospace: true
            onClicked: if (panelRoot.hasFocal) LibraryController.setSearchQuery("FOCAL=" + String(panelRoot.focalVal))
        }
        MPill {
            visible: panelRoot.hasEv
            interactive: false
            monospace: true
            label: panelRoot.hasEv ? ((Number(panelRoot.evVal) > 0 ? "+" : "") + Number(panelRoot.evVal).toFixed(1) + " EV") : ""
        }
    }

    // 扩展 EXIF 键值明细
    ColumnLayout {
        id: extraExifCol
        readonly property var rows: panelRoot.detailRows()
        visible: extraExifCol.rows.length > 0 || panelRoot.hasGps
        Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 5

        Repeater {
            model: extraExifCol.rows
            delegate: RowLayout {
                id: rItem
                required property var modelData
                Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 6
                MText {
                    Layout.preferredWidth: Theme.inspectorKeyWidth; Layout.minimumWidth: Theme.inspectorKeyWidth; Layout.alignment: Qt.AlignTop
                    text: String(rItem.modelData.k)
                    color: Theme.textMuted; fontSize: Theme.fontSizeXs
                }
                TextEdit {
                    Layout.fillWidth: true; Layout.minimumWidth: 0; Layout.preferredWidth: 0; Layout.alignment: Qt.AlignTop
                    readOnly: true; selectByMouse: true; wrapMode: TextEdit.WrapAtWordBoundaryOrAnywhere
                    text: String(rItem.modelData.v)
                    color: Theme.textSecondary; selectionColor: Theme.textSelectionBg; selectedTextColor: Theme.textSelectionFg
                    font.family: Theme.fontMono; font.pixelSize: Theme.fontSizeXs; font.weight: Theme.weightRegular; font.hintingPreference: Font.PreferNoHinting; clip: true
                }
            }
        }

        RowLayout {
            visible: panelRoot.hasGps
            Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 6
            MText {
                Layout.preferredWidth: Theme.inspectorKeyWidth; Layout.minimumWidth: Theme.inspectorKeyWidth
                text: qsTr("GPS 坐标")
                color: Theme.textMuted; fontSize: Theme.fontSizeXs
            }
            TextEdit {
                Layout.fillWidth: true; Layout.minimumWidth: 0; Layout.preferredWidth: 0
                readOnly: true; selectByMouse: true
                text: panelRoot.gpsText
                color: Theme.textSecondary; selectionColor: Theme.textSelectionBg; selectedTextColor: Theme.textSelectionFg
                font.family: Theme.fontMono; font.pixelSize: Theme.fontSizeXs; font.weight: Theme.weightRegular; font.hintingPreference: Font.PreferNoHinting; clip: true
            }
            MButton {
                text: qsTr("复制"); compact: true; pill: true; variant: "ghost"
                onClicked: OrganizeController.copyTextToClipboard(
                    Number(panelRoot.exifMeta.gpsLat).toFixed(6) + ", " + Number(panelRoot.exifMeta.gpsLon).toFixed(6),
                    qsTr("GPS 坐标")
                )
            }
        }
    }
}
