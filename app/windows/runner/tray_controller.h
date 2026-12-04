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
  void HandleTrayMessage(LPARAM lparam);
  void HandleCommand(UINT cmd_id);
  void Cleanup();

 private:
  TrayController() = default;
  void ShowContextMenu();

  HWND hwnd_ = nullptr;
  NOTIFYICONDATAW nid_{};
  bool added_ = false;
  bool visible_ = false;
};

#endif  // RUNNER_TRAY_CONTROLLER_H_
