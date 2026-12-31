#include "controllers/AiMcpController.h"

#include <QJsonArray>
#include <QJsonObject>

#include "controllers/AppShellController.h"
#include "controllers/EngineController.h"
#include "controllers/LibraryController.h"
#include "miaopic_ffi.h"

namespace miaopic {

QString AiMcpController::mcpApprovalMode() const {
    const QString mode = m_mcpPermissions.value(QStringLiteral("approvalMode")).toString().trimmed();
    return mode.compare(QStringLiteral("trust"), Qt::CaseInsensitive) == 0
               ? QStringLiteral("trust")
               : QStringLiteral("strict_diff");
}

void AiMcpController::setMcpApprovalMode(const QString& mode) {
    const QString norm = mode.trimmed().compare(QStringLiteral("trust"), Qt::CaseInsensitive) == 0
                             ? QStringLiteral("trust")
                             : QStringLiteral("strict_diff");
    QVariantMap nextPerms = m_mcpPermissions;
    if (!nextPerms.contains(QStringLiteral("read"))) nextPerms.insert(QStringLiteral("read"), true);
    if (!nextPerms.contains(QStringLiteral("organize"))) nextPerms.insert(QStringLiteral("organize"), true);
    if (!nextPerms.contains(QStringLiteral("board"))) nextPerms.insert(QStringLiteral("board"), true);
    if (!nextPerms.contains(QStringLiteral("generateExport"))) nextPerms.insert(QStringLiteral("generateExport"), false);
    if (!nextPerms.contains(QStringLiteral("maxBatchItemsWithoutConfirm"))) {
        nextPerms.insert(QStringLiteral("maxBatchItemsWithoutConfirm"),
                         m_limitsConfig.value(QStringLiteral("maxBatchItemsWithoutConfirm"), 20));
    }
    nextPerms.insert(QStringLiteral("approvalMode"), norm);
    updateMcpSettings(m_mcpPort, m_mcpAutoStart, nextPerms);
    showToast(norm == QStringLiteral("trust")
                  ? tr("已切换为「自动保存」（小批量直接生效，随时可撤销）")
                  : tr("已切换为「先预览再保存」（外部 AI 修改前先弹窗确认）"),
              QStringLiteral("ok"));
}

void AiMcpController::refreshProposals(const QString& statusFilter) {
    if (!m_engine || !m_engine->engineHandle().isValid()) return;
    if (!m_library || !m_library->libraryOpen() || m_library->currentDbPath().isEmpty()) {
        m_pendingProposals.clear();
        m_pendingProposalCount = 0;
        m_activeProposal.clear();
        emit proposalsChanged();
        return;
    }
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray stUtf8 = statusFilter.trimmed().toUtf8();
    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e3_list_proposals_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) return;
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            m_pendingProposals =
                JsonUtil::toVariantMapList(obj.value(QStringLiteral("proposals")).toArray());
            m_pendingProposalCount = obj.value(QStringLiteral("pendingProposals")).toInt(
                static_cast<int>(m_pendingProposals.size()));
            if (obj.contains(QStringLiteral("pendingSuggestedTags"))) {
                m_suggestedTagCount = obj.value(QStringLiteral("pendingSuggestedTags")).toInt(m_suggestedTagCount);
                emit suggestedTagsChanged();
            }
            // 若当前活动提案已不在待审列表，更新为第一条待审提案
            const QString curId = m_activeProposal.value(QStringLiteral("id")).toString();
            bool found = false;
            for (const QVariant& v : m_pendingProposals) {
                const QVariantMap m = v.toMap();
                if (!curId.isEmpty() && m.value(QStringLiteral("id")).toString() == curId) {
                    m_activeProposal = m;
                    found = true;
                    break;
                }
            }
            if (!found) {
                m_activeProposal = m_pendingProposals.isEmpty() ? QVariantMap{} : m_pendingProposals.first().toMap();
            }
            emit proposalsChanged();
        },
        dbUtf8.constData(), FfiAsync::cStrOrNull(stUtf8), static_cast<uint32_t>(30));
}

