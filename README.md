# ScreenPad Workspace and Fan Control

**ScreenPad Workspace** is a macOS menu bar app for the two screens of the ASUS ZenBook Pro Duo 15 OLED UX582LR. It puts a tool bar on the ScreenPad, places windows in zones, swaps the windows of both screens, and sets the brightness and the fans. **Fan Control** is a smaller app with only the fans.

Brightness needs [PanelFirmware](https://github.com/magnaprog/PanelFirmware) and the fans need [FanControl](https://github.com/magnaprog/FanControl). Both are part of the [UX582 EFI](https://github.com/magnaprog/ASUS-ZenBook-Pro-Duo-15-OLED-UX582-Hackintosh). The rest works without it.

## Install

Download the installer from [Releases](https://github.com/magnaprog/ScreenPadWorkspace/releases) and open it. It is not signed with an Apple developer account, so macOS blocks it the first time. To allow it, choose **Open Anyway** in System Settings, Privacy & Security.

Both apps go to the Applications folder. If you built them yourself before, delete those copies in `~/Applications` first. To start one at login, add it in System Settings, General, Login Items. To remove one, quit and delete it.

## Build

`bash build.sh` builds both apps with Apple's command line tools (Swift 5.9 or later) and puts them into `~/Applications`. `bash package.sh` makes the installer.

## First start

1. Turn off mirroring, unplug other monitors, and put the ScreenPad below the main screen in System Settings, Displays.
2. Choose **Settings** in the app's menu, then **Identify displays**. Confirm that A is on the main screen and B on the ScreenPad.
3. Choose **Request Accessibility**. The app needs it to move the windows of other apps. macOS may ask again after a new build.

## The bar

It sits on any edge of the ScreenPad. Hold its icon for 1.5 seconds and drag it to another edge, or click the icon for its menu:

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
- When the lid closes, the app puts the laptop to sleep. On its own, macOS first waits 15 seconds, because the ScreenPad loses its signal with the lid. With another monitor connected, or while a program keeps the Mac awake, macOS decides.
- If [HelloID](https://github.com/magnaprog/HelloID) is on, the app starts it on the lock screen after the screens wake.

## Limits

- Dialogs and minimized, hidden, or full-screen windows are never moved, and neither are windows on other monitors.
- The Touch Bar uses private functions of macOS and can stop working after an update.
- Tested on macOS 13.7.8 and 26.7.5 on one laptop.

## License and disclaimer

Copyright (c) 2026 Kevin Lee.

[GNU GPL v3](LICENSE), without any warranty. You use it at your own risk. This is an independent project, which ASUS and Apple did not make or approve.
