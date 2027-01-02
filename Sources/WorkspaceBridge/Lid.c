#include <CoreGraphics/CoreGraphics.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/pwr_mgt/IOPM.h>
#include <IOKit/pwr_mgt/IOPMLib.h>
#include "WorkspaceBridge.h"

// macOS counts the ScreenPad as an outside display.
static bool inside(CGDirectDisplayID id) {
    return CGDisplayIsBuiltin(id) || (CGDisplayVendorNumber(id) == 0x09e5 && CGDisplayModelNumber(id) == 0x085f);
}

// With a real outside display, or a program that keeps the Mac awake, macOS decides as usual.
static bool mayRest(void) {
    CGDirectDisplayID all[32];
    uint32_t count = 0;
    if (CGGetOnlineDisplayList(32, all, &count) != kCGErrorSuccess) return false;
    for (uint32_t i = 0; i < count; i++)
        if (!inside(all[i])) return false;
    CFDictionaryRef held = NULL;
    if (IOPMCopyAssertionsStatus(&held) != kIOReturnSuccess || !held) return false;
    int level = 0;
    CFNumberRef stays = CFDictionaryGetValue(held, kIOPMAssertionTypePreventSystemSleep);
    if (stays) CFNumberGetValue(stays, kCFNumberIntType, &level);
    CFRelease(held);
    return !level;
}

static void moved(void *context, io_service_t root, natural_t type, void *state) {
    (void)context, (void)root;
    if (type != kIOPMMessageClamshellStateChange || !((uintptr_t)state & kClamshellStateBit) || !mayRest()) return;
    const io_connect_t power = IOPMFindPowerManagement(0);
    if (!power) return;
    IOPMSleepSystem(power);
    IOServiceClose(power);
}

bool SPSleepWithLid(void) {
    static io_object_t interest;
    IONotificationPortRef port = IONotificationPortCreate(0);
    if (!port) return false;
    CFRunLoopAddSource(CFRunLoopGetMain(), IONotificationPortGetRunLoopSource(port), kCFRunLoopCommonModes);
    const io_service_t root = IOServiceGetMatchingService(0, IOServiceMatching("IOPMrootDomain"));
    const kern_return_t result = IOServiceAddInterestNotification(port, root, kIOGeneralInterest, moved, NULL, &interest);
    IOObjectRelease(root);
    return result == KERN_SUCCESS;
}
