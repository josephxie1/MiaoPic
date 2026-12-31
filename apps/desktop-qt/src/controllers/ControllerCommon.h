#pragma once

#include <QBuffer>
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QJSEngine>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonValue>
#include <QMetaObject>
#include <QPointer>
#include <QQmlEngine>
#include <QRunnable>
#include <QSaveFile>
#include <QStandardPaths>
#include <QString>
#include <QStringList>
#include <QThreadPool>
#include <QUrl>
#include <QVariantList>
#include <QVariantMap>

#include <algorithm>
#include <cstdint>
#include <initializer_list>
#include <type_traits>
#include <utility>

#include "bridge/BridgeDispatcher.h"
#include "bridge/EngineHandle.h"

/// Eliminates duplicate QML_SINGLETON `setSingletonInstance` / `create` boilerplate
/// while keeping `Q_OBJECT` / `QML_ELEMENT` / `QML_SINGLETON` directly visible to `moc`.
#define MIAOPIC_QML_SINGLETON(ClassName)                                                           \
    static void setSingletonInstance(ClassName* instance) noexcept { singletonSlot() = instance; } \
    static ClassName* create(QQmlEngine* qmlEngine, QJSEngine* jsEngine) {                         \
        Q_UNUSED(qmlEngine);                                                                       \
        Q_UNUSED(jsEngine);                                                                        \
        ClassName* inst = singletonSlot();                                                         \
        Q_ASSERT(inst != nullptr);                                                                 \
        QJSEngine::setObjectOwnership(inst, QJSEngine::CppOwnership);                              \
        return inst;                                                                               \
    }                                                                                              \
    static ClassName*& singletonSlot() noexcept {                                                  \
        static_assert(!std::is_default_constructible_v<ClassName>,                                 \
                      "QML_SINGLETON must not be default-constructible");                          \
        static ClassName* slot = nullptr;                                                          \
        return slot;                                                                               \
    }                                                                                              \
    using QmlSingletonTag = ClassName

