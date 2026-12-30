# Changelog

Written by hand for people using Oops, not from commits: list what someone would notice, in plain words. Settings → General → Changelog shows this file, and the same section becomes an update's release notes.

Each `## ` heading is a release, newest first, version only (no dates). Under it comes a one-line summary of what the release brings, then `### ` groups in this order, each only when it has entries: Added (new features and settings), Changed (something that works differently), Removed, Fixed (something that was broken), Polish (looks, motion and wording), Security. Each `- ` line is an entry; **bold** and `code` render. A change goes under `## X.Y.Z (unreleased)`; rename it `## X.Y.Z` before building the release. `script/test_release_changelog.py` checks this shape.

## 0.4.1 (unreleased)

Show an agent what you mean by recording your screen as you talk, and a Fix in Word now undoes in one step.

### Added

- **Show** records a display while you talk and point, then copies a few sentences you can paste to a coding agent on your Mac. The agent finds your words, a picture of each moment you marked with ⌥S, and the video. Everything stays on your Mac, and the words are written by a speech model on it. Show is off until you record a shortcut for it in Settings → Show.
- Settings → Show → **Walkthroughs** lists what you recorded, to copy again, keep, export or delete, and sets how long videos and the rest are kept.
- Run a saved **Action** with the installed **Codex CLI**. ChatGPT sign-in requires Plus or Pro. Oops starts Codex only for the action and does not keep a Codex process running in the background. If it stops, Oops reports where the action failed without showing draft or account details.
- A **Dictation log** in Settings → General → Debug tools keeps each dictation on this Mac: its audio as the speech model heard it, the model's transcript and the text Oops wrote. It has its own switch, separate from the debug log, and is off until you turn it on. Nothing leaves your Mac.

### Fixed

- In Word, one ⌘Z now undoes a whole Fix, however many words it changed, and the words between the fixes keep their fonts, colours, highlights and heading styles.

## 0.4.0

Oops comes to Microsoft Office, and Fix keeps up with a draft you're still writing.

### Added

- Keep writing after a Fix. For five minutes, Fix can recognize an unchanged beginning in the same editor and send just the new text, including the last sentence if you were still writing it. Press Fix again immediately to undo the latest correction.
- Oops now works in Microsoft Office: Fix, Dictate and Actions in a Word document, PowerPoint's speaker notes and an Excel cell you're editing. In a PowerPoint text box and in Excel's formula bar, select the text first.

### Changed

- Stats now count Dictate and Actions as well as Fix. Settings → General shows mistakes fixed, words dictated and actions run, and the Stats page has a card for each feature, the models and apps you use them with, and when in the week you use Oops. Dictations still in your history from before this update are counted too.

### Fixed

- In Firefox and Zen, Fix now refuses text you selected in a read-only field, as it does in other browsers, instead of sending it to the model.
- When an editor in Firefox or Zen won't let Oops check its selection, such as one inside a frame, Fix now says so instead of warning about a hidden empty line.

## 0.3.0

Actions arrives: a wheel of AI rewrites, right where you type.

### Added

- **Actions.** Press its shortcut where you're typing and a wheel opens. Point at an action with an arrow key and let go, and Oops runs it on your draft or selection and writes the result in its place. It starts with Polish, Translate, Shorten and Tone, or you can type your own instruction. Undo with the drop's undo button, Restore on the wheel, or Restore last action in the menu bar menu.
- Settings → Actions: edit your actions, add your own (up to eight), and choose what each runs with, a model or Claude Code as an agent that can search the web.
- Turn Actions on from the card under the menu bar eyes or in Settings → Actions. First-time setup offers it beside Fix and Dictate.
- A search field in Settings → Fix's model list.
- When a shortcut you record is already used by another app, Oops says so and lets you pick other keys or keep yours with Use anyway.
- The ⓘ beside Animation in Settings → Dictate previews the drop's animation without dictating.

### Changed

- Providers moved into Settings → General, grouped into accounts, agents on this Mac and APIs.
- Settings → Fix → Apps is now Settings → General → Turn off in apps, and covers the apps you dictate in too.
- Settings → General shows what each feature uses: Fix's model and effort, Dictate's speech model and language, or what's left to set up.
- When Oops is off in an app, the drop names it (Off in Notes) and its button turns Oops back on there. Dictate no longer listens in that app.
- Recent dictations show the app, how long ago, how long you spoke and the word count.
- Setup now shows Oops at work on a workday: Fix in a team chat, Dictate in meeting notes, Actions on an email reply.

### Fixed

- When another app shares your Dictate or Fix shortcut, letting go now ends a held dictation and the next press works.
- If nothing reaches Oops while you try Dictate during setup, it says so and lets you change the shortcut.

### Polish

- The drop's text is slightly larger, with more room after the eyes.

## 0.2.0

Dictate arrives: talk, and Oops writes what you said where you're typing.

### Added

