#pragma once

#include <string>

namespace sms {

enum class MultiplayerMode { Off, Host, Join };

struct MultiplayerSettings {
    MultiplayerMode mode = MultiplayerMode::Off;
    std::string name;
    std::string address;
    std::string port = "24002";
};

// Empty means the options are suitable for the pinned multiplayer engine.
std::string validateMultiplayer(const MultiplayerSettings& settings);
void applyMultiplayer(const MultiplayerSettings& settings);
const char* multiplayerSaveDirectory(const char* mode);

} // namespace sms