namespace miaopic {

namespace JsonUtil {

inline QJsonObject parseObject(const QByteArray& utf8) {
    const QJsonDocument doc = QJsonDocument::fromJson(utf8);
    return doc.isObject() ? doc.object() : QJsonObject{};
}
inline QJsonObject parseObject(const QString& text) { return parseObject(text.toUtf8()); }
inline QJsonArray parseArray(const QByteArray& utf8) {
    const QJsonDocument doc = QJsonDocument::fromJson(utf8);
    return doc.isArray() ? doc.array() : QJsonArray{};
}
inline QByteArray toCompact(const QJsonObject& obj) {
    return QJsonDocument(obj).toJson(QJsonDocument::Compact);
}
inline QByteArray toCompact(const QJsonArray& arr) {
    return QJsonDocument(arr).toJson(QJsonDocument::Compact);
}
inline QString toCompactString(const QJsonObject& obj) { return QString::fromUtf8(toCompact(obj)); }
inline QJsonValue nullableString(const QString& s) {
    return s.isEmpty() ? QJsonValue(QJsonValue::Null) : QJsonValue(s);
}
inline QVariantList toVariantMapList(const QJsonArray& arr) {
    QVariantList out;
    out.reserve(arr.size());
    for (const QJsonValue& v : arr) {
        if (v.isObject()) out.append(v.toObject().toVariantMap());
    }
    return out;
}
inline QStringList toStringList(const QJsonArray& arr) {
    QStringList out;
    out.reserve(arr.size());
    for (const QJsonValue& v : arr) {
        if (v.isString()) out.append(v.toString());
    }
    return out;
}
inline QJsonArray nonEmptyStringArray(const QStringList& list) {
    QJsonArray arr;
    for (const QString& s : list) {
        if (!s.isEmpty()) arr.append(s);
    }
    return arr;
}

}  // namespace JsonUtil

namespace JsonStore {

inline QJsonDocument readDocument(const QString& filePath) {
    if (filePath.isEmpty()) return {};
    QFile f(filePath);
    return f.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(f.readAll()) : QJsonDocument{};
}
inline QJsonObject readObject(const QString& filePath) {
    const QJsonDocument doc = readDocument(filePath);
    return doc.isObject() ? doc.object() : QJsonObject{};
}
inline QJsonArray readArray(const QString& filePath) {
    const QJsonDocument doc = readDocument(filePath);
    return doc.isArray() ? doc.array() : QJsonArray{};
}
inline bool writeAtomic(const QString& filePath, const QJsonDocument& doc) {
    if (filePath.isEmpty()) return false;
    QDir().mkpath(QFileInfo(filePath).absolutePath());
    QSaveFile f(filePath);
    if (!f.open(QIODevice::WriteOnly)) return false;
    f.write(doc.toJson(QJsonDocument::Indented));
    return f.commit();
}
inline bool writeAtomicJson(const QString& filePath, const QJsonObject& obj) {
    return writeAtomic(filePath, QJsonDocument(obj));
}
inline bool writeAtomicJson(const QString& filePath, const QJsonArray& arr) {
    return writeAtomic(filePath, QJsonDocument(arr));
}

}  // namespace JsonStore

namespace AppPaths {

inline QString findAncestorContaining(const QString& markerSubdir, int maxDepth = 7) {
    QDir probe(QCoreApplication::applicationDirPath());
    for (int depth = 0; depth < maxDepth; ++depth) {
        if (QDir(probe.filePath(markerSubdir)).exists()) {
            return probe.absolutePath();
        }
        if (!probe.cdUp()) break;
    }
    return {};
}

inline QString resolveConfigFile(const QString& customConfigDir, const QString& customFileName,
                                 const QString& defaultFileName,
                                 const QString& probeMarker = QStringLiteral("v3"),
                                 bool ensureParentDir = false) {
    const QString overrideDir = !customConfigDir.isEmpty()
                                    ? customConfigDir
                                    : qEnvironmentVariable("MIAOPIC_CONFIG_DIR");
    if (!overrideDir.isEmpty()) {
        if (ensureParentDir) QDir().mkpath(overrideDir);
        return QDir(overrideDir).filePath(customFileName);
    }
    if (const QString root = findAncestorContaining(probeMarker); !root.isEmpty()) {
        return QDir(root).filePath(QStringLiteral(".app-config/") + defaultFileName);
    }
    const QString appData = QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation);
    if (!appData.isEmpty()) {
        if (ensureParentDir) QDir().mkpath(appData);
        return QDir(appData).filePath(defaultFileName);
    }
    return QDir::home().filePath(QStringLiteral(".miaopic/") + defaultFileName);
}

inline QString toNativeLocalPath(const QString& input) {
    const QString trimmed = input.trimmed();
    if (trimmed.isEmpty()) return {};
    if (trimmed.startsWith(QStringLiteral("file:"), Qt::CaseInsensitive)) {
        const QUrl url(trimmed);
        if (url.isLocalFile()) return QDir::toNativeSeparators(url.toLocalFile());
    }
    return QDir::toNativeSeparators(trimmed);
}

inline QString toCleanLocalPath(const QString& input) {
    const QString trimmed = input.trimmed();
    if (trimmed.isEmpty()) return {};
    const QUrl url(trimmed);
    const QString raw = (url.isValid() && url.isLocalFile()) ? url.toLocalFile() : trimmed;
    return QDir::cleanPath(QDir::fromNativeSeparators(raw));
}

inline QString urlToNativePath(const QUrl& url) {
    return url.isLocalFile() ? QDir::toNativeSeparators(url.toLocalFile()) : url.toString();
}

inline QString canonicalPathKey(const QString& path) {
    return QDir::cleanPath(QDir::fromNativeSeparators(path)).toLower();
}

inline QString formatBytes(qint64 bytes) {
    if (bytes <= 0) return QStringLiteral("0 B");
    if (bytes < 1024) return QStringLiteral("%1 B").arg(bytes);
    if (bytes < 1024LL * 1024) return QStringLiteral("%1 KB").arg(bytes / 1024.0, 0, 'f', 1);
    if (bytes < 1024LL * 1024 * 1024) {
        return QStringLiteral("%1 MB").arg(bytes / (1024.0 * 1024.0), 0, 'f', 2);
    }
    return QStringLiteral("%1 GB").arg(bytes / (1024.0 * 1024.0 * 1024.0), 0, 'f', 2);
}

inline QString formatExportSuccessNotice(int exported, int failed, const QString& firstName) {
    QString msg;
    if (exported == 1 && !firstName.isEmpty()) {
        msg = QCoreApplication::translate("MiaoPic", "已成功导出 %1").arg(firstName);
    } else if (!firstName.isEmpty()) {
        //: %1 是第一张图片的文件名，%n 是导出总数
        msg = QCoreApplication::translate("MiaoPic", "已成功导出 %1 等 %n 张图片", nullptr, exported)
                  .arg(firstName);
    } else {
        msg = QCoreApplication::translate("MiaoPic", "已成功导出 %n 张图片", nullptr, exported);
    }
    if (failed > 0) {
        //: 接在「已成功导出…」提示后面的补充
        msg += QCoreApplication::translate("MiaoPic", "（失败 %n 张）", nullptr, failed);
    }
    return msg;
}

inline bool extensionsEquivalent(const QString& aLower, const QString& bLower) {
    if (aLower == bLower) return true;
    const auto pairMatch = [&](const char* x, const char* y) {
        return (aLower == QLatin1String(x) && bLower == QLatin1String(y)) ||
               (aLower == QLatin1String(y) && bLower == QLatin1String(x));
    };
    return pairMatch("jpg", "jpeg") || pairMatch("tif", "tiff");
}

inline bool isWindowsReservedStem(const QString& stemUpper) {
    static constexpr const char* kReserved[] = {
        "CON",  "PRN",  "AUX",  "NUL",  "COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7",
        "COM8", "COM9", "LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9",
    };
    return std::any_of(std::begin(kReserved), std::end(kReserved),
                       [&](const char* r) { return stemUpper == QLatin1String(r); });
}

inline QString sanitizeFileComponent(QString s) {
    for (QChar& ch : s) {
        const ushort code = ch.unicode();
        if (code < 0x20 || ch == u'<' || ch == u'>' || ch == u':' || ch == u'"' || ch == u'/' ||
            ch == u'\\' || ch == u'|' || ch == u'?' || ch == u'*') {
            ch = u'_';
        }
    }
    while (!s.isEmpty() && (s.endsWith(u' ') || s.endsWith(u'.'))) s.chop(1);
    return s.trimmed();
}

inline QString sanitizeFileName(const QString& rawName, const QString& fallbackExt,
                                const QString& fallbackFileName, bool enforceExt = false) {
    QString base = sanitizeFileComponent(QFileInfo(rawName.trimmed()).fileName());
    if (base.isEmpty() || base == QStringLiteral(".") || base == QStringLiteral("..")) {
        return fallbackFileName;
    }
    const qsizetype firstDot = base.indexOf(u'.');
    if (isWindowsReservedStem((firstDot > 0 ? base.left(firstDot) : base).toUpper())) {
        base.prepend(u'_');
    }
    QString cleanExt = fallbackExt.trimmed();
    while (cleanExt.startsWith(u'.')) cleanExt.remove(0, 1);
    if (!cleanExt.isEmpty()) {
        const QString existingSuffix = QFileInfo(base).suffix().toLower();
        if (existingSuffix.isEmpty() ||
            (enforceExt && !extensionsEquivalent(existingSuffix, cleanExt.toLower()))) {
            base += QLatin1Char('.') + cleanExt;
        }
    }
    return base;
}

}  // namespace AppPaths

