import AppKit

// Non-interactive containing app for Finder Sync. Launch Services registers it
// so that Finder uses its disk icon; DeskPilot remains the UI and settings host.
// Do not install a login item or keep another background process running.
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
