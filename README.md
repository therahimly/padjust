# Padjust

**Pull an app down on your trackpad to quit it.** The icon shakes, you let go, it turns to dust, and the app quits.

![Pulling an app icon down until it turns to dust](docs/demo.gif)

<sub>Recorded from the real app. The finger movement is simulated so that you can see it.</sub>

Padjust is a macOS menu bar app that turns the four edges of the MacBook trackpad into controls. The top edge switches and quits apps. The other three set volume, brightness and the keyboard backlight.

## Pull down to quit

**This is off by default.** Turn it on in Padjust → Settings → **Pull down to quit**. The app then lets you practice, and nothing closes while you do.

1. Slide one finger along the top edge of the trackpad. A row of your open apps appears.
2. Stop on the app you want to quit.
3. Pull your finger down, a little under half the height of the trackpad. The icon comes with it and starts to shake.
4. Let go. The icon turns to dust and the app is asked to quit.

Changed your mind? Move your finger back up, or let go before the icon shakes. The icon returns to the row and nothing quits.

Good to know:

- It is a normal quit, not a force quit. If an app has unsaved work and asks about it, Padjust brings that app to the front so you can answer. The dust plays either way.
- Finder and Padjust itself cannot be pulled out.
- With **Reduce Motion** on in macOS, the icon does not shake and there is no dust. The app still quits.

## Gestures

All gestures use one finger and start at the very edge of the trackpad.

| Edge | Gesture | What it does | Default |
| --- | --- | --- | --- |
| Top | Slide left or right, then lift | Switch to the chosen app | On |
| Top | Slide to an app, pull down, let go | Quit the chosen app | **Off** |
| Right | Slide up or down | Volume | On |
| Right | Double-tap | Mute or unmute | On |
| Left | Slide up or down | Display brightness | On |
| Bottom | Slide left or right | Keyboard backlight | On |

You can swap the left and right edges. Mute stays with the volume edge.

In Settings you can also change the edge width, sensitivity, haptic feedback and protection against accidental touches, turn the top and bottom edges off, and list apps in which the gestures should be off.

## Requirements

- macOS 13 or later
- A MacBook with its built-in trackpad. External trackpads, such as the Magic Trackpad, are ignored.
- A backlit keyboard for the bottom edge
- Apple silicon or Intel (the app is a universal binary)

So far Padjust has only been tested on an Apple silicon MacBook with macOS 26. Older versions and Intel Macs are built for but untested. Reports are welcome.

Brightness works on the built-in display only. Volume works when the current sound output lets macOS set its volume.

## Install

Paste this into Terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/therahimly/padjust/main/install.sh | bash
```

It downloads the latest release, checks it, puts Padjust in Applications and opens it. Run it again to update. It needs no password and changes no security settings. You can [read the script](install.sh) first.

**Padjust is not signed with an Apple Developer ID and is not notarized**, so Apple has not checked it. macOS shows its usual warning for apps downloaded in a browser, but not for files downloaded in Terminal. Install it only if you trust this repository, or [build it from source](#build-from-source).

### With Claude Code

Paste this prompt into [Claude Code](https://claude.com/claude-code) or another coding agent that can run commands on your Mac:

```text
Install Padjust on this Mac from https://github.com/therahimly/padjust

1. Check that this is a MacBook with macOS 13 or later. If not, stop and tell me.
2. Read install.sh in that repository. Tell me in a few sentences what it does and that the app is not notarized by Apple. Ask me before you run it.
3. After I agree, run:
   curl -fsSL https://raw.githubusercontent.com/therahimly/padjust/main/install.sh | bash
4. Check that Padjust.app is in Applications and is running.
5. Tell me how to turn on Settings > Pull down to quit, that Padjust opens at login unless I turn that off, and that the Accessibility permission is optional.

Do not use sudo, do not turn off Gatekeeper, and do not change any other settings.
```

If you would rather have it built from the source code, use this one:

```text
Clone https://github.com/therahimly/padjust and look through the source for anything that uses the network or saves what I do. Tell me what you find. If I agree, build it with bash build.sh (it needs Xcode 26 or later), copy Padjust.app to /Applications and open it. Do not use sudo.
```

### By hand

1. Download `Padjust.dmg` from the [latest release](https://github.com/therahimly/padjust/releases/latest).
2. Open it and drag **Padjust** to **Applications**.
3. Open Padjust. macOS blocks it the first time, so close the warning.
4. Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to the message about Padjust. Apple describes this [here](https://support.apple.com/en-us/102445).

### Good to know

On its first start, Padjust adds itself to your login items. You can turn that off in Settings → **Open at login**.

To remove it, turn off **Open at login**, quit Padjust from the menu bar, and move it to the Trash.

## Permissions

Padjust works without any special permission, including pull down to quit.

**Accessibility** is optional. Padjust uses it for two things:

- **Use Apple's panel**, a setting that presses the Mac's own volume and brightness keys so that macOS shows its own panel.
- Dropping the click that a double-tap on the volume edge would cause if you have "Tap to click" on.

After an update you may have to allow Accessibility again, because macOS treats each build without a Developer ID as a new app.

## Privacy

You can check all of this in the source:

- There is no networking code, no analytics and no account.
- Touch positions are read in memory to recognise the gestures. They are not saved.
- Your keystrokes are not read. Padjust only asks macOS how long ago a key was last pressed, so it can ignore your palm while you type.
- With Accessibility allowed, Padjust sees left mouse clicks so that it can drop the one described above. It does not record them.
- It reads the list of running apps, their names and icons, to show the row. At start it also looks at the order of the open windows, not at their titles or contents.
- Your settings are kept in the normal macOS preferences on your Mac.

## Private Apple frameworks

macOS has no public way to read raw trackpad touches or to set display and keyboard brightness. Padjust uses private Apple frameworks for that (MultitouchSupport, DisplayServices, CoreBrightness) and for parts of its look (SkyLight and a private glass style). A macOS update can break these.

## Build from source

You need Xcode 26 or later. There is no Xcode project and there are no other dependencies.

```bash
bash build.sh
open Padjust.app
```

`build.sh` makes a universal `Padjust.app` with an ad hoc signature. To run the gesture tests, which need no trackpad:

```bash
bash test.sh
```

To make the disk image:

```bash
mkdir -p dist
bash dmg.sh "$PWD/dist/Padjust.dmg"
```

## Languages

English, Arabic, Azerbaijani, Chinese (Simplified), Dutch, French, German, Italian, Japanese, Korean, Polish, Portuguese, Russian, Spanish, Turkish and Ukrainian.

## License

[MIT](LICENSE)

---

Padjust is an independent project and is not affiliated with Apple. MacBook, Magic Trackpad and macOS are trademarks of Apple Inc.
