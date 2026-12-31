#include "platform/SystemTrayHelper.h"

#include <QGuiApplication>
#include <QIcon>
#include <QImage>
#include <QMetaObject>
#include <QPointer>

#include <algorithm>
#include <cstring>
#include <cwchar>
#include <string>

#ifdef Q_OS_WIN
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <windowsx.h>
#include <shellapi.h>
#endif

namespace miaopic {

namespace {
#ifdef Q_OS_WIN
constexpr wchar_t kTrayWindowClassName[] = L"MiaoPicSystemTrayMessageWindow";
constexpr UINT kTrayIconId = 1u;
constexpr UINT kTrayCallbackMsg = WM_APP + 0x201u;

constexpr UINT kCmdShowWindow = 1001u;
constexpr UINT kCmdHideToTray = 1002u;
constexpr UINT kCmdOpenPreferences = 1003u;
constexpr UINT kCmdQuitApp = 1004u;

template <size_t N>
void copyWideString(wchar_t (&dst)[N], const QString& src) {
    const std::wstring ws = src.toStdWString();
    const size_t n = std::min(ws.size(), N - 1);
    if (n > 0) {
        std::wmemcpy(dst, ws.data(), n);
    }
    dst[n] = L'\0';
}

void applyWinMenuDarkMode(bool dark) {
    static HMODULE uxtheme = []() -> HMODULE {
        HMODULE mod = GetModuleHandleW(L"uxtheme.dll");
        return mod != nullptr ? mod : LoadLibraryW(L"uxtheme.dll");
    }();
    if (uxtheme == nullptr) return;

    using SetPreferredAppModeFn = int(WINAPI*)(int);
    using FlushMenuThemesFn = void(WINAPI*)();
    static const auto setPreferredAppMode = reinterpret_cast<SetPreferredAppModeFn>(
        GetProcAddress(uxtheme, MAKEINTRESOURCEA(135)));
    static const auto flushMenuThemes = reinterpret_cast<FlushMenuThemesFn>(
        GetProcAddress(uxtheme, MAKEINTRESOURCEA(136)));

    // PreferredAppMode: 2 = ForceDark, 3 = ForceLight
    if (setPreferredAppMode != nullptr) {
        setPreferredAppMode(dark ? 2 : 3);
    }
    if (flushMenuThemes != nullptr) {
        flushMenuThemes();
    }
}

HICON createHIconFromQIcon(const QIcon& icon) {
    if (icon.isNull()) return nullptr;
    const int cx = std::max(16, GetSystemMetrics(SM_CXSMICON));
    const int cy = std::max(16, GetSystemMetrics(SM_CYSMICON));
    QImage img = icon.pixmap(QSize(cx, cy)).toImage().convertToFormat(QImage::Format_ARGB32);
    if (img.isNull() || img.width() <= 0 || img.height() <= 0) return nullptr;
    if (img.width() != cx || img.height() != cy) {
        img = img.scaled(cx, cy, Qt::KeepAspectRatio, Qt::SmoothTransformation)
                  .convertToFormat(QImage::Format_ARGB32);
    }

    BITMAPV5HEADER bi{};
    bi.bV5Size = sizeof(BITMAPV5HEADER);
    bi.bV5Width = img.width();
    bi.bV5Height = -img.height();  // top-down DIB
    bi.bV5Planes = 1;
    bi.bV5BitCount = 32;
    bi.bV5Compression = BI_BITFIELDS;
    bi.bV5RedMask = 0x00FF0000u;
    bi.bV5GreenMask = 0x0000FF00u;
    bi.bV5BlueMask = 0x000000FFu;
    bi.bV5AlphaMask = 0xFF000000u;

    void* bits = nullptr;
    HDC screenDc = GetDC(nullptr);
    HBITMAP colorBmp = CreateDIBSection(screenDc, reinterpret_cast<const BITMAPINFO*>(&bi),
                                        DIB_RGB_COLORS, &bits, nullptr, 0);
    ReleaseDC(nullptr, screenDc);
    if (colorBmp == nullptr || bits == nullptr) {
        if (colorBmp != nullptr) DeleteObject(colorBmp);
        return nullptr;
    }

    const int rowBytes = img.width() * 4;
    for (int y = 0; y < img.height(); ++y) {
        std::memcpy(static_cast<char*>(bits) + static_cast<size_t>(y) * rowBytes,
                    img.constScanLine(y), static_cast<size_t>(rowBytes));
    }

    HBITMAP maskBmp = CreateBitmap(img.width(), img.height(), 1, 1, nullptr);
    if (maskBmp == nullptr) {
        DeleteObject(colorBmp);
        return nullptr;
    }

    ICONINFO ii{};
    ii.fIcon = TRUE;
    ii.hbmMask = maskBmp;
    ii.hbmColor = colorBmp;
    HICON hIcon = CreateIconIndirect(&ii);

    DeleteObject(maskBmp);
    DeleteObject(colorBmp);
    return hIcon;
}
#endif
}  // namespace

SystemTrayHelper::SystemTrayHelper(QObject* parent) : QObject(parent) {}

SystemTrayHelper::~SystemTrayHelper() {
    setVisible(false);
#ifdef Q_OS_WIN
    destroyMessageWindow();
    releaseIcon();
#endif
}

bool SystemTrayHelper::isPlatformSupported() {
#ifdef Q_OS_WIN
    return QGuiApplication::platformName().compare(QStringLiteral("windows"), Qt::CaseInsensitive) ==
           0;
#else
    return false;
#endif
}

void SystemTrayHelper::setVisible(bool visible) {
#ifdef Q_OS_WIN
    if (visible) {
        if (!isPlatformSupported()) return;
        if (m_visible) return;
        if (!ensureMessageWindow() || !ensureIcon()) return;
        if (addTrayIcon()) {
            m_visible = true;
            applyWinMenuDarkMode(m_darkMode);
        }
    } else {
        if (m_visible) {
            removeTrayIcon();
            m_visible = false;
        }
        destroyMessageWindow();
        releaseIcon();
    }
#else
    Q_UNUSED(visible);
#endif
}

void SystemTrayHelper::setToolTip(const QString& tip) {
    if (m_toolTip == tip) return;
    m_toolTip = tip;
#ifdef Q_OS_WIN
    if (m_visible) {
        updateTrayTip();
    }
#endif
}

void SystemTrayHelper::setDarkMode(bool dark) {
    m_darkMode = dark;
#ifdef Q_OS_WIN
    if (m_visible) {
        applyWinMenuDarkMode(m_darkMode);
    }
#endif
}

void SystemTrayHelper::setMainWindowVisibleProvider(std::function<bool()> provider) {
    m_mainWindowVisibleProvider = std::move(provider);
}

void SystemTrayHelper::showMessage(const QString& title, const QString& message) {
#ifdef Q_OS_WIN
    if (!m_visible || m_msgHwnd == nullptr) return;
    NOTIFYICONDATAW nid{};
    nid.cbSize = sizeof(NOTIFYICONDATAW);
    nid.hWnd = reinterpret_cast<HWND>(m_msgHwnd);
    nid.uID = kTrayIconId;
    nid.uFlags = NIF_INFO;
    nid.dwInfoFlags = NIIF_INFO | NIIF_NOSOUND;
    copyWideString(nid.szInfoTitle, title);
    copyWideString(nid.szInfo, message);
    Shell_NotifyIconW(NIM_MODIFY, &nid);
#else
    Q_UNUSED(title);
    Q_UNUSED(message);
#endif
}

#ifdef Q_OS_WIN
bool SystemTrayHelper::ensureMessageWindow() {
    if (m_msgHwnd != nullptr) return true;

    const HINSTANCE hInst = GetModuleHandleW(nullptr);
    WNDCLASSEXW existing{};
    existing.cbSize = sizeof(WNDCLASSEXW);
    if (!GetClassInfoExW(hInst, kTrayWindowClassName, &existing)) {
        WNDCLASSEXW wc{};
        wc.cbSize = sizeof(WNDCLASSEXW);
        wc.lpfnWndProc = reinterpret_cast<WNDPROC>(&SystemTrayHelper::wndProc);
        wc.hInstance = hInst;
        wc.lpszClassName = kTrayWindowClassName;
        if (RegisterClassExW(&wc) == 0 && GetLastError() != ERROR_CLASS_ALREADY_EXISTS) {
            return false;
        }
    }

    // 创建常规隐藏顶层窗口（非 HWND_MESSAGE），以确保正常接收 TaskbarCreated 与关机/注销广播
    HWND hwnd = CreateWindowExW(0, kTrayWindowClassName, L"MiaoPicTrayWindow", WS_OVERLAPPED, 0, 0,
                                0, 0, nullptr, nullptr, hInst, this);
    if (hwnd == nullptr) return false;

    m_msgHwnd = hwnd;
    m_taskbarCreatedMsg = RegisterWindowMessageW(L"TaskbarCreated");
    return true;
}

void SystemTrayHelper::destroyMessageWindow() {
    if (m_msgHwnd != nullptr) {
        const auto hwnd = reinterpret_cast<HWND>(m_msgHwnd);
        SetWindowLongPtrW(hwnd, GWLP_USERDATA, 0);
        DestroyWindow(hwnd);
        m_msgHwnd = nullptr;
    }
    m_taskbarCreatedMsg = 0;
    m_useVersion4 = false;
}

bool SystemTrayHelper::ensureIcon() {
    if (m_hIcon != nullptr) return true;

    const int cx = std::max(16, GetSystemMetrics(SM_CXSMICON));
    const int cy = std::max(16, GetSystemMetrics(SM_CYSMICON));
    if (HICON hIcon = static_cast<HICON>(
            LoadImageW(GetModuleHandleW(nullptr), MAKEINTRESOURCEW(1), IMAGE_ICON, cx, cy, 0));
        hIcon != nullptr) {
        m_hIcon = hIcon;
        m_ownsIcon = true;
        return true;
    }

    if (HICON fromQt = createHIconFromQIcon(QGuiApplication::windowIcon()); fromQt != nullptr) {
        m_hIcon = fromQt;
        m_ownsIcon = true;
        return true;
    }

    m_hIcon = LoadIconW(nullptr, IDI_APPLICATION);
    m_ownsIcon = false;
    return m_hIcon != nullptr;
}

void SystemTrayHelper::releaseIcon() {
    if (m_hIcon != nullptr) {
        if (m_ownsIcon) {
            DestroyIcon(reinterpret_cast<HICON>(m_hIcon));
        }
        m_hIcon = nullptr;
    }
    m_ownsIcon = false;
}

bool SystemTrayHelper::addTrayIcon() {
    if (m_msgHwnd == nullptr || m_hIcon == nullptr) return false;

    NOTIFYICONDATAW nid{};
    nid.cbSize = sizeof(NOTIFYICONDATAW);
    nid.hWnd = reinterpret_cast<HWND>(m_msgHwnd);
    nid.uID = kTrayIconId;
    nid.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP | NIF_SHOWTIP;
    nid.uCallbackMessage = kTrayCallbackMsg;
    nid.hIcon = reinterpret_cast<HICON>(m_hIcon);
    copyWideString(nid.szTip, m_toolTip);

    if (Shell_NotifyIconW(NIM_ADD, &nid) == FALSE) {
        return false;
    }

    NOTIFYICONDATAW ver{};
    ver.cbSize = sizeof(NOTIFYICONDATAW);
    ver.hWnd = reinterpret_cast<HWND>(m_msgHwnd);
    ver.uID = kTrayIconId;
    ver.uVersion = NOTIFYICON_VERSION_4;
    m_useVersion4 = (Shell_NotifyIconW(NIM_SETVERSION, &ver) != FALSE);
    return true;
}

void SystemTrayHelper::removeTrayIcon() {
    if (m_msgHwnd == nullptr) return;
    NOTIFYICONDATAW nid{};
    nid.cbSize = sizeof(NOTIFYICONDATAW);
    nid.hWnd = reinterpret_cast<HWND>(m_msgHwnd);
    nid.uID = kTrayIconId;
    Shell_NotifyIconW(NIM_DELETE, &nid);
}

void SystemTrayHelper::updateTrayTip() {
    if (m_msgHwnd == nullptr) return;
    NOTIFYICONDATAW nid{};
    nid.cbSize = sizeof(NOTIFYICONDATAW);
    nid.hWnd = reinterpret_cast<HWND>(m_msgHwnd);
    nid.uID = kTrayIconId;
    nid.uFlags = NIF_TIP | NIF_SHOWTIP;
    copyWideString(nid.szTip, m_toolTip);
    Shell_NotifyIconW(NIM_MODIFY, &nid);
}

void SystemTrayHelper::showContextMenu() {
    if (m_menuOpen || m_msgHwnd == nullptr) return;

    applyWinMenuDarkMode(m_darkMode);

    HMENU menu = CreatePopupMenu();
    if (menu == nullptr) return;

    const bool mainVisible = m_mainWindowVisibleProvider ? m_mainWindowVisibleProvider() : true;
    AppendMenuW(menu, MF_STRING, kCmdShowWindow, tr("显示主窗口").toStdWString().c_str());
    if (mainVisible) {
        AppendMenuW(menu, MF_STRING, kCmdHideToTray, tr("隐藏到托盘").toStdWString().c_str());
    }
    AppendMenuW(menu, MF_STRING, kCmdOpenPreferences, tr("偏好设置...").toStdWString().c_str());
    AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
    AppendMenuW(menu, MF_STRING, kCmdQuitApp, tr("退出 MiaoPic").toStdWString().c_str());
    SetMenuDefaultItem(menu, kCmdShowWindow, FALSE);

    POINT pt{};
    GetCursorPos(&pt);

    const auto hwnd = reinterpret_cast<HWND>(m_msgHwnd);
    SetForegroundWindow(hwnd);

    m_menuOpen = true;
    QPointer<SystemTrayHelper> guard(this);
    const UINT cmd = static_cast<UINT>(TrackPopupMenuEx(
        menu, TPM_LEFTALIGN | TPM_RIGHTBUTTON | TPM_RETURNCMD | TPM_NONOTIFY, pt.x, pt.y, hwnd,
        nullptr));
    PostMessageW(hwnd, WM_NULL, 0, 0);
    DestroyMenu(menu);

    if (!guard) return;
    m_menuOpen = false;

    switch (cmd) {
        case kCmdShowWindow:
            emit activateRequested();
            break;
        case kCmdHideToTray:
            QMetaObject::invokeMethod(this, &SystemTrayHelper::hideWindowRequested,
                                      Qt::QueuedConnection);
            break;
        case kCmdOpenPreferences:
            emit openPreferencesRequested();
            break;
        case kCmdQuitApp:
            QMetaObject::invokeMethod(this, &SystemTrayHelper::quitRequested,
                                      Qt::QueuedConnection);
            break;
        default:
            break;
    }
}

qintptr __stdcall SystemTrayHelper::wndProc(void* rawHwnd, unsigned int msg, quintptr wParam,
                                            qintptr lParam) {
    const auto hwnd = reinterpret_cast<HWND>(rawHwnd);
    if (msg == WM_NCCREATE) {
        const auto* cs = reinterpret_cast<const CREATESTRUCTW*>(lParam);
        if (cs != nullptr) {
            SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(cs->lpCreateParams));
        }
        return DefWindowProcW(hwnd, msg, wParam, lParam);
    }

