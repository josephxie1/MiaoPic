#include "controllers/AiMcpController.h"

#include <QClipboard>
#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QUuid>

#include "controllers/AppShellController.h"
#include "controllers/BoardController.h"
#include "controllers/EngineController.h"
#include "controllers/LibraryController.h"
#include "controllers/OrganizeController.h"
#include "miaopic_ffi.h"

namespace miaopic {

AiMcpController::AiMcpController(QObject* parent) : QObject(parent) {
    m_uiContextSyncTimer.setSingleShot(true);
    m_uiContextSyncTimer.setInterval(80);
    connect(&m_uiContextSyncTimer, &QTimer::timeout, this, [this]() { pushUiContextToRust(false); });

    m_lazyLibraryRefreshTimer.setSingleShot(true);
    m_lazyLibraryRefreshTimer.setInterval(240);
    connect(&m_lazyLibraryRefreshTimer, &QTimer::timeout, this, [this]() {
        if (!m_library || !m_library->libraryOpen()) return;
        // 仅拉取主界面/检索依赖的轻量本地 AI 状态；对话历史、Comfy 模板、参考包、监控规则与审计批次按需于面板打开时加载
        refreshLocalAiStatus();
        if (m_chatSidebarOpen) {
            refreshChatSessions();
            refreshSemanticStats();
        }
    });
}

AiMcpController::~AiMcpController() {
    shutdown();
}

void AiMcpController::initialize(EngineController* engineCtrl, LibraryController* libraryCtrl,
                                 OrganizeController* organizeCtrl, BoardController* boardCtrl,
                                 AppShellController* shellCtrl, const QString& customConfigDir) {
    m_engine = engineCtrl;
    m_library = libraryCtrl;
    m_organize = organizeCtrl;
    m_board = boardCtrl;
    m_shell = shellCtrl;

    const QString cfgFile = AppPaths::resolveConfigFile(
        customConfigDir, QStringLiteral("ai-providers.json"), QStringLiteral("ai-providers.json"));
    m_configDir = QFileInfo(cfgFile).absolutePath();
    QDir().mkpath(m_configDir);

#ifdef Q_OS_WIN
    m_mcpBridgePath = QDir(QCoreApplication::applicationDirPath())
                          .filePath(QStringLiteral("miaopic-mcp.exe"));
#else
    m_mcpBridgePath = QDir(QCoreApplication::applicationDirPath())
                          .filePath(QStringLiteral("miaopic-mcp"));
#endif

    if (m_library) {
        connect(m_library, &LibraryController::libraryStateChanged, this, [this]() {
            scheduleUiContextSync(true);
            const uint64_t epoch = m_library->libraryEpoch();
            const QString dbPath = m_library->libraryOpen() ? m_library->currentDbPath() : QString();
            if (epoch == m_lastRefreshedLibEpoch && dbPath == m_lastRefreshedDbPath) {
                return;
            }
            m_lastRefreshedLibEpoch = epoch;
            m_lastRefreshedDbPath = dbPath;
            resetLibraryScopedState();
            if (!m_library->libraryOpen()) {
                m_lazyLibraryRefreshTimer.stop();
                refreshBatches();
                refreshProposals();
                return;
            }
            // 开库时仅立即拉取高优先角标与监听激活，其余次级面板延后 240ms 错峰加载，避免开库 22-FFI 风暴阻塞首屏
            refreshProposals();
            reloadWatchInboxes();
            m_lazyLibraryRefreshTimer.start();
        });
        connect(m_library, &LibraryController::filterChanged, this,
                [this]() { scheduleUiContextSync(false); });
    }
    if (m_board) {
        connect(m_board, &BoardController::boardStateChanged, this,
                [this]() { scheduleUiContextSync(false); });
        connect(m_board, &BoardController::selectionChanged, this,
                [this]() { scheduleUiContextSync(false); });
    }
    if (m_shell) {
        connect(m_shell, &AppShellController::themeChanged, this,
                [this]() { scheduleUiContextSync(true); });
        connect(m_shell, &AppShellController::accentPresetChanged, this,
                [this]() { scheduleUiContextSync(true); });
        connect(m_shell, &AppShellController::iconStyleChanged, this,
                [this]() { scheduleUiContextSync(true); });
    }

    m_rustEventHandle.bind(this);
    miaopic_ai_register_event_listener(&AiMcpController::onRustEvent,
                                       m_rustEventHandle.asUserData());
    loadConfig();
    pushUiContextToRust(true);
}

void AiMcpController::shutdown() {
    m_uiContextSyncTimer.stop();
    m_lazyLibraryRefreshTimer.stop();
    if (m_uiContextSeq) m_uiContextSeq->fetch_add(1, std::memory_order_acq_rel);
    m_rustEventHandle.invalidate();
    miaopic_ai_register_event_listener(nullptr, nullptr);
    if (m_confirmOpen) {
        const QString reqId = m_pendingConfirm.value(QStringLiteral("requestId")).toString();
        if (!reqId.isEmpty()) {
            const QByteArray utf8 = reqId.toUtf8();
            miaopic_agent_resolve_confirm(utf8.constData(), false);
        }
        m_confirmOpen = false;
        m_pendingConfirm.clear();
    }
    for (const QVariant& item : std::as_const(m_confirmQueue)) {
        const QString qid = item.toMap().value(QStringLiteral("requestId")).toString();
        if (!qid.isEmpty()) {
            const QByteArray utf8 = qid.toUtf8();
            miaopic_agent_resolve_confirm(utf8.constData(), false);
        }
    }
    m_confirmQueue.clear();
    m_mcpRunning = false;
}

void AiMcpController::loadConfig() {
    if (!m_engine || !m_engine->engineHandle().isValid()) return;
    const uint64_t seq = ++m_configSeq;
    const QByteArray dirUtf8 = m_configDir.toUtf8();
    FfiAsync::dispatch(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_ai_load_config_async,
        [this, seq](const FfiCallResult& res) {
            if (seq != m_configSeq) return;
            if (!res.isOk()) {
                showToast(tr("加载 AI/MCP 配置失败：%1").arg(res.message),
                          QStringLiteral("error"));
                return;
            }
            applyLoadedPayload(JsonUtil::parseObject(res.payloadJsonUtf8));
            if (m_mcpAutoStart && !m_mcpRunning && !m_autoStartApplied) {
                m_autoStartApplied = true;
                startMcpServer();
            }
        },
        dirUtf8.constData());
}

void AiMcpController::applyLoadedPayload(const QJsonObject& obj) {
    const QJsonObject cfg = obj.value(QStringLiteral("config")).toObject();
    if (!cfg.isEmpty()) {
        m_rawConfig = cfg;
        m_providers = JsonUtil::toVariantMapList(cfg.value(QStringLiteral("providers")).toArray());
        m_slotsConfig = cfg.value(QStringLiteral("slots")).toObject().toVariantMap();
        m_limitsConfig = cfg.value(QStringLiteral("limits")).toObject().toVariantMap();

        const QJsonObject mcpObj = cfg.value(QStringLiteral("mcp")).toObject();
        m_mcpAutoStart = mcpObj.value(QStringLiteral("autoStart")).toBool(true);
        const int cfgPort = mcpObj.value(QStringLiteral("port")).toInt(47821);
        if (!obj.value(QStringLiteral("mcpRunning")).toBool(false)) {
            m_mcpPort = cfgPort;
        }
        m_mcpPermissions = mcpObj.value(QStringLiteral("permissions")).toObject().toVariantMap();
        m_externalMcpServers =
            JsonUtil::toVariantMapList(cfg.value(QStringLiteral("externalMcpServers")).toArray());
        if (cfg.contains(QStringLiteral("localAi"))) {
            m_localAiConfig = cfg.value(QStringLiteral("localAi")).toObject().toVariantMap();
        }
    }

    if (obj.contains(QStringLiteral("mcpToken"))) {
        m_mcpToken = obj.value(QStringLiteral("mcpToken")).toString();
    }
    if (obj.contains(QStringLiteral("ingestToken"))) {
        m_ingestToken = obj.value(QStringLiteral("ingestToken")).toString();
    }
    if (obj.contains(QStringLiteral("ingestEndpointBase"))) {
        m_ingestEndpointBase = obj.value(QStringLiteral("ingestEndpointBase")).toString();
    }
    if (obj.contains(QStringLiteral("mcpRunning"))) {
        m_mcpRunning = obj.value(QStringLiteral("mcpRunning")).toBool(false);
    }
    const int livePort = obj.value(QStringLiteral("mcpPort")).toInt(0);
    if (livePort > 0) {
        m_mcpPort = livePort;
    }
    const QString liveEndpoint = obj.value(QStringLiteral("mcpEndpoint")).toString();
    if (!liveEndpoint.isEmpty()) {
        m_mcpEndpoint = liveEndpoint;
    } else {
        m_mcpEndpoint = QStringLiteral("http://127.0.0.1:%1/mcp").arg(m_mcpPort);
    }
    if (m_ingestEndpointBase.isEmpty()) {
        m_ingestEndpointBase = QStringLiteral("http://127.0.0.1:%1").arg(m_mcpPort);
    }

    emit configChanged();
    emit mcpStateChanged();
}

void AiMcpController::persistCurrentConfig() {
    if (!m_engine || !m_engine->engineHandle().isValid()) return;
    const uint64_t seq = ++m_configSeq;
    const QByteArray dirUtf8 = m_configDir.toUtf8();
    const QByteArray cfgUtf8 = JsonUtil::toCompact(m_rawConfig);
    FfiAsync::dispatch(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_ai_save_config_async,
        [this, seq](const FfiCallResult& res) {
            if (seq != m_configSeq) return;
            if (!res.isOk()) {
                showToast(tr("保存 AI/MCP 配置失败：%1").arg(res.message),
                          QStringLiteral("error"));
                return;
            }
            applyLoadedPayload(JsonUtil::parseObject(res.payloadJsonUtf8));
        },
        dirUtf8.constData(), cfgUtf8.constData());
}

void AiMcpController::saveProvider(const QString& providerId, const QString& name,
                                   const QString& protocol, const QString& baseUrl,
                                   const QString& defaultModel, bool enabled,
                                   const QString& newApiKey) {
    QJsonArray arr = m_rawConfig.value(QStringLiteral("providers")).toArray();
    bool updated = false;
    for (int i = 0; i < arr.size(); ++i) {
        QJsonObject item = arr[i].toObject();
        if (item.value(QStringLiteral("id")).toString() == providerId) {
            item.insert(QStringLiteral("name"), name.trimmed());
            item.insert(QStringLiteral("protocol"), protocol.trimmed());
            item.insert(QStringLiteral("baseUrl"), baseUrl.trimmed());
            item.insert(QStringLiteral("defaultModel"), defaultModel.trimmed());
            item.insert(QStringLiteral("enabled"), enabled);
            arr[i] = item;
            updated = true;
            break;
        }
    }
    if (!updated) return;
    m_rawConfig.insert(QStringLiteral("providers"), arr);

    if (!newApiKey.trimmed().isEmpty() && m_engine && m_engine->engineHandle().isValid()) {
        const QByteArray dirUtf8 = m_configDir.toUtf8();
        const QByteArray pidUtf8 = providerId.toUtf8();
        const QByteArray keyUtf8 = newApiKey.trimmed().toUtf8();
        FfiAsync::dispatch(
            m_engine->engineHandle(), m_engine->dispatcher(), this,
            miaopic_ai_set_provider_key_async,
            [this](const FfiCallResult& res) {
                if (!res.isOk()) {
                    showToast(tr("保存 API Key 失败：%1").arg(res.message),
                              QStringLiteral("error"));
                } else {
                    showToast(tr("已加密保存 API Key"),
                              QStringLiteral("ok"));
                }
                persistCurrentConfig();
            },
            dirUtf8.constData(), pidUtf8.constData(), keyUtf8.constData());
    } else {
        persistCurrentConfig();
        showToast(tr("已保存模型配置"), QStringLiteral("ok"));
    }
}

void AiMcpController::addProvider(const QString& name, const QString& protocol,
                                  const QString& baseUrl, const QString& defaultModel) {
    QJsonArray arr = m_rawConfig.value(QStringLiteral("providers")).toArray();
    const QString id = QStringLiteral("custom-%1")
                           .arg(QUuid::createUuid().toString(QUuid::Id128).left(8));
    QJsonObject item;
    item.insert(QStringLiteral("id"), id);
    //: 新增 AI 模型服务商时，用户没填名称就用这个默认名
    item.insert(QStringLiteral("name"),
                name.trimmed().isEmpty() ? tr("自定义接口") : name.trimmed());
    item.insert(QStringLiteral("protocol"),
                protocol.trimmed().isEmpty() ? QStringLiteral("openai-compatible")
                                             : protocol.trimmed());
    item.insert(QStringLiteral("baseUrl"), baseUrl.trimmed());
    item.insert(QStringLiteral("defaultModel"), defaultModel.trimmed());
    item.insert(QStringLiteral("models"), QJsonArray{});
    item.insert(QStringLiteral("enabled"), true);
    arr.append(item);
    m_rawConfig.insert(QStringLiteral("providers"), arr);
    persistCurrentConfig();
    showToast(tr("已新增模型服务商"), QStringLiteral("ok"));
}

void AiMcpController::removeProvider(const QString& providerId) {
    QJsonArray arr = m_rawConfig.value(QStringLiteral("providers")).toArray();
    QJsonArray next;
    for (const QJsonValue& v : arr) {
        if (v.toObject().value(QStringLiteral("id")).toString() != providerId) {
            next.append(v);
        }
    }
    m_rawConfig.insert(QStringLiteral("providers"), next);
    if (m_engine && m_engine->engineHandle().isValid()) {
        // 先串行清除密钥，再在回调中持久化配置，避免 clearProviderApiKey -> loadConfig 与 persistCurrentConfig 竞态回滚
        const uint64_t seq = ++m_configSeq;
        const QByteArray dirUtf8 = m_configDir.toUtf8();
        const QByteArray pidUtf8 = providerId.toUtf8();
        FfiAsync::dispatch(
            m_engine->engineHandle(), m_engine->dispatcher(), this,
            miaopic_ai_set_provider_key_async,
            [this, seq](const FfiCallResult&) {
                if (seq != m_configSeq) return;
                persistCurrentConfig();
            },
            dirUtf8.constData(), pidUtf8.constData(), "");
    } else {
        persistCurrentConfig();
    }
}

void AiMcpController::clearProviderApiKey(const QString& providerId) {
    if (!m_engine || !m_engine->engineHandle().isValid()) return;
    const QByteArray dirUtf8 = m_configDir.toUtf8();
    const QByteArray pidUtf8 = providerId.toUtf8();
    FfiAsync::dispatch(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_ai_set_provider_key_async,
        [this](const FfiCallResult&) { loadConfig(); }, dirUtf8.constData(), pidUtf8.constData(),
        "");
}

void AiMcpController::setSlotBinding(const QString& slotKey, const QString& providerId,
                                     const QString& model, int maxImageEdge) {
    QJsonObject slotsObj = m_rawConfig.value(QStringLiteral("slots")).toObject();
    if (providerId.trimmed().isEmpty()) {
        slotsObj.insert(slotKey, QJsonValue::Null);
    } else {
        QJsonObject binding;
        binding.insert(QStringLiteral("providerId"), providerId.trimmed());
        binding.insert(QStringLiteral("model"), model.trimmed());
        binding.insert(QStringLiteral("maxImageEdge"), std::clamp(maxImageEdge, 256, 2048));
        slotsObj.insert(slotKey, binding);
    }
    m_rawConfig.insert(QStringLiteral("slots"), slotsObj);
    persistCurrentConfig();
}

void AiMcpController::setBatchConfirmThreshold(int threshold) {
    QJsonObject limits = m_rawConfig.value(QStringLiteral("limits")).toObject();
    limits.insert(QStringLiteral("maxBatchItemsWithoutConfirm"), std::clamp(threshold, 1, 500));
    m_rawConfig.insert(QStringLiteral("limits"), limits);
    persistCurrentConfig();
}

void AiMcpController::testProvider(const QString& providerId) {
    if (!m_engine || !m_engine->engineHandle().isValid() || m_testingProvider) return;
    m_testingProvider = true;
    m_lastTestSummary = tr("正在测试连接...");
    emit testStateChanged();

    const QByteArray dirUtf8 = m_configDir.toUtf8();
    const QByteArray pidUtf8 = providerId.toUtf8();
    FfiAsync::dispatch(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_ai_test_provider_async,
        [this](const FfiCallResult& res) {
            m_testingProvider = false;
            if (!res.isOk()) {
                m_lastTestOk = false;
                m_lastTestSummary = res.message;
                showToast(tr("连通性测试失败：%1").arg(res.message),
                          QStringLiteral("error"));
            } else {
                const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
                m_lastTestOk = obj.value(QStringLiteral("ok")).toBool(false);
                m_lastTestSummary = obj.value(QStringLiteral("message")).toString();
                showToast(m_lastTestSummary,
                          m_lastTestOk ? QStringLiteral("ok") : QStringLiteral("warn"));
            }
            emit testStateChanged();
        },
        dirUtf8.constData(), pidUtf8.constData());
}

void AiMcpController::startMcpServer() {
    if (!m_engine || !m_engine->engineHandle().isValid()) return;
    const QByteArray dirUtf8 = m_configDir.toUtf8();
    const QString dbPathStr =
        (m_library && m_library->libraryOpen()) ? m_library->currentDbPath() : QString();
    const QByteArray dbUtf8 = dbPathStr.toUtf8();
    const bool ro = m_library && m_library->readOnly();

    FfiAsync::dispatch(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_mcp_start_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("启动 MCP 服务失败：%1").arg(res.message),
                          QStringLiteral("error"));
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            m_mcpRunning = obj.value(QStringLiteral("running")).toBool(false);
            m_mcpPort = obj.value(QStringLiteral("port")).toInt(m_mcpPort);
            m_mcpEndpoint = obj.value(QStringLiteral("endpoint")).toString();
            const QString tok = obj.value(QStringLiteral("token")).toString();
            if (!tok.isEmpty()) m_mcpToken = tok;
            m_ingestEndpointBase = QStringLiteral("http://127.0.0.1:%1").arg(m_mcpPort);
            emit mcpStateChanged();
            scheduleUiContextSync(true);
            showToast(tr("MCP 服务已启动：%1").arg(m_mcpEndpoint),
                      QStringLiteral("ok"));
        },
        dirUtf8.constData(), FfiAsync::cStrOrNull(dbUtf8), ro, &AiMcpController::onRustEvent,
        m_rustEventHandle.asUserData());
}

