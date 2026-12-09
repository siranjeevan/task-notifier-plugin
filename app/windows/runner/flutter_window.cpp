#include "flutter_window.h"

#include <windows.h>
#include <commdlg.h>
#include <flutter/event_stream_handler_functions.h>
#include <flutter/standard_method_codec.h>

#include <filesystem>
#include <optional>
#include <vector>

#include "app_paths.h"
#include "diagnostic_logger.h"
#include "flutter/generated_plugin_registrant.h"
#include "ipc_server.h"
#include "launch_at_login.h"
#include "notification_engine.h"
#include "preferences_store.h"
#include "tray_controller.h"

namespace {

bool TryGetStringArg(const flutter::EncodableValue* args, const char* key, std::string& out) {
  if (!args) return false;
  const auto* map = std::get_if<flutter::EncodableMap>(args);
  if (!map) return false;
  auto it = map->find(flutter::EncodableValue(key));
  if (it == map->end()) return false;
  if (const auto* s = std::get_if<std::string>(&it->second)) {
    out = *s;
    return true;
  }
  return false;
}

bool TryGetBoolArg(const flutter::EncodableValue* args, const char* key, bool& out) {
  if (!args) return false;
  const auto* map = std::get_if<flutter::EncodableMap>(args);
  if (!map) return false;
  auto it = map->find(flutter::EncodableValue(key));
  if (it == map->end()) return false;
  if (const auto* b = std::get_if<bool>(&it->second)) {
    out = *b;
    return true;
  }
  return false;
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project, bool start_silently)
    : project_(project), start_silently_(start_silently) {}

FlutterWindow::~FlutterWindow() {}

void FlutterWindow::ShowDashboard() {
  HWND hwnd = GetHandle();
  if (!hwnd) return;
  if (IsIconic(hwnd)) {
    ShowWindow(hwnd, SW_RESTORE);
  } else {
    ShowWindow(hwnd, SW_SHOW);
  }
  SetForegroundWindow(hwnd);
}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  SetupChannels();

  NotifierPreferences initial_prefs = PreferencesStore::Shared().Load();
  if (initial_prefs.start_monitoring_automatically) {
    PreferencesStore::Shared().SetMonitoringEnabled(true);
  }
  LaunchAtLoginManager::Shared().EnsureDefaultStartup();

  HWND hwnd = GetHandle();
  TrayController::Shared().AttachWindow(hwnd);
  TrayController::Shared().on_open_dashboard = [this]() { ShowDashboard(); };
  TrayController::Shared().on_toggle_monitoring = [this](bool enabled) {
    PreferencesStore::Shared().SetMonitoringEnabled(enabled);
    PushStateUpdate();
  };
  TrayController::Shared().on_send_test = [this]() {
    std::string err;
    NotificationEngine::Shared().SendTestNotification("completion", err);
  };
  TrayController::Shared().on_quit = [this]() {
    force_quit_ = true;
    PostMessageW(GetHandle(), WM_CLOSE, 0, 0);
  };
  TrayController::Shared().SetVisible(initial_prefs.show_menu_bar_icon);

  NotificationEngine::Shared().on_state_changed = [hwnd]() {
    if (hwnd) PostMessageW(hwnd, kWmPushState, 0, 0);
  };
  IPCServer::Shared().on_connection_state_changed = [hwnd]() {
    if (hwnd) PostMessageW(hwnd, kWmPushState, 0, 0);
  };
  IPCServer::Shared().Start();

  flutter_controller_->engine()->SetNextFrameCallback([this]() {
    if (!start_silently_) {
      this->Show();
    }
  });
  flutter_controller_->ForceRedraw();

  DiagnosticLogger::Shared().Log("info", "app", "Antigravity Task Notifier (Windows) started");
  return true;
}

void FlutterWindow::OnDestroy() {
  IPCServer::Shared().Stop();
  TrayController::Shared().Cleanup();
  event_sink_.reset();
  event_channel_.reset();
  method_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }
  Win32Window::OnDestroy();
}

