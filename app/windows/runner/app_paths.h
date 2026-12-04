#ifndef RUNNER_APP_PATHS_H_
#define RUNNER_APP_PATHS_H_

#include <string>

namespace app_paths {

std::wstring Utf8ToWide(const std::string& utf8);
std::string WideToUtf8(const std::wstring& wide);

std::wstring HomeDir();
std::wstring LocalAppDataDir();
std::wstring AppSupportDir();
std::wstring LogsDir();
std::wstring RunDir();
std::wstring PipeName();
std::wstring TokenFilePath();
std::wstring PluginInstallDir();
std::wstring ExePath();
std::wstring ExeDir();
std::wstring BundledSoundsDir();
std::wstring BundledPluginDir();
std::wstring BundledAppIconPngPath();

void EnsureDir(const std::wstring& path);

}  // namespace app_paths

#endif  // RUNNER_APP_PATHS_H_
