#include "controllers/BoardController.h"

#include <QFileInfo>
#include <QJsonObject>
#include <QPair>
#include <QVector>

#include <algorithm>
#include <cmath>

#include "controllers/EngineController.h"
#include "controllers/LibraryController.h"
#include "miaopic_ffi.h"
#include "providers/MediaRegistry.h"

namespace miaopic {

QString BoardController::currentMaxZ() const {
    QString maxZ;
    for (const BoardNodeItemData& n : m_nodes) {
        if (n.zIndex > maxZ) maxZ = n.zIndex;
    }
    return maxZ;
}

QString BoardController::nextFractionalZAfter(const QString& prevZ) {
    static constexpr char kDigits[] =
        "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz";
    static constexpr int kBase = 62;
    static constexpr int kMaxDigit = kBase - 1;
    static constexpr int kMidDigit = kBase / 2;  // 'V'
    static constexpr qsizetype kInitialLen = 4;
    static constexpr qsizetype kMaxLen = 64;

    auto digitIndex = [](QChar ch) noexcept -> int {
        const ushort u = ch.unicode();
        if (u >= u'0' && u <= u'9') return static_cast<int>(u - u'0');
        if (u >= u'A' && u <= u'Z') return static_cast<int>(u - u'A' + 10);
        if (u >= u'a' && u <= u'z') return static_cast<int>(u - u'a' + 36);
        return -1;
    };

    if (prevZ.isEmpty()) {
        return QString(kInitialLen, QLatin1Char(kDigits[kMidDigit]));
    }
    if (prevZ.size() > kMaxLen) return {};
    for (const QChar ch : prevZ) {
        if (digitIndex(ch) < 0) return {};
    }
    for (qsizetype i = prevZ.size() - 1; i >= 0; --i) {
        const int d = digitIndex(prevZ.at(i));
        if (d < kMaxDigit) {
            QString out = prevZ.left(i);
            out.append(QLatin1Char(kDigits[(d + kMaxDigit) / 2]));
            if (out > prevZ) return out;
            out.chop(1);
            out.append(QLatin1Char(kDigits[kMaxDigit]));
            if (out > prevZ) return out;
        }
    }
    if (prevZ.size() < kMaxLen) {
        return prevZ + QLatin1Char(kDigits[kMidDigit]);
    }
    return {};
}

QString BoardController::nextLocalTopZ() const {
    const QString maxZ = currentMaxZ();
    if (const QString local = nextFractionalZAfter(maxZ); !local.isEmpty()) {
        return local;
    }
    const QJsonObject req{{QStringLiteral("op"), QStringLiteral("next_top_z")},
                          {QStringLiteral("mode"), maxZ}};
    const FfiCallResult res =
        FfiCallResult::takeRaw(miaopic_board_geometry_op(JsonUtil::toCompact(req).constData()));
    if (res.isOk()) {
        const QString z =
            JsonUtil::parseObject(res.payloadJsonUtf8).value(QStringLiteral("zIndex")).toString();
        if (!z.isEmpty()) return z;
    }
    return maxZ.isEmpty() ? QStringLiteral("VVVV") : (maxZ + QStringLiteral("V"));
}

QString BoardController::addSimpleNode(const QString& nodeType, const QString& propKey,
                                       const QString& propVal, double worldX, double worldY,
                                       double minW, double minH, double width, double height) {
    if (!m_boardOpen || !ensureWritable(nodeType)) return {};
    BoardNodeItemData n;
    n.id = makeNodeId();
    n.nodeType = nodeType;
    n.x = worldX;
    n.y = worldY;
    n.width = std::max(minW, width);
    n.height = std::max(minH, height);
    n.zIndex = nextLocalTopZ();
    n.propsJson = JsonUtil::toCompactString(QJsonObject{{propKey, propVal}});
    n.syncPropsCache();

    BoardUndoEntry u;
    u.addedIds.append(n.id);
    u.afterNodes.insert(n.id, n);
    m_nodeIndexById.insert(n.id, static_cast<int>(m_nodes.size()));
    m_nodes.push_back(n);
    m_dirty.nodeCount = true;
    markDirtyUpsert(n.id);
    pushUndo(std::move(u));
    m_selectedIds = {n.id};
    rebuildNodesVariant();
    emit selectionChanged();
    flushDirtyPatch();
    return n.id;
}

QString BoardController::addFrameNode(const QString& title, double worldX, double worldY,
                                      double width, double height) {
    //: 白板里 Frame 分组容器的默认标题
    const QString label = title.trimmed().isEmpty() ? tr("小画板") : title.trimmed();
    return addSimpleNode(QStringLiteral("frame"), QStringLiteral("title"), label, worldX, worldY,
                         120.0, 100.0, width, height);
}

QString BoardController::addTextNode(const QString& text, double worldX, double worldY,
                                     double width, double height) {
    //: 白板新建文字便签时的默认占位内容
    const QString body = text.isEmpty() ? tr("双击编辑文字...") : text;
    return addSimpleNode(QStringLiteral("text"), QStringLiteral("text"), body, worldX, worldY,
                         120.0, 60.0, width, height);
}

QVariantMap BoardController::hitTestDropFrameAtWorld(double worldX, double worldY) const {
    QVariantMap best;
    for (const BoardNodeItemData& n : m_nodes) {
        if (n.nodeType != QStringLiteral("frame") || isNodeEffectivelyLocked(n.id)) continue;
        const QPointF fw = computeWorldPos(n.id);
        const QRectF r(fw.x(), fw.y(), n.width, n.height);
        if (r.contains(QPointF(worldX, worldY))) {
            best = QVariantMap{
                {QStringLiteral("id"), n.id},
                {QStringLiteral("title"),
                 //: 白板里 Frame 分组容器的默认标题
                 n.cachedTitle.isEmpty() ? tr("小画板") : n.cachedTitle},
                {QStringLiteral("wx"), fw.x()},
                {QStringLiteral("wy"), fw.y()},
                {QStringLiteral("width"), n.width},
                {QStringLiteral("height"), n.height},
            };
        }
    }
    return best;
}

void BoardController::addImageNodesInternal(const QVector<BoardImageDropInput>& items,
                                            double worldX, double worldY, bool centerOnDropPoint,
                                            bool autoAttachToFrame, bool showFeedbackToast) {
    if (!m_boardOpen || items.isEmpty() || !ensureWritable(QStringLiteral("addImages"))) return;

    QString targetFrameId;
    QString targetFrameTitle;
    QPointF frameWorldPos(0.0, 0.0);
    if (autoAttachToFrame) {
        const QVariantMap hitFrame = hitTestDropFrameAtWorld(worldX, worldY);
        if (!hitFrame.isEmpty()) {
            targetFrameId = hitFrame.value(QStringLiteral("id")).toString();
            targetFrameTitle = hitFrame.value(QStringLiteral("title")).toString();
            frameWorldPos = QPointF(hitFrame.value(QStringLiteral("wx")).toDouble(),
                                    hitFrame.value(QStringLiteral("wy")).toDouble());
        }
    }

    BoardUndoEntry u;
    QStringList created;
    created.reserve(items.size());
    QString topZ = currentMaxZ();
    int col = 0;
    for (const BoardImageDropInput& inp : items) {
        if (inp.assetId.isEmpty()) continue;
        const double nw = inp.naturalWidth;
        const double nh = inp.naturalHeight;
        const double aspect = (nw > 0.0 && nh > 0.0) ? (nw / nh) : 1.0;

        double initW = 240.0;
        double initH = initW / aspect;
        if (initH > 520.0) {
            initH = 520.0;
            initW = std::max(40.0, initH * aspect);
        } else if (initH < 64.0) {
            initH = 64.0;
            initW = std::min(640.0, initH * aspect);
        }

        const double cellOffsetX = (col % 4) * 260.0;
        const double cellOffsetY = (col / 4) * 240.0;
        const double desiredWx = centerOnDropPoint ? (worldX - initW * 0.5 + cellOffsetX)
                                                   : (worldX + cellOffsetX);
        const double desiredWy = centerOnDropPoint ? (worldY - initH * 0.5 + cellOffsetY)
                                                   : (worldY + cellOffsetY);

        BoardNodeItemData n;
        n.id = makeNodeId();
        n.parentId = targetFrameId;
        n.nodeType = QStringLiteral("image");
        n.assetId = inp.assetId;
        n.x = targetFrameId.isEmpty() ? desiredWx : (desiredWx - frameWorldPos.x());
        n.y = targetFrameId.isEmpty() ? desiredWy : (desiredWy - frameWorldPos.y());
        n.width = initW;
        n.height = initH;
        topZ = nextFractionalZAfter(topZ);
        if (topZ.isEmpty()) topZ = nextLocalTopZ();
        n.zIndex = topZ;
        n.assetFileName = inp.fileName;
        n.assetExt = inp.ext;
        n.assetAbsPath = inp.absPath;
        n.assetFileHash = inp.fileHash;
        n.naturalWidth = nw;
        n.naturalHeight = nh;
        n.assetOffline = inp.isOffline;

        m_nodeIndexById.insert(n.id, static_cast<int>(m_nodes.size()));
        m_nodes.push_back(n);
        m_dirty.nodeCount = true;
        markDirtyUpsert(n.id);
        u.addedIds.append(n.id);
        u.afterNodes.insert(n.id, n);
        created.append(n.id);
        ++col;
    }
    if (created.isEmpty()) return;
    pushUndo(std::move(u));
    m_selectedIds = created;
    registerNodeAssets();
    rebuildNodesVariant();
    emit selectionChanged();
    flushDirtyPatch();

    if (showFeedbackToast) {
        const QString msg = targetFrameId.isEmpty()
                                ? tr("已将 %n 项素材放入白板", nullptr, static_cast<int>(created.size()))
                                : tr("已将 %n 项素材放入「%1」", nullptr, static_cast<int>(created.size()))
                                      .arg(targetFrameTitle);
        showToast(msg, QStringLiteral("ok"));
    }
}

void BoardController::addImageNodes(const QStringList& assetIds, double worldX, double worldY) {
    if (!m_boardOpen || assetIds.isEmpty() || !ensureWritable(QStringLiteral("addImages"))) return;
    QVector<BoardImageDropInput> items;
    items.reserve(assetIds.size());
    for (const QString& aid : assetIds) {
        const QVariantMap meta =
            m_libraryCtrl != nullptr ? m_libraryCtrl->assetById(aid) : QVariantMap{};
        BoardImageDropInput inp;
        inp.assetId = aid;
        inp.fileName = meta.value(QStringLiteral("fileName")).toString();
        inp.ext = meta.value(QStringLiteral("ext")).toString();
        inp.absPath = meta.value(QStringLiteral("absPath")).toString();
        inp.fileHash = meta.value(QStringLiteral("fileHash")).toString();
        inp.naturalWidth = meta.value(QStringLiteral("naturalWidth")).toDouble();
        inp.naturalHeight = meta.value(QStringLiteral("naturalHeight")).toDouble();
        inp.isOffline = meta.value(QStringLiteral("isOffline")).toBool();
        items.append(std::move(inp));
    }
    addImageNodesInternal(items, worldX, worldY, false, false, false);
}

void BoardController::dropImageNodesAtWorld(const QStringList& assetIds, double worldX,
                                            double worldY) {
    if (!m_boardOpen || assetIds.isEmpty() || !ensureWritable(QStringLiteral("dropImages"))) return;
    QVector<BoardImageDropInput> items;
    items.reserve(assetIds.size());
    for (const QString& aid : assetIds) {
        if (aid.isEmpty()) continue;
        const QVariantMap meta =
            m_libraryCtrl != nullptr ? m_libraryCtrl->assetById(aid) : QVariantMap{};
        BoardImageDropInput inp;
        inp.assetId = aid;
        inp.fileName = meta.value(QStringLiteral("fileName")).toString();
        inp.ext = meta.value(QStringLiteral("ext")).toString();
        inp.absPath = meta.value(QStringLiteral("absPath")).toString();
        inp.fileHash = meta.value(QStringLiteral("fileHash")).toString();
        inp.naturalWidth = meta.value(QStringLiteral("naturalWidth")).toDouble();
        inp.naturalHeight = meta.value(QStringLiteral("naturalHeight")).toDouble();
        inp.isOffline = meta.value(QStringLiteral("isOffline")).toBool();
        if (inp.absPath.isEmpty() && m_mediaRegistry != nullptr) {
            MediaSourceEntry entry;
            if (m_mediaRegistry->lookupSource(QStringLiteral("asset/") + aid, &entry)) {
                inp.absPath = entry.sourcePath;
                inp.fileHash = entry.fileHash;
                inp.isOffline = entry.forceOffline;
                const QFileInfo fi(inp.absPath);
                if (inp.fileName.isEmpty()) inp.fileName = fi.fileName();
                if (inp.ext.isEmpty()) inp.ext = fi.suffix();
            }
        }
        items.append(std::move(inp));
    }
    addImageNodesInternal(items, worldX, worldY, true, true, true);
}

void BoardController::dropImportedAssetsAtWorld(const QString& boardId, double worldX,
                                                double worldY, const QVariantList& resolvedAssets) {
    if (!m_boardOpen || m_boardId != boardId || resolvedAssets.isEmpty() ||
        !ensureWritable(QStringLiteral("dropImportedImages"))) {
        return;
    }
    QVector<BoardImageDropInput> items;
    items.reserve(resolvedAssets.size());
    for (const QVariant& v : resolvedAssets) {
        const QVariantMap m = v.toMap();
        const QString aid = m.value(QStringLiteral("id")).toString();
        if (aid.isEmpty()) continue;
        BoardImageDropInput inp;
        inp.assetId = aid;
        inp.fileName = m.value(QStringLiteral("fileName")).toString();
        inp.ext = m.value(QStringLiteral("ext")).toString();
        inp.absPath = m.value(QStringLiteral("absPath")).toString();
        inp.fileHash = m.value(QStringLiteral("fileHash")).toString();
        inp.naturalWidth = m.value(QStringLiteral("naturalWidth")).toDouble();
        inp.naturalHeight = m.value(QStringLiteral("naturalHeight")).toDouble();
        inp.isOffline = m.value(QStringLiteral("isOffline")).toBool();
        items.append(std::move(inp));
    }
    addImageNodesInternal(items, worldX, worldY, true, true, true);
}

void BoardController::updateNodeText(const QString& nodeId, const QString& textOrTitle) {
    if (!m_boardOpen || !ensureWritable(QStringLiteral("updateText"))) return;
    const int idx = findNodeIndex(nodeId);
    if (idx < 0 || isNodeEffectivelyLocked(nodeId)) return;

    BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
    const QString key =
        n.nodeType == QStringLiteral("frame") ? QStringLiteral("title") : QStringLiteral("text");
    QJsonObject obj = JsonUtil::parseObject(n.propsJson);
    if (obj.value(key).toString() == textOrTitle) {
        return;
    }

    BoardUndoEntry u;
    u.beforeNodes.insert(n.id, n);
    obj.insert(key, textOrTitle);
    n.propsJson = JsonUtil::toCompactString(obj);
    n.syncPropsCache();
    u.afterNodes.insert(n.id, n);

    markDirtyUpsert(n.id);
    pushUndo(std::move(u));
    patchNodeTextInPlace(idx);
    flushDirtyPatch();
}

void BoardController::deleteSelectedNodes() {
    if (!m_boardOpen || m_selectedIds.isEmpty() || !ensureWritable(QStringLiteral("deleteNodes"))) {
        return;
    }
    QSet<QString> toRemove;
    int lockedSkipped = 0;
    for (const QString& id : m_selectedIds) {
        if (findNodeIndex(id) < 0) continue;
        if (isNodeEffectivelyLocked(id)) {
            ++lockedSkipped;
            continue;
        }
        toRemove.insert(id);
    }
    if (toRemove.isEmpty()) {
        if (lockedSkipped > 0) {
            showToast(tr("所选节点已锁定，无法删除"), QStringLiteral("info"));
        }
        return;
    }

    BoardUndoEntry u;
    for (const BoardNodeItemData& n : m_nodes) {
        if (toRemove.contains(n.id)) {
            u.beforeNodes.insert(n.id, n);
            u.deletedIds.append(n.id);
        }
    }
    // 被删 Frame 的直接子节点保持世界位置并提升回根画布
    for (BoardNodeItemData& n : m_nodes) {
        if (!toRemove.contains(n.id) && !n.parentId.isEmpty() && toRemove.contains(n.parentId)) {
            u.beforeNodes.insert(n.id, n);
            const QPointF w = computeWorldPos(n.id);
            n.parentId.clear();
            n.x = w.x();
            n.y = w.y();
            u.afterNodes.insert(n.id, n);
            markDirtyUpsert(n.id);
        }
    }
    std::erase_if(m_nodes, [&](const BoardNodeItemData& n) { return toRemove.contains(n.id); });
    rebuildNodeIndex();
    for (const QString& id : u.deletedIds) {
        m_dirty.upserts.remove(id);
        m_dirty.deletes.insert(id);
    }
    if (!u.deletedIds.isEmpty()) m_dirty.nodeCount = true;
    pushUndo(std::move(u));
    m_selectedIds.removeIf([&](const QString& id) { return toRemove.contains(id); });
    rebuildNodesVariant();
    emit selectionChanged();
    flushDirtyPatch();
    if (lockedSkipped > 0) {
        showToast(tr("已跳过 %n 个已锁定节点", nullptr, lockedSkipped), QStringLiteral("info"));
    }
}

void BoardController::beginTransform(const QStringList& nodeIds) {
    m_transformBefore.clear();
    for (const QString& id : nodeIds) {
        if (const int idx = findNodeIndex(id); idx >= 0) {
            m_transformBefore.insert(id, m_nodes[static_cast<size_t>(idx)]);
        }
    }
}

void BoardController::moveNodesInMemory(const QStringList& nodeIds, double dxWorld,
                                        double dyWorld) {
    if (nodeIds.isEmpty() || !canEditInMemory()) return;
    const size_t nCount = m_nodes.size();
    if (nCount == 0) return;

    std::vector<uint8_t> isMoving(nCount, 0);
    for (const QString& id : nodeIds) {
        if (const int idx = findNodeIndex(id); idx >= 0) {
            isMoving[static_cast<size_t>(idx)] = 1;
        }
    }
    std::vector<uint8_t> movedFrame(nCount, 0);
    std::vector<uint8_t> isAffected(nCount, 0);
    QVector<int> affectedRows;
    affectedRows.reserve(static_cast<qsizetype>(nodeIds.size()));

    // 基于节点下标 + 递增版本号的零堆分配防环祖先检测（彻底消除 60fps 拖拽期每节点 QSet 与 O(N*M) contains）
    std::vector<uint32_t> visitStamp(nCount, 0);
    uint32_t curStamp = 0;
    auto hasAncestorFlag = [&](const QString& startParent,
                               const std::vector<uint8_t>& flagVec) -> bool {
        ++curStamp;
        int pIdx = findNodeIndex(startParent);
        while (pIdx >= 0 && visitStamp[static_cast<size_t>(pIdx)] != curStamp) {
            if (flagVec[static_cast<size_t>(pIdx)]) return true;
            visitStamp[static_cast<size_t>(pIdx)] = curStamp;
            const QString& nextParent = m_nodes[static_cast<size_t>(pIdx)].parentId;
            pIdx = nextParent.isEmpty() ? -1 : findNodeIndex(nextParent);
        }
        return false;
    };

    bool anyFrameMoved = false;
    for (size_t i = 0; i < nCount; ++i) {
        if (!isMoving[i]) continue;
        BoardNodeItemData& n = m_nodes[i];
        if (isNodeEffectivelyLocked(n.id)) continue;
        // 若任意祖先小画板也在本次移动集中，不重复叠加后代节点局部坐标（防祖孙嵌套双倍位移）
        if (!n.parentId.isEmpty() && hasAncestorFlag(n.parentId, isMoving)) continue;
        n.x += dxWorld;
        n.y += dyWorld;
        markDirtyUpsert(n.id);
        isAffected[i] = 1;
        affectedRows.append(static_cast<int>(i));
        if (n.nodeType == QStringLiteral("frame")) {
            movedFrame[i] = 1;
            anyFrameMoved = true;
        }
    }
    // 父小画板移动时，其所有后代节点的世界坐标 (wx, wy) 同步原地更新
    if (anyFrameMoved) {
        for (size_t i = 0; i < nCount; ++i) {
            if (isAffected[i] || m_nodes[i].parentId.isEmpty()) continue;
            if (hasAncestorFlag(m_nodes[i].parentId, movedFrame)) {
                isAffected[i] = 1;
                affectedRows.append(static_cast<int>(i));
            }
        }
    }
    patchNodesGeometryInPlace(affectedRows);
    scheduleDirtyFlush();
}

void BoardController::setNodeRectInMemory(const QString& nodeId, double newWx, double newWy,
                                          double newW, double newH) {
    if (!canEditInMemory()) return;
    const int idx = findNodeIndex(nodeId);
    if (idx < 0 || isNodeEffectivelyLocked(nodeId)) return;
    BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
    const QPointF parentW = n.parentId.isEmpty() ? QPointF(0.0, 0.0) : computeWorldPos(n.parentId);
    n.x = newWx - parentW.x();
    n.y = newWy - parentW.y();
    n.width = std::max(40.0, newW);
    n.height = std::max(40.0, newH);
    markDirtyUpsert(n.id);
    QVector<int> affectedRows{idx};
    if (n.nodeType == QStringLiteral("frame")) {
        for (const QString& descId : collectDescendantIds(n.id)) {
            const int dIdx = findNodeIndex(descId);
            if (dIdx >= 0 && !affectedRows.contains(dIdx)) {
                affectedRows.append(dIdx);
            }
        }
    }
    patchNodesGeometryInPlace(affectedRows);
    scheduleDirtyFlush();
}

void BoardController::finishTransform(bool tryAutoReparent) {
    if (m_transformBefore.isEmpty()) {
        flushDirtyPatch();
        return;
    }
    // 拖拽结束后自动检测非 Frame 未锁定节点是否拖入/拖出未锁定的小画板（保持世界坐标不变，循环末单次重排同步）
    if (tryAutoReparent) {
        QVector<QPair<QString, QRectF>> unlockedFrames;
        for (const BoardNodeItemData& cand : m_nodes) {
            if (cand.nodeType != QStringLiteral("frame")) continue;
            if (isNodeEffectivelyLocked(cand.id)) continue;
            const QPointF fw = computeWorldPos(cand.id);
            unlockedFrames.append({cand.id, QRectF(fw.x(), fw.y(), cand.width, cand.height)});
        }

        bool anyReparented = false;
        const QList<QString> movedIds = m_transformBefore.keys();
        for (const QString& id : movedIds) {
            if (isNodeEffectivelyLocked(id)) continue;
            const int idx = findNodeIndex(id);
            if (idx < 0) continue;
            const BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
            if (n.nodeType == QStringLiteral("frame")) continue;
            const QPointF w = computeWorldPos(id);
            const QPointF center(w.x() + n.width * 0.5, w.y() + n.height * 0.5);
            QString hitFrameId;
            for (const auto& [frameId, frameRect] : unlockedFrames) {
                if (frameId != id && frameRect.contains(center)) {
                    hitFrameId = frameId;
                }
            }
            if (hitFrameId != n.parentId) {
                if (reparentNodeInternal(id, hitFrameId, false, false, true)) {
                    anyReparented = true;
                }
            }
        }
        if (anyReparented) {
            rebuildNodesVariant();
        }
    }

    BoardUndoEntry u;
    bool anyChanged = false;
    for (auto it = m_transformBefore.cbegin(); it != m_transformBefore.cend(); ++it) {
        const int idx = findNodeIndex(it.key());
        if (idx < 0) continue;
        const BoardNodeItemData& after = m_nodes[static_cast<size_t>(idx)];
        const BoardNodeItemData& before = it.value();
        if (std::abs(after.x - before.x) > 1e-4 || std::abs(after.y - before.y) > 1e-4 ||
            std::abs(after.width - before.width) > 1e-4 ||
            std::abs(after.height - before.height) > 1e-4 || after.parentId != before.parentId) {
            u.beforeNodes.insert(it.key(), before);
            u.afterNodes.insert(it.key(), after);
            anyChanged = true;
        }
    }
    m_transformBefore.clear();
    if (anyChanged) pushUndo(std::move(u));
    flushDirtyPatch();
}

void BoardController::selectNode(const QString& nodeId, bool additive) {
    if (nodeId.isEmpty()) {
        clearSelection();
        return;
    }
    if (additive) {
        if (m_selectedIds.contains(nodeId)) {
            m_selectedIds.removeAll(nodeId);
        } else {
            m_selectedIds.append(nodeId);
        }
    } else {
        m_selectedIds = {nodeId};
    }
    emit selectionChanged();
}

void BoardController::selectNodesInWorldRect(double wx, double wy, double ww, double wh,
                                             bool additive, const QString& excludeFrameId) {
    QStringList next = additive ? m_selectedIds : QStringList{};
    const double rx2 = wx + ww;
    const double ry2 = wy + wh;
    for (const BoardNodeItemData& n : m_nodes) {
        if (!excludeFrameId.isEmpty() && n.id == excludeFrameId) continue;
        const QPointF w = computeWorldPos(n.id);
        if (n.nodeType == QStringLiteral("frame") && wx >= w.x() && rx2 <= w.x() + n.width &&
            wy >= w.y() && ry2 <= w.y() + n.height) {
            continue;
        }
        if (w.x() < rx2 && w.x() + n.width > wx && w.y() < ry2 && w.y() + n.height > wy &&
            !next.contains(n.id)) {
            next.append(n.id);
        }
    }
    m_selectedIds = std::move(next);
    emit selectionChanged();
}

void BoardController::setViewportInMemory(double vpX, double vpY, double zoom, bool commitSoon) {
    const double clamped = std::clamp(zoom, 0.1, 8.0);
    if (std::abs(m_vpX - vpX) < 1e-5 && std::abs(m_vpY - vpY) < 1e-5 &&
        std::abs(m_vpZoom - clamped) < 1e-5) {
        return;
    }
    m_vpX = vpX;
    m_vpY = vpY;
    m_vpZoom = clamped;
    m_dirty.viewport = true;
    emit viewportChanged();
    if (commitSoon) scheduleDirtyFlush();
}

void BoardController::setBgStyle(const QString& style) {
    if (!m_boardOpen || m_bgStyle == style || !ensureWritable(QStringLiteral("setBgStyle"))) return;
    if (style != QStringLiteral("plain") && style != QStringLiteral("dots") &&
        style != QStringLiteral("grid")) {
        return;
    }
    m_bgStyle = style;
    m_dirty.bg = true;
    emit boardStateChanged();
    flushDirtyPatch();
}

void BoardController::cycleBgStyle() {
    setBgStyle(m_bgStyle == QStringLiteral("dots")
                   ? QStringLiteral("grid")
                   : (m_bgStyle == QStringLiteral("grid") ? QStringLiteral("plain")
                                                          : QStringLiteral("dots")));
}

void BoardController::selectAllNodes() {
    if (!m_boardOpen) return;
    QStringList all;
    all.reserve(static_cast<qsizetype>(m_nodes.size()));
    for (const BoardNodeItemData& n : m_nodes) all.append(n.id);
    if (m_selectedIds == all) return;
    m_selectedIds = std::move(all);
    emit selectionChanged();
}

void BoardController::clearSelection() {
    if (m_selectedIds.isEmpty()) return;
    m_selectedIds.clear();
    emit selectionChanged();
}

}  // namespace miaopic
