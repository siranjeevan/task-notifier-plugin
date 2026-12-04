#include "notification_engine.h"

#include <windows.h>
#include <mmsystem.h>
#include <shellapi.h>
#include <wincrypt.h>

#include <algorithm>
#include <cctype>
#include <chrono>
#include <filesystem>
#include <vector>

#include "app_paths.h"
#include "diagnostic_logger.h"
#include "preferences_store.h"

namespace {

const wchar_t* kAppUserModelId = L"AntigravityTaskNotifier";

std::string Trim(const std::string& s) {
  size_t start = 0;
  while (start < s.size() && std::isspace(static_cast<unsigned char>(s[start]))) ++start;
  size_t end = s.size();
  while (end > start && std::isspace(static_cast<unsigned char>(s[end - 1]))) --end;
  return s.substr(start, end - start);
}

bool EqualsIgnoreCase(const std::string& a, const std::string& b) {
  if (a.size() != b.size()) return false;
  for (size_t i = 0; i < a.size(); ++i) {
    if (std::tolower(static_cast<unsigned char>(a[i])) !=
        std::tolower(static_cast<unsigned char>(b[i]))) {
      return false;
    }
  }
  return true;
}

std::string XmlEscape(const std::string& s) {
  std::string out;
  out.reserve(s.size() + 16);
  for (char c : s) {
    switch (c) {
      case '&': out += "&amp;"; break;
      case '<': out += "&lt;"; break;
      case '>': out += "&gt;"; break;
      case '"': out += "&quot;"; break;
      case '\'': out += "&apos;"; break;
      default: out += c; break;
    }
  }
  return out;
}

std::string LocalTimeString() {
  SYSTEMTIME st{};
  GetLocalTime(&st);
  int hour = st.wHour % 12;
  if (hour == 0) hour = 12;
  const char* ampm = st.wHour >= 12 ? "PM" : "AM";
  char buf[32];
  snprintf(buf, sizeof(buf), "%d:%02u %s", hour, st.wMinute, ampm);
  return std::string(buf);
}

std::wstring Base64EncodeUtf16Le(const std::wstring& script) {
  const BYTE* bytes = reinterpret_cast<const BYTE*>(script.data());
  DWORD byte_len = static_cast<DWORD>(script.size() * sizeof(wchar_t));
  DWORD out_len = 0;
  if (!CryptBinaryToStringW(bytes, byte_len, CRYPT_STRING_BASE64 | CRYPT_STRING_NOCRLF, nullptr, &out_len)) {
    return L"";
  }
  std::wstring b64(out_len, L'\0');
  if (!CryptBinaryToStringW(bytes, byte_len, CRYPT_STRING_BASE64 | CRYPT_STRING_NOCRLF, b64.data(), &out_len)) {
    return L"";
  }
  if (!b64.empty() && b64.back() == L'\0') b64.pop_back();
  return b64;
}

}  // namespace

NotificationEngine& NotificationEngine::Shared() {
  static NotificationEngine instance;
  return instance;
}

NotificationEngine::NotificationEngine() {
  RegisterAppUserModelId();
}

void NotificationEngine::RegisterAppUserModelId() {
  std::wstring key_path = std::wstring(L"Software\\Classes\\AppUserModelId\\") + kAppUserModelId;
  HKEY key = nullptr;
  if (RegCreateKeyExW(HKEY_CURRENT_USER, key_path.c_str(), 0, nullptr, 0, KEY_WRITE, nullptr, &key, nullptr) ==
      ERROR_SUCCESS) {
    const wchar_t* display_name = L"Antigravity Task Notifier";
    RegSetValueExW(key, L"DisplayName", 0, REG_SZ, reinterpret_cast<const BYTE*>(display_name),
                   static_cast<DWORD>((wcslen(display_name) + 1) * sizeof(wchar_t)));
    std::wstring icon_png = app_paths::BundledAppIconPngPath();
    std::error_code ec;
    if (std::filesystem::exists(icon_png, ec)) {
      RegSetValueExW(key, L"IconUri", 0, REG_SZ, reinterpret_cast<const BYTE*>(icon_png.c_str()),
                     static_cast<DWORD>((icon_png.size() + 1) * sizeof(wchar_t)));
    }
    RegCloseKey(key);
  }
}

