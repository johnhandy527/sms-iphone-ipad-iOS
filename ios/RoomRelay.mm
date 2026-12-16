#import "RoomRelay.h"
#include <arpa/inet.h>
#include <fcntl.h>
#include <sys/socket.h>
#include <unistd.h>
#include <cstring>

@interface SMSRoomRelay : NSObject <NSURLSessionWebSocketDelegate> {
    dispatch_queue_t _queue;
    dispatch_source_t _reader;
    dispatch_source_t _timer;
    NSURLSession* _session;
    NSURLSessionWebSocketTask* _socket;
    NSMutableArray<NSURLSessionWebSocketMessage*>* _outgoing;
    NSString* _code;
    NSString* _name;
    NSString* _server;
    void (^_completion)(uint16_t, NSString*);
    struct sockaddr_in _game;
    int _fd;
    uint16_t _port;
    BOOL _gameKnown, _sending, _waitingRelay, _ready, _closed, _completed;
}
- (instancetype)initWithServer:(NSString*)server code:(NSString*)code name:(NSString*)name completion:(void (^)(uint16_t, NSString*))completion;
- (void)start;
- (void)stop;
@end

@implementation SMSRoomRelay
- (instancetype)initWithServer:(NSString*)server code:(NSString*)code name:(NSString*)name completion:(void (^)(uint16_t, NSString*))completion
{
    if ((self = [super init])) {
        _queue = dispatch_queue_create("sunshine.room-relay", DISPATCH_QUEUE_SERIAL);
        _code = [code copy];
        _name = name.length ? [name copy] : @"Player";
        _server = [server copy];
        _completion = [completion copy];
        _outgoing = [NSMutableArray array];
        _fd = -1;
    }
    return self;
}

- (void)finish:(NSString*)error
{
    if (_completed) return;
    _completed = YES;
    void (^completion)(uint16_t, NSString*) = _completion;
    _completion = nil;
    const uint16_t port = error ? 0 : _port;
    dispatch_async(dispatch_get_main_queue(), ^{ completion(port, error); });
    if (error) [self closeOnQueue];
}

- (void)closeOnQueue
{
    if (_closed) return;
    _closed = YES;
    if (_reader) { dispatch_source_cancel(_reader); _reader = nil; }
    else if (_fd >= 0) close(_fd);
    _fd = -1;
    if (_timer) { dispatch_source_cancel(_timer); _timer = nil; }
    [_socket cancelWithCloseCode:NSURLSessionWebSocketCloseCodeNormalClosure reason:nil];
    [_session invalidateAndCancel];
    [_outgoing removeAllObjects];
}

- (void)stop
{
    dispatch_async(_queue, ^{ [self finish:@"Room connection cancelled."]; [self closeOnQueue]; });
}

- (void)sendNext
{
    if (_closed || _sending || !_outgoing.count) return;
    _sending = YES;
    NSURLSessionWebSocketMessage* message = _outgoing.firstObject;
    [_outgoing removeObjectAtIndex:0];
    [_socket sendMessage:message completionHandler:^(NSError* error) {
        dispatch_async(self->_queue, ^{
            self->_sending = NO;
            if (error) { [self finish:@"The room connection was lost."]; [self closeOnQueue]; }
            else [self sendNext];
        });
    }];
}

- (void)send:(NSURLSessionWebSocketMessage*)message
{
    if (_closed || _outgoing.count >= 128) return;
    [_outgoing addObject:message];
    [self sendNext];
}

- (void)sendJSON:(NSDictionary*)object
{
    NSData* data = [NSJSONSerialization dataWithJSONObject:object options:0 error:nil];
    NSString* text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (text) [self send:[[NSURLSessionWebSocketMessage alloc] initWithString:text]];
}

- (void)receiveNext
{
    if (_closed) return;
    [_socket receiveMessageWithCompletionHandler:^(NSURLSessionWebSocketMessage* message, NSError* error) {
        dispatch_async(self->_queue, ^{
            if (self->_closed) return;
            if (error || !message) { [self finish:@"The room server closed the connection."]; [self closeOnQueue]; return; }
            if (message.type == NSURLSessionWebSocketMessageTypeData) {
                NSData* data = message.data;
                if (self->_ready && self->_gameKnown && data.length >= 7 && data.length <= 1400 &&
                    !std::memcmp(data.bytes, "SMMP", 4))
                    sendto(self->_fd, data.bytes, data.length, 0, (struct sockaddr*)&self->_game, sizeof self->_game);
            } else if (message.string && ![message.string isEqualToString:@"pong"]) {
                NSData* data = [message.string dataUsingEncoding:NSUTF8StringEncoding];
                id object = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
                if ([object isKindOfClass:NSDictionary.class]) {
                    NSString* type = object[@"type"];
                    if ([type isEqual:@"host"] && !self->_waitingRelay && !self->_ready) {
                        self->_waitingRelay = YES;
                        [self sendJSON:@{@"type": @"relay", @"reason": @"punch"}];
                    } else if ([type isEqual:@"relay"] && self->_waitingRelay && !self->_ready) {
                        self->_ready = YES;
                        [self finish:nil];
                    }
                }
            }
            [self receiveNext];
        });
    }];
}

