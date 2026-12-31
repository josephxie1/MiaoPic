#include "controllers/SyncController.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QStandardPaths>

#include "controllers/AppShellController.h"
#include "controllers/BoardController.h"
#include "controllers/EngineController.h"
#include "controllers/LibraryController.h"
#include "providers/MediaRegistry.h"

namespace miaopic {

namespace {

constexpr int kMaxRecentLibraries = 12;
constexpr int kNasFallbackPollMs = 8'000;
constexpr int kManagedFallbackPollMs = 10'000;
constexpr int kNasMutationDebounceMs = 350;
constexpr int kNasMutationMaxWaitMs = 1'200;
constexpr int kManagedMutationDebounceMs = 800;
constexpr int kManagedMutationMaxWaitMs = 2'500;
constexpr int kLanPullCoalesceMs = 50;

QString deriveLibraryName(const QString& dbPath) {
    const QFileInfo fi(dbPath);
    const QString parentName = fi.dir().dirName();
    if (!parentName.isEmpty() && parentName != QStringLiteral(".")) return parentName;
    return fi.completeBaseName().isEmpty() ? QCoreApplication::translate("MiaoPic", "MiaoPic 素材库")
                                           : fi.completeBaseName();
}

}  // namespace

SyncController::SyncController(QObject* parent)
    : QObject(parent),
      m_lanNotifier(this),
      m_autoSyncTimer(this),
      m_mutationSyncDebounce(this),
      m_mutationMaxWaitTimer(this),
      m_nasDiskScanTimer(this),
      m_lanPullCoalesceTimer(this) {
    // 优先级 1：局域网 UDP 组播 + 广播实时唤醒（50ms 合并窗，零 SMB 扫盘，毫秒级拉取）
    m_lanPullCoalesceTimer.setSingleShot(true);
    m_lanPullCoalesceTimer.setInterval(kLanPullCoalesceMs);
    connect(&m_lanPullCoalesceTimer, &QTimer::timeout, this, [this]() {
        if (!canAutoSyncNow()) return;
        if (m_syncing) {
            m_pendingRemotePull = true;
            return;
        }
        syncNowInternal(true, !m_isNasShared);
    });
    connect(&m_lanNotifier, &SyncLanNotifier::remoteChangeNotified, this,
            &SyncController::onLanRemoteChangeNotified);
    connect(&m_lanNotifier, &SyncLanNotifier::activeChanged, this,
            &SyncController::lanRealtimeChanged);

    // 优先级 2：低延迟本地编辑防抖推送（NAS 350ms 防抖 / 最长 1.2s 强制刷出；托管库 800ms / 2.5s）
    auto triggerLocalPush = [this]() {
        m_mutationSyncDebounce.stop();
        m_mutationMaxWaitTimer.stop();
        if (!canAutoSyncNow()) return;
        if (m_syncing) {
            m_pendingLocalPush = true;
            return;
        }
        syncNowInternal(true, !m_isNasShared);
    };
    m_mutationSyncDebounce.setSingleShot(true);
    m_mutationSyncDebounce.setInterval(kNasMutationDebounceMs);
    connect(&m_mutationSyncDebounce, &QTimer::timeout, this, triggerLocalPush);

    m_mutationMaxWaitTimer.setSingleShot(true);
    m_mutationMaxWaitTimer.setInterval(kNasMutationMaxWaitMs);
    connect(&m_mutationMaxWaitTimer, &QTimer::timeout, this, triggerLocalPush);

    // 优先级 3：无服务端定时轮询保底（NAS 8s 仅元数据 / 托管库 10s，跨网段或防火墙受限时自动兜底）
    m_autoSyncTimer.setSingleShot(false);
    m_autoSyncTimer.setInterval(kNasFallbackPollMs);
    connect(&m_autoSyncTimer, &QTimer::timeout, this, [this]() {
        if (!canAutoSyncNow()) return;
        if (!m_lanNotifier.isActive() && (++m_fallbackPollTicks % 3 == 0)) {
            m_lanNotifier.retryBindIfInactive();
        }
        if (!m_syncing) syncNowInternal(true, !m_isNasShared);
    });

    // NAS 低频 SMB 磁盘增量扫描保底（默认 2 分钟，可在同步弹窗配置 1~10 分钟）
    m_nasDiskScanTimer.setSingleShot(false);
    m_nasDiskScanTimer.setInterval(m_nasDiskScanIntervalSec * 1000);
    connect(&m_nasDiskScanTimer, &QTimer::timeout, this, [this]() {
        if (!m_isNasShared || !canAutoSyncNow()) return;
        if (m_syncing) {
            m_pendingDiskScan = true;
            return;
        }
        syncNowInternal(true, true);
    });
}

void SyncController::initialize(EngineController* engineCtrl, LibraryController* libraryCtrl,
                                BoardController* boardCtrl, MediaRegistry* mediaRegistry,
                                AppShellController* shellCtrl, const QString& customConfigDir) {
    m_engine = engineCtrl;
    m_library = libraryCtrl;
    m_board = boardCtrl;
    m_mediaRegistry = mediaRegistry;
    m_shell = shellCtrl;
    m_recentFilePath = AppPaths::resolveConfigFile(
        customConfigDir, QStringLiteral("v3-recent-libraries.json"),
        QStringLiteral("v3-recent-libraries.json"), QStringLiteral(".app-config"), true);
    loadRecentLibraries();

    if (m_library != nullptr) {
        connect(m_library, &LibraryController::libraryStateChanged, this,
                &SyncController::onLibraryStateUpdated);
        connect(m_library, &LibraryController::dataMutated, this,
                &SyncController::onLibraryDataMutated);
        connect(m_library, &LibraryController::lockConflictChanged, this, [this]() {
            if (m_library != nullptr && !m_library->lockConflictOpen()) updateAutoSyncTimerState();
        });
        connect(m_library, &LibraryController::libraryOpenFailed, this,
                [this](const QString&, bool isLockConflict, const QString&) {
                    if (!isLockConflict) {
                        m_pending = {};
                        updateAutoSyncTimerState();
                    }
                });
        if (m_library->libraryOpen()) onLibraryStateUpdated();
    }
}

bool SyncController::canAutoSyncNow() const {
    return m_autoSync && syncSupported() && !m_remotePath.isEmpty() && m_library != nullptr &&
           m_library->libraryOpen() && !m_library->readOnly();
}

void SyncController::onLibraryDataMutated() {
    if (!canAutoSyncNow()) return;
    const int debounceMs = m_isNasShared ? kNasMutationDebounceMs : kManagedMutationDebounceMs;
    const int maxWaitMs = m_isNasShared ? kNasMutationMaxWaitMs : kManagedMutationMaxWaitMs;
    m_mutationSyncDebounce.start(debounceMs);
    if (!m_mutationMaxWaitTimer.isActive()) {
        m_mutationMaxWaitTimer.start(maxWaitMs);
    }
}

QString SyncController::resolveLanChannelKey() const {
    if (m_isNasShared && !m_nasLibraryId.trimmed().isEmpty()) {
        return QStringLiteral("nas:") + m_nasLibraryId.trimmed();
    }
    if (m_isManagedLibrary && !m_remotePath.trimmed().isEmpty()) {
        return QStringLiteral("managed:") + AppPaths::canonicalPathKey(m_remotePath);
    }
    return QString();
}

void SyncController::updateLanNotifierState() {
    const QString channelKey = resolveLanChannelKey();
    m_lanNotifier.configure(channelKey, m_deviceId);
    if (canAutoSyncNow() && !channelKey.isEmpty()) {
        m_lanNotifier.start();
    } else {
        m_lanNotifier.stop();
    }
    emit lanRealtimeChanged();
}

void SyncController::onLanRemoteChangeNotified(const QString& /*senderDeviceId*/, quint64 /*seq*/,
                                               int /*ops*/) {
    if (!canAutoSyncNow()) return;
    if (m_syncing) {
        // 正在同步时记录高优先级待补拉标记，当前轮次结束立即接力拉取，避免漏掉同事变更
        m_pendingRemotePull = true;
        return;
    }
    if (!m_lanPullCoalesceTimer.isActive()) {
        m_lanPullCoalesceTimer.start(kLanPullCoalesceMs);
    }
}

void SyncController::flushPendingSyncIfNeeded() {
    if (m_syncing) return;
    const bool needDiskScan = m_pendingDiskScan && m_isNasShared;
    const bool diskScanSilent = m_pendingDiskScanSilent;
    const bool needFastSync = m_pendingRemotePull || m_pendingLocalPush;
    if (!needDiskScan && !needFastSync) return;
    if (!canAutoSyncNow() && !(needDiskScan && !diskScanSilent)) {
        m_pendingDiskScan = false;
        m_pendingDiskScanSilent = true;
        m_pendingRemotePull = false;
        m_pendingLocalPush = false;
        return;
    }
    m_pendingDiskScan = false;
    m_pendingDiskScanSilent = true;
    m_pendingRemotePull = false;
    m_pendingLocalPush = false;

    const bool scanDisk = needDiskScan || !m_isNasShared;
    const bool silent = needDiskScan ? diskScanSilent : true;
    if (needDiskScan) {
        // 两阶段 NAS 同步接力：立刻入队后台异步 FFI 扫盘，既不阻塞 UI，也消除 25ms 状态空窗
        syncNowInternal(silent, scanDisk);
        return;
    }
    const uint64_t expectedGen = m_libraryGen;
    QTimer::singleShot(25, this, [this, expectedGen, scanDisk, silent]() {
        if (expectedGen == m_libraryGen && canAutoSyncNow() && !m_syncing) {
            syncNowInternal(silent, scanDisk);
        }
    });
}

QString SyncController::lanRealtimeStatusText() const {
    if (!syncSupported()) return QString();
    const int fallbackSec = m_isNasShared ? (kNasFallbackPollMs / 1000) : (kManagedFallbackPollMs / 1000);
    if (!m_autoSync) {
        return tr("已关闭自动同步（开启后将启用局域网 UDP 实时推送 + 每 %n 秒保底）", nullptr,
                  fallbackSec);
    }
    if (m_lanNotifier.isActive()) {
        //: %1 是局域网实时同步的状态描述，后半句说明定时轮询的间隔
        return tr("%1 · 每 %n 秒定时保底", nullptr, fallbackSec).arg(m_lanNotifier.statusSummary());
    }
    return tr("局域网 UDP 端口受限，已自动降级为每 %n 秒定时轮询保底", nullptr, fallbackSec);
}

void SyncController::updateAutoSyncTimerState() {
    if (canAutoSyncNow()) {
        const int pollMs = m_isNasShared ? kNasFallbackPollMs : kManagedFallbackPollMs;
        if (m_autoSyncTimer.interval() != pollMs) m_autoSyncTimer.setInterval(pollMs);
        if (!m_autoSyncTimer.isActive()) m_autoSyncTimer.start();
        if (m_isNasShared) {
            const int desiredMs = std::clamp(m_nasDiskScanIntervalSec, 60, 3600) * 1000;
            if (m_nasDiskScanTimer.interval() != desiredMs) m_nasDiskScanTimer.setInterval(desiredMs);
            if (!m_nasDiskScanTimer.isActive()) m_nasDiskScanTimer.start();
        } else {
            m_nasDiskScanTimer.stop();
        }
        updateLanNotifierState();
    } else {
        stopTimers();
        emit lanRealtimeChanged();
    }
}

QString SyncController::currentDbPath() const {
    return m_library != nullptr ? m_library->currentDbPath() : QString();
}

QString SyncController::currentCacheRoot() const {
    if (m_mediaRegistry != nullptr && !m_mediaRegistry->cacheRoot().isEmpty()) {
        return m_mediaRegistry->cacheRoot();
    }
    if (const QString dbPath = currentDbPath(); !dbPath.isEmpty()) {
        return QDir(QFileInfo(dbPath).absolutePath()).filePath(QStringLiteral(".cache"));
    }
    return QDir::temp().filePath(QStringLiteral("miaopic-v3-sync-cache"));
}

QString SyncController::lastSyncedAtText() const {
    return m_lastSyncedAt <= 0
               ? tr("尚未同步")
               : QDateTime::fromMSecsSinceEpoch(m_lastSyncedAt)
                     .toString(QStringLiteral("yyyy-MM-dd HH:mm:ss"));
}

QString SyncController::nasTrashSizeText() const {
    return AppPaths::formatBytes(m_nasTrashTotalBytes);
}

void SyncController::setSyncing(bool value) {
    PropUtil::setAndEmit(m_syncing, value, this, &SyncController::syncingChanged);
}

void SyncController::showToast(const QString& text, const QString& tone) {
    if (m_shell != nullptr && !text.isEmpty()) m_shell->showToast(text, tone);
}

void SyncController::onLibraryStateUpdated() {
    const QString dbPath = currentDbPath();
    const bool libOpen = (m_library != nullptr && m_library->libraryOpen() && !dbPath.isEmpty());
    const QString curKey = libOpen ? AppPaths::canonicalPathKey(dbPath) : QString();

    if (curKey != m_lastSyncedDbKey) {
        const QString prevKey = m_lastSyncedDbKey;
        m_lastSyncedDbKey = curKey;
        m_lastStatusRefreshedDbKey.clear();
        m_lastStatusRefreshedEpoch = 0;
        ++m_libraryGen;
        ++m_statusSeq;
        setSyncing(false);
        stopTimers();
        if (!prevKey.isEmpty()) {
            if (m_board != nullptr && m_board->boardOpen()) m_board->closeBoard();
            if (m_mediaRegistry != nullptr) m_mediaRegistry->clearPreviewCache();
        }
        const bool hadSyncMeta = m_isManagedLibrary || m_isNasShared || !m_nasRootPath.isEmpty() ||
                                 !m_remotePath.isEmpty();
        m_libraryKind = QStringLiteral("managed");
        m_isManagedLibrary = false;
        m_isNasShared = false;
        m_managedRootPath.clear();
        m_nasRootPath.clear();
        m_nasLibraryId.clear();
        m_lastSyncedAt = 0;
        m_trackedDevices = 0;
        m_nasTrashFileCount = 0;
        m_nasTrashTotalBytes = 0;
        m_nasTrashBusy = false;
        m_remotePath.clear();
        m_deviceId.clear();
        m_thinClient = false;
        m_autoSync = false;
        m_lastError.clear();
        emit nasTrashChanged();
        if (hadSyncMeta) emit syncStateChanged();
    }

    if (!libOpen) {
        updateAutoSyncTimerState();
        refreshRecentEntriesMeta();
        emit recentLibrariesChanged();
        return;
    }

    const bool matchesPending = m_pending.kind != PendingCreate::None &&
                                AppPaths::canonicalPathKey(m_pending.dbPath) == curKey;
    const bool isPendingNas = matchesPending && m_pending.kind == PendingCreate::Nas;
    recordRecentLibrary(dbPath, matchesPending ? m_pending.name : m_library->libraryName(),
                        isPendingNas ? m_pending.nasRoot : QString(), isPendingNas);

    const uint64_t curEpoch = m_library->libraryEpoch();
    if (matchesPending) {
        m_lastStatusRefreshedDbKey = curKey;
        m_lastStatusRefreshedEpoch = curEpoch;
        const PendingCreate p = std::exchange(m_pending, PendingCreate{});
        if (p.kind == PendingCreate::Managed) {
            ensureManagedRoot(p.name);
        } else if (p.kind == PendingCreate::Indexed) {
            ensureIndexedRoot(p.name);
        } else {
            initNasSharedRoot(p.nasRoot, p.name);
        }
        return;
    }
    if (m_lastStatusRefreshedDbKey != curKey || m_lastStatusRefreshedEpoch != curEpoch) {
        m_lastStatusRefreshedDbKey = curKey;
        m_lastStatusRefreshedEpoch = curEpoch;
        refreshSyncStatus();
    }
}

void SyncController::switchLibrary(const QString& dbPath) {
    if (m_library == nullptr) return;
    const QString normalized = normalizePathOrUrl(dbPath);
    if (normalized.isEmpty()) return;

    if (m_library->libraryOpen() &&
        AppPaths::canonicalPathKey(normalized) == AppPaths::canonicalPathKey(currentDbPath())) {
        m_pending = {};
        showToast(tr("已在当前素材库中"), QStringLiteral("info"));
        return;
    }
    if (m_pending.kind != PendingCreate::None &&
        AppPaths::canonicalPathKey(m_pending.dbPath) != AppPaths::canonicalPathKey(normalized)) {
        m_pending = {};
    }
    if (m_board != nullptr) m_board->flushDirtyPatchSync();
    ++m_libraryGen;
    ++m_statusSeq;
    stopTimers();
    m_lastReport.clear();
    m_lastSyncSummary.clear();
    emit lastReportChanged();

    m_library->openLibrary(normalized, false, false);
}

void SyncController::openLibraryFromDir(const QString& dirOrUrl) {
    const QString normalized = normalizePathOrUrl(dirOrUrl);
    if (normalized.isEmpty()) return;
    const QFileInfo fi(normalized);
    switchLibrary((fi.isFile() && normalized.endsWith(QStringLiteral(".db"), Qt::CaseInsensitive))
                      ? normalized
                      : QDir(normalized).filePath(QStringLiteral("library.db")));
}

void SyncController::createManagedLibrary(const QString& dirOrUrl, const QString& libraryName) {
    const QString baseDir = normalizePathOrUrl(dirOrUrl);
    if (baseDir.isEmpty()) {
        showToast(tr("请先选择新建托管库目录"), QStringLiteral("warning"));
        return;
    }
    const QString cleanName = libraryName.trimmed();
    QString targetDir = baseDir;
    if (!cleanName.isEmpty() && QFileInfo(baseDir).fileName() != cleanName) {
        targetDir = QDir(baseDir).filePath(cleanName);
    }
    QDir().mkpath(targetDir);
    const QString dbPath = QDir(targetDir).filePath(QStringLiteral("library.db"));
    m_pending = {PendingCreate::Managed, dbPath,
                 cleanName.isEmpty() ? QDir(targetDir).dirName() : cleanName, {}};
    switchLibrary(dbPath);
}

void SyncController::createIndexedLibrary(const QString& dirOrUrl) {
    const QString targetDir = normalizePathOrUrl(dirOrUrl);
    if (targetDir.isEmpty()) {
        showToast(tr("请先选择索引素材库的保存文件夹"), QStringLiteral("warning"));
        return;
    }
    QDir().mkpath(targetDir);
    QString folderName = QDir(targetDir).dirName().trimmed();
    if (folderName.isEmpty() || folderName == QStringLiteral(".")) {
        folderName = QFileInfo(targetDir).absoluteFilePath();
    }
    const QString dbPath = QDir(targetDir).filePath(QStringLiteral("library.db"));
    m_pending = {PendingCreate::Indexed, dbPath, folderName, {}};
    switchLibrary(dbPath);
}

void SyncController::joinOrCreateNasSharedLibrary(const QString& nasDirOrUrl) {
    const QString nasDir = normalizePathOrUrl(nasDirOrUrl);
    if (nasDir.isEmpty()) {
        showToast(tr("请先选择 NAS 共享素材文件夹"), QStringLiteral("warning"));
        return;
    }
    struct NasProbeOutcome {
        bool ok = false;
        QString manifestLibId;
        QString manifestName;
    };
    // UNC / SMB 目录可达性与 manifest.json 探测严禁阻塞 GUI 主线程
    const uint64_t probeSeq = ++m_nasProbeSeq;
    UiAsync::runOnPool(
        nullptr, this,
        [nasDir]() -> NasProbeOutcome {
            NasProbeOutcome out;
            const QFileInfo fi(nasDir);
            out.ok = fi.exists() && fi.isDir();
            if (!out.ok) return out;
            const QString manifestPath =
                QDir(nasDir).filePath(QStringLiteral(".miaopic-sync/manifest.json"));
            QFile mf(manifestPath);
            if (mf.open(QIODevice::ReadOnly)) {
                const QJsonObject obj = QJsonDocument::fromJson(mf.readAll()).object();
                const QString lid = obj.value(QStringLiteral("libraryId")).toString().trimmed();
                if (!lid.isEmpty()) {
                    out.manifestLibId = lid;
                    out.manifestName = obj.value(QStringLiteral("name")).toString().trimmed();
                }
            }
            return out;
        },
        [this, probeSeq, nasDir](NasProbeOutcome res) {
            if (probeSeq != m_nasProbeSeq) return;
            if (!res.ok) {
                showToast(tr("所选 NAS 目录不存在或当前无法访问"),
                          QStringLiteral("error"));
                return;
            }
            finishJoinNasSharedLibrary(nasDir, res.manifestLibId, res.manifestName);
        });
}

void SyncController::finishJoinNasSharedLibrary(const QString& nasDir,
                                                const QString& manifestLibId,
                                                const QString& manifestName) {
    QString folderName = manifestName.trimmed();
    if (folderName.isEmpty()) folderName = QDir(nasDir).dirName().trimmed();
    if (folderName.isEmpty() || folderName == QStringLiteral(".")) {
        folderName = tr("NAS 共享库");
    }

    QString baseDir = m_recentFilePath.isEmpty()
                          ? QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation)
                          : QFileInfo(m_recentFilePath).absolutePath();
    if (baseDir.isEmpty()) baseDir = QDir::tempPath();