void AiMcpController::stopMcpServer() {
    if (!m_engine || !m_engine->engineHandle().isValid()) return;
    FfiAsync::dispatch(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_mcp_stop_async,
        [this](const FfiCallResult& res) {
            if (res.isOk()) {
                m_mcpRunning = false;
                emit mcpStateChanged();
                showToast(tr("MCP 本地服务已停止"), QStringLiteral("info"));
            }
        });
}

void AiMcpController::rotateMcpToken() {
    if (!m_engine || !m_engine->engineHandle().isValid()) return;
    const QByteArray dirUtf8 = m_configDir.toUtf8();
    FfiAsync::dispatch(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_mcp_rotate_token_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("轮换 MCP 令牌失败：%1").arg(res.message),
                          QStringLiteral("error"));
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            m_mcpToken = obj.value(QStringLiteral("token")).toString();
            m_mcpRunning = obj.value(QStringLiteral("running")).toBool(m_mcpRunning);
            if (obj.value(QStringLiteral("port")).toInt(0) > 0) {
                m_mcpPort = obj.value(QStringLiteral("port")).toInt();
                m_mcpEndpoint = obj.value(QStringLiteral("endpoint")).toString();
            }
            emit mcpStateChanged();
            showToast(tr("已重置访问令牌，请更新外部工具配置"),
                      QStringLiteral("ok"));
        },
        dirUtf8.constData());
}

