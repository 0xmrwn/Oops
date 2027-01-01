# Oops

[![The Oops website fixing a draft in place, writing dictation into it, then shortening it with an action](docs/demo.gif)](https://0xmrwn.github.io/Oops/)

**[Website](https://0xmrwn.github.io/Oops/)** · **[Download for Mac](https://github.com/0xmrwn/Oops/releases/latest/download/Oops.dmg)**

A macOS menu-bar app that corrects text in the focused editor. Select a passage,
or leave the cursor in a draft, and press **⌃⌘W**. Oops asks your chosen model for
small corrections, checks the result, and applies the edits in place. It never
sends the message.

It also takes dictation: hold the Dictate shortcut, talk, and Oops writes what
you said where you're typing. Dictate is off until you give it a shortcut.

And it can show an agent what you mean: Show records a display while you talk and
point, then copies a few sentences that send a coding agent on your Mac to what
you said and showed. It is off until you give it a shortcut too.

Apple silicon, macOS 26 or later. Written in Swift, with SwiftUI and AppKit.

## How correction works

Oops reads the field through Accessibility. It uses the selection when there is
one, otherwise the whole draft. Editors expose text in different ways, so capture
can use a field's value, text markers, or a copy of the selected text.

The model returns a JSON object containing the corrected text. Oops compares it
with the draft and checks each edit before applying it. Code, URLs, mentions,
paths, line breaks and boundary whitespace are protected. The default prompt
preserves tone and language mixing; answers that rewrite or reply to the draft
are rejected. The correction instructions can be edited in Settings.

Before replacing text, Oops checks the field, draft, selection and clipboard
ownership. If the draft has changed or a replacement cannot be confirmed, Oops
refuses the edit or reports what it could apply. It does not retry an uncertain
paste blindly.

Press the shortcut again to restore an unchanged corrected draft. A third press
reapplies the cached fix without another model call. This works for five minutes
after a correction, restore or reapply. Typing in the field starts a new
correction instead. Copy-only editors cannot confirm the result, so they have no
restore or highlights.

Terminal apps, password managers and fields identified as sensitive are excluded.
Apps can also be disabled individually. Some editors hide active input-method
composition from Accessibility; finish composing before invoking Oops. See
[editor compatibility](docs/compatibility.md) for tested editors and known limitations.

## How dictation works

Dictate records while its shortcut is held, or between two taps; Escape cancels.
Speech is turned into text on the Mac by
[transcribe.cpp](https://github.com/handy-computer/transcribe.cpp), with a speech
model you choose and download in Settings → Dictate. No model ships with the app,
and each keeps its own license. With an OpenAI API key, transcription can go
through OpenAI instead.

The text is written at the caret through the same editor access as corrections.
Local rules can remove filler words and turn spoken formatting and symbols into
text. Clean up with AI sends the transcript, never the audio, to your chosen
provider.

## How Show works

Press the Show shortcut to record the display your pointer is on, and again to
stop. **⌥S** marks a moment: the agent gets a picture of it, a close-up around
the pointer and the place of your mark in what you said. **⌥⇧⌫** discards the
recording. Both work only while you record, and the menu bar has them too.

Once you stop, Oops writes a folder with the narrated video, the pictures, the
transcript and a README that ties them together, and copies a short text naming
that folder. Paste it to any agent that can read files on the Mac; nothing has to
be installed for it. An agent that can't play video reads the pictures and the
words. If you copied something else in the meantime, Oops leaves it alone and
offers a button instead.

The words come from a speech model on the Mac, even where Dictate uses OpenAI.
Without one, the walkthrough is still saved and says that its transcript is
missing. Settings → Show → Walkthroughs lists them, to copy again, keep, export or
delete.

## Providers

| Connection | Request path |
| --- | --- |
| ChatGPT | Browser sign-in; direct Responses API calls using the signed-in account. |
| Claude Code | The installed, signed-in `claude` CLI, with a fresh process per correction. |
| OpenAI API | Responses API with a project API key. Separate from ChatGPT sign-in. |
| Other APIs and local servers | OpenAI-compatible Chat Completions with strict JSON-schema output. |

Models are discovered from the provider. Remote API endpoints require HTTPS;
HTTP is accepted for loopback addresses. Local inference still needs a running
server and a model that supports the required response format.

Claude Code runs with tools, MCP, customizations and session persistence disabled.
Oops leaves its authentication to the CLI. ChatGPT tokens and saved API keys use
the macOS login Keychain.

## Data and permissions

Accessibility lets Oops read and edit the focused field when invoked. It does not
watch idle typing. A correction sends the captured selection or draft and the
correction instructions to the chosen provider. Requests go directly to that
provider, without an Oops server in between. The provider's own data policies
still apply.

Dictate needs the microphone. macOS asks for it only once Dictate has a
shortcut, so using Oops for corrections alone never shows the prompt. Oops
listens only while you dictate and does not keep that audio. With an OpenAI
model, the audio is sent to OpenAI for transcription. The dictation history
stores transcripts on the Mac, for 7 days by default, and can be turned off.
Choosing Pause media makes macOS ask whether Oops may control Music, Spotify or
VLC, which it pauses while you dictate.

Show needs Screen Recording and the microphone, and asks for them the first time
you use it. It records the whole display, including any notification or window
that appears on it, but not Oops's own capsule. Next to the picture and your
voice it saves where the pointer went and when you marked, not which apps were
open or what you typed. It won't start over a password manager or an app Oops is
turned off in. Oops sends none of it anywhere. What the agent you paste to does
with the files is up to that agent.

Walkthroughs are kept in `~/Library/Application Support/oops/Show/`, readable only
by your user account. Videos go after 1 day, and the pictures and words after 7,
or sooner if they take more than 2 GB together; Settings changes all three. One
you choose to keep stays until you delete it. An exported copy is yours, and Oops
never touches it.

Clipboard-based capture and replacement temporarily use the system clipboard.
Oops saves its contents first and restores them only while it still owns the
clipboard entry, so it does not overwrite something copied during a correction.
The original draft is kept in memory for recovery for five minutes.

Usage statistics stay on the Mac and contain counts, timing, app and model names,
not draft text. The diagnostic log is off by default. Enabling it in Settings
stores drafts, prompts and model responses locally under
`~/Library/Application Support/oops/Debug/`. Those files contain the text you
asked Oops to correct.

## Build

The build uses Xcode 27.2 (27B52), Swift 6.4, Python 3 and
[mise](https://mise.jdx.dev/). Tool versions are pinned in `mise.toml`.

From the checkout:

```sh
mise exec -- just setup
mise exec -- just run --build-only
```

The development bundle is `dist/oops.app`. `just run` builds, installs and launches
it from `~/Library/Application Support/oops/Development/oops.app`. Grant
Accessibility to that runtime copy. Development builds use ad-hoc signing unless
a local signing identity is configured; rebuilding with a different signing
identity can require granting permissions again.

| Command | Checks |
| --- | --- |
| `just check` | Hooks, build and tests selected from the uncommitted changes. |
| `just test` | All unit tests. |
| `just ci` | Hooks on all files, build, unit tests and release-tool tests. |
| `just e2e` | Local editor tests through the app with a stub provider. |

The e2e tests bring windows forward and type into them. Accessibility tests run
locally; hosted CI does not grant those permissions.

The web cases load editor bundles that aren't in Git: build them once with
`python3 fixtures/bakeoff/setup.py --vendor` (needs [Bun](https://bun.sh)).

Release builds are arm64. Sparkle uses a signed ZIP for updates; the DMG is for
installation. The development app has no update feed.

`just internal` tries `main` in daily use before a release: it replaces
`/Applications/Oops.app` with a Release build signed with your Developer ID
certificate, and publishes nothing. About shows its build number, such as
`0.4.1 (9.22)`, and the next public release still arrives as an update.
`just internal --rollback` puts the replaced app back.

## Source layout

- `Sources/Oops/`: app lifecycle, editor access, correction sessions, drop overlay,
  Settings and onboarding.
- `Sources/OopsCore/`: provider adapters, correction rules, text transactions and
  placement policies.
- `Sources/OopsEngine/`: the speech engine, over transcribe.cpp's framework.
- `Sources/OopsEval/`: the `oops-eval` command-line tool.
- `Tests/`: unit tests. `fixtures/`: editor labs, e2e scenarios and evaluation
  fixtures.

See the [evaluation CLI reference](docs/eval.md) to run correction cases through
the provider adapters.

## License

The code is [MIT-licensed](LICENSE). Copyright 2026 0xmrwn.

The ChatGPT marks are OpenAI brand assets, used under
[OpenAI's brand guidelines](https://openai.com/brand/). Other third-party code
and assets keep their own licenses; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Reports and suggestions

Bug reports and ideas go in issues. Oops does not accept external pull requests.
See [CONTRIBUTING.md](CONTRIBUTING.md). Report vulnerabilities privately through
GitHub, as described in [SECURITY.md](SECURITY.md).
