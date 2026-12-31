#pragma once

#include <QIcon>
#include <QObject>
#include <QPointer>
#include <QString>
#include <QTimer>

#include "controllers/AiMcpController.h"
#include "controllers/AppShellController.h"
#include "controllers/AssetContextController.h"
#include "controllers/BoardController.h"
#include "controllers/ColorController.h"
#include "controllers/EngineController.h"
#include "controllers/ImportController.h"
#include "controllers/LibraryController.h"
#include "controllers/MediaLabController.h"
#include "controllers/OrganizeController.h"
#include "controllers/PluginController.h"
#include "controllers/SearchController.h"
#include "controllers/StudioController.h"
#include "controllers/SyncController.h"
#include "controllers/TransferController.h"
#include "controllers/UpdateController.h"
#include "platform/FontLoader.h"
#include "platform/HdrDisplayMonitor.h"
#include "platform/UiLanguage.h"

class QGuiApplication;
class QQmlApplicationEngine;
class QQmlEngine;
class QQuickWindow;

namespace miaopic {

struct AppCoordinatorOptions {
    bool disableBackgroundPregen = false;
    bool disableSystemTray = false;
    bool disableAutoUpdateCheck = false;
    QString customConfigDir;
    /// 非空时无视已保存的界面语言设置，固定使用该语言（zh_CN / en）。
    /// 烟测按源语言文案断言，用它锁定简体中文，不受测试机系统语言影响。
    QString uiLanguageOverride;
};

/// 应用级控制器生命周期与跨控制器协调中心。
///
/// 统一托管全部 15 个核心控制器/监视器的确定性构造与逆序析构、QML 单例注册与 RAII 复位、
/// 缩略图引擎配置同步、导入暂避后台预生成、NAS 预热、失焦内存收缩以及严格关闭顺序。
class AppCoordinator : public QObject {
    Q_OBJECT

public:
    using Options = AppCoordinatorOptions;

    explicit AppCoordinator(QObject* parent = nullptr);
    ~AppCoordinator() override;

    AppCoordinator(const AppCoordinator&) = delete;
    AppCoordinator& operator=(const AppCoordinator&) = delete;

    /// 初始化所有控制器、注册 QML 单例并建立跨控制器信号编排。
    void initialize(QGuiApplication& app, const FontLoadSummary& fonts,
                    const Options& opts = Options{});

    /// 注册图像提供器、加载 `MiaoPic::Main` QML 模块并挂载主窗口与空闲内存收缩策略。
    QQuickWindow* attachQmlEngine(QQmlApplicationEngine& engine, QGuiApplication& app,
                                  const QIcon& appIcon);

    /// 严格按序执行退出清理（幂等，可安全重复调用）：
    /// 刷白板脏补丁 → 保存 UI 状态 → 解绑窗口 → 排空媒体/预览池 → 停监听/释锁 → 关闭 Tokio。
    void teardown();

    /// 注册应用全局多分辨率品牌图标。
    static QIcon loadAppIcon();

    [[nodiscard]] AppShellController& appShell() noexcept { return m_appShellController; }
    [[nodiscard]] HdrDisplayMonitor& hdrMonitor() noexcept { return m_hdrDisplayMonitor; }
    [[nodiscard]] ColorController& colorCtrl() noexcept { return m_colorController; }
    [[nodiscard]] EngineController& engine() noexcept { return m_engineController; }
    [[nodiscard]] MediaLabController& mediaLab() noexcept { return m_mediaLabController; }
    [[nodiscard]] LibraryController& library() noexcept { return m_libraryController; }
    [[nodiscard]] ImportController& importCtrl() noexcept { return m_importController; }
    [[nodiscard]] OrganizeController& organize() noexcept { return m_organizeController; }
    [[nodiscard]] SearchController& search() noexcept { return m_searchController; }
    [[nodiscard]] TransferController& transfer() noexcept { return m_transferController; }
    [[nodiscard]] BoardController& board() noexcept { return m_boardController; }
    [[nodiscard]] PluginController& plugin() noexcept { return m_pluginController; }
    [[nodiscard]] AiMcpController& aiMcp() noexcept { return m_aiMcpController; }
    [[nodiscard]] SyncController& sync() noexcept { return m_syncController; }
    [[nodiscard]] AssetContextController& assetContext() noexcept {
        return m_assetContextController;
    }
    [[nodiscard]] StudioController& studio() noexcept { return m_studioController; }
    [[nodiscard]] UpdateController& updater() noexcept { return m_updateController; }

private:
    void bindSingletons(bool active);
    void applyUiLanguage();
    void retranslateControllers();
    void syncThumbConfig();
    void triggerBgPregenIfEnabled();

    // 声明顺序决定析构反序：底层基础设施先构造、最后析构
    AppShellController m_appShellController;
    HdrDisplayMonitor m_hdrDisplayMonitor;
    ColorController m_colorController;
    EngineController m_engineController;
    MediaLabController m_mediaLabController;
    LibraryController m_libraryController;
    ImportController m_importController;
    OrganizeController m_organizeController;
    SearchController m_searchController;
    TransferController m_transferController;
    BoardController m_boardController;
    PluginController m_pluginController;
    AiMcpController m_aiMcpController;
    SyncController m_syncController;
    AssetContextController m_assetContextController;
    StudioController m_studioController;
    UpdateController m_updateController;

    UiLanguage m_uiLanguage;
    QString m_uiLanguageOverride;
    QPointer<QQmlEngine> m_qmlEngine;

    QTimer m_bgStartupDeferTimer;
    QTimer m_idleTrimTimer;

    QString m_lastThumbCfgKey;
    QString m_lastPrewarmKey;
    QString m_lastBgPregenKey;
    bool m_disableBackgroundPregen = false;
    bool m_startupBgSettled = false;
    bool m_pausedPregenForImport = false;
    bool m_singletonsRegistered = false;
    bool m_tornDown = false;
};

}  // namespace miaopic
