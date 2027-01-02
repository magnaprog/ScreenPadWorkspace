#include <IOKit/IOKitLib.h>
#include "WorkspaceBridge.h"

bool SPFromTouchscreen(CGEventRef event) {
    // Not in the headers of macOS: the registry ID of the driver behind an event.
    const CGEventField sender = 87;
    const io_service_t driver =
        IOServiceGetMatchingService(0, IORegistryEntryIDMatching(CGEventGetIntegerValueField(event, sender)));
    const bool touch = driver && IOObjectConformsTo(driver, "VoodooI2CTouchscreenHIDEventDriver");
    if (driver) IOObjectRelease(driver);
    return touch;
}

double SPSecondsSinceInput(void) {
    int64_t idle = INT64_MAX;
    const io_service_t input = IOServiceGetMatchingService(0, IOServiceMatching("IOHIDSystem"));
    CFTypeRef value = input ? IORegistryEntryCreateCFProperty(input, CFSTR("HIDIdleTime"), NULL, 0) : NULL;
    if (value && CFGetTypeID(value) == CFNumberGetTypeID()) CFNumberGetValue(value, kCFNumberSInt64Type, &idle);
    if (value) CFRelease(value);
    if (input) IOObjectRelease(input);
    return idle / 1e9;
}