namespace PropUtil {

template <typename T, typename Owner, typename Signal>
inline bool setAndEmit(T& member, const T& value, Owner* owner, Signal signal) {
    if (member == value) return false;
    member = value;
    (owner->*signal)();
    return true;
}

inline QString normalizeChoice(const QString& value, std::initializer_list<const char*> allowed,
                               const QString& fallback) {
    for (const char* opt : allowed) {
        if (value == QLatin1String(opt)) return value;
    }
    return fallback;
}

}  // namespace PropUtil

namespace FfiAsync {

inline const char* cStrOrNull(const QByteArray& utf8) noexcept {
    return utf8.isEmpty() ? nullptr : utf8.constData();
}

template <typename Receiver, typename SubmitFn, typename ReplyFn, typename FailFn>
inline FfiCallResult submit(BridgeDispatcher& dispatcher, Receiver* receiver, SubmitFn&& submitFn,
                            ReplyFn&& onReply, FailFn&& onSubmitFail) {
    const uint64_t reqId = dispatcher.registerRequest(receiver, std::forward<ReplyFn>(onReply));
    const FfiCallResult sub = FfiCallResult::takeRaw(
        submitFn(reqId, &BridgeDispatcher::onAsyncResult, dispatcher.callbackToken()));
    if (!sub.isOk()) {
        dispatcher.cancelRequest(reqId);
        onSubmitFail(sub);
    }
    return sub;
}

template <typename Receiver, typename FfiFn, typename ReplyFn, typename... Args>
inline FfiCallResult dispatch(EngineHandle& engine, BridgeDispatcher& dispatcher,
                              Receiver* receiver, FfiFn ffiFn, ReplyFn&& onReply, Args&&... args) {
    auto sharedReply = std::make_shared<std::decay_t<ReplyFn>>(std::forward<ReplyFn>(onReply));
    return submit(
        dispatcher, receiver,
        [&](uint64_t reqId, MiaoFfiAsyncCallback cb, void* tok) {
            return ffiFn(engine.raw(), reqId, std::forward<Args>(args)..., cb, tok);
        },
        [sharedReply](const FfiCallResult& res) { (*sharedReply)(res); },
        [sharedReply](const FfiCallResult& subFail) { (*sharedReply)(subFail); });
}

template <typename Receiver, typename FfiFn, typename GuardFn, typename ReplyFn, typename... Args>
inline FfiCallResult dispatchGuarded(EngineHandle& engine, BridgeDispatcher& dispatcher,
                                     Receiver* receiver, FfiFn ffiFn, GuardFn&& guardFn,
                                     ReplyFn&& onReply, Args&&... args) {
    struct Shared {
        std::decay_t<GuardFn> guard;
        std::decay_t<ReplyFn> reply;
    };
    auto shared = std::make_shared<Shared>(
        Shared{std::forward<GuardFn>(guardFn), std::forward<ReplyFn>(onReply)});
    return submit(
        dispatcher, receiver,
        [&](uint64_t reqId, MiaoFfiAsyncCallback cb, void* tok) {
            return ffiFn(engine.raw(), reqId, std::forward<Args>(args)..., cb, tok);
        },
        [shared](const FfiCallResult& res) {
            if (shared->guard()) shared->reply(res);
        },
        [shared](const FfiCallResult& subFail) {
            if (shared->guard()) shared->reply(subFail);
        });
}

template <typename Receiver, typename FfiFn, typename ReplyFn, typename FailFn, typename... Args>
inline FfiCallResult dispatchOrFail(EngineHandle& engine, BridgeDispatcher& dispatcher,
                                    Receiver* receiver, FfiFn ffiFn, ReplyFn&& onReply,
                                    FailFn&& onSubmitFail, Args&&... args) {
    return submit(
        dispatcher, receiver,
        [&](uint64_t reqId, MiaoFfiAsyncCallback cb, void* tok) {
            return ffiFn(engine.raw(), reqId, std::forward<Args>(args)..., cb, tok);
        },
        std::forward<ReplyFn>(onReply), std::forward<FailFn>(onSubmitFail));
}

template <typename Receiver, typename FfiFn, typename GuardFn, typename OkFn, typename ErrFn,
          typename... Args>
inline FfiCallResult dispatchJson(EngineHandle& engine, BridgeDispatcher& dispatcher,
                                  Receiver* receiver, FfiFn ffiFn, GuardFn&& guardFn, OkFn&& onOk,
                                  ErrFn&& onError, Args&&... args) {
    struct SharedCallbacks {
        std::decay_t<GuardFn> guard;
        std::decay_t<OkFn> ok;
        std::decay_t<ErrFn> err;
    };
    auto shared = std::make_shared<SharedCallbacks>(SharedCallbacks{
        std::forward<GuardFn>(guardFn),
        std::forward<OkFn>(onOk),
        std::forward<ErrFn>(onError),
    });
    return dispatchOrFail(
        engine, dispatcher, receiver, ffiFn,
        [shared](const FfiCallResult& res) {
            if (!shared->guard()) return;
            if (!res.isOk()) {
                shared->err(res);
                return;
            }
            shared->ok(JsonUtil::parseObject(res.payloadJsonUtf8));
        },
        [shared](const FfiCallResult& submitFail) {
            if (!shared->guard()) return;
            shared->err(submitFail);
        },
        std::forward<Args>(args)...);
}

}  // namespace FfiAsync

