// I18nScreenshots — 把主窗口和各主要页面在指定界面语言下的画面导出成 PNG。
//
// 这不是自动化测试，而是给人看的检查工具：新增或修改译文后跑一遍，翻一翻导出的图片，
// 看有没有文字溢出、被截断、压到别的控件上，或者漏译成源语言的地方。
//
// 用法：MiaoPicI18nShots <语言代码> <输出目录> [--switch-from <起始语言>]
//   例：QT_QPA_PLATFORM=offscreen MiaoPicI18nShots en /tmp/shots
// 默认以目标语言启动。带 --switch-from 时先以起始语言启动，窗口出来后再在运行中切到目标语言，
// 走的是用户在偏好设置里切换语言的那条路径，用来检查已经显示出来的界面有没有跟着刷新。
// 建议带 QT_QPA_PLATFORM=offscreen 运行：不弹出窗口，也不受窗口被遮挡时暂停渲染的影响。
// 使用独立的临时素材库和配置目录，不触碰用户的真实数据。
#include <functional>
#include <vector>

#include <QDir>
#include <QGuiApplication>
#include <QIcon>
#include <QImage>
#include <QQmlApplicationEngine>
#include <QQmlProperty>
#include <QQuickItem>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QTemporaryDir>
#include <QTimer>

#include "app/AppCoordinator.h"
#include "platform/FontLoader.h"
#include "platform/UiLanguage.h"

namespace {

struct Shot {
    QString name;
    std::function<void()> prepare;  // 截图前把界面摆到要看的状态
};

// AppModalsHost 没有 objectName，按 QML 类型名找到它，用来打开各个弹窗。
QObject* findByQmlType(QObject* root, const char* typePrefix) {
    const auto all = root->findChildren<QObject*>();
    for (QObject* obj : all) {
        if (QByteArray(obj->metaObject()->className()).startsWith(typePrefix)) return obj;
    }
    return nullptr;
}

}  // namespace

