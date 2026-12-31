#include "controllers/SyncController.h"

#include <QDateTime>
#include <QJsonObject>

#include "controllers/EngineController.h"
#include "controllers/LibraryController.h"
#include "miaopic_ffi.h"

namespace miaopic {

void SyncController::failSync(const FfiCallResult& res, bool toast) {
    m_lastError = res.message;
    emit syncStateChanged();
    if (toast) showToast(res.message, QStringLiteral("error"));
}

bool SyncController::rejectIfReadOnly(const QString& msg, bool silent) {
    if (m_library != nullptr && m_library->readOnly()) {
        m_lastError = msg;
        emit syncStateChanged();
        if (!silent) showToast(msg, QStringLiteral("error"));
        return true;
    }
    return false;
}

template <typename FfiFn, typename OkFn, typename ErrFn, typename... Args>
void SyncController::dispatchSyncJson(FfiFn ffiFn, OkFn&& onOk, ErrFn&& onErr, Args&&... args) {
    const QString dbPath =
        (m_engine != nullptr && m_engine->ready()) ? currentDbPath() : QString();
    if (dbPath.isEmpty()) return;
    const uint64_t expectedGen = m_libraryGen;
    const QString expectedDbKey = AppPaths::canonicalPathKey(dbPath);
    FfiAsync::dispatchJson(
        m_engine->engineHandle(), m_engine->dispatcher(), this, ffiFn,
        [this, expectedGen, expectedDbKey]() {
            return expectedGen == m_libraryGen &&
                   AppPaths::canonicalPathKey(currentDbPath()) == expectedDbKey;
        },
        std::forward<OkFn>(onOk), std::forward<ErrFn>(onErr), dbPath.toUtf8().constData(),
        std::forward<Args>(args)...);
}

void SyncController::applyStatusObject(const QJsonObject& obj) {
    m_isManagedLibrary = obj.value(QStringLiteral("isManagedLibrary")).toBool(false);
    m_isNasShared = obj.value(QStringLiteral("isNasShared")).toBool(false);
    m_libraryKind = obj.value(QStringLiteral("libraryKind"))
                        .toString(m_isNasShared ? QStringLiteral("nas_shared")
                                                : (m_isManagedLibrary ? QStringLiteral("managed")
                                                                      : QStringLiteral("indexed")));
    m_managedRootPath = obj.value(QStringLiteral("managedRootPath")).toString();
    m_nasRootPath = obj.value(QStringLiteral("nasRootPath")).toString();
    m_nasLibraryId = obj.value(QStringLiteral("nasLibraryId")).toString();
    m_lastSyncedAt = static_cast<qint64>(obj.value(QStringLiteral("lastSyncedAt")).toDouble(0));
    m_trackedDevices = obj.value(QStringLiteral("trackedDevices")).toInt(0);

    if (const QJsonObject cfg = obj.value(QStringLiteral("config")).toObject(); !cfg.isEmpty()) {
        m_backendType = cfg.value(QStringLiteral("backendType")).toString(QStringLiteral("fs"));
        m_remotePath = cfg.value(QStringLiteral("remotePath")).toString();
        m_deviceId = cfg.value(QStringLiteral("deviceId")).toString();
        m_thinClient = cfg.value(QStringLiteral("thinClient")).toBool(false);
        m_autoSync = cfg.value(QStringLiteral("autoSync")).toBool(false);
        m_nasDiskScanIntervalSec =
            std::clamp(cfg.value(QStringLiteral("nasDiskScanIntervalSec")).toInt(120), 60, 3600);
    }
    m_lastError.clear();
    if (m_isNasShared && !m_nasRootPath.isEmpty() && !currentDbPath().isEmpty()) {
        recordRecentLibrary(currentDbPath(),
                            m_library != nullptr ? m_library->libraryName() : QString(),
                            m_nasRootPath, true, m_nasLibraryId);
    }
    updateAutoSyncTimerState();
    emit syncStateChanged();
    // NAS 共享库打开后先跑极速 MetadataOnly（秒级拉取目录与元数据），完成后再自动接力后台静默骨架扫盘对账
    if (m_isNasShared && canAutoSyncNow() && !m_syncing && m_nasOpenScanDoneGen != m_libraryGen) {
        m_nasOpenScanDoneGen = m_libraryGen;
        startNasTwoPhaseSync(true, true);
    }
}

void SyncController::refreshSyncStatus() {
    const QString dbPath =
        (m_engine != nullptr && m_engine->ready()) ? currentDbPath() : QString();
    if (dbPath.isEmpty()) return;
    const uint64_t seq = ++m_statusSeq;
    const uint64_t expectedGen = m_libraryGen;
    FfiAsync::dispatchJson(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_sync_status_async,
        [this, seq, expectedGen]() { return seq == m_statusSeq && expectedGen == m_libraryGen; },
        [this](const QJsonObject& obj) { applyStatusObject(obj); },
        [this](const FfiCallResult& res) { failSync(res, false); }, dbPath.toUtf8().constData());
}

void SyncController::ensureManagedRoot(const QString& nameHint) {
    if (rejectIfReadOnly(tr("当前素材库处于只读模式，禁止初始化托管根目录"))) return;
    dispatchSyncJson(
        miaopic_library_ensure_managed_async,
        [this](const QJsonObject& obj) {
            if (obj.contains(QStringLiteral("status"))) {
                applyStatusObject(obj.value(QStringLiteral("status")).toObject());
            }
            if (m_library != nullptr) {
                m_library->syncKnownLibraryKind(QStringLiteral("managed"));
                m_library->refreshSnapshot();
            }
            showToast(tr("托管素材根目录已就绪，可开启跨端增量同步"),
                      QStringLiteral("success"));
        },
        [this](const FfiCallResult& res) { failSync(res); },
        FfiAsync::cStrOrNull(nameHint.trimmed().toUtf8()));
}

void SyncController::ensureIndexedRoot(const QString& nameHint) {
    if (rejectIfReadOnly(tr("当前素材库处于只读模式，禁止初始化索引根目录"))) return;
    dispatchSyncJson(
        miaopic_library_ensure_indexed_async,
        [this](const QJsonObject& obj) {
            const QString libName = obj.value(QStringLiteral("libraryName")).toString();
            if (obj.contains(QStringLiteral("status"))) {
                applyStatusObject(obj.value(QStringLiteral("status")).toObject());
            }
            if (m_library != nullptr) {
                m_library->syncKnownLibraryKind(QStringLiteral("indexed"), libName);
                m_library->refreshSnapshot();
                m_library->refreshOffline();
            }
            showToast(libName.isEmpty() ? tr("索引素材库已就绪，正在扫描磁盘目录…")
                                        : tr("已创建索引素材库「%1」，正在扫描磁盘目录…").arg(libName),
                      QStringLiteral("ok"));
            emit indexedRootInitialized(currentDbPath());
        },
        [this](const FfiCallResult& res) { failSync(res); },
        FfiAsync::cStrOrNull(nameHint.trimmed().toUtf8()));
}

void SyncController::initNasSharedRoot(const QString& nasDir, const QString& nameHint) {
    if (rejectIfReadOnly(tr("当前素材库处于只读模式，禁止初始化 NAS 共享库"))) return;
    const QString cleanNas = normalizePathOrUrl(nasDir);
    if (cleanNas.isEmpty()) return;
    const QString dbPath = currentDbPath();
    dispatchSyncJson(
        miaopic_library_init_nas_shared_async,
        [this, dbPath](const QJsonObject& obj) {
            const QString libName = obj.value(QStringLiteral("libraryName")).toString();
            // 先标记本代际已由接入流程接管首次同步，避免 applyStatusObject 重复抢跑
            m_nasOpenScanDoneGen = m_libraryGen;
            if (obj.contains(QStringLiteral("status"))) {
                applyStatusObject(obj.value(QStringLiteral("status")).toObject());
            }
            recordRecentLibrary(dbPath, libName, obj.value(QStringLiteral("nasRootPath")).toString(),
                                true, obj.value(QStringLiteral("libraryId")).toString());
            if (m_library != nullptr) {
                m_library->syncKnownLibraryKind(QStringLiteral("nas_shared"), libName);
                m_library->refreshSnapshot();
                m_library->refreshOffline();
            }
            showToast(tr("已连接 NAS 共享库「%1」，正在拉取目录与元数据…").arg(libName),
                      QStringLiteral("ok"));
            // 两阶段连接：阶段 1 秒级拉取 checkpoint/OpLog 并展示目录与占位图；阶段 2 后台骨架对账 SMB 目录
            startNasTwoPhaseSync(false, false);
        },
        [this](const FfiCallResult& res) { failSync(res); }, cleanNas.toUtf8().constData(),
        FfiAsync::cStrOrNull(nameHint.trimmed().toUtf8()));
}

void SyncController::startNasTwoPhaseSync(bool silentPhase1, bool silentPhase2) {
    if (m_engine == nullptr || !m_engine->ready() || m_syncing) return;
    m_pendingDiskScan = true;
    m_pendingDiskScanSilent = silentPhase2;
    syncNowInternal(silentPhase1, /*scanDisk=*/false);
}

void SyncController::saveSyncConfigInternal(const QString& backendType, const QString& remotePath,
                                            const QString& deviceId, bool thinClient, bool autoSync,
                                            bool ensureManaged, bool triggerSyncAfter,
                                            int nasDiskScanIntervalSec) {
    if (triggerSyncAfter && m_syncing) return;
    if (rejectIfReadOnly(tr("当前素材库处于只读模式，禁止修改同步配置"))) {
        if (triggerSyncAfter) emit syncCompleted(false, m_lastError);
        return;
    }
    QJsonObject req{
        {QStringLiteral("backendType"), backendType.trimmed()},
        {QStringLiteral("remotePath"), normalizePathOrUrl(remotePath)},
        {QStringLiteral("deviceId"), deviceId.trimmed()},
        {QStringLiteral("thinClient"), thinClient},
        {QStringLiteral("autoSync"), autoSync},
        {QStringLiteral("ensureManagedRoot"), ensureManaged},
    };
    if (nasDiskScanIntervalSec > 0) {
        req.insert(QStringLiteral("nasDiskScanIntervalSec"),
                   std::clamp(nasDiskScanIntervalSec, 60, 3600));
    }
    dispatchSyncJson(
        miaopic_sync_configure_async,
        [this, triggerSyncAfter](const QJsonObject& obj) {
            applyStatusObject(obj);
            if (triggerSyncAfter) {
                syncNow();
            } else {
                showToast(tr("增量同步配置已保存"), QStringLiteral("success"));
            }
        },
        [this, triggerSyncAfter](const FfiCallResult& res) {
            failSync(res);
            if (triggerSyncAfter) emit syncCompleted(false, res.message);
        },
        JsonUtil::toCompact(req).constData());
}

void SyncController::syncNowInternal(bool silent, bool scanDisk) {
    if (m_engine == nullptr || !m_engine->ready() || m_syncing) return;
    if (rejectIfReadOnly(tr("当前素材库处于只读模式，禁止执行同步"), silent)) {
        if (!silent) emit syncCompleted(false, m_lastError);
        return;
    }
    const QString dbPath = currentDbPath();
    if (dbPath.isEmpty()) {
        if (!silent) showToast(tr("请先打开素材库"), QStringLiteral("warning"));
        return;
    }

    setSyncing(true);
    const uint64_t expectedGen = m_libraryGen;
    const QString expectedDbKey = AppPaths::canonicalPathKey(dbPath);
    const QByteArray reqJson = JsonUtil::toCompact(QJsonObject{{QStringLiteral("scanDisk"), scanDisk}});
    FfiAsync::dispatchOrFail(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_sync_now_async,
        [this, silent, expectedGen, expectedDbKey](const FfiCallResult& res) {
            // 先校验代际与目标 DB，再修改 m_syncing，防止旧库滞留回调误清状态
            if (expectedGen != m_libraryGen ||
                AppPaths::canonicalPathKey(currentDbPath()) != expectedDbKey) {
                return;
            }
            setSyncing(false);
            if (!res.isOk()) {
                m_pendingRemotePull = false;
                m_pendingLocalPush = false;
                m_pendingDiskScan = false;
                failSync(res, !silent);
                emit syncCompleted(false, res.message);
                return;
            }
            const QJsonObject root = JsonUtil::parseObject(res.payloadJsonUtf8);
            if (root.contains(QStringLiteral("status"))) {
                applyStatusObject(root.value(QStringLiteral("status")).toObject());
            }
            const QJsonObject rep = root.value(QStringLiteral("report")).toObject();
            m_lastReport = rep.toVariantMap();
            auto iv = [&rep](const char* k) { return rep.value(QLatin1String(k)).toInt(); };
            const int pushed = iv("pushedOps"), applied = iv("appliedOps");
            const int diskAdded = iv("diskAdded"), diskUpdated = iv("diskUpdated");
            const int diskRelocated = iv("diskRelocated"), diskFolders = iv("diskFoldersAdded");
            const bool diskScanned = rep.value(QStringLiteral("diskScanned")).toBool(false);
            const int ms = iv("elapsedMs");

            // 仅在本机真实推送出新 OpLog 时发 UDP 组播/广播唤醒局域网协作成员（纯 Pull 绝不二次转发，杜绝乒乓循环）
            if (pushed > 0) {
                if (const QString ch = resolveLanChannelKey(); !ch.isEmpty()) {
                    m_lanNotifier.configure(ch, m_deviceId);
                    m_lanNotifier.notifyChange(pushed);
                }
            }
            // 智能重置保底轮询计时器：刚同步完则把下次保底轮询重新顺延，避免多余 SMB 列目录开销
            if (m_autoSyncTimer.isActive()) {
                m_autoSyncTimer.start();
            }

            m_lastSyncSummary =
                m_isNasShared
                    ? (diskScanned
                           ? tr("NAS 同步完成：发现 %1 图 / %2 目录，推送 %n 条 / 合并 %3 条（%4 ms）",
                                nullptr, pushed)
                                 .arg(diskAdded)
                                 .arg(diskFolders)
                                 .arg(applied)
                                 .arg(ms)
                           : tr("NAS 元数据同步完成：推送 %n 条 / 合并 %1 条（%2 ms）", nullptr, pushed)
                                 .arg(applied)
                                 .arg(ms))
                    : tr("同步完成：推送 %n 条 / 合并 %1 条，原图 ↑%2 ↓%3（%4 ms）", nullptr, pushed)
                          .arg(applied)
                          .arg(iv("blobsUploaded"))
                          .arg(iv("blobsDownloaded"))
                          .arg(ms);
            emit lastReportChanged();

            const bool hasDelta = applied > 0 || diskAdded > 0 || diskUpdated > 0 ||
                                  diskRelocated > 0 || iv("diskRestored") > 0 ||
                                  iv("diskOffline") > 0 || diskFolders > 0 ||
                                  iv("diskFoldersRemoved") > 0;
            const bool chainingDiskScan = !diskScanned && m_isNasShared && m_pendingDiskScan;
            if (!silent) {
                if (chainingDiskScan) {
                    if (applied > 0) {
                        showToast(tr("已快速加载 %n 条共享库目录与元数据，后台正在校验 NAS 文件…",
                                     nullptr, applied),
                                  QStringLiteral("ok"));
                        m_pendingDiskScanSilent = true;
                    }
                    // 若首次建库阶段 1 拉取为 0，留待紧随其后的阶段 2 扫盘完成时再弹最终汇总提示
                } else {
                    showToast(m_lastSyncSummary, QStringLiteral("success"));
                }
            } else if (hasDelta) {
                const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
                if (nowMs - m_lastSilentToastMs >= 8'000) {
                    m_lastSilentToastMs = nowMs;
                    showToast(tr("已实时同步更新（新图 %1 · 变更 %2）")
                                  .arg(diskAdded)
                                  .arg(applied + diskFolders + diskUpdated + diskRelocated),
                              QStringLiteral("info"));
                }
            }
            if (m_library != nullptr && (!silent || hasDelta)) {
                if (diskUpdated > 0 || !rep.value(QStringLiteral("updatedAssetIds")).toArray().isEmpty()) {
                    m_library->reloadAllThumbnails();
                }
                m_library->refreshSnapshot();
                m_library->refreshOffline();
            }
            emit syncCompleted(true, m_lastSyncSummary);
            flushPendingSyncIfNeeded();
        },
        [this, silent](const FfiCallResult& sub) {
            setSyncing(false);
            if (!silent) showToast(sub.message, QStringLiteral("error"));
        },
        dbPath.toUtf8().constData(), currentCacheRoot().toUtf8().constData(), reqJson.constData());
}

void SyncController::fetchOriginal(const QString& assetId) {
    if (assetId.isEmpty()) return;
    if (rejectIfReadOnly(tr("当前素材库处于只读模式，禁止拉取原图"))) {
        emit originalFetched(assetId, false, false, QString());
        return;
    }
    dispatchSyncJson(
        miaopic_sync_fetch_original_async,
        [this, assetId](const QJsonObject& obj) {
            const bool downloaded = obj.value(QStringLiteral("downloaded")).toBool(false);
            if (downloaded) {
                showToast(tr("原图下载完成"),
                          QStringLiteral("success"));
                if (m_library != nullptr) m_library->refreshSnapshot();
            }
            emit originalFetched(assetId, true, downloaded,
                                 obj.value(QStringLiteral("absPath")).toString());
        },
        [this, assetId](const FfiCallResult& res) {
            showToast(res.message, QStringLiteral("error"));
            emit originalFetched(assetId, false, false, QString());
        },
        assetId.toUtf8().constData(), nullptr);
}

void SyncController::refreshNasTrashStatus() {
    if (!m_isNasShared || m_engine == nullptr || !m_engine->ready()) {
        if (m_nasTrashFileCount != 0 || m_nasTrashTotalBytes != 0) {
            m_nasTrashFileCount = 0;
            m_nasTrashTotalBytes = 0;
            emit nasTrashChanged();
        }
        return;
    }
    dispatchSyncJson(
        miaopic_nas_trash_status_async,
        [this](const QJsonObject& obj) {
            m_nasTrashFileCount = obj.value(QStringLiteral("fileCount")).toInt(0);
            m_nasTrashTotalBytes =
                static_cast<qint64>(obj.value(QStringLiteral("totalBytes")).toDouble(0));
            emit nasTrashChanged();
        },
        [](const FfiCallResult&) {});
}

void SyncController::emptyNasTrash() {
    if (!m_isNasShared || m_nasTrashBusy) return;
    if (m_engine == nullptr || !m_engine->ready() || currentDbPath().isEmpty()) return;
    if (rejectIfReadOnly(tr("当前素材库处于只读模式，禁止清空 NAS 回收隔离区"))) return;
    m_nasTrashBusy = true;
    emit nasTrashChanged();
    dispatchSyncJson(
        miaopic_nas_trash_empty_async,
        [this](const QJsonObject& obj) {
            m_nasTrashBusy = false;
            emit nasTrashChanged();
            const int removed = obj.value(QStringLiteral("removedFiles")).toInt(0);
            const QJsonArray errs = obj.value(QStringLiteral("errors")).toArray();
            refreshNasTrashStatus();
            if (errs.isEmpty()) {
                showToast(removed > 0
                              ? tr("已清空 NAS 回收隔离区（释放 %n 个文件）", nullptr, removed)
                              : tr("NAS 回收隔离区已为空"),
                          QStringLiteral("ok"));
            } else {
                showToast(tr("已清理 %n 个文件，%1 个文件因占用或权限未删除", nullptr, removed)
                              .arg(errs.size()),
                          QStringLiteral("warning"));
            }
        },
        [this](const FfiCallResult& res) {
            m_nasTrashBusy = false;
            emit nasTrashChanged();
            showToast(tr("清空 NAS 回收隔离区失败：") + res.message,
                      QStringLiteral("error"));
        });
}

}  // namespace miaopic
