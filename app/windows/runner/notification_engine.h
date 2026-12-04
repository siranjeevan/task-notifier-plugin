#ifndef RUNNER_NOTIFICATION_ENGINE_H_
#define RUNNER_NOTIFICATION_ENGINE_H_

#include <cstdint>
#include <functional>
#include <mutex>
#include <optional>
#include <string>
#include <unordered_map>

struct IncomingNotifierEvent {
  std::string schema_version;
  std::string event_id;
  std::string event_type;
  std::string subtype;
  std::string source_hook;
  std::string timestamp;
  int64_t timestamp_unix_ms = 0;
  std::string nonce;
  std::string signature;
  std::string conversation_id;
  std::string workspace_name;
  std::optional<std::string> model_name;
  std::optional<std::string> task_preview;
  std::optional<std::string> tool_name;
  std::optional<std::string> termination_reason;
  std::optional<bool> fully_idle;
  std::optional<int64_t> duration_ms;
  std::string ide_surface;
};

class NotificationEngine {
 public:
  static NotificationEngine& Shared();

  std::function<void()> on_state_changed;

  std::string HandleEvent(const IncomingNotifierEvent& event);
  bool SendTestNotification(const std::string& kind, std::string& error_out);
  void PreviewSound(const std::string& sound_name);
  void OpenSystemNotificationSettings();

 private:
  NotificationEngine();
  void RegisterAppUserModelId();
  bool IsDuplicateEvent(const std::string& event_id);
  void PlayNotificationSound(const std::string& sound_name);
  bool ShowToast(const std::string& title, const std::string& body, std::string& error_out);

  std::mutex dedup_mutex_;
  std::unordered_map<std::string, int64_t> seen_event_ids_;
};

#endif  // RUNNER_NOTIFICATION_ENGINE_H_
