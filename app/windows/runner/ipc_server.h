#ifndef RUNNER_IPC_SERVER_H_
#define RUNNER_IPC_SERVER_H_

#include <windows.h>

#include <flutter/encodable_value.h>

#include <atomic>
#include <functional>
#include <mutex>
#include <string>
#include <thread>
#include <unordered_map>

class IPCServer {
 public:
  static IPCServer& Shared();

  std::function<void()> on_connection_state_changed;

  void Start();
  void Stop();
  void RefreshEnvironmentStatus();
  flutter::EncodableMap ConnectionStatusMap();
  std::wstring PluginPath() const;

 private:
  IPCServer() = default;
  ~IPCServer();

  void ServerLoop();
  void HandleClientPipe(HANDLE pipe);
  std::string ProcessPayload(const std::string& line);
  std::string EnsureSharedToken();
  bool VerifyHmacSha256(const std::string& secret, const std::string& message, const std::string& signature_hex);
  bool RegisterNonceIfFresh(const std::string& nonce, int64_t now_sec);
  bool DetectAntigravityRunning() const;

  std::atomic<bool> running_{false};
  std::atomic<bool> is_listening_{false};
  std::thread worker_thread_;
  std::string shared_token_;

  std::mutex state_mutex_;
  std::unordered_map<std::string, int64_t> seen_nonces_;
  std::string last_surface_;
  bool waiting_for_user_input_ = false;
  bool ide_running_ = false;
  bool plugin_installed_ = false;
};

#endif  // RUNNER_IPC_SERVER_H_
