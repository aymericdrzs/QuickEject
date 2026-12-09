// QuickEject — éjection rapide depuis la barre des menus.
// Objective-C/C pur : pas de runtime Swift, aucune tâche de fond, aucun timer.
// Tout (session disque, liste, menu) est créé uniquement à l'ouverture du menu.
#import <AppKit/AppKit.h>
#import <DiskArbitration/DiskArbitration.h>
#import <IOKit/IOKitLib.h>
#import <ServiceManagement/ServiceManagement.h>
#include <sys/mount.h>

// ---------- Disques ----------

@interface Vol : NSObject
@property(copy) NSString *name, *path, *phys;   // phys = BSD du disque physique (ex. disk4)
@end
@implementation Vol @end

// Remonte IOKit jusqu'au disque physique entier (traverse les conteneurs APFS synthétisés).
static NSString *physicalBSD(DADiskRef disk) {
    DADiskRef whole = DADiskCopyWholeDisk(disk);
    if (!whole) return nil;
    io_service_t media = DADiskCopyIOMedia(whole);
    const char *wb = DADiskGetBSDName(whole);
    NSString *res = wb ? @(wb) : nil;
    CFRelease(whole);
    if (!media) return res;
    io_iterator_t it = 0;
    if (IORegistryEntryCreateIterator(media, kIOServicePlane,
            kIORegistryIterateRecursively | kIORegistryIterateParents, &it) == KERN_SUCCESS) {
        io_object_t e;
        while ((e = IOIteratorNext(it))) {
            if (IOObjectConformsTo(e, "IOMedia")) {
                CFTypeRef w = IORegistryEntryCreateCFProperty(e, CFSTR("Whole"), NULL, 0);
                CFTypeRef b = (w == kCFBooleanTrue) ? IORegistryEntryCreateCFProperty(e, CFSTR("BSD Name"), NULL, 0) : NULL;
                if (w) CFRelease(w);
                if (b) { res = CFBridgingRelease(b); IOObjectRelease(e); break; }
            }
            IOObjectRelease(e);
        }
        IOObjectRelease(it);
    }
    IOObjectRelease(media);
    return res;
}

// Volumes externes montés, lus directement dans la table du noyau (getfsstat).
static NSArray<Vol *> *listVolumes(DASessionRef s) {
    int n = getfsstat(NULL, 0, MNT_NOWAIT);
    if (n <= 0) return @[];
    struct statfs *fs = malloc(sizeof(struct statfs) * n);
    n = getfsstat(fs, (int)(sizeof(struct statfs) * n), MNT_NOWAIT);
    NSMutableArray *out = [NSMutableArray array];
    for (int i = 0; i < n; i++) {
        if (!(fs[i].f_flags & MNT_LOCAL) || (fs[i].f_flags & (MNT_ROOTFS | MNT_DONTBROWSE))) continue;
        if (strncmp(fs[i].f_mntonname, "/Volumes/", 9) || strncmp(fs[i].f_mntfromname, "/dev/disk", 9)) continue;
        DADiskRef d = DADiskCreateFromBSDName(NULL, s, fs[i].f_mntfromname + 5);
        if (!d) continue;
        CFDictionaryRef desc = DADiskCopyDescription(d);
        BOOL internal = desc && CFDictionaryGetValue(desc, kDADiskDescriptionDeviceInternalKey) == kCFBooleanTrue;
        BOOL ejectable = desc && CFDictionaryGetValue(desc, kDADiskDescriptionMediaEjectableKey) == kCFBooleanTrue;
        if (!internal || ejectable) {
            Vol *v = [Vol new];
            v.path = @(fs[i].f_mntonname);
            v.name = v.path.lastPathComponent;
            v.phys = physicalBSD(d);
            [out addObject:v];
        }
        if (desc) CFRelease(desc);
        CFRelease(d);
    }
    free(fs);
    [out sortUsingComparator:^(Vol *a, Vol *b) { return [a.name localizedStandardCompare:b.name]; }];
    return out;
}

// ---------- Démontage / éjection asynchrones ----------

typedef void (^Done)(DADissenterRef);
static void daCB(DADiskRef d, DADissenterRef x, void *ctx) { Done b = CFBridgingRelease(ctx); b(x); }