void AiMcpController::updateMcpSettings(int port, bool autoStart, const QVariantMap& permissions) {
    QJsonObject mcpObj = m_rawConfig.value(QStringLiteral("mcp")).toObject();
    mcpObj.insert(QStringLiteral("port"), std::clamp(port, 1024, 65535));
    mcpObj.insert(QStringLiteral("autoStart"), autoStart);
    mcpObj.insert(QStringLiteral("permissions"), QJsonObject::fromVariantMap(permissions));
    m_rawConfig.insert(QStringLiteral("mcp"), mcpObj);
    persistCurrentConfig();
}

QString AiMcpController::buildHttpMcpSnippet() const {
    QJsonObject headers;
    headers.insert(QStringLiteral("Authorization"), QStringLiteral("Bearer %1").arg(m_mcpToken));
    QJsonObject srv;
    srv.insert(QStringLiteral("url"),
               m_mcpEndpoint.isEmpty()
                   ? QStringLiteral("http://127.0.0.1:%1/mcp").arg(m_mcpPort)
                   : m_mcpEndpoint);
    srv.insert(QStringLiteral("headers"), headers);
    QJsonObject servers;
    servers.insert(QStringLiteral("miaopic"), srv);
    QJsonObject root;
    root.insert(QStringLiteral("mcpServers"), servers);
    return QString::fromUtf8(QJsonDocument(root).toJson(QJsonDocument::Indented));
}

