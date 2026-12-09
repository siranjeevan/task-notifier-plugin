#include "tray_controller.h"

#include <dwmapi.h>

#include <algorithm>
#include <cmath>

#include "preferences_store.h"
#include "resource.h"

#ifndef DWMWA_USE_IMMERSIVE_DARK_MODE
#define DWMWA_USE_IMMERSIVE_DARK_MODE 20
#endif

#ifndef DWMWA_WINDOW_CORNER_PREFERENCE
#define DWMWA_WINDOW_CORNER_PREFERENCE 33
#endif

#ifndef DWMWCP_ROUND
#define DWMWCP_ROUND 2
#endif

namespace {

constexpr UINT kCmdOpenDashboard = 1001;
constexpr UINT kCmdToggleMonitoring = 1002;
constexpr UINT kCmdSendTest = 1003;
constexpr UINT kCmdQuit = 1004;

constexpr const wchar_t* kPopupClassName = L"AntigravityTrayQuickPopup";
constexpr const wchar_t* kPersonalizeRegPath =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize";

bool IsSystemLightTheme() {
  HKEY key = nullptr;
  if (RegOpenKeyExW(HKEY_CURRENT_USER, kPersonalizeRegPath, 0, KEY_READ, &key) == ERROR_SUCCESS) {
    DWORD val = 0;
    DWORD type = REG_DWORD;
    DWORD size = sizeof(DWORD);
    bool light = false;
    if (RegQueryValueExW(key, L"SystemUsesLightTheme", nullptr, &type, reinterpret_cast<LPBYTE>(&val), &size) ==
            ERROR_SUCCESS &&
        type == REG_DWORD) {
      light = (val != 0);
    }
    RegCloseKey(key);
    return light;
  }
  return false;
}

double GetWindowDpiScale(HWND hwnd) {
  HMODULE user32 = GetModuleHandleW(L"user32.dll");
  if (user32) {
    using GetDpiForWindowFn = UINT(WINAPI*)(HWND);
    auto fn = reinterpret_cast<GetDpiForWindowFn>(GetProcAddress(user32, "GetDpiForWindow"));
    if (fn && hwnd) {
      UINT dpi = fn(hwnd);
      if (dpi > 0) return static_cast<double>(dpi) / 96.0;
    }
  }
  HDC hdc = GetDC(hwnd);
  int dpi_x = hdc ? GetDeviceCaps(hdc, LOGPIXELSX) : 96;
  if (hdc) ReleaseDC(hwnd, hdc);
  return dpi_x > 0 ? static_cast<double>(dpi_x) / 96.0 : 1.0;
}

int ScaleDip(int dip, double scale) {
  return static_cast<int>(std::lround(dip * scale));
}

}  // namespace

TrayController& TrayController::Shared() {
  static TrayController instance;
  return instance;
}

void TrayController::AttachWindow(HWND hwnd) {
  hwnd_ = hwnd;
  cleaned_up_ = false;
  nid_.cbSize = sizeof(NOTIFYICONDATAW);
  nid_.hWnd = hwnd_;
  nid_.uID = 1;
  nid_.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
  nid_.uCallbackMessage = kWmTrayIcon;
  wcsncpy_s(nid_.szTip, L"Antigravity Task Notifier", _TRUNCATE);
  UpdateIconForTheme();
}

void TrayController::UpdateIconForTheme() {
  bool light_taskbar = IsSystemLightTheme();
  UINT icon_res = light_taskbar ? IDI_TRAY_ICON_BLACK : IDI_TRAY_ICON_WHITE;
  int cx = GetSystemMetrics(SM_CXSMICON);
  int cy = GetSystemMetrics(SM_CYSMICON);
  if (cx <= 0) cx = 16;
  if (cy <= 0) cy = 16;

  HICON next_icon = static_cast<HICON>(
      LoadImageW(GetModuleHandleW(nullptr), MAKEINTRESOURCEW(icon_res), IMAGE_ICON, cx, cy, LR_DEFAULTCOLOR));
  if (!next_icon) {
    next_icon = LoadIconW(GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON));
  }

  if (tray_icon_) {
    DestroyIcon(tray_icon_);
  }
  tray_icon_ = next_icon;
  nid_.hIcon = tray_icon_;
}

void TrayController::RefreshThemeIcon() {
  if (!hwnd_ || cleaned_up_) return;
  UpdateIconForTheme();
  if (added_) {
    Shell_NotifyIconW(NIM_MODIFY, &nid_);
  }
  if (popup_hwnd_ && IsWindowVisible(popup_hwnd_)) {
    UpdatePopupLayoutAndTheme();
  }
}