void FlutterWindow::SetupChannels() {
  auto* messenger = flutter_controller_->engine()->messenger();

  method_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "com.antigravity.notifier/native", &flutter::StandardMethodCodec::GetInstance());
  method_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        HandleMethodCall(call, std::move(result));
      });

  event_channel_ = std::make_unique<flutter::EventChannel<flutter::EncodableValue>>(
      messenger, "com.antigravity.notifier/events", &flutter::StandardMethodCodec::GetInstance());
  auto handler = std::make_unique<flutter::StreamHandlerFunctions<flutter::EncodableValue>>(
      [this](const flutter::EncodableValue* arguments,
             std::unique_ptr<flutter::EventSink<flutter::EncodableValue>>&& events)
          -> std::unique_ptr<flutter::StreamHandlerError<flutter::EncodableValue>> {
        event_sink_ = std::move(events);
        PushStateUpdate();
        return nullptr;
      },
      [this](const flutter::EncodableValue* arguments)
          -> std::unique_ptr<flutter::StreamHandlerError<flutter::EncodableValue>> {
        event_sink_.reset();
        return nullptr;
      });
  event_channel_->SetStreamHandler(std::move(handler));
}

void FlutterWindow::PushStateUpdate() {
  if (event_sink_) {
    event_sink_->Success(flutter::EncodableValue(BuildSnapshot()));
  }
}

flutter::EncodableMap FlutterWindow::BuildSnapshot() {
  return flutter::EncodableMap{
      {flutter::EncodableValue("preferences"),
       flutter::EncodableValue(PreferencesStore::Shared().Load().ToEncodableMap())},
      {flutter::EncodableValue("connection"),
       flutter::EncodableValue(IPCServer::Shared().ConnectionStatusMap())},
      {flutter::EncodableValue("permissionStatus"), flutter::EncodableValue("authorized")},
      {flutter::EncodableValue("launchAtLogin"),
       flutter::EncodableValue(LaunchAtLoginManager::Shared().Status())},
  };
}

flutter::EncodableMap FlutterWindow::InstallLocalPlugin(const std::string& source_path) {
  std::filesystem::path src = (source_path == "bundled" || source_path.empty())
                                  ? std::filesystem::path(app_paths::BundledPluginDir())
                                  : std::filesystem::path(app_paths::Utf8ToWide(source_path));
  std::error_code ec;
  if (!std::filesystem::exists(src / L"plugin.json", ec)) {
    return flutter::EncodableMap{
        {flutter::EncodableValue("installed"), flutter::EncodableValue(false)},
        {flutter::EncodableValue("error"),
         flutter::EncodableValue("Bundled antigravity-plugin not found in app data folder.")},
    };
  }

  std::filesystem::path target(app_paths::PluginInstallDir());
  std::filesystem::create_directories(target.parent_path(), ec);
  std::filesystem::remove_all(target, ec);
  std::filesystem::create_directories(target, ec);

  for (const wchar_t* item : {L"plugin.json", L"hooks.json", L"package.json", L"assets", L"scripts"}) {
    std::filesystem::path item_src = src / item;
    std::filesystem::path item_dst = target / item;
    if (std::filesystem::exists(item_src, ec)) {
      std::filesystem::copy(item_src, item_dst,
                            std::filesystem::copy_options::recursive |
                                std::filesystem::copy_options::overwrite_existing,
                            ec);
      if (ec) {
        return flutter::EncodableMap{
            {flutter::EncodableValue("installed"), flutter::EncodableValue(false)},
            {flutter::EncodableValue("error"), flutter::EncodableValue(ec.message())},
        };
      }
    }
  }

  IPCServer::Shared().RefreshEnvironmentStatus();
  PushStateUpdate();
  return flutter::EncodableMap{
      {flutter::EncodableValue("installed"), flutter::EncodableValue(true)},
      {flutter::EncodableValue("path"), flutter::EncodableValue(app_paths::WideToUtf8(target.wstring()))},
  };
}

