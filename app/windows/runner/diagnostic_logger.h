#ifndef RUNNER_DIAGNOSTIC_LOGGER_H_
#define RUNNER_DIAGNOSTIC_LOGGER_H_

#include <mutex>
#include <string>

class DiagnosticLogger {
 public:
  static DiagnosticLogger& Shared();

  void Log(const std::string& level, const std::string& source, const std::string& message);

 private:
  DiagnosticLogger();
  std::mutex mutex_;
  std::wstring log_file_path_;
};

#endif  // RUNNER_DIAGNOSTIC_LOGGER_H_
