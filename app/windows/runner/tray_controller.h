#ifndef RUNNER_TRAY_CONTROLLER_H_
#define RUNNER_TRAY_CONTROLLER_H_

#include <windows.h>
#include <shellapi.h>

#include <functional>

constexpr UINT kWmTrayIcon = WM_APP + 101;
constexpr UINT kWmShowDashboard = WM_APP + 102;
constexpr UINT kWmPushState = WM_APP + 103;

class TrayController {
 public:
  static TrayController& Shared();

  std::function<void()> on_open_dashboard;
  std::function<void(bool)> on_toggle_monitoring;
  std::function<void()> on_send_test;
  std::function<void()> on_quit;

  void AttachWindow(HWND hwnd);
  void SetVisible(bool visible);
  void RefreshThemeIcon();
  void HandleTrayMessage(LPARAM lparam);
  void HandleCommand(UINT cmd_id);
  void ToggleQuickPopup();
  void HideQuickPopup();
  void Cleanup();

 private:
  TrayController() = default;
  void UpdateIconForTheme();
  void ShowContextMenu();
  void EnsurePopupWindow();
  void UpdatePopupLayoutAndTheme();
  static LRESULT CALLBACK PopupWndProc(HWND hwnd, UINT msg, WPARAM wparam, LPARAM lparam);

  HWND hwnd_ = nullptr;
  HWND popup_hwnd_ = nullptr;
  HWND popup_btn_open_ = nullptr;
  HWND popup_lbl_status_ = nullptr;
  HWND popup_btn_toggle_ = nullptr;
  HWND popup_btn_test_ = nullptr;
  HWND popup_btn_quit_ = nullptr;
  HFONT popup_font_title_ = nullptr;
  HFONT popup_font_body_ = nullptr;
  HBRUSH popup_bg_brush_ = nullptr;
  HICON tray_icon_ = nullptr;
  NOTIFYICONDATAW nid_{};
  bool added_ = false;
  bool visible_ = false;
  bool cleaned_up_ = false;
};

#endif  // RUNNER_TRAY_CONTROLLER_H_
