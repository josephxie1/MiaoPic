#include <QFont>
#include <QFontInfo>
#include <QFontMetricsF>
#include <QGuiApplication>
#include <QMouseEvent>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickWindow>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>
#include <QTextLayout>

#include <cmath>
#include <memory>
#include <thread>

#ifdef Q_OS_WIN
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#endif

#include "controllers/AppShellController.h"
#include "controllers/UpdateController.h"
#include "items/MasonryViewportItem.h"
#include "layout/LayoutIndex.h"
#include "layout/MasonrySourceBase.h"
#include "platform/DisplayTierProbe.h"
#include "platform/FontLoader.h"
#include "platform/HdrDisplayMonitor.h"
#include "platform/SystemTrayHelper.h"

namespace {

class EpochTestMasonrySource final : public miaopic::MasonrySourceBase {
public:
    explicit EpochTestMasonrySource(QObject* parent = nullptr) : MasonrySourceBase(parent) {}

    [[nodiscard]] std::shared_ptr<const miaopic::LayoutBuffer> buffer() const override {
        return m_buffer;
    }
    [[nodiscard]] std::shared_ptr<const miaopic::LayoutIndex> index() const override {
        return m_index;
    }
    [[nodiscard]] uint64_t dataEpoch() const noexcept override { return m_epoch; }
    [[nodiscard]] QString thumbnailUrlForIndex(uint32_t idx) const override {
        return QStringLiteral("image://miaopic-thumb/%1_%2").arg(m_prefix).arg(idx);
    }
    [[nodiscard]] QString cardTitleForIndex(uint32_t idx) const override {
        return QStringLiteral("%1 Title %2").arg(m_titlePrefix).arg(idx);
    }
    [[nodiscard]] QString cardAssetIdForIndex(uint32_t idx) const override {
        return QStringLiteral("%1_%2").arg(m_prefix).arg(idx);
    }

    void setDataset(const QString& prefix, const QString& titlePrefix) {
        m_prefix = prefix;
        m_titlePrefix = titlePrefix;
        ++m_epoch;
    }

    void recompute(double width, int count, int cols) {
        MiaoFfiLayoutConfig cfg{};
        cfg.container_width = width;
        cfg.column_count = static_cast<uint32_t>(cols);
        cfg.gap = 12.0;
        cfg.footer_height = 44.0;
        cfg.sub_folders_offset_y = 0.0;
        QString err;
        m_buffer = miaopic::LayoutBuffer::computeMock(cfg, static_cast<uint32_t>(count), 1337ULL, &err);
        if (m_buffer) {
            auto idx = std::make_shared<miaopic::LayoutIndex>();
            idx->build(m_buffer->cards());
            m_index = std::move(idx);
        } else {
            m_index.reset();
        }
        emit layoutUpdated();
    }

private:
    QString m_prefix = QStringLiteral("setA");
    QString m_titlePrefix = QStringLiteral("Alpha");
    uint64_t m_epoch = 1;
    std::shared_ptr<miaopic::LayoutBuffer> m_buffer;
    std::shared_ptr<miaopic::LayoutIndex> m_index;
};

}  // namespace

class AppShellTest final : public QObject {
    Q_OBJECT

private slots:
    void sidebarWidthClampingAndPersistenceRoundTrip() {
        QTemporaryDir cfgDir;
        QVERIFY(cfgDir.isValid());

        {
            miaopic::AppShellController ctrl(nullptr);
            ctrl.initialize(cfgDir.path());
            QCOMPARE(ctrl.sidebarWidth(), miaopic::AppShellController::kDefaultSidebarWidth);
            QVERIFY(!ctrl.sidebarCollapsed());
            QVERIFY(ctrl.dockPinned());
            QCOMPARE(ctrl.themeMode(), QStringLiteral("light"));
            QVERIFY(!ctrl.isDarkTheme());
            QVERIFY(!ctrl.inspectorPinned());
            QVERIFY(ctrl.showCardMeta());

            // 越界夹紧校验
            ctrl.setSidebarWidth(90.0);
            QCOMPARE(ctrl.sidebarWidth(), miaopic::AppShellController::kMinSidebarWidth);
            ctrl.setSidebarWidth(480.0);
            QCOMPARE(ctrl.sidebarWidth(), miaopic::AppShellController::kMaxSidebarWidth);

            ctrl.setSidebarWidth(200.0);
            ctrl.setSidebarCollapsed(true);
            ctrl.setDockPinned(false);
            ctrl.toggleTheme();
            QCOMPARE(ctrl.themeMode(), QStringLiteral("dark"));
            QVERIFY(ctrl.isDarkTheme());
            QCOMPARE(ctrl.motionMode(), QStringLiteral("system"));
            ctrl.setMotionMode(QStringLiteral("reduced"));
            QCOMPARE(ctrl.motionMode(), QStringLiteral("reduced"));
            QVERIFY(ctrl.reducedMotion());
            ctrl.setInspectorPinned(true);
            ctrl.setShowCardMeta(false);
            ctrl.setActiveViewMode(QStringLiteral("grid"));
            ctrl.setGalleryColumns(1);
            QCOMPARE(ctrl.galleryColumns(), miaopic::AppShellController::kMinGalleryColumns);
            ctrl.setGalleryColumns(99);
            QCOMPARE(ctrl.galleryColumns(), miaopic::AppShellController::kMaxGalleryColumns);
            ctrl.setGalleryColumns(6);
            ctrl.saveState();
        }

        // 重启恢复校验
        {
            miaopic::AppShellController ctrl2(nullptr);
            ctrl2.initialize(cfgDir.path());
            QCOMPARE(ctrl2.sidebarWidth(), 200.0);
            QVERIFY(ctrl2.sidebarCollapsed());
            QVERIFY(!ctrl2.dockPinned());
            QCOMPARE(ctrl2.themeMode(), QStringLiteral("dark"));
            QVERIFY(ctrl2.isDarkTheme());
            QCOMPARE(ctrl2.motionMode(), QStringLiteral("reduced"));
            QVERIFY(ctrl2.reducedMotion());
            ctrl2.setMotionMode(QStringLiteral("full"));
            QVERIFY(!ctrl2.reducedMotion());
            QVERIFY(ctrl2.inspectorPinned());
            QVERIFY(!ctrl2.showCardMeta());
            QCOMPARE(ctrl2.activeViewMode(), QStringLiteral("grid"));
            QCOMPARE(ctrl2.galleryColumns(), 6);
        }
    }

