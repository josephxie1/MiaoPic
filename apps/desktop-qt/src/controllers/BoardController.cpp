#include "controllers/BoardController.h"

#include <QJsonArray>
#include <QJsonObject>
#include <QUrl>
#include <QUuid>

#include <algorithm>
#include <cmath>

#include "controllers/AppShellController.h"
#include "controllers/EngineController.h"
#include "controllers/LibraryController.h"
#include "miaopic_ffi.h"
#include "providers/MediaRegistry.h"

namespace miaopic {

BoardController::BoardController(QObject* parent)
    : QObject(parent), m_dirtyFlushTimer(this), m_nodesModel(this) {
    m_dirtyFlushTimer.setSingleShot(true);
    m_dirtyFlushTimer.setInterval(300);
    connect(&m_dirtyFlushTimer, &QTimer::timeout, this, &BoardController::flushDirtyPatch);
    connect(this, &BoardController::nodesChanged, this, &BoardController::activeTextStyleChanged);
    connect(this, &BoardController::selectionChanged, this, &BoardController::syncSelectionToModel);
    connect(this, &BoardController::selectionChanged, this, &BoardController::activeTextStyleChanged);
    connect(this, &BoardController::nodesChanged, this, &BoardController::activeImageStateChanged);
    connect(this, &BoardController::selectionChanged, this, &BoardController::activeImageStateChanged);
}

BoardController::~BoardController() {
    flushDirtyPatchSync();
}

void BoardController::initialize(EngineController* engineCtrl, LibraryController* libraryCtrl,
                                 MediaRegistry* mediaRegistry, AppShellController* shellCtrl) {
    m_engineCtrl = engineCtrl;
    m_libraryCtrl = libraryCtrl;
    m_mediaRegistry = mediaRegistry;
    m_shellCtrl = shellCtrl;
    if (m_libraryCtrl != nullptr) {
        connect(m_libraryCtrl, &LibraryController::libraryFlushBeforeSwitchRequested, this,
                [this]() {
                    if (m_boardOpen) {
                        flushDirtyPatchSync();
                    }
                });
        connect(m_libraryCtrl, &LibraryController::libraryAboutToSwitch, this, [this]() {
            if (m_boardOpen) {
                closeBoard();
            } else {
                ++m_loadSeq;
            }
            ++m_copySeq;
            m_nodeClipboard.clear();
            m_lastCopiedClipboardMarker.clear();
            ++m_reverseRefSeq;
            clearReverseRefBoards();
        });
    }
}

void BoardController::createBoard(const QString& name, const QString& bgStyle,
                                  bool openAfterCreate) {
    const QString trimmed = name.trimmed();
    if (trimmed.isEmpty() || !ensureWritable(QStringLiteral("createBoard"))) {
        emit boardCreateFailed(trimmed);
        return;
    }
    const uint64_t epoch = m_libraryCtrl->libraryEpoch();
    FfiAsync::dispatchOrFail(
        m_engineCtrl->engineHandle(), m_engineCtrl->dispatcher(), this, miaopic_board_create_async,
        [this, epoch, trimmed, openAfterCreate](const FfiCallResult& res) {
            if (m_libraryCtrl == nullptr || m_libraryCtrl->libraryEpoch() != epoch) return;
            if (!res.isOk()) {
                showToast(tr("创建白板失败：") + res.message, QStringLiteral("error"));
                emit boardCreateFailed(trimmed);
                return;
            }
            const QString id = JsonUtil::parseObject(res.payloadJsonUtf8)
                                   .value(QStringLiteral("id"))
                                   .toString();
            showToast(tr("已创建白板「%1」").arg(trimmed), QStringLiteral("ok"));
            m_libraryCtrl->notifyDataMutated();
            emit boardCreated(id, trimmed);
            if (openAfterCreate && !id.isEmpty()) openBoard(id);
        },
        [this, trimmed](const FfiCallResult&) { emit boardCreateFailed(trimmed); },
        m_libraryCtrl->currentDbPath().toUtf8().constData(), trimmed.toUtf8().constData(), nullptr,
        FfiAsync::cStrOrNull(bgStyle.toUtf8()));
}

void BoardController::renameBoard(const QString& boardId, const QString& newName) {
    const QString trimmed = newName.trimmed();
    if (boardId.isEmpty() || trimmed.isEmpty() || !ensureWritable(QStringLiteral("renameBoard"))) {
        return;
    }
    const uint64_t epoch = m_libraryCtrl->libraryEpoch();
    FfiAsync::dispatchJson(
        m_engineCtrl->engineHandle(), m_engineCtrl->dispatcher(), this, miaopic_board_rename_async,
        [this, epoch]() { return m_libraryCtrl != nullptr && m_libraryCtrl->libraryEpoch() == epoch; },
        [this, boardId, trimmed](const QJsonObject&) {
            if (m_boardId == boardId) {
                m_boardName = trimmed;
                emit boardStateChanged();
            }
            showToast(tr("白板已重命名为「%1」").arg(trimmed), QStringLiteral("ok"));
            m_libraryCtrl->notifyDataMutated();
        },
        [this](const FfiCallResult& res) {
            showToast(tr("重命名白板失败：") + res.message, QStringLiteral("error"));
        },
        m_libraryCtrl->currentDbPath().toUtf8().constData(), boardId.toUtf8().constData(),
        trimmed.toUtf8().constData());
}

void BoardController::deleteBoard(const QString& boardId) {
    if (boardId.isEmpty() || !ensureWritable(QStringLiteral("deleteBoard"))) return;
    const uint64_t epoch = m_libraryCtrl->libraryEpoch();
    FfiAsync::dispatchJson(
        m_engineCtrl->engineHandle(), m_engineCtrl->dispatcher(), this, miaopic_board_delete_async,
        [this, epoch]() { return m_libraryCtrl != nullptr && m_libraryCtrl->libraryEpoch() == epoch; },
        [this, boardId](const QJsonObject&) {
            if (m_boardId == boardId) closeBoard();
            showToast(tr("已删除白板"), QStringLiteral("info"));
            m_libraryCtrl->notifyDataMutated();
        },
        [this](const FfiCallResult& res) {
            showToast(tr("删除白板失败：") + res.message, QStringLiteral("error"));
        },
        m_libraryCtrl->currentDbPath().toUtf8().constData(), boardId.toUtf8().constData());
}

void BoardController::openBoard(const QString& boardId) {
    if (boardId.isEmpty() || m_engineCtrl == nullptr || !m_engineCtrl->engineHandle().isValid() ||
        m_libraryCtrl == nullptr || !m_libraryCtrl->libraryOpen()) {
        return;
    }
    if (m_boardOpen) flushDirtyPatchSync();
    m_patchPending = false;

    const uint64_t seq = ++m_loadSeq;
    const uint64_t epoch = m_libraryCtrl->libraryEpoch();
    const QString targetDbPath = m_libraryCtrl->currentDbPath();

    FfiAsync::dispatchJson(
        m_engineCtrl->engineHandle(), m_engineCtrl->dispatcher(), this, miaopic_board_load_async,
        [this, seq, epoch]() {
            return seq == m_loadSeq && m_libraryCtrl != nullptr &&
                   m_libraryCtrl->libraryEpoch() == epoch;
        },
        [this, epoch, targetDbPath, boardId](const QJsonObject& root) {
            // 若在异步加载新板期间用户仍编辑了旧板，切板覆盖前先同步刷盘防丢脏补丁
            if (m_boardOpen && m_boardId != boardId && !m_dirty.isEmpty()) {
                flushDirtyPatchSync();
            }
            const QJsonObject b = root.value(QStringLiteral("board")).toObject();
            const QJsonObject vp = b.value(QStringLiteral("viewport")).toObject();

            m_boardOpen = true;
            m_boardId = b.value(QStringLiteral("id")).toString(boardId);
            m_boardDbPath = targetDbPath;
            m_boardLibraryEpoch = epoch;
            m_boardName = b.value(QStringLiteral("name")).toString();
            m_bgStyle = b.value(QStringLiteral("bgStyle")).toString(QStringLiteral("dots"));
            m_vpX = vp.value(QStringLiteral("x")).toDouble(0.0);
            m_vpY = vp.value(QStringLiteral("y")).toDouble(0.0);
            m_vpZoom = std::clamp(vp.value(QStringLiteral("zoom")).toDouble(1.0), 0.1, 8.0);

            m_nodes.clear();
            const QJsonArray arr = root.value(QStringLiteral("nodes")).toArray();
            m_nodes.reserve(static_cast<size_t>(arr.size()));
            for (const QJsonValue& v : arr) {
                const QJsonObject o = v.toObject();
                BoardNodeItemData item;
                item.id = o.value(QStringLiteral("id")).toString();
                item.parentId = o.value(QStringLiteral("parentId")).toString();
                item.nodeType = o.value(QStringLiteral("nodeType")).toString();
                item.assetId = o.value(QStringLiteral("assetId")).toString();
                item.x = o.value(QStringLiteral("x")).toDouble();
                item.y = o.value(QStringLiteral("y")).toDouble();
                item.width = std::max(24.0, o.value(QStringLiteral("width")).toDouble(200.0));
                item.height = std::max(24.0, o.value(QStringLiteral("height")).toDouble(200.0));
                item.rotation = o.value(QStringLiteral("rotation")).toDouble();
                item.zIndex = o.value(QStringLiteral("zIndex")).toString();
                item.propsJson = o.value(QStringLiteral("propsJson")).toString(QStringLiteral("{}"));
                item.syncPropsCache();
                if (o.value(QStringLiteral("asset")).isObject()) {
                    const QJsonObject a = o.value(QStringLiteral("asset")).toObject();
                    item.assetFileName = a.value(QStringLiteral("fileName")).toString();
                    item.assetExt = a.value(QStringLiteral("ext")).toString();
                    item.assetAbsPath = a.value(QStringLiteral("absPath")).toString();
                    item.assetFileHash = a.value(QStringLiteral("fileHash")).toString();
                    item.naturalWidth = a.value(QStringLiteral("naturalWidth")).toDouble();
                    item.naturalHeight = a.value(QStringLiteral("naturalHeight")).toDouble();
                    item.assetOffline = a.value(QStringLiteral("isOffline")).toBool();
                    item.assetTrashed = a.value(QStringLiteral("isTrashed")).toBool();
                }
                m_nodes.push_back(std::move(item));
            }

            resetSessionTracking();
            rebuildNodeIndex();
            registerNodeAssets();
            rebuildNodesVariant();
            emit boardStateChanged();
            emit viewportChanged();
            emit selectionChanged();
            emit historyChanged();
            emit boardLoaded(m_boardId);
        },
        [this, boardId](const FfiCallResult& res) {
            const bool notFound =
                (res.code == MiaoFfiErrorCode_AssetNotFound) ||
                (res.codeStr == QStringLiteral("ERR_ASSET_NOT_FOUND"));
            if (notFound && m_boardOpen && m_boardId == boardId) {
                m_dirtyFlushTimer.stop();
                m_dirty.clear();
                m_inFlightDirty.clear();
                m_patchPending = false;
                m_patchInFlight = false;
                closeBoard();
            }
            showToast(tr("加载白板失败：") + res.message, QStringLiteral("error"));
        },
        targetDbPath.toUtf8().constData(), boardId.toUtf8().constData());
}

void BoardController::resetSessionTracking() {
    m_selectedIds.clear();
    m_selectedIdSet.clear();
    m_nodesModel.setSelectedNodeIds(m_selectedIdSet);
    m_dirty.clear();
    m_transformBefore.clear();
    m_styleBefore.clear();
    m_undoStack.clear();
    m_redoStack.clear();
}

void BoardController::syncSelectionToModel() {
    m_selectedIdSet = QSet<QString>(m_selectedIds.cbegin(), m_selectedIds.cend());
    m_nodesModel.setSelectedNodeIds(m_selectedIdSet);
}

void BoardController::closeBoard() {
    ++m_loadSeq;
    ++m_copySeq;
    if (m_boardOpen) {
        flushDirtyPatchSync();
        if (!m_dirty.isEmpty()) {
            qWarning("BoardController::closeBoard: closing board %s with unsaved dirty changes",
                     qPrintable(m_boardId));
        }
    }
    m_dirtyFlushTimer.stop();
    m_patchPending = false;
    m_boardOpen = false;
    m_boardId.clear();
    m_boardDbPath.clear();
    m_boardLibraryEpoch = 0;
    m_boardName.clear();
    m_nodes.clear();
    m_nodeIndexById.clear();
    m_nodesVariant.clear();
    m_nodesVariantDirty = false;
    m_nodesModel.syncFrom({});
    m_nodeClipboard.clear();
    m_lastCopiedClipboardMarker.clear();
    resetSessionTracking();
    emit boardStateChanged();
    emit nodesChanged();
    emit selectionChanged();
    emit historyChanged();
}

void BoardController::rebuildNodeIndex() {
    m_nodeIndexById.clear();
    m_nodeIndexById.reserve(static_cast<qsizetype>(m_nodes.size()));
    for (size_t i = 0; i < m_nodes.size(); ++i) {
        m_nodeIndexById.insert(m_nodes[i].id, static_cast<int>(i));
    }
}

QVariantList BoardController::nodes() const {
    if (m_nodesVariantDirty) {
        m_nodesVariant = m_nodesModel.toVariantList();
        m_nodesVariantDirty = false;
    }
    return m_nodesVariant;
}

BoardNodeModelRow BoardController::makeModelRow(const BoardNodeItemData& n) const {
    const QPointF wpos = computeWorldPos(n.id);
    const bool isMissing = (n.nodeType == QStringLiteral("image") && n.assetId.isEmpty());
    const bool hasValidAsset = (!isMissing && !n.assetOffline && !n.assetId.isEmpty());
    return BoardNodeModelRow{
        n.id,
        n.parentId,
        n.nodeType,
        n.assetId,
        n.x,
        n.y,
        wpos.x(),
        wpos.y(),
        n.width,
        n.height,
        n.rotation,
        n.zIndex,
        n.cachedTitle,
        n.cachedText,
        n.cachedFontSize,
        n.cachedBold,
        n.cachedItalic,
        n.cachedUnderline,
        n.cachedFontWeight,
        n.cachedTextColor,
        n.cachedBgColor,
        n.cachedBgOpacity,
        n.cachedBgRadius,
        n.cachedTextVariant,
        n.cachedTextAlign,
        n.cachedBorderColor,
        isNodeEffectivelyLocked(n.id),
        n.cachedFlipH,
        n.cachedFlipV,
        n.cachedGrayscale,
        n.cachedCropX,
        n.cachedCropY,
        n.cachedCropW,
        n.cachedCropH,
        n.cachedHasCrop,
        hasValidAsset ? QStringLiteral("image://miaopic-thumb/asset/") + n.assetId : QString(),
        hasValidAsset ? QStringLiteral("image://miaopic-preview/asset/") + n.assetId : QString(),
        (hasValidAsset && !n.assetAbsPath.isEmpty()) ? QUrl::fromLocalFile(n.assetAbsPath).toString()
                                                     : QString(),
        n.assetExt.toLower(),
        n.naturalWidth,
        n.naturalHeight,
        n.assetFileName,
        n.assetOffline,
        isMissing,
        m_selectedIdSet.contains(n.id),
    };
}

void BoardController::rebuildNodesVariant() {
    std::sort(m_nodes.begin(), m_nodes.end(),
              [](const BoardNodeItemData& a, const BoardNodeItemData& b) {
                  const bool af = (a.nodeType == QStringLiteral("frame"));
                  const bool bf = (b.nodeType == QStringLiteral("frame"));
                  if (af != bf) return af;
                  return a.zIndex != b.zIndex ? a.zIndex < b.zIndex : a.id < b.id;
              });
    rebuildNodeIndex();
    m_selectedIdSet = QSet<QString>(m_selectedIds.cbegin(), m_selectedIds.cend());
    m_nodesModel.setSelectedNodeIds(m_selectedIdSet);

    QVector<BoardNodeModelRow> rows;
    rows.reserve(static_cast<qsizetype>(m_nodes.size()));
    for (const BoardNodeItemData& n : m_nodes) rows.append(makeModelRow(n));
    m_nodesModel.syncFrom(std::move(rows));
    m_nodesVariantDirty = true;
    emit nodesChanged();
}

void BoardController::patchNodesGeometryInPlace(const QVector<int>& rows) {
    if (rows.isEmpty()) return;
    bool affectsSelectedText = false;
    bool affectsSelectedImage = false;
    for (const int row : rows) {
        if (row < 0 || static_cast<size_t>(row) >= m_nodes.size()) continue;
        const BoardNodeItemData& n = m_nodes[static_cast<size_t>(row)];
        const QPointF wpos = computeWorldPos(n.id);
        m_nodesModel.updateRowGeometry(row, n.x, n.y, wpos.x(), wpos.y(), n.width, n.height);
        if (m_selectedIdSet.contains(n.id)) {
            if (n.nodeType == QStringLiteral("text")) {
                affectsSelectedText = true;
            } else if (n.nodeType == QStringLiteral("image")) {
                affectsSelectedImage = true;
            }
        }
    }
    m_nodesVariantDirty = true;
    if (affectsSelectedText) emit activeTextStyleChanged();
    if (affectsSelectedImage) emit activeImageStateChanged();
}

void BoardController::patchNodesStyleInPlace(const QVector<int>& rows) {
    if (rows.isEmpty()) return;
    for (const int row : rows) {
        if (row >= 0 && static_cast<size_t>(row) < m_nodes.size()) {
            m_nodesModel.updateRowStyle(row, m_nodes[static_cast<size_t>(row)]);
        }
    }
    m_nodesVariantDirty = true;
    emit activeTextStyleChanged();
}

void BoardController::patchNodesVisualPropsInPlace(const QVector<int>& rows) {
    if (rows.isEmpty()) return;
    for (const int row : rows) {
        if (row >= 0 && static_cast<size_t>(row) < m_nodes.size()) {
            const BoardNodeItemData& n = m_nodes[static_cast<size_t>(row)];
            m_nodesModel.updateRowVisualProps(row, n, isNodeEffectivelyLocked(n.id));
        }
    }
    m_nodesVariantDirty = true;
    emit activeTextStyleChanged();
    emit activeImageStateChanged();
}

void BoardController::patchNodeTextInPlace(int row) {
    if (row < 0 || static_cast<size_t>(row) >= m_nodes.size()) return;
    const BoardNodeItemData& n = m_nodes[static_cast<size_t>(row)];
    m_nodesModel.updateRowText(row, n.cachedTitle, n.cachedText);
    m_nodesVariantDirty = true;
}

void BoardController::registerNodeAssets() {
    if (m_mediaRegistry == nullptr) return;
    QVector<QPair<QString, MediaSourceEntry>> entries;
    entries.reserve(static_cast<qsizetype>(m_nodes.size()));
    for (const BoardNodeItemData& n : m_nodes) {
        if (!n.assetId.isEmpty() && !n.assetAbsPath.isEmpty()) {
            entries.append({QStringLiteral("asset/") + n.assetId,
                            MediaSourceEntry{n.assetAbsPath, n.assetOffline, n.assetFileHash}});
        }
    }
    if (!entries.isEmpty()) m_mediaRegistry->upsertSources(entries);
}

QPointF BoardController::computeWorldPos(const QString& nodeId) const {
    double wx = 0.0;
    double wy = 0.0;
    constexpr int kStackLimit = 16;
    int visitedStack[kStackLimit];
    int visitedCount = 0;
    QSet<int> visitedOverflow;

    int idx = findNodeIndex(nodeId);
    while (idx >= 0) {
        bool seen = false;
        if (visitedCount < kStackLimit) {
            for (int i = 0; i < visitedCount; ++i) {
                if (visitedStack[i] == idx) {
                    seen = true;
                    break;
                }
            }
            if (!seen) visitedStack[visitedCount++] = idx;
        } else {
            if (visitedOverflow.isEmpty()) {
                for (int i = 0; i < visitedCount; ++i) visitedOverflow.insert(visitedStack[i]);
            }
            if (visitedOverflow.contains(idx)) {
                seen = true;
            } else {
                visitedOverflow.insert(idx);
            }
        }
        if (seen) break;
        const BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
        wx += n.x;
        wy += n.y;
        idx = n.parentId.isEmpty() ? -1 : findNodeIndex(n.parentId);
    }
    return QPointF(wx, wy);
}

int BoardController::findNodeIndex(const QString& nodeId) const {
    if (const auto it = m_nodeIndexById.constFind(nodeId); it != m_nodeIndexById.constEnd()) {
        const int idx = it.value();
        if (idx >= 0 && static_cast<size_t>(idx) < m_nodes.size() &&
            m_nodes[static_cast<size_t>(idx)].id == nodeId) {
            return idx;
        }
    }
    for (size_t i = 0; i < m_nodes.size(); ++i) {
        if (m_nodes[i].id == nodeId) return static_cast<int>(i);
    }
    return -1;
}

QString BoardController::makeNodeId() {
    return QStringLiteral("bn_") + QUuid::createUuid().toString(QUuid::WithoutBraces).left(12);
}

bool BoardController::canEditInMemory() const {
    return m_boardOpen && m_libraryCtrl != nullptr && m_libraryCtrl->libraryOpen() &&
           !m_libraryCtrl->readOnly();
}

bool BoardController::ensureWritable(const QString& action) {
    Q_UNUSED(action);
    if (m_engineCtrl == nullptr || !m_engineCtrl->engineHandle().isValid() ||
        m_libraryCtrl == nullptr || !m_libraryCtrl->libraryOpen()) {
        return false;
    }
    if (m_libraryCtrl->readOnly()) {
        showToast(tr("当前素材库处于只读模式，禁止修改白板"), QStringLiteral("error"));
        return false;
    }
    return true;
}

void BoardController::showToast(const QString& msg, const QString& tone) {
    if (m_shellCtrl == nullptr) return;
    if (m_shellCtrl->boardDetached()) {
        m_shellCtrl->showToastForTarget(msg, tone, QStringLiteral("board"));
    } else {
        m_shellCtrl->showToast(msg, tone);
    }
}

}  // namespace miaopic
