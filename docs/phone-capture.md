# Phone capture setup

One-time setup for SPEC 3.2. The phone saves each capture as a text file in the iCloud Drive folder `Dodo`. iCloud syncs it to the Mac. Dodo reads the folder every 5 minutes and when it becomes active, imports each file into the Inbox, and deletes it.

## 1. The folder

- Make a folder named exactly `Dodo` at the top of iCloud Drive.
- The Mac must be signed into the same iCloud account with iCloud Drive turned on.
- macOS may ask once whether Dodo can access files in iCloud Drive. Allow it.

Dodo stays quiet while the folder doesn't exist. It skips hidden files.

## 2. The iOS Shortcut

Create a Shortcut named "Dodo":

- In the Shortcut's details, turn on Show in Share Sheet. Its top block then reads "Receive Text and URLs from Share Sheet".
- In that block, set "If there's no input" to Ask For Text. A run from the Action Button, widget or Siri then prompts for the text.
- Add a Text action and put the Shortcut Input variable in its field. This turns a shared link into plain text, so Save File doesn't download the page.
- Add Save File. Its line reads "Save Text to Shortcuts". Tap the folder name and pick iCloud Drive › Dodo. Expand the action and turn off Ask Where to Save and Overwrite If File Exists.

Files arrive as `Text.txt`, `Text 2.txt` and so on. Names may repeat after Dodo deletes a file, which is fine.

iCloud Drive holds the file while the phone is offline and syncs it later (3.28). The file's creation date on the Mac becomes the todo's.

Entry points (3.23):

- **Action Button.** Settings → Action Button → Shortcut → Dodo.
- **Widget.** Add a Shortcuts widget to the home or lock screen.
- **Share sheet.** A shared link arrives as a `#read` todo with the page's title.
- **Siri.** "Hey Siri, Dodo".

Inline syntax works as on the Mac: `#buy milk`, `call Becky fri`. A multi-line capture arrives unparsed (3.25).
