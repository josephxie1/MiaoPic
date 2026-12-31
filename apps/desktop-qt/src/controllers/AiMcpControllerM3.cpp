#include "controllers/AiMcpController.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QUuid>

#include "controllers/AppShellController.h"
#include "controllers/BoardController.h"
#include "controllers/EngineController.h"
#include "controllers/LibraryController.h"
#include "miaopic_ffi.h"

namespace miaopic {

void AiMcpController::refreshComfyTemplates() {
    if (!m_engine || !m_engine->engineHandle().isValid()) return;
    if (!m_library || !m_library->libraryOpen() || m_library->currentDbPath().isEmpty()) {
        m_comfyTemplates.clear();
        emit comfyChanged();
        return;
    }
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_comfy_list_templates_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) return;
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            m_comfyTemplates =
                JsonUtil::toVariantMapList(obj.value(QStringLiteral("templates")).toArray());
            emit comfyChanged();
        },
        dbUtf8.constData());
}

void AiMcpController::importComfyTemplate(const QString& name, const QString& category,
                                          const QString& description,
                                          const QString& workflowJsonText) {
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        showToast(tr("请先打开一个素材库再导入 ComfyUI 工作流模板"),
                  QStringLiteral("info"));
        return;
    }
    const QJsonDocument doc = QJsonDocument::fromJson(workflowJsonText.toUtf8());
    if (!doc.isObject()) {
        showToast(tr("工作流必须为合法的 ComfyUI API Format JSON 对象"),
                  QStringLiteral("error"));
        return;
    }

    // 自动探测常见文本提示词与 LoadImage 节点生成初始槽位绑定
    const QJsonObject wf = doc.object();
    QJsonArray bindings;
    QJsonArray outNodes;
    bool boundPrompt = false;
    bool boundImage = false;
    bool boundSeed = false;

    for (auto it = wf.begin(); it != wf.end(); ++it) {
        const QString nodeId = it.key();
        const QJsonObject node = it.value().toObject();
        const QString cls = node.value(QStringLiteral("class_type")).toString();
        const QJsonObject inputs = node.value(QStringLiteral("inputs")).toObject();

        if (!boundPrompt && cls.contains(QStringLiteral("CLIPTextEncode"), Qt::CaseInsensitive) &&
            inputs.contains(QStringLiteral("text"))) {
            QJsonObject b;
            b.insert(QStringLiteral("paramKey"), QStringLiteral("prompt"));
            b.insert(QStringLiteral("label"), QStringLiteral("正向提示词"));
            b.insert(QStringLiteral("type"), QStringLiteral("string"));
            b.insert(QStringLiteral("nodeId"), nodeId);
            b.insert(QStringLiteral("inputKey"), QStringLiteral("text"));
            bindings.append(b);
            boundPrompt = true;
        }
        if (!boundImage && cls.contains(QStringLiteral("LoadImage"), Qt::CaseInsensitive) &&
            inputs.contains(QStringLiteral("image"))) {
            QJsonObject b;
            b.insert(QStringLiteral("paramKey"), QStringLiteral("referenceImage"));
            b.insert(QStringLiteral("label"), QStringLiteral("参考图"));
            b.insert(QStringLiteral("type"), QStringLiteral("asset_image"));
            b.insert(QStringLiteral("nodeId"), nodeId);
            b.insert(QStringLiteral("inputKey"), QStringLiteral("image"));
            bindings.append(b);
            boundImage = true;
        }
        if (!boundSeed && inputs.contains(QStringLiteral("seed"))) {
            QJsonObject b;
            b.insert(QStringLiteral("paramKey"), QStringLiteral("seed"));
            b.insert(QStringLiteral("label"), QStringLiteral("随机种子"));
            b.insert(QStringLiteral("type"), QStringLiteral("seed"));
            b.insert(QStringLiteral("nodeId"), nodeId);
            b.insert(QStringLiteral("inputKey"), QStringLiteral("seed"));
            b.insert(QStringLiteral("defaultValue"), -1);
            bindings.append(b);
            boundSeed = true;
        }
        if (cls.contains(QStringLiteral("SaveImage"), Qt::CaseInsensitive) ||
            cls.contains(QStringLiteral("PreviewImage"), Qt::CaseInsensitive)) {
            outNodes.append(nodeId);
        }
    }

    QJsonObject payload;
    payload.insert(QStringLiteral("name"), name.trimmed().isEmpty() ? tr("导入的工作流")
                                                                    : name.trimmed());
    payload.insert(QStringLiteral("category"),
                   category.trimmed().isEmpty() ? QStringLiteral("general") : category.trimmed());
    payload.insert(QStringLiteral("description"), description.trimmed());
    payload.insert(QStringLiteral("workflowJson"), wf);
    payload.insert(QStringLiteral("bindings"), bindings);
    payload.insert(QStringLiteral("outputNodes"), outNodes);

    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray payUtf8 = JsonUtil::toCompact(payload);
    const bool ro = m_library->readOnly();

    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_comfy_upsert_template_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("导入 ComfyUI 模板失败：%1").arg(res.message),
                          QStringLiteral("error"));
                return;
            }
            showToast(tr("已导入 ComfyUI 工作流模板"),
                      QStringLiteral("ok"));
            refreshComfyTemplates();
        },
        dbUtf8.constData(), ro, payUtf8.constData());
}

