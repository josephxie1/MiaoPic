#include "controllers/TransferController.h"

#include <QClipboard>
#include <QColorSpace>
#include <QCoreApplication>
#include <QDateTime>
#include <QDesktopServices>
#include <QDir>
#include <QDrag>
#include <QFile>
#include <QFileInfo>
#include <QFont>
#include <QGuiApplication>
#include <QImage>
#include <QJsonArray>
#include <QJsonDocument>
#include <QMimeData>
#include <QPainter>
#include <QPainterPath>
#include <QPixmap>
#include <QProcess>
#include <QQuickItem>
#include <QQuickWindow>
#include <QScreen>
#include <QVariantList>
#include <QVariantMap>

#include <algorithm>
#include <cmath>

#ifdef Q_OS_WIN
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <objbase.h>
#include <shlobj.h>
#ifdef _MSC_VER
#pragma comment(lib, "ole32.lib")
#pragma comment(lib, "shell32.lib")
#endif
#endif

#include "controllers/AppShellController.h"
#include "controllers/ColorController.h"
#include "controllers/LibraryController.h"
#include "controllers/OrganizeController.h"
#include "miaopic_ffi.h"
#include "providers/MediaImageProvider.h"
#include "providers/MediaRegistry.h"

namespace miaopic {

namespace {

bool isExtInList(const QString& extLower, std::initializer_list<const char*> exts) {
    return std::any_of(exts.begin(), exts.end(),
                       [&](const char* e) { return extLower == QLatin1String(e); });
}

bool isRawExtension(const QString& extLower) {
    return isExtInList(extLower, {"dng", "cr2", "cr3", "crw", "nef", "nrw", "arw", "srf",
                                  "sr2", "raf", "orf", "rw2", "pef", "srw", "3fr", "fff",
                                  "iiq", "rwl", "erf", "dcr", "kdc", "mrw", "x3f", "raw"});
}

QImage decodeViaRustPreview(const QString& absPath, const QString& cacheRoot, QString* outErr) {
    MediaLoadState st;
    const QImage img = decodeRustPreviewToImage(absPath, cacheRoot, 2560, &st);
    if (img.isNull()) {
        if (outErr != nullptr) {
            *outErr = st.errorMessage.isEmpty() ? QCoreApplication::translate("MiaoPic", "Rust 预览解码失败") : st.errorMessage;
        }
        return {};
    }
    QImage owned = img.convertToFormat(QImage::Format_ARGB32);
    owned.setColorSpace(QColorSpace::SRgb);
    return owned;
}

void cleanupOldDragSessions(const QString& dragRootDir, qint64 maxAgeSecs = 1800) {
    QDir root(dragRootDir);
    if (!root.exists()) return;
    const QDateTime cutoff = QDateTime::currentDateTimeUtc().addSecs(-maxAgeSecs);
    for (const QFileInfo& info : root.entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot)) {
        if (info.lastModified().toUTC() < cutoff) {
            QDir(info.absoluteFilePath()).removeRecursively();
        }
    }
}

QString uniqueTargetPath(const QDir& sessionDir, const QString& fileName) {
    const QString direct = sessionDir.filePath(fileName);
    if (!QFileInfo::exists(direct)) return direct;
    const QFileInfo fi(fileName);
    const QString stem = fi.completeBaseName();
    const QString suffix = fi.suffix();
    for (int i = 1; i < 10000; ++i) {
        const QString cand = sessionDir.filePath(
            suffix.isEmpty() ? QStringLiteral("%1 (%2)").arg(stem).arg(i)
                             : QStringLiteral("%1 (%2).%3").arg(stem).arg(i).arg(suffix));
        if (!QFileInfo::exists(cand)) return cand;
    }
    return direct;
}

QPixmap makeDragBadgePixmap(int count, const QString& firstName, double dpr, QPoint* outHotSpot) {
    const double effDpr = std::clamp(dpr, 1.0, 4.0);
    constexpr int w = 196;
    constexpr int h = 36;
    QPixmap pm(qRound(w * effDpr), qRound(h * effDpr));
    pm.setDevicePixelRatio(effDpr);
    pm.fill(Qt::transparent);
    QPainter p(&pm);
    p.setRenderHint(QPainter::Antialiasing, true);
    p.setBrush(QColor(0x20, 0x20, 0x24, 238));
    p.setPen(QPen(QColor(0x3B, 0x82, 0xF6), 1.0));
    p.drawRoundedRect(QRectF(0.5, 0.5, w - 1.0, h - 1.0), 10.0, 10.0);
    p.setPen(QColor(0xF3, 0xF4, 0xF6));
    QFont f = p.font();
    f.setPixelSize(12);
    f.setWeight(QFont::Medium);
    p.setFont(f);
    const QString label = count > 1
                              ? QCoreApplication::translate("MiaoPic", "复制 %n 张原图", nullptr, count)
                              : (firstName.isEmpty()
                                     ? QCoreApplication::translate("MiaoPic", "复制原图")
                                     //: 拖出素材时跟随鼠标的提示，后面直接拼接文件名（如「复制 photo.jpg」），请保留结尾的空格
                                     : (QCoreApplication::translate("MiaoPic", "复制 ") + firstName));
    const QString elided = p.fontMetrics().elidedText(label, Qt::ElideRight, w - 22);
    p.drawText(QRect(11, 0, w - 22, h), Qt::AlignVCenter | Qt::AlignLeft, elided);
    if (outHotSpot != nullptr) *outHotSpot = QPoint(14, h / 2);
    return pm;
}

QPixmap makeDragPreviewPixmap(const QImage& thumb, int count, const QString& firstName, double dpr,
                              QPoint* outHotSpot) {
    if (thumb.isNull()) return makeDragBadgePixmap(count, firstName, dpr, outHotSpot);

    const double effDpr = std::clamp(dpr, 1.0, 4.0);
    constexpr int canvasW = 92;
    constexpr int canvasH = 92;
    constexpr int cardSize = 72;
    constexpr int cardX = 8;
    constexpr int cardY = 12;
    constexpr double cardRadius = 10.0;

    QPixmap pm(qRound(canvasW * effDpr), qRound(canvasH * effDpr));
    pm.setDevicePixelRatio(effDpr);
    pm.fill(Qt::transparent);

    QPainter p(&pm);
    p.setRenderHint(QPainter::Antialiasing, true);
    p.setRenderHint(QPainter::SmoothPixmapTransform, true);

    // 多选叠卡底片层，直观反馈一次拖出多张原图
    if (count > 1) {
        p.save();
        p.translate(cardX + cardSize * 0.5 + 4.0, cardY + cardSize * 0.5 - 3.0);
        p.rotate(4.5);
        const QRectF backRect(-cardSize * 0.5, -cardSize * 0.5, cardSize, cardSize);
        p.setBrush(QColor(0x28, 0x2A, 0x30, 210));
        p.setPen(QPen(QColor(255, 255, 255, 75), 1.0));
        p.drawRoundedRect(backRect, cardRadius, cardRadius);
        p.restore();
    }

    // 柔和环境底影
    p.setPen(Qt::NoPen);
    p.setBrush(QColor(0, 0, 0, 44));
    p.drawRoundedRect(QRectF(cardX + 1.0, cardY + 4.0, cardSize, cardSize), cardRadius + 1.0,
                      cardRadius + 1.0);
    p.setBrush(QColor(0, 0, 0, 28));
    p.drawRoundedRect(QRectF(cardX, cardY + 2.0, cardSize, cardSize), cardRadius + 0.5,
                      cardRadius + 0.5);

    const QRectF cardRect(cardX, cardY, cardSize, cardSize);
    QPainterPath clipPath;
    clipPath.addRoundedRect(cardRect, cardRadius, cardRadius);

    p.save();
    p.setClipPath(clipPath);
    p.fillRect(cardRect, QColor(0x1E, 0x1F, 0x24));

    const double srcW = std::max(1, thumb.width());
    const double srcH = std::max(1, thumb.height());
    const double scale = std::max(cardSize / srcW, cardSize / srcH);
    const double drawW = srcW * scale;
    const double drawH = srcH * scale;
    const QRectF targetRect(cardX + (cardSize - drawW) * 0.5, cardY + (cardSize - drawH) * 0.5,
                            drawW, drawH);
    p.drawImage(targetRect, thumb);
    p.restore();

    // 外描边与内高光
    p.setBrush(Qt::NoBrush);
    p.setPen(QPen(QColor(255, 255, 255, 195), 1.25));
    p.drawRoundedRect(cardRect.adjusted(0.6, 0.6, -0.6, -0.6), cardRadius - 0.5, cardRadius - 0.5);

    // 多选计数徽章
    if (count > 1) {
        const QString badgeText = count > 99 ? QStringLiteral("99+") : QString::number(count);
        QFont f = p.font();
        f.setPixelSize(11);
        f.setWeight(QFont::DemiBold);
        p.setFont(f);
        const int textW = p.fontMetrics().horizontalAdvance(badgeText);
        const int badgeH = 20;
        const int badgeW = std::max(20, textW + 12);
        const QRectF badgeRect(std::min<double>(canvasW - badgeW - 2.0, cardX + cardSize - badgeW * 0.65),
                               std::max<double>(2.0, cardY - 6.0), badgeW, badgeH);
        p.setBrush(QColor(0x3B, 0x82, 0xF6));
        p.setPen(QPen(QColor(255, 255, 255, 235), 1.5));
        p.drawRoundedRect(badgeRect, badgeH * 0.5, badgeH * 0.5);
        p.setPen(Qt::white);
        p.drawText(badgeRect, Qt::AlignCenter, badgeText);
    }

    if (outHotSpot != nullptr) *outHotSpot = QPoint(14, 16);
    return pm;
}

class AssetDragMimeData final : public QMimeData {
public:
    AssetDragMimeData(const TransferController* owner, QStringList assetIds,
                      bool includeInternalFormat, bool advertiseUrls,
                      std::shared_ptr<std::atomic_bool> outUrlsBuilt,
                      std::shared_ptr<std::atomic_bool> outUrlsEmpty)
        : m_owner(owner),
          m_assetIds(std::move(assetIds)),
          m_advertiseUrls(advertiseUrls),
          m_urlsBuiltFlag(std::move(outUrlsBuilt)),
          m_urlsEmptyFlag(std::move(outUrlsEmpty)) {
        if (includeInternalFormat) {
            QJsonArray arr;
            for (const QString& id : m_assetIds) arr.append(id);
            setData(TransferController::kInternalAssetDragMime,
                    QJsonDocument(arr).toJson(QJsonDocument::Compact));
        }
#ifdef Q_OS_WIN
        if (m_advertiseUrls) {
            // 显式声明 Win32 CFSTR_PREFERREDDROPEFFECT = DROPEFFECT_COPY (1)，确保资源管理器/微信/QQ 等严格执行复制而非移动
            constexpr uint32_t kWinDropEffectCopy = 1U;
            static_assert(sizeof(kWinDropEffectCopy) == 4);
            setData(TransferController::kWinPreferredDropEffectMime,
                    QByteArray(reinterpret_cast<const char*>(&kWinDropEffectCopy),
                               sizeof(kWinDropEffectCopy)));
        }
#endif
    }

