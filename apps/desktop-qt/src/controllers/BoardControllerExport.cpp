#include "controllers/BoardController.h"

#include <QClipboard>
#include <QFont>
#include <QGuiApplication>
#include <QImage>
#include <QJsonObject>
#include <QMimeData>
#include <QUuid>

#include <algorithm>
#include <cmath>
#include <limits>
#include <utility>

#include "controllers/AppShellController.h"
#include "controllers/BoardExportHelper.h"
#include "controllers/EngineController.h"
#include "controllers/LibraryController.h"
#include "miaopic_ffi.h"
#include "providers/MediaImageProvider.h"
#include "providers/MediaRegistry.h"

namespace miaopic {

namespace {

constexpr const char* kBoardClipboardMime = "application/x-miaopic-board-nodes";

}  // namespace

void BoardController::copyImageNodeBitmapInternal(const QString& nodeId, bool includeBoardNodes,
                                                  const QString& boardMarker) {
    const int idx = findNodeIndex(nodeId);
    if (idx < 0) return;
    const BoardNodeItemData n = m_nodes[static_cast<size_t>(idx)];
    if (n.nodeType != QStringLiteral("image") || n.assetId.isEmpty() || n.assetOffline ||
        n.assetAbsPath.isEmpty()) {
        showToast(tr("无法复制位图：原图离线或已缺失"), QStringLiteral("error"));
        return;
    }

    const QString cacheRoot = m_mediaRegistry != nullptr ? m_mediaRegistry->cacheRoot() : QString();
    const uint64_t copySeq = ++m_copySeq;

    UiAsync::runOnPool(
        nullptr, this,
        [n, cacheRoot]() {
            MediaLoadState st;
            QImage decoded = decodeRustPreviewToImage(n.assetAbsPath, cacheRoot, 2560, &st,
                                                      n.assetFileHash);
            if (decoded.isNull()) {
                return std::pair<QImage, QString>{
                    {}, st.errorMessage.isEmpty() ? tr("位图解码失败") : st.errorMessage};
            }
            QImage finalImg = applyNodeImageEffects(decoded, n.cachedHasCrop, n.cachedCropX,
                                                    n.cachedCropY, n.cachedCropW, n.cachedCropH,
                                                    n.cachedFlipH, n.cachedFlipV, n.cachedGrayscale,
                                                    n.rotation, true);
            return std::pair<QImage, QString>{std::move(finalImg), QString()};
        },
        [this, copySeq, includeBoardNodes, boardMarker](std::pair<QImage, QString> res) {
            if (copySeq != m_copySeq) return;
            if (includeBoardNodes && (!m_boardOpen || m_lastCopiedClipboardMarker != boardMarker ||
                                      m_nodeClipboard.empty())) {
                return;
            }
            auto& [img, err] = res;
            if (img.isNull()) {
                showToast(tr("复制位图失败：") + err, QStringLiteral("error"));
                return;
            }
            if (QClipboard* cb = QGuiApplication::clipboard(); cb != nullptr) {
                if (includeBoardNodes) {
                    const QMimeData* cur = cb->mimeData();
                    if (cur == nullptr ||
                        !cur->hasFormat(QString::fromLatin1(kBoardClipboardMime)) ||
                        QString::fromUtf8(cur->data(QString::fromLatin1(kBoardClipboardMime))) !=
                            boardMarker) {
                        return;
                    }
                }
                auto* mime = new QMimeData();
                mime->setImageData(img);
                if (includeBoardNodes && !boardMarker.isEmpty()) {
                    mime->setData(QString::fromLatin1(kBoardClipboardMime), boardMarker.toUtf8());
                }
                cb->setMimeData(mime);
            }
            showToast(tr("已复制图片位图（%1×%2）").arg(img.width()).arg(img.height()),
                      QStringLiteral("ok"));
        });
}

void BoardController::copySelectedNodesToClipboard() {
    if (!m_boardOpen || m_selectedIds.isEmpty()) return;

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

    m_nodeClipboard.clear();
    m_nodeClipboard.reserve(static_cast<size_t>(srcIds.size()));
    for (const QString& id : srcIds) {
        const int idx = findNodeIndex(id);
        if (idx < 0) continue;
        BoardNodeItemData snap = m_nodes[static_cast<size_t>(idx)];
        if (!snap.parentId.isEmpty() && !srcSet.contains(snap.parentId)) {
            const QPointF w = computeWorldPos(snap.id);
            snap.parentId.clear();
            snap.x = w.x();
            snap.y = w.y();
        }
        m_nodeClipboard.push_back(std::move(snap));
    }

    ++m_copySeq;
    const QString marker = QUuid::createUuid().toString(QUuid::WithoutBraces);
    m_lastCopiedClipboardMarker = marker;

    if (m_selectedIds.size() == 1) {
        const int idx = findNodeIndex(m_selectedIds.first());
        if (idx >= 0) {
            const BoardNodeItemData& n = m_nodes[static_cast<size_t>(idx)];
            if (n.nodeType == QStringLiteral("image") && !n.assetId.isEmpty() && !n.assetOffline) {
                // 先同步写入白板节点标记，确保紧随其后的 Ctrl+V 不会误读旧系统剪贴板
                if (QClipboard* cb = QGuiApplication::clipboard(); cb != nullptr) {
                    auto* mime = new QMimeData();
                    mime->setData(QString::fromLatin1(kBoardClipboardMime), marker.toUtf8());
                    cb->setMimeData(mime);
                }
                copyImageNodeBitmapInternal(n.id, true, marker);
                return;
            }
            if (n.nodeType == QStringLiteral("text")) {
                if (QClipboard* cb = QGuiApplication::clipboard(); cb != nullptr) {
                    auto* mime = new QMimeData();
                    mime->setText(n.cachedText);
                    mime->setData(QString::fromLatin1(kBoardClipboardMime), marker.toUtf8());
                    cb->setMimeData(mime);
                }
                showToast(tr("已复制纯文本与节点到剪贴板"), QStringLiteral("ok"));
                return;
            }
        }
    }

    if (QClipboard* cb = QGuiApplication::clipboard(); cb != nullptr) {
        auto* mime = new QMimeData();
        mime->setData(QString::fromLatin1(kBoardClipboardMime), marker.toUtf8());
        cb->setMimeData(mime);
    }
    showToast(tr("已复制 %n 个白板节点", nullptr, static_cast<int>(m_selectedIds.size())),
              QStringLiteral("ok"));
}

bool BoardController::canPaste() const {
    if (!m_nodeClipboard.empty()) return true;
    const QClipboard* cb = QGuiApplication::clipboard();
    if (cb == nullptr) return false;
    const QMimeData* mime = cb->mimeData();
    if (mime == nullptr) return false;
    return mime->hasImage() || mime->hasText() || mime->hasFormat(QString::fromLatin1(kBoardClipboardMime));
}

void BoardController::pasteAtWorld(double worldX, double worldY) {
    if (!m_boardOpen || !ensureWritable(QStringLiteral("paste"))) return;
    const QClipboard* cb = QGuiApplication::clipboard();
    const QMimeData* mime = cb != nullptr ? cb->mimeData() : nullptr;

    const bool hasBoardMarker =
        !m_lastCopiedClipboardMarker.isEmpty() && mime != nullptr &&
        mime->hasFormat(QString::fromLatin1(kBoardClipboardMime)) &&
        QString::fromUtf8(mime->data(QString::fromLatin1(kBoardClipboardMime))) ==
            m_lastCopiedClipboardMarker;

    // 1) 优先粘贴刚复制的白板内部节点集合
    if ((hasBoardMarker || (mime == nullptr)) && !m_nodeClipboard.empty()) {
        double minX = std::numeric_limits<double>::infinity();
        double minY = std::numeric_limits<double>::infinity();
        for (const BoardNodeItemData& n : m_nodeClipboard) {
            if (n.parentId.isEmpty()) {
                minX = std::min(minX, n.x);
                minY = std::min(minY, n.y);
            }
        }
        if (!std::isfinite(minX)) minX = 0.0;
        if (!std::isfinite(minY)) minY = 0.0;

        QHash<QString, QString> idMap;
        for (const BoardNodeItemData& n : m_nodeClipboard) idMap.insert(n.id, makeNodeId());

        BoardUndoEntry u;
        QStringList newSel;
        QString topZ = currentMaxZ();
        for (const BoardNodeItemData& src : m_nodeClipboard) {
            BoardNodeItemData copy = src;
            copy.id = idMap.value(src.id);
            if (!copy.parentId.isEmpty() && idMap.contains(copy.parentId)) {
                copy.parentId = idMap.value(copy.parentId);
            } else {
                copy.parentId.clear();
                copy.x = worldX + (src.x - minX);
                copy.y = worldY + (src.y - minY);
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
            if (copy.parentId.isEmpty()) newSel.append(copy.id);
        }
        if (!u.addedIds.isEmpty()) {
            pushUndo(std::move(u));
            m_selectedIds = newSel.isEmpty() ? u.addedIds : newSel;
            registerNodeAssets();
            rebuildNodesVariant();
            emit selectionChanged();
            flushDirtyPatch();
        }
        return;
    }

    // 2) 系统剪贴板截图/位图 -> 异步入库并自动放置到当前白板坐标
    if (cb != nullptr) {
        const QImage img = cb->image();
        if (!img.isNull()) {
            const QString dbPath = m_libraryCtrl->currentDbPath();
            const uint64_t epoch = m_libraryCtrl->libraryEpoch();
            const QString bid = m_boardId;
            UiAsync::runOnPool(
                nullptr, this, [img]() { return encodeQImageToPngBytes(img); },
                [this, dbPath, epoch, bid, worldX, worldY](QByteArray pngBytes) {
                    if (pngBytes.isEmpty()) {
                        showToast(tr("剪贴板位图编码失败"), QStringLiteral("error"));
                        return;
                    }
                    if (!m_boardOpen || m_boardId != bid || m_libraryCtrl == nullptr ||
                        !m_libraryCtrl->libraryOpen() || m_libraryCtrl->readOnly() ||
                        m_libraryCtrl->libraryEpoch() != epoch || m_engineCtrl == nullptr ||
                        !m_engineCtrl->engineHandle().isValid()) {
                        return;
                    }
                    FfiAsync::dispatchOrFail(
                        m_engineCtrl->engineHandle(), m_engineCtrl->dispatcher(), this,
                        miaopic_import_clipboard_async,
                        [this, epoch, bid, worldX, worldY](const FfiCallResult& res) {
                            if (!res.isOk()) {
                                showToast(tr("粘贴截图入库失败：") + res.message,
                                          QStringLiteral("error"));
                                return;
                            }
                            if (!m_boardOpen || m_boardId != bid || m_libraryCtrl == nullptr ||
                                !m_libraryCtrl->libraryOpen() || m_libraryCtrl->readOnly() ||
                                m_libraryCtrl->libraryEpoch() != epoch) {
                                return;
                            }
                            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
                            const QString aid = obj.value(QStringLiteral("assetId")).toString();
                            const double nw = obj.value(QStringLiteral("width")).toDouble();
                            const double nh = obj.value(QStringLiteral("height")).toDouble();
                            const QString absPath = obj.value(QStringLiteral("absPath")).toString();
                            const QString fileHash = obj.value(QStringLiteral("fileHash")).toString();
                            const QString fileName = obj.value(QStringLiteral("fileName")).toString();
                            m_libraryCtrl->notifyDataMutated();
                            if (aid.isEmpty()) return;

                            BoardNodeItemData n;
                            n.id = makeNodeId();
                            n.nodeType = QStringLiteral("image");
                            n.assetId = aid;
                            n.x = worldX;
                            n.y = worldY;
                            const double aspect = (nw > 0.0 && nh > 0.0) ? (nw / nh) : 1.0;
                            double initW = 280.0;
                            double initH = initW / aspect;
                            if (initH > 520.0) {
                                initH = 520.0;
                                initW = std::max(40.0, initH * aspect);
                            }
                            n.width = initW;
                            n.height = std::max(40.0, initH);
                            n.zIndex = nextLocalTopZ();
                            n.naturalWidth = nw;
                            n.naturalHeight = nh;
                            n.assetAbsPath = absPath;
                            n.assetFileHash = fileHash;
                            n.assetFileName = fileName;
                            n.assetExt = QStringLiteral("png");

                            BoardUndoEntry u;
                            u.addedIds.append(n.id);
                            u.afterNodes.insert(n.id, n);
                            m_nodeIndexById.insert(n.id, static_cast<int>(m_nodes.size()));
                            m_nodes.push_back(n);
                            m_dirty.nodeCount = true;
                            markDirtyUpsert(n.id);
                            pushUndo(std::move(u));
                            m_selectedIds = {n.id};
                            registerNodeAssets();
                            rebuildNodesVariant();
                            emit selectionChanged();
                            flushDirtyPatch();
                            showToast(tr("已粘贴截图并自动入库"), QStringLiteral("ok"));
                        },
                        [this](const FfiCallResult& sub) {
                            showToast(sub.message, QStringLiteral("error"));
                        },
                        dbPath.toUtf8().constData(),
                        reinterpret_cast<const uint8_t*>(pngBytes.constData()),
                        static_cast<uintptr_t>(pngBytes.size()), nullptr, nullptr);
                });
            return;
        }

        // 3) 系统剪贴板纯文本 -> 新建文字注释节点
        const QString text = cb->text().trimmed();
        if (!text.isEmpty()) {
            addTextNode(text, worldX, worldY, 260.0, 110.0);
            return;
        }
    }

    showToast(tr("剪贴板中没有可粘贴的白板节点、截图或文本"), QStringLiteral("info"));
}

void BoardController::exportNodesAsCollagePng(const QStringList& nodeIds,
                                              const QString& outputPathOrUrl, double scale) {
    if (!m_boardOpen || nodeIds.isEmpty()) return;
    QString localPath = AppPaths::toCleanLocalPath(outputPathOrUrl);
    if (localPath.isEmpty()) return;
    if (!localPath.endsWith(QStringLiteral(".png"), Qt::CaseInsensitive)) {
        localPath += QStringLiteral(".png");
    }

    QSet<QString> targetSet(nodeIds.begin(), nodeIds.end());
    for (const QString& id : nodeIds) {
        const int idx = findNodeIndex(id);
        if (idx >= 0 && m_nodes[static_cast<size_t>(idx)].nodeType == QStringLiteral("frame")) {
            for (const QString& cid : collectDescendantIds(id)) targetSet.insert(cid);
        }
    }

    std::vector<CollageNodeSnap> snaps;
    snaps.reserve(static_cast<size_t>(targetSet.size()));
    for (const BoardNodeItemData& n : m_nodes) {
        if (targetSet.contains(n.id)) snaps.push_back(makeCollageNodeSnap(n, computeWorldPos(n.id)));
    }
    if (snaps.empty()) return;

    const QString cacheRoot = m_mediaRegistry != nullptr ? m_mediaRegistry->cacheRoot() : QString();
    const double reqScale = std::clamp(scale, 1.0, 4.0);
    // 在 GUI 线程显式捕获字体族，避免后台线程默认构造 QFont 跨线程访问 QGuiApplication::font()
    const QString baseFontFamily =
        (m_shellCtrl != nullptr && !m_shellCtrl->uiFontFamily().isEmpty())
            ? m_shellCtrl->uiFontFamily()
            : (QGuiApplication::instance() != nullptr ? QGuiApplication::font().family()
                                                      : QStringLiteral("Sans Serif"));

    // 在 GUI 主线程预先光栅化所有 Frame 标题与 Text 节点文字图层，确保后台 QThreadPool 零 QFont/QPainter::drawText 调用
    prerenderCollageTextLayersOnGui(snaps, reqScale, baseFontFamily);

    UiAsync::runOnPool(
        nullptr, this,
        [snaps = std::move(snaps), reqScale, localPath, cacheRoot]() {
            return renderAndSaveCollagePng(snaps, reqScale, localPath, cacheRoot);
        },
        [this, localPath](CollageExportResult res) {
            if (res.saved) {
                const QString msg =
                    tr("已导出高清拼图 PNG（%1×%2）").arg(res.width).arg(res.height);
                showToast(msg, QStringLiteral("ok"));
                emit exportCompleted(true, localPath, msg);
            } else {
                const QString msg = tr("导出拼图 PNG 失败，请检查目标路径权限");
                showToast(msg, QStringLiteral("error"));
                emit exportCompleted(false, localPath, msg);
            }
        });
}

}  // namespace miaopic
