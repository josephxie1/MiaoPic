#include <QDebug>
#include <QDir>
#include <QElapsedTimer>
#include <QGuiApplication>
#include <QIcon>
#include <QImage>
#include <QMouseEvent>
#include <QPointingDevice>
#include <QQmlApplicationEngine>
#include <QQmlComponent>
#include <QQuickItem>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QSet>
#include <QTemporaryDir>
#include <QTimer>
#include <QVector4D>
#include <QtTest/QTest>

#include <memory>

#include "app/AppCoordinator.h"
#include "platform/FontLoader.h"

int main(int argc, char* argv[]) {
    QElapsedTimer startupTimer;
    startupTimer.start();

    if (qEnvironmentVariableIsEmpty("QSG_DISTANCEFIELD_ANTIALIASING")) {
        qputenv("QSG_DISTANCEFIELD_ANTIALIASING", "gray");
    }

    QGuiApplication::setHighDpiScaleFactorRoundingPolicy(
        Qt::HighDpiScaleFactorRoundingPolicy::PassThrough);

    QGuiApplication app(argc, argv);
    app.setOrganizationName(QStringLiteral("MiaoPic"));
    app.setApplicationName(QStringLiteral("MiaoPicSmokeTest"));
    app.setApplicationVersion(QStringLiteral("1.0.2"));

    QQuickWindow::setTextRenderType(QQuickWindow::QtTextRendering);
#ifdef Q_OS_WIN
    QQuickWindow::setDefaultAlphaBuffer(true);
#endif
    QQuickStyle::setStyle(QStringLiteral("Basic"));

    const QIcon appIcon = miaopic::AppCoordinator::loadAppIcon();
    if (!appIcon.isNull()) {
        app.setWindowIcon(appIcon);
    }

    const miaopic::FontLoadSummary fonts = miaopic::FontLoader::installApplicationFonts(app);

    // 独立隔离临时库与配置目录，绝不触碰用户真实素材库
    QTemporaryDir tempRoot;
    if (!tempRoot.isValid()) {
        qCritical() << "[Smoke] Failed to create temporary test directory";
        return 1;
    }
    if (qEnvironmentVariableIsEmpty("MIAOPIC_LIBRARY_DB")) {
        const QString smokeDb = tempRoot.filePath(QStringLiteral("miaopic-v3-smoke-lib/library.db"));
        qputenv("MIAOPIC_LIBRARY_DB", smokeDb.toUtf8());
    }

    miaopic::AppCoordinator coordinator;
    miaopic::AppCoordinator::Options opts;
    opts.disableBackgroundPregen = true;
    opts.disableAutoUpdateCheck = true;
    opts.customConfigDir = tempRoot.filePath(QStringLiteral("cfg"));
    // 下面的断言按源语言（简体中文）文案写的，锁定语言，不随测试机的系统语言变化。
    opts.uiLanguageOverride = QStringLiteral("zh_CN");
    coordinator.initialize(app, fonts, opts);

    QQmlApplicationEngine engine;
    QQuickWindow* smokeWin = coordinator.attachQmlEngine(engine, app, appIcon);
    if (smokeWin == nullptr) {
        qCritical() << "[Smoke] Failed to instantiate Main QML window";
        return 2;
    }

    // 校验全部 QML 单例指向同一 C++ 实例，杜绝双实例漂移
    auto* qmlShellCtrl =
        engine.singletonInstance<miaopic::AppShellController*>("MiaoPic", "AppShellController");
    auto* qmlEngineCtrl =
        engine.singletonInstance<miaopic::EngineController*>("MiaoPic", "EngineController");
    auto* qmlMediaCtrl =
        engine.singletonInstance<miaopic::MediaLabController*>("MiaoPic", "MediaLabController");
    auto* qmlLibraryCtrl =
        engine.singletonInstance<miaopic::LibraryController*>("MiaoPic", "LibraryController");
    auto* qmlImportCtrl =
        engine.singletonInstance<miaopic::ImportController*>("MiaoPic", "ImportController");
    auto* qmlOrganizeCtrl =
        engine.singletonInstance<miaopic::OrganizeController*>("MiaoPic", "OrganizeController");
    auto* qmlSearchCtrl =
        engine.singletonInstance<miaopic::SearchController*>("MiaoPic", "SearchController");
    auto* qmlTransferCtrl =
        engine.singletonInstance<miaopic::TransferController*>("MiaoPic", "TransferController");
    auto* qmlBoardCtrl =
        engine.singletonInstance<miaopic::BoardController*>("MiaoPic", "BoardController");
    auto* qmlPluginCtrl =
        engine.singletonInstance<miaopic::PluginController*>("MiaoPic", "PluginController");
    auto* qmlAiMcpCtrl =
        engine.singletonInstance<miaopic::AiMcpController*>("MiaoPic", "AiMcpController");
    auto* qmlSyncCtrl =
        engine.singletonInstance<miaopic::SyncController*>("MiaoPic", "SyncController");
    auto* qmlAssetCtxCtrl = engine.singletonInstance<miaopic::AssetContextController*>(
        "MiaoPic", "AssetContextController");
    auto* qmlStudioCtrl =
        engine.singletonInstance<miaopic::StudioController*>("MiaoPic", "StudioController");
    auto* qmlUpdateCtrl =
        engine.singletonInstance<miaopic::UpdateController*>("MiaoPic", "UpdateController");

    if (qmlShellCtrl != &coordinator.appShell() || qmlEngineCtrl != &coordinator.engine() ||
        !qmlEngineCtrl->ready() || qmlMediaCtrl != &coordinator.mediaLab() ||
        qmlLibraryCtrl != &coordinator.library() || qmlImportCtrl != &coordinator.importCtrl() ||
        qmlOrganizeCtrl != &coordinator.organize() || qmlSearchCtrl != &coordinator.search() ||
        qmlTransferCtrl != &coordinator.transfer() || qmlBoardCtrl != &coordinator.board() ||
        qmlPluginCtrl != &coordinator.plugin() || qmlAiMcpCtrl != &coordinator.aiMcp() ||
        qmlSyncCtrl != &coordinator.sync() || qmlAssetCtxCtrl != &coordinator.assetContext() ||
        qmlStudioCtrl != &coordinator.studio() || qmlUpdateCtrl != &coordinator.updater()) {
        qCritical() << "[Smoke] QML singleton identity mismatch!"
                    << "shell=" << (qmlShellCtrl == &coordinator.appShell())
                    << "eng=" << (qmlEngineCtrl == &coordinator.engine())
                    << "engReady=" << (qmlEngineCtrl ? qmlEngineCtrl->ready() : false)
                    << "engErr=" << (qmlEngineCtrl ? qmlEngineCtrl->lastErrorMessage() : QString())
                    << "media=" << (qmlMediaCtrl == &coordinator.mediaLab())
                    << "lib=" << (qmlLibraryCtrl == &coordinator.library())
                    << "imp=" << (qmlImportCtrl == &coordinator.importCtrl())
                    << "org=" << (qmlOrganizeCtrl == &coordinator.organize())
                    << "srch=" << (qmlSearchCtrl == &coordinator.search())
                    << "xfer=" << (qmlTransferCtrl == &coordinator.transfer())
                    << "brd=" << (qmlBoardCtrl == &coordinator.board())
                    << "plg=" << (qmlPluginCtrl == &coordinator.plugin())
                    << "ai=" << (qmlAiMcpCtrl == &coordinator.aiMcp())
                    << "sync=" << (qmlSyncCtrl == &coordinator.sync())
                    << "ctx=" << (qmlAssetCtxCtrl == &coordinator.assetContext())
                    << "stu=" << (qmlStudioCtrl == &coordinator.studio());
        return 5;
    }

    const bool requireBundledFonts =
        app.arguments().contains(QStringLiteral("--require-bundled-fonts"));
    if (requireBundledFonts && !fonts.usingBundledPrimary) {
        qCritical() << "[Smoke] Bundled Sarasa UI SC font was not loaded from assets/fonts!";
        return 6;
    }

    const double coldStartMs = static_cast<double>(startupTimer.nsecsElapsed()) / 1'000'000.0;
    qInfo().noquote()
        << QStringLiteral("[Smoke] coldStart=%1ms, uiFont=%2, bundledFont=%3 (%4), sidebarW=%5, db=%6")
               .arg(coldStartMs, 0, 'f', 1)
               .arg(qmlShellCtrl->uiFontFamily())
               .arg(fonts.usingBundledPrimary ? 1 : 0)
               .arg(fonts.bundledFileName.isEmpty() ? QStringLiteral("fallback")
                                                    : fonts.bundledFileName)
               .arg(qmlShellCtrl->sidebarWidth(), 0, 'f', 0)
               .arg(qmlLibraryCtrl->currentDbPath());

    const QString smokeImgDir = tempRoot.filePath(QStringLiteral("smoke-assets"));
    QDir().mkpath(smokeImgDir);
    const QString smokePngPath = smokeImgDir + QStringLiteral("/lightbox_guard.png");
    {
        QImage sample(120, 90, QImage::Format_RGBA8888);
        sample.fill(QColor(68, 136, 224));
        if (!sample.save(smokePngPath, "PNG")) {
            qCritical() << "[Smoke] Failed to write sample PNG for lightbox regression test";
            return 1;
        }
    }

    QObject::connect(
        qmlEngineCtrl, &miaopic::EngineController::pingSucceeded, &app,
        [smokeWin, qmlShellCtrl, qmlLibraryCtrl, qmlImportCtrl, qmlOrganizeCtrl, qmlBoardCtrl,
         qmlAiMcpCtrl, smokePngPath]() {
            auto sendClickToWin = [](QQuickWindow* targetWin, const QPointF& scenePt,
                                     Qt::MouseButton btn) {
                const QPointF globalPt = targetWin->mapToGlobal(scenePt);
                const auto* dev = QPointingDevice::primaryPointingDevice();
                QMouseEvent press(QEvent::MouseButtonPress, scenePt, scenePt, globalPt, btn, btn,
                                  Qt::NoModifier, dev);
                press.setTimestamp(100);
                QCoreApplication::sendEvent(targetWin, &press);
                QMouseEvent release(QEvent::MouseButtonRelease, scenePt, scenePt, globalPt, btn,
                                    Qt::NoButton, Qt::NoModifier, dev);
                release.setTimestamp(120);
                QCoreApplication::sendEvent(targetWin, &release);
                QCoreApplication::processEvents();
            };
            auto sendClick = [smokeWin, sendClickToWin](const QPointF& scenePt,
                                                        Qt::MouseButton btn) {
                sendClickToWin(smokeWin, scenePt, btn);
            };

            auto* boardBtn = smokeWin->findChild<QQuickItem*>(QStringLiteral("createBoardPlusBtn"));
            auto* folderBtn =
                smokeWin->findChild<QQuickItem*>(QStringLiteral("createFolderPlusBtn"));
            auto* modal = smokeWin->findChild<QQuickItem*>(QStringLiteral("folderActionModal"));
            auto* listBox = smokeWin->findChild<QQuickItem*>(QStringLiteral("folderListContainer"));
            auto* ctxMenu = smokeWin->findChild<QObject*>(QStringLiteral("folderContextMenu"));

            bool ok = true;
            if (boardBtn != nullptr && modal != nullptr) {
                const QPointF pt =
                    boardBtn->mapToScene(QPointF(boardBtn->width() * 0.5, boardBtn->height() * 0.5));
                sendClick(pt, Qt::LeftButton);
                const bool opened = modal->property("open").toBool();
                qInfo().noquote()
                    << QStringLiteral("[Smoke Click] boardPlusClicked -> modalOpen=%1")
                           .arg(opened ? 1 : 0);
                ok = ok && opened;
                modal->setProperty("open", false);
            } else {
                ok = false;
            }

            if (folderBtn != nullptr) {
                const QPointF pt = folderBtn->mapToScene(
                    QPointF(folderBtn->width() * 0.5, folderBtn->height() * 0.5));
                sendClick(pt, Qt::LeftButton);
                const bool inlineActive = qmlLibraryCtrl->inlineFolderCreateActive();
                qInfo().noquote()
                    << QStringLiteral("[Smoke Click] folderPlusClicked -> inlineActive=%1")
                           .arg(inlineActive ? 1 : 0);
                ok = ok && inlineActive;
                qmlLibraryCtrl->cancelInlineCreateFolder();
            } else {
                ok = false;
            }

            if (listBox != nullptr && ctxMenu != nullptr) {
                const QPointF emptyPt =
                    listBox->mapToScene(QPointF(listBox->width() * 0.5, listBox->height() * 0.7));
                sendClick(emptyPt, Qt::RightButton);
                const bool menuOpen =
                    ctxMenu->property("opened").toBool() || ctxMenu->property("visible").toBool();
                const QString targetId = ctxMenu->property("targetFolderId").toString();
                qInfo().noquote() << QStringLiteral(
                                         "[Smoke Click] emptyRightClick -> menuVisible=%1 "
                                         "targetFolderId='%2'")
                                         .arg(menuOpen ? 1 : 0)
                                         .arg(targetId);
                ok = ok && menuOpen && targetId.isEmpty();
                QMetaObject::invokeMethod(ctxMenu, "close");
            } else {
                ok = false;
            }

            if (!ok) {
                QCoreApplication::exit(7);
                return;
            }

            // 阶段 2：创建真实根文件夹，验证右键行命中 + 点击菜单项「新建文件夹」在 160ms 后不被取消
            qmlOrganizeCtrl->createFolder(QString(), QStringLiteral("烟测根文件夹"));
            QTimer::singleShot(
                250, smokeWin,
                [smokeWin, qmlShellCtrl, qmlLibraryCtrl, qmlImportCtrl, qmlBoardCtrl, qmlAiMcpCtrl,
                 smokePngPath, listBox, ctxMenu, sendClick, sendClickToWin]() {
                    const QPointF rowPt = listBox->mapToScene(QPointF(40.0, 13.0));
                    sendClick(rowPt, Qt::RightButton);
                    const bool menuOpen = ctxMenu->property("opened").toBool() ||
                                          ctxMenu->property("visible").toBool();
                    const QString targetId = ctxMenu->property("targetFolderId").toString();
                    const QString targetName = ctxMenu->property("targetFolderName").toString();
                    qInfo().noquote() << QStringLiteral(
                                             "[Smoke Click] rowRightClick -> menuVisible=%1 "
                                             "targetFolderId='%2' name='%3'")
                                             .arg(menuOpen ? 1 : 0)
                                             .arg(targetId)
                                             .arg(targetName);
                    if (!menuOpen || targetId.isEmpty() ||
                        targetName != QStringLiteral("烟测根文件夹")) {
                        QCoreApplication::exit(8);
                        return;
                    }
                    auto* createItem =
                        smokeWin->findChild<QQuickItem*>(QStringLiteral("ctxCreateFolderItem"));
                    if (createItem == nullptr) {
                        qWarning() << "[Smoke Click] ctxCreateFolderItem NOT FOUND";
                        QCoreApplication::exit(9);
                        return;
                    }
                    QTimer::singleShot(
                        40, smokeWin,
                        [smokeWin, qmlShellCtrl, qmlLibraryCtrl, qmlImportCtrl, qmlBoardCtrl,
                         qmlAiMcpCtrl, smokePngPath, listBox, ctxMenu, createItem, sendClick,
                         sendClickToWin]() {
                            QQuickWindow* itemWin =
                                createItem->window() ? createItem->window() : smokeWin;
                            const QPointF itemPt = createItem->mapToScene(
                                QPointF(createItem->width() * 0.5, createItem->height() * 0.5));
                            sendClickToWin(itemWin, itemPt, Qt::LeftButton);
                            QTimer::singleShot(
                                160, smokeWin,
                                [smokeWin, qmlShellCtrl, qmlLibraryCtrl, qmlImportCtrl,
                                 qmlBoardCtrl, qmlAiMcpCtrl, smokePngPath, listBox, ctxMenu,
                                 sendClick]() {
                                    const bool stillActive =
                                        qmlLibraryCtrl->inlineFolderCreateActive();
                                    const int draftIdx = qmlLibraryCtrl->inlineDraftRowIndex();
                                    qInfo().noquote()
                                        << QStringLiteral(
                                               "[Smoke Click] ctxCreateFolder(160ms) -> "
                                               "inlineActive=%1 draftIdx=%2")
                                               .arg(stillActive ? 1 : 0)
                                               .arg(draftIdx);
                                    if (!stillActive || draftIdx < 0) {
                                        QCoreApplication::exit(10);
                                        return;
                                    }
                                    qmlLibraryCtrl->cancelInlineCreateFolder();

                                    // 阶段 3：验证唤出检查器时（无论默认悬浮或右侧固定）
                                    // TopSearchHud 保持满宽贴右、缩略图画廊平滑收缩退避且不与面板重叠，
                                    // 并在开合及切换固定状态时保持面板可见
                                    auto* topHud = smokeWin->findChild<QQuickItem*>(
                                        QStringLiteral("topSearchHud"));
                                    auto* rightTools = smokeWin->findChild<QQuickItem*>(
                                        QStringLiteral("topSearchRightTools"));
                                    auto* gallery = smokeWin->findChild<QQuickItem*>(
                                        QStringLiteral("galleryView"));
                                    if (!topHud || !rightTools || !gallery) {
                                        QCoreApplication::exit(11);
                                        return;
                                    }
                                    auto isInspectorShown = [smokeWin](QQuickItem* panel) -> bool {
                                        if (panel == nullptr || !panel->isVisible() ||
                                            panel->opacity() <= 0.95) {
                                            return false;
                                        }
                                        const qreal sx = panel->mapToScene(QPointF(0, 0)).x();
                                        return sx >= 0.0 &&
                                               (sx + panel->width()) <= (smokeWin->width() + 0.5);
                                    };
                                    auto isInspectorHidden = [](QQuickItem* panel) -> bool {
                                        return panel != nullptr &&
                                               (!panel->isVisible() || panel->opacity() < 0.05);
                                    };
                                    auto hasNoGalleryOverlap = [gallery](QQuickItem* panel) -> bool {
                                        if (panel == nullptr) return false;
                                        const qreal galRight =
                                            gallery->mapToScene(QPointF(gallery->width(), 0)).x();
                                        const qreal panelLeft =
                                            panel->mapToScene(QPointF(0, 0)).x();
                                        return galRight <= (panelLeft + 0.5);
                                    };
                                    auto runPrefsStage = [smokeWin, qmlShellCtrl, qmlLibraryCtrl,
                                                          qmlImportCtrl, qmlBoardCtrl, qmlAiMcpCtrl,
                                                          smokePngPath, listBox, ctxMenu,
                                                          sendClick]() {
                                        // 阶段 4：验证 PreferencesModal 7 个懒加载 Tab 与 ShortcutRegistry 零报错实例化
                                        smokeWin->setProperty("preferencesModalOpen", true);
                                        QCoreApplication::processEvents();
                                        auto* tabLoader = smokeWin->findChild<QObject*>(
                                            QStringLiteral("preferencesTabLoader"));
                                        bool prefsOk = (tabLoader != nullptr);
                                        const QStringList tabs = {
                                            QStringLiteral("appearance"),
                                            QStringLiteral("browse"),
                                            QStringLiteral("color"),
                                            QStringLiteral("performance"),
                                            QStringLiteral("workflow"),
                                            QStringLiteral("ai"),
                                            QStringLiteral("mcp"),
                                            QStringLiteral("shortcuts"),
                                            QStringLiteral("search"),
                                            QStringLiteral("about"),
                                        };
                                        for (const QString& tabId : tabs) {
                                            if (!prefsOk) break;
                                            smokeWin->setProperty("preferencesModalTab", tabId);
                                            QCoreApplication::processEvents();
                                            QObject* loadedItem =
                                                tabLoader->property("item").value<QObject*>();
                                            const int status =
                                                tabLoader->property("status").toInt();
                                            // QQuickLoader::Ready == 1
                                            if (loadedItem == nullptr || status != 1) {
                                                qWarning().noquote()
                                                    << QStringLiteral(
                                                           "[Smoke Prefs] tab=%1 failed status=%2")
                                                           .arg(tabId)
                                                           .arg(status);
                                                prefsOk = false;
                                            }
                                            if (tabId == QStringLiteral("appearance") &&
                                                loadedItem != nullptr) {
                                                auto* iconSwitch = loadedItem->findChild<QQuickItem*>(
                                                    QStringLiteral("iconStyleSwitch"));
                                                if (iconSwitch == nullptr) {
                                                    qWarning() << "[Smoke Prefs] iconStyleSwitch "
                                                                  "missing in appearance tab";
                                                    prefsOk = false;
                                                }
                                                auto* traySwitch = loadedItem->findChild<QQuickItem*>(
                                                    QStringLiteral("closeToTraySwitch"));
                                                if (traySwitch == nullptr) {
                                                    qWarning() << "[Smoke Prefs] closeToTraySwitch "
                                                                  "missing in appearance tab";
                                                    prefsOk = false;
                                                }
                                            }
                                            if (tabId == QStringLiteral("search") &&
                                                loadedItem != nullptr) {
                                                auto* searchFilter = loadedItem->findChild<QQuickItem*>(
                                                    QStringLiteral("searchGuideFilterInput"));
                                                if (searchFilter == nullptr) {
                                                    qWarning() << "[Smoke Prefs] searchGuideFilterInput "
                                                                  "missing in search tab";
                                                    prefsOk = false;
                                                }
                                            }
                                            if (tabId == QStringLiteral("about") &&
                                                loadedItem != nullptr) {
                                                auto* verPill = loadedItem->findChild<QQuickItem*>(
                                                    QStringLiteral("aboutVersionPill"));
                                                auto* autoSw = loadedItem->findChild<QQuickItem*>(
                                                    QStringLiteral("autoCheckUpdateSwitch"));
                                                auto* chkBtn = loadedItem->findChild<QQuickItem*>(
                                                    QStringLiteral("checkUpdateButton"));
                                                auto* srcChips = loadedItem->findChild<QQuickItem*>(
                                                    QStringLiteral("updateSourceChips"));
                                                if (verPill == nullptr ||
                                                    verPill->property("label").toString() !=
                                                        QStringLiteral("v1.0.2") ||
                                                    autoSw == nullptr || chkBtn == nullptr ||
                                                    srcChips == nullptr) {
                                                    qWarning()
                                                        << "[Smoke Prefs] about tab verification "
                                                           "failed ver="
                                                        << (verPill
                                                                ? verPill->property("label").toString()
                                                                : QStringLiteral("<null>"));
                                                    prefsOk = false;
                                                }
                                            }
                                        }
                                        // 校验分页常驻缓存切换（重复切回已有分页零重建、实例保持同一对象）
                                        if (prefsOk) {
                                            smokeWin->setProperty("preferencesModalTab",
                                                                  QStringLiteral("appearance"));
                                            QCoreApplication::processEvents();
                                            QObject* appFirst =
                                                tabLoader->property("item").value<QObject*>();
                                            smokeWin->setProperty("preferencesModalTab",
                                                                  QStringLiteral("search"));
                                            QCoreApplication::processEvents();
                                            smokeWin->setProperty("preferencesModalTab",
                                                                  QStringLiteral("appearance"));
                                            QCoreApplication::processEvents();
                                            QObject* appSecond =
                                                tabLoader->property("item").value<QObject*>();
                                            if (appFirst == nullptr || appFirst != appSecond ||
                                                tabLoader->property("status").toInt() != 1) {
                                                qWarning() << "[Smoke Prefs] keep-alive cache check failed";
                                                prefsOk = false;
                                            }
                                        }
                                        // 校验全量 104 个实心彩色图标目录、实时风格切换与 Qt SVG 渲染就绪状态
                                        if (prefsOk) {
                                            QQmlComponent probeComp(qmlEngine(smokeWin));
                                            probeComp.setData(
                                                "import QtQuick\n"
                                                "import MiaoPic\n"
                                                "Item {\n"
                                                "  id: probe\n"
                                                "  width: 64; height: 32\n"
                                                "  property int checkedCount: 0\n"
                                                "  property int failedCount: 0\n"
                                                "  property string firstFailure: ''\n"
                                                "  property bool liveMultiColorReady: false\n"
                                                "  property var lightSvgs: []\n"
                                                "  property var darkSvgs: []\n"
                                                "  property var iconNames: []\n"
                                                "  MIcon { id: outlineIcon; objectName: 'probeOutlineIcon'; size: 24; styleOverride: 'outline'; name: 'all' }\n"
                                                "  MIcon { id: solidIcon; objectName: 'probeSolidIcon'; x: 32; size: 24; styleOverride: 'solid-color'; name: 'all' }\n"
                                                "  function verifyCatalog() {\n"
                                                "    const names = SolidIconCatalog.allIconNames()\n"
                                                "    iconNames = names\n"
                                                "    checkedCount = names.length\n"
                                                "    const lList = []\n"
                                                "    const dList = []\n"
                                                "    for (let i = 0; i < names.length; ++i) {\n"
                                                "      const n = String(names[i])\n"
                                                "      const outBody = outlineIcon.svgBody(n, '1.90')\n"
                                                "      const lightBody = SolidIconCatalog.svgBody(n, false, '')\n"
                                                "      const darkBody = SolidIconCatalog.svgBody(n, true, '')\n"
                                                "      if (outBody.length === 0 || lightBody.length === 0 || darkBody.length === 0) {\n"
                                                "        failedCount += 1\n"
                                                "        if (firstFailure.length === 0) firstFailure = 'empty:' + n\n"
                                                "        continue\n"
                                                "      }\n"
                                                "      lList.push(\"<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24'>\" + lightBody + '</svg>')\n"
                                                "      dList.push(\"<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24'>\" + darkBody + '</svg>')\n"
                                                "    }\n"
                                                "    lightSvgs = lList\n"
                                                "    darkSvgs = dList\n"
                                                "    const tinted = SolidIconCatalog.svgBody('folder', false, '#8B5CF6')\n"
                                                "    if (tinted.indexOf('#8B5CF6') < 0) {\n"
                                                "      failedCount += 1\n"
                                                "      if (firstFailure.length === 0) firstFailure = 'folder-tint'\n"
                                                "    }\n"
                                                "    liveMultiColorReady = solidIcon.renderingSolidColor\n"
                                                "  }\n"
                                                "}\n",
                                                QUrl());
                                            if (probeComp.isError()) {
                                                qWarning().noquote()
                                                    << "[Smoke Icons] probe compile error:"
                                                    << probeComp.errorString();
                                                prefsOk = false;
                                            } else {
                                                std::unique_ptr<QObject> probeObj(probeComp.create());
                                                auto* probeItem = qobject_cast<QQuickItem*>(probeObj.get());
                                                if (!probeItem) {
                                                    prefsOk = false;
                                                } else {
                                                    probeItem->setParentItem(smokeWin->contentItem());
                                                    QCoreApplication::processEvents();
                                                    QMetaObject::invokeMethod(probeObj.get(),
                                                                              "verifyCatalog");
                                                    QCoreApplication::processEvents();
                                                    auto* outlineIcon = probeItem->findChild<QQuickItem*>(
                                                        QStringLiteral("probeOutlineIcon"));
                                                    auto* solidIcon = probeItem->findChild<QQuickItem*>(
                                                        QStringLiteral("probeSolidIcon"));
                                                    auto* outlineImg = outlineIcon
                                                        ? outlineIcon->findChild<QQuickItem*>(
                                                              QStringLiteral("iconMaskImage"))
                                                        : nullptr;
                                                    auto* solidImg = solidIcon
                                                        ? solidIcon->findChild<QQuickItem*>(
                                                              QStringLiteral("iconMaskImage"))
                                                        : nullptr;
                                                    // Image.Ready == 1
                                                    int outlineStatus = outlineImg ? outlineImg->property("status").toInt() : -1;
                                                    int solidStatus = solidImg ? solidImg->property("status").toInt() : -1;
                                                    for (int waitIter = 0; waitIter < 20 && (outlineStatus == 2 || solidStatus == 2); ++waitIter) {
                                                        QCoreApplication::processEvents();
                                                        outlineStatus = outlineImg ? outlineImg->property("status").toInt() : -1;
                                                        solidStatus = solidImg ? solidImg->property("status").toInt() : -1;
                                                    }
                                                    const int checked =
                                                        probeObj->property("checkedCount").toInt();
                                                    int failed =
                                                        probeObj->property("failedCount").toInt();
                                                    QString firstFail =
                                                        probeObj->property("firstFailure").toString();
                                                    const bool solidReady =
                                                        probeObj->property("liveMultiColorReady")
                                                            .toBool();
                                                    const QVariantList names =
                                                        probeObj->property("iconNames").toList();
                                                    const QVariantList lightSvgs =
                                                        probeObj->property("lightSvgs").toList();
                                                    const QVariantList darkSvgs =
                                                        probeObj->property("darkSvgs").toList();
                                                    int svgRenderOk = 0;
                                                    int allChromaticColors = 0;
                                                    for (int i = 0; i < lightSvgs.size() && i < darkSvgs.size(); ++i) {
                                                        const QString iconName =
                                                            i < names.size() ? names[i].toString() : QString::number(i);
                                                        QImage lightImg;
                                                        QImage darkImg;
                                                        const bool okL = lightImg.loadFromData(
                                                            lightSvgs[i].toString().toUtf8(), "SVG");
                                                        const bool okD = darkImg.loadFromData(
                                                            darkSvgs[i].toString().toUtf8(), "SVG");
                                                        if (!okL || !okD || lightImg.isNull() || darkImg.isNull()) {
                                                            ++failed;
                                                            if (firstFail.isEmpty()) {
                                                                firstFail = QStringLiteral("raster:") + iconName;
                                                            }
                                                            continue;
                                                        }
                                                        int opaquePx = 0;
                                                        QSet<QRgb> chromaticBuckets;
                                                        for (int y = 0; y < lightImg.height(); ++y) {
                                                            for (int x = 0; x < lightImg.width(); ++x) {
                                                                const QColor px = lightImg.pixelColor(x, y);
                                                                if (px.alpha() > 40) {
                                                                    ++opaquePx;
                                                                    if (px.alpha() > 200 && px.saturation() > 60) {
                                                                        chromaticBuckets.insert(qRgb(
                                                                            px.red() / 32,
                                                                            px.green() / 32,
                                                                            px.blue() / 32));
                                                                    }
                                                                }
                                                            }
                                                        }
                                                        if (opaquePx < 10) {
                                                            ++failed;
                                                            if (firstFail.isEmpty()) {
                                                                firstFail = QStringLiteral("blank:") + iconName;
                                                            }
                                                            continue;
                                                        }
                                                        if (iconName == QStringLiteral("all")) {
                                                            allChromaticColors = chromaticBuckets.size();
                                                        }
                                                        ++svgRenderOk;
                                                    }
                                                    qmlShellCtrl->setIconStyle(
                                                        QStringLiteral("solid-color"));
                                                    QCoreApplication::processEvents();
                                                    const bool switchedOn =
                                                        (qmlShellCtrl->iconStyle() ==
                                                         QStringLiteral("solid-color"));
                                                    qmlShellCtrl->setIconStyle(
                                                        QStringLiteral("outline"));
                                                    QCoreApplication::processEvents();
                                                    const bool switchedOff =
                                                        (qmlShellCtrl->iconStyle() ==
                                                         QStringLiteral("outline"));
                                                    qInfo().noquote()
                                                        << QStringLiteral(
                                                               "[Smoke Icons] total=%1 rendered=%2 failed=%3 "
                                                               "firstFail='%4' solidReady=%5 imgStatus=%6/%7 "
                                                               "chromaticColors=%8 toggle=%9/%10")
                                                               .arg(checked)
                                                               .arg(svgRenderOk)
                                                               .arg(failed)
                                                               .arg(firstFail)
                                                               .arg(solidReady ? 1 : 0)
                                                               .arg(outlineStatus)
                                                               .arg(solidStatus)
                                                               .arg(allChromaticColors)
                                                               .arg(switchedOn ? 1 : 0)
                                                               .arg(switchedOff ? 1 : 0);
                                                    if (checked < 104 || svgRenderOk < 104 || failed > 0 ||
                                                        !solidReady || outlineStatus != 1 || solidStatus != 1 ||
                                                        allChromaticColors < 3 || !switchedOn || !switchedOff) {
                                                        prefsOk = false;
                                                    }
                                                }
                                            }
                                        }
                                        smokeWin->setProperty("preferencesModalOpen", false);
                                        QCoreApplication::processEvents();
                                        if (prefsOk) {
                                            // 端到端验证开启「关闭到托盘」后调用 closeWindow() 触发 Main.qml::onClosing 隐藏窗口并可恢复
                                            qmlShellCtrl->setTraySupportOverrideForTest(true);
                                            qmlShellCtrl->setCloseToTray(true);
                                            qmlShellCtrl->closeWindow();
                                            QCoreApplication::processEvents();
                                            const bool hiddenAfterClose =
                                                qmlShellCtrl->hiddenInTray() &&
                                                !smokeWin->isVisible();
                                            qmlShellCtrl->restoreMainWindowFromTray();
                                            QCoreApplication::processEvents();
                                            const bool restoredAfterTray =
                                                !qmlShellCtrl->hiddenInTray() &&
                                                smokeWin->isVisible();
                                            qmlShellCtrl->setCloseToTray(false);
                                            qmlShellCtrl->setTraySupportOverrideForTest(
                                                std::nullopt);
                                            QCoreApplication::processEvents();
                                            if (!hiddenAfterClose || !restoredAfterTray) {
                                                qWarning().noquote()
                                                    << QStringLiteral(
                                                           "[Smoke Tray] close-to-tray failed "
                                                           "hidden=%1 restored=%2")
                                                           .arg(hiddenAfterClose ? 1 : 0)
                                                           .arg(restoredAfterTray ? 1 : 0);
                                                prefsOk = false;
                                            }
                                        }
                                        qInfo().noquote()
                                            << QStringLiteral("[Smoke Prefs] 5 tabs lazy-loaded=%1")
                                                   .arg(prefsOk ? 1 : 0);
                                        if (!prefsOk) {
                                            QCoreApplication::exit(13);
                                            return;
                                        }

                                        // 阶段 5：验证右键一级子菜单图标与无图标项左对齐槽位在 AOT 编译下生效
                                        auto* assetMenu = smokeWin->findChild<QObject*>(
                                            QStringLiteral("assetContextMainMenu"));
                                        bool menuIconsOk = (assetMenu != nullptr);
                                        auto findMenuItemByText =
                                            [](QObject* menuObj, const QString& label) -> QQuickItem* {
                                            if (!menuObj) return nullptr;
                                            const int cnt = menuObj->property("count").toInt();
                                            for (int i = 0; i < cnt; ++i) {
                                                QQuickItem* it = nullptr;
                                                QMetaObject::invokeMethod(
                                                    menuObj, "itemAt",
                                                    Q_RETURN_ARG(QQuickItem*, it), Q_ARG(int, i));
                                                if (it && it->property("text").toString() == label) {
                                                    return it;
                                                }
                                            }
                                            return nullptr;
                                        };
                                        auto checkItem = [&](QObject* menuObj, const QString& label,
                                                             const QString& expectIcon,
                                                             qreal expectOffset) -> QQuickItem* {
                                            QQuickItem* it = findMenuItemByText(menuObj, label);
                                            if (!it) {
                                                qWarning().noquote()
                                                    << QStringLiteral("[Smoke Menu] item not found: %1")
                                                           .arg(label);
                                                menuIconsOk = false;
                                                return nullptr;
                                            }
                                            const QString gotIcon =
                                                it->property("effectiveLeadingIconName").toString();
                                            const qreal gotOffset =
                                                it->property("leadingOffset").toReal();
                                            if (gotIcon != expectIcon ||
                                                qAbs(gotOffset - expectOffset) > 0.5) {
                                                qWarning().noquote()
                                                    << QStringLiteral(
                                                           "[Smoke Menu] '%1' icon='%2'(exp '%3') "
                                                           "offset=%4(exp %5)")
                                                           .arg(label, gotIcon, expectIcon)
                                                           .arg(gotOffset)
                                                           .arg(expectOffset);
                                                menuIconsOk = false;
                                            }
                                            return it;
                                        };
                                        if (assetMenu != nullptr) {
                                            checkItem(assetMenu, QStringLiteral("打开方式"),
                                                      QStringLiteral("external"), 21.0);
                                            checkItem(assetMenu, QStringLiteral("复制其他"),
                                                      QString(), 21.0);
                                            checkItem(assetMenu, QStringLiteral("发送到白板"),
                                                      QStringLiteral("board"), 21.0);
                                            QQuickItem* folderSubItem =
                                                checkItem(assetMenu, QStringLiteral("分组"),
                                                          QStringLiteral("folder"), 21.0);
                                            checkItem(assetMenu, QStringLiteral("更多操作"),
                                                      QStringLiteral("more-horizontal"), 21.0);
                                            QQuickItem* convertSubItem =
                                                checkItem(assetMenu, QStringLiteral("转换格式"),
                                                          QStringLiteral("swap"), 21.0);
                                            if (folderSubItem != nullptr) {
                                                QObject* folderSub =
                                                    folderSubItem->property("subMenu")
                                                        .value<QObject*>();
                                                checkItem(folderSub, QStringLiteral("添加到文件夹"),
                                                          QStringLiteral("folder-plus"), 21.0);
                                                checkItem(folderSub, QStringLiteral("移动到文件夹"),
                                                          QString(), 21.0);
                                                checkItem(folderSub,
                                                          QStringLiteral("从当前文件夹移除"),
                                                          QStringLiteral("folder-minus"), 21.0);
                                            }
                                            if (convertSubItem != nullptr) {
                                                QObject* convertSub =
                                                    convertSubItem->property("subMenu")
                                                        .value<QObject*>();
                                                checkItem(convertSub, QStringLiteral("WebP"),
                                                          QString(), 0.0);
                                            }
                                        }
                                        qInfo().noquote()
                                            << QStringLiteral("[Smoke Menu] submenuIconsOk=%1")
                                                   .arg(menuIconsOk ? 1 : 0);

                                        // 阶段 6：验证通栏顶栏、底部 Dock 与 AI 助手的统一纯净 ~10px 亚克力模糊（无噪点、零坐标漂移）
                                        auto* topGlass = smokeWin->findChild<QQuickItem*>(
                                            QStringLiteral("topSearchGlass"));
                                        auto* dockGlass = smokeWin->findChild<QQuickItem*>(
                                            QStringLiteral("bottomDockGlass"));
                                        auto checkAcrylicGlass = [](QQuickItem* g,
                                                                    const char* name) -> bool {
                                            if (!g) {
                                                qWarning() << "[Smoke Glass] missing:" << name;
                                                return false;
                                            }
                                            const int bMax = g->property("blurMax").toInt();
                                            const qreal bStr = g->property("blurStrength").toReal();
                                            const qreal bMul =
                                                g->property("blurMultiplier").toReal();
                                            const qreal cScale =
                                                g->property("backdropCaptureScale").toReal();
                                            const qreal lum =
                                                g->property("luminosityOpacity").toReal();
                                            const bool ok =
                                                (bMax == 64 && bStr >= 0.99 && bMul >= 0.15 &&
                                                 bMul <= 0.35 && cScale >= 0.45 && cScale <= 0.55 &&
                                                 lum >= 0.40);
                                            if (!ok) {
                                                qWarning().noquote()
                                                    << QStringLiteral(
                                                           "[Smoke Glass] %1 blurMax=%2 str=%3 "
                                                           "mul=%4 scale=%5 lum=%6")
                                                           .arg(QString::fromLatin1(name))
                                                           .arg(bMax)
                                                           .arg(bStr)
                                                           .arg(bMul)
                                                           .arg(cScale)
                                                           .arg(lum);
                                            }
                                            return ok;
                                        };
                                        const bool topAdaptiveOk =
                                            topGlass != nullptr &&
                                            topGlass->property("adaptiveContentTint").toBool() &&
                                            topGlass->property("contentTintColor")
                                                    .value<QColor>()
                                                    .alphaF() <
                                                topGlass->property("tintColor")
                                                    .value<QColor>()
                                                    .alphaF();
                                        const bool chromeGlassOk =
                                            checkAcrylicGlass(topGlass, "topSearchGlass") &&
                                            checkAcrylicGlass(dockGlass, "bottomDockGlass") &&
                                            topAdaptiveOk;
                                        qInfo().noquote()
                                            << QStringLiteral(
                                                   "[Smoke Glass] chromeGlassOk=%1 topAdaptiveOk=%2")
                                                   .arg(chromeGlassOk ? 1 : 0)
                                                   .arg(topAdaptiveOk ? 1 : 0);
                                        if (!menuIconsOk || !chromeGlassOk) {
                                            QCoreApplication::exit(14);
                                            return;
                                        }

                                        // 阶段 6b：验证打开 AI 助手窗口（且与属性检查器互斥切换）后亚克力抓拍区 1:1 对齐且无 UV 溢出
                                        qmlAiMcpCtrl->setChatSidebarOpen(true);
                                        QTimer::singleShot(
                                            480, smokeWin,
                                            [smokeWin, qmlShellCtrl, qmlLibraryCtrl, qmlImportCtrl,
                                             qmlBoardCtrl, qmlAiMcpCtrl, smokePngPath, assetMenu,
                                             listBox, ctxMenu, sendClick, checkAcrylicGlass]() {
                                                auto* aiGlass = smokeWin->findChild<QQuickItem*>(
                                                    QStringLiteral("aiChatGlass"));
                                                bool aiGlassOk =
                                                    checkAcrylicGlass(aiGlass, "aiChatGlass") &&
                                                    aiGlass->property("blurActive").toBool() &&
                                                    aiGlass->property("pipelineReady").toBool();
                                                if (aiGlassOk) {
                                                    auto* bgItem = qobject_cast<QQuickItem*>(
                                                        aiGlass->property("backdropSource")
                                                            .value<QObject*>());
                                                    const QRectF capRect =
                                                        aiGlass->property("latchedCaptureRect")
                                                            .toRectF();
                                                    const QVector4D uv =
                                                        aiGlass->property("latchedUvRect")
                                                            .value<QVector4D>();
                                                    const QPointF origin =
                                                        bgItem
                                                            ? aiGlass->mapToItem(bgItem,
                                                                                 QPointF(0, 0))
                                                            : QPointF(-9999, -9999);
                                                    const qreal mappedX =
                                                        capRect.x() + uv.x() * capRect.width();
                                                    const qreal mappedY =
                                                        capRect.y() + uv.y() * capRect.height();
                                                    const bool uvInBounds =
                                                        uv.x() >= -0.001f && uv.y() >= -0.001f &&
                                                        (uv.x() + uv.z()) <= 1.001f &&
                                                        (uv.y() + uv.w()) <= 1.001f;
                                                    const bool originAligned =
                                                        bgItem != nullptr &&
                                                        qAbs(mappedX - origin.x()) < 1.5 &&
                                                        qAbs(mappedY - origin.y()) < 1.5;
                                                    aiGlassOk = uvInBounds && originAligned;
                                                    qInfo().noquote()
                                                        << QStringLiteral(
                                                               "[Smoke AiGlass] ok=%1 freeze=%2 epoch=%3 "
                                                               "uv=(%4,%5,%6,%7) "
                                                               "origin=(%8,%9) mapped=(%10,%11) cap=(%12,%13,%14x%15)")
                                                               .arg(aiGlassOk ? 1 : 0)
                                                               .arg(aiGlass->property("freezeBackdrop").toBool() ? 1 : 0)
                                                               .arg(aiGlass->property("captureEpoch").toInt())
                                                               .arg(uv.x(), 0, 'f', 3)
                                                               .arg(uv.y(), 0, 'f', 3)
                                                               .arg(uv.z(), 0, 'f', 3)
                                                               .arg(uv.w(), 0, 'f', 3)
                                                               .arg(origin.x(), 0, 'f', 1)
                                                               .arg(origin.y(), 0, 'f', 1)
                                                               .arg(mappedX, 0, 'f', 1)
                                                               .arg(mappedY, 0, 'f', 1)
                                                               .arg(capRect.x(), 0, 'f', 1)
                                                               .arg(capRect.y(), 0, 'f', 1)
                                                               .arg(capRect.width(), 0, 'f', 1)
                                                               .arg(capRect.height(), 0, 'f', 1);
                                                }
                                                qmlAiMcpCtrl->setChatSidebarOpen(false);
                                                QCoreApplication::processEvents();
                                                if (!aiGlassOk) {
                                                    QCoreApplication::exit(14);
                                                    return;
                                                }

                                                // 阶段 7：验证打开大图预览时，右键点击画布不会穿透唤出底层缩略图或侧栏右键菜单
                                                qmlImportCtrl->importPaths(
                                                    {smokePngPath}, QStringLiteral("indexed"));
                                                QTimer::singleShot(
                                                    400, smokeWin,
                                                    [smokeWin, qmlShellCtrl, qmlLibraryCtrl,
                                                     qmlBoardCtrl, assetMenu, listBox, ctxMenu,
                                                     sendClick]() {
                                                        auto* viewport =
                                                            smokeWin->findChild<QQuickItem*>(
                                                    QStringLiteral("galleryViewport"));
                                                auto* lightboxLoader =
                                                    smokeWin->findChild<QObject*>(
                                                        QStringLiteral("lightboxLoader"));
                                                if (!viewport || !lightboxLoader || !assetMenu ||
                                                    qmlLibraryCtrl->currentAssetCount() < 1) {
                                                    qWarning().noquote()
                                                        << QStringLiteral(
                                                               "[Smoke Lightbox] setup failed "
                                                               "viewport=%1 lb=%2 menu=%3 cnt=%4")
                                                               .arg(viewport ? 1 : 0)
                                                               .arg(lightboxLoader ? 1 : 0)
                                                               .arg(assetMenu ? 1 : 0)
                                                               .arg(qmlLibraryCtrl
                                                                        ->currentAssetCount());
                                                    QCoreApplication::exit(15);
                                                    return;
                                                }
                                                QVariantMap rect;
                                                QMetaObject::invokeMethod(
                                                    viewport, "cardRect",
                                                    Q_RETURN_ARG(QVariantMap, rect), Q_ARG(int, 0));
                                                const qreal topPad =
                                                    viewport->property("topPadding").toReal();
                                                const qreal scrollY =
                                                    viewport->property("scrollY").toReal();
                                                const QPointF cardLocal(
                                                    rect.value(QStringLiteral("x")).toReal() +
                                                        rect.value(QStringLiteral("w")).toReal() *
                                                            0.5,
                                                    rect.value(QStringLiteral("y")).toReal() +
                                                        topPad - scrollY +
                                                        rect.value(QStringLiteral("h")).toReal() *
                                                            0.5);
                                                const QPointF cardScene =
                                                    viewport->mapToScene(cardLocal);
                                                auto isMenuOpen = [](QObject* m) -> bool {
                                                    return m != nullptr &&
                                                           (m->property("opened").toBool() ||
                                                            m->property("visible").toBool());
                                                };

                                                // 1) 未打开大图时右键缩略图应正常弹出右键菜单
                                                sendClick(cardScene, Qt::RightButton);
                                                const bool galleryMenuOpened =
                                                    isMenuOpen(assetMenu);
                                                QMetaObject::invokeMethod(assetMenu, "close");
                                                {
                                                    QElapsedTimer closeWait;
                                                    closeWait.start();
                                                    while (isMenuOpen(assetMenu) &&
                                                           closeWait.elapsed() < 350) {
                                                        QCoreApplication::processEvents(
                                                            QEventLoop::AllEvents, 16);
                                                    }
                                                }

                                                // 2) 打开大图后在相同缩略图与侧栏位置右键，底层菜单绝不能弹出
                                                QMetaObject::invokeMethod(lightboxLoader, "openAt",
                                                                          Q_ARG(int, 0));
                                                QCoreApplication::processEvents();
                                                const bool lbOpened =
                                                    lightboxLoader->property("open").toBool();
                                                sendClick(cardScene, Qt::RightButton);
                                                const bool assetMenuBlocked =
                                                    !isMenuOpen(assetMenu);
                                                const QPointF sidebarRowPt =
                                                    listBox->mapToScene(QPointF(40.0, 13.0));
                                                sendClick(sidebarRowPt, Qt::RightButton);
                                                const bool folderMenuBlocked = !isMenuOpen(ctxMenu);

                                                QMetaObject::invokeMethod(lightboxLoader, "close");
                                                QCoreApplication::processEvents();

                                                // 3) 验证详情面板已移除“大图/复制/拖出”按钮，“在文件夹中显示”与“默认应用打开”位于星级同行，且与“打开链接”图标不同
                                                auto* inspPanel = smokeWin->findChild<QQuickItem*>(
                                                    QStringLiteral("floatingInspectorPanel"));
                                                bool inspActionsOk = (inspPanel != nullptr);
                                                if (inspPanel) {
                                                    auto* primarySection =
                                                        inspPanel->findChild<QQuickItem*>(
                                                            QStringLiteral(
                                                                "inspectorPrimaryActionsSection"));
                                                    auto* ratingRow =
                                                        inspPanel->findChild<QQuickItem*>(
                                                            QStringLiteral(
                                                                "inspectorRatingActionsRow"));
                                                    auto* starsRow =
                                                        inspPanel->findChild<QQuickItem*>(
                                                            QStringLiteral(
                                                                "inspectorStarRatingRow"));
                                                    auto* revealBtn =
                                                        inspPanel->findChild<QQuickItem*>(
                                                            QStringLiteral(
                                                                "inspectorRevealInExplorerBtn"));
                                                    auto* openAppBtn =
                                                        inspPanel->findChild<QQuickItem*>(
                                                            QStringLiteral(
                                                                "inspectorOpenDefaultAppBtn"));
                                                    auto* openUrlBtn =
                                                        inspPanel->findChild<QQuickItem*>(
                                                            QStringLiteral(
                                                                "inspectorOpenSourceUrlBtn"));
                                                    auto isDescendant =
                                                        [](QQuickItem* ancestor,
                                                           QQuickItem* item) -> bool {
                                                        for (QQuickItem* p = item; p;
                                                             p = p->parentItem()) {
                                                            if (p == ancestor) return true;
                                                        }
                                                        return false;
                                                    };
                                                    const bool hierarchyOk =
                                                        primarySection && ratingRow && starsRow &&
                                                        revealBtn && openAppBtn && openUrlBtn &&
                                                        isDescendant(ratingRow, starsRow) &&
                                                        isDescendant(ratingRow, revealBtn) &&
                                                        isDescendant(ratingRow, openAppBtn);
                                                    const QString revealIcon =
                                                        revealBtn
                                                            ? revealBtn->property("iconName")
                                                                  .toString()
                                                            : QString();
                                                    const QString openAppIcon =
                                                        openAppBtn
                                                            ? openAppBtn->property("iconName")
                                                                  .toString()
                                                            : QString();
                                                    const QString openUrlIcon =
                                                        openUrlBtn
                                                            ? openUrlBtn->property("iconName")
                                                                  .toString()
                                                            : QString();
                                                    const bool iconsDistinct =
                                                        revealIcon == QStringLiteral("folder") &&
                                                        !openAppIcon.isEmpty() &&
                                                        !openUrlIcon.isEmpty() &&
                                                        openAppIcon != openUrlIcon;
                                                    bool legacyTransferRemoved =
                                                        (primarySection != nullptr);
                                                    if (primarySection) {
                                                        const auto headerItems =
                                                            primarySection
                                                                ->findChildren<QQuickItem*>();
                                                        for (QQuickItem* child : headerItems) {
                                                            const QString txt =
                                                                child->property("text").toString();
                                                            if (txt == QStringLiteral("大图") ||
                                                                txt == QStringLiteral("复制") ||
                                                                txt == QStringLiteral("↗ 拖出")) {
                                                                legacyTransferRemoved = false;
                                                            }
                                                        }
                                                    }
                                                    const auto allItems =
                                                        inspPanel->findChildren<QQuickItem*>();
                                                    for (QQuickItem* child : allItems) {
                                                        if (child->property("text").toString() ==
                                                            QStringLiteral("↗ 拖出")) {
                                                            legacyTransferRemoved = false;
                                                        }
                                                    }
                                                    const bool hasDetail =
                                                        inspPanel->property("hasDetail").toBool();
                                                    bool sameRowAligned = false;
                                                    if (hierarchyOk && hasDetail &&
                                                        starsRow->height() > 0 &&
                                                        revealBtn->height() > 0 &&
                                                        openAppBtn->height() > 0) {
                                                        const qreal starCy =
                                                            starsRow
                                                                ->mapToScene(QPointF(
                                                                    0.0, starsRow->height() * 0.5))
                                                                .y();
                                                        const qreal revCy =
                                                            revealBtn
                                                                ->mapToScene(QPointF(
                                                                    0.0,
                                                                    revealBtn->height() * 0.5))
                                                                .y();
                                                        const qreal appCy =
                                                            openAppBtn
                                                                ->mapToScene(QPointF(
                                                                    0.0,
                                                                    openAppBtn->height() * 0.5))
                                                                .y();
                                                        sameRowAligned =
                                                            qAbs(revCy - starCy) < 2.0 &&
                                                            qAbs(appCy - starCy) < 2.0;
                                                    }
                                                    inspActionsOk = hierarchyOk && iconsDistinct &&
                                                                    legacyTransferRemoved &&
                                                                    sameRowAligned;
                                                    qInfo().noquote()
                                                        << QStringLiteral(
                                                               "[Smoke InspectorActions] "
                                                               "hierarchy=%1 icons=%2(%3/%4) "
                                                               "removed=%5 aligned=%6 detail=%7")
                                                               .arg(hierarchyOk ? 1 : 0)
                                                               .arg(iconsDistinct ? 1 : 0)
                                                               .arg(openAppIcon, openUrlIcon)
                                                               .arg(legacyTransferRemoved ? 1 : 0)
                                                               .arg(sameRowAligned ? 1 : 0)
                                                               .arg(hasDetail ? 1 : 0);
                                                }

                                                const bool lightboxGuardOk = galleryMenuOpened &&
                                                                             lbOpened &&
                                                                             assetMenuBlocked &&
                                                                             folderMenuBlocked &&
                                                                             inspActionsOk;
                                                qInfo().noquote()
                                                    << QStringLiteral(
                                                           "[Smoke Lightbox] galleryMenu=%1 "
                                                           "lbOpen=%2 assetBlocked=%3 "
                                                           "folderBlocked=%4")
                                                           .arg(galleryMenuOpened ? 1 : 0)
                                                           .arg(lbOpened ? 1 : 0)
                                                           .arg(assetMenuBlocked ? 1 : 0)
                                                           .arg(folderMenuBlocked ? 1 : 0);
                                                if (!lightboxGuardOk) {
                                                    QCoreApplication::exit(15);
                                                    return;
                                                }

                                                // 阶段 8：验证独立白板窗口左上角标题完整展示不截短，且顶部功能条与标题栏磨砂为实时随背景刷新
                                                qmlBoardCtrl->createBoard(
                                                    QStringLiteral("角色原画与光影参考研究白板"),
                                                    QStringLiteral("dots"), true);
                                                qmlShellCtrl->setBoardDetached(true);
                                                QTimer::singleShot(
                                                    300, smokeWin,
                                                    [smokeWin, qmlShellCtrl, qmlBoardCtrl, listBox,
                                                     ctxMenu, sendClick]() {
                                                        QQuickWindow* boardWin = nullptr;
                                                        for (QWindow* w :
                                                             QGuiApplication::topLevelWindows()) {
                                                            if (w != smokeWin) {
                                                                if (auto* qw =
                                                                        qobject_cast<QQuickWindow*>(
                                                                            w)) {
                                                                    if (qw->findChild<QQuickItem*>(
                                                                            QStringLiteral(
                                                                                "boardWindowSwitcherBtn")) !=
                                                                        nullptr) {
                                                                        boardWin = qw;
                                                                        break;
                                                                    }
                                                                }
                                                            }
                                                        }
                                                        if (!boardWin) {
                                                            qWarning() << "[Smoke BoardWindow] "
                                                                          "detached window not "
                                                                          "found";
                                                            QCoreApplication::exit(16);
                                                            return;
                                                        }
                                                        QCoreApplication::processEvents();
                                                        auto* switcherBtn =
                                                            boardWin->findChild<QQuickItem*>(
                                                                QStringLiteral(
                                                                    "boardWindowSwitcherBtn"));
                                                        auto* titleText =
                                                            boardWin->findChild<QQuickItem*>(
                                                                QStringLiteral(
                                                                    "boardWindowTitleText"));
                                                        auto* toolbar =
                                                            boardWin->findChild<QQuickItem*>(
                                                                QStringLiteral("boardToolbar"));
                                                        auto* toolbarGlass =
                                                            boardWin->findChild<QQuickItem*>(
                                                                QStringLiteral(
                                                                    "boardToolbarGlass"));
                                                        auto* subGlass =
                                                            boardWin->findChild<QQuickItem*>(
                                                                QStringLiteral(
                                                                    "boardToolbarSubGlass"));
                                                        auto* titleGlass =
                                                            boardWin->findChild<QQuickItem*>(
                                                                QStringLiteral(
                                                                    "boardWindowTitleGlass"));

                                                        auto waitForBoardName =
                                                            [qmlBoardCtrl](const QString& target) {
                                                                QElapsedTimer wait;
                                                                wait.start();
                                                                while (wait.elapsed() < 1000 &&
                                                                       qmlBoardCtrl->boardName() !=
                                                                           target) {
                                                                    QCoreApplication::processEvents(
                                                                        QEventLoop::AllEvents, 15);
                                                                }
                                                                QElapsedTimer settle;
                                                                settle.start();
                                                                while (settle.elapsed() < 40) {
                                                                    QCoreApplication::processEvents(
                                                                        QEventLoop::AllEvents, 10);
                                                                }
                                                            };

                                                        const QString midTitle = QStringLiteral(
                                                            "角色原画与光影参考研究白板");
                                                        waitForBoardName(midTitle);
                                                        const qreal midTxtW =
                                                            titleText ? titleText->width() : 0.0;
                                                        const qreal midSwW =
                                                            switcherBtn ? switcherBtn->width()
                                                                        : 0.0;
                                                        const bool midTrunc =
                                                            titleText
                                                                ? titleText->property("truncated")
                                                                      .toBool()
                                                                : true;
                                                        const bool midNotTruncated =
                                                            titleText != nullptr && !midTrunc &&
                                                            midTxtW >= 140.0 &&
                                                            switcherBtn != nullptr &&
                                                            midSwW >= 195.0;

                                                        // 切换至默认四字名“新建白板”，确保不再被错误截成两字“新建…”
                                                        const QString bid = qmlBoardCtrl->boardId();
                                                        const QString shortTitle =
                                                            QStringLiteral("新建白板");
                                                        qmlBoardCtrl->renameBoard(bid, shortTitle);
                                                        waitForBoardName(shortTitle);
                                                        const qreal shortTxtW =
                                                            titleText ? titleText->width() : 0.0;
                                                        const bool shortTrunc =
                                                            titleText
                                                                ? titleText->property("truncated")
                                                                      .toBool()
                                                                : true;
                                                        const bool shortNotTruncated =
                                                            titleText != nullptr && !shortTrunc &&
                                                            shortTxtW >= 48.0 && shortTxtW <= 110.0;

                                                        // 切换至超长标题，验证宽度可延展至接近 maxSwitcherWidth 且不会突破上限
                                                        const QString longTitle = QStringLiteral(
                                                            "超长白板标题用于验证独立窗口顶部标题栏充分展开显示而不会过早省略截断测试文本");
                                                        qmlBoardCtrl->renameBoard(bid, longTitle);
                                                        waitForBoardName(longTitle);
                                                        const qreal maxSwW =
                                                            switcherBtn
                                                                ? switcherBtn
                                                                      ->property("maxSwitcherWidth")
                                                                      .toReal()
                                                                : 0.0;
                                                        const qreal longSwW =
                                                            switcherBtn ? switcherBtn->width()
                                                                        : 0.0;
                                                        const qreal longTxtW =
                                                            titleText ? titleText->width() : 0.0;
                                                        const bool longExpandedOk =
                                                            titleText != nullptr &&
                                                            switcherBtn != nullptr &&
                                                            longTxtW >=
                                                                qMin<qreal>(340.0, maxSwW - 65.0) &&
                                                            longSwW <= maxSwW + 1.0;

                                                        auto* mainCapture =
                                                            toolbarGlass
                                                                ? toolbarGlass->findChild<QObject*>(
                                                                      QStringLiteral(
                                                                          "backdropCaptureSource"))
                                                                : nullptr;
                                                        const bool toolbarLiveOk =
                                                            toolbarGlass != nullptr &&
                                                            toolbarGlass->property("liveBackdrop")
                                                                .toBool() &&
                                                            toolbarGlass->property("blurActive")
                                                                .toBool() &&
                                                            toolbarGlass->property("backdropSource")
                                                                    .value<QObject*>() != nullptr &&
                                                            toolbarGlass->property("blurMax")
                                                                    .toInt() == 64 &&
                                                            toolbarGlass->property("blurStrength")
                                                                    .toReal() >= 0.99 &&
                                                            toolbarGlass->property("blurMultiplier")
                                                                    .toReal() >= 0.15 &&
                                                            toolbarGlass->property("blurMultiplier")
                                                                    .toReal() <= 0.35 &&
                                                            toolbarGlass
                                                                    ->property(
                                                                        "backdropCaptureScale")
                                                                    .toReal() >= 0.45 &&
                                                            toolbarGlass
                                                                    ->property(
                                                                        "backdropCaptureScale")
                                                                    .toReal() <= 0.55 &&
                                                            toolbarGlass
                                                                    ->property("luminosityOpacity")
                                                                    .toReal() >= 0.40 &&
                                                            toolbarGlass
                                                                    ->property("latchedCaptureRect")
                                                                    .toRectF()
                                                                    .width() > 200.0 &&
                                                            mainCapture != nullptr &&
                                                            mainCapture->property("live").toBool();

                                                        bool subLiveOk = false;
                                                        if (toolbar && subGlass) {
                                                            toolbar->setProperty(
                                                                "openMenu",
                                                                QStringLiteral("align"));
                                                            QCoreApplication::processEvents();
                                                            auto* subCapture =
                                                                subGlass->findChild<QObject*>(
                                                                    QStringLiteral(
                                                                        "backdropCaptureSource"));
                                                            subLiveOk =
                                                                subGlass->property("liveBackdrop")
                                                                    .toBool() &&
                                                                subGlass->property("backdropSource")
                                                                        .value<QObject*>() !=
                                                                    nullptr &&
                                                                subCapture != nullptr &&
                                                                subCapture->property("live")
                                                                    .toBool();
                                                            toolbar->setProperty("openMenu",
                                                                                 QString());
                                                        }

                                                        const bool titleGlassOk =
                                                            titleGlass != nullptr &&
                                                            toolbarGlass != nullptr &&
                                                            titleGlass->property("liveBackdrop")
                                                                .toBool() &&
                                                            titleGlass->property("backdropSource")
                                                                    .value<QObject*>() ==
                                                                toolbarGlass
                                                                    ->property("backdropSource")
                                                                    .value<QObject*>();

                                                        qInfo().noquote()
                                                            << QStringLiteral(
                                                                   "[Smoke BoardWindow] "
                                                                   "winW=%1 titleMid=%2(w=%3/%4) "
                                                                   "titleShort=%5(w=%6) "
                                                                   "titleLong=%7(txt=%8 sw=%9 max=%10) "
                                                                   "toolbarLive=%11 subLive=%12 "
                                                                   "titleGlass=%13")
                                                                   .arg(boardWin->width())
                                                                   .arg(midNotTruncated ? 1 : 0)
                                                                   .arg(midTxtW, 0, 'f', 1)
                                                                   .arg(midSwW, 0, 'f', 1)
                                                                   .arg(shortNotTruncated ? 1 : 0)
                                                                   .arg(shortTxtW, 0, 'f', 1)
                                                                   .arg(longExpandedOk ? 1 : 0)
                                                                   .arg(longTxtW, 0, 'f', 1)
                                                                   .arg(longSwW, 0, 'f', 1)
                                                                   .arg(maxSwW, 0, 'f', 1)
                                                                   .arg(toolbarLiveOk ? 1 : 0)
                                                                   .arg(subLiveOk ? 1 : 0)
                                                                   .arg(titleGlassOk ? 1 : 0);

                                                        qmlShellCtrl->setBoardDetached(false);
                                                        qmlBoardCtrl->closeBoard();
                                                        QCoreApplication::processEvents();

                                                        const bool boardStageOk =
                                                            midNotTruncated && shortNotTruncated &&
                                                            longExpandedOk && toolbarLiveOk &&
                                                            subLiveOk && titleGlassOk;
                                                        if (!boardStageOk) {
                                                            QCoreApplication::exit(16);
                                                            return;
                                                        }

                                                        // 阶段 9：验证素材库管理弹窗紧凑标题留白、导出素材库菜单、最近素材库分隔容器，以及文件夹/根目录右键素材包菜单
                                                        auto* openMgrBtn =
                                                            smokeWin->findChild<QQuickItem*>(
                                                                QStringLiteral(
                                                                    "openLibraryManagerBtn"));
                                                        bool mgrOpened = false;
                                                        if (openMgrBtn != nullptr) {
                                                            const QPointF pt =
                                                                openMgrBtn->mapToScene(QPointF(
                                                                    openMgrBtn->width() * 0.5,
                                                                    openMgrBtn->height() * 0.5));
                                                            sendClick(pt, Qt::LeftButton);
                                                            mgrOpened = true;
                                                        }
                                                        QTimer::singleShot(
                                                            160, smokeWin,
                                                            [smokeWin, mgrOpened, listBox, ctxMenu,
                                                             sendClick]() {
                                                                auto* mgrModal =
                                                                    smokeWin->findChild<QQuickItem*>(
                                                                        QStringLiteral(
                                                                            "libraryManagerModal"));
                                                                auto* hdrRow =
                                                                    mgrModal != nullptr
                                                                        ? mgrModal
                                                                              ->findChild<QQuickItem*>(
                                                                                  QStringLiteral(
                                                                                      "modalHeaderRow"))
                                                                        : nullptr;
                                                                auto* hdrDiv =
                                                                    mgrModal != nullptr
                                                                        ? mgrModal
                                                                              ->findChild<QQuickItem*>(
                                                                                  QStringLiteral(
                                                                                      "modalHeaderDivider"))
                                                                        : nullptr;
                                                                auto* expBtn =
                                                                    mgrModal != nullptr
                                                                        ? mgrModal
                                                                              ->findChild<QQuickItem*>(
                                                                                  QStringLiteral(
                                                                                      "exportLibraryBtn"))
                                                                        : nullptr;
                                                                auto* recentCard =
                                                                    mgrModal != nullptr
                                                                        ? mgrModal
                                                                              ->findChild<QQuickItem*>(
                                                                                  QStringLiteral(
                                                                                      "recentLibrariesCard"))
                                                                        : nullptr;

                                                                const qreal hdrH =
                                                                    hdrRow != nullptr
                                                                        ? hdrRow->height()
                                                                        : 999.0;
                                                                const qreal divY =
                                                                    hdrDiv != nullptr
                                                                        ? hdrDiv->y()
                                                                        : 999.0;
                                                                const bool headerCompactOk =
                                                                    hdrRow != nullptr &&
                                                                    hdrDiv != nullptr &&
                                                                    hdrH <= 28.0 && divY <= 48.0;

                                                                bool exportMenuOk = false;
                                                                if (expBtn != nullptr) {
                                                                    const QPointF expPt =
                                                                        expBtn->mapToScene(QPointF(
                                                                            expBtn->width() * 0.5,
                                                                            expBtn->height() *
                                                                                0.5));
                                                                    sendClick(expPt,
                                                                              Qt::LeftButton);
                                                                    auto* expFolderItem =
                                                                        smokeWin->findChild<
                                                                            QQuickItem*>(
                                                                            QStringLiteral(
                                                                                "exportLibraryAsFolderItem"));
                                                                    auto* expPackItem =
                                                                        smokeWin->findChild<
                                                                            QQuickItem*>(
                                                                            QStringLiteral(
                                                                                "exportLibraryAsPackItem"));
                                                                    exportMenuOk =
                                                                        expFolderItem != nullptr &&
                                                                        expPackItem != nullptr &&
                                                                        expFolderItem
                                                                            ->isVisible() &&
                                                                        expPackItem->isVisible();
                                                                    if (auto* expMenu =
                                                                            smokeWin
                                                                                ->findChild<QObject*>(
                                                                                    QStringLiteral(
                                                                                        "exportLibraryMenu"))) {
                                                                        QMetaObject::invokeMethod(
                                                                            expMenu, "close");
                                                                    }
                                                                }
                                                                const bool recentCardOk =
                                                                    recentCard != nullptr &&
                                                                    recentCard->height() >= 48.0;

                                                                // 关闭弹窗并验证左侧文件夹根目录与子文件夹右键素材包菜单
                                                                if (mgrModal != nullptr) {
                                                                    QMetaObject::invokeMethod(
                                                                        mgrModal, "closed");
                                                                    QCoreApplication::processEvents();
                                                                }

                                                                bool folderMenuPackOk = false;
                                                                if (listBox != nullptr &&
                                                                    ctxMenu != nullptr) {
                                                                    // 根目录空白右键：导入素材包可见，导出为素材包不可见
                                                                    const QPointF emptyPt =
                                                                        listBox->mapToScene(QPointF(
                                                                            listBox->width() * 0.5,
                                                                            listBox->height() *
                                                                                0.7));
                                                                    sendClick(emptyPt,
                                                                              Qt::RightButton);
                                                                    auto* ctxImportPack =
                                                                        smokeWin->findChild<
                                                                            QQuickItem*>(
                                                                            QStringLiteral(
                                                                                "ctxImportPackItem"));
                                                                    auto* ctxExportPack =
                                                                        smokeWin->findChild<
                                                                            QQuickItem*>(
                                                                            QStringLiteral(
                                                                                "ctxExportFolderPackItem"));
                                                                    const bool rootImpVis =
                                                                        ctxImportPack != nullptr &&
                                                                        ctxImportPack->isVisible();
                                                                    const bool rootExpVis =
                                                                        ctxExportPack != nullptr &&
                                                                        ctxExportPack->isVisible();
                                                                    QMetaObject::invokeMethod(
                                                                        ctxMenu, "close");
                                                                    QCoreApplication::processEvents();

                                                                    // 文件夹行右键：导入素材包(子文件夹)与导出为素材包均可见
                                                                    const QPointF rowPt =
                                                                        listBox->mapToScene(
                                                                            QPointF(80.0, 15.0));
                                                                    sendClick(rowPt,
                                                                              Qt::RightButton);
                                                                    const bool fldImpVis =
                                                                        ctxImportPack != nullptr &&
                                                                        ctxImportPack->isVisible();
                                                                    const bool fldExpVis =
                                                                        ctxExportPack != nullptr &&
                                                                        ctxExportPack->isVisible();
                                                                    const bool fldSubLabel =
                                                                        ctxImportPack != nullptr &&
                                                                        ctxImportPack
                                                                            ->property("text")
                                                                            .toString()
                                                                            .contains(
                                                                                QStringLiteral(
                                                                                    "子文件夹"));
                                                                    folderMenuPackOk = rootImpVis &&
                                                                                       !rootExpVis &&
                                                                                       fldImpVis &&
                                                                                       fldExpVis &&
                                                                                       fldSubLabel;
                                                                    QMetaObject::invokeMethod(
                                                                        ctxMenu, "close");
                                                                }

                                                                qInfo().noquote()
                                                                    << QStringLiteral(
                                                                           "[Smoke LibraryManager] "
                                                                           "opened=%1 "
                                                                           "hdrCompact=%2(h=%3,divY=%4) "
                                                                           "exportMenu=%5 "
                                                                           "recentCard=%6 "
                                                                           "folderPackCtx=%7")
                                                                           .arg(mgrOpened ? 1 : 0)
                                                                           .arg(headerCompactOk ? 1
                                                                                                : 0)
                                                                           .arg(hdrH, 0, 'f', 1)
                                                                           .arg(divY, 0, 'f', 1)
                                                                           .arg(exportMenuOk ? 1
                                                                                             : 0)
                                                                           .arg(recentCardOk ? 1
                                                                                             : 0)
                                                                           .arg(folderMenuPackOk
                                                                                    ? 1
                                                                                    : 0);
                                                                const bool stage9Ok =
                                                                    mgrOpened && headerCompactOk &&
                                                                    exportMenuOk && recentCardOk &&
                                                                    folderMenuPackOk;
                                                                if (!stage9Ok) {
                                                                    QCoreApplication::exit(17);
                                                                    return;
                                                                }

                                                                // 阶段 10：验证文件夹树真实鼠标拖拽排序 + 文件夹右键「移动到文件夹」二级搜索/最近10个菜单
                                                                auto* libCtrl = miaopic::LibraryController::singletonSlot();
                                                                auto* orgCtrl = miaopic::OrganizeController::singletonSlot();
                                                                if (libCtrl == nullptr || orgCtrl == nullptr || listBox == nullptr || ctxMenu == nullptr) {
                                                                    QCoreApplication::exit(18);
                                                                    return;
                                                                }
                                                                // 仅 1 个根文件夹时，listBox 下半部为空白区：验证空白右键隐藏「移动到文件夹」二级菜单
                                                                sendClick(listBox->mapToScene(QPointF(80.0, listBox->height() - 12.0)), Qt::RightButton);
                                                                const bool hiddenOnEmptyOk =
                                                                    smokeWin->findChild<QObject*>(QStringLiteral("ctxMoveFolderSubMenu")) == nullptr;
                                                                QMetaObject::invokeMethod(ctxMenu, "close");
                                                                QCoreApplication::processEvents();

                                                                orgCtrl->createFolder(QString(), QStringLiteral("排序二"));
                                                                orgCtrl->createFolder(QString(), QStringLiteral("排序三"));
                                                                QTimer::singleShot(260, smokeWin, [smokeWin, listBox, ctxMenu, sendClick, libCtrl, hiddenOnEmptyOk]() {
                                                                    const QString id0 = libCtrl->folderIdAtVisibleRow(0);
                                                                    const QString id1 = libCtrl->folderIdAtVisibleRow(1);
                                                                    const QString id2 = libCtrl->folderIdAtVisibleRow(2);
                                                                    if (id0.isEmpty() || id1.isEmpty() || id2.isEmpty()) {
                                                                        qWarning() << "[Smoke FolderDragMove] missing 3 root folders";
                                                                        QCoreApplication::exit(18);
                                                                        return;
                                                                    }
                                                                    libCtrl->recordRecentFolder(id0);
                                                                    libCtrl->recordRecentFolder(id1);
                                                                    libCtrl->recordRecentFolder(id2);

                                                                    auto* treePanel = smokeWin->findChild<QQuickItem*>(QStringLiteral("folderTreePanel"));
                                                                    auto* dropInd = smokeWin->findChild<QQuickItem*>(QStringLiteral("folderDropIndicator"));
                                                                    const auto* dev = QPointingDevice::primaryPointingDevice();
                                                                    // 拖动第 1 行(y=45, id1) 到第 0 行顶部(y=6, id0 之前)，坐标严格处于 listBox 可视高度内
                                                                    const QPointF pStart = listBox->mapToScene(QPointF(80.0, 45.0));
                                                                    const QPointF pMid = listBox->mapToScene(QPointF(80.0, 24.0));
                                                                    const QPointF pTop = listBox->mapToScene(QPointF(80.0, 6.0));
                                                                    QMouseEvent pressEv(QEvent::MouseButtonPress, pStart, pStart, smokeWin->mapToGlobal(pStart),
                                                                                        Qt::LeftButton, Qt::LeftButton, Qt::NoModifier, dev);
                                                                    pressEv.setTimestamp(200);
                                                                    QCoreApplication::sendEvent(smokeWin, &pressEv);
                                                                    QMouseEvent moveMidEv(QEvent::MouseMove, pMid, pMid, smokeWin->mapToGlobal(pMid),
                                                                                          Qt::NoButton, Qt::LeftButton, Qt::NoModifier, dev);
                                                                    moveMidEv.setTimestamp(220);
                                                                    QCoreApplication::sendEvent(smokeWin, &moveMidEv);
                                                                    QMouseEvent moveTopEv(QEvent::MouseMove, pTop, pTop, smokeWin->mapToGlobal(pTop),
                                                                                          Qt::NoButton, Qt::LeftButton, Qt::NoModifier, dev);
                                                                    moveTopEv.setTimestamp(240);
                                                                    QCoreApplication::sendEvent(smokeWin, &moveTopEv);
                                                                    QCoreApplication::processEvents();

                                                                    const bool dragStartedOk = treePanel != nullptr &&
                                                                                               treePanel->property("folderDragActive").toBool() &&
                                                                                               treePanel->property("dragHasValidTarget").toBool() &&
                                                                                               treePanel->property("dragTargetBeforeId").toString() == id0 &&
                                                                                               dropInd != nullptr && dropInd->isVisible();

                                                                    QMouseEvent relEv(QEvent::MouseButtonRelease, pTop, pTop, smokeWin->mapToGlobal(pTop),
                                                                                      Qt::LeftButton, Qt::NoButton, Qt::NoModifier, dev);
                                                                    relEv.setTimestamp(260);
                                                                    QCoreApplication::sendEvent(smokeWin, &relEv);
                                                                    QCoreApplication::processEvents();

                                                                    const bool optimisticOrderOk =
                                                                        treePanel != nullptr &&
                                                                        !treePanel->property("folderDragActive").toBool() &&
                                                                        libCtrl->folderIdAtVisibleRow(0) == id1 &&
                                                                        libCtrl->folderIdAtVisibleRow(1) == id0 &&
                                                                        libCtrl->folderIdAtVisibleRow(2) == id2;

                                                                    // 单击第 1 行(现在是 id0)仍应正常选中文件夹
                                                                    sendClick(listBox->mapToScene(QPointF(80.0, 45.0)), Qt::LeftButton);
                                                                    const bool clickSelectOk =
                                                                        libCtrl->activeSection() == QStringLiteral("folder") &&
                                                                        libCtrl->activeFolderId() == id0;

                                                                    QTimer::singleShot(200, smokeWin, [smokeWin, listBox, ctxMenu, sendClick, libCtrl,
                                                                                                       id0, id1, id2, dragStartedOk, optimisticOrderOk, clickSelectOk, hiddenOnEmptyOk]() {
                                                                        const bool persistedOrderOk =
                                                                            libCtrl->folderIdAtVisibleRow(0) == id1 &&
                                                                            libCtrl->folderIdAtVisibleRow(1) == id0 &&
                                                                            libCtrl->folderIdAtVisibleRow(2) == id2;

                                                                        // 右键第 0 行(id1)并打开「移动到文件夹」二级菜单，搜索「排序三」并移动成为其子文件夹
                                                                        sendClick(listBox->mapToScene(QPointF(80.0, 15.0)), Qt::RightButton);
                                                                        auto* moveSub = smokeWin->findChild<QObject*>(QStringLiteral("ctxMoveFolderSubMenu"));
                                                                        bool moveMenuOk = false;
                                                                        if (moveSub != nullptr) {
                                                                            QMetaObject::invokeMethod(moveSub, "open");
                                                                            QCoreApplication::processEvents();
                                                                            auto* picker = moveSub->findChild<QObject*>(QStringLiteral("ctxMoveFolderSubMenuPicker"));
                                                                            auto* searchField = moveSub->findChild<QQuickItem*>(QStringLiteral("ctxMoveFolderSubMenuSearchInput"));
                                                                            auto* listView = moveSub->findChild<QQuickItem*>(QStringLiteral("ctxMoveFolderSubMenuListView"));
                                                                            const int recentCount = listView != nullptr ? listView->property("count").toInt() : -1;
                                                                            if (picker != nullptr) {
                                                                                picker->setProperty("searchQuery", QStringLiteral("排序三"));
                                                                                QCoreApplication::processEvents();
                                                                            }
                                                                            const int searchCount = listView != nullptr ? listView->property("count").toInt() : -1;
                                                                            moveMenuOk = (searchField != nullptr && searchField->isVisible() &&
                                                                                          recentCount == 2 && searchCount == 1);
                                                                            if (picker != nullptr && moveMenuOk) {
                                                                                QMetaObject::invokeMethod(picker, "commitFolder", Q_ARG(QString, id2));
                                                                                QCoreApplication::processEvents();
                                                                            } else {
                                                                                QMetaObject::invokeMethod(ctxMenu, "close");
                                                                            }
                                                                        }

                                                                        QTimer::singleShot(220, smokeWin, [smokeWin, libCtrl, sendClick, id0, id1, id2, dragStartedOk, optimisticOrderOk,
                                                                                                           clickSelectOk, persistedOrderOk, hiddenOnEmptyOk, moveMenuOk]() {
                                                                            bool movedChildOk = false;
                                                                            for (const QVariant& v : libCtrl->flatFolders()) {
                                                                                const QVariantMap m = v.toMap();
                                                                                if (m.value(QStringLiteral("id")).toString() == id1) {
                                                                                    movedChildOk = (m.value(QStringLiteral("parentId")).toString() == id2);
                                                                                    break;
                                                                                }
                                                                            }
                                                                            const bool recentTopOk =
                                                                                !libCtrl->recentFolders().isEmpty() &&
                                                                                libCtrl->recentFolders().first().toMap().value(QStringLiteral("id")).toString() == id2;
                                                                            qInfo().noquote()
                                                                                << QStringLiteral("[Smoke FolderDragMove] drag=%1 opt=%2 click=%3 persist=%4 hideEmpty=%5 menu=%6 moved=%7 recentTop=%8")
                                                                                       .arg(dragStartedOk ? 1 : 0)
                                                                                       .arg(optimisticOrderOk ? 1 : 0)
                                                                                       .arg(clickSelectOk ? 1 : 0)
                                                                                       .arg(persistedOrderOk ? 1 : 0)
                                                                                       .arg(hiddenOnEmptyOk ? 1 : 0)
                                                                                       .arg(moveMenuOk ? 1 : 0)
                                                                                       .arg(movedChildOk ? 1 : 0)
                                                                                       .arg(recentTopOk ? 1 : 0);
                                                                            const bool stage10Ok = dragStartedOk && optimisticOrderOk && clickSelectOk &&
                                                                                                   persistedOrderOk && hiddenOnEmptyOk && moveMenuOk &&
                                                                                                   movedChildOk && recentTopOk;
                                                                            if (!stage10Ok) {
                                                                                QCoreApplication::exit(18);
                                                                                return;
                                                                            }

                                                                            // 阶段 11：验证按 Delete 键删除当前选中文件夹时弹出「保留素材 / 删除素材」选择弹窗，
                                                                            // 且 Esc 取消、保留素材、删除素材三条路径全部生效
                                                                            auto* orgCtrl = miaopic::OrganizeController::singletonSlot();
                                                                            if (orgCtrl == nullptr) {
                                                                                QCoreApplication::exit(19);
                                                                                return;
                                                                            }
                                                                            libCtrl->selectSection(QStringLiteral("all"));
                                                                            QTimer::singleShot(140, smokeWin, [smokeWin, libCtrl, orgCtrl, sendClick, id0, id2]() {
                                                                                const QString sampleAid =
                                                                                    libCtrl->currentAssetCount() > 0
                                                                                        ? libCtrl->cardAssetIdForIndex(0)
                                                                                        : QString();
                                                                                if (sampleAid.isEmpty()) {
                                                                                    qWarning() << "[Smoke FolderDeleteKey] missing sample asset";
                                                                                    QCoreApplication::exit(19);
                                                                                    return;
                                                                                }
                                                                                orgCtrl->assignFolders({sampleAid}, {id0}, QStringLiteral("add"));
                                                                                QTimer::singleShot(160, smokeWin, [smokeWin, libCtrl, orgCtrl, sendClick, id0, id2, sampleAid]() {
                                                                                    libCtrl->selectSection(QStringLiteral("folder"), id0);
                                                                                    QTimer::singleShot(140, smokeWin, [smokeWin, libCtrl, orgCtrl, sendClick, id0, id2, sampleAid]() {
                                                                                        smokeWin->requestActivate();
                                                                                        QCoreApplication::processEvents();
                                                                                        // 0) 文件夹内选中素材时，按 Delete 应优先删除素材而非弹出删除文件夹弹窗
                                                                                        auto* gallery = smokeWin->findChild<QQuickItem*>(QStringLiteral("galleryView"));
                                                                                        if (gallery != nullptr) {
                                                                                            QMetaObject::invokeMethod(gallery, "selectAll");
                                                                                            QCoreApplication::processEvents();
                                                                                        }
                                                                                        QTest::keyClick(smokeWin, Qt::Key_Delete);
                                                                                        QTimer::singleShot(180, smokeWin, [smokeWin, libCtrl, orgCtrl, sendClick, id0, id2, sampleAid]() {
                                                                                            auto* preModal = smokeWin->findChild<QQuickItem*>(QStringLiteral("folderDeleteChoiceModal"));
                                                                                            const bool assetFirstOk =
                                                                                                (preModal == nullptr || !preModal->property("open").toBool()) &&
                                                                                                libCtrl->totalFolderCount() == 3 &&
                                                                                                libCtrl->countTrashed() == 1;
                                                                                            orgCtrl->removeAssets({sampleAid}, QStringLiteral("restore"));
                                                                                            QTimer::singleShot(180, smokeWin, [smokeWin, libCtrl, orgCtrl, sendClick, id0, id2, sampleAid, assetFirstOk]() {
                                                                                                libCtrl->selectSection(QStringLiteral("folder"), id0);
                                                                                                QCoreApplication::processEvents();
                                                                                                QTest::keyClick(smokeWin, Qt::Key_Delete);

                                                                                                QTimer::singleShot(180, smokeWin, [smokeWin, libCtrl, orgCtrl, sendClick, id0, id2, sampleAid, assetFirstOk]() {
                                                                                                    auto* modal = smokeWin->findChild<QQuickItem*>(QStringLiteral("folderDeleteChoiceModal"));
                                                                                                    const bool modalOpenedOk =
                                                                                                        modal != nullptr &&
                                                                                                        modal->property("open").toBool() &&
                                                                                                        modal->property("fid").toString() == id0 &&
                                                                                                        modal->property("exclCount").toInt() == 1 &&
                                                                                                        modal->property("secondaryText").toString() == QStringLiteral("保留素材") &&
                                                                                                        modal->property("confirmText").toString() == QStringLiteral("删除素材");

                                                                                                    // 1) 按 Esc 取消不删除文件夹
                                                                                                    QTest::keyClick(smokeWin, Qt::Key_Escape);
                                                                                                    QCoreApplication::processEvents();
                                                                                                    const bool escClosedOk =
                                                                                                        modal != nullptr &&
                                                                                                        !modal->property("open").toBool() &&
                                                                                                        libCtrl->totalFolderCount() == 3;

                                                                                                    // 2) 再次按 Delete 并点击「保留素材」
                                                                                                    QTest::keyClick(smokeWin, Qt::Key_Delete);
                                                                                                    QTimer::singleShot(180, smokeWin, [smokeWin, libCtrl, orgCtrl, sendClick, id2, sampleAid, assetFirstOk, modalOpenedOk, escClosedOk]() {
                                                                                                        auto* modal2 = smokeWin->findChild<QQuickItem*>(QStringLiteral("folderDeleteChoiceModal"));
                                                                                                        auto* keepBtn = modal2 ? modal2->findChild<QQuickItem*>(QStringLiteral("confirmModalSecondaryBtn")) : nullptr;
                                                                                                        const bool reopenOk = modal2 != nullptr && modal2->property("open").toBool() && keepBtn != nullptr;
                                                                                                        if (reopenOk) {
                                                                                                            sendClick(keepBtn->mapToScene(QPointF(keepBtn->width() * 0.5, keepBtn->height() * 0.5)), Qt::LeftButton);
                                                                                                        }
                                                                                                        QTimer::singleShot(220, smokeWin, [smokeWin, libCtrl, orgCtrl, sendClick, id2, sampleAid, assetFirstOk, modalOpenedOk, escClosedOk, reopenOk]() {
                                                                                                            const bool keepDeletedFolderKeptAssetOk =
                                                                                                                libCtrl->totalFolderCount() == 2 &&
                                                                                                                libCtrl->activeSection() == QStringLiteral("all") &&
                                                                                                                libCtrl->countAll() == 1;

                                                                                                            // 3) 将素材归入含子文件夹的 id2，按 Delete 并点击「删除素材」
                                                                                                            orgCtrl->assignFolders({sampleAid}, {id2}, QStringLiteral("add"));
                                                                                                            QTimer::singleShot(160, smokeWin, [smokeWin, libCtrl, sendClick, id2, assetFirstOk, modalOpenedOk, escClosedOk, reopenOk, keepDeletedFolderKeptAssetOk]() {
                                                                                                                libCtrl->selectSection(QStringLiteral("folder"), id2);
                                                                                                                QCoreApplication::processEvents();
                                                                                                                QTest::keyClick(smokeWin, Qt::Key_Delete);
                                                                                                                QTimer::singleShot(180, smokeWin, [smokeWin, libCtrl, sendClick, id2, assetFirstOk, modalOpenedOk, escClosedOk, reopenOk, keepDeletedFolderKeptAssetOk]() {
                                                                                                                    auto* modal3 = smokeWin->findChild<QQuickItem*>(QStringLiteral("folderDeleteChoiceModal"));
                                                                                                                    auto* delBtn = modal3 ? modal3->findChild<QQuickItem*>(QStringLiteral("confirmModalPrimaryBtn")) : nullptr;
                                                                                                                    const bool delPlanOk =
                                                                                                                        modal3 != nullptr &&
                                                                                                                        modal3->property("open").toBool() &&
                                                                                                                        modal3->property("fid").toString() == id2 &&
                                                                                                                        modal3->property("subCount").toInt() == 1 &&
                                                                                                                        modal3->property("exclCount").toInt() == 1 &&
                                                                                                                        delBtn != nullptr;
                                                                                                                    if (delPlanOk) {
                                                                                                                        sendClick(delBtn->mapToScene(QPointF(delBtn->width() * 0.5, delBtn->height() * 0.5)), Qt::LeftButton);
                                                                                                                    }
                                                                                                                    QTimer::singleShot(260, smokeWin, [smokeWin, libCtrl, sendClick, assetFirstOk, modalOpenedOk, escClosedOk, reopenOk, keepDeletedFolderKeptAssetOk, delPlanOk]() {
                                                                                                                        const bool deletedFolderAndAssetOk =
                                                                                                                            libCtrl->totalFolderCount() == 0 &&
                                                                                                                            libCtrl->activeSection() == QStringLiteral("all") &&
                                                                                                                            libCtrl->countAll() == 0;
                                                                                                                        qInfo().noquote()
                                                                                                                            << QStringLiteral("[Smoke FolderDeleteKey] assetFirst=%1 open=%2 esc=%3 reopen=%4 keep=%5 delPlan=%6 delAll=%7")
                                                                                                                                   .arg(assetFirstOk ? 1 : 0)
                                                                                                                                   .arg(modalOpenedOk ? 1 : 0)
                                                                                                                                   .arg(escClosedOk ? 1 : 0)
                                                                                                                                   .arg(reopenOk ? 1 : 0)
                                                                                                                                   .arg(keepDeletedFolderKeptAssetOk ? 1 : 0)
                                                                                                                                   .arg(delPlanOk ? 1 : 0)
                                                                                                                                   .arg(deletedFolderAndAssetOk ? 1 : 0);
                                                                                                                        const bool stage11Ok =
                                                                                                                            assetFirstOk && modalOpenedOk && escClosedOk && reopenOk &&
                                                                                                                            keepDeletedFolderKeptAssetOk && delPlanOk && deletedFolderAndAssetOk;
                                                                                                                        if (!stage11Ok) {
                                                                                                                            QCoreApplication::exit(19);
                                                                                                                            return;
                                                                                                                        }

                                                                                                                        // 阶段 12：验证右键「新建子文件夹」插在子文件夹树顶部，右键「新建同级文件夹」插在所选文件夹下一个位置
                                                                                                                        auto* orgCtrl = miaopic::OrganizeController::singletonSlot();
                                                                                                                        auto* listBox = smokeWin->findChild<QQuickItem*>(QStringLiteral("folderListContainer"));
                                                                                                                        if (orgCtrl == nullptr || listBox == nullptr) {
                                                                                                                            QCoreApplication::exit(20);
                                                                                                                            return;
                                                                                                                        }
                                                                                                                        auto findVisualByName = [](QQuickItem* root, const QString& name) -> QQuickItem* {
                                                                                                                            QVector<QQuickItem*> stack;
                                                                                                                            if (root) stack.append(root);
                                                                                                                            while (!stack.isEmpty()) {
                                                                                                                                QQuickItem* cur = stack.takeLast();
                                                                                                                                if (cur->objectName() == name) return cur;
                                                                                                                                const auto kids = cur->childItems();
                                                                                                                                for (QQuickItem* k : kids) stack.append(k);
                                                                                                                            }
                                                                                                                            return nullptr;
                                                                                                                        };
                                                                                                                        orgCtrl->createFolder(QString(), QStringLiteral("位置一"));
                                                                                                                        QTimer::singleShot(140, smokeWin, [smokeWin, listBox, libCtrl, orgCtrl, sendClick, findVisualByName]() {
                                                                                                                            orgCtrl->createFolder(QString(), QStringLiteral("位置二"));
                                                                                                                            QTimer::singleShot(160, smokeWin, [smokeWin, listBox, libCtrl, orgCtrl, sendClick, findVisualByName]() {
                                                                                                                                const QString r1 = libCtrl->folderIdAtVisibleRow(0);
                                                                                                                                const QString r2 = libCtrl->folderIdAtVisibleRow(1);
                                                                                                                                if (r1.isEmpty() || r2.isEmpty()) {
                                                                                                                                    QCoreApplication::exit(20);
                                                                                                                                    return;
                                                                                                                                }
                                                                                                                                orgCtrl->createFolder(r1, QStringLiteral("旧子项"));
                                                                                                                                QTimer::singleShot(180, smokeWin, [smokeWin, listBox, libCtrl, sendClick, findVisualByName, r1, r2]() {
                                                                                                                                    const QString oldChild = libCtrl->folderIdAtVisibleRow(1);
                                                                                                                                    // 1) 右键第 0 行(r1) -> 点击「新建子文件夹」，草稿行必须在 row 1（旧子项之前）
                                                                                                                                    sendClick(listBox->mapToScene(QPointF(80.0, 15.0)), Qt::RightButton);
                                                                                                                                    auto* subItem = smokeWin->findChild<QQuickItem*>(QStringLiteral("ctxCreateFolderItem"));
                                                                                                                                    if (subItem != nullptr) {
                                                                                                                                        sendClick(subItem->mapToScene(QPointF(subItem->width() * 0.5, subItem->height() * 0.5)), Qt::LeftButton);
                                                                                                                                    }
                                                                                                                                    QTimer::singleShot(160, smokeWin, [smokeWin, listBox, libCtrl, sendClick, findVisualByName, r1, r2, oldChild]() {
                                                                                                                                        const bool subDraftTopOk =
                                                                                                                                            libCtrl->inlineFolderCreateActive() &&
                                                                                                                                            libCtrl->inlineDraftRowIndex() == 1 &&
                                                                                                                                            libCtrl->folderIdAtVisibleRow(2) == oldChild;
                                                                                                                                        auto* createIn = findVisualByName(listBox, QStringLiteral("folderInlineCreateInput"));
                                                                                                                                        if (createIn != nullptr) {
                                                                                                                                            createIn->setProperty("text", QStringLiteral("置顶子项"));
                                                                                                                                            QMetaObject::invokeMethod(createIn, "commitEdit");
                                                                                                                                            QCoreApplication::processEvents();
                                                                                                                                        }
                                                                                                                                        QTimer::singleShot(200, smokeWin, [smokeWin, listBox, libCtrl, sendClick, findVisualByName, r1, r2, oldChild, subDraftTopOk]() {
                                                                                                                                            const QString topChild = libCtrl->folderIdAtVisibleRow(1);
                                                                                                                                            const bool subCommittedTopOk =
                                                                                                                                                !topChild.isEmpty() &&
                                                                                                                                                topChild != oldChild &&
                                                                                                                                                libCtrl->folderNameById(topChild) == QStringLiteral("置顶子项") &&
                                                                                                                                                libCtrl->folderIdAtVisibleRow(2) == oldChild &&
                                                                                                                                                libCtrl->folderIdAtVisibleRow(3) == r2;

                                                                                                                                            // 2) 右键第 0 行(r1，含已展开的 2 个子项) -> 点击「新建同级文件夹」，草稿行必须在 row 3（r1 整棵子树之后、r2 之前）
                                                                                                                                            sendClick(listBox->mapToScene(QPointF(80.0, 15.0)), Qt::RightButton);
                                                                                                                                            auto* sibItem = smokeWin->findChild<QQuickItem*>(QStringLiteral("ctxCreateSiblingFolderItem"));
                                                                                                                                            if (sibItem != nullptr) {
                                                                                                                                                sendClick(sibItem->mapToScene(QPointF(sibItem->width() * 0.5, sibItem->height() * 0.5)), Qt::LeftButton);
                                                                                                                                            }
                                                                                                                                            QTimer::singleShot(160, smokeWin, [smokeWin, listBox, libCtrl, findVisualByName, r1, r2, topChild, oldChild, subDraftTopOk, subCommittedTopOk]() {
                                                                                                                                                const bool sibDraftNextOk =
                                                                                                                                                    libCtrl->inlineFolderCreateActive() &&
                                                                                                                                                    libCtrl->inlineDraftRowIndex() == 3 &&
                                                                                                                                                    libCtrl->folderIdAtVisibleRow(4) == r2;
                                                                                                                                                auto* sibIn = findVisualByName(listBox, QStringLiteral("folderInlineCreateInput"));
                                                                                                                                                if (sibIn != nullptr) {
                                                                                                                                                    sibIn->setProperty("text", QStringLiteral("同级下位"));
                                                                                                                                                    QMetaObject::invokeMethod(sibIn, "commitEdit");
                                                                                                                                                    QCoreApplication::processEvents();
                                                                                                                                                }
                                                                                                                                                QTimer::singleShot(200, smokeWin, [libCtrl, r1, r2, topChild, oldChild, subDraftTopOk, subCommittedTopOk, sibDraftNextOk]() {
                                                                                                                                                    const QString nextSib = libCtrl->folderIdAtVisibleRow(3);
                                                                                                                                                    const bool sibCommittedNextOk =
                                                                                                                                                        !nextSib.isEmpty() &&
                                                                                                                                                        libCtrl->folderNameById(nextSib) == QStringLiteral("同级下位") &&
                                                                                                                                                        libCtrl->folderIdAtVisibleRow(0) == r1 &&
                                                                                                                                                        libCtrl->folderIdAtVisibleRow(1) == topChild &&
                                                                                                                                                        libCtrl->folderIdAtVisibleRow(2) == oldChild &&
                                                                                                                                                        libCtrl->folderIdAtVisibleRow(4) == r2;
                                                                                                                                                    qInfo().noquote()
                                                                                                                                                        << QStringLiteral("[Smoke FolderCreatePos] subDraft=%1 subCommit=%2 sibDraft=%3 sibCommit=%4")
                                                                                                                                                               .arg(subDraftTopOk ? 1 : 0)
                                                                                                                                                               .arg(subCommittedTopOk ? 1 : 0)
                                                                                                                                                               .arg(sibDraftNextOk ? 1 : 0)
                                                                                                                                                               .arg(sibCommittedNextOk ? 1 : 0);
                                                                                                                                                    const bool stage12Ok =
                                                                                                                                                        subDraftTopOk && subCommittedTopOk &&
                                                                                                                                                        sibDraftNextOk && sibCommittedNextOk;
                                                                                                                                                    QCoreApplication::exit(stage12Ok ? 0 : 20);
                                                                                                                                                });
                                                                                                                                            });
                                                                                                                                        });
                                                                                                                                    });
                                                                                                                                });
                                                                                                                            });
                                                                                                                        });
                                                                                                                    });
                                                                                                                });
                                                                                                            });
                                                                                                        });
                                                                                                    });
                                                                                                });
                                                                                            });
                                                                                        });
                                                                                    });
                                                                                });
                                                                            });
                                                                        });
                                                                    });
                                                                });
                                                            });
                                                    });
                                            });
                                            });
                                    };

                                    qmlShellCtrl->setInspectorOpen(false);
                                    qmlShellCtrl->setInspectorPinned(false);
                                    QCoreApplication::processEvents();
                                    const qreal hudW0 = topHud->width();
                                    const qreal toolsX0 = rightTools->mapToScene(QPointF(0, 0)).x();
                                    const qreal galW0 = gallery->width();
                                    qmlShellCtrl->setInspectorOpen(true);
                                    QTimer::singleShot(
                                        320, smokeWin,
                                        [smokeWin, qmlShellCtrl, topHud, rightTools, gallery, hudW0,
                                         toolsX0, galW0, isInspectorShown, isInspectorHidden,
                                         hasNoGalleryOverlap, runPrefsStage]() {
                                            auto* inspectorPanel = smokeWin->findChild<QQuickItem*>(
                                                QStringLiteral("floatingInspectorPanel"));
                                            const qreal hudW1 = topHud->width();
                                            const qreal toolsX1 =
                                                rightTools->mapToScene(QPointF(0, 0)).x();
                                            const qreal galW1 = gallery->width();
                                            const bool hudStable = qAbs(hudW1 - hudW0) < 0.5 &&
                                                                   qAbs(toolsX1 - toolsX0) < 0.5;
                                            const bool defaultOpenShown =
                                                isInspectorShown(inspectorPanel);
                                            const bool defaultShrank = (galW0 - galW1) > 250.0;
                                            const bool defaultNoOverlap =
                                                hasNoGalleryOverlap(inspectorPanel);
                                            if (!hudStable || !defaultOpenShown || !defaultShrank ||
                                                !defaultNoOverlap) {
                                                qWarning().noquote()
                                                    << QStringLiteral(
                                                           "[Smoke Inspector] defaultOpen failed "
                                                           "hudStable=%1 shown=%2 shrank=%3 "
                                                           "noOverlap=%4 galW=%5->%6 panel=%7")
                                                           .arg(hudStable ? 1 : 0)
                                                           .arg(defaultOpenShown ? 1 : 0)
                                                           .arg(defaultShrank ? 1 : 0)
                                                           .arg(defaultNoOverlap ? 1 : 0)
                                                           .arg(galW0, 0, 'f', 1)
                                                           .arg(galW1, 0, 'f', 1)
                                                           .arg(inspectorPanel ? 1 : 0);
                                                QCoreApplication::exit(12);
                                                return;
                                            }

                                            qmlShellCtrl->setInspectorOpen(false);
                                            QTimer::singleShot(
                                                320, smokeWin,
                                                [smokeWin, qmlShellCtrl, gallery, inspectorPanel,
                                                 hudW0, hudW1, toolsX0, toolsX1, galW0, galW1,
                                                 defaultOpenShown, defaultShrank, defaultNoOverlap,
                                                 isInspectorShown, isInspectorHidden,
                                                 hasNoGalleryOverlap, runPrefsStage]() {
                                                    const bool closedHidden =
                                                        isInspectorHidden(inspectorPanel);
                                                    const bool closedRestored =
                                                        qAbs(gallery->width() - galW0) < 1.0;
                                                    if (!closedHidden || !closedRestored) {
                                                        qWarning().noquote()
                                                            << QStringLiteral(
                                                                   "[Smoke Inspector] close failed "
                                                                   "hidden=%1 restored=%2 vis=%3 "
                                                                   "op=%4 galW=%5/%6")
                                                                   .arg(closedHidden ? 1 : 0)
                                                                   .arg(closedRestored ? 1 : 0)
                                                                   .arg(inspectorPanel->isVisible()
                                                                            ? 1
                                                                            : 0)
                                                                   .arg(inspectorPanel->opacity(),
                                                                        0, 'f', 2)
                                                                   .arg(gallery->width(), 0, 'f', 1)
                                                                   .arg(galW0, 0, 'f', 1);
                                                        QCoreApplication::exit(12);
                                                        return;
                                                    }

                                                    qmlShellCtrl->setInspectorOpen(true);
                                                    QTimer::singleShot(
                                                        320, smokeWin,
                                                        [smokeWin, qmlShellCtrl, gallery,
                                                         inspectorPanel, hudW0, hudW1, toolsX0,
                                                         toolsX1, galW0, galW1, defaultOpenShown,
                                                         defaultShrank, defaultNoOverlap,
                                                         closedHidden, closedRestored,
                                                         isInspectorShown, isInspectorHidden,
                                                         hasNoGalleryOverlap, runPrefsStage]() {
                                                            const bool reopenShown =
                                                                isInspectorShown(inspectorPanel);
                                                            const bool reopenShrank =
                                                                (galW0 - gallery->width()) > 250.0;
                                                            const bool reopenNoOverlap =
                                                                hasNoGalleryOverlap(inspectorPanel);
                                                            qmlShellCtrl->setInspectorPinned(true);
                                                            QCoreApplication::processEvents();
                                                            const bool pinSwitchStayedShown =
                                                                isInspectorShown(inspectorPanel);
                                                            const bool pinSwitchStayedShrank =
                                                                (galW0 - gallery->width()) > 250.0;
                                                            const bool pinSwitchNoOverlap =
                                                                hasNoGalleryOverlap(inspectorPanel);
                                                            if (!reopenShown || !reopenShrank ||
                                                                !reopenNoOverlap ||
                                                                !pinSwitchStayedShown ||
                                                                !pinSwitchStayedShrank ||
                                                                !pinSwitchNoOverlap) {
                                                                qWarning().noquote()
                                                                    << QStringLiteral(
                                                                           "[Smoke Inspector] "
                                                                           "reopen/pinSwitch "
                                                                           "failed reopen=%1/%2/%3 "
                                                                           "pinStay=%4/%5/%6")
                                                                           .arg(reopenShown ? 1 : 0)
                                                                           .arg(reopenShrank ? 1
                                                                                             : 0)
                                                                           .arg(reopenNoOverlap ? 1
                                                                                                : 0)
                                                                           .arg(pinSwitchStayedShown
                                                                                    ? 1
                                                                                    : 0)
                                                                           .arg(
                                                                               pinSwitchStayedShrank
                                                                                   ? 1
                                                                                   : 0)
                                                                           .arg(pinSwitchNoOverlap
                                                                                    ? 1
                                                                                    : 0);
                                                                QCoreApplication::exit(12);
                                                                return;
                                                            }

                                                            qmlShellCtrl->setInspectorOpen(false);
                                                            QTimer::singleShot(
                                                                320, smokeWin,
                                                                [smokeWin, qmlShellCtrl, gallery,
                                                                 inspectorPanel, hudW0, hudW1,
                                                                 toolsX0, toolsX1, galW0, galW1,
                                                                 defaultOpenShown, defaultShrank,
                                                                 defaultNoOverlap, closedHidden,
                                                                 closedRestored, reopenShown,
                                                                 reopenShrank, reopenNoOverlap,
                                                                 pinSwitchStayedShown,
                                                                 pinSwitchStayedShrank,
                                                                 pinSwitchNoOverlap,
                                                                 isInspectorShown,
                                                                 isInspectorHidden,
                                                                 hasNoGalleryOverlap,
                                                                 runPrefsStage]() {
                                                                    const bool pinnedClosed =
                                                                        isInspectorHidden(
                                                                            inspectorPanel);
                                                                    const bool pinnedRestored =
                                                                        qAbs(gallery->width() -
                                                                             galW0) < 1.0;
                                                                    if (!pinnedClosed ||
                                                                        !pinnedRestored) {
                                                                        qWarning().noquote()
                                                                            << QStringLiteral(
                                                                                   "[Smoke "
                                                                                   "Inspector] "
                                                                                   "pinnedClose "
                                                                                   "failed "
                                                                                   "closed=%1 "
                                                                                   "restored=%2")
                                                                                   .arg(pinnedClosed
                                                                                            ? 1
                                                                                            : 0)
                                                                                   .arg(
                                                                                       pinnedRestored
                                                                                           ? 1
                                                                                           : 0);
                                                                        QCoreApplication::exit(12);
                                                                        return;
                                                                    }

                                                                    qmlShellCtrl->setInspectorOpen(
                                                                        true);
                                                                    QTimer::singleShot(
                                                                        320, smokeWin,
                                                                        [gallery, inspectorPanel,
                                                                         hudW0, hudW1, toolsX0,
                                                                         toolsX1, galW0, galW1,
                                                                         defaultOpenShown,
                                                                         defaultShrank,
                                                                         defaultNoOverlap,
                                                                         closedHidden,
                                                                         closedRestored,
                                                                         reopenShown, reopenShrank,
                                                                         reopenNoOverlap,
                                                                         pinSwitchStayedShown,
                                                                         pinSwitchStayedShrank,
                                                                         pinSwitchNoOverlap,
                                                                         pinnedClosed,
                                                                         pinnedRestored,
                                                                         isInspectorShown,
                                                                         hasNoGalleryOverlap,
                                                                         runPrefsStage]() {
                                                                            const bool
                                                                                pinnedReopenShown =
                                                                                    isInspectorShown(
                                                                                        inspectorPanel);
                                                                            const bool
                                                                                pinnedReopenShrank =
                                                                                    (galW0 -
                                                                                     gallery
                                                                                         ->width()) >
                                                                                    250.0;
                                                                            const bool
                                                                                pinnedReopenNoOverlap =
                                                                                    hasNoGalleryOverlap(
                                                                                        inspectorPanel);
                                                                            qInfo().noquote()
                                                                                << QStringLiteral(
                                                                                       "[Smoke Inspector] "
                                                                                       "hudW=%1->%2 toolsX=%3->%4 "
                                                                                       "galW=%5->%6 "
                                                                                       "default=%7/%8/%9 "
                                                                                       "close=%10/%11 "
                                                                                       "reopen=%12/%13/%14 "
                                                                                       "pinStay=%15/%16/%17 "
                                                                                       "pinnedClose=%18/%19 "
                                                                                       "pinnedReopen=%20/%21/%22")
                                                                                       .arg(hudW0, 0, 'f', 1)
                                                                                       .arg(hudW1, 0, 'f', 1)
                                                                                       .arg(toolsX0, 0, 'f', 1)
                                                                                       .arg(toolsX1, 0, 'f', 1)
                                                                                       .arg(galW0, 0, 'f', 1)
                                                                                       .arg(galW1, 0, 'f', 1)
                                                                                       .arg(defaultOpenShown ? 1 : 0)
                                                                                       .arg(defaultShrank ? 1 : 0)
                                                                                       .arg(defaultNoOverlap ? 1 : 0)
                                                                                       .arg(closedHidden ? 1 : 0)
                                                                                       .arg(closedRestored ? 1 : 0)
                                                                                       .arg(reopenShown ? 1 : 0)
                                                                                       .arg(reopenShrank ? 1 : 0)
                                                                                       .arg(reopenNoOverlap ? 1 : 0)
                                                                                       .arg(pinSwitchStayedShown ? 1 : 0)
                                                                                       .arg(pinSwitchStayedShrank ? 1 : 0)
                                                                                       .arg(pinSwitchNoOverlap ? 1 : 0)
                                                                                       .arg(pinnedClosed ? 1 : 0)
                                                                                       .arg(pinnedRestored ? 1 : 0)
                                                                                       .arg(pinnedReopenShown ? 1 : 0)
                                                                                       .arg(pinnedReopenShrank ? 1 : 0)
                                                                                       .arg(pinnedReopenNoOverlap ? 1 : 0);
                                                                            if (!pinnedReopenShown ||
                                                                                !pinnedReopenShrank ||
                                                                                !pinnedReopenNoOverlap) {
                                                                                QCoreApplication::exit(
                                                                                    12);
                                                                                return;
                                                                            }
                                                                            runPrefsStage();
                                                                        });
                                                                });
                                                        });
                                                });
                                        });
                                });
                        });
                });
        });

    QObject::connect(qmlEngineCtrl, &miaopic::EngineController::pingFailed, &app,
                     []() { QCoreApplication::exit(3); });
    QTimer::singleShot(18000, &app, []() { QCoreApplication::exit(4); });
    QTimer::singleShot(0, qmlEngineCtrl, [qmlEngineCtrl]() {
        qmlEngineCtrl->ping(QStringLiteral("smoke-test"), 50);
    });

    return app.exec();
}