    [[nodiscard]] QStringList formats() const override {
        QStringList list = QMimeData::formats();
        if (hasUriList() && !list.contains(QStringLiteral("text/uri-list"))) {
            list.append(QStringLiteral("text/uri-list"));
        }
        return list;
    }

    [[nodiscard]] bool hasFormat(const QString& mimeType) const override {
        if (mimeType == QLatin1String("text/uri-list")) return hasUriList();
        return QMimeData::hasFormat(mimeType);
    }

protected:
    [[nodiscard]] QVariant retrieveData(const QString& mimeType, QMetaType type) const override {
        // 阻断 Qt 基类将 text/uri-list 隐式降级为 text/plain：避免微信/QQ/浏览器富文本输入框误将 file:/// 路径当文字粘贴
        if (mimeType == QLatin1String("text/plain") ||
            mimeType.startsWith(QLatin1String("text/plain;"))) {
            return {};
        }
        if (mimeType == QLatin1String("text/uri-list")) {
            if (!m_advertiseUrls) return {};
            ensureUrlsResolved();
            if (m_cachedUrls.isEmpty()) return {};
            if (type.id() == QMetaType::QByteArray || type.id() == QMetaType::QString) {
                QByteArray encoded;
                for (const QUrl& u : m_cachedUrls) {
                    encoded += u.toEncoded();
                    encoded += "\r\n";
                }
                return type.id() == QMetaType::QString ? QVariant(QString::fromUtf8(encoded))
                                                       : QVariant(encoded);
            }
            if (type == QMetaType::fromType<QList<QUrl>>()) {
                return QVariant::fromValue(m_cachedUrls);
            }
            QVariantList varList;
            varList.reserve(m_cachedUrls.size());
            for (const QUrl& u : m_cachedUrls) varList.append(QVariant::fromValue(u));
            return varList;
        }
        return QMimeData::retrieveData(mimeType, type);
    }

private:
    [[nodiscard]] bool hasUriList() const {
        if (!m_advertiseUrls) return false;
        return !m_urlsResolved || !m_cachedUrls.isEmpty();
    }

