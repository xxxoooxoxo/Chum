// The few things Chum asks macOS for directly.
#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#include <objc/runtime.h>
#include <pthread.h>
#include <stdint.h>

extern uint64_t blood_ui_post_event(uint64_t host, uint64_t kind, uint64_t mods, int64_t a, int64_t b);
// The library's event kinds, and the `Hotkey` ids that app.blood gives this file's messages.
enum { EV_DOWN = 4, EV_UP = 5, EV_HOTKEY = 11, RIGHT_BUTTON = 1 << 16 };
enum { HOTKEY_SUMMON = 1, HOTKEY_SWABBED = 2, HOTKEY_PROOFED = 5 };
extern void chum_install_drops(NSWindow *, uint64_t);
extern BOOL chum_paste_has_file(NSPasteboard *);
static NSWindow *note_window(void);
static uint32_t g_on_top = 0, g_full = 0;
// How many of Chum's own size changes are under way, the window's height, and the last height that
// came from anywhere else.
static uint32_t g_sizing = 0;
static double g_height = 0;
static float g_chosen = 0;
static void size_window(NSWindow *w, NSRect frame);
static void watch_edges(NSWindow *note);

// Hides the app, which hands the keyboard back to whichever app had it before.
void chum_mac_hide(void) { [NSApp hide:nil]; }

// Brings the app to the front from any other. macOS turns down a background app that activates
// itself, so this asks the system to open Chum, as clicking its Dock icon does.
void chum_mac_show(void) {
    @autoreleasepool {
        [NSApp unhide:nil];
        NSBundle *me = NSBundle.mainBundle;
        if (!me.bundleIdentifier) return;
        NSWorkspaceOpenConfiguration *how = [NSWorkspaceOpenConfiguration configuration];
        how.activates = YES;
        [NSWorkspace.sharedWorkspace openApplicationAtURL:me.bundleURL configuration:how completionHandler:nil];
    }
}

uint32_t chum_mac_dark(void) {
    @autoreleasepool {
        NSString *style = [NSUserDefaults.standardUserDefaults stringForKey:@"AppleInterfaceStyle"];
        return [style isEqualToString:@"Dark"] ? 1u : 0u;
    }
}

uint32_t chum_mac_reduce_motion(void) {
    @autoreleasepool { return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion ? 1u : 0u; }
}

// Spelling. Ranges cross as byte offsets into UTF-8.

static NSInteger spell_tag(void) {
    static NSInteger tag = 0;
    if (tag == 0) tag = [NSSpellChecker uniqueSpellDocumentTag];
    return tag;
}

static NSString *utf8(const uint8_t *text, size_t len) {
    return [[NSString alloc] initWithBytes:text length:len encoding:NSUTF8StringEncoding];
}

