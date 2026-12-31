#include "controllers/AiMcpController.h"

#include <QClipboard>
#include <QFileInfo>
#include <QGuiApplication>
#include <QImage>
#include <QJsonArray>
#include <QJsonObject>
#include <QMimeData>
#include <QUrl>

#include "controllers/AppShellController.h"
#include "controllers/EngineController.h"
#include "controllers/LibraryController.h"
#include "miaopic_ffi.h"

namespace miaopic {

void AiMcpController::applyE2StatusObject(const QJsonObject& obj) {
    if (obj.contains(QStringLiteral("localAi"))) {
        const QJsonObject localObj = obj.value(QStringLiteral("localAi")).toObject();
        m_localAiConfig = localObj.toVariantMap();
        if (!m_rawConfig.isEmpty()) {
            m_rawConfig.insert(QStringLiteral("localAi"), localObj);
        }
    }
    if (obj.contains(QStringLiteral("hardware"))) {
        m_hardwareProfile = obj.value(QStringLiteral("hardware")).toObject().toVariantMap();
    }
    if (obj.contains(QStringLiteral("guardDecision"))) {
        m_vramGuardDecision = obj.value(QStringLiteral("guardDecision")).toObject().toVariantMap();
    }
    if (obj.contains(QStringLiteral("worker"))) {
        m_localWorkerStatus = obj.value(QStringLiteral("worker")).toObject().toVariantMap();
    }
    if (obj.contains(QStringLiteral("modelPacks"))) {
        m_modelPacks = JsonUtil::toVariantMapList(obj.value(QStringLiteral("modelPacks")).toArray());
    }
    if (obj.contains(QStringLiteral("vectorStats")) &&
        obj.value(QStringLiteral("vectorStats")).isObject()) {
        m_vectorStats = obj.value(QStringLiteral("vectorStats")).toObject().toVariantMap();
    }
    emit localAiStateChanged();
}

void AiMcpController::refreshLocalAiStatus() {
    if (!m_engine || !m_engine->engineHandle().isValid() || m_configDir.isEmpty()) return;
    const QByteArray dirUtf8 = m_configDir.toUtf8();
    const bool hasOpenLib = (m_library != nullptr && m_library->libraryOpen());
    const uint64_t expectedEpoch = currentLibraryEpoch();
    const uint64_t seq = ++m_localAiStatusSeq;
    const QByteArray dbUtf8 = hasOpenLib ? m_library->currentDbPath().toUtf8() : QByteArray();
    FfiAsync::dispatch(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e2_status_async,
        [this, expectedEpoch, seq, hasOpenLib](const FfiCallResult& res) {
            if (!res.isOk() || seq != m_localAiStatusSeq) return;
            QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            const bool libStillMatches =
                hasOpenLib ? (m_library != nullptr && m_library->libraryOpen() &&
                              currentLibraryEpoch() == expectedEpoch)
                           : (m_library == nullptr || !m_library->libraryOpen());
            if (!libStillMatches) {
                obj.remove(QStringLiteral("vectorStats"));
            }
            applyE2StatusObject(obj);
        },
        dirUtf8.constData(), FfiAsync::cStrOrNull(dbUtf8));
}

void AiMcpController::saveLocalAiConfig(const QVariantMap& patch) {
    if (!m_engine || !m_engine->engineHandle().isValid() || m_configDir.isEmpty()) return;
    QVariantMap merged = m_localAiConfig;
    for (auto it = patch.cbegin(); it != patch.cend(); ++it) {
        merged.insert(it.key(), it.value());
    }
    const QJsonObject obj = QJsonObject::fromVariantMap(merged);
    const QByteArray dirUtf8 = m_configDir.toUtf8();
    const QByteArray body = JsonUtil::toCompact(obj);
    FfiAsync::dispatch(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e2_save_local_config_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("保存设置失败：%1").arg(res.message),
                          QStringLiteral("error"));
                return;
            }
            applyE2StatusObject(JsonUtil::parseObject(res.payloadJsonUtf8));
            showToast(tr("本地 AI 设置已保存"), QStringLiteral("ok"));
            refreshLocalAiStatus();
        },
        dirUtf8.constData(), body.constData());
}