    void defaultWindowSizeScalesFrom4K() {
        // 4K (3840×2160) @ 100% -> 2200×1600
        QCOMPARE(miaopic::AppShellController::computeDefaultWindowSize(
                     QSize(3840, 2160), 1.0, QRect(0, 0, 3840, 2112)),
                 QSize(2200, 1600));

        // 4K (3840×2160) @ 150% -> 逻辑 1467×1067（物理约 2200×1600）
        QCOMPARE(miaopic::AppShellController::computeDefaultWindowSize(
                     QSize(2560, 1440), 1.5, QRect(0, 0, 2560, 1392)),
                 QSize(1467, 1067));

        // 2.5K (2560×1440) @ 100% -> 等比缩放 2/3 -> 1467×1067
        QCOMPARE(miaopic::AppShellController::computeDefaultWindowSize(
                     QSize(2560, 1440), 1.0, QRect(0, 0, 2560, 1400)),
                 QSize(1467, 1067));

        // 1080p (1920×1080) @ 100% -> 等比缩放 1/2 -> 1100×800
        QCOMPARE(miaopic::AppShellController::computeDefaultWindowSize(
                     QSize(1920, 1080), 1.0, QRect(0, 0, 1920, 1040)),
                 QSize(1100, 800));

        // 1080p (1920×1080) @ 125% -> 宽度下限夹紧到 900，高度 640
        QCOMPARE(miaopic::AppShellController::computeDefaultWindowSize(
                     QSize(1536, 864), 1.25, QRect(0, 0, 1536, 824)),
                 QSize(900, 640));
    }

    void ratingToggleSemanticsAndInspectorToggle() {
        miaopic::AppShellController ctrl(nullptr);
        QCOMPARE(ctrl.activeRating(), 0);

        ctrl.toggleRating(4);
        QCOMPARE(ctrl.activeRating(), 4);
        // 再点同一颗星清零
        ctrl.toggleRating(4);
        QCOMPARE(ctrl.activeRating(), 0);
        // 切换不同星级
        ctrl.toggleRating(5);
        QCOMPARE(ctrl.activeRating(), 5);
        ctrl.toggleRating(2);
        QCOMPARE(ctrl.activeRating(), 2);

        QVERIFY(!ctrl.inspectorOpen());
        ctrl.toggleInspector();
        QVERIFY(ctrl.inspectorOpen());
        ctrl.toggleInspector();
        QVERIFY(!ctrl.inspectorOpen());
    }

    void windowMaximizeAndRestoreWorks() {
        QQuickWindow win;
        win.setWidth(960);
        win.setHeight(640);
        win.setMinimumWidth(860);
        win.setMinimumHeight(560);
        win.show();
        QVERIFY(QTest::qWaitForWindowExposed(&win, 3000));

        miaopic::AppShellController ctrl(nullptr);
        ctrl.attachWindow(&win);
        ctrl.setTitleBarHeight(40.0);
        ctrl.setMaximizeButtonRect(860.0, 0.0, 44.0, 39.0);

        QVERIFY(!ctrl.windowMaximized());
        const int normalW = win.width();

#ifdef Q_OS_WIN
        auto verifyClientMatchesQt = [&win](const char* stage) {
            if (QGuiApplication::platformName().compare(QStringLiteral("windows"), Qt::CaseInsensitive) != 0) {
                return;
            }
            QTest::qWait(80);
            const auto hwnd = reinterpret_cast<HWND>(win.winId());
            RECT cr{};
            GetClientRect(hwnd, &cr);
            const double dpr = win.devicePixelRatio();
            const int qtPxW = qRound(win.width() * dpr);
            const int qtPxH = qRound(win.height() * dpr);
            const int clientW = cr.right - cr.left;
            const int clientH = cr.bottom - cr.top;
            qInfo() << "[FramelessCheck]" << stage
                    << "dpr=" << dpr
                    << "qtPx=" << QSize(qtPxW, qtPxH)
                    << "clientPx=" << QSize(clientW, clientH);
            QVERIFY2(qAbs(qtPxW - clientW) <= 2 && qAbs(qtPxH - clientH) <= 2,
                     qPrintable(QStringLiteral("%1: qtPx(%2x%3) != clientPx(%4x%5)")
                                    .arg(QString::fromLatin1(stage))
                                    .arg(qtPxW).arg(qtPxH).arg(clientW).arg(clientH)));
        };
        verifyClientMatchesQt("normal");
#endif

        ctrl.toggleMaximizeWindow();
        QTRY_VERIFY_WITH_TIMEOUT(ctrl.windowMaximized(), 2000);
#ifdef Q_OS_WIN
        verifyClientMatchesQt("maximized");
#endif

#ifdef Q_OS_WIN
        if (QGuiApplication::platformName().compare(QStringLiteral("windows"), Qt::CaseInsensitive) == 0) {
            const auto hwnd = reinterpret_cast<HWND>(win.winId());
            QVERIFY(IsZoomed(hwnd) != FALSE);
            QVERIFY(win.width() > normalW);

            // 模拟 Win32 HTMAXBUTTON 按下 + 抬起 → 还原窗口
            SendMessageW(hwnd, WM_NCLBUTTONDOWN, HTMAXBUTTON, 0);
            SendMessageW(hwnd, WM_NCLBUTTONUP, HTMAXBUTTON, 0);
            QTRY_VERIFY_WITH_TIMEOUT(!ctrl.windowMaximized(), 2000);
            QVERIFY(IsZoomed(hwnd) == FALSE);

            // 模拟 Win32 标题栏双击（HTCAPTION）→ 再次最大化
            SendMessageW(hwnd, WM_NCLBUTTONDBLCLK, HTCAPTION, 0);
            QTRY_VERIFY_WITH_TIMEOUT(ctrl.windowMaximized(), 2000);
            QVERIFY(IsZoomed(hwnd) != FALSE);
        }
#else
        Q_UNUSED(normalW);
#endif

        ctrl.toggleMaximizeWindow();
        QTRY_VERIFY_WITH_TIMEOUT(!ctrl.windowMaximized(), 2000);
        ctrl.attachWindow(nullptr);
    }