static uint64_t bytes_in(NSString *s, NSUInteger from, NSUInteger count) {
    return [[s substringWithRange:NSMakeRange(from, count)] lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
}

// Writes where each misspelling in `found` starts and ends, and returns how many there are.
static uint64_t typo_bytes(NSString *s, NSArray<NSTextCheckingResult *> *found, uint64_t *out, size_t cap) {
    uint64_t n = 0, at = 0;
    NSUInteger seen = 0;
    for (NSTextCheckingResult *r in found) {
        // Short lines also bring back a note that their language is unknown.
        if (r.resultType != NSTextCheckingTypeSpelling) continue;
        if (n * 2 + 2 > cap || r.range.location < seen) break;
        at += bytes_in(s, seen, r.range.location - seen);
        out[n * 2] = at;
        at += bytes_in(s, r.range.location, r.range.length);
        out[n * 2 + 1] = at;
        seen = NSMaxRange(r.range);
        n++;
    }
    return n;
}

// Writes the start and end of each misspelling into `out` and returns how many there are.
uint64_t chum_mac_typos(const uint8_t *text, size_t len, uint64_t *out, size_t cap) {
    @autoreleasepool {
        NSString *s = utf8(text, len);
        if (s.length == 0) return 0;
        NSArray<NSTextCheckingResult *> *found = [NSSpellChecker.sharedSpellChecker checkString:s
            range:NSMakeRange(0, s.length) types:NSTextCheckingTypeSpelling options:nil
            inSpellDocumentWithTag:spell_tag() orthography:NULL wordCount:NULL];
        return typo_bytes(s, found, out, cap);
    }
}

// The background check under way: which one it is, how many paragraphs are still out, and the
// misspellings so far. Answers come back on any thread.
static pthread_mutex_t g_proof_mu = PTHREAD_MUTEX_INITIALIZER;
static uint64_t g_proof_ticket = 0, g_proof_left = 0;
static NSMutableData *g_proof_found = nil;

// Checks paragraphs in the background, in place of any check already under way. `paras` holds each
// one's offset in the note and its length, and `text` holds them end to end. Posts HOTKEY_PROOFED
// to `host` when every answer is in.
void chum_mac_ask_typos(uint64_t host, uint64_t ticket, const uint64_t *paras, size_t n, const uint8_t *text, size_t len) {
    @autoreleasepool {
        NSSpellChecker *checker = NSSpellChecker.sharedSpellChecker;
        NSInteger tag = spell_tag();
        size_t count = n / 2, at = 0;
        pthread_mutex_lock(&g_proof_mu);
        g_proof_ticket = ticket;
        g_proof_left = count;
        g_proof_found = [NSMutableData data];
        pthread_mutex_unlock(&g_proof_mu);
        if (count == 0) { (void)blood_ui_post_event(host, EV_HOTKEY, 0, HOTKEY_PROOFED, 0); return; }
        for (size_t i = 0; i < count; i++) {
            uint64_t start = paras[i * 2], size = paras[i * 2 + 1];
            NSString *s = (at + size <= len ? utf8(text + at, size) : nil) ?: @"";
            at += size;
            [checker requestCheckingOfString:s range:NSMakeRange(0, s.length) types:NSTextCheckingTypeSpelling options:nil
                inSpellDocumentWithTag:tag completionHandler:^(NSInteger seq, NSArray<NSTextCheckingResult *> *found, NSOrthography *o, NSInteger words) {
                (void)seq; (void)o; (void)words;
                uint64_t spans[128];
                uint64_t got = typo_bytes(s, found, spans, 128) * 2;
                for (uint64_t k = 0; k < got; k++) spans[k] += start;
                pthread_mutex_lock(&g_proof_mu);
                bool last = false;
                if (g_proof_ticket == ticket) {
                    [g_proof_found appendBytes:spans length:got * sizeof(uint64_t)];
                    last = --g_proof_left == 0;
                }
                pthread_mutex_unlock(&g_proof_mu);
                if (last) (void)blood_ui_post_event(host, EV_HOTKEY, 0, HOTKEY_PROOFED, 0);
            }];
        }
    }
}

// Writes the start and end of each misspelling that check `ticket` found and returns how many there
// are, or UINT64_MAX if that check isn't done or another took its place.
uint64_t chum_mac_found_typos(uint64_t ticket, uint64_t *out, size_t cap) {
    pthread_mutex_lock(&g_proof_mu);
    uint64_t n = UINT64_MAX;
    if (g_proof_ticket == ticket && g_proof_left == 0) {
        n = MIN(g_proof_found.length / sizeof(uint64_t), cap) / 2;
        memcpy(out, g_proof_found.bytes, n * 2 * sizeof(uint64_t));
    }
    pthread_mutex_unlock(&g_proof_mu);
    return n;
}

// Writes up to five fixes for the word at bytes `lo..hi` of `text`, one per line.
uint64_t chum_mac_guesses(const uint8_t *text, size_t len, uint64_t lo, uint64_t hi, uint8_t *out, size_t cap) {
    @autoreleasepool {
        NSString *s = utf8(text, len);
        NSString *before = utf8(text, (size_t)lo), *word = utf8(text + lo, (size_t)(hi - lo));
        if (!s || !before || word.length == 0) return 0;
        NSRange range = NSMakeRange(before.length, word.length);
        NSSpellChecker *c = NSSpellChecker.sharedSpellChecker;
        // The paragraph says which language to guess in.
        NSOrthography *o = nil;
        (void)[c checkString:s range:NSMakeRange(0, s.length) types:NSTextCheckingTypeOrthography | NSTextCheckingTypeSpelling
            options:nil inSpellDocumentWithTag:spell_tag() orthography:&o wordCount:NULL];
        NSString *lang = o ? [c languageForWordRange:range inString:s orthography:o] : nil;
        NSArray<NSString *> *all = [c guessesForWordRange:range inString:s language:lang inSpellDocumentWithTag:spell_tag()];
        NSArray<NSString *> *best = all.count > 5 ? [all subarrayWithRange:NSMakeRange(0, 5)] : all;
        NSData *joined = [[best componentsJoinedByString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding];
        if (joined.length == 0 || joined.length > cap) return 0;
        memcpy(out, joined.bytes, joined.length);
        return joined.length;
    }
}

void chum_mac_learn(const uint8_t *word, size_t len) {
    @autoreleasepool { NSString *w = utf8(word, len); if (w) [NSSpellChecker.sharedSpellChecker learnWord:w]; }
}

void chum_mac_ignore(const uint8_t *word, size_t len) {
    @autoreleasepool {
        NSString *w = utf8(word, len);
        if (w) [NSSpellChecker.sharedSpellChecker ignoreWord:w inSpellDocumentWithTag:spell_tag()];
    }
}

// The right-click menu

@interface ChumMenu : NSObject
@property(nonatomic) NSInteger picked;
@end
@implementation ChumMenu
- (void)pick:(NSMenuItem *)item { self.picked = item.tag; }
@end

// Shows the menu at a point in the window and waits for a choice, returned as one of `MENU_*` in
// app.blood, or 1 to 5 for a fix. Flags 1 misspelled, 2 selected, 4 spelling,
// 8 attachment, 16 missing attachment.
uint32_t chum_mac_menu(float x, float y, const uint8_t *guesses, size_t len, uint32_t flags) {
    @autoreleasepool {
        NSView *view = (NSApp.keyWindow ?: NSApp.mainWindow).contentView;
        if (!view) return 0;
        ChumMenu *target = [ChumMenu new];
        NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
        menu.autoenablesItems = NO;
        NSMenuItem *(^add)(NSString *, NSInteger, BOOL) = ^(NSString *title, NSInteger tag, BOOL on) {
            NSMenuItem *item = [menu addItemWithTitle:title action:@selector(pick:) keyEquivalent:@""];
            item.target = target;
            item.tag = tag;
            item.enabled = on;
            return item;
        };
        NSPoint at = NSMakePoint(x, view.isFlipped ? y : view.bounds.size.height - y);
        if (flags & 8u) {
            BOOL present = !(flags & 16u);
            add(@"Preview", 17, present);
            add(@"Show in Finder", 18, present);
            [menu addItem:NSMenuItem.separatorItem];
            add(@"Copy File", 19, present);
            add(@"Copy Markdown Link", 13, YES);
            [menu addItem:NSMenuItem.separatorItem];
            add(@"Remove from Note", 20, YES);
            [menu popUpMenuPositioningItem:nil atLocation:at inView:view];
            return (uint32_t)target.picked;
        }
        if (flags & 1u) {
            NSString *joined = utf8(guesses, len);
            NSInteger n = 0;
            for (NSString *g in [joined componentsSeparatedByString:@"\n"]) if (g.length > 0) add(g, ++n, YES);
            if (n == 0) add(@"No Guesses Found", 0, NO);
            [menu addItem:NSMenuItem.separatorItem];
            add(@"Learn Spelling", 10, YES);
            add(@"Ignore Spelling", 11, YES);
            [menu addItem:NSMenuItem.separatorItem];
        }
        BOOL has_text = [NSPasteboard.generalPasteboard availableTypeFromArray:@[NSPasteboardTypeString]] != nil;
        add(@"Cut", 12, (flags & 2u) != 0);
        add(@"Copy", 13, (flags & 2u) != 0);
        add(@"Paste", 14, has_text || chum_paste_has_file(NSPasteboard.generalPasteboard));
        add(@"Attach Images or Files…", 16, YES);
        [menu addItem:NSMenuItem.separatorItem];
        add(@"Check Spelling While Typing", 15, YES).state = (flags & 4u) ? NSControlStateValueOn : NSControlStateValueOff;
        [menu popUpMenuPositioningItem:nil atLocation:at inView:view];
        return (uint32_t)target.picked;
    }
}

static void watch_full_screen(NSWindow *note);

// Blood's window code leaves these to AppKit, so they're passed on as its own events.
static uint64_t g_host = 0;

void chum_mac_watch_right_clicks(uint64_t host) {
    g_host = host;
    NSWindow *note = note_window();
    watch_full_screen(note);
    watch_edges(note);
    chum_install_drops(note, host);
    [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskRightMouseDown handler:^NSEvent *(NSEvent *e) {
        if (e.window != note || note.attachedSheet) return e;
        NSView *view = e.window.contentView;
        if (!view) return e;
        NSPoint p = [view convertPoint:e.locationInWindow fromView:nil];
        double y = view.isFlipped ? p.y : view.bounds.size.height - p.y;
        (void)blood_ui_post_event(g_host, EV_DOWN, RIGHT_BUTTON, lround(p.x * 16.0), lround(y * 16.0));
        (void)blood_ui_post_event(g_host, EV_UP, RIGHT_BUTTON, lround(p.x * 16.0), lround(y * 16.0));
        return nil;
    }];
}

// Font smoothing
//
// Blood's UI library calls this to turn font smoothing off before it draws each letter, and has no
// setting to keep it. The linker uses this version for the library's call, so letters come out as
// heavy as in other Mac apps. macOS's own frameworks still use the real one.
void CGContextSetAllowsFontSmoothing(CGContextRef c, bool allows) {
    (void)allows;
    CGContextSetShouldSmoothFonts(c, true);
}

// Keeping up with the keys
//
// The screen shows frames in the order they're sent, one per refresh. An animation already sends
// one per refresh, so a key pressed during it adds a frame that never drains, and every key after
// that shows two or three refreshes late. To stop that, Chum waits for the screen to catch up
// before it reads the keyboard, and the keys pressed meanwhile all go in the next frame.

// The most frames that can be on their way to the screen when Chum reads the keyboard. macOS needs
// two to animate at full speed.
enum { MOST_AHEAD = 2, SENT = 8 };
static const double LOST_AFTER = 0.1, LONGEST_WAIT = 0.04;
static pthread_mutex_t g_sent_mu = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t g_shown = PTHREAD_COND_INITIALIZER;
// When each recent frame was sent, or 0 once it's on screen.
static double g_sent[SENT];
static uint32_t g_next_sent = 0;

@interface ChumPage : CAMetalLayer
@end

@implementation ChumPage
- (id<CAMetalDrawable>)nextDrawable {
    id<CAMetalDrawable> frame = [super nextDrawable];
    // Frames drawn in step with a window resize don't queue.
    if (!frame || self.presentsWithTransaction) return frame;
    double now = CACurrentMediaTime();
    pthread_mutex_lock(&g_sent_mu);
    uint32_t i = g_next_sent++ % SENT;
    g_sent[i] = now;
    pthread_mutex_unlock(&g_sent_mu);
    [frame addPresentedHandler:^(id<MTLDrawable> shown) {
        (void)shown;
        pthread_mutex_lock(&g_sent_mu);
        if (g_sent[i] == now) g_sent[i] = 0;
        pthread_cond_signal(&g_shown);
        pthread_mutex_unlock(&g_sent_mu);
    }];
    return frame;
}
@end

static uint32_t frames_ahead(double now) {
    uint32_t n = 0;
    for (uint32_t i = 0; i < SENT; i++) if (g_sent[i] > now - LOST_AFTER) n++;
    return n;
}

static void wait_for_screen(CFRunLoopObserverRef observer, CFRunLoopActivity activity, void *info) {
    (void)observer; (void)activity; (void)info;
    double start = CACurrentMediaTime(), now = start;
    pthread_mutex_lock(&g_sent_mu);
    while (frames_ahead(now) > MOST_AHEAD && now - start < LONGEST_WAIT) {
        struct timespec left = { 0, (long)((LONGEST_WAIT - (now - start)) * 1e9) };
        (void)pthread_cond_timedwait_relative_np(&g_shown, &g_sent_mu, &left);
        now = CACurrentMediaTime();
    }
    // A hidden window may never report its frames, so don't wait for the same ones twice.
    if (now - start >= LONGEST_WAIT) memset(g_sent, 0, sizeof g_sent);
    pthread_mutex_unlock(&g_sent_mu);
}

void chum_mac_keep_up(void) {
    for (NSView *view in note_window().contentView.subviews) {
        // Any other class would mean something else has already changed this layer.
        if (object_getClass(view.layer) != CAMetalLayer.class) continue;
        object_setClass(view.layer, ChumPage.class);
        CFRunLoopObserverRef o = CFRunLoopObserverCreate(NULL, kCFRunLoopEntry | kCFRunLoopBeforeTimers, true, 0, wait_for_screen, NULL);
        CFRunLoopAddObserver(CFRunLoopGetMain(), o, kCFRunLoopCommonModes);
        CFRelease(o);
        return;
    }
}

// The window

static NSWindow *note_window(void) {
    for (NSWindow *w in NSApp.windows) {
        if ((w.styleMask & NSWindowStyleMaskTitled) && ![w isKindOfClass:NSPanel.class] && w.contentView) return w;
    }
    return nil;
}

// Keeps the note above other apps, on every desktop and over full-screen ones, or makes it an
// ordinary window. The first call also puts it back where it was last time.
void chum_mac_float(uint32_t on) {
    @autoreleasepool {
        NSWindow *w = note_window();
        g_on_top = on;
        // A window that fills the screen can't float; this is put right when it comes back.
        if (!w || g_full) return;
        w.level = on ? NSFloatingWindowLevel : NSNormalWindowLevel;
        w.collectionBehavior = on
            ? NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary
            : NSWindowCollectionBehaviorFullScreenPrimary;
        if (w.frameAutosaveName.length > 0) return;
        g_sizing++;
        BOOL placed = [w setFrameUsingName:@"ChumNote"];
        g_sizing--;
        if (!placed) {
            NSRect room = (w.screen ?: NSScreen.mainScreen).visibleFrame;
            NSRect f = w.frame;
            [w setFrameTopLeftPoint:NSMakePoint(NSMidX(room) - f.size.width / 2.0, NSMaxY(room) - room.size.height * 0.14)];
        }
        (void)[w setFrameAutosaveName:@"ChumNote"];
    }
}

// Full screen. macOS won't let a window that floats over other apps' full screens have one of its
// own, so Keep on Top is set aside while the note fills the screen.
uint32_t chum_mac_full_screen(void) { return g_full; }

void chum_mac_toggle_full_screen(void) {
    @autoreleasepool {
        NSWindow *w = note_window();
        if (!w) return;
        if (!(w.styleMask & NSWindowStyleMaskFullScreen)) {
            w.level = NSNormalWindowLevel;
            w.collectionBehavior = NSWindowCollectionBehaviorFullScreenPrimary;
        }
        [w toggleFullScreen:nil];
    }
}

@interface ChumFullScreen : NSObject
@end
@implementation ChumFullScreen
- (void)toggle:(id)sender { (void)sender; chum_mac_toggle_full_screen(); }
@end

static void watch_full_screen(NSWindow *note) {
    static ChumFullScreen *target;
    if (!note || target) return;
    target = [ChumFullScreen new];
    NSNotificationCenter *all = NSNotificationCenter.defaultCenter;
    [all addObserverForName:NSWindowWillEnterFullScreenNotification object:note queue:nil usingBlock:^(NSNotification *n) { (void)n; g_full = 1; }];
    void (^back)(NSNotification *) = ^(NSNotification *n) { (void)n; g_full = 0; chum_mac_float(g_on_top); };
    [all addObserverForName:NSWindowDidExitFullScreenNotification object:note queue:nil usingBlock:back];
    // Dragging, tiling, the zoom button and window managers all end up here.
    g_height = note.frame.size.height;
    [all addObserverForName:NSWindowDidResizeNotification object:note queue:nil usingBlock:^(NSNotification *n) {
        double h = ((NSWindow *)n.object).frame.size.height;
        BOOL moved = fabs(h - g_height) >= 1.0;
        g_height = h;
        if (moved && !g_sizing && !g_full) g_chosen = (float)h;
    }];
    // The menu's own item is off for a floating window, so it goes through Chum instead.
    for (NSMenuItem *menu in NSApp.mainMenu.itemArray) for (NSMenuItem *item in menu.submenu.itemArray) {
        if (item.action != @selector(toggleFullScreen:)) continue;
        item.target = target;
        item.action = @selector(toggle:);
        item.title = @"Full Screen";
    }
}

// The tallest the note may grow by itself, or 0 with no window.
float chum_mac_max_height(void) {
    NSWindow *w = note_window();
    return w ? (float)floor((w.screen ?: NSScreen.mainScreen).visibleFrame.size.height * 0.78) : 0.0f;
}

float chum_mac_chosen_height(void) {
    float h = g_chosen;
    g_chosen = 0;
    return h;
}

static void size_window(NSWindow *w, NSRect frame) {
    g_sizing++;
    [w setFrame:frame display:YES];
    g_sizing--;
}

// Makes the window `h` points tall, keeping its top edge where it is unless that would push it off
// the screen. Returns the height, or 0 if there's no window to change.
float chum_mac_fit(float h) {
    @autoreleasepool {
        NSWindow *w = note_window();
        if (!w || w.inLiveResize || g_full) return 0.0f;
        NSRect f = w.frame;
        NSRect room = (w.screen ?: NSScreen.mainScreen).visibleFrame;
        double top = NSMaxY(f);
        f.size.height = MIN(round(h), room.size.height);
        f.origin.y = top - f.size.height;
        if (f.origin.y < NSMinY(room)) f.origin.y = NSMinY(room);
        size_window(w, f);
        return (float)f.size.height;
    }
}

// Makes the window `width` points wide, as far as the screen allows, holding still the point `hold`
// of the way across it. Returns the width, or 0 if there's no window to change.
float chum_mac_widen(float width, float hold) {
    @autoreleasepool {
        NSWindow *w = note_window();
        if (!w || w.inLiveResize || g_full) return 0.0f;
        NSRect f = w.frame;
        NSRect room = (w.screen ?: NSScreen.mainScreen).visibleFrame;
        double still = NSMinX(f) + f.size.width * hold;
        f.size.width = MIN(round(width), room.size.width);
        f.origin.x = MAX(NSMinX(room), MIN(round(still - f.size.width * hold), NSMaxX(room) - f.size.width));
        size_window(w, f);
        return (float)f.size.width;
    }
}

// Dragging an edge. macOS runs a loop of its own until the edge is let go, and nothing else in Chum
// gets a turn, so the note couldn't be laid out again until then. As soon as that loop starts, this
// ends it and moves the edge from the ordinary events instead, so every step is drawn.
enum { EDGE_TOP = 1, EDGE_LEFT = 2, EDGE_BOTTOM = 4, EDGE_RIGHT = 8 };
static uint32_t g_edges = 0;
static NSPoint g_grab;
static NSRect g_from;

// How near a corner the pointer has to be to move both of its edges.
static const CGFloat CORNER = 16.0;

static uint32_t edges_at(NSPoint p, NSRect f) {
    CGFloat left = fabs(p.x - NSMinX(f)), right = fabs(p.x - NSMaxX(f));
    CGFloat top = fabs(p.y - NSMaxY(f)), bottom = fabs(p.y - NSMinY(f));
    uint32_t across = left < right ? EDGE_LEFT : EDGE_RIGHT, down = top < bottom ? EDGE_TOP : EDGE_BOTTOM;
    CGFloat x = MIN(left, right), y = MIN(top, bottom);
    if (x <= CORNER && y <= CORNER) return across | down;
    return x < y ? across : down;
}

static void move_edges(NSWindow *w) {
    NSPoint p = NSEvent.mouseLocation;
    CGFloat dx = p.x - g_grab.x, dy = p.y - g_grab.y;
    NSSize least = w.contentMinSize;
    NSRect room = (w.screen ?: NSScreen.mainScreen).visibleFrame;
    // An edge that isn't held can still move, as the window follows the note's height.
    NSRect f = w.frame;
    if (g_edges & (EDGE_LEFT | EDGE_RIGHT)) {
        f.size.width = MAX(least.width, round(g_from.size.width + (g_edges & EDGE_LEFT ? -dx : dx)));
        f.origin.x = g_edges & EDGE_LEFT ? NSMaxX(g_from) - f.size.width : NSMinX(g_from);
    }
    if (g_edges & (EDGE_TOP | EDGE_BOTTOM)) {
        f.size.height = MAX(least.height, round(g_from.size.height + (g_edges & EDGE_TOP ? dy : -dy)));
        // The title bar can't go under the menu bar.
        if (g_edges & EDGE_TOP) f.size.height = MIN(f.size.height, NSMaxY(room) - NSMinY(g_from));
        f.origin.y = g_edges & EDGE_TOP ? NSMinY(g_from) : NSMaxY(g_from) - f.size.height;
    }
    if (!NSEqualRects(f, w.frame)) [w setFrame:f display:YES];
    // Their names and bits match the ones here.
    [[NSCursor frameResizeCursorFromPosition:(NSCursorFrameResizePosition)g_edges
        inDirections:NSCursorFrameResizeDirectionsAll] set];
}

static void watch_edges(NSWindow *note) {
    if (!note) return;
    [NSNotificationCenter.defaultCenter addObserverForName:NSWindowWillStartLiveResizeNotification object:note queue:nil
        usingBlock:^(NSNotification *n) {
        (void)n;
        // Option and Shift resize in ways of their own, which are left to macOS.
        if (g_full || !(NSEvent.pressedMouseButtons & 1u)
            || (NSEvent.modifierFlags & (NSEventModifierFlagOption | NSEventModifierFlagShift))) return;
        // macOS also resizes a window that's dragged to a monitor with less room. The button is down
        // then too, but no edge is held, and the event isn't a mouse one.
        NSEvent *e = NSApp.currentEvent;
        if (e.type != NSEventTypeLeftMouseDown && e.type != NSEventTypeLeftMouseDragged) return;
        g_from = note.frame;
        g_edges = edges_at(g_grab, g_from);
        NSEvent *up = [NSEvent mouseEventWithType:NSEventTypeLeftMouseUp location:e.locationInWindow modifierFlags:0
            timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:note.windowNumber context:nil
            eventNumber:e.eventNumber clickCount:1 pressure:0];
        [NSApp postEvent:up atStart:YES];
    }];
    [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown | NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp | NSEventMaskMouseMoved
        handler:^NSEvent *(NSEvent *e) {
        // The loop starts once the pointer moves, so remember where it was pressed.
        if (e.type == NSEventTypeLeftMouseDown) { g_edges = 0; g_grab = NSEvent.mouseLocation; return e; }
        if (!g_edges) return e;
        if (e.type == NSEventTypeLeftMouseDragged) { move_edges(note); return nil; }
        g_edges = 0;
        [NSCursor.arrowCursor set];
        return e.type == NSEventTypeLeftMouseUp ? nil : e;
    }];
}

uint32_t chum_mac_live_resizing(void) {
    if (note_window().inLiveResize || (g_edges & (EDGE_TOP | EDGE_BOTTOM))) return 2;
    return g_edges ? 1u : 0u;
}

// Shows or hides the red, yellow and green buttons.
void chum_mac_lights(uint32_t on) {
    @autoreleasepool {
        NSWindow *w = note_window();
        for (NSNumber *b in @[@(NSWindowCloseButton), @(NSWindowMiniaturizeButton), @(NSWindowZoomButton)]) {
            [w standardWindowButton:(NSWindowButton)b.integerValue].animator.alphaValue = on ? 1.0 : 0.0;
        }
    }
}

// Notes can hold any address, so only ones for a browser or mail app are opened.
uint32_t chum_mac_open_link(const uint8_t *url, size_t len) {
    @autoreleasepool {
        NSString *s = utf8(url, len);
        NSURL *u = s.length > 0 ? [NSURL URLWithString:s] : nil;
        NSString *scheme = u.scheme.lowercaseString;
        if (![@[@"http", @"https", @"mailto"] containsObject:scheme ?: @""]) return 0;
        return [NSWorkspace.sharedWorkspace openURL:u] ? 1u : 0u;
    }
}

void chum_mac_reveal(const uint8_t *path, size_t len) {
    @autoreleasepool {
        NSString *p = utf8(path, len);
        if (p) [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:p]]];
    }
}

