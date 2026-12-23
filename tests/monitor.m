// Checks that Chum takes over a resize only when someone holds an edge. macOS starts one as well when
// it fits a dragged window to another monitor. It moves no real window and needs no second monitor.
#include "../mac.m"

uint64_t blood_ui_post_event(uint64_t host, uint64_t kind, uint64_t mods, int64_t a, int64_t b) {
    (void)host; (void)kind; (void)mods; (void)a; (void)b;
    return 0;
}
void chum_install_drops(NSWindow *w, uint64_t host) { (void)w; (void)host; }
BOOL chum_paste_has_file(NSPasteboard *board) { (void)board; return NO; }

// Stand-ins for the mouse: the left button is down, no keys are held, and `g_now` is the event.
static NSEvent *g_now;
static int g_ups, g_failed;
static NSUInteger button_down(id s, SEL c) { (void)s; (void)c; return 1; }
static NSEventModifierFlags no_keys(id s, SEL c) { (void)s; (void)c; return 0; }
static NSEvent *current(id s, SEL c) { (void)s; (void)c; return g_now; }
static void post(id s, SEL c, NSEvent *e, BOOL first) { (void)s; (void)c; (void)first; g_ups += e.type == NSEventTypeLeftMouseUp; }

static void check(const char *what, NSWindow *w, NSEvent *e, BOOL takes) {
    g_now = e; g_edges = 0; g_ups = 0;
    g_grab = NSMakePoint(NSMaxX(w.frame) - 1, NSMidY(w.frame));
    NSString *why = nil;
    @try { [NSNotificationCenter.defaultCenter postNotificationName:NSWindowWillStartLiveResizeNotification object:w]; }
    @catch (NSException *x) { why = x.reason; }
    BOOL ok = !why && (g_edges == EDGE_RIGHT) == takes && g_ups == takes;
    g_failed += !ok;
    printf("%s %s%s%s\n", ok ? "PASS" : "FAIL", what, why ? ": " : "", why.UTF8String ?: "");
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 500, 400)
            styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable backing:NSBackingStoreBuffered defer:YES];
        watch_edges(w);
        Class events = object_getClass(NSEvent.class);
        method_setImplementation(class_getInstanceMethod(events, @selector(pressedMouseButtons)), (IMP)button_down);
        method_setImplementation(class_getInstanceMethod(events, @selector(modifierFlags)), (IMP)no_keys);
        method_setImplementation(class_getInstanceMethod(NSApplication.class, @selector(currentEvent)), (IMP)current);
        method_setImplementation(class_getInstanceMethod(NSApplication.class, @selector(postEvent:atStart:)), (IMP)post);
        NSEvent *(^mouse)(NSEventType) = ^(NSEventType t) {
            return [NSEvent mouseEventWithType:t location:NSMakePoint(499, 200) modifierFlags:0 timestamp:1
                windowNumber:w.windowNumber context:nil eventNumber:7 clickCount:1 pressure:1];
        };
        check("a window crossing to another monitor is left to macOS", w,
            [NSEvent otherEventWithType:NSEventTypeAppKitDefined location:NSZeroPoint modifierFlags:0 timestamp:1
                windowNumber:w.windowNumber context:nil subtype:NSEventSubtypeWindowMoved data1:0 data2:0], NO);
        check("so is a resize with no event", w, nil, NO);
        check("pressing an edge takes hold of it", w, mouse(NSEventTypeLeftMouseDown), YES);
        check("so does dragging one", w, mouse(NSEventTypeLeftMouseDragged), YES);
    }
    return g_failed ? 1 : 0;
}