    void clickOutsideTextInputBlursFocus() {
        QQmlEngine engine;
        QQmlComponent comp(&engine);
        comp.setData(
            "import QtQuick\n"
            "Window {\n"
            "  width: 600; height: 400; visible: true\n"
            "  Rectangle {\n"
            "    id: box; property bool omniBarFocusContainer: true\n"
            "    x: 100; y: 10; width: 200; height: 30\n"
            "    TextInput { id: inp; objectName: 'omniInput'; anchors.fill: parent }\n"
            "  }\n"
            "}\n",
            QUrl());
        QVERIFY2(!comp.isError(), qPrintable(comp.errorString()));
        std::unique_ptr<QObject> obj(comp.create());
        auto* win = qobject_cast<QQuickWindow*>(obj.get());
        QVERIFY(win != nullptr);
        QVERIFY(QTest::qWaitForWindowExposed(win, 3000));

        auto* input = win->findChild<QQuickItem*>(QStringLiteral("omniInput"));
        QVERIFY(input != nullptr);

        miaopic::AppShellController ctrl(nullptr);
        ctrl.attachWindow(win);
        QSignalSpy focusSpy(&ctrl, &miaopic::AppShellController::canvasFocusRequested);

        input->forceActiveFocus();
        QVERIFY(input->hasActiveFocus());

        // 点击 Omni-Bar 内部不应失焦
        QTest::mousePress(win, Qt::LeftButton, Qt::NoModifier, QPoint(150, 20));
        QTest::mouseRelease(win, Qt::LeftButton, Qt::NoModifier, QPoint(150, 20));
        QVERIFY(input->hasActiveFocus());
        QCOMPARE(focusSpy.count(), 0);

        // 点击 Omni-Bar 外部应立即退出编辑态并交还画布焦点
        QTest::mousePress(win, Qt::LeftButton, Qt::NoModifier, QPoint(300, 250));
        QTest::mouseRelease(win, Qt::LeftButton, Qt::NoModifier, QPoint(300, 250));
        QVERIFY(!input->hasActiveFocus());
        QCOMPARE(focusSpy.count(), 1);

        ctrl.attachWindow(nullptr);
    }

    void hdrDisplayMonitorTracksStateAndTogglesSimulateSdr() {
        miaopic::HdrDisplayMonitor monitor(nullptr);
        QVERIFY(monitor.sdrWhiteLevelNits() >= 80.0f && monitor.sdrWhiteLevelNits() <= 600.0f);
        QVERIFY(monitor.sdrScale() >= 1.0f);
        QVERIFY(monitor.hdrHeadroom() >= 1.0f);
        QVERIFY(!monitor.displayStatusLabel().isEmpty());

        QSignalSpy spy(&monitor, &miaopic::HdrDisplayMonitor::displayStateChanged);
        QVERIFY(!monitor.simulateSdr());
        monitor.toggleSimulateSdr();
        QVERIFY(monitor.simulateSdr());
        QVERIFY(!monitor.effectiveHdrOutput());
        QCOMPARE(spy.count(), 1);

        monitor.toggleSimulateSdr();
        QVERIFY(!monitor.simulateSdr());
        QCOMPARE(monitor.effectiveHdrOutput(), monitor.hdrDisplayActive());
        QCOMPARE(spy.count(), 2);

        // RHI 回填 SDR 不支持时必须安全回落
        monitor.applyRhiSwapChainHint(false, 203.0f, 203.0f);
        QVERIFY(!monitor.hdrDisplayActive());
        QVERIFY(!monitor.effectiveHdrOutput());
        QCOMPARE(monitor.hdrHeadroom(), 1.0f);
    }

