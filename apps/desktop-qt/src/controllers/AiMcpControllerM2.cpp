#include "controllers/AiMcpController.h"

#include <QJsonArray>

#include "controllers/AppShellController.h"
#include "controllers/EngineController.h"
#include "controllers/LibraryController.h"
#include "miaopic_ffi.h"

namespace miaopic {

void AiMcpController::setChatSidebarOpen(bool open) {
    if (m_chatSidebarOpen == open) return;
    m_chatSidebarOpen = open;
    emit chatSidebarOpenChanged();
    if (open) {
        refreshChatSessions();
        refreshSemanticStats();
    } else if (!m_chatBusy && !m_chatMessages.isEmpty()) {
        m_chatMessages.clear();
        emit chatStateChanged();
    }
}

void AiMcpController::refreshChatSessions() {
    if (!m_engine || !m_engine->engineHandle().isValid()) return;
    if (!m_library || !m_library->libraryOpen() || m_library->currentDbPath().isEmpty()) {
        m_chatSessions.clear();
        m_activeSessionId.clear();
        m_chatMessages.clear();
        emit chatStateChanged();
        return;
    }
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_ai_chat_list_sessions_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) return;
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            m_chatSessions =
                JsonUtil::toVariantMapList(obj.value(QStringLiteral("sessions")).toArray());
            bool activeExists = false;
            for (const QVariant& v : m_chatSessions) {
                if (v.toMap().value(QStringLiteral("id")).toString() == m_activeSessionId) {
                    activeExists = true;
                    break;
                }
            }
            if (!activeExists) {
                m_activeSessionId = m_chatSessions.isEmpty()
                                        ? QString()
                                        : m_chatSessions.first()
                                              .toMap()
                                              .value(QStringLiteral("id"))
                                              .toString();
            }
            emit chatStateChanged();
            if (!m_activeSessionId.isEmpty() && m_chatSidebarOpen) {
                loadSessionMessages(m_activeSessionId);
            } else if (!m_chatMessages.isEmpty()) {
                m_chatMessages.clear();
                emit chatStateChanged();
            }
        },
        dbUtf8.constData());
}

void AiMcpController::createChatSession(const QString& title) {
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        return;
    }
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray titleUtf8 = title.trimmed().toUtf8();
    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this,
        miaopic_ai_chat_create_session_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("新建对话失败：%1").arg(res.message),
                          QStringLiteral("error"));
                return;
            }
            const QJsonObject sess =
                JsonUtil::parseObject(res.payloadJsonUtf8).value(QStringLiteral("session")).toObject();
            m_activeSessionId = sess.value(QStringLiteral("id")).toString();
            m_chatMessages.clear();
            refreshChatSessions();
        },
        dbUtf8.constData(), titleUtf8.constData());
}

void AiMcpController::deleteChatSession(const QString& sessionId) {
    const QString sid = sessionId.trimmed();
    if (sid.isEmpty() || !m_engine || !m_engine->engineHandle().isValid() || !m_library ||
        !m_library->libraryOpen()) {
        return;
    }
    if (m_library->readOnly()) {
        showToast(tr("只读素材库禁止删除对话会话"), QStringLiteral("error"));
        return;
    }
    if (m_chatBusy && m_activeSessionId == sid) {
        showToast(tr("当前对话正在回复中，请稍后再删除"), QStringLiteral("info"));
        return;
    }
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray sidUtf8 = sid.toUtf8();
    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this,
        miaopic_ai_chat_delete_session_async,
        [this, sid](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("删除对话失败：%1").arg(res.message),
                          QStringLiteral("error"));
                return;
            }
            if (m_activeSessionId == sid) {
                m_activeSessionId.clear();
                m_chatMessages.clear();
                emit chatStateChanged();
            }
            refreshChatSessions();
            showToast(tr("已删除对话"), QStringLiteral("ok"));
        },
        dbUtf8.constData(), sidUtf8.constData());
}

void AiMcpController::selectChatSession(const QString& sessionId) {
    if (sessionId.isEmpty() || sessionId == m_activeSessionId) return;
    m_activeSessionId = sessionId;
    emit chatStateChanged();
    loadSessionMessages(sessionId);
}

void AiMcpController::loadSessionMessages(const QString& sessionId) {
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        return;
    }
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray sidUtf8 = sessionId.toUtf8();
    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_ai_chat_list_messages_async,
        [this, sessionId](const FfiCallResult& res) {
            if (!res.isOk() || m_activeSessionId != sessionId || !m_chatSidebarOpen) return;
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            m_chatMessages =
                JsonUtil::toVariantMapList(obj.value(QStringLiteral("messages")).toArray());
            emit chatStateChanged();
        },
        dbUtf8.constData(), sidUtf8.constData());
}

