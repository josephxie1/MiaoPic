#include "controllers/AppShellController.h"

#include <QClipboard>
#include <QCoreApplication>
#include <QEvent>
#include <QFont>
#include <QGuiApplication>
#include <QJsonObject>
#include <QKeyCombination>
#include <QKeyEvent>
#include <QKeySequence>
#include <QMouseEvent>
#include <QQuickItem>
#include <QRectF>
#include <QScreen>
#include <QStyleHints>
#include <QVariantMap>

#include <algorithm>
#include <cmath>

#ifdef Q_OS_WIN
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#endif

namespace miaopic {

namespace {

QVector<QRectF> parseInteractiveRectList(const QVariantList& rects) {
    QVector<QRectF> parsed;
    parsed.reserve(rects.size());
    for (const QVariant& v : rects) {
        const QVariantMap m = v.toMap();
        const double w = m.value(QStringLiteral("w")).toDouble();
        const double h = m.value(QStringLiteral("h")).toDouble();
        if (w > 0.0 && h > 0.0) {
            parsed.append(QRectF(m.value(QStringLiteral("x")).toDouble(),
                                 m.value(QStringLiteral("y")).toDouble(), w, h));
        }
    }
    return parsed;
}

void raiseAndActivateWindow(QQuickWindow* win, bool restoreMaximized = false) {
    if (win == nullptr) return;
#ifdef Q_OS_WIN
    const bool isWinPlatform =
        QGuiApplication::platformName().compare(QStringLiteral("windows"), Qt::CaseInsensitive) ==
        0;
    HWND hwnd = isWinPlatform ? reinterpret_cast<HWND>(win->winId()) : nullptr;
#endif
    if (!win->isVisible()) {
        if (restoreMaximized) {
            win->showMaximized();
        } else {
            win->show();
        }
    } else if (win->visibility() == QWindow::Minimized ||
               win->windowStates().testFlag(Qt::WindowMinimized)) {
#ifdef Q_OS_WIN
        if (hwnd != nullptr && IsIconic(hwnd) != FALSE) {
            ShowWindow(hwnd, SW_RESTORE);
        } else {
            win->showNormal();
        }
#else
        win->showNormal();
#endif
    }
    win->raise();
    win->requestActivate();
#ifdef Q_OS_WIN
    if (isWinPlatform) {
        hwnd = reinterpret_cast<HWND>(win->winId());
        if (hwnd != nullptr) {
            SetForegroundWindow(hwnd);
        }
    }
#endif
}

bool isTextInputItem(const QQuickItem* item) {
    return item != nullptr &&
           (item->inherits("QQuickTextInput") || item->inherits("QQuickTextEdit"));
}

const QQuickItem* findFocusContainer(const QQuickItem* item) {
    for (const QQuickItem* cur = item; cur != nullptr; cur = cur->parentItem()) {
        if (cur->property("omniBarFocusContainer").toBool()) return cur;
    }
    return item;
}

QSize defaultPrimaryWindowSize() noexcept {
    if (const auto* scr = QGuiApplication::primaryScreen()) {
        return AppShellController::computeDefaultWindowSize(scr->size(), scr->devicePixelRatio(),
                                                            scr->availableGeometry());
    }
    return QSize(1467, 1067);
}

bool probeSystemReducedMotion() noexcept {
#ifdef Q_OS_WIN
    BOOL clientAreaAnimation = TRUE;
    if (::SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION, 0, &clientAreaAnimation, 0)) {
        return clientAreaAnimation == FALSE;
    }
#endif
    return false;
}

}  // namespace

AppShellController::AppShellController(QObject* parent)
    : QObject(parent),
      m_frameless(this),
      m_boardFrameless(this),
      m_tray(this),
      m_saveDebounceTimer(this) {
    m_saveDebounceTimer.setSingleShot(true);
    m_saveDebounceTimer.setInterval(450);
    connect(&m_saveDebounceTimer, &QTimer::timeout, this, [this]() {
        if (m_saveDirty) {
            saveState();
        }
    });
    connect(&m_frameless, &FramelessWindowHelper::maximizeHoveredChanged, this,
            &AppShellController::maxButtonHoveredChanged);
    connect(&m_frameless, &FramelessWindowHelper::nativeMaximizedChanged, this,
            &AppShellController::windowStateChanged);
    connect(&m_frameless, &FramelessWindowHelper::nonClientMousePressed, this,
            &AppShellController::blurActiveTextInput);
    connect(&m_frameless, &FramelessWindowHelper::backdropBlurActiveChanged, this,
            &AppShellController::windowGlassActiveChanged);
    connect(&m_boardFrameless, &FramelessWindowHelper::maximizeHoveredChanged, this,
            &AppShellController::boardWindowMaxHoveredChanged);
    connect(&m_boardFrameless, &FramelessWindowHelper::nativeMaximizedChanged, this,
            &AppShellController::boardWindowStateChanged);
    connect(&m_boardFrameless, &FramelessWindowHelper::nonClientMousePressed, this,
            [this]() { blurActiveTextInputIn(m_boardWindow); });
    connect(&m_boardFrameless, &FramelessWindowHelper::backdropBlurActiveChanged, this,
            &AppShellController::boardWindowGlassActiveChanged);
    connect(&m_tray, &SystemTrayHelper::activateRequested, this,
            &AppShellController::restoreMainWindowFromTray);
    connect(&m_tray, &SystemTrayHelper::hideWindowRequested, this,
            [this]() { hideMainWindowToTray(false); });
    connect(&m_tray, &SystemTrayHelper::openPreferencesRequested, this, [this]() {
        restoreMainWindowFromTray();
        emit openPreferencesRequested(QStringLiteral("appearance"));
    });
    connect(&m_tray, &SystemTrayHelper::quitRequested, this, &AppShellController::quitApplication);
    connect(&m_tray, &SystemTrayHelper::sessionEnding, this, [this]() {
        prepareForSystemShutdown();
        quitApplication();
    });
    if (auto* hints = QGuiApplication::styleHints()) {
        connect(hints, &QStyleHints::colorSchemeChanged, this, [this]() {
            if (m_themeMode == QStringLiteral("system")) {
                syncPlatformTheme();
                emit themeChanged();
            }
        });
    }
    if (auto* guiApp = qobject_cast<QGuiApplication*>(QCoreApplication::instance())) {
        auto watchScreen = [this](QScreen* scr) {
            if (scr == nullptr) return;
            connect(scr, &QScreen::logicalDotsPerInchChanged, this,
                    &AppShellController::refreshDisplayProfile, Qt::UniqueConnection);
            connect(scr, &QScreen::physicalDotsPerInchChanged, this,
                    &AppShellController::refreshDisplayProfile, Qt::UniqueConnection);
            connect(scr, &QScreen::geometryChanged, this,
                    &AppShellController::refreshDisplayProfile, Qt::UniqueConnection);
        };
        for (QScreen* scr : QGuiApplication::screens()) {
            watchScreen(scr);
        }
        connect(guiApp, &QGuiApplication::screenAdded, this, [this, watchScreen](QScreen* scr) {
            watchScreen(scr);
            refreshDisplayProfile();
        });
        connect(guiApp, &QGuiApplication::screenRemoved, this,
                &AppShellController::refreshDisplayProfile);
    }
    refreshDisplayProfile();
}