void TrayController::SetVisible(bool visible) {
  visible_ = visible;
  if (!hwnd_ || cleaned_up_) return;
  if (visible && !added_) {
    UpdateIconForTheme();
    if (Shell_NotifyIconW(NIM_ADD, &nid_)) {
      added_ = true;
    }
  } else if (!visible && added_) {
    HideQuickPopup();
    Shell_NotifyIconW(NIM_DELETE, &nid_);
    added_ = false;
  }
}

void TrayController::Cleanup() {
  if (cleaned_up_) return;
  cleaned_up_ = true;

  HideQuickPopup();
  if (popup_hwnd_) {
    DestroyWindow(popup_hwnd_);
    popup_hwnd_ = nullptr;
  }
  if (popup_font_title_) {
    DeleteObject(popup_font_title_);
    popup_font_title_ = nullptr;
  }
  if (popup_font_body_) {
    DeleteObject(popup_font_body_);
    popup_font_body_ = nullptr;
  }
  if (popup_bg_brush_) {
    DeleteObject(popup_bg_brush_);
    popup_bg_brush_ = nullptr;
  }
  if (added_) {
    Shell_NotifyIconW(NIM_DELETE, &nid_);
    added_ = false;
  }
  if (tray_icon_) {
    DestroyIcon(tray_icon_);
    tray_icon_ = nullptr;
  }
}

void TrayController::HandleTrayMessage(LPARAM lparam) {
  if (cleaned_up_) return;
  UINT msg = LOWORD(static_cast<DWORD_PTR>(lparam));
  if (msg == WM_LBUTTONUP) {
    ToggleQuickPopup();
  } else if (msg == WM_LBUTTONDBLCLK) {
    HideQuickPopup();
    if (on_open_dashboard) on_open_dashboard();
  } else if (msg == WM_RBUTTONUP || msg == WM_CONTEXTMENU) {
    HideQuickPopup();
    ShowContextMenu();
  }
}

void TrayController::ShowContextMenu() {
  if (!hwnd_ || cleaned_up_) return;
  NotifierPreferences prefs = PreferencesStore::Shared().Load();
  HMENU menu = CreatePopupMenu();
  if (!menu) return;

  AppendMenuW(menu, MF_STRING, kCmdOpenDashboard, L"Open Dashboard");
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, kCmdToggleMonitoring,
              prefs.monitoring_enabled ? L"Pause Monitoring" : L"Resume Monitoring");
  AppendMenuW(menu, MF_STRING, kCmdSendTest, L"Send Test Notification");
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, kCmdQuit, L"Exit");

  POINT pt{};
  GetCursorPos(&pt);
  SetForegroundWindow(hwnd_);
  UINT cmd_id = static_cast<UINT>(TrackPopupMenuEx(
      menu, TPM_RETURNCMD | TPM_RIGHTBUTTON | TPM_BOTTOMALIGN | TPM_LEFTALIGN, pt.x, pt.y, hwnd_, nullptr));
  PostMessageW(hwnd_, WM_NULL, 0, 0);
  DestroyMenu(menu);

  if (cmd_id != 0) {
    HandleCommand(cmd_id);
  }
}

void TrayController::HandleCommand(UINT cmd_id) {
  switch (cmd_id) {
    case kCmdOpenDashboard:
      HideQuickPopup();
      if (on_open_dashboard) on_open_dashboard();
      break;
    case kCmdToggleMonitoring: {
      NotifierPreferences prefs = PreferencesStore::Shared().Load();
      if (on_toggle_monitoring) on_toggle_monitoring(!prefs.monitoring_enabled);
      if (popup_hwnd_ && IsWindowVisible(popup_hwnd_)) {
        UpdatePopupLayoutAndTheme();
      }
      break;
    }
    case kCmdSendTest:
      HideQuickPopup();
      if (on_send_test) on_send_test();
      break;
    case kCmdQuit:
      HideQuickPopup();
      if (on_quit) on_quit();
      break;
    default:
      break;
  }
}

void TrayController::ToggleQuickPopup() {
  if (cleaned_up_) return;
  EnsurePopupWindow();
  if (!popup_hwnd_) {
    if (on_open_dashboard) on_open_dashboard();
    return;
  }

  if (IsWindowVisible(popup_hwnd_)) {
    HideQuickPopup();
    return;
  }

  UpdatePopupLayoutAndTheme();
  ShowWindow(popup_hwnd_, SW_SHOW);
  SetForegroundWindow(popup_hwnd_);
}

