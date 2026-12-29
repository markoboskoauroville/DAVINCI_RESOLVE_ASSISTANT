# DaVinci Resolve Assistant (Mantra)

One Mac app for DaVinci Resolve: actions with PLAY, NEXT STEP, STOP and RESTART, page switching, HD/UHD, J K L from any
app, the import button and MultiCam keys. It carries the router through which other programs talk to Resolve one at a time.

- Download: https://github.com/markoboskoauroville/DAVINCI_RESOLVE_ASSISTANT/releases/latest (`app.zip`). The app finds
  new versions itself and asks before it updates.
- It starts at login and stays out of sight while Resolve is closed. A small part of it always runs and holds the Mackie (MCU) port over
  which Resolve takes track and bus faders: that port must be there before Resolve starts.
- With an OXI E16: knob 15 turns between CLIP LEVEL and TRACK LEVEL; knobs 1 to 14 set the clip levels or the track faders, a press is 0 dB.
- Needs macOS 14, DaVinci Resolve Studio and the Accessibility permission.
- Build: `./build.sh` (signs with "Mantra Apps", installs in /Applications); `NO_INSTALL=1 ./build.sh` only builds.

Until 25.12.2026 this repository was called DAVINCI_RESOLVE_ACTIONS.
