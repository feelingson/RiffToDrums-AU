#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <WebKit/WebKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include "Session.h"
#include <cmath>
#include <cstring>

// Private classes have a plug-in-specific prefix because Logic can load many AUs.
namespace {
NSColor* rgb(int n) {
    return [NSColor colorWithSRGBRed:((n>>16)&255)/255.0 green:((n>>8)&255)/255.0
                               blue:(n&255)/255.0 alpha:1];
}
NSURL* tempFolder() {
    NSURL* dir = [[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES]
                  URLByAppendingPathComponent:@"RiffToDrums-AU" isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nullptr];
    return dir;
}
NSURL* uniqueFolder() {
    NSURL* folder = [tempFolder() URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
    return [NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:NO
                                                 attributes:nil error:nullptr] ? folder : nil;
}
NSData* decode(id value, BOOL midi) {
    if (![value isKindOfClass:NSString.class] || ![value length] || [value length]>8000000) return nil;
    NSData* d=[[NSData alloc] initWithBase64EncodedString:value options:0];
    if (midi && (d.length<14 || std::memcmp(d.bytes,"MThd",4)!=0)) return nil;
    return d;
}
}

@interface RTD2Tile : NSView <NSDraggingSource>
@property(copy) NSString* label;
@property(copy) NSString* filename;
@property(strong) NSColor* tint;
@property(strong) NSData* midi;
@property(copy) void (^importURL)(NSURL*);
@property(assign) BOOL hovering;
@end

@implementation RTD2Tile
- (BOOL)acceptsFirstMouse:(NSEvent*)e { return YES; }
- (void)drawRect:(NSRect)dirty {
    NSRect b=NSInsetRect(self.bounds,3,3);
    NSBezierPath* p=[NSBezierPath bezierPathWithRoundedRect:b xRadius:8 yRadius:8];
    const BOOL active=self.importURL || self.midi.length;
    NSColor* c=active ? self.tint : rgb(0x788699);
    [[c colorWithAlphaComponent:self.hovering?0.34:0.11] setFill];[p fill];
    [[c colorWithAlphaComponent:0.58] setStroke];[p stroke];
    NSDictionary* a=@{NSFontAttributeName:[NSFont systemFontOfSize:12 weight:NSFontWeightSemibold],
                       NSForegroundColorAttributeName:c};
    NSSize s=[self.label sizeWithAttributes:a];
    [self.label drawAtPoint:NSMakePoint((NSWidth(b)+6-s.width)/2,(NSHeight(b)+6-s.height)/2) withAttributes:a];
}
- (void)mouseDown:(NSEvent*)e {
    if(!self.importURL)return;
    NSOpenPanel* panel=NSOpenPanel.openPanel;
    panel.allowedContentTypes=@[UTTypeAudio,[UTType typeWithFilenameExtension:@"mid"]];
    panel.allowsMultipleSelection=NO;
    [panel beginWithCompletionHandler:^(NSModalResponse result){
        if(result==NSModalResponseOK && panel.URL)self.importURL(panel.URL);
    }];
}
- (void)mouseDragged:(NSEvent*)e {
    if(!self.midi.length)return;
    NSURL* dir=uniqueFolder();
    NSURL* file=[dir URLByAppendingPathComponent:self.filename];
    if(!file || ![self.midi writeToURL:file options:NSDataWritingAtomic error:nullptr]){NSBeep();return;}
    NSDraggingItem* item=[[NSDraggingItem alloc] initWithPasteboardWriter:file];
    NSPoint pos=[self convertPoint:e.locationInWindow fromView:nil];
    NSImage* image=[NSWorkspace.sharedWorkspace iconForFile:file.path];
    [item setDraggingFrame:NSMakeRect(pos.x-18,pos.y-18,36,36) contents:image];
    [self beginDraggingSessionWithItems:@[item] event:e source:self];
    // Keep the file available while the DAW imports it asynchronously.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3600LL*NSEC_PER_SEC),dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
        [NSFileManager.defaultManager removeItemAtURL:dir error:nullptr];
    });
}
- (NSDragOperation)draggingSession:(NSDraggingSession*)session sourceOperationMaskForDraggingContext:(NSDraggingContext)ctx {
    return NSDragOperationCopy;
}
- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender {
    self.hovering=YES;[self setNeedsDisplay:YES];return NSDragOperationCopy;
}
- (void)draggingExited:(id<NSDraggingInfo>)sender { self.hovering=NO;[self setNeedsDisplay:YES]; }
- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender {
    [self draggingExited:sender];
    NSPasteboard* pb=sender.draggingPasteboard;
    NSFilePromiseReceiver* promise=[pb readObjectsForClasses:@[NSFilePromiseReceiver.class] options:@{}].firstObject;
    if(promise){
        NSURL* folder=uniqueFolder();if(!folder)return NO;
        [promise receivePromisedFilesAtDestination:folder options:@{} operationQueue:NSOperationQueue.mainQueue
            reader:^(NSURL* url,NSError* err){
                if(!err && url.isFileURL)self.importURL(url);else NSBeep();
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,300LL*NSEC_PER_SEC),dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
                    [NSFileManager.defaultManager removeItemAtURL:folder error:nullptr];
                });
            }];
        return YES;
    }
    NSURL* url=[pb readObjectsForClasses:@[NSURL.class] options:@{NSPasteboardURLReadingFileURLsOnlyKey:@YES}].firstObject;
    if(!url.isFileURL)return NO;
    self.importURL(url);return YES;
}
@end

