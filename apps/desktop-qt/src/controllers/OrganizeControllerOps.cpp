#include "controllers/OrganizeController.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonObject>
#include <QSet>
#include <QStandardPaths>

#include "controllers/AppShellController.h"
#include "controllers/EngineController.h"
#include "controllers/LibraryController.h"
#include "miaopic_ffi.h"

namespace miaopic {

void OrganizeController::createFolder(const QString& parentId, const QString& name,
                                      const QString& afterFolderId, bool prepend) {
    const QString trimmed = name.trimmed();
    if (trimmed.isEmpty() || !ensureWritable(QStringLiteral("createFolder"))) return;
    const QString cleanParent = parentId.trimmed();
    const QString cleanAfter = prepend ? QString() : afterFolderId.trimmed();
    const QByteArray parentUtf8 = cleanParent.toUtf8();
    const QByteArray nameUtf8 = trimmed.toUtf8();
    const QByteArray afterUtf8 = cleanAfter.toUtf8();
    dispatchOrg(
        miaopic_folder_create_at_async, QStringLiteral("createFolder"),
        tr("新建文件夹失败："), false,
        [this, trimmed, cleanParent](const QJsonObject&) {
            if (!cleanParent.isEmpty() && m_libraryCtrl != nullptr) {
                m_libraryCtrl->expandFolderPath(cleanParent);
            }
            completeMutation(QStringLiteral("createFolder"),
                             tr("已创建文件夹「%1」").arg(trimmed), false);
        },
        FfiAsync::cStrOrNull(parentUtf8), nameUtf8.constData(), FfiAsync::cStrOrNull(afterUtf8),
        prepend ? 1 : 0);
}

void OrganizeController::renameFolder(const QString& folderId, const QString& newName) {
    const QString trimmed = newName.trimmed();
    if (folderId.isEmpty() || trimmed.isEmpty() || !ensureWritable(QStringLiteral("renameFolder"))) {
        return;
    }
    dispatchOrg(
        miaopic_folder_rename_async, QStringLiteral("renameFolder"),
        tr("重命名文件夹失败："), false,
        [this](const QJsonObject&) {
            completeMutation(QStringLiteral("renameFolder"), tr("已重命名文件夹"), true);
        },
        folderId.toUtf8().constData(), trimmed.toUtf8().constData());
}

void OrganizeController::moveFolder(const QString& folderId, const QString& newParentId) {
    const QString fid = folderId.trimmed();
    const QString targetParent = newParentId.trimmed();
    if (fid.isEmpty() || !ensureWritable(QStringLiteral("moveFolder"))) return;
    const QByteArray parentUtf8 = targetParent.toUtf8();
    dispatchOrg(
        miaopic_folder_move_async, QStringLiteral("moveFolder"),
        tr("移动文件夹失败："), false,
        [this, targetParent](const QJsonObject&) {
            QString toastMsg = tr("已将文件夹移至根层级");
            if (!targetParent.isEmpty()) {
                QString targetName;
                if (m_libraryCtrl != nullptr) {
                    targetName = m_libraryCtrl->folderNameById(targetParent);
                    m_libraryCtrl->expandFolderPath(targetParent);
                    m_libraryCtrl->recordRecentFolder(targetParent);
                }
                toastMsg = targetName.isEmpty()
                               ? tr("已移动文件夹")
                               : tr("已移动到「%1」").arg(targetName);
            }
            completeMutation(QStringLiteral("moveFolder"), toastMsg, true);
        },
        fid.toUtf8().constData(), FfiAsync::cStrOrNull(parentUtf8));
}

void OrganizeController::reorderFolder(const QString& folderId, const QString& beforeFolderId) {
    const QString fid = folderId.trimmed();
    const QString bid = beforeFolderId.trimmed();
    if (fid.isEmpty() || fid == bid || !ensureWritable(QStringLiteral("reorderFolder"))) return;
    const bool optimisticallyMoved =
        m_libraryCtrl != nullptr && m_libraryCtrl->optimisticReorderFolder(fid, bid);
    const QByteArray fidUtf8 = fid.toUtf8();
    const QByteArray beforeUtf8 = bid.toUtf8();
    const uint64_t epoch = currentEpoch();
    FfiAsync::dispatchOrFail(
        engineHandle(), dispatcher(), this, miaopic_folder_reorder_async,
        [this, epoch, optimisticallyMoved](const FfiCallResult& res) {
            if (!isEpochCurrent(epoch)) return;
            if (!res.isOk()) {
                if (optimisticallyMoved) refreshAfterMutation(false);
                failMutation(QStringLiteral("reorderFolder"),
                             tr("调整文件夹顺序失败："), res);
                return;
            }
            completeMutation(QStringLiteral("reorderFolder"), QString(), false);
        },
        [this, optimisticallyMoved](const FfiCallResult& sub) {
            if (optimisticallyMoved) refreshAfterMutation(false);
            failMutation(QStringLiteral("reorderFolder"),
                         tr("调整文件夹顺序失败："), sub);
        },
        currentDbUtf8().constData(), fidUtf8.constData(), FfiAsync::cStrOrNull(beforeUtf8));
}

void OrganizeController::setFolderColor(const QString& folderId, const QString& color) {
    if (folderId.isEmpty() || !ensureWritable(QStringLiteral("setFolderColor"))) return;
    const QString trimmed = color.trimmed();
    dispatchOrg(
        miaopic_folder_set_color_async, QStringLiteral("setFolderColor"),
        tr("设置文件夹颜色失败："), false,
        [this, trimmed](const QJsonObject&) {
            completeMutation(QStringLiteral("setFolderColor"),
                             trimmed.isEmpty() ? tr("已恢复文件夹默认颜色")
                                               : tr("已更新文件夹图标颜色"),
                             false);
        },
        folderId.toUtf8().constData(), FfiAsync::cStrOrNull(trimmed.toUtf8()));
}

void OrganizeController::deleteFolder(const QString& folderId) {
    if (folderId.isEmpty() || !ensureWritable(QStringLiteral("deleteFolder"))) return;
    const QSet<QString> deletedSubtreeIds =
        m_libraryCtrl != nullptr ? m_libraryCtrl->folderSubtreeIds(folderId)
                                 : QSet<QString>{folderId};
    dispatchOrg(
        miaopic_folder_delete_async, QStringLiteral("deleteFolder"),
        tr("删除文件夹失败："), false,
        [this, deletedSubtreeIds](const QJsonObject&) {
            if (m_libraryCtrl != nullptr &&
                m_libraryCtrl->activeSection() == QStringLiteral("folder") &&
                deletedSubtreeIds.contains(m_libraryCtrl->activeFolderId())) {
                m_libraryCtrl->selectSection(QStringLiteral("all"));
            }
            completeMutation(QStringLiteral("deleteFolder"),
                             tr("已删除文件夹（素材已保留在全部素材中）"), true);
        },
        folderId.toUtf8().constData());
}

void OrganizeController::requestDissolveFolder(const QString& folderId) {
    if (folderId.isEmpty() || !ensureWritable(QStringLiteral("dissolveFolder"))) return;
    dispatchOrg(
        miaopic_folder_dissolve_plan_async, QStringLiteral("dissolveFolder"),
        tr("查询文件夹信息失败："), false,
        [this](const QJsonObject& obj) {
            emit folderDissolveConfirmRequested(QVariantMap{
                {QStringLiteral("folderId"), obj.value(QStringLiteral("folderId")).toString()},
                {QStringLiteral("folderName"), obj.value(QStringLiteral("folderName")).toString()},
                {QStringLiteral("parentId"), obj.value(QStringLiteral("parentId")).toString()},
                {QStringLiteral("parentName"), obj.value(QStringLiteral("parentName")).toString()},
                {QStringLiteral("directChildFolderCount"),
                 obj.value(QStringLiteral("directChildFolderCount")).toInt()},
                {QStringLiteral("directAssetCount"),
                 obj.value(QStringLiteral("directAssetCount")).toInt()},
                {QStringLiteral("uncategorizedAssetCount"),
                 obj.value(QStringLiteral("uncategorizedAssetCount")).toInt()},
            });
        },
        folderId.toUtf8().constData());
}

void OrganizeController::exportFolder(const QString& folderId, const QString& targetDirOrUrl) {
    if (folderId.isEmpty() || m_engineCtrl == nullptr || !m_engineCtrl->ready() ||
        m_libraryCtrl == nullptr || !m_libraryCtrl->libraryOpen()) {
        return;
    }
    const QString localDir = AppPaths::toNativeLocalPath(targetDirOrUrl);
    if (localDir.isEmpty()) {
        showToast(tr("请选择有效的导出目标目录"), QStringLiteral("error"));
        return;
    }
    showToast(tr("正在按层级导出文件夹..."), QStringLiteral("info"));
    dispatchOrg(
        miaopic_folder_export_async, QStringLiteral("exportFolder"),
        tr("导出文件夹失败："), false,
        [this](const QJsonObject& obj) {
            const int foldersCount = obj.value(QStringLiteral("exportedFolders")).toInt();
            const int filesCount = obj.value(QStringLiteral("exportedFiles")).toInt();
            const int missingCount = obj.value(QStringLiteral("missingFiles")).toInt();
            const int failedCount = obj.value(QStringLiteral("failedFiles")).toInt();
            QString summary = tr("已导出「%1」：%2 个文件夹，%n 项素材", nullptr, filesCount)
                                  .arg(obj.value(QStringLiteral("folderName")).toString(),
                                       QString::number(foldersCount));
            if (missingCount > 0 || failedCount > 0) {
                QStringList extras;
                //: 导出结果后面括号里的补充统计：因缺失或离线而没能导出的文件数
                if (missingCount > 0) extras.append(tr("缺失/离线 %1").arg(missingCount));
                //: 导出结果后面括号里的补充统计：导出失败的文件数
                if (failedCount > 0) extras.append(tr("失败 %1").arg(failedCount));
                //: 紧跟在一句提示后面的括号补充说明，%1 是用分隔符连起来的若干片段。英语在左括号前加一个空格并用半角括号
                summary += tr("（%1）").arg(extras.join(tr("，")));
            }
            showToast(summary, failedCount > 0 ? QStringLiteral("error") : QStringLiteral("ok"));
        },
        folderId.toUtf8().constData(), localDir.toUtf8().constData());
}

void OrganizeController::setExporting(bool busy) {
    if (m_exporting == busy) return;
    m_exporting = busy;
    emit exportingChanged();
}

QUrl OrganizeController::suggestedPackSaveUrl(const QString& baseName) const {
    QString stem = AppPaths::sanitizeFileComponent(baseName.trimmed());
    if (stem.isEmpty()) {
        const QString libName =
            m_libraryCtrl != nullptr ? m_libraryCtrl->libraryName().trimmed() : QString();
        stem = AppPaths::sanitizeFileComponent(libName);
    }
    //: 导出素材包时的默认文件名（不含扩展名），不要使用文件名里不允许的字符
    if (stem.isEmpty()) stem = tr("MiaoPic素材包");
    QString baseDir = QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation);
    if (baseDir.isEmpty()) baseDir = QDir::homePath();
    return QUrl::fromLocalFile(QDir(baseDir).filePath(stem + QStringLiteral(".miaopack")));
}

