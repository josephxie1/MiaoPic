#include "controllers/PluginController.h"

#include <QCoreApplication>
#include <QDir>
#include <QJsonArray>
#include <QJsonObject>
#include <QStandardPaths>

#include "controllers/AppShellController.h"
#include "controllers/EngineController.h"
#include "controllers/LibraryController.h"
#include "controllers/OrganizeController.h"
#include "miaopic_ffi.h"

namespace miaopic {

namespace {

QString builtinMetaDisplayLabel(const QString& key) {
    // 表里存的是未翻译的原文（QT_TRANSLATE_NOOP 只做提取标记），取用时再翻译，语言切换后才能跟着变。
    static const QHash<QString, const char*> kLabels = {
        {QStringLiteral("ai.prompt"), QT_TRANSLATE_NOOP("MiaoPic", "正向提示词")},
        {QStringLiteral("ai.negative_prompt"), QT_TRANSLATE_NOOP("MiaoPic", "负向提示词")},
        //: AI 生图参数：生成这张图所用的模型（checkpoint）
        {QStringLiteral("ai.model"), QT_TRANSLATE_NOOP("MiaoPic", "生成模型")},
        {QStringLiteral("ai.sampler"), QT_TRANSLATE_NOOP("MiaoPic", "采样器")},
        {QStringLiteral("ai.steps"), QT_TRANSLATE_NOOP("MiaoPic", "迭代步数")},
        //: AI 生图参数：CFG scale（提示词引导强度）
        {QStringLiteral("ai.cfg"), QT_TRANSLATE_NOOP("MiaoPic", "CFG 引导")},
        {QStringLiteral("ai.seed"), QT_TRANSLATE_NOOP("MiaoPic", "随机种子")},
        //: AI 生图参数：生成这张图所用的软件，如 ComfyUI、Stable Diffusion WebUI
        {QStringLiteral("ai.engine"), QT_TRANSLATE_NOOP("MiaoPic", "生成引擎")},
        {QStringLiteral("ai.workflow_nodes"), QT_TRANSLATE_NOOP("MiaoPic", "工作流节点数")},
        {QStringLiteral("exif.make"), QT_TRANSLATE_NOOP("MiaoPic", "相机品牌")},
        {QStringLiteral("exif.model"), QT_TRANSLATE_NOOP("MiaoPic", "相机型号")},
        //: 照片 EXIF 信息里的 Software 字段
        {QStringLiteral("exif.software"), QT_TRANSLATE_NOOP("MiaoPic", "处理软件")},
        {QStringLiteral("exif.iso"), QT_TRANSLATE_NOOP("MiaoPic", "ISO 感光度")},
        {QStringLiteral("exif.exposure"), QT_TRANSLATE_NOOP("MiaoPic", "快门速度")},
        {QStringLiteral("exif.fnumber"), QT_TRANSLATE_NOOP("MiaoPic", "光圈 F 值")},
        {QStringLiteral("exif.focal_length"), QT_TRANSLATE_NOOP("MiaoPic", "焦距 (mm)")},
    };
    const char* const label = kLabels.value(key, nullptr);
    return label != nullptr ? QCoreApplication::translate("MiaoPic", label) : key;
}

QString normalizeExt(const QString& raw) {
    QString clean = raw.trimmed().toLower();
    if (clean.startsWith(QLatin1Char('.'))) clean.remove(0, 1);
    return clean;
}

bool matchesWhenExtensions(const QVariantMap& act, const QSet<QString>& normExts) {
    const QVariantList whenList = act.value(QStringLiteral("whenExtensions")).toList();
    if (whenList.isEmpty() || normExts.isEmpty()) return true;
    return std::any_of(whenList.cbegin(), whenList.cend(), [&](const QVariant& wv) {
        return normExts.contains(normalizeExt(wv.toString()));
    });
}

}  // namespace

PluginController::PluginController(QObject* parent) : QObject(parent) {
    m_progressEventHandle.bind(this);
}

PluginController::~PluginController() {
    m_progressEventHandle.invalidate();
}

void PluginController::initialize(EngineController* engineCtrl, LibraryController* libraryCtrl,
                                  OrganizeController* organizeCtrl, AppShellController* shellCtrl,
                                  const QString& customConfigDir) {
    m_engine = engineCtrl;
    m_library = libraryCtrl;
    m_organize = organizeCtrl;
    m_shell = shellCtrl;
    m_stateFilePath = AppPaths::resolveConfigFile(
        customConfigDir, QStringLiteral("plugin-state.json"),
        QStringLiteral("v3-plugin-state.json"));

    resolveDefaultDirs();
    loadDisabledIds();

    if (m_organize != nullptr) {
        connect(m_organize, &OrganizeController::detailChanged, this, [this]() {
            const QString aid = m_organize->activeDetailAssetId();
            if (aid.isEmpty()) {
                clearAssetMeta();
            } else if (aid != m_metaAssetId) {
                loadAssetMeta(aid);
            }
        });
    }
    if (m_library != nullptr) {
        connect(m_library, &LibraryController::libraryAboutToSwitch, this, [this]() {
            cancelAllRunningActionsSilent();
            clearAssetMeta();
            ++m_listReqSeq;
        });
        connect(m_library, &LibraryController::libraryStateChanged, this, [this]() {
            const QString dbKey = AppPaths::canonicalPathKey(currentDbPath());
            const uint64_t epoch = m_library->libraryEpoch();
            if (dbKey != m_lastListDbKey || epoch != m_lastListEpoch) {
                refreshPluginsInternal(false);
            }
            if (!m_metaAssetId.isEmpty()) loadAssetMeta(m_metaAssetId);
        });
    }
    refreshL3Codecs();
    refreshPluginsInternal(false);
}

void PluginController::setSearchDirs(const QStringList& officialDirs, const QStringList& userDirs,
                                     const QStringList& binDirs) {
    m_officialDirs = officialDirs;
    m_userDirs = userDirs;
    m_binDirs = binDirs;
    m_officialPluginsDir = officialDirs.isEmpty() ? QString() : officialDirs.first();
    m_userPluginsDir = userDirs.isEmpty() ? QString() : userDirs.first();
    emit pluginsChanged();
}

void PluginController::resolveDefaultDirs() {
    m_officialDirs.clear();
    m_userDirs.clear();
    m_binDirs.clear();

    const QString appDir = QCoreApplication::applicationDirPath();
    m_binDirs.append(appDir);

    QDir probe(appDir);
    const QStringList relCandidates{QStringLiteral("plugins-official"),
                                    QStringLiteral("v3/plugins-official")};
    for (int depth = 0; depth < 7; ++depth) {
        bool found = false;
        for (const QString& rel : relCandidates) {
            const QString cand = probe.filePath(rel);
            if (!QDir(cand).exists()) continue;
            m_officialPluginsDir = QDir(cand).absolutePath();
            m_officialDirs.append(m_officialPluginsDir);
            QDir rootDir(m_officialPluginsDir);
            rootDir.cdUp();
            for (const char* sub : {"target/debug", "target/release"}) {
                if (const QString bin = rootDir.filePath(QLatin1String(sub)); QDir(bin).exists()) {
                    m_binDirs.append(QDir(bin).absolutePath());
                }
            }
            found = true;
            break;
        }
        if (found || !probe.cdUp()) break;
    }

    if (const QString envUser = qEnvironmentVariable("MIAOPIC_PLUGINS_DIR").trimmed();
        !envUser.isEmpty()) {
        m_userPluginsDir = QDir(envUser).absolutePath();
        m_userDirs.append(m_userPluginsDir);
    }
    if (const QString appData = QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation);
        !appData.isEmpty()) {
        const QString defaultUserDir = QDir(appData).filePath(QStringLiteral("plugins"));
        if (m_userPluginsDir.isEmpty()) m_userPluginsDir = defaultUserDir;
        if (!m_userDirs.contains(defaultUserDir)) m_userDirs.append(defaultUserDir);
    }
}

