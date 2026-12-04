#include "diagnostic_logger.h"

#include <windows.h>

#include <filesystem>
#include <fstream>
#include <iomanip>
#include <sstream>

#include "app_paths.h"

namespace {

constexpr uintmax_t kMaxLogBytes = 2 * 1024 * 1024;

std::string EscapeJson(const std::string& input) {
  std::ostringstream oss;
  for (unsigned char c : input) {
    switch (c) {
      case '"': oss << "\\\""; break;
      case '\\': oss << "\\\\"; break;
      case '\b': oss << "\\b"; break;
      case '\f': oss << "\\f"; break;
      case '\n': oss << "\\n"; break;
      case '\r': oss << "\\r"; break;
      case '\t': oss << "\\t"; break;
      default:
        if (c < 0x20) {
          oss << "\\u00" << std::hex << std::setw(2) << std::setfill('0') << static_cast<int>(c);
        } else {
          oss << static_cast<char>(c);
        }
    }
  }
  return oss.str();
}

std::string IsoTimestampNow() {
  SYSTEMTIME st{};
  GetSystemTime(&st);
  char buf[64];
  snprintf(buf, sizeof(buf), "%04u-%02u-%02uT%02u:%02u:%02u.%03uZ",
           st.wYear, st.wMonth, st.wDay, st.wHour, st.wMinute, st.wSecond, st.wMilliseconds);
  return std::string(buf);
}

}  // namespace

DiagnosticLogger& DiagnosticLogger::Shared() {
  static DiagnosticLogger instance;
  return instance;
}

DiagnosticLogger::DiagnosticLogger() {
  std::wstring logs_dir = app_paths::LogsDir();
  app_paths::EnsureDir(logs_dir);
  log_file_path_ = (std::filesystem::path(logs_dir) / L"notifier.log").wstring();
}

void DiagnosticLogger::Log(const std::string& level, const std::string& source, const std::string& message) {
  std::lock_guard<std::mutex> lock(mutex_);
  std::error_code ec;
  std::filesystem::path p(log_file_path_);
  if (std::filesystem::exists(p, ec) && std::filesystem::file_size(p, ec) > kMaxLogBytes) {
    std::filesystem::path rotated = p;
    rotated += L".1";
    std::filesystem::remove(rotated, ec);
    std::filesystem::rename(p, rotated, ec);
  }

  std::ofstream out(p, std::ios::app | std::ios::binary);
  if (!out.is_open()) return;
  out << "{\"ts\":\"" << IsoTimestampNow() << "\",\"level\":\"" << EscapeJson(level)
      << "\",\"source\":\"" << EscapeJson(source) << "\",\"message\":\"" << EscapeJson(message) << "\"}\n";
}
