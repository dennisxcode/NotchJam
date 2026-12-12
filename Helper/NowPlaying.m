// Reports what macOS says is playing, as one line of JSON per change, and
// passes on play, pause and skip.
//
// Since macOS 15.4 only Apple's own programs may read this, so NotchJam has
// /usr/bin/perl load this library (see now-playing.pl). It relies on a private
// framework and may stop working with any macOS update. NotchJam then simply
// has no song info for browsers.
#import <CommonCrypto/CommonDigest.h>
#import <Foundation/Foundation.h>
#import <dlfcn.h>

static void (*registerForNotifications)(dispatch_queue_t);
static void (*getInfo)(dispatch_queue_t, void (^)(CFDictionaryRef));
static void (*getIsPlaying)(dispatch_queue_t, void (^)(Boolean));
static void (*getClient)(dispatch_queue_t, void (^)(id));
static Boolean (*sendCommand)(int, id);

static NSString *lastLine, *lastArtwork;
static BOOL reportPending;

static NSString *text(id object, NSString *key) {
    @try {
        id value = [object valueForKey:key];
        return [value isKindOfClass:NSString.class] ? value : @"";
    } @catch (NSException *exception) { return @""; }
}

static NSString *digest(NSData *data) {
    unsigned char bytes[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, bytes);
    return [[NSData dataWithBytes:bytes length:12] base64EncodedStringWithOptions:0];
}

static void write_line(NSDictionary *fields) {
    NSData *json = [NSJSONSerialization dataWithJSONObject:fields options:NSJSONWritingSortedKeys error:nil];
    if (!json) return;
    fwrite(json.bytes, 1, json.length, stdout);
    fputc('\n', stdout);
    fflush(stdout);
}

static void report(void) {
    dispatch_queue_t queue = dispatch_get_main_queue();
    getClient(queue, ^(id client) {
        NSString *bundle = client ? text(client, @"bundleIdentifier") : @"";
        NSString *parent = client ? text(client, @"parentApplicationBundleIdentifier") : @"";
        getIsPlaying(queue, ^(Boolean playing) {
            getInfo(queue, ^(CFDictionaryRef raw) {
                NSDictionary *info = (__bridge NSDictionary *)raw ?: @{};
                NSString *(^field)(NSString *) = ^(NSString *name) {
                    return text(info, [@"kMRMediaRemoteNowPlayingInfo" stringByAppendingString:name]);
                };
                NSData *artwork = info[@"kMRMediaRemoteNowPlayingInfoArtworkData"];
                if (![artwork isKindOfClass:NSData.class]) artwork = nil;
                NSMutableDictionary *fields = [@{
                    @"bundle": parent.length ? parent : bundle, @"title": field(@"Title"), @"artist": field(@"Artist"),
                    @"playing": @(playing != 0), @"artworkID": artwork.length ? digest(artwork) : @"",
                } mutableCopy];
                NSString *line = fields.description;
                if ([line isEqualToString:lastLine]) return;
                lastLine = line;
                // Covers are large, so each is only sent once in a row.
                if (artwork.length && ![fields[@"artworkID"] isEqualToString:lastArtwork]) {
                    lastArtwork = fields[@"artworkID"];
                    fields[@"artwork"] = [artwork base64EncodedStringWithOptions:0];
                }
                write_line(fields);
            });
        });
    });
}

/// Changes come in bursts, so wait a moment and report them together.
static void report_soon(void) {
    if (reportPending) return;
    reportPending = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 150 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        reportPending = NO;
        report();
    });
}

__attribute__((visibility("default"))) void notchjam_watch(void) {
    @autoreleasepool {
        void *framework = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
        if (!framework) exit(2);
        registerForNotifications = dlsym(framework, "MRMediaRemoteRegisterForNowPlayingNotifications");
        getInfo = dlsym(framework, "MRMediaRemoteGetNowPlayingInfo");
        getIsPlaying = dlsym(framework, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
        getClient = dlsym(framework, "MRMediaRemoteGetNowPlayingClient");
        sendCommand = dlsym(framework, "MRMediaRemoteSendCommand");
        if (!registerForNotifications || !getInfo || !getIsPlaying || !getClient) exit(2);

        registerForNotifications(dispatch_get_main_queue());
        for (NSString *name in @[@"kMRMediaRemoteNowPlayingInfoDidChangeNotification",
                                 @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification",
                                 @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification"]) {
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
                                                        usingBlock:^(NSNotification *note) { report_soon(); }];
        }

        // NotchJam holds the other end of standard input. Leave when it does.
        dispatch_source_t input = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, STDIN_FILENO, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(input, ^{
            char byte;
            if (read(STDIN_FILENO, &byte, 1) <= 0) exit(0);
            // Asked to repeat everything.
            if (byte == 'r') { lastLine = nil; lastArtwork = nil; report_soon(); return; }
            // One letter per button: toggle, next, previous.
            int command = byte == 't' ? 2 : byte == 'n' ? 4 : byte == 'p' ? 5 : -1;
            if (command >= 0 && sendCommand) sendCommand(command, nil);
        });
        dispatch_resume(input);
        report();
        CFRunLoopRun();
    }
}
