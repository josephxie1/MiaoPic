#include <QDebug>
#include <QDir>
#include <QElapsedTimer>
#include <QGuiApplication>
#include <QIcon>
#include <QQmlApplicationEngine>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QTimer>

#include <QFile>

#include "app/AppCoordinator.h"
#include "platform/FontLoader.h"
#include "platform/UiLanguage.h"

int main(int argc, char* argv[]) {
    QElapsedTimer startupTimer;
    startupTimer.start();

    // 1. 强制 Qt Quick 距离场文本采用纯灰度抗锯齿（杜绝 ClearType RGB 亚像素彩边），
    //    配合 QtTextRendering 在 100%/125%/150%/200% 任意分数 DPI 下消除英文/数字锯齿、重影与细笔划残缺
    if (qEnvironmentVariableIsEmpty("QSG_DISTANCEFIELD_ANTIALIASING")) {
        qputenv("QSG_DISTANCEFIELD_ANTIALIASING", "gray");
    }

    // 2. Windows 多屏异构 DPI 严格 1:1 透传（保持 125% / 150% 精确缩放，不做整数取整）
    QGuiApplication::setHighDpiScaleFactorRoundingPolicy(
        Qt::HighDpiScaleFactorRoundingPolicy::PassThrough);

    QGuiApplication app(argc, argv);
    app.setOrganizationName(QStringLiteral("MiaoPic"));
    app.setApplicationName(QStringLiteral("MiaoPic"));
    app.setApplicationVersion(QStringLiteral("1.0.2"));

    // 3. 全局使用 Qt GPU 灰度距离场光栅化（亚像素精确采样，彻底避免 125%/150% DPI 下原生位图线性采样重影与网格微调锯齿）
    QQuickWindow::setTextRenderType(QQuickWindow::QtTextRendering);
#ifdef Q_OS_WIN
    // 启用 DirectComposition 预乘 Alpha 交换链，使 Windows 11 系统级亚克力磨砂背景可穿透主窗口与独立白板窗口
    QQuickWindow::setDefaultAlphaBuffer(true);
#endif

    const QIcon appIcon = miaopic::AppCoordinator::loadAppIcon();
#ifndef Q_OS_MACOS
    // macOS 的 Dock 图标取自 .app 包内的分层图标（Assets.car / .icns），由系统渲染玻璃质感与深色外观；
    // 这里若再 setWindowIcon，Qt 会在运行期把 Dock 图标整个替换成这套压平的 PNG。
    if (!appIcon.isNull()) {
        app.setWindowIcon(appIcon);
    }
#endif

    // 锁定 Basic 样式以支持全自定义 0 饱和度中性灰控件，杜绝原生样式告警
    QQuickStyle::setStyle(QStringLiteral("Basic"));

    // 3. 启动期注册内置更纱黑体 UI 简体中文（Sarasa UI SC）
    const miaopic::FontLoadSummary fonts = miaopic::FontLoader::installApplicationFonts(app);

    // 供打包验收脚本验证洁净环境下冷启动、QML 模块、内置字体与 Rust FFI 心跳的轻量自检模式；
    // 完整 UI 交互烟测已独立剥离至 `MiaoPicSmokeTest` 测试二进制。
    const bool healthCheck = app.arguments().contains(QStringLiteral("--health-check"));
    if (healthCheck && qEnvironmentVariableIsEmpty("MIAOPIC_LIBRARY_DB")) {
        const QString probeDir =
            QDir::temp().filePath(QStringLiteral("miaopic-v3-health-%1").arg(app.applicationPid()));
        qputenv("MIAOPIC_LIBRARY_DB", QDir(probeDir).filePath(QStringLiteral("library.db")).toUtf8());
    }

    miaopic::AppCoordinator coordinator;
    miaopic::AppCoordinator::Options opts;
    opts.disableBackgroundPregen = healthCheck;
    opts.disableSystemTray = healthCheck;
    opts.disableAutoUpdateCheck = healthCheck;
    coordinator.initialize(app, fonts, opts);

    QQmlApplicationEngine engine;
    QQuickWindow* mainWindow = coordinator.attachQmlEngine(engine, app, appIcon);

    if (healthCheck) {
        const bool requireBundledFonts =
            app.arguments().contains(QStringLiteral("--require-bundled-fonts"));
        if (mainWindow == nullptr || !coordinator.engine().ready()) {
            return 2;
        }
        // 界面语言：国际通用语言必须在包里；每门语言的译文都要能加载，并且填了自己的语言名。
        if (!miaopic::UiLanguage::isAvailable(QString::fromLatin1(miaopic::UiLanguage::kInternational))) {
            qCritical() << "[HealthCheck] UI translation for the international language is missing:"
                        << miaopic::UiLanguage::kInternational;
            return 7;
        }
        for (const miaopic::UiLanguageInfo& lang : miaopic::UiLanguage::available()) {
            const QString qm = miaopic::UiLanguage::translationResource(lang.code);
            if (lang.nativeName.isEmpty() || (!qm.isEmpty() && !QFile::exists(qm))) {
                qCritical().noquote() << "[HealthCheck] UI translation is broken or has no language name:"
                                      << lang.code;
                return 7;
            }
        }
        if (requireBundledFonts && !fonts.usingBundledPrimary) {
            qCritical() << "[HealthCheck] Bundled Sarasa UI SC font was not loaded from assets/fonts!";
            return 6;
        }
        const double coldStartMs = static_cast<double>(startupTimer.nsecsElapsed()) / 1'000'000.0;
        qInfo().noquote()
            << QStringLiteral("[HealthCheck] coldStart=%1ms, uiFont=%2, bundledFont=%3 (%4), db=%5")
                   .arg(coldStartMs, 0, 'f', 1)
                   .arg(coordinator.appShell().uiFontFamily())
                   .arg(fonts.usingBundledPrimary ? 1 : 0)
                   .arg(fonts.bundledFileName.isEmpty() ? QStringLiteral("fallback")
                                                        : fonts.bundledFileName)
                   .arg(coordinator.library().currentDbPath());

        QObject::connect(&coordinator.engine(), &miaopic::EngineController::pingSucceeded, &app,
                         []() { QCoreApplication::exit(0); });
        QObject::connect(&coordinator.engine(), &miaopic::EngineController::pingFailed, &app,
                         []() { QCoreApplication::exit(3); });
        QTimer::singleShot(5000, &app, []() { QCoreApplication::exit(4); });
        QTimer::singleShot(0, &coordinator.engine(), [&coordinator]() {
            coordinator.engine().ping(QStringLiteral("health-check"), 50);
        });
    }

    return app.exec();
}
