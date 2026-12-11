# Phone capture setup

One-time setup for SPEC 3.2 (D50). The phone posts each capture to an ntfy topic, and Dodo streams the topic and imports each message within a second or two. The Shortcut first saves the capture as a file in the iCloud Drive folder `Dodo` and deletes it once ntfy accepts the message. A capture made offline stays in that folder, which Dodo reads every 5 minutes and when it becomes active.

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

Dodo connects at launch. The footer reads "Phone live" while the stream is up.

For the iCloud backup, the Mac must be signed into the same iCloud account with iCloud Drive on, and the folder `Dodo` must sit at the top of iCloud Drive. macOS may ask once whether Dodo can access files in iCloud Drive. Allow it.

## 3. The iOS Shortcut

Build it in Shortcuts on the Mac or the phone. It syncs to the other. On the Mac, this copies the phone's token, which is kept in the Keychain:

```sh
security find-generic-password -s dodo-ntfy-phone -w | pbcopy
```

Create a Shortcut named "Dodo" with these actions:

1. **Receive.** In the Shortcut's details, turn on Show in Share Sheet. The top block then reads "Receive Text and URLs from Share Sheet". Set "If there's no input" to Ask For Text.
2. **Text.** Put the Shortcut Input variable in its field. This turns a shared link into plain text.
3. **Set Name.** "Set name of Text to …". In the name field type `dodo-`, insert the Current Date variable, then type `.txt`. Tap Current Date, set Date Format to Custom and enter `yyyyMMdd-HHmmss-SSS`.
4. **Save File.** Save Renamed Item to iCloud Drive › Dodo. Expand the action and turn off Ask Where to Save and Overwrite If File Exists.
5. **Get Contents of URL.** URL `https://ntfy.rdcl.app/`. Expand it and set:
   - Method: POST
   - Headers: `Authorization` = `Bearer ` followed by the pasted token
   - Request Body: JSON, with three Text fields:
     - `topic` = `dodo`
     - `message` = the Text variable from step 2
     - `title` = Renamed Item, then tap it and pick Name
6. **Get Dictionary Value.** Get Value for `id` in Contents of URL.
7. **If.** If Dictionary Value has any value, then **Delete Files** with Saved File. Expand Delete Files and turn off Confirm Before Deleting. End If.

Offline, step 5 stops the Shortcut with an error. The file from step 4 stays in iCloud Drive and reaches the Mac when iCloud syncs it. A send that ntfy rejects returns no `id`, so the file stays too. The file name is the message title, so Dodo gives both the same id and imports the capture once.

Entry points (3.23):

- **Action Button.** Settings → Action Button → Shortcut → Dodo.
- **Widget.** Add a Shortcuts widget to the home or lock screen.
- **Share sheet.** A shared link arrives as a `#read` todo with the page's title.
- **Siri.** "Hey Siri, Dodo".

Inline syntax works as on the Mac: `#buy milk`, `call Becky fri`. A multi-line capture arrives unparsed (3.25). ntfy takes up to 4,096 bytes per message. A longer capture fails the send and travels through iCloud instead.