    // 优先按 manifest.libraryId 复用本机既有工作库（支持 NAS 换盘符 / 改 UNC 路径零数据丢失重连）
    QString localDbPath;
    if (!manifestLibId.isEmpty()) {
        for (const QVariant& item : m_recentLibraries) {
            const QVariantMap m = item.toMap();
            if (m.value(QStringLiteral("nasLibraryId")).toString() == manifestLibId) {
                const QString cand = m.value(QStringLiteral("dbPath")).toString();
                if (!cand.isEmpty() && QFileInfo::exists(cand)) {
                    localDbPath = cand;
                    break;
                }
            }
        }
        if (localDbPath.isEmpty()) {
            const QString idTag = QStringLiteral("-") + manifestLibId.left(10);
            const QDir sharedRoot(QDir(baseDir).filePath(QStringLiteral("shared-libraries")));
            for (const QFileInfo& sub :
                 sharedRoot.entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot)) {
                if (sub.fileName().endsWith(idTag, Qt::CaseInsensitive)) {
                    const QString cand = QDir(sub.absoluteFilePath()).filePath(QStringLiteral("library.db"));
                    if (QFileInfo::exists(cand)) {
                        localDbPath = cand;
                        break;
                    }
                }
            }
        }
    }

    if (localDbPath.isEmpty()) {
        QString slug;
        for (const QChar ch : folderName) {
            if (ch.isLetterOrNumber() || ch == QLatin1Char('-') || ch == QLatin1Char('_')) {
                slug.append(ch);
            }
            if (slug.size() >= 20) break;
        }
        if (slug.isEmpty()) slug = QStringLiteral("nas");
        const QString baseSuffix = !manifestLibId.isEmpty()
                                       ? manifestLibId.left(10)
                                       : QString::fromLatin1(
                                             QCryptographicHash::hash(
                                                 AppPaths::canonicalPathKey(nasDir).toUtf8(),
                                                 QCryptographicHash::Sha256)
                                                 .toHex()
                                                 .left(10));
        QString suffix = baseSuffix;
        QString localWorkDir = QDir(baseDir).filePath(
            QStringLiteral("shared-libraries/%1-%2").arg(slug, suffix));
        localDbPath = QDir(localWorkDir).filePath(QStringLiteral("library.db"));
        // 若 NAS 目录尚无 manifest（首次建库或删除 .miaopic-sync 后重连），避免复用曾绑定旧 libraryId 的残留本地工作库
        if (manifestLibId.isEmpty() && QFileInfo::exists(localDbPath)) {
            for (int n = 2; n <= 9999; ++n) {
                suffix = QStringLiteral("%1-%2").arg(baseSuffix).arg(n);
                localWorkDir = QDir(baseDir).filePath(
                    QStringLiteral("shared-libraries/%1-%2").arg(slug, suffix));
                localDbPath = QDir(localWorkDir).filePath(QStringLiteral("library.db"));
                if (!QFileInfo::exists(localDbPath)) break;
            }
        }
        QDir().mkpath(localWorkDir);
    }

    m_pending = {};
    if (m_library != nullptr && m_library->libraryOpen() &&
        AppPaths::canonicalPathKey(localDbPath) == AppPaths::canonicalPathKey(currentDbPath())) {
        initNasSharedRoot(nasDir, folderName);
        return;
    }
    m_pending = {PendingCreate::Nas, localDbPath, folderName, nasDir};
    switchLibrary(localDbPath);
}

