# Phone capture setup

One-time setup for SPEC 3.2. The phone adds each capture as a reminder on a Reminders list named `Dodo`. iCloud syncs it to the Mac. Dodo reads the list every 5 minutes, when it becomes active and when iCloud delivers new reminders, imports each open reminder into the Inbox, and deletes it.

## 1. The Reminders list

- In Reminders, add a list named exactly `Dodo` in the iCloud account, not On My Mac.
- The Mac must be signed into the same iCloud account with Reminders turned on.
- Dodo asks for Reminders access on its first pull. Grant full access. If you decline, turn it on later in System Settings → Privacy & Security → Reminders.

Dodo stays quiet while the list doesn't exist. It reads only open reminders, so one ticked off on the phone stays out of Dodo.

## 2. The iOS Shortcut

Create a Shortcut named "Dodo":

- In the Shortcut's details, turn on Show in Share Sheet. Its top block then reads "Receive Text and URLs from Share Sheet".
- In that block, set "If there's no input" to Ask For Text. A run from the Action Button, widget or Siri then prompts for the text.
- Add one action, Add New Reminder. Tap its title field and pick the Shortcut Input variable. Set the list to `Dodo`.

The title field must hold the Shortcut Input variable itself. Left empty, the action fails with "No title was provided".

Reminders holds the capture while the phone is offline and syncs it later (3.28). The reminder's creation time becomes the todo's, so ages count from the capture.

Entry points (3.23):

- **Action Button.** Settings → Action Button → Shortcut → Dodo.
- **Widget.** Add a Shortcuts widget to the home or lock screen.
- **Share sheet.** In the Shortcut's details, turn on Show in Share Sheet and accept Text and URLs. A shared link arrives as a `#read` todo with the page's title.
- **Siri.** "Hey Siri, Dodo", or without the Shortcut, "Hey Siri, add buy milk to my Dodo list".

Inline syntax works as on the Mac: `#buy milk`, `call Becky fri`. A reminder with notes arrives as a multi-line capture, unparsed (3.25).