static NSString *why(DADissenterRef x) {
    CFStringRef s = DADissenterGetStatusString(x);
    if (s) return (__bridge NSString *)s;
    DAReturn c = DADissenterGetStatus(x);
    if (c == kDAReturnBusy) return @"volume utilisé par une application";
    if (c == kDAReturnNotPermitted) return @"opération non autorisée";
    return [NSString stringWithFormat:@"erreur 0x%x", c];
}

// Démonte les volumes en parallèle puis éjecte chaque disque physique qui n'a plus rien de monté.
static void ejectVolumes(NSArray<Vol *> *vols, BOOL force, void (^completion)(NSArray<NSString *> *)) {
    DASessionRef s = DASessionCreate(NULL);
    dispatch_queue_t q = dispatch_queue_create(NULL, DISPATCH_QUEUE_SERIAL); // série : pas besoin de verrou
    DASessionSetDispatchQueue(s, q);
    NSMutableArray *errs = [NSMutableArray array];
    DADiskUnmountOptions opt = force ? kDADiskUnmountOptionForce : kDADiskUnmountOptionDefault;
    dispatch_group_t g = dispatch_group_create();

    for (Vol *v in vols) {
        DADiskRef d = DADiskCreateFromVolumePath(NULL, s, (__bridge CFURLRef)[NSURL fileURLWithPath:v.path]);
        if (!d) continue;
        dispatch_group_enter(g);
        DADiskUnmount(d, opt, daCB, (void *)CFBridgingRetain(^(DADissenterRef x) {
            if (x) [errs addObject:[NSString stringWithFormat:@"« %@ » : %@", v.name, why(x)]];
            dispatch_group_leave(g);
        }));
        CFRelease(d);
    }

    dispatch_group_notify(g, q, ^{
        NSMutableSet *still = [NSMutableSet set];
        for (Vol *v in listVolumes(s)) if (v.phys) [still addObject:v.phys];
        NSMutableSet *phys = [NSMutableSet set];
        for (Vol *v in vols) if (v.phys && ![still containsObject:v.phys]) [phys addObject:v.phys];

        dispatch_group_t g2 = dispatch_group_create();
        for (NSString *p in phys) {
            DADiskRef d = DADiskCreateFromBSDName(NULL, s, p.UTF8String);
            if (!d) continue;
            dispatch_group_enter(g2);
            DADiskUnmount(d, kDADiskUnmountOptionWhole | opt, daCB, (void *)CFBridgingRetain(^(DADissenterRef x) {
                if (x) { [errs addObject:[@"Disque : " stringByAppendingString:why(x)]]; CFRelease(d); dispatch_group_leave(g2); return; }
                DADiskEject(d, kDADiskEjectOptionDefault, daCB, (void *)CFBridgingRetain(^(DADissenterRef y) {
                    if (y) [errs addObject:[@"Éjection : " stringByAppendingString:why(y)]];
                    CFRelease(d);
                    dispatch_group_leave(g2);
                }));
            }));
        }
        dispatch_group_notify(g2, q, ^{
            DASessionSetDispatchQueue(s, NULL);
            CFRelease(s);
            dispatch_async(dispatch_get_main_queue(), ^{ completion(errs); });
        });
    });
}

// ---------- Barre des menus ----------

@interface App : NSObject <NSApplicationDelegate, NSMenuDelegate>
@property(strong) NSStatusItem *item;
@property(strong) NSArray<Vol *> *vols;
@property BOOL busy;
@end

@implementation App

- (NSString *)prefix {
    return [NSUserDefaults.standardUserDefaults stringForKey:@"groupPrefix"] ?: @"X9";
}
- (BOOL)inGroup:(Vol *)v {
    return [v.name.lowercaseString hasPrefix:self.prefix.lowercaseString];
}
- (void)icon:(NSString *)sym {
    NSImage *i = [NSImage imageWithSystemSymbolName:sym accessibilityDescription:@"Éjecter"];
    i.template = YES;
    self.item.button.image = i;
}

- (void)applicationDidFinishLaunching:(NSNotification *)n {
    self.item = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
    NSMenu *m = [NSMenu new];
    m.delegate = self;
    self.item.menu = m;
    [self icon:@"eject.fill"];
}