AppShellController::~AppShellController() {
    m_saveDebounceTimer.stop();
    if (m_saveDirty) {
        saveState();
    }
    m_tray.setVisible(false);
    if (m_managedQuitOnLastWindow && QCoreApplication::instance() != nullptr) {
        QGuiApplication::setQuitOnLastWindowClosed(true);
        m_managedQuitOnLastWindow = false;
    }
    attachBoardWindow(nullptr);
    if (m_window) {
        m_window->removeEventFilter(this);
    }
    m_frameless.detach();
}

void AppShellController::initialize(const QString& customConfigDir) {
    m_configFilePath = AppPaths::resolveConfigFile(
        customConfigDir, QStringLiteral("ui-state.json"), QStringLiteral("v3-ui-state.json"));
    loadState();
    syncPlatformTheme();
    syncPlatformBackdrop();
}

void AppShellController::attachWindow(QQuickWindow* window) {
    if (m_window == window) {
        return;
    }
    auto unbindScreenDpr = [this]() {
        if (m_connectedScreen) {
            // 仅解绑 windowDprChanged，保留构造函数绑定的 refreshDisplayProfile，避免切屏后显示档位探测失灵
            disconnect(m_connectedScreen, &QScreen::logicalDotsPerInchChanged, this,
                       &AppShellController::windowDprChanged);
            disconnect(m_connectedScreen, &QScreen::physicalDotsPerInchChanged, this,
                       &AppShellController::windowDprChanged);
            m_connectedScreen.clear();
        }
    };
    unbindScreenDpr();
    if (m_window) {
        m_window->removeEventFilter(this);
        disconnect(m_window, nullptr, this, nullptr);
    }
    m_window = window;
    if (m_shortcutRecording) {
        setShortcutRecording(false);
        emit shortcutRecordCancelled();
    }
    auto bindScreen = [this, unbindScreenDpr](QScreen* scr) {
        if (m_connectedScreen == scr) {
            return;
        }
        unbindScreenDpr();
        m_connectedScreen = scr;
        if (m_connectedScreen) {
            connect(m_connectedScreen, &QScreen::logicalDotsPerInchChanged, this,
                    &AppShellController::windowDprChanged, Qt::UniqueConnection);
            connect(m_connectedScreen, &QScreen::physicalDotsPerInchChanged, this,
                    &AppShellController::windowDprChanged, Qt::UniqueConnection);
        }
    };
    if (m_window) {
        m_quitting = false;
        m_hiddenInTray = false;
        m_wasMaximizedBeforeTray = false;
        m_window->installEventFilter(this);
        connect(m_window, &QWindow::windowStateChanged, this,
                &AppShellController::windowStateChanged);
        connect(m_window, &QWindow::screenChanged, this, [this, bindScreen](QScreen* scr) {
            bindScreen(scr);
            emit windowDprChanged();
        });
        bindScreen(m_window->screen());
        m_frameless.setDarkMode(isDarkTheme());
        m_frameless.setBackdropBlurEnabled(m_glassBlurEnabled);
        m_frameless.attach(m_window);
        syncSystemTray();
    } else {
        m_hiddenInTray = false;
        m_wasMaximizedBeforeTray = false;
        m_tray.setVisible(false);
        if (m_trayActive) {
            m_trayActive = false;
            emit trayStateChanged();
        }
        if (m_managedQuitOnLastWindow && QCoreApplication::instance() != nullptr) {
            QGuiApplication::setQuitOnLastWindowClosed(true);
            m_managedQuitOnLastWindow = false;
        }
        m_frameless.detach();
    }
    emit windowStateChanged();
    emit windowDprChanged();
    emit windowGlassActiveChanged();
    emit hiddenInTrayChanged();
}

void AppShellController::setFontFamilies(const QString& uiFamily, const QString& monoFamily,
                                         bool usingBundledFont, const QString& bundledFontFile) {
    Q_UNUSED(bundledFontFile);
    if (!uiFamily.isEmpty()) m_uiFontFamily = uiFamily;
    if (!monoFamily.isEmpty()) m_monoFontFamily = monoFamily;
    m_usingBundledFont = usingBundledFont;
}

void AppShellController::setSidebarWidth(double width) {
    PropUtil::setAndEmit(m_sidebarWidth,
                         std::round(std::clamp(width, kMinSidebarWidth, kMaxSidebarWidth)), this,
                         &AppShellController::sidebarChanged);
}
void AppShellController::setAccentPreset(const QString& preset) {
    setPersisted(m_accentPreset,
                 PropUtil::normalizeChoice(preset, {"cobalt", "emerald", "mono"},
                                           QStringLiteral("orange")),
                 &AppShellController::accentPresetChanged);
}
void AppShellController::setIconStyle(const QString& style) {
    setPersisted(m_iconStyle,
                 PropUtil::normalizeChoice(style.trimmed().toLower(), {"solid-color"},
                                           QStringLiteral("outline")),
                 &AppShellController::iconStyleChanged);
}
void AppShellController::setGlassBlurEnabled(bool v) {
    if (m_glassBlurEnabled == v) return;
    m_glassBlurEnabled = v;
    syncPlatformBackdrop();
    emit glassBlurEnabledChanged();
    emit windowGlassActiveChanged();
    emit boardWindowGlassActiveChanged();
    scheduleSaveState();
}
void AppShellController::setMotionMode(const QString& mode) {
    setPersisted(m_motionMode,
                 PropUtil::normalizeChoice(mode.trimmed().toLower(), {"full", "reduced"},
                                           QStringLiteral("system")),
                 &AppShellController::motionModeChanged);
}
bool AppShellController::reducedMotion() const noexcept {
    if (m_motionMode == QStringLiteral("reduced")) return true;
    if (m_motionMode == QStringLiteral("full")) return false;
    return probeSystemReducedMotion();
}
void AppShellController::setLightboxDefaultBg(const QString& bg) {
    setPersisted(m_lightboxDefaultBg,
                 PropUtil::normalizeChoice(bg, {"dark", "mid", "light", "checker"},
                                           QStringLiteral("auto")),
                 &AppShellController::lightboxDefaultBgChanged);
}
void AppShellController::setThumbMode(const QString& mode) {
    setPersisted(m_thumbMode,
                 (mode.trimmed().toLower() == QStringLiteral("speed")) ? QStringLiteral("speed")
                                                                       : QStringLiteral("quality"),
                 &AppShellController::thumbConfigChanged);
}
void AppShellController::setThumbBucket(int bucket) {
    const int normalized = (bucket <= 0) ? 0 : quantizeStandardBucket(bucket);
    const bool modeNeedsQuality =
        (normalized > 0 && m_thumbMode != QStringLiteral("quality"));
    if (m_thumbBucket == normalized && !modeNeedsQuality) return;
    m_thumbBucket = normalized;
    if (modeNeedsQuality) {
        m_thumbMode = QStringLiteral("quality");
    }
    emit thumbConfigChanged();
    scheduleSaveState();
}
void AppShellController::setThumbGenMode(const QString& mode) {
    setPersisted(m_thumbGenMode,
                 (mode.trimmed().toLower() == QStringLiteral("on_demand"))
                     ? QStringLiteral("on_demand")
                     : QStringLiteral("background"),
                 &AppShellController::thumbConfigChanged);
}
void AppShellController::setIndexedDropPolicy(const QString& policy) {
    setPersisted(m_indexedDropPolicy,
                 PropUtil::normalizeChoice(policy, {"move", "reference"}, QStringLiteral("ask")),
                 &AppShellController::indexedDropPolicyChanged);
}

