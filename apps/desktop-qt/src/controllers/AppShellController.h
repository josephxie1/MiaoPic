#pragma once

#include <QObject>
#include <QPointer>
#include <QQmlEngine>
#include <QQuickWindow>
#include <QRect>
#include <QScreen>
#include <QSize>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

#include <optional>

#include "controllers/ControllerCommon.h"
#include "platform/DisplayTierProbe.h"
#include "platform/FramelessWindowHelper.h"
#include "platform/SystemTrayHelper.h"
#include "platform/UiLanguage.h"

namespace miaopic {

/// 主界面外壳状态与持久化控制器（Step 1.1 QML 单例）。
///
/// 负责：
/// - 左侧栏宽度（180~360px）与折叠状态持久化；
/// - 底部悬浮 Dock 钉住状态、Alt 呼出态、右侧检查器开关、视图模式与星标切换；
/// - 全局点击外部自动退出文本编辑态（Omni-Bar 失焦）；
/// - Windows 原生无边框窗口控制与 Snap Layout 热区同步；
/// - Toast 通知与已加载字体族信息暴露。
class AppShellController : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(double sidebarWidth READ sidebarWidth WRITE setSidebarWidth NOTIFY sidebarChanged)
    Q_PROPERTY(bool sidebarCollapsed READ sidebarCollapsed WRITE setSidebarCollapsed NOTIFY sidebarChanged)
    Q_PROPERTY(bool dockPinned READ dockPinned WRITE setDockPinned NOTIFY dockPinnedChanged)
    Q_PROPERTY(bool inspectorOpen READ inspectorOpen WRITE setInspectorOpen NOTIFY inspectorOpenChanged)
    Q_PROPERTY(bool inspectorPinned READ inspectorPinned WRITE setInspectorPinned NOTIFY inspectorPinnedChanged)
    Q_PROPERTY(bool showCardMeta READ showCardMeta WRITE setShowCardMeta NOTIFY showCardMetaChanged)
    Q_PROPERTY(bool showSubfolderContents READ showSubfolderContents WRITE setShowSubfolderContents NOTIFY showSubfolderContentsChanged)
    Q_PROPERTY(int folderIconSize READ folderIconSize WRITE setFolderIconSize NOTIFY folderIconSizeChanged)
    Q_PROPERTY(bool hueExplorerOpen READ hueExplorerOpen WRITE setHueExplorerOpen NOTIFY hueExplorerOpenChanged)
    Q_PROPERTY(bool filterBarOpen READ filterBarOpen WRITE setFilterBarOpen NOTIFY filterBarOpenChanged)
    Q_PROPERTY(QString accentPreset READ accentPreset WRITE setAccentPreset NOTIFY accentPresetChanged)
    Q_PROPERTY(QString iconStyle READ iconStyle WRITE setIconStyle NOTIFY iconStyleChanged)
    Q_PROPERTY(bool glassBlurEnabled READ glassBlurEnabled WRITE setGlassBlurEnabled NOTIFY glassBlurEnabledChanged)
    Q_PROPERTY(QString motionMode READ motionMode WRITE setMotionMode NOTIFY motionModeChanged)
    Q_PROPERTY(bool reducedMotion READ reducedMotion NOTIFY motionModeChanged)
    Q_PROPERTY(bool windowGlassActive READ windowGlassActive NOTIFY windowGlassActiveChanged)
    Q_PROPERTY(bool boardWindowGlassActive READ boardWindowGlassActive NOTIFY boardWindowGlassActiveChanged)
    Q_PROPERTY(QString lightboxDefaultBg READ lightboxDefaultBg WRITE setLightboxDefaultBg NOTIFY lightboxDefaultBgChanged)
    Q_PROPERTY(int slideshowIntervalSec READ slideshowIntervalSec WRITE setSlideshowIntervalSec NOTIFY slideshowIntervalSecChanged)
    Q_PROPERTY(QString thumbMode READ thumbMode WRITE setThumbMode NOTIFY thumbConfigChanged)
    Q_PROPERTY(int thumbBucket READ thumbBucket WRITE setThumbBucket NOTIFY thumbConfigChanged)
    Q_PROPERTY(QString thumbGenMode READ thumbGenMode WRITE setThumbGenMode NOTIFY thumbConfigChanged)
    Q_PROPERTY(QString displayTier READ displayTier NOTIFY displayProfileChanged)
    Q_PROPERTY(int displayTierCode READ displayTierCode NOTIFY displayProfileChanged)
    Q_PROPERTY(QString displayProbeSummary READ displayProbeSummary NOTIFY displayProfileChanged)
    Q_PROPERTY(int autoRecommendedThumbBucket READ autoRecommendedThumbBucket NOTIFY displayProfileChanged)
    Q_PROPERTY(int recommendedThumbBucket READ recommendedThumbBucket NOTIFY thumbConfigChanged)
    Q_PROPERTY(int thumbDiskQuotaMb READ thumbDiskQuotaMb WRITE setThumbDiskQuotaMb NOTIFY thumbConfigChanged)
    Q_PROPERTY(bool syncThumbsToLibrary READ syncThumbsToLibrary WRITE setSyncThumbsToLibrary NOTIFY thumbConfigChanged)
    Q_PROPERTY(QString indexedDropPolicy READ indexedDropPolicy WRITE setIndexedDropPolicy NOTIFY indexedDropPolicyChanged)
    Q_PROPERTY(QString themeMode READ themeMode WRITE setThemeMode NOTIFY themeChanged)
    Q_PROPERTY(bool isDarkTheme READ isDarkTheme NOTIFY themeChanged)
    // 界面语言设置：system（跟随系统）或某个可用语言的代码；effectiveUiLanguage 是解析后实际生效的语言。
    // uiLanguageOptions 是本构建带的全部语言 [{ id, label }]，label 为该语言自己的写法；
    // 语言列表来自嵌入的译文资源，新增语言不需要改控制器或 QML。
    Q_PROPERTY(QString uiLanguage READ uiLanguage WRITE setUiLanguage NOTIFY uiLanguageChanged)
    Q_PROPERTY(QString effectiveUiLanguage READ effectiveUiLanguage NOTIFY uiLanguageChanged)
    Q_PROPERTY(QVariantList uiLanguageOptions READ uiLanguageOptions CONSTANT)
    Q_PROPERTY(QString activePage READ activePage WRITE setActivePage NOTIFY activePageChanged)
    Q_PROPERTY(QString activeViewMode READ activeViewMode WRITE setActiveViewMode NOTIFY activeViewModeChanged)
    Q_PROPERTY(int galleryColumns READ galleryColumns WRITE setGalleryColumns NOTIFY galleryColumnsChanged)
    Q_PROPERTY(int activeRating READ activeRating NOTIFY activeRatingChanged)
    Q_PROPERTY(bool windowMaximized READ windowMaximized NOTIFY windowStateChanged)
    Q_PROPERTY(double windowDpr READ windowDpr NOTIFY windowDprChanged)
    Q_PROPERTY(int defaultWindowWidth READ defaultWindowWidth CONSTANT)
    Q_PROPERTY(int defaultWindowHeight READ defaultWindowHeight CONSTANT)
    Q_PROPERTY(bool maxButtonHovered READ maxButtonHovered NOTIFY maxButtonHoveredChanged)
    Q_PROPERTY(QString uiFontFamily READ uiFontFamily CONSTANT)
    Q_PROPERTY(QString monoFontFamily READ monoFontFamily CONSTANT)
    Q_PROPERTY(QString textEngineSummary READ textEngineSummary NOTIFY textEngineSummaryChanged)
    Q_PROPERTY(QString toastText READ toastText NOTIFY toastChanged)
    Q_PROPERTY(QString toastTone READ toastTone NOTIFY toastChanged)
    Q_PROPERTY(QString toastTarget READ toastTarget NOTIFY toastChanged)
    Q_PROPERTY(int toastSeq READ toastSeq NOTIFY toastChanged)
    Q_PROPERTY(QString dockNoticeText READ dockNoticeText NOTIFY dockNoticeChanged)
    Q_PROPERTY(int dockNoticeSeq READ dockNoticeSeq NOTIFY dockNoticeChanged)
    Q_PROPERTY(bool galleryFastScrolling READ galleryFastScrolling WRITE setGalleryFastScrolling NOTIFY galleryFastScrollingChanged)
    Q_PROPERTY(QVariantMap shortcutOverrides READ shortcutOverrides NOTIFY shortcutOverridesChanged)
    Q_PROPERTY(int shortcutRevision READ shortcutRevision NOTIFY shortcutOverridesChanged)
    Q_PROPERTY(bool shortcutRecording READ shortcutRecording WRITE setShortcutRecording NOTIFY shortcutRecordingChanged)
    Q_PROPERTY(bool boardDetached READ boardDetached WRITE setBoardDetached NOTIFY boardWindowChanged)
    Q_PROPERTY(bool boardWindowAlwaysOnTop READ boardWindowAlwaysOnTop WRITE setBoardWindowAlwaysOnTop NOTIFY boardWindowChanged)
    Q_PROPERTY(bool boardWindowMaximized READ boardWindowMaximized NOTIFY boardWindowStateChanged)
    Q_PROPERTY(bool boardWindowMaxHovered READ boardWindowMaxHovered NOTIFY boardWindowMaxHoveredChanged)
    Q_PROPERTY(double boardWindowDpr READ boardWindowDpr NOTIFY boardWindowDprChanged)
    Q_PROPERTY(bool closeToTray READ closeToTray WRITE setCloseToTray NOTIFY closeToTrayChanged)
    Q_PROPERTY(bool traySupported READ traySupported NOTIFY trayStateChanged)
    Q_PROPERTY(bool trayActive READ trayActive NOTIFY trayStateChanged)
    Q_PROPERTY(bool hiddenInTray READ hiddenInTray NOTIFY hiddenInTrayChanged)

public:
    static constexpr double kMinSidebarWidth = 168.0;
    static constexpr double kMaxSidebarWidth = 360.0;
    static constexpr double kDefaultSidebarWidth = 216.0;
    static constexpr int kMinGalleryColumns = 2;
    static constexpr int kMaxGalleryColumns = 12;
    static constexpr int kMinFolderIconSize = 120;
    static constexpr int kMaxFolderIconSize = 328;
    static constexpr int kDefaultFolderIconSize = 184;
    static constexpr int kMinBoardWindowWidth = 640;
    static constexpr int kMinBoardWindowHeight = 440;
    static constexpr int kDefaultBoardWindowWidth = 1120;
    static constexpr int kDefaultBoardWindowHeight = 740;