QString AiMcpController::buildStdioMcpSnippet() const {
    QJsonArray args;
    if (m_library && m_library->libraryOpen() && !m_library->currentDbPath().isEmpty()) {
        args.append(QStringLiteral("--library"));
        args.append(QFileInfo(m_library->currentDbPath()).absolutePath());
    }
    QJsonObject srv;
    srv.insert(QStringLiteral("command"), QDir::toNativeSeparators(m_mcpBridgePath));
    srv.insert(QStringLiteral("args"), args);
    QJsonObject servers;
    servers.insert(QStringLiteral("miaopic"), srv);
    QJsonObject root;
    root.insert(QStringLiteral("mcpServers"), servers);
    return QString::fromUtf8(QJsonDocument(root).toJson(QJsonDocument::Indented));
}

void AiMcpController::copyHttpMcpConfig() {
    if (QClipboard* cb = QGuiApplication::clipboard()) {
        cb->setText(buildHttpMcpSnippet());
        showToast(tr("已复制 HTTP MCP 配置"),
                  QStringLiteral("ok"));
    }
}

void AiMcpController::copyStdioMcpConfig() {
    if (QClipboard* cb = QGuiApplication::clipboard()) {
        cb->setText(buildStdioMcpSnippet());
        showToast(tr("已复制 Stdio MCP 配置"),
                  QStringLiteral("ok"));
    }
}