namespace UiAsync {

template <typename Receiver, typename Fn>
inline void postToGui(QPointer<Receiver> guard, Fn&& fn) {
    if (QObject* app = QCoreApplication::instance(); app != nullptr) {
        QMetaObject::invokeMethod(
            app,
            [guard, cb = std::forward<Fn>(fn)]() mutable {
                if (guard) cb();
            },
            Qt::QueuedConnection);
    }
}

template <typename Receiver, typename WorkFn, typename GuiFn>
inline void runOnPool(QThreadPool* pool, Receiver* receiver, WorkFn&& work, GuiFn&& onGui,
                      int priority = 0) {
    QThreadPool* target = pool != nullptr ? pool : QThreadPool::globalInstance();
    QPointer<Receiver> guard(receiver);
    target->start(
        QRunnable::create([guard, w = std::forward<WorkFn>(work),
                           cb = std::forward<GuiFn>(onGui)]() mutable {
            if constexpr (std::is_void_v<std::invoke_result_t<std::decay_t<WorkFn>&>>) {
                w();
                postToGui(guard, [cb = std::move(cb)]() mutable { cb(); });
            } else {
                auto result = w();
                postToGui(guard, [cb = std::move(cb), res = std::move(result)]() mutable {
                    cb(std::move(res));
                });
            }
        }),
        priority);
}

}  // namespace UiAsync

/// 将 QImage 编码为无损 PNG 字节流（可在后台线程调用，供剪贴板入库与白板粘贴复用）。
[[nodiscard]] inline QByteArray encodeQImageToPngBytes(const QImage& img) {
    if (img.isNull()) return {};
    QByteArray pngBytes;
    QBuffer buffer(&pngBytes);
    if (!buffer.open(QIODevice::WriteOnly) || !img.save(&buffer, "PNG")) return {};
    return pngBytes;
}

}  // namespace miaopic