// Weak forwarder prevents the WKUserContentController from owning its parent.
@interface RTD2Forwarder : NSObject <WKScriptMessageHandler>
@property(weak) id<WKScriptMessageHandler> target;
@end
@implementation RTD2Forwarder
- (void)userContentController:(WKUserContentController*)c didReceiveScriptMessage:(WKScriptMessage*)m {
    [self.target userContentController:c didReceiveScriptMessage:m];
}
@end

@interface RTD2Studio : NSView <WKScriptMessageHandler, WKUIDelegate, WKNavigationDelegate> {
    std::shared_ptr<rtd::State> settings;
    WKWebView* web;
    RTD2Tile *inputTile, *drums, *bass;
    BOOL ready, clockPending;
    NSInteger generation, importSerial;
    NSDictionary* lastClock;
    NSString* page;
}
- (instancetype)initWithPage:(NSString*)html state:(std::shared_ptr<rtd::State>)state;
- (void)pulse:(NSDictionary*)clock;
- (void)call:(NSString*)name value:(id)value;
- (void)readFile:(NSURL*)url;
- (void)stream:(NSData*)data offset:(NSUInteger)offset serial:(NSInteger)serial;
- (void)saveFiles:(NSArray*)files;
@end

@implementation RTD2Studio
- (BOOL)isFlipped { return YES; }
- (RTD2Tile*)tile:(NSString*)title color:(int)colour file:(NSString*)name {
    RTD2Tile* t=[[RTD2Tile alloc] initWithFrame:NSZeroRect];
    t.tint=rgb(colour);t.label=title;t.filename=name;
    [self addSubview:t];return t;
}
- (instancetype)initWithPage:(NSString*)html state:(std::shared_ptr<rtd::State>)state {
    self=[super initWithFrame:NSMakeRect(0,0,1100,610)];
    if(!self)return nil;
    settings=std::move(state);page=html;generation=-1;
    self.wantsLayer=YES;self.layer.backgroundColor=rgb(0x101622).CGColor;
    inputTile=[self tile:@"＋   Guitar audio   /   Key .mid     ↓" color:0x74e5cc file:nil];
    drums=[self tile:@"⠿   Drums .mid    ↗" color:0x67ccff file:@"RiffToDrums-Drums.mid"];
    bass=[self tile:@"⠿   Bass .mid    ↗" color:0xc9a3ff file:@"RiffToDrums-Bass.mid"];
    __weak RTD2Studio* weakSelf=self;
    inputTile.importURL=^(NSURL* url){[weakSelf readFile:url];};
    [inputTile registerForDraggedTypes:[NSFilePromiseReceiver.readableDraggedTypes arrayByAddingObject:NSPasteboardTypeFileURL]];
    WKWebViewConfiguration* config=[WKWebViewConfiguration new];
    config.websiteDataStore=WKWebsiteDataStore.nonPersistentDataStore;
    config.mediaTypesRequiringUserActionForPlayback=WKAudiovisualMediaTypeNone;
    RTD2Forwarder* receiver=[RTD2Forwarder new];receiver.target=self;
    [config.userContentController addScriptMessageHandler:receiver name:@"rtd"];
    web=[[WKWebView alloc] initWithFrame:NSZeroRect configuration:config];
    web.UIDelegate=self;web.navigationDelegate=self;
    [self addSubview:web];[self setNeedsLayout:YES];
    [web loadHTMLString:page baseURL:nil];
    return self;
}
- (void)layout {
    [super layout];CGFloat w=NSWidth(self.bounds), x=floor(w*0.42), m=floor((w-x)/2);
    inputTile.frame=NSMakeRect(6,3,x-6,40);
    drums.frame=NSMakeRect(x,3,m,40);
    bass.frame=NSMakeRect(x+m,3,w-x-m-6,40);
    web.frame=NSMakeRect(0,46,w,MAX(0,NSHeight(self.bounds)-46));
}
- (void)webView:(WKWebView*)wv decidePolicyForNavigationAction:(WKNavigationAction*)a
        decisionHandler:(void (^)(WKNavigationActionPolicy))handler {
    NSURL* url=a.request.URL;
    handler((!url || [url.absoluteString isEqualToString:@"about:blank"] || (!ready && [url.scheme isEqual:@"applewebdata"]))?
        WKNavigationActionPolicyAllow:WKNavigationActionPolicyCancel);
}
- (void)webViewWebContentProcessDidTerminate:(WKWebView*)wv {
    ready=NO;generation=-1;lastClock=nil;clockPending=NO;importSerial++;
    drums.midi=nil;bass.midi=nil;[web loadHTMLString:page baseURL:nil];
}
- (void)webView:(WKWebView*)wv runOpenPanelWithParameters:(WKOpenPanelParameters*)params
    initiatedByFrame:(WKFrameInfo*)frame completionHandler:(void (^)(NSArray<NSURL*>*))done {
    NSOpenPanel* panel=NSOpenPanel.openPanel;panel.allowsMultipleSelection=params.allowsMultipleSelection;
    panel.canChooseDirectories=NO;
    [panel beginWithCompletionHandler:^(NSModalResponse r){done(r==NSModalResponseOK?panel.URLs:nil);}];
}
- (void)call:(NSString*)name value:(id)value {
    if(!ready)return;
    // Values cross as typed arguments, never as JavaScript source.
    [web callAsyncJavaScript:@"return window.RTD[op](arg)" arguments:@{@"op":name,@"arg":value?:NSNull.null}
        inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:nil];
}
- (void)pulse:(NSDictionary*)clock {
    if(!ready)return;
    std::string json;
    bool changed=false;
    {
        std::scoped_lock lock(settings->guard);
        if(generation!=(NSInteger)settings->revision){
            generation=(NSInteger)settings->revision;json=settings->json;changed=true;
        }
    }
    if(changed){
        NSString* str=[[NSString alloc] initWithBytes:json.data() length:json.size() encoding:NSUTF8StringEncoding];
        [self call:@"recall" value:@{@"revision":@(generation),@"json":str?:@"{}"}];
        lastClock=nil;
    }
    if(clockPending || [lastClock isEqual:clock])return;
    clockPending=YES;lastClock=clock;
    __weak RTD2Studio* weakSelf=self;
    [web callAsyncJavaScript:@"window.RTD.clock(clock)" arguments:@{@"clock":clock}
        inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:^(id obj,NSError* error){
            RTD2Studio* s=weakSelf;if(!s)return;
            s->clockPending=NO;if(error)s->lastClock=nil;
        }];
}
- (void)userContentController:(WKUserContentController*)c didReceiveScriptMessage:(WKScriptMessage*)m {
    if(!m.frameInfo.isMainFrame || ![m.body isKindOfClass:NSDictionary.class])return;
    NSDictionary* d=m.body;NSString* k=d[@"kind"];
    if(![k isKindOfClass:NSString.class])return;
    if([k isEqual:@"ready"]){ready=YES;return;}
    if(![d[@"revision"] isKindOfClass:NSNumber.class] || [d[@"revision"] integerValue]!=generation)return;
    if([k isEqual:@"state"]){
        NSString* s=d[@"json"];
        if([s isKindOfClass:NSString.class] && s.length<=rtd::State::limit)
            settings->commit((std::uint64_t)generation,std::string(s.UTF8String));
    }else if([k isEqual:@"midi"]||[k isEqual:@"clear"]){
        drums.midi=decode(d[@"drums"],YES);bass.midi=decode(d[@"bass"],YES);
        [drums setNeedsDisplay:YES];[bass setNeedsDisplay:YES];
    }else if([k isEqual:@"save"] && [d[@"files"] isKindOfClass:NSArray.class]){
        [self saveFiles:d[@"files"]];
    }
}
- (void)saveFiles:(NSArray*)files {
    if(files.count<1 || files.count>4)return;
    NSMutableDictionary<NSString*,NSData*>* items=[NSMutableDictionary dictionary];
    for(id entry in files){
        if(![entry isKindOfClass:NSDictionary.class])return;
        NSString* name=entry[@"name"];
        if(![name isKindOfClass:NSString.class] || ![name.lastPathComponent isEqual:name] ||
           ![name hasPrefix:@"RiffToDrums_"] || ![@[@"mid",@"json"] containsObject:name.pathExtension])return;
        NSData* d=decode(entry[@"bytes"],[name.pathExtension isEqual:@"mid"]);
        if(!d)return;
        items[name]=d;
    }
    NSSavePanel* panel=NSSavePanel.savePanel;
    BOOL single=items.count==1;
    panel.nameFieldStringValue=single?items.allKeys.firstObject:@"RiffToDrums MIDI";
    if(single)panel.allowedContentTypes=@[[UTType typeWithFilenameExtension:panel.nameFieldStringValue.pathExtension]];
    [panel beginWithCompletionHandler:^(NSModalResponse result){
        if(result!=NSModalResponseOK)return;
        NSError* error=nil;NSURL* target=panel.URL;
        if(!single)[NSFileManager.defaultManager createDirectoryAtURL:target withIntermediateDirectories:NO attributes:nil error:&error];
        if(!error)for(NSString* name in items){
            NSURL* dest=single?target:[target URLByAppendingPathComponent:name];
            if(![items[name] writeToURL:dest options:NSDataWritingAtomic error:&error])break;
        }
        [self call:@"error" value:error?error.localizedDescription:target.lastPathComponent];
    }];
}
- (void)readFile:(NSURL*)url {
    if(!ready || !url.isFileURL)return;
    NSInteger serial=++importSerial;
    NSString* ext=url.pathExtension.lowercaseString;
    BOOL key=[@[@"mid",@"midi"] containsObject:ext];
    if(!key && ![@[@"wav",@"wave",@"aiff",@"aif",@"aifc",@"caf",@"mp3",@"m4a",@"flac",@"ogg"] containsObject:ext]){
        [self call:@"error" value:@"WAV / AIFF / MIDI"];return;
    }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        BOOL scoped=[url startAccessingSecurityScopedResource];
        NSNumber *size=nil,*regular=nil;
        [url getResourceValue:&size forKey:NSURLFileSizeKey error:nullptr];
        [url getResourceValue:&regular forKey:NSURLIsRegularFileKey error:nullptr];
        NSUInteger limit=(key?16u:160u)*1024u*1024u;
        NSData* data=(regular.boolValue && size.unsignedLongLongValue<=limit)?
            [NSData dataWithContentsOfURL:url options:0 error:nullptr]:nil;
        if(scoped)[url stopAccessingSecurityScopedResource];
        dispatch_async(dispatch_get_main_queue(),^{
            if(serial!=self->importSerial)return;
            if(!data.length || data.length>limit){
                [self call:@"error" value:key?@"MIDI · max 16 MB":@"Read error · max 160 MB"];return;
            }
            [self call:@"begin" value:@{@"name":url.lastPathComponent}];
            [self stream:data offset:0 serial:serial];
        });
    });
}
- (void)stream:(NSData*)data offset:(NSUInteger)offset serial:(NSInteger)serial {
    if(serial!=importSerial)return;
    if(offset==data.length){[self call:@"finish" value:nil];return;}
    NSUInteger n=MIN(data.length-offset,768u*1024u);
    NSString* part=[[data subdataWithRange:NSMakeRange(offset,n)] base64EncodedStringWithOptions:0];
    __weak RTD2Studio* weakSelf=self;
    [web callAsyncJavaScript:@"window.RTD.append(part)" arguments:@{@"part":part}
        inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:^(id obj,NSError* error){
            if(error)[weakSelf call:@"error" value:error.localizedDescription];
            else [weakSelf stream:data offset:offset+n serial:serial];
        }];
}
@end

namespace rtd {
View create(const char* bytes,int size,std::shared_ptr<State> state){
    NSString* page=[[NSString alloc] initWithBytes:bytes length:(NSUInteger)size encoding:NSUTF8StringEncoding];
    RTD2Studio* studio=[[RTD2Studio alloc] initWithPage:page state:state];
    return View((__bridge_retained void*)studio, [](void* obj){
        dispatch_async(dispatch_get_main_queue(),^{
            RTD2Studio* released=(__bridge_transfer RTD2Studio*)obj;
            [released removeFromSuperview];
        });
    });
}
void tick(void* view,const Clock& c){
    const int m=c.meter.load();
    [(__bridge RTD2Studio*)view pulse:@{@"bpm":@(std::round(c.bpm.load()*1000.0)/1000.0),
        @"beat":@(c.beat.load()),@"num":@(m/256),@"den":@(m%256)}];
}
void hide(void* view){[(__bridge RTD2Studio*)view call:@"stop" value:nil];}
}
