<div align="center">

<img src="branding/logo-mark.svg" width="110" alt="Meltiew logo">

# Meltiew

**A cozy multiplayer sandbox: play, dress up your Melly, build your own worlds.**

[![Website](https://img.shields.io/badge/meltiew.narez.xyz-play-b79cff?style=for-the-badge&logo=googlechrome&logoColor=white)](https://meltiew.narez.xyz)
[![Telegram](https://img.shields.io/badge/Telegram-@meltiew-26a5e4?style=for-the-badge&logo=telegram&logoColor=white)](https://t.me/meltiew)
[![Download](https://img.shields.io/badge/Download-1.9.2-7ee0c3?style=for-the-badge&logo=godotengine&logoColor=white)](https://github.com/narezy/Meltiew/tree/download)

![Android](https://img.shields.io/badge/Android-3ddc84?logo=android&logoColor=white)
![Windows](https://img.shields.io/badge/Windows-0078d4?logo=windows&logoColor=white)
![Linux](https://img.shields.io/badge/Linux-333?logo=linux&logoColor=white)
![Godot 4.7](https://img.shields.io/badge/Godot-4.7-478cbf?logo=godotengine&logoColor=white)
![Node.js](https://img.shields.io/badge/Node.js-24-5fa04e?logo=nodedotjs&logoColor=white)
![Luau](https://img.shields.io/badge/scripts-Luau-00a2ff)

<img src="docs/screenshots/playground.jpg" width="820" alt="The playground">

</div>

## Get it

| | |
|---|---|
| **Android** | [meltiew.apk](https://github.com/narezy/Meltiew/raw/download/meltiew.apk) |
| **Windows** | [meltiew-windows.zip](https://github.com/narezy/Meltiew/raw/download/meltiew-windows.zip) |
| **Linux** | [meltiew-linux.zip](https://github.com/narezy/Meltiew/raw/download/meltiew-linux.zip) |
| **Browser** | profiles, places, shop and more on [meltiew.narez.xyz](https://meltiew.narez.xyz) |

News, sneak peeks and chatting live in [**@meltiew**](https://t.me/meltiew).

## Screenshots

<table>
  <tr>
    <td><img src="docs/screenshots/pond.jpg" alt="Duck pond"></td>
    <td><img src="docs/screenshots/shop.jpg" alt="Shop with try-on"></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/studio.jpg" alt="Studio"></td>
    <td><img src="docs/screenshots/animator.jpg" alt="Animator"></td>
  </tr>
</table>

<details>
<summary><b>More screenshots</b></summary>
<br>

| Avatar editor | Website |
|---|---|
| <img src="docs/screenshots/avatar.jpg" alt="Avatar editor"> | <img src="docs/screenshots/site-home.jpg" alt="Website home"> |
| **Profile on the web** | |
| <img src="docs/screenshots/site-profile.jpg" alt="Website profile"> | |

</details>

## What's inside

<details>
<summary><b>Play</b></summary>

- Multiplayer places, up to 10 players per server, friends join friends
- Chat with bubbles, emote wheel, sprint with stamina, climbing, seats
- Phone controls (joystick, touch camera, pinch zoom) and PC controls (WASD, mouse, shift lock on Ctrl)
- Badges you earn in places and show off on your profile

</details>

<details>
<summary><b>Melly & shop</b></summary>

- Paint every body part, pick a face, stack accessories
- Shop with try-on: use **pieces** (daily sign-in and creator rewards) or **orbs** (daily visits and quests)
- 3D avatar on your web profile

</details>

<details>
<summary><b>Studio</b></summary>

- Build places right in the app: parts, lighting, UI, sounds, seats, tools
- Script them in **Luau** with a Roblox-like API (Humanoid, Camera, DataStores, gamepasses, badges...)
- Animator with gizmos: click a body part, turn and move it, save, play it from scripts
- Publish in one click, then edit the page, covers and translations on the site

Docs: [meltiew.narez.xyz/docs/studio](https://meltiew.narez.xyz/docs/studio)

</details>

<details>
<summary><b>Social</b></summary>

- Friends, requests, direct messages, blocks, reports
- English and Russian everywhere
- Admin panel for moderators

</details>

## For developers

<details>
<summary><b>Repo layout</b></summary>

```
client/    Godot 4.7 app (Android, Windows, Linux)
server/    Node.js: REST API, WebSocket game servers, Luau VM, SQLite, website
deploy/    one-command VPS installer (systemd + nginx + Let's Encrypt)
tools/     generators for docs, accessories and runtime sync
branding/  logo and icon sources
```

</details>

<details>
<summary><b>Run the server</b></summary>

```bash
cd server && npm ci && npm start   # http://127.0.0.1:7350
npm test
```

Run `node tools/preview.mjs` from the checkout for seeded local website and Linux client previews with a fresh account and isolated data. Try the linked attachments on the cable in Preview Courtyard. The launcher prints the command for the latest available local 1.9.2 revision (r5, then r4, r3 or r2). Press Ctrl+C to stop the server. For just the native Home screen, run `node tools/preview.mjs --menu`: it starts the local server and opens the client with a disposable signed-in demo profile. Add `--lang=ru` to open in Russian. The demo has sample friends, communities, wardrobe and a mock wallet; nothing touches a real account. R4 adds an accessory sample outfit so the new 3D models are visible immediately in Avatar; it does not replace existing outfit IDs, faces, the base avatar, or uploaded clothing.

In r5, open the Pieces balance to see the daily grant and Meltiew+. Add `--plus-demo` to the website preview or to `--menu` to try an active Plus account in the disposable preview. Studio has sample place visit rewards for both a personal wallet and a community bank. Use `--check` to verify the preview stack without opening a window.

Pieces grant 2 on the first sign-in or game entry of the UTC day, or 12 with Meltiew+ (a same-day upgrade grants only the difference on the next entry). Existing balances and Orbs are unchanged. Studio creators can claim 1 Piece per 2 admitted visits, at most one per account and root place per UTC day; one leftover visit carries over. Community places pay their existing bank. Play scripts can check the server-set `Player.HasMeltiewPlus` boolean. Plus terms cost 100 RUB per month or 700 RUB per year, prepaid and renewed manually. [Payment configuration and verification](docs/meltiew-plus-payments.md) describes the default-off live checkout and locally emulated provider tests.

On a VPS (Ubuntu + nginx, as root). Running it again updates the code and keeps the database:

```bash
curl -fsSL https://raw.githubusercontent.com/narezy/Meltiew/main/deploy/install.sh | bash
```

Logs: `journalctl -u meltiew -f`

</details>

<details>
<summary><b>Build the app</b></summary>

Open `client/` in Godot 4.7.2. Point it at a local server with `-- --server=http://127.0.0.1:7350`.

```bash
# Android (needs Android SDK + JDK 17; the signing key stays outside the repo)
GODOT=godot KEYSTORE=/path/release.keystore KEYSTORE_PASS=... client/build_android.sh

# Desktop, from client/
godot --headless --export-release "Windows" export/windows/Meltiew.exe
godot --headless --export-release "Linux"   export/linux/Meltiew.x86_64
```

To edit a local `.melt` file in Studio without logging in, pass its absolute path after `--`. Use a copy when experimenting; **Save** (Ctrl+S) writes that file, and **Test** still runs the place locally. Publishing and remote assets are unavailable in this mode.

```bash
godot --path client -- --studio-local=/absolute/path/to/Copy.melt
```

For online release, publish matching builds and deploy the accompanying server together. The server rejects clients newer than `LATEST_CLIENT` and uses that version as its new minimum for multiplayer.

</details>

## Contributors

<a href="https://github.com/narezy"><img src="https://github.com/narezy.png" width="64" alt="narezy"></a>

**[@narezy](https://github.com/narezy)**: creator, ideas, design, testing, everything Meltiew

<div align="center">
<sub>Made with love and a lot of Mellies</sub>
</div>