    void displayTierProbeAndThumbSettingsPersistence() {
        // 1) 离散 4 档分辨率探针校验（S / M / L / XL）
        const auto s = miaopic::computeDisplayTierProfile(1920, 1.0);
        QCOMPARE(s.tierName, QStringLiteral("S"));
        QCOMPARE(s.tierCode, uint8_t(0));
        QCOMPARE(s.speedBucket, 384);
        QCOMPARE(s.qualityBucket, 512);

        const auto m = miaopic::computeDisplayTierProfile(2560, 1.0);
        QCOMPARE(m.tierName, QStringLiteral("M"));
        QCOMPARE(m.tierCode, uint8_t(1));
        QCOMPARE(m.speedBucket, 384);
        QCOMPARE(m.qualityBucket, 512);

        const auto mHiDpi = miaopic::computeDisplayTierProfile(2880, 1.5);
        QCOMPARE(mHiDpi.tierName, QStringLiteral("M"));
        QCOMPARE(mHiDpi.qualityBucket, 768);

        const auto l = miaopic::computeDisplayTierProfile(3840, 1.5);
        QCOMPARE(l.tierName, QStringLiteral("L"));
        QCOMPARE(l.tierCode, uint8_t(2));
        QCOMPARE(l.speedBucket, 512);
        QCOMPARE(l.qualityBucket, 768);

        // 4K @ 200% 与 4K @ 150% 物理宽相同，统一使用 768 桶避免 DPR 倒挂与 LRU 抖动
        const auto l200 = miaopic::computeDisplayTierProfile(3840, 2.0);
        QCOMPARE(l200.tierName, QStringLiteral("L"));
        QCOMPARE(l200.speedBucket, 512);
        QCOMPARE(l200.qualityBucket, 768);

        // 5K/6K 磁盘桶统一封顶 768，特写大图交由内存静止 LOD 承接
        const auto xl = miaopic::computeDisplayTierProfile(5120, 2.0);
        QCOMPARE(xl.tierName, QStringLiteral("XL"));
        QCOMPARE(xl.tierCode, uint8_t(3));
        QCOMPARE(xl.speedBucket, 512);
        QCOMPARE(xl.qualityBucket, 768);

        QCOMPARE(miaopic::quantizeStandardBucket(240), 384);
        QCOMPARE(miaopic::quantizeStandardBucket(480), 512);
        QCOMPARE(miaopic::quantizeStandardBucket(700), 768);
        QCOMPARE(miaopic::quantizeStandardBucket(1200), 768);

        // 2) 缩略图三档胶囊覆写、配额与跨设备同步配置持久化往返
        QTemporaryDir cfgDir;
        QVERIFY(cfgDir.isValid());
        {
            miaopic::AppShellController ctrl(nullptr);
            ctrl.initialize(cfgDir.path());
            QCOMPARE(ctrl.thumbMode(), QStringLiteral("quality"));
            QCOMPARE(ctrl.thumbBucket(), 0);
            QCOMPARE(ctrl.thumbGenMode(), QStringLiteral("background"));
            QCOMPARE(ctrl.thumbDiskQuotaMb(), 4096);
            QVERIFY(!ctrl.syncThumbsToLibrary());
            QVERIFY(ctrl.showSubfolderContents());

            ctrl.setThumbMode(QStringLiteral("speed"));
            QCOMPARE(ctrl.thumbMode(), QStringLiteral("speed"));
            // 选取三档胶囊（如均衡 512）应自动保持 quality 高画质采样并锁定 512 桶
            ctrl.setThumbBucket(512);
            QCOMPARE(ctrl.thumbBucket(), 512);
            QCOMPARE(ctrl.recommendedThumbBucket(), 512);
            QCOMPARE(ctrl.thumbMode(), QStringLiteral("quality"));
            ctrl.setThumbGenMode(QStringLiteral("on_demand"));
            QCOMPARE(ctrl.thumbGenMode(), QStringLiteral("on_demand"));
            ctrl.setThumbDiskQuotaMb(100);
            QCOMPARE(ctrl.thumbDiskQuotaMb(), 512);
            ctrl.setThumbDiskQuotaMb(8192);
            ctrl.setSyncThumbsToLibrary(true);
            ctrl.setShowSubfolderContents(false);
            ctrl.saveState();
        }
        {
            miaopic::AppShellController ctrl2(nullptr);
            ctrl2.initialize(cfgDir.path());
            QCOMPARE(ctrl2.thumbMode(), QStringLiteral("quality"));
            QCOMPARE(ctrl2.thumbBucket(), 512);
            QCOMPARE(ctrl2.recommendedThumbBucket(), 512);
            QCOMPARE(ctrl2.thumbGenMode(), QStringLiteral("on_demand"));
            QCOMPARE(ctrl2.thumbDiskQuotaMb(), 8192);
            QVERIFY(ctrl2.syncThumbsToLibrary());
            QVERIFY(!ctrl2.showSubfolderContents());
        }
    }

    void sarasaBundledFontLoadsAndResolvesStaticWeights() {
        const auto fontSummary = miaopic::FontLoader::installApplicationFonts(*qApp);
        QVERIFY2(fontSummary.usingBundledPrimary, "Bundled Sarasa UI SC font must load for text test");
        QCOMPARE(fontSummary.uiFamily, QStringLiteral("Sarasa UI SC"));
        QVERIFY2((qApp->font().styleStrategy() & QFont::NoSubpixelAntialias) != 0,
                 "Default application font must enforce grayscale antialiasing without RGB subpixel fringing");
        QCOMPARE(qApp->font().hintingPreference(), QFont::PreferNoHinting);

        QFont regular(fontSummary.uiFamily);
        regular.setPixelSize(14);
        regular.setWeight(QFont::Normal);
        regular.setHintingPreference(QFont::PreferNoHinting);
        QCOMPARE(QFontInfo(regular).family(), QStringLiteral("Sarasa UI SC"));
        QCOMPARE(QFontInfo(regular).weight(), int(QFont::Normal));

        QFont semiBold(fontSummary.uiFamily);
        semiBold.setPixelSize(14);
        semiBold.setWeight(QFont::DemiBold);
        semiBold.setHintingPreference(QFont::PreferNoHinting);
        QCOMPARE(QFontInfo(semiBold).family(), QStringLiteral("Sarasa UI SC"));
        QCOMPARE(QFontInfo(semiBold).weight(), int(QFont::DemiBold));

        const QString sample = QStringLiteral("瀑布流 网格 等高行 · 粘贴剪贴板图片 (Ctrl+V) 3840×2160");
        const QFontMetricsF fm(regular);
        QVERIFY(fm.horizontalAdvance(sample) > 120.0);
        QVERIFY(fm.height() >= 14.0);

        const QString elided = fm.elidedText(sample, Qt::ElideRight, 60.0);
        QVERIFY(elided != sample);
        QVERIFY(fm.horizontalAdvance(elided) <= 62.0);

        QTextLayout layout(sample, semiBold);
        layout.beginLayout();
        int lines = 0;
        while (true) {
            QTextLine line = layout.createLine();
            if (!line.isValid()) break;
            line.setLineWidth(90.0);
            ++lines;
        }
        layout.endLayout();
        QVERIFY(lines >= 2);
    }

