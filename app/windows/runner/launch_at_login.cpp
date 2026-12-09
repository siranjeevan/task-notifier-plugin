#include "launch_at_login.h"

#include <windows.h>

#include "app_paths.h"
#include "diagnostic_logger.h"

namespace {

const wchar_t* kRunRegPath = L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
const wchar_t* kPrefsRegPath = L"Software\\AntigravityTaskNotifier\\Preferences";
const wchar_t* kValueName = L"AntigravityTaskNotifier";
const wchar_t* kInitializedValueName = L"launchAtLoginInitialized";

void MarkStartupInitialized() {
  HKEY key = nullptr;
  if (RegCreateKeyExW(HKEY_CURRENT_USER, kPrefsRegPath, 0, nullptr, 0, KEY_WRITE, nullptr, &key, nullptr) ==
      ERROR_SUCCESS) {
    DWORD val = 1;
    RegSetValueExW(key, kInitializedValueName, 0, REG_DWORD, reinterpret_cast<const BYTE*>(&val), sizeof(DWORD));
    RegCloseKey(key);
  }
}

bool IsStartupInitialized() {
  HKEY key = nullptr;
  bool initialized = false;
  if (RegOpenKeyExW(HKEY_CURRENT_USER, kPrefsRegPath, 0, KEY_READ, &key) == ERROR_SUCCESS) {
    DWORD val = 0;
    DWORD type = REG_DWORD;
    DWORD size = sizeof(DWORD);
    if (RegQueryValueExW(key, kInitializedValueName, nullptr, &type, reinterpret_cast<LPBYTE>(&val), &size) ==
            ERROR_SUCCESS &&
        type == REG_DWORD && val != 0) {
      initialized = true;
    }
    RegCloseKey(key);
  }
  return initialized;
}

}  // namespace

LaunchAtLoginManager& LaunchAtLoginManager::Shared() {
  static LaunchAtLoginManager instance;
  return instance;
}

void LaunchAtLoginManager::EnsureDefaultStartup() {
  if (IsStartupInitialized()) return;
  SetEnabled(true);
}

flutter::EncodableMap LaunchAtLoginManager::Status() {
  bool enabled = false;
  HKEY key = nullptr;
  if (RegOpenKeyExW(HKEY_CURRENT_USER, kRunRegPath, 0, KEY_READ, &key) == ERROR_SUCCESS) {
    DWORD type = 0;
    DWORD size = 0;
    if (RegQueryValueExW(key, kValueName, nullptr, &type, nullptr, &size) == ERROR_SUCCESS && size > 0) {
      enabled = true;
    }
    RegCloseKey(key);
  }

  return flutter::EncodableMap{
      {flutter::EncodableValue("supported"), flutter::EncodableValue(true)},
      {flutter::EncodableValue("enabled"), flutter::EncodableValue(enabled)},
      {flutter::EncodableValue("requiresApproval"), flutter::EncodableValue(false)},
      {flutter::EncodableValue("status"), flutter::EncodableValue(enabled ? "enabled" : "disabled")},
  };
}

flutter::EncodableMap LaunchAtLoginManager::SetEnabled(bool enabled) {
  HKEY key = nullptr;
  bool ok = false;
  if (RegCreateKeyExW(HKEY_CURRENT_USER, kRunRegPath, 0, nullptr, 0, KEY_WRITE, nullptr, &key, nullptr) ==
      ERROR_SUCCESS) {
    if (enabled) {
      std::wstring cmd = L"\"" + app_paths::ExePath() + L"\" --minimized";
      DWORD bytes = static_cast<DWORD>((cmd.size() + 1) * sizeof(wchar_t));
      ok = RegSetValueExW(key, kValueName, 0, REG_SZ, reinterpret_cast<const BYTE*>(cmd.c_str()), bytes) ==
           ERROR_SUCCESS;
    } else {
      LONG rc = RegDeleteValueW(key, kValueName);
      ok = (rc == ERROR_SUCCESS || rc == ERROR_FILE_NOT_FOUND);
    }
    RegCloseKey(key);
  }

  MarkStartupInitialized();
  DiagnosticLogger::Shared().Log("info", "launch-at-login", enabled ? "Enabled startup entry" : "Disabled startup entry");
  flutter::EncodableMap res = Status();
  res[flutter::EncodableValue("ok")] = flutter::EncodableValue(ok);
  return res;
}
