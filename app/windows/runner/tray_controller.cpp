#include "tray_controller.h"

#include "preferences_store.h"
#include "resource.h"

namespace {

constexpr UINT kCmdOpenDashboard = 1001;
constexpr UINT kCmdToggleMonitoring = 1002;
constexpr UINT kCmdSendTest = 1003;
constexpr UINT kCmdQuit = 1004;

}  // namespace

TrayController& TrayController::Shared() {
  static TrayController instance;
  return instance;
}

void TrayController::AttachWindow(HWND hwnd) {
  hwnd_ = hwnd;
  nid_.cbSize = sizeof(NOTIFYICONDATAW);
  nid_.hWnd = hwnd_;
  nid_.uID = 1;
  nid_.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
  nid_.uCallbackMessage = kWmTrayIcon;
  nid_.hIcon = LoadIconW(GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON));
  wcsncpy_s(nid_.szTip, L"Antigravity Task Notifier", _TRUNCATE);
}

void TrayController::SetVisible(bool visible) {
  visible_ = visible;
  if (!hwnd_) return;
  if (visible && !added_) {
    if (Shell_NotifyIconW(NIM_ADD, &nid_)) {
      added_ = true;
    }
  } else if (!visible && added_) {
    Shell_NotifyIconW(NIM_DELETE, &nid_);
    added_ = false;
  }
}

void TrayController::Cleanup() {
  if (added_) {
    Shell_NotifyIconW(NIM_DELETE, &nid_);
    added_ = false;
  }
}

void TrayController::HandleTrayMessage(LPARAM lparam) {
  UINT msg = LOWORD(static_cast<DWORD_PTR>(lparam));
  if (msg == WM_LBUTTONDBLCLK || msg == WM_LBUTTONUP) {
    if (on_open_dashboard) on_open_dashboard();
  } else if (msg == WM_RBUTTONUP || msg == WM_CONTEXTMENU) {
    ShowContextMenu();
  }
}

void TrayController::ShowContextMenu() {
  if (!hwnd_) return;
  NotifierPreferences prefs = PreferencesStore::Shared().Load();
  HMENU menu = CreatePopupMenu();
  if (!menu) return;

  AppendMenuW(menu, MF_STRING, kCmdOpenDashboard, L"Open Settings");
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, kCmdToggleMonitoring,
              prefs.monitoring_enabled ? L"Pause Monitoring" : L"Resume Monitoring");
  AppendMenuW(menu, MF_STRING, kCmdSendTest, L"Send Test Notification");
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, kCmdQuit, L"Quit Completely");

  POINT pt{};
  GetCursorPos(&pt);
  SetForegroundWindow(hwnd_);
  TrackPopupMenu(menu, TPM_BOTTOMALIGN | TPM_LEFTALIGN | TPM_RIGHTBUTTON, pt.x, pt.y, 0, hwnd_, nullptr);
  PostMessageW(hwnd_, WM_NULL, 0, 0);
  DestroyMenu(menu);
}

void TrayController::HandleCommand(UINT cmd_id) {
  switch (cmd_id) {
    case kCmdOpenDashboard:
      if (on_open_dashboard) on_open_dashboard();
      break;
    case kCmdToggleMonitoring: {
      NotifierPreferences prefs = PreferencesStore::Shared().Load();
      if (on_toggle_monitoring) on_toggle_monitoring(!prefs.monitoring_enabled);
      break;
    }
    case kCmdSendTest:
      if (on_send_test) on_send_test();
      break;
    case kCmdQuit:
      if (on_quit) on_quit();
      break;
    default:
      break;
  }
}