void AiMcpController::sendChatMessage(const QString& text, bool attachImages) {
    const QString clean = text.trimmed();
    if (clean.isEmpty() || m_chatBusy) return;
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        showToast(tr("请先打开一个素材库再与 AI 助手对话"), QStringLiteral("info"));
        return;
    }

    if (m_activeSessionId.isEmpty()) {
        m_chatBusy = true;
        m_chatStatusText = tr("正在创建对话...");
        emit chatBusyChanged();
        const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
        const QByteArray titleUtf8 = clean.left(24).toUtf8();
        dispatchForLibrary(
            m_engine->engineHandle(), m_engine->dispatcher(), this,
            miaopic_ai_chat_create_session_async,
            [this, clean, attachImages](const FfiCallResult& res) {
                if (!res.isOk()) {
                    m_chatBusy = false;
                    m_chatStatusText.clear();
                    emit chatBusyChanged();
                    showToast(tr("创建对话失败：%1").arg(res.message),
                              QStringLiteral("error"));
                    return;
                }
                const QJsonObject sess = JsonUtil::parseObject(res.payloadJsonUtf8)
                                             .value(QStringLiteral("session"))
                                             .toObject();
                const QString sid = sess.value(QStringLiteral("id")).toString();
                if (sid.isEmpty()) {
                    m_chatBusy = false;
                    m_chatStatusText.clear();
                    emit chatBusyChanged();
                    showToast(tr("创建对话失败：未返回会话 ID"),
                              QStringLiteral("error"));
                    return;
                }
                m_activeSessionId = sid;
                sendChatToSession(sid, clean, attachImages);
            },
            dbUtf8.constData(), titleUtf8.constData());
        return;
    }

    sendChatToSession(m_activeSessionId, clean, attachImages);
}

void AiMcpController::sendChatToSession(const QString& sessionId, const QString& text,
                                        bool attachImages) {
    // 发送内置 AI 对话前强制同步最新 UI 选区、当前文件夹与白板节点上下文（兼容本地 HTTP MCP 服务未运行场景）
    m_uiContextSyncTimer.stop();
    pushUiContextToRust(true);

    // 先在本地消息流乐观插入用户气泡
    QVariantMap userBubble;
    userBubble.insert(QStringLiteral("id"), QStringLiteral("pending_user"));
    userBubble.insert(QStringLiteral("role"), QStringLiteral("user"));
    userBubble.insert(QStringLiteral("content"), text);
    userBubble.insert(QStringLiteral("toolCalls"), QVariantList{});
    m_chatMessages.append(userBubble);
    m_chatBusy = true;
    m_chatStatusText = tr("正在连接模型...");
    emit chatStateChanged();
    emit chatBusyChanged();

    const QByteArray dirUtf8 = m_configDir.toUtf8();
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray sidUtf8 = sessionId.toUtf8();
    const QByteArray txtUtf8 = text.toUtf8();
    const bool ro = m_library->readOnly();

    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_ai_chat_send_async,
        [this, sessionId](const FfiCallResult& res) {
            m_chatBusy = false;
            m_chatStatusText.clear();
            emit chatBusyChanged();
            if (!m_chatSidebarOpen) {
                if (!m_chatMessages.isEmpty()) {
                    m_chatMessages.clear();
                    emit chatStateChanged();
                }
                return;
            }
            if (!res.isOk()) {
                if (m_activeSessionId == sessionId) {
                    QVariantMap errBubble;
                    errBubble.insert(QStringLiteral("id"), QStringLiteral("err_reply"));
                    errBubble.insert(QStringLiteral("role"), QStringLiteral("assistant"));
                    errBubble.insert(QStringLiteral("content"),
                                     tr("⚠️ 请求失败：%1").arg(res.message));
                    errBubble.insert(QStringLiteral("toolCalls"), QVariantList{});
                    m_chatMessages.append(errBubble);
                    emit chatStateChanged();
                }
                return;
            }
            refreshChatSessions();
        },
        dirUtf8.constData(), dbUtf8.constData(), ro, sidUtf8.constData(), txtUtf8.constData(),
        attachImages);
}

