#pragma once

#include <QObject>
#include <QString>

#include <functional>

namespace miaopic {

/// 原生系统托盘封装（零 QtWidgets 依赖，面向 Windows `Shell_NotifyIconW`）。
///
/// 负责：
/// - 维护独立隐藏顶层消息窗以稳定接收托盘回调、`TaskbarCreated` 重建广播与关机/注销通知；
/// - 优先按当前系统 DPI 加载嵌入的应用 `.ico` 资源，自动回退 `QGuiApplication::windowIcon()`；
/// - 提供同步明暗主题的原生 Win32 右键上下文菜单（显示主窗口 / 隐藏到托盘 / 偏好设置 / 退出）；
/// - 非 Windows 或 `offscreen` 平台安全降级为空操作，避免污染测试环境。
class SystemTrayHelper final : public QObject {
    Q_OBJECT

public:
    explicit SystemTrayHelper(QObject* parent = nullptr);
    ~SystemTrayHelper() override;

    SystemTrayHelper(const SystemTrayHelper&) = delete;
    SystemTrayHelper& operator=(const SystemTrayHelper&) = delete;

    /// 当前运行平台是否支持原生系统托盘（Windows GUI 平台返回 true，offscreen/非 Win32 返回 false）。
    [[nodiscard]] static bool isPlatformSupported();

    /// 显示或移除系统托盘图标。
    void setVisible(bool visible);
    [[nodiscard]] bool isVisible() const noexcept { return m_visible; }

    /// 设置托盘图标悬停提示文本。
    void setToolTip(const QString& tip);

    /// 同步原生托盘右键菜单的明暗主题。
    void setDarkMode(bool dark);

    /// 注册主窗口当前可见状态查询回调，用于动态决定右键菜单是否展示「隐藏到托盘」。
    void setMainWindowVisibleProvider(std::function<bool()> provider);

    /// 发送静默系统托盘气泡通知（仅托盘当前可见时有效）。
    void showMessage(const QString& title, const QString& message);

signals:
    void activateRequested();
    void hideWindowRequested();
    void openPreferencesRequested();
    void quitRequested();
    void sessionEnding();

private:
#ifdef Q_OS_WIN
    bool ensureMessageWindow();
    void destroyMessageWindow();
    bool ensureIcon();
    void releaseIcon();
    bool addTrayIcon();
    void removeTrayIcon();
    void updateTrayTip();
    void showContextMenu();

    static qintptr __stdcall wndProc(void* hwnd, unsigned int msg, quintptr wParam,
                                     qintptr lParam);
    bool handleWin32Message(void* hwnd, unsigned int msg, quintptr wParam, qintptr lParam,
                            qintptr* result);

    void* m_msgHwnd = nullptr;
    void* m_hIcon = nullptr;
    bool m_ownsIcon = false;
    unsigned int m_taskbarCreatedMsg = 0;
    bool m_useVersion4 = false;
    bool m_menuOpen = false;
#endif

    bool m_visible = false;
    bool m_darkMode = false;
    QString m_toolTip = tr("MiaoPic 喵图");
    std::function<bool()> m_mainWindowVisibleProvider;
};

}  // namespace miaopic