void TrayController::HideQuickPopup() {
  if (popup_hwnd_ && IsWindowVisible(popup_hwnd_)) {
    ShowWindow(popup_hwnd_, SW_HIDE);
  }
}

void TrayController::EnsurePopupWindow() {
  if (popup_hwnd_) return;

  HINSTANCE hinst = GetModuleHandleW(nullptr);
  WNDCLASSEXW wc{};
  wc.cbSize = sizeof(WNDCLASSEXW);
  wc.style = CS_HREDRAW | CS_VREDRAW;
  wc.lpfnWndProc = TrayController::PopupWndProc;
  wc.hInstance = hinst;
  wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
  wc.lpszClassName = kPopupClassName;
  RegisterClassExW(&wc);

  popup_hwnd_ = CreateWindowExW(
      WS_EX_TOPMOST | WS_EX_TOOLWINDOW, kPopupClassName, L"Antigravity Task Notifier",
      WS_POPUP | WS_BORDER, 0, 0, 300, 210, hwnd_, nullptr, hinst, this);
  if (!popup_hwnd_) return;

  popup_btn_open_ = CreateWindowExW(
      0, L"BUTTON", L"Open App", WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON,
      0, 0, 80, 28, popup_hwnd_, reinterpret_cast<HMENU>(static_cast<UINT_PTR>(kCmdOpenDashboard)),
      hinst, nullptr);

  popup_lbl_status_ = CreateWindowExW(
      0, L"STATIC", L"Monitoring: Active", WS_CHILD | WS_VISIBLE | SS_LEFT,
      0, 0, 240, 22, popup_hwnd_, nullptr, hinst, nullptr);

  popup_btn_toggle_ = CreateWindowExW(
      0, L"BUTTON", L"Pause Monitoring", WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON,
      0, 0, 260, 32, popup_hwnd_, reinterpret_cast<HMENU>(static_cast<UINT_PTR>(kCmdToggleMonitoring)),
      hinst, nullptr);

  popup_btn_test_ = CreateWindowExW(
      0, L"BUTTON", L"Send Test Notification", WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON,
      0, 0, 260, 32, popup_hwnd_, reinterpret_cast<HMENU>(static_cast<UINT_PTR>(kCmdSendTest)),
      hinst, nullptr);

  popup_btn_quit_ = CreateWindowExW(
      0, L"BUTTON", L"Exit", WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON,
      0, 0, 260, 32, popup_hwnd_, reinterpret_cast<HMENU>(static_cast<UINT_PTR>(kCmdQuit)),
      hinst, nullptr);
}

