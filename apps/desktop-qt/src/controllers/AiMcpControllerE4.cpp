#include "controllers/AiMcpController.h"

#include <QClipboard>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonObject>
#include <QRegularExpression>
#include <QUrl>

#include "controllers/AppShellController.h"
#include "controllers/EngineController.h"
#include "controllers/LibraryController.h"
#include "miaopic_ffi.h"

namespace miaopic {

void AiMcpController::refreshReferencePacks() {
    if (!m_engine || !m_engine->engineHandle().isValid()) return;
    if (!m_library || !m_library->libraryOpen() || m_library->currentDbPath().isEmpty()) {
        m_referencePacks.clear();
        m_activeReferencePack.clear();
        emit referencePacksChanged();
        return;
    }
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e4_list_reference_packs_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) return;
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            m_referencePacks =
                JsonUtil::toVariantMapList(obj.value(QStringLiteral("packs")).toArray());
            emit referencePacksChanged();
        },
        dbUtf8.constData(), static_cast<uint32_t>(100));
}

void AiMcpController::openReferencePackModal(const QString& packId) {
    if (!m_library || !m_library->libraryOpen()) {
        showToast(tr("请先打开一个素材库"), QStringLiteral("info"));
        return;
    }
    m_referencePackModalOpen = true;
    emit referencePacksChanged();
    refreshReferencePacks();
    if (!packId.trimmed().isEmpty()) {
        loadReferencePackDetail(packId.trimmed());
    }
}

void AiMcpController::setReferencePackModalOpen(bool open) {
    if (m_referencePackModalOpen == open) return;
    m_referencePackModalOpen = open;
    emit referencePacksChanged();
    if (open) {
        refreshReferencePacks();
    }
}

void AiMcpController::loadReferencePackDetail(const QString& packId) {
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        return;
    }
    const QString pid = packId.trimmed();
    if (pid.isEmpty()) {
        m_activeReferencePack.clear();
        emit referencePacksChanged();
        return;
    }
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray pidUtf8 = pid.toUtf8();
    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e4_get_reference_pack_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("读取参考包失败：%1").arg(res.message), QStringLiteral("error"));
                return;
            }
            m_activeReferencePack = JsonUtil::parseObject(res.payloadJsonUtf8).toVariantMap();
            emit referencePacksChanged();
        },
        dbUtf8.constData(), pidUtf8.constData());
}

void AiMcpController::createReferencePackFromAssets(const QStringList& assetIds, const QString& name) {
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        return;
    }
    if (assetIds.isEmpty()) {
        showToast(tr("请先选择至少 1 张素材"), QStringLiteral("info"));
        return;
    }
    QVariantList items;
    for (const QString& aid : assetIds) {
        if (aid.trimmed().isEmpty()) continue;
        QVariantMap it;
        it.insert(QStringLiteral("assetId"), aid.trimmed());
        it.insert(QStringLiteral("role"), QStringLiteral("reference"));
        it.insert(QStringLiteral("weight"), 1.0);
        items.append(it);
    }
    const QString packName =
        name.trimmed().isEmpty()
            ? tr("参考包（%n 张）", nullptr, static_cast<int>(items.size()))
            : name.trimmed();
    m_referencePackModalOpen = true;
    emit referencePacksChanged();
    saveReferencePack(QString(), packName, QString(), QString(), QString(), items);
}

void AiMcpController::saveReferencePack(const QString& packId, const QString& name,
                                        const QString& promptTemplate,
                                        const QString& negativePrompt, const QString& styleNotes,
                                        const QVariantList& items) {
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        return;
    }
    QJsonArray itemsArr;
    for (const QVariant& v : items) {
        const QVariantMap m = v.toMap();
        const QString aid = m.value(QStringLiteral("assetId")).toString().trimmed();
        if (aid.isEmpty()) continue;
        QJsonObject obj;
        obj.insert(QStringLiteral("assetId"), aid);
        obj.insert(QStringLiteral("role"),
                   m.value(QStringLiteral("role"), QStringLiteral("reference")).toString());
        obj.insert(QStringLiteral("weight"), m.value(QStringLiteral("weight"), 1.0).toDouble());
        itemsArr.append(obj);
    }
    QJsonObject payload;
    if (!packId.trimmed().isEmpty()) {
        payload.insert(QStringLiteral("packId"), packId.trimmed());
    }
    payload.insert(QStringLiteral("name"), name.trimmed());
    payload.insert(QStringLiteral("promptTemplate"), promptTemplate);
    payload.insert(QStringLiteral("negativePrompt"), negativePrompt);
    payload.insert(QStringLiteral("styleNotes"), styleNotes);
    payload.insert(QStringLiteral("items"), itemsArr);

    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray body = JsonUtil::toCompact(payload);
    const bool ro = m_library->readOnly();
    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e4_save_reference_pack_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("保存参考包失败：%1").arg(res.message), QStringLiteral("error"));
                return;
            }
            m_activeReferencePack = JsonUtil::parseObject(res.payloadJsonUtf8).toVariantMap();
            emit referencePacksChanged();
            refreshReferencePacks();
            showToast(tr("参考包已保存"), QStringLiteral("ok"));
        },
        dbUtf8.constData(), ro, body.constData());
}