    void ensureUrlsResolved() const {
        if (m_urlsResolved) return;
        m_urlsResolved = true;
        if (m_owner != nullptr) {
            m_cachedUrls = m_owner->buildDragUrls(m_assetIds);
        }
        if (m_urlsBuiltFlag) m_urlsBuiltFlag->store(true, std::memory_order_relaxed);
        if (m_urlsEmptyFlag) m_urlsEmptyFlag->store(m_cachedUrls.isEmpty(), std::memory_order_relaxed);
    }

    QPointer<const TransferController> m_owner;
    QStringList m_assetIds;
    bool m_advertiseUrls = false;
    std::shared_ptr<std::atomic_bool> m_urlsBuiltFlag;
    std::shared_ptr<std::atomic_bool> m_urlsEmptyFlag;
    mutable bool m_urlsResolved = false;
    mutable QList<QUrl> m_cachedUrls;
};

}  // namespace

TransferController::TransferController(QObject* parent)
    : QObject(parent),
      m_lightboxTrimTimer(this),
      m_preloadGen(std::make_shared<std::atomic<uint64_t>>(0)) {
    m_lightboxTrimTimer.setSingleShot(true);
    m_lightboxTrimTimer.setInterval(5000);
    connect(&m_lightboxTrimTimer, &QTimer::timeout, this, [this]() {
        if (m_registry != nullptr) m_registry->clearPreviewCache();
    });
}

void TransferController::scheduleLightboxCacheTrim() {
    cancelPendingPreloads();
    m_lightboxTrimTimer.start(5000);
}

TransferController::~TransferController() {
    if (m_preloadGen) m_preloadGen->fetch_add(1, std::memory_order_relaxed);
    cancelPendingPreloads();
}

void TransferController::cancelPendingPreloads() {
    if (m_registry != nullptr) {
        for (const auto& [k, c] : m_activePreloadSdr) m_registry->cancelSdrPreviewWaiter(k, c);
        for (const auto& [k, c] : m_activePreloadHdr) m_registry->cancelHdrPreviewWaiter(k, c);
    } else {
        for (const auto& [k, c] : m_activePreloadSdr) {
            if (c) c->store(true, std::memory_order_relaxed);
        }
        for (const auto& [k, c] : m_activePreloadHdr) {
            if (c) c->store(true, std::memory_order_relaxed);
        }
    }
    m_activePreloadSdr.clear();
    m_activePreloadHdr.clear();
}

