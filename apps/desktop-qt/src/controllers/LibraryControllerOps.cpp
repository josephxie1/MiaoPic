#include "controllers/LibraryController.h"

#include <QDir>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonObject>
#include <QStandardPaths>

#include <algorithm>

#include "controllers/AppShellController.h"
#include "controllers/EngineController.h"
#include "miaopic_ffi.h"
#include "providers/MediaRegistry.h"

namespace miaopic {

void LibraryController::recomputeLayout(double containerWidth, int columns,
                                        const QString& viewMode, double footerHeight) {
    const double nextWidth = std::max(280.0, containerWidth);
    const int nextCols = std::clamp(columns, 1, 16);
    const double nextFooter = std::clamp(footerHeight, 0.0, 96.0);
    const QString nextMode = PropUtil::normalizeChoice(viewMode, {"grid", "adaptive"},
                                                       QStringLiteral("masonry"));
    if (m_layoutUpToDate && qFuzzyCompare(nextWidth, m_lastContainerWidth) &&
        nextCols == m_lastColumns && nextMode == m_lastViewMode &&
        qFuzzyCompare(nextFooter, m_lastFooterHeight)) {
        return;
    }
    m_lastContainerWidth = nextWidth;
    m_lastColumns = nextCols;
    m_lastFooterHeight = nextFooter;
    m_lastViewMode = nextMode;
    rebuildLayoutFromAssets();
}

void LibraryController::rebuildLayoutFromAssets() {
    if (m_assets.empty()) {
        m_buffer.reset();
        m_index.reset();
        m_layoutUpToDate = true;
        emit layoutUpdated();
        return;
    }

    std::vector<double> ratios;
    if (m_lastViewMode != QStringLiteral("grid")) {
        ratios.reserve(m_assets.size());
        for (const AssetCardRecord& rec : m_assets) {
            ratios.push_back(rec.aspectRatio > 0.0 ? rec.aspectRatio : 1.0);
        }
    }
    QString err;
    std::shared_ptr<LayoutBuffer> buf;
    std::shared_ptr<LayoutIndex> idx;
    if (!computeLayoutPair(m_lastContainerWidth, m_lastColumns, m_lastViewMode, m_lastFooterHeight,
                           m_assets.size(), ratios, &buf, &idx, &err)) {
        m_lastError = err;
        emit libraryStateChanged();
        return;
    }
    m_buffer = std::move(buf);
    m_index = std::move(idx);
    m_layoutUpToDate = true;
    emit layoutUpdated();
}

void LibraryController::refreshOffline(bool notifyUser) {
    if (!m_libraryOpen || m_engineCtrl == nullptr || !m_engineCtrl->engineHandle().isValid()) {
        if (notifyUser && m_shellCtrl != nullptr) {
            m_shellCtrl->showToast(tr("请先打开素材库"), QStringLiteral("warn"));
        }
        return;
    }
    const uint64_t expectedOpenSeq = m_openSeq;
    auto toastErr = [this, notifyUser](const FfiCallResult& res) {
        if (notifyUser && m_shellCtrl != nullptr) {
            m_shellCtrl->showToast(tr("刷新与离线检测失败：") + res.message,
                                   QStringLiteral("error"));
        }
    };
    FfiAsync::dispatchOrFail(
        m_engineCtrl->engineHandle(), m_engineCtrl->dispatcher(), this,
        miaopic_roots_refresh_offline_async,
        [this, expectedOpenSeq, notifyUser, toastErr](const FfiCallResult& res) {
            if (expectedOpenSeq != m_openSeq || !m_libraryOpen) return;
            if (!res.isOk()) {
                toastErr(res);
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            if (obj.isEmpty()) return;
            m_offlineRoots =
                JsonUtil::toVariantMapList(obj.value(QStringLiteral("offlineRoots")).toArray());
            emit offlineStateChanged();
            const int online = obj.value(QStringLiteral("online")).toInt();
            const int offline = obj.value(QStringLiteral("offline")).toInt();
            const int newlyOffline = obj.value(QStringLiteral("newlyOffline")).toInt();
            const int recovered = obj.value(QStringLiteral("recovered")).toInt();
            if (newlyOffline > 0 || recovered > 0) refreshSnapshot();
            const bool rootsChanged = newlyOffline > 0 || recovered > 0 ||
                                      online != m_lastOnlineRootCount ||
                                      offline != m_lastOfflineRootCount;
            m_lastOnlineRootCount = online;
            m_lastOfflineRootCount = offline;
            if (rootsChanged || (notifyUser && online > 0 && m_watcherCount == 0 &&
                                 m_libraryKind != QStringLiteral("nas_shared"))) {
                startIndexedWatchers();
            }
            if (notifyUser && m_shellCtrl != nullptr) {
                const QString msg =
                    offline > 0
                        ? tr("刷新完成：检测到 %n 个离线存储目录，%1 个在线", nullptr, offline).arg(online)
                    : recovered > 0
                        ? tr("刷新完成：已恢复 %n 个存储目录，全部 %1 个目录在线", nullptr, recovered).arg(online)
                    : online > 0
                        ? tr("刷新完成：全部 %n 个存储目录均在线", nullptr, online)
                        : tr("刷新完成：当前素材库无外部存储目录，素材状态正常");
                m_shellCtrl->showToast(msg, offline > 0 ? QStringLiteral("warn") : QStringLiteral("ok"));
            }
        },
        toastErr, m_currentDbPath.toUtf8().constData());
}

void LibraryController::relocateRoot(const QString& rootId, const QString& newPathOrUrl) {
    if (!m_libraryOpen || m_engineCtrl == nullptr || !m_engineCtrl->engineHandle().isValid()) {
        return;
    }
    if (m_readOnly) {
        if (m_shellCtrl != nullptr) {
            m_shellCtrl->showToast(tr("当前素材库处于只读模式，禁止重定位根目录"),
                                   QStringLiteral("error"));
        }
        return;
    }
    const QString local = AppPaths::toNativeLocalPath(newPathOrUrl);
    if (rootId.isEmpty() || local.isEmpty()) return;

    const uint64_t expectedOpenSeq = m_openSeq;
    FfiAsync::dispatchJson(
        m_engineCtrl->engineHandle(), m_engineCtrl->dispatcher(), this,
        miaopic_roots_relocate_async,
        [this, expectedOpenSeq]() { return expectedOpenSeq == m_openSeq && m_libraryOpen; },
        [this, rootId, local](const QJsonObject& obj) {
            const bool reachable = obj.value(QStringLiteral("reachable")).toBool();
            const int affected = obj.value(QStringLiteral("affectedAssets")).toInt();
            if (m_shellCtrl != nullptr) {
                m_shellCtrl->showToast(
                    reachable ? tr("已重新定位根目录并恢复 %n 个素材", nullptr, affected)
                              : tr("新路径当前仍不可达，请确认磁盘已连接"),
                    reachable ? QStringLiteral("ok") : QStringLiteral("error"));
            }
            notifyDataMutated();
            refreshOffline();
            emit rootRelocated(rootId, local, reachable);
        },
        [this](const FfiCallResult& res) {
            if (m_shellCtrl != nullptr) {
                m_shellCtrl->showToast(tr("重定位失败：") + res.message,
                                       QStringLiteral("error"));
            }
        },
        m_currentDbPath.toUtf8().constData(), rootId.toUtf8().constData(),
        local.toUtf8().constData());
}

void LibraryController::checkpointNow() {
    if (!m_libraryOpen || m_readOnly || m_engineCtrl == nullptr ||
        !m_engineCtrl->engineHandle().isValid()) {
        return;
    }
    const uint64_t expectedOpenSeq = m_openSeq;
    FfiAsync::dispatchJson(
        m_engineCtrl->engineHandle(), m_engineCtrl->dispatcher(), this,
        miaopic_library_checkpoint_async,
        [this, expectedOpenSeq]() { return expectedOpenSeq == m_openSeq && m_libraryOpen; },
        [this](const QJsonObject& obj) {
            m_lastCheckpointSummary =
                tr("WAL 已刷盘（剩余 %1 B）")
                    .arg(obj.value(QStringLiteral("walSizeBytes")).toInteger());
            emit checkpointChanged();
        },
        [](const FfiCallResult&) {}, m_currentDbPath.toUtf8().constData());
}

void LibraryController::startIndexedWatchers() {
    if (!m_libraryOpen || m_readOnly || m_engineCtrl == nullptr ||
        !m_engineCtrl->engineHandle().isValid()) {
        return;
    }
    const uint64_t expectedEpoch = m_libraryEpoch;
    if (m_watchEpoch) m_watchEpoch->store(expectedEpoch, std::memory_order_release);
    if (!m_watchEventHandle.isBound() || m_watchBoundEpoch != expectedEpoch) {
        m_watchEventHandle.bind(this);
        m_watchBoundEpoch = expectedEpoch;
    }
    // 异步委托 Rust 引擎自有 Tokio 阻塞池启动目录监听：
    // 1) 离线 SMB/NAS 探测绝不阻塞 GUI 主线程；
    // 2) 由 Rust 端同步持有 Arc<MiaoEngineHandle> 并检查 shutting_down_flag，杜绝退出阶段 UAF。
    const QByteArray dbUtf8 = m_currentDbPath.toUtf8();
    void* userData = m_watchEventHandle.asUserData();

    FfiAsync::dispatchOrFail(
        m_engineCtrl->engineHandle(), m_engineCtrl->dispatcher(), this,
        miaopic_watcher_start_all_indexed_async,
        [this, expectedEpoch, userData](const FfiCallResult& res) {
            if (!res.isOk()) return;
            const int startedCount = static_cast<int>(JsonUtil::parseObject(res.payloadJsonUtf8)
                                                          .value(QStringLiteral("started"))
                                                          .toArray()
                                                          .size());
            if (!m_libraryOpen || m_readOnly || m_libraryEpoch != expectedEpoch ||
                m_watchBoundEpoch != expectedEpoch ||
                m_watchEventHandle.asUserData() != userData) {
                // 启动期间已切库或停监听：立即停止滞后启动的旧库监听器，若新库已就绪则重新拉起新库监听
                if (startedCount > 0 && m_engineCtrl != nullptr &&
                    m_engineCtrl->engineHandle().isValid()) {
                    (void)FfiCallResult::takeRaw(
                        miaopic_watcher_stop_all(m_engineCtrl->engineHandle().raw()));
                    m_watcherCount = 0;
                    //: 外部目录监听状态：当前没有在监听
                    m_watcherSummary = tr("未监听");
                    emit watcherStateChanged();
                    if (m_libraryOpen && !m_readOnly &&
                        (m_libraryEpoch != expectedEpoch ||
                         (m_watchBoundEpoch == m_libraryEpoch && m_watchEventHandle.isBound()))) {
                        startIndexedWatchers();
                    }
                }
                return;
            }
            m_watcherCount = startedCount;
            m_watcherSummary = startedCount > 0
                                   //: 外部目录监听状态；「槽」指正在监听的目录个数
                                   ? tr("监听中（%n 槽）", nullptr, startedCount)
                                   //: 外部目录监听状态：没有需要监听的索引目录
                                   : tr("无索引监听");
            emit watcherStateChanged();
        },
        [](const FfiCallResult&) {}, dbUtf8.constData(), static_cast<uint32_t>(500),
        &LibraryController::onWatchEventStatic, userData);
}

void LibraryController::stopAllWatchers() {
    m_watchRefreshDebounce.stop();
    m_watchEventHandle.invalidate();
    m_watchBoundEpoch = 0;
    if (m_watchEpoch) m_watchEpoch->store(0, std::memory_order_release);
    if (m_engineCtrl == nullptr || !m_engineCtrl->engineHandle().isValid()) return;
    (void)FfiCallResult::takeRaw(miaopic_watcher_stop_all(m_engineCtrl->engineHandle().raw()));
    m_watcherCount = 0;
    m_watcherSummary = tr("未监听");
    emit watcherStateChanged();
}

void LibraryController::notifyDataMutated() {
    if (!m_libraryOpen) return;
    resetIdleCheckpointTimer();
    refreshSnapshot();
    emit dataMutated();
}

bool LibraryController::patchAssetsRating(const QStringList& assetIds, int rating) {
    if (!m_libraryOpen || assetIds.isEmpty() || m_nav.minRating > 0 || searchActive() ||
        m_nav.sortField == QStringLiteral("rating")) {
        return false;
    }
    const int clamped = std::clamp(rating, 0, 5);
    bool anyFound = false;
    for (const QString& aid : assetIds) {
        const auto it = m_assetIndexById.constFind(aid);
        if (it == m_assetIndexById.constEnd() || it.value() >= m_assets.size()) continue;
        anyFound = true;
        if (m_assets[it.value()].rating != clamped) {
            m_assets[it.value()].rating = clamped;
            emit singleCardDataChanged(it.value());
        }
    }
    if (!anyFound) return false;
    resetIdleCheckpointTimer();
    emit dataMutated();
    return true;
}

bool LibraryController::patchAssetStringField(const QString& assetId,
                                              QString AssetCardRecord::* field,
                                              const QString& value) {
    if (!m_libraryOpen || assetId.isEmpty() || searchActive()) return false;
    const auto it = m_assetIndexById.constFind(assetId);
    if (it == m_assetIndexById.constEnd() || it.value() >= m_assets.size()) return false;
    m_assets[it.value()].*field = value;
    resetIdleCheckpointTimer();
    emit dataMutated();
    return true;
}

bool LibraryController::patchAssetNote(const QString& assetId, const QString& note) {
    return patchAssetStringField(assetId, &AssetCardRecord::note, note);
}

bool LibraryController::patchAssetSourceUrl(const QString& assetId, const QString& sourceUrl) {
    return patchAssetStringField(assetId, &AssetCardRecord::sourceUrl, sourceUrl);
}

bool LibraryController::patchAssetsRenamed(const QJsonArray& renamedItems) {
    if (!m_libraryOpen || renamedItems.isEmpty() || searchActive() ||
        m_nav.sortField == QStringLiteral("name") || !m_nav.filterExtensions.isEmpty()) {
        return false;
    }
    bool anyPatched = false;
    for (const QJsonValue& val : renamedItems) {
        if (!val.isObject()) continue;
        const QJsonObject item = val.toObject();
        const auto it = m_assetIndexById.constFind(item.value(QStringLiteral("id")).toString());
        if (it == m_assetIndexById.constEnd() || it.value() >= m_assets.size()) continue;
        const uint32_t idx = it.value();
        AssetCardRecord& rec = m_assets[idx];
        if (const QString s = item.value(QStringLiteral("fileName")).toString(); !s.isEmpty()) {
            rec.fileName = s;
        }
        if (const QString s = item.value(QStringLiteral("ext")).toString(); !s.isEmpty()) {
            rec.ext = s;
        }
        if (const QString s = item.value(QStringLiteral("absPath")).toString(); !s.isEmpty()) {
            rec.absPath = s;
            if (m_mediaRegistry != nullptr) {
                m_mediaRegistry->registerSource(QStringLiteral("asset/") + rec.id, rec.absPath,
                                                rec.isOffline, rec.fileHash);
            }
        }
        emit singleCardDataChanged(idx);
        anyPatched = true;
    }
    if (!anyPatched) return false;
    resetIdleCheckpointTimer();
    emit dataMutated();
    return true;
}

void LibraryController::onWatchEventStatic(const char* eventType, const char* payloadJson,
                                           void* userData) noexcept {
    try {
        if (eventType == nullptr || payloadJson == nullptr || userData == nullptr) return;
        if (QString::fromUtf8(eventType) != QStringLiteral("watch:changed")) return;
        const QByteArray payload(payloadJson);
        const uint64_t handleId = static_cast<uint64_t>(reinterpret_cast<uintptr_t>(userData));
        SafeEventHandle::postToGui<LibraryController>(
            userData, [payload, handleId](LibraryController* self) {
                self->handleWatchEventOnGui(payload, handleId);
            });
    } catch (...) {
        // 严禁 C++ 异常跨越 extern "C" 回调边界
    }
}

void LibraryController::handleWatchEventOnGui(const QByteArray& payloadJsonUtf8, uint64_t handleId) {
    const uint64_t activeHandleId =
        static_cast<uint64_t>(reinterpret_cast<uintptr_t>(m_watchEventHandle.asUserData()));
    if (!m_libraryOpen || m_readOnly || handleId == 0 || handleId != activeHandleId ||
        m_watchBoundEpoch != m_libraryEpoch) {
        return;
    }
    const QJsonObject obj = JsonUtil::parseObject(payloadJsonUtf8);
    const int created = obj.value(QStringLiteral("created")).toInt();
    const int updated = obj.value(QStringLiteral("updated")).toInt();
    const int restored = obj.value(QStringLiteral("restored")).toInt();
    const int markedOffline = obj.value(QStringLiteral("markedOffline")).toInt();

    emit watchBatchReceived(obj.value(QStringLiteral("rootId")).toString(), created, restored,
                            markedOffline);
    if (obj.value(QStringLiteral("applied")).toBool()) {
        if (updated > 0) reloadAllThumbnails();
        resetIdleCheckpointTimer();
        m_watchRefreshDebounce.start();
        if (m_shellCtrl != nullptr) {
            //: 外部目录变更的统计：新增 %1、恢复 %2、转为离线 %3（都是素材数量）
            QString msg = tr("外部目录同步：+%1 / 恢复 %2 / 离线 %3")
                              .arg(created)
                              .arg(restored)
                              .arg(markedOffline);
            //: 接在「外部目录同步：+%1 / 恢复 %2 / 离线 %3」后面，%1 是更新的素材数量
            if (updated > 0) msg += tr(" / 更新 %1").arg(updated);
            m_shellCtrl->showToast(msg, QStringLiteral("info"));
        }
    }
}

QString LibraryController::thumbnailUrlForIndex(uint32_t itemIndex) const {
    if (itemIndex >= m_assets.size() || m_assets[itemIndex].isOffline) return {};
    return QStringLiteral("image://miaopic-thumb/asset/%1?rev=%2")
        .arg(m_assets[itemIndex].id)
        .arg(m_mediaRevision);
}

QString LibraryController::cardSubtitleForIndex(uint32_t itemIndex) const {
    if (itemIndex >= m_assets.size()) return {};
    const AssetCardRecord& rec = m_assets[itemIndex];
    const QString extUp = rec.ext.toUpper();
    if (rec.isOffline) return tr("离线卷 · %1").arg(extUp);
    if (rec.naturalWidth > 0 && rec.naturalHeight > 0) {
        return QStringLiteral("%1×%2 · %3").arg(rec.naturalWidth).arg(rec.naturalHeight).arg(extUp);
    }
    return extUp;
}

void LibraryController::fillCardSnapshot(uint32_t itemIndex, MasonryCardSnapshot& out) const {
    if (itemIndex >= m_assets.size()) {
        out = {};
        return;
    }
    const AssetCardRecord& rec = m_assets[itemIndex];
    const QString extUp = rec.ext.toUpper();
    out.thumbnailUrl = rec.isOffline ? QString()
                                     : QStringLiteral("image://miaopic-thumb/asset/%1?rev=%2")
                                           .arg(rec.id)
                                           .arg(m_mediaRevision);
    out.title = rec.fileName;
    if (rec.isOffline) {
        out.subtitle = tr("离线卷 · %1").arg(extUp);
    } else if (rec.naturalWidth > 0 && rec.naturalHeight > 0) {
        out.subtitle =
            QStringLiteral("%1×%2 · %3").arg(rec.naturalWidth).arg(rec.naturalHeight).arg(extUp);
    } else {
        out.subtitle = extUp;
    }
    out.offline = rec.isOffline;
    out.assetId = rec.id;
    out.hdrType = rec.hdrType;
    out.colorBadge = rec.colorBadge;
    out.rating = rec.rating;
    out.ext = extUp;
    out.colors = rec.topColors;
    out.thumbRevision = rec.thumbRevision;
    out.naturalWidth = rec.naturalWidth;
    out.naturalHeight = rec.naturalHeight;
    out.stackId = rec.stackId;
    out.stackCount = rec.stackCount;
    out.provenance = rec.provenanceType;
}

void LibraryController::handleThumbUpgraded(const QString& assetKey, int /*bucket*/,
                                            const QString& /*tier*/) {
    static const QString kPrefix = QStringLiteral("asset/");
    const QString id = assetKey.startsWith(kPrefix) ? assetKey.mid(kPrefix.size()) : assetKey;
    const auto it = m_assetIndexById.constFind(id);
    if (it == m_assetIndexById.constEnd() || it.value() >= m_assets.size()) return;
    ++m_assets[it.value()].thumbRevision;
    emit singleCardRevisionChanged(it.value(), m_assets[it.value()].thumbRevision);
}

void LibraryController::handleAssetMetaEnriched(const QString& assetKey, int naturalWidth,
                                                int naturalHeight, const QString& fileHash,
                                                bool dimsUpdated) {
    static const QString kPrefix = QStringLiteral("asset/");
    const QString id = assetKey.startsWith(kPrefix) ? assetKey.mid(kPrefix.size()) : assetKey;
    if (m_mediaRegistry != nullptr && !fileHash.isEmpty()) {
        m_mediaRegistry->updateSourceFileHash(
            assetKey.startsWith(kPrefix) ? assetKey : (kPrefix + id), fileHash);
    }
    const auto it = m_assetIndexById.constFind(id);
    if (it == m_assetIndexById.constEnd() || it.value() >= m_assets.size()) return;
    AssetCardRecord& rec = m_assets[it.value()];
    if (!fileHash.isEmpty() && rec.fileHash.isEmpty()) {
        rec.fileHash = fileHash;
    }
    if (dimsUpdated && naturalWidth > 0 && naturalHeight > 0 &&
        (rec.naturalWidth != naturalWidth || rec.naturalHeight != naturalHeight)) {
        rec.naturalWidth = naturalWidth;
        rec.naturalHeight = naturalHeight;
        rec.aspectRatio = static_cast<double>(naturalWidth) / static_cast<double>(naturalHeight);
        ++m_dataEpoch;
        emit singleCardDataChanged(it.value());
        if (!m_enrichRelayoutTimer.isActive()) {
            m_enrichRelayoutTimer.start();
        }
    }
}

QVariantMap LibraryController::assetAt(int index) const {
    if (index < 0 || static_cast<size_t>(index) >= m_assets.size()) return {};
    const AssetCardRecord& r = m_assets[static_cast<size_t>(index)];
    return {
        {QStringLiteral("id"), r.id},
        {QStringLiteral("fileName"), r.fileName},
        {QStringLiteral("ext"), r.ext.toUpper()},
        {QStringLiteral("fileHash"), r.fileHash},
        {QStringLiteral("naturalWidth"), r.naturalWidth},
        {QStringLiteral("naturalHeight"), r.naturalHeight},
        {QStringLiteral("dimensions"),
         (r.naturalWidth > 0 && r.naturalHeight > 0)
             ? QStringLiteral("%1×%2 px").arg(r.naturalWidth).arg(r.naturalHeight)
             : QStringLiteral("—")},
        {QStringLiteral("rating"), r.rating},
        {QStringLiteral("note"), r.note},
        {QStringLiteral("sourceUrl"), r.sourceUrl},
        {QStringLiteral("absPath"), r.absPath},
        {QStringLiteral("isOffline"), r.isOffline},
        {QStringLiteral("hdrType"), r.hdrType},
        {QStringLiteral("isHdr"), !r.hdrType.isEmpty() && r.hdrType != QStringLiteral("none")},
        {QStringLiteral("colorMode"), r.colorMode},
        {QStringLiteral("bitDepth"), r.bitDepth},
        {QStringLiteral("iccProfile"), r.iccProfile},
        {QStringLiteral("colorBadge"), r.colorBadge},
        {QStringLiteral("topColors"), r.topColors},
        {QStringLiteral("thumbUrl"),
         r.isOffline ? QString()
                     : QStringLiteral("image://miaopic-thumb/asset/%1?rev=%2")
                           .arg(r.id)
                           .arg(r.thumbRevision)},
        {QStringLiteral("previewUrl"),
         r.isOffline ? QString()
                     : QStringLiteral("image://miaopic-preview/asset/%1?rev=%2")
                           .arg(r.id)
                           .arg(m_mediaRevision)},
    };
}

QString LibraryController::folderNameById(const QString& folderId) const {
    return folderId.isEmpty() ? QString() : m_folderNameById.value(folderId);
}

int LibraryController::indexForAssetId(const QString& assetId) const {
    if (assetId.isEmpty()) return -1;
    const auto it = m_assetIndexById.constFind(assetId);
    if (it == m_assetIndexById.constEnd() || it.value() >= m_assets.size()) return -1;
    return static_cast<int>(it.value());
}

void LibraryController::locateAssetInLibrary(const QString& assetId) {
    if (!m_libraryOpen || assetId.isEmpty() || m_engineCtrl == nullptr ||
        !m_engineCtrl->engineHandle().isValid()) {
        return;
    }
    const uint64_t seq = ++m_locateSeq;
    const uint64_t epoch = m_libraryEpoch;
    FfiAsync::dispatchJson(
        m_engineCtrl->engineHandle(), m_engineCtrl->dispatcher(), this, miaopic_asset_detail_async,
        [this, seq, epoch]() { return seq == m_locateSeq && epoch == m_libraryEpoch && m_libraryOpen; },
        [this, assetId](const QJsonObject& obj) {
            QString folderId;
            const QJsonArray folders = obj.value(QStringLiteral("folders")).toArray();
            if (!folders.isEmpty() && folders.first().isObject()) {
                folderId = folders.first().toObject().value(QStringLiteral("id")).toString();
            }
            const bool isTrashed = obj.value(QStringLiteral("isTrashed")).toBool();
            if (m_shellCtrl != nullptr) m_shellCtrl->setActivePage(QStringLiteral("gallery"));

            const QString targetSection = isTrashed
                                              ? QStringLiteral("trash")
                                              : (!folderId.isEmpty() ? QStringLiteral("folder")
                                                                     : QStringLiteral("all"));
            const bool alreadyThere =
                (m_nav.section == targetSection) &&
                (targetSection != QStringLiteral("folder") || m_nav.folderId == folderId) &&
                m_nav.searchQuery.isEmpty() && m_nav.tagIds.isEmpty() && m_nav.minRating == 0 &&
                m_similarAssetIds.isEmpty();

            if (alreadyThere) {
                if (const int idx = indexForAssetId(assetId); idx >= 0) {
                    emit assetLocateReady(idx, assetId);
                    return;
                }
            }
            m_pendingLocateAssetId = assetId;
            beginFilterBatch();
            resetFilterState();
            m_nav.section = targetSection;
            m_nav.folderId = (targetSection == QStringLiteral("folder")) ? folderId : QString();
            m_nav.smartFolderId.clear();
            m_similarAssetIds.clear();
            m_similarLabel.clear();
            m_similarMode.clear();
            m_similarVisibleLimit = 0;
            commitFilterChange(true);
            endFilterBatch();
        },
        [this](const FfiCallResult& res) {
            if (m_shellCtrl != nullptr) {
                m_shellCtrl->showToast(tr("无法定位原图：") + res.message,
                                       QStringLiteral("error"));
            }
        },
        m_currentDbPath.toUtf8().constData(), assetId.toUtf8().constData());
}

QString LibraryController::defaultLibraryPath() const {
    if (const QString root = AppPaths::findAncestorContaining(QStringLiteral("v3"));
        !root.isEmpty()) {
        return QDir::toNativeSeparators(QDir(root).filePath(QStringLiteral(".miaopic-lib/library.db")));
    }
    const QString appData = QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation);
    if (!appData.isEmpty()) {
        return QDir::toNativeSeparators(
            QDir(appData).filePath(QStringLiteral("default-library/library.db")));
    }
    return QDir::toNativeSeparators(QDir::home().filePath(QStringLiteral(".miaopic/library.db")));
}

void LibraryController::resetIdleCheckpointTimer() {
    if (m_libraryOpen && !m_readOnly) m_idleCheckpointTimer.start(60'000);
}

void LibraryController::recordRecentFolder(const QString& folderId) {
    const QString fid = folderId.trimmed();
    if (fid.isEmpty() || m_currentDbPath.isEmpty()) return;
    QStringList& list = m_recentFolderIdsByDb[AppPaths::canonicalPathKey(m_currentDbPath)];
    if (!list.isEmpty() && list.first() == fid) return;
    list.removeAll(fid);
    list.prepend(fid);
    while (list.size() > 30) list.removeLast();
    saveLibraryState();
    emit recentFoldersChanged();
}

QVariantList LibraryController::recentFolders() const {
    if (m_currentDbPath.isEmpty()) return {};
    const QStringList ids = m_recentFolderIdsByDb.value(AppPaths::canonicalPathKey(m_currentDbPath));
    const QVariantList all = ids.isEmpty() ? QVariantList{} : m_folderModel.allFoldersFlat();
    if (all.isEmpty()) return {};
    QHash<QString, QVariantMap> byId;
    byId.reserve(all.size());
    for (const QVariant& v : all) {
        const QVariantMap m = v.toMap();
        if (const QString id = m.value(QStringLiteral("id")).toString(); !id.isEmpty()) {
            byId.insert(id, m);
        }
    }
    QVariantList out;
    out.reserve(10);
    for (const QString& fid : ids) {
        if (const auto it = byId.constFind(fid); it != byId.constEnd()) {
            out.append(it.value());
            if (out.size() >= 10) break;
        }
    }
    return out;
}

QVariantList LibraryController::searchFolders(const QString& keyword, int limit) const {
    const QString q = keyword.trimmed();
    if (q.isEmpty()) return recentFolders();
    const int cap = std::clamp(limit, 1, 100);
    QVariantList prefixHits;
    QVariantList substrHits;
    for (const QVariant& v : m_folderModel.allFoldersFlat()) {
        const QVariantMap m = v.toMap();
        const QString name = m.value(QStringLiteral("name")).toString();
        if (name.startsWith(q, Qt::CaseInsensitive)) {
            prefixHits.append(m);
        } else if (name.contains(q, Qt::CaseInsensitive)) {
            substrHits.append(m);
        }
    }
    QVariantList out;
    out.reserve(std::min<qsizetype>(cap, prefixHits.size() + substrHits.size()));
    for (const QVariantList* src : {&prefixHits, &substrHits}) {
        for (const QVariant& v : *src) {
            if (out.size() >= cap) return out;
            out.append(v);
        }
    }
    return out;
}

QVariantList LibraryController::moveTargetFolders(const QString& sourceFolderId,
                                                  const QString& keyword, int limit) const {
    const QVariantList all = m_folderModel.allFoldersFlat();
    if (all.isEmpty()) return {};

    const QString srcId = sourceFolderId.trimmed();
    QSet<QString> excluded;
    if (!srcId.isEmpty()) {
        excluded = m_folderModel.subtreeIds(srcId);
        const QString curParent = m_folderModel.parentFolderIdOf(srcId);
        if (!curParent.isEmpty()) excluded.insert(curParent);
    }

    QHash<QString, QString> nameById;
    QHash<QString, QVariantMap> byId;
    nameById.reserve(all.size());
    byId.reserve(all.size());
    for (const QVariant& v : all) {
        const QVariantMap m = v.toMap();
        const QString id = m.value(QStringLiteral("id")).toString();
        if (!id.isEmpty()) {
            nameById.insert(id, m.value(QStringLiteral("name")).toString());
            byId.insert(id, m);
        }
    }

    auto enrich = [&nameById](QVariantMap m) {
        const QString pid = m.value(QStringLiteral("parentId")).toString();
        if (!pid.isEmpty()) m.insert(QStringLiteral("parentName"), nameById.value(pid));
        return m;
    };

    const QString q = keyword.trimmed();
    const int cap = std::clamp(limit, 1, 100);
    if (q.isEmpty()) {
        if (m_currentDbPath.isEmpty()) return {};
        const QStringList ids =
            m_recentFolderIdsByDb.value(AppPaths::canonicalPathKey(m_currentDbPath));
        QVariantList out;
        out.reserve(std::min<qsizetype>(cap, ids.size()));
        for (const QString& fid : ids) {
            if (excluded.contains(fid)) continue;
            if (const auto it = byId.constFind(fid); it != byId.constEnd()) {
                out.append(enrich(it.value()));
                if (out.size() >= cap) break;
            }
        }
        return out;
    }

    QVariantList prefixHits;
    QVariantList substrHits;
    for (const QVariant& v : all) {
        const QVariantMap m = v.toMap();
        const QString id = m.value(QStringLiteral("id")).toString();
        if (id.isEmpty() || excluded.contains(id)) continue;
        const QString name = m.value(QStringLiteral("name")).toString();
        if (name.startsWith(q, Qt::CaseInsensitive)) {
            prefixHits.append(enrich(m));
        } else if (name.contains(q, Qt::CaseInsensitive)) {
            substrHits.append(enrich(m));
        }
    }
    QVariantList out;
    out.reserve(std::min<qsizetype>(cap, prefixHits.size() + substrHits.size()));
    for (const QVariantList* src : {&prefixHits, &substrHits}) {
        for (const QVariant& v : *src) {
            if (out.size() >= cap) return out;
            out.append(v);
        }
    }
    return out;
}

void LibraryController::loadRecentFoldersState() {
    m_recentFolderIdsByDb.clear();
    const QJsonObject byDb =
        JsonStore::readObject(m_stateFilePath).value(QStringLiteral("recentFoldersByDb")).toObject();
    for (auto it = byDb.constBegin(); it != byDb.constEnd(); ++it) {
        if (!it.value().isArray()) continue;
        QStringList ids;
        for (const QJsonValue& v : it.value().toArray()) {
            const QString id = v.toString().trimmed();
            if (!id.isEmpty() && !ids.contains(id)) ids.append(id);
        }
        if (!ids.isEmpty()) m_recentFolderIdsByDb.insert(AppPaths::canonicalPathKey(it.key()), ids);
    }
}

QString LibraryController::loadSavedDbPath() const {
    return JsonStore::readObject(m_stateFilePath).value(QStringLiteral("lastDbPath")).toString();
}

void LibraryController::saveLibraryState() const {
    if (m_stateFilePath.isEmpty() || m_currentDbPath.isEmpty()) return;
    QJsonObject obj{{QStringLiteral("lastDbPath"), m_currentDbPath}};
    QJsonObject recentObj;
    for (auto it = m_recentFolderIdsByDb.cbegin(); it != m_recentFolderIdsByDb.cend(); ++it) {
        if (!it.value().isEmpty()) recentObj.insert(it.key(), QJsonArray::fromStringList(it.value()));
    }
    if (!recentObj.isEmpty()) obj.insert(QStringLiteral("recentFoldersByDb"), recentObj);
    JsonStore::writeAtomicJson(m_stateFilePath, obj);
}

}  // namespace miaopic