void OrganizeController::exportLibraryToFolder(const QString& targetDirOrUrl) {
    if (m_engineCtrl == nullptr || !m_engineCtrl->ready() || m_libraryCtrl == nullptr ||
        !m_libraryCtrl->libraryOpen()) {
        return;
    }
    if (m_exporting) {
        showToast(tr("当前已有导出任务在进行中，请稍候"), QStringLiteral("info"));
        return;
    }
    const QString localDir = AppPaths::toNativeLocalPath(targetDirOrUrl);
    if (localDir.isEmpty()) {
        showToast(tr("请选择有效的导出目标目录"), QStringLiteral("error"));
        return;
    }
    const QString libName = m_libraryCtrl->libraryName().trimmed();
    const uint64_t epoch = currentEpoch();
    setExporting(true);
    showToast(tr("正在按文件夹层级导出整个素材库..."), QStringLiteral("info"));
    const QByteArray nameUtf8 = libName.toUtf8();
    const QByteArray dirUtf8 = localDir.toUtf8();
    FfiAsync::dispatchOrFail(
        engineHandle(), dispatcher(), this, miaopic_library_export_folder_async,
        [this, epoch](const FfiCallResult& res) {
            setExporting(false);
            if (!isEpochCurrent(epoch)) return;
            if (!res.isOk()) {
                failMutation(QStringLiteral("exportLibraryToFolder"),
                             tr("导出素材库失败："), res);
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            const int foldersCount = obj.value(QStringLiteral("exportedFolders")).toInt();
            const int filesCount = obj.value(QStringLiteral("exportedFiles")).toInt();
            const int missingCount = obj.value(QStringLiteral("missingFiles")).toInt();
            const int failedCount = obj.value(QStringLiteral("failedFiles")).toInt();
            QString summary = tr("已导出素材库「%1」：%2 个文件夹，%n 项素材", nullptr, filesCount)
                                  .arg(obj.value(QStringLiteral("folderName")).toString(),
                                       QString::number(foldersCount));
            if (missingCount > 0 || failedCount > 0) {
                QStringList extras;
                //: 导出结果后面括号里的补充统计：因缺失或离线而没能导出的文件数
                if (missingCount > 0) extras.append(tr("缺失/离线 %1").arg(missingCount));
                //: 导出结果后面括号里的补充统计：导出失败的文件数
                if (failedCount > 0) extras.append(tr("失败 %1").arg(failedCount));
                //: 紧跟在一句提示后面的括号补充说明，%1 是用分隔符连起来的若干片段。英语在左括号前加一个空格并用半角括号
                summary += tr("（%1）").arg(extras.join(tr("，")));
            }
            showToast(summary, failedCount > 0 ? QStringLiteral("error") : QStringLiteral("ok"));
            emit libraryExportCompleted(obj.value(QStringLiteral("exportRootPath")).toString(),
                                        QStringLiteral("folder"), foldersCount, filesCount);
        },
        [this](const FfiCallResult& sub) {
            setExporting(false);
            failMutation(QStringLiteral("exportLibraryToFolder"),
                         tr("导出素材库失败："), sub);
        },
        currentDbUtf8().constData(), FfiAsync::cStrOrNull(nameUtf8), dirUtf8.constData());
}

void OrganizeController::exportLibraryToPack(const QString& targetFileOrUrl) {
    if (m_engineCtrl == nullptr || !m_engineCtrl->ready() || m_libraryCtrl == nullptr ||
        !m_libraryCtrl->libraryOpen()) {
        return;
    }
    if (m_exporting) {
        showToast(tr("当前已有导出任务在进行中，请稍候"), QStringLiteral("info"));
        return;
    }
    QString localFile = AppPaths::toNativeLocalPath(targetFileOrUrl);
    if (localFile.isEmpty()) {
        showToast(tr("请选择有效的素材包保存路径"), QStringLiteral("error"));
        return;
    }
    if (!localFile.endsWith(QStringLiteral(".miaopack"), Qt::CaseInsensitive)) {
        localFile += QStringLiteral(".miaopack");
    }
    const QString libName = m_libraryCtrl->libraryName().trimmed();
    const uint64_t epoch = currentEpoch();
    setExporting(true);
    showToast(tr("正在打包导出素材库 (.miaopack)..."), QStringLiteral("info"));
    const QByteArray nameUtf8 = libName.toUtf8();
    const QByteArray pathUtf8 = localFile.toUtf8();
    FfiAsync::dispatchOrFail(
        engineHandle(), dispatcher(), this, miaopic_pack_export_async,
        [this, epoch](const FfiCallResult& res) {
            setExporting(false);
            if (!isEpochCurrent(epoch)) return;
            if (!res.isOk()) {
                failMutation(QStringLiteral("exportLibraryToPack"),
                             tr("导出素材包失败："), res);
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            const int foldersCount = obj.value(QStringLiteral("exportedFolders")).toInt();
            const int assetsCount = obj.value(QStringLiteral("exportedAssets")).toInt();
            const int missingCount = obj.value(QStringLiteral("missingFiles")).toInt();
            const int failedCount = obj.value(QStringLiteral("failedFiles")).toInt();
            const QString packPath = obj.value(QStringLiteral("packPath")).toString();
            QString summary = tr("已导出素材包「%1」：%n 项素材，%2 个文件夹", nullptr, assetsCount)
                                  .arg(QFileInfo(packPath).fileName(),
                                       QString::number(foldersCount));
            if (missingCount > 0 || failedCount > 0) {
                QStringList extras;
                //: 导出结果后面括号里的补充统计：因缺失或离线而没能导出的文件数
                if (missingCount > 0) extras.append(tr("缺失/离线 %1").arg(missingCount));
                //: 导出结果后面括号里的补充统计：导出失败的文件数
                if (failedCount > 0) extras.append(tr("失败 %1").arg(failedCount));
                //: 紧跟在一句提示后面的括号补充说明，%1 是用分隔符连起来的若干片段。英语在左括号前加一个空格并用半角括号
                summary += tr("（%1）").arg(extras.join(tr("，")));
            }
            showToast(summary, failedCount > 0 ? QStringLiteral("error") : QStringLiteral("ok"));
            emit libraryExportCompleted(packPath, QStringLiteral("pack"), foldersCount,
                                        assetsCount);
            emit packExportCompleted(packPath, foldersCount, assetsCount);
        },
        [this](const FfiCallResult& sub) {
            setExporting(false);
            failMutation(QStringLiteral("exportLibraryToPack"),
                         tr("导出素材包失败："), sub);
        },
        currentDbUtf8().constData(), static_cast<const char*>(nullptr),
        FfiAsync::cStrOrNull(nameUtf8), pathUtf8.constData());
}

void OrganizeController::exportFolderToPack(const QString& folderId, const QString& targetFileOrUrl,
                                            const QString& folderName) {
    if (folderId.isEmpty() || m_engineCtrl == nullptr || !m_engineCtrl->ready() ||
        m_libraryCtrl == nullptr || !m_libraryCtrl->libraryOpen()) {
        return;
    }
    if (m_exporting) {
        showToast(tr("当前已有导出任务在进行中，请稍候"), QStringLiteral("info"));
        return;
    }
    QString localFile = AppPaths::toNativeLocalPath(targetFileOrUrl);
    if (localFile.isEmpty()) {
        showToast(tr("请选择有效的素材包保存路径"), QStringLiteral("error"));
        return;
    }
    if (!localFile.endsWith(QStringLiteral(".miaopack"), Qt::CaseInsensitive)) {
        localFile += QStringLiteral(".miaopack");
    }
    const uint64_t epoch = currentEpoch();
    setExporting(true);
    showToast(tr("正在将文件夹及子文件夹打包为 .miaopack..."), QStringLiteral("info"));
    const QByteArray fidUtf8 = folderId.toUtf8();
    const QByteArray nameUtf8 = folderName.trimmed().toUtf8();
    const QByteArray pathUtf8 = localFile.toUtf8();
    FfiAsync::dispatchOrFail(
        engineHandle(), dispatcher(), this, miaopic_pack_export_async,
        [this, epoch](const FfiCallResult& res) {
            setExporting(false);
            if (!isEpochCurrent(epoch)) return;
            if (!res.isOk()) {
                failMutation(QStringLiteral("exportFolderToPack"),
                             tr("导出素材包失败："), res);
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            const int foldersCount = obj.value(QStringLiteral("exportedFolders")).toInt();
            const int assetsCount = obj.value(QStringLiteral("exportedAssets")).toInt();
            const int missingCount = obj.value(QStringLiteral("missingFiles")).toInt();
            const int failedCount = obj.value(QStringLiteral("failedFiles")).toInt();
            const QString packPath = obj.value(QStringLiteral("packPath")).toString();
            QString summary = tr("已导出素材包「%1」：%n 项素材，%2 个文件夹", nullptr, assetsCount)
                                  .arg(QFileInfo(packPath).fileName(),
                                       QString::number(foldersCount));
            if (missingCount > 0 || failedCount > 0) {
                QStringList extras;
                //: 导出结果后面括号里的补充统计：因缺失或离线而没能导出的文件数
                if (missingCount > 0) extras.append(tr("缺失/离线 %1").arg(missingCount));
                //: 导出结果后面括号里的补充统计：导出失败的文件数
                if (failedCount > 0) extras.append(tr("失败 %1").arg(failedCount));
                //: 紧跟在一句提示后面的括号补充说明，%1 是用分隔符连起来的若干片段。英语在左括号前加一个空格并用半角括号
                summary += tr("（%1）").arg(extras.join(tr("，")));
            }
            showToast(summary, failedCount > 0 ? QStringLiteral("error") : QStringLiteral("ok"));
            emit packExportCompleted(packPath, foldersCount, assetsCount);
        },
        [this](const FfiCallResult& sub) {
            setExporting(false);
            failMutation(QStringLiteral("exportFolderToPack"),
                         tr("导出素材包失败："), sub);
        },
        currentDbUtf8().constData(), fidUtf8.constData(), FfiAsync::cStrOrNull(nameUtf8),
        pathUtf8.constData());
}

void OrganizeController::dissolveFolder(const QString& folderId) {
    if (folderId.isEmpty() || !ensureWritable(QStringLiteral("dissolveFolder"))) return;
    dispatchOrg(
        miaopic_folder_dissolve_async, QStringLiteral("dissolveFolder"),
        tr("解散文件夹失败："), false,
        [this, folderId](const QJsonObject& obj) {
            const QString parentId = obj.value(QStringLiteral("parentId")).toString();
            const int uncategorized = obj.value(QStringLiteral("uncategorizedAssets")).toInt();
            const int preservedUnmanaged =
                obj.value(QStringLiteral("preservedUnmanagedFiles")).toInt();
            if (m_libraryCtrl != nullptr && m_libraryCtrl->activeFolderId() == folderId) {
                m_libraryCtrl->selectSection(
                    parentId.isEmpty() ? QStringLiteral("all") : QStringLiteral("folder"), parentId);
            }
            QString toast =
                !parentId.isEmpty()
                    ? tr("已解散文件夹：上移 %1 个子文件夹、%n 项素材至上一级", nullptr,
                         obj.value(QStringLiteral("movedAssets")).toInt())
                          .arg(obj.value(QStringLiteral("movedChildren")).toInt())
                    : (uncategorized > 0
                           ? tr("已解散文件夹：%n 项素材已移至「未分类」", nullptr, uncategorized)
                           : tr("已解散文件夹"));
            if (preservedUnmanaged > 0) {
                toast += tr("（原目录保留 %n 个非受管文件）", nullptr, preservedUnmanaged);
            }
            completeMutation(QStringLiteral("dissolveFolder"), toast, true);
        },
        folderId.toUtf8().constData());
}

namespace {

QVariantMap buildFolderDeletePlanMap(const QJsonObject& obj) {
    return QVariantMap{
        {QStringLiteral("folderId"), obj.value(QStringLiteral("folderId")).toString()},
        {QStringLiteral("folderName"), obj.value(QStringLiteral("folderName")).toString()},
        {QStringLiteral("subfolderCount"), obj.value(QStringLiteral("subfolderCount")).toInt()},
        {QStringLiteral("exclusiveCount"), obj.value(QStringLiteral("exclusiveCount")).toInt()},
        {QStringLiteral("sharedCount"), obj.value(QStringLiteral("sharedCount")).toInt()},
        {QStringLiteral("sharedRelocateCount"),
         obj.value(QStringLiteral("sharedRelocateCount")).toInt()},
        {QStringLiteral("defaultRelocateTarget"),
         obj.value(QStringLiteral("defaultRelocateTarget")).toString()},
    };
}

}  // namespace

void OrganizeController::requestDeleteFolderChoice(const QString& folderId) {
    if (folderId.isEmpty() || !ensureWritable(QStringLiteral("deleteFolder"))) return;
    dispatchOrg(
        miaopic_folder_delete_plan_async, QStringLiteral("deleteFolder"),
        tr("查询文件夹素材失败："), false,
        [this](const QJsonObject& obj) {
            emit folderDeleteChoiceRequested(buildFolderDeletePlanMap(obj));
        },
        folderId.toUtf8().constData());
}

void OrganizeController::requestDeleteFolderWithAssets(const QString& folderId) {
    if (folderId.isEmpty() || !ensureWritable(QStringLiteral("deleteFolderWithAssets"))) return;
    dispatchOrg(
        miaopic_folder_delete_plan_async, QStringLiteral("deleteFolderWithAssets"),
        tr("查询文件夹素材失败："), false,
        [this](const QJsonObject& obj) {
            emit folderDeleteAssetsConfirmRequested(buildFolderDeletePlanMap(obj));
        },
        folderId.toUtf8().constData());
}

void OrganizeController::confirmDeleteFolderWithAssets(const QString& folderId) {
    if (folderId.isEmpty() || !ensureWritable(QStringLiteral("deleteFolderWithAssets"))) return;
    const uint64_t epoch = currentEpoch();
    const QSet<QString> deletedSubtreeIds =
        m_libraryCtrl != nullptr ? m_libraryCtrl->folderSubtreeIds(folderId)
                                 : QSet<QString>{folderId};

    // 完全以本次 Rust 删除事务返回的精确 deletedExclusivePaths 为准，防止多分组归属并发变更导致误删。
    FfiAsync::dispatch(
        engineHandle(), dispatcher(), this, miaopic_folder_delete_with_assets_async,
        [this, epoch, deletedSubtreeIds](const FfiCallResult& res) {
            if (!res.isOk()) {
                if (isEpochCurrent(epoch)) {
                    failMutation(QStringLiteral("deleteFolderWithAssets"),
                                 tr("删除文件夹失败："), res);
                }
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            const int deletedExcl = obj.value(QStringLiteral("deletedExclusive")).toInt();
            const int preservedShared = obj.value(QStringLiteral("preservedShared")).toInt();
            const int relocatedShared = obj.value(QStringLiteral("relocatedSharedAssets")).toInt();
            const int rustPreservedUnmanaged =
                obj.value(QStringLiteral("preservedUnmanagedFiles")).toInt();
            QStringList pathsToTrash;
            for (const QString& p :
                 JsonUtil::toStringList(obj.value(QStringLiteral("deletedExclusivePaths")).toArray())) {
                if (!p.isEmpty()) pathsToTrash.append(p);
            }
            QStringList cleanupDirs;
            for (const QString& d :
                 JsonUtil::toStringList(obj.value(QStringLiteral("cleanupDirs")).toArray())) {
                if (!d.isEmpty()) cleanupDirs.append(d);
            }

            auto finalizeUi = [this, epoch, deletedSubtreeIds, deletedExcl, preservedShared,
                               relocatedShared](int trashedFiles, int trashErrors,
                                                int preservedUnmanaged) {
                if (!isEpochCurrent(epoch)) return;
                if (m_libraryCtrl->activeSection() == QStringLiteral("folder") &&
                    deletedSubtreeIds.contains(m_libraryCtrl->activeFolderId())) {
                    m_libraryCtrl->selectSection(QStringLiteral("all"));
                }
                const bool isNas =
                    (m_libraryCtrl != nullptr &&
                     m_libraryCtrl->libraryKind() == QStringLiteral("nas_shared"));
                const QString trashTarget =
                    //: 删除去向的名称，会填进「…独占素材移入%1」这类句子里
                    isNas ? tr("NAS 回收隔离区")
                          //: 删除去向的名称，会填进「…独占素材移入%1」这类句子里
                          : tr("系统回收站");
                const int shown = trashedFiles > 0 ? trashedFiles : deletedExcl;
                QString msg =
                    (deletedExcl > 0 && preservedShared > 0)
                        //: %1 是删除去向（「系统回收站」或「NAS 回收隔离区」），%2 是被保留的素材数量
                        ? tr("已删除文件夹：%n 项独占素材移入%1，%2 项多分组素材已保留", nullptr, shown)
                              .arg(trashTarget, QString::number(preservedShared))
                    : (deletedExcl > 0)
                        //: %1 是删除去向（「系统回收站」或「NAS 回收隔离区」）
                        ? tr("已删除文件夹并将 %n 项独占素材移入%1", nullptr, shown)
                              .arg(trashTarget)
                    : (preservedShared > 0)
                        ? tr("已删除文件夹，%n 项同时属于其他文件夹的素材已保留", nullptr,
                             preservedShared)
                        : tr("已删除文件夹");
                if (relocatedShared > 0) {
                    msg += tr("（已迁移 %n 项共享原图至其他引用目录）", nullptr, relocatedShared);
                }
                if (preservedUnmanaged > 0) {
                    msg += tr("（原目录保留 %n 个非受管文件）", nullptr, preservedUnmanaged);
                }
                if (trashErrors > 0) {
                    msg += tr("（%n 个原文件移入回收站失败）", nullptr, trashErrors);
                }
                completeMutation(QStringLiteral("deleteFolderWithAssets"), msg, true, deletedExcl + 1,
                                 trashErrors == 0 ? QStringLiteral("ok") : QStringLiteral("error"));
            };

            if (pathsToTrash.isEmpty()) {
                finalizeUi(0, 0, rustPreservedUnmanaged);
                return;
            }
            UiAsync::runOnPool(
                nullptr, this,
                [paths = std::move(pathsToTrash), dirs = std::move(cleanupDirs)]() {
                    int trashed = 0, errors = 0, remainingUnmanaged = 0;
                    for (const QString& absPath : paths) {
                        if (!absPath.isEmpty() && QFileInfo::exists(absPath)) {
                            ++(QFile::moveToTrash(absPath) ? trashed : errors);
                        }
                    }
                    // 原图全部移入回收站后，自底向上安全移除已空目录（绝不删除残留非受管私有文件）
                    for (const QString& dirPath : dirs) {
                        QDir d(dirPath);
                        if (d.exists()) (void)d.rmdir(dirPath);
                    }
                    if (!dirs.isEmpty()) {
                        QDir topDir(dirs.last());
                        if (topDir.exists()) {
                            remainingUnmanaged = static_cast<int>(
                                topDir.entryList(QDir::AllEntries | QDir::NoDotAndDotDot |
                                                 QDir::Hidden | QDir::System)
                                    .size());
                        }
                    }
                    return std::tuple<int, int, int>{trashed, errors, remainingUnmanaged};
                },
                [finalizeUi = std::move(finalizeUi)](std::tuple<int, int, int> c) mutable {
                    finalizeUi(std::get<0>(c), std::get<1>(c), std::get<2>(c));
                });
        },
        currentDbUtf8().constData(), folderId.toUtf8().constData());
}

void OrganizeController::executeAssignFoldersDirect(const QStringList& assetIds,
                                                    const QStringList& folderIds,
                                                    const QString& mode) {
    if (assetIds.isEmpty() || !ensureWritable(QStringLiteral("assignFolders"))) return;
    const QJsonObject req{
        {QStringLiteral("assetIds"), QJsonArray::fromStringList(assetIds)},
        {QStringLiteral("folderIds"), QJsonArray::fromStringList(folderIds)},
        {QStringLiteral("mode"), mode.isEmpty() ? QStringLiteral("add") : mode},
    };
    dispatchOrg(
        miaopic_assets_assign_folders_async, QStringLiteral("assignFolders"),
        tr("分组操作失败："), false,
        [this, mode](const QJsonObject& obj) {
            const QString label = (mode == QStringLiteral("remove"))
                                      ? tr("已移出分组")
                                      : (mode == QStringLiteral("replace")
                                             ? tr("已移动到文件夹")
                                             : tr("已加入分组"));
            completeMutation(QStringLiteral("assignFolders"), label, true,
                             obj.value(QStringLiteral("affected")).toInt());
        },
        JsonUtil::toCompact(req).constData());
}

void OrganizeController::runIndexedDeletePlan(const QString& action, const QString& errPrefix,
                                              const QStringList& assetIds,
                                              const QString& contextFolderId,
                                              const QString& actionType,
                                              const QStringList& folderIds,
                                              std::function<void()> onProceed) {
    QJsonObject req{{QStringLiteral("assetIds"), QJsonArray::fromStringList(assetIds)}};
    if (!contextFolderId.isEmpty()) req.insert(QStringLiteral("contextFolderId"), contextFolderId);
    if (!folderIds.isEmpty()) {
        req.insert(QStringLiteral("contextFolderIds"), QJsonArray::fromStringList(folderIds));
    }
    dispatchOrg(
        miaopic_indexed_delete_plan_async, action, errPrefix, true,
        [this, assetIds, folderIds, contextFolderId, actionType,
         onProceed = std::move(onProceed)](const QJsonObject& obj) {
            if (!obj.value(QStringLiteral("needsConfirm")).toBool(false)) {
                onProceed();
                return;
            }
            QVariantMap plan{
                {QStringLiteral("kind"), QStringLiteral("delete")},
                {QStringLiteral("actionType"), actionType},
                {QStringLiteral("assetIds"), assetIds},
                {QStringLiteral("contextFolderId"), contextFolderId},
                {QStringLiteral("affectedCount"), obj.value(QStringLiteral("affectedCount")).toInt()},
                {QStringLiteral("sampleFileName"),
                 obj.value(QStringLiteral("sampleFileName")).toString()},
                {QStringLiteral("sourceFolderId"),
                 obj.value(QStringLiteral("sourceFolderId")).toString()},
                {QStringLiteral("sourceFolderName"),
                 obj.value(QStringLiteral("sourceFolderName")).toString()},
                {QStringLiteral("candidateFolders"),
                 JsonUtil::toVariantMapList(obj.value(QStringLiteral("candidateFolders")).toArray())},
            };
            if (!folderIds.isEmpty()) plan.insert(QStringLiteral("folderIds"), folderIds);
            emit indexedRealDeleteConfirmRequested(plan);
        },
        JsonUtil::toCompact(req).constData());
}

void OrganizeController::assignFolders(const QStringList& assetIds, const QStringList& folderIds,
                                       const QString& mode) {
    if (assetIds.isEmpty() || !ensureWritable(QStringLiteral("assignFolders"))) return;
    const QString normMode = mode.isEmpty() ? QStringLiteral("add") : mode;
    const QString kind = m_libraryCtrl != nullptr ? m_libraryCtrl->libraryKind() : QString();
    const bool isIndexed =
        (kind == QStringLiteral("indexed") || kind == QStringLiteral("nas_shared") ||
         (m_libraryCtrl != nullptr && m_libraryCtrl->libraryMode() == QStringLiteral("indexed")));

    if (isIndexed && normMode == QStringLiteral("add") && !folderIds.isEmpty()) {
        const QJsonObject req{
            {QStringLiteral("assetIds"), QJsonArray::fromStringList(assetIds)},
            {QStringLiteral("folderIds"), QJsonArray::fromStringList(folderIds)},
        };
        dispatchOrg(
            miaopic_indexed_assign_plan_async, QStringLiteral("assignFolders"),
            tr("检查索引分组冲突失败，已取消操作："), true,
            [this, assetIds, folderIds, normMode](const QJsonObject& obj) {
                if (!obj.value(QStringLiteral("needsConfirm")).toBool(false)) {
                    executeAssignFoldersDirect(assetIds, folderIds, normMode);
                    return;
                }
                const bool canMove = obj.value(QStringLiteral("canMove")).toBool(folderIds.size() == 1);
                const QString policy =
                    m_shellCtrl != nullptr ? m_shellCtrl->indexedDropPolicy() : QStringLiteral("ask");
                if (policy == QStringLiteral("move") && canMove && folderIds.size() == 1) {
                    confirmIndexedAssign(assetIds, folderIds, QStringLiteral("move"));
                    return;
                }
                if (policy == QStringLiteral("reference")) {
                    executeAssignFoldersDirect(assetIds, folderIds, normMode);
                    return;
                }
                const QStringList targetNames = JsonUtil::toStringList(
                    obj.value(QStringLiteral("targetFolderNames")).toArray());
                emit indexedMultiFolderConfirmRequested(QVariantMap{
                    {QStringLiteral("kind"), QStringLiteral("assign")},
                    {QStringLiteral("assetIds"), assetIds},
                    {QStringLiteral("folderIds"), folderIds},
                    {QStringLiteral("canMove"), canMove},
                    {QStringLiteral("conflictCount"),
                     obj.value(QStringLiteral("conflictCount")).toInt()},
                    {QStringLiteral("uncategorizedCount"),
                     obj.value(QStringLiteral("uncategorizedCount")).toInt()},
                    {QStringLiteral("multiFolderCount"),
                     obj.value(QStringLiteral("multiFolderCount")).toInt()},
                    {QStringLiteral("sampleFileName"),
                     obj.value(QStringLiteral("sampleFileName")).toString()},
                    {QStringLiteral("targetFolderName"), /*: 并列名称之间的分隔符（多个文件夹名）。英语填逗号加一个空格 */ targetNames.join(tr("、"))},
                });
            },
            JsonUtil::toCompact(req).constData());
        return;
    }

    if (isIndexed && normMode == QStringLiteral("replace") && folderIds.size() == 1) {
        const QJsonObject req{
            {QStringLiteral("assetIds"), QJsonArray::fromStringList(assetIds)},
            {QStringLiteral("targetFolderId"), folderIds.first()},
        };
        const int totalRequested = static_cast<int>(assetIds.size());
        dispatchOrg(
            miaopic_indexed_relocate_and_detach_async, QStringLiteral("assignFolders"),
            tr("移动素材到目标文件夹失败："), false,
            [this, totalRequested](const QJsonObject& obj) {
                const int moved = obj.value(QStringLiteral("moved")).toInt();
                const int skipped = std::max(0, totalRequested - moved);
                if (moved == 0 && skipped > 0) {
                    completeMutation(
                        QStringLiteral("assignFolders"),
                        tr("所选 %n 项素材离线或原文件不可访问，未移动目录", nullptr, skipped),
                        true, 0, QStringLiteral("warn"));
                } else if (skipped > 0) {
                    completeMutation(
                        QStringLiteral("assignFolders"),
                        tr("已移动 %n 项素材至目标文件夹（%1 项离线或缺失未移动）", nullptr, moved)
                            .arg(skipped),
                        true, moved, QStringLiteral("info"));
                } else {
                    completeMutation(QStringLiteral("assignFolders"),
                                     tr("已更新文件夹归属"), true, moved);
                }
            },
            JsonUtil::toCompact(req).constData());
        return;
    }

    if (isIndexed && normMode == QStringLiteral("remove") && !folderIds.isEmpty()) {
        runIndexedDeletePlan(
            QStringLiteral("assignFolders"),
            tr("检查索引移出安全性失败，已取消操作："), assetIds,
            folderIds.size() == 1 ? folderIds.first() : QString(),
            QStringLiteral("remove_from_folder"), folderIds, [this, assetIds, folderIds]() {
                executeAssignFoldersDirect(assetIds, folderIds, QStringLiteral("remove"));
            });
        return;
    }
    executeAssignFoldersDirect(assetIds, folderIds, normMode);
}

void OrganizeController::confirmIndexedAssign(const QStringList& assetIds,
                                              const QStringList& folderIds,
                                              const QString& strategy) {
    if (assetIds.isEmpty() || folderIds.isEmpty() ||
        !ensureWritable(QStringLiteral("assignFolders"))) {
        return;
    }
    if (strategy == QStringLiteral("move") && folderIds.size() == 1) {
        const QJsonObject req{
            {QStringLiteral("assetIds"), QJsonArray::fromStringList(assetIds)},
            {QStringLiteral("targetFolderId"), folderIds.first()},
        };
        dispatchOrg(
            miaopic_indexed_relocate_and_detach_async, QStringLiteral("indexedMove"),
            tr("移动到目标文件夹失败："), false,
            [this](const QJsonObject& obj) {
                const int moved = obj.value(QStringLiteral("moved")).toInt();
                completeMutation(QStringLiteral("indexedMove"),
                                 tr("已将 %n 项素材移动至目标文件夹", nullptr, moved), true,
                                 moved);
            },
            JsonUtil::toCompact(req).constData());
        return;
    }
    if (strategy != QStringLiteral("copy")) {
        executeAssignFoldersDirect(assetIds, folderIds, QStringLiteral("add"));
        return;
    }
    const QJsonObject req{
        {QStringLiteral("assetIds"), QJsonArray::fromStringList(assetIds)},
        {QStringLiteral("folderIds"), QJsonArray::fromStringList(folderIds)},
    };
    dispatchOrg(
        miaopic_indexed_copy_to_folders_async, QStringLiteral("indexedCopy"),
        tr("复制到目标文件夹失败："), false,
        [this](const QJsonObject& obj) {
            const int created = obj.value(QStringLiteral("created")).toInt();
            completeMutation(QStringLiteral("indexedCopy"),
                             tr("已为目标文件夹保存 %n 份独立副本", nullptr, created), true,
                             created);
        },
        JsonUtil::toCompact(req).constData());
}

void OrganizeController::confirmIndexedRelocateAndDetach(const QStringList& assetIds,
                                                         const QString& targetFolderId,
                                                         const QString& detachFolderId) {
    if (assetIds.isEmpty() || targetFolderId.isEmpty() ||
        !ensureWritable(QStringLiteral("indexedRelocate"))) {
        return;
    }
    QJsonObject req{
        {QStringLiteral("assetIds"), QJsonArray::fromStringList(assetIds)},
        {QStringLiteral("targetFolderId"), targetFolderId},
    };
    if (!detachFolderId.isEmpty()) req.insert(QStringLiteral("detachFolderId"), detachFolderId);
    dispatchOrg(
        miaopic_indexed_relocate_and_detach_async, QStringLiteral("indexedRelocate"),
        tr("迁移原图失败："), false,
        [this](const QJsonObject& obj) {
            const int moved = obj.value(QStringLiteral("moved")).toInt();
            completeMutation(QStringLiteral("indexedRelocate"),
                             tr("已将 %n 项原图移至目标引用文件夹并移除当前项", nullptr, moved),
                             true, moved);
        },
        JsonUtil::toCompact(req).constData());
}

void OrganizeController::requestRemoveAssets(const QStringList& assetIds, const QString& mode,
                                             const QString& contextFolderId) {
    if (assetIds.isEmpty() || !ensureWritable(QStringLiteral("removeAssets"))) return;
    const QString normMode = mode.isEmpty() ? QStringLiteral("trash") : mode;
    const bool isIndexed =
        (m_libraryCtrl != nullptr && m_libraryCtrl->libraryMode() == QStringLiteral("indexed"));
    auto proceedDirectly = [this, assetIds, normMode]() {
        if (normMode == QStringLiteral("system_trash")) {
            emit systemTrashProceedRequested(assetIds);
        } else {
            removeAssets(assetIds, normMode);
        }
    };
    if (!isIndexed || normMode == QStringLiteral("restore")) {
        proceedDirectly();
        return;
    }
    const QString effectiveCtx =
        !contextFolderId.isEmpty()
            ? contextFolderId
            : (m_libraryCtrl->activeSection() == QStringLiteral("folder")
                   ? m_libraryCtrl->activeFolderId()
                   : QString());
    runIndexedDeletePlan(QStringLiteral("removeAssets"),
                         tr("检查索引删除安全性失败，已取消操作："), assetIds,
                         effectiveCtx, normMode, {}, std::move(proceedDirectly));
}

void OrganizeController::removeAssets(const QStringList& assetIds, const QString& mode) {
    if (assetIds.isEmpty() || !ensureWritable(QStringLiteral("removeAssets"))) return;
    const QString normMode = mode.isEmpty() ? QStringLiteral("trash") : mode;
    const QJsonObject req{
        {QStringLiteral("assetIds"), QJsonArray::fromStringList(assetIds)},
        {QStringLiteral("mode"), normMode},
    };
    dispatchOrg(
        miaopic_assets_remove_async, QStringLiteral("removeAssets"), tr("操作失败："),
        false,
        [this, normMode, assetIds](const QJsonObject& obj) {
            const int affected = obj.value(QStringLiteral("affected")).toInt();
            const int fileErrs = obj.value(QStringLiteral("fileErrors")).toArray().size();
            const bool isNas =
                (m_libraryCtrl != nullptr &&
                 m_libraryCtrl->libraryKind() == QStringLiteral("nas_shared"));
            if (assetIds.contains(m_activeDetailAssetId) && normMode != QStringLiteral("restore")) {
                clearAssetDetail();
            }
            const bool isTrash = (normMode == QStringLiteral("trash"));
            QString msg =
                isTrash ? tr("已移入回收站（%n 项，原文件保留）", nullptr, affected)
                : (normMode == QStringLiteral("restore"))
                    ? tr("已从回收站恢复 %n 项", nullptr, affected)
                : (normMode == QStringLiteral("index_only"))
                    ? tr("已从索引永久移除 %n 项（原文件保留）", nullptr, affected)
                : isNas
                    ? tr("已将 %n 项原文件移入 NAS 回收隔离区", nullptr, affected)
                    : tr("已彻底删除 %n 项素材及原文件", nullptr, affected);
            if (fileErrs > 0) {
                msg += tr("（%n 个文件删除失败，已保留原记录）", nullptr, fileErrs);
            }
            if (affected > 0) {
                emit assetsRemoved(assetIds, normMode);
                if (!isTrash && normMode != QStringLiteral("restore")) {
                    emit assetsPermanentlyRemoved(assetIds);
                }
            }
            completeMutation(QStringLiteral("removeAssets:") + normMode, msg, false, affected,
                             fileErrs > 0 ? QStringLiteral("error")
                                          : (isTrash ? QStringLiteral("info") : QStringLiteral("ok")));
        },
        JsonUtil::toCompact(req).constData());
}

void OrganizeController::renameTag(const QString& tagId, const QString& newName) {
    const QString trimmed = newName.trimmed();
    if (tagId.isEmpty() || trimmed.isEmpty() || !ensureWritable(QStringLiteral("renameTag"))) return;
    dispatchOrg(
        miaopic_tag_rename_async, QStringLiteral("renameTag"), tr("重命名标签失败："),
        false,
        [this](const QJsonObject&) {
            completeMutation(QStringLiteral("renameTag"),
                             tr("已重命名标签"), true);
        },
        tagId.toUtf8().constData(), trimmed.toUtf8().constData());
}

void OrganizeController::deleteTag(const QString& tagId) {
    if (tagId.isEmpty() || !ensureWritable(QStringLiteral("deleteTag"))) return;
    dispatchOrg(
        miaopic_tag_delete_async, QStringLiteral("deleteTag"), tr("删除标签失败："),
        false,
        [this, tagId](const QJsonObject& obj) {
            const int detached = obj.value(QStringLiteral("detached")).toInt();
            if (m_libraryCtrl != nullptr && m_libraryCtrl->activeTagIds().contains(tagId)) {
                m_libraryCtrl->toggleTagFilter(tagId);
            }
            completeMutation(QStringLiteral("deleteTag"),
                             tr("已删除标签（从 %n 项素材解除关联）", nullptr, detached),
                             true, detached);
        },
        tagId.toUtf8().constData());
}

void OrganizeController::beginCardDrag(const QStringList& assetIds, double sceneX, double sceneY) {
    if (assetIds.isEmpty() || m_libraryCtrl == nullptr || m_libraryCtrl->readOnly()) return;
    m_cardDragActive = true;
    m_cardDragAssetIds = assetIds;
    m_cardDragSceneX = sceneX;
    m_cardDragSceneY = sceneY;
    m_hoveredDropFolderId.clear();
    m_hoveredDropBoardId.clear();
    m_hoveredDropBoardName.clear();
    m_cardDragOverBoardWindow = false;
    m_cardDragBoardWinX = 0.0;
    m_cardDragBoardWinY = 0.0;
    emit cardDragChanged();
}

void OrganizeController::updateCardDragAt(double sceneX, double sceneY, double globalX,
                                          double globalY) {
    if (!m_cardDragActive) return;
    m_cardDragSceneX = sceneX;
    m_cardDragSceneY = sceneY;
    bool hitBoardWin = false;
    QPointF localPt;
    const bool inTrash =
        m_libraryCtrl != nullptr && m_libraryCtrl->activeSection() == QStringLiteral("trash");
    if (!inTrash && m_shellCtrl != nullptr) {
        hitBoardWin = m_shellCtrl->hitTestBoardWindowGlobal(QPointF(globalX, globalY), &localPt);
    }
    m_cardDragOverBoardWindow = hitBoardWin;
    if (hitBoardWin) {
        m_cardDragBoardWinX = localPt.x();
        m_cardDragBoardWinY = localPt.y();
        m_hoveredDropFolderId.clear();
        m_hoveredDropBoardId.clear();
        m_hoveredDropBoardName.clear();
    }
    emit cardDragChanged();
}

void OrganizeController::setHoveredDropFolder(const QString& folderId) {
    if (m_cardDragOverBoardWindow && !folderId.isEmpty()) return;
    if (m_hoveredDropFolderId == folderId) return;
    m_hoveredDropFolderId = folderId;
    if (!folderId.isEmpty()) {
        m_hoveredDropBoardId.clear();
        m_hoveredDropBoardName.clear();
    }
    emit cardDragChanged();
}

void OrganizeController::setHoveredDropBoard(const QString& boardId, const QString& boardName) {
    const bool inTrash =
        m_libraryCtrl != nullptr && m_libraryCtrl->activeSection() == QStringLiteral("trash");
    const bool allow = !boardId.isEmpty() && !m_cardDragOverBoardWindow && !inTrash;
    const QString nextId = allow ? boardId : QString();
    const QString nextName = allow ? boardName : QString();
    if (m_hoveredDropBoardId == nextId && m_hoveredDropBoardName == nextName) return;
    m_hoveredDropBoardId = nextId;
    m_hoveredDropBoardName = nextName;
    if (!nextId.isEmpty()) m_hoveredDropFolderId.clear();
    emit cardDragChanged();
}

void OrganizeController::finishCardDrag() {
    if (!m_cardDragActive) return;
    const QString targetFolder = m_hoveredDropFolderId;
    const QString targetBoard = m_hoveredDropBoardId;
    const bool overBoardWin = m_cardDragOverBoardWindow;
    const double winX = m_cardDragBoardWinX;
    const double winY = m_cardDragBoardWinY;
    const QStringList ids = m_cardDragAssetIds;
    cancelCardDrag();
    if (ids.isEmpty()) return;
    if (!targetFolder.isEmpty()) {
        assignFolders(ids, {targetFolder}, QStringLiteral("add"));
    } else if (!targetBoard.isEmpty()) {
        emit boardSidebarDropRequested(targetBoard, ids);
    } else if (overBoardWin) {
        emit boardCanvasDropRequested(ids, winX, winY);
    }
}

void OrganizeController::cancelCardDrag() {
    if (!m_cardDragActive && m_hoveredDropFolderId.isEmpty() && m_hoveredDropBoardId.isEmpty() &&
        !m_cardDragOverBoardWindow) {
        return;
    }
    m_cardDragActive = false;
    m_cardDragAssetIds.clear();
    m_hoveredDropFolderId.clear();
    m_hoveredDropBoardId.clear();
    m_hoveredDropBoardName.clear();
    m_cardDragOverBoardWindow = false;
    m_cardDragBoardWinX = 0.0;
    m_cardDragBoardWinY = 0.0;
    emit cardDragChanged();
}

void OrganizeController::dropAssetsOnSidebarBoard(const QString& boardId,
                                                  const QStringList& assetIds) {
    if (boardId.isEmpty() || assetIds.isEmpty() || !ensureWritable(QStringLiteral("dropBoard"))) {
        return;
    }
    if (m_libraryCtrl != nullptr && m_libraryCtrl->activeSection() == QStringLiteral("trash")) {
        return;
    }
    emit boardSidebarDropRequested(boardId, assetIds);
}

}  // namespace miaopic
