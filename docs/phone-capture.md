# Phone capture setup

One-time setup for SPEC 3.2 (D50). The phone posts each capture to an ntfy topic, and Dodo streams the topic and imports each message within a second or two.

## 1. The ntfy server

On the server, with `auth-default-access: deny-all`:

```sh
ntfy user add dodo-phone                      # any password, the token replaces it
ntfy user add dodo-mac
ntfy access dodo-phone dodo write-only
ntfy access dodo-mac dodo read-only
ntfy token add --label "iPhone Shortcut" dodo-phone
ntfy token add --label "Dodo.app" dodo-mac
```

Set `cache-duration` in `server.yml` to `720h`, so a Mac that sleeps for weeks still gets every capture. The default of 12 h loses them.

## 2. The Mac

Write the Mac's token to `~/.config/dodo/ntfy.json` with mode 600:

```json
{"url": "https://ntfy.rdcl.app", "topic": "dodo", "token": "tk_…"}
```

Dodo connects at launch. The footer reads "Phone capture is offline" when the stream is down.

## 3. The iOS Shortcut

Build it in Shortcuts on the Mac or the phone. It syncs to the other. On the Mac, this copies the phone's token, which is kept in the Keychain:

```sh
security find-generic-password -s dodo-ntfy-phone -w | pbcopy
```

Create a Shortcut named "Dodo" with these actions:

1. **Receive.** In the Shortcut's details, turn on Show in Share Sheet. The top block then reads "Receive Text and URLs from Share Sheet". Set "If there's no input" to Ask For Text.
2. **Text.** Put the Shortcut Input variable in its field. This turns a shared link into plain text.
3. **Get Contents of URL.** URL `https://ntfy.rdcl.app/`. Expand it and set:
   - Method: POST
   - Headers: `Authorization` = `Bearer ` followed by the pasted token
   - Request Body: JSON, with three Text fields:
     - `topic` = `dodo`
     - `message` = the Text variable from step 2
     - `title` = `dodo-` followed by the Current Date variable, with Date Format set to Custom and `yyyyMMdd-HHmmss-SSS`

Offline, step 3 stops the Shortcut with an error and the capture is lost. Pascal's Shortcut hands the text to a script in [Scriptable](https://scriptable.app) that keeps an outbox. It saves each capture under its title before sending, deletes it once ntfy's reply holds an `id`, and sends the rest on its next run. Dodo imports a title only once, so sending twice is safe.

Entry points (3.23):

- **Action Button.** Settings → Action Button → Shortcut → Dodo.
- **Widget.** Add a Shortcuts widget to the home or lock screen.
- **Share sheet.** A shared link arrives in Today with the page's title.
- **Waiting.** A line that starts with "Waiting:" becomes a waiting todo, due back in a week or on the date it names.
- **Siri.** "Hey Siri, Dodo".

Inline syntax works as on the Mac: `#buy milk`, `call Becky fri`. A multi-line capture arrives unparsed (3.25). ntfy takes up to 4,096 bytes per message. A longer capture fails the send.