// Double-tapping Shift, from any app: the right one shows or hides Chum, and the left one swabs
// the selected text. Watching the keyboard needs the Accessibility permission.

enum { LEFT_SHIFT = 56, RIGHT_SHIFT = 60 };
static NSString *g_swabbed = nil;
static CFMachPortRef g_tap = NULL;
static CFRunLoopSourceRef g_tap_source = NULL;

uint32_t chum_mac_trusted(void) { return AXIsProcessTrusted() ? 1u : 0u; }

// Asks macOS to show its own permission dialog.
void chum_mac_ask_trust(void) {
    NSDictionary *ask = @{(__bridge NSString *)kAXTrustedCheckOptionPrompt: @YES};
    (void)AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)ask);
}

static NSString *selected_by_accessibility(void) {
    AXUIElementRef all = AXUIElementCreateSystemWide();
    AXUIElementSetMessagingTimeout(all, 0.3f);
    CFTypeRef focused = NULL, text = NULL;
    NSString *out = nil;
    if (AXUIElementCopyAttributeValue(all, kAXFocusedUIElementAttribute, &focused) == kAXErrorSuccess && focused) {
        if (AXUIElementCopyAttributeValue((AXUIElementRef)focused, kAXSelectedTextAttribute, &text) == kAXErrorSuccess
            && text && CFGetTypeID(text) == CFStringGetTypeID()) out = [(__bridge NSString *)text copy];
    }
    if (text) CFRelease(text);
    if (focused) CFRelease(focused);
    CFRelease(all);
    return out;
}

