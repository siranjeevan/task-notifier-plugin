#include "preferences_store.h"

#include <windows.h>

#include "app_paths.h"

namespace {

const wchar_t* kRegPath = L"Software\\AntigravityTaskNotifier\\Preferences";

bool ReadRegBool(HKEY key, const wchar_t* name, bool default_val) {
  DWORD val = 0;
  DWORD type = REG_DWORD;
  DWORD size = sizeof(DWORD);
  if (RegQueryValueExW(key, name, nullptr, &type, reinterpret_cast<LPBYTE>(&val), &size) == ERROR_SUCCESS &&
      type == REG_DWORD) {
    return val != 0;
  }
  return default_val;
}

std::string ReadRegString(HKEY key, const wchar_t* name, const std::string& default_val) {
  DWORD type = 0;
  DWORD size = 0;
  if (RegQueryValueExW(key, name, nullptr, &type, nullptr, &size) != ERROR_SUCCESS ||
      (type != REG_SZ && type != REG_EXPAND_SZ) || size < sizeof(wchar_t)) {
    return default_val;
  }
  std::wstring wide(size / sizeof(wchar_t), L'\0');
  if (RegQueryValueExW(key, name, nullptr, &type, reinterpret_cast<LPBYTE>(wide.data()), &size) != ERROR_SUCCESS) {
    return default_val;
  }
  if (!wide.empty() && wide.back() == L'\0') wide.pop_back();
  std::string utf8 = app_paths::WideToUtf8(wide);
  return utf8.empty() ? default_val : utf8;
}

void WriteRegBool(HKEY key, const wchar_t* name, bool value) {
  DWORD dw = value ? 1 : 0;
  RegSetValueExW(key, name, 0, REG_DWORD, reinterpret_cast<const BYTE*>(&dw), sizeof(DWORD));
}

void WriteRegString(HKEY key, const wchar_t* name, const std::string& value) {
  std::wstring wide = app_paths::Utf8ToWide(value);
  DWORD bytes = static_cast<DWORD>((wide.size() + 1) * sizeof(wchar_t));
  RegSetValueExW(key, name, 0, REG_SZ, reinterpret_cast<const BYTE*>(wide.c_str()), bytes);
}

bool TryGetBool(const flutter::EncodableMap& map, const char* key, bool& out) {
  auto it = map.find(flutter::EncodableValue(key));
  if (it != map.end()) {
    if (const auto* v = std::get_if<bool>(&it->second)) {
      out = *v;
      return true;
    }
  }
  return false;
}

bool TryGetString(const flutter::EncodableMap& map, const char* key, std::string& out) {
  auto it = map.find(flutter::EncodableValue(key));
  if (it != map.end()) {
    if (const auto* v = std::get_if<std::string>(&it->second)) {
      out = *v;
      return true;
    }
  }
  return false;
}

}  // namespace

flutter::EncodableMap NotifierPreferences::ToEncodableMap() const {
  return flutter::EncodableMap{
      {flutter::EncodableValue("monitoringEnabled"), flutter::EncodableValue(monitoring_enabled)},
      {flutter::EncodableValue("startMonitoringAutomatically"),
       flutter::EncodableValue(start_monitoring_automatically)},
      {flutter::EncodableValue("showMenuBarIcon"), flutter::EncodableValue(show_menu_bar_icon)},
      {flutter::EncodableValue("backgroundMonitoringEnabled"),
       flutter::EncodableValue(background_monitoring_enabled)},
      {flutter::EncodableValue("startInBackground"), flutter::EncodableValue(start_in_background)},
      {flutter::EncodableValue("completionNotificationsEnabled"),
       flutter::EncodableValue(completion_notifications_enabled)},
      {flutter::EncodableValue("completionSound"), flutter::EncodableValue(completion_sound)},
      {flutter::EncodableValue("notificationPreviewEnabled"),
       flutter::EncodableValue(notification_preview_enabled)},
      {flutter::EncodableValue("approvalNotificationsEnabled"),
       flutter::EncodableValue(approval_notifications_enabled)},
      {flutter::EncodableValue("inputRequiredNotificationsEnabled"),
       flutter::EncodableValue(input_required_notifications_enabled)},
      {flutter::EncodableValue("actionRequiredSound"), flutter::EncodableValue(action_required_sound)},
  };
}

PreferencesStore& PreferencesStore::Shared() {
  static PreferencesStore instance;
  return instance;
}