void SyncController::removeRecentLibrary(const QString& dbPath) {
    const QString key = AppPaths::canonicalPathKey(dbPath);
    if (key.isEmpty()) return;
    if (key == AppPaths::canonicalPathKey(currentDbPath())) {
        showToast(tr("无法移除当前已打开的素材库"), QStringLiteral("warning"));
        return;
    }
    QVariantList next;
    for (const QVariant& item : m_recentLibraries) {
        const QVariantMap m = item.toMap();
        if (AppPaths::canonicalPathKey(m.value(QStringLiteral("dbPath")).toString()) != key) {
            next.append(m);
        }
    }
    m_recentLibraries = std::move(next);
    saveRecentLibraries();
    emit recentLibrariesChanged();
}

void SyncController::recordRecentLibrary(const QString& dbPath, const QString& nameHint,
                                         const QString& displayDirOverride, bool nasShared,
                                         const QString& nasLibraryId) {
    const QString normalized = normalizePathOrUrl(dbPath);
    const QString key = AppPaths::canonicalPathKey(normalized);
    if (key.isEmpty()) return;

    QString existingDirPath;
    bool existingNasShared = false;
    QString existingName;
    QString existingNasLibId;
    for (const QVariant& item : m_recentLibraries) {
        const QVariantMap m = item.toMap();
        if (AppPaths::canonicalPathKey(m.value(QStringLiteral("dbPath")).toString()) == key) {
            existingDirPath = m.value(QStringLiteral("dirPath")).toString();
            existingNasShared = m.value(QStringLiteral("isNasShared")).toBool();
            existingName = m.value(QStringLiteral("name")).toString();
            existingNasLibId = m.value(QStringLiteral("nasLibraryId")).toString();
            break;
        }
    }

    QString displayName = nameHint.trimmed();
    if (displayName.isEmpty() || displayName == QStringLiteral("未打开素材库")) {
        displayName = existingName.isEmpty() ? deriveLibraryName(normalized) : existingName;
    }
    const bool finalNas = nasShared || existingNasShared;
    const QString finalNasLibId =
        !nasLibraryId.trimmed().isEmpty() ? nasLibraryId.trimmed() : existingNasLibId;
    const QString finalDir = !displayDirOverride.trimmed().isEmpty()
                                 ? normalizePathOrUrl(displayDirOverride)
                                 : (finalNas && !existingDirPath.isEmpty()
                                        ? existingDirPath
                                        : QFileInfo(normalized).absolutePath());

    // 首位记录未变化时直接短路，避免 20s 周期同步后反复写盘与 stat 探测
    if (!m_recentLibraries.isEmpty()) {
        const QVariantMap head = m_recentLibraries.first().toMap();
        if (AppPaths::canonicalPathKey(head.value(QStringLiteral("dbPath")).toString()) == key &&
            head.value(QStringLiteral("name")).toString() == displayName &&
            head.value(QStringLiteral("dirPath")).toString() == finalDir &&
            head.value(QStringLiteral("isNasShared")).toBool() == finalNas &&
            head.value(QStringLiteral("nasLibraryId")).toString() == finalNasLibId) {
            return;
        }
    }

    QVariantList next{QVariantMap{
        {QStringLiteral("dbPath"), normalized},
        {QStringLiteral("dirPath"), finalDir},
        {QStringLiteral("name"), displayName},
        {QStringLiteral("isNasShared"), finalNas},
        {QStringLiteral("nasLibraryId"), finalNasLibId},
        {QStringLiteral("lastOpenedAt"), QDateTime::currentMSecsSinceEpoch()},
    }};
    for (const QVariant& item : m_recentLibraries) {
        const QVariantMap m = item.toMap();
        if (AppPaths::canonicalPathKey(m.value(QStringLiteral("dbPath")).toString()) == key) {
            continue;
        }
        next.append(m);
        if (next.size() >= kMaxRecentLibraries) break;
    }
    m_recentLibraries = std::move(next);
    refreshRecentEntriesMeta();
    saveRecentLibraries();
    emit recentLibrariesChanged();
}

