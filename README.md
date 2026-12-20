<p align="center">
  <img src="Resources/Showcase/icon.png" width="116" height="116" alt="Four colored ribbons merge into one white band on a monitor.">
</p>

<h1 align="center">TintChord</h1>

<p align="center"><strong>Bring your Mac displays closer to the same color.</strong></p>

<p align="center">
  <a href="https://github.com/itrimble/tintchord/releases/download/v1.0.0/TintChord-1.0.0.dmg"><strong>Download for Mac</strong></a> ·
  <a href="https://apps.remnantsecurity.com/tintchord/">Product page</a> ·
  <a href="#make-your-first-match">First match</a> ·
  <a href="#build-on-a-mac">Build from source</a> ·
  <a href="https://github.com/itrimble/tintchord/issues/new/choose">Report a problem</a>
</p>

I had four monitors on my MacBook Pro. All four had a different opinion about gray.

TintChord puts the same test card on each display. Take one photo with your phone, choose the display you like and let the Mac suggest a starting point for the others. You get 30 seconds to compare the result. If you do nothing, the previous colors come back.

**Free for macOS 14 or later.** One signed, notarized download for Apple silicon and Intel Macs. Use two or more extended displays for a match. The built-in sample setup works on one screen. No account, subscription or companion phone app.

[Release notes and SHA-256 checksum](https://github.com/itrimble/tintchord/releases/tag/v1.0.0) · [Setup guide](https://apps.remnantsecurity.com/tintchord/guide/) · [Watch the 34-second tour](https://apps.remnantsecurity.com/tintchord/#tour)

<img src="Resources/Showcase/overview.webp" width="960" alt="TintChord showing a panorama across four sample monitors with different color casts.">

*The overview illustrates four sample screens before matching. I captured this window on December 19, 2026.*

## Make your first match

1. **Install.** Open the disk image from [Releases](https://github.com/itrimble/tintchord/releases) and drag TintChord to Applications. Open it there. To explore without changing your screens, choose **Try sample setup**.
2. **Choose a reference.** Start with similar physical brightness. Use extended SDR displays. Pause Night Shift, True Tone and other color utilities while comparing.
3. **Show cards.** Photograph the screens together with flash off. Keep the large gray patches in view. Lower exposure if they look white. Close any card to dismiss them all.
4. **Open the photo.** Drop a HEIC, JPEG or PNG up to 80 MB into the window. Each code identifies a screen letter. Check the markers and click a patch to correct one. Include the reference and at least one other screen. Unmarked displays stay unchanged.
5. **Calculate and preview.** Review the proposed changes, or go straight to **Fine-tune** to work by eye. Choose **Preview for 30s** and compare with **See original**. Choose **Keep match** to save, or **Undo** to go back.

<img src="Resources/Showcase/photo.webp" width="960" alt="Four generated cards with letter markers, sampled RGB values and the pointer magnifier.">

*TintChord found all four patches in this sample exercise. I captured the Photo view on December 19, 2026.*

## What changes on the Mac

TintChord reads the current color table for each target, applies bounded adjustments and checks the result. The reference stays unchanged. No monitor firmware, physical controls or installed ColorSync profiles are edited. The app only reduces channels. If a screen is too dim, use its physical brightness control.

<img src="Resources/Showcase/tune.webp" width="960" alt="Fine-tuning the sample wide monitor with red, green, blue, brightness and midtone sliders.">

*The proposed adjustment to sample screen B, before I started a preview on December 19, 2026.*

### Close the window and keep the match

The menu bar icon shows the current state. Click it to pause or resume a saved match, show the cards or return to a display. Right-click for a shortcut menu. Quitting restores the tables TintChord still controls. If macOS or another app changes a table, TintChord leaves that change alone.

<img src="Resources/Showcase/menubar.webp" width="326" alt="The menu bar panel with a saved sample match enabled, the reference and three adjusted screens.">

*The menu bar panel in the sample setup, captured December 19, 2026.*

**Open at login** and **Apply saved match automatically** are separate settings. Both start off. After keeping a match, enable both to restore it when you sign in with the same screens connected. Pausing turns off automatic application. Keeping another match replaces the saved one.

## Limits and privacy

A camera can help spot relative color casts. Viewing angles, reflections, camera processing and different color gamuts still matter. Use a colorimeter for color-critical work. Some HDR, mirrored and virtual displays do not expose independent color tables. Use the cards with the monitor’s buttons in that case.

The photo is processed in memory on your Mac. TintChord has no telemetry or upload service. It stores display identifiers and one saved match in your local Application Support folder, plus a temporary copy of color tables for recovery. To remove a match, open **Settings** and choose **Remove saved match**. If a display was unplugged during a preview, reconnect it and open TintChord to check for interrupted adjustments.

## Build on a Mac

Use Xcode with the macOS 14 SDK or newer and Swift 5.9 or newer. There are no third-party Swift package dependencies.

```sh
git clone https://github.com/itrimble/tintchord.git
cd tintchord
swift test --jobs 3
./script/build_and_run.sh --sample
```

To build both Mac architectures, run `UNIVERSAL=1 ./script/bundle.sh release`. The resulting `dist/TintChord.app` is ad hoc signed for local development. The distribution script requires a Developer ID Application identity, a Keychain profile for Apple notarization and dmgbuild 2.0.0.

**Help.** Press Command–1 for the overview, Command–2 for the photo, Command–3 for adjustments or Command–K to show and hide cards. The in-app guide explains the workflow. When filing an issue, leave out desk photos, serial numbers and private display identifiers.
