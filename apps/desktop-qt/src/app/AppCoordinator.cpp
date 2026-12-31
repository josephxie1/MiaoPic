#include "app/AppCoordinator.h"

#include "providers/ColorLutImageProvider.h"

#include <QCoreApplication>
#include <QDebug>
#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QPointer>
#include <QQmlApplicationEngine>
#include <QQuickWindow>
#include <QScreen>
#ifndef QT_NO_SESSIONMANAGER
#include <QSessionManager>
#endif
#include <QThreadPool>

#include <algorithm>

namespace miaopic {

AppCoordinator::AppCoordinator(QObject* parent)
    : QObject(parent),
      m_appShellController(nullptr),
      m_hdrDisplayMonitor(nullptr),
      m_colorController(nullptr),
      m_engineController(nullptr),
      m_mediaLabController(nullptr),
      m_libraryController(nullptr),
      m_importController(nullptr),
      m_organizeController(nullptr),
      m_searchController(nullptr),
      m_transferController(nullptr),
      m_boardController(nullptr),
      m_pluginController(nullptr),
      m_aiMcpController(nullptr),
      m_syncController(nullptr),
      m_assetContextController(nullptr),
      m_studioController(nullptr),
      m_updateController(nullptr),
      m_bgStartupDeferTimer(this),
      m_idleTrimTimer(this) {
    // 首屏打开素材库后延后 1.2s 再启动后台全量预生成与 NAS 预热，
    // 避免与首屏可见卡片争抢 SSD I/O、SQLite 与 2 并发重型解码闸门
    m_bgStartupDeferTimer.setSingleShot(true);
    m_bgStartupDeferTimer.setInterval(1200);

    // 窗口失焦 / 最小化 75 秒后异步软收缩 Rust 缩略图内存 LRU 与 QML 堆（B#12）：
    // 避开高频 Alt-Tab 看参考图时 15s 即主线程同步清空预览导致的回前台卡顿重载
    m_idleTrimTimer.setSingleShot(true);
    m_idleTrimTimer.setInterval(75'000);
}

AppCoordinator::~AppCoordinator() {
    teardown();
    if (m_singletonsRegistered) {
        bindSingletons(false);
        m_singletonsRegistered = false;
    }
}

QIcon AppCoordinator::loadAppIcon() {
    QIcon appIcon;
    for (const int sz : {16, 24, 32, 48, 64, 128, 256}) {
        appIcon.addFile(QStringLiteral(":/qt/qml/MiaoPic/icons/app-icon-%1.png").arg(sz),
                        QSize(sz, sz));
    }
    return appIcon;
}

void AppCoordinator::bindSingletons(bool active) {
    auto set = [active](auto& ctrl) {
        std::remove_reference_t<decltype(ctrl)>::setSingletonInstance(active ? &ctrl : nullptr);
    };
    set(m_appShellController);
    set(m_hdrDisplayMonitor);
    set(m_colorController);
    set(m_engineController);
    set(m_mediaLabController);
    set(m_libraryController);
    set(m_importController);
    set(m_organizeController);
    set(m_searchController);
    set(m_transferController);
    set(m_boardController);
    set(m_pluginController);
    set(m_aiMcpController);
    set(m_syncController);
    set(m_assetContextController);
    set(m_studioController);
    set(m_updateController);
    m_singletonsRegistered = active;
}

void AppCoordinator::initialize(QGuiApplication& app, const FontLoadSummary& fonts,
                                const Options& opts) {
    m_disableBackgroundPregen = opts.disableBackgroundPregen;

    m_appShellController.setFontFamilies(fonts.uiFamily, fonts.monoFamily,
                                         fonts.usingBundledPrimary, fonts.bundledFileName);
    m_appShellController.setSystemTrayDisabled(opts.disableSystemTray);
    m_appShellController.initialize(opts.customConfigDir);
    // 界面语言要在其余控制器初始化之前生效：它们在初始化时就会生成面向用户的文案。
    m_uiLanguageOverride = opts.uiLanguageOverride;
    applyUiLanguage();
    connect(&m_appShellController, &AppShellController::uiLanguageChanged, this,
            &AppCoordinator::applyUiLanguage);
    m_appShellController.refreshTextEngineSummary();

    m_engineController.initialize();
    m_mediaLabController.initialize();
    m_libraryController.initialize(&m_engineController, m_mediaLabController.registry(),
                                   &m_appShellController, opts.customConfigDir);
    m_importController.initialize(&m_engineController, &m_libraryController, &m_appShellController);
    m_organizeController.initialize(&m_engineController, &m_libraryController,
                                    &m_appShellController);
    m_searchController.initialize(&m_engineController, &m_libraryController, &m_appShellController);
    m_transferController.initialize(&m_libraryController, m_mediaLabController.registry(),
                                    m_mediaLabController.decodePool(), &m_appShellController,
                                    &m_organizeController);
    m_boardController.initialize(&m_engineController, &m_libraryController,
                                 m_mediaLabController.registry(), &m_appShellController);
    m_pluginController.initialize(&m_engineController, &m_libraryController, &m_organizeController,
                                  &m_appShellController, opts.customConfigDir);
    m_aiMcpController.initialize(&m_engineController, &m_libraryController, &m_organizeController,
                                 &m_boardController, &m_appShellController, opts.customConfigDir);
    m_syncController.initialize(&m_engineController, &m_libraryController, &m_boardController,
                                m_mediaLabController.registry(), &m_appShellController,
                                opts.customConfigDir);
    m_assetContextController.initialize(&m_engineController, &m_libraryController,
                                        &m_organizeController, &m_boardController,
                                        m_mediaLabController.registry(),
                                        m_mediaLabController.decodePool(), &m_appShellController);
    m_studioController.initialize(&m_engineController, &m_libraryController,
                                  m_mediaLabController.registry(), &m_appShellController);
    m_colorController.initialize(&m_hdrDisplayMonitor, &m_mediaLabController, &m_libraryController,
                                 &m_appShellController, opts.customConfigDir);
    m_updateController.initialize(&m_engineController, &m_appShellController, opts.customConfigDir);

    bindSingletons(true);
    if (!opts.disableAutoUpdateCheck) {
        m_updateController.scheduleStartupCheck();
    }

    connect(&m_bgStartupDeferTimer, &QTimer::timeout, this, [this]() {
        m_startupBgSettled = true;
        syncThumbConfig();
    });

    syncThumbConfig();

    // `refreshDisplayProfile()` 同时发 `displayProfileChanged` 与 `thumbConfigChanged`，仅连后者防双重配置
    connect(&m_appShellController, &AppShellController::thumbConfigChanged, this,
            &AppCoordinator::syncThumbConfig);
    connect(&m_appShellController, &AppShellController::galleryFastScrollingChanged, this,
            [this]() {
                m_mediaLabController.setFastScrolling(m_appShellController.galleryFastScrolling());
            });
    connect(&m_appShellController, &AppShellController::hiddenInTrayChanged, this, [this]() {
        if (m_appShellController.hiddenInTray()) {
            m_boardController.flushDirtyPatchSync();
        }
    });
    connect(&m_pluginController, &PluginController::openLibraryRequested, this,
            [this](const QString& dbPath) {
                if (!dbPath.trimmed().isEmpty()) {
                    m_syncController.switchLibrary(dbPath);
                }
            });
    connect(&m_libraryController, &LibraryController::libraryStateChanged, this,
            &AppCoordinator::syncThumbConfig);
    connect(&m_libraryController, &LibraryController::filterChanged, this, [this]() {
        if (m_tornDown || !m_libraryController.libraryOpen()) return;
        const QString folderId = (m_libraryController.activeSection() == QStringLiteral("folder"))
                                     ? m_libraryController.activeFolderId()
                                     : QString();
        m_mediaLabController.setThumbLibraryContext(m_libraryController.currentDbPath(), folderId);
    });
    connect(&m_libraryController, &LibraryController::rootRelocated, this,
            [this](const QString&, const QString&, bool) {
                m_syncController.refreshSyncStatus();
                syncThumbConfig();
            });
    connect(&m_syncController, &SyncController::syncStateChanged, this,
            &AppCoordinator::syncThumbConfig);
    connect(&m_syncController, &SyncController::indexedRootInitialized, this,
            [this](const QString&) { m_importController.rescanIndexedLibrary(false); });
    connect(&m_mediaLabController, &MediaLabController::thumbCacheCleared, &m_libraryController,
            &LibraryController::reloadAllThumbnails);

    // 跨窗口素材拖放 → 侧栏白板项（去重追加）/ 外部文件拖入白板画布（直接携带完整元信息落地）
    connect(&m_organizeController, &OrganizeController::boardSidebarDropRequested, this,
            [this](const QString& boardId, const QStringList& assetIds) {
                m_assetContextController.sendAssetsToBoard(boardId, assetIds);
            });
    connect(&m_organizeController, &OrganizeController::assetsPermanentlyRemoved,
            &m_boardController, &BoardController::onAssetsPermanentlyRemoved);
    connect(&m_organizeController, &OrganizeController::mutationCompleted, this,
            [this](const QString& action, int affected) {
                if (action == QStringLiteral("deleteFolderWithAssets") && affected > 1 &&
                    m_boardController.boardOpen()) {
                    m_boardController.flushDirtyPatchSync();
                    m_boardController.openBoard(m_boardController.boardId());
                }
            });
    connect(&m_importController, &ImportController::boardImportDropReady, this,
            [this](const QString& boardId, double worldX, double worldY,
                   const QVariantList& resolvedAssets) {
                m_boardController.dropImportedAssetsAtWorld(boardId, worldX, worldY,
                                                            resolvedAssets);
            });
    // 切换素材库时先排空缩略图富化回写线程并自动关闭独立白板窗口（防止旧库句柄释放后仍被触碰）
    connect(&m_libraryController, &LibraryController::libraryAboutToSwitch, this, [this]() {
        m_mediaLabController.setThumbLibraryContext(QString(), QString());
        if (m_appShellController.boardDetached()) m_appShellController.setBoardDetached(false);
    });
    connect(&m_boardController, &BoardController::boardStateChanged, this, [this]() {
        if (m_appShellController.boardDetached() && !m_boardController.boardOpen()) {
            m_appShellController.setBoardDetached(false);
        }
    });

    // 导入进行中先暂避后台预生成避免抢占磁盘 I/O；导入完成 / 外部目录监听新增素材后静默补齐
    connect(&m_importController, &ImportController::progressChanged, this, [this]() {
        if (m_importController.importing() && m_mediaLabController.thumbPregenActive()) {
            m_pausedPregenForImport = true;
            m_mediaLabController.cancelBackgroundThumbPregen();
        }
    });
    auto resumePregen = [this](bool force) {
        if (force) m_mediaLabController.refreshThumbUnenrichedHints();
        if (std::exchange(m_pausedPregenForImport, false) || force) triggerBgPregenIfEnabled();
    };
    connect(&m_importController, &ImportController::importCompleted, this,
            [resumePregen](bool, int created, int, int) { resumePregen(created > 0); });
    connect(&m_importController, &ImportController::importFailed, this,
            [resumePregen](const QString&, const QString&) { resumePregen(false); });
    connect(&m_libraryController, &LibraryController::watchBatchReceived, this,
            [this](const QString&, int created, int restored, int) {
                if (created > 0 || restored > 0) {
                    m_mediaLabController.refreshThumbUnenrichedHints();
                    triggerBgPregenIfEnabled();
                }
            });
    connect(&m_syncController, &SyncController::syncCompleted, this,
            [this](bool ok, const QString&) {
                if (!ok || !m_libraryController.libraryOpen()) return;
                m_mediaLabController.refreshThumbUnenrichedHints();
                if (m_syncController.isNasShared() && !m_syncController.nasRootPath().isEmpty()) {
                    m_mediaLabController.startNasThumbPrewarm(
                        m_libraryController.currentDbPath(),
                        QDir(m_syncController.nasRootPath()).filePath(QStringLiteral(".miaopic-sync")));
                } else {
                    triggerBgPregenIfEnabled();
                }
            });

#ifndef QT_NO_SESSIONMANAGER
    connect(&app, &QGuiApplication::commitDataRequest, this,
            [this](QSessionManager&) { m_appShellController.prepareForSystemShutdown(); },
            Qt::DirectConnection);
#endif
    connect(&app, &QCoreApplication::aboutToQuit, this, &AppCoordinator::teardown);

    // 控制器是本类的成员，构造早于翻译器安装：它们在构造函数和成员初值里生成的文案是源语言的。
    // 以非源语言启动时，在全部初始化完成后按当前语言补刷一遍。
    if (m_uiLanguage.current() != QLatin1String(UiLanguage::kSource)) retranslateControllers();
}

void AppCoordinator::applyUiLanguage() {
    const QString language = m_uiLanguageOverride.isEmpty()
                                 ? m_appShellController.effectiveUiLanguage()
                                 : m_uiLanguageOverride;
    if (language == m_uiLanguage.current()) return;
    m_uiLanguage.apply(language);
    // QML 引擎还没挂上说明仍在启动阶段，控制器尚未初始化完，由 initialize() 末尾统一刷新。
    if (m_qmlEngine.isNull()) return;
    retranslateControllers();
    // 让所有用到 qsTr() 的 QML 绑定按新语言重新求值，切换语言不需要重启。
    m_qmlEngine->retranslate();
}

void AppCoordinator::retranslateControllers() {
    // retranslate() 只会重算用到 qsTr() 的 QML 绑定。由 C++ 生成、长期挂在界面上的文案要么缓存在成员里，
    // 要么在读取时现算但只在状态变化时通知，这里按当前语言重新生成，或补发一次通知让 QML 重新读取。
    // 一次性的提示（Toast、上一次操作的结果摘要）不在此列，它们会在下一次事件时自然更新。
    m_appShellController.refreshDisplayProfile();
    m_appShellController.refreshTextEngineSummary();
    m_appShellController.retranslateTray();
    m_mediaLabController.refreshThumbCacheStats();
    emit m_colorController.displayColorChanged();
    emit m_updateController.stateChanged();
}

QQuickWindow* AppCoordinator::attachQmlEngine(QQmlApplicationEngine& engine, QGuiApplication& app,
                                              const QIcon& appIcon) {
    QPointer<QQmlEngine> enginePtr(&engine);
    connect(&m_idleTrimTimer, &QTimer::timeout, this, [this, enginePtr]() {
        if (m_tornDown) return;
        // 失焦 15s 后异步将 Rust LRU 收缩到 24MB 并压缩私有堆与 SQLite 页缓存（保留首屏暖缓存与 L1B WebP 池）
        m_mediaLabController.trimMemory(24);
        if (enginePtr) enginePtr->collectGarbage();
    });
    connect(&app, &QGuiApplication::applicationStateChanged, this,
            [this](Qt::ApplicationState state) {
                if (m_tornDown) return;
                if (state == Qt::ApplicationActive) {
                    m_idleTrimTimer.stop();
                } else {
                    m_idleTrimTimer.start();
                }
            });

    engine.addImageProvider(QStringLiteral("miaopic-thumb"),
                            m_mediaLabController.createThumbProvider());
    engine.addImageProvider(QStringLiteral("miaopic-preview"),
                            m_mediaLabController.createPreviewProvider());
    engine.addImageProvider(
        QStringLiteral("miaopic-lut"),
        new ColorLutImageProvider([this]() { return m_colorController.activeLutIccPath(); }));
    connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app,
            []() { QCoreApplication::exit(-1); }, Qt::QueuedConnection);
    m_qmlEngine = &engine;
    engine.loadFromModule("MiaoPic", "Main");
    if (engine.rootObjects().isEmpty()) return nullptr;

    auto* mainWindow = qobject_cast<QQuickWindow*>(engine.rootObjects().first());
    if (mainWindow != nullptr) {
        if (!appIcon.isNull()) mainWindow->setIcon(appIcon);
        if (const QScreen* scr = mainWindow->screen() ? mainWindow->screen()
                                                      : QGuiApplication::primaryScreen()) {
            const QRect avail = scr->availableGeometry();
            mainWindow->setPosition(avail.x() + std::max(0, (avail.width() - mainWindow->width()) / 2),
                                    avail.y() + std::max(0, (avail.height() - mainWindow->height()) / 2));
        }
        m_appShellController.attachWindow(mainWindow);
        m_hdrDisplayMonitor.attachWindow(mainWindow);
        mainWindow->show();
    }
    return mainWindow;
}

void AppCoordinator::syncThumbConfig() {
    if (m_tornDown) return;
    const bool libOpen = m_libraryController.libraryOpen();
    const QString dbPath = libOpen ? m_libraryController.currentDbPath() : QString();
    const bool nasShared =
        m_syncController.isNasShared() && !m_syncController.nasRootPath().isEmpty();

    QString syncDir;
    if (nasShared) {
        syncDir = QDir(m_syncController.nasRootPath()).filePath(QStringLiteral(".miaopic-sync"));
    } else if (m_appShellController.syncThumbsToLibrary() && libOpen) {
        if (const QString remote = m_syncController.remotePath().trimmed(); !remote.isEmpty()) {
            syncDir = remote;
        } else if (!dbPath.isEmpty()) {
            // 使用隐藏 `.miaopic-sync` 避免在用户原图目录直接生成可见 `thumbs/` 文件夹
            syncDir = QDir(QFileInfo(dbPath).absolutePath()).filePath(QStringLiteral(".miaopic-sync"));
        }
    }

    const int recBucket = m_appShellController.recommendedThumbBucket();
    const QString thumbCfgKey = QStringLiteral("%1|%2|%3|%4|%5")
                                    .arg(m_appShellController.thumbMode())
                                    .arg(m_appShellController.displayTierCode())
                                    .arg(recBucket)
                                    .arg(m_appShellController.thumbDiskQuotaMb())
                                    .arg(syncDir);
    if (thumbCfgKey != m_lastThumbCfgKey) {
        m_lastThumbCfgKey = thumbCfgKey;
        m_mediaLabController.syncThumbEngineConfig(
            m_appShellController.thumbMode(), m_appShellController.displayTierCode(), recBucket,
            m_appShellController.thumbDiskQuotaMb(), syncDir);
    }
    m_mediaLabController.setBackgroundPregenTarget(dbPath, recBucket);
    const QString priorityFolderId =
        (libOpen && m_libraryController.activeSection() == QStringLiteral("folder"))
            ? m_libraryController.activeFolderId()
            : QString();
    m_mediaLabController.setThumbLibraryContext(dbPath, priorityFolderId);

    if (libOpen && !m_startupBgSettled) {
        if (!m_bgStartupDeferTimer.isActive()) m_bgStartupDeferTimer.start();
        return;
    }

    if (nasShared && libOpen) {
        if (const QString nextKey = dbPath + QLatin1Char('|') + syncDir;
            !dbPath.isEmpty() && nextKey != m_lastPrewarmKey) {
            m_lastPrewarmKey = nextKey;
            m_mediaLabController.startNasThumbPrewarm(dbPath, syncDir);
        }
    } else if (!m_lastPrewarmKey.isEmpty()) {
        m_lastPrewarmKey.clear();
        m_mediaLabController.cancelNasThumbPrewarm();
    }

    const bool isBgMode = (m_appShellController.thumbGenMode() == QStringLiteral("background"));
    // NAS 共享模式默认仅执行 L2.5 共享缩略图水化 + 浏览按需生成，避免全员自动拉原图占满 SMB 带宽；
    // 主力机可在「多设备同步」弹窗手动触发「为团队预生成共享缩略图」。
    const bool allowAutoBgPregen = !m_disableBackgroundPregen && libOpen && isBgMode && !nasShared;
    if (allowAutoBgPregen) {
        const QString nextBgKey = QStringLiteral("%1|%2|%3|%4")
                                      .arg(dbPath, m_appShellController.thumbMode())
                                      .arg(recBucket)
                                      .arg(m_appShellController.thumbDiskQuotaMb());
        if (!dbPath.isEmpty() && nextBgKey != m_lastBgPregenKey) {
            m_lastBgPregenKey = nextBgKey;
            m_mediaLabController.startBackgroundThumbPregen(dbPath, recBucket);
        }
    } else if (!m_lastBgPregenKey.isEmpty() || !isBgMode || nasShared) {
        const bool hadAutoBg = !m_lastBgPregenKey.isEmpty();
        m_lastBgPregenKey.clear();
        if (hadAutoBg || !isBgMode) m_mediaLabController.cancelBackgroundThumbPregen();
    }
}

void AppCoordinator::triggerBgPregenIfEnabled() {
    if (m_tornDown || m_disableBackgroundPregen || !m_libraryController.libraryOpen() ||
        m_syncController.isNasShared() ||
        m_appShellController.thumbGenMode() != QStringLiteral("background")) {
        return;
    }
    if (const QString dbPath = m_libraryController.currentDbPath(); !dbPath.isEmpty()) {
        m_mediaLabController.startBackgroundThumbPregen(
            dbPath, m_appShellController.recommendedThumbBucket());
    }
}

void AppCoordinator::teardown() {
    if (m_tornDown) return;
    m_tornDown = true;

    // 1. 立即停全部周期定时器，阻止退出期间再触发新任务
    m_bgStartupDeferTimer.stop();
    m_idleTrimTimer.stop();
    m_syncController.stopTimers();

    // 2. 在引擎与素材库仍打开时先强制失焦提交原位文字与备注，再同步刷盘白板脏补丁与壳层配置
    m_appShellController.blurActiveTextInput();
    m_organizeController.flushNoteSync();
    m_boardController.flushDirtyPatchSync();
    m_appShellController.saveState();

    // 3. 静默解绑窗口与托盘图标（HdrDisplayMonitor 解绑时不再触发同步 DXGI 探测）
    m_appShellController.prepareForSystemShutdown();
    m_hdrDisplayMonitor.attachWindow(nullptr);
    m_appShellController.attachBoardWindow(nullptr);
    m_appShellController.attachWindow(nullptr);

    // 4. 主动取消全部在途生产者（导入、插件 Sidecar、预览解码/预热、目录监听、缩略图预热/预生成）
    m_importController.cancelImport();
    m_pluginController.cancelRunningAction();
    m_aiMcpController.shutdown();
    m_updateController.shutdown();
    m_transferController.cancelPendingPreloads();
    if (auto* reg = m_mediaLabController.registry()) reg->cancelAllPreviews();
    m_libraryController.stopAllWatchers();
    m_mediaLabController.cancelNasThumbPrewarm();
    m_mediaLabController.cancelBackgroundThumbPregen();

    // 5. 先关闭媒体注册表与缩略图工作池，并在销毁 Rust 引擎前排空全局线程池
    //    （startIndexedWatchers 已迁移至引擎自有 Tokio 异步任务；此处排空剩余非引擎全局池任务并告警超时）
    m_mediaLabController.shutdown();
    if (!QThreadPool::globalInstance()->waitForDone(2000)) {
        qWarning() << "[AppCoordinator] Global QThreadPool did not drain within 2000ms during teardown";
    }

    // 6. 排空 Rust Tokio 运行时与全部目录监听（确保零后台写线程再触碰 library.db）
    m_engineController.shutdown();

    // 7. 最后静默执行 WAL checkpoint(TRUNCATE) 并释放 .miaopic-lock（不向 UI 发重载信号）
    m_libraryController.shutdown(true);
}

}  // namespace miaopic