    explicit AppShellController(QObject* parent);
    ~AppShellController() override;

    MIAOPIC_QML_SINGLETON(AppShellController);

    /// 初始化配置目录并恢复持久化 UI 状态。
    void initialize(const QString& customConfigDir = QString());

    /// 绑定顶层窗口并启用 Windows 原生无边框 + DWM 阴影 + Snap Layout。
    void attachWindow(QQuickWindow* window);

    void setFontFamilies(const QString& uiFamily, const QString& monoFamily,
                         bool usingBundledFont = false,
                         const QString& bundledFontFile = QString());

    void setSidebarWidth(double width);
    void setSidebarCollapsed(bool v) { setPersisted(m_sidebarCollapsed, v, &AppShellController::sidebarChanged); }
    void setDockPinned(bool v) { setPersisted(m_dockPinned, v, &AppShellController::dockPinnedChanged); }
    void setInspectorOpen(bool v) { PropUtil::setAndEmit(m_inspectorOpen, v, this, &AppShellController::inspectorOpenChanged); }
    void setInspectorPinned(bool v) { setPersisted(m_inspectorPinned, v, &AppShellController::inspectorPinnedChanged); }
    void setShowCardMeta(bool v) { setPersisted(m_showCardMeta, v, &AppShellController::showCardMetaChanged); }
    void setShowSubfolderContents(bool v) { setPersisted(m_showSubfolderContents, v, &AppShellController::showSubfolderContentsChanged); }
    void setFolderIconSize(int px) {
        setPersisted(m_folderIconSize, std::clamp(px, kMinFolderIconSize, kMaxFolderIconSize),
                     &AppShellController::folderIconSizeChanged);
    }
    void setHueExplorerOpen(bool v) { PropUtil::setAndEmit(m_hueExplorerOpen, v, this, &AppShellController::hueExplorerOpenChanged); }
    void setFilterBarOpen(bool v) { PropUtil::setAndEmit(m_filterBarOpen, v, this, &AppShellController::filterBarOpenChanged); }
    void setAccentPreset(const QString& preset);
    void setIconStyle(const QString& style);
    void setGlassBlurEnabled(bool v);
    void setMotionMode(const QString& mode);
    void setGalleryFastScrolling(bool v) { PropUtil::setAndEmit(m_galleryFastScrolling, v, this, &AppShellController::galleryFastScrollingChanged); }
    void setShortcutRecording(bool v);
    void setLightboxDefaultBg(const QString& bg);
    void setSlideshowIntervalSec(int s) { setPersisted(m_slideshowIntervalSec, std::clamp(s, 2, 30), &AppShellController::slideshowIntervalSecChanged); }
    void setThumbMode(const QString& mode);
    void setThumbBucket(int bucket);
    void setThumbGenMode(const QString& mode);
    void setThumbDiskQuotaMb(int mb) { setPersisted(m_thumbDiskQuotaMb, std::clamp(mb, 512, 65536), &AppShellController::thumbConfigChanged); }
    void setSyncThumbsToLibrary(bool v) { setPersisted(m_syncThumbsToLibrary, v, &AppShellController::thumbConfigChanged); }
    void setIndexedDropPolicy(const QString& policy);
    void refreshDisplayProfile();
    void setThemeMode(const QString& mode);
    void setUiLanguage(const QString& language);
    void setActivePage(const QString& page);
    void setActiveViewMode(const QString& mode);
    void setGalleryColumns(int c) { setPersisted(m_galleryColumns, std::clamp(c, kMinGalleryColumns, kMaxGalleryColumns), &AppShellController::galleryColumnsChanged); }
    void setCloseToTray(bool enabled);
    void setSystemTrayDisabled(bool disabled);
    void setTraySupportOverrideForTest(std::optional<bool> supported);
    void prepareForSystemShutdown();
    void refreshTextEngineSummary();
    /// 界面语言变化后按当前语言重设托盘图标的提示文字。
    void retranslateTray();