NotifierPreferences PreferencesStore::Load() {
  std::lock_guard<std::mutex> lock(mutex_);
  NotifierPreferences prefs;
  HKEY key = nullptr;
  if (RegOpenKeyExW(HKEY_CURRENT_USER, kRegPath, 0, KEY_READ, &key) == ERROR_SUCCESS) {
    prefs.monitoring_enabled = ReadRegBool(key, L"monitoringEnabled", prefs.monitoring_enabled);
    prefs.start_monitoring_automatically =
        ReadRegBool(key, L"startMonitoringAutomatically", prefs.start_monitoring_automatically);
    prefs.show_menu_bar_icon = ReadRegBool(key, L"showMenuBarIcon", prefs.show_menu_bar_icon);
    prefs.background_monitoring_enabled =
        ReadRegBool(key, L"backgroundMonitoringEnabled", prefs.background_monitoring_enabled);
    prefs.start_in_background = ReadRegBool(key, L"startInBackground", prefs.start_in_background);
    prefs.completion_notifications_enabled =
        ReadRegBool(key, L"completionNotificationsEnabled", prefs.completion_notifications_enabled);
    prefs.completion_sound = ReadRegString(key, L"completionSound", prefs.completion_sound);
    prefs.notification_preview_enabled =
        ReadRegBool(key, L"notificationPreviewEnabled", prefs.notification_preview_enabled);
    prefs.approval_notifications_enabled =
        ReadRegBool(key, L"approvalNotificationsEnabled", prefs.approval_notifications_enabled);
    prefs.input_required_notifications_enabled =
        ReadRegBool(key, L"inputRequiredNotificationsEnabled", prefs.input_required_notifications_enabled);
    prefs.action_required_sound = ReadRegString(key, L"actionRequiredSound", prefs.action_required_sound);
    RegCloseKey(key);
  }
  return prefs;
}

NotifierPreferences PreferencesStore::UpdateFromMap(const flutter::EncodableMap& map) {
  NotifierPreferences prefs = Load();
  std::lock_guard<std::mutex> lock(mutex_);

  bool b = false;
  std::string s;
  HKEY key = nullptr;
  if (RegCreateKeyExW(HKEY_CURRENT_USER, kRegPath, 0, nullptr, 0, KEY_WRITE, nullptr, &key, nullptr) ==
      ERROR_SUCCESS) {
    if (TryGetBool(map, "monitoringEnabled", b)) {
      prefs.monitoring_enabled = b;
      WriteRegBool(key, L"monitoringEnabled", b);
    }
    if (TryGetBool(map, "startMonitoringAutomatically", b)) {
      prefs.start_monitoring_automatically = b;
      WriteRegBool(key, L"startMonitoringAutomatically", b);
    }
    if (TryGetBool(map, "showMenuBarIcon", b)) {
      prefs.show_menu_bar_icon = b;
      WriteRegBool(key, L"showMenuBarIcon", b);
    }
    if (TryGetBool(map, "backgroundMonitoringEnabled", b)) {
      prefs.background_monitoring_enabled = b;
      WriteRegBool(key, L"backgroundMonitoringEnabled", b);
    }
    if (TryGetBool(map, "startInBackground", b)) {
      prefs.start_in_background = b;
      WriteRegBool(key, L"startInBackground", b);
    }
    if (TryGetBool(map, "completionNotificationsEnabled", b)) {
      prefs.completion_notifications_enabled = b;
      WriteRegBool(key, L"completionNotificationsEnabled", b);
    }
    if (TryGetString(map, "completionSound", s)) {
      prefs.completion_sound = s;
      WriteRegString(key, L"completionSound", s);
    }
    if (TryGetBool(map, "notificationPreviewEnabled", b)) {
      prefs.notification_preview_enabled = b;
      WriteRegBool(key, L"notificationPreviewEnabled", b);
    }
    if (TryGetBool(map, "approvalNotificationsEnabled", b)) {
      prefs.approval_notifications_enabled = b;
      WriteRegBool(key, L"approvalNotificationsEnabled", b);
    }
    if (TryGetBool(map, "inputRequiredNotificationsEnabled", b)) {
      prefs.input_required_notifications_enabled = b;
      WriteRegBool(key, L"inputRequiredNotificationsEnabled", b);
    }
    if (TryGetString(map, "actionRequiredSound", s)) {
      prefs.action_required_sound = s;
      WriteRegString(key, L"actionRequiredSound", s);
    }
    RegCloseKey(key);
  }
  return prefs;
}

NotifierPreferences PreferencesStore::SetMonitoringEnabled(bool enabled) {
  flutter::EncodableMap map;
  map[flutter::EncodableValue("monitoringEnabled")] = flutter::EncodableValue(enabled);
  return UpdateFromMap(map);
}
