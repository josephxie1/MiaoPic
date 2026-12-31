#include "controllers/BoardController.h"

#include <QJsonArray>
#include <QJsonObject>

#include <algorithm>
#include <cmath>
#include <limits>

#include "controllers/LibraryController.h"

namespace miaopic {

namespace {

constexpr double kPi = 3.14159265358979323846;

bool pointInRotatedNode(double wx, double wy, double nx, double ny, double nw, double nh,
                        double rotationDeg) {
    if (std::abs(rotationDeg) < 1e-4) {
        return wx >= nx && wx <= nx + nw && wy >= ny && wy <= ny + nh;
    }
    const double cx = nx + nw * 0.5;
    const double cy = ny + nh * 0.5;
    const double rad = -rotationDeg * kPi / 180.0;
    const double c = std::cos(rad);
    const double s = std::sin(rad);
    const double dx = wx - cx;
    const double dy = wy - cy;
    const double lx = dx * c - dy * s;
    const double ly = dx * s + dy * c;
    return std::abs(lx) <= nw * 0.5 && std::abs(ly) <= nh * 0.5;
}

}  // namespace

bool BoardController::isNodeEffectivelyLocked(const QString& nodeId) const {
    QSet<QString> visited;
    for (QString cur = nodeId; !cur.isEmpty() && !visited.contains(cur);) {
        visited.insert(cur);
        const int idx = findNodeIndex(cur);
        if (idx < 0) break;
        const BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
        if (n.cachedLocked) return true;
        cur = n.parentId;
    }
    return false;
}

QString BoardController::hitTestNodeAtWorld(double wx, double wy) const {
    // m_nodes 已按「Frames 在前、内容节点在后，各层内按 zIndex 升序」排列，逆序扫描即按视觉 z 顺序从高到低命中
    for (auto it = m_nodes.crbegin(); it != m_nodes.crend(); ++it) {
        const QPointF w = computeWorldPos(it->id);
        if (pointInRotatedNode(wx, wy, w.x(), w.y(), it->width, it->height, it->rotation)) {
            return it->id;
        }
    }
    return {};
}

void BoardController::prepareContextMenuSelection(const QString& hitNodeId) {
    if (hitNodeId.isEmpty()) {
        clearSelection();
        return;
    }
    if (m_selectedIds.contains(hitNodeId)) return;
    selectNode(hitNodeId, false);
}

QString BoardController::findOverlappingFrameId(const QString& nodeId) const {
    const int idx = findNodeIndex(nodeId);
    if (idx < 0) return {};
    const BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
    if (n.nodeType == QStringLiteral("frame")) return {};
    const QPointF w = computeWorldPos(n.id);
    const QPointF center(w.x() + n.width * 0.5, w.y() + n.height * 0.5);
    QString hitFrameId;
    for (const BoardNodeItemData& cand : m_nodes) {
        if (cand.nodeType != QStringLiteral("frame") || cand.id == n.id) continue;
        const QPointF fw = computeWorldPos(cand.id);
        if (QRectF(fw.x(), fw.y(), cand.width, cand.height).contains(center)) {
            hitFrameId = cand.id;
        }
    }
    return hitFrameId;
}

QStringList BoardController::collectDescendantIds(const QString& frameId) const {
    QStringList out;
    if (frameId.isEmpty()) return out;
    for (const BoardNodeItemData& n : m_nodes) {
        if (n.parentId.isEmpty() || n.id == frameId) continue;
        QSet<QString> visited;
        for (QString anc = n.parentId; !anc.isEmpty() && !visited.contains(anc);) {
            if (anc == frameId) {
                out.append(n.id);
                break;
            }
            visited.insert(anc);
            const int pIdx = findNodeIndex(anc);
            if (pIdx < 0) break;
            anc = m_nodes[static_cast<size_t>(pIdx)].parentId;
        }
    }
    return out;
}

QVariantMap BoardController::selectionSummary() const {
    QStringList validIds;
    QStringList imageAssetIds;
    int imageCount = 0;
    int textCount = 0;
    int frameCount = 0;
    bool allInFrame = !m_selectedIds.isEmpty();
    bool anyUnlocked = false;
    bool allLocked = !m_selectedIds.isEmpty();

    for (const QString& id : m_selectedIds) {
        const int idx = findNodeIndex(id);
        if (idx < 0) continue;
        const BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
        validIds.append(n.id);
        if (n.nodeType == QStringLiteral("image")) {
            ++imageCount;
            if (!n.assetId.isEmpty() && !n.assetOffline) imageAssetIds.append(n.assetId);
        } else if (n.nodeType == QStringLiteral("text")) {
            ++textCount;
        } else if (n.nodeType == QStringLiteral("frame")) {
            ++frameCount;
        }
        if (n.parentId.isEmpty()) allInFrame = false;
        const bool effLocked = isNodeEffectivelyLocked(n.id);
        if (!effLocked) {
            anyUnlocked = true;
            allLocked = false;
        }
    }

    QString mode = QStringLiteral("empty");
    QVariantMap primaryNode;
    QString primaryId;
    QString primaryAssetId;
    bool missingAsset = false;
    bool offlineAsset = false;
    QString overlappingFrameId;
    int frameChildCount = 0;

    if (validIds.size() == 1) {
        primaryId = validIds.first();
        const int idx = findNodeIndex(primaryId);
        const BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
        primaryNode = m_nodesModel.rowVariantMap(idx);
        primaryAssetId = n.assetId;
        if (n.nodeType == QStringLiteral("image")) {
            mode = QStringLiteral("single_image");
            missingAsset = n.assetId.isEmpty();
            offlineAsset = n.assetOffline;
        } else if (n.nodeType == QStringLiteral("text")) {
            mode = QStringLiteral("single_text");
            overlappingFrameId = n.parentId.isEmpty() ? findOverlappingFrameId(n.id) : QString();
        } else if (n.nodeType == QStringLiteral("frame")) {
            mode = QStringLiteral("single_frame");
            frameChildCount = static_cast<int>(collectDescendantIds(n.id).size());
        }
    } else if (validIds.size() >= 2) {
        mode = (imageCount == validIds.size()) ? QStringLiteral("multi_image")
                                               : QStringLiteral("multi_mixed");
        primaryId = validIds.first();
    }

    return {
        {QStringLiteral("mode"), mode},
        {QStringLiteral("count"), static_cast<int>(validIds.size())},
        {QStringLiteral("selectedIds"), validIds},
        {QStringLiteral("primaryId"), primaryId},
        {QStringLiteral("primaryAssetId"), primaryAssetId},
        {QStringLiteral("primaryNode"), primaryNode},
        {QStringLiteral("imageCount"), imageCount},
        {QStringLiteral("textCount"), textCount},
        {QStringLiteral("frameCount"), frameCount},
        {QStringLiteral("imageAssetIds"), imageAssetIds},
        {QStringLiteral("allInFrame"), validIds.isEmpty() ? false : allInFrame},
        {QStringLiteral("anyUnlocked"), anyUnlocked},
        {QStringLiteral("allLocked"), validIds.isEmpty() ? false : allLocked},
        {QStringLiteral("canDistribute"), validIds.size() >= 3},
        {QStringLiteral("missingAsset"), missingAsset},
        {QStringLiteral("offlineAsset"), offlineAsset},
        {QStringLiteral("overlappingFrameId"), overlappingFrameId},
        {QStringLiteral("frameChildCount"), frameChildCount},
    };
}

bool BoardController::mutateImageNodesProps(
    const QStringList& nodeIds, const std::function<bool(BoardNodeItemData&, QJsonObject&)>& fn) {
    if (!m_boardOpen || nodeIds.isEmpty() || !ensureWritable(QStringLiteral("imageTransform"))) {
        return false;
    }
    BoardUndoEntry u;
    QVector<int> affected;
    int lockedSkipped = 0;
    for (const QString& id : nodeIds) {
        const int idx = findNodeIndex(id);
        if (idx < 0) continue;
        BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
        if (n.nodeType != QStringLiteral("image")) continue;
        if (isNodeEffectivelyLocked(id)) {
            ++lockedSkipped;
            continue;
        }
        const BoardNodeItemData before = n;
        QJsonObject obj = JsonUtil::parseObject(n.propsJson);
        if (!fn(n, obj)) continue;
        n.propsJson = JsonUtil::toCompactString(obj);
        n.syncPropsCache();
        u.beforeNodes.insert(n.id, before);
        u.afterNodes.insert(n.id, n);
        markDirtyUpsert(n.id);
        affected.append(idx);
    }
    if (affected.isEmpty()) {
        if (lockedSkipped > 0) {
            showToast(tr("所选节点已锁定，无法修改"), QStringLiteral("info"));
        }
        return false;
    }
    pushUndo(std::move(u));
    patchNodesVisualPropsInPlace(affected);
    flushDirtyPatch();
    return true;
}

void BoardController::toggleImageFlipH(const QStringList& nodeIds) {
    mutateImageNodesProps(nodeIds, [](BoardNodeItemData&, QJsonObject& obj) {
        obj.insert(QStringLiteral("flipH"), !obj.value(QStringLiteral("flipH")).toBool(false));
        return true;
    });
}

void BoardController::toggleImageFlipV(const QStringList& nodeIds) {
    mutateImageNodesProps(nodeIds, [](BoardNodeItemData&, QJsonObject& obj) {
        obj.insert(QStringLiteral("flipV"), !obj.value(QStringLiteral("flipV")).toBool(false));
        return true;
    });
}

void BoardController::rotateImageCw90(const QStringList& nodeIds) {
    mutateImageNodesProps(nodeIds, [](BoardNodeItemData& n, QJsonObject&) {
        double next = std::fmod(n.rotation + 90.0, 360.0);
        if (next < 0.0) next += 360.0;
        n.rotation = next;
        return true;
    });
}

void BoardController::toggleImageGrayscale(const QStringList& nodeIds) {
    mutateImageNodesProps(nodeIds, [](BoardNodeItemData&, QJsonObject& obj) {
        obj.insert(QStringLiteral("grayscale"),
                   !obj.value(QStringLiteral("grayscale")).toBool(false));
        return true;
    });
}

void BoardController::setImageCrop(const QString& nodeId, double cx, double cy, double cw,
                                   double ch) {
    if (!m_boardOpen || nodeId.isEmpty() || !ensureWritable(QStringLiteral("crop"))) return;
    const int idx = findNodeIndex(nodeId);
    if (idx < 0) return;
    if (isNodeEffectivelyLocked(nodeId)) {
        showToast(tr("该节点已锁定，无法裁剪"), QStringLiteral("info"));
        return;
    }
    BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
    if (n.nodeType != QStringLiteral("image")) return;

    const double nx = std::clamp(cx, 0.0, 0.95);
    const double ny = std::clamp(cy, 0.0, 0.95);
    const double nw = std::clamp(cw, 0.05, 1.0 - nx);
    const double nh = std::clamp(ch, 0.05, 1.0 - ny);
    const bool isFull = (nx < 1e-4 && ny < 1e-4 && nw > 1.0 - 1e-4 && nh > 1.0 - 1e-4);

    const BoardNodeItemData before = n;
    QJsonObject obj = JsonUtil::parseObject(n.propsJson);
    if (isFull) {
        obj.remove(QStringLiteral("crop"));
    } else {
        obj.insert(QStringLiteral("crop"), QJsonArray{nx, ny, nw, nh});
    }
    n.propsJson = JsonUtil::toCompactString(obj);
    n.syncPropsCache();

    // 按裁剪区域的新宽高比同步更新画布外框尺寸（保持中心不跳动）
    if (n.naturalWidth > 0.0 && n.naturalHeight > 0.0) {
        const double cropAspect = (n.naturalWidth * nw) / std::max(1.0, n.naturalHeight * nh);
        const double area = n.width * n.height;
        const double nextW = std::max(40.0, std::sqrt(area * cropAspect));
        const double nextH = std::max(40.0, nextW / std::max(0.05, cropAspect));
        n.x += (n.width - nextW) * 0.5;
        n.y += (n.height - nextH) * 0.5;
        n.width = nextW;
        n.height = nextH;
    }

    BoardUndoEntry u;
    u.beforeNodes.insert(n.id, before);
    u.afterNodes.insert(n.id, n);
    markDirtyUpsert(n.id);
    pushUndo(std::move(u));
    patchNodesGeometryInPlace({idx});
    patchNodesVisualPropsInPlace({idx});
    flushDirtyPatch();
}

void BoardController::clearImageCrop(const QString& nodeId) {
    setImageCrop(nodeId, 0.0, 0.0, 1.0, 1.0);
}

void BoardController::resetImageSize1to1(const QString& nodeId) {
    if (!m_boardOpen || nodeId.isEmpty() || !ensureWritable(QStringLiteral("resetSize"))) return;
    const int idx = findNodeIndex(nodeId);
    if (idx < 0) return;
    if (isNodeEffectivelyLocked(nodeId)) {
        showToast(tr("该节点已锁定，无法重置尺寸"), QStringLiteral("info"));
        return;
    }
    BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
    if (n.nodeType != QStringLiteral("image") || n.naturalWidth <= 0.0 || n.naturalHeight <= 0.0) {
        return;
    }
    const BoardNodeItemData before = n;
    const double targetW = std::max(40.0, n.naturalWidth * (n.cachedHasCrop ? n.cachedCropW : 1.0));
    const double targetH = std::max(40.0, n.naturalHeight * (n.cachedHasCrop ? n.cachedCropH : 1.0));
    n.x += (n.width - targetW) * 0.5;
    n.y += (n.height - targetH) * 0.5;
    n.width = targetW;
    n.height = targetH;

    BoardUndoEntry u;
    u.beforeNodes.insert(n.id, before);
    u.afterNodes.insert(n.id, n);
    markDirtyUpsert(n.id);
    pushUndo(std::move(u));
    patchNodesGeometryInPlace({idx});
    flushDirtyPatch();
}

void BoardController::resetImageTransforms(const QString& nodeId) {
    mutateImageNodesProps({nodeId}, [](BoardNodeItemData& n, QJsonObject& obj) {
        const bool hadAny = std::abs(n.rotation) > 1e-4 || obj.contains(QStringLiteral("flipH")) ||
                            obj.contains(QStringLiteral("flipV")) ||
                            obj.contains(QStringLiteral("grayscale"));
        if (!hadAny) return false;
        n.rotation = 0.0;
        obj.remove(QStringLiteral("flipH"));
        obj.remove(QStringLiteral("flipV"));
        obj.remove(QStringLiteral("grayscale"));
        return true;
    });
}

QStringList BoardController::selectedImageNodeIds() const {
    QStringList out;
    for (const QString& id : m_selectedIds) {
        const int idx = findNodeIndex(id);
        if (idx >= 0 && m_nodes[static_cast<size_t>(idx)].nodeType == QStringLiteral("image")) {
            out.append(id);
        }
    }
    return out;
}

bool BoardController::hasSelectedImageDock() const {
    if (!m_boardOpen || m_selectedIds.isEmpty()) return false;
    int imageCount = 0;
    int nonImageCount = 0;
    for (const QString& id : m_selectedIds) {
        const int idx = findNodeIndex(id);
        if (idx < 0) continue;
        if (m_nodes[static_cast<size_t>(idx)].nodeType == QStringLiteral("image")) {
            ++imageCount;
        } else {
            ++nonImageCount;
        }
    }
    return imageCount > 0 && nonImageCount == 0;
}

int BoardController::selectedImageCount() const {
    return static_cast<int>(selectedImageNodeIds().size());
}

const BoardNodeItemData* BoardController::activeSelectedImageNode() const {
    for (const QString& id : m_selectedIds) {
        const int idx = findNodeIndex(id);
        if (idx >= 0 && m_nodes[static_cast<size_t>(idx)].nodeType == QStringLiteral("image")) {
            return &m_nodes[static_cast<size_t>(idx)];
        }
    }
    return nullptr;
}

QRectF BoardController::selectedImageWorldRect() const {
    bool hasAny = false;
    double minX = 0.0;
    double minY = 0.0;
    double maxX = 0.0;
    double maxY = 0.0;
    for (const QString& id : m_selectedIds) {
        const int idx = findNodeIndex(id);
        if (idx < 0) continue;
        const BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
        if (n.nodeType != QStringLiteral("image")) continue;
        const QPointF wp = computeWorldPos(n.id);
        const double cx = wp.x() + n.width * 0.5;
        const double cy = wp.y() + n.height * 0.5;

        double visW = n.width;
        double visH = n.height;
        if (!n.cachedHasCrop && !n.assetId.isEmpty() && !n.assetOffline &&
            n.naturalWidth > 0.0 && n.naturalHeight > 0.0 && n.width > 0.0 && n.height > 0.0) {
            const double aspect = n.naturalWidth / n.naturalHeight;
            if (n.width / n.height > aspect) {
                visH = n.height;
                visW = visH * aspect;
            } else {
                visW = n.width;
                visH = visW / aspect;
            }
        }

        const double rad = n.rotation * kPi / 180.0;
        const double absCos = std::abs(std::cos(rad));
        const double absSin = std::abs(std::sin(rad));
        const double aabbW = visW * absCos + visH * absSin;
        const double aabbH = visW * absSin + visH * absCos;
        const double bx1 = cx - aabbW * 0.5;
        const double by1 = cy - aabbH * 0.5;
        const double bx2 = cx + aabbW * 0.5;
        const double by2 = cy + aabbH * 0.5;
        if (!hasAny) {
            minX = bx1;
            minY = by1;
            maxX = bx2;
            maxY = by2;
            hasAny = true;
        } else {
            minX = std::min(minX, bx1);
            minY = std::min(minY, by1);
            maxX = std::max(maxX, bx2);
            maxY = std::max(maxY, by2);
        }
    }
    return hasAny ? QRectF(minX, minY, std::max(1.0, maxX - minX), std::max(1.0, maxY - minY))
                  : QRectF();
}

QString BoardController::activeImageNodeId() const {
    const auto* n = activeSelectedImageNode();
    return n != nullptr ? n->id : QString();
}

bool BoardController::activeImageMissing() const {
    bool found = false;
    for (const QString& id : m_selectedIds) {
        const int idx = findNodeIndex(id);
        if (idx < 0) continue;
        const BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
        if (n.nodeType != QStringLiteral("image")) continue;
        found = true;
        if (!n.assetId.isEmpty()) return false;
    }
    return found;
}

bool BoardController::activeImageOffline() const {
    bool found = false;
    for (const QString& id : m_selectedIds) {
        const int idx = findNodeIndex(id);
        if (idx < 0) continue;
        const BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
        if (n.nodeType != QStringLiteral("image")) continue;
        found = true;
        if (!n.assetOffline) return false;
    }
    return found;
}

bool BoardController::activeImageLocked() const {
    bool found = false;
    for (const QString& id : m_selectedIds) {
        const int idx = findNodeIndex(id);
        if (idx < 0) continue;
        if (m_nodes[static_cast<size_t>(idx)].nodeType != QStringLiteral("image")) continue;
        found = true;
        if (!isNodeEffectivelyLocked(id)) return false;
    }
    return found;
}

bool BoardController::activeImageFlipH() const {
    const auto* n = activeSelectedImageNode();
    return n != nullptr && n->cachedFlipH;
}

bool BoardController::activeImageFlipV() const {
    const auto* n = activeSelectedImageNode();
    return n != nullptr && n->cachedFlipV;
}

double BoardController::activeImageRotation() const {
    const auto* n = activeSelectedImageNode();
    return n != nullptr ? n->rotation : 0.0;
}

bool BoardController::activeImageGrayscale() const {
    const auto* n = activeSelectedImageNode();
    return n != nullptr && n->cachedGrayscale;
}

bool BoardController::activeImageHasCrop() const {
    for (const QString& id : m_selectedIds) {
        const int idx = findNodeIndex(id);
        if (idx < 0) continue;
        const BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
        if (n.nodeType == QStringLiteral("image") && n.cachedHasCrop) return true;
    }
    return false;
}

bool BoardController::activeImageHasTransform() const {
    for (const QString& id : m_selectedIds) {
        const int idx = findNodeIndex(id);
        if (idx < 0) continue;
        const BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
        if (n.nodeType != QStringLiteral("image")) continue;
        if (n.cachedFlipH || n.cachedFlipV || n.cachedGrayscale || std::abs(n.rotation) > 1e-4) {
            return true;
        }
    }
    return false;
}

void BoardController::clearSelectedImagesCrop() {
    if (!m_boardOpen || !ensureWritable(QStringLiteral("clearCrop"))) return;
    const QStringList ids = selectedImageNodeIds();
    if (ids.isEmpty()) return;

    BoardUndoEntry u;
    QVector<int> affected;
    int lockedSkipped = 0;
    for (const QString& id : ids) {
        const int idx = findNodeIndex(id);
        if (idx < 0) continue;
        if (isNodeEffectivelyLocked(id)) {
            ++lockedSkipped;
            continue;
        }
        BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
        if (n.nodeType != QStringLiteral("image") || !n.cachedHasCrop) continue;

        const BoardNodeItemData before = n;
        QJsonObject obj = JsonUtil::parseObject(n.propsJson);
        obj.remove(QStringLiteral("crop"));
        n.propsJson = JsonUtil::toCompactString(obj);
        n.syncPropsCache();

        if (n.naturalWidth > 0.0 && n.naturalHeight > 0.0) {
            const double cropAspect = n.naturalWidth / std::max(1.0, n.naturalHeight);
            const double area = n.width * n.height;
            const double nextW = std::max(40.0, std::sqrt(area * cropAspect));
            const double nextH = std::max(40.0, nextW / std::max(0.05, cropAspect));
            n.x += (n.width - nextW) * 0.5;
            n.y += (n.height - nextH) * 0.5;
            n.width = nextW;
            n.height = nextH;
        }

        u.beforeNodes.insert(n.id, before);
        u.afterNodes.insert(n.id, n);
        markDirtyUpsert(n.id);
        affected.append(idx);
    }
    if (affected.isEmpty()) {
        if (lockedSkipped > 0) {
            showToast(tr("所选节点已锁定，无法清除裁剪"), QStringLiteral("info"));
        }
        return;
    }
    pushUndo(std::move(u));
    patchNodesGeometryInPlace(affected);
    patchNodesVisualPropsInPlace(affected);
    flushDirtyPatch();
}

void BoardController::resetSelectedImagesSize1to1() {
    if (!m_boardOpen || !ensureWritable(QStringLiteral("resetSize"))) return;
    const QStringList ids = selectedImageNodeIds();
    if (ids.isEmpty()) return;

    BoardUndoEntry u;
    QVector<int> affected;
    int lockedSkipped = 0;
    for (const QString& id : ids) {
        const int idx = findNodeIndex(id);
        if (idx < 0) continue;
        if (isNodeEffectivelyLocked(id)) {
            ++lockedSkipped;
            continue;
        }
        BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
        if (n.nodeType != QStringLiteral("image") || n.naturalWidth <= 0.0 ||
            n.naturalHeight <= 0.0) {
            continue;
        }
        const double targetW =
            std::max(40.0, n.naturalWidth * (n.cachedHasCrop ? n.cachedCropW : 1.0));
        const double targetH =
            std::max(40.0, n.naturalHeight * (n.cachedHasCrop ? n.cachedCropH : 1.0));
        if (std::abs(n.width - targetW) <= 1e-4 && std::abs(n.height - targetH) <= 1e-4) {
            continue;
        }
        const BoardNodeItemData before = n;
        n.x += (n.width - targetW) * 0.5;
        n.y += (n.height - targetH) * 0.5;
        n.width = targetW;
        n.height = targetH;

        u.beforeNodes.insert(n.id, before);
        u.afterNodes.insert(n.id, n);
        markDirtyUpsert(n.id);
        affected.append(idx);
    }
    if (affected.isEmpty()) {
        if (lockedSkipped > 0) {
            showToast(tr("所选节点已锁定，无法重置尺寸"), QStringLiteral("info"));
        }
        return;
    }
    pushUndo(std::move(u));
    patchNodesGeometryInPlace(affected);
    flushDirtyPatch();
}

void BoardController::resetSelectedImagesTransforms() {
    mutateImageNodesProps(selectedImageNodeIds(), [](BoardNodeItemData& n, QJsonObject& obj) {
        const bool hadAny = std::abs(n.rotation) > 1e-4 || obj.contains(QStringLiteral("flipH")) ||
                            obj.contains(QStringLiteral("flipV")) ||
                            obj.contains(QStringLiteral("grayscale"));
        if (!hadAny) return false;
        n.rotation = 0.0;
        obj.remove(QStringLiteral("flipH"));
        obj.remove(QStringLiteral("flipV"));
        obj.remove(QStringLiteral("grayscale"));
        return true;
    });
}

void BoardController::replaceImageNodeAsset(const QString& nodeId, const QString& newAssetId) {
    if (!m_boardOpen || nodeId.isEmpty() || newAssetId.isEmpty() ||
        !ensureWritable(QStringLiteral("replaceAsset"))) {
        return;
    }
    const int idx = findNodeIndex(nodeId);
    if (idx < 0) return;
    if (isNodeEffectivelyLocked(nodeId)) {
        showToast(tr("该节点已锁定，无法替换素材"), QStringLiteral("info"));
        return;
    }
    BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
    if (n.nodeType != QStringLiteral("image")) return;

    const QVariantMap meta =
        m_libraryCtrl != nullptr ? m_libraryCtrl->assetById(newAssetId) : QVariantMap{};
    if (meta.isEmpty()) {
        showToast(tr("目标素材不存在或未加载"), QStringLiteral("error"));
        return;
    }
    const BoardNodeItemData before = n;
    n.assetId = newAssetId;
    n.assetFileName = meta.value(QStringLiteral("fileName")).toString();
    n.assetExt = meta.value(QStringLiteral("ext")).toString();
    n.assetAbsPath = meta.value(QStringLiteral("absPath")).toString();
    n.assetFileHash = meta.value(QStringLiteral("fileHash")).toString();
    n.naturalWidth = meta.value(QStringLiteral("naturalWidth")).toDouble();
    n.naturalHeight = meta.value(QStringLiteral("naturalHeight")).toDouble();
    n.assetOffline = meta.value(QStringLiteral("isOffline")).toBool();
    n.assetTrashed = false;
    // 替换新素材时清除旧图的 crop 裁剪矩形，避免新图继承错误裁剪框
    QJsonObject propsObj = JsonUtil::parseObject(n.propsJson);
    if (propsObj.contains(QStringLiteral("crop"))) {
        propsObj.remove(QStringLiteral("crop"));
        n.propsJson = JsonUtil::toCompactString(propsObj);
        n.syncPropsCache();
    }
    if (n.naturalWidth > 0.0 && n.naturalHeight > 0.0) {
        n.height = std::max(40.0, n.width / (n.naturalWidth / n.naturalHeight));
    }

    BoardUndoEntry u;
    u.beforeNodes.insert(n.id, before);
    u.afterNodes.insert(n.id, n);
    markDirtyUpsert(n.id);
    pushUndo(std::move(u));
    registerNodeAssets();
    rebuildNodesVariant();
    flushDirtyPatch();
    showToast(tr("已替换为「%1」").arg(n.assetFileName), QStringLiteral("ok"));
}

QString BoardController::wrapSelectedInFrame(const QString& title, double padding) {
    if (!m_boardOpen || m_selectedIds.isEmpty() || !ensureWritable(QStringLiteral("wrapFrame"))) {
        return {};
    }
    double minX = std::numeric_limits<double>::infinity();
    double minY = std::numeric_limits<double>::infinity();
    double maxX = -std::numeric_limits<double>::infinity();
    double maxY = -std::numeric_limits<double>::infinity();
    QStringList childIds;
    int lockedSkipped = 0;
    for (const QString& id : m_selectedIds) {
        const int idx = findNodeIndex(id);
        if (idx < 0) continue;
        if (isNodeEffectivelyLocked(id)) {
            ++lockedSkipped;
            continue;
        }
        const BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
        const QPointF w = computeWorldPos(n.id);
        minX = std::min(minX, w.x());
        minY = std::min(minY, w.y());
        maxX = std::max(maxX, w.x() + n.width);
        maxY = std::max(maxY, w.y() + n.height);
        childIds.append(n.id);
    }
    if (childIds.isEmpty()) {
        if (lockedSkipped > 0) {
            showToast(tr("所选节点已锁定，无法编组到小画板"), QStringLiteral("info"));
        }
        return {};
    }

    const double pad = std::max(8.0, padding);
    constexpr double kHeaderSpace = 36.0;
    const double fx = minX - pad;
    const double fy = minY - pad - kHeaderSpace;
    const double fw = std::max(160.0, (maxX - minX) + pad * 2.0);
    const double fh = std::max(120.0, (maxY - minY) + pad * 2.0 + kHeaderSpace);

    BoardNodeItemData frame;
    frame.id = makeNodeId();
    frame.nodeType = QStringLiteral("frame");
    frame.x = fx;
    frame.y = fy;
    frame.width = fw;
    frame.height = fh;
    frame.zIndex = nextLocalTopZ();
    //: 白板里 Frame 分组容器的默认标题
    const QString label = title.trimmed().isEmpty() ? tr("小画板") : title.trimmed();
    frame.propsJson = JsonUtil::toCompactString(QJsonObject{{QStringLiteral("title"), label}});
    frame.syncPropsCache();

    BoardUndoEntry u;
    u.addedIds.append(frame.id);
    u.afterNodes.insert(frame.id, frame);

    // 先缓存子节点世界坐标再改写父级，避免嵌套时顺序互相影响
    QHash<QString, QPointF> worldPosMap;
    for (const QString& cid : childIds) worldPosMap.insert(cid, computeWorldPos(cid));

    m_nodeIndexById.insert(frame.id, static_cast<int>(m_nodes.size()));
    m_nodes.push_back(frame);
    m_dirty.nodeCount = true;
    markDirtyUpsert(frame.id);

    for (const QString& cid : childIds) {
        const int cIdx = findNodeIndex(cid);
        if (cIdx < 0) continue;
        BoardNodeItemData& child = m_nodes[static_cast<size_t>(cIdx)];
        u.beforeNodes.insert(child.id, child);
        const QPointF w = worldPosMap.value(cid);
        child.parentId = frame.id;
        child.x = w.x() - fx;
        child.y = w.y() - fy;
        u.afterNodes.insert(child.id, child);
        markDirtyUpsert(child.id);
    }

    pushUndo(std::move(u));
    m_selectedIds = {frame.id};
    rebuildNodesVariant();
    emit selectionChanged();
    flushDirtyPatch();
    return frame.id;
}

void BoardController::detachSelectedFromFrame() {
    if (!m_boardOpen || m_selectedIds.isEmpty() || !ensureWritable(QStringLiteral("detachFrame"))) {
        return;
    }
    QHash<QString, QPointF> worldMap;
    for (const QString& id : m_selectedIds) worldMap.insert(id, computeWorldPos(id));

    BoardUndoEntry u;
    int lockedSkipped = 0;
    for (const QString& id : m_selectedIds) {
        const int idx = findNodeIndex(id);
        if (idx < 0) continue;
        BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
        if (n.parentId.isEmpty()) continue;
        if (isNodeEffectivelyLocked(id)) {
            ++lockedSkipped;
            continue;
        }
        u.beforeNodes.insert(n.id, n);
        const QPointF w = worldMap.value(n.id);
        n.parentId.clear();
        n.x = w.x();
        n.y = w.y();
        u.afterNodes.insert(n.id, n);
        markDirtyUpsert(n.id);
    }
    if (u.afterNodes.isEmpty()) {
        if (lockedSkipped > 0) {
            showToast(tr("所选节点或所属小画板已锁定，无法移出"), QStringLiteral("info"));
        }
        return;
    }
    pushUndo(std::move(u));
    rebuildNodesVariant();
    flushDirtyPatch();
}

void BoardController::attachNodeToOverlappingFrame(const QString& nodeId) {
    if (!m_boardOpen || nodeId.isEmpty() || !ensureWritable(QStringLiteral("attachFrame"))) return;
    if (isNodeEffectivelyLocked(nodeId)) {
        showToast(tr("该节点已锁定，无法移入小画板"), QStringLiteral("info"));
        return;
    }
    const QString targetFrame = findOverlappingFrameId(nodeId);
    if (targetFrame.isEmpty()) return;
    if (isNodeEffectivelyLocked(targetFrame)) {
        showToast(tr("目标小画板已锁定，无法移入节点"), QStringLiteral("info"));
        return;
    }
    const int idx = findNodeIndex(nodeId);
    if (idx < 0) return;
    BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
    if (n.parentId == targetFrame) return;

    const BoardNodeItemData before = n;
    const QPointF w = computeWorldPos(n.id);
    const QPointF fw = computeWorldPos(targetFrame);
    n.parentId = targetFrame;
    n.x = w.x() - fw.x();
    n.y = w.y() - fw.y();

    BoardUndoEntry u;
    u.beforeNodes.insert(n.id, before);
    u.afterNodes.insert(n.id, n);
    markDirtyUpsert(n.id);
    pushUndo(std::move(u));
    rebuildNodesVariant();
    flushDirtyPatch();
}

void BoardController::ungroupFrame(const QString& frameId) {
    if (!m_boardOpen || frameId.isEmpty() || !ensureWritable(QStringLiteral("ungroupFrame"))) {
        return;
    }
    const int fIdx = findNodeIndex(frameId);
    if (fIdx < 0 || m_nodes[static_cast<size_t>(fIdx)].nodeType != QStringLiteral("frame")) return;
    if (isNodeEffectivelyLocked(frameId)) {
        showToast(tr("该小画板已锁定，无法解散"), QStringLiteral("info"));
        return;
    }
    for (const BoardNodeItemData& n : m_nodes) {
        if (n.parentId == frameId && isNodeEffectivelyLocked(n.id)) {
            showToast(tr("小画板内包含已锁定节点，请先解锁后再解散"),
                      QStringLiteral("info"));
            return;
        }
    }

    const QString grandParent = m_nodes[static_cast<size_t>(fIdx)].parentId;
    const QPointF grandParentW =
        grandParent.isEmpty() ? QPointF(0.0, 0.0) : computeWorldPos(grandParent);

    BoardUndoEntry u;
    u.beforeNodes.insert(frameId, m_nodes[static_cast<size_t>(fIdx)]);
    u.deletedIds.append(frameId);

    QStringList promotedIds;
    for (BoardNodeItemData& n : m_nodes) {
        if (n.parentId == frameId) {
            u.beforeNodes.insert(n.id, n);
            const QPointF w = computeWorldPos(n.id);
            n.parentId = grandParent;
            n.x = w.x() - grandParentW.x();
            n.y = w.y() - grandParentW.y();
            u.afterNodes.insert(n.id, n);
            markDirtyUpsert(n.id);
            promotedIds.append(n.id);
        }
    }

    std::erase_if(m_nodes, [&](const BoardNodeItemData& n) { return n.id == frameId; });
    rebuildNodeIndex();
    m_dirty.upserts.remove(frameId);
    m_dirty.deletes.insert(frameId);
    m_dirty.nodeCount = true;
    pushUndo(std::move(u));
    m_selectedIds = promotedIds;
    rebuildNodesVariant();
    emit selectionChanged();
    flushDirtyPatch();
}

void BoardController::fitFrameToContent(const QString& frameId, double padding) {
    if (!m_boardOpen || frameId.isEmpty() || !ensureWritable(QStringLiteral("fitFrame"))) return;
    const int fIdx = findNodeIndex(frameId);
    if (fIdx < 0 || m_nodes[static_cast<size_t>(fIdx)].nodeType != QStringLiteral("frame")) return;
    if (isNodeEffectivelyLocked(frameId)) {
        showToast(tr("该小画板已锁定，无法调整尺寸"), QStringLiteral("info"));
        return;
    }

    double minX = std::numeric_limits<double>::infinity();
    double minY = std::numeric_limits<double>::infinity();
    double maxX = -std::numeric_limits<double>::infinity();
    double maxY = -std::numeric_limits<double>::infinity();
    QVector<int> directChildren;
    for (size_t i = 0; i < m_nodes.size(); ++i) {
        if (m_nodes[i].parentId != frameId) continue;
        const QPointF w = computeWorldPos(m_nodes[i].id);
        minX = std::min(minX, w.x());
        minY = std::min(minY, w.y());
        maxX = std::max(maxX, w.x() + m_nodes[i].width);
        maxY = std::max(maxY, w.y() + m_nodes[i].height);
        directChildren.append(static_cast<int>(i));
    }
    if (directChildren.isEmpty()) {
        showToast(tr("当前小画板内暂无子节点"), QStringLiteral("info"));
        return;
    }

    const double pad = std::max(8.0, padding);
    constexpr double kHeaderSpace = 36.0;
    const double newWx = minX - pad;
    const double newWy = minY - pad - kHeaderSpace;
    const double newW = std::max(160.0, (maxX - minX) + pad * 2.0);
    const double newH = std::max(120.0, (maxY - minY) + pad * 2.0 + kHeaderSpace);

    BoardNodeItemData& frame = m_nodes[static_cast<size_t>(fIdx)];
    const QPointF oldFrameW = computeWorldPos(frame.id);
    const double shiftX = newWx - oldFrameW.x();
    const double shiftY = newWy - oldFrameW.y();

    BoardUndoEntry u;
    u.beforeNodes.insert(frame.id, frame);
    frame.x += shiftX;
    frame.y += shiftY;
    frame.width = newW;
    frame.height = newH;
    u.afterNodes.insert(frame.id, frame);
    markDirtyUpsert(frame.id);

    QVector<int> affected{fIdx};
    for (const int cIdx : directChildren) {
        BoardNodeItemData& child = m_nodes[static_cast<size_t>(cIdx)];
        u.beforeNodes.insert(child.id, child);
        child.x -= shiftX;
        child.y -= shiftY;
        u.afterNodes.insert(child.id, child);
        markDirtyUpsert(child.id);
        affected.append(cIdx);
    }
    pushUndo(std::move(u));
    patchNodesGeometryInPlace(affected);
    flushDirtyPatch();
}

void BoardController::deleteFrameWithChildren(const QString& frameId) {
    if (!m_boardOpen || frameId.isEmpty() || !ensureWritable(QStringLiteral("deleteFrame"))) return;
    if (findNodeIndex(frameId) < 0) return;
    if (isNodeEffectivelyLocked(frameId)) {
        showToast(tr("该小画板已锁定，无法删除"), QStringLiteral("info"));
        return;
    }
    const QStringList descendants = collectDescendantIds(frameId);
    for (const QString& cid : descendants) {
        if (isNodeEffectivelyLocked(cid)) {
            showToast(tr("小画板内包含已锁定节点，请先解锁后再删除"),
                      QStringLiteral("info"));
            return;
        }
    }
    QSet<QString> toRemove{frameId};
    for (const QString& cid : descendants) toRemove.insert(cid);

    BoardUndoEntry u;
    for (const BoardNodeItemData& n : m_nodes) {
        if (toRemove.contains(n.id)) {
            u.beforeNodes.insert(n.id, n);
            u.deletedIds.append(n.id);
        }
    }
    if (u.deletedIds.isEmpty()) return;
    std::erase_if(m_nodes, [&](const BoardNodeItemData& n) { return toRemove.contains(n.id); });
    rebuildNodeIndex();
    for (const QString& id : u.deletedIds) {
        m_dirty.upserts.remove(id);
        m_dirty.deletes.insert(id);
    }
    m_dirty.nodeCount = true;
    pushUndo(std::move(u));
    m_selectedIds.removeIf([&](const QString& id) { return toRemove.contains(id); });
    rebuildNodesVariant();
    emit selectionChanged();
    flushDirtyPatch();
}

void BoardController::toggleLockSelected() {
    if (!m_boardOpen || m_selectedIds.isEmpty() || !ensureWritable(QStringLiteral("toggleLock"))) {
        return;
    }
    QStringList targets = m_selectedIds;
    // 若包含小画板，同步锁定/解锁其内部子节点
    for (const QString& id : m_selectedIds) {
        const int idx = findNodeIndex(id);
        if (idx >= 0 && m_nodes[static_cast<size_t>(idx)].nodeType == QStringLiteral("frame")) {
            for (const QString& cid : collectDescendantIds(id)) {
                if (!targets.contains(cid)) targets.append(cid);
            }
        }
    }
    // 与 selectionSummary() 一致：按有效锁定状态判定，避免选中已锁定小画板内子节点点「解锁」反向加锁
    bool anyUnlocked = false;
    for (const QString& id : m_selectedIds) {
        if (findNodeIndex(id) >= 0 && !isNodeEffectivelyLocked(id)) {
            anyUnlocked = true;
            break;
        }
    }
    const bool nextLocked = anyUnlocked;
    const QSet<QString> targetSet(targets.cbegin(), targets.cend());
    auto hasLockedExternalAncestor = [&](const QString& nodeId) -> bool {
        const int startIdx = findNodeIndex(nodeId);
        if (startIdx < 0) return false;
        QSet<QString> visited{nodeId};
        for (QString anc = m_nodes[static_cast<size_t>(startIdx)].parentId;
             !anc.isEmpty() && !visited.contains(anc);) {
            visited.insert(anc);
            const int pIdx = findNodeIndex(anc);
            if (pIdx < 0) break;
            const BoardNodeItemData& p = m_nodes[static_cast<size_t>(pIdx)];
            if (p.cachedLocked && !targetSet.contains(p.id)) return true;
            anc = p.parentId;
        }
        return false;
    };

    BoardUndoEntry u;
    QVector<int> visualRefreshRows;
    visualRefreshRows.reserve(targets.size());
    bool anyMutated = false;
    bool blockedByLockedAncestor = false;
    for (const QString& id : targets) {
        const int idx = findNodeIndex(id);
        if (idx < 0) continue;
        if (!nextLocked && hasLockedExternalAncestor(id)) {
            blockedByLockedAncestor = true;
            continue;
        }
        if (!visualRefreshRows.contains(idx)) visualRefreshRows.append(idx);
        BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
        if (n.cachedLocked == nextLocked) continue;
        u.beforeNodes.insert(n.id, n);
        QJsonObject obj = JsonUtil::parseObject(n.propsJson);
        if (nextLocked) {
            obj.insert(QStringLiteral("locked"), true);
        } else {
            obj.remove(QStringLiteral("locked"));
        }
        n.propsJson = JsonUtil::toCompactString(obj);
        n.syncPropsCache();
        u.afterNodes.insert(n.id, n);
        markDirtyUpsert(n.id);
        anyMutated = true;
    }
    if (!anyMutated) {
        if (blockedByLockedAncestor) {
            showToast(tr("所属小画板已锁定，请先解锁小画板"), QStringLiteral("info"));
        }
        return;
    }
    pushUndo(std::move(u));
    patchNodesVisualPropsInPlace(visualRefreshRows);
    flushDirtyPatch();
    if (blockedByLockedAncestor) {
        showToast(tr("部分节点所属小画板已锁定，请先解锁小画板"),
                  QStringLiteral("info"));
    }
}

void BoardController::toggleTextVariant(const QString& nodeId) {
    if (!m_boardOpen || nodeId.isEmpty() || !ensureWritable(QStringLiteral("toggleVariant"))) {
        return;
    }
    const int idx = findNodeIndex(nodeId);
    if (idx < 0) return;
    const BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
    if (n.nodeType != QStringLiteral("text")) return;
    const bool toPlain = (n.cachedTextVariant != QStringLiteral("plain"));
    QVariantMap patch{{QStringLiteral("variant"),
                       toPlain ? QStringLiteral("plain") : QStringLiteral("sticky")},
                      {QStringLiteral("bgOpacity"), toPlain ? 0.0 : 1.0}};
    if (!toPlain && n.cachedBgColor.isEmpty()) {
        patch.insert(QStringLiteral("bgColor"), QStringLiteral("#2A2A2A"));
    }
    updateTextStyle({nodeId}, patch);
}

void BoardController::setTextAlign(const QStringList& nodeIds, const QString& align) {
    if (align != QStringLiteral("left") && align != QStringLiteral("center") &&
        align != QStringLiteral("right")) {
        return;
    }
    updateTextStyle(nodeIds, {{QStringLiteral("textAlign"), align}});
}

void BoardController::setFrameColors(const QString& frameId, const QString& bgColor,
                                     const QString& borderColor) {
    if (!m_boardOpen || frameId.isEmpty() || !ensureWritable(QStringLiteral("frameColor"))) return;
    const int idx = findNodeIndex(frameId);
    if (idx < 0) return;
    if (isNodeEffectivelyLocked(frameId)) {
        showToast(tr("该小画板已锁定，无法修改配色"), QStringLiteral("info"));
        return;
    }
    BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
    if (n.nodeType != QStringLiteral("frame")) return;

    const BoardNodeItemData before = n;
    QJsonObject obj = JsonUtil::parseObject(n.propsJson);
    auto setOpt = [&](const QString& key, const QString& val) {
        const QString s = val.trimmed();
        if (s.isEmpty()) obj.remove(key);
        else obj.insert(key, s.toUpper());
    };
    setOpt(QStringLiteral("bgColor"), bgColor);
    setOpt(QStringLiteral("borderColor"), borderColor);
    const QString nextJson = JsonUtil::toCompactString(obj);
    if (nextJson == n.propsJson) return;

    n.propsJson = nextJson;
    n.syncPropsCache();
    BoardUndoEntry u;
    u.beforeNodes.insert(n.id, before);
    u.afterNodes.insert(n.id, n);
    markDirtyUpsert(n.id);
    pushUndo(std::move(u));
    patchNodesVisualPropsInPlace({idx});
    flushDirtyPatch();
}

void BoardController::cloneSelectedNodes() {
    if (!m_boardOpen || m_selectedIds.isEmpty() || !ensureWritable(QStringLiteral("cloneNodes"))) {
        return;
    }
    QStringList srcIds = m_selectedIds;
    QSet<QString> srcSet(srcIds.begin(), srcIds.end());
    for (const QString& id : m_selectedIds) {
        const int idx = findNodeIndex(id);
        if (idx >= 0 && m_nodes[static_cast<size_t>(idx)].nodeType == QStringLiteral("frame")) {
            for (const QString& cid : collectDescendantIds(id)) {
                if (!srcSet.contains(cid)) {
                    srcSet.insert(cid);
                    srcIds.append(cid);
                }
            }
        }
    }

    QHash<QString, QString> idMap;
    for (const QString& id : srcIds) idMap.insert(id, makeNodeId());

    BoardUndoEntry u;
    QStringList newTopSelection;
    QString topZ = currentMaxZ();
    for (const QString& id : srcIds) {
        const int idx = findNodeIndex(id);
        if (idx < 0) continue;
        BoardNodeItemData copy = m_nodes[static_cast<size_t>(idx)];
        const QString oldId = copy.id;
        copy.id = idMap.value(oldId);
        // 克隆出的新副本默认解除锁定，避免复制模板节点后新副本无法移动或编辑
        QJsonObject propsObj = JsonUtil::parseObject(copy.propsJson);
        if (propsObj.value(QStringLiteral("locked")).toBool(false)) {
            propsObj.remove(QStringLiteral("locked"));
            copy.propsJson = JsonUtil::toCompactString(propsObj);
            copy.syncPropsCache();
        }
        if (!copy.parentId.isEmpty() && idMap.contains(copy.parentId)) {
            copy.parentId = idMap.value(copy.parentId);
        } else {
            copy.x += 24.0;
            copy.y += 24.0;
        }
        topZ = nextFractionalZAfter(topZ);
        if (topZ.isEmpty()) topZ = nextLocalTopZ();
        copy.zIndex = topZ;
        m_nodeIndexById.insert(copy.id, static_cast<int>(m_nodes.size()));
        m_nodes.push_back(copy);
        m_dirty.nodeCount = true;
        markDirtyUpsert(copy.id);
        u.addedIds.append(copy.id);
        u.afterNodes.insert(copy.id, copy);
        if (m_selectedIds.contains(oldId)) newTopSelection.append(copy.id);
    }
    if (u.addedIds.isEmpty()) return;
    pushUndo(std::move(u));
    m_selectedIds = newTopSelection;
    rebuildNodesVariant();
    emit selectionChanged();
    flushDirtyPatch();
}

QVariantMap BoardController::computeFitAllViewport(double viewWidth, double viewHeight,
                                                   double margin) const {
    if (m_nodes.empty() || viewWidth <= 40.0 || viewHeight <= 40.0) {
        return {{QStringLiteral("vpX"), 0.0},
                {QStringLiteral("vpY"), 0.0},
                {QStringLiteral("zoom"), 1.0}};
    }
    double minX = std::numeric_limits<double>::infinity();
    double minY = std::numeric_limits<double>::infinity();
    double maxX = -std::numeric_limits<double>::infinity();
    double maxY = -std::numeric_limits<double>::infinity();
    for (const BoardNodeItemData& n : m_nodes) {
        const QPointF w = computeWorldPos(n.id);
        minX = std::min(minX, w.x());
        minY = std::min(minY, w.y());
        maxX = std::max(maxX, w.x() + n.width);
        maxY = std::max(maxY, w.y() + n.height);
    }
    const double contentW = std::max(1.0, maxX - minX);
    const double contentH = std::max(1.0, maxY - minY);
    const double availW = std::max(40.0, viewWidth - margin * 2.0);
    const double availH = std::max(40.0, viewHeight - margin * 2.0);
    const double zoom = std::clamp(std::min(availW / contentW, availH / contentH), 0.1, 2.0);
    const double cx = (minX + maxX) * 0.5;
    const double cy = (minY + maxY) * 0.5;
    return {{QStringLiteral("vpX"), viewWidth * 0.5 - cx * zoom},
            {QStringLiteral("vpY"), viewHeight * 0.5 - cy * zoom},
            {QStringLiteral("zoom"), zoom}};
}

}  // namespace miaopic