void AiMcpController::deleteReferencePack(const QString& packId) {
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        return;
    }
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray pidUtf8 = packId.trimmed().toUtf8();
    const bool ro = m_library->readOnly();
    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e4_delete_reference_pack_async,
        [this, deletedId = packId.trimmed()](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("删除参考包失败：%1").arg(res.message), QStringLiteral("error"));
                return;
            }
            const QVariantMap curPack = m_activeReferencePack.value(QStringLiteral("pack")).toMap();
            if (curPack.value(QStringLiteral("id")).toString() == deletedId) {
                m_activeReferencePack.clear();
            }
            emit referencePacksChanged();
            refreshReferencePacks();
            showToast(tr("参考包已删除（原素材保留）"), QStringLiteral("info"));
        },
        dbUtf8.constData(), ro, pidUtf8.constData());
}

void AiMcpController::syncReferencePackFromBoardFrame(const QString& boardId,
                                                      const QString& frameNodeId,
                                                      const QString& customName) {
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        return;
    }
    QJsonObject payload;
    payload.insert(QStringLiteral("boardId"), boardId.trimmed());
    if (!frameNodeId.trimmed().isEmpty()) {
        payload.insert(QStringLiteral("frameNodeId"), frameNodeId.trimmed());
    }
    if (!customName.trimmed().isEmpty()) {
        payload.insert(QStringLiteral("name"), customName.trimmed());
    }
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray body = JsonUtil::toCompact(payload);
    const bool ro = m_library->readOnly();
    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e4_sync_pack_from_board_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("同步参考包失败：%1").arg(res.message), QStringLiteral("error"));
                return;
            }
            m_activeReferencePack = JsonUtil::parseObject(res.payloadJsonUtf8).toVariantMap();
            m_referencePackModalOpen = true;
            emit referencePacksChanged();
            refreshReferencePacks();
            showToast(tr("已将白板分区同步为 ReferencePack"), QStringLiteral("ok"));
        },
        dbUtf8.constData(), ro, body.constData());
}

void AiMcpController::exportReferencePack(const QString& packId, const QString& outputDir,
                                          const QString& format, int tileSize) {
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        return;
    }
    const QString dir = AppPaths::toCleanLocalPath(outputDir);
    if (dir.isEmpty()) {
        showToast(tr("请选择导出目录"), QStringLiteral("info"));
        return;
    }
    QJsonObject payload;
    payload.insert(QStringLiteral("packId"), packId.trimmed());
    payload.insert(QStringLiteral("outputDir"), dir);
    payload.insert(QStringLiteral("format"), format.trimmed().isEmpty() ? QStringLiteral("png") : format.trimmed());
    payload.insert(QStringLiteral("tileSize"), std::clamp(tileSize, 192, 1024));
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray body = JsonUtil::toCompact(payload);

    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e4_export_reference_pack_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("导出参考拼图失败：%1").arg(res.message), QStringLiteral("error"));
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            const QString collage = obj.value(QStringLiteral("collagePath")).toString();
            showToast(tr("已导出参考拼图与 JSON：%1").arg(collage), QStringLiteral("ok"));
        },
        dbUtf8.constData(), body.constData());
}