    /// 立即落盘当前 UI 状态（供侧栏拖拽松手或测试调用）。
    Q_INVOKABLE void saveState() const;
    /// 一键恢复外观与浏览偏好为默认配置并落盘。
    Q_INVOKABLE void resetUiDefaults();
    /// 自定义单个快捷键（规范化为 Qt PortableText 序列并落盘）。
    Q_INVOKABLE void setShortcutOverride(const QString& actionId, const QString& sequence);
    /// 恢复单个快捷键为默认值。
    Q_INVOKABLE void resetShortcutOverride(const QString& actionId);
    /// 恢复全部自定义快捷键为默认值。
    Q_INVOKABLE void resetAllShortcuts();
    /// 将按键事件转换为规范 Qt 快捷键字符串（如 Ctrl+Shift+Z / Alt+Left / F2）。
    Q_INVOKABLE QString formatKeyEventSequence(int key, int modifiers) const;
    /// 解析指定动作当前生效的快捷键（带 revision 参数供 QML 声明式绑定依赖追踪）。
    Q_INVOKABLE QString resolveShortcut(const QString& actionId, const QString& fallback,
                                        int revision = 0) const;

    Q_INVOKABLE void toggleSidebar() { setSidebarCollapsed(!m_sidebarCollapsed); }
    Q_INVOKABLE void toggleInspector() { setInspectorOpen(!m_inspectorOpen); }
    Q_INVOKABLE void toggleInspectorPinned() { setInspectorPinned(!m_inspectorPinned); }
    Q_INVOKABLE void toggleShowCardMeta() { setShowCardMeta(!m_showCardMeta); }
    Q_INVOKABLE void toggleShowSubfolderContents() { setShowSubfolderContents(!m_showSubfolderContents); }
    Q_INVOKABLE void toggleHueExplorer() { setHueExplorerOpen(!m_hueExplorerOpen); }
    Q_INVOKABLE void toggleFilterBar() { setFilterBarOpen(!m_filterBarOpen); }
    Q_INVOKABLE void toggleTheme() { setThemeMode(isDarkTheme() ? QStringLiteral("light") : QStringLiteral("dark")); }
    /// 星标切换语义：再点同一颗星清零（与 v1 / Lightbox 0 键一致）。
    Q_INVOKABLE void toggleRating(int stars);
    Q_INVOKABLE void showToast(const QString& text, const QString& tone = QStringLiteral("info"));
    Q_INVOKABLE void showToastForTarget(const QString& text, const QString& tone,
                                        const QString& target);
    Q_INVOKABLE void showDockNotice(const QString& text);
    /// 将指定纯文本写入系统剪贴板，并可选弹出轻量反馈提示。
    Q_INVOKABLE void copyText(const QString& text, const QString& toastMessage = QString());
    /// 将键盘焦点交还给主画布根容器，确保退出 Omni-Bar 后全局单键快捷键立即可用。
    Q_INVOKABLE void requestCanvasFocus() { emit canvasFocusRequested(); }
    /// 强制解除主窗口与独立白板窗口中正在编辑的文本输入框焦点（触发原位文字与备注同步提交）。
    Q_INVOKABLE void blurActiveTextInput();