void AiMcpController::setLocalModelTier(const QString& tier) {
    if (!m_engine || !m_engine->engineHandle().isValid() || m_configDir.isEmpty()) return;
    const QJsonObject payload{
        {QStringLiteral("action"), QStringLiteral("set_tier")},
        {QStringLiteral("tier"), tier.trimmed().toLower()},
    };
    const QByteArray dirUtf8 = m_configDir.toUtf8();
    const QByteArray body = JsonUtil::toCompact(payload);
    FfiAsync::dispatch(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e2_manage_model_pack_async,
        [this, t = tier.trimmed().toLower()](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("切换模型档位失败：%1").arg(res.message),
                          QStringLiteral("error"));
                return;
            }
            applyE2StatusObject(JsonUtil::parseObject(res.payloadJsonUtf8));
            const QString label = t == QStringLiteral("pro")
                                      //: 离线 AI 模型的档位名称，填入「离线模型已切换为：%1」
                                      ? tr("高精度版")
                                      : (t == QStringLiteral("custom")
                                             //: 离线 AI 模型的档位名称，填入「离线模型已切换为：%1」
                                             ? tr("自定义模型")
                                             : (t == QStringLiteral("lite")
                                                    //: 离线 AI 模型的档位名称，填入「离线模型已切换为：%1」
                                                    ? tr("轻量版")
                                                    //: 离线 AI 模型的档位名称（由程序自动挑选档位），填入「离线模型已切换为：%1」
                                                    : tr("自动推荐")));
            showToast(tr("离线模型已切换为：%1").arg(label), QStringLiteral("ok"));
            refreshLocalAiStatus();
        },
        dirUtf8.constData(), body.constData());
}

void AiMcpController::downloadModelPack(const QString& tier) {
    if (m_aiTaskRunning) {
        showToast(tr("已有后台 AI 任务正在执行，请稍候"), QStringLiteral("info"));
        return;
    }
    if (!m_engine || !m_engine->engineHandle().isValid() || m_configDir.isEmpty()) return;
    const QString lower = tier.trimmed().toLower();
    const QString norm = (lower == QStringLiteral("pro") || lower == QStringLiteral("custom"))
                             ? lower
                             : QStringLiteral("lite");
    m_aiTaskRunning = true;
    m_aiTaskIsGlobal = true;
    m_aiTaskLabel = norm == QStringLiteral("pro")
                        ? tr("正在下载高精度版模型")
                        : (norm == QStringLiteral("custom")
                               ? tr("正在准备自定义模型")
                               : tr("正在下载轻量版模型"));
    m_aiTaskDone = 0;
    m_aiTaskTotal = norm == QStringLiteral("custom") ? 4 : 8;
    m_aiTaskCurrentItem.clear();
    emit aiTaskChanged();

    const QJsonObject payload{
        {QStringLiteral("action"), QStringLiteral("download")},
        {QStringLiteral("tier"), norm},
    };
    const QByteArray dirUtf8 = m_configDir.toUtf8();
    const QByteArray body = JsonUtil::toCompact(payload);
    FfiAsync::dispatch(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e2_manage_model_pack_async,
        [this](const FfiCallResult& res) {
            m_aiTaskRunning = false;
            m_aiTaskIsGlobal = false;
            emit aiTaskChanged();
            if (!res.isOk()) {
                showToast(tr("下载失败：%1").arg(res.message),
                          QStringLiteral("error"));
                refreshLocalAiStatus();
                return;
            }
            showToast(tr("离线模型下载完成"), QStringLiteral("ok"));
            refreshLocalAiStatus();
        },
        dirUtf8.constData(), body.constData());
}

void AiMcpController::importLocalModelDir(const QString& tier, const QString& srcDir) {
    if (!m_engine || !m_engine->engineHandle().isValid() || m_configDir.isEmpty()) return;
    const QString cleanDir = AppPaths::toCleanLocalPath(srcDir);
    if (cleanDir.isEmpty()) return;
    const QJsonObject payload{
        {QStringLiteral("action"), QStringLiteral("import_dir")},
        {QStringLiteral("tier"), tier.trimmed().toLower()},
        {QStringLiteral("srcDir"), cleanDir},
    };
    const QByteArray dirUtf8 = m_configDir.toUtf8();
    const QByteArray body = JsonUtil::toCompact(payload);
    FfiAsync::dispatch(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e2_manage_model_pack_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("导入模型目录失败：%1").arg(res.message),
                          QStringLiteral("error"));
                return;
            }
            const int cnt =
                JsonUtil::parseObject(res.payloadJsonUtf8).value(QStringLiteral("copiedFiles")).toInt();
            showToast(tr("已导入 %n 个模型文件", nullptr, cnt),
                      QStringLiteral("ok"));
            refreshLocalAiStatus();
        },
        dirUtf8.constData(), body.constData());
}