void AiMcpController::feedReferencePackToComfyUi(const QString& packId, const QString& workflowId,
                                                 const QString& promptOverride) {
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        return;
    }
    if (m_generatingImage) return;
    m_generatingImage = true;
    emit genStateChanged();

    QJsonObject payload;
    payload.insert(QStringLiteral("packId"), packId.trimmed());
    if (!workflowId.trimmed().isEmpty()) {
        payload.insert(QStringLiteral("workflowId"), workflowId.trimmed());
    }
    if (!promptOverride.trimmed().isEmpty()) {
        payload.insert(QStringLiteral("promptOverride"), promptOverride.trimmed());
    }
    const QByteArray cfgUtf8 = m_configDir.toUtf8();
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray body = JsonUtil::toCompact(payload);
    const bool ro = m_library->readOnly();

    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e4_feed_pack_to_comfyui_async,
        [this](const FfiCallResult& res) {
            m_generatingImage = false;
            emit genStateChanged();
            if (!res.isOk()) {
                showToast(tr("投喂 ComfyUI 失败：%1").arg(res.message), QStringLiteral("error"));
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            const int cnt = static_cast<int>(obj.value(QStringLiteral("generatedAssetIds")).toArray().size());
            showToast(tr("ComfyUI 已完成生图并入库 %n 张结果", nullptr, cnt), QStringLiteral("ok"));
        },
        cfgUtf8.constData(), dbUtf8.constData(), ro, body.constData());
}

void AiMcpController::refreshWatchInboxes() {
    if (!m_engine || !m_engine->engineHandle().isValid()) return;
    if (!m_library || !m_library->libraryOpen() || m_library->currentDbPath().isEmpty()) {
        m_watchInboxes.clear();
        m_watchInboxStatuses.clear();
        emit watchInboxesChanged();
        return;
    }
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e4_list_watch_inboxes_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) return;
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            m_watchInboxes = JsonUtil::toVariantMapList(obj.value(QStringLiteral("rules")).toArray());
            m_watchInboxStatuses =
                JsonUtil::toVariantMapList(obj.value(QStringLiteral("statuses")).toArray());
            emit watchInboxesChanged();
        },
        dbUtf8.constData());
}

void AiMcpController::setWatchInboxModalOpen(bool open) {
    if (m_watchInboxModalOpen == open) return;
    m_watchInboxModalOpen = open;
    emit watchInboxesChanged();
    if (open) {
        refreshWatchInboxes();
    }
}

void AiMcpController::saveWatchInbox(const QString& ruleId, const QString& name,
                                     const QString& watchPath, const QString& importMode,
                                     const QString& targetFolderId, const QString& autoTagsCsv,
                                     bool autoParseAi, bool autoStackBatch, bool enabled) {
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        return;
    }
    QJsonArray tagsArr;
    const QStringList parts =
        autoTagsCsv.split(QRegularExpression(QStringLiteral("[,，]")), Qt::SkipEmptyParts);
    for (const QString& part : parts) {
        const QString t = part.trimmed();
        if (!t.isEmpty()) tagsArr.append(t);
    }

    QJsonObject payload;
    if (!ruleId.trimmed().isEmpty()) {
        payload.insert(QStringLiteral("ruleId"), ruleId.trimmed());
    }
    payload.insert(QStringLiteral("name"), name.trimmed());
    payload.insert(QStringLiteral("watchPath"), AppPaths::toCleanLocalPath(watchPath));
    payload.insert(QStringLiteral("importMode"),
                   importMode.trimmed().isEmpty() ? QStringLiteral("copy") : importMode.trimmed());
    if (!targetFolderId.trimmed().isEmpty()) {
        payload.insert(QStringLiteral("targetFolderId"), targetFolderId.trimmed());
    }
    payload.insert(QStringLiteral("autoTags"), tagsArr);
    payload.insert(QStringLiteral("autoParseAi"), autoParseAi);
    payload.insert(QStringLiteral("autoStackBatch"), autoStackBatch);
    payload.insert(QStringLiteral("enabled"), enabled);

    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray body = JsonUtil::toCompact(payload);
    const bool ro = m_library->readOnly();
    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e4_save_watch_inbox_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("保存监听规则失败：%1").arg(res.message), QStringLiteral("error"));
                return;
            }
            refreshWatchInboxes();
            showToast(tr("Watch Inbox 规则已保存并生效"), QStringLiteral("ok"));
        },
        dbUtf8.constData(), ro, body.constData());
}

void AiMcpController::deleteWatchInbox(const QString& ruleId) {
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        return;
    }
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray ridUtf8 = ruleId.trimmed().toUtf8();
    const bool ro = m_library->readOnly();
    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e4_delete_watch_inbox_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("删除监听规则失败：%1").arg(res.message), QStringLiteral("error"));
                return;
            }
            refreshWatchInboxes();
            showToast(tr("已删除 Watch Inbox 监听规则"), QStringLiteral("info"));
        },
        dbUtf8.constData(), ro, ridUtf8.constData());
}

