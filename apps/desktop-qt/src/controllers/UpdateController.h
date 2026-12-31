#pragma once

#include <QDateTime>
#include <QObject>
#include <QQmlEngine>
#include <QString>
#include <QTimer>

#include "bridge/SafeCallbackRegistry.h"
#include "controllers/ControllerCommon.h"

namespace miaopic {

class AppShellController;
class EngineController;

/// 软件关于信息与 GitHub Releases 自动/手动更新控制器（QML 单例）。
///
/// 负责：
/// - 暴露统一应用版本、核心引擎版本、Qt 版本、GitHub 链接与 GPL-3.0 开源协议入口；
/// - 持久化自动检查更新开关与上次检查时间（`update-state.json`）；
/// - 启动期低侵入延时静默检查更新，以及「关于」页手动检查、流式下载安装包与一键启动安装。
class UpdateController : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(QString appVersion READ appVersion CONSTANT)
    Q_PROPERTY(QString ffiVersion READ ffiVersion CONSTANT)
    Q_PROPERTY(QString qtVersion READ qtVersion CONSTANT)
    Q_PROPERTY(QString platformSummary READ platformSummary CONSTANT)
    Q_PROPERTY(QString repoUrl READ repoUrl CONSTANT)
    Q_PROPERTY(QString releasesUrl READ releasesUrl CONSTANT)
    Q_PROPERTY(QString issuesUrl READ issuesUrl CONSTANT)
    Q_PROPERTY(QString licenseName READ licenseName CONSTANT)
    Q_PROPERTY(QString licenseUrl READ licenseUrl CONSTANT)

    Q_PROPERTY(bool autoCheckEnabled READ autoCheckEnabled WRITE setAutoCheckEnabled NOTIFY autoCheckEnabledChanged)
    Q_PROPERTY(QString updateSource READ updateSource WRITE setUpdateSource NOTIFY updateSourceChanged)
    Q_PROPERTY(QString lastUsedSource READ lastUsedSource NOTIFY stateChanged)
    Q_PROPERTY(QString status READ status NOTIFY stateChanged)
    Q_PROPERTY(bool checking READ checking NOTIFY stateChanged)
    Q_PROPERTY(bool updateAvailable READ updateAvailable NOTIFY stateChanged)
    Q_PROPERTY(bool hasRelease READ hasRelease NOTIFY stateChanged)
    Q_PROPERTY(QString latestVersion READ latestVersion NOTIFY stateChanged)
    Q_PROPERTY(QString tagName READ tagName NOTIFY stateChanged)
    Q_PROPERTY(QString releaseName READ releaseName NOTIFY stateChanged)
    Q_PROPERTY(QString releaseNotes READ releaseNotes NOTIFY stateChanged)
    Q_PROPERTY(QString releaseUrl READ releaseUrl NOTIFY stateChanged)
    Q_PROPERTY(QString publishedAt READ publishedAt NOTIFY stateChanged)
    Q_PROPERTY(QString lastCheckedLabel READ lastCheckedLabel NOTIFY stateChanged)
    Q_PROPERTY(QString errorMessage READ errorMessage NOTIFY stateChanged)

    Q_PROPERTY(QString assetName READ assetName NOTIFY stateChanged)
    Q_PROPERTY(QString assetDownloadUrl READ assetDownloadUrl NOTIFY stateChanged)
    Q_PROPERTY(qint64 assetSize READ assetSize NOTIFY stateChanged)
    Q_PROPERTY(QString assetSha256 READ assetSha256 NOTIFY stateChanged)
    Q_PROPERTY(QString assetSizeText READ assetSizeText NOTIFY stateChanged)
    Q_PROPERTY(bool assetIsInstaller READ assetIsInstaller NOTIFY stateChanged)
    Q_PROPERTY(bool downloading READ downloading NOTIFY stateChanged)
    Q_PROPERTY(double downloadProgress READ downloadProgress NOTIFY progressChanged)
    Q_PROPERTY(qint64 downloadedBytes READ downloadedBytes NOTIFY progressChanged)
    Q_PROPERTY(qint64 downloadTotalBytes READ downloadTotalBytes NOTIFY progressChanged)
    Q_PROPERTY(QString downloadProgressText READ downloadProgressText NOTIFY progressChanged)
    Q_PROPERTY(QString downloadedFilePath READ downloadedFilePath NOTIFY stateChanged)

public:
    static constexpr qint64 kAutoCheckCooldownMs = 24LL * 3600 * 1000;

    explicit UpdateController(QObject* parent);
    ~UpdateController() override;

    MIAOPIC_QML_SINGLETON(UpdateController);

    void initialize(EngineController* engineCtrl, AppShellController* shellCtrl,
                    const QString& customConfigDir = QString());
    void scheduleStartupCheck();
    void shutdown();

    void setAutoCheckEnabled(bool enabled);
    void setUpdateSource(const QString& source);
    [[nodiscard]] bool canAutoCheckToday(const QDateTime& now = QDateTime::currentDateTime()) const;
    void recordAutoCheckDateForTest(const QString& isoDate);