void AppShellController::refreshDisplayProfile() {
    const DisplayTierProfile next = probeCurrentDisplayTier();
    const bool changed = (next.tierCode != m_displayProfile.tierCode ||
                          next.maxPhysicalWidth != m_displayProfile.maxPhysicalWidth ||
                          next.qualityBucket != m_displayProfile.qualityBucket ||
                          next.summary != m_displayProfile.summary);
    m_displayProfile = next;
    if (changed) {
        emit displayProfileChanged();
        emit thumbConfigChanged();
    }
}

void AppShellController::resetUiDefaults() {
    m_suppressSave = true;
    setThemeMode(QStringLiteral("light"));
    setAccentPreset(QStringLiteral("orange"));
    setIconStyle(QStringLiteral("outline"));
    setGlassBlurEnabled(true);
    setMotionMode(QStringLiteral("system"));
    setSidebarCollapsed(false);
    setSidebarWidth(kDefaultSidebarWidth);
    setInspectorPinned(false);
    setActiveViewMode(QStringLiteral("masonry"));
    setGalleryColumns(5);
    setShowCardMeta(true);
    setShowSubfolderContents(true);
    setFolderIconSize(kDefaultFolderIconSize);
    setLightboxDefaultBg(QStringLiteral("auto"));
    setSlideshowIntervalSec(3);
    setThumbMode(QStringLiteral("quality"));
    setThumbBucket(0);
    setThumbGenMode(QStringLiteral("background"));
    setThumbDiskQuotaMb(4096);
    setSyncThumbsToLibrary(false);
    setIndexedDropPolicy(QStringLiteral("ask"));
    setCloseToTray(false);
    if (!m_shortcutOverrides.isEmpty()) {
        m_shortcutOverrides.clear();
        ++m_shortcutRevision;
        emit shortcutOverridesChanged();
    }
    m_suppressSave = false;
    saveState();
    showToast(tr("已恢复默认界面与浏览设置"), QStringLiteral("ok"));
}

void AppShellController::setShortcutRecording(bool v) {
    PropUtil::setAndEmit(m_shortcutRecording, v, this,
                         &AppShellController::shortcutRecordingChanged);
}

void AppShellController::setShortcutOverride(const QString& actionId, const QString& sequence) {
    const QString id = actionId.trimmed();
    if (id.isEmpty()) return;
    const QString trimmed = sequence.trimmed();
    const QString canonical = trimmed.isEmpty()
        ? QString()
        : QKeySequence::fromString(trimmed, QKeySequence::PortableText)
              .toString(QKeySequence::PortableText);
    if (canonical.isEmpty()) {
        resetShortcutOverride(id);
        return;
    }
    if (m_shortcutOverrides.value(id).toString() == canonical) return;
    m_shortcutOverrides.insert(id, canonical);
    ++m_shortcutRevision;
    emit shortcutOverridesChanged();
    scheduleSaveState();
}

void AppShellController::resetShortcutOverride(const QString& actionId) {
    const QString id = actionId.trimmed();
    if (id.isEmpty() || !m_shortcutOverrides.contains(id)) return;
    m_shortcutOverrides.remove(id);
    ++m_shortcutRevision;
    emit shortcutOverridesChanged();
    scheduleSaveState();
}

void AppShellController::resetAllShortcuts() {
    if (m_shortcutOverrides.isEmpty()) return;
    m_shortcutOverrides.clear();
    ++m_shortcutRevision;
    emit shortcutOverridesChanged();
    saveState();
    showToast(tr("已恢复全部默认快捷键"), QStringLiteral("ok"));
}

QString AppShellController::resolveShortcut(const QString& actionId, const QString& fallback,
                                            int revision) const {
    Q_UNUSED(revision);
    const auto it = m_shortcutOverrides.constFind(actionId);
    if (it != m_shortcutOverrides.constEnd()) {
        const QString v = it.value().toString().trimmed();
        if (!v.isEmpty()) return v;
    }
    return fallback;
}

QString AppShellController::formatKeyEventSequence(int key, int modifiers) const {
    if (key == 0 || key == Qt::Key_unknown || key == Qt::Key_Control || key == Qt::Key_Shift ||
        key == Qt::Key_Alt || key == Qt::Key_Meta || key == Qt::Key_AltGr ||
        key == Qt::Key_CapsLock || key == Qt::Key_NumLock || key == Qt::Key_ScrollLock) {
        return QString();
    }

    Qt::KeyboardModifiers mods = Qt::KeyboardModifiers(modifiers) &
        (Qt::ControlModifier | Qt::ShiftModifier | Qt::AltModifier | Qt::MetaModifier);

    int normalizedKey = key;
    if (normalizedKey == Qt::Key_Backtab) {
        normalizedKey = Qt::Key_Tab;
        mods |= Qt::ShiftModifier;
    }

    const bool isAsciiAlpha = (normalizedKey >= Qt::Key_A && normalizedKey <= Qt::Key_Z);
    const bool isAsciiDigit = (normalizedKey >= Qt::Key_0 && normalizedKey <= Qt::Key_9);
    const bool isAsciiPunct =
        (normalizedKey >= 0x21 && normalizedKey <= 0x7E && !isAsciiAlpha && !isAsciiDigit);
    if (isAsciiPunct && mods == Qt::ShiftModifier) {
        mods &= ~Qt::ShiftModifier;
    }

    const QKeySequence seq(QKeyCombination(mods, Qt::Key(normalizedKey)));
    return seq.toString(QKeySequence::PortableText);
}

void AppShellController::setThemeMode(const QString& mode) {
    const QString normalized =
        PropUtil::normalizeChoice(mode, {"dark", "system"}, QStringLiteral("light"));
    if (m_themeMode == normalized) return;
    m_themeMode = normalized;
    syncPlatformTheme();
    emit themeChanged();
    scheduleSaveState();
}

void AppShellController::setUiLanguage(const QString& language) {
    const QString normalized = UiLanguage::normalizeSetting(language);
    if (m_uiLanguage == normalized) return;
    m_uiLanguage = normalized;
    emit uiLanguageChanged();
    scheduleSaveState();
}