void AiMcpController::uninstallModelPack(const QString& tier) {
    if (!m_engine || !m_engine->engineHandle().isValid() || m_configDir.isEmpty()) return;
    const QJsonObject payload{
        {QStringLiteral("action"), QStringLiteral("uninstall")},
        {QStringLiteral("tier"), tier.trimmed().toLower()},
    };
    const QByteArray dirUtf8 = m_configDir.toUtf8();
    const QByteArray body = JsonUtil::toCompact(payload);
    FfiAsync::dispatch(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e2_manage_model_pack_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("删除模型失败：%1").arg(res.message),
                          QStringLiteral("error"));
                return;
            }
            applyE2StatusObject(JsonUtil::parseObject(res.payloadJsonUtf8));
            showToast(tr("已删除离线模型，空间已释放"), QStringLiteral("ok"));
            refreshLocalAiStatus();
        },
        dirUtf8.constData(), body.constData());
}

void AiMcpController::stopLocalWorker() {
    if (!m_engine || !m_engine->engineHandle().isValid()) return;
    FfiAsync::dispatch(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e2_stop_worker_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) return;
            const bool stopped =
                JsonUtil::parseObject(res.payloadJsonUtf8).value(QStringLiteral("stopped")).toBool();
            showToast(stopped ? tr("显存已释放")
                              : tr("当前未占用显存"),
                      QStringLiteral("ok"));
            refreshLocalAiStatus();
        });
}

void AiMcpController::buildVisualIndex(const QStringList& assetIds) {
    if (m_aiTaskRunning) {
        showToast(tr("已有后台 AI 任务正在执行"), QStringLiteral("info"));
        return;
    }
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        return;
    }
    if (m_library->readOnly()) {
        showToast(tr("只读素材库禁止写入视觉向量索引"), QStringLiteral("error"));
        return;
    }

    m_aiTaskRunning = true;
    m_aiTaskIsGlobal = false;
    m_aiTaskLabel = tr("正在建立搜图索引");
    m_aiTaskDone = 0;
    m_aiTaskTotal = assetIds.size();
    m_aiTaskCurrentItem.clear();
    emit aiTaskChanged();

    const QByteArray dirUtf8 = m_configDir.toUtf8();
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray idsUtf8 =
        assetIds.isEmpty() ? QByteArray() : JsonUtil::toCompact(QJsonArray::fromStringList(assetIds));
    const bool ro = m_library->readOnly();

    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e2_build_visual_index_async,
        [this](const FfiCallResult& res) {
            m_aiTaskRunning = false;
            m_aiTaskIsGlobal = false;
            emit aiTaskChanged();
            if (!res.isOk()) {
                showToast(tr("构建本地视觉索引失败：%1").arg(res.message),
                          QStringLiteral("error"));
                refreshLocalAiStatus();
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            const int indexed = obj.value(QStringLiteral("indexed")).toInt(0);
            const int failed = obj.value(QStringLiteral("failed")).toInt(0);
            const bool paused = obj.value(QStringLiteral("pausedByVramGuard")).toBool(false);
            const QString notice = obj.value(QStringLiteral("guardNotice")).toString();
            if (paused) {
                showToast(tr("已自动暂停：%1（已完成 %n 项）", nullptr, indexed)
                              .arg(notice),
                          QStringLiteral("warn"));
            } else {
                showToast(failed > 0
                              ? tr("搜图索引已更新：完成 %n 项，失败 %1 项", nullptr, indexed)
                                    .arg(failed)
                              : tr("搜图索引已更新：完成 %n 项", nullptr, indexed),
                          failed > 0 ? QStringLiteral("warn") : QStringLiteral("ok"));
            }
            refreshSemanticStats();
            refreshLocalAiStatus();
        },
        dirUtf8.constData(), dbUtf8.constData(), ro, FfiAsync::cStrOrNull(idsUtf8));
}

