<p align="center"><a href="README.md">简体中文</a> | <strong>English</strong></p>

# JianTie（简贴）

A minimal clipboard-history tweak for Dopamine rootless jailbreaks, targeting iOS 16.0+ (iphoneos-arm64).
Text and links only, latest 50 entries, deduplicated to the top. No network, no sync, no images.

## Features (V0.2.7)

- **Two entry points**: a Control Center module, or a quick swipe up on the keyboard area while the keyboard is visible. Both open the same panel.
- **Tap to auto-type**: tapping an entry copies it and simulates Cmd+V into the focused text field; long-press copies only.
- **Swipe left**: Private / Pin / Delete. Pinned entries stay on top with a pin icon, survive "clear all", and are exempt from the 50-entry cap.
- **Private mask**: private entries show `>>> 已开启 私密保护 By Jiong <<<` with a purple lock icon to guard against shoulder-surfing; tap/long-press still use the real text. This is a mask, not encryption.
- **Paste-prompt auto-allow**: the iOS "allow paste" prompt triggered by JianTie's own clipboard reads is auto-approved (only its own, once); other apps' prompts are untouched.
- Copying images or other non-text content is ignored: not read, not recorded, no prompt.

## Safety boundaries

- Injects into SpringBoard only; never into other apps; modifies no system files.
- No icon-cache/LaunchServices rebuilds, no app-registration manipulation.
- No network requests at all. History lives only in `/var/mobile/Library/JianTie/history.json` (file mode 600, directory 700).
- Logs never contain clipboard content, only events and lengths.
- Uninstall removes all data; upgrading in place keeps history.

## Install

Download the `.deb` from [Releases](https://github.com/Jiong-Vip/Dopamine-JianTie/releases), install with Sileo or Filza, then respring.
Add the "简贴" module in Settings → Control Center.

Build it yourself: GitHub Actions (macos-15) builds automatically, or run `make package FINALPACKAGE=1` in a Theos rootless environment.

## Uninstall

Remove via Sileo; `/var/mobile/Library/JianTie` is deleted with it.

## Contact

Questions and feedback via the Telegram two-way bot: [@Drzo_Talk_Bot](https://t.me/Drzo_Talk_Bot)
(Messages are forwarded to me personally; never send passwords, tokens, or other secrets. Replies are best-effort.)

## Disclaimer

This project is not affiliated with Apple Inc. iPhone, iOS and related trademarks belong to Apple Inc.
This software uses private APIs and is for personal learning and research only. Jailbreaking and
installing tweaks are at your own risk; the author is not liable for any damage to your device,
data, or TrollStore/Dopamine environment.

## License

[MITNC-1.1](LICENSE) (MIT + No Capture License, source-available, not an OSI open-source license).

See [SPEC.md](SPEC.md) for design details.
