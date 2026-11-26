# Phone capture setup

One-time setup for SPEC 3.2. The phone PUTs one text file per capture into a Storage Box folder over WebDAV. The app pulls the folder every 5 minutes and when it becomes active, imports each file into the Inbox, and deletes it.

## 1. Storage Box sub-account

- In Hetzner Robot, open the Storage Box and add a sub-account.
- Set its base directory to a new folder, such as `/al1-capture`.
- Turn on WebDAV, writes and external reachability. The phone and the Mac sit outside Hetzner's network, so without external reachability neither can connect. Leave Samba and SSH off.
- Note the sub-account's user (`uXXXXXX-subN`) and password.
- The WebDAV URL is `https://uXXXXXX-subN.your-storagebox.de/`.

## 2. The Mac

Store the password in the Keychain. The command prompts for it, so it never lands in shell history.

```bash
security add-generic-password -s al1-capture -a uXXXXXX-subN -w
```

Tell the app where to look:

```bash
doit capture config https://uXXXXXX-subN.your-storagebox.de/ uXXXXXX-subN
```

Check it:

```bash
doit capture pull
```

## 3. The iOS Shortcut

Create a Shortcut named "Do it" with these actions. Siri needs two words to recognize it:

| # | Action | Setting |
|---|---|---|
| 1 | If | Shortcut Input has any value |
| 2 | Set Variable | `Text` to Shortcut Input |
| 3 | Otherwise | |
| 4 | Ask for Input | Text, prompt "Do it" |
| 5 | Set Variable | `Text` to Provided Input |
| 6 | End If | |
| 7 | Copy to Clipboard | `Text`. A failed upload leaves the capture here (3.28) |
| 8 | Format Date | Current Date, ISO 8601, include time |
| 9 | Random Number | 100 to 999 |
| 10 | Get Contents of URL | see below |

Action 10:

- URL: `https://uXXXXXX-subN.your-storagebox.de/` + Formatted Date + `-` + Random Number + `.txt`
- Method: PUT
- Header `Authorization`: `Basic ` followed by the Base64 of `uXXXXXX-subN:password`. Make it once with Base64 Encode in a scratch Shortcut, then paste the result as text.
- Request Body: File, set to `Text`

The Shortcut holds the sub-account's password in that header. That's why the sub-account sees only its own folder.

The file name carries the capture time with its offset, such as `2026-11-24T08:31:05-08:00-417.txt`. The app uses it as the todo's creation time, so ages count from the capture.

Entry points (3.23):

- **Action Button.** Settings → Action Button → Shortcut → Do it.
- **Widget.** Add a Shortcuts widget to the home or lock screen.
- **Share sheet.** In the Shortcut's details, turn on Show in Share Sheet and accept Text and URLs. A shared link arrives as a `#read` todo with the page's title.
- **Siri.** "Hey Siri, do it".

Inline syntax works as on the Mac: `#buy milk`, `call Becky fri`.
