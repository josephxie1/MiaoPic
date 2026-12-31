#include "controllers/PluginController.h"

#include <QCoreApplication>
#include <QDesktopServices>
#include <QDir>
#include <QJsonObject>
#include <QMetaMethod>
#include <QStandardPaths>
#include <QUrl>

#include <algorithm>
#include <memory>
#include <utility>

#include "controllers/EngineController.h"
#include "controllers/LibraryController.h"
#include "controllers/OrganizeController.h"
#include "miaopic_ffi.h"

namespace miaopic {

void PluginController::setPluginEnabled(const QString& pluginId, bool enabled) {
    if (pluginId.isEmpty()) return;
    if (enabled) {
        m_disabledIds.remove(pluginId);
    } else {
        m_disabledIds.insert(pluginId);
    }
    for (int i = 0; i < m_plugins.size(); ++i) {
        QVariantMap m = m_plugins[i].toMap();
        if (m.value(QStringLiteral("id")).toString() == pluginId) {
            m.insert(QStringLiteral("enabled"), enabled);
            m_plugins[i] = m;
        }
    }
    rebuildActionLists();
    saveDisabledIds();
    emit pluginsChanged();
    refreshPluginsInternal(false);
    showToast((enabled ? tr("已启用插件：%1") : tr("已停用插件：%1"))
                  .arg(pluginId),
              QStringLiteral("info"));
}

QVariantMap PluginController::findActionMeta(const QString& pluginId, const QString& actionId,
                                             QVariantMap* outSettings) const {
    for (const QVariant& pv : m_plugins) {
        const QVariantMap p = pv.toMap();
        if (p.value(QStringLiteral("id")).toString() != pluginId) continue;
        if (outSettings != nullptr) *outSettings = p.value(QStringLiteral("settingValues")).toMap();
        for (const QVariant& av : p.value(QStringLiteral("actions")).toList()) {
            const QVariantMap act = av.toMap();
            if (act.value(QStringLiteral("id")).toString() == actionId) {
                QVariantMap copy = act;
                copy.insert(QStringLiteral("pluginName"),
                            p.value(QStringLiteral("name")).toString());
                return copy;
            }
        }
    }
    return {};
}

void PluginController::removeRunningRequest(uint64_t reqId) {
    if (reqId == 0) return;
    m_runningRequests.removeIf([reqId](const QPair<uint64_t, QString>& p) { return p.first == reqId; });
    if (m_runningRequests.isEmpty()) {
        setRunning(false);
        resetProgress();
    } else {
        setRunning(true, m_runningRequests.last().second);
    }
}

void PluginController::resetProgress() {
    if (m_progressPercent < 0.0 && m_progressMessage.isEmpty()) return;
    m_progressPercent = -1.0;
    m_progressMessage.clear();
    emit progressChanged();
}

void PluginController::onProgressEventStatic(const char* eventType, const char* payloadJson,
                                             void* userData) noexcept {
    try {
        if (eventType == nullptr || payloadJson == nullptr || userData == nullptr) return;
        if (QString::fromUtf8(eventType) != QStringLiteral("plugin:progress")) return;
        const QByteArray payload(payloadJson);
        SafeEventHandle::postToGui<PluginController>(
            userData, [payload](PluginController* self) { self->handleProgressOnGui(payload); });
    } catch (...) {
        // 严禁 C++ 异常跨越 extern "C" 回调边界
    }
}

void PluginController::handleProgressOnGui(const QByteArray& payloadJsonUtf8) {
    if (!m_running) return;
    const QJsonObject obj = JsonUtil::parseObject(payloadJsonUtf8);
    const QJsonValue pctVal = obj.value(QStringLiteral("percent"));
    const double nextPct = pctVal.isDouble() ? std::clamp(pctVal.toDouble(), 0.0, 100.0) : -1.0;
    const QString nextMsg = obj.value(QStringLiteral("message")).toString();
    if (nextPct == m_progressPercent && nextMsg == m_progressMessage) return;
    m_progressPercent = nextPct;
    m_progressMessage = nextMsg;
    emit progressChanged();
}

bool PluginController::hasEnabledAction(const QString& pluginId, const QString& actionId) const {
    if (pluginId.isEmpty() || actionId.isEmpty() || m_disabledIds.contains(pluginId)) return false;
    for (const QVariant& pv : m_plugins) {
        const QVariantMap p = pv.toMap();
        if (p.value(QStringLiteral("id")).toString() != pluginId) continue;
        if (!p.value(QStringLiteral("enabled"), true).toBool() ||
            !p.value(QStringLiteral("entryResolved"), false).toBool()) {
            return false;
        }
        for (const QVariant& av : p.value(QStringLiteral("actions")).toList()) {
            if (av.toMap().value(QStringLiteral("id")).toString() == actionId) return true;
        }
    }
    return false;
}

void PluginController::cancelAllRunningActionsSilent() {
    if (m_runningRequests.isEmpty()) {
        setRunning(false);
        resetProgress();
        return;
    }
    const auto active = std::exchange(m_runningRequests, {});
    setRunning(false);
    resetProgress();
    for (const auto& [reqId, pid] : active) {
        Q_UNUSED(pid);
        if (reqId != 0) miaopic_plugin_cancel_action(reqId);
    }
}

void PluginController::runAction(const QString& pluginId, const QString& actionId,
                                 const QStringList& assetIds, const QVariantMap& options,
                                 const QString& placement) {
    if (m_engine == nullptr || !m_engine->ready() || pluginId.isEmpty() || actionId.isEmpty()) {
        return;
    }
    QVariantMap pluginSettings;
    const QVariantMap actMeta = findActionMeta(pluginId, actionId, &pluginSettings);
    const bool isStandaloneConverter = (pluginId == QStringLiteral("miaopic.library-converter") &&
                                        actionId == QStringLiteral("convert-library"));
    if (!isStandaloneConverter && m_library != nullptr && m_library->readOnly()) {
        const QString msg = tr("当前素材库处于只读模式，禁止执行插件动作");
        showToast(msg, QStringLiteral("error"));
        emit actionCompleted(pluginId, actionId, false, msg);
        return;
    }
    if (m_disabledIds.contains(pluginId)) {
        showToast(tr("插件已停用，请先在插件管理中启用"), QStringLiteral("warning"));
        return;
    }

    if (options.isEmpty() &&
        isSignalConnected(QMetaMethod::fromSignal(&PluginController::actionInputRequested))) {
        if (!actMeta.value(QStringLiteral("inputs")).toList().isEmpty()) {
            const QString sel = actMeta.value(QStringLiteral("selection")).toString().toLower();
            if (assetIds.isEmpty() && sel != QStringLiteral("none")) {
                showToast(tr("请先选择至少一张图片再执行「%1」")
                              .arg(actMeta.value(QStringLiteral("title")).toString()),
                          QStringLiteral("info"));
                return;
            }
            emit actionInputRequested(pluginId, actionId, actMeta, assetIds, placement,
                                      pluginSettings);
            return;
        }
    }

    QJsonObject req = baseRootsPayload();
    req.insert(QStringLiteral("pluginId"), pluginId);
    req.insert(QStringLiteral("actionId"), actionId);
    req.insert(QStringLiteral("assetIds"), JsonUtil::nonEmptyStringArray(assetIds));
    req.insert(QStringLiteral("options"), QJsonObject::fromVariantMap(options));
    if (!placement.isEmpty()) req.insert(QStringLiteral("placement"), placement);
    if (m_library != nullptr && !m_library->activeFolderId().isEmpty()) {
        req.insert(QStringLiteral("currentFolderId"), m_library->activeFolderId());
    }
    if (const QString dataDir = pluginDataDirFor(pluginId); !dataDir.isEmpty()) {
        req.insert(QStringLiteral("dataDir"), dataDir);
    }

    const uint64_t epoch = m_library != nullptr ? m_library->libraryEpoch() : 0;
    const QByteArray reqBytes = JsonUtil::toCompact(req);
    const QByteArray dbUtf8 = currentDbPath().toUtf8();
    auto reqIdHolder = std::make_shared<uint64_t>(0);
    const QString actTitle = actMeta.value(QStringLiteral("title")).toString();

    FfiAsync::submit(
        m_engine->dispatcher(), this,
        [&](uint64_t reqId, MiaoFfiAsyncCallback cb, void* tok) {
            *reqIdHolder = reqId;
            m_runningRequests.append({reqId, pluginId});
            setRunning(true, pluginId);
            m_progressPercent = -1.0;
            m_progressMessage = actTitle.isEmpty()
                                    ? tr("正在执行插件动作...")
                                    : tr("正在执行「%1」...").arg(actTitle);
            emit progressChanged();
            return miaopic_plugin_run_action_with_events_async(
                m_engine->engineHandle().raw(), reqId, FfiAsync::cStrOrNull(dbUtf8),
                reqBytes.constData(), &PluginController::onProgressEventStatic,
                m_progressEventHandle.asUserData(), cb, tok);
        },
        [this, reqIdHolder, epoch, pluginId, actionId, assetIds, isStandaloneConverter](
            const FfiCallResult& res) {
            removeRunningRequest(*reqIdHolder);
            const bool sameLibrary = (m_library == nullptr || m_library->libraryEpoch() == epoch);
            if (!sameLibrary && !isStandaloneConverter) return;
            if (!res.isOk()) {
                m_lastSummary = res.message;
                emit lastSummaryChanged();
                showToast(res.message, QStringLiteral("error"));
                emit actionCompleted(pluginId, actionId, false, res.message);
                return;
            }
            const QJsonObject root = JsonUtil::parseObject(res.payloadJsonUtf8);
            const QString summary = root.value(QStringLiteral("summary")).toString();
            const QString tone =
                root.value(QStringLiteral("toastTone")).toString(QStringLiteral("success"));
            m_lastSummary = summary;
            emit lastSummaryChanged();
            showToast(summary, tone.isEmpty() ? QStringLiteral("success") : tone);

            if (sameLibrary && root.value(QStringLiteral("refreshLibrary")).toBool() &&
                m_library != nullptr) {
                m_library->notifyDataMutated();
                if (m_organize != nullptr && !m_organize->activeDetailAssetId().isEmpty()) {
                    m_organize->loadAssetDetail(m_organize->activeDetailAssetId());
                }
            }
            if (sameLibrary && root.value(QStringLiteral("refreshInspector")).toBool()) {
                const QString targetId =
                    !m_metaAssetId.isEmpty()
                        ? m_metaAssetId
                        : (assetIds.isEmpty() ? QString() : assetIds.first());
                if (!targetId.isEmpty()) loadAssetMeta(targetId);
            }
            emit actionCompleted(pluginId, actionId, true, summary);

            const QString openDb = root.value(QStringLiteral("details"))
                                       .toObject()
                                       .value(QStringLiteral("openLibraryDbPath"))
                                       .toString()
                                       .trimmed();
            if (!openDb.isEmpty()) {
                emit openLibraryRequested(openDb);
            }
        },
        [this, reqIdHolder](const FfiCallResult& sub) {
            removeRunningRequest(*reqIdHolder);
            showToast(sub.message, QStringLiteral("error"));
        });
}

void PluginController::cancelRunningAction() {
    if (m_runningRequests.isEmpty()) return;
    bool anyCancelled = false;
    for (const auto& [reqId, pid] : m_runningRequests) {
        Q_UNUSED(pid);
        if (reqId != 0 && miaopic_plugin_cancel_action(reqId)) anyCancelled = true;
    }
    if (anyCancelled) {
        showToast(tr("正在中止插件动作..."), QStringLiteral("info"));
    }
}

void PluginController::cleanupPluginData(const QString& pluginId) {
    if (m_engine == nullptr || !m_engine->ready() || pluginId.isEmpty()) return;
    if (m_library != nullptr && m_library->readOnly()) {
        showToast(tr("当前素材库处于只读模式，禁止清理插件数据"),
                  QStringLiteral("error"));
        return;
    }
    const QString dbPath = currentDbPath();
    if (dbPath.isEmpty()) return;

    const uint64_t epoch = m_library != nullptr ? m_library->libraryEpoch() : 0;
    FfiAsync::dispatchJson(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_plugin_cleanup_data_async,
        [this, epoch]() { return m_library == nullptr || m_library->libraryEpoch() == epoch; },
        [this](const QJsonObject& root) {
            const int totalDeleted =
                root.value(QStringLiteral("kvDeleted")).toInt() +
                root.value(QStringLiteral("metaDeleted")).toInt();
            showToast(tr("已清理 %n 项插件数据", nullptr, totalDeleted),
                      QStringLiteral("success"));
            if (!m_metaAssetId.isEmpty()) loadAssetMeta(m_metaAssetId);
        },
        [this](const FfiCallResult& res) { showToast(res.message, QStringLiteral("error")); },
        dbPath.toUtf8().constData(), pluginId.toUtf8().constData());
}

void PluginController::refreshL3Codecs() {
    const uint64_t seq = ++m_l3Seq;
    const QString appL3 =
        QDir(QCoreApplication::applicationDirPath()).filePath(QStringLiteral("codecs-l3"));
    QString userL3;
    if (!QStandardPaths::isTestModeEnabled()) {
        if (const QString appData =
                QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation);
            !appData.isEmpty()) {
            userL3 = QDir(appData).filePath(QStringLiteral("codecs-l3"));
        }
    }