void TransferController::initialize(LibraryController* libraryCtrl, MediaRegistry* registry,
                                    QThreadPool* decodePool, AppShellController* shellCtrl,
                                    OrganizeController* organizeCtrl) {
    m_libraryCtrl = libraryCtrl;
    m_registry = registry;
    m_pool = decodePool;
    m_shellCtrl = shellCtrl;
    m_organizeCtrl = organizeCtrl;
}

bool TransferController::resolveOnlinePath(const QString& assetId, QString* outPath,
                                           QString* outExt, QString* outName, QString* outErr,
                                           bool checkDiskExists) const {
    if (assetId.isEmpty()) {
        if (outErr != nullptr) *outErr = tr("未选中素材");
        return false;
    }
    QString absPath;
    QString ext;
    QString name;
    bool offline = false;

    if (m_libraryCtrl != nullptr) {
        if (const QVariantMap meta = m_libraryCtrl->assetById(assetId); !meta.isEmpty()) {
            absPath = meta.value(QStringLiteral("absPath")).toString();
            ext = meta.value(QStringLiteral("ext")).toString().toLower();
            name = meta.value(QStringLiteral("fileName")).toString();
            offline = meta.value(QStringLiteral("isOffline")).toBool();
        }
    }
    if (absPath.isEmpty() && m_registry != nullptr) {
        MediaSourceEntry entry;
        if (m_registry->lookupSource(QStringLiteral("asset/") + assetId, &entry)) {
            absPath = entry.sourcePath;
            offline = entry.forceOffline;
            const QFileInfo fi(absPath);
            ext = fi.suffix().toLower();
            name = fi.fileName();
        }
    }
    if (offline) {
        if (outErr != nullptr) *outErr = tr("素材所在磁盘卷已离线，无法读取原图");
        return false;
    }
    if (absPath.isEmpty() || (checkDiskExists && !QFileInfo::exists(absPath))) {
        if (outErr != nullptr) *outErr = tr("原图文件不存在或路径已失效");
        return false;
    }
    if (outPath != nullptr) *outPath = absPath;
    if (outExt != nullptr) *outExt = ext;
    if (outName != nullptr) *outName = name;
    return true;
}

void TransferController::copyBitmapToClipboard(const QString& assetId) {
    QString absPath;
    QString err;
    if (!resolveOnlinePath(assetId, &absPath, nullptr, nullptr, &err)) {
        showToast(tr("复制位图失败：") + err, QStringLiteral("error"));
        emit copyBitmapCompleted(assetId, false, err);
        return;
    }

    const uint64_t seq = ++m_copySeq;
    m_busyCopy = true;
    emit busyChanged();
    const QString cacheRoot = m_registry != nullptr ? m_registry->cacheRoot() : QString();

    UiAsync::runOnPool(
        m_pool, this,
        [absPath, cacheRoot]() {
            QString decodeErr;
            QImage img = decodeViaRustPreview(absPath, cacheRoot, &decodeErr);
            return std::pair<QImage, QString>{std::move(img), std::move(decodeErr)};
        },
        [this, seq, assetId](std::pair<QImage, QString> res) {
            if (seq != m_copySeq) return;
            m_busyCopy = false;
            emit busyChanged();
            auto& [img, decodeErr] = res;
            if (img.isNull()) {
                const QString msg = decodeErr.isEmpty() ? tr("位图解码失败") : decodeErr;
                showToast(tr("复制位图失败：") + msg, QStringLiteral("error"));
                emit copyBitmapCompleted(assetId, false, msg);
                return;
            }
            if (QClipboard* cb = QGuiApplication::clipboard(); cb != nullptr) cb->setImage(img);
            const QString okMsg =
                tr("已复制位图到剪贴板（%1×%2）").arg(img.width()).arg(img.height());
            showToast(okMsg, QStringLiteral("ok"));
            emit copyBitmapCompleted(assetId, true, okMsg);
        },
        2);
}