QString PluginController::currentDbPath() const {
    return m_library != nullptr ? m_library->currentDbPath() : QString();
}

QString PluginController::pluginDataDirFor(const QString& pluginId) const {
    if (pluginId.isEmpty()) return {};
    const QString appData = QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation);
    return appData.isEmpty() ? QString() : QDir(appData).filePath(QStringLiteral("plugin-data/") + pluginId);
}

QString PluginController::resolveMetaLabel(const QString& key) const {
    if (const auto it = m_metaLabels.constFind(key); it != m_metaLabels.constEnd() && !it->isEmpty()) {
        return *it;
    }
    return builtinMetaDisplayLabel(key);
}

QJsonObject PluginController::baseRootsPayload() const {
    QStringList disabledList(m_disabledIds.cbegin(), m_disabledIds.cend());
    disabledList.sort();
    return {
        {QStringLiteral("officialDirs"), JsonUtil::nonEmptyStringArray(m_officialDirs)},
        {QStringLiteral("userDirs"), JsonUtil::nonEmptyStringArray(m_userDirs)},
        {QStringLiteral("binDirs"), JsonUtil::nonEmptyStringArray(m_binDirs)},
        {QStringLiteral("disabledIds"), JsonUtil::nonEmptyStringArray(disabledList)},
    };
}