    UiAsync::runOnPool(
        nullptr, this,
        [appL3, userL3]() -> std::pair<bool, QVariantMap> {
            if (QDir(appL3).exists()) {
                const QByteArray utf8 = QDir::toNativeSeparators(appL3).toUtf8();
                miaopic_ffi_result_free(miaopic_media_register_l3_dir(utf8.constData()));
            }
            if (!userL3.isEmpty() && QDir(userL3).exists()) {
                const QByteArray utf8 = QDir::toNativeSeparators(userL3).toUtf8();
                miaopic_ffi_result_free(miaopic_media_register_l3_dir(utf8.constData()));
            }
            MiaoFfiResult raw = miaopic_media_list_l3_codecs();
            std::pair<bool, QVariantMap> out{false, {}};
            if (raw.code == MiaoFfiErrorCode_Ok && raw.payload_json != nullptr) {
                out.first = true;
                out.second = JsonUtil::parseObject(QByteArray(raw.payload_json)).toVariantMap();
            }
            miaopic_ffi_result_free(raw);
            return out;
        },
        [this, seq](std::pair<bool, QVariantMap> res) {
            if (seq != m_l3Seq || !res.first) return;
            if (m_l3CodecStatus != res.second) {
                m_l3CodecStatus = std::move(res.second);
                emit l3CodecStatusChanged();
            }
        });
}

void PluginController::openL3CodecsDir() {
    const QString appData = QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation);
    if (appData.isEmpty()) return;
    const QString userL3 = QDir(appData).filePath(QStringLiteral("codecs-l3"));
    QDir().mkpath(userL3);
    QDesktopServices::openUrl(QUrl::fromLocalFile(userL3));
}

}  // namespace miaopic