QList<QUrl> TransferController::buildDragUrls(const QStringList& assetIds) const {
    static std::atomic<uint64_t> s_dragSessionSeq{0};
    static std::atomic<qint64> s_lastCleanupMs{0};
    QList<QUrl> urls;
    urls.reserve(assetIds.size());

    QString sessionDirPath;
    bool sessionReady = false;
    auto ensureSessionDir = [&]() -> bool {
        if (sessionReady) return true;
        const QString baseRoot =
            (m_registry != nullptr && !m_registry->cacheRoot().isEmpty())
                ? QDir(m_registry->cacheRoot()).filePath(QStringLiteral("drag-out"))
                : QDir::temp().filePath(QStringLiteral("MiaoPic-DragOut"));
        const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
        const uint64_t seq = s_dragSessionSeq.fetch_add(1, std::memory_order_relaxed) + 1;
        sessionDirPath = QDir(baseRoot).filePath(QStringLiteral("%1-%2").arg(nowMs).arg(seq));
        sessionReady = QDir().mkpath(sessionDirPath);
        qint64 prevCleanup = s_lastCleanupMs.load(std::memory_order_relaxed);
        if (nowMs - prevCleanup >= 60'000 &&
            s_lastCleanupMs.compare_exchange_strong(prevCleanup, nowMs,
                                                    std::memory_order_relaxed)) {
            if (QThreadPool* targetPool = m_pool != nullptr ? m_pool : QThreadPool::globalInstance();
                targetPool != nullptr) {
                targetPool->start(
                    QRunnable::create([baseRoot]() { cleanupOldDragSessions(baseRoot); }));
            }
        }
        return sessionReady;
    };

    // 跨卷硬链接失败时仅对极小文件执行微秒级同步拷贝兜底，大文件直接回落原路径，严禁在 GUI 线程同步拷贝多 MB 原图
    constexpr qint64 kMaxSyncFallbackCopySingleBytes = 512LL * 1024;
    constexpr qint64 kMaxSyncFallbackCopyTotalBytes = 1024LL * 1024;
    qint64 syncFallbackCopiedBytes = 0;

    for (const QString& id : assetIds) {
        QString absPath;
        QString extLower;
        QString origName;
        if (!resolveOnlinePath(id, &absPath, &extLower, &origName, nullptr)) continue;
        const QString cleanAbs = QDir::cleanPath(absPath);
        const QFileInfo srcFi(cleanAbs);
        const QString diskName = srcFi.fileName();
        const QString desiredName = AppPaths::sanitizeFileName(origName, extLower, diskName, false);
        if (diskName == desiredName) {
            urls.append(QUrl::fromLocalFile(cleanAbs));
            continue;
        }
        if (ensureSessionDir()) {
            const QString stagedPath = uniqueTargetPath(QDir(sessionDirPath), desiredName);
            bool staged = false;
#ifdef Q_OS_WIN
            const std::wstring wDst = QDir::toNativeSeparators(stagedPath).toStdWString();
            const std::wstring wSrc = QDir::toNativeSeparators(cleanAbs).toStdWString();
            staged = (CreateHardLinkW(wDst.c_str(), wSrc.c_str(), nullptr) != FALSE);
#endif
            if (!staged) {
                const qint64 sz = srcFi.size();
                if (sz >= 0 && sz <= kMaxSyncFallbackCopySingleBytes &&
                    syncFallbackCopiedBytes + sz <= kMaxSyncFallbackCopyTotalBytes &&
                    QFile::copy(cleanAbs, stagedPath)) {
                    staged = true;
                    syncFallbackCopiedBytes += sz;
                }
            }
            if (staged) {
                urls.append(QUrl::fromLocalFile(QDir::cleanPath(stagedPath)));
                continue;
            }
        }
        urls.append(QUrl::fromLocalFile(cleanAbs));
    }
    return urls;
}

bool TransferController::hasAnyOnlineAsset(const QStringList& assetIds,
                                           bool checkDiskExists) const {
    for (const QString& id : assetIds) {
        if (resolveOnlinePath(id, nullptr, nullptr, nullptr, nullptr, checkDiskExists)) {
            return true;
        }
    }
    return false;
}

std::unique_ptr<QMimeData> TransferController::createDragMimeData(
    const QStringList& assetIds, bool includeInternalFormat,
    std::shared_ptr<std::atomic_bool> outUrlsBuilt,
    std::shared_ptr<std::atomic_bool> outUrlsEmpty) const {
    const bool advertiseUrls = hasAnyOnlineAsset(assetIds, false);
    return std::make_unique<AssetDragMimeData>(this, assetIds, includeInternalFormat, advertiseUrls,
                                               std::move(outUrlsBuilt), std::move(outUrlsEmpty));
}

QImage TransferController::lookupCachedDragThumb(const QString& assetId) const {
    if (m_registry == nullptr || assetId.isEmpty()) return {};
    const QString key = QStringLiteral("asset/") + assetId;

    // 1) 优先零磁盘 I/O 命中 Rust 缩略图内存 LRU（画廊刚可见的卡片几乎 100% 命中）
    MediaSourceEntry srcEntry;
    const QString cacheRoot = m_registry->cacheRoot();
    if (!cacheRoot.isEmpty() && m_registry->lookupSource(key, &srcEntry) && !srcEntry.forceOffline) {
        const QByteArray aidUtf8 = key.toUtf8();
        const QByteArray srcUtf8 = srcEntry.sourcePath.toUtf8();
        const QByteArray cacheUtf8 = cacheRoot.toUtf8();
        const QByteArray hashUtf8 = srcEntry.fileHash.trimmed().toUtf8();
        const uint32_t bucket = m_registry->recommendedBucket();
        const uint8_t tier = m_registry->thumbTier();
        const uint8_t displayTier = m_registry->displayTier();
        const uint32_t dispEdge =
            m_libraryCtrl != nullptr
                ? static_cast<uint32_t>(std::max(0, m_libraryCtrl->displayThumbEdge()))
                : 0U;

        auto tryHit = [&](uint32_t reqEdge) -> QImage {
            const MiaoFfiThumbRequest req{aidUtf8.constData(),
                                          srcUtf8.constData(),
                                          cacheUtf8.constData(),
                                          hashUtf8.isEmpty() ? nullptr : hashUtf8.constData(),
                                          bucket,
                                          tier,
                                          displayTier,
                                          0,
                                          0,
                                          reqEdge,
                                          true};
            MiaoFfiImageResult hit = miaopic_thumb_try_mem_hit(req);
            QImage img;
            if (hit.status.code == MiaoFfiErrorCode_Ok && hit.rgba_ptr != nullptr &&
                hit.width > 0 && hit.height > 0) {
                img = wrapRustRgba8Image(hit.rgba_ptr, hit.rgba_len, hit.rgba_cap,
                                         hit.rgba_arc_ctx, hit.width, hit.height,
                                         hit.premultiplied);
            }
            miaopic_ffi_image_result_free(hit);
            return img;
        };

        if (dispEdge > 0) {
            if (QImage img = tryHit(dispEdge); !img.isNull()) return img;
        }
        if (QImage img = tryHit(0); !img.isNull()) return img;
    }

    // 2) 兜底查内存高清预览 LRU（如从灯箱“↗ 拖出”启动时）
    QImage preview;
    if (m_registry->lookupPreviewImage(key, &preview) && !preview.isNull()) return preview;
    return {};
}