int main(int argc, char* argv[]) {
    if (qEnvironmentVariableIsEmpty("QSG_DISTANCEFIELD_ANTIALIASING")) {
        qputenv("QSG_DISTANCEFIELD_ANTIALIASING", "gray");
    }
    QGuiApplication::setHighDpiScaleFactorRoundingPolicy(
        Qt::HighDpiScaleFactorRoundingPolicy::PassThrough);

    QGuiApplication app(argc, argv);
    app.setOrganizationName(QStringLiteral("MiaoPic"));
    app.setApplicationName(QStringLiteral("MiaoPicI18nShots"));
    QQuickWindow::setTextRenderType(QQuickWindow::QtTextRendering);
    QQuickStyle::setStyle(QStringLiteral("Basic"));

    const QStringList args = app.arguments();
    const bool liveSwitch = args.size() == 5 && args.at(3) == QStringLiteral("--switch-from");
    if (args.size() != 3 && !liveSwitch) {
        qCritical().noquote()
            << "usage: MiaoPicI18nShots <language-code> <output-dir> [--switch-from <language-code>]";
        return 2;
    }
    const QString language = args.at(1);
    const QString startLanguage = liveSwitch ? args.at(4) : language;
    if (!miaopic::UiLanguage::isAvailable(startLanguage)) {
        qCritical().noquote() << "language is not built into this binary:" << startLanguage;
        return 2;
    }
    const QDir outDir(args.at(2));
    if (!miaopic::UiLanguage::isAvailable(language)) {
        qCritical().noquote() << "language is not built into this binary:" << language;
        return 2;
    }
    if (!QDir().mkpath(outDir.absolutePath())) {
        qCritical().noquote() << "cannot create output directory:" << outDir.absolutePath();
        return 2;
    }

    const miaopic::FontLoadSummary fonts = miaopic::FontLoader::installApplicationFonts(app);

    QTemporaryDir tempRoot;
    if (!tempRoot.isValid()) {
        qCritical() << "failed to create a temporary directory";
        return 1;
    }
    qputenv("MIAOPIC_LIBRARY_DB",
            QDir(tempRoot.path()).filePath(QStringLiteral("lib/library.db")).toUtf8());

    miaopic::AppCoordinator coordinator;
    miaopic::AppCoordinator::Options opts;
    opts.disableBackgroundPregen = true;
    opts.disableAutoUpdateCheck = true;
    opts.disableSystemTray = true;
    opts.customConfigDir = QDir(tempRoot.path()).filePath(QStringLiteral("cfg"));
    // 运行中切换要走「设置值变化」的真实路径，所以这种模式下不锁定语言，而是先把设置写成起始语言。
    if (!liveSwitch) opts.uiLanguageOverride = language;
    coordinator.initialize(app, fonts, opts);
    if (liveSwitch) coordinator.appShell().setUiLanguage(startLanguage);

    QQmlApplicationEngine engine;
    QQuickWindow* window = coordinator.attachQmlEngine(engine, app, QIcon());
    if (window == nullptr) {
        qCritical() << "failed to load the main window";
        return 1;
    }
    // 窗口开高一些，滚动区域里能露出更多内容，一张图多看几行。
    window->resize(1320, 1500);

    QObject* modals = findByQmlType(window, "AppModalsHost");
    if (modals == nullptr) {
        qCritical() << "AppModalsHost not found in the main window";
        return 1;
    }
    auto setModal = [modals](const char* property, bool open) { modals->setProperty(property, open); };
    auto closeAll = [setModal]() {
        for (const char* p : {"preferencesModalOpen", "libraryManagerModalOpen", "pluginModalOpen",
                              "syncModalOpen", "importModalOpen", "duplicateStudioOpen",
                              "insightsModalOpen", "batchExportModalOpen"}) {
            setModal(p, false);
        }
    };

    std::vector<Shot> shots;
    shots.push_back({QStringLiteral("01-main"), [] {}});
    int index = 10;
    for (const char* tab : {"appearance", "browse", "color", "performance", "workflow", "ai", "mcp",
                            "shortcuts", "search", "about"}) {
        shots.push_back({QStringLiteral("%1-prefs-%2").arg(index++).arg(QLatin1String(tab)),
                         [modals, setModal, tab] {
                             modals->setProperty("preferencesModalTab", QString::fromLatin1(tab));
                             setModal("preferencesModalOpen", true);
                         }});
    }
    index = 30;
    for (const char* modal : {"libraryManagerModalOpen", "importModalOpen", "syncModalOpen",
                              "pluginModalOpen", "duplicateStudioOpen", "insightsModalOpen",
                              "batchExportModalOpen"}) {
        shots.push_back({QStringLiteral("%1-%2").arg(index++).arg(QLatin1String(modal)),
                         [closeAll, setModal, modal] {
                             closeAll();
                             setModal(modal, true);
                         }});
    }

    auto next = std::make_shared<std::function<void(size_t)>>();
    *next = [&, next](size_t i) {
        if (i >= shots.size()) {
            qInfo().noquote() << "saved" << shots.size() << "screenshots to" << outDir.absolutePath();
            QCoreApplication::exit(0);
            return;
        }
        shots[i].prepare();
        // 等懒加载、开场动画和首轮异步数据到位再截。
        QTimer::singleShot(900, window, [&, next, i]() {
            const QImage image = window->grabWindow();
            const QString path = outDir.filePath(shots[i].name + QStringLiteral(".png"));
            if (image.isNull() || !image.save(path)) {
                qCritical().noquote() << "failed to save" << path;
                QCoreApplication::exit(1);
                return;
            }
            (*next)(i + 1);
        });
    };
    QTimer::singleShot(1200, window, [&coordinator, next, liveSwitch, language]() {
        if (liveSwitch) coordinator.appShell().setUiLanguage(language);
        (*next)(0);
    });

    return app.exec();
}