    auto* self = reinterpret_cast<SystemTrayHelper*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
    if (msg == WM_NCDESTROY) {
        SetWindowLongPtrW(hwnd, GWLP_USERDATA, 0);
        if (self != nullptr && self->m_msgHwnd == rawHwnd) {
            self->m_msgHwnd = nullptr;
        }
        return DefWindowProcW(hwnd, msg, wParam, lParam);
    }

    if (self != nullptr) {
        qintptr result = 0;
        if (self->handleWin32Message(rawHwnd, msg, wParam, lParam, &result)) {
            return result;
        }
    }
    return DefWindowProcW(hwnd, msg, wParam, lParam);
}

bool SystemTrayHelper::handleWin32Message(void* rawHwnd, unsigned int msg, quintptr wParam,
                                          qintptr lParam, qintptr* result) {
    Q_UNUSED(rawHwnd);

    if (m_taskbarCreatedMsg != 0 && msg == m_taskbarCreatedMsg) {
        if (m_visible) {
            releaseIcon();
            if (ensureIcon()) {
                addTrayIcon();
            }
        }
        *result = 0;
        return true;
    }

    switch (msg) {
        case kTrayCallbackMsg: {
            const UINT evt = m_useVersion4 ? static_cast<UINT>(LOWORD(lParam))
                                           : static_cast<UINT>(lParam);
            if (m_useVersion4) {
                if (evt == NIN_SELECT || evt == NIN_KEYSELECT) {
                    emit activateRequested();
                    *result = 0;
                    return true;
                }
                if (evt == WM_CONTEXTMENU) {
                    showContextMenu();
                    *result = 0;
                    return true;
                }
            } else {
                if (evt == WM_LBUTTONUP || evt == WM_LBUTTONDBLCLK) {
                    emit activateRequested();
                    *result = 0;
                    return true;
                }
                if (evt == WM_RBUTTONUP || evt == WM_CONTEXTMENU) {
                    showContextMenu();
                    *result = 0;
                    return true;
                }
            }
            return false;
        }

        case WM_QUERYENDSESSION:
            *result = TRUE;
            return true;

        case WM_ENDSESSION:
            if (wParam != FALSE) {
                if (m_visible) {
                    removeTrayIcon();
                    m_visible = false;
                }
                emit sessionEnding();
            }
            *result = 0;
            return true;

        default:
            return false;
    }
}
#endif

}  // namespace miaopic
