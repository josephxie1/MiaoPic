#include "controllers/OrganizeController.h"

#include <QClipboard>
#include <QDateTime>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonObject>

#include <algorithm>

#include "controllers/AppShellController.h"
#include "controllers/EngineController.h"
#include "controllers/LibraryController.h"
#include "miaopic_ffi.h"

namespace miaopic {

OrganizeController::OrganizeController(QObject* parent) : QObject(parent) {}

void OrganizeController::initialize(EngineController* engineCtrl, LibraryController* libraryCtrl,
                                    AppShellController* shellCtrl) {
    m_engineCtrl = engineCtrl;
    m_libraryCtrl = libraryCtrl;
    m_shellCtrl = shellCtrl;
    if (m_libraryCtrl != nullptr) {
        connect(m_libraryCtrl, &LibraryController::libraryFlushBeforeSwitchRequested, this,
                [this]() {
                    if (m_shellCtrl != nullptr) m_shellCtrl->blurActiveTextInput();
                    flushNoteSync();
                });
        connect(m_libraryCtrl, &LibraryController::libraryAboutToSwitch, this, [this]() {
            if (m_shellCtrl != nullptr) m_shellCtrl->blurActiveTextInput();
            flushNoteSync();
            clearAssetDetail();
            cancelCardDrag();
        });
    }
}

void OrganizeController::loadAssetDetail(const QString& assetId) {
    if (assetId.isEmpty() || m_engineCtrl == nullptr || !m_engineCtrl->engineHandle().isValid() ||
        m_libraryCtrl == nullptr || !m_libraryCtrl->libraryOpen()) {
        clearAssetDetail();
        return;
    }

    const uint64_t seq = ++m_detailSeq;
    const uint64_t epoch = m_libraryCtrl->libraryEpoch();
    if (m_activeDetailAssetId != assetId) {
        // 切换素材时立即清空旧素材详情，防止异步回包前旧图主色/标签/EXIF 串台
        m_activeDetail.clear();
    }
    m_activeDetailAssetId = assetId;
    m_noteSaveState.clear();
    emit detailChanged();
    emit noteStateChanged();

    FfiAsync::dispatchOrFail(
        m_engineCtrl->engineHandle(), m_engineCtrl->dispatcher(), this, miaopic_asset_detail_async,
        [this, seq, epoch, assetId](const FfiCallResult& res) {
            if (seq != m_detailSeq || m_libraryCtrl == nullptr ||
                m_libraryCtrl->libraryEpoch() != epoch) {
                return;
            }
            if (!res.isOk()) {
                emit detailChanged();
                return;
            }
            const QJsonObject o = JsonUtil::parseObject(res.payloadJsonUtf8);
            if (o.isEmpty()) {
                m_activeDetail.clear();
                emit detailChanged();
                return;
            }
            QVariantMap map = o.toVariantMap();
            const int w = o.value(QStringLiteral("naturalWidth")).toInt();
            const int h = o.value(QStringLiteral("naturalHeight")).toInt();
            map.insert(QStringLiteral("dimensions"),
                       (w > 0 && h > 0) ? QStringLiteral("%1×%2 px").arg(w).arg(h)
                                        : QStringLiteral("—"));
            map.insert(QStringLiteral("fileSizeText"),
                       AppPaths::formatBytes(o.value(QStringLiteral("fileSize")).toInteger()));
            map.insert(QStringLiteral("importedAtText"),
                       formatTimestamp(o.value(QStringLiteral("importedAt")).toInteger()));
            map.insert(QStringLiteral("mtimeText"),
                       formatTimestamp(o.value(QStringLiteral("mtimeMs")).toInteger()));
            map.insert(QStringLiteral("extUpper"),
                       o.value(QStringLiteral("ext")).toString().toUpper());
            const bool isOffline = o.value(QStringLiteral("isOffline")).toBool();
            map.insert(QStringLiteral("thumbUrl"),
                       isOffline ? QString()
                                 : QStringLiteral("image://miaopic-thumb/asset/") + assetId);
            m_activeDetail = std::move(map);
            emit detailChanged();
        },
        [this](const FfiCallResult&) { emit detailChanged(); },
        m_libraryCtrl->currentDbPath().toUtf8().constData(), assetId.toUtf8().constData());
}

void OrganizeController::clearAssetDetail() {
    ++m_detailSeq;
    ++m_noteSeq;
    m_activeDetailAssetId.clear();
    m_activeDetail.clear();
    m_noteSaving = false;
    m_noteSaveState.clear();
    emit detailChanged();
    emit noteStateChanged();
}

void OrganizeController::setRating(const QStringList& assetIds, int rating) {
    if (assetIds.isEmpty() || !ensureWritable(QStringLiteral("setRating"))) return;
    const int clamped = std::clamp(rating, 0, 5);
    const QJsonObject req{
        {QStringLiteral("assetIds"), QJsonArray::fromStringList(assetIds)},
        {QStringLiteral("rating"), clamped},
    };
    dispatchOrg(
        miaopic_asset_update_meta_async, QStringLiteral("setRating"),
        tr("设置星标失败："), false,
        [this, assetIds, clamped](const QJsonObject& obj) {
            const int updated = obj.value(QStringLiteral("updated")).toInt();
            showToast(clamped == 0 ? tr("已清除 %n 项星标", nullptr, updated)
                                   : tr("已将 %n 项设为 %1 星", nullptr, updated).arg(clamped),
                      QStringLiteral("ok"));
            if (m_libraryCtrl != nullptr && m_libraryCtrl->patchAssetsRating(assetIds, clamped)) {
                if (!m_activeDetailAssetId.isEmpty() && assetIds.contains(m_activeDetailAssetId)) {
                    m_activeDetail.insert(QStringLiteral("rating"), clamped);
                    emit detailChanged();
                }
            } else {
                refreshAfterMutation(true);
            }
            emit mutationCompleted(QStringLiteral("setRating"), updated);
        },
        JsonUtil::toCompact(req).constData());
}

void OrganizeController::updateNote(const QString& assetId, const QString& note) {
    if (assetId.isEmpty() || !ensureWritable(QStringLiteral("updateNote"))) return;
    const uint64_t noteSeq = ++m_noteSeq;
    const uint64_t epoch = m_libraryCtrl->libraryEpoch();
    const QString dbPath = m_libraryCtrl->currentDbPath();
    m_hasPendingNote = true;
    m_pendingNoteDbPath = dbPath;
    m_pendingNoteAssetId = assetId;
    m_pendingNoteText = note;
    m_noteSaving = true;
    //: 备注编辑框旁的保存状态
    m_noteSaveState = tr("保存中...");
    emit noteStateChanged();

    const QJsonObject req{
        {QStringLiteral("assetIds"), QJsonArray{assetId}},
        {QStringLiteral("note"), note},
    };
    FfiAsync::dispatchOrFail(
        m_engineCtrl->engineHandle(), m_engineCtrl->dispatcher(), this,
        miaopic_asset_update_meta_async,
        [this, noteSeq, epoch, assetId, note](const FfiCallResult& res) {
            if (noteSeq != m_noteSeq || m_libraryCtrl == nullptr ||
                m_libraryCtrl->libraryEpoch() != epoch) {
                return;
            }
            m_hasPendingNote = false;
            m_pendingNoteDbPath.clear();
            m_pendingNoteAssetId.clear();
            m_pendingNoteText.clear();
            m_noteSaving = false;
            if (!res.isOk()) {
                //: 备注编辑框旁的保存状态
                m_noteSaveState = tr("保存失败");
                emit noteStateChanged();
                failMutation(QStringLiteral("updateNote"), tr("保存备注失败："), res);
                return;
            }
            if (m_activeDetailAssetId == assetId) {
                m_activeDetail.insert(QStringLiteral("note"), note);
                emit detailChanged();
            }
            //: 备注编辑框旁的保存状态
            m_noteSaveState = tr("已保存");
            emit noteStateChanged();
            if (m_libraryCtrl != nullptr && !m_libraryCtrl->patchAssetNote(assetId, note)) {
                m_libraryCtrl->notifyDataMutated();
            }
            emit mutationCompleted(QStringLiteral("updateNote"), 1);
        },
        [this, noteSeq](const FfiCallResult&) {
            if (noteSeq == m_noteSeq) {
                m_noteSaving = false;
                m_noteSaveState.clear();
                emit noteStateChanged();
            }
        },
        dbPath.toUtf8().constData(), JsonUtil::toCompact(req).constData());
}

void OrganizeController::flushNoteSync() {
    if (!m_hasPendingNote || m_pendingNoteDbPath.isEmpty() || m_pendingNoteAssetId.isEmpty()) {
        return;
    }
    if (m_libraryCtrl != nullptr &&
        (m_libraryCtrl->readOnly() ||
         (!m_libraryCtrl->currentDbPath().isEmpty() &&
          m_libraryCtrl->currentDbPath() != m_pendingNoteDbPath))) {
        m_hasPendingNote = false;
        m_pendingNoteDbPath.clear();
        m_pendingNoteAssetId.clear();
        m_pendingNoteText.clear();
        return;
    }
    const QByteArray dbUtf8 = m_pendingNoteDbPath.toUtf8();
    const QJsonObject req{
        {QStringLiteral("assetIds"), QJsonArray{m_pendingNoteAssetId}},
        {QStringLiteral("note"), m_pendingNoteText},
    };
    const QByteArray reqUtf8 = JsonUtil::toCompact(req);
    ++m_noteSeq;
    m_hasPendingNote = false;
    m_noteSaving = false;
    const FfiCallResult res = FfiCallResult::takeRaw(
        miaopic_asset_update_meta_sync(dbUtf8.constData(), reqUtf8.constData()));
    if (res.isOk()) {
        if (m_activeDetailAssetId == m_pendingNoteAssetId) {
            m_activeDetail.insert(QStringLiteral("note"), m_pendingNoteText);
            emit detailChanged();
        }
        if (m_libraryCtrl != nullptr &&
            m_libraryCtrl->currentDbPath() == m_pendingNoteDbPath) {
            (void)m_libraryCtrl->patchAssetNote(m_pendingNoteAssetId, m_pendingNoteText);
        }
        m_noteSaveState = tr("已保存");
        emit noteStateChanged();
    }
    m_pendingNoteDbPath.clear();
    m_pendingNoteAssetId.clear();
    m_pendingNoteText.clear();
}

void OrganizeController::updateSourceUrl(const QString& assetId, const QString& sourceUrl) {
    if (assetId.isEmpty() || !ensureWritable(QStringLiteral("updateSourceUrl"))) return;
    const QString trimmed = sourceUrl.trimmed();
    const QJsonObject req{
        {QStringLiteral("assetIds"), QJsonArray{assetId}},
        {QStringLiteral("sourceUrl"), trimmed},
    };
    dispatchOrg(
        miaopic_asset_update_meta_async, QStringLiteral("updateSourceUrl"),
        tr("保存来源链接失败："), false,
        [this, assetId, trimmed](const QJsonObject&) {
            if (m_activeDetailAssetId == assetId) {
                m_activeDetail.insert(QStringLiteral("sourceUrl"), trimmed);
                emit detailChanged();
            }
            showToast(trimmed.isEmpty() ? tr("已清空来源链接")
                                        : tr("已更新来源链接"),
                      QStringLiteral("ok"));
            if (m_libraryCtrl == nullptr || !m_libraryCtrl->patchAssetSourceUrl(assetId, trimmed)) {
                refreshAfterMutation(false);
            }
            emit mutationCompleted(QStringLiteral("updateSourceUrl"), 1);
        },
        JsonUtil::toCompact(req).constData());
}

void OrganizeController::dispatchTagMutation(const QStringList& assetIds,
                                             const QStringList& tagNames, bool add) {
    const QString action = add ? QStringLiteral("addTags") : QStringLiteral("removeTags");
    if (assetIds.isEmpty() || tagNames.isEmpty() || !ensureWritable(action)) return;
    const QJsonObject req{
        {QStringLiteral("assetIds"), QJsonArray::fromStringList(assetIds)},
        {action, QJsonArray::fromStringList(tagNames)},
    };
    dispatchOrg(
        miaopic_asset_update_meta_async, action,
        add ? tr("添加标签失败：") : tr("移除标签失败："), false,
        [this, action](const QJsonObject& obj) {
            completeMutation(action, {}, true, obj.value(QStringLiteral("updated")).toInt());
        },
        JsonUtil::toCompact(req).constData());
}

void OrganizeController::copyTextToClipboard(const QString& text, const QString& label) {
    if (text.isEmpty()) return;
    if (QClipboard* cb = QGuiApplication::clipboard(); cb != nullptr) {
        cb->setText(text);
        showToast(label.isEmpty() ? tr("已复制：%1").arg(text)
                                  //: %1 是被复制内容的名称（如「正向提示词」），%2 是内容本身
                                  : tr("已复制 %1：%2").arg(label, text),
                  QStringLiteral("ok"));
    }
}

EngineHandle& OrganizeController::engineHandle() const { return m_engineCtrl->engineHandle(); }
BridgeDispatcher& OrganizeController::dispatcher() const { return m_engineCtrl->dispatcher(); }
uint64_t OrganizeController::currentEpoch() const { return m_libraryCtrl->libraryEpoch(); }
bool OrganizeController::isEpochCurrent(uint64_t epoch) const {
    return m_libraryCtrl != nullptr && m_libraryCtrl->libraryEpoch() == epoch;
}
QByteArray OrganizeController::currentDbUtf8() const { return m_libraryCtrl->currentDbPath().toUtf8(); }

void OrganizeController::completeMutation(const QString& action, const QString& toastMsg,
                                          bool reloadDetail, int affected, const QString& tone) {
    if (!toastMsg.isEmpty()) showToast(toastMsg, tone);
    refreshAfterMutation(reloadDetail);
    emit mutationCompleted(action, affected);
}

void OrganizeController::failMutation(const QString&, const QString& errPrefix,
                                      const FfiCallResult& res) {
    showToast(errPrefix + res.message, QStringLiteral("error"));
}

bool OrganizeController::ensureWritable(const QString&) {
    if (m_engineCtrl == nullptr || !m_engineCtrl->engineHandle().isValid() ||
        m_libraryCtrl == nullptr || !m_libraryCtrl->libraryOpen()) {
        return false;
    }
    if (m_libraryCtrl->readOnly()) {
        showToast(tr("当前素材库处于只读模式，禁止修改"), QStringLiteral("error"));
        return false;
    }
    return true;
}

void OrganizeController::refreshAfterMutation(bool reloadDetail) {
    if (m_libraryCtrl != nullptr) m_libraryCtrl->notifyDataMutated();
    if (reloadDetail && !m_activeDetailAssetId.isEmpty()) loadAssetDetail(m_activeDetailAssetId);
}

void OrganizeController::showToast(const QString& msg, const QString& tone) {
    if (m_shellCtrl != nullptr) m_shellCtrl->showToast(msg, tone);
}

QString OrganizeController::formatTimestamp(qint64 ms) {
    return ms <= 0 ? QStringLiteral("—")
                   : QDateTime::fromMSecsSinceEpoch(ms).toString(QStringLiteral("yyyy-MM-dd HH:mm"));
}

}  // namespace miaopic