QString AppShellController::effectiveUiLanguage() const {
    return UiLanguage::resolve(m_uiLanguage);
}

QVariantList AppShellController::uiLanguageOptions() const {
    QVariantList options;
    for (const UiLanguageInfo& info : UiLanguage::available()) {
        // 译文漏填语言名时显示语言代码，保证列表里每一项都能被选中；自检会把这种译文当成构建缺陷拦下。
        options.append(QVariantMap{
            {QStringLiteral("id"), info.code},
            {QStringLiteral("label"), info.nativeName.isEmpty() ? info.code : info.nativeName},
        });
    }
    return options;
}

bool AppShellController::isDarkTheme() const noexcept {
    if (m_themeMode == QStringLiteral("system")) {
        if (const auto* hints = QGuiApplication::styleHints()) {
            return hints->colorScheme() == Qt::ColorScheme::Dark;
        }
        return false;
    }
    return m_themeMode == QStringLiteral("dark");
}

void AppShellController::syncPlatformTheme() {
    const bool dark = isDarkTheme();
    m_frameless.setDarkMode(dark);
    m_boardFrameless.setDarkMode(dark);
    m_tray.setDarkMode(dark);
}

void AppShellController::syncPlatformBackdrop() {
    m_frameless.setBackdropBlurEnabled(m_glassBlurEnabled);
    m_boardFrameless.setBackdropBlurEnabled(m_glassBlurEnabled);
}

