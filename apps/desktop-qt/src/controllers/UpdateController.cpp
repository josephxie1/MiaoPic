#include "controllers/UpdateController.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDesktopServices>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QProcess>
#include <QStandardPaths>
#include <QSysInfo>
#include <QUrl>

#include <algorithm>
#include <cmath>
#include <string>

#ifdef Q_OS_WIN
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <softpub.h>
#include <wintrust.h>
#endif

#include "bridge/EngineHandle.h"
#include "controllers/AppShellController.h"
#include "controllers/EngineController.h"
#include "miaopic_ffi.h"

extern "C" MiaoFfiResult miaopic_update_download_verified_async(
    const MiaoEngineHandle* handle, uint64_t request_id, const char* download_url,
    const char* source_mode, const char* dest_path, uint64_t expected_size,
    const char* expected_sha256, MiaoFfiAsyncCallback callback, void* user_data);

namespace miaopic {

namespace {
constexpr const char* kGithubRepoSlug = "josephxie1/MiaoPic";

enum class AuthenticodeStatus {
    ValidSigned,
    Unsigned,
    InvalidOrTampered,
};

AuthenticodeStatus verifyFileAuthenticode(const QString& filePath) {
#ifdef Q_OS_WIN
    using WinVerifyTrustFn = LONG(WINAPI*)(HWND, GUID*, LPVOID);
    static WinVerifyTrustFn fnWinVerifyTrust = []() -> WinVerifyTrustFn {
        HMODULE mod = LoadLibraryExW(L"wintrust.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
        return mod ? reinterpret_cast<WinVerifyTrustFn>(GetProcAddress(mod, "WinVerifyTrust"))
                   : nullptr;
    }();
    if (fnWinVerifyTrust == nullptr) {
        return AuthenticodeStatus::Unsigned;
    }

    const std::wstring widePath = QDir::toNativeSeparators(filePath).toStdWString();
    WINTRUST_FILE_INFO fileInfo{};
    fileInfo.cbStruct = sizeof(WINTRUST_FILE_INFO);
    fileInfo.pcwszFilePath = widePath.c_str();

    GUID actionGuid = WINTRUST_ACTION_GENERIC_VERIFY_V2;
    WINTRUST_DATA trustData{};
    trustData.cbStruct = sizeof(WINTRUST_DATA);
    trustData.dwUIChoice = WTD_UI_NONE;
    trustData.fdwRevocationChecks = WTD_REVOKE_NONE;
    trustData.dwUnionChoice = WTD_CHOICE_FILE;
    trustData.pFile = &fileInfo;
    trustData.dwStateAction = WTD_STATEACTION_VERIFY;
    trustData.dwProvFlags = WTD_CACHE_ONLY_URL_RETRIEVAL;

    const LONG status =
        fnWinVerifyTrust(static_cast<HWND>(INVALID_HANDLE_VALUE), &actionGuid, &trustData);
    trustData.dwStateAction = WTD_STATEACTION_CLOSE;
    fnWinVerifyTrust(static_cast<HWND>(INVALID_HANDLE_VALUE), &actionGuid, &trustData);

    if (status == ERROR_SUCCESS) {
        return AuthenticodeStatus::ValidSigned;
    }
    const auto hr = static_cast<HRESULT>(status);
    if (hr == TRUST_E_NOSIGNATURE || hr == TRUST_E_SUBJECT_FORM_UNKNOWN ||
        hr == TRUST_E_PROVIDER_UNKNOWN) {
        return AuthenticodeStatus::Unsigned;
    }
    return AuthenticodeStatus::InvalidOrTampered;
#else
    Q_UNUSED(filePath);
    return AuthenticodeStatus::Unsigned;
#endif
}

struct PackageVerifyResult {
    bool ok = false;
    bool redirectToReleasePage = false;
    bool tampered = false;
    QString errorMessage;
};

PackageVerifyResult verifyLocalPackageIntegrity(const QString& filePath, qint64 expectedSize,
                                                const QString& expectedSha256,
                                                const QString& usedSource,
                                                bool isExecutableInstaller) {
    QFile file(filePath);
    if (!file.open(QIODevice::ReadOnly)) {
        return {false, false, false, QCoreApplication::translate("MiaoPic", "无法读取已下载的更新文件，请重新下载")};
    }

    const qint64 actualSize = file.size();
    if (actualSize <= 0 || (expectedSize > 0 && actualSize != expectedSize)) {
        return {false, false, true, QCoreApplication::translate("MiaoPic", "更新包文件大小与发布元数据不一致，已拒绝安装")};
    }

    const QString normExpectedSha = expectedSha256.trimmed().toLower();
    if (!normExpectedSha.isEmpty()) {
        QCryptographicHash hasher(QCryptographicHash::Sha256);
        if (!hasher.addData(&file)) {
            return {false, false, false, QCoreApplication::translate("MiaoPic", "计算更新包 SHA-256 校验和失败")};
        }
        const QString actualSha = QString::fromLatin1(hasher.result().toHex()).toLower();
        if (actualSha != normExpectedSha) {
            return {false, false, true, QCoreApplication::translate("MiaoPic", "更新包 SHA-256 校验失败，文件可能已损坏或被篡改")};
        }
    }
    file.close();

    if (isExecutableInstaller) {
        const AuthenticodeStatus auth = verifyFileAuthenticode(filePath);
        if (auth == AuthenticodeStatus::InvalidOrTampered) {
            return {false, false, true, QCoreApplication::translate("MiaoPic", "更新包数字签名无效或已被篡改，已阻止安装")};
        }
        if (auth == AuthenticodeStatus::Unsigned && normExpectedSha.isEmpty() &&
            usedSource != QStringLiteral("official")) {
            return {false, true, false,
                    QCoreApplication::translate("MiaoPic", "非官方镜像源未提供 SHA-256 校验摘要，已打开官方发布页下载")};
        }
    }
    return {true, false, false, {}};
}

QString resolvePrivateUpdateDir() {
    QString baseDir = QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation);
    if (baseDir.isEmpty()) {
        baseDir = QStandardPaths::writableLocation(QStandardPaths::TempLocation);
    }
    return QDir(baseDir).filePath(QStringLiteral("updates"));
}

}  // namespace

UpdateController::UpdateController(QObject* parent) : QObject(parent), m_startupTimer(this) {
    m_startupTimer.setSingleShot(true);
    m_startupTimer.setInterval(5000);
    connect(&m_startupTimer, &QTimer::timeout, this, [this]() {
        if (m_shuttingDown || !m_autoCheckEnabled || m_checking || m_downloading) return;
        if (!canAutoCheckToday()) {
            return;
        }
        checkForUpdates(false);
    });
}

UpdateController::~UpdateController() {
    m_progressEventHandle.invalidate();
    shutdown();
}

void UpdateController::initialize(EngineController* engineCtrl, AppShellController* shellCtrl,
                                  const QString& customConfigDir) {
    m_engine = engineCtrl;
    m_shell = shellCtrl;
    m_shuttingDown = false;
    m_configFilePath = AppPaths::resolveConfigFile(
        customConfigDir, QStringLiteral("update-state.json"), QStringLiteral("update-state.json"));
    loadState();
    m_progressEventHandle.bind(this);
    miaopic_update_register_progress_listener(&UpdateController::onFfiEvent,
                                              m_progressEventHandle.asUserData());
}

void UpdateController::scheduleStartupCheck() {
    if (m_shuttingDown || !m_autoCheckEnabled) return;
    if (!m_startupTimer.isActive()) {
        m_startupTimer.start();
    }
}

void UpdateController::shutdown() {
    if (m_shuttingDown) return;
    m_shuttingDown = true;
    m_startupTimer.stop();
    m_progressEventHandle.invalidate();
    miaopic_update_cancel_download();
    miaopic_update_register_progress_listener(nullptr, nullptr);
}

void UpdateController::setAutoCheckEnabled(bool enabled) {
    if (!PropUtil::setAndEmit(m_autoCheckEnabled, enabled, this,
                              &UpdateController::autoCheckEnabledChanged)) {
        return;
    }
    if (!m_autoCheckEnabled) {
        m_startupTimer.stop();
    }
    saveState();
}

void UpdateController::setUpdateSource(const QString& source) {
    const QString low = source.trimmed().toLower();
    const QString norm = (low == QStringLiteral("mirror") || low == QStringLiteral("official"))
                             ? low
                             : QStringLiteral("auto");
    if (!PropUtil::setAndEmit(m_updateSource, norm, this,
                              &UpdateController::updateSourceChanged)) {
        return;
    }
    saveState();
}

bool UpdateController::canAutoCheckToday(const QDateTime& now) const {
    if (!m_autoCheckEnabled) return false;
    const QDate today = now.toLocalTime().date();
    if (!m_lastAutoCheckDate.isEmpty() && m_lastAutoCheckDate == today.toString(Qt::ISODate)) {
        return false;
    }
    if (m_lastCheckMs > 0) {
        const QDate lastDate = QDateTime::fromMSecsSinceEpoch(m_lastCheckMs).toLocalTime().date();
        if (lastDate == today) {
            return false;
        }
    }
    return true;
}

void UpdateController::recordAutoCheckDateForTest(const QString& isoDate) {
    m_lastAutoCheckDate = isoDate.trimmed();
    saveState();
}

QString UpdateController::appVersion() const {
    const QString v = QCoreApplication::applicationVersion().trimmed();
    return v.isEmpty() ? EngineHandle::ffiVersion() : v;
}

QString UpdateController::ffiVersion() const {
    return EngineHandle::ffiVersion();
}

QString UpdateController::qtVersion() const {
    return QString::fromLatin1(qVersion());
}

QString UpdateController::platformSummary() const {
    const QString arch = QSysInfo::currentCpuArchitecture();
#ifdef Q_OS_WIN
    const QString os = QStringLiteral("Windows");
#elif defined(Q_OS_MACOS)
    const QString os = QStringLiteral("macOS");
#else
    const QString os = QStringLiteral("Linux");
#endif
    const QString archLabel = (arch == QStringLiteral("x86_64")) ? QStringLiteral("x64") : arch;
    return QStringLiteral("%1 %2 · Qt %3 + Rust").arg(os, archLabel, qtVersion());
}

QString UpdateController::lastCheckedLabel() const {
    if (m_lastCheckMs <= 0) return tr("尚未检查");
    const qint64 diffSec = (QDateTime::currentMSecsSinceEpoch() - m_lastCheckMs) / 1000;
    //: 「上次检查更新」的时间：不到一分钟前
    if (diffSec < 60) return tr("刚刚");
    if (diffSec < 3600) return tr("%n 分钟前", nullptr, static_cast<int>(diffSec / 60));
    return QDateTime::fromMSecsSinceEpoch(m_lastCheckMs)
        .toLocalTime()
        .toString(QStringLiteral("yyyy-MM-dd HH:mm"));
}

QString UpdateController::assetSizeText() const {
    return m_assetSize > 0 ? AppPaths::formatBytes(m_assetSize) : QString();
}

double UpdateController::downloadProgress() const noexcept {
    if (!m_downloading) {
        return m_status == QStringLiteral("downloaded") ? 1.0 : 0.0;
    }
    if (m_downloadTotalBytes <= 0) return -1.0;
    return std::clamp(static_cast<double>(m_downloadedBytes) /
                          static_cast<double>(m_downloadTotalBytes),
                      0.0, 1.0);
}

QString UpdateController::downloadProgressText() const {
    if (!m_downloading) return QString();
    if (m_downloadTotalBytes > 0) {
        const int pct = static_cast<int>(std::round(downloadProgress() * 100.0));
        return QStringLiteral("%1 / %2 (%3%)")
            .arg(AppPaths::formatBytes(m_downloadedBytes),
                 AppPaths::formatBytes(m_downloadTotalBytes))
            .arg(pct);
    }
    return tr("已下载 %1").arg(AppPaths::formatBytes(m_downloadedBytes));
}

void UpdateController::checkForUpdates(bool manual) {
    if (m_shuttingDown || m_checking || m_downloading) return;
    if (m_engine == nullptr || !m_engine->engineHandle().isValid()) {
        if (manual) {
            m_status = QStringLiteral("error");
            m_errorMessage = tr("引擎尚未就绪，请稍后重试");
            emit stateChanged();
            showToast(m_errorMessage, QStringLiteral("warn"));
        }
        return;
    }

    m_checking = true;
    m_status = QStringLiteral("checking");
    m_errorMessage.clear();
    if (!manual) {
        // 每天最多自动检查一次：发起静默检查即记录当日日期，避免离线环境下反复重试
        m_lastAutoCheckDate = QDate::currentDate().toString(Qt::ISODate);
        saveState();
    }
    emit stateChanged();

    const QByteArray curUtf8 = appVersion().toUtf8();
    const QByteArray repoUtf8(kGithubRepoSlug);
    const QByteArray sourceUtf8 = m_updateSource.toUtf8();

    FfiAsync::dispatchJson(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_update_check_async,
        [this]() { return !m_shuttingDown; },
        [this, manual](const QJsonObject& obj) {
            m_checking = false;
            m_lastCheckMs = QDateTime::currentMSecsSinceEpoch();
            m_lastAutoCheckDate = QDate::currentDate().toString(Qt::ISODate);
            saveState();

            m_latestVersion = obj.value(QStringLiteral("latestVersion")).toString();
            m_tagName = obj.value(QStringLiteral("tagName")).toString();
            m_releaseName = obj.value(QStringLiteral("releaseName")).toString();
            m_releaseNotes = obj.value(QStringLiteral("releaseNotes")).toString();
            m_releaseUrl = obj.value(QStringLiteral("releaseUrl")).toString();
            m_publishedAt = formatPublishedDate(obj.value(QStringLiteral("publishedAt")).toString());
            m_hasRelease = obj.value(QStringLiteral("hasRelease")).toBool(false);
            m_updateAvailable = obj.value(QStringLiteral("updateAvailable")).toBool(false);
            m_lastUsedSource = obj.value(QStringLiteral("usedSource")).toString();

            const QString nextAssetName = obj.value(QStringLiteral("assetName")).toString();
            const qint64 nextAssetSize = obj.value(QStringLiteral("assetSize")).toInteger(0);
            const QString nextAssetSha256 =
                obj.value(QStringLiteral("assetSha256")).toString().trimmed().toLower();
            if (nextAssetName != m_assetName || nextAssetSize != m_assetSize ||
                nextAssetSha256 != m_assetSha256) {
                m_downloadedFilePath.clear();
            }
            m_assetName = nextAssetName;
            m_assetDownloadUrl = obj.value(QStringLiteral("assetDownloadUrl")).toString();
            m_assetSize = nextAssetSize;
            m_assetSha256 = nextAssetSha256;
            m_assetIsInstaller = obj.value(QStringLiteral("assetIsInstaller")).toBool(false);
            m_errorMessage.clear();

            if (!m_downloadedFilePath.isEmpty()) {
                const QString lowPath = m_downloadedFilePath.toLower();
                const bool isExec = m_assetIsInstaller &&
                                    (lowPath.endsWith(QStringLiteral(".exe")) ||
                                     lowPath.endsWith(QStringLiteral(".msi")));
                if (!verifyLocalPackageIntegrity(m_downloadedFilePath, m_assetSize, m_assetSha256,
                                                 m_lastUsedSource, isExec)
                         .ok) {
                    m_downloadedFilePath.clear();
                }
            }

            if (m_updateAvailable) {
                m_status = m_downloadedFilePath.isEmpty() ? QStringLiteral("available")
                                                          : QStringLiteral("downloaded");
            } else {
                m_status = QStringLiteral("up_to_date");
            }
            emit stateChanged();

            if (m_updateAvailable) {
                if (manual) {
                    showToast(tr("发现新版本 v%1").arg(m_latestVersion),
                              QStringLiteral("ok"));
                } else {
                    showToast(
                        tr("发现新版本 v%1，可在「设置 → 关于」中更新")
                            .arg(m_latestVersion),
                        QStringLiteral("info"));
                }
            } else if (manual) {
                showToast(tr("当前已是最新版本 v%1").arg(appVersion()),
                          QStringLiteral("ok"));
            }
        },
        [this, manual](const FfiCallResult& res) {
            m_checking = false;
            if (manual) {
                m_status = QStringLiteral("error");
                m_errorMessage = res.message.isEmpty() ? tr("检查更新失败") : res.message;
                emit stateChanged();
                showToast(m_errorMessage, QStringLiteral("warn"));
            } else {
                m_status = m_updateAvailable ? QStringLiteral("available") : QStringLiteral("idle");
                emit stateChanged();
            }
        },
        curUtf8.constData(), repoUtf8.constData(), sourceUtf8.constData());
}

void UpdateController::downloadUpdate() {
    if (m_shuttingDown || m_downloading || !m_updateAvailable) return;
    if (m_assetDownloadUrl.isEmpty()) {
        openReleasePage();
        showToast(tr("该版本未附带安装包，已打开 GitHub 发布页"), QStringLiteral("info"));
        return;
    }
    if (!m_downloadedFilePath.isEmpty() && QFileInfo::exists(m_downloadedFilePath)) {
        const QString lowExisting = m_downloadedFilePath.toLower();
        const bool isExec = m_assetIsInstaller &&
                            (lowExisting.endsWith(QStringLiteral(".exe")) ||
                             lowExisting.endsWith(QStringLiteral(".msi")));
        if (verifyLocalPackageIntegrity(m_downloadedFilePath, m_assetSize, m_assetSha256,
                                        m_lastUsedSource, isExec)
                .ok) {
            m_status = QStringLiteral("downloaded");
            emit stateChanged();
            return;
        }
        m_downloadedFilePath.clear();
    }
    if (m_engine == nullptr || !m_engine->engineHandle().isValid()) {
        showToast(tr("引擎尚未就绪，请稍后重试"), QStringLiteral("warn"));
        return;
    }

    const QString updateDir = resolvePrivateUpdateDir();
    QDir().mkpath(updateDir);
    const QString safeName =
        AppPaths::sanitizeFileName(m_assetName, QString(), QStringLiteral("MiaoPic-Setup-win-x64.exe"));
    const QString destPath = QDir(updateDir).filePath(safeName);

    m_downloading = true;
    m_cancelRequested = false;
    m_status = QStringLiteral("downloading");
    m_downloadedBytes = 0;
    m_downloadTotalBytes = m_assetSize;
    m_errorMessage.clear();
    emit stateChanged();
    emit progressChanged();

    const QByteArray urlUtf8 = m_assetDownloadUrl.toUtf8();
    const QByteArray sourceUtf8 = m_updateSource.toUtf8();
    const QByteArray destUtf8 = destPath.toUtf8();
    const uint64_t expectedSize = static_cast<uint64_t>(std::max<qint64>(0, m_assetSize));
    const QByteArray expectedShaUtf8 = m_assetSha256.toUtf8();

    FfiAsync::dispatchJson(
        m_engine->engineHandle(), m_engine->dispatcher(), this,
        miaopic_update_download_verified_async,
        [this]() { return !m_shuttingDown; },
        [this](const QJsonObject& obj) {
            m_downloading = false;
            m_cancelRequested = false;
            const QString savedPath = obj.value(QStringLiteral("savedPath")).toString();
            const QString used = obj.value(QStringLiteral("usedSource")).toString();
            if (!used.isEmpty()) m_lastUsedSource = used;
            const qint64 bytes = obj.value(QStringLiteral("bytes")).toInteger(0);
            const QString gotSha =
                obj.value(QStringLiteral("sha256")).toString().trimmed().toLower();

            if (bytes <= 0 || (m_assetSize > 0 && bytes != m_assetSize) ||
                (!m_assetSha256.isEmpty() && !gotSha.isEmpty() && gotSha != m_assetSha256)) {
                if (!savedPath.isEmpty()) QFile::remove(savedPath);
                m_downloadedFilePath.clear();
                m_status = QStringLiteral("error");
                m_errorMessage = tr("下载的更新包大小或 SHA-256 校验和不匹配，已中止更新");
                emit stateChanged();
                emit progressChanged();
                showToast(m_errorMessage, QStringLiteral("error"));
                return;
            }

            m_downloadedFilePath = savedPath;
            m_downloadedBytes = bytes;
            if (m_downloadTotalBytes <= 0) m_downloadTotalBytes = bytes;
            m_status = QStringLiteral("downloaded");
            emit stateChanged();
            emit progressChanged();
            showToast(tr("更新包下载并校验完成，点击「立即安装」开始更新"),
                      QStringLiteral("ok"));
        },
        [this](const FfiCallResult& res) {
            m_downloading = false;
            const bool cancelled =
                m_cancelRequested || res.codeStr == QStringLiteral("ERR_CANCELLED");
            m_cancelRequested = false;
            if (cancelled) {
                m_status = m_updateAvailable ? QStringLiteral("available") : QStringLiteral("idle");
                m_errorMessage.clear();
                emit stateChanged();
                emit progressChanged();
                showToast(tr("已取消更新包下载"), QStringLiteral("info"));
            } else {
                m_status = QStringLiteral("error");
                m_errorMessage = res.message.isEmpty() ? tr("下载更新包失败") : res.message;
                emit stateChanged();
                emit progressChanged();
                showToast(tr("下载失败：") + m_errorMessage, QStringLiteral("error"));
            }
        },
        urlUtf8.constData(), sourceUtf8.constData(), destUtf8.constData(), expectedSize,
        expectedShaUtf8.constData());
}

void UpdateController::cancelDownload() {
    if (!m_downloading) return;
    m_cancelRequested = true;
    miaopic_update_cancel_download();
}

void UpdateController::installDownloadedUpdate() {
    if (m_downloadedFilePath.isEmpty() || !QFileInfo::exists(m_downloadedFilePath)) {
        m_downloadedFilePath.clear();
        m_status = m_updateAvailable ? QStringLiteral("available") : QStringLiteral("idle");
        emit stateChanged();
        showToast(tr("未找到已下载的更新文件，请重新下载"), QStringLiteral("warn"));
        return;
    }

    const QString targetPath = m_downloadedFilePath;
    const QString lower = targetPath.toLower();
    const bool isExe = lower.endsWith(QStringLiteral(".exe"));
    const bool isMsi = lower.endsWith(QStringLiteral(".msi"));
    const bool isExecInstaller = m_assetIsInstaller && (isExe || isMsi);

#ifdef Q_OS_WIN
    struct WinReadShareLock {
        HANDLE handle = INVALID_HANDLE_VALUE;
        explicit WinReadShareLock(const QString& path) {
            const std::wstring wpath = QDir::toNativeSeparators(path).toStdWString();
            handle = CreateFileW(wpath.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr,
                                 OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
        }
        void closeNow() noexcept {
            if (handle != INVALID_HANDLE_VALUE) {
                CloseHandle(handle);
                handle = INVALID_HANDLE_VALUE;
            }
        }
        ~WinReadShareLock() { closeNow(); }
    } readLock(targetPath);
    if (readLock.handle == INVALID_HANDLE_VALUE) {
        m_downloadedFilePath.clear();
        m_status = QStringLiteral("error");
        m_errorMessage = tr("无法锁定更新包进行安全校验，请关闭占用程序后重新下载");
        emit stateChanged();
        showToast(m_errorMessage, QStringLiteral("error"));
        return;
    }
#endif

    const PackageVerifyResult verifyRes = verifyLocalPackageIntegrity(
        targetPath, m_assetSize, m_assetSha256, m_lastUsedSource, isExecInstaller);
    if (!verifyRes.ok) {
#ifdef Q_OS_WIN
        readLock.closeNow();
#endif
        if (verifyRes.tampered) {
            QFile::remove(targetPath);
        }
        m_downloadedFilePath.clear();
        if (verifyRes.redirectToReleasePage) {
            m_status = m_updateAvailable ? QStringLiteral("available") : QStringLiteral("idle");
            m_errorMessage = verifyRes.errorMessage;
            emit stateChanged();
            openReleasePage();
            showToast(verifyRes.errorMessage, QStringLiteral("warn"));
            return;
        }
        m_status = QStringLiteral("error");
        m_errorMessage = verifyRes.errorMessage;
        emit stateChanged();
        showToast(verifyRes.errorMessage, QStringLiteral("error"));
        return;
    }

    if (isExecInstaller) {
        bool started = false;
        if (isExe) {
            started = QProcess::startDetached(targetPath, QStringList{});
        } else {
#ifdef Q_OS_WIN
            readLock.closeNow();
#endif
            started = QDesktopServices::openUrl(QUrl::fromLocalFile(targetPath));
        }
#ifdef Q_OS_WIN
        readLock.closeNow();
#endif
        if (started) {
            showToast(tr("正在启动安装程序并退出 MiaoPic…"), QStringLiteral("info"));
            if (m_shell != nullptr) {
                QTimer::singleShot(180, m_shell, &AppShellController::quitApplication);
            }
        } else {
            QDesktopServices::openUrl(QUrl::fromLocalFile(QFileInfo(targetPath).absolutePath()));
            showToast(tr("无法直接启动安装程序，已打开所在目录"), QStringLiteral("warn"));
        }
        return;
    }

#ifdef Q_OS_WIN
    readLock.closeNow();
#endif
    QDesktopServices::openUrl(QUrl::fromLocalFile(QFileInfo(targetPath).absolutePath()));
    showToast(tr("已打开更新包所在目录，请解压替换"), QStringLiteral("info"));
}

void UpdateController::openReleasePage() const {
    QDesktopServices::openUrl(QUrl(releaseUrl()));
}

void UpdateController::openRepoUrl() const {
    QDesktopServices::openUrl(QUrl(repoUrl()));
}

void UpdateController::openReleasesUrl() const {
    QDesktopServices::openUrl(QUrl(releasesUrl()));
}

void UpdateController::openIssuesUrl() const {
    QDesktopServices::openUrl(QUrl(issuesUrl()));
}

void UpdateController::openLicenseFile() const {
    const QString local = findLocalDocFile({QStringLiteral("LICENSE"), QStringLiteral("COPYING")});
    if (!local.isEmpty()) {
        QDesktopServices::openUrl(QUrl::fromLocalFile(local));
        return;
    }
    QDesktopServices::openUrl(QUrl(licenseUrl()));
}

void UpdateController::openThirdPartyNotices() const {
    const QString local = findLocalDocFile(
        {QStringLiteral("THIRD_PARTY_NOTICES.md"), QStringLiteral("v3/THIRD_PARTY_NOTICES.md")});
    if (!local.isEmpty()) {
        QDesktopServices::openUrl(QUrl::fromLocalFile(local));
        return;
    }
    QDesktopServices::openUrl(
        QUrl(QStringLiteral("https://github.com/josephxie1/MiaoPic/blob/main/THIRD_PARTY_NOTICES.md")));
}

void UpdateController::copyDiagnostics() const {
    if (m_shell == nullptr) return;
    const QString summary =
        //: 「关于」页「复制诊断信息」写入剪贴板的多行文本，用户通常会把它粘贴到问题反馈里
        tr("MiaoPic v%1\nFFI 引擎: v%2\n运行环境: %3\n系统版本: %4\n开源协议: %5\n仓库地址: %6")
            .arg(appVersion(), ffiVersion(), platformSummary(), QSysInfo::prettyProductName(),
                 licenseName(), repoUrl());
    m_shell->copyText(summary, tr("已复制软件版本与环境信息"));
}

void UpdateController::onFfiEvent(const char* eventType, const char* payloadJson,
                                  void* userData) noexcept {
    try {
        if (eventType == nullptr || payloadJson == nullptr || userData == nullptr) return;
        const QString ev = QString::fromUtf8(eventType);
        const QByteArray payload(payloadJson);
        SafeEventHandle::postToGui<UpdateController>(
            userData, [ev, payload](UpdateController* self) {
                if (!self->m_shuttingDown) {
                    self->handleProgressEvent(ev, payload);
                }
            });
    } catch (...) {
        // 严禁 C++ 异常跨越 extern "C" 回调边界传播至 Rust 工作线程
    }
}

void UpdateController::handleProgressEvent(const QString& eventType, const QByteArray& payloadUtf8) {
    if (eventType != QStringLiteral("update.download_progress") || !m_downloading) return;
    const QJsonObject obj = JsonUtil::parseObject(payloadUtf8);
    m_downloadedBytes = obj.value(QStringLiteral("downloadedBytes")).toInteger(m_downloadedBytes);
    const qint64 total = obj.value(QStringLiteral("totalBytes")).toInteger(0);
    if (total > 0) {
        m_downloadTotalBytes = total;
    }
    emit progressChanged();
}

void UpdateController::loadState() {
    const QJsonObject obj = JsonStore::readObject(m_configFilePath);
    if (obj.isEmpty()) return;
    m_autoCheckEnabled = obj.value(QStringLiteral("autoCheckEnabled")).toBool(true);
    const QString src = obj.value(QStringLiteral("updateSource")).toString().trimmed().toLower();
    m_updateSource = (src == QStringLiteral("mirror") || src == QStringLiteral("official"))
                         ? src
                         : QStringLiteral("auto");
    m_lastCheckMs = obj.value(QStringLiteral("lastCheckMs")).toInteger(0);
    m_lastAutoCheckDate = obj.value(QStringLiteral("lastAutoCheckDate")).toString().trimmed();
    if (m_lastAutoCheckDate.isEmpty() && m_lastCheckMs > 0) {
        m_lastAutoCheckDate =
            QDateTime::fromMSecsSinceEpoch(m_lastCheckMs).toLocalTime().date().toString(Qt::ISODate);
    }
}

void UpdateController::saveState() const {
    if (m_configFilePath.isEmpty()) return;
    JsonStore::writeAtomicJson(
        m_configFilePath,
        QJsonObject{
            {QStringLiteral("autoCheckEnabled"), m_autoCheckEnabled},
            {QStringLiteral("updateSource"), m_updateSource},
            {QStringLiteral("lastCheckMs"), m_lastCheckMs},
            {QStringLiteral("lastAutoCheckDate"), m_lastAutoCheckDate},
        });
}

QString UpdateController::findLocalDocFile(const QStringList& relativeCandidates) const {
    QDir probe(QCoreApplication::applicationDirPath());
    for (int depth = 0; depth < 7; ++depth) {
        for (const QString& rel : relativeCandidates) {
            const QString cand = probe.filePath(rel);
            if (QFileInfo::exists(cand) && QFileInfo(cand).isFile()) {
                return cand;
            }
        }
        if (!probe.cdUp()) break;
    }
    return {};
}

void UpdateController::showToast(const QString& text, const QString& tone) const {
    if (m_shell != nullptr && !text.isEmpty()) {
        m_shell->showToast(text, tone);
    }
}

QString UpdateController::formatPublishedDate(const QString& isoStr) {
    const QString trimmed = isoStr.trimmed();
    if (trimmed.isEmpty()) return QString();
    const QDateTime dt = QDateTime::fromString(trimmed, Qt::ISODate);
    if (!dt.isValid()) return trimmed.left(10);
    return dt.toLocalTime().toString(QStringLiteral("yyyy-MM-dd"));
}

}  // namespace miaopic
