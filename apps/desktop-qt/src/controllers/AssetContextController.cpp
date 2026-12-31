#include "controllers/AssetContextController.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonObject>
#include <QProcess>
#include <QVector>

#include "controllers/AppShellController.h"
#include "controllers/BoardController.h"
#include "controllers/EngineController.h"
#include "controllers/LibraryController.h"
#include "controllers/OrganizeController.h"
#include "providers/MediaRegistry.h"

namespace miaopic {

namespace {

struct ExportAssetItem {
    QString srcPath;
    QString desiredFileName;
};

struct ExportResult {
    int exported = 0;
    int failed = 0;
    QStringList names;
};

QVariantList scanDefaultEditorsOnWorker() {
    QVariantList found;
#ifdef Q_OS_WIN
    const QString pf = qEnvironmentVariable("ProgramFiles", QStringLiteral("C:/Program Files"));
    const QDir adobeDir(pf + QStringLiteral("/Adobe"));
    if (adobeDir.exists()) {
        const QStringList psDirs = adobeDir.entryList(
            {QStringLiteral("Adobe Photoshop*")}, QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
        for (auto it = psDirs.crbegin(); it != psDirs.crend(); ++it) {
            const QString exe = adobeDir.filePath(*it + QStringLiteral("/Photoshop.exe"));
            if (QFileInfo::exists(exe)) {
                found.append(QVariantMap{{QStringLiteral("name"), QStringLiteral("Adobe Photoshop")},
                                         {QStringLiteral("path"), QDir::cleanPath(exe)}});
                break;
            }
        }
    }
    const QList<QPair<QString, QString>> candidates = {
        {QStringLiteral("Paint.NET"), pf + QStringLiteral("/paint.net/paintdotnet.exe")},
        {QStringLiteral("Krita"), pf + QStringLiteral("/Krita (x64)/bin/krita.exe")},
        {QStringLiteral("Affinity Photo 2"), pf + QStringLiteral("/Affinity/Photo 2/Photo.exe")},
    };
    for (const auto& pair : candidates) {
        if (QFileInfo::exists(pair.second)) {
            found.append(QVariantMap{{QStringLiteral("name"), pair.first},
                                     {QStringLiteral("path"), QDir::cleanPath(pair.second)}});
        }
    }
#endif
    return found;
}

}  // namespace

AssetContextController::AssetContextController(QObject* parent) : QObject(parent) {}

void AssetContextController::initialize(EngineController* engineCtrl,
                                        LibraryController* libraryCtrl,
                                        OrganizeController* organizeCtrl,
                                        BoardController* boardCtrl, MediaRegistry* mediaRegistry,
                                        QThreadPool* workerPool, AppShellController* shellCtrl,
                                        const QString& customConfigDir) {
    m_engine = engineCtrl;
    m_library = libraryCtrl;
    m_organize = organizeCtrl;
    m_board = boardCtrl;
    m_mediaRegistry = mediaRegistry;
    m_pool = workerPool;
    m_shell = shellCtrl;
    m_configFilePath = AppPaths::resolveConfigFile(
        customConfigDir, QStringLiteral("config.json"), QStringLiteral("config.json"),
        QStringLiteral(".app-config"), true);
    m_aiConfigDir =
        QFileInfo(AppPaths::resolveConfigFile(customConfigDir, QStringLiteral("ai-providers.json"),
                                              QStringLiteral("ai-providers.json")))
            .absolutePath();
    if (m_library != nullptr) {
        connect(m_library, &LibraryController::libraryAboutToSwitch, this,
                &AssetContextController::disconnectPendingBoardSend);
    }
    loadExternalEditors();
}

void AssetContextController::loadExternalEditors() {
    const uint64_t seq = ++m_editorsSeq;
    QVariantList list;
    const QJsonArray arr =
        JsonStore::readObject(m_configFilePath).value(QStringLiteral("externalEditors")).toArray();
    for (const QJsonValue& v : arr) {
        if (!v.isObject()) continue;
        const QJsonObject o = v.toObject();
        const QString path = normalizePathOrUrl(o.value(QStringLiteral("path")).toString());
        if (path.isEmpty()) continue;
        const QString name = o.value(QStringLiteral("name")).toString().trimmed();
        list.append(QVariantMap{
            {QStringLiteral("name"), name.isEmpty() ? QFileInfo(path).completeBaseName() : name},
            {QStringLiteral("path"), path},
        });
    }
    if (!list.isEmpty()) {
        m_externalEditors = std::move(list);
        emit externalEditorsChanged();
        return;
    }
    m_externalEditors.clear();
    emit externalEditorsChanged();

    // 冷启动无自定义外部编辑器配置时，将 Program Files 磁盘探测下沉至后台线程池
    UiAsync::runOnPool(
        m_pool, this, []() { return scanDefaultEditorsOnWorker(); },
        [this, seq](QVariantList detected) {
            if (seq != m_editorsSeq || detected.isEmpty()) return;
            m_externalEditors = std::move(detected);
            emit externalEditorsChanged();
        });
}

void AssetContextController::saveExternalEditors() const {
    if (m_configFilePath.isEmpty()) return;
    QJsonObject root = JsonStore::readObject(m_configFilePath);
    QJsonArray arr;
    for (const QVariant& v : m_externalEditors) {
        const QVariantMap m = v.toMap();
        arr.append(QJsonObject{
            {QStringLiteral("name"), m.value(QStringLiteral("name")).toString()},
            {QStringLiteral("path"), m.value(QStringLiteral("path")).toString()},
        });
    }
    root.insert(QStringLiteral("externalEditors"), arr);
    JsonStore::writeAtomicJson(m_configFilePath, root);
}

void AssetContextController::addExternalEditor(const QString& name, const QString& exePathOrUrl) {
    const QString path = normalizePathOrUrl(exePathOrUrl);
    if (path.isEmpty() || !QFileInfo::exists(path)) {
        showToast(tr("所选应用程序路径无效"), QStringLiteral("error"));
        return;
    }
    ++m_editorsSeq;
    const QString label =
        name.trimmed().isEmpty() ? QFileInfo(path).completeBaseName() : name.trimmed();
    m_externalEditors.removeIf([&](const QVariant& v) {
        return v.toMap().value(QStringLiteral("path")).toString().compare(path, Qt::CaseInsensitive) == 0;
    });
    m_externalEditors.prepend(QVariantMap{{QStringLiteral("name"), label}, {QStringLiteral("path"), path}});
    saveExternalEditors();
    emit externalEditorsChanged();
}

void AssetContextController::removeExternalEditor(const QString& editorPath) {
    const QString norm = normalizePathOrUrl(editorPath);
    if (norm.isEmpty()) return;
    if (m_externalEditors.removeIf([&](const QVariant& v) {
            return v.toMap().value(QStringLiteral("path")).toString().compare(norm, Qt::CaseInsensitive) == 0;
        }) == 0) {
        return;
    }
    ++m_editorsSeq;
    saveExternalEditors();
    emit externalEditorsChanged();
}

QString AssetContextController::resolveOnlineAssetPath(const QString& assetId) {
    if (m_library == nullptr || assetId.isEmpty()) return {};
    const QVariantMap meta = m_library->assetById(assetId);
    const QString absPath = meta.value(QStringLiteral("absPath")).toString();
    if (meta.value(QStringLiteral("isOffline")).toBool() || !QFileInfo::exists(absPath)) {
        showToast(tr("原图不可访问或所在卷已离线"), QStringLiteral("error"));
        return {};
    }
    return absPath;
}

void AssetContextController::openWithEditor(const QString& assetId, const QString& editorPath) {
    if (editorPath.isEmpty()) return;
    const QString absPath = resolveOnlineAssetPath(assetId);
    if (absPath.isEmpty()) return;
    const QString cleanExe = normalizePathOrUrl(editorPath);
    if (!QProcess::startDetached(cleanExe, {QDir::toNativeSeparators(absPath)})) {
        showToast(tr("无法启动外部程序：") + QFileInfo(cleanExe).fileName(),
                  QStringLiteral("error"));
    }
}

void AssetContextController::openWithSystemPicker(const QString& assetId) {
    const QString absPath = resolveOnlineAssetPath(assetId);
    if (absPath.isEmpty()) return;
#ifdef Q_OS_WIN
    QProcess::startDetached(
        QStringLiteral("rundll32.exe"),
        {QStringLiteral("shell32.dll,OpenAs_RunDLL"), QDir::toNativeSeparators(absPath)});
#endif
}

void AssetContextController::exportAssetsToDir(const QStringList& assetIds,
                                               const QString& destDirOrUrl) {
    if (m_library == nullptr || assetIds.isEmpty()) return;
    const QString destDir = normalizePathOrUrl(destDirOrUrl);
    if (destDir.isEmpty()) return;

    QVector<ExportAssetItem> items;
    items.reserve(assetIds.size());
    for (const QString& aid : assetIds) {
        const QVariantMap m = m_library->assetById(aid);
        if (m.value(QStringLiteral("isOffline")).toBool()) continue;
        const QString p = m.value(QStringLiteral("absPath")).toString();
        if (p.isEmpty()) continue;
        const QFileInfo fi(p);
        const QString fallbackExt = !fi.suffix().isEmpty()
                                        ? fi.suffix()
                                        : m.value(QStringLiteral("ext")).toString().toLower();
        items.append({p, AppPaths::sanitizeFileName(m.value(QStringLiteral("fileName")).toString(),
                                                    fallbackExt, fi.fileName(), true)});
    }
    if (items.isEmpty()) {
        showToast(tr("所选素材均处于离线状态，无法导出"), QStringLiteral("error"));
        return;
    }
    setBusy(true);
    UiAsync::runOnPool(
        m_pool, this,
        [items = std::move(items), destDir]() {
            QDir dir(destDir);
            dir.mkpath(QStringLiteral("."));
            ExportResult r;
            r.names.reserve(items.size());
            for (const ExportAssetItem& item : items) {
                const QFileInfo fi(item.srcPath);
                if (!fi.isFile()) {
                    ++r.failed;
                    continue;
                }
                const QString desired =
                    item.desiredFileName.isEmpty() ? fi.fileName() : item.desiredFileName;
                const qsizetype dot = desired.lastIndexOf(u'.');
                const QString stem = dot > 0 ? desired.left(dot) : desired;
                const QString extWithDot = dot > 0 ? desired.mid(dot) : QString();

                QString target = dir.filePath(desired);
                for (int s = 1; QFileInfo::exists(target); ++s) {
                    target = dir.filePath(QStringLiteral("%1 (%2)%3").arg(stem).arg(s).arg(extWithDot));
                }
                if (QFile::copy(item.srcPath, target)) {
                    ++r.exported;
                    r.names.append(QFileInfo(target).fileName());
                } else {
                    ++r.failed;
                }
            }
            return r;
        },
        [this, destDir](ExportResult r) {
            onExportTaskFinished(r.exported, r.failed, destDir, r.names);
        });
}

void AssetContextController::onExportTaskFinished(int exported, int failed, const QString& destDir,
                                                  const QStringList& exportedNames) {
    setBusy(false);
    if (exported > 0) {
        const QString firstName = exportedNames.isEmpty() ? QString() : exportedNames.first();
        showDockNotice(AppPaths::formatExportSuccessNotice(exported, failed, firstName));
    } else {
        showToast(tr("导出图片失败（%n 张）", nullptr, failed), QStringLiteral("error"));
    }
    emit exportCompleted(exported, failed, destDir);
}

QString AssetContextController::currentDbPath() const {
    return m_library != nullptr ? m_library->currentDbPath() : QString();
}

QString AssetContextController::currentCacheRoot() const {
    if (m_mediaRegistry != nullptr && !m_mediaRegistry->cacheRoot().isEmpty()) {
        return m_mediaRegistry->cacheRoot();
    }
    const QString dbPath = currentDbPath();
    return dbPath.isEmpty() ? QString()
                            : QDir(QFileInfo(dbPath).absolutePath()).filePath(QStringLiteral(".cache"));
}

void AssetContextController::disconnectPendingBoardSend() {
    QObject::disconnect(m_pendingBoardSendConn);
    QObject::disconnect(m_pendingBoardFailConn);
}

void AssetContextController::setBusy(bool value) {
    const bool wasBusy = (m_busyCount > 0);
    if (value) {
        ++m_busyCount;
    } else if (m_busyCount > 0) {
        --m_busyCount;
    }
    if ((m_busyCount > 0) != wasBusy) emit busyChanged();
}

void AssetContextController::showToast(const QString& msg, const QString& tone) {
    if (m_shell != nullptr && !msg.isEmpty()) m_shell->showToast(msg, tone);
}

void AssetContextController::showDockNotice(const QString& msg) {
    if (m_shell != nullptr && !msg.isEmpty()) m_shell->showDockNotice(msg);
}

}  // namespace miaopic
