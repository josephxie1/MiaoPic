#include "controllers/StudioController.h"

#include <QClipboard>
#include <QColor>
#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonObject>

#include <algorithm>
#include <cmath>

#include "controllers/AppShellController.h"
#include "controllers/EngineController.h"
#include "controllers/LibraryController.h"
#include "miaopic_ffi.h"
#include "providers/MediaImageProvider.h"
#include "providers/MediaRegistry.h"

namespace miaopic {

StudioController::StudioController(QObject* parent) : QObject(parent) {}

void StudioController::initialize(EngineController* engineCtrl, LibraryController* libraryCtrl,
                                  MediaRegistry* mediaRegistry, AppShellController* shellCtrl) {
    m_engineCtrl = engineCtrl;
    m_libraryCtrl = libraryCtrl;
    m_mediaRegistry = mediaRegistry;
    m_shellCtrl = shellCtrl;
    if (m_libraryCtrl != nullptr) {
        connect(m_libraryCtrl, &LibraryController::libraryAboutToSwitch, this, [this]() {
            clearDuplicates();
            clearAnnotations();
            clearSampleCache();
            ++m_insightsSeq;
            m_insightsLoading = false;
            m_insights.clear();
            emit insightsChanged();
            if (m_exportRunning) {
                m_exportRunning = false;
                m_lastExportSummary.clear();
                emit exportStateChanged();
            }
        });
    }
}

bool StudioController::isLibraryReady() const {
    return m_engineCtrl != nullptr && m_engineCtrl->engineHandle().isValid() &&
           m_libraryCtrl != nullptr && m_libraryCtrl->libraryOpen();
}

template <typename FfiFn, typename ReplyFn, typename... Args>
void StudioController::dispatchStudioLoad(bool StudioController::* loadingFlag,
                                          uint64_t StudioController::* seqField,
                                          void (StudioController::* notifySig)(), FfiFn ffiFn,
                                          ReplyFn&& onReply, Args&&... args) {
    const uint64_t seq = ++(this->*seqField);
    const uint64_t epoch = m_libraryCtrl->libraryEpoch();
    this->*loadingFlag = true;
    (this->*notifySig)();
    FfiAsync::dispatchOrFail(
        m_engineCtrl->engineHandle(), m_engineCtrl->dispatcher(), this, ffiFn,
        [this, seq, epoch, loadingFlag, seqField, notifySig,
         cb = std::forward<ReplyFn>(onReply)](const FfiCallResult& res) mutable {
            if (seq != this->*seqField || m_libraryCtrl == nullptr ||
                m_libraryCtrl->libraryEpoch() != epoch) {
                return;
            }
            this->*loadingFlag = false;
            cb(res);
            (this->*notifySig)();
        },
        [this, loadingFlag, notifySig](const FfiCallResult&) {
            this->*loadingFlag = false;
            (this->*notifySig)();
        },
        m_libraryCtrl->currentDbPath().toUtf8().constData(), std::forward<Args>(args)...);
}

QString StudioController::resolveCacheRoot() const {
    return (m_mediaRegistry != nullptr && !m_mediaRegistry->cacheRoot().isEmpty())
               ? m_mediaRegistry->cacheRoot()
               : QDir::temp().filePath(QStringLiteral("miaopic-v3-cache"));
}

void StudioController::showToast(const QString& text, const QString& tone) {
    if (m_shellCtrl != nullptr) m_shellCtrl->showToast(text, tone);
}

// 1. 全库去重与相似聚类
void StudioController::scanDuplicates(const QString& mode, int maxDistance) {
    if (!isLibraryReady()) {
        showToast(tr("请先打开素材库"), QStringLiteral("error"));
        return;
    }
    const QString normMode =
        (mode == QStringLiteral("similar")) ? QStringLiteral("similar") : QStringLiteral("exact");
    const QJsonObject req{
        {QStringLiteral("mode"), normMode},
        {QStringLiteral("maxDistance"), std::clamp(maxDistance, 2, 24)},
        {QStringLiteral("maxGroups"), 120},
    };
    dispatchStudioLoad(
        &StudioController::m_duplicateScanning, &StudioController::m_dupSeq,
        &StudioController::duplicatesChanged, miaopic_studio_scan_duplicates_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("重复图扫描失败：") + res.message, QStringLiteral("error"));
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            m_duplicateGroupCount = obj.value(QStringLiteral("groupCount")).toInt();
            m_duplicateRedundantCount = obj.value(QStringLiteral("redundantCount")).toInt();
            m_duplicateReclaimableText =
                formatBytes(obj.value(QStringLiteral("totalReclaimableBytes")).toInteger());

            QVariantList parsedGroups;
            const QJsonArray arr = obj.value(QStringLiteral("groups")).toArray();
            parsedGroups.reserve(arr.size());
            for (const QJsonValue& gv : arr) {
                if (!gv.isObject()) continue;
                const QJsonObject g = gv.toObject();
                QVariantMap gMap = g.toVariantMap();
                gMap.insert(QStringLiteral("reclaimableText"),
                            formatBytes(g.value(QStringLiteral("reclaimableBytes")).toInteger()));
                QVariantList items;
                for (const QJsonValue& iv : g.value(QStringLiteral("items")).toArray()) {
                    if (!iv.isObject()) continue;
                    const QJsonObject io = iv.toObject();
                    QVariantMap im = io.toVariantMap();
                    const QString id = io.value(QStringLiteral("id")).toString();
                    const QString absPath = io.value(QStringLiteral("absPath")).toString();
                    if (m_mediaRegistry != nullptr && !id.isEmpty() && !absPath.isEmpty()) {
                        const QString regKey = QStringLiteral("asset/") + id;
                        MediaSourceEntry existing;
                        const bool hasExisting = m_mediaRegistry->lookupSource(regKey, &existing);
                        const bool isOffline =
                            io.contains(QStringLiteral("isOffline"))
                                ? io.value(QStringLiteral("isOffline")).toBool(false)
                                : (hasExisting ? existing.forceOffline : false);
                        m_mediaRegistry->registerSource(
                            regKey, absPath, isOffline,
                            io.value(QStringLiteral("fileHash")).toString());
                    }
                    const int w = io.value(QStringLiteral("naturalWidth")).toInt();
                    const int h = io.value(QStringLiteral("naturalHeight")).toInt();
                    im.insert(QStringLiteral("thumbUrl"),
                              QStringLiteral("image://miaopic-thumb/asset/%1").arg(id));
                    im.insert(QStringLiteral("dimensions"),
                              (w > 0 && h > 0) ? QStringLiteral("%1×%2").arg(w).arg(h)
                                               : QStringLiteral("—"));
                    im.insert(QStringLiteral("fileSizeText"),
                              formatBytes(io.value(QStringLiteral("fileSize")).toInteger()));
                    im.insert(QStringLiteral("extUpper"),
                              io.value(QStringLiteral("ext")).toString().toUpper());
                    items.append(std::move(im));
                }
                gMap.insert(QStringLiteral("items"), items);
                parsedGroups.append(std::move(gMap));
            }
            m_duplicateGroups = std::move(parsedGroups);
        },
        resolveCacheRoot().toUtf8().constData(), JsonUtil::toCompact(req).constData());
}