// Some apps don't share their selection, so copy it and then put the clipboard back.
static NSString *selected_by_copying(void) {
    NSPasteboard *pb = NSPasteboard.generalPasteboard;
    NSMutableArray<NSPasteboardItem *> *kept = [NSMutableArray array];
    for (NSPasteboardItem *item in pb.pasteboardItems) {
        NSPasteboardItem *copy = [NSPasteboardItem new];
        for (NSPasteboardType t in item.types) {
            NSData *data = [item dataForType:t];
            if (data) [copy setData:data forType:t];
        }
        [kept addObject:copy];
    }
    NSInteger before = pb.changeCount;
    CGEventSourceRef src = CGEventSourceCreate(kCGEventSourceStatePrivate);
    for (int down = 1; down >= 0; down--) {
        CGEventRef e = CGEventCreateKeyboardEvent(src, 8, down == 1);
        CGEventSetFlags(e, kCGEventFlagMaskCommand);
        CGEventPost(kCGHIDEventTap, e);
        CFRelease(e);
    }
    if (src) CFRelease(src);
    for (int i = 0; i < 30 && pb.changeCount == before; i++) usleep(10000);
    if (pb.changeCount == before) return nil;
    NSString *out = [pb stringForType:NSPasteboardTypeString];
    [pb clearContents];
    if (kept.count > 0) [pb writeObjects:kept];
    return out;
}