    // Windows 无边框窗口操作与热区同步
    Q_INVOKABLE void minimizeWindow() { if (m_window) m_window->showMinimized(); }
    Q_INVOKABLE void toggleMaximizeWindow();
    Q_INVOKABLE bool startWindowMove();
    Q_INVOKABLE void closeWindow() { if (m_window) m_window->close(); }
    Q_INVOKABLE bool shouldHideToTrayOnClose() const noexcept;
    Q_INVOKABLE void hideMainWindowToTray(bool fromCloseAction = true);
    Q_INVOKABLE void restoreMainWindowFromTray();
    Q_INVOKABLE void notifyMainWindowClosing();
    Q_INVOKABLE void quitApplication();
    Q_INVOKABLE void raiseMainWindow();
    Q_INVOKABLE void setTitleBarHeight(double h) { m_frameless.setTitleBarHeight(h); }
    Q_INVOKABLE void setMaximizeButtonRect(double x, double y, double w, double h) { m_frameless.setMaximizeButtonRect(QRectF(x, y, w, h)); }
    Q_INVOKABLE void setTitleBarInteractiveRects(const QVariantList& rects);

    // 独立白板窗口管理、Win32 无边框/置顶、跨窗命中与几何持久化
    void setBoardDetached(bool detached);
    Q_INVOKABLE void attachBoardWindow(QObject* windowObj);
    Q_INVOKABLE void setBoardWindowAlwaysOnTop(bool onTop);
    Q_INVOKABLE void minimizeBoardWindow() { if (m_boardWindow) m_boardWindow->showMinimized(); }
    Q_INVOKABLE void toggleMaximizeBoardWindow();
    Q_INVOKABLE void closeBoardWindow() { if (m_boardWindow) m_boardWindow->close(); }
    Q_INVOKABLE void raiseBoardWindow();
    Q_INVOKABLE void setBoardTitleBarHeight(double h) { m_boardFrameless.setTitleBarHeight(h); }
    Q_INVOKABLE void setBoardMaximizeButtonRect(double x, double y, double w, double h) {
        m_boardFrameless.setMaximizeButtonRect(QRectF(x, y, w, h));
    }
    Q_INVOKABLE void setBoardTitleBarInteractiveRects(const QVariantList& rects);
    Q_INVOKABLE QVariantMap resolveBoardWindowGeometry() const;
    Q_INVOKABLE void saveBoardWindowGeometry(int x, int y, int width, int height);
    [[nodiscard]] bool hitTestBoardWindowGlobal(const QPointF& globalPos,
                                                QPointF* outLocalPos = nullptr) const;

