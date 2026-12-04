#ifndef RUNNER_PREFERENCES_STORE_H_
#define RUNNER_PREFERENCES_STORE_H_

#include <flutter/encodable_value.h>

#include <mutex>
#include <string>

struct NotifierPreferences {
  bool monitoring_enabled = true;
  bool start_monitoring_automatically = true;
  bool show_menu_bar_icon = false;
  bool background_monitoring_enabled = true;
  bool start_in_background = true;
  bool completion_notifications_enabled = true;
  std::string completion_sound = "Glass";
  bool notification_preview_enabled = true;
  bool approval_notifications_enabled = true;
  bool input_required_notifications_enabled = true;
  std::string action_required_sound = "Hero";

  flutter::EncodableMap ToEncodableMap() const;
};

class PreferencesStore {
 public:
  static PreferencesStore& Shared();

  NotifierPreferences Load();
  NotifierPreferences UpdateFromMap(const flutter::EncodableMap& map);
  NotifierPreferences SetMonitoringEnabled(bool enabled);

 private:
  PreferencesStore() = default;
  std::mutex mutex_;
};

#endif  // RUNNER_PREFERENCES_STORE_H_