    Q_INVOKABLE void checkForUpdates(bool manual = true);
    Q_INVOKABLE void downloadUpdate();
    Q_INVOKABLE void cancelDownload();
    Q_INVOKABLE void installDownloadedUpdate();
    Q_INVOKABLE void openReleasePage() const;
    Q_INVOKABLE void openRepoUrl() const;
    Q_INVOKABLE void openReleasesUrl() const;
    Q_INVOKABLE void openIssuesUrl() const;
    Q_INVOKABLE void openLicenseFile() const;
    Q_INVOKABLE void openThirdPartyNotices() const;
    Q_INVOKABLE void copyDiagnostics() const;

    [[nodiscard]] QString appVersion() const;
    [[nodiscard]] QString ffiVersion() const;
    [[nodiscard]] QString qtVersion() const;
    [[nodiscard]] QString platformSummary() const;
    [[nodiscard]] QString repoUrl() const { return QStringLiteral("https://github.com/josephxie1/MiaoPic"); }
    [[nodiscard]] QString releasesUrl() const { return QStringLiteral("https://github.com/josephxie1/MiaoPic/releases"); }
    [[nodiscard]] QString issuesUrl() const { return QStringLiteral("https://github.com/josephxie1/MiaoPic/issues"); }
    [[nodiscard]] QString licenseName() const { return QStringLiteral("GNU General Public License v3.0 (GPL-3.0)"); }
    [[nodiscard]] QString licenseUrl() const { return QStringLiteral("https://github.com/josephxie1/MiaoPic/blob/main/LICENSE"); }

    [[nodiscard]] bool autoCheckEnabled() const noexcept { return m_autoCheckEnabled; }
    [[nodiscard]] QString updateSource() const { return m_updateSource; }
    [[nodiscard]] QString lastUsedSource() const { return m_lastUsedSource; }
    [[nodiscard]] QString status() const { return m_status; }
    [[nodiscard]] bool checking() const noexcept { return m_checking; }
    [[nodiscard]] bool updateAvailable() const noexcept { return m_updateAvailable; }
    [[nodiscard]] bool hasRelease() const noexcept { return m_hasRelease; }
    [[nodiscard]] QString latestVersion() const { return m_latestVersion; }
    [[nodiscard]] QString tagName() const { return m_tagName; }
    [[nodiscard]] QString releaseName() const { return m_releaseName; }
    [[nodiscard]] QString releaseNotes() const { return m_releaseNotes; }
    [[nodiscard]] QString releaseUrl() const { return m_releaseUrl.isEmpty() ? releasesUrl() : m_releaseUrl; }
    [[nodiscard]] QString publishedAt() const { return m_publishedAt; }
    [[nodiscard]] QString lastCheckedLabel() const;
    [[nodiscard]] QString errorMessage() const { return m_errorMessage; }

    [[nodiscard]] QString assetName() const { return m_assetName; }
    [[nodiscard]] QString assetDownloadUrl() const { return m_assetDownloadUrl; }
    [[nodiscard]] qint64 assetSize() const noexcept { return m_assetSize; }
    [[nodiscard]] QString assetSha256() const { return m_assetSha256; }
    [[nodiscard]] QString assetSizeText() const;
    [[nodiscard]] bool assetIsInstaller() const noexcept { return m_assetIsInstaller; }
    [[nodiscard]] bool downloading() const noexcept { return m_downloading; }
    [[nodiscard]] double downloadProgress() const noexcept;
    [[nodiscard]] qint64 downloadedBytes() const noexcept { return m_downloadedBytes; }
    [[nodiscard]] qint64 downloadTotalBytes() const noexcept { return m_downloadTotalBytes; }
    [[nodiscard]] QString downloadProgressText() const;
    [[nodiscard]] QString downloadedFilePath() const { return m_downloadedFilePath; }

signals:
    void autoCheckEnabledChanged();
    void updateSourceChanged();
    void stateChanged();
    void progressChanged();

private:
    static void onFfiEvent(const char* eventType, const char* payloadJson, void* userData) noexcept;
    void handleProgressEvent(const QString& eventType, const QByteArray& payloadUtf8);
    void loadState();
    void saveState() const;
    QString findLocalDocFile(const QStringList& relativeCandidates) const;
    void showToast(const QString& text, const QString& tone = QStringLiteral("info")) const;
    static QString formatPublishedDate(const QString& isoStr);

    EngineController* m_engine = nullptr;
    AppShellController* m_shell = nullptr;
    SafeEventHandle m_progressEventHandle;
    QString m_configFilePath;
    QTimer m_startupTimer;
    bool m_shuttingDown = false;

    bool m_autoCheckEnabled = true;
    QString m_updateSource = QStringLiteral("auto");
    QString m_lastAutoCheckDate;
    qint64 m_lastCheckMs = 0;

    QString m_status = QStringLiteral("idle");
    QString m_lastUsedSource;
    bool m_checking = false;
    bool m_updateAvailable = false;
    bool m_hasRelease = false;
    QString m_latestVersion;
    QString m_tagName;
    QString m_releaseName;
    QString m_releaseNotes;
    QString m_releaseUrl;
    QString m_publishedAt;
    QString m_errorMessage;

    QString m_assetName;
    QString m_assetDownloadUrl;
    qint64 m_assetSize = 0;
    QString m_assetSha256;
    bool m_assetIsInstaller = false;

    bool m_downloading = false;
    bool m_cancelRequested = false;
    qint64 m_downloadedBytes = 0;
    qint64 m_downloadTotalBytes = 0;
    QString m_downloadedFilePath;
};

}  // namespace miaopic
