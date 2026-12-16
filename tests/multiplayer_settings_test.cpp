#include "MultiplayerSettings.h"

#include <cstdlib>
#include <iostream>
#include <string>

static void check(bool condition, const char* description)
{
    if (!condition) {
        std::cerr << description << '\n';
        std::exit(1);
    }
}

static bool isEnv(const char* name, const char* expected)
{
    const char* actual = std::getenv(name);
    return actual && std::string(actual) == expected;
}

int main()
{
    using namespace sms;
    check(std::string(multiplayerSaveDirectory(nullptr)) == "Saves", "Single player should use normal saves");
    check(std::string(multiplayerSaveDirectory("host")) == "Saves", "Host should use normal saves");
    check(std::string(multiplayerSaveDirectory("join")) == "MultiplayerGuestSaves", "Guest should use separate saves");
    MultiplayerSettings options;
    options.port = "invalid";
    check(validateMultiplayer(options).empty(), "Single player should ignore unused multiplayer fields");
    setenv("SMS_MULTIPLAYER", "join", 1);
    setenv("SMS_MULTIPLAYER_ADDRESS", "old", 1);
    applyMultiplayer(options);
    check(!std::getenv("SMS_MULTIPLAYER") && !std::getenv("SMS_MULTIPLAYER_ADDRESS"), "Off should clear old multiplayer settings");

    options.mode = MultiplayerMode::Host;
    options.port = "24002";
    options.name = "Mario";
    check(validateMultiplayer(options).empty(), "Host settings should be valid without an address");
    applyMultiplayer(options);
    check(isEnv("SMS_MULTIPLAYER", "host") && isEnv("SMS_MULTIPLAYER_PORT", "24002") &&
          isEnv("SMS_MULTIPLAYER_NAME", "Mario") && !std::getenv("SMS_MULTIPLAYER_ADDRESS"), "Host environment is incorrect");

    options.mode = MultiplayerMode::Join;
    for (const char* address : {"example.org", "192.168.1.2:24003", "2001:db8::1", "[2001:db8::1]:24003"}) {
        options.address = address;
        check(validateMultiplayer(options).empty(), "Valid host address was rejected");
    }
    applyMultiplayer(options);
    check(isEnv("SMS_MULTIPLAYER", "join") && isEnv("SMS_MULTIPLAYER_ADDRESS", "[2001:db8::1]:24003"), "Join environment is incorrect");
    options.address = "SC07-2AJX-R829"; // SMS Launcher: 203.0.113.42:24002
    check(validateMultiplayer(options).empty(), "PC launcher invite was rejected");
    applyMultiplayer(options);
    check(isEnv("SMS_MULTIPLAYER_ADDRESS", "203.0.113.42:24002"), "PC launcher invite decoded incorrectly");
    options.address = "SC07-2AJX-R828";
    check(!validateMultiplayer(options).empty(), "Invite with a bad checksum was accepted");
    options.address = "KQ7-M2D";
    check(validateMultiplayer(options).empty(), "PC room code was rejected");
    check(multiplayerRoomCode(" kq7 m2d ") == "KQ7M2D", "PC room code normalization failed");
    check(multiplayerRoomCode("KO7ML2") == "K07M12", "PC room code aliases failed");
    check(multiplayerRoomCode("KQ7-M2U").empty(), "Invalid PC room code was accepted");
    for (const char* address : {"", "example.org:", "host:65536", "[::1", "[::1]junk", "host name"}) {
        options.address = address;
        check(!validateMultiplayer(options).empty(), "Invalid host address was accepted");
    }
    options.address = "example.org";
    for (const char* port : {"", "0", "65536", "2x", "123456"}) {
        options.port = port;
        check(!validateMultiplayer(options).empty(), "Invalid port was accepted");
    }
    options.port = "65535";
    options.name = std::string(24, 'x');
    check(!validateMultiplayer(options).empty(), "A name exceeding the engine limit was accepted");
    options.name = std::string(23, 'x');
    check(validateMultiplayer(options).empty(), "Boundary-length name or port was rejected");
    options.name = "";
    applyMultiplayer(options);
    check(!std::getenv("SMS_MULTIPLAYER_NAME"), "An empty name should use the engine default");
    applyMultiplayer({});
    return 0;
}
