// MStarRatingRow.qml — Atelier 交互式 5 星评分行（悬停级联预览 + 点击微弹反馈）
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import MiaoPic

RowLayout {
    id: starsRoot

    property int rating: 0
    property bool interactive: true
    property int buttonSize: 24
    property int iconSize: 16
    property bool useGlyphText: false
    property int glyphFontSize: Theme.fontSizeMd
    property string tooltipPrefix: ""
    //: 星级按钮悬停提示的后缀，前面直接拼星数（如「3 星」）；开头的空格是数字和后缀之间的间隔
    property string tooltipSuffix: qsTr(" 星")
    property bool showTooltip: true
    property int hoveredStar: 0

    signal starClicked(int stars)

    spacing: 2

    Repeater {
        model: 5
        delegate: MIconButton {
            id: starBtn
            required property int index
            readonly property int starValue: starBtn.index + 1
            readonly property bool previewLit: starsRoot.interactive && starsRoot.hoveredStar > 0 && starBtn.starValue <= starsRoot.hoveredStar
            readonly property bool lit: starBtn.starValue <= starsRoot.rating
            readonly property bool filledVisual: starBtn.previewLit || (starsRoot.hoveredStar === 0 && starBtn.lit)

            buttonSize: starsRoot.buttonSize
            iconSize: starsRoot.iconSize
            circular: true
            enabled: starsRoot.interactive
            tooltipText: starsRoot.showTooltip ? (starsRoot.tooltipPrefix + starBtn.starValue + starsRoot.tooltipSuffix) : ""

            onHoveredChanged: {
                if (hovered) starsRoot.hoveredStar = starBtn.starValue
                else if (starsRoot.hoveredStar === starBtn.starValue) starsRoot.hoveredStar = 0
            }
            onClicked: {
                popAnim.restart()
                starsRoot.starClicked(starBtn.starValue)
            }

            SequentialAnimation {
                id: popAnim
                NumberAnimation { target: starVisual; property: "scale"; to: 1.14; duration: Theme.animInstant; easing.type: Easing.OutCubic }
                NumberAnimation { target: starVisual; property: "scale"; to: 1.0; duration: Theme.animMicro; easing.type: Easing.OutCubic }
            }

            contentItem: Item {
                id: starVisual
                transformOrigin: Item.Center

                MIcon {
                    visible: !starsRoot.useGlyphText
                    anchors.centerIn: parent
                    name: starBtn.filledVisual ? "star-filled" : "star"
                    size: starsRoot.iconSize
                    forceMonochrome: !starBtn.filledVisual
                    color: starBtn.previewLit
                        ? Theme.accentHover
                        : (starBtn.lit ? Theme.starActive : Theme.textMuted)
                }

                MText {
                    visible: starsRoot.useGlyphText
                    anchors.centerIn: parent
                    text: (starBtn.filledVisual || (starsRoot.rating === 0 && starsRoot.tooltipPrefix.length > 0)) ? "★" : "☆"
                    color: starBtn.filledVisual ? Theme.starActive : Theme.textMuted
                    fontSize: starsRoot.glyphFontSize
                }
            }
        }
    }
}