    void shortcutOverridesFormatAndPersistenceRoundTrip() {
        QTemporaryDir cfgDir;
        QVERIFY(cfgDir.isValid());

        {
            miaopic::AppShellController ctrl(nullptr);
            ctrl.initialize(cfgDir.path());
            QVERIFY(ctrl.shortcutOverrides().isEmpty());

            // 纯修饰键应返回空串，组合键规范输出 PortableText
            QCOMPARE(ctrl.formatKeyEventSequence(Qt::Key_Control, Qt::ControlModifier), QString());
            QCOMPARE(ctrl.formatKeyEventSequence(Qt::Key_Shift, Qt::ShiftModifier), QString());
            QCOMPARE(ctrl.formatKeyEventSequence(Qt::Key_Z, Qt::ControlModifier | Qt::ShiftModifier),
                     QStringLiteral("Ctrl+Shift+Z"));
            QCOMPARE(ctrl.formatKeyEventSequence(Qt::Key_Left, Qt::AltModifier),
                     QStringLiteral("Alt+Left"));
            QCOMPARE(ctrl.formatKeyEventSequence(Qt::Key_F2, Qt::NoModifier),
                     QStringLiteral("F2"));
            QCOMPARE(ctrl.formatKeyEventSequence(Qt::Key_Backtab, Qt::ShiftModifier),
                     QStringLiteral("Shift+Tab"));

            QSignalSpy spy(&ctrl, &miaopic::AppShellController::shortcutOverridesChanged);
            ctrl.setShortcutOverride(QStringLiteral("seqToggleTheme"), QStringLiteral("Ctrl+Shift+T"));
            ctrl.setShortcutOverride(QStringLiteral("seqRename"), QStringLiteral("F3"));
            QCOMPARE(spy.count(), 2);
            QCOMPARE(ctrl.shortcutOverrides().value(QStringLiteral("seqToggleTheme")).toString(),
                     QStringLiteral("Ctrl+Shift+T"));
            QCOMPARE(ctrl.shortcutOverrides().value(QStringLiteral("seqRename")).toString(),
                     QStringLiteral("F3"));
            ctrl.saveState();
        }

        // 重启后自定义快捷键持久恢复，且支持单项还原与全部重置
        {
            miaopic::AppShellController ctrl2(nullptr);
            ctrl2.initialize(cfgDir.path());
            QCOMPARE(ctrl2.shortcutOverrides().value(QStringLiteral("seqToggleTheme")).toString(),
                     QStringLiteral("Ctrl+Shift+T"));
            QCOMPARE(ctrl2.shortcutOverrides().value(QStringLiteral("seqRename")).toString(),
                     QStringLiteral("F3"));

            ctrl2.resetShortcutOverride(QStringLiteral("seqRename"));
            QVERIFY(!ctrl2.shortcutOverrides().contains(QStringLiteral("seqRename")));
            QVERIFY(ctrl2.shortcutOverrides().contains(QStringLiteral("seqToggleTheme")));

            ctrl2.resetAllShortcuts();
            QVERIFY(ctrl2.shortcutOverrides().isEmpty());
        }
    }

    void detachedBoardWindowStateAndGeometryClamping() {
        QTemporaryDir cfgDir;
        QVERIFY(cfgDir.isValid());

        {
            miaopic::AppShellController ctrl(nullptr);
            ctrl.initialize(cfgDir.path());
            QVERIFY(!ctrl.boardDetached());
            QVERIFY(!ctrl.boardWindowAlwaysOnTop());

            ctrl.setBoardDetached(true);
            QVERIFY(ctrl.boardDetached());
            ctrl.setBoardWindowAlwaysOnTop(true);
            QVERIFY(ctrl.boardWindowAlwaysOnTop());
            ctrl.saveBoardWindowGeometry(120, 80, 960, 680);
            ctrl.saveState();
            ctrl.setBoardDetached(false);
            QVERIFY(!ctrl.boardDetached());
        }

        {
            miaopic::AppShellController ctrl2(nullptr);
            ctrl2.initialize(cfgDir.path());
            QVERIFY(ctrl2.boardWindowAlwaysOnTop());
            const QVariantMap geo = ctrl2.resolveBoardWindowGeometry();
            QVERIFY(geo.value(QStringLiteral("width")).toInt() >= miaopic::AppShellController::kMinBoardWindowWidth);
            QVERIFY(geo.value(QStringLiteral("height")).toInt() >= miaopic::AppShellController::kMinBoardWindowHeight);

            // 离屏超远坐标应自动钳制回当前屏幕可用区域
            ctrl2.saveBoardWindowGeometry(99999, 99999, 900, 600);
            const QVariantMap clamped = ctrl2.resolveBoardWindowGeometry();
            QVERIFY(clamped.value(QStringLiteral("x")).toInt() < 50000);
            QVERIFY(clamped.value(QStringLiteral("y")).toInt() < 50000);
        }
    }

    void folderIconSizeClampingPersistenceAndReset() {
        QTemporaryDir cfgDir;
        QVERIFY(cfgDir.isValid());

        {
            miaopic::AppShellController ctrl(nullptr);
            ctrl.initialize(cfgDir.path());
            QCOMPARE(ctrl.folderIconSize(), miaopic::AppShellController::kDefaultFolderIconSize);

            ctrl.setFolderIconSize(50);
            QCOMPARE(ctrl.folderIconSize(), miaopic::AppShellController::kMinFolderIconSize);
            ctrl.setFolderIconSize(999);
            QCOMPARE(ctrl.folderIconSize(), miaopic::AppShellController::kMaxFolderIconSize);

            ctrl.setFolderIconSize(232);
            QCOMPARE(ctrl.folderIconSize(), 232);
            ctrl.saveState();
        }

        {
            miaopic::AppShellController ctrl2(nullptr);
            ctrl2.initialize(cfgDir.path());
            QCOMPARE(ctrl2.folderIconSize(), 232);

            ctrl2.resetUiDefaults();
            QCOMPARE(ctrl2.folderIconSize(), miaopic::AppShellController::kDefaultFolderIconSize);
        }
    }

