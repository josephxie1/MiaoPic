#include "controllers/ImportController.h"

#include <QClipboard>
#include <QDir>
#include <QGuiApplication>
#include <QImage>
#include <QJsonObject>
#include <QMimeData>

#include "controllers/EngineController.h"
#include "controllers/LibraryController.h"
#include "miaopic_ffi.h"

namespace miaopic {

void ImportController::importUrls(const QList<QUrl>& urls, const QString& mode,
                                  const QString& targetFolderId) {
    QStringList localPaths;
    localPaths.reserve(urls.size());
    for (const QUrl& u : urls) {
        if (u.isLocalFile()) localPaths.append(QDir::toNativeSeparators(u.toLocalFile()));
    }
    if (localPaths.isEmpty()) {
        showToast(tr("未检测到有效的本地文件或文件夹路径"), QStringLiteral("info"));
        return;
    }
    importPaths(localPaths, mode, targetFolderId);
}

void ImportController::pasteFromClipboard(const QString& targetFolderId) {
    if (!ensureWritableLibrary()) return;
    QClipboard* cb = QGuiApplication::clipboard();
    if (cb == nullptr) return;

    if (const QMimeData* mime = cb->mimeData(); mime != nullptr && mime->hasUrls()) {
        QList<QUrl> localUrls;
        for (const QUrl& u : mime->urls()) {
            if (u.isLocalFile()) localUrls.append(u);
        }
        if (!localUrls.isEmpty()) {
            importUrls(localUrls, m_importMode, targetFolderId);
            return;
        }
    }

    const QImage img = cb->image();
    if (img.isNull()) {
        showToast(tr("剪贴板中没有可导入的图片或文件"), QStringLiteral("info"));
        return;
    }

    const QString effectiveFolder =
        !targetFolderId.isEmpty()
            ? targetFolderId
            : (m_libraryCtrl->activeSection() == QStringLiteral("folder")
                   ? m_libraryCtrl->activeFolderId()
                   : QString());
    const QString dbPathSnapshot = m_libraryCtrl->currentDbPath();
    const uint64_t epoch = m_libraryCtrl->libraryEpoch();

    // 在后台线程执行 PNG 编码（4K 截图编码需 100~400ms，严禁阻塞 GUI 线程）
    UiAsync::runOnPool(
        nullptr, this, [img]() { return encodeQImageToPngBytes(img); },
        [this, dbPathSnapshot, epoch, effectiveFolder](QByteArray pngBytes) {
            if (m_libraryCtrl == nullptr || m_libraryCtrl->libraryEpoch() != epoch ||
                m_libraryCtrl->currentDbPath() != dbPathSnapshot) {
                return;
            }
            if (pngBytes.isEmpty()) {
                showToast(tr("剪贴板位图编码 PNG 失败"), QStringLiteral("error"));
                return;
            }
            if (!ensureWritableLibrary()) {
                return;
            }
            FfiAsync::dispatchOrFail(
                m_engineCtrl->engineHandle(), m_engineCtrl->dispatcher(), this,
                miaopic_import_clipboard_async,
                [this, epoch](const FfiCallResult& res) {
                    if (m_libraryCtrl == nullptr || m_libraryCtrl->libraryEpoch() != epoch) {
                        return;
                    }
                    if (!res.isOk()) {
                        showToast(tr("剪贴板入库失败：") + res.message,
                                  QStringLiteral("error"));
                        emit importFailed(res.codeStr, res.message);
                        return;
                    }
                    const QJsonObject obj = JsonUtil::parseObject(res.payloadJsonUtf8);
                    const bool dup = obj.value(QStringLiteral("duplicate")).toBool();
                    const int w = obj.value(QStringLiteral("width")).toInt();
                    const int h = obj.value(QStringLiteral("height")).toInt();
                    showToast(dup ? tr("剪贴板图片已存在于素材库（已去重）")
                                  : tr("已从剪贴板入库（%1×%2 PNG）").arg(w).arg(h),
                              dup ? QStringLiteral("info") : QStringLiteral("ok"));
                    emit importCompleted(false, dup ? 0 : 1, 0, dup ? 1 : 0);
                    m_libraryCtrl->notifyDataMutated();
                },
                [this, epoch](const FfiCallResult& submit) {
                    if (m_libraryCtrl == nullptr || m_libraryCtrl->libraryEpoch() != epoch) {
                        return;
                    }
                    showToast(submit.message, QStringLiteral("error"));
                },
                dbPathSnapshot.toUtf8().constData(),
                reinterpret_cast<const uint8_t*>(pngBytes.constData()),
                static_cast<uintptr_t>(pngBytes.size()), nullptr,
                FfiAsync::cStrOrNull(effectiveFolder.toUtf8()));
        });
}

}  // namespace miaopic