void AiMcpController::reloadWatchInboxes() {
    if (!m_engine || !m_engine->engineHandle().isValid()) return;
    const QString dbPathStr =
        (m_library && m_library->libraryOpen()) ? m_library->currentDbPath() : QString();
    const QByteArray dbUtf8 = dbPathStr.toUtf8();
    const bool ro = m_library && m_library->readOnly();
    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e4_reload_watch_inboxes_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) return;
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            m_watchInboxStatuses =
                JsonUtil::toVariantMapList(obj.value(QStringLiteral("statuses")).toArray());
            emit watchInboxesChanged();
        },
        FfiAsync::cStrOrNull(dbUtf8), ro);
}

void AiMcpController::scanWatchInboxNow(const QString& ruleId) {
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        return;
    }
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray ridUtf8 = ruleId.trimmed().toUtf8();
    const bool ro = m_library->readOnly();
    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e4_scan_watch_inbox_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("手动扫描目录失败：%1").arg(res.message), QStringLiteral("error"));
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            const int imported = static_cast<int>(obj.value(QStringLiteral("importedAssetIds")).toArray().size());
            const int skipped = obj.value(QStringLiteral("skippedDuplicates")).toInt(0);
            const int parsed = obj.value(QStringLiteral("aiParsedCount")).toInt(0);
            showToast(tr("扫描完成：新增 %n 张（解析 AI 参数 %1 张，跳过重复 %2 张）", nullptr, imported)
                          .arg(parsed)
                          .arg(skipped),
                      imported > 0 ? QStringLiteral("ok") : QStringLiteral("info"));
        },
        dbUtf8.constData(), ro, ridUtf8.constData());
}

void AiMcpController::rotateIngestToken() {
    if (!m_engine || !m_engine->engineHandle().isValid()) return;
    const QByteArray dirUtf8 = m_configDir.toUtf8();
    // 浏览器采集令牌属于全局配置（m_configDir），不应受素材库切换/关闭门控丢弃回调
    FfiAsync::dispatch(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e4_rotate_ingest_token_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("重置采集令牌失败：%1").arg(res.message), QStringLiteral("error"));
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            m_ingestToken = obj.value(QStringLiteral("ingestToken")).toString();
            const QString ep = obj.value(QStringLiteral("ingestEndpointBase")).toString();
            if (!ep.isEmpty()) m_ingestEndpointBase = ep;
            emit mcpStateChanged();
            showToast(tr("已生成新的浏览器采集令牌（不影响 MCP 主令牌）"), QStringLiteral("ok"));
        },
        dirUtf8.constData());
}

void AiMcpController::copyIngestToken() {
    if (QClipboard* cb = QGuiApplication::clipboard()) {
        cb->setText(m_ingestToken);
        showToast(tr("已复制浏览器采集令牌（Ingest Token）"), QStringLiteral("ok"));
    }
}

void AiMcpController::copyIngestEndpoint() {
    if (QClipboard* cb = QGuiApplication::clipboard()) {
        const QString ep = m_ingestEndpointBase.isEmpty()
                               ? QStringLiteral("http://127.0.0.1:%1").arg(m_mcpPort)
                               : m_ingestEndpointBase;
        cb->setText(ep);
        showToast(tr("已复制采集服务地址：%1").arg(ep), QStringLiteral("ok"));
    }
}

void AiMcpController::copyIngestPairingCode() {
    if (m_ingestToken.trimmed().isEmpty()) {
        showToast(tr("采集密钥尚未生成，请稍候或点击重置密钥"), QStringLiteral("error"));
        return;
    }
    if (QClipboard* cb = QGuiApplication::clipboard()) {
        const QString ep = m_ingestEndpointBase.isEmpty()
                               ? QStringLiteral("http://127.0.0.1:%1").arg(m_mcpPort)
                               : m_ingestEndpointBase;
        const QString code =
            QStringLiteral("miaopic-pair://v1?endpoint=%1&token=%2")
                .arg(QString::fromLatin1(QUrl::toPercentEncoding(ep)),
                     QString::fromLatin1(QUrl::toPercentEncoding(m_ingestToken.trimmed())));
        cb->setText(code);
        showToast(tr("已复制浏览器采集配对码（在扩展中粘贴即可一键配对）"),
                  QStringLiteral("ok"));
    }
}

}  // namespace miaopic