    void iconStylePersistenceNormalizationAndReset() {
        QTemporaryDir cfgDir;
        QVERIFY(cfgDir.isValid());

        {
            miaopic::AppShellController ctrl(nullptr);
            ctrl.initialize(cfgDir.path());
            QCOMPARE(ctrl.iconStyle(), QStringLiteral("outline"));

            QSignalSpy spy(&ctrl, &miaopic::AppShellController::iconStyleChanged);
            ctrl.setIconStyle(QStringLiteral("unknown-style"));
            QCOMPARE(ctrl.iconStyle(), QStringLiteral("outline"));
            QCOMPARE(spy.count(), 0);

            ctrl.setIconStyle(QStringLiteral("SOLID-COLOR"));
            QCOMPARE(ctrl.iconStyle(), QStringLiteral("solid-color"));
            QCOMPARE(spy.count(), 1);

            ctrl.setIconStyle(QStringLiteral("solid-color"));
            QCOMPARE(spy.count(), 1);
            ctrl.saveState();
        }

        {
            miaopic::AppShellController ctrl2(nullptr);
            ctrl2.initialize(cfgDir.path());
            QCOMPARE(ctrl2.iconStyle(), QStringLiteral("solid-color"));

            ctrl2.resetUiDefaults();
            QCOMPARE(ctrl2.iconStyle(), QStringLiteral("outline"));
        }
    }

    void closeToTrayPersistenceAndWindowLifecycle() {
        QTemporaryDir cfgDir;
        QVERIFY(cfgDir.isValid());

        // 1) 配置持久化与恢复默认校验
        {
            miaopic::AppShellController ctrl(nullptr);
            ctrl.initialize(cfgDir.path());
            QVERIFY(!ctrl.closeToTray());

            QSignalSpy spy(&ctrl, &miaopic::AppShellController::closeToTrayChanged);
            ctrl.setCloseToTray(true);
            QVERIFY(ctrl.closeToTray());
            QCOMPARE(spy.count(), 1);
            ctrl.setCloseToTray(true);
            QCOMPARE(spy.count(), 1);
            ctrl.saveState();
        }
        {
            miaopic::AppShellController ctrl2(nullptr);
            ctrl2.initialize(cfgDir.path());
            QVERIFY(ctrl2.closeToTray());
            ctrl2.resetUiDefaults();
            QVERIFY(!ctrl2.closeToTray());
        }

        // 2) 窗口隐藏到托盘、恢复与系统关机放行状态机校验
        QQuickWindow win;
        win.resize(960, 640);
        win.show();
        QVERIFY(QTest::qWaitForWindowExposed(&win, 3000));

        miaopic::AppShellController ctrl(nullptr);
        ctrl.initialize(cfgDir.path());
        ctrl.setTraySupportOverrideForTest(true);
        ctrl.attachWindow(&win);

        QVERIFY(ctrl.traySupported());
        QVERIFY(!ctrl.closeToTray());
        QVERIFY(!ctrl.trayActive());
        QVERIFY(!ctrl.shouldHideToTrayOnClose());
        QVERIFY(QGuiApplication::quitOnLastWindowClosed());

        // 开启「关闭到托盘」后，托盘激活且关闭主窗口会被拦截为隐藏
        ctrl.setCloseToTray(true);
        QVERIFY(ctrl.trayActive());
        QVERIFY(ctrl.shouldHideToTrayOnClose());
        QVERIFY(!QGuiApplication::quitOnLastWindowClosed());

        // 隐藏到托盘并校验窗口隐藏与保持后台存活
        ctrl.hideMainWindowToTray(true);
        QVERIFY(ctrl.hiddenInTray());
        QVERIFY(!win.isVisible());
        QVERIFY(!QGuiApplication::quitOnLastWindowClosed());

        // 通过 raiseMainWindow() / 托盘激活恢复主窗口
        ctrl.raiseMainWindow();
        QVERIFY(!ctrl.hiddenInTray());
        QVERIFY(win.isVisible());

        // 隐藏在托盘时若外部关闭「关闭到托盘」开关，必须自动恢复窗口并卸载托盘
        ctrl.hideMainWindowToTray(false);
        QVERIFY(ctrl.hiddenInTray());
        QVERIFY(!win.isVisible());
        ctrl.setCloseToTray(false);
        QVERIFY(!ctrl.hiddenInTray());
        QVERIFY(win.isVisible());
        QVERIFY(!ctrl.trayActive());
        QVERIFY(!ctrl.shouldHideToTrayOnClose());
        QVERIFY(QGuiApplication::quitOnLastWindowClosed());

        // 模拟系统关机/注销时放行关闭（不再拦截为隐藏到托盘）
        ctrl.setCloseToTray(true);
        QVERIFY(ctrl.shouldHideToTrayOnClose());
        ctrl.prepareForSystemShutdown();
        QVERIFY(!ctrl.shouldHideToTrayOnClose());
        QVERIFY(!ctrl.trayActive());
        QVERIFY(QGuiApplication::quitOnLastWindowClosed());

        ctrl.attachWindow(nullptr);
        QVERIFY(QGuiApplication::quitOnLastWindowClosed());
    }

