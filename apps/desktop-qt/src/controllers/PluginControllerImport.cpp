#include "controllers/PluginController.h"

#include <QDesktopServices>
#include <QDir>
#include <QJsonObject>
#include <QUrl>

#include "controllers/EngineController.h"
#include "controllers/LibraryController.h"
#include "miaopic_ffi.h"

namespace miaopic {

void PluginController::openUserPluginsDir() {
    if (m_userPluginsDir.isEmpty()) return;
    QDir().mkpath(m_userPluginsDir);
    QDesktopServices::openUrl(QUrl::fromLocalFile(m_userPluginsDir));
}

void PluginController::inspectPluginSource(const QString& pathOrUrl) {
    if (m_engine == nullptr || !m_engine->ready()) return;
    const QString localPath = AppPaths::toCleanLocalPath(pathOrUrl);
    if (localPath.isEmpty()) {
        emit pluginInspectCompleted(false, {}, tr("请选择有效的插件包或插件目录"));
        return;
    }

    QJsonObject req = baseRootsPayload();
    req.insert(QStringLiteral("sourcePath"), localPath);
    req.insert(QStringLiteral("userPluginsDir"), m_userPluginsDir);

    FfiAsync::dispatchOrFail(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_plugin_inspect_source_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) {
                emit pluginInspectCompleted(false, {}, res.message);
                showToast(res.message, QStringLiteral("error"));
                return;
            }
            emit pluginInspectCompleted(true, JsonUtil::parseObject(res.payloadJsonUtf8).toVariantMap(),
                                        {});
        },
        [this](const FfiCallResult& sub) { emit pluginInspectCompleted(false, {}, sub.message); },
        JsonUtil::toCompact(req).constData());
}

void PluginController::importPlugin(const QString& pathOrUrl, bool overwrite) {
    if (m_engine == nullptr || !m_engine->ready()) return;
    const QString localPath = AppPaths::toCleanLocalPath(pathOrUrl);
    if (localPath.isEmpty()) {
        emit pluginImportCompleted(false, {}, tr("请选择有效的插件包或插件目录"));
        return;
    }
    if (m_userPluginsDir.isEmpty()) {
        emit pluginImportCompleted(false, {}, tr("无法确定用户插件安装目录"));
        return;
    }

    adjustImportOps(+1);
    QJsonObject req = baseRootsPayload();
    req.insert(QStringLiteral("sourcePath"), localPath);
    req.insert(QStringLiteral("userPluginsDir"), m_userPluginsDir);
    req.insert(QStringLiteral("overwrite"), overwrite);

    FfiAsync::dispatchOrFail(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_plugin_import_async,
        [this](const FfiCallResult& res) {
            adjustImportOps(-1);
            if (!res.isOk()) {
                showToast(res.message, QStringLiteral("error"));
                emit pluginImportCompleted(false, {}, res.message);
                return;
            }
            const QVariantMap report = JsonUtil::parseObject(res.payloadJsonUtf8).toVariantMap();
            const QString pid = report.value(QStringLiteral("pluginId")).toString();
            const QString name = report.value(QStringLiteral("name")).toString();
            const QString ver = report.value(QStringLiteral("version")).toString();
            const bool replaced = report.value(QStringLiteral("replaced")).toBool();
            const QString prevVer = report.value(QStringLiteral("previousVersion")).toString();
            const bool resolved = report.value(QStringLiteral("entryResolved")).toBool();

            if (!pid.isEmpty() && m_disabledIds.remove(pid)) saveDisabledIds();
            if (!m_userDirs.contains(m_userPluginsDir)) m_userDirs.append(m_userPluginsDir);

            QString toast;
            if (replaced && !prevVer.isEmpty()) {
                toast = tr("已更新插件：%1（v%2 → v%3）").arg(name, prevVer, ver);
            } else if (replaced) {
                toast = tr("已覆盖导入插件：%1（v%2）").arg(name, ver);
            } else {
                toast = tr("已导入插件：%1（v%2）").arg(name, ver);
            }
            if (!resolved) {
                if (const QString warn = report.value(QStringLiteral("entryError")).toString();
                    !warn.isEmpty()) {
                    //: 接在「已导入插件：…」这类提示后面，%1 是插件入口文件的问题说明
                    toast += tr(" · 注意：%1").arg(warn);
                }
            }
            showToast(toast, resolved ? QStringLiteral("success") : QStringLiteral("warning"));
            refreshPluginsInternal(false);
            emit pluginImportCompleted(true, report, {});
        },
        [this](const FfiCallResult& sub) {
            adjustImportOps(-1);
            emit pluginImportCompleted(false, {}, sub.message);
        },
        JsonUtil::toCompact(req).constData());
}

