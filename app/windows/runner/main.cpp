#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <algorithm>
#include <string>
#include <vector>

#include "flutter_window.h"
#include "preferences_store.h"
#include "tray_controller.h"
#include "utils.h"

namespace {

const wchar_t* kWindowTitle = L"Antigravity Task Notifier";
const wchar_t* kSingletonMutex = L"Local\\AntigravityTaskNotifierSingleton";

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t* command_line, _In_ int show_command) {
  HANDLE single_mutex = CreateMutexW(nullptr, TRUE, kSingletonMutex);
  if (single_mutex && GetLastError() == ERROR_ALREADY_EXISTS) {
    HWND existing = FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", kWindowTitle);
    if (existing) {
      PostMessageW(existing, kWmShowDashboard, 0, 0);
    }
    CloseHandle(single_mutex);
    return EXIT_SUCCESS;
  }

  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");
  std::vector<std::string> command_line_arguments = GetCommandLineArguments();
  bool background_flag =
      std::find(command_line_arguments.begin(), command_line_arguments.end(), "--background") !=
          command_line_arguments.end() ||
      std::find(command_line_arguments.begin(), command_line_arguments.end(), "--minimized") !=
          command_line_arguments.end();
  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  NotifierPreferences prefs = PreferencesStore::Shared().Load();
  bool start_silently = background_flag || prefs.start_in_background;

  FlutterWindow window(project, start_silently);
  Win32Window::Point origin(80, 60);
  Win32Window::Size size(780, 700);
  if (!window.Create(kWindowTitle, origin, size)) {
    if (single_mutex) CloseHandle(single_mutex);
    ::CoUninitialize();
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  TrayController::Shared().Cleanup();
  ::CoUninitialize();
  if (single_mutex) CloseHandle(single_mutex);
  ExitProcess(EXIT_SUCCESS);
}