void AiMcpController::runLocalOcr(const QStringList& assetIds) {
    if (m_aiTaskRunning) {
        showToast(tr("已有后台 AI 任务正在执行"), QStringLiteral("info"));
        return;
    }
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        return;
    }
    if (m_library->readOnly()) {
        showToast(tr("只读素材库禁止写入 OCR 结果"), QStringLiteral("error"));
        return;
    }

    m_aiTaskRunning = true;
    m_aiTaskIsGlobal = false;
    m_aiTaskLabel = tr("正在识别图中文字");
    m_aiTaskDone = 0;
    m_aiTaskTotal = assetIds.size();
    m_aiTaskCurrentItem.clear();
    emit aiTaskChanged();

    const QByteArray dirUtf8 = m_configDir.toUtf8();
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray idsUtf8 =
        assetIds.isEmpty() ? QByteArray() : JsonUtil::toCompact(QJsonArray::fromStringList(assetIds));
    const bool ro = m_library->readOnly();

    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e2_run_local_ocr_async,
        [this](const FfiCallResult& res) {
            m_aiTaskRunning = false;
            m_aiTaskIsGlobal = false;
            emit aiTaskChanged();
            if (!res.isOk()) {
                showToast(tr("本地 OCR 执行失败：%1").arg(res.message),
                          QStringLiteral("error"));
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            const int updated = obj.value(QStringLiteral("updated")).toInt(0);
            const QString notice = obj.value(QStringLiteral("notice")).toString();
            if (!notice.isEmpty() && updated == 0) {
                showToast(notice, QStringLiteral("info"));
            } else {
                showToast(tr("识字完成：已识别 %n 张图片", nullptr, updated),
                          QStringLiteral("ok"));
            }
            refreshLocalAiStatus();
        },
        dirUtf8.constData(), dbUtf8.constData(), ro, FfiAsync::cStrOrNull(idsUtf8));
}

void AiMcpController::runCropVisualSearch(const QString& assetId, double xNorm, double yNorm,
                                          double wNorm, double hNorm, const QString& omniQuery) {
    if (assetId.trimmed().isEmpty() || !m_engine || !m_engine->engineHandle().isValid() ||
        !m_library || !m_library->libraryOpen()) {
        return;
    }
    const uint64_t seq = ++m_cropSearchSeq;
    m_cropSearching = true;
    emit cropSearchChanged();

    const QByteArray dirUtf8 = m_configDir.toUtf8();
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray aidUtf8 = assetId.trimmed().toUtf8();
    const QByteArray omniUtf8 = omniQuery.trimmed().toUtf8();
    const QByteArray fidUtf8 = m_library->activeFolderId().toUtf8();

    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this,
        miaopic_e2_crop_visual_search_async,
        [this, seq](const FfiCallResult& res) {
            if (seq != m_cropSearchSeq) return;
            m_cropSearching = false;
            if (!res.isOk()) {
                emit cropSearchChanged();
                showToast(tr("局部视觉搜图失败：%1").arg(res.message),
                          QStringLiteral("error"));
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            m_cropSearchEngine = obj.value(QStringLiteral("engine")).toString();
            m_cropSearchTotalIndexed = obj.value(QStringLiteral("totalIndexedVisual")).toInt(0);
            m_cropSearchHits =
                JsonUtil::toVariantMapList(obj.value(QStringLiteral("hits")).toArray());
            emit cropSearchChanged();
            if (m_cropSearchTotalIndexed == 0) {
                showToast(tr("还没有搜图索引，请先在 AI 设置中点击「建立搜图索引」"),
                          QStringLiteral("info"));
            } else {
                showToast(tr("找到 %n 张相似素材", nullptr,
                             static_cast<int>(m_cropSearchHits.size())),
                          QStringLiteral("ok"));
            }
            refreshLocalAiStatus();
        },
        dirUtf8.constData(), dbUtf8.constData(), aidUtf8.constData(), static_cast<float>(xNorm),
        static_cast<float>(yNorm), static_cast<float>(wNorm), static_cast<float>(hNorm),
        FfiAsync::cStrOrNull(omniUtf8), FfiAsync::cStrOrNull(fidUtf8), static_cast<uint32_t>(24));
}

void AiMcpController::clearCropSearchResults() {
    ++m_cropSearchSeq;
    m_cropSearching = false;
    m_cropSearchHits.clear();
    emit cropSearchChanged();
}

