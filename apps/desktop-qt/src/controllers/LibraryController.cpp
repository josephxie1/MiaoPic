#include "controllers/LibraryController.h"

#include <QDir>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonObject>

#include <algorithm>

#include "controllers/AppShellController.h"
#include "controllers/EngineController.h"
#include "miaopic_ffi.h"
#include "providers/MediaRegistry.h"

namespace miaopic {

LibraryController::LibraryController(QObject* parent)
    : MasonrySourceBase(parent),
      m_folderModel(this),
      m_idleCheckpointTimer(this),
      m_watchRefreshDebounce(this),
      m_enrichRelayoutTimer(this),
      m_watchEpoch(std::make_shared<std::atomic<uint64_t>>(0)) {
    connect(&m_folderModel, &FolderTreeModel::inlineCreateChanged, this,
            &LibraryController::inlineFolderCreateChanged);

    // 空闲 60s 自动执行 WAL checkpoint(TRUNCATE)
    m_idleCheckpointTimer.setSingleShot(true);
    m_idleCheckpointTimer.setInterval(60'000);
    connect(&m_idleCheckpointTimer, &QTimer::timeout, this, &LibraryController::checkpointNow);

    // 外部目录变更防抖刷新 UI（避免短时间连续多批变更触发重排风暴）
    m_watchRefreshDebounce.setSingleShot(true);
    m_watchRefreshDebounce.setInterval(250);
    connect(&m_watchRefreshDebounce, &QTimer::timeout, this, [this]() {
        if (m_libraryOpen) {
            refreshSnapshot();
            refreshOffline();
        }
    });

    // 骨架素材视口/后台单遍富化回填自然宽高后 150ms 合批局部重排（避免逐卡跳动与全库重载）
    m_enrichRelayoutTimer.setSingleShot(true);
    m_enrichRelayoutTimer.setInterval(150);
    connect(&m_enrichRelayoutTimer, &QTimer::timeout, this, [this]() {
        if (m_libraryOpen && !m_assets.empty()) {
            rebuildLayoutFromAssets();
        }
    });
}

LibraryController::~LibraryController() { shutdown(); }

void LibraryController::initialize(EngineController* engineCtrl, MediaRegistry* mediaRegistry,
                                   AppShellController* shellCtrl, const QString& customConfigDir,
                                   bool autoOpen) {
    m_engineCtrl = engineCtrl;
    m_mediaRegistry = mediaRegistry;
    m_shellCtrl = shellCtrl;
    m_stateFilePath = AppPaths::resolveConfigFile(
        customConfigDir, QStringLiteral("library-state.json"),
        QStringLiteral("v3-library-state.json"));
    loadRecentFoldersState();

    if (m_mediaRegistry != nullptr) {
        connect(m_mediaRegistry, &MediaRegistry::thumbUpgraded, this,
                &LibraryController::handleThumbUpgraded, Qt::UniqueConnection);
        connect(m_mediaRegistry, &MediaRegistry::assetMetaEnriched, this,
                &LibraryController::handleAssetMetaEnriched, Qt::UniqueConnection);
    }
    if (m_shellCtrl != nullptr) {
        connect(m_shellCtrl, &AppShellController::showSubfolderContentsChanged, this,
                &LibraryController::handleShowSubfolderContentsChanged, Qt::UniqueConnection);
    }
    if (!autoOpen) return;

    QString initialDb = qEnvironmentVariable("MIAOPIC_LIBRARY_DB");
    if (initialDb.isEmpty()) initialDb = loadSavedDbPath();
    if (initialDb.isEmpty()) initialDb = defaultLibraryPath();
    if (!initialDb.isEmpty()) openLibrary(initialDb, false, false);
}

void LibraryController::shutdown(bool silent) {
    ++m_openSeq;
    ++m_snapshotSeq;
    ++m_locateSeq;
    const bool wasBusy = m_busy;
    m_busy = false;
    if (wasBusy && !silent) emit busyChanged();
    m_pendingLocateAssetId.clear();
    m_idleCheckpointTimer.stop();
    m_watchRefreshDebounce.stop();
    m_enrichRelayoutTimer.stop();
    m_watchEventHandle.invalidate();
    m_watchBoundEpoch = 0;
    if (m_watchEpoch) m_watchEpoch->store(0, std::memory_order_release);
    if (!m_libraryOpen && m_currentDbPath.isEmpty()) return;

    // 在关闭旧 DB 句柄之前通知下游控制器（如 BoardController 同步刷出脏节点至旧库、清空陈旧状态）
    emit libraryFlushBeforeSwitchRequested();
    emit libraryAboutToSwitch();
    ++m_libraryEpoch;

    const QByteArray dbUtf8 = m_currentDbPath.toUtf8();
    const MiaoEngineHandle* rawHandle =
        (m_engineCtrl != nullptr && m_engineCtrl->engineHandle().isValid())
            ? m_engineCtrl->engineHandle().raw()
            : nullptr;
    (void)FfiCallResult::takeRaw(
        miaopic_library_close(rawHandle, FfiAsync::cStrOrNull(dbUtf8)));

    if (m_mediaRegistry != nullptr) {
        m_mediaRegistry->removeSourcesWithPrefix(QStringLiteral("asset/"));
        m_mediaRegistry->removeSourcesWithPrefix(QStringLiteral("folder-preview/"));
    }
    m_assets.clear();
    m_assetIndexById.clear();
    ++m_dataEpoch;
    m_snapshotTruncated = false;
    m_snapshotMatchedTotal = 0;
    const bool wasLoadingMore = m_loadingMoreAssets;
    m_loadingMoreAssets = false;
    m_metaPending = false;
    const bool hadTags = !m_tags.isEmpty();
    m_tags.clear();
    m_smartFolders.clear();
    m_boards.clear();
    const bool hadSubfolders = !m_currentSubfolders.isEmpty();
    m_currentSubfolders.clear();
    m_metaLoaded = false;
    m_layoutUpToDate = false;
    m_didStartupPrewarm = false;
    m_scopePrewarmHints.clear();
    m_scopePrewarmOrder.clear();
    resetFilterState();
    m_buffer.reset();
    m_index.reset();
    m_folderModel.clear();
    m_folderNameById.clear();
    m_offlineRoots.clear();
    m_lastOnlineRootCount = -1;
    m_lastOfflineRootCount = -1;
    m_watcherCount = 0;
    //: 外部目录监听状态：当前没有在监听
    m_watcherSummary = tr("未监听");
    m_libraryOpen = false;
    m_readOnly = false;
    m_currentDbPath.clear();
    if (silent) return;

    emit libraryStateChanged();
    emit offlineStateChanged();
    emit watcherStateChanged();
    if (hadSubfolders) emit subfoldersChanged();
    emit recentFoldersChanged();
    if (hadTags) emit tagsChanged();
    emit snapshotChanged();
    if (wasLoadingMore) emit loadingMoreChanged();
    emit layoutUpdated();
}

void LibraryController::closeLocalSessionAfterLostLock() {
    if (!m_libraryOpen && m_currentDbPath.isEmpty()) return;

    ++m_snapshotSeq;
    ++m_locateSeq;
    m_pendingLocateAssetId.clear();
    m_idleCheckpointTimer.stop();
    m_watchRefreshDebounce.stop();
    m_watchEventHandle.invalidate();
    m_watchBoundEpoch = 0;
    ++m_libraryEpoch;
    if (m_watchEpoch) m_watchEpoch->store(0, std::memory_order_release);

    emit libraryAboutToSwitch();

    if (m_mediaRegistry != nullptr) {
        m_mediaRegistry->removeSourcesWithPrefix(QStringLiteral("asset/"));
        m_mediaRegistry->removeSourcesWithPrefix(QStringLiteral("folder-preview/"));
    }
    m_assets.clear();
    m_assetIndexById.clear();
    ++m_dataEpoch;
    m_snapshotTruncated = false;
    m_snapshotMatchedTotal = 0;
    const bool wasLoadingMore = m_loadingMoreAssets;
    m_loadingMoreAssets = false;
    m_metaPending = false;
    const bool hadTags = !m_tags.isEmpty();
    m_tags.clear();
    m_smartFolders.clear();
    m_boards.clear();
    const bool hadSubfolders = !m_currentSubfolders.isEmpty();
    m_currentSubfolders.clear();
    m_metaLoaded = false;
    m_layoutUpToDate = false;
    m_didStartupPrewarm = false;
    m_scopePrewarmHints.clear();
    m_scopePrewarmOrder.clear();
    resetFilterState();
    m_buffer.reset();
    m_index.reset();
    m_folderModel.clear();
    m_folderNameById.clear();
    m_offlineRoots.clear();
    m_lastOnlineRootCount = -1;
    m_lastOfflineRootCount = -1;
    m_watcherCount = 0;
    m_watcherSummary = tr("未监听");
    m_libraryOpen = false;
    m_readOnly = false;
    m_currentDbPath.clear();

    emit libraryStateChanged();
    emit offlineStateChanged();
    emit watcherStateChanged();
    if (hadSubfolders) emit subfoldersChanged();
    emit recentFoldersChanged();
    if (hadTags) emit tagsChanged();
    emit snapshotChanged();
    if (wasLoadingMore) emit loadingMoreChanged();
    emit layoutUpdated();
}

void LibraryController::openLibrary(const QString& dbPath, bool readOnly, bool forceTakeover) {
    if (m_engineCtrl == nullptr || !m_engineCtrl->engineHandle().isValid()) {
        m_lastError = tr("引擎尚未就绪");
        emit libraryStateChanged();
        emit libraryOpenFailed(dbPath, false, m_lastError);
        return;
    }
    const QString normalized = AppPaths::toNativeLocalPath(dbPath);
    if (normalized.isEmpty()) return;

    const bool prevOpen = m_libraryOpen;
    const bool prevReadOnly = m_readOnly;
    const QString prevDbPath = m_currentDbPath;

    // 异步开库前仅先停监听/定时器并执行非破坏性同步落盘（刷入在途备注与白板脏补丁），
    // 不提前关闭白板、独立白板窗口或销毁撤销栈，确保目标库占锁或打开失败时原库工作现场完整保留
    if (prevOpen || !prevDbPath.isEmpty()) {
        stopAllWatchers();
        m_idleCheckpointTimer.stop();
        emit libraryFlushBeforeSwitchRequested();
    }

    auto isSameParentDir = [](const QString& a, const QString& b) {
        if (a.isEmpty() || b.isEmpty()) return false;
        const QString dirA = QDir::cleanPath(QFileInfo(a).absolutePath());
        const QString dirB = QDir::cleanPath(QFileInfo(b).absolutePath());
#ifdef Q_OS_WIN
        return dirA.compare(dirB, Qt::CaseInsensitive) == 0;
#else
        return dirA == dirB;
#endif
    };
    auto isSameDbFile = [](const QString& a, const QString& b) {
        if (a.isEmpty() || b.isEmpty()) return false;
        const QString cleanA = QDir::cleanPath(QFileInfo(a).absoluteFilePath());
        const QString cleanB = QDir::cleanPath(QFileInfo(b).absoluteFilePath());
#ifdef Q_OS_WIN
        return cleanA.compare(cleanB, Qt::CaseInsensitive) == 0;
#else
        return cleanA == cleanB;
#endif
    };
    // Rust open_library_with_gen 在同目录切读写库（且非同文件同只读态命中早退）前会先释放旧 .miaopic-lock
    const bool sameDirLockMayRelease =
        !readOnly && prevOpen && !(isSameDbFile(prevDbPath, normalized) && !prevReadOnly) &&
        isSameParentDir(prevDbPath, normalized);

    const uint64_t seq = ++m_openSeq;
    m_busy = true;
    emit busyChanged();

    FfiAsync::dispatchOrFail(
        m_engineCtrl->engineHandle(), m_engineCtrl->dispatcher(), this, miaopic_library_open_async,
        [this, normalized, seq, prevOpen, prevDbPath, sameDirLockMayRelease](
            const FfiCallResult& res) {
            if (seq != m_openSeq) return;
            m_busy = false;
            emit busyChanged();

            if (res.code == MiaoFfiErrorCode_DbLocked) {
                if (sameDirLockMayRelease) {
                    closeLocalSessionAfterLostLock();
                }
                m_lockConflictOpen = true;
                m_lockConflictPath = normalized;
                m_lockConflictMessage = res.message;
                m_lockConflictOwner = JsonUtil::parseObject(res.payloadJsonUtf8)
                                          .value(QStringLiteral("lockOwner"))
                                          .toObject()
                                          .toVariantMap();
                emit lockConflictChanged();
                emit libraryOpenFailed(normalized, true, res.message);
                return;
            }
            if (res.code == MiaoFfiErrorCode_Cancelled) {
                if (m_libraryOpen && !m_readOnly) {
                    resetIdleCheckpointTimer();
                    startIndexedWatchers();
                }
                return;
            }
            if (!res.isOk()) {
                if (sameDirLockMayRelease) {
                    closeLocalSessionAfterLostLock();
                } else if (m_libraryOpen && !m_readOnly) {
                    resetIdleCheckpointTimer();
                    startIndexedWatchers();
                }
                m_lastError = res.message;
                emit libraryStateChanged();
                emit libraryOpenFailed(normalized, false, res.message);
                if (m_shellCtrl != nullptr) {
                    m_shellCtrl->showToast(tr("打开素材库失败：") + res.message,
                                           QStringLiteral("error"));
                }
                return;
            }

            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            m_lockConflictOpen = false;
            m_lockConflictPath.clear();
            m_lockConflictMessage.clear();
            m_lockConflictOwner.clear();
            emit lockConflictChanged();

            // 切库获锁成功：先推进 libraryEpoch 防止下游清理时误向已释放锁的旧库写盘，再广播 libraryAboutToSwitch 清理旧会话
            stopAllWatchers();
            m_idleCheckpointTimer.stop();
            m_pendingLocateAssetId.clear();
            ++m_locateSeq;
            ++m_libraryEpoch;
            if (m_watchEpoch) m_watchEpoch->store(m_libraryEpoch, std::memory_order_release);
            if (prevOpen || !prevDbPath.isEmpty()) {
                emit libraryAboutToSwitch();
            }
            if (m_mediaRegistry != nullptr) {
                m_mediaRegistry->removeSourcesWithPrefix(QStringLiteral("asset/"));
                m_mediaRegistry->removeSourcesWithPrefix(QStringLiteral("folder-preview/"));
            }

            m_currentDbPath = obj.value(QStringLiteral("dbPath")).toString(normalized);
            m_readOnly = obj.value(QStringLiteral("readOnly")).toBool(false);
            m_libraryOpen = true;
            m_metaLoaded = false;
            m_metaPending = false;
            if (m_loadingMoreAssets) {
                m_loadingMoreAssets = false;
                emit loadingMoreChanged();
            }
            m_layoutUpToDate = false;
            m_didStartupPrewarm = false;
            m_lastOnlineRootCount = -1;
            m_lastOfflineRootCount = -1;
            m_scopePrewarmHints.clear();
            m_scopePrewarmOrder.clear();
            m_lastError.clear();
            resetFilterState();
            m_history.clear();
            m_historyIndex = -1;
            recordNavHistory();
            saveLibraryState();
            emit filterChanged();
            emit libraryStateChanged();

            if (m_shellCtrl != nullptr) {
                //: 接在「已打开素材库」后面的后缀
                const QString badge = m_readOnly ? tr("（只读模式）") : QString();
                //: %1 要么为空，要么是后缀「（只读模式）」
                m_shellCtrl->showToast(tr("已打开素材库%1").arg(badge),
                                       m_readOnly ? QStringLiteral("info") : QStringLiteral("ok"));
            }

            // 优先立刻拉取首屏快照；外部目录探测与监听延后 350ms 避开首屏冷启 I/O 争抢
            refreshSnapshot();
            QTimer::singleShot(350, this, [this, seq]() {
                if (seq == m_openSeq && m_libraryOpen) refreshOffline();
            });
            if (!m_readOnly) resetIdleCheckpointTimer();
        },
        [this, normalized, seq](const FfiCallResult& submit) {
            if (seq != m_openSeq) return;
            m_busy = false;
            m_lastError = submit.message;
            if (m_libraryOpen && !m_readOnly) {
                resetIdleCheckpointTimer();
                startIndexedWatchers();
            }
            emit busyChanged();
            emit libraryStateChanged();
            emit libraryOpenFailed(normalized, false, submit.message);
        },
        normalized.toUtf8().constData(), readOnly, forceTakeover);
}

void LibraryController::openLibraryDir(const QString& dirOrUrl) {
    const QString local = AppPaths::toNativeLocalPath(dirOrUrl);
    if (local.isEmpty()) return;
    const QFileInfo info(local);
    openLibrary((info.isFile() && local.endsWith(QStringLiteral(".db"), Qt::CaseInsensitive))
                    ? local
                    : QDir(local).filePath(QStringLiteral("library.db")),
                false, false);
}

void LibraryController::syncKnownLibraryKind(const QString& kind, const QString& libraryNameHint) {
    const QString trimmedKind = kind.trimmed();
    if (trimmedKind.isEmpty()) return;
    const QString nextMode =
        (trimmedKind == QStringLiteral("indexed") || trimmedKind == QStringLiteral("nas_shared"))
            ? QStringLiteral("indexed")
            : QStringLiteral("managed");
    const QString trimmedName = libraryNameHint.trimmed();
    bool changed = false;
    if (m_libraryKind != trimmedKind) {
        m_libraryKind = trimmedKind;
        changed = true;
    }
    if (m_libraryMode != nextMode) {
        m_libraryMode = nextMode;
        changed = true;
    }
    if (!trimmedName.isEmpty() && m_libraryName != trimmedName) {
        m_libraryName = trimmedName;
        changed = true;
    }
    if (changed) emit libraryStateChanged();
}

void LibraryController::resolveLockConflict(bool readOnly, bool forceTakeover) {
    if (m_lockConflictPath.isEmpty()) return;
    const QString target = m_lockConflictPath;
    m_lockConflictOpen = false;
    emit lockConflictChanged();
    openLibrary(target, readOnly, forceTakeover);
}

void LibraryController::dismissLockConflict() {
    if (!m_lockConflictOpen) return;
    const QString conflictPath = m_lockConflictPath;
    m_lockConflictOpen = false;
    m_lockConflictPath.clear();
    m_lockConflictMessage.clear();
    m_lockConflictOwner.clear();
    emit lockConflictChanged();
    if (m_libraryOpen && !m_readOnly) {
        if (!m_idleCheckpointTimer.isActive()) resetIdleCheckpointTimer();
        if (m_watcherCount == 0) startIndexedWatchers();
    }
    emit libraryOpenFailed(conflictPath, false, QString());
}

void LibraryController::selectSection(const QString& section, const QString& folderId) {
    const QString normSec = section.isEmpty() ? QStringLiteral("all") : section;
    const QString normFolder = (normSec == QStringLiteral("folder")) ? folderId : QString();
    const bool clearingTrashSearch =
        (normSec == QStringLiteral("trash") && !m_nav.searchQuery.isEmpty());
    if (m_nav.section == normSec && m_nav.folderId == normFolder && m_nav.smartFolderId.isEmpty() &&
        m_similarAssetIds.isEmpty() && !clearingTrashSearch) {
        return;
    }
    m_nav.section = normSec;
    m_nav.folderId = normFolder;
    m_nav.smartFolderId.clear();
    m_similarAssetIds.clear();
    m_similarLabel.clear();
    m_similarMode.clear();
    m_similarVisibleLimit = 0;
    if (normSec == QStringLiteral("trash")) m_nav.searchQuery.clear();
    if (normSec == QStringLiteral("folder") && !normFolder.isEmpty()) {
        recordRecentFolder(normFolder);
    }
    commitFilterChange(true);
}

void LibraryController::handleShowSubfolderContentsChanged() {
    if (m_libraryOpen && m_nav.section == QStringLiteral("folder") && !m_nav.folderId.isEmpty()) {
        refreshViewOnly();
    }
}

void LibraryController::openSubfolder(const QString& folderId) {
    const QString fid = folderId.trimmed();
    if (fid.isEmpty()) return;
    if (!m_nav.folderId.isEmpty()) m_folderModel.setExpanded(m_nav.folderId, true);
    selectSection(QStringLiteral("folder"), fid);
}

void LibraryController::beginInlineCreateFolder(const QString& parentId,
                                                const QString& afterFolderId, bool prepend) {
    if (!m_libraryOpen || m_readOnly) {
        if (m_shellCtrl != nullptr) {
            m_shellCtrl->showToast(
                !m_libraryOpen ? tr("请先打开或创建一个素材库")
                               : tr("当前素材库处于只读模式，无法新建文件夹"),
                QStringLiteral("info"));
        }
        return;
    }
    m_folderModel.beginInlineCreate(parentId, afterFolderId, prepend);
}

struct LibraryController::ParsedSnapshotData {
    QJsonObject rootObj;
    bool metaIncluded = true;
    QString libraryName;
    QString libraryMode;
    QString libraryKind;
    int countAll = 0;
    int countOrphans = 0;
    int countUntagged = 0;
    int countTrashed = 0;
    QJsonArray folderTreeArr;
    QHash<QString, QString> folderNameById;
    QVariantList tags;
    QVariantList subfolders;
    QVector<QPair<QString, MediaSourceEntry>> folderPreviewEntries;
    std::vector<AssetCardRecord> assets;
    QHash<QString, uint32_t> assetIndexById;
    QVector<QPair<QString, MediaSourceEntry>> assetMediaEntries;
    std::shared_ptr<LayoutBuffer> layoutBuffer;
    std::shared_ptr<LayoutIndex> layoutIndex;
    double layoutContainerWidth = 0.0;
    int layoutColumns = 0;
    QString layoutViewMode;
    double layoutFooterHeight = 0.0;
    bool prewarmedInWorker = false;
};

QHash<QString, int> LibraryController::collectPrevThumbRevs() const {
    QHash<QString, int> prev;
    prev.reserve(static_cast<qsizetype>(m_assets.size()));
    for (const AssetCardRecord& oldRec : m_assets) {
        if (oldRec.thumbRevision > m_mediaRevision) prev.insert(oldRec.id, oldRec.thumbRevision);
    }
    return prev;
}

bool LibraryController::computeLayoutPair(double containerWidth, int columns,
                                          const QString& viewMode, double footerHeight,
                                          size_t itemCount, const std::vector<double>& ratios,
                                          std::shared_ptr<LayoutBuffer>* outBuf,
                                          std::shared_ptr<LayoutIndex>* outIdx, QString* outErr) {
    const MiaoFfiLayoutConfig cfg{
        containerWidth,
        static_cast<uint32_t>(columns),
        (columns >= 7) ? 10.0 : 14.0,
        footerHeight,
        0.0,
    };
    std::shared_ptr<LayoutBuffer> buf;
    if (viewMode == QStringLiteral("grid")) {
        buf = LayoutBuffer::computeGrid(cfg, static_cast<uint32_t>(itemCount), outErr);
    } else {
        buf = (viewMode == QStringLiteral("adaptive"))
                  ? LayoutBuffer::computeAdaptive(cfg, ratios, outErr)
                  : LayoutBuffer::compute(cfg, ratios, outErr);
    }
    if (!buf) return false;
    auto idx = std::make_shared<LayoutIndex>();
    idx->build(buf->cards());
    *outBuf = std::move(buf);
    *outIdx = std::move(idx);
    return true;
}

std::shared_ptr<LibraryController::ParsedSnapshotData> LibraryController::parseSnapshotInWorker(
    const QByteArray& payloadUtf8, const QString& currentDbPath, int mediaRevision,
    const QHash<QString, int>& prevThumbRevs, double containerWidth, int columns,
    const QString& viewMode, double footerHeight, const PrewarmPolicySnapshot& prewarmPolicy) {
    const QJsonDocument doc = QJsonDocument::fromJson(payloadUtf8);
    if (!doc.isObject()) return nullptr;
    const QJsonObject obj = doc.object();
    auto out = std::make_shared<ParsedSnapshotData>();
    out->rootObj = obj;
    out->metaIncluded = obj.value(QStringLiteral("metaIncluded")).toBool(true);

    if (out->metaIncluded) {
        if (const QJsonValue infoVal = obj.value(QStringLiteral("libraryInfo"));
            infoVal.isObject()) {
            const QJsonObject infoObj = infoVal.toObject();
            //: 素材库没有名称时的默认显示名
            out->libraryName =
                infoObj.value(QStringLiteral("name")).toString(tr("MiaoPic 素材库"));
            out->libraryMode =
                infoObj.value(QStringLiteral("mode")).toString(QStringLiteral("managed"));
            out->libraryKind =
                infoObj.value(QStringLiteral("libraryKind")).toString(out->libraryMode);
        } else {
            const QString dirName = QFileInfo(currentDbPath).dir().dirName();
            //: 名词：取不到目录名时素材库的默认显示名（不是「新建」这个动作）
            out->libraryName = dirName.isEmpty() ? tr("新建素材库") : dirName;
            out->libraryMode = QStringLiteral("managed");
            // 尚无 library_roots 的全新空库保持 libraryKind 为空，待首次建根或导入锁定模式
            out->libraryKind.clear();
        }
        const QJsonObject countsObj = obj.value(QStringLiteral("counts")).toObject();
        out->countAll = countsObj.value(QStringLiteral("all")).toInt();
        out->countOrphans = countsObj.value(QStringLiteral("orphans")).toInt();
        out->countUntagged = countsObj.value(QStringLiteral("untagged")).toInt();
        out->countTrashed = countsObj.value(QStringLiteral("trashed")).toInt();
        out->folderTreeArr = obj.value(QStringLiteral("folderTree")).toArray();
        auto collectFolderNames = [&](auto&& self, const QJsonArray& arr) -> void {
            for (const QJsonValue& v : arr) {
                if (!v.isObject()) continue;
                const QJsonObject fObj = v.toObject();
                const QString fid = fObj.value(QStringLiteral("id")).toString();
                if (!fid.isEmpty()) {
                    out->folderNameById.insert(fid, fObj.value(QStringLiteral("name")).toString());
                }
                const QJsonArray children = fObj.value(QStringLiteral("children")).toArray();
                if (!children.isEmpty()) self(self, children);
            }
        };
        collectFolderNames(collectFolderNames, out->folderTreeArr);
        out->tags = JsonUtil::toVariantMapList(obj.value(QStringLiteral("tags")).toArray());
    }

    const QJsonArray subArr = obj.value(QStringLiteral("subfolders")).toArray();
    out->subfolders.reserve(subArr.size());
    for (const QJsonValue& sv : subArr) {
        if (!sv.isObject()) continue;
        const QJsonObject sf = sv.toObject();
        QVariantList sampleList;
        const QJsonArray samplesArr = sf.value(QStringLiteral("samples")).toArray();
        sampleList.reserve(samplesArr.size());
        for (const QJsonValue& itemVal : samplesArr) {
            if (!itemVal.isObject()) continue;
            const QJsonObject sm = itemVal.toObject();
            const QString sid = sm.value(QStringLiteral("id")).toString();
            const QString absPath = sm.value(QStringLiteral("absPath")).toString();
            const QString fileHash = sm.value(QStringLiteral("fileHash")).toString();
            const bool isOffline = sm.value(QStringLiteral("isOffline")).toBool();
            if (!sid.isEmpty() && !absPath.isEmpty()) {
                out->folderPreviewEntries.append(
                    {QStringLiteral("folder-preview/") + sid,
                     MediaSourceEntry{absPath, isOffline, fileHash}});
            }
            sampleList.append(QVariantMap{
                {QStringLiteral("id"), sid},
                {QStringLiteral("fileName"), sm.value(QStringLiteral("fileName")).toString()},
                {QStringLiteral("ext"), sm.value(QStringLiteral("ext")).toString().toUpper()},
                {QStringLiteral("isOffline"), isOffline},
                {QStringLiteral("thumbUrl"),
                 (isOffline || sid.isEmpty())
                     ? QString()
                     : QStringLiteral("image://miaopic-thumb/folder-preview/%1?rev=%2")
                           .arg(sid)
                           .arg(mediaRevision)},
            });
        }
        out->subfolders.append(QVariantMap{
            {QStringLiteral("id"), sf.value(QStringLiteral("id")).toString()},
            {QStringLiteral("name"), sf.value(QStringLiteral("name")).toString()},
            {QStringLiteral("color"), sf.value(QStringLiteral("color")).toString()},
            {QStringLiteral("assetCount"), sf.value(QStringLiteral("assetCount")).toInt()},
            {QStringLiteral("totalCount"), sf.value(QStringLiteral("totalCount")).toInt()},
            {QStringLiteral("childFolderCount"),
             sf.value(QStringLiteral("childFolderCount")).toInt()},
            {QStringLiteral("samples"), sampleList},
        });
    }

    const QJsonArray assetsArr = obj.value(QStringLiteral("assets")).toArray();
    out->assets.reserve(static_cast<size_t>(assetsArr.size()));
    out->assetIndexById.reserve(assetsArr.size());
    out->assetMediaEntries.reserve(assetsArr.size());
    std::vector<double> ratios;
    if (viewMode != QStringLiteral("grid")) ratios.reserve(static_cast<size_t>(assetsArr.size()));
    for (const QJsonValue& val : assetsArr) {
        if (!val.isObject()) continue;
        const QJsonObject a = val.toObject();
        auto s = [&a](const char* k) { return a.value(QLatin1String(k)).toString(); };
        auto iv = [&a](const char* k) { return a.value(QLatin1String(k)).toInt(); };
        AssetCardRecord rec;
        rec.id = s("id");
        rec.fileName = s("fileName");
        rec.ext = s("ext");
        rec.fileHash = s("fileHash");
        rec.naturalWidth = iv("naturalWidth");
        rec.naturalHeight = iv("naturalHeight");
        rec.aspectRatio = a.value(QStringLiteral("aspectRatio")).toDouble(1.0);
        if (rec.aspectRatio <= 0.0) rec.aspectRatio = 1.0;
        rec.rating = iv("rating");
        rec.note = s("note");
        rec.sourceUrl = s("sourceUrl");
        rec.absPath = s("absPath");
        rec.isOffline = a.value(QStringLiteral("isOffline")).toBool();
        rec.hdrType = a.value(QStringLiteral("hdrType")).toString(QStringLiteral("none"));
        rec.colorMode = a.value(QStringLiteral("colorMode")).toString(QStringLiteral("RGB"));
        rec.bitDepth = a.value(QStringLiteral("bitDepth")).toInt(8);
        rec.iccProfile = a.value(QStringLiteral("iccProfile")).toString();
        const bool isHdrCard = !rec.hdrType.isEmpty() && rec.hdrType != QStringLiteral("none");
        if (!isHdrCard) {
            const QString cmUpper = rec.colorMode.toUpper();
            const QString iccLow = rec.iccProfile.toLower();
            QString spaceTag;
            if (cmUpper == QStringLiteral("CMYK")) {
                spaceTag = QStringLiteral("CMYK");
            } else if (iccLow.contains(QStringLiteral("p3"))) {
                spaceTag = QStringLiteral("P3");
            } else if (iccLow.contains(QStringLiteral("adobe"))) {
                spaceTag = QStringLiteral("Adobe RGB");
            } else if (iccLow.contains(QStringLiteral("2020"))) {
                spaceTag = QStringLiteral("BT.2020");
            } else if (iccLow.contains(QStringLiteral("prophoto"))) {
                spaceTag = QStringLiteral("ProPhoto");
            }
            if (!spaceTag.isEmpty() && rec.bitDepth >= 16) {
                rec.colorBadge = spaceTag + QStringLiteral(" · 16b");
            } else if (!spaceTag.isEmpty()) {
                rec.colorBadge = spaceTag;
            } else if (rec.bitDepth >= 16) {
                rec.colorBadge = QStringLiteral("16-bit");
            }
        }
        rec.thumbRevision = prevThumbRevs.value(rec.id, mediaRevision);
        rec.topColors = JsonUtil::toStringList(a.value(QStringLiteral("topColors")).toArray());
        rec.stackId = s("stackId");
        rec.stackCount = iv("stackCount");
        rec.provenanceType = s("provenanceType");
        if (viewMode != QStringLiteral("grid")) ratios.push_back(rec.aspectRatio);
        out->assetMediaEntries.append(
            {QStringLiteral("asset/") + rec.id,
             MediaSourceEntry{rec.absPath, rec.isOffline, rec.fileHash}});
        out->assetIndexById.insert(rec.id, static_cast<uint32_t>(out->assets.size()));
        out->assets.push_back(std::move(rec));
    }

    // 预计算布局缓冲与 O(log N + k) 线段树索引
    out->layoutContainerWidth = containerWidth;
    out->layoutColumns = columns;
    out->layoutViewMode = viewMode;
    out->layoutFooterHeight = footerHeight;
    if (!out->assets.empty() && containerWidth > 0.0) {
        computeLayoutPair(containerWidth, columns, viewMode, footerHeight, out->assets.size(),
                          ratios, &out->layoutBuffer, &out->layoutIndex, nullptr);
    }

    // 在工作线程解析完快照后立刻投递首屏 + 子文件夹封面 SSD 缓存预热，与 GUI 挂载卡片并行隐藏解码延迟
    if (!prewarmPolicy.cacheRoot.isEmpty()) {
        if (!out->assets.empty()) {
            QVector<ScopePrewarmItem> firstScreen;
            firstScreen.reserve(36);
            for (const AssetCardRecord& rec : out->assets) {
                if (firstScreen.size() >= 36) break;
                if (rec.isOffline || rec.id.isEmpty()) continue;
                firstScreen.append({QStringLiteral("asset/") + rec.id, rec.fileHash});
            }
            if (!firstScreen.isEmpty()) {
                dispatchThumbPrewarm(prewarmPolicy.cacheRoot, prewarmPolicy.bucket,
                                     prewarmPolicy.tier, prewarmPolicy.displayTier,
                                     prewarmPolicy.displayEdge, 0, 1, firstScreen, 36);
                out->prewarmedInWorker = true;
            }
        }
        if (!out->folderPreviewEntries.isEmpty()) {
            QVector<ScopePrewarmItem> subCovers;
            subCovers.reserve(18);
            QSet<QString> seenCoverIds;
            for (const auto& pair : out->folderPreviewEntries) {
                if (subCovers.size() >= 18) break;
                if (pair.second.forceOffline) continue;
                static const QString kFpPrefix = QStringLiteral("folder-preview/");
                const QString aid = pair.first.startsWith(kFpPrefix)
                                        ? (QStringLiteral("asset/") + pair.first.mid(kFpPrefix.size()))
                                        : pair.first;
                if (aid.isEmpty() || seenCoverIds.contains(aid)) continue;
                seenCoverIds.insert(aid);
                subCovers.append({aid, pair.second.fileHash});
            }
            if (!subCovers.isEmpty()) {
                dispatchThumbPrewarm(prewarmPolicy.cacheRoot, prewarmPolicy.bucket,
                                     prewarmPolicy.tier, prewarmPolicy.displayTier, 384, 1, 3,
                                     subCovers, 18);
            }
        }
    }
    return out;
}

LibraryController::PrewarmPolicySnapshot LibraryController::capturePrewarmPolicy() const {
    PrewarmPolicySnapshot snap;
    if (m_mediaRegistry != nullptr) {
        snap.cacheRoot = m_mediaRegistry->cacheRoot();
        snap.bucket = m_mediaRegistry->recommendedBucket();
        snap.tier = m_mediaRegistry->thumbTier();
        snap.displayTier = m_mediaRegistry->displayTier();
    }
    snap.displayEdge = m_displayThumbEdge;
    return snap;
}

QString LibraryController::currentScopeCacheKey() const {
    if (!m_similarAssetIds.isEmpty() || !m_nav.searchQuery.isEmpty() || !m_nav.tagIds.isEmpty() ||
        activeFacetCount() > 0) {
        return {};
    }
    return m_nav.section + QLatin1Char('|') + m_nav.folderId + QLatin1Char('|') +
           m_nav.smartFolderId + QLatin1Char('|') + m_nav.sortField + QLatin1Char('|') +
           m_nav.sortOrder + QLatin1Char('|') + (m_nav.collapseStacks ? QLatin1Char('1') : QLatin1Char('0'));
}

void LibraryController::dispatchThumbPrewarm(const QString& cacheRoot, uint32_t bucket,
                                             uint8_t tier, uint8_t displayTier, int requestedEdge,
                                             int priority, int replaceGroup,
                                             const QVector<ScopePrewarmItem>& items,
                                             int maxItems) {
    if (cacheRoot.isEmpty() || items.isEmpty()) return;
    QJsonArray arr;
    const int limit = std::clamp(maxItems, 1, 64);
    for (const ScopePrewarmItem& it : items) {
        if (arr.size() >= limit) break;
        if (it.assetId.isEmpty()) continue;
        QJsonObject obj{{QStringLiteral("assetId"), it.assetId}};
        if (!it.fileHash.isEmpty()) obj.insert(QStringLiteral("fileHash"), it.fileHash);
        arr.append(obj);
    }
    if (arr.isEmpty()) return;
    const int effEdge = (requestedEdge > 0 && static_cast<uint32_t>(requestedEdge) < bucket)
                            ? requestedEdge
                            : 0;
    const QJsonObject req{
        {QStringLiteral("bucket"), static_cast<int>(bucket)},
        {QStringLiteral("tier"), static_cast<int>(tier)},
        {QStringLiteral("displayTier"), static_cast<int>(displayTier)},
        {QStringLiteral("requestedEdge"), effEdge},
        {QStringLiteral("priority"), std::clamp(priority, 0, 2)},
        {QStringLiteral("replaceGroup"), std::clamp(replaceGroup, 0, 255)},
        {QStringLiteral("maxItems"), limit},
        {QStringLiteral("items"), arr},
    };
    (void)FfiCallResult::takeRaw(miaopic_thumb_prewarm_cached_batch(
        cacheRoot.toUtf8().constData(), JsonUtil::toCompact(req).constData()));
}

void LibraryController::rememberScopePrewarmHints(const QString& scopeKey) {
    if (scopeKey.isEmpty() || m_assets.empty()) return;
    QVector<ScopePrewarmItem> hints;
    hints.reserve(36);
    for (const AssetCardRecord& rec : m_assets) {
        if (hints.size() >= 36) break;
        if (rec.isOffline || rec.id.isEmpty()) continue;
        hints.append({QStringLiteral("asset/") + rec.id, rec.fileHash});
    }
    if (hints.isEmpty()) return;
    m_scopePrewarmHints.insert(scopeKey, std::move(hints));
    m_scopePrewarmOrder.removeAll(scopeKey);
    m_scopePrewarmOrder.append(scopeKey);
    constexpr qsizetype kMaxCachedScopes = 24;
    while (m_scopePrewarmOrder.size() > kMaxCachedScopes) {
        m_scopePrewarmHints.remove(m_scopePrewarmOrder.takeFirst());
    }
}

void LibraryController::prewarmThumbnailIndices(const std::vector<uint32_t>& indices,
                                                int requestedEdge, bool highPriority) {
    if (!m_libraryOpen || m_mediaRegistry == nullptr || m_assets.empty() || indices.empty()) {
        return;
    }
    const PrewarmPolicySnapshot policy = capturePrewarmPolicy();
    if (policy.cacheRoot.isEmpty()) return;
    const int effEdge = requestedEdge > 0 ? requestedEdge : policy.displayEdge;
    QVector<ScopePrewarmItem> batch;
    batch.reserve(static_cast<qsizetype>(std::min<size_t>(indices.size(), 48)));
    for (uint32_t idx : indices) {
        if (batch.size() >= 48) break;
        if (idx >= m_assets.size()) continue;
        const AssetCardRecord& rec = m_assets[idx];
        if (rec.isOffline || rec.id.isEmpty()) continue;
        batch.append({QStringLiteral("asset/") + rec.id, rec.fileHash});
    }
    if (batch.isEmpty()) return;
    dispatchThumbPrewarm(policy.cacheRoot, policy.bucket, policy.tier, policy.displayTier, effEdge,
                         highPriority ? 0 : 1, highPriority ? 1 : 2, batch, 48);
}

void LibraryController::requestSnapshot(bool includeMeta) {
    if (!m_libraryOpen || m_engineCtrl == nullptr || !m_engineCtrl->engineHandle().isValid()) {
        return;
    }
    // 若曾访问过目标文件夹/视图，在发起 SQLite 快照的 t=0ms 立即并行预热该目录首屏 SSD 缓存进内存 LRU
    const QString targetScopeKey = currentScopeCacheKey();
    if (!targetScopeKey.isEmpty()) {
        if (const auto hintIt = m_scopePrewarmHints.constFind(targetScopeKey);
            hintIt != m_scopePrewarmHints.constEnd() && !hintIt->isEmpty()) {
            const PrewarmPolicySnapshot policy = capturePrewarmPolicy();
            dispatchThumbPrewarm(policy.cacheRoot, policy.bucket, policy.tier, policy.displayTier,
                                 policy.displayEdge, 0, 1, *hintIt, 36);
        }
    }
    // 粘性保留未完成的元数据刷新诉求，防止并发的纯视图请求覆盖掉先前的 includeMeta=true
    if (includeMeta) m_metaPending = true;
    const bool effectiveIncludeMeta = includeMeta || m_metaPending;
    const QJsonObject qObj = buildSnapshotQueryObject(effectiveIncludeMeta);
    const uint64_t snapSeq = ++m_snapshotSeq;
    const uint64_t expectedEpoch = m_libraryEpoch;
    if (m_loadingMoreAssets) {
        m_loadingMoreAssets = false;
        emit loadingMoreChanged();
    }

    FfiAsync::dispatch(
        m_engineCtrl->engineHandle(), m_engineCtrl->dispatcher(), this,
        miaopic_library_snapshot_async,
        [this, snapSeq, expectedEpoch](const FfiCallResult& res) {
            if (snapSeq != m_snapshotSeq || expectedEpoch != m_libraryEpoch || !m_libraryOpen) {
                return;
            }
            if (res.code == MiaoFfiErrorCode_Cancelled) {
                return;
            }
            if (!res.isOk()) {
                m_lastError = res.message;
                emit libraryStateChanged();
                return;
            }

            const PrewarmPolicySnapshot prewarmPolicy = capturePrewarmPolicy();
            // 中小快照（< 32KB）直接同步解析；大快照移至后台线程池解析 JSON + 构建布局线段树，避免 50k+ 图掉帧
            constexpr qsizetype kAsyncParseThresholdBytes = 32 * 1024;
            if (res.payloadJsonUtf8.size() < kAsyncParseThresholdBytes) {
                if (auto parsed = parseSnapshotInWorker(
                        res.payloadJsonUtf8, m_currentDbPath, m_mediaRevision,
                        collectPrevThumbRevs(), m_lastContainerWidth, m_lastColumns, m_lastViewMode,
                        m_lastFooterHeight, prewarmPolicy)) {
                    applyParsedSnapshot(std::move(parsed));
                }
                return;
            }

            UiAsync::runOnPool(
                nullptr, this,
                [payloadCopy = res.payloadJsonUtf8, dbPathCopy = m_currentDbPath,
                 mediaRevCopy = m_mediaRevision, prevThumbRevs = collectPrevThumbRevs(),
                 widthCopy = m_lastContainerWidth, colsCopy = m_lastColumns,
                 viewModeCopy = m_lastViewMode, footerCopy = m_lastFooterHeight, prewarmPolicy]() {
                    return parseSnapshotInWorker(payloadCopy, dbPathCopy, mediaRevCopy,
                                                 prevThumbRevs, widthCopy, colsCopy, viewModeCopy,
                                                 footerCopy, prewarmPolicy);
                },
                [this, snapSeq, expectedEpoch](std::shared_ptr<ParsedSnapshotData> parsed) {
                    if (snapSeq != m_snapshotSeq || expectedEpoch != m_libraryEpoch ||
                        !m_libraryOpen) {
                        return;
                    }
                    if (parsed) applyParsedSnapshot(std::move(parsed));
                });
        },
        m_currentDbPath.toUtf8().constData(), JsonUtil::toCompact(qObj).constData());
}

void LibraryController::loadMoreAssets() {
    if (!m_libraryOpen || !m_snapshotTruncated || m_loadingMoreAssets ||
        m_engineCtrl == nullptr || !m_engineCtrl->engineHandle().isValid()) {
        return;
    }
    const uint64_t expectedSnapSeq = m_snapshotSeq;
    const uint64_t expectedEpoch = m_libraryEpoch;

    if (!m_similarAssetIds.isEmpty()) {
        const qsizetype start = m_similarVisibleLimit;
        if (start >= m_similarAssetIds.size()) {
            m_snapshotTruncated = false;
            emit snapshotChanged();
            return;
        }
        const QStringList nextSlice = m_similarAssetIds.mid(start, kSimilarLoadMoreStep);
        const qsizetype nextLimit =
            std::min<qsizetype>(m_similarAssetIds.size(), start + nextSlice.size());
        QJsonObject qObj{
            {QStringLiteral("includeMeta"), false},
            {QStringLiteral("assetIds"), QJsonArray::fromStringList(nextSlice)},
        };
        m_loadingMoreAssets = true;
        emit loadingMoreChanged();

        FfiAsync::dispatchOrFail(
            m_engineCtrl->engineHandle(), m_engineCtrl->dispatcher(), this,
            miaopic_library_snapshot_async,
            [this, expectedSnapSeq, expectedEpoch, nextLimit](const FfiCallResult& res) {
                if (expectedSnapSeq != m_snapshotSeq || expectedEpoch != m_libraryEpoch ||
                    !m_libraryOpen || m_similarAssetIds.isEmpty()) {
                    return;
                }
                if (res.code == MiaoFfiErrorCode_Cancelled || !res.isOk()) {
                    m_loadingMoreAssets = false;
                    emit loadingMoreChanged();
                    if (res.code != MiaoFfiErrorCode_Cancelled) {
                        m_lastError = res.message;
                        emit libraryStateChanged();
                    }
                    return;
                }
                UiAsync::runOnPool(
                    nullptr, this,
                    [payloadCopy = res.payloadJsonUtf8, dbPathCopy = m_currentDbPath,
                     mediaRevCopy = m_mediaRevision, prevThumbRevs = collectPrevThumbRevs()]() {
                        return parseSnapshotInWorker(payloadCopy, dbPathCopy, mediaRevCopy,
                                                     prevThumbRevs, 0.0, 1,
                                                     QStringLiteral("masonry"), 0.0, {});
                    },
                    [this, expectedSnapSeq, expectedEpoch,
                     nextLimit](std::shared_ptr<ParsedSnapshotData> parsed) {
                        if (expectedSnapSeq != m_snapshotSeq || expectedEpoch != m_libraryEpoch ||
                            !m_libraryOpen || m_similarAssetIds.isEmpty()) {
                            return;
                        }
                        m_loadingMoreAssets = false;
                        m_similarVisibleLimit = nextLimit;
                        emit loadingMoreChanged();
                        if (parsed) applyAppendedPage(std::move(parsed));
                    });
            },
            [this, expectedSnapSeq, expectedEpoch](const FfiCallResult& submit) {
                if (expectedSnapSeq != m_snapshotSeq || expectedEpoch != m_libraryEpoch) return;
                m_loadingMoreAssets = false;
                m_lastError = submit.message;
                emit loadingMoreChanged();
                emit libraryStateChanged();
            },
            m_currentDbPath.toUtf8().constData(), JsonUtil::toCompact(qObj).constData());
        return;
    }

    m_loadingMoreAssets = true;
    emit loadingMoreChanged();

    QJsonObject qObj = buildSnapshotQueryObject(false);
    qObj.insert(QStringLiteral("offset"), static_cast<qint64>(m_assets.size()));
    qObj.insert(QStringLiteral("limit"), 10000);

    FfiAsync::dispatchOrFail(
        m_engineCtrl->engineHandle(), m_engineCtrl->dispatcher(), this,
        miaopic_library_snapshot_async,
        [this, expectedSnapSeq, expectedEpoch](const FfiCallResult& res) {
            if (expectedSnapSeq != m_snapshotSeq || expectedEpoch != m_libraryEpoch ||
                !m_libraryOpen) {
                return;
            }
            if (res.code == MiaoFfiErrorCode_Cancelled || !res.isOk()) {
                m_loadingMoreAssets = false;
                emit loadingMoreChanged();
                if (res.code != MiaoFfiErrorCode_Cancelled) {
                    m_lastError = res.message;
                    emit libraryStateChanged();
                }
                return;
            }
            UiAsync::runOnPool(
                nullptr, this,
                [payloadCopy = res.payloadJsonUtf8, dbPathCopy = m_currentDbPath,
                 mediaRevCopy = m_mediaRevision, prevThumbRevs = collectPrevThumbRevs()]() {
                    return parseSnapshotInWorker(payloadCopy, dbPathCopy, mediaRevCopy,
                                                 prevThumbRevs, 0.0, 1, QStringLiteral("masonry"),
                                                 0.0, {});
                },
                [this, expectedSnapSeq, expectedEpoch](std::shared_ptr<ParsedSnapshotData> parsed) {
                    if (expectedSnapSeq != m_snapshotSeq || expectedEpoch != m_libraryEpoch ||
                        !m_libraryOpen) {
                        return;
                    }
                    m_loadingMoreAssets = false;
                    emit loadingMoreChanged();
                    if (parsed) applyAppendedPage(std::move(parsed));
                });
        },
        [this, expectedSnapSeq, expectedEpoch](const FfiCallResult& submit) {
            if (expectedSnapSeq != m_snapshotSeq || expectedEpoch != m_libraryEpoch) return;
            m_loadingMoreAssets = false;
            m_lastError = submit.message;
            emit loadingMoreChanged();
            emit libraryStateChanged();
        },
        m_currentDbPath.toUtf8().constData(), JsonUtil::toCompact(qObj).constData());
}

void LibraryController::applyAppendedPage(std::shared_ptr<ParsedSnapshotData> parsed) {
    if (!parsed) return;
    size_t appended = 0;
    QVector<QPair<QString, MediaSourceEntry>> newEntries;
    newEntries.reserve(static_cast<qsizetype>(parsed->assets.size()));
    m_assets.reserve(m_assets.size() + parsed->assets.size());
    for (size_t i = 0; i < parsed->assets.size(); ++i) {
        AssetCardRecord& rec = parsed->assets[i];
        if (m_assetIndexById.contains(rec.id)) continue;
        const auto newIdx = static_cast<uint32_t>(m_assets.size());
        m_assetIndexById.insert(rec.id, newIdx);
        if (i < static_cast<size_t>(parsed->assetMediaEntries.size())) {
            newEntries.append(parsed->assetMediaEntries[static_cast<qsizetype>(i)]);
        }
        m_assets.push_back(std::move(rec));
        ++appended;
    }

    if (!m_similarAssetIds.isEmpty()) {
        m_snapshotMatchedTotal = static_cast<int>(m_similarAssetIds.size());
        m_snapshotTruncated = (m_similarVisibleLimit < m_similarAssetIds.size());
    } else {
        const int reportedTotal = parsed->rootObj.value(QStringLiteral("matchedTotal"))
                                      .toInt(static_cast<int>(m_assets.size()));
        m_snapshotMatchedTotal = std::max(reportedTotal, static_cast<int>(m_assets.size()));
        const bool serverTruncated = parsed->rootObj.value(QStringLiteral("truncated")).toBool(false);
        // 若服务端无新增有效项，强制停止继续翻页以防死循环
        m_snapshotTruncated = serverTruncated && appended > 0;
    }

    if (appended > 0) {
        ++m_dataEpoch;
        if (m_mediaRegistry != nullptr && !newEntries.isEmpty()) {
            m_mediaRegistry->upsertSources(newEntries);
        }
        m_layoutUpToDate = false;
        rebuildLayoutFromAssets();
    }
    emit snapshotChanged();

    if (!m_pendingLocateAssetId.isEmpty()) {
        const QString targetId = std::exchange(m_pendingLocateAssetId, QString());
        const auto it = m_assetIndexById.constFind(targetId);
        if (it != m_assetIndexById.constEnd() && it.value() < m_assets.size()) {
            emit assetLocateReady(static_cast<int>(it.value()), targetId);
        } else if (m_snapshotTruncated && m_assets.size() < 200000) {
            m_pendingLocateAssetId = targetId;
            loadMoreAssets();
        } else if (m_nav.section != QStringLiteral("all")) {
            m_pendingLocateAssetId = targetId;
            resetAllFilters();
        }
    }
}

void LibraryController::applyParsedSnapshot(std::shared_ptr<ParsedSnapshotData> parsed) {
    if (!parsed) return;
    const bool metaIncluded = parsed->metaIncluded;
    const QString prevName = m_libraryName;
    const QString prevMode = m_libraryMode;
    const QString prevKind = m_libraryKind;
    bool tagsUpdated = false;

    if (metaIncluded) {
        m_metaLoaded = true;
        m_metaPending = false;
        m_libraryName = std::move(parsed->libraryName);
        m_libraryMode = std::move(parsed->libraryMode);
        m_libraryKind = std::move(parsed->libraryKind);
        m_countAll = parsed->countAll;
        m_countOrphans = parsed->countOrphans;
        m_countUntagged = parsed->countUntagged;
        m_countTrashed = parsed->countTrashed;
        m_folderModel.setTreeFromJson(parsed->folderTreeArr);
        m_folderNameById = std::move(parsed->folderNameById);
        if (m_tags != parsed->tags) {
            m_tags = std::move(parsed->tags);
            tagsUpdated = true;
        }
    }

    const bool subsChanged = (parsed->subfolders != m_currentSubfolders);
    if (m_mediaRegistry != nullptr) {
        m_mediaRegistry->upsertSources(parsed->folderPreviewEntries);
    }
    if (subsChanged) m_currentSubfolders = std::move(parsed->subfolders);

    applySnapshotSearchMeta(parsed->rootObj, metaIncluded);

    m_assets = std::move(parsed->assets);
    m_assetIndexById = std::move(parsed->assetIndexById);
    ++m_dataEpoch;
    if (!m_similarAssetIds.isEmpty()) {
        m_snapshotMatchedTotal = static_cast<int>(m_similarAssetIds.size());
        m_snapshotTruncated = (m_similarVisibleLimit < m_similarAssetIds.size());
    } else {
        m_snapshotTruncated = parsed->rootObj.value(QStringLiteral("truncated")).toBool(false);
        m_snapshotMatchedTotal =
            parsed->rootObj.value(QStringLiteral("matchedTotal")).toInt(static_cast<int>(m_assets.size()));
    }
    if (m_mediaRegistry != nullptr) {
        m_mediaRegistry->upsertSources(parsed->assetMediaEntries);
    }
    rememberScopePrewarmHints(currentScopeCacheKey());
    if (parsed->prewarmedInWorker) {
        m_didStartupPrewarm = true;
    } else {
        triggerStartupThumbPrewarm();
    }

    // 先更新子文件夹分区高度，再通知瀑布流挂载首屏卡片，避免 topPadding 滞后引发二次重挂载与误拉缩略图
    if (subsChanged) emit subfoldersChanged();

    const bool layoutMatches = qFuzzyCompare(parsed->layoutContainerWidth, m_lastContainerWidth) &&
                               parsed->layoutColumns == m_lastColumns &&
                               parsed->layoutViewMode == m_lastViewMode &&
                               qFuzzyCompare(parsed->layoutFooterHeight, m_lastFooterHeight);
    if (m_assets.empty()) {
        m_buffer.reset();
        m_index.reset();
        m_layoutUpToDate = true;
        emit layoutUpdated();
    } else if (layoutMatches && parsed->layoutBuffer && parsed->layoutIndex) {
        m_buffer = std::move(parsed->layoutBuffer);
        m_index = std::move(parsed->layoutIndex);
        m_layoutUpToDate = true;
        emit layoutUpdated();
    } else {
        m_layoutUpToDate = false;
        rebuildLayoutFromAssets();
    }

    if (m_libraryName != prevName || m_libraryMode != prevMode || m_libraryKind != prevKind) {
        emit libraryStateChanged();
    }
    if (metaIncluded) emit recentFoldersChanged();
    if (tagsUpdated) emit tagsChanged();
    emit snapshotChanged();

    if (!m_pendingLocateAssetId.isEmpty()) {
        const QString targetId = std::exchange(m_pendingLocateAssetId, QString());
        const auto it = m_assetIndexById.constFind(targetId);
        if (it != m_assetIndexById.constEnd() && it.value() < m_assets.size()) {
            emit assetLocateReady(static_cast<int>(it.value()), targetId);
        } else if (m_snapshotTruncated && m_assets.size() < 200000) {
            m_pendingLocateAssetId = targetId;
            loadMoreAssets();
        } else if (m_nav.section != QStringLiteral("all")) {
            m_pendingLocateAssetId = targetId;
            resetAllFilters();
        }
    }
}

void LibraryController::triggerStartupThumbPrewarm() {
    if (m_didStartupPrewarm || m_mediaRegistry == nullptr || m_assets.empty()) return;
    const PrewarmPolicySnapshot policy = capturePrewarmPolicy();
    if (policy.cacheRoot.isEmpty()) return;
    m_didStartupPrewarm = true;

    QVector<ScopePrewarmItem> items;
    items.reserve(36);
    for (const AssetCardRecord& rec : m_assets) {
        if (items.size() >= 36) break;
        if (rec.isOffline || rec.id.isEmpty()) continue;
        items.append({QStringLiteral("asset/") + rec.id, rec.fileHash});
    }
    dispatchThumbPrewarm(policy.cacheRoot, policy.bucket, policy.tier, policy.displayTier,
                         policy.displayEdge, 0, 1, items, 36);
}

void LibraryController::reloadAllThumbnails() {
    ++m_mediaRevision;
    ++m_dataEpoch;
    for (AssetCardRecord& rec : m_assets) rec.thumbRevision = m_mediaRevision;
    emit cardDataChanged();
}

}  // namespace miaopic