void AiMcpController::syncUiSelection(const QString& activeView,
                                      const QStringList& selectedAssetIds) {
    if (m_activeView == activeView && m_selectedAssetIds == selectedAssetIds) return;
    m_activeView = activeView;
    m_selectedAssetIds = selectedAssetIds;
    scheduleUiContextSync(false);
}

void AiMcpController::scheduleUiContextSync(bool forceImmediate) {
    const QString libKey = (m_library && m_library->libraryOpen())
                               ? (m_library->currentDbPath() + QLatin1Char('|') +
                                  (m_library->readOnly() ? QLatin1Char('1') : QLatin1Char('0')))
                               : QString();
    const bool libChanged = (libKey != m_lastSyncedLibKey);
    // MCP 未运行时跳过纯选区/视图同步（零 FFI、零 JSON 序列化），仅在库切换或显式强刷时同步
    if (!forceImmediate && !libChanged && !m_mcpRunning) {
        return;
    }
    if (forceImmediate || libChanged) {
        m_uiContextSyncTimer.stop();
        pushUiContextToRust(false);
    } else {
        m_uiContextSyncTimer.start();
    }
}

void AiMcpController::pushUiContextToRust(bool synchronous) {
    QJsonObject payload;
    QString libKey;
    if (m_library && m_library->libraryOpen()) {
        libKey = m_library->currentDbPath() + QLatin1Char('|') +
                 (m_library->readOnly() ? QLatin1Char('1') : QLatin1Char('0'));
        payload.insert(QStringLiteral("dbPath"), m_library->currentDbPath());
        payload.insert(QStringLiteral("libraryName"), m_library->libraryName());
        payload.insert(QStringLiteral("readOnly"), m_library->readOnly());
        payload.insert(QStringLiteral("activeFolderId"),
                       JsonUtil::nullableString(m_library->activeFolderId()));
    } else {
        payload.insert(QStringLiteral("dbPath"), QJsonValue::Null);
        payload.insert(QStringLiteral("readOnly"), false);
    }
    m_lastSyncedLibKey = libKey;

    QString view = m_activeView;
    if (m_board && m_board->boardOpen()) {
        view = QStringLiteral("board");
        payload.insert(QStringLiteral("activeBoardId"), m_board->boardId());
        payload.insert(QStringLiteral("selectedBoardNodeIds"),
                       QJsonArray::fromStringList(m_board->selectedNodeIds()));
    } else {
        payload.insert(QStringLiteral("activeBoardId"), QJsonValue::Null);
        payload.insert(QStringLiteral("selectedBoardNodeIds"), QJsonArray{});
    }
    payload.insert(QStringLiteral("activeView"), view);
    payload.insert(QStringLiteral("selectedAssetIds"),
                   QJsonArray::fromStringList(m_selectedAssetIds));
    if (m_shell) {
        payload.insert(QStringLiteral("themeMode"), m_shell->themeMode());
        payload.insert(QStringLiteral("isDarkTheme"), m_shell->isDarkTheme());
        payload.insert(QStringLiteral("accentPreset"), m_shell->accentPreset());
        payload.insert(QStringLiteral("iconStyle"), m_shell->iconStyle());
    }

    const QByteArray utf8 = JsonUtil::toCompact(payload);
    const auto seqPtr = m_uiContextSeq;
    const uint64_t seq = seqPtr ? (seqPtr->fetch_add(1, std::memory_order_acq_rel) + 1) : 1;
    if (synchronous) {
        const FfiCallResult res = FfiCallResult::takeRaw(miaopic_mcp_sync_ui_context(utf8.constData()));
        Q_UNUSED(res);
        return;
    }
    // 移出 GUI 主线程异步提交，通过 shared_ptr<atomic> 丢弃陈旧快照且避免裸 this 悬垂（B#9）
    UiAsync::runOnPool(
        nullptr, this,
        [seqPtr, utf8, seq]() -> bool {
            if (seqPtr && seqPtr->load(std::memory_order_acquire) != seq) return false;
            const FfiCallResult res =
                FfiCallResult::takeRaw(miaopic_mcp_sync_ui_context(utf8.constData()));
            Q_UNUSED(res);
            return true;
        },
        [](bool) {});
}

