#import <Foundation/Foundation.h>

// Joins a PC launcher room through its WebSocket relay. The returned port is
// a loopback UDP endpoint for the engine and remains active during gameplay.
void SMSJoinRoom(NSString* code, NSString* name, void (^completion)(uint16_t port, NSString* error));
#ifdef SMS_ROOM_RELAY_TESTING
void SMSJoinRoomForTest(NSString* server, NSString* code, NSString* name, void (^completion)(uint16_t port, NSString* error));
#endif
