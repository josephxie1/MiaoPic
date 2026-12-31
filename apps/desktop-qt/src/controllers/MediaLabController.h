#pragma once

#include <QObject>
#include <QQmlEngine>
#include <QString>
#include <QThreadPool>
#include <QTimer>

#include <algorithm>
#include <atomic>

#include "bridge/SafeCallbackRegistry.h"
#include "controllers/ControllerCommon.h"
#include "providers/MediaImageProvider.h"
#include "providers/MediaRegistry.h"

namespace miaopic {

/// 零协议栈出图与本地缩略图缓存总控（QML 单例）。
///
/// 负责管理 `MediaRegistry`、后台预览解码线程池以及
/// Rust `ThumbEngine` 配置/统计/NAS L2.5 预热生命周期；不含图像解码业务逻辑。
class MediaLabController : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(QString cacheDir READ cacheDir NOTIFY pathsChanged)
    Q_PROPERTY(QString thumbCacheSummary READ thumbCacheSummary NOTIFY thumbStatsChanged)
    Q_PROPERTY(bool thumbPregenActive READ thumbPregenActive NOTIFY thumbStatsChanged)
    Q_PROPERTY(bool thumbPregenPaused READ thumbPregenPaused NOTIFY thumbStatsChanged)
    Q_PROPERTY(bool thumbPregenQuotaReached READ thumbPregenQuotaReached NOTIFY thumbStatsChanged)
    Q_PROPERTY(int thumbPregenDone READ thumbPregenDone NOTIFY thumbStatsChanged)
    Q_PROPERTY(int thumbPregenTotal READ thumbPregenTotal NOTIFY thumbStatsChanged)
    Q_PROPERTY(double thumbPregenRatio READ thumbPregenRatio NOTIFY thumbStatsChanged)
    Q_PROPERTY(QString thumbPregenSummary READ thumbPregenSummary NOTIFY thumbStatsChanged)

public:
    explicit MediaLabController(QObject* parent);
    ~MediaLabController() override;

    MIAOPIC_QML_SINGLETON(MediaLabController);

    /// 初始化缓存目录并注册 Rust 缩略图懒升级回调。
    void initialize();

    /// 热更新 Rust 缩略图引擎配置（性能档/质量档、屏幕档位、磁盘配额、跨设备同步目录；零清空）。
    void syncThumbEngineConfig(const QString& thumbMode, int displayTierCode,
                               int recommendedBucket, int diskQuotaMb,
                               const QString& syncThumbsDir = QString());

    /// 启动受本地 SSD 配额（70%）约束的后台低并发 NAS 共享缩略图预热（零阻塞 UI）。
    void startNasThumbPrewarm(const QString& dbPath, const QString& nasSyncDir);

    /// 非阻塞通知取消正在运行的后台 NAS 缩略图预热线程。
    void cancelNasThumbPrewarm();

    void setBackgroundPregenTarget(const QString& dbPath, int bucket) {
        m_lastPregenDbPath = dbPath;
        m_lastPregenBucket = std::clamp(bucket, 384, 768);
    }
    void startBackgroundThumbPregen(const QString& dbPath, int bucket);
    void cancelBackgroundThumbPregen();
    void setThumbLibraryContext(const QString& dbPath, const QString& priorityFolderId = QString());
    void refreshThumbUnenrichedHints();
    void setFastScrolling(bool fast);
    void shutdown();

    [[nodiscard]] ThumbImageProvider* createThumbProvider() { return new ThumbImageProvider(&m_registry, &m_pool); }
    [[nodiscard]] PreviewImageProvider* createPreviewProvider() { return new PreviewImageProvider(&m_registry, &m_pool); }

    Q_INVOKABLE void refreshThumbCacheStats();
    Q_INVOKABLE void triggerBackgroundThumbPregenNow() {
        if (!m_lastPregenDbPath.isEmpty()) startBackgroundThumbPregen(m_lastPregenDbPath, m_lastPregenBucket);
    }
    Q_INVOKABLE void stopBackgroundThumbPregenNow() { cancelBackgroundThumbPregen(); }

    /// 用户手动清空本地缩略图与预览缓存（内存 LRU + 磁盘 `thumbs/` + `previews/` + SQLite 索引）并刷新画廊。
    Q_INVOKABLE void clearThumbCache();

    /// 主动收缩内存缓存（清空 SDR/HDR 预览 LRU 并将 Rust 缩略图内存 LRU 压至目标 MB，用于闲置/最小化/切库）。
    Q_INVOKABLE void trimMemory(int targetMb = 32);

    [[nodiscard]] QString cacheDir() const { return m_cacheDir; }
    [[nodiscard]] QString thumbCacheSummary() const { return m_thumbCacheSummary; }
    [[nodiscard]] bool thumbPregenActive() const noexcept { return m_thumbPregenActive; }
    [[nodiscard]] bool thumbPregenPaused() const noexcept { return m_thumbPregenPaused; }
    [[nodiscard]] bool thumbPregenQuotaReached() const noexcept { return m_thumbPregenQuotaReached; }
    [[nodiscard]] int thumbPregenDone() const noexcept { return m_thumbPregenDone; }
    [[nodiscard]] int thumbPregenTotal() const noexcept { return m_thumbPregenTotal; }
    [[nodiscard]] double thumbPregenRatio() const noexcept {
        return m_thumbPregenTotal > 0
                   ? std::clamp(static_cast<double>(m_thumbPregenDone) /
                                    static_cast<double>(m_thumbPregenTotal),
                                0.0, 1.0)
                   : 0.0;
    }
    [[nodiscard]] QString thumbPregenSummary() const { return m_thumbPregenSummary; }
    [[nodiscard]] MediaRegistry* registry() noexcept { return &m_registry; }
    [[nodiscard]] QThreadPool* decodePool() noexcept { return &m_pool; }

signals:
    void pathsChanged();
    void thumbStatsChanged();
    void thumbCacheCleared();

private:
    static void onRustThumbEventStatic(const char* eventType, const char* payloadJson,
                                       void* userData) noexcept;
    void applyThumbCacheStatsPayload(const QJsonObject& obj);
    QString resolveCacheDir() const;

    // 声明顺序重要：`m_pool` 先于 `m_registry` 析构，确保所有解码线程先退出。
    MediaRegistry m_registry;
    QThreadPool m_pool;
    QTimer m_pregenPollTimer;
    SafeEventHandle m_rustEventHandle;
    std::atomic<bool> m_shuttingDown{false};
    bool m_statsRefreshInFlight = false;

    QString m_cacheDir;
    QString m_lastPregenDbPath;
    int m_lastPregenBucket = 768;
    QString m_thumbCacheSummary = tr("统计中...");
    bool m_thumbPregenActive = false;
    bool m_thumbPregenPaused = false;
    bool m_thumbPregenQuotaReached = false;
    int m_thumbPregenDone = 0;
    int m_thumbPregenTotal = 0;
    QString m_thumbPregenSummary = tr("空闲 · 导入后自动在后台生成");
};

}  // namespace miaopic
