#import <Foundation/Foundation.h>
#import "../ios/RoomRelay.h"
#include <arpa/inet.h>
#include <sys/socket.h>
#include <unistd.h>
#include <cstdio>
#include <cstdlib>
#include <cstring>

int main(int argc, char** argv)
{
    if (argc != 3) return 2;
    @autoreleasepool {
        NSString* server = [NSString stringWithUTF8String:argv[1]];
        BOOL missing = !std::strcmp(argv[2], "missing");
        SMSJoinRoomForTest(server, missing ? @"BAD123" : @"KQ7M2D", @"iOS test", ^(uint16_t port, NSString* error) {
            if (missing) { std::exit(error && !port ? 0 : 3); }
            if (error || !port) { std::fprintf(stderr, "join failed: %s\n", (error ?: @"no port").UTF8String); std::exit(4); }
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                int fd = socket(AF_INET, SOCK_DGRAM, 0);
                struct timeval timeout = {5, 0};
                setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof timeout);
                struct sockaddr_in to = {};
                to.sin_family = AF_INET;
                to.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
                to.sin_port = htons(port);
                const char packet[] = "SMMP-test-packet";
                if (sendto(fd, packet, sizeof packet, 0, (struct sockaddr*)&to, sizeof to) != sizeof packet) std::exit(5);
                char reply[64];
                ssize_t count = recv(fd, reply, sizeof reply, 0);
                close(fd);
                std::exit(count == sizeof packet && !std::memcmp(reply, packet, sizeof packet) ? 0 : 6);
            });
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ std::exit(7); });
        dispatch_main();
    }
}
