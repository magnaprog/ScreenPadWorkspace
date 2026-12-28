#include "WorkspaceBridge.h"
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/IOMessage.h>
#include <string.h>

static int number(io_service_t driver, CFStringRef key) {
    int value = -1;
    CFTypeRef found = IORegistryEntryCreateCFProperty(driver, key, NULL, 0);
    if (found && CFGetTypeID(found) == CFNumberGetTypeID()) CFNumberGetValue(found, kCFNumberIntType, &value);
    if (found) CFRelease(found);
    return value;
}

static int flag(io_service_t driver, CFStringRef key) {
    CFTypeRef found = IORegistryEntryCreateCFProperty(driver, key, NULL, 0);
    const int value = !found ? -1 : found == kCFBooleanTrue;
    if (found) CFRelease(found);
    return value;
}

// One driver for each part of the laptop.
#define PadDriver "UX582PanelFirmware"
#define FanDriver "UX582FanControl"
#define LimitDriver "UX582PowerLimits"
#define KeyDriver "UX582FunctionKeys"

static io_service_t find(const char *name) {
    return IOServiceGetMatchingService(0, IOServiceMatching(name));
}

static bool request(const char *name, CFStringRef key, CFTypeRef wanted) {
    const io_service_t driver = find(name);
    if (!driver) return false;
    const kern_return_t status = IORegistryEntrySetCFProperty(driver, key, wanted);
    IOObjectRelease(driver);
    return status == KERN_SUCCESS;
}

static bool requestNumber(const char *name, CFStringRef key, int value) {
    CFNumberRef wanted = CFNumberCreate(NULL, kCFNumberIntType, &value);
    const bool taken = request(name, key, wanted);
    CFRelease(wanted);
    return taken;
}

// What the drivers read back from the firmware last. A driver that did not answer leaves its values at -1.
static SPPanel copy(bool pad, bool fans) {
    SPPanel panel = {-1, -1, -1, -1, -1, -1, -1, -1, false, {0}};
    io_service_t driver = pad ? find(PadDriver) : 0;
    if (driver) {
        if (number(driver, CFSTR("ScreenPadPower")) == 1) panel.level = number(driver, CFSTR("ScreenPadLevel"));
        IOObjectRelease(driver);
    }
    if (!fans) return panel;
    if ((driver = find(FanDriver))) {
        panel.fan = number(driver, CFSTR("FanMode"));
        panel.rpm = number(driver, CFSTR("FanRPM"));
        panel.rightRPM = number(driver, CFSTR("Fan2RPM"));
        panel.temperature = number(driver, CFSTR("FanTemperature"));
        panel.custom = flag(driver, CFSTR("FanCustom"));
        panel.fullSpeed = flag(driver, CFSTR("FanFullSpeed")) == 1;
        CFTypeRef curve = IORegistryEntryCreateCFProperty(driver, CFSTR("FanCurve"), NULL, 0);
        if (curve && CFGetTypeID(curve) == CFDataGetTypeID() && CFDataGetLength(curve) == sizeof(panel.curve))
            CFDataGetBytes(curve, CFRangeMake(0, sizeof(panel.curve)), panel.curve);
        if (curve) CFRelease(curve);
        IOObjectRelease(driver);
    }
    if ((driver = find(LimitDriver))) {
        panel.sustained = number(driver, CFSTR("PowerSustained"));
        panel.burst = number(driver, CFSTR("PowerBurst"));
        IOObjectRelease(driver);
    }
    return panel;
}

SPPanel SPReadPanel(void) {
    const bool pad = requestNumber(PadDriver, CFSTR("Refresh"), 1);
    return copy(pad, requestNumber(FanDriver, CFSTR("Refresh"), 1));
}

SPPanel SPLastPanel(void) {
    return copy(true, true);
}

bool SPSetPadLevel(int level) {
    return level >= 10 && level <= 255 && requestNumber(PadDriver, CFSTR("ScreenPadLevel"), level) &&
        copy(true, false).level == level;
}

bool SPSetFanMode(int mode) {
    return mode >= 0 && mode <= 2 && requestNumber(FanDriver, CFSTR("FanMode"), mode) && copy(false, true).fan == mode;
}

bool SPSetFanFullSpeed(bool on) {
    if (!request(FanDriver, CFSTR("FanFullSpeed"), on ? kCFBooleanTrue : kCFBooleanFalse)) return false;
    const SPPanel panel = copy(false, true);
    return panel.fan >= 0 && panel.fullSpeed == on;
}

bool SPSetFanCurve(const uint8_t curve[32]) {
    CFDataRef wanted = CFDataCreate(NULL, curve, 32);
    const bool taken = request(FanDriver, CFSTR("FanCurve"), wanted);
    CFRelease(wanted);
    const SPPanel panel = copy(false, taken);
    return panel.custom == 1 && !memcmp(panel.curve, curve, sizeof(panel.curve));
}

static void (*handler)(int key);

static void notified(void *context, io_service_t driver, natural_t type, void *argument) {
    (void)context, (void)driver;
    // The notice carries the key and 0x100.
    if (type == iokit_vendor_specific_msg(0x582)) handler((int)((uintptr_t)argument & 0xFF));
}

bool SPWatchKeys(void (*pressed)(int key)) {
    // The first two also tell about changes that belong to no key.
    static const char *const names[] = {PadDriver, FanDriver, KeyDriver};
    static io_object_t interest[3];
    handler = pressed;
    IONotificationPortRef port = IONotificationPortCreate(0);
    CFRunLoopAddSource(CFRunLoopGetMain(), IONotificationPortGetRunLoopSource(port), kCFRunLoopCommonModes);
    bool watching = false;
    for (int i = 0; i < 3; i++) {
        const io_service_t driver = find(names[i]);
        if (!driver) continue;
        if (!IOServiceAddInterestNotification(port, driver, kIOGeneralInterest, notified, NULL, &interest[i])) watching = true;
        IOObjectRelease(driver);
    }
    return watching;
}

bool SPSetTouchBounds(int product, int x, int y, int width, int height) {
    const int values[4] = {x, y, width, height};
    CFMutableArrayRef bounds = CFArrayCreateMutable(NULL, 4, &kCFTypeArrayCallBacks);
    for (int i = 0; i < 4; i++) {
        CFNumberRef value = CFNumberCreate(NULL, kCFNumberIntType, &values[i]);
        CFArrayAppendValue(bounds, value);
        CFRelease(value);
    }
    bool set = false;
    io_iterator_t drivers = 0;
    IOServiceGetMatchingServices(0, IOServiceMatching("VoodooI2CTouchscreenHIDEventDriver"), &drivers);
    for (io_service_t driver; (driver = IOIteratorNext(drivers)); IOObjectRelease(driver)) {
        int found = -1;
        CFTypeRef id = IORegistryEntrySearchCFProperty(
            driver, kIOServicePlane, CFSTR("ProductID"), NULL, kIORegistryIterateRecursively | kIORegistryIterateParents);
        if (id && CFGetTypeID(id) == CFNumberGetTypeID()) CFNumberGetValue(id, kCFNumberIntType, &found);
        if (id) CFRelease(id);
        if (found == product &&
            IORegistryEntrySetCFProperty(driver, CFSTR("TouchDisplayBounds"), bounds) == KERN_SUCCESS)
            set = true;
    }
    if (drivers) IOObjectRelease(drivers);
    CFRelease(bounds);
    return set;
}