    [[nodiscard]] double sidebarWidth() const noexcept { return m_sidebarWidth; }
    [[nodiscard]] bool sidebarCollapsed() const noexcept { return m_sidebarCollapsed; }
    [[nodiscard]] bool dockPinned() const noexcept { return m_dockPinned; }
    [[nodiscard]] bool inspectorOpen() const noexcept { return m_inspectorOpen; }
    [[nodiscard]] bool inspectorPinned() const noexcept { return m_inspectorPinned; }
    [[nodiscard]] bool showCardMeta() const noexcept { return m_showCardMeta; }
    [[nodiscard]] bool showSubfolderContents() const noexcept { return m_showSubfolderContents; }
    [[nodiscard]] int folderIconSize() const noexcept { return m_folderIconSize; }
    [[nodiscard]] bool hueExplorerOpen() const noexcept { return m_hueExplorerOpen; }
    [[nodiscard]] bool filterBarOpen() const noexcept { return m_filterBarOpen; }
    [[nodiscard]] QString accentPreset() const { return m_accentPreset; }
    [[nodiscard]] QString iconStyle() const { return m_iconStyle; }
    [[nodiscard]] bool glassBlurEnabled() const noexcept { return m_glassBlurEnabled; }
    [[nodiscard]] QString motionMode() const { return m_motionMode; }
    [[nodiscard]] bool reducedMotion() const noexcept;
    [[nodiscard]] bool windowGlassActive() const noexcept {
        return m_glassBlurEnabled && m_frameless.isBackdropBlurActive();
    }
    [[nodiscard]] bool boardWindowGlassActive() const noexcept {
        return m_glassBlurEnabled && m_boardFrameless.isBackdropBlurActive();
    }
    [[nodiscard]] QString lightboxDefaultBg() const { return m_lightboxDefaultBg; }
    [[nodiscard]] int slideshowIntervalSec() const noexcept { return m_slideshowIntervalSec; }
    [[nodiscard]] QString thumbMode() const { return m_thumbMode; }
    [[nodiscard]] int thumbBucket() const noexcept { return m_thumbBucket; }
    [[nodiscard]] QString thumbGenMode() const { return m_thumbGenMode; }
    [[nodiscard]] QString displayTier() const { return m_displayProfile.tierName; }
    [[nodiscard]] int displayTierCode() const noexcept {
        return static_cast<int>(m_displayProfile.tierCode);
    }
    [[nodiscard]] QString displayProbeSummary() const { return m_displayProfile.summary; }
    [[nodiscard]] int autoRecommendedThumbBucket() const noexcept {
        return m_displayProfile.qualityBucket;
    }
    [[nodiscard]] int recommendedThumbBucket() const noexcept {
        return m_thumbBucket > 0 ? quantizeStandardBucket(m_thumbBucket)
                                 : recommendedBucketForMode(m_displayProfile, m_thumbMode);
    }
    [[nodiscard]] int thumbDiskQuotaMb() const noexcept { return m_thumbDiskQuotaMb; }
    [[nodiscard]] bool syncThumbsToLibrary() const noexcept { return m_syncThumbsToLibrary; }
    [[nodiscard]] QString indexedDropPolicy() const { return m_indexedDropPolicy; }
    [[nodiscard]] QString themeMode() const { return m_themeMode; }
    [[nodiscard]] QString uiLanguage() const { return m_uiLanguage; }
    [[nodiscard]] QString effectiveUiLanguage() const;
    [[nodiscard]] QVariantList uiLanguageOptions() const;
    [[nodiscard]] bool isDarkTheme() const noexcept;
    [[nodiscard]] QString activePage() const { return m_activePage; }
    [[nodiscard]] QString activeViewMode() const { return m_activeViewMode; }
    [[nodiscard]] int galleryColumns() const noexcept { return m_galleryColumns; }
    [[nodiscard]] int activeRating() const noexcept { return m_activeRating; }
    [[nodiscard]] bool windowMaximized() const noexcept;
    [[nodiscard]] double windowDpr() const noexcept;
    [[nodiscard]] int defaultWindowWidth() const noexcept;
    [[nodiscard]] int defaultWindowHeight() const noexcept;
    [[nodiscard]] static QSize computeDefaultWindowSize(const QSize& screenLogicalSize, qreal dpr,
                                                        const QRect& availableGeometry,
                                                        const QSize& minSize = QSize(900, 540)) noexcept;
    [[nodiscard]] bool maxButtonHovered() const noexcept { return m_frameless.isMaximizeHovered(); }
    [[nodiscard]] QString uiFontFamily() const { return m_uiFontFamily; }
    [[nodiscard]] QString monoFontFamily() const { return m_monoFontFamily; }
    [[nodiscard]] QString textEngineSummary() const { return m_textEngineSummary; }
    [[nodiscard]] QString toastText() const { return m_toastText; }
    [[nodiscard]] QString toastTone() const { return m_toastTone; }
    [[nodiscard]] QString toastTarget() const { return m_toastTarget; }
    [[nodiscard]] int toastSeq() const noexcept { return m_toastSeq; }
    [[nodiscard]] QString dockNoticeText() const { return m_dockNoticeText; }
    [[nodiscard]] int dockNoticeSeq() const noexcept { return m_dockNoticeSeq; }
    [[nodiscard]] bool galleryFastScrolling() const noexcept { return m_galleryFastScrolling; }
    [[nodiscard]] QVariantMap shortcutOverrides() const { return m_shortcutOverrides; }
    [[nodiscard]] int shortcutRevision() const noexcept { return m_shortcutRevision; }
    [[nodiscard]] bool shortcutRecording() const noexcept { return m_shortcutRecording; }
    [[nodiscard]] bool boardDetached() const noexcept { return m_boardDetached; }
    [[nodiscard]] bool boardWindowAlwaysOnTop() const noexcept { return m_boardWindowAlwaysOnTop; }
    [[nodiscard]] bool boardWindowMaximized() const noexcept;
    [[nodiscard]] bool boardWindowMaxHovered() const noexcept {
        return m_boardFrameless.isMaximizeHovered();
    }
    [[nodiscard]] double boardWindowDpr() const noexcept;
    [[nodiscard]] bool closeToTray() const noexcept { return m_closeToTray; }
    [[nodiscard]] bool traySupported() const noexcept;
    [[nodiscard]] bool trayActive() const noexcept { return m_trayActive; }
    [[nodiscard]] bool hiddenInTray() const noexcept { return m_hiddenInTray; }

signals:
    void sidebarChanged();
    void dockPinnedChanged();
    void inspectorOpenChanged();
    void inspectorPinnedChanged();
    void showCardMetaChanged();
    void showSubfolderContentsChanged();
    void folderIconSizeChanged();
    void hueExplorerOpenChanged();
    void filterBarOpenChanged();
    void accentPresetChanged();
    void iconStyleChanged();
    void glassBlurEnabledChanged();
    void motionModeChanged();
    void windowGlassActiveChanged();
    void boardWindowGlassActiveChanged();
    void galleryFastScrollingChanged();
    void lightboxDefaultBgChanged();
    void slideshowIntervalSecChanged();
    void thumbConfigChanged();
    void indexedDropPolicyChanged();
    void displayProfileChanged();
    void navigationBackRequested();
    void navigationForwardRequested();
    void themeChanged();
    void uiLanguageChanged();
    void activePageChanged();
    void activeViewModeChanged();
    void galleryColumnsChanged();
    void activeRatingChanged();
    void windowStateChanged();
    void windowDprChanged();
    void maxButtonHoveredChanged();
    void textEngineSummaryChanged();
    void toastChanged();
    void dockNoticeChanged();
    void canvasFocusRequested();
    void shortcutOverridesChanged();
    void shortcutRecordingChanged();
    void shortcutKeyCaptured(const QString& sequence);
    void shortcutRecordCancelled();
    void boardWindowChanged();
    void boardWindowStateChanged();
    void boardWindowMaxHoveredChanged();
    void boardWindowDprChanged();
    void closeToTrayChanged();
    void trayStateChanged();
    void hiddenInTrayChanged();
    void openPreferencesRequested(const QString& tabId);
    void appQuitRequested();

protected:
    bool eventFilter(QObject* watched, QEvent* event) override;

private:
    template <typename T, typename Sig>
    void setPersisted(T& field, const T& value, Sig sig) {
        if (PropUtil::setAndEmit(field, value, this, sig)) scheduleSaveState();
    }
    void loadState();
    void scheduleSaveState();
    void syncPlatformTheme();
    void syncPlatformBackdrop();
    void syncSystemTray();
    void syncQuitOnLastWindowClosed();
    void applyBoardAlwaysOnTopNative();
    void blurActiveTextInputIn(QQuickWindow* targetWin);
    void blurTextInputIfOutside(QQuickWindow* targetWin, const QPointF& scenePos);