void AiMcpController::openDiffPreview(const QString& proposalId) {
    if (!m_engine || !m_engine->engineHandle().isValid()) return;
    if (!m_library || !m_library->libraryOpen() || m_library->currentDbPath().isEmpty()) {
        showToast(tr("请先打开一个素材库"), QStringLiteral("info"));
        return;
    }
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray stUtf8 = QByteArrayLiteral("pending");
    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e3_list_proposals_async,
        [this, targetId = proposalId.trimmed()](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("加载待审提案失败：%1").arg(res.message), QStringLiteral("error"));
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            m_pendingProposals =
                JsonUtil::toVariantMapList(obj.value(QStringLiteral("proposals")).toArray());
            m_pendingProposalCount = obj.value(QStringLiteral("pendingProposals")).toInt(
                static_cast<int>(m_pendingProposals.size()));
            m_activeProposal.clear();
            if (!targetId.isEmpty()) {
                for (const QVariant& v : m_pendingProposals) {
                    const QVariantMap m = v.toMap();
                    if (m.value(QStringLiteral("id")).toString() == targetId) {
                        m_activeProposal = m;
                        break;
                    }
                }
            }
            if (m_activeProposal.isEmpty() && !m_pendingProposals.isEmpty()) {
                m_activeProposal = m_pendingProposals.first().toMap();
            }
            m_diffPreviewOpen = true;
            emit proposalsChanged();
        },
        dbUtf8.constData(), stUtf8.constData(), static_cast<uint32_t>(30));
}

void AiMcpController::setDiffPreviewOpen(bool open) {
    if (m_diffPreviewOpen == open) return;
    m_diffPreviewOpen = open;
    emit proposalsChanged();
    if (open) {
        refreshProposals();
    }
}

void AiMcpController::approveProposal(const QString& proposalId,
                                      const QVariantList& selectedIndices) {
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        return;
    }
    QJsonObject payload;
    payload.insert(QStringLiteral("proposalId"), proposalId.trimmed());
    if (!selectedIndices.isEmpty()) {
        QJsonArray idxArr;
        for (const QVariant& v : selectedIndices) {
            idxArr.append(v.toInt());
        }
        payload.insert(QStringLiteral("selectedIndices"), idxArr);
    }
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray body = JsonUtil::toCompact(payload);
    const bool ro = m_library->readOnly();

    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e3_approve_proposal_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("提交提案失败：%1").arg(res.message), QStringLiteral("error"));
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            const int applied = obj.value(QStringLiteral("appliedOps")).toInt(0);
            const int queued = obj.value(QStringLiteral("suggestedTagsQueued")).toInt(0);
            QString msg = tr("已应用 %n 项变更（可在操作记录中一键撤销）", nullptr, applied);
            if (queued > 0) {
                //: 接在「已应用 N 项变更（可在操作记录中一键撤销）」后面的补充分句
                msg += tr("，%n 个新标签已转入建议标签池", nullptr, queued);
            }
            showToast(msg, QStringLiteral("ok"));
            refreshProposals();
            refreshSuggestedTags();
            refreshBatches();
        },
        dbUtf8.constData(), ro, body.constData());
}

void AiMcpController::rejectProposal(const QString& proposalId) {
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        return;
    }
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray pidUtf8 = proposalId.trimmed().toUtf8();
    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e3_reject_proposal_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("拒绝提案失败：%1").arg(res.message), QStringLiteral("error"));
                return;
            }
            showToast(tr("已拒绝该变更提案，素材库未做修改"), QStringLiteral("info"));
            refreshProposals();
        },
        dbUtf8.constData(), pidUtf8.constData());
}

void AiMcpController::refreshSuggestedTags(const QString& statusFilter) {
    if (!m_engine || !m_engine->engineHandle().isValid()) return;
    if (!m_library || !m_library->libraryOpen() || m_library->currentDbPath().isEmpty()) {
        m_suggestedTags.clear();
        m_suggestedTagCount = 0;
        m_allowAiFreeTags = false;
        emit suggestedTagsChanged();
        return;
    }
    const uint64_t seq = ++m_suggestedTagsSeq;
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray stUtf8 = statusFilter.trimmed().toUtf8();
    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e3_list_suggested_tags_async,
        [this, seq, st = statusFilter.trimmed()](const FfiCallResult& res) {
            if (seq != m_suggestedTagsSeq) return;
            if (!res.isOk()) return;
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            m_suggestedTags =
                JsonUtil::toVariantMapList(obj.value(QStringLiteral("suggestedTags")).toArray());
            if (st.isEmpty() || st == QStringLiteral("pending")) {
                m_suggestedTagCount = static_cast<int>(m_suggestedTags.size());
            } else {
                int pending = 0;
                for (const QVariant& v : m_suggestedTags) {
                    if (v.toMap().value(QStringLiteral("status")).toString() == QStringLiteral("pending")) {
                        ++pending;
                    }
                }
                m_suggestedTagCount = pending;
            }
            const QJsonObject pol = obj.value(QStringLiteral("policy")).toObject();
            m_allowAiFreeTags = pol.value(QStringLiteral("allowAiFreeTags")).toBool(false);
            emit suggestedTagsChanged();
        },
        dbUtf8.constData(), FfiAsync::cStrOrNull(stUtf8), static_cast<uint32_t>(120));
}