void TransferController::markInternalDropHandled() {
    m_internalDropHandled = true;
}

bool TransferController::startExternalFileDrag(const QStringList& assetIds, QObject* sourceObject) {
    return executeAssetDrag(assetIds, sourceObject, false);
}

bool TransferController::startGalleryCardDrag(const QStringList& assetIds, QObject* sourceObject) {
    return executeAssetDrag(assetIds, sourceObject, true);
}

bool TransferController::executeAssetDrag(const QStringList& assetIds, QObject* sourceObject,
                                          bool allowInternalTargets) {
    if (assetIds.isEmpty() || m_externalDragActive) return false;

    const bool writable = (m_libraryCtrl != nullptr && !m_libraryCtrl->readOnly());
    const bool hasOnline = hasAnyOnlineAsset(assetIds, !allowInternalTargets);
    if (!hasOnline && (!allowInternalTargets || !writable)) {
        showToast(tr("所选素材均处于离线或不可访问状态，无法拖出原图"),
                  QStringLiteral("error"));
        return false;
    }

    double dpr = 1.0;
    if (auto* item = qobject_cast<QQuickItem*>(sourceObject);
        item != nullptr && item->window() != nullptr &&
        item->window()->effectiveDevicePixelRatio() > 0.25) {
        dpr = static_cast<double>(item->window()->effectiveDevicePixelRatio());
    } else if (m_shellCtrl != nullptr && m_shellCtrl->windowDpr() > 0.25) {
        dpr = m_shellCtrl->windowDpr();
    } else if (const QScreen* scr = QGuiApplication::primaryScreen(); scr != nullptr) {
        dpr = static_cast<double>(scr->devicePixelRatio());
    }

    QString firstName;
    resolveOnlinePath(assetIds.first(), nullptr, nullptr, &firstName, nullptr, false);
    if (firstName.isEmpty() && m_libraryCtrl != nullptr) {
        firstName =
            m_libraryCtrl->assetById(assetIds.first()).value(QStringLiteral("fileName")).toString();
    }
    const QImage thumb = lookupCachedDragThumb(assetIds.first());
    QPoint hotSpot(14, 16);
    const QPixmap dragPm =
        makeDragPreviewPixmap(thumb, static_cast<int>(assetIds.size()), firstName, dpr, &hotSpot);

    auto urlsBuilt = std::make_shared<std::atomic_bool>(false);
    auto urlsEmpty = std::make_shared<std::atomic_bool>(false);
    std::unique_ptr<QMimeData> mime = createDragMimeData(assetIds, true, urlsBuilt, urlsEmpty);

    // Qt 规范要求 QDrag 必须堆分配（嵌套 drag->exec() 期间父对象销毁时避免对栈地址 delete）
    auto* drag = new QDrag(sourceObject != nullptr ? sourceObject : static_cast<QObject*>(this));
    drag->setMimeData(mime.release());
    drag->setPixmap(dragPm);
    drag->setHotSpot(hotSpot);

    m_externalDragActive = true;
    m_internalDropHandled = false;
    m_activeDragAssetIds = assetIds;
    emit externalDragChanged();

    const bool startedOrganizeDrag =
        allowInternalTargets && writable && m_organizeCtrl != nullptr;
    if (startedOrganizeDrag) {
        m_organizeCtrl->beginCardDrag(assetIds, 0.0, 0.0);
    }

    QPointer<TransferController> self(this);
    // 严格仅允许 Qt::CopyAction（禁止 MoveAction），保证拖到资源管理器/微信/QQ/浏览器时始终是复制原图
    drag->exec(Qt::CopyAction, Qt::CopyAction);

    if (!self) return true;
    const bool handledInternally = m_internalDropHandled;
    m_externalDragActive = false;
    m_internalDropHandled = false;
    m_activeDragAssetIds.clear();
    emit externalDragChanged();
    if (startedOrganizeDrag && m_organizeCtrl != nullptr) {
        m_organizeCtrl->cancelCardDrag();
    }

    if (!handledInternally && urlsBuilt->load(std::memory_order_relaxed) &&
        urlsEmpty->load(std::memory_order_relaxed)) {
        showToast(tr("原图文件不存在或所在磁盘卷已离线，无法拖出复制"),
                  QStringLiteral("error"));
    }
    return true;
}

bool TransferController::openWithDefaultApp(const QString& assetId) {
    QString absPath;
    QString err;
    if (!resolveOnlinePath(assetId, &absPath, nullptr, nullptr, &err)) {
        showToast(tr("打开原图失败：") + err, QStringLiteral("error"));
        return false;
    }
    if (!QDesktopServices::openUrl(QUrl::fromLocalFile(absPath))) {
        showToast(tr("系统无法调用默认程序打开该文件"), QStringLiteral("error"));
        return false;
    }
    return true;
}