- **Dictate.** Hold a shortcut and talk, and Oops writes what you said where you're typing. A quick tap keeps it listening until you tap again, and Escape cancels.
- Turn Dictate on from the card under the menu bar eyes or in Settings → Dictate. First-time setup now starts by choosing Fix, Dictate or both.
- Dictation runs on your Mac with a speech model you choose and download in Settings → Dictate, or online with your OpenAI API key. Oops asks for the microphone only once Dictate has a shortcut, and listens only while you dictate.
- Your words can show as you speak, in the drop or greyed out where they'll be written.
- Clean up is Off, Basic or AI. Basic tidies what you said on your Mac, instantly; AI also has a model rewrite it, and the drop tells you when that didn't work. After a dictation, the drop's Clean up with AI button, or its shortcut, cleans what you just wrote.
- Settings → Dictate has a vocabulary for names and terms, a speech model per keyboard language, a choice of microphone, and what your Mac's sound does while you dictate: nothing, mute, pause media or lower.
- A history of what you dictated, kept on this Mac without the audio, for 7 days unless you choose 1 day, 30 days or Off. Settings → Dictate → History lists it with search, and each dictation can be copied, inserted where you're typing or deleted. Recent dictations in the menu bar menu has the last five, with Paste last dictation.

### Changed

- Settings has a new layout. General opens with your shortcut and model at a glance, Fix has a tab of its own, and what was in About is now at the bottom of General. A waiting update shows as a button in the top-right corner.
- The menu bar menu is grouped by feature: Fix and Dictate each have a section once both are on, and turning Oops off in the app in front sits with Settings.
- The ⓘ beside a setting opens a short explanation with examples when you hover over it, click it or reach it with Tab, instead of a plain tooltip.
- In setup, skipping the Dictate shortcut leaves Dictate off and moves on without the spoken try. Turn it on later in Settings → General.

### Fixed

- In Settings → Providers, the filter above a long list of models now takes what you type; clicking it did nothing before, and Tab went to the page behind the list.
- A fix no longer pauses for a second when another app has left a modifier key marked as held.
- The welcome window no longer flashes its desktop of app windows, or a black frame, as it opens.
- In setup, the provider list no longer shows API provider alone while Oops looks for ChatGPT and Claude Code: it arrives last, under what was found.

### Polish

- The model filter in Settings → Providers is a glass search field with a clear button.
- Switching tabs in Settings is smoother: the page you leave no longer jumps or shrinks, the new page slides in from its side, and every page opens at its top.
- Opening a page inside a tab, such as Customize, About or a provider, and going back is cleaner, and each of these pages opens at its top.
- Checking for updates no longer makes the row jump, and a new version slides in.
- In setup, the hint on the Accessibility step moves the way you drag: Oops rises into the list from below.

## 0.1.4

Fixes keep your formatting, and setup is easier to use from the keyboard.

### Fixed

- Fixing a word inside or next to bold, italic or underlined text keeps that formatting as it was, instead of dropping it or spreading it onto the fix.
- In setup, Tab now shows where it is on Change shortcut, and opening or leaving the API setup from the keyboard keeps your place instead of jumping to Skip.

### Polish

- The API setup's fields are easier to read over the bright end of the wallpaper.

## 0.1.3

Oops installs cleanly from apps that open the disk image for you.

### Fixed

- Apps that install a downloaded disk image for you, rather than you dragging Oops to Applications, no longer refuse Oops.

## 0.1.2

No more login password prompts.

### Fixed

- Oops never asks for your login password. When it can't read a saved sign-in or API key, Settings asks you to sign in or enter the key again.

### Polish

- Settings → About shows the version without the build number.

## 0.1.1

Fixing with ChatGPT is stable again.

### Fixed

- Correcting with ChatGPT no longer makes Oops quit.

## 0.1.0

The first release: fix the draft you're typing, in any app, with one shortcut.

### Added

- Fix the draft you're typing in any app with one shortcut, chosen during setup: Slack, Teams, Notion, Mail, Notes, Obsidian, Claude, Safari, Chrome, Zen, Firefox and more. Only the mistakes change; mentions, links, code, images and formatting stay as they are.
- Use the ChatGPT or Claude subscription you already pay for, with no API key: sign in with ChatGPT or connect Claude Code. Any OpenAI-compatible API works too, including local servers, with a choice of model and reasoning effort.
- Press the shortcut again on the same draft within five minutes to restore your original text, and once more to reapply the fix.
- A small glass drop beside the text box shows progress and the number of fixes; the corrected words briefly light up in place. Sounds can be turned off in Settings → General.
- Right-to-left drafts, such as Arabic and Persian, are supported, including ones that mix in Latin names or links.
- When a draft can't be read, Oops says so and asks you to select the text. It stays out of password fields, password managers and terminals.
- Turn Oops off for any app from the menu bar or Settings → General → Apps.
- Updates are checked daily and installed from Settings → About.