void AiMcpController::setSuggestedTagsModalOpen(bool open) {
    if (m_suggestedTagsModalOpen == open) return;
    m_suggestedTagsModalOpen = open;
    emit suggestedTagsChanged();
    if (open) {
        refreshSuggestedTags();
    }
}

void AiMcpController::setAllowAiFreeTags(bool allow) {
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        return;
    }
    const QJsonObject payload{{QStringLiteral("allowAiFreeTags"), allow}};
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray body = JsonUtil::toCompact(payload);
    const bool ro = m_library->readOnly();
    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e3_set_taxonomy_policy_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("更新受控词表策略失败：%1").arg(res.message), QStringLiteral("error"));
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            m_allowAiFreeTags =
                obj.value(QStringLiteral("policy")).toObject().value(QStringLiteral("allowAiFreeTags")).toBool(false);
            emit suggestedTagsChanged();
            showToast(m_allowAiFreeTags
                          ? tr("已允许 AI 在本素材库自由创建新标签")
                          : tr("已开启严格受控词表：未命中标签将拦截至建议标签池"),
                      QStringLiteral("ok"));
        },
        dbUtf8.constData(), ro, body.constData());
}

void AiMcpController::acceptSuggestedTag(const QString& id, const QString& customName,
                                         const QString& groupName) {
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        return;
    }
    QJsonObject payload{
        {QStringLiteral("id"), id.trimmed()},
        {QStringLiteral("action"), QStringLiteral("accept")},
    };
    if (!customName.trimmed().isEmpty()) payload.insert(QStringLiteral("customName"), customName.trimmed());
    if (!groupName.trimmed().isEmpty()) payload.insert(QStringLiteral("groupName"), groupName.trimmed());

    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray body = JsonUtil::toCompact(payload);
    const bool ro = m_library->readOnly();
    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e3_resolve_suggested_tag_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("采纳建议标签失败：%1").arg(res.message), QStringLiteral("error"));
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            const QString name = obj.value(QStringLiteral("tagName")).toString();
            const int cnt = obj.value(QStringLiteral("updatedAssets")).toInt(0);
            showToast(tr("已采纳为正式标签「%1」并标记 %n 项素材", nullptr, cnt).arg(name),
                      QStringLiteral("ok"));
            refreshSuggestedTags();
            refreshBatches();
        },
        dbUtf8.constData(), ro, body.constData());
}

void AiMcpController::mapSuggestedTag(const QString& id, const QString& targetTagId) {
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        return;
    }
    const QJsonObject payload{
        {QStringLiteral("id"), id.trimmed()},
        {QStringLiteral("action"), QStringLiteral("map")},
        {QStringLiteral("targetTagId"), targetTagId.trimmed()},
    };
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray body = JsonUtil::toCompact(payload);
    const bool ro = m_library->readOnly();
    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e3_resolve_suggested_tag_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("映射标签失败：%1").arg(res.message), QStringLiteral("error"));
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            const QString name = obj.value(QStringLiteral("tagName")).toString();
            const int cnt = obj.value(QStringLiteral("updatedAssets")).toInt(0);
            showToast(tr("已映射到「%1」并记入别名表（更新 %n 项素材）", nullptr, cnt).arg(name),
                      QStringLiteral("ok"));
            refreshSuggestedTags();
            refreshBatches();
        },
        dbUtf8.constData(), ro, body.constData());
}

