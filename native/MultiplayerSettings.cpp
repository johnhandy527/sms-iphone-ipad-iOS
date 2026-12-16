#include "MultiplayerSettings.h"

#include <algorithm>
#include <cstdint>
#include <cstdlib>
#include <cstring>

namespace sms {
namespace {
// SMS Launcher's invite codes contain IPv4, port, and a 12-bit checksum.
int decodeInvite(const std::string& address, std::string& result)
{
    const bool dashed = address.size() == 14 && address[4] == '-' && address[9] == '-';
    if (!dashed && address.size() != 12) return 0;
    const std::string alphabet = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";
    uint64_t value = 0;
    for (size_t i = 0; i < address.size(); ++i) {
        if (dashed && (i == 4 || i == 9)) continue;
        char c = address[i];
        if (c >= 'a' && c <= 'z') c = static_cast<char>(c - 'a' + 'A');
        if (c == 'I' || c == 'L') c = '1';
        if (c == 'O') c = '0';
        auto digit = alphabet.find(c);
        if (digit == std::string::npos) return dashed ? -1 : 0;
        value = (value << 5) | digit;
    }
    const uint32_t expected = static_cast<uint32_t>(value & 0xfff);
    value >>= 12;
    unsigned char bytes[6];
    for (int i = 5; i >= 0; --i) { bytes[i] = static_cast<unsigned char>(value & 0xff); value >>= 8; }
    uint32_t hash = 0x811c9dc5u;
    for (unsigned char byte : bytes) hash = (hash ^ byte) * 0x01000193u;
    if (((hash ^ (hash >> 12) ^ (hash >> 24)) & 0xfff) != expected) return dashed ? -1 : 0;
    const unsigned port = (static_cast<unsigned>(bytes[4]) << 8) | bytes[5];
    if (!port) return -1;
    result = std::to_string(bytes[0]) + "." + std::to_string(bytes[1]) + "." + std::to_string(bytes[2]) + "." +
        std::to_string(bytes[3]) + ":" + std::to_string(port);
    return 1;
}

bool validPort(const std::string& port)
{
    if (port.empty() || port.size() > 5) return false;
    unsigned value = 0;
    for (char c : port) {
        if (c < '0' || c > '9') return false;
        value = value * 10 + static_cast<unsigned>(c - '0');
    }
    return value >= 1 && value <= 65535;
}

bool validAddress(const std::string& address)
{
    if (address.empty() || address.size() > 255) return false;
    for (unsigned char c : address) if (c <= 32 || c == 127) return false;
    if (address.front() == '[') {
        auto end = address.find(']');
        if (end == std::string::npos || end == 1) return false;
        return end + 1 == address.size() ||
            (address[end + 1] == ':' && validPort(address.substr(end + 2)));
    }
    if (address.find('[') != std::string::npos || address.find(']') != std::string::npos) return false;
    const auto first = address.find(':');
    if (first != std::string::npos && first == address.rfind(':')) {
        return first != 0 && validPort(address.substr(first + 1));
    }
    return true;
}
} // namespace

std::string multiplayerRoomCode(const std::string& address)
{
    size_t start = address.find_first_not_of(" \t\r\n");
    if (start == std::string::npos) return {};
    size_t end = address.find_last_not_of(" \t\r\n");
    std::string text = address.substr(start, end - start + 1);
    if (text.size() == 7 && (text[3] == '-' || text[3] == ' ')) text.erase(3, 1);
    if (text.size() != 6) return {};
    const std::string alphabet = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";
    for (char& c : text) {
        if (c >= 'a' && c <= 'z') c = static_cast<char>(c - 'a' + 'A');
        if (c == 'I' || c == 'L') c = '1';
        if (c == 'O') c = '0';
        if (alphabet.find(c) == std::string::npos) return {};
    }
    return text;
}

std::string validateMultiplayer(const MultiplayerSettings& settings)
{
    if (settings.mode == MultiplayerMode::Off) return {};
    if (settings.mode != MultiplayerMode::Host && settings.mode != MultiplayerMode::Join)
        return "Choose a multiplayer mode.";
    if (settings.name.size() > 23 || std::any_of(settings.name.begin(), settings.name.end(),
        [](unsigned char c) { return c < 32 || c == 127; }))
        return "Player names must be at most 23 UTF-8 bytes and contain no control characters.";
    if (!validPort(settings.port)) return "Enter a UDP port from 1 to 65535.";
    if (settings.mode == MultiplayerMode::Join) {
        std::string decoded;
        if (!multiplayerRoomCode(settings.address).empty()) return {};
        const int invite = decodeInvite(settings.address, decoded);
        if (invite < 0) return "That invite code is invalid. Check it with the host.";
        if (!invite && !validAddress(settings.address))
            return "Enter a host address, optionally followed by :port. Use [IPv6]:port for IPv6 with a port.";
    }
    return {};
}

void applyMultiplayer(const MultiplayerSettings& settings)
{
    unsetenv("SMS_MULTIPLAYER");
    unsetenv("SMS_MULTIPLAYER_NAME");
    unsetenv("SMS_MULTIPLAYER_ADDRESS");
    unsetenv("SMS_MULTIPLAYER_PORT");
    if (settings.mode == MultiplayerMode::Off) return;
    setenv("SMS_MULTIPLAYER", settings.mode == MultiplayerMode::Host ? "host" : "join", 1);
    setenv("SMS_MULTIPLAYER_PORT", settings.port.c_str(), 1);
    if (!settings.name.empty()) setenv("SMS_MULTIPLAYER_NAME", settings.name.c_str(), 1);
    if (settings.mode == MultiplayerMode::Join) {
        std::string decoded;
        const std::string& address = decodeInvite(settings.address, decoded) == 1 ? decoded : settings.address;
        setenv("SMS_MULTIPLAYER_ADDRESS", address.c_str(), 1);
    }
}

const char* multiplayerSaveDirectory(const char* mode)
{
    return mode && std::strcmp(mode, "join") == 0 ? "MultiplayerGuestSaves" : "Saves";
}
} // namespace sms
