# MaveGram

[Русский](README.md) · **English**

An unofficial Telegram client for **OS X 10.8 Mountain Lion** and **10.9 Mavericks**.
Native Cocoa/Objective-C (ARC), built on the official [TDLib](https://github.com/tdlib/td) 1.8.72.

![Chat](docs/screenshots/en-chat.png)

![Group](docs/screenshots/en-group.png)

Screenshots were taken on OS X 10.9.5 in [demo mode](#demo-mode): all chats and people are made up.

**Status:** early version 0.1, tested mostly on 10.9.5 in a virtual machine.

## Features

- Sign in with phone number, code and cloud password (2FA), plus new account registration.
- Chat list with folders, archive, search, unread badges and typing status.
- Replies, @mentions, formatted text, photos, polls, files, forwarded messages, read receipts.
- Voice messages and audio play right in the chat (Opus); video messages can be recorded from the camera.
- Emoji and sticker panel. Static stickers are shown as images, animated ones as a still thumbnail.
- Five chat themes: Aqua, Graphite, Lime, Lavender, Paper.
- Notification Center, Dock badge, full screen, Retina, SOCKS5 / MTProto / HTTP proxies.
- English and Russian interface, chosen by the system language.

Not there yet: secret chats, calls, message editing, voice recording, sticker animation.

**Old certificates are not a problem.** Telegram's MTProto protocol does not use the system certificate store,
and all cryptography comes from OpenSSL built into `libtdjson.dylib`.

**Made for 1–2 GB of RAM:** images are decoded at display size, caches are limited, and only the open chat is kept in memory.

## Building (on Mavericks)

1. Install Xcode 5.1.1–6.2 or the Command Line Tools (`xcode-select --install`).
2. Install [MacPorts](https://www.macports.org/install.php), then:
   ```sh
   sudo port selfupdate
   sudo port install cmake clang-17 macports-libcxx
   ```
3. Get your own API keys at https://my.telegram.org → API development tools.
4. Build:
   ```sh
   ./scripts/build_tdlib.sh     # 30–90 minutes, needs about 3–4 GB of RAM per thread
   ./scripts/build_codecs.sh    # Opus and WebP
   make API_ID=12345 API_HASH=abcdef…
   make run                     # or: make dmg
   ```

Without keys in the build, the app asks for them on first launch. You can also open `MaveGram.xcodeproj` in Xcode,
or double-click `build.command` to be guided through the steps.

The build targets 10.8, but MacPorts' `libc++` built on 10.9 may need 10.9 symbols. If TDLib does not load on 10.8,
build it on 10.8 itself.

## Demo mode

`./scripts/demo/run_demo.sh` runs the built app with made-up chats: no account, no network.
Add `-AppleLanguages '(en)'` to force English.

## Translating

Strings live in `Resources/<language>.lproj/Localizable.strings`; the keys are the Russian texts from the code.
Copy `en.lproj` to add a language, then list the new folder in `Makefile` and `scripts/gen_xcodeproj.py`.

To run the installed app in English on a Russian system:

```sh
defaults write local.mavgram.client AppleLanguages '(en)'
```

## Third-party code

`vendor/` contains sources under their own licenses: TDLib (Boost 1.0), OpenSSL 1.1.1w (OpenSSL/SSLeay),
Opus and libwebp (BSD), and the Source Sans 3 font (SIL OFL 1.1).

MaveGram is not affiliated with Telegram; its name and icon are its own.