bool TransferController::revealInExplorer(const QString& assetId) {
    QString absPath;
    QString err;
    if (!resolveOnlinePath(assetId, &absPath, nullptr, nullptr, &err)) {
        showToast(tr("定位原图失败：") + err, QStringLiteral("error"));
        return false;
    }
#ifdef Q_OS_WIN
    const QString nativePath = QDir::toNativeSeparators(QFileInfo(absPath).absoluteFilePath());
    const HRESULT coHr = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE);
    const bool needCoUninit = (coHr == S_OK || coHr == S_FALSE);
    bool ok = false;
    if (PIDLIST_ABSOLUTE pidl =
            ILCreateFromPathW(reinterpret_cast<LPCWSTR>(nativePath.utf16()));
        pidl != nullptr) {
        ok = SUCCEEDED(SHOpenFolderAndSelectItems(pidl, 0, nullptr, 0));
        ILFree(pidl);
    }
    if (needCoUninit) {
        CoUninitialize();
    }
    if (!ok) {
        ok = QDesktopServices::openUrl(QUrl::fromLocalFile(QFileInfo(absPath).absolutePath()));
    }
#else
    const bool ok = QDesktopServices::openUrl(QUrl::fromLocalFile(QFileInfo(absPath).absolutePath()));
#endif
    if (!ok) showToast(tr("无法启动资源管理器定位该文件"), QStringLiteral("error"));
    return ok;
}

void TransferController::preloadPreviewNeighbors(const QStringList& assetIds) {
    enqueuePreloads(assetIds, true);
}

void TransferController::preloadGallerySelection(const QString& assetId) {
    if (assetId.isEmpty()) return;
    enqueuePreloads({assetId}, false);
}