    void closeToTrayRealQmlOnClosingHidesAndRestoresWindow() {
        QTemporaryDir cfgDir;
        QVERIFY(cfgDir.isValid());

        miaopic::AppShellController ctrl(nullptr);
        ctrl.initialize(cfgDir.path());
        const bool realTray = miaopic::SystemTrayHelper::isPlatformSupported();
        if (!realTray) {
            ctrl.setTraySupportOverrideForTest(true);
        }

        QQmlEngine engine;
        engine.rootContext()->setContextProperty(QStringLiteral("testShell"), &ctrl);
        QQmlComponent comp(&engine);
        comp.setData(
            "import QtQuick\n"
            "Window {\n"
            "  width: 640; height: 420; visible: true\n"
            "  onClosing: (close) => {\n"
            "    if (testShell.shouldHideToTrayOnClose()) {\n"
            "      close.accepted = false\n"
            "      testShell.hideMainWindowToTray(true)\n"
            "    }\n"
            "  }\n"
            "}\n",
            QUrl());
        QVERIFY2(!comp.isError(), qPrintable(comp.errorString()));
        std::unique_ptr<QObject> obj(comp.create());
        auto* win = qobject_cast<QQuickWindow*>(obj.get());
        QVERIFY(win != nullptr);
        QVERIFY(QTest::qWaitForWindowExposed(win, 3000));

        ctrl.attachWindow(win);
        ctrl.setCloseToTray(true);
        QVERIFY(ctrl.trayActive());
        QVERIFY(ctrl.shouldHideToTrayOnClose());

        // 1) 通过 closeWindow()（对应右上角关闭按钮）触发 onClosing → 隐藏到托盘
        ctrl.closeWindow();
        QTRY_VERIFY_WITH_TIMEOUT(ctrl.hiddenInTray() && !win->isVisible(), 2000);
#ifdef Q_OS_WIN
        if (realTray) {
            const auto hwnd = reinterpret_cast<HWND>(win->winId());
            QVERIFY(hwnd != nullptr);
            QTRY_VERIFY_WITH_TIMEOUT(IsWindowVisible(hwnd) == FALSE, 2000);
        }
#endif

        // 恢复显示
        ctrl.restoreMainWindowFromTray();
        QTRY_VERIFY_WITH_TIMEOUT(!ctrl.hiddenInTray() && win->isVisible(), 2000);
#ifdef Q_OS_WIN
        if (realTray) {
            const auto hwnd = reinterpret_cast<HWND>(win->winId());
            QTRY_VERIFY_WITH_TIMEOUT(IsWindowVisible(hwnd) != FALSE, 2000);

            // 2) 通过原生 Win32 WM_CLOSE（对应 Alt+F4 / 任务栏关闭）触发 onClosing → 同样隐藏到托盘
            PostMessageW(hwnd, WM_CLOSE, 0, 0);
            QTRY_VERIFY_WITH_TIMEOUT(ctrl.hiddenInTray() && !win->isVisible(), 2000);
            QTRY_VERIFY_WITH_TIMEOUT(IsWindowVisible(hwnd) == FALSE, 2000);

            // 再次恢复显示
            ctrl.restoreMainWindowFromTray();
            QTRY_VERIFY_WITH_TIMEOUT(!ctrl.hiddenInTray() && win->isVisible(), 2000);
            QTRY_VERIFY_WITH_TIMEOUT(IsWindowVisible(hwnd) != FALSE, 2000);
        }
#endif

        ctrl.setCloseToTray(false);
        ctrl.attachWindow(nullptr);
        QVERIFY(QGuiApplication::quitOnLastWindowClosed());
    }

    void nativeSystemTrayLifecycleMatchesPlatform() {
        miaopic::SystemTrayHelper tray;
        QVERIFY(!tray.isVisible());

        if (miaopic::SystemTrayHelper::isPlatformSupported()) {
            tray.setToolTip(QStringLiteral("MiaoPic 喵图（测试）"));
            tray.setDarkMode(true);
            tray.setVisible(true);
            QVERIFY(tray.isVisible());
            tray.setDarkMode(false);
            tray.setToolTip(QStringLiteral("MiaoPic 喵图"));
            tray.setVisible(false);
            QVERIFY(!tray.isVisible());
        } else {
            tray.setVisible(true);
            QVERIFY(!tray.isVisible());
        }
    }

    void masonryViewportTransitionGuardsEpochAndInterruptedNoOp() {
        EpochTestMasonrySource source;
        source.recompute(1000.0, 60, 4);
        QVERIFY(source.buffer() != nullptr);

        QQmlEngine qmlEngine;
        QQmlComponent delegateComp(&qmlEngine);
        delegateComp.setData(
            "import QtQuick\n"
            "Item {\n"
            "    property int cardIndex: -1\n"
            "    property real cardFooterHeight: 44\n"
            "    property bool isHovered: false\n"
            "    property bool isSelected: false\n"
            "    property bool cardInViewport: false\n"
            "    property bool cardLodSettled: true\n"
            "    property bool cardFastScrolling: false\n"
            "    property bool cardTransitioning: false\n"
            "    property bool cardHydrating: false\n"
            "    property string cardTitle: ''\n"
            "    property string cardSubtitle: ''\n"
            "    property bool cardOffline: false\n"
            "    property string cardAssetId: ''\n"
            "    property string cardHdrType: ''\n"
            "    property string cardColorBadge: ''\n"
            "    property int cardRating: 0\n"
            "    property string cardExt: ''\n"
            "    property var cardColors: []\n"
            "    property int cardThumbRevision: 1\n"
            "    property int cardNaturalWidth: 0\n"
            "    property int cardNaturalHeight: 0\n"
            "    property string cardStackId: ''\n"
            "    property int cardStackCount: 0\n"
            "    property string cardProvenance: ''\n"
            "    property string cardImageUrl: ''\n"
            "}\n",
            QUrl());
        QVERIFY2(delegateComp.isReady(), qPrintable(delegateComp.errorString()));

        QQuickWindow win;
        win.resize(1000, 500);
        win.show();
        QVERIFY(QTest::qWaitForWindowExposed(&win));

        miaopic::MasonryViewportItem viewport(win.contentItem());
        QQmlEngine::setContextForObject(&viewport, qmlEngine.rootContext());
        viewport.setSize(QSizeF(1000.0, 500.0));
        viewport.setOverscan(240.0);
        viewport.setCardDelegate(&delegateComp);
        viewport.setController(&source);
        QCoreApplication::processEvents();

        auto findCard0 = [&viewport]() -> QQuickItem* {
            for (QQuickItem* child : viewport.childItems()) {
                if (child && child->isVisible() && child->property("cardIndex").toInt() == 0) {
                    return child;
                }
            }
            return nullptr;
        };

        QQuickItem* card0 = findCard0();
        QVERIFY(card0 != nullptr);
        QCOMPARE(card0->property("cardAssetId").toString(), QStringLiteral("setA_0"));
        QCOMPARE(card0->property("cardTitle").toString(), QStringLiteral("Alpha Title 0"));

        // 1) 武装过渡期间发生同数量但 dataEpoch 递增的数据集替换：必须中止陈旧过渡并全量水合新卡片数据
        viewport.beginLayoutTransition();
        source.setDataset(QStringLiteral("setB"), QStringLiteral("Beta"));
        source.recompute(668.0, 60, 4);
        QVERIFY(!viewport.layoutTransitionActive());
        card0 = findCard0();
        QVERIFY(card0 != nullptr);
        QCOMPARE(card0->property("cardAssetId").toString(), QStringLiteral("setB_0"));
        QCOMPARE(card0->property("cardTitle").toString(), QStringLiteral("Beta Title 0"));
        QCOMPARE(card0->property("cardTransitioning").toBool(), false);

        // 2) 动画中途再次调用 beginLayoutTransition() 后遭遇 no-op 重排（未触发 layoutUpdated）：
        //    layoutTransitionActive 必须立即回落 false，调用 finishLayoutTransition() 后收敛至最终几何且不再残留 armed
        viewport.beginLayoutTransition();
        source.recompute(1000.0, 60, 4);
        QVERIFY(viewport.layoutTransitionActive());
        viewport.setLayoutTransitionProgress(0.45);
        card0 = findCard0();
        QVERIFY(card0 != nullptr);
        QCOMPARE(card0->property("cardTransitioning").toBool(), true);
        const double finalW1000 = viewport.cardRect(0).value(QStringLiteral("w")).toDouble();
        QVERIFY(std::abs(card0->width() - finalW1000) > 10.0);

        // 模拟动画中途快速双按触发 no-op（未调用 source.recompute）
        viewport.beginLayoutTransition();
        QVERIFY(!viewport.layoutTransitionActive());
        viewport.finishLayoutTransition();
        QVERIFY(!viewport.layoutTransitionActive());
        QCOMPARE(card0->property("cardTransitioning").toBool(), false);
        QVERIFY(std::abs(card0->width() - finalW1000) < 0.5);

        // 验证 m_layoutTransitionArmed 已彻底清零：后续不带 beginLayoutTransition 的普通重排绝不会误触发动画
        source.recompute(820.0, 60, 4);
        QVERIFY(!viewport.layoutTransitionActive());
        const double finalW820 = viewport.cardRect(0).value(QStringLiteral("w")).toDouble();
        card0 = findCard0();
        QVERIFY(card0 != nullptr);
        QVERIFY(std::abs(card0->width() - finalW820) < 0.5);
    }