uint64_t AiMcpController::currentLibraryEpoch() const noexcept {
    return m_library ? m_library->libraryEpoch() : 0;
}

void AiMcpController::resetLibraryScopedState() {
    ++m_stackDrawerSeq;
    ++m_nlSearchSeq;
    ++m_cropSearchSeq;
    ++m_imageSearchSeq;
    ++m_suggestedTagsSeq;
    ++m_cullingScanSeq;
    ++m_localAiStatusSeq;

    auto isGlobalConfirmItem = [](const QVariantMap& item) {
        return item.value(QStringLiteral("kind")).toString() == QStringLiteral("browser_pairing");
    };
    auto rejectConfirmRequest = [](const QVariantMap& item) {
        const QString reqId = item.value(QStringLiteral("requestId")).toString();
        if (!reqId.isEmpty()) {
            const QByteArray utf8 = reqId.toUtf8();
            miaopic_agent_resolve_confirm(utf8.constData(), false);
        }
    };

    bool confirmMutated = false;
    if (!m_confirmQueue.isEmpty()) {
        QVariantList keptGlobalQueue;
        for (const QVariant& v : std::as_const(m_confirmQueue)) {
            const QVariantMap item = v.toMap();
            if (isGlobalConfirmItem(item)) {
                keptGlobalQueue.append(item);
            } else {
                rejectConfirmRequest(item);
                confirmMutated = true;
            }
        }
        m_confirmQueue = std::move(keptGlobalQueue);
    }
    if (m_confirmOpen && !isGlobalConfirmItem(m_pendingConfirm)) {
        rejectConfirmRequest(m_pendingConfirm);
        if (!m_confirmQueue.isEmpty()) {
            m_pendingConfirm = m_confirmQueue.takeFirst().toMap();
            m_confirmOpen = true;
            if (isGlobalConfirmItem(m_pendingConfirm) && m_shell) {
                m_shell->raiseMainWindow();
            }
        } else {
            m_confirmOpen = false;
            m_pendingConfirm.clear();
        }
        confirmMutated = true;
    }
    if (confirmMutated) {
        emit confirmChanged();
    }
    if (!m_actionBatches.isEmpty()) {
        m_actionBatches.clear();
        emit batchesChanged();
    }

    bool aiTaskCleared = false;
    if (m_aiTaskRunning && !m_aiTaskIsGlobal) {
        miaopic_ai_cancel_bg_task();
        m_aiTaskRunning = false;
        m_aiTaskLabel.clear();
        m_aiTaskDone = 0;
        m_aiTaskTotal = 0;
        m_aiTaskCurrentItem.clear();
        aiTaskCleared = true;
    }

    m_chatBusy = false;
    m_chatStatusText.clear();
    m_chatSessions.clear();
    m_activeSessionId.clear();
    m_chatMessages.clear();
    m_nlSearching = false;
    m_semanticStats.clear();
    m_generatingImage = false;
    m_stackDrawerOpen = false;
    m_activeStackDetail.clear();
    m_aiMetaRescanning = false;
    m_cropSearching = false;
    m_cropSearchHits.clear();
    m_cropSearchTotalIndexed = 0;
    m_imageSearching = false;
    m_vectorStats.clear();
    m_pendingProposals.clear();
    m_pendingProposalCount = 0;
    m_diffPreviewOpen = false;
    m_activeProposal.clear();
    m_suggestedTags.clear();
    m_suggestedTagCount = 0;
    m_cullingScanning = false;
    m_cullingClusters.clear();
    m_cullingReport.clear();
    m_referencePacks.clear();
    m_activeReferencePack.clear();
    m_comfyTemplates.clear();
    m_watchInboxes.clear();
    m_watchInboxStatuses.clear();
    if (aiTaskCleared) emit aiTaskChanged();
    emit chatStateChanged();
    emit chatBusyChanged();
    emit semanticStatsChanged();
    emit nlSearchChanged();
    emit comfyChanged();
    emit genStateChanged();
    emit stackDrawerChanged();
    emit aiMetaRescanChanged();
    emit localAiStateChanged();
    emit cropSearchChanged();
    emit imageSearchChanged();
    emit proposalsChanged();
    emit suggestedTagsChanged();
    emit cullingChanged();
    emit referencePacksChanged();
    emit watchInboxesChanged();
}