void TransferController::enqueuePreloads(const QStringList& assetIds, bool keepLightboxCacheAlive) {
    if (keepLightboxCacheAlive) {
        m_lightboxTrimTimer.stop();
    } else if (!m_lightboxTrimTimer.isActive()) {
        // 画廊仅单击选中但未打开灯箱：15 秒后自动清空预览 LRU，避免 64–96MB 预览缓存常驻泄漏
        m_lightboxTrimTimer.start(15'000);
    }
    if (m_registry == nullptr || m_registry->cacheRoot().isEmpty()) return;
    const uint64_t nextGen = m_preloadGen->fetch_add(1, std::memory_order_relaxed) + 1;
    cancelPendingPreloads();

    QThreadPool* targetPool = m_pool != nullptr ? m_pool : QThreadPool::globalInstance();
    const QString cacheRoot = m_registry->cacheRoot();
    QPointer<TransferController> self(this);
    auto genRef = m_preloadGen;
    const bool softProofEnabled =
        (ColorController::singletonSlot() != nullptr &&
         ColorController::singletonSlot()->softProofEnabled());

    auto notifyDone = [self, genRef, nextGen](const QString& assetId, bool ok) {
        if (!genRef || genRef->load(std::memory_order_relaxed) != nextGen) return;
        UiAsync::postToGui(self, [self, assetId, ok]() { emit self->preloadCompleted(assetId, ok); });
    };

    for (const QString& id : assetIds) {
        QString absPath;
        QString extLower;
        if (!resolveOnlinePath(id, &absPath, &extLower, nullptr, nullptr, false)) continue;

        bool isOversized = false;
        bool useHdr = isRawExtension(extLower) || softProofEnabled;
        if (m_libraryCtrl != nullptr) {
            const QVariantMap meta = m_libraryCtrl->assetById(id);
            const int natW = meta.value(QStringLiteral("naturalWidth")).toInt();
            const int natH = meta.value(QStringLiteral("naturalHeight")).toInt();
            if (natW > 8192 || natH > 8192 ||
                static_cast<int64_t>(natW) * static_cast<int64_t>(natH) > 64'000'000LL) {
                isOversized = true;
            }
            if (!useHdr && !meta.isEmpty()) {
                const QString hdrType = meta.value(QStringLiteral("hdrType")).toString();
                const QString colorMode =
                    meta.value(QStringLiteral("colorMode")).toString().toUpper();
                const int bitDepth = meta.value(QStringLiteral("bitDepth"), 8).toInt();
                const QString iccLower =
                    meta.value(QStringLiteral("iccProfile")).toString().toLower();
                const QString colorBadge = meta.value(QStringLiteral("colorBadge")).toString();
                const bool isHdr = meta.value(QStringLiteral("isHdr")).toBool() ||
                                   (!hdrType.isEmpty() && hdrType != QStringLiteral("none"));
                const bool hasWideIcc = !iccLower.isEmpty() &&
                                        !iccLower.contains(QStringLiteral("srgb")) &&
                                        iccLower != QStringLiteral("grayscale");
                useHdr = isHdr || !colorBadge.isEmpty() || colorMode == QStringLiteral("CMYK") ||
                         bitDepth > 8 || hasWideIcc;
            }
        }

        // 超大图（>8192px 或 >64MP）在灯箱走 TiledImageItem 虚拟瓦片管线，严禁误预解码进 SDR/HDR 预览池
        if (isOversized) continue;

        if (useHdr) {
            const QString hdrKey = MediaRegistry::hdrCacheKey(absPath, 2560, false);
            if (m_registry->hasHdrPreview(hdrKey)) {
                notifyDone(id, true);
                continue;
            }
            auto regState = m_registry->sharedState();
            const uint64_t sourceEpoch = regState ? regState->sourceEpoch() : 0;
            auto waiterCancel = std::make_shared<std::atomic_bool>(false);
            m_activePreloadHdr.emplace_back(hdrKey, waiterCancel);
            MediaRegistry::HdrPreviewWaiter waiter{
                waiterCancel,
                [notifyDone, id](bool ok, const HdrPreviewEntry&, const QString&) {
                    notifyDone(id, ok);
                }};
            uint64_t taskId = 0;
            std::shared_ptr<std::atomic_bool> taskCancelled;
            if (m_registry->joinOrStartHdrPreview(hdrKey, std::move(waiter), &taskId,
                                                  &taskCancelled)) {
                targetPool->start(
                    QRunnable::create([regState, hdrKey, absPath, taskId, sourceEpoch,
                                       taskCancelled]() {
                        if (!regState || !regState->isAlive()) return;
                        if (taskCancelled && taskCancelled->load(std::memory_order_relaxed)) {
                            regState->finishHdrPreview(
                                hdrKey, taskId, false, {},
                                QStringLiteral("ERR_CANCELLED: HDR 预热已取消"));
                            return;
                        }
                        HdrPreviewEntry entry;
                        QString err;
                        const bool ok =
                            decodeHdrEntrySync(absPath, 2560, false, taskId, entry, err);
                        if (ok) {
                            const bool cancelledNow =
                                taskCancelled && taskCancelled->load(std::memory_order_relaxed);
                            if (!cancelledNow && regState->sourceEpoch() == sourceEpoch) {
                                regState->storeHdrPreview(hdrKey, entry);
                            }
                        }
                        regState->finishHdrPreview(hdrKey, taskId, ok, entry, err);
                    }),
                    -1);
            }
        } else {
            const QString regKey = QStringLiteral("asset/") + id;
            if (m_registry->hasPreviewImage(regKey)) {
                notifyDone(id, true);
                continue;
            }
            MediaSourceEntry srcEntry;
            const QString knownHash =
                m_registry->lookupSource(regKey, &srcEntry) ? srcEntry.fileHash : QString();
            auto regState = m_registry->sharedState();
            const uint64_t sourceEpoch = regState ? regState->sourceEpoch() : 0;
            const QString flightKey = makeSdrPreviewFlightKey(regKey, 2560);
            auto waiterCancel = std::make_shared<std::atomic_bool>(false);
            m_activePreloadSdr.emplace_back(flightKey, waiterCancel);
            MediaRegistry::SdrPreviewWaiter waiter{
                waiterCancel,
                [notifyDone, id](const QImage& img, const MediaLoadState&, const QString&) {
                    notifyDone(id, !img.isNull());
                }};
            uint64_t taskId = 0;
            std::shared_ptr<std::atomic_bool> taskCancelled;
            if (m_registry->joinOrStartSdrPreview(flightKey, std::move(waiter), &taskId,
                                                  &taskCancelled)) {
                targetPool->start(
                    QRunnable::create([regState, flightKey, regKey, absPath, cacheRoot, knownHash,
                                       taskId, sourceEpoch, taskCancelled]() {
                        if (!regState || !regState->isAlive()) return;
                        if (taskCancelled && taskCancelled->load(std::memory_order_relaxed)) {
                            MediaLoadState st;
                            st.status = QStringLiteral("cancelled");
                            regState->finishSdrPreview(
                                flightKey, taskId, {}, st,
                                QStringLiteral("ERR_CANCELLED: 预热已取消"));
                            return;
                        }
                        MediaLoadState state;
                        const QImage img = decodeRustPreviewToImage(absPath, cacheRoot, 2560, &state,
                                                                    knownHash, taskId);
                        if (!img.isNull()) {
                            const bool cancelledNow =
                                taskCancelled && taskCancelled->load(std::memory_order_relaxed);
                            if (!cancelledNow && regState->sourceEpoch() == sourceEpoch) {
                                regState->storePreviewImage(regKey, img);
                                regState->updateState(regKey, QStringLiteral("preview"), state);
                            }
                            regState->finishSdrPreview(flightKey, taskId, img, state, {});
                        } else {
                            const QString err =
                                state.errorMessage.isEmpty()
                                    ? QStringLiteral("ERR_DECODE_FAILED: 预览预热失败")
                                    : (state.errorCode + QStringLiteral(": ") + state.errorMessage);
                            regState->finishSdrPreview(flightKey, taskId, {}, state, err);
                        }
                    }),
                    -1);
            }
        }
    }
}

bool TransferController::hasCachedPreview(const QString& assetId) const {
    if (m_registry == nullptr || assetId.isEmpty()) return false;
    if (m_registry->hasPreviewImage(QStringLiteral("asset/") + assetId)) return true;
    QString absPath;
    return resolveOnlinePath(assetId, &absPath, nullptr, nullptr, nullptr, false) &&
           m_registry->hasHdrPreview(MediaRegistry::hdrCacheKey(absPath, 2560, false));
}

void TransferController::showToast(const QString& msg, const QString& tone) {
    if (m_shellCtrl != nullptr) m_shellCtrl->showToast(msg, tone);
}

}  // namespace miaopic