bool NotificationEngine::IsDuplicateEvent(const std::string& event_id) {
  std::lock_guard<std::mutex> lock(dedup_mutex_);
  int64_t now_sec = std::chrono::duration_cast<std::chrono::seconds>(
                        std::chrono::steady_clock::now().time_since_epoch())
                        .count();
  auto it = seen_event_ids_.find(event_id);
  if (it != seen_event_ids_.end() && (now_sec - it->second) < 600) {
    return true;
  }
  if (seen_event_ids_.size() > 500) {
    for (auto iter = seen_event_ids_.begin(); iter != seen_event_ids_.end();) {
      if ((now_sec - iter->second) >= 600) {
        iter = seen_event_ids_.erase(iter);
      } else {
        ++iter;
      }
    }
  }
  seen_event_ids_[event_id] = now_sec;
  return false;
}

void NotificationEngine::PlayNotificationSound(const std::string& sound_name) {
  std::string trimmed = Trim(sound_name);
  if (trimmed.empty() || EqualsIgnoreCase(trimmed, "None")) {
    return;
  }
  if (EqualsIgnoreCase(trimmed, "Default")) {
    MessageBeep(MB_OK);
    return;
  }

  std::error_code ec;
  std::wstring candidate_path;
  std::wstring wide_name = app_paths::Utf8ToWide(trimmed);
  if (trimmed.find('\\') != std::string::npos || trimmed.find('/') != std::string::npos) {
    if (std::filesystem::exists(wide_name, ec)) {
      candidate_path = wide_name;
    }
  } else {
    std::filesystem::path p = std::filesystem::path(app_paths::BundledSoundsDir()) / (wide_name + L".wav");
    if (std::filesystem::exists(p, ec)) {
      candidate_path = p.wstring();
    }
  }

  if (!candidate_path.empty()) {
    PlaySoundW(candidate_path.c_str(), nullptr, SND_FILENAME | SND_ASYNC | SND_NODEFAULT);
  } else {
    MessageBeep(MB_OK);
  }
}

void NotificationEngine::PreviewSound(const std::string& sound_name) {
  PlayNotificationSound(sound_name);
}

bool NotificationEngine::ShowToast(const std::string& title, const std::string& body, std::string& error_out) {
  std::wstring icon_png = app_paths::BundledAppIconPngPath();
  std::error_code ec;
  std::string image_xml;
  if (std::filesystem::exists(icon_png, ec)) {
    std::string icon_utf8 = app_paths::WideToUtf8(icon_png);
    image_xml = "<image placement=\"appLogoOverride\" src=\"" + XmlEscape(icon_utf8) + "\"/>";
  }

  std::string xml =
      "<toast><visual><binding template=\"ToastGeneric\">" + image_xml + "<text>" + XmlEscape(title) +
      "</text><text>" + XmlEscape(body) + "</text></binding></visual><audio silent=\"true\"/></toast>";

  // Escape single quotes for PowerShell single-quoted literal
  std::string ps_xml;
  ps_xml.reserve(xml.size() + 8);
  for (char c : xml) {
    if (c == '\'') ps_xml += "''";
    else ps_xml += c;
  }

  std::string ps_script =
      "[Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] > $null\n"
      "[Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime] > $null\n"
      "$doc = New-Object Windows.Data.Xml.Dom.XmlDocument\n"
      "$doc.LoadXml('" + ps_xml + "')\n"
      "$toast = [Windows.UI.Notifications.ToastNotification]::new($doc)\n"
      "[Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier('AntigravityTaskNotifier').Show($toast)\n";

  std::wstring encoded = Base64EncodeUtf16Le(app_paths::Utf8ToWide(ps_script));
  if (encoded.empty()) {
    error_out = "Failed to encode toast script.";
    return false;
  }

  std::wstring cmd = L"powershell.exe -NoProfile -NonInteractive -WindowStyle Hidden -EncodedCommand " + encoded;
  STARTUPINFOW si{};
  si.cb = sizeof(si);
  si.dwFlags = STARTF_USESHOWWINDOW;
  si.wShowWindow = SW_HIDE;
  PROCESS_INFORMATION pi{};

  std::vector<wchar_t> cmd_buf(cmd.begin(), cmd.end());
  cmd_buf.push_back(L'\0');

  if (!CreateProcessW(nullptr, cmd_buf.data(), nullptr, nullptr, FALSE, CREATE_NO_WINDOW, nullptr, nullptr, &si, &pi)) {
    error_out = "Failed to launch PowerShell for Windows Toast notification.";
    return false;
  }
  CloseHandle(pi.hThread);
  CloseHandle(pi.hProcess);
  return true;
}