    FramelessWindowHelper m_frameless;
    FramelessWindowHelper m_boardFrameless;
    SystemTrayHelper m_tray;
    QPointer<QQuickWindow> m_window;
    QPointer<QScreen> m_connectedScreen;
    QPointer<QQuickWindow> m_boardWindow;
    QPointer<QScreen> m_boardConnectedScreen;
    QString m_configFilePath;
    bool m_suppressSave = false;
    mutable bool m_saveDirty = false;
    QTimer m_saveDebounceTimer;

    double m_sidebarWidth = kDefaultSidebarWidth;
    bool m_sidebarCollapsed = false;
    bool m_dockPinned = true;
    bool m_inspectorOpen = false;
    bool m_inspectorPinned = false;
    bool m_showCardMeta = true;
    bool m_showSubfolderContents = true;
    int m_folderIconSize = kDefaultFolderIconSize;
    bool m_hueExplorerOpen = false;
    bool m_filterBarOpen = false;
    QString m_accentPreset = QStringLiteral("orange");
    QString m_iconStyle = QStringLiteral("outline");
    bool m_glassBlurEnabled = true;
    QString m_motionMode = QStringLiteral("system");
    bool m_galleryFastScrolling = false;
    QString m_lightboxDefaultBg = QStringLiteral("auto");
    int m_slideshowIntervalSec = 3;
    QString m_thumbMode = QStringLiteral("quality");
    int m_thumbBucket = 0;
    QString m_thumbGenMode = QStringLiteral("background");
    DisplayTierProfile m_displayProfile;
    int m_thumbDiskQuotaMb = 4096;
    bool m_syncThumbsToLibrary = false;
    QString m_indexedDropPolicy = QStringLiteral("ask");
    QString m_themeMode = QStringLiteral("light");
    QString m_uiLanguage = QStringLiteral("system");
    QString m_activePage = QStringLiteral("gallery");
    QString m_activeViewMode = QStringLiteral("masonry");
    int m_galleryColumns = 5;
    int m_activeRating = 0;