void AiMcpController::deleteComfyTemplate(const QString& templateId) {
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        return;
    }
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray tidUtf8 = templateId.toUtf8();
    const bool ro = m_library->readOnly();
    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_comfy_delete_template_async,
        [this](const FfiCallResult& res) {
            if (res.isOk()) {
                refreshComfyTemplates();
                showToast(tr("已删除工作流模板"), QStringLiteral("info"));
            }
        },
        dbUtf8.constData(), ro, tidUtf8.constData());
}

void AiMcpController::generateImage(const QString& provider, const QString& workflowId,
                                    const QString& prompt, const QString& negativePrompt,
                                    const QStringList& referenceAssetIds,
                                    bool placeOnCurrentBoard) {
    if (m_generatingImage || m_aiTaskRunning) {
        showToast(tr("当前已有 AI 生成或视觉任务在执行"), QStringLiteral("info"));
        return;
    }
    if (!m_engine || !m_engine->engineHandle().isValid() || !m_library || !m_library->libraryOpen()) {
        showToast(tr("请先打开一个素材库再执行 AI 生图"), QStringLiteral("info"));
        return;
    }

    QJsonObject req;
    req.insert(QStringLiteral("provider"), provider.isEmpty() ? QStringLiteral("cloud") : provider);
    if (!workflowId.trimmed().isEmpty()) {
        req.insert(QStringLiteral("workflowId"), workflowId.trimmed());
    }
    req.insert(QStringLiteral("prompt"), prompt.trimmed());
    if (!negativePrompt.trimmed().isEmpty()) {
        req.insert(QStringLiteral("negativePrompt"), negativePrompt.trimmed());
    }
    const QStringList refs = referenceAssetIds.isEmpty() ? m_selectedAssetIds : referenceAssetIds;
    req.insert(QStringLiteral("referenceAssetIds"), QJsonArray::fromStringList(refs));
    if (!m_library->activeFolderId().isEmpty()) {
        req.insert(QStringLiteral("folderId"), m_library->activeFolderId());
    }
    if (placeOnCurrentBoard && m_board && m_board->boardOpen() && !m_board->boardId().isEmpty()) {
        req.insert(QStringLiteral("placeOnBoardId"), m_board->boardId());
        const QStringList selNodes = m_board->selectedNodeIds();
        if (!selNodes.isEmpty()) {
            req.insert(QStringLiteral("anchorNodeId"), selNodes.first());
        }
    }

    m_generatingImage = true;
    m_aiTaskRunning = true;
    m_aiTaskIsGlobal = false;
    m_aiTaskLabel = tr("AI 生图 / ComfyUI");
    m_aiTaskDone = 0;
    m_aiTaskTotal = 1;
    m_aiTaskCurrentItem = tr("正在提交生图请求...");
    emit genStateChanged();
    emit aiTaskChanged();

    const QByteArray dirUtf8 = m_configDir.toUtf8();
    const QByteArray dbUtf8 = m_library->currentDbPath().toUtf8();
    const QByteArray reqUtf8 = JsonUtil::toCompact(req);
    const bool ro = m_library->readOnly();

    dispatchForLibrary(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_ai_generate_image_async,
        [this](const FfiCallResult& res) {
            m_generatingImage = false;
            m_aiTaskRunning = false;
            emit genStateChanged();
            emit aiTaskChanged();
            if (!res.isOk()) {
                showToast(tr("AI 生图失败：%1").arg(res.message),
                          QStringLiteral("error"));
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            const int cnt = obj.value(QStringLiteral("generatedAssetIds")).toArray().size();
            const int placed = obj.value(QStringLiteral("placedNodeIds")).toArray().size();
            //: %1 要么为空，要么是后缀「，已放入白板」
            showToast(tr("已生成 %n 张图片%1", nullptr, cnt)
                          //: 接在「已生成 N 张图片」后面的后缀
                          .arg(placed > 0 ? tr("，已放入白板") : QString()),
                      QStringLiteral("ok"));
        },
        dirUtf8.constData(), dbUtf8.constData(), ro, reqUtf8.constData());
}

void AiMcpController::saveExternalMcpServer(const QString& id, const QString& name,
                                            const QString& transport, const QString& endpoint,
                                            const QString& command, const QString& argsText,
                                            bool enabled, const QString& authToken) {
    if (!m_engine || !m_engine->engineHandle().isValid()) return;
    const QString effId = id.trimmed().isEmpty()
                              ? QStringLiteral("ext-%1").arg(
                                    QUuid::createUuid().toString(QUuid::Id128).left(8))
                              : id.trimmed();
    QJsonArray argsArr;
    for (const QString& tok : argsText.split(QLatin1Char(' '), Qt::SkipEmptyParts)) {
        argsArr.append(tok);
    }

    QJsonObject srv;
    srv.insert(QStringLiteral("id"), effId);
    srv.insert(QStringLiteral("name"),
               name.trimmed().isEmpty() ? tr("外部 MCP 服务") : name.trimmed());
    srv.insert(QStringLiteral("transport"),
               transport.trimmed().isEmpty() ? QStringLiteral("http") : transport.trimmed());
    srv.insert(QStringLiteral("endpoint"), endpoint.trimmed());
    srv.insert(QStringLiteral("command"), command.trimmed());
    srv.insert(QStringLiteral("args"), argsArr);
    srv.insert(QStringLiteral("enabled"), enabled);

    QJsonObject payload;
    payload.insert(QStringLiteral("server"), srv);
    if (!authToken.trimmed().isEmpty()) {
        payload.insert(QStringLiteral("authToken"), authToken.trimmed());
    }

    const QByteArray dirUtf8 = m_configDir.toUtf8();
    const QByteArray payUtf8 = JsonUtil::toCompact(payload);
    FfiAsync::dispatch(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_ext_mcp_save_server_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("保存外部 MCP 配置失败：%1").arg(res.message),
                          QStringLiteral("error"));
                return;
            }
            applyLoadedPayload(JsonUtil::parseObject(res.payloadJsonUtf8));
            showToast(tr("已添加外部 MCP 工具"),
                      QStringLiteral("ok"));
        },
        dirUtf8.constData(), payUtf8.constData());
}