namespace {

bool isSupportedImageSearchExt(const QString& extLower) {
    static const QStringList kExts = {
        QStringLiteral("png"),  QStringLiteral("jpg"),  QStringLiteral("jpeg"),
        QStringLiteral("webp"), QStringLiteral("bmp"),  QStringLiteral("gif"),
        QStringLiteral("tif"),  QStringLiteral("tiff"), QStringLiteral("psd"),
        QStringLiteral("psb"),  QStringLiteral("heic"), QStringLiteral("heif"),
        QStringLiteral("avif"), QStringLiteral("jxl"),  QStringLiteral("dng"),
        QStringLiteral("cr2"),  QStringLiteral("arw"),  QStringLiteral("nef"),
        QStringLiteral("hdr"),  QStringLiteral("exr"),  QStringLiteral("tga"),
        QStringLiteral("ico"),  QStringLiteral("qoi"),
    };
    return kExts.contains(extLower);
}

QString firstLocalImageFileFromClipboard() {
    const QClipboard* cb = QGuiApplication::clipboard();
    if (cb == nullptr) return {};
    const QMimeData* mime = cb->mimeData();
    if (mime == nullptr || !mime->hasUrls()) return {};
    for (const QUrl& u : mime->urls()) {
        if (!u.isLocalFile()) continue;
        const QString path = u.toLocalFile();
        const QFileInfo info(path);
        if (info.isFile() && isSupportedImageSearchExt(info.suffix().toLower())) {
            return path;
        }
    }
    return {};
}

}  // namespace

bool AiMcpController::clipboardHasImageOrImageFile() const {
    const QClipboard* cb = QGuiApplication::clipboard();
    if (cb == nullptr) return false;
    if (!firstLocalImageFileFromClipboard().isEmpty()) return true;
    const QMimeData* mime = cb->mimeData();
    return mime != nullptr && mime->hasImage();
}

void AiMcpController::handleVisualImageSearchResult(uint64_t seq, const QString& omniTrim,
                                                    const QString& defaultSourceLabel,
                                                    const FfiCallResult& res) {
    if (seq != m_imageSearchSeq) return;
    m_imageSearching = false;
    emit imageSearchChanged();
    if (!res.isOk()) {
        showToast(tr("以图搜图失败：%1").arg(res.message), QStringLiteral("error"));
        return;
    }
    const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
    const int totalIndexed = obj.value(QStringLiteral("totalIndexedVisual")).toInt(0);
    const QString notice = obj.value(QStringLiteral("notice")).toString().trimmed();
    const QString sourceLabel =
        obj.value(QStringLiteral("sourceLabel")).toString(defaultSourceLabel);
    const QStringList ids =
        JsonUtil::toStringList(obj.value(QStringLiteral("assetIds")).toArray());
    if (totalIndexed == 0) {
        showToast(!notice.isEmpty()
                      ? notice
                      : tr("当前素材库尚未建立搜图索引，请先在「偏好设置 → AI 设置」点击「建立搜图索引」"),
                  QStringLiteral("info"));
    } else if (ids.isEmpty()) {
        showToast(tr("未找到与该图片视觉相似的素材"), QStringLiteral("info"));
    } else {
        const QString label = !omniTrim.isEmpty()
                                  ? /*: %1 是以图搜图的来源名称，%2 是附加的搜索条件。英语在左括号前加一个空格并用半角括号 */ tr("%1（%2）").arg(sourceLabel, omniTrim)
                                  : sourceLabel;
        if (m_shell) m_shell->setActivePage(QStringLiteral("gallery"));
        if (m_library) {
            m_library->setSimilarFilter(ids, label, QStringLiteral("visual-image"));
        }
        if (!notice.isEmpty()) {
            showToast(notice, QStringLiteral("info"));
        } else if (ids.size() > LibraryController::kSimilarInitialPageSize) {
            showToast(tr("以图搜图完成：共找到 %n 张视觉相似素材（先显示前 200 张，可点击「加载更多」每次追加 500 张）",
                         nullptr, static_cast<int>(ids.size())),
                      QStringLiteral("ok"));
        } else {
            showToast(tr("以图搜图完成：找到 %n 张视觉相似素材", nullptr,
                         static_cast<int>(ids.size())),
                      QStringLiteral("ok"));
        }
    }
    refreshLocalAiStatus();
}

