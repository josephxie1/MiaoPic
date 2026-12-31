#include "controllers/SyncLanNotifier.h"

#include <QAbstractSocket>
#include <QCryptographicHash>
#include <QDateTime>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkAddressEntry>
#include <QNetworkInterface>
#include <QSet>
#include <QUuid>
#include <QtLogging>

#include <algorithm>

namespace miaopic {

namespace {

constexpr int kProtocolVersion = 1;
constexpr const char* kProtocolTag = "miaopic-sync";
constexpr int kMaxTrackedPeers = 256;

quint16 resolveInitialPort() {
    const QByteArray envVal = qgetenv("MIAOPIC_SYNC_UDP_PORT").trimmed();
    if (!envVal.isEmpty()) {
        bool ok = false;
        const uint parsed = envVal.toUInt(&ok);
        if (ok && parsed >= 1024 && parsed <= 65535) {
            return static_cast<quint16>(parsed);
        }
    }
    return SyncLanNotifier::kDefaultPort;
}

bool isEligibleLanInterface(const QNetworkInterface& iface) {
    if (!iface.isValid()) return false;
    const auto flags = iface.flags();
    if (!flags.testFlag(QNetworkInterface::IsUp) ||
        !flags.testFlag(QNetworkInterface::IsRunning) ||
        flags.testFlag(QNetworkInterface::IsLoopBack)) {
        return false;
    }
    for (const QNetworkAddressEntry& entry : iface.addressEntries()) {
        const QHostAddress ip = entry.ip();
        if (ip.protocol() == QAbstractSocket::IPv4Protocol && !ip.isLoopback()) {
            return true;
        }
    }
    return false;
}

}  // namespace

SyncLanNotifier::SyncLanNotifier(QObject* parent)
    : QObject(parent),
      m_multicastGroup(QString::fromLatin1(kDefaultMulticastGroup)),
      m_port(resolveInitialPort()),
      m_instanceId(QUuid::createUuid().toString(QUuid::Id128).left(16)) {}

SyncLanNotifier::~SyncLanNotifier() {
    stop();
}

QString SyncLanNotifier::computeChannelHash(const QString& rawChannelKey) {
    const QString trimmed = rawChannelKey.trimmed();
    if (trimmed.isEmpty()) return QString();
    const QByteArray digest = QCryptographicHash::hash(
        (QStringLiteral("miaopic-lan-sync-v1:") + trimmed).toUtf8(), QCryptographicHash::Sha256);
    return QString::fromLatin1(digest.toHex().left(32));
}

void SyncLanNotifier::setPortOverride(quint16 port) {
    if (port < 1024 || port == m_port) return;
    const bool wasActive = m_active;
    stop();
    m_port = port;
    if (wasActive && !m_channelHash.isEmpty()) {
        start();
    }
}

void SyncLanNotifier::configure(const QString& rawChannelKey, const QString& deviceId) {
    const QString nextHash = computeChannelHash(rawChannelKey);
    const QString nextDev = deviceId.trimmed();
    if (nextHash != m_channelHash) {
        m_channelHash = nextHash;
        m_seenSeqByInstance.clear();
    }
    m_deviceId = nextDev;
    if (m_channelHash.isEmpty()) {
        stop();
    }
}

bool SyncLanNotifier::start() {
    if (m_channelHash.isEmpty()) {
        stop();
        return false;
    }
    if (m_active && m_recvSocket != nullptr &&
        m_recvSocket->state() == QAbstractSocket::BoundState &&
        m_recvSocket->localPort() == m_port) {
        return true;
    }

    stop();

    m_recvSocket = new QUdpSocket(this);
    const bool bound = m_recvSocket->bind(
        QHostAddress::AnyIPv4, m_port,
        QAbstractSocket::ShareAddress | QAbstractSocket::ReuseAddressHint);
    if (!bound) {
        qWarning() << "[SyncLanNotifier] UDP bind failed on port" << m_port << ":"
                   << m_recvSocket->errorString() << "(falling back to periodic polling)";
        m_recvSocket->deleteLater();
        m_recvSocket = nullptr;
        setActive(false, false);
        return false;
    }

    connect(m_recvSocket, &QUdpSocket::readyRead, this, &SyncLanNotifier::onReadyRead);
    const bool joinedMulticast = joinAllLanMulticastInterfaces();
    ensureSendSocket();
    setActive(true, joinedMulticast);
    return true;
}

void SyncLanNotifier::stop() {
    if (m_recvSocket != nullptr) {
        if (m_multicastJoined) {
            for (const QNetworkInterface& iface : QNetworkInterface::allInterfaces()) {
                if (isEligibleLanInterface(iface) &&
                    iface.flags().testFlag(QNetworkInterface::CanMulticast)) {
                    m_recvSocket->leaveMulticastGroup(m_multicastGroup, iface);
                }
            }
            m_recvSocket->leaveMulticastGroup(m_multicastGroup);
        }
        m_recvSocket->close();
        m_recvSocket->deleteLater();
        m_recvSocket = nullptr;
    }
    if (m_sendSocket != nullptr) {
        m_sendSocket->close();
        m_sendSocket->deleteLater();
        m_sendSocket = nullptr;
    }
    m_seenSeqByInstance.clear();
    setActive(false, false);
}

bool SyncLanNotifier::retryBindIfInactive() {
    if (m_active || m_channelHash.isEmpty()) return m_active;
    return start();
}

bool SyncLanNotifier::joinAllLanMulticastInterfaces() {
    if (m_recvSocket == nullptr) return false;

    int joinedCount = 0;
    for (const QNetworkInterface& iface : QNetworkInterface::allInterfaces()) {
        if (!isEligibleLanInterface(iface) ||
            !iface.flags().testFlag(QNetworkInterface::CanMulticast)) {
            continue;
        }
        if (m_recvSocket->joinMulticastGroup(m_multicastGroup, iface)) {
            ++joinedCount;
        }
    }
    if (joinedCount == 0) {
        // 无多网卡接口或系统仅支持默认路由加组时回退默认接口
        if (m_recvSocket->joinMulticastGroup(m_multicastGroup)) {
            ++joinedCount;
        }
    }
    return joinedCount > 0;
}

bool SyncLanNotifier::ensureSendSocket() {
    if (m_sendSocket != nullptr && m_sendSocket->state() == QAbstractSocket::BoundState) {
        return true;
    }
    if (m_sendSocket != nullptr) {
        m_sendSocket->close();
        m_sendSocket->deleteLater();
        m_sendSocket = nullptr;
    }
    m_sendSocket = new QUdpSocket(this);
    if (!m_sendSocket->bind(QHostAddress::AnyIPv4, 0, QAbstractSocket::ShareAddress)) {
        m_sendSocket->deleteLater();
        m_sendSocket = nullptr;
        return false;
    }
    // 严格限制 TTL=1 仅在本地局域网内传播；开启回环支持同机多实例与集成测试（接收端按 instanceId 去重）
    m_sendSocket->setSocketOption(QAbstractSocket::MulticastTtlOption, 1);
    m_sendSocket->setSocketOption(QAbstractSocket::MulticastLoopbackOption, 1);
    return true;
}

bool SyncLanNotifier::notifyChange(int pushedOps) {
    if (m_channelHash.isEmpty()) return false;
    if (!ensureSendSocket()) return false;

    const quint64 seq = ++m_sendSeq;
    const QJsonObject msg{
        {QStringLiteral("v"), kProtocolVersion},
        {QStringLiteral("p"), QString::fromLatin1(kProtocolTag)},
        {QStringLiteral("ch"), m_channelHash},
        {QStringLiteral("dev"), m_deviceId.left(64)},
        {QStringLiteral("inst"), m_instanceId},
        {QStringLiteral("seq"), static_cast<qint64>(seq)},
        {QStringLiteral("ops"), qMax(0, pushedOps)},
        {QStringLiteral("ts"), QDateTime::currentMSecsSinceEpoch()},
    };
    const QByteArray payload = QJsonDocument(msg).toJson(QJsonDocument::Compact);
    if (payload.isEmpty() || payload.size() > kMaxDatagramBytes) return false;

    bool sentAny = false;
    int multicastSent = 0;
    QSet<QString> sentBroadcastTargets;

    for (const QNetworkInterface& iface : QNetworkInterface::allInterfaces()) {
        if (!isEligibleLanInterface(iface)) continue;
        const auto flags = iface.flags();
        if (flags.testFlag(QNetworkInterface::CanMulticast)) {
            m_sendSocket->setMulticastInterface(iface);
            if (m_sendSocket->writeDatagram(payload, m_multicastGroup, m_port) == payload.size()) {
                ++multicastSent;
                sentAny = true;
            }
        }
        if (flags.testFlag(QNetworkInterface::CanBroadcast)) {
            for (const QNetworkAddressEntry& entry : iface.addressEntries()) {
                if (entry.ip().protocol() != QAbstractSocket::IPv4Protocol) continue;
                const QHostAddress bcast = entry.broadcast();
                if (bcast.isNull() || bcast == QHostAddress::Broadcast ||
                    bcast.protocol() != QAbstractSocket::IPv4Protocol) {
                    continue;
                }
                const QString key = bcast.toString();
                if (sentBroadcastTargets.contains(key)) continue;
                sentBroadcastTargets.insert(key);
                if (m_sendSocket->writeDatagram(payload, bcast, m_port) == payload.size()) {
                    sentAny = true;
                }
            }
        }
    }

    if (multicastSent == 0) {
        if (m_sendSocket->writeDatagram(payload, m_multicastGroup, m_port) == payload.size()) {
            sentAny = true;
        }
    }
    if (m_sendSocket->writeDatagram(payload, QHostAddress::Broadcast, m_port) == payload.size()) {
        sentAny = true;
    }
    return sentAny;
}

QString SyncLanNotifier::statusSummary() const {
    if (!m_active) {
        return tr("定时保底模式（局域网 UDP 实时通知未启用）");
    }
    if (m_multicastJoined) {
        return tr("局域网 UDP 组播 + 广播实时通道已就绪（端口 %1）").arg(m_port);
    }
    return tr("局域网 UDP 广播实时通道已就绪（端口 %1）").arg(m_port);
}

void SyncLanNotifier::setActive(bool active, bool multicastJoined) {
    if (m_active == active && m_multicastJoined == multicastJoined) return;
    m_active = active;
    m_multicastJoined = multicastJoined;
    emit activeChanged();
}

void SyncLanNotifier::onReadyRead() {
    if (m_recvSocket == nullptr) return;
    // 单次事件循环最多处理 64 个报文，防止异常广播洪泛阻塞 GUI 主线程
    int budget = 64;
    while (m_recvSocket != nullptr && m_recvSocket->hasPendingDatagrams() && budget-- > 0) {
        const qint64 sz = m_recvSocket->pendingDatagramSize();
        if (sz <= 0 || sz > kMaxDatagramBytes) {
            // 读出并丢弃异常超大/空报文以排空接收队列
            QByteArray sink;
            sink.resize(static_cast<int>(std::clamp<qint64>(sz, 1, 1024)));
            m_recvSocket->readDatagram(sink.data(), sink.size());
            continue;
        }
        QByteArray buf;
        buf.resize(static_cast<int>(sz));
        const qint64 got = m_recvSocket->readDatagram(buf.data(), buf.size());
        if (got > 0) {
            buf.truncate(static_cast<int>(got));
            handleDatagram(buf);
        }
    }
}

void SyncLanNotifier::handleDatagram(const QByteArray& raw) {
    if (m_channelHash.isEmpty() || raw.isEmpty() || raw.size() > kMaxDatagramBytes) return;

    QJsonParseError err{};
    const QJsonDocument doc = QJsonDocument::fromJson(raw, &err);
    if (err.error != QJsonParseError::NoError || !doc.isObject()) return;

    const QJsonObject obj = doc.object();
    if (obj.value(QStringLiteral("v")).toInt(0) != kProtocolVersion) return;
    if (obj.value(QStringLiteral("p")).toString() != QLatin1String(kProtocolTag)) return;
    if (obj.value(QStringLiteral("ch")).toString() != m_channelHash) return;

    const QString senderInst = obj.value(QStringLiteral("inst")).toString().trimmed();
    if (senderInst.isEmpty() || senderInst == m_instanceId) return;

    const qint64 seqSigned = obj.value(QStringLiteral("seq")).toInteger(0);
    if (seqSigned <= 0) return;
    const quint64 seq = static_cast<quint64>(seqSigned);

    // 按发送实例序号去重：同一变更经组播 + 子网广播 + 全局广播多路抵达时仅放行首次
    if (const auto it = m_seenSeqByInstance.constFind(senderInst);
        it != m_seenSeqByInstance.constEnd() && seq <= it.value()) {
        return;
    }
    if (m_seenSeqByInstance.size() >= kMaxTrackedPeers) {
        m_seenSeqByInstance.clear();
    }
    m_seenSeqByInstance.insert(senderInst, seq);

    const QString senderDev = obj.value(QStringLiteral("dev")).toString().trimmed();
    const int ops = qMax(0, obj.value(QStringLiteral("ops")).toInt(0));
    emit remoteChangeNotified(senderDev, seq, ops);
}

}  // namespace miaopic