void FlutterWindow::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string& method = call.method_name();
  const auto* args = call.arguments();

  if (method == "getSnapshot") {
    IPCServer::Shared().RefreshEnvironmentStatus();
    result->Success(flutter::EncodableValue(BuildSnapshot()));
    return;
  }

  if (method == "updatePreferences") {
    const auto* map = args ? std::get_if<flutter::EncodableMap>(args) : nullptr;
    if (!map) {
      result->Error("INVALID_ARGS", "Expected map of preferences");
      return;
    }
    NotifierPreferences updated = PreferencesStore::Shared().UpdateFromMap(*map);
    TrayController::Shared().SetVisible(updated.show_menu_bar_icon);
    PushStateUpdate();
    result->Success(flutter::EncodableValue(updated.ToEncodableMap()));
    return;
  }

  if (method == "setMonitoringEnabled") {
    bool enabled = true;
    TryGetBoolArg(args, "enabled", enabled);
    NotifierPreferences updated = PreferencesStore::Shared().SetMonitoringEnabled(enabled);
    PushStateUpdate();
    result->Success(flutter::EncodableValue(updated.ToEncodableMap()));
    return;
  }

  if (method == "requestNotificationPermission") {
    result->Success(flutter::EncodableValue(flutter::EncodableMap{
        {flutter::EncodableValue("granted"), flutter::EncodableValue(true)},
        {flutter::EncodableValue("status"), flutter::EncodableValue("authorized")},
    }));
    return;
  }

  if (method == "openNotificationSettings") {
    NotificationEngine::Shared().OpenSystemNotificationSettings();
    result->Success(flutter::EncodableValue(true));
    return;
  }

  if (method == "setLaunchAtLogin") {
    bool enabled = false;
    TryGetBoolArg(args, "enabled", enabled);
    flutter::EncodableMap res = LaunchAtLoginManager::Shared().SetEnabled(enabled);
    PushStateUpdate();
    result->Success(flutter::EncodableValue(res));
    return;
  }

  if (method == "sendTestNotification") {
    std::string kind = "completion";
    TryGetStringArg(args, "kind", kind);
    std::string err;
    bool ok = NotificationEngine::Shared().SendTestNotification(kind, err);
    flutter::EncodableMap res{
        {flutter::EncodableValue("accepted"), flutter::EncodableValue(ok)},
    };
    if (!err.empty()) {
      res[flutter::EncodableValue("error")] = flutter::EncodableValue(err);
    }
    result->Success(flutter::EncodableValue(res));
    return;
  }

  if (method == "previewSound") {
    std::string sound_name = "Glass";
    TryGetStringArg(args, "soundName", sound_name);
    NotificationEngine::Shared().PreviewSound(sound_name);
    result->Success(flutter::EncodableValue(true));
    return;
  }

  if (method == "pickCustomSound") {
    wchar_t file_buf[MAX_PATH] = {0};
    OPENFILENAMEW ofn{};
    ofn.lStructSize = sizeof(ofn);
    ofn.hwndOwner = GetHandle();
    ofn.lpstrFilter = L"WAV Audio Files (*.wav)\0*.wav\0All Files (*.*)\0*.*\0";
    ofn.lpstrFile = file_buf;
    ofn.nMaxFile = MAX_PATH;
    ofn.lpstrTitle = L"Choose Notification Sound (.wav)";
    ofn.Flags = OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR;
    if (GetOpenFileNameW(&ofn)) {
      std::string chosen = app_paths::WideToUtf8(std::wstring(file_buf));
      NotificationEngine::Shared().PreviewSound(chosen);
      result->Success(flutter::EncodableValue(flutter::EncodableMap{
          {flutter::EncodableValue("picked"), flutter::EncodableValue(true)},
          {flutter::EncodableValue("path"), flutter::EncodableValue(chosen)},
      }));
    } else {
      result->Success(flutter::EncodableValue(flutter::EncodableMap{
          {flutter::EncodableValue("picked"), flutter::EncodableValue(false)},
      }));
    }
    return;
  }

  if (method == "installLocalPlugin") {
    std::string source_path = "bundled";
    TryGetStringArg(args, "sourcePath", source_path);
    result->Success(flutter::EncodableValue(InstallLocalPlugin(source_path)));
    return;
  }

  result->NotImplemented();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message, WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam, lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      if (flutter_controller_ && flutter_controller_->engine()) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
    case WM_SETTINGCHANGE:
      if (lparam && wcscmp(reinterpret_cast<const wchar_t*>(lparam), L"ImmersiveColorSet") == 0) {
        TrayController::Shared().RefreshThemeIcon();
      }
      break;
    case kWmTrayIcon:
      TrayController::Shared().HandleTrayMessage(lparam);
      return 0;
    case kWmShowDashboard:
      ShowDashboard();
      return 0;
    case kWmPushState:
      PushStateUpdate();
      return 0;
    case WM_CLOSE: {
      NotifierPreferences prefs = PreferencesStore::Shared().Load();
      if (!force_quit_ && prefs.background_monitoring_enabled) {
        ShowWindow(hwnd, SW_HIDE);
        DiagnosticLogger::Shared().Log("info", "window", "Window hidden; background monitoring remains active");
        return 0;
      }
      break;
    }
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