void PluginController::setRunning(bool value, const QString& pluginId) {
    const QString nextId = value ? pluginId : QString();
    if (m_running == value && m_runningPluginId == nextId) return;
    m_running = value;
    m_runningPluginId = nextId;
    emit runningChanged();
}

void PluginController::adjustImportOps(int delta) {
    m_importOpCount = std::max(0, m_importOpCount + delta);
    PropUtil::setAndEmit(m_importing, (m_importOpCount > 0 || m_uninstallOpCount > 0), this,
                         &PluginController::importingChanged);
}

void PluginController::adjustUninstallOps(int delta) {
    m_uninstallOpCount = std::max(0, m_uninstallOpCount + delta);
    PropUtil::setAndEmit(m_importing, (m_importOpCount > 0 || m_uninstallOpCount > 0), this,
                         &PluginController::importingChanged);
}

void PluginController::showToast(const QString& text, const QString& tone) {
    if (m_shell != nullptr && !text.isEmpty()) m_shell->showToast(text, tone);
}

void PluginController::rebuildActionLists() {
    m_inspectorActions.clear();
    m_multiSelectActions.clear();
    m_contextMenuActions.clear();
    m_commandPaletteActions.clear();
    m_previewBarActions.clear();
    m_metaLabels.clear();
    m_pluginNames.clear();

    const std::pair<const char*, QVariantList*> slotsMap[] = {
        {"inspector", &m_inspectorActions},
        {"multiSelectBar", &m_multiSelectActions},
        {"contextMenu", &m_contextMenuActions},
        {"commandPalette", &m_commandPaletteActions},
        {"previewBar", &m_previewBarActions},
    };

    for (const QVariant& v : m_plugins) {
        const QVariantMap p = v.toMap();
        const QString pid = p.value(QStringLiteral("id")).toString();
        const QString pname = p.value(QStringLiteral("name")).toString();
        m_pluginNames.insert(pid, pname);

        const QVariantMap labels = p.value(QStringLiteral("metaLabels")).toMap();
        for (auto it = labels.cbegin(); it != labels.cend(); ++it) {
            if (const QString val = it.value().toString().trimmed(); !val.isEmpty()) {
                m_metaLabels.insert(it.key(), val);
            }
        }
        if (!p.value(QStringLiteral("enabled"), true).toBool() ||
            !p.value(QStringLiteral("entryResolved"), false).toBool()) {
            continue;
        }
        for (const QVariant& av : p.value(QStringLiteral("actions")).toList()) {
            QVariantMap act = av.toMap();
            act.insert(QStringLiteral("pluginId"), pid);
            act.insert(QStringLiteral("pluginName"), pname);
            QSet<QString> seenPl;
            for (const QVariant& pl : act.value(QStringLiteral("placements")).toList()) {
                const QString s = pl.toString();
                if (seenPl.contains(s)) continue;
                seenPl.insert(s);
                for (const auto& [name, target] : slotsMap) {
                    if (s == QLatin1String(name)) target->append(act);
                }
            }
        }
    }
}

QVariantList PluginController::filterActionsByExt(const QVariantList& source,
                                                  const QString& extension) const {
    QSet<QString> exts;
    if (const QString normExt = normalizeExt(extension); !normExt.isEmpty()) exts.insert(normExt);
    QVariantList out;
    for (const QVariant& v : source) {
        const QVariantMap act = v.toMap();
        if (matchesWhenExtensions(act, exts)) out.append(act);
    }
    return out;
}

QVariantList PluginController::contextMenuActionsFor(const QStringList& extensions,
                                                     int selectionCount) const {
    if (selectionCount <= 0) return {};
    QSet<QString> normExts;
    for (const QString& e : extensions) {
        if (const QString clean = normalizeExt(e); !clean.isEmpty()) normExts.insert(clean);
    }
    QVariantList out;
    for (const QVariant& v : m_contextMenuActions) {
        const QVariantMap act = v.toMap();
        const QString sel = act.value(QStringLiteral("selection")).toString().toLower();
        if ((sel == QStringLiteral("single") && selectionCount != 1) ||
            (sel == QStringLiteral("multiple") && selectionCount < 2)) {
            continue;
        }
        if (matchesWhenExtensions(act, normExts)) out.append(act);
    }
    return out;
}

