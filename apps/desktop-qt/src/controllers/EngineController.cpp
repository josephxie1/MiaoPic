#include "controllers/EngineController.h"

#include <QJsonDocument>
#include <QJsonObject>

namespace miaopic {

EngineController::EngineController(QObject* parent) : QObject(parent), m_dispatcher(this) {}

EngineController::~EngineController() {
    shutdown();
}

bool EngineController::initialize() {
    if (m_ready) {
        return true;
    }

    const FfiCallResult res = m_engine.initialize();
    if (!res.isOk()) {
        m_lastErrorCode = res.codeStr;
        m_lastErrorMessage = res.message;
        emit pingStateChanged();
        return false;
    }

    m_ready = true;
    m_lastErrorCode.clear();
    m_lastErrorMessage.clear();
    emit readyChanged();
    emit pingStateChanged();
    return true;
}

void EngineController::shutdown() {
    m_engine.shutdown();
    m_dispatcher.clearPending();
    m_inFlight = 0;
    setBusy(false);
    if (m_ready) {
        m_ready = false;
        emit readyChanged();
    }
}

void EngineController::ping(const QString& message, int waitMs) {
    if (!m_engine.isValid()) {
        m_lastErrorCode = QStringLiteral("ERR_INVALID_ARGS");
        m_lastErrorMessage = tr("引擎句柄尚未初始化");
        emit pingStateChanged();
        emit pingFailed(m_lastErrorCode, m_lastErrorMessage);
        return;
    }

    const uint32_t clampedWait = waitMs < 0 ? 0U : static_cast<uint32_t>(waitMs);
    ++m_inFlight;
    setBusy(true);
    emit pingStateChanged();

    FfiAsync::dispatchOrFail(
        m_engine, m_dispatcher, this, miaopic_engine_ping_async,
        [this](const FfiCallResult& result) { handlePingResponse(result); },
        [this](const FfiCallResult& submitRes) { handlePingResponse(submitRes); },
        message.toUtf8().constData(), clampedWait);
}

void EngineController::handlePingResponse(const FfiCallResult& result) {
    if (m_inFlight > 0) {
        --m_inFlight;
    }
    setBusy(m_inFlight > 0);

    if (!result.isOk()) {
        m_lastErrorCode = result.codeStr;
        m_lastErrorMessage = result.message;
        emit pingStateChanged();
        emit pingFailed(m_lastErrorCode, m_lastErrorMessage);
        return;
    }

    QJsonParseError parseError{};
    const QJsonDocument doc = QJsonDocument::fromJson(result.payloadJsonUtf8, &parseError);
    if (parseError.error != QJsonParseError::NoError || !doc.isObject()) {
        m_lastErrorCode = QStringLiteral("ERR_UNKNOWN");
        m_lastErrorMessage = parseError.errorString();
        emit pingStateChanged();
        emit pingFailed(m_lastErrorCode, m_lastErrorMessage);
        return;
    }

    const QJsonObject obj = doc.object();
    m_lastEngine = obj.value(QStringLiteral("engine")).toString();
    m_lastRuntime = obj.value(QStringLiteral("runtime")).toString();
    m_lastEcho = obj.value(QStringLiteral("echo")).toString();
    m_lastWaitedMs = obj.value(QStringLiteral("waitedMs")).toDouble();
    m_lastPid = obj.value(QStringLiteral("pid")).toInteger();
    m_lastErrorCode.clear();
    m_lastErrorMessage.clear();
    ++m_pingCount;

    emit pingStateChanged();
    emit pingSucceeded(m_lastEngine, m_lastRuntime, m_lastWaitedMs, m_lastEcho);
}

void EngineController::setBusy(bool value) {
    PropUtil::setAndEmit(m_busy, value, this, &EngineController::busyChanged);
}

}  // namespace miaopic
