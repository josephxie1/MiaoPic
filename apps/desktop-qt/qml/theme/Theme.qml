// Theme.qml — Atelier 极境画室双主题设计系统（明室画廊 Daylight Gallery / 暗室画廊 Obsidian Darkroom）
pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import MiaoPic

QtObject {
    id: theme

    // 主题模式："light"（明室画廊）| "dark"（暗室画廊）| "system"（跟随系统）
    readonly property string themeMode: AppShellController.themeMode
    readonly property bool isDark: AppShellController.isDarkTheme
    readonly property bool windowGlassActive: AppShellController.windowGlassActive
    readonly property bool boardWindowGlassActive: AppShellController.boardWindowGlassActive
    readonly property string motionMode: AppShellController.motionMode
    readonly property bool reducedMotion: AppShellController.reducedMotion

    function motion(ms: int): int {
        return theme.reducedMotion ? 0 : ms
    }

    function toggleTheme(): void {
        AppShellController.toggleTheme()
    }

    function setThemeMode(mode: string): void {
        AppShellController.themeMode = mode
    }

    // ═══════════════════════ 1. 建筑级中性表面层级（零偏色，保证摄影/设计审图色准） ═══════════════════════
    // 浅色：画布 #F5F5F7（明润微灰） > 侧栏 #ECECEF（轻退一阶） < 卡片 #FFFFFF（轻浮一阶）
    // 深色：侧栏 #0C0C0E（深沉退后） < 画布 #111113（中性暗房） < 卡片 #18181B（微光浮起）
    readonly property color bgStage:          isDark ? "#08080A" : "#E4E4E8"
    readonly property color bgCanvas:         isDark ? "#111113" : "#F5F5F7"
    readonly property color bgSidebar:        isDark ? "#0C0C0E" : "#ECECEF"
    readonly property color bgCard:           isDark ? "#18181B" : "#FFFFFF"
    readonly property color bgCardHover:      isDark ? "#1F1F23" : "#FFFFFF"
    readonly property color bgCardMedia:      isDark ? "#141417" : "#EAEAEF"
    readonly property color bgHudSolid:       isDark ? "#16161A" : "#FAFAFC"
    readonly property color bgSurfaceSubtle:  isDark ? "#0BFFFFFF" : "#08121218"

    // ═══════════════════════ 2. 整窗系统级玻璃底色 + 高穿透磨砂着色层 ═══════════════════════
    // 整窗背景在 Windows 系统 Acrylic 高斯模糊（σ≈30px / 核直径≈60px）之上叠加纯净中性着色层：
    // - 主画布：浅色 46% 不透明 (#75F5F5F7，54% 透明) / 深色 42% 不透明 (#6B111113，58% 透明)
    // - 左侧栏 & 顶栏：浅色 52% 不透明 (#85ECECF0 / #85F5F5F7，48% 透明) / 深色 48% 不透明 (#7A0C0C0F / #7A111113，52% 透明)
    readonly property color bgCanvasGlass:    isDark ? "#6B111113" : "#75F5F5F7"
    readonly property color bgSidebarGlass:   isDark ? "#7A0C0C0F" : "#85ECECF0"
    readonly property color bgCanvasSurface:  windowGlassActive ? bgCanvasGlass : bgCanvas
    readonly property color bgSidebarSurface: windowGlassActive ? bgSidebarGlass : bgSidebar
    readonly property color bgBoardDetachedSurface: boardWindowGlassActive ? bgCanvasGlass : bgCanvas

    readonly property color glassHeader:      isDark
        ? (windowGlassActive ? "#8A111113" : "#EB111113")
        : (windowGlassActive ? "#94F5F5F7" : "#F0F5F5F7")
    // 通栏顶栏下方存在文件夹图标/缩略图时的自适应亚克力着色（适度提高实体度兼顾文字与图标锐利度）
    readonly property color glassHeaderContent: isDark
        ? (windowGlassActive ? "#5C111113" : "#AB111113")
        : (windowGlassActive ? "#66FFFFFF" : "#B8FFFFFF")
    readonly property real glassHeaderContentBackdropOpacity: windowGlassActive ? 0.52 : 1.0
    // 右侧详情抽屉：清晰稳重的亚克力面层（深 82% / 浅 85%）
    readonly property color glassDrawer:      isDark
        ? (windowGlassActive ? "#D1141418" : "#F2141418")
        : (windowGlassActive ? "#D9F8F8FA" : "#F5F8F8FA")
    // AI 助手对话窗口：高可读性长文本亚克力面层（深 86% / 浅 89%），隔绝底层彩色缩略图干扰
    readonly property color glassAiPanel:     isDark
        ? (windowGlassActive ? "#DB15151A" : "#F5141418")
        : (windowGlassActive ? "#E3FAFAFC" : "#F7FAFAFC")
    // 悬浮 Dock 与工具条胶囊：通透干净的 ~10px 亚克力（深 74% / 浅 78%）
    readonly property color glassHud:         isDark
        ? (windowGlassActive ? "#BD18181E" : "#EB18181E")
        : (windowGlassActive ? "#C7FAFAFC" : "#F0FAFAFC")
    // 设置窗口与模态弹窗：高可读性密集文本亚克力面层（深 91% / 浅 93%）
    readonly property color glassModal:       isDark
        ? (windowGlassActive ? "#E816161B" : "#F716161B")
        : (windowGlassActive ? "#EDF9F9FB" : "#FAF9F9FB")
    // 弹出浮层与右键菜单（深 88% / 浅 90%）
    readonly property color glassPopover:     isDark
        ? (windowGlassActive ? "#E018181E" : "#F519191E")
        : (windowGlassActive ? "#E6FFFFFF" : "#F7FFFFFF")
    readonly property color glassBadge:       isDark ? "#C80D0D11" : "#E8FFFFFF"
    // AI 助手回复消息气泡与内嵌面板卡片底色（在亚克力底板上形成清晰阅读层）
    readonly property color bgChatAssistant:  isDark ? "#14FFFFFF" : "#C8FFFFFF"

    // ═══════════════════════ 3. 交互状态、输入框与发丝描边 ═══════════════════════
    readonly property color bgInput:          isDark ? "#14FFFFFF" : "#0A121218"
    readonly property color bgInputHover:     isDark ? "#1CFFFFFF" : "#10121218"
    readonly property color bgInputFocus:     isDark ? "#241E1E24" : "#FFFFFF"
    readonly property color bgHover:          isDark ? "#14FFFFFF" : "#0E121218"
    readonly property color bgPressed:        isDark ? "#20FFFFFF" : "#17121218"
    readonly property color bgChip:           isDark ? "#12FFFFFF" : "#0B121218"
    readonly property color bgTrack:          isDark ? "#24FFFFFF" : "#1A121218"
    readonly property color sliderTrack:      isDark ? "#2AFFFFFF" : "#22121218"
    readonly property color sliderThumb:      isDark ? "#F4F4F7" : "#FFFFFF"
    readonly property color switchTrackOff:   isDark ? "#26FFFFFF" : "#22121218"
    readonly property color switchTrackOffHover: isDark ? "#38FFFFFF" : "#30121218"
    readonly property color switchKnob:       "#FFFFFF"
    readonly property color bgSegmentPill:    isDark ? "#28FFFFFF" : "#FFFFFF"
    readonly property color highlightPrimaryTop: isDark ? "#33FFFFFF" : "#44FFFFFF"
    readonly property color bgModalFallback:  isDark ? "#F7151519" : "#FCF9F9FB"
    readonly property color bgModalSidebar:   isDark ? "#5909090B" : "#66E6E6EB"
    readonly property color bgDropOverlay:    isDark ? "#CC121216" : "#E6F4F4F7"
    readonly property color cropMaskScrim:    "#9E000000"
    readonly property real  disabledOpacity:  0.40

    readonly property color borderSubtle:     isDark ? "#12FFFFFF" : "#11121218"
    readonly property color borderHud:        isDark ? "#24FFFFFF" : "#1B121218"
    readonly property color borderCard:       isDark ? "#13FFFFFF" : "#0F121218"
    readonly property color borderStrong:     isDark ? "#33FFFFFF" : "#29121218"
    readonly property color highlightTop:     isDark ? "#2EFFFFFF" : "#F2FFFFFF"
    readonly property color highlightBottom:  isDark ? "#0EFFFFFF" : "#38FFFFFF"
    readonly property color shadowContactColor: isDark ? "#28000000" : "#07101018"
    readonly property color shadowHudColor:   isDark ? "#38000000" : "#0B101018"
    readonly property color shadowCardColor:  isDark ? "#14000000" : "#05101018"
    readonly property color shadowCardHover:  isDark ? "#26000000" : "#0C101018"

    // ═══════════════════════ 4. 四级精密排版对比度层级（WCAG AA 对齐） ═══════════════════════
    readonly property color textPrimary:      isDark ? "#F5F5F7" : "#121216"
    readonly property color textEmphasis:     isDark ? "#EAEAEF" : "#1C1C22"
    readonly property color textBody:         isDark ? (windowGlassActive ? "#E2E2EA" : "#D4D4DC") : (windowGlassActive ? "#1E1E26" : "#2E2E36")
    readonly property color textSecondary:    isDark ? (windowGlassActive ? "#B8B8C4" : "#9898A6") : (windowGlassActive ? "#3A3A46" : "#585864")
    readonly property color textMuted:        isDark ? (windowGlassActive ? "#9898A6" : "#888896") : (windowGlassActive ? "#525260" : "#666672")

    // ═══════════════════════ 5. 主题强调色系统（4 档预设，明暗双态光学平衡） ═══════════════════════
    readonly property string accentPreset:    AppShellController.accentPreset
    readonly property string iconStyle:       AppShellController.iconStyle
    readonly property color accent: {
        if (accentPreset === "cobalt")  return isDark ? "#4C8DFF" : "#2563EB"
        if (accentPreset === "emerald") return isDark ? "#22C993" : "#059669"
        if (accentPreset === "mono")    return isDark ? "#EAEAEF" : "#18181D"
        return isDark ? "#FF642B" : "#E04A14"
    }
    readonly property color accentHover: {
        if (accentPreset === "cobalt")  return isDark ? "#69A1FF" : "#1D4ED8"
        if (accentPreset === "emerald") return isDark ? "#3AD6A5" : "#047857"
        if (accentPreset === "mono")    return isDark ? "#FFFFFF" : "#0B0B0E"
        return isDark ? "#FF7B4A" : "#C93D0B"
    }
    readonly property color accentPressed: {
        if (accentPreset === "cobalt")  return isDark ? "#3575E6" : "#1E40AF"
        if (accentPreset === "emerald") return isDark ? "#13B07E" : "#065F46"
        if (accentPreset === "mono")    return isDark ? "#D2D2DC" : "#000000"
        return isDark ? "#E6521C" : "#B23307"
    }
    readonly property color accentSoft: {
        if (accentPreset === "cobalt")  return isDark ? "#264C8DFF" : "#182563EB"
        if (accentPreset === "emerald") return isDark ? "#2622C993" : "#18059669"
        if (accentPreset === "mono")    return isDark ? "#22FFFFFF" : "#12121218"
        return isDark ? "#26FF642B" : "#17E04A14"
    }
    readonly property color accentRing: {
        if (accentPreset === "cobalt")  return isDark ? "#664C8DFF" : "#4D2563EB"
        if (accentPreset === "emerald") return isDark ? "#6622C993" : "#4D059669"
        if (accentPreset === "mono")    return isDark ? "#52FFFFFF" : "#38121218"
        return isDark ? "#66FF642B" : "#4DE04A14"
    }
    readonly property color accentText: {
        if (accentPreset === "cobalt")  return isDark ? "#6BA3FF" : "#1D4ED8"
        if (accentPreset === "emerald") return isDark ? "#38D9A9" : "#047857"
        if (accentPreset === "mono")    return isDark ? "#F5F5F7" : "#121216"
        return isDark ? "#FF8254" : "#C93E0C"
    }
    readonly property color textOnAccent:     (accentPreset === "mono" && isDark) ? "#111114" : "#FFFFFF"
    readonly property color textOnDanger:     "#FFFFFF"
    readonly property color textOnStatusOk:   isDark ? "#0B1410" : "#FFFFFF"
    readonly property color focusRingColor:   accentRing
    readonly property int   focusRingWidth:   2
    readonly property color textSelectionBg: {
        if (accentPreset === "cobalt")  return isDark ? "#544C8DFF" : "#382563EB"
        if (accentPreset === "emerald") return isDark ? "#5422C993" : "#38059669"
        if (accentPreset === "mono")    return isDark ? "#45FFFFFF" : "#2E121218"
        return isDark ? "#54FF642B" : "#38E04A14"
    }
    readonly property color textSelectionFg:  textPrimary
    readonly property color statusOk:         isDark ? "#34D399" : "#10B981"
    readonly property color statusOkSoft:     isDark ? "#2234D399" : "#1610B981"
    readonly property color statusOkRing:     isDark ? "#5234D399" : "#4210B981"
    readonly property color statusOkText:     isDark ? "#34D399" : "#047857"
    readonly property color statusBusy:       isDark ? "#F59E0B" : "#D97706"
    readonly property color statusBusySoft:   isDark ? "#22F59E0B" : "#16D97706"
    readonly property color statusBusyRing:   isDark ? "#54F59E0B" : "#45D97706"
    readonly property color statusError:      isDark ? "#F87171" : "#DC2626"
    readonly property color dangerSoft:       isDark ? "#22F87171" : "#14DC2626"
    readonly property color dangerHover:      isDark ? "#36F87171" : "#22DC2626"
    readonly property color dangerPressed:    isDark ? "#4AF87171" : "#30DC2626"
    readonly property color dangerRing:       isDark ? "#5CF87171" : "#48DC2626"
    readonly property color starActive:       accent
    readonly property color syntaxText:       isDark ? "#38BDF8" : "#0369A1"

    // 文件夹统一预设色板（菜单快捷 8 色与完整 12 色单一真相源）
    readonly property var folderQuickSwatches: [
        { name: qsTr("珊瑚红"), hex: "#E55B5B" }, { name: qsTr("琥珀橙"), hex: "#E88B38" },
        { name: qsTr("暖金黄"), hex: "#DCA82B" }, { name: qsTr("翡翠绿"), hex: "#34A86C" },
        { name: qsTr("青碧蓝"), hex: "#26A6A6" }, { name: qsTr("晴空蓝"), hex: "#3B82F6" },
        { name: qsTr("靛罗紫"), hex: "#7C5CE6" }, { name: qsTr("樱花粉"), hex: "#D9569B" }
    ]
    readonly property var folderColorPresets: [
        { name: qsTr("珊瑚红"), hex: "#E55B5B" }, { name: qsTr("暖砖红"), hex: "#D9534F" },
        { name: qsTr("琥珀橙"), hex: "#E88B38" }, { name: qsTr("暖金黄"), hex: "#DCA82B" },
        { name: qsTr("橄榄绿"), hex: "#7FA63E" }, { name: qsTr("翡翠绿"), hex: "#34A86C" },
        { name: qsTr("青碧蓝"), hex: "#26A6A6" }, { name: qsTr("晴空蓝"), hex: "#3B82F6" },
        { name: qsTr("钴海蓝"), hex: "#4E78E8" }, { name: qsTr("靛罗紫"), hex: "#7C5CE6" },
        { name: qsTr("樱花粉"), hex: "#D9569B" }, { name: qsTr("石墨灰"), hex: "#7E8392" }
    ]

    // 业务语义别名
    readonly property color bgChrome:         bgHudSolid
    readonly property color bgPopover:        isDark ? "#F718181D" : "#FCFFFFFF"
    readonly property color bgElevated:       bgCard
    readonly property color bgActive:         accentSoft
    readonly property color borderDivider:    borderSubtle
    readonly property color selectionFill:    accentSoft
    readonly property color overlayScrim:     isDark ? "#BA050508" : "#66121218"
    readonly property color closeHover:       "#DC2626"

    // 全屏灯箱四态背景与透明棋盘格
    readonly property color lightboxBgDark:   "#0C0C0E"
    readonly property color lightboxBgMid:    "#808080"
    readonly property color lightboxBgLight:  "#F5F5F7"
    readonly property color lightboxCheckerA: isDark ? "#1B1B20" : "#DDDDE2"
    readonly property color lightboxCheckerB: isDark ? "#26262C" : "#ECECF0"

    readonly property var placeholderPalette: isDark
        ? ["#232329", "#2D2D35", "#383842", "#464652", "#565664", "#686878", "#7C7C8E", "#9292A4"]
        : ["#DDDDE2", "#D0D0D8", "#C1C1CC", "#B1B1BE", "#9F9FAE", "#8D8D9E", "#79798A", "#656576"]

    // ═══════════════════════ 6. 字体与精密字阶 ═══════════════════════
    readonly property string fontFamilyUI:    AppShellController.uiFontFamily
    readonly property string fontSans:        fontFamilyUI
    readonly property string fontMono:        AppShellController.monoFontFamily
    readonly property string fontFamily:      fontFamilyUI
    readonly property string monoFamily:      fontMono

    readonly property int fontSize2xs:        11
    readonly property int fontSizeXs:         12
    readonly property int fontSizeSm:         13
    readonly property int fontSizeMd:         14
    readonly property int fontSizeLg:         16
    readonly property int fontSizeXl:         19

    readonly property int weightRegular:      Font.Normal
    readonly property int weightMedium:       Font.Medium
    readonly property int weightEmphasis:     Font.DemiBold

    // ═══════════════════════ 7. 统一圆角与建筑网格尺寸 ═══════════════════════
    readonly property int radiusXs:           6
    readonly property int radiusSm:           8
    readonly property int radiusCard:         12
    readonly property int radiusHud:          16
    readonly property int radiusSearch:       17
    readonly property int radiusInspector:    16
    readonly property int radiusDock:         21
    readonly property int radiusMd:           radiusCard

    // 单侧栏一体化架构（取消 52px 冗余双导轨，将空间完整归还画廊）
    readonly property int drawerWidth:        228
    readonly property int topHudHeight:       52
    readonly property int dockHeight:         42
    readonly property int inspectorWidth:     316
    readonly property int galleryTopSafe:     64
    readonly property int galleryBottomSafe:  76

    readonly property int controlHeight:      32
    readonly property int controlHeightSm:    26
    readonly property int modalFooterHeight:  44
    readonly property int inspectorKeyWidth:  64
    readonly property int formLabelWidth:     72
    readonly property int modalWidthSm:       420
    readonly property int modalWidthMd:       540
    readonly property int modalWidthLg:       720
    readonly property int modalWidthXl:       820

    readonly property int spacingXs:          4
    readonly property int spacingSm:          8
    readonly property int spacingMd:          12
    readonly property int spacingLg:          16
    readonly property int spacingXl:          24

    // ═══════════════════════ 8. 统一 Fluent 亚克力光学与自然动效编排参数（遵循系统减弱动效） ═══════════════════════
    // 全站所有模糊表面统一为纯净 ~10px 等效高斯柔焦（64px 核直径 × 1.0 满级消高频重影 × 0.20 温和延展 @ 0.5× 采样），
    // 配合 Luminosity 亮度均衡，零噪点、零油腻脏感。
    readonly property int  glassBlurMax:              64
    readonly property real glassBlurStrength:         1.0
    readonly property real glassBlurMultiplier:       0.20
    readonly property real glassCaptureScale:         0.5
    readonly property real glassCapturePadding:       20.0
    // 兼容既有命名：顶栏与 Dock 共享同一套纯净亚克力光学参数，不再单独降采样 0.35× / 过度拉伸核步长
    readonly property int  glassChromeBlurMax:        glassBlurMax
    readonly property real glassChromeBlurStrength:   glassBlurStrength
    readonly property real glassChromeBlurMultiplier: glassBlurMultiplier
    readonly property real glassChromeCaptureScale:   glassCaptureScale
    // 关闭 MultiEffect 粗暴增饱和，色彩保鲜由 glass_acrylic.frag 配合 Luminosity 均衡统一控制
    readonly property real glassSaturation:           0.0
    readonly property real glassVibrancy:             isDark ? 1.06 : 1.04
    readonly property real glassLuminosity:           isDark ? 0.56 : 0.60
    readonly property real glassHeaderLuminosity:     isDark ? 0.48 : 0.52
    readonly property real glassDrawerLuminosity:     isDark ? 0.66 : 0.68
    readonly property real glassAiLuminosity:         isDark ? 0.72 : 0.74
    readonly property real glassPopoverLuminosity:    isDark ? 0.68 : 0.70
    readonly property real glassModalLuminosity:      isDark ? 0.76 : 0.78
    // 文件夹前袋 8px 纯净亚克力柔焦（0.5× 采样下 blurMax=24 等效屏幕 8px 可分离高斯金字塔，彻底消除格子伪影）
    readonly property int  folderGlassBlurMax:        48
    readonly property real folderGlassBlurStrength:   1.0
    readonly property real folderGlassBlurMultiplier: 0.16
    readonly property real folderGlassLuminosity:     isDark ? 0.44 : 0.48

    readonly property int animInstant:        motion(90)
    readonly property int animExit:           motion(115)
    readonly property int animMicro:          motion(130)
    readonly property int animFast:           motion(185)
    readonly property int animModal:          motion(210)
    readonly property int animNormal:         motion(240)
    readonly property int animPulse:          520
}
