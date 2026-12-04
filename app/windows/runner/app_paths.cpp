#include "app_paths.h"

#include <windows.h>
#include <bcrypt.h>

#include <filesystem>
#include <iomanip>
#include <sstream>
#include <vector>

namespace app_paths {

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return L"";
  int len = MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
  if (len <= 0) return L"";
  std::wstring out(static_cast<size_t>(len), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), out.data(), len);
  return out;
}

std::string WideToUtf8(const std::wstring& wide) {
  if (wide.empty()) return "";
  int len = WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()), nullptr, 0, nullptr, nullptr);
  if (len <= 0) return "";
  std::string out(static_cast<size_t>(len), '\0');
  WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()), out.data(), len, nullptr, nullptr);
  return out;
}

static std::wstring GetEnvVar(const wchar_t* name) {
  DWORD len = GetEnvironmentVariableW(name, nullptr, 0);
  if (len == 0) return L"";
  std::wstring val(static_cast<size_t>(len), L'\0');
  DWORD copied = GetEnvironmentVariableW(name, val.data(), len);
  if (copied == 0) return L"";
  val.resize(copied);
  return val;
}

std::wstring HomeDir() {
  std::wstring override_home = GetEnvVar(L"ANTIGRAVITY_NOTIFIER_HOME");
  if (!override_home.empty()) return override_home;
  std::wstring profile = GetEnvVar(L"USERPROFILE");
  if (!profile.empty()) return profile;
  std::wstring home_drive = GetEnvVar(L"HOMEDRIVE");
  std::wstring home_path = GetEnvVar(L"HOMEPATH");
  if (!home_drive.empty() && !home_path.empty()) return home_drive + home_path;
  return L"C:\\";
}

std::wstring LocalAppDataDir() {
  std::wstring local = GetEnvVar(L"LOCALAPPDATA");
  if (!local.empty()) return local;
  return (std::filesystem::path(HomeDir()) / L"AppData" / L"Local").wstring();
}

std::wstring AppSupportDir() {
  return (std::filesystem::path(LocalAppDataDir()) / L"AntigravityTaskNotifier").wstring();
}

std::wstring LogsDir() {
  return (std::filesystem::path(AppSupportDir()) / L"Logs").wstring();
}

std::wstring RunDir() {
  std::wstring override_run = GetEnvVar(L"ANTIGRAVITY_NOTIFIER_RUN_DIR");
  if (!override_run.empty()) return override_run;
  return (std::filesystem::path(HomeDir()) / L".agynotify").wstring();
}

static std::string Sha256Hex12(const std::string& input) {
  BCRYPT_ALG_HANDLE alg = nullptr;
  BCRYPT_HASH_HANDLE hash = nullptr;
  std::string result = "events";
  if (BCryptOpenAlgorithmProvider(&alg, BCRYPT_SHA256_ALGORITHM, nullptr, 0) == 0) {
    DWORD hash_len = 0, cb_data = 0;
    BCryptGetProperty(alg, BCRYPT_HASH_LENGTH, reinterpret_cast<PUCHAR>(&hash_len), sizeof(DWORD), &cb_data, 0);
    if (hash_len == 32 && BCryptCreateHash(alg, &hash, nullptr, 0, nullptr, 0, 0) == 0) {
      BCryptHashData(hash, reinterpret_cast<PUCHAR>(const_cast<char*>(input.data())), static_cast<ULONG>(input.size()), 0);
      std::vector<unsigned char> digest(32);
      if (BCryptFinishHash(hash, digest.data(), 32, 0) == 0) {
        std::ostringstream oss;
        for (size_t i = 0; i < 6; ++i) {
          oss << std::hex << std::setw(2) << std::setfill('0') << static_cast<int>(digest[i]);
        }
        result = oss.str();
      }
      BCryptDestroyHash(hash);
    }
    BCryptCloseAlgorithmProvider(alg, 0);
  }
  return result;
}

std::wstring PipeName() {
  std::wstring run_dir = RunDir();
  std::wstring default_run = (std::filesystem::path(HomeDir()) / L".agynotify").wstring();
  if (run_dir == default_run) {
    return L"\\\\.\\pipe\\agynotify-events";
  }
  std::string suffix = Sha256Hex12(WideToUtf8(run_dir));
  return L"\\\\.\\pipe\\agynotify-" + Utf8ToWide(suffix);
}

std::wstring TokenFilePath() {
  return (std::filesystem::path(RunDir()) / L"ipc.token").wstring();
}

std::wstring PluginInstallDir() {
  return (std::filesystem::path(HomeDir()) / L".gemini" / L"config" / L"plugins" / L"task-notifier").wstring();
}

std::wstring ExePath() {
  std::wstring buf(MAX_PATH, L'\0');
  DWORD len = GetModuleFileNameW(nullptr, buf.data(), MAX_PATH);
  if (len >= MAX_PATH) {
    buf.resize(32768);
    len = GetModuleFileNameW(nullptr, buf.data(), static_cast<DWORD>(buf.size()));
  }
  buf.resize(len);
  return buf;
}

std::wstring ExeDir() {
  return std::filesystem::path(ExePath()).parent_path().wstring();
}

std::wstring BundledSoundsDir() {
  return (std::filesystem::path(ExeDir()) / L"data" / L"sounds").wstring();
}

std::wstring BundledPluginDir() {
  return (std::filesystem::path(ExeDir()) / L"data" / L"antigravity-plugin").wstring();
}

std::wstring BundledAppIconPngPath() {
  return (std::filesystem::path(ExeDir()) / L"data" / L"flutter_assets" / L"assets" / L"images" / L"app_icon.png").wstring();
}

void EnsureDir(const std::wstring& path) {
  std::error_code ec;
  std::filesystem::create_directories(std::filesystem::path(path), ec);
}

}  // namespace app_paths