void SyncController::refreshRecentEntriesMeta() {
    struct ProbeItem {
        QString key;
        QString dbPath;
        QString dirPath;
        bool isNas = false;
    };
    struct ProbeState {
        bool dbExists = true;
        bool nasOnline = true;
    };

    const QString activeKey = AppPaths::canonicalPathKey(currentDbPath());
    QVector<ProbeItem> itemsToProbe;
    itemsToProbe.reserve(m_recentLibraries.size());
    for (int i = 0; i < m_recentLibraries.size(); ++i) {
        QVariantMap m = m_recentLibraries[i].toMap();
        const QString dbPath = m.value(QStringLiteral("dbPath")).toString();
        const QString dirPath = m.value(QStringLiteral("dirPath")).toString();
        const bool isNas = m.value(QStringLiteral("isNasShared")).toBool();
        const QString key = AppPaths::canonicalPathKey(dbPath);
        const bool isCurrent = !activeKey.isEmpty() && key == activeKey;
        m.insert(QStringLiteral("isCurrent"), isCurrent);
        if (!m.contains(QStringLiteral("exists")) || isCurrent) {
            m.insert(QStringLiteral("exists"), true);
        }
        if (!m.contains(QStringLiteral("nasOnline"))) {
            m.insert(QStringLiteral("nasOnline"), true);
        }
        m_recentLibraries[i] = m;
        itemsToProbe.append(ProbeItem{key, dbPath, dirPath, isNas});
    }
    if (itemsToProbe.isEmpty()) return;

    const uint64_t probeSeq = ++m_recentProbeSeq;
    UiAsync::runOnPool(
        nullptr, this,
        [itemsToProbe]() {
            QHash<QString, ProbeState> stateMap;
            stateMap.reserve(itemsToProbe.size());
            for (const ProbeItem& item : itemsToProbe) {
                ProbeState st;
                st.dbExists = QFileInfo::exists(item.dbPath);
                if (item.isNas) {
                    const QFileInfo dirFi(item.dirPath);
                    st.nasOnline =
                        dirFi.isDir() &&
                        QFileInfo::exists(
                            QDir(item.dirPath).filePath(QStringLiteral(".miaopic-sync/manifest.json")));
                }
                stateMap.insert(item.key, st);
            }
            return stateMap;
        },
        [this, probeSeq](QHash<QString, ProbeState> stateMap) {
            if (probeSeq != m_recentProbeSeq) return;
            bool anyChanged = false;
            for (int i = 0; i < m_recentLibraries.size(); ++i) {
                QVariantMap m = m_recentLibraries[i].toMap();
                const QString key =
                    AppPaths::canonicalPathKey(m.value(QStringLiteral("dbPath")).toString());
                if (const auto it = stateMap.constFind(key); it != stateMap.constEnd()) {
                    if (m.value(QStringLiteral("exists"), true).toBool() != it->dbExists) {
                        m.insert(QStringLiteral("exists"), it->dbExists);
                        anyChanged = true;
                    }
                    if (m.value(QStringLiteral("nasOnline"), true).toBool() != it->nasOnline) {
                        m.insert(QStringLiteral("nasOnline"), it->nasOnline);
                        anyChanged = true;
                    }
                    m_recentLibraries[i] = m;
                }
            }
            if (anyChanged) emit recentLibrariesChanged();
        });
}

