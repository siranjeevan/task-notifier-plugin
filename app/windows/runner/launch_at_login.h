#ifndef RUNNER_LAUNCH_AT_LOGIN_H_
#define RUNNER_LAUNCH_AT_LOGIN_H_

#include <flutter/encodable_value.h>

class LaunchAtLoginManager {
 public:
  static LaunchAtLoginManager& Shared();

  flutter::EncodableMap Status();
  flutter::EncodableMap SetEnabled(bool enabled);
  void EnsureDefaultStartup();

 private:
  LaunchAtLoginManager() = default;
};

#endif  // RUNNER_LAUNCH_AT_LOGIN_H_