void PluginController::uninstallPlugin(const QString& pluginId, bool cleanupData) {
    if (m_engine == nullptr || !m_engine->ready() || pluginId.isEmpty() ||
        m_userPluginsDir.isEmpty()) {
        return;
    }
    if (cleanupData && m_library != nullptr && m_library->readOnly()) {
        const QString msg = tr("当前素材库处于只读模式，禁止卸载并清理库内插件数据");
        showToast(msg, QStringLiteral("error"));
        emit pluginUninstallCompleted(pluginId, false, msg);
        return;
    }

    const uint64_t epoch = m_library != nullptr ? m_library->libraryEpoch() : 0;
    adjustUninstallOps(+1);
    const QJsonObject req{
        {QStringLiteral("pluginId"), pluginId},
        {QStringLiteral("userPluginsDir"), m_userPluginsDir},
        {QStringLiteral("cleanupData"), cleanupData},
    };
    FfiAsync::dispatchOrFail(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_plugin_uninstall_async,
        [this, epoch, pluginId](const FfiCallResult& res) {
            adjustUninstallOps(-1);
            if (!res.isOk()) {
                showToast(res.message, QStringLiteral("error"));
                emit pluginUninstallCompleted(pluginId, false, res.message);
                return;
            }
            if (m_disabledIds.remove(pluginId)) saveDisabledIds();
            const QString msg = tr("已卸载插件：%1").arg(pluginId);
            showToast(msg, QStringLiteral("success"));
            refreshPluginsInternal(false);
            if ((m_library == nullptr || m_library->libraryEpoch() == epoch) &&
                !m_metaAssetId.isEmpty()) {
                loadAssetMeta(m_metaAssetId);
            }
            emit pluginUninstallCompleted(pluginId, true, msg);
        },
        [this, pluginId](const FfiCallResult& sub) {
            adjustUninstallOps(-1);
            emit pluginUninstallCompleted(pluginId, false, sub.message);
        },
        FfiAsync::cStrOrNull(currentDbPath().toUtf8()), JsonUtil::toCompact(req).constData());
}

void PluginController::savePluginSettings(const QString& pluginId, const QVariantMap& settings) {
    if (m_engine == nullptr || !m_engine->ready() || pluginId.isEmpty()) return;
    if (m_library != nullptr && m_library->readOnly()) {
        showToast(tr("当前素材库处于只读模式，禁止保存插件设置"),
                  QStringLiteral("error"));
        return;
    }
    const QString dbPath = currentDbPath();
    if (dbPath.isEmpty()) {
        showToast(tr("请先打开素材库再保存插件设置"), QStringLiteral("warning"));
        return;
    }

    const uint64_t epoch = m_library != nullptr ? m_library->libraryEpoch() : 0;
    const QJsonObject req{
        {QStringLiteral("pluginId"), pluginId},
        {QStringLiteral("settings"), QJsonObject::fromVariantMap(settings)},
    };
    FfiAsync::dispatchOrFail(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_plugin_save_settings_async,
        [this, epoch, pluginId](const FfiCallResult& res) {
            if (m_library != nullptr && m_library->libraryEpoch() != epoch) return;
            if (!res.isOk()) {
                showToast(res.message, QStringLiteral("error"));
                return;
            }
            showToast(tr("已保存插件设置：%1").arg(pluginId),
                      QStringLiteral("success"));
            refreshPluginsInternal(false);
        },
        [](const FfiCallResult&) {},
        dbPath.toUtf8().constData(), JsonUtil::toCompact(req).constData());
}

}  // namespace miaopic