void PluginController::refreshPlugins() { refreshPluginsInternal(true); }

void PluginController::refreshPluginsInternal(bool includeL3) {
    if (includeL3) refreshL3Codecs();
    if (m_engine == nullptr || !m_engine->ready()) return;
    const uint64_t listSeq = ++m_listReqSeq;
    const uint64_t epoch = m_library != nullptr ? m_library->libraryEpoch() : 0;
    m_lastListDbKey = AppPaths::canonicalPathKey(currentDbPath());
    m_lastListEpoch = epoch;

    FfiAsync::dispatchJson(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_plugin_list_async,
        [this, listSeq, epoch]() {
            return listSeq == m_listReqSeq &&
                   (m_library == nullptr || m_library->libraryEpoch() == epoch);
        },
        [this](const QJsonObject& root) {
            QVariantList list;
            for (const QJsonValue& item : root.value(QStringLiteral("plugins")).toArray()) {
                QVariantMap m = item.toObject().toVariantMap();
                m.insert(QStringLiteral("enabled"),
                         !m_disabledIds.contains(m.value(QStringLiteral("id")).toString()));
                list.append(std::move(m));
            }
            m_plugins = std::move(list);
            m_searchFields =
                root.value(QStringLiteral("registeredSearchFields")).toArray().toVariantList();
            rebuildActionLists();
            emit pluginsChanged();
        },
        [](const FfiCallResult&) {}, JsonUtil::toCompact(baseRootsPayload()).constData(),
        FfiAsync::cStrOrNull(currentDbPath().toUtf8()));
}

void PluginController::loadAssetMeta(const QString& assetId) {
    m_metaAssetId = assetId;
    const QString dbPath =
        (!assetId.isEmpty() && m_engine != nullptr && m_engine->ready()) ? currentDbPath()
                                                                         : QString();
    if (dbPath.isEmpty()) {
        clearAssetMeta();
        return;
    }
    const uint64_t seq = ++m_metaReqSeq;
    const uint64_t epoch = m_library != nullptr ? m_library->libraryEpoch() : 0;

    FfiAsync::dispatchJson(
        m_engine->engineHandle(), m_engine->dispatcher(), this, miaopic_plugin_asset_meta_async,
        [this, seq, epoch]() {
            return seq == m_metaReqSeq &&
                   (m_library == nullptr || m_library->libraryEpoch() == epoch);
        },
        [this](const QJsonObject& root) {
            QVariantList list;
            for (const QJsonValue& item : root.value(QStringLiteral("items")).toArray()) {
                QVariantMap m = item.toObject().toVariantMap();
                const QString key = m.value(QStringLiteral("metaKey")).toString();
                const QString pid = m.value(QStringLiteral("pluginId")).toString();
                m.insert(QStringLiteral("label"), resolveMetaLabel(key));
                m.insert(QStringLiteral("pluginName"), m_pluginNames.value(pid, pid));
                list.append(std::move(m));
            }
            m_activeAssetMeta = std::move(list);
            emit activeAssetMetaChanged();
        },
        [this](const FfiCallResult&) {
            m_activeAssetMeta.clear();
            emit activeAssetMetaChanged();
        },
        dbPath.toUtf8().constData(), assetId.toUtf8().constData());
}

void PluginController::clearAssetMeta() {
    ++m_metaReqSeq;
    m_metaAssetId.clear();
    if (!m_activeAssetMeta.isEmpty()) {
        m_activeAssetMeta.clear();
        emit activeAssetMetaChanged();
    }
}

void PluginController::loadDisabledIds() {
    m_disabledIds.clear();
    const QString path = pluginStateFilePath();
    if (path.isEmpty()) return;
    for (const QString& raw :
         JsonUtil::toStringList(JsonStore::readObject(path).value(QStringLiteral("disabledIds")).toArray())) {
        if (const QString id = raw.trimmed(); !id.isEmpty()) m_disabledIds.insert(id);
    }
}

void PluginController::saveDisabledIds() const {
    const QString path = pluginStateFilePath();
    if (path.isEmpty()) return;
    QStringList sorted(m_disabledIds.cbegin(), m_disabledIds.cend());
    sorted.sort();
    JsonStore::writeAtomicJson(
        path, QJsonObject{{QStringLiteral("disabledIds"), QJsonArray::fromStringList(sorted)}});
}

}  // namespace miaopic