static void swab_selection(void) {
    @autoreleasepool {
        if (NSApp.isActive) return;
        NSString *text = selected_by_accessibility();
        if (text.length == 0) text = selected_by_copying();
        if ([text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length == 0) return;
        g_swabbed = text;
        [[NSSound soundNamed:@"Pop"] play];
        (void)blood_ui_post_event(g_host, EV_HOTKEY, 0, HOTKEY_SWABBED, 0);
    }
}

// The text of the last swab. With no room in `out`, just returns its length.
uint64_t chum_mac_swabbed(uint8_t *out, size_t cap) {
    NSData *data = [g_swabbed dataUsingEncoding:NSUTF8StringEncoding];
    if (cap == 0) return data.length;
    if (data.length == 0 || data.length > cap) return 0;
    memcpy(out, data.bytes, data.length);
    return data.length;
}

static void watch_shift(CGEventType type, CGEventRef e) {
    static int64_t last = 0, armed = 0;
    static uint64_t at = 0;
    int64_t key = type == kCGEventFlagsChanged ? CGEventGetIntegerValueField(e, kCGKeyboardEventKeycode) : 0;
    CGEventFlags flags = CGEventGetFlags(e);
    // Anything else pressed or clicked means Shift is being used for typing or selecting.
    if ((key != LEFT_SHIFT && key != RIGHT_SHIFT)
        || (flags & (kCGEventFlagMaskCommand | kCGEventFlagMaskAlternate | kCGEventFlagMaskControl))) {
        last = armed = 0;
        return;
    }
    uint64_t now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    if (flags & kCGEventFlagMaskShift) {
        armed = key == last && now - at < 300000000ull ? key : 0;
        last = key;
        at = now;
        return;
    }
    // Act when the second tap ends, so Shift isn't still down for whatever comes next.
    if (armed != key) return;
    last = armed = 0;
    dispatch_async(dispatch_get_main_queue(), ^{
        // Copper uses the same taps, so leave them to it while it's open.
        if ([NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.shadcn.Copper"].count > 0) return;
        if (key == RIGHT_SHIFT) (void)blood_ui_post_event(g_host, EV_HOTKEY, 0, HOTKEY_SUMMON, 0);
        else swab_selection();
    });
}

static CGEventRef on_tap(CGEventTapProxy proxy, CGEventType type, CGEventRef e, void *ctx) {
    (void)proxy;
    (void)ctx;
    if (type == kCGEventTapDisabledByTimeout || type == kCGEventTapDisabledByUserInput) {
        if (g_tap) CGEventTapEnable(g_tap, true);
    } else {
        watch_shift(type, e);
    }
    return e;
}

// Starts or stops listening. Returns 1 while listening, or 0 if off or not allowed yet.
uint32_t chum_mac_gestures(uint32_t on) {
    if (g_tap_source) { CFRunLoopRemoveSource(CFRunLoopGetMain(), g_tap_source, kCFRunLoopCommonModes); CFRelease(g_tap_source); g_tap_source = NULL; }
    if (g_tap) { CFMachPortInvalidate(g_tap); CFRelease(g_tap); g_tap = NULL; }
    if (!on || !AXIsProcessTrusted()) return 0;
    CGEventMask mask = CGEventMaskBit(kCGEventFlagsChanged) | CGEventMaskBit(kCGEventKeyDown) | CGEventMaskBit(kCGEventLeftMouseDown);
    g_tap = CGEventTapCreate(kCGSessionEventTap, kCGHeadInsertEventTap, kCGEventTapOptionListenOnly, mask, on_tap, NULL);
    if (!g_tap) return 0;
    g_tap_source = CFMachPortCreateRunLoopSource(NULL, g_tap, 0);
    CFRunLoopAddSource(CFRunLoopGetMain(), g_tap_source, kCFRunLoopCommonModes);
    return 1;
}
