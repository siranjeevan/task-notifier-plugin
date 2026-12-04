#include "ipc_server.h"

#include <windows.h>
#include <bcrypt.h>
#include <tlhelp32.h>

#include <cctype>
#include <chrono>
#include <cstdio>
#include <filesystem>
#include <fstream>
#include <iomanip>
#include <sstream>
#include <vector>

#include "app_paths.h"
#include "diagnostic_logger.h"
#include "notification_engine.h"

namespace {

// Lightweight JSON reader for flat + metadata-nested SignedNotifierEvent objects (no exceptions).
bool FindJsonValueStart(const std::string& json, const std::string& key, size_t& val_start) {
  std::string needle = "\"" + key + "\"";
  size_t pos = 0;
  while (pos < json.size()) {
    size_t found = json.find(needle, pos);
    if (found == std::string::npos) return false;
    size_t after = found + needle.size();
    while (after < json.size() && std::isspace(static_cast<unsigned char>(json[after]))) ++after;
    if (after < json.size() && json[after] == ':') {
      ++after;
      while (after < json.size() && std::isspace(static_cast<unsigned char>(json[after]))) ++after;
      val_start = after;
      return true;
    }
    pos = after;
  }
  return false;
}

bool ExtractJsonString(const std::string& json, const std::string& key, std::string& out) {
  size_t pos = 0;
  if (!FindJsonValueStart(json, key, pos)) return false;
  if (pos >= json.size() || json[pos] != '"') return false;
  ++pos;
  std::string result;
  while (pos < json.size()) {
    char c = json[pos++];
    if (c == '"') {
      out = result;
      return true;
    }
    if (c == '\\' && pos < json.size()) {
      char esc = json[pos++];
      switch (esc) {
        case '"': result += '"'; break;
        case '\\': result += '\\'; break;
        case '/': result += '/'; break;
        case 'b': result += '\b'; break;
        case 'f': result += '\f'; break;
        case 'n': result += '\n'; break;
        case 'r': result += '\r'; break;
        case 't': result += '\t'; break;
        case 'u': {
          if (pos + 4 <= json.size()) {
            unsigned int code = 0;
            if (sscanf_s(json.substr(pos, 4).c_str(), "%x", &code) == 1) {
              if (code < 0x80) {
                result += static_cast<char>(code);
              } else {
                result += app_paths::WideToUtf8(std::wstring(1, static_cast<wchar_t>(code)));
              }
              pos += 4;
            }
          }
          break;
        }
        default: result += esc; break;
      }
    } else {
      result += c;
    }
  }
  return false;
}

bool ExtractJsonBool(const std::string& json, const std::string& key, bool& out) {
  size_t pos = 0;
  if (!FindJsonValueStart(json, key, pos)) return false;
  if (json.compare(pos, 4, "true") == 0) {
    out = true;
    return true;
  }
  if (json.compare(pos, 5, "false") == 0) {
    out = false;
    return true;
  }
  return false;
}

bool ExtractJsonInt64(const std::string& json, const std::string& key, int64_t& out) {
  size_t pos = 0;
  if (!FindJsonValueStart(json, key, pos)) return false;
  if (pos >= json.size() || (!std::isdigit(static_cast<unsigned char>(json[pos])) && json[pos] != '-')) {
    return false;
  }
  long long v = 0;
  if (sscanf_s(json.c_str() + pos, "%lld", &v) == 1) {
    out = static_cast<int64_t>(v);
    return true;
  }
  return false;
}

bool ExtractJsonObjectSlice(const std::string& json, const std::string& key, std::string& out) {
  size_t pos = 0;
  if (!FindJsonValueStart(json, key, pos)) return false;
  if (pos >= json.size() || json[pos] != '{') return false;
  int depth = 0;
  bool in_str = false;
  for (size_t i = pos; i < json.size(); ++i) {
    char c = json[i];
    if (c == '"' && (i == 0 || json[i - 1] != '\\')) {
      in_str = !in_str;
    } else if (!in_str) {
      if (c == '{') ++depth;
      else if (c == '}') {
        --depth;
        if (depth == 0) {
          out = json.substr(pos, i - pos + 1);
          return true;
        }
      }
    }
  }
  return false;
}

bool ParseIso8601UtcMs(const std::string& ts, int64_t& out_ms) {
  int year = 0, month = 0, day = 0, hour = 0, minute = 0, second = 0;
  int ms = 0;
  if (sscanf_s(ts.c_str(), "%d-%d-%dT%d:%d:%d", &year, &month, &day, &hour, &minute, &second) < 6) {
    return false;
  }
  size_t dot = ts.find('.');
  if (dot != std::string::npos) {
    int parsed_ms = 0;
    if (sscanf_s(ts.c_str() + dot + 1, "%3d", &parsed_ms) == 1) {
      ms = parsed_ms;
    }
  }
  SYSTEMTIME st{};
  st.wYear = static_cast<WORD>(year);
  st.wMonth = static_cast<WORD>(month);
  st.wDay = static_cast<WORD>(day);
  st.wHour = static_cast<WORD>(hour);
  st.wMinute = static_cast<WORD>(minute);
  st.wSecond = static_cast<WORD>(second);
  st.wMilliseconds = static_cast<WORD>(ms);
  FILETIME ft{};
  if (!SystemTimeToFileTime(&st, &ft)) return false;
  ULARGE_INTEGER uli{};
  uli.LowPart = ft.dwLowDateTime;
  uli.HighPart = ft.dwHighDateTime;
  // Windows epoch (1601-01-01) to Unix epoch (1970-01-01) in 100ns ticks
  constexpr uint64_t kEpochDiff = 116444736000000000ULL;
  if (uli.QuadPart < kEpochDiff) return false;
  out_ms = static_cast<int64_t>((uli.QuadPart - kEpochDiff) / 10000ULL);
  return true;
}

int64_t NowUnixMs() {
  FILETIME ft{};
  GetSystemTimeAsFileTime(&ft);
  ULARGE_INTEGER uli{};
  uli.LowPart = ft.dwLowDateTime;
  uli.HighPart = ft.dwHighDateTime;
  constexpr uint64_t kEpochDiff = 116444736000000000ULL;
  return static_cast<int64_t>((uli.QuadPart - kEpochDiff) / 10000ULL);
}

std::string AckJson(bool ok, const std::string& event_id, const std::string& status, const std::string& err) {
  std::ostringstream oss;
  oss << "{\"ok\":" << (ok ? "true" : "false");
  if (!event_id.empty()) oss << ",\"eventId\":\"" << event_id << "\"";
  if (!status.empty()) oss << ",\"status\":\"" << status << "\"";
  if (!err.empty()) oss << ",\"error\":\"" << err << "\"";
  oss << "}\n";
  return oss.str();
}

bool ConstantTimeEqualsLowerHex(const std::string& a, const std::string& b) {
  if (a.size() != b.size()) return false;
  unsigned char diff = 0;
  for (size_t i = 0; i < a.size(); ++i) {
    char ca = static_cast<char>(std::tolower(static_cast<unsigned char>(a[i])));
    char cb = static_cast<char>(std::tolower(static_cast<unsigned char>(b[i])));
    diff |= static_cast<unsigned char>(ca ^ cb);
  }
  return diff == 0;
}

}  // namespace