void SyncController::loadRecentLibraries() {
    m_recentLibraries.clear();
    if (m_recentFilePath.isEmpty()) return;
    QString readPath = m_recentFilePath;
    if (!QFileInfo::exists(readPath)) {
        const QString legacyPath =
            QFileInfo(readPath).dir().filePath(QStringLiteral("v2-recent-libraries.json"));
        if (QFileInfo::exists(legacyPath)) readPath = legacyPath;
    }
    for (const QJsonValue& val : JsonStore::readArray(readPath)) {
        if (!val.isObject()) continue;
        const QJsonObject obj = val.toObject();
        const QString dbPath = normalizePathOrUrl(obj.value(QStringLiteral("dbPath")).toString());
        if (dbPath.isEmpty()) continue;
        const QString savedDir = normalizePathOrUrl(obj.value(QStringLiteral("dirPath")).toString());
        m_recentLibraries.append(QVariantMap{
            {QStringLiteral("dbPath"), dbPath},
            {QStringLiteral("dirPath"),
             savedDir.isEmpty() ? QFileInfo(dbPath).absolutePath() : savedDir},
            {QStringLiteral("isNasShared"), obj.value(QStringLiteral("isNasShared")).toBool(false)},
            {QStringLiteral("nasLibraryId"), obj.value(QStringLiteral("nasLibraryId")).toString()},
            {QStringLiteral("name"),
             obj.value(QStringLiteral("name")).toString(deriveLibraryName(dbPath))},
            {QStringLiteral("lastOpenedAt"),
             static_cast<qint64>(obj.value(QStringLiteral("lastOpenedAt")).toDouble(0))},
        });
    }
    refreshRecentEntriesMeta();
    emit recentLibrariesChanged();
}

void SyncController::saveRecentLibraries() const {
    if (m_recentFilePath.isEmpty()) return;
    QJsonArray arr;
    for (const QVariant& v : m_recentLibraries) {
        const QVariantMap m = v.toMap();
        arr.append(QJsonObject{
            {QStringLiteral("dbPath"), m.value(QStringLiteral("dbPath")).toString()},
            {QStringLiteral("dirPath"), m.value(QStringLiteral("dirPath")).toString()},
            {QStringLiteral("isNasShared"), m.value(QStringLiteral("isNasShared")).toBool()},
            {QStringLiteral("nasLibraryId"), m.value(QStringLiteral("nasLibraryId")).toString()},
            {QStringLiteral("name"), m.value(QStringLiteral("name")).toString()},
            {QStringLiteral("lastOpenedAt"),
             static_cast<double>(m.value(QStringLiteral("lastOpenedAt")).toLongLong())},
        });
    }
    JsonStore::writeAtomicJson(m_recentFilePath, arr);
}

}  // namespace miaopic