- (NSMenuItem *)add:(NSMenu *)m title:(NSString *)t action:(SEL)a key:(NSString *)k {
    NSMenuItem *i = [m addItemWithTitle:t action:a keyEquivalent:k];
    i.target = self;
    return i;
}

// Construit à l'ouverture…
- (void)menuNeedsUpdate:(NSMenu *)m {
    [m removeAllItems];
    DASessionRef s = DASessionCreate(NULL);
    self.vols = listVolumes(s);
    CFRelease(s);
    NSMutableArray *grp = [NSMutableArray array];
    for (Vol *v in self.vols) if ([self inGroup:v]) [grp addObject:v.name];

    if (grp.count) [self add:m title:[NSString stringWithFormat:@"Éjecter les %@ (%@)", self.prefix, [grp componentsJoinedByString:@" + "]]
                      action:@selector(ejectGroup) key:@"x"];
    else [self add:m title:[NSString stringWithFormat:@"Aucun disque %@ connecté", self.prefix] action:nil key:@""];
    [self add:m title:@"Tout éjecter" action:self.vols.count ? @selector(ejectAll) : nil key:@"a"];

    if (self.vols.count) [m addItem:NSMenuItem.separatorItem];
    [self.vols enumerateObjectsUsingBlock:^(Vol *v, NSUInteger i, BOOL *stop) {
        NSMenuItem *it = [self add:m title:[@"⏏  " stringByAppendingString:v.name] action:@selector(ejectOne:)
                               key:i < 9 ? [NSString stringWithFormat:@"%lu", i + 1] : @""];
        it.tag = (NSInteger)i;
    }];

    [m addItem:NSMenuItem.separatorItem];
    [self add:m title:@"Ouvrir au démarrage" action:@selector(toggleLogin) key:@""].state =
        SMAppService.mainAppService.status == SMAppServiceStatusEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    [m addItemWithTitle:@"Quitter QuickEject" action:@selector(terminate:) keyEquivalent:@"q"];
}

- (void)ejectGroup {
    NSMutableArray *g = [NSMutableArray array];
    for (Vol *v in self.vols) if ([self inGroup:v]) [g addObject:v];
    [self run:g force:NO];
}
- (void)ejectAll { [self run:self.vols force:NO]; }
- (void)ejectOne:(NSMenuItem *)s { if (s.tag < (NSInteger)self.vols.count) [self run:@[self.vols[s.tag]] force:NO]; }

- (void)run:(NSArray<Vol *> *)vols force:(BOOL)force {
    if (!vols.count || self.busy) return;
    self.busy = YES;
    [self icon:@"hourglass"];
    ejectVolumes(vols, force, ^(NSArray<NSString *> *errs) {
        self.busy = NO;
        self.vols = nil;
        if (!errs.count) {
            [self icon:@"checkmark.circle.fill"];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1200 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                if (!self.busy) [self icon:@"eject.fill"];
            });
            return;
        }
        [self icon:@"eject.fill"];
        [NSApp activateIgnoringOtherApps:YES];
        NSAlert *a = [NSAlert new];
        a.alertStyle = NSAlertStyleWarning;
        a.messageText = @"Impossible d'éjecter";
        a.informativeText = [errs componentsJoinedByString:@"\n"];
        [a addButtonWithTitle:@"OK"];
        if (!force) [a addButtonWithTitle:@"Forcer l'éjection"];
        if ([a runModal] == NSAlertSecondButtonReturn) {
            NSMutableArray *left = [NSMutableArray array];
            for (Vol *v in vols) if ([NSFileManager.defaultManager fileExistsAtPath:v.path]) [left addObject:v];
            [self run:left force:YES];
        }
    });
}

- (void)toggleLogin {
    SMAppService *s = SMAppService.mainAppService;
    NSError *e = nil;
    BOOL ok = s.status == SMAppServiceStatusEnabled ? [s unregisterAndReturnError:&e] : [s registerAndReturnError:&e];
    if (!ok && e) [[NSAlert alertWithError:e] runModal];
}
@end

int main(void) {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        App *d = [App new];
        app.delegate = d;
        app.activationPolicy = NSApplicationActivationPolicyAccessory;
        [app run];
    }
    return 0;
}