void AiMcpController::runImageFileSearch(const QString& filePathOrUrl, const QString& omniQuery) {
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        return;
    }
    const QString localPath = AppPaths::toNativeLocalPath(filePathOrUrl);
    if (localPath.isEmpty() || !QFileInfo(localPath).isFile()) {
        showToast(tr("请选择有效的本地图片文件"), QStringLiteral("error"));
        return;
    }

    const uint64_t seq = ++m_imageSearchSeq;
    m_imageSearching = true;
    emit imageSearchChanged();

    const QByteArray dirUtf8 = m_configDir.toUtf8();
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray pathUtf8 = localPath.toUtf8();
    const QByteArray omniUtf8 = omniQuery.trimmed().toUtf8();
    const QByteArray fidUtf8 = (m_library->activeSection() == QStringLiteral("folder"))
                                   ? m_library->activeFolderId().toUtf8()
                                   : QByteArray();

    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this,
        miaopic_e2_image_path_search_async,
        [this, seq, omniTrim = omniQuery.trimmed()](const FfiCallResult& res) {
            handleVisualImageSearchResult(seq, omniTrim, tr("本地图片"), res);
        },
        dirUtf8.constData(), dbUtf8.constData(), pathUtf8.constData(),
        FfiAsync::cStrOrNull(omniUtf8), FfiAsync::cStrOrNull(fidUtf8), static_cast<uint32_t>(0));
}

void AiMcpController::runClipboardImageSearch(const QString& omniQuery) {
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        return;
    }
    const QString localFile = firstLocalImageFileFromClipboard();
    if (!localFile.isEmpty()) {
        runImageFileSearch(localFile, omniQuery);
        return;
    }

    const QClipboard* cb = QGuiApplication::clipboard();
    const QImage img = cb != nullptr ? cb->image() : QImage();
    if (img.isNull()) {
        showToast(tr("剪贴板中没有图片，请先截图或复制图片文件"), QStringLiteral("info"));
        return;
    }

    const uint64_t seq = ++m_imageSearchSeq;
    m_imageSearching = true;
    emit imageSearchChanged();

    const QString dirCopy = m_configDir;
    const QString dbCopy = m_library->currentDbPath();
    const uint64_t epoch = m_library->libraryEpoch();
    const QString omniTrim = omniQuery.trimmed();
    const QString fidCopy = (m_library->activeSection() == QStringLiteral("folder"))
                                ? m_library->activeFolderId()
                                : QString();

    UiAsync::runOnPool(
        nullptr, this,
        [img]() {
            QImage scaled = img;
            if (scaled.width() > 512 || scaled.height() > 512) {
                scaled = scaled.scaled(512, 512, Qt::KeepAspectRatio, Qt::SmoothTransformation);
            }
            return encodeQImageToPngBytes(scaled);
        },
        [this, seq, dirCopy, dbCopy, epoch, omniTrim, fidCopy](QByteArray pngBytes) {
            if (seq != m_imageSearchSeq || !m_library || m_library->libraryEpoch() != epoch ||
                m_library->currentDbPath() != dbCopy) {
                return;
            }
            if (pngBytes.isEmpty()) {
                m_imageSearching = false;
                emit imageSearchChanged();
                showToast(tr("剪贴板图片编码失败"), QStringLiteral("error"));
                return;
            }
            if (!m_engine || !m_engine->engineHandle().isValid()) {
                m_imageSearching = false;
                emit imageSearchChanged();
                return;
            }
            const QByteArray dirUtf8 = dirCopy.toUtf8();
            const QByteArray dbUtf8 = dbCopy.toUtf8();
            const QByteArray labelUtf8 = tr("剪贴板图片").toUtf8();
            const QByteArray omniUtf8 = omniTrim.toUtf8();
            const QByteArray fidUtf8 = fidCopy.toUtf8();
            dispatchForLibrary(
                m_engine->engineHandle(), m_engine->dispatcher(), this,
                miaopic_e2_image_bytes_search_async,
                [this, seq, omniTrim](const FfiCallResult& res) {
                    handleVisualImageSearchResult(seq, omniTrim, tr("剪贴板图片"), res);
                },
                dirUtf8.constData(), dbUtf8.constData(),
                reinterpret_cast<const uint8_t*>(pngBytes.constData()),
                static_cast<uintptr_t>(pngBytes.size()), labelUtf8.constData(),
                FfiAsync::cStrOrNull(omniUtf8), FfiAsync::cStrOrNull(fidUtf8),
                static_cast<uint32_t>(0));
        });
}

}  // namespace miaopic