IPCServer& IPCServer::Shared() {
  static IPCServer instance;
  return instance;
}

IPCServer::~IPCServer() {
  Stop();
}

std::wstring IPCServer::PluginPath() const {
  return app_paths::PluginInstallDir();
}

std::string IPCServer::EnsureSharedToken() {
  std::wstring run_dir = app_paths::RunDir();
  app_paths::EnsureDir(run_dir);
  std::wstring token_path = app_paths::TokenFilePath();

  std::ifstream in(token_path, std::ios::binary);
  if (in.is_open()) {
    std::string content((std::istreambuf_iterator<char>(in)), std::istreambuf_iterator<char>());
    while (!content.empty() && std::isspace(static_cast<unsigned char>(content.back()))) {
      content.pop_back();
    }
    bool valid_hex = content.size() == 64 &&
                     std::all_of(content.begin(), content.end(),
                                 [](unsigned char c) { return std::isxdigit(c) != 0; });
    if (valid_hex) {
      return content;
    }
  }

  std::vector<unsigned char> random_bytes(32);
  BCryptGenRandom(nullptr, random_bytes.data(), static_cast<ULONG>(random_bytes.size()),
                  BCRYPT_USE_SYSTEM_PREFERRED_RNG);
  std::ostringstream oss;
  for (unsigned char b : random_bytes) {
    oss << std::hex << std::setw(2) << std::setfill('0') << static_cast<int>(b);
  }
  std::string token = oss.str();
  std::ofstream out(token_path, std::ios::binary | std::ios::trunc);
  if (out.is_open()) {
    out << token << "\n";
  }
  return token;
}