QStringList StudioController::recommendedRedundantIds() const {
    QStringList out;
    for (const QVariant& gv : m_duplicateGroups) {
        for (const QVariant& iv : gv.toMap().value(QStringLiteral("items")).toList()) {
            const QVariantMap m = iv.toMap();
            if (!m.value(QStringLiteral("recommendedKeep")).toBool()) {
                if (const QString id = m.value(QStringLiteral("id")).toString(); !id.isEmpty()) {
                    out.append(id);
                }
            }
        }
    }
    return out;
}

void StudioController::clearDuplicates() {
    ++m_dupSeq;
    m_duplicateScanning = false;
    m_duplicateGroupCount = 0;
    m_duplicateRedundantCount = 0;
    m_duplicateReclaimableText = QStringLiteral("0 B");
    m_duplicateGroups.clear();
    emit duplicatesChanged();
}

// 2. 素材库洞察仪表盘
void StudioController::loadInsights() {
    if (!isLibraryReady()) return;
    dispatchStudioLoad(
        &StudioController::m_insightsLoading, &StudioController::m_insightsSeq,
        &StudioController::insightsChanged, miaopic_studio_library_insights_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("读取素材库统计失败：") + res.message,
                          QStringLiteral("error"));
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            QVariantMap m = obj.toVariantMap();
            m.insert(QStringLiteral("totalBytesText"),
                     formatBytes(obj.value(QStringLiteral("totalBytes")).toInteger()));
            m.insert(
                QStringLiteral("duplicateReclaimableText"),
                formatBytes(obj.value(QStringLiteral("duplicateReclaimableBytes")).toInteger()));
            m_insights = std::move(m);
        });
}

