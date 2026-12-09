# Mail Maid

A little housekeeping for Apple Mail. A lightweight native Mac app with a menu bar shortcut for scheduled, deterministic mail lifecycle management. Forked from [Mail Cleanup](https://github.com/jtannahill/mail-cleanup); original MIT license and attribution retained.

**Move only. Always reversible.** Mail Maid never deletes a message, empties Trash or Junk, uses Accessibility, or activates Mail. Any message-purge policy belongs to Apple Mail, not Mail Maid.

## Development preview (0.1)

- Open the main window to load existing native Mail rules without modifying them. Click the envelope in the menu bar to reopen it.
- Select a rule to preview it automatically, with a count, destination and optional sample subjects.
- Initial supported rule: exactly one **Date Received is greater than N days** condition and exactly one **Move Message** action into a unique top-level On My Mac mailbox.
- Explicitly confirm a manual move or allow one scheduled rule to run hourly, every six hours, daily or weekly. No schedule enabled by default.
- The app sleeps between scheduled runs; if Mail is closed the run is skipped. The schedule only operates while Mail Maid is running. No login agent is installed.
- Changed/unsupported rules, ambiguous destinations, or more than 100 matches fail closed. Scheduled failures pause the schedule. Confirm a fresh preview to re-enable it. No forwarding, replies, scripts, flagging, or deletion.
- Existing native rule enabled state is independent of the schedule.

For initial verification, create a dedicated test mailbox and a disposable native rule, preview and check every matching message yourself before choosing Move. Do not enable scheduled moves until the manual test works as expected. This is a development preview, not a production mail management release. Local mailbox moves may copy mail off its server; use test messages first. Mail Maid does not provide an undo operation; recover by moving messages back in Mail.

## Install on macOS 13+

Download the preview app ZIP from a successful GitHub Actions run, extract, and move Mail Maid.app to Applications. This development build is ad-hoc signed, not notarized. Do not bypass operating-system security warnings; use the local source build instead if macOS won't open it.

Alternatively, with Xcode Command Line Tools installed, run `./install.sh`. This builds and installs to ~/Applications without launching it or enabling any schedule. It refuses to replace an existing installation.

Open Mail Maid. The main window opens automatically; rules appear in the left sidebar and choosing a rule previews it on the right. Close the window to keep Mail Maid running quietly, and click the menu bar envelope to reopen it. Choose a frequency and **Enable schedule**, or **Move now…** for a manual move. Both require confirmation. macOS may request Automation access to Mail. No Accessibility permission is needed. Choose **Pause** to stop the schedule, or quit Mail Maid.

Activity log: ~/Library/Logs/Mail Maid.log. Rule definitions and sample subjects stay local; no cloud access. A local log records run results and errors.

## Development

`swift test` tests the persisted schedule model. `./build-app.sh` builds the app and compiles the AppleScript on macOS. Live Mail behavior requires testing on an actual Mac with a disposable mailbox.

See [build direction](docs/BUILD-DIRECTION.md). MIT license; see LICENSE.