    QString m_uiFontFamily = QStringLiteral("Noto Sans SC");
    QString m_monoFontFamily = QStringLiteral("Noto Sans SC");
    bool m_usingBundledFont = false;
    QString m_textEngineSummary = QStringLiteral("Noto Sans SC (SIL OFL 1.1 · FreeType)");
    QString m_toastText;
    QString m_toastTone = QStringLiteral("info");
    QString m_toastTarget = QStringLiteral("main");
    int m_toastSeq = 0;
    QString m_dockNoticeText;
    int m_dockNoticeSeq = 0;
    QVariantMap m_shortcutOverrides;
    int m_shortcutRevision = 0;
    bool m_shortcutRecording = false;
    bool m_boardDetached = false;
    bool m_boardWindowAlwaysOnTop = false;
    bool m_hasBoardWinPos = false;
    int m_boardWinX = 0;
    int m_boardWinY = 0;
    int m_boardWinWidth = kDefaultBoardWindowWidth;
    int m_boardWinHeight = kDefaultBoardWindowHeight;
    bool m_closeToTray = false;
    bool m_systemTrayDisabled = false;
    bool m_trayActive = false;
    bool m_hiddenInTray = false;
    bool m_wasMaximizedBeforeTray = false;
    bool m_trayHintShown = false;
    bool m_quitting = false;
    bool m_managedQuitOnLastWindow = false;
    std::optional<bool> m_traySupportOverrideForTest;
};

}  // namespace miaopic