// 3. 图像空间图钉批注
void StudioController::loadAnnotations(const QString& assetId) {
    if (assetId.isEmpty() || !isLibraryReady()) {
        clearAnnotations();
        return;
    }
    m_annotationsAssetId = assetId;
    dispatchStudioLoad(
        &StudioController::m_annotationsLoading, &StudioController::m_annotSeq,
        &StudioController::annotationsChanged, miaopic_studio_annotations_list_async,
        [this](const FfiCallResult& res) {
            m_annotations = res.isOk()
                                ? JsonUtil::toVariantMapList(
                                      JsonUtil::parseArray(res.payloadJsonUtf8))
                                : QVariantList{};
        },
        assetId.toUtf8().constData());
}

void StudioController::clearAnnotations() {
    ++m_annotSeq;
    m_annotationsLoading = false;
    m_annotationsAssetId.clear();
    m_annotations.clear();
    emit annotationsChanged();
}

void StudioController::addAnnotation(const QString& assetId, double xNorm, double yNorm,
                                     const QString& content, const QString& color) {
    if (assetId.isEmpty() || content.trimmed().isEmpty() || !isLibraryReady()) return;
    if (m_libraryCtrl->readOnly()) {
        showToast(tr("当前素材库处于只读模式，禁止添加图钉批注"), QStringLiteral("error"));
        return;
    }
    const QJsonObject req{
        {QStringLiteral("assetId"), assetId},
        {QStringLiteral("xNorm"), std::clamp(xNorm, 0.0, 1.0)},
        {QStringLiteral("yNorm"), std::clamp(yNorm, 0.0, 1.0)},
        {QStringLiteral("content"), content.trimmed()},
        {QStringLiteral("color"), color.isEmpty() ? QStringLiteral("#FF5A1F") : color},
    };
    const uint64_t epoch = m_libraryCtrl->libraryEpoch();
    FfiAsync::dispatchJson(
        m_engineCtrl->engineHandle(), m_engineCtrl->dispatcher(), this,
        miaopic_studio_annotation_add_async,
        [this, epoch]() { return m_libraryCtrl != nullptr && m_libraryCtrl->libraryEpoch() == epoch; },
        [this, assetId](const QJsonObject&) {
            showToast(tr("已添加空间图钉批注"), QStringLiteral("ok"));
            if (m_annotationsAssetId == assetId) loadAnnotations(assetId);
        },
        [this](const FfiCallResult& res) {
            showToast(tr("添加图钉批注失败：") + res.message, QStringLiteral("error"));
        },
        m_libraryCtrl->currentDbPath().toUtf8().constData(), JsonUtil::toCompact(req).constData());
}

void StudioController::deleteAnnotation(const QString& id) {
    if (id.isEmpty() || !isLibraryReady()) return;
    if (m_libraryCtrl->readOnly()) {
        showToast(tr("当前素材库处于只读模式，禁止删除图钉批注"), QStringLiteral("error"));
        return;
    }
    const uint64_t epoch = m_libraryCtrl->libraryEpoch();
    const QString aid = m_annotationsAssetId;
    FfiAsync::dispatchJson(
        m_engineCtrl->engineHandle(), m_engineCtrl->dispatcher(), this,
        miaopic_studio_annotation_delete_async,
        [this, epoch]() { return m_libraryCtrl != nullptr && m_libraryCtrl->libraryEpoch() == epoch; },
        [this, aid](const QJsonObject&) {
            showToast(tr("已删除图钉批注"), QStringLiteral("info"));
            if (!aid.isEmpty() && m_annotationsAssetId == aid) loadAnnotations(aid);
        },
        [this](const FfiCallResult& res) {
            showToast(tr("删除批注失败：") + res.message, QStringLiteral("error"));
        },
        m_libraryCtrl->currentDbPath().toUtf8().constData(), id.toUtf8().constData());
}