void AiMcpController::deleteExternalMcpServer(const QString& serverId) {
    if (!m_engine || !m_engine->engineHandle().isValid()) return;
    const QByteArray dirUtf8 = m_configDir.toUtf8();
    const QByteArray sidUtf8 = serverId.toUtf8();
    FfiAsync::dispatch(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_ext_mcp_delete_server_async,
        [this](const FfiCallResult& res) {
            if (res.isOk()) {
                applyLoadedPayload(JsonUtil::parseObject(res.payloadJsonUtf8));
                showToast(tr("已移除外部 MCP 工具"), QStringLiteral("info"));
            }
        },
        dirUtf8.constData(), sidUtf8.constData());
}

void AiMcpController::testExternalMcpServer(const QString& serverId) {
    if (!m_engine || !m_engine->engineHandle().isValid()) return;
    const QByteArray dirUtf8 = m_configDir.toUtf8();
    const QByteArray sidUtf8 = serverId.toUtf8();
    FfiAsync::dispatch(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_ext_mcp_test_server_async,
        [this](const FfiCallResult& res) {
            if (!res.isOk()) {
                showToast(tr("外部 MCP 测试失败：%1").arg(res.message),
                          QStringLiteral("error"));
                return;
            }
            const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
            const bool ok = obj.value(QStringLiteral("ok")).toBool(false);
            showToast(obj.value(QStringLiteral("message")).toString(),
                      ok ? QStringLiteral("ok") : QStringLiteral("warn"));
        },
        dirUtf8.constData(), sidUtf8.constData());
}

}  // namespace miaopic
