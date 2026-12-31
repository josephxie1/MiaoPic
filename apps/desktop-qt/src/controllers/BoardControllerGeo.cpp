#include "controllers/BoardController.h"

#include <QDir>
#include <QJsonArray>
#include <QJsonObject>

#include <algorithm>
#include <atomic>
#include <cmath>

#include "controllers/EngineController.h"
#include "controllers/LibraryController.h"
#include "miaopic_ffi.h"

namespace miaopic {

namespace {

constexpr size_t kMaxUndoDepth = 64;
constexpr size_t kMaxUndoNodeSnapshots = 4096;

constexpr char kFracDigits[] =
    "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz";
constexpr int kFracBase = 62;
constexpr int kFracMid = kFracBase / 2;
constexpr qsizetype kFracMaxLen = 64;

int fracDigitIndex(QChar ch) noexcept {
    const ushort u = ch.unicode();
    if (u >= u'0' && u <= u'9') return static_cast<int>(u - u'0');
    if (u >= u'A' && u <= u'Z') return static_cast<int>(u - u'A' + 10);
    if (u >= u'a' && u <= u'z') return static_cast<int>(u - u'a' + 36);
    return -1;
}

bool fracValidKey(const QString& key) noexcept {
    if (key.isEmpty() || key.size() > kFracMaxLen) return false;
    for (const QChar ch : key) {
        if (fracDigitIndex(ch) < 0) return false;
    }
    return true;
}

QString fracBelow(const QString& n) {
    for (qsizetype i = 0; i < n.size(); ++i) {
        const int d = fracDigitIndex(n.at(i));
        if (d < 0) return {};
        if (d > 0) {
            QString out = n.left(i);
            const int half = d / 2;
            out.append(QLatin1Char(kFracDigits[half]));
            if (half == 0 && i + 2 <= kFracMaxLen) out.append(QLatin1Char(kFracDigits[kFracMid]));
            if (out < n) return out;
            out.truncate(i);
            out.append(QLatin1Char(kFracDigits[d - 1]));
            if (out < n) return out;
        }
    }
    return n.size() > 1 ? n.left(n.size() - 1) : QString();
}

QString fracAbove(const QString& p) {
    constexpr int kMaxDigit = kFracBase - 1;
    for (qsizetype i = p.size() - 1; i >= 0; --i) {
        const int d = fracDigitIndex(p.at(i));
        if (d < 0) return {};
        if (d < kMaxDigit) {
            QString out = p.left(i);
            out.append(QLatin1Char(kFracDigits[d + 1]));
            for (qsizetype j = i + 1; j < p.size(); ++j) out.append(QLatin1Char(kFracDigits[1]));
            if (out > p) return out;
        }
    }
    if (p.size() >= kFracMaxLen) return {};
    return p + QLatin1Char(kFracDigits[1]);
}

QString fracMidpoint(const QString& p, const QString& n) {
    qsizetype i = 0;
    while (i < p.size() && i < n.size() && p.at(i) == n.at(i)) ++i;
    if (i >= p.size()) {
        const QString k = fracBelow(n.mid(i));
        if (k.isEmpty()) return {};
        const QString cand = p + k;
        return (cand.size() <= kFracMaxLen && cand > p && cand < n) ? cand : QString();
    }
    if (i >= n.size()) return {};
    const int da = fracDigitIndex(p.at(i));
    const int db = fracDigitIndex(n.at(i));
    if (da < 0 || db < 0 || db <= da) return {};
    if (db >= da + 2) {
        return p.left(i) + QLatin1Char(kFracDigits[(da + db) / 2]);
    }
    const QString pRest = p.mid(i + 1);
    const QString nRest = n.mid(i + 1);
    if (!pRest.isEmpty() && !nRest.isEmpty() && pRest < nRest) {
        const QString inner = fracMidpoint(pRest, nRest);
        if (!inner.isEmpty()) {
            const QString cand = p.left(i + 1) + inner;
            if (cand.size() <= kFracMaxLen && cand > p && cand < n) return cand;
        }
    }
    if (p.size() >= kFracMaxLen) return {};
    const QString cand = p + QLatin1Char(kFracDigits[kFracMid]);
    return (cand > p && cand < n) ? cand : QString();
}

QString fracBetween(const QString& prev, const QString& next) {
    if (prev.isEmpty() && next.isEmpty()) return QString(4, QLatin1Char(kFracDigits[kFracMid]));
    if (prev.isEmpty()) return fracValidKey(next) ? fracBelow(next) : QString();
    if (next.isEmpty()) return fracValidKey(prev) ? fracAbove(prev) : QString();
    if (!fracValidKey(prev) || !fracValidKey(next) || prev >= next) return {};
    return fracMidpoint(prev, next);
}

size_t undoEntrySnapshotCount(const BoardUndoEntry& e) noexcept {
    return static_cast<size_t>(e.beforeNodes.size() + e.afterNodes.size());
}

uint64_t nextBoardPatchSeq() noexcept {
    static std::atomic<uint64_t> s_seq{1};
    return s_seq.fetch_add(1, std::memory_order_relaxed);
}

}  // namespace

QJsonObject BoardController::buildDirtyPatchJson(uint64_t patchSeq) const {
    QJsonObject patch{{QStringLiteral("patchSeq"), static_cast<qint64>(patchSeq)}};
    if (m_dirty.viewport) {
        patch.insert(QStringLiteral("viewport"),
                     QJsonObject{{QStringLiteral("x"), m_vpX},
                                 {QStringLiteral("y"), m_vpY},
                                 {QStringLiteral("zoom"), m_vpZoom}});
    }
    if (m_dirty.bg) patch.insert(QStringLiteral("bgStyle"), m_bgStyle);

    QJsonArray upserts;
    for (const QString& id : m_dirty.upserts) {
        const int idx = findNodeIndex(id);
        if (idx < 0) continue;
        const BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
        upserts.append(QJsonObject{
            {QStringLiteral("id"), n.id},
            {QStringLiteral("parentId"), JsonUtil::nullableString(n.parentId)},
            {QStringLiteral("nodeType"), n.nodeType},
            {QStringLiteral("assetId"), JsonUtil::nullableString(n.assetId)},
            {QStringLiteral("x"), n.x},
            {QStringLiteral("y"), n.y},
            {QStringLiteral("width"), n.width},
            {QStringLiteral("height"), n.height},
            {QStringLiteral("rotation"), n.rotation},
            {QStringLiteral("zIndex"), n.zIndex},
            {QStringLiteral("propsJson"), n.propsJson},
        });
    }
    patch.insert(QStringLiteral("upserts"), upserts);

    QJsonArray delArr;
    for (const QString& id : m_dirty.deletes) delArr.append(id);
    patch.insert(QStringLiteral("deleteIds"), delArr);
    return patch;
}

void BoardController::flushDirtyPatch() {
    m_dirtyFlushTimer.stop();
    if (!m_boardOpen || m_boardId.isEmpty() || m_dirty.isEmpty()) return;
    if (m_patchInFlight && m_patchBoardId == m_boardId) {
        m_patchPending = true;
        return;
    }
    if (!ensureWritable(QStringLiteral("commitPatch"))) return;

    const QString targetDb =
        !m_boardDbPath.isEmpty() ? m_boardDbPath : m_libraryCtrl->currentDbPath();
    if (targetDb.isEmpty()) return;

    const uint64_t pseq = nextBoardPatchSeq();
    const QJsonObject patch = buildDirtyPatchJson(pseq);
    BoardDirtySet sent = std::exchange(m_dirty, BoardDirtySet{});

    const QString bid = m_boardId;
    const uint64_t epoch = m_boardLibraryEpoch;
    m_patchSeq = pseq;
    m_patchInFlight = true;
    m_patchBoardId = bid;
    m_inFlightDirty = sent;

    FfiAsync::dispatchOrFail(
        m_engineCtrl->engineHandle(), m_engineCtrl->dispatcher(), this,
        miaopic_board_commit_patch_async,
        [this, bid, epoch, pseq, nodeCountMayChange = sent.nodeCount](const FfiCallResult& res) {
            if (pseq != m_patchSeq) return;
            m_patchInFlight = false;
            BoardDirtySet settled = std::exchange(m_inFlightDirty, BoardDirtySet{});
            if (!res.isOk()) {
                // 落盘失败（如 SQLITE_BUSY）绝不静默丢弃脏补丁：合并回 m_dirty 并做有限退避重试
                if (m_boardOpen && m_boardId == bid && m_boardLibraryEpoch == epoch) {
                    m_dirty.mergeOlder(settled);
                    if (m_patchRetryCount < 3) {
                        ++m_patchRetryCount;
                        m_dirtyFlushTimer.start(350 * m_patchRetryCount);
                    }
                }
                showToast(tr("保存白板变更失败：") + res.message, QStringLiteral("error"));
                emit patchCommitted(bid, false);
                return;
            }
            m_patchRetryCount = 0;
            if (nodeCountMayChange && m_libraryCtrl != nullptr &&
                m_libraryCtrl->libraryEpoch() == epoch) {
                m_libraryCtrl->notifyDataMutated();
            }
            emit patchCommitted(bid, true);
            if (m_boardOpen && m_boardId == bid && m_boardLibraryEpoch == epoch &&
                (m_patchPending || !m_dirty.isEmpty())) {
                m_patchPending = false;
                flushDirtyPatch();
            }
        },
        [this, bid, pseq, sent = std::move(sent)](const FfiCallResult& sub) {
            if (pseq == m_patchSeq) {
                m_patchInFlight = false;
                m_inFlightDirty.clear();
            }
            if (m_boardOpen && m_boardId == bid) m_dirty.mergeOlder(sent);
            qWarning("BoardController::flushDirtyPatch submit failed for board %s: %s",
                     qPrintable(bid), qPrintable(sub.message));
            showToast(tr("保存白板变更失败：") + sub.message, QStringLiteral("error"));
            emit patchCommitted(bid, false);
        },
        targetDb.toUtf8().constData(), bid.toUtf8().constData(),
        JsonUtil::toCompact(patch).constData());
}

void BoardController::flushDirtyPatchSync() {
    m_dirtyFlushTimer.stop();
    if (!m_boardOpen || m_boardId.isEmpty()) return;

    // 无重入同步落盘（严禁 processEvents）：若存在在途异步提交，合并脏集合并推进单调 patchSeq
    if (m_patchInFlight && m_patchBoardId == m_boardId) {
        m_dirty.mergeOlder(m_inFlightDirty);
        m_patchSeq = nextBoardPatchSeq();
        m_patchInFlight = false;
        m_inFlightDirty.clear();
    }
    if (m_dirty.isEmpty()) return;

    const QString targetDb =
        !m_boardDbPath.isEmpty()
            ? m_boardDbPath
            : (m_libraryCtrl != nullptr ? m_libraryCtrl->currentDbPath() : QString());
    if (targetDb.isEmpty()) return;
    if (m_libraryCtrl != nullptr) {
        if (m_libraryCtrl->libraryEpoch() != m_boardLibraryEpoch) {
            // 旧库锁已在切库成功时移交新库（开库前已通过 libraryFlushBeforeSwitchRequested 刷盘），丢弃残余脏标记避免无锁写旧库
            m_dirty.clear();
            m_patchPending = false;
            return;
        }
        if (m_libraryCtrl->readOnly()) {
            return;
        }
    }

    const uint64_t syncSeq = nextBoardPatchSeq();
    m_patchSeq = syncSeq;
    const QJsonObject patch = buildDirtyPatchJson(syncSeq);
    const bool nodeCountMayChange = m_dirty.nodeCount;

    const FfiCallResult res = FfiCallResult::takeRaw(miaopic_board_commit_patch_sync(
        targetDb.toUtf8().constData(), m_boardId.toUtf8().constData(),
        JsonUtil::toCompact(patch).constData()));
    if (res.isOk()) {
        m_dirty.clear();
        m_patchPending = false;
        if (nodeCountMayChange && m_libraryCtrl != nullptr &&
            m_libraryCtrl->libraryEpoch() == m_boardLibraryEpoch) {
            m_libraryCtrl->notifyDataMutated();
        }
        emit patchCommitted(m_boardId, true);
    } else {
        // 同步落盘失败时保留 m_dirty 不清空，避免静默丢弃白板变更
        qWarning("BoardController::flushDirtyPatchSync failed for board %s: %s",
                 qPrintable(m_boardId), qPrintable(res.message));
        showToast(tr("保存白板变更失败：") + res.message, QStringLiteral("error"));
        emit patchCommitted(m_boardId, false);
    }
}

QStringList BoardController::filterUnlockedSelected(int* outLockedCount) const {
    QStringList unlocked;
    unlocked.reserve(m_selectedIds.size());
    int lockedCount = 0;
    for (const QString& id : m_selectedIds) {
        if (findNodeIndex(id) < 0) continue;
        if (isNodeEffectivelyLocked(id)) {
            ++lockedCount;
            continue;
        }
        unlocked.append(id);
    }
    if (outLockedCount != nullptr) *outLockedCount = lockedCount;
    return unlocked;
}

QJsonObject BoardController::buildGeoNodesPayload(const QString& op, const QString& mode,
                                                  const QStringList& selectedIds) const {
    QJsonArray arr;
    for (const BoardNodeItemData& n : m_nodes) {
        QJsonObject o{
            {QStringLiteral("id"), n.id},
            {QStringLiteral("parentId"), JsonUtil::nullableString(n.parentId)},
            {QStringLiteral("x"), n.x},
            {QStringLiteral("y"), n.y},
            {QStringLiteral("width"), n.width},
            {QStringLiteral("height"), n.height},
            {QStringLiteral("zIndex"), n.zIndex},
        };
        if (n.naturalWidth > 0.0 && n.naturalHeight > 0.0) {
            o.insert(QStringLiteral("naturalWidth"), n.naturalWidth);
            o.insert(QStringLiteral("naturalHeight"), n.naturalHeight);
        }
        arr.append(o);
    }
    return {
        {QStringLiteral("op"), op},
        {QStringLiteral("mode"), mode},
        {QStringLiteral("selectedIds"), QJsonArray::fromStringList(selectedIds)},
        {QStringLiteral("nodes"), arr},
    };
}

template <typename ApplyFn>
void BoardController::applyGeoOp(const QJsonObject& req, const QString& errPrefix,
                                 ApplyFn&& applyFn) {
    const FfiCallResult res =
        FfiCallResult::takeRaw(miaopic_board_geometry_op(JsonUtil::toCompact(req).constData()));
    if (!res.isOk()) {
        if (!errPrefix.isEmpty()) showToast(errPrefix + res.message, QStringLiteral("error"));
        return;
    }
    const QJsonArray updates =
        JsonUtil::parseObject(res.payloadJsonUtf8).value(QStringLiteral("updates")).toArray();
    if (updates.isEmpty()) return;

    BoardUndoEntry u;
    for (const QJsonValue& v : updates) {
        const QJsonObject o = v.toObject();
        const int idx = findNodeIndex(o.value(QStringLiteral("id")).toString());
        if (idx < 0) continue;
        BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
        if (isNodeEffectivelyLocked(n.id)) continue;
        u.beforeNodes.insert(n.id, n);
        applyFn(n, o);
        u.afterNodes.insert(n.id, n);
        markDirtyUpsert(n.id);
    }
    if (u.afterNodes.isEmpty()) return;
    pushUndo(std::move(u));
    rebuildNodesVariant();
    flushDirtyPatch();
}

void BoardController::alignSelected(const QString& mode) {
    if (!m_boardOpen || m_selectedIds.size() < 2 || !ensureWritable(QStringLiteral("align"))) return;
    int lockedCount = 0;
    const QStringList unlockedIds = filterUnlockedSelected(&lockedCount);
    if (unlockedIds.size() < 2) {
        if (lockedCount > 0) {
            showToast(tr("所选节点已锁定，无法对齐"), QStringLiteral("info"));
        }
        return;
    }
    applyGeoOp(buildGeoNodesPayload(QStringLiteral("align"), mode, unlockedIds),
               tr("对齐失败："), [](BoardNodeItemData& n, const QJsonObject& o) {
                   n.x = o.value(QStringLiteral("x")).toDouble(n.x);
                   n.y = o.value(QStringLiteral("y")).toDouble(n.y);
               });
}

void BoardController::normalizeSelected(const QString& mode, double targetValue) {
    if (!m_boardOpen || m_selectedIds.isEmpty() || !ensureWritable(QStringLiteral("normalize"))) {
        return;
    }
    int lockedCount = 0;
    const QStringList unlockedIds = filterUnlockedSelected(&lockedCount);
    if (unlockedIds.isEmpty()) {
        if (lockedCount > 0) {
            showToast(tr("所选节点已锁定，无法规格化"), QStringLiteral("info"));
        }
        return;
    }
    QJsonObject req = buildGeoNodesPayload(QStringLiteral("normalize"), mode, unlockedIds);
    if (targetValue > 0.0) req.insert(QStringLiteral("targetValue"), targetValue);
    applyGeoOp(req, tr("规格化失败："), [](BoardNodeItemData& n, const QJsonObject& o) {
        n.width = std::max(24.0, o.value(QStringLiteral("width")).toDouble(n.width));
        n.height = std::max(24.0, o.value(QStringLiteral("height")).toDouble(n.height));
    });
}

bool BoardController::reparentNodeInternal(const QString& nodeId, const QString& newParentId,
                                           bool recordUndoAndFlush, bool notifyLocked,
                                           bool deferRebuild) {
    if (!m_boardOpen || nodeId.isEmpty() || !ensureWritable(QStringLiteral("reparent"))) {
        return false;
    }
    const int idx = findNodeIndex(nodeId);
    if (idx < 0) return false;
    if (isNodeEffectivelyLocked(nodeId) ||
        (!newParentId.isEmpty() && isNodeEffectivelyLocked(newParentId))) {
        if (notifyLocked) {
            showToast(tr("节点或目标小画板已锁定，无法更改父级"), QStringLiteral("info"));
        }
        return false;
    }

    if (!newParentId.isEmpty()) {
        if (newParentId == nodeId) return false;
        QSet<QString> visited;
        for (QString cur = newParentId; !cur.isEmpty();) {
            if (cur == nodeId || visited.contains(cur)) return false;
            visited.insert(cur);
            const int pIdx = findNodeIndex(cur);
            if (pIdx < 0) return false;
            cur = m_nodes[static_cast<size_t>(pIdx)].parentId;
        }
    }

    const QPointF wPos = computeWorldPos(nodeId);
    const QPointF parentW =
        newParentId.isEmpty() ? QPointF(0.0, 0.0) : computeWorldPos(newParentId);
    const double nextX = wPos.x() - parentW.x();
    const double nextY = wPos.y() - parentW.y();

    BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
    const BoardNodeItemData before = n;
    if (n.parentId == newParentId && std::abs(n.x - nextX) <= 1e-4 &&
        std::abs(n.y - nextY) <= 1e-4) {
        return false;
    }
    n.parentId = newParentId;
    n.x = nextX;
    n.y = nextY;
    markDirtyUpsert(n.id);
    if (recordUndoAndFlush) {
        BoardUndoEntry u;
        u.beforeNodes.insert(n.id, before);
        u.afterNodes.insert(n.id, n);
        pushUndo(std::move(u));
    }
    if (!deferRebuild) rebuildNodesVariant();
    if (recordUndoAndFlush) flushDirtyPatch();
    return true;
}

void BoardController::reparentNode(const QString& nodeId, const QString& newParentId) {
    (void)reparentNodeInternal(nodeId, newParentId, true, true);
}

void BoardController::autoArrangeSelected(const QString& mode, double gap) {
    if (!m_boardOpen || m_selectedIds.size() < 2 || !ensureWritable(QStringLiteral("arrange"))) {
        return;
    }
    int lockedCount = 0;
    const QStringList unlockedIds = filterUnlockedSelected(&lockedCount);
    if (unlockedIds.size() < 2) {
        if (lockedCount > 0) {
            showToast(tr("所选节点已锁定，无法自动排列"), QStringLiteral("info"));
        }
        return;
    }
    QJsonObject req = buildGeoNodesPayload(QStringLiteral("arrange"), mode, unlockedIds);
    if (gap >= 0.0) req.insert(QStringLiteral("targetValue"), gap);
    applyGeoOp(req, tr("自动排列失败："),
               [](BoardNodeItemData& n, const QJsonObject& o) {
                   n.x = o.value(QStringLiteral("x")).toDouble(n.x);
                   n.y = o.value(QStringLiteral("y")).toDouble(n.y);
               });
}

QJsonObject BoardController::buildZOrderPayload(const QString& mode,
                                                const QStringList& selectedLayerIds,
                                                bool framesLayer) const {
    QJsonArray arr;
    for (const BoardNodeItemData& n : m_nodes) {
        const bool isFrame = (n.nodeType == QStringLiteral("frame"));
        if (isFrame != framesLayer) continue;
        arr.append(QJsonObject{
            {QStringLiteral("id"), n.id},
            {QStringLiteral("parentId"), JsonUtil::nullableString(n.parentId)},
            {QStringLiteral("x"), n.x},
            {QStringLiteral("y"), n.y},
            {QStringLiteral("width"), n.width},
            {QStringLiteral("height"), n.height},
            {QStringLiteral("zIndex"), n.zIndex},
        });
    }
    return {
        {QStringLiteral("op"), QStringLiteral("zorder")},
        {QStringLiteral("mode"), mode},
        {QStringLiteral("selectedIds"), QJsonArray::fromStringList(selectedLayerIds)},
        {QStringLiteral("nodes"), arr},
    };
}

void BoardController::reorderSelectedLayer(const QString& mode) {
    if (!m_boardOpen || m_selectedIds.isEmpty() || !ensureWritable(QStringLiteral("zorder"))) {
        return;
    }
    QStringList frameSel;
    QStringList contentSel;
    int lockedSkipped = 0;
    for (const QString& id : m_selectedIds) {
        const int idx = findNodeIndex(id);
        if (idx < 0) continue;
        if (isNodeEffectivelyLocked(id)) {
            ++lockedSkipped;
            continue;
        }
        if (m_nodes[static_cast<size_t>(idx)].nodeType == QStringLiteral("frame")) {
            frameSel.append(id);
        } else {
            contentSel.append(id);
        }
    }
    if (frameSel.isEmpty() && contentSel.isEmpty()) {
        if (lockedSkipped > 0) {
            showToast(tr("所选节点已锁定，无法调整层级"), QStringLiteral("info"));
        }
        return;
    }

    BoardUndoEntry u;
    auto runLayer = [&](const QStringList& sel, bool isFrames) {
        if (sel.isEmpty()) return;
        const bool batch = (sel.size() > 1) &&
                           (mode == QStringLiteral("front") || mode == QStringLiteral("back"));
        const QString effMode =
            batch ? (mode == QStringLiteral("front") ? QStringLiteral("batch_front")
                                                     : QStringLiteral("batch_back"))
                  : mode;
        if (batch) {
            QJsonObject req = buildZOrderPayload(effMode, sel, isFrames);
            const FfiCallResult res = FfiCallResult::takeRaw(
                miaopic_board_geometry_op(JsonUtil::toCompact(req).constData()));
            if (!res.isOk()) return;
            const QJsonArray updates =
                JsonUtil::parseObject(res.payloadJsonUtf8).value(QStringLiteral("updates")).toArray();
            for (const QJsonValue& v : updates) {
                const QJsonObject o = v.toObject();
                const int idx = findNodeIndex(o.value(QStringLiteral("id")).toString());
                if (idx < 0) continue;
                BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
                if (isNodeEffectivelyLocked(n.id)) continue;
                const QString nextZ = o.value(QStringLiteral("zIndex")).toString(n.zIndex);
                if (nextZ == n.zIndex) continue;
                if (!u.beforeNodes.contains(n.id)) u.beforeNodes.insert(n.id, n);
                n.zIndex = nextZ;
                u.afterNodes.insert(n.id, n);
                markDirtyUpsert(n.id);
            }
            return;
        }
        // 多选/单选上移或下移一层：先在本地单次 O(N log N) 计算全部 Base62 分数索引中值（零 FFI 往返），
        // 仅在键空间耗尽需全层重编号时回退 Rust `miaopic_board_geometry_op`
        if (mode == QStringLiteral("up") || mode == QStringLiteral("down")) {
            struct LayerSlot {
                int nodeIdx = -1;
                QString z;
                bool selected = false;
                bool changed = false;
            };
            const QSet<QString> selSet(sel.cbegin(), sel.cend());
            QVector<LayerSlot> slotsVec;
            slotsVec.reserve(static_cast<qsizetype>(m_nodes.size()));
            for (size_t i = 0; i < m_nodes.size(); ++i) {
                const BoardNodeItemData& n = m_nodes[i];
                if ((n.nodeType == QStringLiteral("frame")) != isFrames) continue;
                slotsVec.append(
                    LayerSlot{static_cast<int>(i), n.zIndex, selSet.contains(n.id), false});
            }
            std::sort(slotsVec.begin(), slotsVec.end(),
                      [&](const LayerSlot& a, const LayerSlot& b) {
                          if (a.z != b.z) return a.z < b.z;
                          return m_nodes[static_cast<size_t>(a.nodeIdx)].id <
                                 m_nodes[static_cast<size_t>(b.nodeIdx)].id;
                      });
            const qsizetype m = slotsVec.size();
            bool localOk = true;
            bool anyMoved = false;
            if (mode == QStringLiteral("up")) {
                for (qsizetype pos = m - 2; pos >= 0; --pos) {
                    if (!slotsVec[pos].selected || slotsVec[pos + 1].selected) continue;
                    std::swap(slotsVec[pos], slotsVec[pos + 1]);
                    const QString prevZ = slotsVec[pos].z;
                    const QString nextZ = (pos + 2 < m) ? slotsVec[pos + 2].z : QString();
                    const QString midZ = fracBetween(prevZ, nextZ);
                    if (midZ.isEmpty()) {
                        localOk = false;
                        break;
                    }
                    slotsVec[pos + 1].z = midZ;
                    slotsVec[pos + 1].changed = true;
                    anyMoved = true;
                }
            } else {
                for (qsizetype pos = 1; pos < m; ++pos) {
                    if (!slotsVec[pos].selected || slotsVec[pos - 1].selected) continue;
                    std::swap(slotsVec[pos], slotsVec[pos - 1]);
                    const QString prevZ = (pos - 2 >= 0) ? slotsVec[pos - 2].z : QString();
                    const QString nextZ = slotsVec[pos].z;
                    const QString midZ = fracBetween(prevZ, nextZ);
                    if (midZ.isEmpty()) {
                        localOk = false;
                        break;
                    }
                    slotsVec[pos - 1].z = midZ;
                    slotsVec[pos - 1].changed = true;
                    anyMoved = true;
                }
            }
            if (localOk) {
                if (anyMoved) {
                    for (const LayerSlot& sl : slotsVec) {
                        if (!sl.changed) continue;
                        BoardNodeItemData& n = m_nodes[static_cast<size_t>(sl.nodeIdx)];
                        if (n.zIndex == sl.z) continue;
                        if (!u.beforeNodes.contains(n.id)) u.beforeNodes.insert(n.id, n);
                        n.zIndex = sl.z;
                        u.afterNodes.insert(n.id, n);
                        markDirtyUpsert(n.id);
                    }
                }
                return;
            }
        }
        // 回退路径：分数索引耗尽需要重排，交由 Rust 权威重编号
        QStringList orderedSel = sel;
        if (orderedSel.size() > 1) {
            const bool descending = (mode == QStringLiteral("up"));
            std::sort(orderedSel.begin(), orderedSel.end(), [&](const QString& a, const QString& b) {
                const int ia = findNodeIndex(a);
                const int ib = findNodeIndex(b);
                const QString za = ia >= 0 ? m_nodes[static_cast<size_t>(ia)].zIndex : QString();
                const QString zb = ib >= 0 ? m_nodes[static_cast<size_t>(ib)].zIndex : QString();
                return descending ? (za > zb) : (za < zb);
            });
        }
        for (const QString& targetId : orderedSel) {
            QJsonObject req = buildZOrderPayload(effMode, {targetId}, isFrames);
            req.insert(QStringLiteral("targetId"), targetId);
            const FfiCallResult res = FfiCallResult::takeRaw(
                miaopic_board_geometry_op(JsonUtil::toCompact(req).constData()));
            if (!res.isOk()) continue;
            const QJsonArray updates =
                JsonUtil::parseObject(res.payloadJsonUtf8).value(QStringLiteral("updates")).toArray();
            for (const QJsonValue& v : updates) {
                const QJsonObject o = v.toObject();
                const int idx = findNodeIndex(o.value(QStringLiteral("id")).toString());
                if (idx < 0) continue;
                BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
                if (isNodeEffectivelyLocked(n.id)) continue;
                const QString nextZ = o.value(QStringLiteral("zIndex")).toString(n.zIndex);
                if (nextZ == n.zIndex) continue;
                if (!u.beforeNodes.contains(n.id)) u.beforeNodes.insert(n.id, n);
                n.zIndex = nextZ;
                u.afterNodes.insert(n.id, n);
                markDirtyUpsert(n.id);
            }
        }
    };

    runLayer(contentSel, false);
    runLayer(frameSel, true);
    if (!u.afterNodes.isEmpty()) {
        pushUndo(std::move(u));
        rebuildNodesVariant();
        flushDirtyPatch();
    }
}

void BoardController::bringSelectedToFront() {
    reorderSelectedLayer(QStringLiteral("front"));
}

void BoardController::bringSelectedForward() {
    reorderSelectedLayer(QStringLiteral("up"));
}

void BoardController::sendSelectedBackward() {
    reorderSelectedLayer(QStringLiteral("down"));
}

void BoardController::sendSelectedToBack() {
    reorderSelectedLayer(QStringLiteral("back"));
}

void BoardController::pushUndo(BoardUndoEntry entry) {
    m_undoStack.push_back(std::move(entry));
    size_t totalSnapshots = 0;
    for (const BoardUndoEntry& e : m_undoStack) totalSnapshots += undoEntrySnapshotCount(e);
    while (m_undoStack.size() > 1 &&
           (m_undoStack.size() > kMaxUndoDepth || totalSnapshots > kMaxUndoNodeSnapshots)) {
        totalSnapshots -= undoEntrySnapshotCount(m_undoStack.front());
        m_undoStack.erase(m_undoStack.begin());
    }
    m_redoStack.clear();
    emit historyChanged();
}

void BoardController::applyUndoEntry(const BoardUndoEntry& entry, bool isUndo) {
    const QStringList& toDelete = isUndo ? entry.addedIds : entry.deletedIds;
    const QHash<QString, BoardNodeItemData>& toRestore =
        isUndo ? entry.beforeNodes : entry.afterNodes;

    const QSet<QString> delSet(toDelete.begin(), toDelete.end());
    const size_t prevCount = m_nodes.size();
    std::erase_if(m_nodes, [&](const BoardNodeItemData& n) { return delSet.contains(n.id); });
    if (m_nodes.size() != prevCount) m_dirty.nodeCount = true;
    rebuildNodeIndex();
    for (const QString& id : toDelete) {
        m_dirty.upserts.remove(id);
        m_dirty.deletes.insert(id);
    }
    for (auto it = toRestore.cbegin(); it != toRestore.cend(); ++it) {
        if (const int idx = findNodeIndex(it.key()); idx >= 0) {
            m_nodes[static_cast<size_t>(idx)] = it.value();
        } else {
            m_nodeIndexById.insert(it.key(), static_cast<int>(m_nodes.size()));
            m_nodes.push_back(it.value());
            m_dirty.nodeCount = true;
        }
        markDirtyUpsert(it.key());
    }
    if (!delSet.isEmpty() && !m_selectedIds.isEmpty()) {
        const qsizetype oldSelCount = m_selectedIds.size();
        m_selectedIds.erase(
            std::remove_if(m_selectedIds.begin(), m_selectedIds.end(),
                           [&](const QString& id) { return delSet.contains(id); }),
            m_selectedIds.end());
        if (m_selectedIds.size() != oldSelCount) emit selectionChanged();
    }
    rebuildNodesVariant();
    flushDirtyPatch();
}

void BoardController::stepHistory(bool isUndo) {
    // 撤销/重做前先提交在途的拖拽或样式编辑，避免丢失当前交互或污染撤销栈
    if (!m_transformBefore.isEmpty()) finishTransform(false);
    if (!m_styleBefore.isEmpty()) commitStyleEdit();
    auto& src = isUndo ? m_undoStack : m_redoStack;
    auto& dst = isUndo ? m_redoStack : m_undoStack;
    if (src.empty() || !ensureWritable(isUndo ? QStringLiteral("undo") : QStringLiteral("redo"))) {
        return;
    }
    BoardUndoEntry entry = std::move(src.back());
    src.pop_back();
    applyUndoEntry(entry, isUndo);
    dst.push_back(std::move(entry));
    emit historyChanged();
}

void BoardController::exportMboard(const QString& outputPathOrUrl, bool includeOriginals) {
    if (!m_boardOpen || m_engineCtrl == nullptr || !m_engineCtrl->engineHandle().isValid() ||
        m_libraryCtrl == nullptr) {
        return;
    }
    flushDirtyPatchSync();
    QString localPath = AppPaths::toCleanLocalPath(outputPathOrUrl);
    if (localPath.isEmpty()) return;
    if (!localPath.endsWith(QStringLiteral(".mboard"), Qt::CaseInsensitive)) {
        localPath += QStringLiteral(".mboard");
    }
    const QString targetDb =
        !m_boardDbPath.isEmpty() ? m_boardDbPath : m_libraryCtrl->currentDbPath();

    FfiAsync::dispatchJson(
        m_engineCtrl->engineHandle(), m_engineCtrl->dispatcher(), this,
        miaopic_board_export_mboard_async, []() { return true; },
        [this, localPath](const QJsonObject& o) {
            const QString msg = tr("已导出 .mboard（%n 节点，打包 %1 张原图）", nullptr,
                                   o.value(QStringLiteral("nodeCount")).toInt())
                                    .arg(o.value(QStringLiteral("bundledAssets")).toInt());
            showToast(msg, QStringLiteral("ok"));
            emit exportCompleted(true, o.value(QStringLiteral("outputPath")).toString(localPath),
                                 msg);
        },
        [this, localPath](const FfiCallResult& res) {
            showToast(tr("导出 .mboard 失败：") + res.message, QStringLiteral("error"));
            emit exportCompleted(false, localPath, res.message);
        },
        targetDb.toUtf8().constData(), m_boardId.toUtf8().constData(),
        QDir::cleanPath(localPath).toUtf8().constData(), includeOriginals);
}

void BoardController::checkAssetBoardReferences(const QStringList& assetIds) {
    const uint64_t refSeq = ++m_reverseRefSeq;
    clearReverseRefBoards();
    if (assetIds.isEmpty() || m_engineCtrl == nullptr || !m_engineCtrl->engineHandle().isValid() ||
        m_libraryCtrl == nullptr || !m_libraryCtrl->libraryOpen()) {
        return;
    }
    const uint64_t epoch = m_libraryCtrl->libraryEpoch();
    FfiAsync::dispatchJson(
        m_engineCtrl->engineHandle(), m_engineCtrl->dispatcher(), this,
        miaopic_board_referenced_for_assets_async,
        [this, refSeq, epoch]() {
            return refSeq == m_reverseRefSeq && m_libraryCtrl != nullptr &&
                   m_libraryCtrl->libraryEpoch() == epoch;
        },
        [this](const QJsonObject& obj) {
            m_reverseRefBoards =
                JsonUtil::toVariantMapList(obj.value(QStringLiteral("boards")).toArray());
            emit reverseRefChanged();
        },
        [](const FfiCallResult&) {}, m_libraryCtrl->currentDbPath().toUtf8().constData(),
        JsonUtil::toCompact(QJsonArray::fromStringList(assetIds)).constData());
}

void BoardController::reloadBoardFromExternalMutation(const QString& boardId) {
    if (!m_boardOpen || boardId.isEmpty() || m_boardId != boardId) return;
    // 外部 AI / MCP 已直接变更或删除数据库中的该白板：停止本地防抖并丢弃可能反向覆写或复活已删节点的陈旧脏集合
    m_dirtyFlushTimer.stop();
    m_dirty.clear();
    m_inFlightDirty.clear();
    m_patchPending = false;
    if (m_patchInFlight && m_patchBoardId == boardId) {
        m_patchSeq = nextBoardPatchSeq();
        m_patchInFlight = false;
    }
    m_transformBefore.clear();
    m_styleBefore.clear();
    openBoard(boardId);
}

void BoardController::onAssetsPermanentlyRemoved(const QStringList& assetIds) {
    QSet<QString> removedSet(assetIds.cbegin(), assetIds.cend());
    removedSet.remove(QString());
    if (removedSet.isEmpty()) return;

    auto scrubNode = [&removedSet](BoardNodeItemData& n) -> bool {
        if (!n.assetId.isEmpty() && removedSet.contains(n.assetId)) {
            n.assetId.clear();
            n.assetAbsPath.clear();
            n.assetFileHash.clear();
            n.assetOffline = false;
            n.assetTrashed = false;
            return true;
        }
        return false;
    };

    for (BoardNodeItemData& n : m_nodeClipboard) {
        scrubNode(n);
    }

    if (!m_boardOpen) return;

    bool anyActiveNodeChanged = false;
    for (BoardNodeItemData& n : m_nodes) {
        if (scrubNode(n)) {
            anyActiveNodeChanged = true;
        }
    }
    for (auto it = m_transformBefore.begin(); it != m_transformBefore.end(); ++it) {
        scrubNode(it.value());
    }
    for (auto it = m_styleBefore.begin(); it != m_styleBefore.end(); ++it) {
        scrubNode(it.value());
    }
    for (BoardUndoEntry& entry : m_undoStack) {
        for (auto it = entry.beforeNodes.begin(); it != entry.beforeNodes.end(); ++it) {
            scrubNode(it.value());
        }
        for (auto it = entry.afterNodes.begin(); it != entry.afterNodes.end(); ++it) {
            scrubNode(it.value());
        }
    }
    for (BoardUndoEntry& entry : m_redoStack) {
        for (auto it = entry.beforeNodes.begin(); it != entry.beforeNodes.end(); ++it) {
            scrubNode(it.value());
        }
        for (auto it = entry.afterNodes.begin(); it != entry.afterNodes.end(); ++it) {
            scrubNode(it.value());
        }
    }

    if (anyActiveNodeChanged) {
        rebuildNodesVariant();
        emit activeImageStateChanged();
        if (!m_selectedIds.isEmpty()) {
            emit selectionChanged();
        }
    }
}

void BoardController::clearReverseRefBoards() {
    if (m_reverseRefBoards.isEmpty()) return;
    m_reverseRefBoards.clear();
    emit reverseRefChanged();
}

}  // namespace miaopic
