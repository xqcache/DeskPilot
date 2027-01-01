# DeskPilot

**English** · [简体中文](README.zh-CN.md)

**DeskPilot is a native macOS menu bar utility.** Click the **D** to pin a window, adjust a display, check Bluetooth batteries, or find the processes using your CPU, GPU, memory and network. Drag the controls you use most to the top of the panel.

[![macOS build and tests](https://github.com/xqcache/DeskPilot/actions/workflows/macos.yml/badge.svg)](https://github.com/xqcache/DeskPilot/actions/workflows/macos.yml) · [MIT license](LICENSE) · [Screenshot gallery](Media/Native-0.7.0/en/README.md)

**[Download the latest release](https://github.com/xqcache/DeskPilot/releases/latest)** · macOS 14+ · Apple silicon and Intel

<p align="center">
  <a href="Media/Native-0.7.0/en/menu-bar-and-cpu-details-dark.webp"><img src="Media/Native-0.7.0/en/menu-bar-and-cpu-details-dark.webp" width="753" alt="DeskPilot quick panel and CPU details"></a>
</p>

## Features

| Module | What you can do |
| --- | --- |
| Mouse | Set up buttons, eight-direction gestures, smooth scrolling and scroll-to-zoom per mouse model and app. Check Bluetooth mouse batteries. |
| Finder | Copy paths, create files, open folders in Terminal or VS Code, group custom actions and change default apps by file extension. |
| Shortcuts | Launch apps, run shell commands or AppleScript, and trigger built-in actions from global shortcuts. |
| Quick Panel | Rearrange modules below four gauges and eight toggles. Choose which Bluetooth devices appear in the panel and menu bar. |
| Menu Bar | View 60-second trends, process rankings, system power, drive temperatures and SMART health. |
| Energy | Track usage locally and estimate costs with a flat rate or peak and off-peak pricing. |
| Window Pinning | Keep a live mirror above other windows, move and resize it, adjust opacity or let clicks pass through. Supports orientation changes in iPhone Mirroring. |
| Displays | Use software dimming or adjust hardware brightness and volume on compatible DDC/CI displays. |
| Xiaomi Remote | Map RC001 and RC003 buttons, reconnect automatically and use the remote as a push-to-talk microphone. |

The [Magic Lamp animation](FEATURES.md) expands the main card from the menu bar and slides details out from the selected gauge. Both cards return along their original paths when dismissed.

## Screenshots

| Reorder modules | GPU usage by process | Internal and external drives |
| --- | --- | --- |
| [![Reorder modules](Media/Native-0.7.0/en/thumbs/reorder-modules-dark.webp)](Media/Native-0.7.0/en/reorder-modules-dark.webp) | [![GPU cores, temperature and processes](Media/Native-0.7.0/en/thumbs/gpu-cores-and-processes.webp)](Media/Native-0.7.0/en/gpu-cores-and-processes.webp) | [![Drive temperature and health](Media/Native-0.7.0/en/thumbs/storage-and-drives-dark.webp)](Media/Native-0.7.0/en/storage-and-drives-dark.webp) |

| Mouse gestures | Finder context menus |
| --- | --- |
| [![Gestures](Media/Native-0.7.0/en/thumbs/gestures-dark.webp)](Media/Native-0.7.0/en/gestures-dark.webp) | [![Finder](Media/Native-0.7.0/en/thumbs/finder.webp)](Media/Native-0.7.0/en/finder.webp) |

| Energy usage | Voice input |
| --- | --- |
| [![Energy history](Media/Native-0.7.0/en/thumbs/energy-history.webp)](Media/Native-0.7.0/en/energy-history.webp) | [![Remote dictation](Media/Native-0.7.0/en/thumbs/voice-input-dark.webp)](Media/Native-0.7.0/en/voice-input-dark.webp) |

[Browse all 55 screens in light and dark mode](Media/Native-0.7.0/en/README.md). Screenshots use demo data.

## Change the language

Go to **General → Language** and choose **System Default**, **简体中文** or **English**. By default, DeskPilot uses the first Chinese or English entry in the macOS preferred languages list. Chinese uses Simplified Chinese. If neither is listed, DeskPilot uses English.

Settings and the quick panel follow your selection. Reopen the Finder context menu to see updated built-in labels. Custom names, scripts and paths stay as you entered them. macOS may still display system dialogs, file types and app names in its own language.

[![General settings and language picker](Media/Native-0.7.0/en/thumbs/language-and-appearance.webp)](Media/Native-0.7.0/en/language-and-appearance.webp)

## Get started

1. Download the universal DMG from [GitHub Releases](https://github.com/xqcache/DeskPilot/releases/latest). Drag DeskPilot to Applications.
2. Launch DeskPilot and open **Permissions**. Grant only the access needed for the features you use. Enable the Finder extension for context menus.
3. Click the **D** in the menu bar to open the quick panel. The default shortcuts are ⌃⌥⌘T for Terminal and ⌃⌘E for Finder.
4. In **Mouse**, choose a mouse model and an app. You can pick DeskPilot itself from **Running Apps**. Settings you leave unchanged inherit their parent values.
5. Hold the middle or side button and move to perform a gesture. Release to run it or press Esc to cancel. The default emergency pause shortcut is ⌃⌥⌘Esc.

GitHub Actions builds are ad hoc signed and have not been notarized by Apple. macOS may prevent them from opening. Check the SHA-256 checksum published with each release.

### Create files in Finder

Finder context menus also follow mounted external volumes. Connecting, ejecting or renaming a visible volume refreshes the monitored roots automatically. File operations still require the usual macOS permissions. Monitored drives use a separate neutral drive icon from the embedded Finder extension host, without altering the DeskPilot app icon. Existing installations may need to enable the new Finder extension once in System Settings.

Under **Finder → Context Menu → Create File**, choose **Add File Type**. The available formats are TXT, Markdown, DOCX, JSON, HTML, Swift, Python and Shell. The folder icon adapts to Finder’s appearance and selection, and each format has a color icon. Choose **By File Type** to restore an icon you customized.

If some folders fail during a batch, Finder shows the files it created. Choose **Retry Failed Folders Only** after fixing the folder permissions or reconnecting the drive. Existing files stay in place.

### Copy paths in Finder

Right-click an empty area to copy the current folder path, or right-click one or more items and choose **Copy Path**. All four menu contexts are enabled by default; saved preferences are preserved. Each full path goes on its own line. Paths with spaces are quoted, for example `"/Users/demo/My Files/Guide.md"`. You can rename the action, change where it appears or disable it. To add it back, choose **Add Menu Item → Action Type → Copy Path**.

### Customize the quick panel

**Follow App** uses the foreground app from before you opened the panel. If DeskPilot settings are in front or you open the panel from settings, it targets DeskPilot. Click the app name to lock the target to another running app.

**General → Appearance** controls the settings window, quick panel and details. The **Dark Mode** toggle in the panel affects only the current session.

Choose **Reorder** to drag modules or move them with the arrows. Drag the **More Controls** divider to decide which modules start collapsed. Click **Done** to save. The gauges and top switches stay in place.

Choose **Pick Window**, then click the window you want to pin. The red and yellow buttons close and minimize the original window. Click the pin to unpin without closing.

In **Bluetooth → Select Devices**, select devices that report battery levels. New devices appear only in the panel by default. Use **Menu Bar → Bluetooth Batteries** to choose where each one appears.

### Pause and back up DeskPilot

- **Overview → Pause All** suspends input handling, Finder actions and sampling for this session. **Resume All** applies your current settings. Quitting while paused preserves your module switches.
- **General → Backup** includes shortcut and Finder rules, module preferences, language, panel order and custom file extensions. Usage history stays on this Mac. If a script or working directory is offline, review the disabled rules before restoring. Re-enable them after checking their paths.
- If DeskPilot cannot read a configuration, it protects the affected data against ordinary saves. Restore a trusted backup in **General**. Recovery copies of damaged originals are stored in `~/Library/Application Support/DeskPilot/Recovery/`.

### Identify resource usage

Click the CPU or GPU gauge to see current, average and peak temperatures and core counts. Switch between usage and temperature while keeping the process list visible. The current temperature averages available sensors. The 60-second maximum is the hottest individual reading. With multiple GPUs, the core count comes from the busiest GPU when available. DeskPilot retries temporary sensor failures automatically.

GPU process estimates use driver-reported GPU time. The list shows five processes and expands to ten. Parallel workloads can make the sum differ from total GPU utilization.

Open **Disk → Select Drives** to see temperature, space and SMART health. The disk gauge shows the hottest selected drive. Use **Menu Bar → Drive Temperature** for individual menu bar items. Drives refresh every 30 seconds while the Mac is awake. Install smartmontools with `brew install smartmontools` for temperature and health. Some USB bridges do not pass these readings through.

Click network speed to see which processes are uploading or downloading. Proxy and VPN forwarding are shown separately when identifiable. If connection details time out or active processes have no usable connection rows, the panel switches to external traffic totals and local proxy traffic may appear under the proxy process. GPU and network rankings sample only while their details are open. Recent results can be reused for five seconds within a panel session and are cleared when it closes.

### Dictate with a Xiaomi remote

Pair the remote in macOS Bluetooth settings, then connect it under **Remote → Devices**. In **Voice Input**, choose a virtual microphone and a push-to-talk key (fn by default). Select the same microphone and key in a compatible input method such as WeType. DeskPilot decodes and routes audio locally without saving recordings. The selected input method handles transcription.

If needed, install `Optional/DeskPilotMic.pkg` from the DMG. Installation requires administrator approval and a restart. The uninstaller is `Optional/Uninstall-DeskPilotMic.pkg`. These packages are not notarized. Other remote models and firmware versions may behave differently.

Go to [**Remote → Usage**](Media/Native-0.7.0/en/remote-usage.webp) and turn on **Record remote usage** to count button presses and audio duration. It is off by default. Turning it off keeps existing history. Delayed shortcuts are canceled if the original app or window loses focus.

## Build from source

Requires macOS 14+, Swift 5.10+, the macOS SDK, CMake 3.24+ and Ninja. For the first Release build, install Xcode’s Metal toolchain with `xcodebuild -downloadComponent MetalToolchain`. The build can reuse the verified shader cache in `build/metal/` if the source and deployment target match. Release packaging stops if the shader is unavailable.

```sh
git clone https://github.com/xqcache/DeskPilot.git
cd DeskPilot
brew install cmake ninja

# First local build only. Skip if signing is already configured.
./configure-signing.sh

cmake --preset release
cmake --build --preset release
cmake --build --preset release --target check
cmake --build --preset release --target dmg
```

Build products are in `build/release/`. Use the `debug` preset for development or `./build.sh` to build just the app. Keep local signing keys and P12 backups private.

To include the five interactive checks, run `DESKPILOT_WINDOW_TEST=1 cmake --build --preset release --target check` on a Mac with a graphical login and Metal. The tests verify the Magic Lamp shapes halfway through both animations. Release CI reports these checks separately. In automatic mode, GitHub-hosted Intel VMs skip them because their virtual GPU cannot load the Metal shader. Strict mode still requires all five checks to pass. Release notes come from the matching file in [ReleaseNotes](ReleaseNotes/) and are checked against the app and driver versions before packaging.

## Privacy and licensing

Energy, mouse and remote usage history are opt-in and stored locally. Window Pinning displays live content without recording video. Run scripts and restore backups only from sources you trust.

DeskPilot’s original code is released under the [MIT license](LICENSE). See the [acknowledgments](Resources/Notices/Sources.txt), [MonitorControl license](Resources/Notices/MonitorControl.txt) and [ScrollToZoom license](Resources/Notices/ScrollToZoom.txt) for third-party material. Icons and trademarks belong to their respective owners.