void AiMcpController::runVisionBatch(const QString& mode, const QStringList& assetIds) {
    if (m_aiTaskRunning) {
        showToast(tr("已有后台 AI 任务正在执行，请等待完成或先中止"),
                  QStringLiteral("info"));
        return;
    }
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        return;
    }
    const QStringList targets = assetIds.isEmpty() ? m_selectedAssetIds : assetIds;
    if (targets.isEmpty()) {
        showToast(tr("请先在画廊中选择至少 1 张素材"), QStringLiteral("info"));
        return;
    }

    m_aiTaskRunning = true;
    m_aiTaskIsGlobal = false;
    m_aiTaskLabel = tr("启动 AI 视觉分析...");
    m_aiTaskDone = 0;
    m_aiTaskTotal = targets.size();
    m_aiTaskCurrentItem.clear();
    emit aiTaskChanged();

    const QByteArray dirUtf8 = m_configDir.toUtf8();
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray modeUtf8 = mode.toUtf8();
    const QByteArray idsUtf8 = JsonUtil::toCompact(QJsonArray::fromStringList(targets));
    const bool ro = m_library->readOnly();

    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_ai_vision_batch_async,
        [this](const FfiCallResult& res) {
            m_aiTaskRunning = false;
            emit aiTaskChanged();
            if (!res.isOk()) {
                showToast(tr("AI 视觉任务失败：%1").arg(res.message),
                          QStringLiteral("error"));
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            const int okCnt = obj.value(QStringLiteral("processed")).toInt(0);
            const int failCnt = obj.value(QStringLiteral("failed")).toInt(0);
            const bool cancelled = obj.value(QStringLiteral("cancelled")).toBool(false);
            //: %1 是「任务已中止」或「AI 视觉整理完成」；%2 为空，或是「，失败 N 项」
            showToast(tr("%1：成功 %n 项%2", nullptr, okCnt)
                          .arg(cancelled ? tr("任务已中止") : tr("AI 视觉整理完成"),
                               //: 拼在结果提示末尾的补充，前面是「…成功 N 项」或「…N 项已向量化」
                               failCnt > 0 ? tr("，失败 %n 项", nullptr, failCnt) : QString()),
                      failCnt > 0 ? QStringLiteral("warn") : QStringLiteral("ok"));
            refreshBatches();
        },
        dirUtf8.constData(), dbUtf8.constData(), ro, modeUtf8.constData(), idsUtf8.constData());
}

void AiMcpController::buildSemanticIndex(const QStringList& assetIds) {
    if (m_aiTaskRunning) {
        showToast(tr("已有后台 AI 任务正在执行"), QStringLiteral("info"));
        return;
    }
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        return;
    }

    m_aiTaskRunning = true;
    m_aiTaskIsGlobal = false;
    m_aiTaskLabel = tr("构建语义向量索引");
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
        m_engine->engineHandle(), m_engine->dispatcher(), this,
        miaopic_ai_build_semantic_index_async,
        [this](const FfiCallResult& res) {
            m_aiTaskRunning = false;
            emit aiTaskChanged();
            if (!res.isOk()) {
                showToast(tr("语义索引构建失败：%1").arg(res.message),
                          QStringLiteral("error"));
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            const int indexed = obj.value(QStringLiteral("indexed")).toInt(0);
            const int failed = obj.value(QStringLiteral("failed")).toInt(0);
            //: %1 为空，或是「，失败 N 项」
            showToast(tr("语义索引已更新：%n 项已向量化%1", nullptr, indexed)
                          //: 拼在结果提示末尾的补充，前面是「…成功 N 项」或「…N 项已向量化」
                          .arg(failed > 0 ? tr("，失败 %n 项", nullptr, failed) : QString()),
                      failed > 0 ? QStringLiteral("warn") : QStringLiteral("ok"));
            refreshSemanticStats();
        },
        dirUtf8.constData(), dbUtf8.constData(), ro, FfiAsync::cStrOrNull(idsUtf8));
}

void AiMcpController::refreshSemanticStats() {
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        m_semanticStats.clear();
        emit semanticStatsChanged();
        return;
    }
    const QByteArray dirUtf8 = m_configDir.toUtf8();
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_ai_semantic_stats_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) return;
            m_semanticStats = JsonUtil::parseObject(res.payloadJsonUtf8).toVariantMap();
            emit semanticStatsChanged();
        },
        dirUtf8.constData(), dbUtf8.constData());
}

void AiMcpController::cancelAiTask() {
    miaopic_ai_cancel_bg_task();
    showToast(tr("正在中止当前 AI 后台任务..."), QStringLiteral("info"));
}