void AiMcpController::ignoreSuggestedTag(const QString& id) {
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        return;
    }
    const QJsonObject payload{
        {QStringLiteral("id"), id.trimmed()},
        {QStringLiteral("action"), QStringLiteral("ignore")},
    };
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray body = JsonUtil::toCompact(payload);
    const bool ro = m_library->readOnly();
    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e3_resolve_suggested_tag_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("忽略标签失败：%1").arg(res.message), QStringLiteral("error"));
                return;
            }
            showToast(tr("已忽略该候选标签"), QStringLiteral("info"));
            refreshSuggestedTags();
        },
        dbUtf8.constData(), ro, body.constData());
}

void AiMcpController::setCullingModalOpen(bool open) {
    if (m_cullingModalOpen == open) return;
    m_cullingModalOpen = open;
    emit cullingChanged();
    if (open && m_cullingClusters.isEmpty() && !m_cullingScanning) {
        scanCullingClusters();
    }
}

void AiMcpController::scanCullingClusters(double similarityThreshold, int maxHamming,
                                          bool includePhashFallback) {
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        return;
    }
    const uint64_t seq = ++m_cullingScanSeq;
    m_cullingScanning = true;
    emit cullingChanged();

    const QJsonObject opts{
        {QStringLiteral("similarityThreshold"), std::clamp(similarityThreshold, 0.75, 0.995)},
        {QStringLiteral("maxHamming"), std::clamp(maxHamming, 0, 20)},
        {QStringLiteral("maxClusters"), 80},
        {QStringLiteral("includePhashFallback"), includePhashFallback},
    };
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray body = JsonUtil::toCompact(opts);
    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e3_scan_culling_async,
        [this, seq](const FfiCallResult& res) {
            if (seq != m_cullingScanSeq) return;
            m_cullingScanning = false;
            if (!res.isOk()) {
                showToast(tr("近似废片扫描失败：%1").arg(res.message), QStringLiteral("error"));
                emit cullingChanged();
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            m_cullingReport = obj.toVariantMap();
            m_cullingClusters =
                JsonUtil::toVariantMapList(obj.value(QStringLiteral("clusters")).toArray());
            emit cullingChanged();
        },
        dbUtf8.constData(), body.constData());
}

void AiMcpController::applyCullingStackCover(const QStringList& assetIds,
                                             const QString& coverAssetId, const QString& title) {
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        return;
    }
    const QJsonObject payload{
        {QStringLiteral("action"), QStringLiteral("stack_cover")},
        {QStringLiteral("assetIds"), QJsonArray::fromStringList(assetIds)},
        {QStringLiteral("coverAssetId"), coverAssetId.trimmed()},
        {QStringLiteral("title"), title.trimmed()},
    };
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray body = JsonUtil::toCompact(payload);
    const bool ro = m_library->readOnly();
    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e3_apply_culling_action_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("收拢为素材叠失败：%1").arg(res.message), QStringLiteral("error"));
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            showToast(obj.value(QStringLiteral("summary")).toString(tr("已设为 Stack 封面并收拢")),
                      QStringLiteral("ok"));
            refreshBatches();
        },
        dbUtf8.constData(), ro, body.constData());
}

void AiMcpController::applyCullingTagCleanup(const QStringList& nonKeeperIds,
                                             const QString& tagName,
                                             const QString& targetFolderId) {
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        return;
    }
    QJsonObject payload{
        {QStringLiteral("action"), QStringLiteral("tag_cleanup")},
        {QStringLiteral("assetIds"), QJsonArray::fromStringList(nonKeeperIds)},
        {QStringLiteral("tagName"), tagName.trimmed().isEmpty() ? QStringLiteral("AI-待清理") : tagName.trimmed()},
    };
    if (!targetFolderId.trimmed().isEmpty()) {
        payload.insert(QStringLiteral("targetFolderId"), targetFolderId.trimmed());
    }
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray body = JsonUtil::toCompact(payload);
    const bool ro = m_library->readOnly();
    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_e3_apply_culling_action_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("标记待清理失败：%1").arg(res.message), QStringLiteral("error"));
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            showToast(obj.value(QStringLiteral("summary")).toString(tr("已打标 AI-待清理")),
                      QStringLiteral("ok"));
            refreshBatches();
        },
        dbUtf8.constData(), ro, body.constData());
}

}  // namespace miaopic