std::string NotificationEngine::HandleEvent(const IncomingNotifierEvent& event) {
  if (event.event_type == "session.started" || event.event_type == "agent.input_resolved") {
    if (on_state_changed) on_state_changed();
    return "accepted";
  }

  if (IsDuplicateEvent(event.event_id)) {
    return "duplicate";
  }

  NotifierPreferences prefs = PreferencesStore::Shared().Load();
  if (!prefs.monitoring_enabled) {
    if (on_state_changed) on_state_changed();
    return "suppressed";
  }

  bool category_enabled = false;
  if (event.event_type == "task.completed" || event.event_type == "task.failed") {
    category_enabled = prefs.completion_notifications_enabled;
  } else if (event.event_type == "agent.input_required") {
    category_enabled = prefs.input_required_notifications_enabled;
  } else if (event.event_type == "agent.approval_required") {
    category_enabled = prefs.approval_notifications_enabled;
  }

  if (!category_enabled) {
    if (on_state_changed) on_state_changed();
    return "suppressed";
  }

  std::string workspace = Trim(event.workspace_name);
  std::string project_suffix = (!workspace.empty() && workspace != "Workspace") ? (" · " + workspace) : "";
  std::string local_time = LocalTimeString();
  std::string preview = (prefs.notification_preview_enabled && event.task_preview.has_value())
                            ? Trim(*event.task_preview)
                            : "";

  std::string title;
  std::string body;
  if (event.event_type == "task.completed") {
    title = "Task Completed" + project_suffix;
    body = !preview.empty() ? ("\"" + preview + "\" • " + local_time)
                            : ("Your agent has finished the current task at " + local_time + ".");
  } else if (event.event_type == "task.failed") {
    title = "Task Stopped" + project_suffix;
    std::string reason = event.termination_reason.value_or(event.subtype);
    body = "Stopped (" + reason + ") at " + local_time + ".";
  } else if (event.event_type == "agent.input_required") {
    title = "Action Required" + project_suffix;
    body = !preview.empty() ? ("\"" + preview + "\"") : "Your agent is waiting for your input to continue.";
  } else if (event.event_type == "agent.approval_required") {
    title = "Approval Required" + project_suffix;
    body = !preview.empty() ? ("\"" + preview + "\"") : "Your agent is waiting for your approval.";
  } else {
    title = "Antigravity Task Notifier" + project_suffix;
    body = "Lifecycle update at " + local_time + ".";
  }

  bool is_action = (event.event_type == "agent.input_required" || event.event_type == "agent.approval_required");
  std::string sound_name = is_action ? prefs.action_required_sound : prefs.completion_sound;
  PlayNotificationSound(sound_name);

  std::string err;
  if (ShowToast(title, body, err)) {
    DiagnosticLogger::Shared().Log("info", "notifications", "Windows toast notification dispatched");
  } else {
    DiagnosticLogger::Shared().Log("warn", "notifications", err);
  }
  if (on_state_changed) on_state_changed();
  return "accepted";
}

bool NotificationEngine::SendTestNotification(const std::string& kind, std::string& error_out) {
  NotifierPreferences prefs = PreferencesStore::Shared().Load();
  bool is_action = (kind == "action_required");
  std::string title = is_action ? "Action Required" : "Task Completed";
  std::string body = is_action ? "Your agent is waiting for your input to continue."
                               : ("Agent finished cleanly at " + LocalTimeString() + ".");
  std::string sound_name = is_action ? prefs.action_required_sound : prefs.completion_sound;
  PlayNotificationSound(sound_name);
  bool ok = ShowToast(title, body, error_out);
  if (on_state_changed) on_state_changed();
  return ok;
}

void NotificationEngine::OpenSystemNotificationSettings() {
  ShellExecuteW(nullptr, L"open", L"ms-settings:notifications", nullptr, nullptr, SW_SHOWNORMAL);
}
