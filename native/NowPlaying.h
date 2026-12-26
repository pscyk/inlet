#pragma once
#import <Foundation/Foundation.h>

// One subscription to Control Center's current session. Decode potentially
// large artwork on the consumer queue before publishing to the main thread.
typedef void (^INNowPlayingHandler)(NSDictionary *payload);
void INSubscribe(INNowPlayingHandler consume);
void INCheckSubscription(void);
void INUnsubscribe(void);
void INTransport(int action, double seconds);