void AiMcpController::refreshBatches() {
    if (!m_engine || !m_engine->engineHandle().isValid()) return;
    if (!m_library || !m_library->libraryOpen() || m_library->currentDbPath().isEmpty()) {
        m_actionBatches.clear();
        emit batchesChanged();
        return;
    }
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_ai_list_batches_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) return;
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            m_actionBatches =
                JsonUtil::toVariantMapList(obj.value(QStringLiteral("batches")).toArray());
            emit batchesChanged();
        },
        dbUtf8.constData(), static_cast<uint32_t>(30));
}

void AiMcpController::undoBatch(const QString& batchId) {
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        return;
    }
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray bidUtf8 = batchId.toUtf8();
    const bool ro = m_library->readOnly();
    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_ai_undo_batch_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("撤销失败：%1").arg(res.message),
                          QStringLiteral("error"));
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            showToast(
                obj.value(QStringLiteral("summary")).toString(tr("已撤销批次")),
                QStringLiteral("ok"));
            refreshBatches();
        },
        dbUtf8.constData(), ro, bidUtf8.constData());
}

void AiMcpController::resolveConfirm(bool approved) {
    const QString reqId = m_pendingConfirm.value(QStringLiteral("requestId")).toString();
    const bool isBrowserPairing =
        m_pendingConfirm.value(QStringLiteral("kind")).toString() == QStringLiteral("browser_pairing");
    bool resolved = false;
    if (!reqId.isEmpty()) {
        const QByteArray utf8 = reqId.toUtf8();
        resolved = miaopic_agent_resolve_confirm(utf8.constData(), approved);
    }
    if (isBrowserPairing && resolved) {
        if (approved) {
            showToast(tr("已授权浏览器扩展自动连接 MiaoPic"), QStringLiteral("ok"));
        } else {
            showToast(tr("已拒绝浏览器扩展的连接请求"), QStringLiteral("info"));
        }
    }
    if (!m_confirmQueue.isEmpty()) {
        m_pendingConfirm = m_confirmQueue.takeFirst().toMap();
        m_confirmOpen = true;
        if (m_pendingConfirm.value(QStringLiteral("kind")).toString() ==
                QStringLiteral("browser_pairing") &&
            m_shell) {
            m_shell->raiseMainWindow();
        }
    } else {
        m_confirmOpen = false;
        m_pendingConfirm.clear();
    }
    emit confirmChanged();
}

void AiMcpController::onRustEvent(const char* eventType, const char* payloadJson,
                                  void* userData) noexcept {
    try {
        if (!userData || !eventType || !payloadJson) return;
        const QString ev = QString::fromUtf8(eventType);
        const QByteArray payload(payloadJson);
        SafeEventHandle::postToGui<AiMcpController>(
            userData,
            [ev, payload](AiMcpController* self) { self->handleRustEventOnGuiThread(ev, payload); });
    } catch (...) {
        // 严禁 C++ 异常跨越 extern "C" 回调边界传播至 Rust 线程
    }
}