- (void)start
{
    dispatch_async(_queue, ^{
        self->_fd = socket(AF_INET, SOCK_DGRAM, 0);
        struct sockaddr_in local = {};
        local.sin_family = AF_INET;
        local.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
        socklen_t length = sizeof local;
        if (self->_fd < 0 || bind(self->_fd, (struct sockaddr*)&local, sizeof local) != 0 ||
            getsockname(self->_fd, (struct sockaddr*)&local, &length) != 0 ||
            fcntl(self->_fd, F_SETFL, O_NONBLOCK) != 0) {
            [self finish:@"Could not open the local room connection."];
            return;
        }
        self->_port = ntohs(local.sin_port);
        const int fd = self->_fd;
        self->_reader = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, fd, 0, self->_queue);
        dispatch_source_set_cancel_handler(self->_reader, ^{ close(fd); });
        dispatch_source_set_event_handler(self->_reader, ^{
            uint8_t bytes[1401];
            struct sockaddr_in from = {};
            socklen_t fromLength = sizeof from;
            ssize_t count;
            while ((count = recvfrom(fd, bytes, sizeof bytes, 0, (struct sockaddr*)&from, &fromLength)) > 0) {
                if (!self->_ready || count < 7 || count > 1400 || from.sin_addr.s_addr != htonl(INADDR_LOOPBACK) ||
                    std::memcmp(bytes, "SMMP", 4) || (self->_gameKnown && from.sin_port != self->_game.sin_port)) continue;
                self->_game = from;
                self->_gameKnown = YES;
                NSData* data = [NSData dataWithBytes:bytes length:(NSUInteger)count];
                [self send:[[NSURLSessionWebSocketMessage alloc] initWithData:data]];
                fromLength = sizeof from;
            }
        });
        dispatch_resume(self->_reader);
        NSOperationQueue* delegateQueue = [[NSOperationQueue alloc] init];
        delegateQueue.underlyingQueue = self->_queue;
        self->_session = [NSURLSession sessionWithConfiguration:NSURLSessionConfiguration.ephemeralSessionConfiguration delegate:self delegateQueue:delegateQueue];
        NSString* address = [NSString stringWithFormat:@"%@/v1/rooms/%@/join", self->_server, self->_code];
        self->_socket = [self->_session webSocketTaskWithURL:[NSURL URLWithString:address]];
        [self->_socket resume];
        [self receiveNext];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 15 * NSEC_PER_SEC), self->_queue, ^{
            if (!self->_ready && !self->_closed) [self finish:@"The room server did not answer. Check the room code and connection."];
        });
        self->_timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, self->_queue);
        dispatch_source_set_timer(self->_timer, dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC), 30 * NSEC_PER_SEC, NSEC_PER_SEC);
        dispatch_source_set_event_handler(self->_timer, ^{ if (self->_ready) [self send:[[NSURLSessionWebSocketMessage alloc] initWithString:@"ping"]]; });
        dispatch_resume(self->_timer);
    });
}

- (void)URLSession:(NSURLSession*)session webSocketTask:(NSURLSessionWebSocketTask*)task didOpenWithProtocol:(NSString*)protocol
{
    dispatch_async(_queue, ^{ if (!self->_closed) [self sendJSON:@{@"type": @"hello", @"candidates": @[], @"name": self->_name}]; });
}
- (void)URLSession:(NSURLSession*)session webSocketTask:(NSURLSessionWebSocketTask*)task didCloseWithCode:(NSURLSessionWebSocketCloseCode)code reason:(NSData*)reason
{
    dispatch_async(_queue, ^{ [self finish:code == 4404 ? @"The room is closed or does not exist." : @"The room connection closed."]; [self closeOnQueue]; });
}
@end

static void JoinRoom(NSString* server, NSString* code, NSString* name, void (^completion)(uint16_t, NSString*))
{
    static SMSRoomRelay* active;
    [active stop];
    active = [[SMSRoomRelay alloc] initWithServer:server code:code name:name completion:completion];
    [active start];
}

void SMSJoinRoom(NSString* code, NSString* name, void (^completion)(uint16_t, NSString*))
{
    JoinRoom(@"wss://sms-launcher-telemetry.chasemdev.workers.dev", code, name, completion);
}

#ifdef SMS_ROOM_RELAY_TESTING
void SMSJoinRoomForTest(NSString* server, NSString* code, NSString* name, void (^completion)(uint16_t, NSString*))
{
    JoinRoom(server, code, name, completion);
}
#endif