    void updateControllerMetadataAndPersistenceRoundTrip() {
        QTemporaryDir cfgDir;
        QVERIFY(cfgDir.isValid());
        QCoreApplication::setApplicationVersion(QStringLiteral("1.1.0"));

        {
            miaopic::UpdateController ctrl(nullptr);
            ctrl.initialize(nullptr, nullptr, cfgDir.path());
            QCOMPARE(ctrl.appVersion(), QStringLiteral("1.1.0"));
            QCOMPARE(ctrl.ffiVersion(), QStringLiteral("1.1.0"));
            QCOMPARE(ctrl.repoUrl(), QStringLiteral("https://github.com/josephxie1/MiaoPic"));
            QVERIFY(ctrl.licenseName().contains(QStringLiteral("GPL-3.0")));
            QVERIFY(ctrl.autoCheckEnabled());
            QCOMPARE(ctrl.updateSource(), QStringLiteral("auto"));
            QCOMPARE(ctrl.status(), QStringLiteral("idle"));
            QCOMPARE(ctrl.lastCheckedLabel(), QStringLiteral("尚未检查"));
            QCOMPARE(miaopic::UpdateController::kAutoCheckCooldownMs, 24LL * 3600 * 1000);

            // 每天最多自动检查一次校验
            const QDateTime day1(QDate(2026, 12, 26), QTime(10, 0));
            const QDateTime day1Later(QDate(2026, 12, 26), QTime(23, 30));
            const QDateTime day2(QDate(2026, 12, 27), QTime(8, 0));
            QVERIFY(ctrl.canAutoCheckToday(day1));
            ctrl.recordAutoCheckDateForTest(QStringLiteral("2026-12-26"));
            QVERIFY(!ctrl.canAutoCheckToday(day1));
            QVERIFY(!ctrl.canAutoCheckToday(day1Later));
            QVERIFY(ctrl.canAutoCheckToday(day2));

            QSignalSpy autoSpy(&ctrl, &miaopic::UpdateController::autoCheckEnabledChanged);
            ctrl.setAutoCheckEnabled(false);
            QCOMPARE(autoSpy.count(), 1);
            QVERIFY(!ctrl.autoCheckEnabled());
            QVERIFY(!ctrl.canAutoCheckToday(day2));

            QSignalSpy srcSpy(&ctrl, &miaopic::UpdateController::updateSourceChanged);
            ctrl.setUpdateSource(QStringLiteral("mirror"));
            QCOMPARE(srcSpy.count(), 1);
            QCOMPARE(ctrl.updateSource(), QStringLiteral("mirror"));
            ctrl.setUpdateSource(QStringLiteral("invalid-source"));
            QCOMPARE(ctrl.updateSource(), QStringLiteral("auto"));
            ctrl.setUpdateSource(QStringLiteral("mirror"));
        }

        {
            miaopic::UpdateController ctrl2(nullptr);
            ctrl2.initialize(nullptr, nullptr, cfgDir.path());
            QVERIFY(!ctrl2.autoCheckEnabled());
            QCOMPARE(ctrl2.updateSource(), QStringLiteral("mirror"));
            ctrl2.setAutoCheckEnabled(true);
            QVERIFY(ctrl2.autoCheckEnabled());
            QVERIFY(!ctrl2.canAutoCheckToday(QDateTime(QDate(2026, 12, 26), QTime(18, 0))));
            QVERIFY(ctrl2.canAutoCheckToday(QDateTime(QDate(2026, 12, 27), QTime(9, 0))));
        }

        // [P1-06] 高频初始化/关闭/析构生命周期压力测试，验证 SafeEventHandle 绑定与注销线程安全
        for (int i = 0; i < 16; ++i) {
            auto ctrl = std::make_unique<miaopic::UpdateController>(nullptr);
            ctrl->initialize(nullptr, nullptr, cfgDir.path());
            std::thread canceller([]() { miaopic_update_cancel_download(); });
            ctrl->shutdown();
            ctrl.reset();
            canceller.join();
        }
        QCoreApplication::processEvents();
    }
};

QTEST_MAIN(AppShellTest)
#include "AppShellTest.moc"
