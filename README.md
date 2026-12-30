# ScreenPad Workspace and Fan Control

**ScreenPad Workspace** is a macOS menu bar app for the two screens of the ASUS ZenBook Pro Duo 15 OLED UX582LR. It puts a tool bar on the ScreenPad, places windows in zones, swaps the windows of both screens, and sets the brightness and the fans. **Fan Control** is a smaller app with only the fans.

Brightness needs [PanelFirmware](https://github.com/magnaprog/PanelFirmware) and the fans need [FanControl](https://github.com/magnaprog/FanControl). Both are part of the [UX582 EFI](https://github.com/magnaprog/ASUS-ZenBook-Pro-Duo-15-OLED-UX582-Hackintosh). The rest works without it.

## UX481FA and UX481FL (experimental)

This build keeps the window bar, Task Swap, Undo, layouts, Quick Keys, Reader and Scratchpad. Keep the [UX481 EFI](https://github.com/Qonfused/ASUS-ZenBook-Duo-14-UX481-Hackintosh) input drivers and [AsusSMC 1.5.2](https://github.com/Qonfused/AsusSMC/tree/v1.5.2). [DuoLink](https://github.com/Qonfused/DuoLink/blob/v1.1.0/docs/displays-and-dock.md) handles the short panel and [DuoLinkTouch](https://github.com/Qonfused/DuoLink/blob/v1.1.0/docs/input-mapping.md) routes touch. Do not install the UX582 drivers or start PanelRoute.

On an Intel Mac with Xcode and Swift 5.9 or newer, use a new output folder:

```sh
SCREENPAD_UX481=1 swift test
bash build.sh --ux481 ./UX481-build
./UX481-build/NotebookStatus
```

The script builds `ScreenPadWorkspace-UX481.app` and `NotebookStatus` without installing them. It refuses an existing output folder. The app uses separate preferences. Open only this copy of Workspace. Use the pairing steps below with the main screen as the primary display.

Pairing requires a CMN14D5 main screen (1920x1080, FB0) and a BOE087F ScreenPad (1920x515, FB1). Placement uses the live desktop coordinates. A main touchscreen is not required. If identification fails, check the actual panel IDs, EDIDs, display classes and framebuffer paths before changing the checks. Do not post a full registry dump.

**Notebook status** and the command above show the last driver reports. When [AsusSMC 1.5.2](https://github.com/Qonfused/AsusSMC/tree/87bc9228a38ef1b270d87c8f5b9226d53af29019) publishes them, the menu includes Fn Lock, trackpad state and the last accepted charge limit request. These values do not prove touch delivery, fan duty or that charging stopped at the requested level.

For a touch check, open Notebook status before and after using a finger or pen on each screen. [DuoLinkTouch](https://github.com/Qonfused/DuoLink/blob/3e39ccca0662b37e838a40aa0d5dbe1bb84b8d68/src/touch/touchscreen.cpp#L231-L262) publishes the first report and updates the counts every 64 reports. These are reports, not individual taps. The main screen line is optional. The app does not open a HID device or print touch coordinates.

The battery line keeps the original capacity values next to the rounded percentage. External power, the adapter's charging capability, the charging flag and signed current are separate [macOS reports](https://github.com/apple-oss-distributions/xnu/blob/ac9718fb1af618d5ce8678d0dc6e8a58f252216f/iokit/IOKit/pwr_mgt/IOPMPowerSource.h#L66-L115). [SMCBatteryManager](https://github.com/acidanthera/VirtualSMC/blob/1.3.8/Sensors/SMCBatteryManager/ACPIBattery.cpp#L303-L327) can estimate the rate. A single reading is not a charging test. The menu and command never change the battery policy.

The UX582 brightness, fan, camera, dedicated swap key and login features below do not apply. Use the optional Control + Option + Command + S shortcut for Task Swap. Recovery after the lower screen disconnects remains disabled on Tahoe.

Haven't tested either UX481 model on hardware. The lower EDID comes from the public firmware files. The main screen timing and registry tree used for testing are synthetic.

## Install on UX582LR

Build both apps with Apple's command line tools:

```sh
bash build.sh
```

They go to `~/Applications`. To start one at login, add it in System Settings, General, Login Items. To remove one, quit and delete it.

## First start

1. Turn off mirroring, unplug other monitors, and put the ScreenPad below the main screen in System Settings, Displays.
2. Choose **Settings** in the app's menu, then **Identify displays**. Confirm that A is on the main screen and B on the ScreenPad.
3. Choose **Request Accessibility**. The app needs it to move the windows of other apps. macOS may ask again after a new build.

## The bar

It sits on any edge of the ScreenPad. Drag its icon to move it, or click the icon for its menu:

- **Full bar** has every tool, and **Thin strip** the most used ones in one row. **Touch Bar** adds the macOS [Touch Bar](#touch-bar) of the app in front.
- **Always show**, **Fade when idle**, or **Hide when idle** decides what happens after five seconds without use.
- **Brightness follows the main screen** dims both together.

A window you drag stops at the bar. Push on, and it goes underneath or to the other screen.

## Keys

While the app runs, the Task Swap key swaps the windows of both screens, F10 turns the cameras off and on, F12 opens Siri, F8 opens the display settings, F9 locks the screen, and F11 opens Screenshot. A short press of the power button locks the screen too, as on a Mac with Touch ID.

The keys that macOS does not know, such as the fan, trackpad, and camera keys, show a bar that looks and moves like macOS's volume bar. While it is up, macOS's own bar waits off the screen. This needs Accessibility access too.

You can turn on more shortcuts under **Shortcuts** in the settings. All of them use Control + Option + Command:

| Key | Action |
|---|---|
| Up, Down | Send the window to the other screen |
| 1, 2, 3 | Left, center, or right third of the ScreenPad |
| S | Swap the windows of both screens |
| F | Find a window by app or title |
| R | Restore the saved layout |
| Z | Undo |
| B | Hide or show the bar |

Drop zones for dragged windows are there too. Halves, two thirds, and full width are under **Layouts** on the bar and **Arrange on ScreenPad** in the menu.

## Touch Bar

The strip can hold the real Touch Bar of macOS. On the left are buttons of the app in front, if it offers any. On the right is the Control Strip, the same in every app. While something plays, macOS adds a button there for the player.

By default, the Control Strip has brightness, volume, and mute, which the laptop's keys already do. These commands put media keys and Mission Control there instead:

```sh
defaults write com.apple.controlstrip MiniCustomized -array com.apple.system.media-prev com.apple.system.media-play-pause com.apple.system.media-next com.apple.system.mission-control
killall ControlStrip
```

To go back, run `defaults delete com.apple.controlstrip MiniCustomized` and `killall ControlStrip`.

## Fans

Choose Quiet, Standard, Performance, Full speed, or Custom. For Custom, drag the points of the curve in **Fans** or in Fan Control. The fan controller follows the curve by itself, so cooling goes on if the app quits. After a restart the curve returns once one of the apps runs.

## Other tools

- **Task Groups** opens up to eight apps in saved places.
- **Quick Keys** presses menu commands of the app in front. It only knows English menus.
- **Reader** shows one text file across both screens.
- **Scratchpad** is a page to draw on. Closing it erases the drawing.
- If [HelloID](https://github.com/magnaprog/HelloID) is on, the app starts it on the lock screen after the screens wake.

## Limits

- Dialogs and minimized, hidden, or full-screen windows are never moved, and neither are windows on other monitors.
- The Touch Bar uses private functions of macOS and can stop working after an update.
- The original UX582 build was tested on macOS 13.7.8 and 26.7.5 on one laptop.

## License and disclaimer

Copyright (c) 2026 Kevin Lee.

[GNU GPL v3](LICENSE), without any warranty. You use it at your own risk. This is an independent project, which ASUS and Apple did not make or approve.
