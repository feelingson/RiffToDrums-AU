// macOS integration check using the exact native adapter linked into the AU.
// No private audio or test songs. Runs in a separate process, not in Logic.
#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>
#include "../Source/Session.h"
#include <cstdio>
int main(int argc, char** argv) {
    @autoreleasepool {
        if(argc!=2)return 2;
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [NSApp finishLaunching];
        NSData* data=[NSData dataWithContentsOfFile:[NSString stringWithUTF8String:argv[1]]];
        if(!data.length)return 3;
        auto settings=std::make_shared<rtd::State>();
        auto view=rtd::create(static_cast<const char*>(data.bytes),(int)data.length,settings);
        NSView* v=(__bridge NSView*)view.get();
        NSWindow* w=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,1100,620)
            styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        w.contentView=v;
        [w orderFront:nil];
        rtd::Clock clock;
        clock.bpm=137.625;clock.beat=6;clock.meter=7*256+8;
        WKWebView* web=nil;
        for(NSView* sub in v.subviews)if([sub isKindOfClass:WKWebView.class])web=(WKWebView*)sub;
        if(!web)return 4;
        __block BOOL ok=NO,waiting=NO;
        NSDate* until=[NSDate dateWithTimeIntervalSinceNow:30];
        while(!ok && until.timeIntervalSinceNow>0){
            @autoreleasepool {
                rtd::tick(view.get(),clock);
                if(!waiting){
                    waiting=YES;
                    [web evaluateJavaScript:@"document.getElementById('hostTempo')?.textContent==='137.625 BPM' && document.getElementById('hostMeter')?.textContent==='7/8' && !!window.RTD"
                         completionHandler:^(id result,NSError* err){
                             ok=!err && [result isKindOfClass:NSNumber.class] && [result boolValue];
                             waiting=NO;
                         }];
                }
                [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
            }
        }
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
        rtd::hide(view.get());[w orderOut:nil];
        std::scoped_lock lock(settings->guard);
        if(!ok || settings->json.find("137.625")==std::string::npos){
            std::fprintf(stderr,"WebKit clock/state check failed (ready=%d, state=%zu bytes)\n",(int)ok,settings->json.size());
            return 5;
        }
        std::puts("PASS: AppKit + WebKit + JUCE-independent clock and state bridge");
    }
}