void AiMcpController::runNlSearch(const QString& naturalQuery) {
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        return;
    }
    const QString clean = naturalQuery.trimmed();
    if (clean.isEmpty()) return;

    const uint64_t seq = ++m_nlSearchSeq;
    m_nlSearching = true;
    emit nlSearchChanged();

    const QByteArray dirUtf8 = m_configDir.toUtf8();
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray qUtf8 = clean.toUtf8();
    const QByteArray fidUtf8 = (m_library->activeSection() == QStringLiteral("folder"))
                                   ? m_library->activeFolderId().toUtf8()
                                   : QByteArray();

    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_ai_nl_search_async,
        [this, seq](const FfiCallResult& res) {
            if (seq != m_nlSearchSeq) return;
            m_nlSearching = false;
            if (!res.isOk()) {
                emit nlSearchChanged();
                showToast(tr("AI 自然语言搜索失败：%1").arg(res.message),
                          QStringLiteral("error"));
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            emit nlSearchChanged();

            const QStringList ids =
                JsonUtil::toStringList(obj.value(QStringLiteral("assetIds")).toArray());
            const bool usedVisual = obj.value(QStringLiteral("usedVisual")).toBool(false);
            const bool usedTextVec = obj.value(QStringLiteral("usedTextVec")).toBool(false);
            const QString notice = obj.value(QStringLiteral("notice")).toString().trimmed();
            const QString origQuery =
                obj.value(QStringLiteral("originalQuery")).toString().trimmed();
            const QString omni = obj.value(QStringLiteral("omniQuery")).toString().trimmed();
            const QString sem = obj.value(QStringLiteral("semanticQuery")).toString().trimmed();
            const QString explanation =
                obj.value(QStringLiteral("explanation")).toString().trimmed();
            const int total = obj.value(QStringLiteral("total")).toInt(static_cast<int>(ids.size()));

            if (usedVisual || usedTextVec) {
                if (!ids.isEmpty()) {
                    const QString baseLabel = !sem.isEmpty() ? sem : origQuery;
                    const QString label = !omni.isEmpty()
                                              ? /*: %1 是相似搜索的名称，%2 是附加的搜索条件。英语在左括号前加一个空格并用半角括号 */ tr("%1（%2）").arg(baseLabel, omni)
                                              : (!origQuery.isEmpty() ? origQuery : baseLabel);
                    if (m_shell) m_shell->setActivePage(QStringLiteral("gallery"));
                    if (m_library) {
                        m_library->setSimilarFilter(ids, label, QStringLiteral("visual-text"));
                    }
                    if (!notice.isEmpty()) {
                        showToast(notice, QStringLiteral("info"));
                    } else if (ids.size() > LibraryController::kSimilarInitialPageSize) {
                        showToast(tr("视觉搜图完成：共找到 %n 张匹配素材（先显示前 200 张，可点击「加载更多」每次追加 500 张）",
                                     nullptr, static_cast<int>(ids.size())),
                                  QStringLiteral("ok"));
                    } else {
                        showToast(tr("视觉搜图完成：找到 %n 张匹配素材", nullptr,
                                     static_cast<int>(ids.size())),
                                  QStringLiteral("ok"));
                    }
                } else {
                    if (m_library) m_library->clearSimilarFilter();
                    showToast(!notice.isEmpty()
                                  ? notice
                                  : tr("未找到与「%1」视觉匹配的素材").arg(origQuery),
                              QStringLiteral("info"));
                }
                return;
            }

            const QString combined = (!omni.isEmpty() && !sem.isEmpty())
                                         ? QStringLiteral("%1 %2").arg(omni, sem)
                                         : (!omni.isEmpty() ? omni : sem);
            if (!combined.isEmpty() && m_library) {
                m_library->setSearchQuery(combined);
            }
            if (!notice.isEmpty()) {
                showToast(notice, QStringLiteral("info"));
            } else {
                //: %1 是 AI 对本次检索条件的文字说明
                showToast(tr("检索完成：%1（命中 %n 项）", nullptr, total).arg(explanation),
                          QStringLiteral("ok"));
            }
        },
        dirUtf8.constData(), dbUtf8.constData(), qUtf8.constData(), FfiAsync::cStrOrNull(fidUtf8),
        static_cast<uint32_t>(0));
}

void AiMcpController::cancelNlSearch() {
    ++m_nlSearchSeq;
    if (!m_nlSearching) return;
    m_nlSearching = false;
    emit nlSearchChanged();
}

}  // namespace miaopic
