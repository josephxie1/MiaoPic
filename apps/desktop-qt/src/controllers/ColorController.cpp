#include "controllers/ColorController.h"

#include <QDir>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonObject>
#include <QMutexLocker>

#include <algorithm>
#include <tuple>
#include <utility>

#include "controllers/AppShellController.h"
#include "controllers/LibraryController.h"
#include "controllers/MediaLabController.h"
#include "miaopic_ffi.h"
#include "platform/HdrDisplayMonitor.h"
#include "providers/MediaRegistry.h"

namespace miaopic {

ColorController::ColorController(QObject* parent) : QObject(parent) {}

QThreadPool* ColorController::workerPool() const noexcept {
    return (m_mediaLab != nullptr && m_mediaLab->decodePool() != nullptr)
               ? m_mediaLab->decodePool()
               : QThreadPool::globalInstance();
}

void ColorController::initialize(HdrDisplayMonitor* hdrMonitor, MediaLabController* mediaLab,
                                 LibraryController* library, AppShellController* shell,
                                 const QString& customConfigDir) {
    m_hdrMonitor = hdrMonitor;
    m_mediaLab = mediaLab;
    m_library = library;
    m_shell = shell;

    m_stateFilePath = AppPaths::resolveConfigFile(
        customConfigDir, QStringLiteral("color-state.json"),
        QStringLiteral("v3-color-state.json"));
    m_userIccDir = QDir(QFileInfo(m_stateFilePath).absolutePath()).filePath(QStringLiteral("icc"));

    loadState();

    // 将 OS ICC 目录扫描与保存的 CMYK 配置恢复下沉至后台线程池，避免阻塞冷启动主线程
    const uint64_t seq = ++m_cmykSeq;
    const QString userDir = m_userIccDir;
    const QString savedId = m_savedCmykId;
    const QString savedPath = m_savedCmykPath;
    const QString savedSource = m_savedCmykSource;
    UiAsync::runOnPool(
        workerPool(), this,
        [userDir, savedId, savedPath, savedSource]() -> std::pair<bool, QJsonObject> {
            const QByteArray dirUtf8 = userDir.toUtf8();
            const FfiCallResult initRes =
                FfiCallResult::takeRaw(miaopic_color_init_user_dir(dirUtf8.constData()));
            QJsonObject payload;
            bool ok = false;
            if (initRes.isOk()) {
                payload = JsonUtil::parseObject(initRes.payloadJsonUtf8);
                ok = true;
            }
            if (!savedId.isEmpty()) {
                const bool isBuiltin = (savedSource == QStringLiteral("builtin")) ||
                                       (savedId == QStringLiteral("builtin:cgats001-micro"));
                const QString target = isBuiltin ? QStringLiteral("builtin:cgats001-micro") : savedPath;
                if (!target.isEmpty()) {
                    const QByteArray targetUtf8 = target.toUtf8();
                    const FfiCallResult setRes = FfiCallResult::takeRaw(miaopic_color_set_cmyk_profile(
                        targetUtf8.constData(), savedSource == QStringLiteral("user")));
                    if (setRes.isOk()) {
                        payload = JsonUtil::parseObject(setRes.payloadJsonUtf8);
                        ok = true;
                    }
                }
            }
            return {ok, std::move(payload)};
        },
        [this, seq](std::pair<bool, QJsonObject> out) {
            if (seq != m_cmykSeq || !out.first) return;
            applyCmykPayload(out.second);
        });

    if (m_hdrMonitor != nullptr) {
        connect(m_hdrMonitor, &HdrDisplayMonitor::displayStateChanged, this,
                &ColorController::syncFromDisplayMonitor, Qt::UniqueConnection);
    }
    syncFromDisplayMonitorInternal(false);
}

QString ColorController::activeLutIccPath() const {
    QMutexLocker locker(&m_lutPathMutex);
    return m_activeLutIccPath;
}

bool ColorController::gridLutActive() const noexcept {
    return m_gridLutUserEnabled && !m_displayOsManaged && !m_displayHdrActive && m_displayIccValid &&
           !m_displayIccIsSrgb && !m_displayIccPath.isEmpty();
}

ColorController::CanvasLutSpec ColorController::currentCanvasLutSpec(bool outputLinearScrgb) const {
    CanvasLutSpec spec;
    const bool proofOn = m_softProofEnabled && !m_softProofProfilePath.isEmpty();
    const bool screenCalibOn = !outputLinearScrgb && gridLutActive();
    spec.active = proofOn || screenCalibOn;
    if (spec.active) {
        spec.screenPath = screenCalibOn ? m_displayIccPath : QString();
        spec.proofPath = proofOn ? m_softProofProfilePath : QString();
        spec.intent = std::clamp(m_softProofIntent, 0, 1);
        spec.outputLinearScrgb = outputLinearScrgb;
    }
    return spec;
}

std::shared_ptr<const Lut3DBuffer> ColorController::bakeCanvasLut3DSync(const CanvasLutSpec& spec,
                                                                        QString* outError) {
    if (!spec.active) return nullptr;
    const QByteArray screenUtf8 = spec.screenPath.toUtf8();
    const QByteArray proofUtf8 = spec.proofPath.toUtf8();
    MiaoFfiLut3DResult res = miaopic_color_build_canvas_lut_3d(
        screenUtf8.isEmpty() ? nullptr : screenUtf8.constData(),
        proofUtf8.isEmpty() ? nullptr : proofUtf8.constData(),
        static_cast<uint8_t>(std::clamp(spec.intent, 0, 1)), spec.outputLinearScrgb);
    const uint64_t g = static_cast<uint64_t>(res.grid_size);
    const uint64_t minU16Count = (res.grid_size >= 2 && res.grid_size <= 512) ? (g * g * g * 4ULL)
                                                                              : 0ULL;
    if (res.status.code == MiaoFfiErrorCode_Ok && res.data_ptr != nullptr &&
        res.arc_ctx != nullptr && minU16Count > 0 &&
        static_cast<uint64_t>(res.data_len) >= minU16Count) {
        auto buf = std::make_shared<Lut3DBuffer>(res.data_ptr, res.data_len, res.arc_ctx,
                                                 static_cast<int>(res.grid_size));
        res.data_ptr = nullptr;
        res.data_len = 0;
        res.arc_ctx = nullptr;
        miaopic_ffi_lut3d_result_free(res);
        return buf;
    }
    if (outError) {
        *outError = res.status.message ? QString::fromUtf8(res.status.message)
                                       : tr("构建 3D LUT 失败");
    }
    miaopic_ffi_lut3d_result_free(res);
    return nullptr;
}

void ColorController::bumpCanvasLut() {
    const CanvasLutSpec sdrSpec = currentCanvasLutSpec(false);
    const CanvasLutSpec hdrSpec = currentCanvasLutSpec(true);
    const uint64_t seq = ++m_canvasLutSeq;

    if (!sdrSpec.active && !hdrSpec.active) {
        {
            QMutexLocker locker(&m_canvasLutMutex);
            m_cachedSdrLutSpec = {};
            m_cachedSdrLut.reset();
            m_cachedSdrLutError.clear();
            m_cachedHdrLutSpec = {};
            m_cachedHdrLut.reset();
            m_cachedHdrLutError.clear();
        }
        emit canvasLutChanged();
        return;
    }

    bool needSdr = false;
    bool needHdr = false;
    {
        QMutexLocker locker(&m_canvasLutMutex);
        needSdr = sdrSpec.active && !(m_cachedSdrLutSpec == sdrSpec && m_cachedSdrLut);
        needHdr = hdrSpec.active && !(m_cachedHdrLutSpec == hdrSpec && m_cachedHdrLut);
        if (!sdrSpec.active) {
            m_cachedSdrLutSpec = {};
            m_cachedSdrLut.reset();
            m_cachedSdrLutError.clear();
        }
        if (!hdrSpec.active) {
            m_cachedHdrLutSpec = {};
            m_cachedHdrLut.reset();
            m_cachedHdrLutError.clear();
        }
    }
    if (!needSdr && !needHdr) {
        emit canvasLutChanged();
        return;
    }

    struct BakedLuts {
        std::shared_ptr<const Lut3DBuffer> sdr;
        QString sdrErr;
        std::shared_ptr<const Lut3DBuffer> hdr;
        QString hdrErr;
    };
    UiAsync::runOnPool(
        workerPool(), this,
        [sdrSpec, hdrSpec, needSdr, needHdr]() -> BakedLuts {
            BakedLuts out;
            if (needSdr) out.sdr = bakeCanvasLut3DSync(sdrSpec, &out.sdrErr);
            if (needHdr) out.hdr = bakeCanvasLut3DSync(hdrSpec, &out.hdrErr);
            return out;
        },
        [this, seq, sdrSpec, hdrSpec, needSdr, needHdr](BakedLuts baked) {
            if (seq != m_canvasLutSeq) return;
            {
                QMutexLocker locker(&m_canvasLutMutex);
                if (needSdr) {
                    m_cachedSdrLutSpec = sdrSpec;
                    m_cachedSdrLut = std::move(baked.sdr);
                    m_cachedSdrLutError = std::move(baked.sdrErr);
                }
                if (needHdr) {
                    m_cachedHdrLutSpec = hdrSpec;
                    m_cachedHdrLut = std::move(baked.hdr);
                    m_cachedHdrLutError = std::move(baked.hdrErr);
                }
            }
            emit canvasLutChanged();
        });
}

std::shared_ptr<const Lut3DBuffer> ColorController::buildCanvasLut3D(bool outputLinearScrgb,
                                                                     bool* outActive,
                                                                     QString* outError) const {
    const CanvasLutSpec spec = currentCanvasLutSpec(outputLinearScrgb);
    if (!spec.active) {
        if (outActive) *outActive = false;
        return nullptr;
    }

    QMutexLocker locker(&m_canvasLutMutex);
    const CanvasLutSpec& cachedSpec = outputLinearScrgb ? m_cachedHdrLutSpec : m_cachedSdrLutSpec;
    const auto& cachedBuf = outputLinearScrgb ? m_cachedHdrLut : m_cachedSdrLut;
    const QString& cachedErr = outputLinearScrgb ? m_cachedHdrLutError : m_cachedSdrLutError;
    if (cachedSpec == spec) {
        if (cachedBuf) {
            if (outActive) *outActive = true;
            return cachedBuf;
        }
        if (outError && !cachedErr.isEmpty()) *outError = cachedErr;
        if (outActive) *outActive = false;
        return nullptr;
    }

    // 异步 33³ 3D LUT 烘培尚在后台进行，返回空占位并由完成后的 canvasLutChanged 触发零阻塞刷新
    if (outActive) *outActive = false;
    return nullptr;
}

QString ColorController::displayStatusSummary() const {
    if (m_displayHdrActive) {
        return tr("HDR 显示模式已启用");
    }
    if (m_displayOsManaged) {
        return tr("已由 Windows 自动色彩管理接管");
    }
    if (!m_displayIccValid || m_displayIccPath.isEmpty()) {
        return tr("未检测到自定义 ICC，按标准 sRGB 输出");
    }
    if (m_displayIccIsSrgb) {
        //: %1 是显示器 ICC 配置文件的名称
        return tr("标准 sRGB 显示器（%1）").arg(m_displayIccName);
    }
    const QString gamutLabel = m_displayIsWideGamut ? tr("广色域显示器")
                                                    : tr("已校色显示器");
    if (m_gridLutUserEnabled) {
        //: %1 是「广色域显示器」或「已校色显示器」，%2 是显示器 ICC 配置文件的名称
        return tr("%1（%2）· 已开启自动防过饱和")
            .arg(gamutLabel, m_displayIccName);
    }
    //: %1 是「广色域显示器」或「已校色显示器」，%2 是显示器 ICC 配置文件的名称
    return tr("%1（%2）· 校准已关闭").arg(gamutLabel, m_displayIccName);
}

void ColorController::setGridLutUserEnabled(bool enabled) {
    if (m_gridLutUserEnabled == enabled) return;
    const bool prevActive = gridLutActive();
    m_gridLutUserEnabled = enabled;
    saveState();

    const bool nextActive = gridLutActive();
    {
        QMutexLocker locker(&m_lutPathMutex);
        m_activeLutIccPath = nextActive ? m_displayIccPath : QString();
    }
    if (prevActive != nextActive) {
        ++m_gridLutRevision;
        bumpCanvasLut();
    }
    emit displayColorChanged();
}

void ColorController::refreshDisplayProfile() {
    m_syncHandledInRefresh = false;
    if (m_hdrMonitor != nullptr) {
        m_hdrMonitor->refresh();
    }
    // 若 m_hdrMonitor->refresh() 未触发 displayStateChanged（如同路径 ICC 文件被原地更新），再补做一次异步探测
    if (!m_syncHandledInRefresh) {
        syncFromDisplayMonitorInternal(true);
    }
}

void ColorController::syncFromDisplayMonitor() { syncFromDisplayMonitorInternal(false); }

void ColorController::syncFromDisplayMonitorInternal(bool forceReprobe) {
    m_syncHandledInRefresh = true;
    const QString nextPath = m_hdrMonitor ? m_hdrMonitor->displayIccPath() : QString();
    const bool nextOsManaged = m_hdrMonitor ? m_hdrMonitor->osColorManaged() : false;
    const bool nextHdr = m_hdrMonitor ? m_hdrMonitor->hdrDisplayActive() : false;

    const bool prevActive = gridLutActive();
    const QString prevLutPath = activeLutIccPath();

    if (nextPath.isEmpty()) {
        ++m_displayProbeSeq;
        const bool changed = !m_displayIccPath.isEmpty() || !m_displayIccName.isEmpty() ||
                             m_displayIccValid || !m_displayIccIsSrgb || m_displayIsWideGamut ||
                             (m_displayOsManaged != nextOsManaged) ||
                             (m_displayHdrActive != nextHdr);
        m_displayIccPath.clear();
        m_displayIccName.clear();
        m_displayIccValid = false;
        m_displayIccIsSrgb = true;
        m_displayIsWideGamut = false;
        m_displayIccProbed = true;
        m_displayOsManaged = nextOsManaged;
        m_displayHdrActive = nextHdr;

        const bool nextActive = gridLutActive();
        const QString nextLutPath = nextActive ? m_displayIccPath : QString();
        {
            QMutexLocker locker(&m_lutPathMutex);
            m_activeLutIccPath = nextLutPath;
        }
        if (prevActive != nextActive || prevLutPath != nextLutPath) {
            ++m_gridLutRevision;
            bumpCanvasLut();
            emit displayColorChanged();
        } else if (changed) {
            emit displayColorChanged();
        }
        return;
    }

    const bool pathChanged = (m_displayIccPath != nextPath);
    const bool flagsChanged =
        (m_displayOsManaged != nextOsManaged) || (m_displayHdrActive != nextHdr);
    m_displayIccPath = nextPath;
    m_displayOsManaged = nextOsManaged;
    m_displayHdrActive = nextHdr;
    if (pathChanged) {
        m_displayIccName.clear();
        m_displayIccValid = false;
        m_displayIccIsSrgb = true;
        m_displayIsWideGamut = false;
        m_displayIccProbed = false;
    }

    const bool immActive = gridLutActive();
    const QString immLutPath = immActive ? m_displayIccPath : QString();
    {
        QMutexLocker locker(&m_lutPathMutex);
        m_activeLutIccPath = immLutPath;
    }
    if (prevActive != immActive || prevLutPath != immLutPath) {
        ++m_gridLutRevision;
        bumpCanvasLut();
        emit displayColorChanged();
    } else if (pathChanged || flagsChanged) {
        emit displayColorChanged();
    }

    if (!forceReprobe && !pathChanged && m_displayIccProbed) {
        return;
    }

    struct DisplayIccProbeOut {
        bool valid = false;
        bool isSrgb = true;
        bool isWide = false;
        QString name;
    };
    const uint64_t seq = ++m_displayProbeSeq;
    UiAsync::runOnPool(
        workerPool(), this,
        [path = nextPath]() -> DisplayIccProbeOut {
            DisplayIccProbeOut out;
            const QByteArray pUtf8 = path.toUtf8();
            const FfiCallResult probeRes =
                FfiCallResult::takeRaw(miaopic_color_probe_icc_info(pUtf8.constData()));
            if (probeRes.isOk()) {
                const QJsonObject obj = JsonUtil::parseObject(probeRes.payloadJsonUtf8);
                out.valid = obj.value(QStringLiteral("valid")).toBool(false);
                out.name = obj.value(QStringLiteral("name")).toString();
                out.isSrgb = obj.value(QStringLiteral("isIdentitySrgb")).toBool(true);
                out.isWide = obj.value(QStringLiteral("isWideGamut")).toBool(false);
            }
            return out;
        },
        [this, seq, probedPath = nextPath, forceReprobe](DisplayIccProbeOut out) {
            if (seq != m_displayProbeSeq || m_displayIccPath != probedPath) return;
            applyDisplayProbeResult(probedPath, out.valid, out.name, out.isSrgb, out.isWide,
                                    forceReprobe);
        });
}

void ColorController::applyDisplayProbeResult(const QString& probedPath, bool valid,
                                              const QString& name, bool isSrgb, bool isWide,
                                              bool forceRebuildLut) {
    const bool prevActive = gridLutActive();
    const QString prevLutPath = activeLutIccPath();

    const bool changed = (m_displayIccPath != probedPath) || (m_displayIccName != name) ||
                         (m_displayIccValid != valid) || (m_displayIccIsSrgb != isSrgb) ||
                         (m_displayIsWideGamut != isWide);
    m_displayIccPath = probedPath;
    m_displayIccName = name;
    m_displayIccValid = valid;
    m_displayIccIsSrgb = isSrgb;
    m_displayIsWideGamut = isWide;
    m_displayIccProbed = true;

    const bool nextActive = gridLutActive();
    const QString nextLutPath = nextActive ? m_displayIccPath : QString();
    {
        QMutexLocker locker(&m_lutPathMutex);
        m_activeLutIccPath = nextLutPath;
    }
    if (forceRebuildLut) {
        QMutexLocker locker(&m_canvasLutMutex);
        m_cachedSdrLutSpec = {};
        m_cachedSdrLut.reset();
        m_cachedSdrLutError.clear();
        m_cachedHdrLutSpec = {};
        m_cachedHdrLut.reset();
        m_cachedHdrLutError.clear();
    }
    if (forceRebuildLut || prevActive != nextActive || prevLutPath != nextLutPath) {
        ++m_gridLutRevision;
        bumpCanvasLut();
        emit displayColorChanged();
    } else if (changed) {
        emit displayColorChanged();
    }
}

void ColorController::refreshCmykProfiles() {
    const uint64_t seq = ++m_cmykSeq;
    const QString userDir = m_userIccDir;
    UiAsync::runOnPool(
        workerPool(), this,
        [userDir]() -> std::pair<bool, QJsonObject> {
            const QByteArray dirUtf8 = userDir.toUtf8();
            const FfiCallResult res =
                FfiCallResult::takeRaw(miaopic_color_init_user_dir(dirUtf8.constData()));
            return {res.isOk(),
                    res.isOk() ? JsonUtil::parseObject(res.payloadJsonUtf8) : QJsonObject{}};
        },
        [this, seq](std::pair<bool, QJsonObject> out) {
            if (seq != m_cmykSeq || !out.first) return;
            applyCmykPayload(out.second);
        });
}

void ColorController::selectCmykProfile(const QString& id, const QString& path,
                                        const QString& source) {
    const bool isBuiltin =
        (source == QStringLiteral("builtin")) || (id == QStringLiteral("builtin:cgats001-micro"));
    const QString arg = isBuiltin ? QStringLiteral("builtin:cgats001-micro") : path;
    const bool isUser = (source == QStringLiteral("user"));
    const uint64_t seq = ++m_cmykSeq;

    UiAsync::runOnPool(
        workerPool(), this,
        [arg, isUser]() -> std::tuple<bool, QJsonObject, QString> {
            const QByteArray argUtf8 = arg.toUtf8();
            const FfiCallResult res =
                FfiCallResult::takeRaw(miaopic_color_set_cmyk_profile(argUtf8.constData(), isUser));
            return {res.isOk(),
                    res.isOk() ? JsonUtil::parseObject(res.payloadJsonUtf8) : QJsonObject{},
                    res.message};
        },
        [this, seq, id, path, source, isBuiltin](std::tuple<bool, QJsonObject, QString> out) {
            if (seq != m_cmykSeq) return;
            const auto& [ok, payload, errMsg] = out;
            if (!ok) {
                if (m_shell != nullptr) {
                    m_shell->showToast(tr("切换 CMYK 色彩配置失败：") + errMsg,
                                       QStringLiteral("error"));
                }
                return;
            }
            applyCmykPayload(payload);
            m_savedCmykId = id;
            m_savedCmykPath = isBuiltin ? QString() : path;
            m_savedCmykSource = source;
            saveState();
            invalidateThumbsAfterCmykChange();
            if (m_shell != nullptr) {
                m_shell->showToast(
                    tr("已切换默认 CMYK 配置为「%1」，正在刷新画廊缩略图")
                        .arg(m_activeCmykName),
                    QStringLiteral("ok"));
            }
        });
}

void ColorController::importCmykIcc(const QString& fileUrl) {
    const QString local = AppPaths::toNativeLocalPath(fileUrl);
    if (local.isEmpty()) return;
    const uint64_t seq = ++m_cmykSeq;
    const QString userDir = m_userIccDir;

    UiAsync::runOnPool(
        workerPool(), this,
        [local, userDir]() -> std::tuple<bool, QJsonObject, QString> {
            const QByteArray srcUtf8 = local.toUtf8();
            const QByteArray dirUtf8 = userDir.toUtf8();
            const FfiCallResult res = FfiCallResult::takeRaw(
                miaopic_color_import_cmyk_icc(srcUtf8.constData(), dirUtf8.constData()));
            return {res.isOk(),
                    res.isOk() ? JsonUtil::parseObject(res.payloadJsonUtf8) : QJsonObject{},
                    res.message};
        },
        [this, seq](std::tuple<bool, QJsonObject, QString> out) {
            if (seq != m_cmykSeq) return;
            const auto& [ok, obj, errMsg] = out;
            if (!ok) {
                if (m_shell != nullptr) {
                    m_shell->showToast(tr("导入 CMYK ICC 失败：") + errMsg,
                                       QStringLiteral("error"));
                }
                return;
            }
            applyCmykPayload(obj);
            const QJsonObject imp = obj.value(QStringLiteral("imported")).toObject();
            m_savedCmykId = imp.value(QStringLiteral("id")).toString();
            m_savedCmykPath = imp.value(QStringLiteral("path")).toString();
            m_savedCmykSource = QStringLiteral("user");
            saveState();
            invalidateThumbsAfterCmykChange();
            if (m_shell != nullptr) {
                m_shell->showToast(
                    tr("已导入并启用 CMYK ICC：「%1」").arg(m_activeCmykName),
                    QStringLiteral("ok"));
            }
        });
}

void ColorController::applyCmykPayload(const QJsonObject& obj) {
    m_activeCmykName = obj.value(QStringLiteral("activeName")).toString();
    m_activeCmykPath = obj.value(QStringLiteral("activePath")).toString();
    m_cmykProfiles = JsonUtil::toVariantMapList(obj.value(QStringLiteral("profiles")).toArray());
    emit cmykProfilesChanged();
    refreshDefaultSoftProofTarget();
}

void ColorController::refreshDefaultSoftProofTarget() {
    QString nextPath;
    QString nextName;
    auto pickFromList = [&](const QString& targetPath) -> bool {
        if (targetPath.isEmpty()) return false;
        for (const QVariant& v : m_cmykProfiles) {
            const QVariantMap m = v.toMap();
            if (!m.value(QStringLiteral("canSoftProof")).toBool()) continue;
            const QString p = m.value(QStringLiteral("path")).toString();
            if (p.compare(targetPath, Qt::CaseInsensitive) == 0) {
                nextPath = p;
                nextName = m.value(QStringLiteral("name")).toString();
                return true;
            }
        }
        return false;
    };
    if (!pickFromList(m_savedSoftProofPath) && !pickFromList(m_activeCmykPath)) {
        for (const QVariant& v : m_cmykProfiles) {
            const QVariantMap m = v.toMap();
            if (m.value(QStringLiteral("canSoftProof")).toBool()) {
                nextPath = m.value(QStringLiteral("path")).toString();
                nextName = m.value(QStringLiteral("name")).toString();
                break;
            }
        }
    }
    const bool changed = (m_softProofProfilePath != nextPath) || (m_softProofProfileName != nextName);
    m_softProofProfilePath = nextPath;
    m_softProofProfileName = nextName;
    if (m_softProofProfilePath.isEmpty() && m_softProofEnabled) {
        m_softProofEnabled = false;
    }
    if (changed) {
        emit softProofChanged();
        if (m_softProofEnabled) bumpCanvasLut();
    }
}

void ColorController::setSoftProofEnabled(bool enabled) {
    if (enabled && m_softProofProfilePath.isEmpty()) {
        if (m_shell != nullptr) {
            m_shell->showToast(
                tr("无双向 CMYK 软打样配置：请在「偏好设置 → 色彩管理」导入本地印刷 .icc/.icm"),
                QStringLiteral("warn"));
        }
        return;
    }
    if (m_softProofEnabled == enabled) return;
    m_softProofEnabled = enabled;
    emit softProofChanged();
    bumpCanvasLut();
}

void ColorController::toggleSoftProof() { setSoftProofEnabled(!m_softProofEnabled); }

void ColorController::setSoftProofIntent(int intent) {
    const int clamped = (intent == 1) ? 1 : 0;
    if (m_softProofIntent == clamped) return;
    m_softProofIntent = clamped;
    saveState();
    emit softProofChanged();
    if (m_softProofEnabled) bumpCanvasLut();
}

void ColorController::cycleSoftProofIntent() { setSoftProofIntent(m_softProofIntent == 0 ? 1 : 0); }

void ColorController::invalidateThumbsAfterCmykChange() {
    QString cacheDir;
    if (m_mediaLab != nullptr) {
        cacheDir = m_mediaLab->cacheDir();
        if (MediaRegistry* reg = m_mediaLab->registry()) {
            reg->clearPreviewCache();
        }
    }
    if (cacheDir.isEmpty()) {
        if (m_library != nullptr) m_library->reloadAllThumbnails();
        return;
    }
    const uint64_t seq = ++m_thumbInvalidateSeq;
    UiAsync::runOnPool(
        workerPool(), this,
        [cacheDir]() {
            const QByteArray cacheUtf8 = cacheDir.toUtf8();
            (void)FfiCallResult::takeRaw(miaopic_thumb_invalidate_color_pipeline(cacheUtf8.constData()));
        },
        [this, seq]() {
            if (seq != m_thumbInvalidateSeq) return;
            if (m_mediaLab != nullptr) {
                if (MediaRegistry* reg = m_mediaLab->registry()) {
                    reg->clearPreviewCache();
                }
            }
            if (m_library != nullptr) {
                m_library->reloadAllThumbnails();
            }
        });
}

void ColorController::loadState() {
    const QJsonObject obj = JsonStore::readObject(m_stateFilePath);
    if (obj.isEmpty()) return;
    m_gridLutUserEnabled = obj.value(QStringLiteral("gridLutUserEnabled")).toBool(true);
    m_savedCmykId = obj.value(QStringLiteral("cmykProfileId")).toString();
    m_savedCmykPath = obj.value(QStringLiteral("cmykProfilePath")).toString();
    m_savedCmykSource = obj.value(QStringLiteral("cmykProfileSource")).toString();
    m_softProofIntent = (obj.value(QStringLiteral("softProofIntent")).toInt(0) == 1) ? 1 : 0;
    m_savedSoftProofPath = obj.value(QStringLiteral("softProofProfilePath")).toString();
}

void ColorController::saveState() const {
    if (m_stateFilePath.isEmpty()) return;
    QJsonObject obj{
        {QStringLiteral("gridLutUserEnabled"), m_gridLutUserEnabled},
        {QStringLiteral("cmykProfileId"), m_savedCmykId},
        {QStringLiteral("cmykProfilePath"), m_savedCmykPath},
        {QStringLiteral("cmykProfileSource"), m_savedCmykSource},
        {QStringLiteral("softProofIntent"), m_softProofIntent},
        {QStringLiteral("softProofProfilePath"), m_savedSoftProofPath},
    };
    JsonStore::writeAtomicJson(m_stateFilePath, obj);
}

}  // namespace miaopic