void AiMcpController::handleRustEventOnGuiThread(const QString& eventType,
                                                 const QByteArray& payloadUtf8) {
    const QJsonObject obj = JsonUtil::parseObject(payloadUtf8);
    if (eventType == QStringLiteral("mcp.library_mutated")) {
        if (m_library && m_library->libraryOpen()) {
            m_library->refreshSnapshot();
        }
        const QString boardId = obj.value(QStringLiteral("boardId")).toString();
        if (m_board && m_board->boardOpen() && !boardId.isEmpty() && m_board->boardId() == boardId) {
            m_board->reloadBoardFromExternalMutation(boardId);
        }
        if (m_organize && !m_organize->activeDetailAssetId().isEmpty()) {
            const QJsonArray assets = obj.value(QStringLiteral("assetIds")).toArray();
            for (const QJsonValue& v : assets) {
                if (v.toString() == m_organize->activeDetailAssetId()) {
                    m_organize->loadAssetDetail(m_organize->activeDetailAssetId());
                    break;
                }
            }
        }
        refreshBatches();
        const QJsonArray scopes = obj.value(QStringLiteral("scopes")).toArray();
        for (const QJsonValue& sc : scopes) {
            const QString s = sc.toString();
            if (s == QStringLiteral("web_capture")) {
                showToast(tr("已通过浏览器扩展捕获新素材并自动入库"), QStringLiteral("ok"));
            } else if (s == QStringLiteral("watch_inbox")) {
                const QString rname = obj.value(QStringLiteral("ruleName")).toString(QStringLiteral("Watch Inbox"));
                const int cnt = static_cast<int>(obj.value(QStringLiteral("assetIds")).toArray().size());
                //: %1 是 Watch Inbox（文件夹监听）规则的名称
                showToast(tr("%1 自动入库 %n 张新素材", nullptr, cnt).arg(rname), QStringLiteral("ok"));
            } else if (s == QStringLiteral("reference_packs")) {
                refreshReferencePacks();
            }
        }
        return;
    }

    if (eventType == QStringLiteral("agent.confirm_required")) {
        const QVariantMap item = obj.toVariantMap();
        const QString reqId = item.value(QStringLiteral("requestId")).toString();
        const bool isBrowserPairing =
            item.value(QStringLiteral("kind")).toString() == QStringLiteral("browser_pairing");
        if (m_confirmOpen) {
            if (!reqId.isEmpty() &&
                m_pendingConfirm.value(QStringLiteral("requestId")).toString() == reqId) {
                return;
            }
            for (const QVariant& queued : std::as_const(m_confirmQueue)) {
                if (!reqId.isEmpty() &&
                    queued.toMap().value(QStringLiteral("requestId")).toString() == reqId) {
                    return;
                }
            }
            m_confirmQueue.append(item);
            return;
        }
        m_pendingConfirm = item;
        m_confirmOpen = true;
        emit confirmChanged();
        if (isBrowserPairing && m_shell) {
            m_shell->raiseMainWindow();
        }
        return;
    }

    if (eventType == QStringLiteral("agent.confirm_cancelled")) {
        const QString reqId = obj.value(QStringLiteral("requestId")).toString();
        if (reqId.isEmpty()) return;
        if (m_confirmOpen &&
            m_pendingConfirm.value(QStringLiteral("requestId")).toString() == reqId) {
            if (!m_confirmQueue.isEmpty()) {
                m_pendingConfirm = m_confirmQueue.takeFirst().toMap();
                m_confirmOpen = true;
                if (m_pendingConfirm.value(QStringLiteral("kind")).toString() ==
                        QStringLiteral("browser_pairing") &&
                    m_shell) {
                    m_shell->raiseMainWindow();
                }
            } else {
                m_confirmOpen = false;
                m_pendingConfirm.clear();
            }
            emit confirmChanged();
            return;
        }
        for (int i = m_confirmQueue.size() - 1; i >= 0; --i) {
            if (m_confirmQueue.at(i).toMap().value(QStringLiteral("requestId")).toString() ==
                reqId) {
                m_confirmQueue.removeAt(i);
            }
        }
        return;
    }

    if (eventType == QStringLiteral("agent.proposal_created")) {
        const QString pid = obj.value(QStringLiteral("proposalId")).toString();
        const QString title = obj.value(QStringLiteral("title")).toString(tr("AI 批量整理提案"));
        showToast(tr("收到待审提案：%1").arg(title), QStringLiteral("info"));
        openDiffPreview(pid);
        return;
    }

    if (eventType == QStringLiteral("ai.chat_status")) {
        m_chatStatusText = obj.value(QStringLiteral("status")).toString();
        emit chatBusyChanged();
        return;
    }

    if (eventType == QStringLiteral("ai.task_progress")) {
        m_aiTaskLabel = obj.value(QStringLiteral("label")).toString();
        m_aiTaskDone = obj.value(QStringLiteral("done")).toInt(0);
        m_aiTaskTotal = obj.value(QStringLiteral("total")).toInt(0);
        m_aiTaskCurrentItem = obj.value(QStringLiteral("item")).toString();
        if (m_aiTaskCurrentItem.isEmpty()) {
            m_aiTaskCurrentItem = obj.value(QStringLiteral("currentItem")).toString();
        }
        emit aiTaskChanged();
    }
}

void AiMcpController::showToast(const QString& message, const QString& tone) {
    if (m_shell) m_shell->showToast(message, tone);
}

}  // namespace miaopic