bool IPCServer::VerifyHmacSha256(const std::string& secret, const std::string& message,
                                 const std::string& signature_hex) {
  BCRYPT_ALG_HANDLE alg = nullptr;
  BCRYPT_HASH_HANDLE hash = nullptr;
  bool verified = false;
  if (BCryptOpenAlgorithmProvider(&alg, BCRYPT_SHA256_ALGORITHM, nullptr, BCRYPT_ALG_HANDLE_HMAC_FLAG) == 0) {
    if (BCryptCreateHash(alg, &hash, nullptr, 0, reinterpret_cast<PUCHAR>(const_cast<char*>(secret.data())),
                         static_cast<ULONG>(secret.size()), 0) == 0) {
      BCryptHashData(hash, reinterpret_cast<PUCHAR>(const_cast<char*>(message.data())),
                     static_cast<ULONG>(message.size()), 0);
      std::vector<unsigned char> digest(32);
      if (BCryptFinishHash(hash, digest.data(), 32, 0) == 0) {
        std::ostringstream oss;
        for (unsigned char b : digest) {
          oss << std::hex << std::setw(2) << std::setfill('0') << static_cast<int>(b);
        }
        verified = ConstantTimeEqualsLowerHex(oss.str(), signature_hex);
      }
      BCryptDestroyHash(hash);
    }
    BCryptCloseAlgorithmProvider(alg, 0);
  }
  return verified;
}

bool IPCServer::RegisterNonceIfFresh(const std::string& nonce, int64_t now_sec) {
  std::lock_guard<std::mutex> lock(state_mutex_);
  auto it = seen_nonces_.find(nonce);
  if (it != seen_nonces_.end() && (now_sec - it->second) < 600) {
    return false;
  }
  if (seen_nonces_.size() > 500) {
    for (auto iter = seen_nonces_.begin(); iter != seen_nonces_.end();) {
      if ((now_sec - iter->second) >= 600) {
        iter = seen_nonces_.erase(iter);
      } else {
        ++iter;
      }
    }
  }
  seen_nonces_[nonce] = now_sec;
  return true;
}

bool IPCServer::DetectAntigravityRunning() const {
  HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if (snap == INVALID_HANDLE_VALUE) return false;
  PROCESSENTRY32W entry{};
  entry.dwSize = sizeof(entry);
  bool found = false;
  if (Process32FirstW(snap, &entry)) {
    do {
      std::string name = app_paths::WideToUtf8(entry.szExeFile);
      for (char& c : name) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
      if (name == "antigravity.exe" || name == "antigravity ide.exe" || name == "agy.exe") {
        found = true;
        break;
      }
    } while (Process32NextW(snap, &entry));
  }
  CloseHandle(snap);
  return found;
}

void IPCServer::RefreshEnvironmentStatus() {
  std::error_code ec;
  std::filesystem::path manifest = std::filesystem::path(PluginPath()) / L"plugin.json";
  bool installed = std::filesystem::exists(manifest, ec);
  bool running = DetectAntigravityRunning();
  {
    std::lock_guard<std::mutex> lock(state_mutex_);
    plugin_installed_ = installed;
    ide_running_ = running;
  }
}