// 4. 批量转码 / 缩放 / 模板重命名导出
void StudioController::runBatchExport(const QStringList& assetIds, const QString& destDirOrUrl,
                                      const QString& format, int quality, int maxEdge,
                                      const QString& renamePattern) {
    if (assetIds.isEmpty() || !isLibraryReady()) return;
    if (m_exportRunning) {
        showToast(tr("当前已有批量导出任务正在执行，请稍候"), QStringLiteral("info"));
        return;
    }
    const QString destDir = AppPaths::toNativeLocalPath(destDirOrUrl);
    if (destDir.isEmpty()) {
        showToast(tr("请选择导出目录"), QStringLiteral("error"));
        return;
    }

    const uint64_t epoch = m_libraryCtrl->libraryEpoch();
    const QString effectivePattern =
        renamePattern.trimmed().isEmpty() ? QStringLiteral("{name}") : renamePattern.trimmed();
    m_exportRunning = true;
    m_lastExportSummary = tr("正在导出 %n 项...", nullptr, static_cast<int>(assetIds.size()));
    emit exportStateChanged();

    const QJsonObject req{
        {QStringLiteral("assetIds"), QJsonArray::fromStringList(assetIds)},
        {QStringLiteral("destDir"), destDir},
        {QStringLiteral("format"), format.isEmpty() ? QStringLiteral("original") : format},
        {QStringLiteral("quality"), std::clamp(quality, 50, 100)},
        {QStringLiteral("maxEdge"), std::max(0, maxEdge)},
        {QStringLiteral("renamePattern"), effectivePattern},
    };

    QString firstExportLabel;
    if (!assetIds.isEmpty()) {
        const QVariantMap meta = m_libraryCtrl->assetById(assetIds.first());
        const QString origName = meta.value(QStringLiteral("fileName")).toString().trimmed();
        if (!origName.isEmpty()) {
            const QString normFmt = format.trimmed().toLower();
            const QString origExt = meta.value(QStringLiteral("ext")).toString().trimmed().toLower();
            const QString rawExt =
                (normFmt.isEmpty() || normFmt == QStringLiteral("original"))
                    ? (origExt.isEmpty() ? QStringLiteral("png") : origExt)
                    : (normFmt == QStringLiteral("jpeg") ? QStringLiteral("jpg") : normFmt);
            const bool copyDirect =
                (normFmt.isEmpty() || normFmt == QStringLiteral("original")) &&
                std::max(0, maxEdge) == 0;
            const bool encSupported = (rawExt == QStringLiteral("png") ||
                                       rawExt == QStringLiteral("jpg") ||
                                       rawExt == QStringLiteral("jpeg") ||
                                       rawExt == QStringLiteral("webp"));
            const QString outExt = (copyDirect || encSupported) ? rawExt : QStringLiteral("png");
            const qsizetype lastDot = origName.lastIndexOf(QLatin1Char('.'));
            const QString stem = (lastDot > 0) ? origName.left(lastDot) : origName;
            const int nw = meta.value(QStringLiteral("naturalWidth")).toInt();
            const int nh = meta.value(QStringLiteral("naturalHeight")).toInt();
            QString rendered = effectivePattern;
            rendered.replace(QStringLiteral("{name}"), stem);
            rendered.replace(QStringLiteral("{w}"), QString::number(nw));
            rendered.replace(QStringLiteral("{h}"), QString::number(nh));
            rendered.replace(QStringLiteral("{index}"), QStringLiteral("001"));
            rendered.replace(QStringLiteral("{ext}"), outExt);
            QString cleanStem = AppPaths::sanitizeFileComponent(rendered);
            while (!cleanStem.isEmpty() && cleanStem.startsWith(QLatin1Char('.'))) {
                cleanStem.remove(0, 1);
            }
            if (cleanStem.isEmpty()) cleanStem = QStringLiteral("asset");
            firstExportLabel = cleanStem + QLatin1Char('.') + outExt;
        }
    }

    FfiAsync::dispatchOrFail(
        m_engineCtrl->engineHandle(), m_engineCtrl->dispatcher(), this,
        miaopic_studio_batch_export_async,
        [this, epoch, firstExportLabel](const FfiCallResult& res) {
            if (m_libraryCtrl == nullptr || m_libraryCtrl->libraryEpoch() != epoch) return;
            m_exportRunning = false;
            if (!res.isOk()) {
                m_lastExportSummary = tr("导出失败：") + res.message;
                emit exportStateChanged();
                showToast(m_lastExportSummary, QStringLiteral("error"));
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            const int exported = obj.value(QStringLiteral("exported")).toInt();
            const int failed = obj.value(QStringLiteral("failed")).toInt();
            m_lastExportSummary =
                failed > 0 ? tr("成功导出 %n 项，失败 %1 项", nullptr, exported).arg(failed)
                           : tr("已高速导出 %n 项素材", nullptr, exported);
            emit exportStateChanged();
            if (exported > 0 && m_shellCtrl != nullptr) {
                m_shellCtrl->showDockNotice(
                    AppPaths::formatExportSuccessNotice(exported, failed, firstExportLabel));
            } else {
                showToast(m_lastExportSummary, QStringLiteral("error"));
            }
        },
        [this, epoch](const FfiCallResult& submit) {
            if (m_libraryCtrl == nullptr || m_libraryCtrl->libraryEpoch() != epoch) return;
            m_exportRunning = false;
            m_lastExportSummary = submit.message;
            emit exportStateChanged();
        },
        m_libraryCtrl->currentDbPath().toUtf8().constData(), JsonUtil::toCompact(req).constData());
}

// 5. Lightbox 实时像素吸管（全走 Rust FFI 零 Qt ImageReader 依赖，CMYK 自动回查原始油墨百分比）
void StudioController::prepareSampleImage(const QString& absPath, const QString& assetId) {
    if (absPath.isEmpty() || (m_cachedSamplePath == absPath && !m_cachedSampleImage.isNull())) {
        return;
    }
    const bool isLikelyCmyk = [this, &assetId, &absPath]() {
        if (m_libraryCtrl != nullptr && !assetId.isEmpty()) {
            const QVariantMap meta = m_libraryCtrl->assetById(assetId);
            if (meta.value(QStringLiteral("colorMode")).toString().compare(
                    QStringLiteral("CMYK"), Qt::CaseInsensitive) == 0) {
                return true;
            }
        }
        const QString ext = QFileInfo(absPath).suffix().toLower();
        return ext == QStringLiteral("psd") || ext == QStringLiteral("tif") ||
               ext == QStringLiteral("tiff");
    }();
    if (!isLikelyCmyk && m_mediaRegistry != nullptr && !assetId.isEmpty()) {
        QImage cachedPreview;
        if (m_mediaRegistry->lookupPreviewImage(QStringLiteral("asset/") + assetId,
                                                &cachedPreview) &&
            !cachedPreview.isNull()) {
            ++m_sampleSeq;
            m_cachedSamplePath = absPath;
            m_sampleLoadingPath.clear();
            m_sampleHasCmyk = false;
            // O(1) 共享只读预览缓冲（零 26MB 格式拷贝）；pixelColor() 原生支持预乘 RGBA8888 自动反预乘
            m_cachedSampleImage = std::move(cachedPreview);
            emit sampleImageReady(absPath);
            return;
        }
    }
    if (m_sampleLoadingPath == absPath) return;

    const uint64_t seq = ++m_sampleSeq;
    m_sampleLoadingPath = absPath;
    const QString cacheRoot = resolveCacheRoot();
    QThreadPool* targetPool = (m_mediaRegistry != nullptr && m_mediaRegistry->decodePool() != nullptr)
                                  ? m_mediaRegistry->decodePool()
                                  : QThreadPool::globalInstance();
    UiAsync::runOnPool(
        targetPool, this,
        [absPath, cacheRoot, isLikelyCmyk]() {
            bool hasCmyk = false;
            const QByteArray pathUtf8 = absPath.toUtf8();
            if (isLikelyCmyk) {
                const FfiCallResult probe = FfiCallResult::takeRaw(
                    miaopic_media_sample_source_pixel(pathUtf8.constData(), 0.5, 0.5));
                if (probe.isOk()) {
                    hasCmyk = JsonUtil::parseObject(probe.payloadJsonUtf8)
                                  .value(QStringLiteral("hasCmyk"))
                                  .toBool(false);
                }
            }
            MediaLoadState st;
            QImage decoded = decodeRustPreviewToImage(absPath, cacheRoot, 2560, &st);
            if (!decoded.isNull() && !hasCmyk &&
                st.colorMode.compare(QStringLiteral("CMYK"), Qt::CaseInsensitive) == 0) {
                const FfiCallResult probe = FfiCallResult::takeRaw(
                    miaopic_media_sample_source_pixel(pathUtf8.constData(), 0.5, 0.5));
                if (probe.isOk()) {
                    hasCmyk = JsonUtil::parseObject(probe.payloadJsonUtf8)
                                  .value(QStringLiteral("hasCmyk"))
                                  .toBool(false);
                }
            }
            return std::pair<QImage, bool>{std::move(decoded), hasCmyk};
        },
        [this, seq, absPath](std::pair<QImage, bool> out) {
            if (seq != m_sampleSeq) return;
            m_sampleLoadingPath.clear();
            if (!out.first.isNull()) {
                m_cachedSamplePath = absPath;
                m_cachedSampleImage = std::move(out.first);
                m_sampleHasCmyk = out.second;
                emit sampleImageReady(absPath);
            }
        });
}

QVariantMap StudioController::samplePixel(const QString& absPath, double normX, double normY) {
    if (absPath.isEmpty()) return {};
    if (m_cachedSamplePath != absPath || m_cachedSampleImage.isNull()) {
        prepareSampleImage(absPath);
        return {{QStringLiteral("loading"), true}};
    }
    if (m_cachedSampleImage.width() <= 0 || m_cachedSampleImage.height() <= 0) return {};

    const double nx = std::clamp(normX, 0.0, 1.0);
    const double ny = std::clamp(normY, 0.0, 1.0);
    const int px = std::clamp(
        static_cast<int>(std::lround(nx * (m_cachedSampleImage.width() - 1))),
        0, m_cachedSampleImage.width() - 1);
    const int py = std::clamp(
        static_cast<int>(std::lround(ny * (m_cachedSampleImage.height() - 1))),
        0, m_cachedSampleImage.height() - 1);
    const QColor col = m_cachedSampleImage.pixelColor(px, py);
    QVariantMap out{
        {QStringLiteral("hex"), col.name(QColor::HexRgb).toUpper()},
        {QStringLiteral("r"), col.red()},
        {QStringLiteral("g"), col.green()},
        {QStringLiteral("b"), col.blue()},
        {QStringLiteral("h"), std::max(0, col.hslHue())},
        {QStringLiteral("s"), static_cast<int>(std::lround(col.hslSaturationF() * 100.0))},
        {QStringLiteral("l"), static_cast<int>(std::lround(col.lightnessF() * 100.0))},
        {QStringLiteral("px"), px},
        {QStringLiteral("py"), py},
        {QStringLiteral("width"), m_cachedSampleImage.width()},
        {QStringLiteral("height"), m_cachedSampleImage.height()},
        {QStringLiteral("hasCmyk"), false},
    };

    if (m_sampleHasCmyk) {
        const QByteArray pathUtf8 = absPath.toUtf8();
        const FfiCallResult res = FfiCallResult::takeRaw(
            miaopic_media_sample_source_pixel(pathUtf8.constData(), nx, ny));
        if (res.isOk()) {
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            if (obj.value(QStringLiteral("hasCmyk")).toBool(false)) {
                const double c = obj.value(QStringLiteral("c")).toDouble();
                const double m = obj.value(QStringLiteral("m")).toDouble();
                const double y = obj.value(QStringLiteral("y")).toDouble();
                const double k = obj.value(QStringLiteral("k")).toDouble();
                out.insert(QStringLiteral("hasCmyk"), true);
                out.insert(QStringLiteral("c"), c);
                out.insert(QStringLiteral("m"), m);
                out.insert(QStringLiteral("y"), y);
                out.insert(QStringLiteral("k"), k);
                out.insert(QStringLiteral("cmykText"),
                           QStringLiteral("CMYK(%1%, %2%, %3%, %4%)")
                               .arg(std::lround(c))
                               .arg(std::lround(m))
                               .arg(std::lround(y))
                               .arg(std::lround(k)));
                out.insert(QStringLiteral("px"), obj.value(QStringLiteral("px")).toInt(px));
                out.insert(QStringLiteral("py"), obj.value(QStringLiteral("py")).toInt(py));
                if (const QString hex = obj.value(QStringLiteral("hex")).toString(); !hex.isEmpty()) {
                    const QColor srcCol(hex);
                    out.insert(QStringLiteral("hex"), hex);
                    out.insert(QStringLiteral("r"), obj.value(QStringLiteral("r")).toInt(col.red()));
                    out.insert(QStringLiteral("g"), obj.value(QStringLiteral("g")).toInt(col.green()));
                    out.insert(QStringLiteral("b"), obj.value(QStringLiteral("b")).toInt(col.blue()));
                    if (srcCol.isValid()) {
                        out.insert(QStringLiteral("h"), std::max(0, srcCol.hslHue()));
                        out.insert(QStringLiteral("s"),
                                   static_cast<int>(std::lround(srcCol.hslSaturationF() * 100.0)));
                        out.insert(QStringLiteral("l"),
                                   static_cast<int>(std::lround(srcCol.lightnessF() * 100.0)));
                    }
                }
            }
        }
    }
    return out;
}

void StudioController::clearSampleCache() {
    ++m_sampleSeq;
    m_cachedSamplePath.clear();
    m_sampleLoadingPath.clear();
    m_sampleHasCmyk = false;
    m_cachedSampleImage = QImage();
    miaopic_media_clear_sample_cache();
}

// 6. 多格式色板导出
void StudioController::copyPaletteAs(const QVariantList& palettes, const QString& format) {
    QStringList hexes;
    for (const QVariant& v : palettes) {
        if (const QString h = v.toMap().value(QStringLiteral("hex")).toString().trimmed().toUpper();
            !h.isEmpty()) {
            hexes.append(h);
        }
    }
    if (hexes.isEmpty()) {
        showToast(tr("当前素材暂无主色调数据"), QStringLiteral("info"));
        return;
    }

    QString out;
    QString label;
    if (format == QStringLiteral("css")) {
        QStringList lines{QStringLiteral(":root {")};
        for (int i = 0; i < hexes.size(); ++i) {
            lines.append(QStringLiteral("  --palette-%1: %2;").arg(i + 1).arg(hexes[i]));
        }
        lines.append(QStringLiteral("}"));
        out = lines.join(QStringLiteral("\n"));
        label = tr("CSS 变量色板");
    } else if (format == QStringLiteral("json")) {
        out = QString::fromUtf8(
            QJsonDocument(QJsonArray::fromStringList(hexes)).toJson(QJsonDocument::Indented));
        label = tr("JSON 色板");
    } else if (format == QStringLiteral("tailwind")) {
        QStringList lines{QStringLiteral("colors: {")};
        for (int i = 0; i < hexes.size(); ++i) {
            lines.append(QStringLiteral("  '%1': '%2',").arg((i + 1) * 100).arg(hexes[i]));
        }
        lines.append(QStringLiteral("}"));
        out = lines.join(QStringLiteral("\n"));
        label = tr("Tailwind 色板");
    } else {
        out = hexes.join(QStringLiteral(", "));
        label = tr("HEX 色板");
    }

    if (QClipboard* cb = QGuiApplication::clipboard(); cb != nullptr) {
        cb->setText(out);
        showToast(tr("已复制 %1（%n 色）", nullptr, static_cast<int>(hexes.size())).arg(label),
                  QStringLiteral("ok"));
    }
}

}  // namespace miaopic