void TrayController::UpdatePopupLayoutAndTheme() {
  if (!popup_hwnd_) return;

  NotifierPreferences prefs = PreferencesStore::Shared().Load();
  SetWindowTextW(popup_lbl_status_,
                 prefs.monitoring_enabled ? L"Status: Monitoring Active" : L"Status: Monitoring Paused");
  SetWindowTextW(popup_btn_toggle_,
                 prefs.monitoring_enabled ? L"Pause Monitoring" : L"Resume Monitoring");

  POINT cursor{};
  GetCursorPos(&cursor);
  HMONITOR monitor = MonitorFromPoint(cursor, MONITOR_DEFAULTTONEAREST);
  MONITORINFO mi{};
  mi.cbSize = sizeof(MONITORINFO);
  GetMonitorInfoW(monitor, &mi);

  double scale = GetWindowDpiScale(popup_hwnd_);
  constexpr int kPopupWidthDip = 310;
  constexpr int kPopupHeightDip = 218;
  constexpr int kMarginDip = 12;
  constexpr int kPadDip = 16;

  int width = ScaleDip(kPopupWidthDip, scale);
  int height = ScaleDip(kPopupHeightDip, scale);
  int margin = ScaleDip(kMarginDip, scale);
  int pad = ScaleDip(kPadDip, scale);

  int x = mi.rcWork.right - width - margin;
  int y = mi.rcWork.bottom - height - margin;
  x = std::max<int>(mi.rcWork.left + margin, x);
  y = std::max<int>(mi.rcWork.top + margin, y);

  BOOL dark = TRUE;
  DwmSetWindowAttribute(popup_hwnd_, DWMWA_USE_IMMERSIVE_DARK_MODE, &dark, sizeof(dark));
  DWORD corner = DWMWCP_ROUND;
  DwmSetWindowAttribute(popup_hwnd_, DWMWA_WINDOW_CORNER_PREFERENCE, &corner, sizeof(corner));

  if (popup_bg_brush_) {
    DeleteObject(popup_bg_brush_);
  }
  popup_bg_brush_ = CreateSolidBrush(RGB(28, 28, 30));

  if (popup_font_title_) DeleteObject(popup_font_title_);
  if (popup_font_body_) DeleteObject(popup_font_body_);

  popup_font_title_ = CreateFontW(
      -ScaleDip(14, scale), 0, 0, 0, FW_SEMIBOLD, FALSE, FALSE, FALSE, DEFAULT_CHARSET,
      OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, CLEARTYPE_QUALITY, DEFAULT_PITCH | FF_DONTCARE,
      L"Segoe UI");
  popup_font_body_ = CreateFontW(
      -ScaleDip(12, scale), 0, 0, 0, FW_NORMAL, FALSE, FALSE, FALSE, DEFAULT_CHARSET,
      OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, CLEARTYPE_QUALITY, DEFAULT_PITCH | FF_DONTCARE,
      L"Segoe UI");

  SetWindowPos(popup_hwnd_, HWND_TOPMOST, x, y, width, height, SWP_NOACTIVATE);

  RECT rc{};
  GetClientRect(popup_hwnd_, &rc);
  int cw = rc.right - rc.left;
  int open_w = ScaleDip(84, scale);
  int row_h = ScaleDip(32, scale);
  int gap = ScaleDip(8, scale);

  // Header right button (left side is painted directly as title)
  MoveWindow(popup_btn_open_, cw - pad - open_w, pad - ScaleDip(2, scale), open_w, ScaleDip(28, scale), TRUE);
  MoveWindow(popup_lbl_status_, pad, pad + ScaleDip(34, scale), cw - (pad * 2), ScaleDip(20, scale), TRUE);

  int btn_y = pad + ScaleDip(64, scale);
  int btn_w = cw - (pad * 2);
  MoveWindow(popup_btn_toggle_, pad, btn_y, btn_w, row_h, TRUE);
  MoveWindow(popup_btn_test_, pad, btn_y + row_h + gap, btn_w, row_h, TRUE);
  MoveWindow(popup_btn_quit_, pad, btn_y + (row_h + gap) * 2, btn_w, row_h, TRUE);

  for (HWND ctrl : {popup_btn_open_, popup_lbl_status_, popup_btn_toggle_, popup_btn_test_, popup_btn_quit_}) {
    SendMessageW(ctrl, WM_SETFONT, reinterpret_cast<WPARAM>(popup_font_body_), TRUE);
  }
  InvalidateRect(popup_hwnd_, nullptr, TRUE);
}

LRESULT CALLBACK TrayController::PopupWndProc(HWND hwnd, UINT msg, WPARAM wparam, LPARAM lparam) {
  TrayController* self = &TrayController::Shared();
  switch (msg) {
    case WM_ACTIVATE:
      if (LOWORD(wparam) == WA_INACTIVE) {
        ShowWindow(hwnd, SW_HIDE);
      }
      return 0;
    case WM_COMMAND: {
      UINT cmd_id = LOWORD(wparam);
      self->HandleCommand(cmd_id);
      return 0;
    }
    case WM_ERASEBKGND: {
      HDC hdc = reinterpret_cast<HDC>(wparam);
      RECT rc{};
      GetClientRect(hwnd, &rc);
      if (self->popup_bg_brush_) {
        FillRect(hdc, &rc, self->popup_bg_brush_);
        return 1;
      }
      break;
    }
    case WM_CTLCOLORSTATIC: {
      HDC hdc = reinterpret_cast<HDC>(wparam);
      SetTextColor(hdc, RGB(180, 180, 186));
      SetBkColor(hdc, RGB(28, 28, 30));
      return reinterpret_cast<LRESULT>(self->popup_bg_brush_);
    }
    case WM_PAINT: {
      PAINTSTRUCT ps{};
      HDC hdc = BeginPaint(hwnd, &ps);
      double scale = GetWindowDpiScale(hwnd);
      int pad = ScaleDip(16, scale);
      RECT title_rc{pad, pad, ScaleDip(200, scale), pad + ScaleDip(26, scale)};
      SetBkMode(hdc, TRANSPARENT);
      SetTextColor(hdc, RGB(245, 245, 247));
      HFONT old_font = nullptr;
      if (self->popup_font_title_) {
        old_font = static_cast<HFONT>(SelectObject(hdc, self->popup_font_title_));
      }
      DrawTextW(hdc, L"Task Notifier", -1, &title_rc, DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);
      if (old_font) SelectObject(hdc, old_font);
      EndPaint(hwnd, &ps);
      return 0;
    }
  }
  return DefWindowProcW(hwnd, msg, wparam, lparam);
}