flutter::EncodableMap IPCServer::ConnectionStatusMap() {
  RefreshEnvironmentStatus();
  std::lock_guard<std::mutex> lock(state_mutex_);
  std::string state = "waiting_for_ide";
  bool connected = false;
  if (!is_listening_) {
    state = "bridge_offline";
  } else if (!plugin_installed_) {
    state = "plugin_not_installed";
  } else if (waiting_for_user_input_ || !last_surface_.empty()) {
    state = "connected";
    connected = true;
  } else if (ide_running_) {
    state = "ide_running_awaiting_event";
    connected = true;
  }

  return flutter::EncodableMap{
      {flutter::EncodableValue("state"), flutter::EncodableValue(state)},
      {flutter::EncodableValue("ipcListening"), flutter::EncodableValue(is_listening_.load())},
      {flutter::EncodableValue("socketPath"), flutter::EncodableValue(app_paths::WideToUtf8(app_paths::PipeName()))},
      {flutter::EncodableValue("ideRunning"), flutter::EncodableValue(ide_running_)},
      {flutter::EncodableValue("connected"), flutter::EncodableValue(connected)},
      {flutter::EncodableValue("connectedSurface"), flutter::EncodableValue(last_surface_)},
      {flutter::EncodableValue("waitingForUserInput"), flutter::EncodableValue(waiting_for_user_input_)},
      {flutter::EncodableValue("pluginInstalled"), flutter::EncodableValue(plugin_installed_)},
      {flutter::EncodableValue("pluginPath"), flutter::EncodableValue(app_paths::WideToUtf8(PluginPath()))},
  };
}

void IPCServer::Start() {
  if (running_.exchange(true)) return;
  shared_token_ = EnsureSharedToken();
  RefreshEnvironmentStatus();
  is_listening_ = true;
  worker_thread_ = std::thread(&IPCServer::ServerLoop, this);
  DiagnosticLogger::Shared().Log("info", "ipc", "Windows Named Pipe IPC listening");
}

void IPCServer::Stop() {
  if (!running_.exchange(false)) return;
  is_listening_ = false;
  // Unblock ConnectNamedPipe by briefly opening the pipe as client
  std::wstring pipe_name = app_paths::PipeName();
  HANDLE wake = CreateFileW(pipe_name.c_str(), GENERIC_WRITE, 0, nullptr, OPEN_EXISTING, 0, nullptr);
  if (wake != INVALID_HANDLE_VALUE) {
    CloseHandle(wake);
  }
  if (worker_thread_.joinable()) {
    worker_thread_.join();
  }
}

void IPCServer::ServerLoop() {
  std::wstring pipe_name = app_paths::PipeName();
  while (running_) {
    HANDLE pipe = CreateNamedPipeW(
        pipe_name.c_str(),
        PIPE_ACCESS_DUPLEX,
        PIPE_TYPE_BYTE | PIPE_READMODE_BYTE | PIPE_WAIT,
        PIPE_UNLIMITED_INSTANCES,
        8192,
        65536,
        0,
        nullptr);
    if (pipe == INVALID_HANDLE_VALUE) {
      Sleep(250);
      continue;
    }

    BOOL connected = ConnectNamedPipe(pipe, nullptr) ? TRUE : (GetLastError() == ERROR_PIPE_CONNECTED);
    if (!running_) {
      CloseHandle(pipe);
      break;
    }
    if (connected) {
      HandleClientPipe(pipe);
    }
    DisconnectNamedPipe(pipe);
    CloseHandle(pipe);
  }
}

void IPCServer::HandleClientPipe(HANDLE pipe) {
  std::string buffer;
  char chunk[4096];
  DWORD bytes_read = 0;
  while (ReadFile(pipe, chunk, sizeof(chunk), &bytes_read, nullptr) && bytes_read > 0) {
    buffer.append(chunk, bytes_read);
    if (buffer.find('\n') != std::string::npos || buffer.size() > 65536) {
      break;
    }
  }
  size_t nl = buffer.find('\n');
  std::string line = (nl != std::string::npos) ? buffer.substr(0, nl) : buffer;
  while (!line.empty() && (line.back() == '\r' || line.back() == ' ')) line.pop_back();
  if (line.empty()) return;

  std::string reply = ProcessPayload(line);
  DWORD written = 0;
  WriteFile(pipe, reply.data(), static_cast<DWORD>(reply.size()), &written, nullptr);
  FlushFileBuffers(pipe);
}

