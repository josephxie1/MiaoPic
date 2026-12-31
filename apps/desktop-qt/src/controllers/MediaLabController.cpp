#include "controllers/MediaLabController.h"

#include <QDir>
#include <QJsonObject>
#include <QStandardPaths>
#include <QThread>

#include <algorithm>
#include <cmath>

#include "miaopic_ffi.h"

namespace miaopic {

MediaLabController::MediaLabController(QObject* parent)
    : QObject(parent), m_registry(this), m_pregenPollTimer(this) {
    // 前台交互预览并发严格受限于 min(物理核数估算, 4)，避免多线程抢占 UI/QRhi 渲染线程
    m_pool.setMaxThreadCount(std::clamp(QThread::idealThreadCount() / 2, 2, 4));
    m_pregenPollTimer.setInterval(800);
    connect(&m_pregenPollTimer, &QTimer::timeout, this,
            &MediaLabController::refreshThumbCacheStats);
}

MediaLabController::~MediaLabController() { shutdown(); }

void MediaLabController::initialize() {
    m_shuttingDown.store(false, std::memory_order_release);
    // 生产运行态无人监听 mediaStateChanged，关闭缩略图逐张状态写入以消除全局写锁争用
    m_registry.setStateTrackingEnabled(false);
    MediaRegistry::setGlobalInstance(&m_registry);
    m_registry.setDecodePool(&m_pool);
    m_cacheDir = resolveCacheDir();
    QDir().mkpath(m_cacheDir);
    m_registry.setCacheRoot(m_cacheDir);

    m_rustEventHandle.bind(this);
    (void)FfiCallResult::takeRaw(miaopic_thumb_set_upgrade_callback(
        &MediaLabController::onRustThumbEventStatic, m_rustEventHandle.asUserData()));

    refreshThumbCacheStats();
    emit pathsChanged();
}

void MediaLabController::syncThumbEngineConfig(const QString& thumbMode, int displayTierCode,
                                               int recommendedBucket, int diskQuotaMb,
                                               const QString& syncThumbsDir) {
    if (m_shuttingDown.load(std::memory_order_acquire)) return;
    const uint8_t tierU8 = (thumbMode == QStringLiteral("speed")) ? 0 : 1;
    const uint8_t dispU8 = static_cast<uint8_t>(std::clamp(displayTierCode, 0, 3));
    const uint32_t bucketU32 = static_cast<uint32_t>(std::clamp(recommendedBucket, 384, 768));
    m_registry.setThumbPolicy(tierU8, dispU8, bucketU32);
    if (m_cacheDir.isEmpty()) return;

    const QByteArray syncUtf8 = syncThumbsDir.trimmed().toUtf8();
    (void)FfiCallResult::takeRaw(miaopic_thumb_configure(
        m_cacheDir.toUtf8().constData(), tierU8, dispU8, bucketU32,
        static_cast<uint64_t>(std::max(512, diskQuotaMb)), FfiAsync::cStrOrNull(syncUtf8)));
    refreshThumbCacheStats();
}

void MediaLabController::startNasThumbPrewarm(const QString& dbPath, const QString& nasSyncDir) {
    if (m_shuttingDown.load(std::memory_order_acquire) || m_cacheDir.isEmpty() ||
        dbPath.isEmpty() || nasSyncDir.isEmpty()) {
        return;
    }
    (void)FfiCallResult::takeRaw(miaopic_thumb_start_nas_prewarm(
        m_cacheDir.toUtf8().constData(), dbPath.toUtf8().constData(),
        nasSyncDir.toUtf8().constData()));
    refreshThumbCacheStats();
    if (!m_pregenPollTimer.isActive()) m_pregenPollTimer.start();
}

void MediaLabController::cancelNasThumbPrewarm() {
    if (!m_thumbPregenActive) m_pregenPollTimer.stop();
    if (!m_cacheDir.isEmpty()) {
        (void)FfiCallResult::takeRaw(miaopic_thumb_cancel_nas_prewarm(m_cacheDir.toUtf8().constData()));
        if (!m_shuttingDown.load(std::memory_order_acquire)) refreshThumbCacheStats();
    }
}

void MediaLabController::startBackgroundThumbPregen(const QString& dbPath, int bucket) {
    setBackgroundPregenTarget(dbPath, bucket);
    if (m_shuttingDown.load(std::memory_order_acquire) || m_cacheDir.isEmpty() ||
        m_lastPregenDbPath.isEmpty()) {
        return;
    }
    (void)FfiCallResult::takeRaw(miaopic_thumb_start_bg_pregen(
        m_cacheDir.toUtf8().constData(), m_lastPregenDbPath.toUtf8().constData(),
        static_cast<uint32_t>(m_lastPregenBucket)));
    refreshThumbCacheStats();
    if (!m_pregenPollTimer.isActive()) m_pregenPollTimer.start();
}

void MediaLabController::cancelBackgroundThumbPregen() {
    m_pregenPollTimer.stop();
    if (m_cacheDir.isEmpty()) return;
    (void)FfiCallResult::takeRaw(miaopic_thumb_cancel_bg_pregen(m_cacheDir.toUtf8().constData()));
    refreshThumbCacheStats();
}

void MediaLabController::setThumbLibraryContext(const QString& dbPath,
                                                const QString& priorityFolderId) {
    if (m_shuttingDown.load(std::memory_order_acquire) || m_cacheDir.isEmpty()) return;
    const QByteArray dbUtf8 = dbPath.trimmed().toUtf8();
    const QByteArray folderUtf8 = priorityFolderId.trimmed().toUtf8();
    (void)FfiCallResult::takeRaw(miaopic_thumb_set_library_context(
        m_cacheDir.toUtf8().constData(), FfiAsync::cStrOrNull(dbUtf8),
        FfiAsync::cStrOrNull(folderUtf8)));
}

void MediaLabController::refreshThumbUnenrichedHints() {
    if (m_shuttingDown.load(std::memory_order_acquire) || m_cacheDir.isEmpty()) return;
    (void)FfiCallResult::takeRaw(
        miaopic_thumb_refresh_unenriched(m_cacheDir.toUtf8().constData()));
}

void MediaLabController::setFastScrolling(bool fast) {
    if (!m_shuttingDown.load(std::memory_order_acquire) && !m_cacheDir.isEmpty()) {
        (void)FfiCallResult::takeRaw(
            miaopic_thumb_set_fast_scrolling(m_cacheDir.toUtf8().constData(), fast));
    }
}

void MediaLabController::shutdown() {
    m_shuttingDown.store(true, std::memory_order_release);
    // 立即失活注册表共享内核，阻断退出阶段 QML 析构触发的新缩略图/预览请求复活 ThumbEngine
    m_registry.markDestroyed();
    m_pregenPollTimer.stop();
    m_rustEventHandle.invalidate();
    (void)FfiCallResult::takeRaw(miaopic_thumb_set_upgrade_callback(nullptr, nullptr));
    // 先通知全部在途 SDR/HDR 预览解码中止，避免 m_pool.waitForDone() 长时间阻塞
    m_registry.cancelAllPreviews();
    m_pool.clear();
    m_pool.waitForDone();
    (void)FfiCallResult::takeRaw(miaopic_thumb_shutdown_all());
    if (MediaRegistry::globalInstance() == &m_registry) MediaRegistry::setGlobalInstance(nullptr);
    m_registry.setDecodePool(nullptr);
}

void MediaLabController::refreshThumbCacheStats() {
    if (m_cacheDir.isEmpty() || m_statsRefreshInFlight ||
        m_shuttingDown.load(std::memory_order_acquire)) {
        return;
    }
    m_statsRefreshInFlight = true;
    UiAsync::runOnPool(
        &m_pool, this,
        [cacheDir = m_cacheDir]() -> std::pair<bool, QJsonObject> {
            const FfiCallResult res =
                FfiCallResult::takeRaw(miaopic_thumb_stats(cacheDir.toUtf8().constData()));
            return {res.isOk(),
                    res.isOk() ? JsonUtil::parseObject(res.payloadJsonUtf8) : QJsonObject{}};
        },
        [this](std::pair<bool, QJsonObject> r) {
            m_statsRefreshInFlight = false;
            if (r.first && !m_shuttingDown.load(std::memory_order_acquire)) {
                applyThumbCacheStatsPayload(r.second);
            }
        });
}

void MediaLabController::applyThumbCacheStatsPayload(const QJsonObject& obj) {
    constexpr double kMb = 1024.0 * 1024.0;
    auto iv = [&obj](const char* k, int def = 0) { return obj.value(QLatin1String(k)).toInt(def); };
    auto bv = [&obj](const char* k) { return obj.value(QLatin1String(k)).toBool(); };
    auto mb = [&obj](const char* k) {
        return static_cast<double>(obj.value(QLatin1String(k)).toInteger()) / kMb;
    };
    const int nextDiskFileCount = iv("fileCount");
    const double nextDiskUsedMb = mb("totalBytes");
    const double nextMemUsedMb = mb("memoryBytes");
    const double nextMemBudgetMb = mb("memoryBudgetBytes");
    const int nasHydrated = iv("nasHydrated"), nasUploaded = iv("nasUploaded");
    const bool prewarmActive = bv("prewarmActive");
    const int prewarmDone = iv("prewarmDone"), prewarmTotal = iv("prewarmTotal");
    const bool nextPregenActive = bv("pregenActive");
    const bool nextPregenPaused = bv("pregenPaused");
    const bool nextPregenQuotaReached = bv("pregenQuotaReached");
    const int nextPregenDone = iv("pregenDone");
    const int nextPregenGenerated = iv("pregenGenerated");
    const int nextPregenTotal = iv("pregenTotal");

    if (nextPregenActive || prewarmActive) {
        if (!m_pregenPollTimer.isActive()) m_pregenPollTimer.start();
    } else {
        m_pregenPollTimer.stop();
    }

    QString nextPregenSummary;
    if (nextPregenActive) {
        nextPregenSummary =
            nextPregenTotal <= 0
                ? tr("正在扫描待生成素材...")
                : (nextPregenPaused
                       ? tr("滚动浏览中，已暂停生成（%1 / %2）")
                             .arg(nextPregenDone)
                             .arg(nextPregenTotal)
                       : tr("后台生成中 %1 / %2（新增 %3）")
                             .arg(nextPregenDone)
                             .arg(nextPregenTotal)
                             .arg(nextPregenGenerated));
    } else {
        nextPregenSummary =
            nextPregenQuotaReached
                ? tr("已达缓存上限，已就绪 %1 / %2")
                      .arg(nextPregenDone)
                      .arg(nextPregenTotal)
            : (nextPregenTotal > 0 && nextPregenDone >= nextPregenTotal)
                ? tr("全库 %n 项缩略图已就绪", nullptr, nextPregenTotal)
                : tr("空闲 · 导入后自动在后台生成");
    }

    QString nextCacheSummary =
        tr("磁盘 %1 MB（%n 张）· 内存 %2 / %3 MB", nullptr, nextDiskFileCount)
            .arg(nextDiskUsedMb, 0, 'f', 1)
            .arg(nextMemUsedMb, 0, 'f', 1)
            .arg(nextMemBudgetMb, 0, 'f', 0);
    if (prewarmActive && prewarmTotal > 0) {
        nextCacheSummary += tr(" · NAS 预热 %1/%2").arg(prewarmDone).arg(prewarmTotal);
    } else if (nasHydrated > 0 || nasUploaded > 0) {
        nextCacheSummary +=
            tr(" · NAS 缓存 ↓%1 / ↑%2").arg(nasHydrated).arg(nasUploaded);
    }

    const bool changed =
        (m_thumbPregenActive != nextPregenActive) ||
        (m_thumbPregenPaused != nextPregenPaused) ||
        (m_thumbPregenQuotaReached != nextPregenQuotaReached) ||
        (m_thumbPregenDone != nextPregenDone) ||
        (m_thumbPregenTotal != nextPregenTotal) ||
        (m_thumbPregenSummary != nextPregenSummary) ||
        (m_thumbCacheSummary != nextCacheSummary);

    if (!changed) return;

    m_thumbPregenActive = nextPregenActive;
    m_thumbPregenPaused = nextPregenPaused;
    m_thumbPregenQuotaReached = nextPregenQuotaReached;
    m_thumbPregenDone = nextPregenDone;
    m_thumbPregenTotal = nextPregenTotal;
    m_thumbPregenSummary = std::move(nextPregenSummary);
    m_thumbCacheSummary = std::move(nextCacheSummary);
    emit thumbStatsChanged();
}

void MediaLabController::clearThumbCache() {
    if (m_cacheDir.isEmpty() || m_shuttingDown.load(std::memory_order_acquire)) return;
    m_registry.clearPreviewCache();
    m_registry.resetAllStates();
    UiAsync::runOnPool(
        &m_pool, this,
        [cacheDir = m_cacheDir]() {
            (void)FfiCallResult::takeRaw(miaopic_thumb_clear_all(cacheDir.toUtf8().constData()));
            QDir(cacheDir + QStringLiteral("/previews")).removeRecursively();
        },
        [this]() {
            if (m_shuttingDown.load(std::memory_order_acquire)) return;
            refreshThumbCacheStats();
            emit thumbCacheCleared();
        });
}

void MediaLabController::trimMemory(int targetMb) {
    if (targetMb <= 0) {
        m_registry.clearPreviewCache();
    }
    if (m_cacheDir.isEmpty() || m_shuttingDown.load(std::memory_order_acquire)) return;
    const uint64_t targetBytes = static_cast<uint64_t>(std::max(0, targetMb)) * 1024ULL * 1024ULL;
    // 将 Rust 缩略图内存回收移出 GUI 主线程异步执行，杜绝失焦/切窗触发主线程阻塞（B#12）
    UiAsync::runOnPool(
        &m_pool, this,
        [cacheDir = m_cacheDir, targetBytes]() {
            (void)FfiCallResult::takeRaw(
                miaopic_thumb_trim_memory(cacheDir.toUtf8().constData(), targetBytes));
        },
        [this]() {
            if (!m_shuttingDown.load(std::memory_order_acquire)) {
                refreshThumbCacheStats();
            }
        });
}

void MediaLabController::onRustThumbEventStatic(const char* eventType, const char* payloadJson,
                                                void* userData) noexcept {
    try {
        if (eventType == nullptr || payloadJson == nullptr || userData == nullptr) return;
        if (QString::fromUtf8(eventType) != QStringLiteral("thumb:upgraded")) return;
        const QJsonObject obj = JsonUtil::parseObject(QByteArray(payloadJson));
        const QString assetKey = obj.value(QStringLiteral("assetId")).toString();
        if (assetKey.isEmpty()) return;
        const int bucket = obj.value(QStringLiteral("bucket")).toInt();
        const QString tier = obj.value(QStringLiteral("tier")).toString();
        const int naturalWidth = obj.value(QStringLiteral("naturalWidth")).toInt(0);
        const int naturalHeight = obj.value(QStringLiteral("naturalHeight")).toInt(0);
        const QString fileHash = obj.value(QStringLiteral("fileHash")).toString();
        const bool dimsUpdated = obj.value(QStringLiteral("dimsUpdated")).toBool(false);
        const bool visualUpgrade = obj.value(QStringLiteral("visualUpgrade")).toBool(true);
        SafeEventHandle::postToGui<MediaLabController>(
            userData,
            [assetKey, bucket, tier, naturalWidth, naturalHeight, fileHash, dimsUpdated,
             visualUpgrade](MediaLabController* self) {
                if (visualUpgrade) {
                    emit self->m_registry.thumbUpgraded(assetKey, bucket, tier);
                }
                if (dimsUpdated || !fileHash.isEmpty()) {
                    emit self->m_registry.assetMetaEnriched(assetKey, naturalWidth, naturalHeight,
                                                            fileHash, dimsUpdated);
                }
            });
    } catch (...) {
        // 严禁 C++ 异常跨越 extern "C" 回调边界
    }
}

QString MediaLabController::resolveCacheDir() const {
    if (const QString envCache = qEnvironmentVariable("MIAOPIC_CACHE_DIR"); !envCache.isEmpty()) {
        return QDir(envCache).absolutePath();
    }
    if (const QString root = AppPaths::findAncestorContaining(QStringLiteral("v3"));
        !root.isEmpty()) {
        return QDir(root).filePath(QStringLiteral(".media-cache/v3-thumbs"));
    }
    if (const QString cacheLoc = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
        !cacheLoc.isEmpty()) {
        return QDir(cacheLoc).filePath(QStringLiteral("thumbs-cache"));
    }
    if (const QString appData = QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation);
        !appData.isEmpty()) {
        return QDir(appData).filePath(QStringLiteral("cache"));
    }
    return QDir::home().filePath(QStringLiteral(".miaopic/cache"));
}

}  // namespace miaopic
