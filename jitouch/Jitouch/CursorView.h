//
//  CursorView.h
//  Jitouch
//
//  Copyright 2021 Supasorn Suwajanakorn and Sukolsak Sakshuwong. All rights reserved.
//

#import <Cocoa/Cocoa.h>

@interface CursorView : NSView {
    NSImage *moveImage;
    NSImage *resizeImage;
    NSImage *tabImage;
}

@property (nonatomic, strong) NSImage *moveImage;
@property (nonatomic, strong) NSImage *resizeImage;
@property (nonatomic, strong) NSImage *tabImage;

@end

extern int cursorImageType;