std::string IPCServer::ProcessPayload(const std::string& line) {
  std::string schema_version, event_id, event_type, subtype, source_hook, timestamp, nonce, signature;
  if (!ExtractJsonString(line, "schemaVersion", schema_version) ||
      !ExtractJsonString(line, "eventId", event_id) ||
      !ExtractJsonString(line, "eventType", event_type) ||
      !ExtractJsonString(line, "subtype", subtype) ||
      !ExtractJsonString(line, "sourceHook", source_hook) ||
      !ExtractJsonString(line, "timestamp", timestamp) ||
      !ExtractJsonString(line, "nonce", nonce) ||
      !ExtractJsonString(line, "signature", signature) ||
      schema_version != "1.0") {
    return AckJson(false, "", "", "malformed_envelope");
  }

  std::string meta_json;
  if (!ExtractJsonObjectSlice(line, "metadata", meta_json)) {
    return AckJson(false, event_id, "", "missing_metadata");
  }

  std::string conversation_id, workspace_name, ide_surface;
  if (!ExtractJsonString(meta_json, "conversationId", conversation_id) ||
      !ExtractJsonString(meta_json, "workspaceName", workspace_name) ||
      !ExtractJsonString(meta_json, "ideSurface", ide_surface)) {
    return AckJson(false, event_id, "", "invalid_metadata");
  }

  int64_t ts_ms = 0;
  if (!ParseIso8601UtcMs(timestamp, ts_ms)) {
    return AckJson(false, event_id, "", "invalid_timestamp");
  }
  int64_t now_ms = NowUnixMs();
  int64_t skew_ms = (now_ms > ts_ms) ? (now_ms - ts_ms) : (ts_ms - now_ms);
  if (skew_ms > 60000) {
    return AckJson(false, event_id, "", "timestamp_skew_exceeded");
  }

  std::string s_tmp;
  bool b_tmp = false;
  int64_t i_tmp = 0;

  IncomingNotifierEvent ev;
  ev.schema_version = schema_version;
  ev.event_id = event_id;
  ev.event_type = event_type;
  ev.subtype = subtype;
  ev.source_hook = source_hook;
  ev.timestamp = timestamp;
  ev.timestamp_unix_ms = ts_ms;
  ev.nonce = nonce;
  ev.signature = signature;
  ev.conversation_id = conversation_id;
  ev.workspace_name = workspace_name;
  ev.ide_surface = ide_surface;
  if (ExtractJsonString(meta_json, "modelName", s_tmp)) ev.model_name = s_tmp;
  if (ExtractJsonString(meta_json, "taskPreview", s_tmp)) ev.task_preview = s_tmp;
  if (ExtractJsonString(meta_json, "toolName", s_tmp)) ev.tool_name = s_tmp;
  if (ExtractJsonString(meta_json, "terminationReason", s_tmp)) ev.termination_reason = s_tmp;
  if (ExtractJsonBool(meta_json, "fullyIdle", b_tmp)) ev.fully_idle = b_tmp;
  if (ExtractJsonInt64(meta_json, "durationMs", i_tmp)) ev.duration_ms = i_tmp;

  std::ostringstream canonical;
  canonical << ev.schema_version << "\n"
            << ev.event_id << "\n"
            << ev.event_type << "\n"
            << ev.subtype << "\n"
            << ev.source_hook << "\n"
            << ev.timestamp << "\n"
            << ev.nonce << "\n"
            << ev.conversation_id << "\n"
            << ev.workspace_name << "\n"
            << ev.model_name.value_or("") << "\n"
            << ev.task_preview.value_or("") << "\n"
            << ev.tool_name.value_or("") << "\n"
            << ev.termination_reason.value_or("") << "\n"
            << (ev.fully_idle.has_value() ? (*ev.fully_idle ? "true" : "false") : "") << "\n"
            << (ev.duration_ms.has_value() ? std::to_string(*ev.duration_ms) : "") << "\n"
            << ev.ide_surface;

  if (!VerifyHmacSha256(shared_token_, canonical.str(), signature)) {
    return AckJson(false, event_id, "", "invalid_signature");
  }
  if (!RegisterNonceIfFresh(nonce, now_ms / 1000)) {
    return AckJson(false, event_id, "duplicate", "replay_nonce");
  }

  {
    std::lock_guard<std::mutex> lock(state_mutex_);
    last_surface_ = ide_surface;
    if (event_type == "agent.input_required" || event_type == "agent.approval_required") {
      waiting_for_user_input_ = true;
    } else if (event_type == "agent.input_resolved" || event_type == "task.completed" ||
               event_type == "task.failed") {
      waiting_for_user_input_ = false;
    }
  }

  std::string status = NotificationEngine::Shared().HandleEvent(ev);
  if (on_connection_state_changed) on_connection_state_changed();
  return AckJson(true, event_id, status, "");
}
