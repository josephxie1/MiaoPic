#include "controllers/BoardController.h"

#include <QJsonObject>

#include <algorithm>
#include <cmath>
#include <optional>

namespace miaopic {

namespace {

bool isHexDigit(QChar c) {
    const ushort u = c.unicode();
    return (u >= '0' && u <= '9') || (u >= 'a' && u <= 'f') || (u >= 'A' && u <= 'F');
}

/// 校验并规范化 `#RRGGBB` 颜色字符串；空字符串表示恢复主题默认；非法字符串返回 std::nullopt。
std::optional<QString> normalizeHexColor(const QString& raw) {
    QString s = raw.trimmed();
    if (s.isEmpty()) return QString();
    if (s.startsWith(QLatin1Char('#'))) s = s.mid(1);
    if (s.size() == 3) {
        if (!std::all_of(s.cbegin(), s.cend(), isHexDigit)) return std::nullopt;
        QString expanded;
        expanded.reserve(7);
        expanded.append(QLatin1Char('#'));
        for (const QChar ch : s) {
            const QChar up = ch.toUpper();
            expanded.append(up);
            expanded.append(up);
        }
        return expanded;
    }
    if (s.size() != 6 || !std::all_of(s.cbegin(), s.cend(), isHexDigit)) return std::nullopt;
    return QLatin1Char('#') + s.toUpper();
}

}  // namespace

QVariantMap BoardController::nodeById(const QString& nodeId) const {
    if (nodeId.isEmpty()) return {};
    const int idx = findNodeIndex(nodeId);
    return idx >= 0 ? m_nodesModel.rowVariantMap(idx) : QVariantMap{};
}

QStringList BoardController::selectedTextNodeIds() const {
    QStringList out;
    for (const QString& id : m_selectedIds) {
        const int idx = findNodeIndex(id);
        if (idx >= 0 && m_nodes[static_cast<size_t>(idx)].nodeType == QStringLiteral("text")) {
            out.append(id);
        }
    }
    return out;
}

bool BoardController::hasSelectedTextNode() const { return activeSelectedTextNode() != nullptr; }

const BoardNodeItemData* BoardController::activeSelectedTextNode() const {
    for (const QString& id : m_selectedIds) {
        const int idx = findNodeIndex(id);
        if (idx >= 0 && m_nodes[static_cast<size_t>(idx)].nodeType == QStringLiteral("text")) {
            return &m_nodes[static_cast<size_t>(idx)];
        }
    }
    return nullptr;
}

QRectF BoardController::selectedTextWorldRect() const {
    bool hasAny = false;
    double minX = 0.0, minY = 0.0, maxX = 0.0, maxY = 0.0;
    for (const QString& id : m_selectedIds) {
        const int idx = findNodeIndex(id);
        if (idx < 0) continue;
        const BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
        if (n.nodeType != QStringLiteral("text")) continue;
        const QPointF wp = computeWorldPos(n.id);
        if (!hasAny) {
            minX = wp.x();
            minY = wp.y();
            maxX = wp.x() + n.width;
            maxY = wp.y() + n.height;
            hasAny = true;
        } else {
            minX = std::min(minX, wp.x());
            minY = std::min(minY, wp.y());
            maxX = std::max(maxX, wp.x() + n.width);
            maxY = std::max(maxY, wp.y() + n.height);
        }
    }
    return hasAny ? QRectF(minX, minY, std::max(1.0, maxX - minX), std::max(1.0, maxY - minY))
                  : QRectF();
}

QString BoardController::activeTextNodeId() const { auto* n = activeSelectedTextNode(); return n ? n->id : QString(); }
int BoardController::activeTextFontSize() const { auto* n = activeSelectedTextNode(); return n ? static_cast<int>(std::round(n->cachedFontSize)) : 14; }
bool BoardController::activeTextBold() const { auto* n = activeSelectedTextNode(); return n && (n->cachedBold || n->cachedFontWeight >= 700); }
bool BoardController::activeTextItalic() const { auto* n = activeSelectedTextNode(); return n && n->cachedItalic; }
bool BoardController::activeTextUnderline() const { auto* n = activeSelectedTextNode(); return n && n->cachedUnderline; }
int BoardController::activeTextFontWeight() const { auto* n = activeSelectedTextNode(); return !n ? 400 : (n->cachedFontWeight > 0 ? n->cachedFontWeight : (n->cachedBold ? 700 : 400)); }
QString BoardController::activeTextColor() const { auto* n = activeSelectedTextNode(); return n ? n->cachedTextColor : QString(); }
QString BoardController::activeTextBgColor() const { auto* n = activeSelectedTextNode(); return n ? n->cachedBgColor : QString(); }
int BoardController::activeTextBgOpacityPercent() const { auto* n = activeSelectedTextNode(); return n ? static_cast<int>(std::round(n->cachedBgOpacity * 100.0)) : 100; }
int BoardController::activeTextBgRadius() const { auto* n = activeSelectedTextNode(); return n ? static_cast<int>(std::round(n->cachedBgRadius)) : 8; }

bool BoardController::applyTextStylePatchInMemory(const QStringList& nodeIds,
                                                  const QVariantMap& stylePatch) {
    if (!m_boardOpen || nodeIds.isEmpty() || stylePatch.isEmpty()) return false;

    bool anyChanged = false;
    QSet<QString> seen;
    for (const QString& id : nodeIds) {
        if (id.isEmpty() || seen.contains(id)) continue;
        seen.insert(id);
        const int idx = findNodeIndex(id);
        if (idx < 0 || isNodeEffectivelyLocked(id)) continue;
        BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
        if (n.nodeType != QStringLiteral("text")) continue;

        QJsonObject obj = JsonUtil::parseObject(n.propsJson);
        auto patchDouble = [&](const QString& key, double lo, double hi, double scale) {
            if (!stylePatch.contains(key)) return;
            bool ok = false;
            const double val = stylePatch.value(key).toDouble(&ok);
            if (ok && std::isfinite(val)) {
                obj.insert(key, std::round(std::clamp(val, lo, hi) * scale) / scale);
            }
        };
        auto patchBool = [&](const QString& key) {
            if (stylePatch.contains(key)) obj.insert(key, stylePatch.value(key).toBool());
        };
        auto patchHex = [&](const QString& key) {
            if (!stylePatch.contains(key)) return;
            if (const auto norm = normalizeHexColor(stylePatch.value(key).toString())) {
                if (norm->isEmpty()) {
                    obj.remove(key);
                } else {
                    obj.insert(key, *norm);
                }
            }
        };

        patchDouble(QStringLiteral("fontSize"), 8.0, 200.0, 1.0);
        patchBool(QStringLiteral("bold"));
        patchBool(QStringLiteral("italic"));
        patchBool(QStringLiteral("underline"));
        if (stylePatch.contains(QStringLiteral("fontWeight"))) {
            bool ok = false;
            const int w = stylePatch.value(QStringLiteral("fontWeight")).toInt(&ok);
            if (ok) {
                if (w <= 0) {
                    obj.remove(QStringLiteral("fontWeight"));
                } else {
                    obj.insert(QStringLiteral("fontWeight"), std::clamp(w, 100, 900));
                }
            }
        }
        patchHex(QStringLiteral("textColor"));
        patchHex(QStringLiteral("bgColor"));
        patchDouble(QStringLiteral("bgOpacity"), 0.0, 1.0, 100.0);
        patchDouble(QStringLiteral("bgRadius"), 0.0, 64.0, 1.0);
        if (stylePatch.contains(QStringLiteral("variant"))) {
            const QString v = stylePatch.value(QStringLiteral("variant")).toString();
            if (v == QStringLiteral("plain") || v == QStringLiteral("sticky")) {
                obj.insert(QStringLiteral("variant"), v);
            }
        }
        if (stylePatch.contains(QStringLiteral("textAlign"))) {
            const QString a = stylePatch.value(QStringLiteral("textAlign")).toString();
            if (a == QStringLiteral("left") || a == QStringLiteral("center") ||
                a == QStringLiteral("right")) {
                obj.insert(QStringLiteral("textAlign"), a);
            }
        }

        const QString nextJson = JsonUtil::toCompactString(obj);
        if (nextJson != n.propsJson) {
            n.propsJson = nextJson;
            n.syncPropsCache();
            markDirtyUpsert(n.id);
            anyChanged = true;
        }
    }
    return anyChanged;
}

QHash<QString, BoardNodeItemData> BoardController::snapshotTextNodes(
    const QStringList& nodeIds) const {
    QHash<QString, BoardNodeItemData> snap;
    for (const QString& id : nodeIds) {
        const int idx = findNodeIndex(id);
        if (idx >= 0 && m_nodes[static_cast<size_t>(idx)].nodeType == QStringLiteral("text") &&
            !isNodeEffectivelyLocked(id)) {
            snap.insert(id, m_nodes[static_cast<size_t>(idx)]);
        }
    }
    return snap;
}

void BoardController::commitStyleDiff(const QHash<QString, BoardNodeItemData>& beforeMap,
                                      bool patchInPlace) {
    BoardUndoEntry u;
    QVector<int> affected;
    for (auto it = beforeMap.cbegin(); it != beforeMap.cend(); ++it) {
        const int idx = findNodeIndex(it.key());
        if (idx < 0) continue;
        const BoardNodeItemData& after = m_nodes[static_cast<size_t>(idx)];
        if (after.propsJson != it.value().propsJson) {
            u.beforeNodes.insert(it.key(), it.value());
            u.afterNodes.insert(it.key(), after);
            affected.append(idx);
        }
    }
    if (!u.afterNodes.isEmpty()) {
        pushUndo(std::move(u));
        if (patchInPlace) patchNodesStyleInPlace(affected);
        flushDirtyPatch();
    } else if (patchInPlace) {
        patchNodesStyleInPlace(affected);
        flushDirtyPatch();
    }
}

void BoardController::beginStyleEdit(const QStringList& nodeIds) {
    if (!m_boardOpen || nodeIds.isEmpty() || !ensureWritable(QStringLiteral("beginStyleEdit"))) {
        return;
    }
    if (!m_styleBefore.isEmpty()) commitStyleEdit();
    m_styleBefore = snapshotTextNodes(nodeIds);
}

void BoardController::previewTextStyle(const QStringList& nodeIds, const QVariantMap& stylePatch) {
    if (!m_boardOpen || nodeIds.isEmpty() || !ensureWritable(QStringLiteral("previewTextStyle"))) {
        return;
    }
    if (m_styleBefore.isEmpty()) beginStyleEdit(nodeIds);
    if (applyTextStylePatchInMemory(nodeIds, stylePatch)) {
        QVector<int> affected;
        affected.reserve(nodeIds.size());
        for (const QString& id : nodeIds) {
            const int idx = findNodeIndex(id);
            if (idx >= 0 && !affected.contains(idx)) affected.append(idx);
        }
        patchNodesStyleInPlace(affected);
        scheduleDirtyFlush();
    }
}

void BoardController::commitStyleEdit() {
    if (m_styleBefore.isEmpty()) return;
    const auto before = std::exchange(m_styleBefore, {});
    commitStyleDiff(before, false);
}

void BoardController::updateTextStyle(const QStringList& nodeIds, const QVariantMap& stylePatch) {
    if (!m_boardOpen || nodeIds.isEmpty() || stylePatch.isEmpty() ||
        !ensureWritable(QStringLiteral("updateTextStyle"))) {
        return;
    }
    if (!m_styleBefore.isEmpty()) commitStyleEdit();
    const auto beforeMap = snapshotTextNodes(nodeIds);
    if (beforeMap.isEmpty()) {
        for (const QString& id : nodeIds) {
            const int idx = findNodeIndex(id);
            if (idx >= 0 && m_nodes[static_cast<size_t>(idx)].nodeType == QStringLiteral("text") &&
                isNodeEffectivelyLocked(id)) {
                showToast(tr("所选文字节点已锁定，无法修改样式"), QStringLiteral("info"));
                break;
            }
        }
        return;
    }
    if (!applyTextStylePatchInMemory(nodeIds, stylePatch)) return;
    commitStyleDiff(beforeMap, true);
}

void BoardController::resetTextStyle(const QStringList& nodeIds) {
    if (!m_boardOpen || nodeIds.isEmpty() || !ensureWritable(QStringLiteral("resetTextStyle"))) {
        return;
    }
    if (!m_styleBefore.isEmpty()) commitStyleEdit();

    static const QStringList kStyleKeys = {
        QStringLiteral("fontSize"),   QStringLiteral("bold"),      QStringLiteral("italic"),
        QStringLiteral("underline"),  QStringLiteral("fontWeight"), QStringLiteral("textColor"),
        QStringLiteral("bgColor"),    QStringLiteral("bgOpacity"), QStringLiteral("bgRadius"),
        QStringLiteral("variant"),    QStringLiteral("textAlign"),
    };

    BoardUndoEntry u;
    QVector<int> affected;
    QSet<QString> seen;
    int lockedSkipped = 0;
    for (const QString& id : nodeIds) {
        if (id.isEmpty() || seen.contains(id)) continue;
        seen.insert(id);
        const int idx = findNodeIndex(id);
        if (idx < 0) continue;
        BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
        if (n.nodeType != QStringLiteral("text")) continue;
        if (isNodeEffectivelyLocked(id)) {
            ++lockedSkipped;
            continue;
        }

        QJsonObject obj = JsonUtil::parseObject(n.propsJson);
        for (const QString& key : kStyleKeys) obj.remove(key);
        const QString nextJson = JsonUtil::toCompactString(obj);
        if (nextJson != n.propsJson) {
            u.beforeNodes.insert(n.id, n);
            n.propsJson = nextJson;
            n.syncPropsCache();
            u.afterNodes.insert(n.id, n);
            markDirtyUpsert(n.id);
            affected.append(idx);
        }
    }
    if (!affected.isEmpty()) {
        pushUndo(std::move(u));
        patchNodesStyleInPlace(affected);
        flushDirtyPatch();
    } else if (lockedSkipped > 0) {
        showToast(tr("所选文字节点已锁定，无法重置样式"), QStringLiteral("info"));
    }
}

void BoardController::applySelectedTextPatch(const QVariantMap& patch, bool previewOnly) {
    const QStringList ids = selectedTextNodeIds();
    if (ids.isEmpty()) return;
    if (previewOnly) {
        previewTextStyle(ids, patch);
    } else {
        updateTextStyle(ids, patch);
    }
}

void BoardController::toggleSelectedTextBold() {
    const bool next = !activeTextBold();
    applySelectedTextPatch(
        {{QStringLiteral("bold"), next}, {QStringLiteral("fontWeight"), next ? 700 : 0}});
}

void BoardController::setSelectedTextFontWeight(int weight, bool previewOnly) {
    const int clamped = std::clamp(weight, 100, 900);
    applySelectedTextPatch(
        {{QStringLiteral("fontWeight"), clamped}, {QStringLiteral("bold"), clamped >= 700}},
        previewOnly);
}

void BoardController::setSelectedTextBgColor(const QString& hex, bool previewOnly) {
    QVariantMap patch{{QStringLiteral("bgColor"), hex}};
    if (!hex.trimmed().isEmpty() && activeTextBgOpacityPercent() <= 0) {
        patch.insert(QStringLiteral("bgOpacity"), 1.0);
    }
    applySelectedTextPatch(patch, previewOnly);
}

}  // namespace miaopic
