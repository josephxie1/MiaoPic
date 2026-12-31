#include "controllers/AssetContextController.h"

#include <QDesktopServices>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QJsonArray>
#include <QJsonObject>
#include <QPointer>
#include <QSet>
#include <QUrl>

#include <algorithm>
#include <memory>

#include "controllers/AppShellController.h"
#include "controllers/BoardController.h"
#include "controllers/EngineController.h"
#include "controllers/LibraryController.h"
#include "controllers/OrganizeController.h"
#include "miaopic_ffi.h"
#include "providers/MediaRegistry.h"

namespace miaopic {

QVector<QPair<QString, QString>> AssetContextController::collectPreviewTargets(
    const QStringList& assetIds, qsizetype maxCount) const {
    QVector<QPair<QString, QString>> targets;
    if (m_library != nullptr && assetIds.size() <= maxCount) {
        targets.reserve(assetIds.size());
        for (const QString& aid : assetIds) {
            targets.append(
                {aid, m_library->assetById(aid).value(QStringLiteral("absPath")).toString()});
        }
    }
    return targets;
}

void AssetContextController::invalidatePreviews(const QVector<QPair<QString, QString>>& targets) {
    if (m_mediaRegistry == nullptr) return;
    if (!targets.isEmpty()) {
        for (const auto& pair : targets) {
            m_mediaRegistry->invalidatePreviewForAsset(QStringLiteral("asset/") + pair.first,
                                                       pair.second);
        }
    } else {
        m_mediaRegistry->clearPreviewCache();
    }
}

void AssetContextController::dispatchRename(const QJsonObject& req, const QString& singleAssetId,
                                            bool isBatch) {
    const QString dbPath = currentDbPath();
    if (dbPath.isEmpty()) return;
    const uint64_t epoch = m_library != nullptr ? m_library->libraryEpoch() : 0;

    FfiAsync::dispatchJson(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_assets_rename_async,
        [this, epoch]() { return m_library == nullptr || m_library->libraryEpoch() == epoch; },
        [this, singleAssetId, isBatch](const QJsonObject& obj) {
            const int renamed = obj.value(QStringLiteral("renamed")).toInt();
            const QJsonArray errs = obj.value(QStringLiteral("errors")).toArray();
            const QString errMsg = errs.isEmpty() ? QString() : errs.first().toString();
            if (renamed > 0) {
                showToast(isBatch ? tr("已批量重命名 %n 项素材", nullptr, renamed)
                                  : tr("已重命名素材"),
                          QStringLiteral("ok"));
                const QJsonArray items = obj.value(QStringLiteral("items")).toArray();
                if (m_library != nullptr && !m_library->patchAssetsRenamed(items)) {
                    m_library->notifyDataMutated();
                }
                if (!isBatch && m_organize != nullptr &&
                    m_organize->activeDetailAssetId() == singleAssetId) {
                    m_organize->loadAssetDetail(singleAssetId);
                }
            } else if (!errMsg.isEmpty()) {
                showToast(errMsg, QStringLiteral("error"));
            }
            emit renameCompleted(renamed, errMsg);
        },
        [this](const FfiCallResult& res) {
            showToast(res.message, QStringLiteral("error"));
            emit renameCompleted(0, res.message);
        },
        dbPath.toUtf8().constData(), JsonUtil::toCompact(req).constData());
}

bool AssetContextController::rejectIfReadOnly(const QString& msg) {
    if (m_library != nullptr && m_library->readOnly()) {
        showToast(msg, QStringLiteral("error"));
        return true;
    }
    return false;
}

void AssetContextController::renameSingle(const QString& assetId, const QString& newName) {
    if (m_engine == nullptr || !m_engine->ready() || assetId.isEmpty() ||
        newName.trimmed().isEmpty()) {
        return;
    }
    if (const QString msg = tr("当前素材库处于只读模式，禁止重命名");
        rejectIfReadOnly(msg)) {
        emit renameCompleted(0, msg);
        return;
    }
    dispatchRename({{QStringLiteral("assetIds"), QJsonArray{assetId}},
                    {QStringLiteral("mode"), QStringLiteral("single")},
                    {QStringLiteral("newName"), newName.trimmed()}},
                   assetId, false);
}

void AssetContextController::renameBatch(const QStringList& assetIds, const QString& pattern,
                                         int startIndex) {
    if (m_engine == nullptr || !m_engine->ready() || assetIds.isEmpty()) return;
    if (const QString msg = tr("当前素材库处于只读模式，禁止批量重命名");
        rejectIfReadOnly(msg)) {
        emit renameCompleted(0, msg);
        return;
    }
    dispatchRename({{QStringLiteral("assetIds"), QJsonArray::fromStringList(assetIds)},
                    {QStringLiteral("mode"), QStringLiteral("batch")},
                    {QStringLiteral("pattern"), pattern.trimmed()},
                    {QStringLiteral("startIndex"), std::max(1, startIndex)}},
                   {}, true);
}

void AssetContextController::refreshThumbnails(const QStringList& assetIds) {
    if (m_engine == nullptr || !m_engine->ready() || assetIds.isEmpty() ||
        rejectIfReadOnly(tr("当前素材库处于只读模式，禁止刷新缩略图与元数据"))) {
        return;
    }
    const QString dbPath = currentDbPath();
    const QString cacheRoot = currentCacheRoot();
    if (dbPath.isEmpty() || cacheRoot.isEmpty()) return;

    const uint64_t epoch = m_library != nullptr ? m_library->libraryEpoch() : 0;
    const auto targets = collectPreviewTargets(assetIds, 16);
    setBusy(true);

    const QJsonObject req{{QStringLiteral("assetIds"), QJsonArray::fromStringList(assetIds)}};
    FfiAsync::dispatchOrFail(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_assets_refresh_thumbs_async,
        [this, epoch, targets](const FfiCallResult& res) {
            setBusy(false);
            if (m_library != nullptr && m_library->libraryEpoch() != epoch) return;
            if (!res.isOk()) {
                showToast(res.message, QStringLiteral("error"));
                return;
            }
            const int refreshed =
                JsonUtil::parseObject(res.payloadJsonUtf8).value(QStringLiteral("refreshed")).toInt();
            invalidatePreviews(targets);
            if (m_library != nullptr) m_library->bumpMediaRevisionAndRefresh();
            showToast(tr("已强制刷新 %n 项缩略图与元数据", nullptr, refreshed),
                      QStringLiteral("ok"));
            emit refreshCompleted(refreshed);
        },
        [this](const FfiCallResult&) { setBusy(false); }, dbPath.toUtf8().constData(),
        cacheRoot.toUtf8().constData(), JsonUtil::toCompact(req).constData());
}

void AssetContextController::findSimilarImages(const QString& assetId, int maxDistance) {
    if (m_engine == nullptr || !m_engine->ready() || assetId.isEmpty()) return;
    const QString dbPath = currentDbPath();
    const QString cacheRoot = currentCacheRoot();
    if (dbPath.isEmpty() || cacheRoot.isEmpty()) return;

    const uint64_t epoch = m_library != nullptr ? m_library->libraryEpoch() : 0;
    setBusy(true);
    const QJsonObject req{
        {QStringLiteral("assetId"), assetId},
        {QStringLiteral("maxDistance"), maxDistance},
        {QStringLiteral("limit"), 0},
        {QStringLiteral("configDir"), m_aiConfigDir},
    };
    FfiAsync::dispatchOrFail(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_assets_find_similar_async,
        [this, epoch](const FfiCallResult& res) {
            setBusy(false);
            if (m_library != nullptr && m_library->libraryEpoch() != epoch) return;
            if (!res.isOk()) {
                showToast(res.message, QStringLiteral("error"));
                emit similarSearchCompleted(0, QString());
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            const QString targetName = obj.value(QStringLiteral("targetName")).toString();
            const QString mode = obj.value(QStringLiteral("mode")).toString();
            const QStringList ids =
                JsonUtil::toStringList(obj.value(QStringLiteral("assetIds")).toArray());
            if (ids.isEmpty()) {
                showToast(tr("未找到相似构图素材"), QStringLiteral("info"));
            } else {
                if (m_shell != nullptr) m_shell->setActivePage(QStringLiteral("gallery"));
                if (mode == QStringLiteral("visual")) {
                    if (m_library != nullptr) {
                        m_library->setSimilarFilter(ids, targetName,
                                                    QStringLiteral("visual-similar"));
                    }
                    if (ids.size() > LibraryController::kSimilarInitialPageSize) {
                        showToast(tr("找到 %n 张视觉相似图（先显示前 200 张，可点击「加载更多」每次追加 500 张）",
                                     nullptr, static_cast<int>(ids.size())),
                                  QStringLiteral("ok"));
                    } else {
                        showToast(tr("找到 %n 张视觉相似图", nullptr, static_cast<int>(ids.size())),
                                  QStringLiteral("ok"));
                    }
                } else {
                    if (m_library != nullptr) {
                        m_library->setSimilarFilter(ids, targetName, QStringLiteral("similar"));
                    }
                    showToast(tr("找到 %n 张相似构图（未建视觉索引，已使用快速哈希）", nullptr,
                                 static_cast<int>(ids.size())),
                              QStringLiteral("ok"));
                }
            }
            emit similarSearchCompleted(static_cast<int>(ids.size()), targetName);
        },
        [this](const FfiCallResult&) { setBusy(false); }, dbPath.toUtf8().constData(),
        cacheRoot.toUtf8().constData(), JsonUtil::toCompact(req).constData());
}

void AssetContextController::searchOnPinterest(const QString& assetId) {
    if (m_engine == nullptr || !m_engine->ready() || assetId.isEmpty()) return;
    if (resolveOnlineAssetPath(assetId).isEmpty()) return;
    const QString dbPath = currentDbPath();
    const QString cacheRoot = currentCacheRoot();
    if (dbPath.isEmpty() || cacheRoot.isEmpty()) {
        showToast(tr("当前未打开有效素材库"), QStringLiteral("error"));
        return;
    }

    const uint64_t epoch = m_library != nullptr ? m_library->libraryEpoch() : 0;
    setBusy(true);
    const QJsonObject req{{QStringLiteral("assetId"), assetId}};
    FfiAsync::dispatchOrFail(
        m_engine->engineHandle(), m_engine->dispatcher(), this,
        miaopic_assets_pinterest_search_async,
        [this, epoch, assetId](const FfiCallResult& res) {
            setBusy(false);
            if (m_library != nullptr && m_library->libraryEpoch() != epoch) return;
            if (!res.isOk()) {
                showToast(res.message, QStringLiteral("error"));
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            const QString url = obj.value(QStringLiteral("url")).toString().trimmed();
            if (!url.startsWith(QStringLiteral("http://127.0.0.1:"))) {
                showToast(tr("生成 Pinterest 搜索页面地址失败"), QStringLiteral("error"));
                return;
            }
            const bool opened = qEnvironmentVariableIsSet("MIAOPIC_TEST_SKIP_BROWSER_OPEN")
                                    ? true
                                    : QDesktopServices::openUrl(QUrl(url));
            if (opened) {
                showToast(tr("已在浏览器打开 Pinterest 相似图搜索"),
                          QStringLiteral("ok"));
                emit pinterestSearchOpened(assetId, url);
            } else {
                showToast(tr("无法启动系统默认浏览器，请检查浏览器关联设置"),
                          QStringLiteral("error"));
            }
        },
        [this](const FfiCallResult& sub) {
            setBusy(false);
            showToast(sub.message, QStringLiteral("error"));
        },
        dbPath.toUtf8().constData(), cacheRoot.toUtf8().constData(),
        JsonUtil::toCompact(req).constData());
}

void AssetContextController::fetchPrimaryHexThen(const QString& assetId,
                                                 std::function<void(const QString&)> callback) {
    if (const QString cached = primaryColorHexForActive(assetId); !cached.isEmpty()) {
        callback(cached);
        return;
    }
    const QString dbPath =
        (m_engine != nullptr && m_engine->ready()) ? currentDbPath() : QString();
    if (dbPath.isEmpty()) {
        callback({});
        return;
    }
    // FfiAsync::dispatch 内部经 BridgeDispatcher::registerRequest(this, ...) 带 QPointer 保护，杜绝析构期 UAF
    const uint64_t epoch = m_library != nullptr ? m_library->libraryEpoch() : 0;
    FfiAsync::dispatch(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_asset_detail_async,
        [this, epoch, cb = std::move(callback)](const FfiCallResult& res) {
            if (m_library != nullptr && m_library->libraryEpoch() != epoch) return;
            if (!res.isOk()) {
                cb({});
                return;
            }
            const QJsonArray pals =
                JsonUtil::parseObject(res.payloadJsonUtf8).value(QStringLiteral("palettes")).toArray();
            cb(pals.isEmpty() ? QString()
                              : pals.first().toObject().value(QStringLiteral("hex")).toString());
        },
        dbPath.toUtf8().constData(), assetId.toUtf8().constData());
}

void AssetContextController::searchSimilarColor(const QString& assetId, const QString& knownHex) {
    if (assetId.isEmpty() || m_library == nullptr) return;
    QPointer<AssetContextController> self(this);
    auto runSearch = [self](const QString& hex) {
        if (!self || self->m_library == nullptr) return;
        if (hex.isEmpty()) {
            self->showToast(tr("该素材尚无主色调数据，可先执行“刷新缩略图”提取"),
                            QStringLiteral("info"));
            return;
        }
        if (self->m_shell != nullptr) self->m_shell->setActivePage(QStringLiteral("gallery"));
        self->m_library->setSearchQuery(QStringLiteral("A/C=") + hex);
        self->showToast(tr("已按主色调 %1 搜索相近色").arg(hex),
                        QStringLiteral("ok"));
    };
    if (!knownHex.trimmed().isEmpty()) {
        runSearch(knownHex.trimmed());
    } else {
        fetchPrimaryHexThen(assetId, runSearch);
    }
}

void AssetContextController::copyPrimaryColorHex(const QString& assetId, const QString& knownHex) {
    if (assetId.isEmpty() || m_organize == nullptr) return;
    QPointer<AssetContextController> self(this);
    auto runCopy = [self](const QString& hex) {
        if (!self || self->m_organize == nullptr) return;
        if (hex.isEmpty()) {
            self->showToast(tr("该素材尚无主色调数据"), QStringLiteral("info"));
            return;
        }
        //: 被复制内容的名称，会拼进提示「已复制 主色调 Hex：#RRGGBB」
        self->m_organize->copyTextToClipboard(hex, tr("主色调 Hex"));
    };
    if (!knownHex.trimmed().isEmpty()) {
        runCopy(knownHex.trimmed());
    } else {
        fetchPrimaryHexThen(assetId, runCopy);
    }
}

void AssetContextController::sendAssetsToBoard(const QString& boardId, const QStringList& assetIds) {
    if (m_engine == nullptr || !m_engine->ready() || boardId.isEmpty() || assetIds.isEmpty() ||
        rejectIfReadOnly(tr("当前素材库处于只读模式，禁止修改白板"))) {
        return;
    }
    const QString dbPath = currentDbPath();
    if (dbPath.isEmpty()) return;

    const uint64_t epoch = m_library != nullptr ? m_library->libraryEpoch() : 0;
    FfiAsync::dispatchJson(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_board_append_assets_async,
        [this, epoch]() { return m_library == nullptr || m_library->libraryEpoch() == epoch; },
        [this, boardId](const QJsonObject& obj) {
            const QString name = obj.value(QStringLiteral("boardName")).toString();
            const int added = obj.value(QStringLiteral("added")).toInt();
            if (m_library != nullptr) m_library->notifyDataMutated();
            if (m_board != nullptr && m_board->boardOpen() && m_board->boardId() == boardId) {
                m_board->openBoard(boardId);
            }
            showToast(added > 0 ? tr("已发送 %n 项到白板「%1」", nullptr, added).arg(name)
                                : tr("所选素材均已在白板「%1」中").arg(name),
                      QStringLiteral("ok"));
            emit boardSentCompleted(boardId, name, added);
        },
        [this](const FfiCallResult& res) { showToast(res.message, QStringLiteral("error")); },
        dbPath.toUtf8().constData(), boardId.toUtf8().constData(),
        JsonUtil::toCompact(QJsonArray::fromStringList(assetIds)).constData());
}

void AssetContextController::createBoardAndSendAssets(const QString& boardName,
                                                      const QStringList& assetIds) {
    if (m_board == nullptr || assetIds.isEmpty() ||
        rejectIfReadOnly(tr("当前素材库处于只读模式，禁止创建白板"))) {
        return;
    }
    //: 从素材右键菜单新建白板时，没填名称就用这个默认名
    const QString clean =
        boardName.trimmed().isEmpty() ? tr("灵感白板") : boardName.trimmed();
    const uint64_t epoch = m_library != nullptr ? m_library->libraryEpoch() : 0;
    disconnectPendingBoardSend();
    m_pendingBoardSendConn = QObject::connect(
        m_board, &BoardController::boardCreated, this,
        [this, epoch, clean, assetIds](const QString& newBoardId, const QString& createdName) {
            if (m_library != nullptr && m_library->libraryEpoch() != epoch) {
                disconnectPendingBoardSend();
                return;
            }
            if (createdName != clean) return;
            disconnectPendingBoardSend();
            sendAssetsToBoard(newBoardId, assetIds);
        });
    m_pendingBoardFailConn = QObject::connect(
        m_board, &BoardController::boardCreateFailed, this,
        [this, epoch, clean](const QString& failedName) {
            if ((m_library != nullptr && m_library->libraryEpoch() != epoch) ||
                failedName == clean) {
                disconnectPendingBoardSend();
            }
        });
    m_board->createBoard(clean, QStringLiteral("dots"), false);
}

namespace {

struct TrashTarget {
    QString assetId;
    QString absPath;
    bool isOffline = false;
    bool resolved = false;
};

struct TrashResult {
    QStringList removableIds;
    QStringList nasFallbackIds;
    int trashed = 0;
    int missingRemoved = 0;
    int errs = 0;
};

bool isPathRootOnline(const QString& absPath) {
    if (absPath.isEmpty()) return false;
    const QString clean = QDir::cleanPath(QDir::fromNativeSeparators(absPath));
#ifdef Q_OS_WIN
    if (clean.startsWith(QStringLiteral("//"))) {
        const qsizetype slash1 = clean.indexOf(QLatin1Char('/'), 2);
        if (slash1 <= 2) return false;
        const qsizetype slash2 = clean.indexOf(QLatin1Char('/'), slash1 + 1);
        const QString shareRoot = (slash2 > 0) ? clean.left(slash2) : clean;
        return QFileInfo::exists(shareRoot);
    }
    if (clean.size() >= 2 && clean.at(1) == QLatin1Char(':')) {
        return QFileInfo::exists(clean.left(2) + QLatin1Char('/'));
    }
#endif
    return QFileInfo(clean).dir().exists();
}

}  // namespace

void AssetContextController::moveAssetsToSystemTrash(const QStringList& assetIds) {
    if (m_library == nullptr || m_organize == nullptr || assetIds.isEmpty() ||
        rejectIfReadOnly(tr("只读模式禁止删除操作"))) {
        return;
    }
    const uint64_t epoch = m_library->libraryEpoch();
    auto targets = std::make_shared<QVector<TrashTarget>>();
    targets->reserve(assetIds.size());
    QHash<QString, int> indexById;
    indexById.reserve(assetIds.size());
    QStringList unresolvedIds;

    for (const QString& aid : assetIds) {
        if (aid.isEmpty() || indexById.contains(aid)) continue;
        TrashTarget t;
        t.assetId = aid;
        if (const QVariantMap meta = m_library->assetById(aid); !meta.isEmpty()) {
            t.absPath = meta.value(QStringLiteral("absPath")).toString();
            t.isOffline = meta.value(QStringLiteral("isOffline")).toBool();
            t.resolved = !t.absPath.isEmpty();
        }
        if (!t.resolved && m_mediaRegistry != nullptr) {
            MediaSourceEntry srcEntry;
            if (m_mediaRegistry->lookupSource(QStringLiteral("asset/") + aid, &srcEntry) &&
                !srcEntry.sourcePath.isEmpty()) {
                t.absPath = srcEntry.sourcePath;
                t.isOffline = srcEntry.forceOffline;
                t.resolved = true;
            }
        }
        indexById.insert(aid, static_cast<int>(targets->size()));
        if (!t.resolved) unresolvedIds.append(aid);
        targets->append(std::move(t));
    }
    if (targets->isEmpty()) return;

    setBusy(true);
    auto busyHeld = std::make_shared<bool>(true);
    auto releaseBusy = [this, busyHeld]() {
        if (*busyHeld) {
            *busyHeld = false;
            setBusy(false);
        }
    };

    auto runTrashOnPool = [this, epoch, targets, releaseBusy]() {
        if (m_library == nullptr || m_library->libraryEpoch() != epoch || m_library->readOnly()) {
            releaseBusy();
            return;
        }
        const bool isNasShared =
            (m_library->libraryKind() == QStringLiteral("nas_shared"));
        QVector<TrashTarget> items = *targets;
        UiAsync::runOnPool(
            m_pool, this,
            [items = std::move(items), isNasShared]() {
                TrashResult r;
                r.removableIds.reserve(items.size());
                for (const TrashTarget& t : items) {
                    if (!t.resolved || t.absPath.isEmpty() || t.isOffline) {
                        ++r.errs;
                        continue;
                    }
                    if (QFileInfo::exists(t.absPath)) {
                        if (QFile::moveToTrash(t.absPath)) {
                            ++r.trashed;
                            r.removableIds.append(t.assetId);
                        } else if (isNasShared) {
                            // SMB/NAS 挂载卷不支持系统回收站时，交由 Rust 原子移入 .miaopic-sync/.trash/
                            r.nasFallbackIds.append(t.assetId);
                        } else {
                            ++r.errs;
                        }
                    } else if (isPathRootOnline(t.absPath)) {
                        ++r.missingRemoved;
                        r.removableIds.append(t.assetId);
                    } else {
                        ++r.errs;
                    }
                }
                return r;
            },
            [this, epoch, releaseBusy](TrashResult r) {
                releaseBusy();
                if (m_library == nullptr || m_library->libraryEpoch() != epoch) return;
                if (!r.removableIds.isEmpty() && m_organize != nullptr) {
                    m_organize->removeAssets(r.removableIds, QStringLiteral("index_only"));
                }
                if (!r.nasFallbackIds.isEmpty() && m_organize != nullptr) {
                    m_organize->removeAssets(r.nasFallbackIds, QStringLiteral("permanent"));
                }
                if (r.trashed == 0 && r.missingRemoved == 0 && r.errs == 0 &&
                    !r.nasFallbackIds.isEmpty()) {
                    // 全部走 NAS 隔离回收区，由 removeAssets 完成后弹出精确结果提示
                    return;
                }
                QString msg;
                if (r.errs == 0 && r.missingRemoved == 0) {
                    msg = tr("已将 %n 个原文件移入系统回收站并清除索引", nullptr, r.trashed);
                } else if (r.errs == 0 && r.trashed == 0) {
                    msg = tr("原文件已不存在，已清理 %n 项失效索引", nullptr, r.missingRemoved);
                } else if (r.errs == 0) {
                    msg = tr("已移入系统回收站 %n 项，清理 %1 项失效索引", nullptr, r.trashed)
                              .arg(r.missingRemoved);
                } else {
                    msg = tr("移入系统回收站 %n 项，失败或离线跳过 %1 项（失败/离线项已保留索引）",
                             nullptr, r.trashed)
                              .arg(r.errs);
                }
                showToast(msg, r.errs == 0 ? QStringLiteral("ok") : QStringLiteral("error"));
            });
    };

    if (unresolvedIds.isEmpty()) {
        runTrashOnPool();
        return;
    }

    const QString dbPath =
        (m_engine != nullptr && m_engine->ready()) ? currentDbPath() : QString();
    if (dbPath.isEmpty()) {
        runTrashOnPool();
        return;
    }

    const QJsonObject snapReq{
        {QStringLiteral("includeMeta"), false},
        {QStringLiteral("assetIds"), QJsonArray::fromStringList(unresolvedIds)},
    };
    FfiAsync::dispatchOrFail(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_library_snapshot_async,
        [this, epoch, dbPath, targets, indexById, unresolvedIds, runTrashOnPool,
         releaseBusy](const FfiCallResult& res) {
            if (m_library == nullptr || m_library->libraryEpoch() != epoch) {
                releaseBusy();
                return;
            }
            auto applySnapshotAssets = [targets, indexById](const QByteArray& payloadUtf8) {
                const QJsonArray assetsArr =
                    JsonUtil::parseObject(payloadUtf8).value(QStringLiteral("assets")).toArray();
                for (const QJsonValue& v : assetsArr) {
                    if (!v.isObject()) continue;
                    const QJsonObject a = v.toObject();
                    const QString aid = a.value(QStringLiteral("id")).toString();
                    const auto it = indexById.constFind(aid);
                    if (it == indexById.constEnd()) continue;
                    TrashTarget& t = (*targets)[it.value()];
                    const QString p = a.value(QStringLiteral("absPath")).toString();
                    if (!p.isEmpty()) {
                        t.absPath = p;
                        t.isOffline = a.value(QStringLiteral("isOffline")).toBool();
                        t.resolved = true;
                    }
                }
            };
            if (res.isOk()) applySnapshotAssets(res.payloadJsonUtf8);

            auto collectRemaining = [targets, indexById, unresolvedIds]() {
                QStringList rem;
                for (const QString& aid : unresolvedIds) {
                    const auto it = indexById.constFind(aid);
                    if (it != indexById.constEnd() && !(*targets)[it.value()].resolved) {
                        rem.append(aid);
                    }
                }
                return rem;
            };

            auto runBoundedDetailFallback = [this, epoch, dbPath, targets, indexById,
                                             runTrashOnPool,
                                             releaseBusy](QStringList fallbackIds) {
                if (fallbackIds.isEmpty() || m_engine == nullptr || !m_engine->ready()) {
                    runTrashOnPool();
                    return;
                }
                struct FallbackQueue {
                    QStringList ids;
                    qsizetype nextIdx = 0;
                    int inFlight = 0;
                    bool finished = false;
                };
                auto queue = std::make_shared<FallbackQueue>(
                    FallbackQueue{std::move(fallbackIds), 0, 0, false});
                const QByteArray dbUtf8 = dbPath.toUtf8();
                constexpr int kMaxConcurrentDetails = 4;

                auto pump = std::make_shared<std::function<void()>>();
                auto finishQueue = [queue, pump](bool runTrash, const auto& trashFn,
                                                 const auto& releaseFn) {
                    queue->finished = true;
                    *pump = nullptr;
                    if (runTrash) trashFn();
                    else releaseFn();
                };
                *pump = [this, epoch, dbUtf8, targets, indexById, queue, pump, finishQueue,
                         runTrashOnPool, releaseBusy]() {
                    if (queue->finished) return;
                    if (m_library == nullptr || m_library->libraryEpoch() != epoch) {
                        finishQueue(false, runTrashOnPool, releaseBusy);
                        return;
                    }
                    if (m_engine == nullptr || !m_engine->ready()) {
                        finishQueue(true, runTrashOnPool, releaseBusy);
                        return;
                    }
                    while (queue->inFlight < kMaxConcurrentDetails &&
                           queue->nextIdx < queue->ids.size()) {
                        const QString aid = queue->ids.at(queue->nextIdx++);
                        ++queue->inFlight;
                        auto onOneDone = [this, epoch, aid, targets, indexById, queue, pump,
                                          finishQueue, runTrashOnPool,
                                          releaseBusy](const FfiCallResult& dres) {
                            --queue->inFlight;
                            if (queue->finished) return;
                            if (m_library != nullptr && m_library->libraryEpoch() == epoch &&
                                dres.isOk()) {
                                const QJsonObject obj = JsonUtil::parseObject(dres.payloadJsonUtf8);
                                const auto it = indexById.constFind(aid);
                                const QString p = obj.value(QStringLiteral("absPath")).toString();
                                if (it != indexById.constEnd() && !p.isEmpty()) {
                                    TrashTarget& t = (*targets)[it.value()];
                                    t.absPath = p;
                                    t.isOffline = obj.value(QStringLiteral("isOffline")).toBool();
                                    t.resolved = true;
                                }
                            }
                            if (m_library == nullptr || m_library->libraryEpoch() != epoch) {
                                finishQueue(false, runTrashOnPool, releaseBusy);
                                return;
                            }
                            if (queue->nextIdx >= queue->ids.size() && queue->inFlight == 0) {
                                finishQueue(true, runTrashOnPool, releaseBusy);
                            } else if (*pump) {
                                (*pump)();
                            }
                        };
                        FfiAsync::dispatchOrFail(
                            m_engine->engineHandle(), m_engine->dispatcher(), this,
                            miaopic_asset_detail_async, onOneDone, onOneDone, dbUtf8.constData(),
                            aid.toUtf8().constData());
                    }
                    if (queue->inFlight == 0 && queue->nextIdx >= queue->ids.size() &&
                        !queue->finished) {
                        finishQueue(true, runTrashOnPool, releaseBusy);
                    }
                };
                (*pump)();
            };

            const QStringList stillUnresolved = collectRemaining();
            if (stillUnresolved.isEmpty() || m_engine == nullptr || !m_engine->ready()) {
                runTrashOnPool();
                return;
            }
            // 二次批量查询回收站分组（默认 snapshot 过滤 is_trashed = 0，回收站内批量删入系统回收站可单次批量解析）
            const QJsonObject trashSnapReq{
                {QStringLiteral("includeMeta"), false},
                {QStringLiteral("onlyTrashed"), true},
                {QStringLiteral("assetIds"), QJsonArray::fromStringList(stillUnresolved)},
            };
            FfiAsync::dispatchOrFail(
                m_engine->engineHandle(), m_engine->dispatcher(), this,
                miaopic_library_snapshot_async,
                [this, epoch, applySnapshotAssets, collectRemaining, runBoundedDetailFallback,
                 releaseBusy](const FfiCallResult& tres) {
                    if (m_library == nullptr || m_library->libraryEpoch() != epoch) {
                        releaseBusy();
                        return;
                    }
                    if (tres.isOk()) applySnapshotAssets(tres.payloadJsonUtf8);
                    runBoundedDetailFallback(collectRemaining());
                },
                [this, epoch, stillUnresolved, runBoundedDetailFallback,
                 releaseBusy](const FfiCallResult&) {
                    if (m_library == nullptr || m_library->libraryEpoch() != epoch) {
                        releaseBusy();
                        return;
                    }
                    runBoundedDetailFallback(stillUnresolved);
                },
                dbPath.toUtf8().constData(), JsonUtil::toCompact(trashSnapReq).constData());
        },
        [runTrashOnPool](const FfiCallResult&) { runTrashOnPool(); }, dbPath.toUtf8().constData(),
        JsonUtil::toCompact(snapReq).constData());
}

QStringList AssetContextController::extensionsForAssetIds(const QStringList& assetIds) const {
    QStringList out;
    if (m_library == nullptr) return out;
    for (const QString& aid : assetIds) {
        const QString ext = m_library->assetById(aid).value(QStringLiteral("ext")).toString().toLower();
        if (!ext.isEmpty() && !out.contains(ext)) out.append(ext);
    }
    return out;
}

QVariantList AssetContextController::recentBoards(int maxCount) const {
    if (m_library == nullptr) return {};
    QVariantList all = m_library->boards();
    std::sort(all.begin(), all.end(), [](const QVariant& a, const QVariant& b) {
        return a.toMap().value(QStringLiteral("updatedAt")).toLongLong() >
               b.toMap().value(QStringLiteral("updatedAt")).toLongLong();
    });
    return (maxCount > 0 && all.size() > maxCount) ? all.mid(0, maxCount) : all;
}

QString AssetContextController::primaryColorHexForActive(const QString& assetId) const {
    if (m_organize == nullptr || assetId.isEmpty() || m_organize->activeDetailAssetId() != assetId) {
        return {};
    }
    const QVariantList pals = m_organize->activeDetail().value(QStringLiteral("palettes")).toList();
    return pals.isEmpty() ? QString() : pals.first().toMap().value(QStringLiteral("hex")).toString();
}

QUrl AssetContextController::parentFolderUrlOfAsset(const QString& assetId) const {
    if (m_library == nullptr || assetId.isEmpty()) return {};
    const QString absPath = m_library->assetById(assetId).value(QStringLiteral("absPath")).toString();
    return absPath.isEmpty() ? QUrl{} : QUrl::fromLocalFile(QFileInfo(absPath).absolutePath());
}

QUrl AssetContextController::suggestedSaveFileUrl(const QString& assetId,
                                                  const QString& targetExt) const {
    if (m_library == nullptr || assetId.isEmpty()) return {};
    const QVariantMap asset = m_library->assetById(assetId);
    const QString absPath = asset.value(QStringLiteral("absPath")).toString();
    if (absPath.isEmpty()) return {};
    const QFileInfo fi(absPath);
    QString cleanExt = targetExt.trimmed().toLower();
    if (cleanExt.startsWith(QLatin1Char('.'))) cleanExt.remove(0, 1);
    if (cleanExt.isEmpty()) cleanExt = QStringLiteral("webp");

    // 优先使用素材原始文件名（托管库磁盘文件为内容哈希，严禁将哈希作为另存为默认名）
    const QString displayFileName = asset.value(QStringLiteral("fileName")).toString().trimmed();
    QString stem;
    if (!displayFileName.isEmpty()) {
        const qsizetype dot = displayFileName.lastIndexOf(QLatin1Char('.'));
        stem = AppPaths::sanitizeFileComponent(dot > 0 ? displayFileName.left(dot) : displayFileName);
    }
    if (stem.isEmpty()) {
        stem = fi.completeBaseName().isEmpty() ? QStringLiteral("image") : fi.completeBaseName();
    }
    return QUrl::fromLocalFile(fi.absolutePath() + QLatin1Char('/') + stem + QLatin1Char('.') +
                               cleanExt);
}

void AssetContextController::convertAssetsFormat(const QStringList& assetIds,
                                                 const QVariantMap& options) {
    if (m_engine == nullptr || !m_engine->ready() || assetIds.isEmpty()) return;
    const QString dbPath = currentDbPath();
    const QString cacheRoot = currentCacheRoot();
    if (dbPath.isEmpty() || cacheRoot.isEmpty()) {
        showToast(tr("当前未打开有效素材库"), QStringLiteral("error"));
        return;
    }

    QVariantMap cleanOpts = options;
    const bool wantsOverwrite =
        cleanOpts.value(QStringLiteral("overwriteOriginal")).toBool() ||
        cleanOpts.value(QStringLiteral("mode")).toString().trimmed().compare(
            QStringLiteral("overwrite"), Qt::CaseInsensitive) == 0 ||
        cleanOpts.value(QStringLiteral("saveMode")).toString().trimmed().compare(
            QStringLiteral("overwrite"), Qt::CaseInsensitive) == 0;
    if (const QString msg = tr("当前素材库处于只读模式，禁止覆盖原图转换");
        wantsOverwrite && rejectIfReadOnly(msg)) {
        emit formatConvertCompleted(0, static_cast<int>(assetIds.size()), msg);
        return;
    }
    if (const QString rawOut = cleanOpts.value(QStringLiteral("outputPath")).toString();
        !rawOut.trimmed().isEmpty()) {
        cleanOpts.insert(QStringLiteral("outputPath"), normalizePathOrUrl(rawOut));
    }

    QJsonObject req = QJsonObject::fromVariantMap(cleanOpts);
    req.insert(QStringLiteral("assetIds"), QJsonArray::fromStringList(assetIds));

    const uint64_t epoch = m_library != nullptr ? m_library->libraryEpoch() : 0;
    const auto oldTargets = collectPreviewTargets(assetIds, 32);
    setBusy(true);

    FfiAsync::dispatchOrFail(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_assets_convert_format_async,
        [this, epoch, oldTargets](const FfiCallResult& res) {
            setBusy(false);
            if (!res.isOk()) {
                showToast(res.message, QStringLiteral("error"));
                emit formatConvertCompleted(0, 1, res.message);
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            const int converted = obj.value(QStringLiteral("converted")).toInt();
            const int failed = obj.value(QStringLiteral("failed")).toInt();
            const QString summary = obj.value(QStringLiteral("summary")).toString();

            if (obj.value(QStringLiteral("overwritten")).toBool() &&
                (m_library == nullptr || m_library->libraryEpoch() == epoch)) {
                invalidatePreviews(oldTargets);
                if (m_library != nullptr) m_library->bumpMediaRevisionAndRefresh();
                if (m_organize != nullptr && !m_organize->activeDetailAssetId().isEmpty()) {
                    m_organize->loadAssetDetail(m_organize->activeDetailAssetId());
                }
            }
            if (converted > 0 && failed == 0) {
                showDockNotice(summary);
                showToast(summary, QStringLiteral("ok"));
            } else if (converted > 0) {
                showToast(summary, QStringLiteral("warning"));
            } else {
                showToast(summary.isEmpty() ? tr("格式转换失败") : summary,
                          QStringLiteral("error"));
            }
            emit formatConvertCompleted(converted, failed, summary);
        },
        [this, count = static_cast<int>(assetIds.size())](const FfiCallResult& sub) {
            setBusy(false);
            showToast(sub.message, QStringLiteral("error"));
            emit formatConvertCompleted(0, count, sub.message);
        },
        dbPath.toUtf8().constData(), cacheRoot.toUtf8().constData(),
        JsonUtil::toCompact(req).constData());
}

}  // namespace miaopic
