//
//  SizeHistory.m
//  Jitouch
//
//  Copyright 2021 Supasorn Suwajanakorn and Sukolsak Sakshuwong. All rights reserved.
//

#import "SizeHistory.h"

@implementation SizeHistory

@synthesize curRect;
@synthesize savRect;

- (id)initWithCurRect:(NSRect)a SaveRect:(NSRect) b {
    if (self = [super init]) {
        curRect = a;
        savRect = b;
    }
    return self;
}
@end


@implementation SizeHistoryKey

- (id)initWithKey:(CFTypeRef)window {
    if ((self = [super init]))
        windowRef = CFRetain(window);
    return self;
}

- (id)copyWithZone:(NSZone *)zone {
    return [self retain]; // immutable key
}

- (void)dealloc {
    CFRelease(windowRef);
    [super dealloc];
}

- (BOOL)isEqual:(id)other {
    return other == self || ([other isKindOfClass:[SizeHistoryKey class]] &&
                             CFEqual(windowRef, ((SizeHistoryKey *)other)->windowRef));
}

- (NSUInteger)hash {
    return CFHash(windowRef);
}
@end