void AppShellController::applyBoardAlwaysOnTopNative() {
    if (!m_boardWindow) return;
#ifdef Q_OS_WIN
    if (QGuiApplication::platformName().compare(QStringLiteral("windows"), Qt::CaseInsensitive) ==
        0) {
        // 严禁运行时修改 QWindow::flags()（会重建 HWND 破坏 FramelessWindowHelper 子类化）
        if (const auto hwnd = reinterpret_cast<HWND>(m_boardWindow->winId()); hwnd != nullptr) {
            SetWindowPos(hwnd, m_boardWindowAlwaysOnTop ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0, 0, 0,
                         SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
            return;
        }
    }
#endif
    const Qt::WindowFlags cur = m_boardWindow->flags();
    const Qt::WindowFlags next =
        m_boardWindowAlwaysOnTop ? (cur | Qt::WindowStaysOnTopHint)
                                 : (cur & ~Qt::WindowStaysOnTopHint);
    if (cur != next) m_boardWindow->setFlags(next);
}

void AppShellController::setActivePage(const QString& page) {
    if (page.isEmpty() || m_activePage == page) return;
    m_activePage = page;
    emit activePageChanged();
    if (m_activePage == QStringLiteral("board") && m_inspectorOpen) {
        setInspectorOpen(false);
    }
}

void AppShellController::setActiveViewMode(const QString& mode) {
    setPersisted(m_activeViewMode,
                 PropUtil::normalizeChoice(mode, {"grid", "adaptive"}, QStringLiteral("masonry")),
                 &AppShellController::activeViewModeChanged);
}

bool AppShellController::traySupported() const noexcept {
    if (m_systemTrayDisabled) return false;
    if (m_traySupportOverrideForTest.has_value()) return *m_traySupportOverrideForTest;
    return SystemTrayHelper::isPlatformSupported();
}

void AppShellController::setCloseToTray(bool enabled) {
    if (m_closeToTray == enabled) return;
    m_closeToTray = enabled;
    if (!m_closeToTray && m_hiddenInTray) {
        restoreMainWindowFromTray();
    }
    syncSystemTray();
    emit closeToTrayChanged();
    scheduleSaveState();
}

void AppShellController::setSystemTrayDisabled(bool disabled) {
    if (m_systemTrayDisabled == disabled) return;
    m_systemTrayDisabled = disabled;
    syncSystemTray();
    emit trayStateChanged();
}

void AppShellController::setTraySupportOverrideForTest(std::optional<bool> supported) {
    m_traySupportOverrideForTest = supported;
    syncSystemTray();
    emit trayStateChanged();
}

void AppShellController::prepareForSystemShutdown() {
    m_quitting = true;
    if (m_hiddenInTray) {
        m_hiddenInTray = false;
        emit hiddenInTrayChanged();
    }
    syncSystemTray();
}

bool AppShellController::shouldHideToTrayOnClose() const noexcept {
    return !m_quitting && m_closeToTray && m_trayActive && m_window != nullptr;
}

void AppShellController::hideMainWindowToTray(bool fromCloseAction) {
    if (m_window == nullptr || m_quitting) return;
    if (!m_trayActive) {
        syncSystemTray();
        if (!m_trayActive) return;
    }

    m_wasMaximizedBeforeTray = windowMaximized();
    if (m_shortcutRecording) {
        setShortcutRecording(false);
        emit shortcutRecordCancelled();
    }
    blurActiveTextInput();

    if (!m_hiddenInTray) {
        m_hiddenInTray = true;
        emit hiddenInTrayChanged();
    }
    syncQuitOnLastWindowClosed();
    m_window->hide();

    if (fromCloseAction && !m_trayHintShown && m_tray.isVisible()) {
        m_trayHintShown = true;
        //: 应用名称，用作系统托盘的通知标题和图标悬停提示
        m_tray.showMessage(tr("MiaoPic 喵图"),
                           tr("已隐藏到系统托盘，点击托盘图标可重新打开，右键可退出。"));
    }
}

void AppShellController::restoreMainWindowFromTray() {
    if (m_window == nullptr) return;
    const bool wasHidden = m_hiddenInTray || !m_window->isVisible();
    const bool restoreMax = m_wasMaximizedBeforeTray;
    if (m_hiddenInTray) {
        m_hiddenInTray = false;
        emit hiddenInTrayChanged();
    }
    m_wasMaximizedBeforeTray = false;
    raiseAndActivateWindow(m_window, wasHidden && restoreMax);
    syncSystemTray();
    emit windowStateChanged();
}

void AppShellController::notifyMainWindowClosing() {
    m_quitting = true;
    if (m_hiddenInTray) {
        m_hiddenInTray = false;
        emit hiddenInTrayChanged();
    }
    const bool wasManagedKeepAlive =
        m_managedQuitOnLastWindow && !QGuiApplication::quitOnLastWindowClosed();
    syncSystemTray();
    if (wasManagedKeepAlive) {
        if (auto* app = QCoreApplication::instance()) {
            QMetaObject::invokeMethod(app, "quit", Qt::QueuedConnection);
        }
    }
}

void AppShellController::quitApplication() {
    if (m_quitting) return;
    m_quitting = true;
    if (m_hiddenInTray) {
        m_hiddenInTray = false;
        emit hiddenInTrayChanged();
    }
    syncSystemTray();
    emit appQuitRequested();
    setBoardDetached(false);
    if (m_window && m_window->isVisible()) {
        m_window->close();
    }
    if (auto* app = QCoreApplication::instance()) {
        QGuiApplication::setQuitOnLastWindowClosed(true);
        m_managedQuitOnLastWindow = false;
        QMetaObject::invokeMethod(app, "quit", Qt::QueuedConnection);
    }
}

void AppShellController::syncSystemTray() {
    const bool wantTray =
        !m_quitting && !m_systemTrayDisabled && (m_closeToTray || m_hiddenInTray) &&
        m_window != nullptr;

    if (m_traySupportOverrideForTest.has_value()) {
        m_tray.setVisible(false);
        const bool active = wantTray && *m_traySupportOverrideForTest;
        if (m_trayActive != active) {
            m_trayActive = active;
            emit trayStateChanged();
        }
        syncQuitOnLastWindowClosed();
        return;
    }

    if (wantTray && SystemTrayHelper::isPlatformSupported()) {
        m_tray.setDarkMode(isDarkTheme());
        //: 应用名称，用作系统托盘的通知标题和图标悬停提示
        m_tray.setToolTip(tr("MiaoPic 喵图"));
        m_tray.setMainWindowVisibleProvider([this]() {
            return m_window != nullptr && m_window->isVisible() && !m_hiddenInTray;
        });
        m_tray.setVisible(true);
    } else {
        m_tray.setVisible(false);
    }

    const bool active = m_tray.isVisible();
    if (m_trayActive != active) {
        m_trayActive = active;
        emit trayStateChanged();
    }
    syncQuitOnLastWindowClosed();
}

void AppShellController::syncQuitOnLastWindowClosed() {
    if (QCoreApplication::instance() == nullptr) return;
    if (!m_window && !m_managedQuitOnLastWindow) return;
    const bool keepAlive = !m_quitting && (m_hiddenInTray || (m_closeToTray && m_trayActive));
    m_managedQuitOnLastWindow = true;
    QGuiApplication::setQuitOnLastWindowClosed(!keepAlive);
}

void AppShellController::retranslateTray() {
    if (!m_tray.isVisible()) return;
    //: 应用名称，用作系统托盘的通知标题和图标悬停提示
    m_tray.setToolTip(tr("MiaoPic 喵图"));
}

void AppShellController::refreshTextEngineSummary() {
#ifdef Q_OS_WIN
    const QString backend = QStringLiteral("DirectWrite");
#else
    const QString backend = QStringLiteral("Native");
#endif
    //: %1 是界面字体名称，%2 是文字渲染后端（DirectWrite / Native）
    m_textEngineSummary =
        (m_usingBundledFont ? QStringLiteral("%1 · %2")
                            : tr("%1（系统字体）· %2"))
            .arg(m_uiFontFamily, backend);
    emit textEngineSummaryChanged();
}

void AppShellController::toggleRating(int stars) {
    const int clamped = std::clamp(stars, 0, 5);
    PropUtil::setAndEmit(m_activeRating, (m_activeRating == clamped) ? 0 : clamped, this,
                         &AppShellController::activeRatingChanged);
}

void AppShellController::showToast(const QString& text, const QString& tone) {
    const QString target =
        (m_boardDetached && m_boardWindow && m_boardWindow->isActive()) ? QStringLiteral("board")
                                                                        : QStringLiteral("main");
    showToastForTarget(text, tone, target);
}

void AppShellController::showToastForTarget(const QString& text, const QString& tone,
                                            const QString& target) {
    m_toastText = text;
    m_toastTone = tone;
    m_toastTarget = (target == QStringLiteral("board") && m_boardDetached) ? QStringLiteral("board")
                                                                           : QStringLiteral("main");
    ++m_toastSeq;
    emit toastChanged();
}

void AppShellController::showDockNotice(const QString& text) {
    if (text.isEmpty()) return;
    m_dockNoticeText = text;
    ++m_dockNoticeSeq;
    emit dockNoticeChanged();
}

void AppShellController::copyText(const QString& text, const QString& toastMessage) {
    if (text.isEmpty()) return;
    if (QClipboard* cb = QGuiApplication::clipboard(); cb != nullptr) {
        cb->setText(text);
    }
    if (!toastMessage.isEmpty()) {
        showToast(toastMessage, QStringLiteral("ok"));
    }
}

double AppShellController::windowDpr() const noexcept {
    if (m_window && m_window->effectiveDevicePixelRatio() > 0.25) {
        return static_cast<double>(m_window->effectiveDevicePixelRatio());
    }
    if (const auto* scr = QGuiApplication::primaryScreen(); scr && scr->devicePixelRatio() > 0.25) {
        return static_cast<double>(scr->devicePixelRatio());
    }
    return 1.5;
}

QSize AppShellController::computeDefaultWindowSize(const QSize& screenLogicalSize, qreal dpr,
                                                   const QRect& availableGeometry,
                                                   const QSize& minSize) noexcept {
    const qreal safeDpr = dpr > 0.25 ? dpr : 1.0;
    const double physW = std::max(1.0, static_cast<double>(screenLogicalSize.width()) * safeDpr);
    const double physH = std::max(1.0, static_cast<double>(screenLogicalSize.height()) * safeDpr);

    // 4K (3840×2160) 物理分辨率下默认启动尺寸为 2200×1600 物理像素；
    // 其他分辨率按 min(physW / 3840, physH / 2160) 等比例缩放并换算为当前 DPI 下的逻辑像素。
    const double scale = std::min(physW / 3840.0, physH / 2160.0);
    int w = static_cast<int>(std::lround((2200.0 * scale) / safeDpr));
    int h = static_cast<int>(std::lround((1600.0 * scale) / safeDpr));

    const int maxW = (availableGeometry.isValid() && availableGeometry.width() > 0)
                         ? std::max(minSize.width(), availableGeometry.width() - 24)
                         : std::max(minSize.width(), w);
    const int maxH = (availableGeometry.isValid() && availableGeometry.height() > 0)
                         ? std::max(minSize.height(), availableGeometry.height() - 24)
                         : std::max(minSize.height(), h);

    w = std::clamp(w, minSize.width(), maxW);
    h = std::clamp(h, minSize.height(), maxH);
    return QSize(w, h);
}

int AppShellController::defaultWindowWidth() const noexcept { return defaultPrimaryWindowSize().width(); }
int AppShellController::defaultWindowHeight() const noexcept { return defaultPrimaryWindowSize().height(); }

void AppShellController::toggleMaximizeWindow() {
    if (!m_window || m_frameless.toggleMaximizeNative()) return;
    if (windowMaximized()) {
        m_window->showNormal();
    } else {
        m_window->showMaximized();
    }
}

bool AppShellController::startWindowMove() {
    if (!m_window) return false;
    return m_frameless.isAttached() ? m_frameless.startSystemMove() : m_window->startSystemMove();
}

void AppShellController::raiseMainWindow() {
    if (m_window == nullptr) return;
    if (m_hiddenInTray || !m_window->isVisible()) {
        restoreMainWindowFromTray();
        return;
    }
    raiseAndActivateWindow(m_window);
}

void AppShellController::setTitleBarInteractiveRects(const QVariantList& rects) {
    m_frameless.setInteractiveRects(parseInteractiveRectList(rects));
}

void AppShellController::setBoardDetached(bool detached) {
    if (m_boardDetached == detached) return;
    m_boardDetached = detached;
    if (!m_boardDetached) attachBoardWindow(nullptr);
    emit boardWindowChanged();
}

void AppShellController::attachBoardWindow(QObject* windowObj) {
    auto* win = qobject_cast<QQuickWindow*>(windowObj);
    if (m_boardWindow == win) return;

    auto unbindBoardScreenDpr = [this]() {
        if (m_boardConnectedScreen) {
            disconnect(m_boardConnectedScreen, &QScreen::logicalDotsPerInchChanged, this,
                       &AppShellController::boardWindowDprChanged);
            disconnect(m_boardConnectedScreen, &QScreen::physicalDotsPerInchChanged, this,
                       &AppShellController::boardWindowDprChanged);
            m_boardConnectedScreen.clear();
        }
    };
    unbindBoardScreenDpr();
    if (m_boardWindow) {
        m_boardWindow->removeEventFilter(this);
        disconnect(m_boardWindow, nullptr, this, nullptr);
    }
    m_boardWindow = win;

    auto bindBoardScreen = [this, unbindBoardScreenDpr](QScreen* scr) {
        if (m_boardConnectedScreen == scr) return;
        unbindBoardScreenDpr();
        m_boardConnectedScreen = scr;
        if (m_boardConnectedScreen) {
            connect(m_boardConnectedScreen, &QScreen::logicalDotsPerInchChanged, this,
                    &AppShellController::boardWindowDprChanged, Qt::UniqueConnection);
            connect(m_boardConnectedScreen, &QScreen::physicalDotsPerInchChanged, this,
                    &AppShellController::boardWindowDprChanged, Qt::UniqueConnection);
        }
    };

    if (m_boardWindow) {
        if (const QIcon icon = QGuiApplication::windowIcon(); !icon.isNull()) {
            m_boardWindow->setIcon(icon);
        }
        m_boardWindow->installEventFilter(this);
        connect(m_boardWindow, &QWindow::windowStateChanged, this,
                &AppShellController::boardWindowStateChanged);
        connect(m_boardWindow, &QWindow::screenChanged, this, [this, bindBoardScreen](QScreen* scr) {
            bindBoardScreen(scr);
            emit boardWindowDprChanged();
        });
        bindBoardScreen(m_boardWindow->screen());
        m_boardFrameless.setDarkMode(isDarkTheme());
        m_boardFrameless.setBackdropBlurEnabled(m_glassBlurEnabled);
        m_boardFrameless.attach(m_boardWindow);
        applyBoardAlwaysOnTopNative();
    } else {
        m_boardFrameless.detach();
    }
    emit boardWindowStateChanged();
    emit boardWindowDprChanged();
    emit boardWindowGlassActiveChanged();
}

void AppShellController::setBoardWindowAlwaysOnTop(bool onTop) {
    if (m_boardWindowAlwaysOnTop == onTop) return;
    m_boardWindowAlwaysOnTop = onTop;
    applyBoardAlwaysOnTopNative();
    emit boardWindowChanged();
    scheduleSaveState();
}

void AppShellController::toggleMaximizeBoardWindow() {
    if (!m_boardWindow || m_boardFrameless.toggleMaximizeNative()) return;
    if (boardWindowMaximized()) {
        m_boardWindow->showNormal();
    } else {
        m_boardWindow->showMaximized();
    }
}

void AppShellController::raiseBoardWindow() {
    raiseAndActivateWindow(m_boardWindow);
}

void AppShellController::setBoardTitleBarInteractiveRects(const QVariantList& rects) {
    m_boardFrameless.setInteractiveRects(parseInteractiveRectList(rects));
}

bool AppShellController::boardWindowMaximized() const noexcept {
    if (m_boardFrameless.isAttached()) return m_boardFrameless.isNativeMaximized();
    return m_boardWindow != nullptr &&
           (m_boardWindow->windowStates().testFlag(Qt::WindowMaximized) ||
            m_boardWindow->visibility() == QWindow::Maximized);
}

double AppShellController::boardWindowDpr() const noexcept {
    if (m_boardWindow && m_boardWindow->effectiveDevicePixelRatio() > 0.25) {
        return static_cast<double>(m_boardWindow->effectiveDevicePixelRatio());
    }
    return windowDpr();
}

QVariantMap AppShellController::resolveBoardWindowGeometry() const {
    const auto screens = QGuiApplication::screens();
    const QScreen* primary =
        (m_window && m_window->screen()) ? m_window->screen() : QGuiApplication::primaryScreen();
    const QRect fallbackAvail =
        (primary && primary->availableGeometry().isValid()) ? primary->availableGeometry()
                                                            : QRect(0, 0, 1440, 900);

    auto makeMap = [](int x, int y, int w, int h) {
        return QVariantMap{
            {QStringLiteral("x"), x},
            {QStringLiteral("y"), y},
            {QStringLiteral("width"), w},
            {QStringLiteral("height"), h},
        };
    };

    const bool hasSavedSize = m_boardWinWidth >= kMinBoardWindowWidth &&
                              m_boardWinHeight >= kMinBoardWindowHeight;
    if (hasSavedSize && m_hasBoardWinPos) {
        const QPoint savedCenter(m_boardWinX + m_boardWinWidth / 2,
                                 m_boardWinY + m_boardWinHeight / 2);
        const QScreen* matched = nullptr;
        for (const QScreen* scr : screens) {
            if (scr && scr->availableGeometry().contains(savedCenter)) {
                matched = scr;
                break;
            }
        }
        if (matched == nullptr) {
            const QRect savedRect(m_boardWinX, m_boardWinY, m_boardWinWidth, m_boardWinHeight);
            for (const QScreen* scr : screens) {
                if (scr && scr->availableGeometry().intersects(savedRect)) {
                    matched = scr;
                    break;
                }
            }
        }
        if (matched != nullptr) {
            const QRect avail = matched->availableGeometry();
            const int w = std::clamp(m_boardWinWidth, kMinBoardWindowWidth,
                                     std::max(kMinBoardWindowWidth, avail.width()));
            const int h = std::clamp(m_boardWinHeight, kMinBoardWindowHeight,
                                     std::max(kMinBoardWindowHeight, avail.height()));
            const int x = std::clamp(m_boardWinX, avail.x(),
                                     std::max(avail.x(), avail.x() + avail.width() - w));
            const int y = std::clamp(m_boardWinY, avail.y(),
                                     std::max(avail.y(), avail.y() + avail.height() - h));
            return makeMap(x, y, w, h);
        }
    }

    const int maxW = std::max(kMinBoardWindowWidth, fallbackAvail.width() - 48);
    const int maxH = std::max(kMinBoardWindowHeight, fallbackAvail.height() - 48);
    const int w = std::clamp(hasSavedSize ? m_boardWinWidth : kDefaultBoardWindowWidth,
                             kMinBoardWindowWidth, maxW);
    const int h = std::clamp(hasSavedSize ? m_boardWinHeight : kDefaultBoardWindowHeight,
                             kMinBoardWindowHeight, maxH);
    const int offset = m_window ? 42 : 0;
    const int baseX = m_window ? (m_window->x() + (m_window->width() - w) / 2 + offset)
                               : (fallbackAvail.x() + (fallbackAvail.width() - w) / 2);
    const int baseY = m_window ? (m_window->y() + (m_window->height() - h) / 2 + offset)
                               : (fallbackAvail.y() + (fallbackAvail.height() - h) / 2);
    const int x = std::clamp(baseX, fallbackAvail.x(),
                             std::max(fallbackAvail.x(), fallbackAvail.x() + fallbackAvail.width() - w));
    const int y = std::clamp(baseY, fallbackAvail.y(),
                             std::max(fallbackAvail.y(), fallbackAvail.y() + fallbackAvail.height() - h));
    return makeMap(x, y, w, h);
}

void AppShellController::saveBoardWindowGeometry(int x, int y, int width, int height) {
    if (width < kMinBoardWindowWidth || height < kMinBoardWindowHeight) return;
    if (m_hasBoardWinPos && m_boardWinX == x && m_boardWinY == y && m_boardWinWidth == width &&
        m_boardWinHeight == height) {
        return;
    }
    m_hasBoardWinPos = true;
    m_boardWinX = x;
    m_boardWinY = y;
    m_boardWinWidth = width;
    m_boardWinHeight = height;
    scheduleSaveState();
}

bool AppShellController::hitTestBoardWindowGlobal(const QPointF& globalPos,
                                                  QPointF* outLocalPos) const {
    if (!m_boardDetached || !m_boardWindow || !m_boardWindow->isVisible() ||
        m_boardWindow->visibility() == QWindow::Minimized) {
        return false;
    }
    const QPoint gp = globalPos.toPoint();
    if (QGuiApplication::platformName().compare(QStringLiteral("windows"), Qt::CaseInsensitive) ==
        0) {
        if (QGuiApplication::topLevelAt(gp) != m_boardWindow.data()) return false;
    } else if (!m_boardWindow->geometry().contains(gp)) {
        return false;
    }
    const QPointF local = m_boardWindow->mapFromGlobal(globalPos);
    if (local.x() < 0.0 || local.y() < 0.0 || local.x() > m_boardWindow->width() ||
        local.y() > m_boardWindow->height()) {
        return false;
    }
    if (outLocalPos != nullptr) *outLocalPos = local;
    return true;
}

bool AppShellController::windowMaximized() const noexcept {
    if (m_frameless.isAttached()) {
        return m_frameless.isNativeMaximized();
    }
    return m_window != nullptr &&
           (m_window->windowStates().testFlag(Qt::WindowMaximized) ||
            m_window->visibility() == QWindow::Maximized);
}

bool AppShellController::eventFilter(QObject* watched, QEvent* event) {
    if ((watched == m_window || watched == m_boardWindow) && event != nullptr) {
        auto* targetWin = static_cast<QQuickWindow*>(watched);
        switch (event->type()) {
            case QEvent::MouseButtonPress: {
                const auto* mouseEvent = static_cast<QMouseEvent*>(event);
                if (targetWin == m_window && mouseEvent->button() == Qt::BackButton) {
                    emit navigationBackRequested();
                    return true;
                }
                if (targetWin == m_window && mouseEvent->button() == Qt::ForwardButton) {
                    emit navigationForwardRequested();
                    return true;
                }
                blurTextInputIfOutside(targetWin, mouseEvent->scenePosition());
                break;
            }
            case QEvent::KeyPress: {
                if (targetWin != m_window) break;
                const auto* keyEvent = static_cast<QKeyEvent*>(event);
                if (m_shortcutRecording) {
                    if (keyEvent->isAutoRepeat()) return true;
                    const Qt::KeyboardModifiers mods = keyEvent->modifiers() &
                        (Qt::ControlModifier | Qt::ShiftModifier | Qt::AltModifier | Qt::MetaModifier);
                    if (keyEvent->key() == Qt::Key_Escape && mods == Qt::NoModifier) {
                        emit shortcutRecordCancelled();
                        return true;
                    }
                    const QString seq =
                        formatKeyEventSequence(keyEvent->key(), static_cast<int>(keyEvent->modifiers()));
                    if (!seq.isEmpty()) {
                        emit shortcutKeyCaptured(seq);
                    }
                    return true;
                }
                break;
            }
            case QEvent::KeyRelease: {
                if (targetWin == m_window && m_shortcutRecording) {
                    return true;
                }
                break;
            }
            case QEvent::FocusOut:
            case QEvent::WindowDeactivate: {
                if (targetWin == m_window && m_shortcutRecording) {
                    setShortcutRecording(false);
                    emit shortcutRecordCancelled();
                }
                break;
            }
            default:
                break;
        }
    }
    return QObject::eventFilter(watched, event);
}

void AppShellController::blurActiveTextInput() {
    blurActiveTextInputIn(m_window);
    blurActiveTextInputIn(m_boardWindow);
}

void AppShellController::blurActiveTextInputIn(QQuickWindow* targetWin) {
    if (targetWin == nullptr) return;
    if (QQuickItem* focused = targetWin->activeFocusItem(); isTextInputItem(focused)) {
        focused->setFocus(false);
        if (targetWin == m_window) emit canvasFocusRequested();
    }
}

void AppShellController::blurTextInputIfOutside(QQuickWindow* targetWin, const QPointF& scenePos) {
    if (targetWin == nullptr) return;
    QQuickItem* focused = targetWin->activeFocusItem();
    const QQuickItem* container = isTextInputItem(focused) ? findFocusContainer(focused) : nullptr;
    if (container != nullptr && !container->contains(container->mapFromScene(scenePos))) {
        focused->setFocus(false);
        if (targetWin == m_window) emit canvasFocusRequested();
    }
}

void AppShellController::loadState() {
    const QJsonObject obj = JsonStore::readObject(m_configFilePath);
    if (obj.isEmpty()) return;
    auto bVal = [&](const char* k, bool def) { return obj.value(QLatin1String(k)).toBool(def); };
    auto iVal = [&](const char* k, int def, int lo, int hi) {
        return std::clamp(obj.value(QLatin1String(k)).toInt(def), lo, hi);
    };
    auto choice = [&](const char* k, std::initializer_list<const char*> opts, const char* def) {
        return PropUtil::normalizeChoice(obj.value(QLatin1String(k)).toString(), opts,
                                         QString::fromLatin1(def));
    };

    m_sidebarWidth = std::round(std::clamp(
        obj.value(QStringLiteral("sidebarWidth")).toDouble(kDefaultSidebarWidth), kMinSidebarWidth,
        kMaxSidebarWidth));
    m_sidebarCollapsed = bVal("sidebarCollapsed", false);
    m_dockPinned = bVal("dockPinned", true);
    m_inspectorPinned = bVal("inspectorPinned", false);
    m_showCardMeta = bVal("showCardMeta", true);
    m_showSubfolderContents = bVal("showSubfolderContents", true);
    m_folderIconSize = iVal("folderIconSize", kDefaultFolderIconSize, kMinFolderIconSize, kMaxFolderIconSize);
    m_themeMode = choice("themeMode", {"dark", "system"}, "light");
    m_uiLanguage = UiLanguage::normalizeSetting(obj.value(QStringLiteral("uiLanguage")).toString());
    m_activeViewMode = choice("activeViewMode", {"grid", "adaptive"}, "masonry");
    m_galleryColumns = iVal("galleryColumns", 5, kMinGalleryColumns, kMaxGalleryColumns);
    m_accentPreset = choice("accentPreset", {"cobalt", "emerald", "mono"}, "orange");
    m_iconStyle = PropUtil::normalizeChoice(
        obj.value(QStringLiteral("iconStyle")).toString().trimmed().toLower(), {"solid-color"},
        QStringLiteral("outline"));
    m_glassBlurEnabled = bVal("glassBlurEnabled", true);
    m_motionMode = choice("motionMode", {"full", "reduced"}, "system");
    m_lightboxDefaultBg = choice("lightboxDefaultBg", {"dark", "mid", "light", "checker"}, "auto");
    m_slideshowIntervalSec = iVal("slideshowIntervalSec", 3, 2, 30);
    m_thumbMode = choice("thumbMode", {"speed"}, "quality");
    const int rawBucket = iVal("thumbBucket", 0, 0, 1024);
    m_thumbBucket = (rawBucket <= 0) ? 0 : quantizeStandardBucket(rawBucket);
    m_thumbGenMode = choice("thumbGenMode", {"on_demand"}, "background");
    m_thumbDiskQuotaMb = iVal("thumbDiskQuotaMb", 4096, 512, 65536);
    m_syncThumbsToLibrary = bVal("syncThumbsToLibrary", false);
    m_indexedDropPolicy = choice("indexedDropPolicy", {"move", "reference"}, "ask");
    m_closeToTray = bVal("closeToTray", false);
    m_boardWindowAlwaysOnTop = bVal("boardWindowAlwaysOnTop", false);
    const QJsonValue bxVal = obj.value(QStringLiteral("boardWindowX"));
    const QJsonValue byVal = obj.value(QStringLiteral("boardWindowY"));
    const QJsonValue hasPosVal = obj.value(QStringLiteral("boardWindowHasPos"));
    m_boardWinX = bxVal.toInt(0);
    m_boardWinY = byVal.toInt(0);
    if (hasPosVal.isBool()) {
        m_hasBoardWinPos = hasPosVal.toBool();
    } else {
        // 兼容旧版配置：仅当同时保存了数值坐标且不为旧哨兵 (-1, -1) 时视为有效位置
        m_hasBoardWinPos = bxVal.isDouble() && byVal.isDouble() && !(m_boardWinX == -1 && m_boardWinY == -1);
    }
    m_boardWinWidth = iVal("boardWindowWidth", kDefaultBoardWindowWidth, kMinBoardWindowWidth, 16384);
    m_boardWinHeight =
        iVal("boardWindowHeight", kDefaultBoardWindowHeight, kMinBoardWindowHeight, 16384);
    m_shortcutOverrides.clear();
    const QJsonObject scObj = obj.value(QStringLiteral("shortcutOverrides")).toObject();
    for (auto it = scObj.constBegin(); it != scObj.constEnd(); ++it) {
        const QString k = it.key().trimmed();
        const QString v = QKeySequence::fromString(it.value().toString().trimmed(),
                                                   QKeySequence::PortableText)
                              .toString(QKeySequence::PortableText);
        if (!k.isEmpty() && !v.isEmpty()) {
            m_shortcutOverrides.insert(k, v);
        }
    }
}

void AppShellController::scheduleSaveState() {
    if (m_suppressSave || m_configFilePath.isEmpty()) return;
    m_saveDirty = true;
    m_saveDebounceTimer.start();
}

void AppShellController::saveState() const {
    if (m_suppressSave || m_configFilePath.isEmpty()) return;
    m_saveDirty = false;
    QJsonObject scObj;
    for (auto it = m_shortcutOverrides.constBegin(); it != m_shortcutOverrides.constEnd(); ++it) {
        const QString v = it.value().toString().trimmed();
        if (!it.key().isEmpty() && !v.isEmpty()) {
            scObj.insert(it.key(), v);
        }
    }
    JsonStore::writeAtomicJson(
        m_configFilePath,
        QJsonObject{
            {QStringLiteral("sidebarWidth"), m_sidebarWidth},
            {QStringLiteral("sidebarCollapsed"), m_sidebarCollapsed},
            {QStringLiteral("dockPinned"), m_dockPinned},
            {QStringLiteral("inspectorPinned"), m_inspectorPinned},
            {QStringLiteral("showCardMeta"), m_showCardMeta},
            {QStringLiteral("showSubfolderContents"), m_showSubfolderContents},
            {QStringLiteral("folderIconSize"), m_folderIconSize},
            {QStringLiteral("themeMode"), m_themeMode},
            {QStringLiteral("uiLanguage"), m_uiLanguage},
            {QStringLiteral("accentPreset"), m_accentPreset},
            {QStringLiteral("iconStyle"), m_iconStyle},
            {QStringLiteral("glassBlurEnabled"), m_glassBlurEnabled},
            {QStringLiteral("motionMode"), m_motionMode},
            {QStringLiteral("lightboxDefaultBg"), m_lightboxDefaultBg},
            {QStringLiteral("slideshowIntervalSec"), m_slideshowIntervalSec},
            {QStringLiteral("thumbMode"), m_thumbMode},
            {QStringLiteral("thumbBucket"), m_thumbBucket},
            {QStringLiteral("thumbGenMode"), m_thumbGenMode},
            {QStringLiteral("thumbDiskQuotaMb"), m_thumbDiskQuotaMb},
            {QStringLiteral("syncThumbsToLibrary"), m_syncThumbsToLibrary},
            {QStringLiteral("indexedDropPolicy"), m_indexedDropPolicy},
            {QStringLiteral("closeToTray"), m_closeToTray},
            {QStringLiteral("activeViewMode"), m_activeViewMode},
            {QStringLiteral("galleryColumns"), m_galleryColumns},
            {QStringLiteral("boardWindowAlwaysOnTop"), m_boardWindowAlwaysOnTop},
            {QStringLiteral("boardWindowHasPos"), m_hasBoardWinPos},
            {QStringLiteral("boardWindowX"), m_boardWinX},
            {QStringLiteral("boardWindowY"), m_boardWinY},
            {QStringLiteral("boardWindowWidth"), m_boardWinWidth},
            {QStringLiteral("boardWindowHeight"), m_boardWinHeight},
            {QStringLiteral("shortcutOverrides"), scObj},
        });
}

}  // namespace miaopic
