# Oops Zen development companion

A browser-owned action or extension command gets temporary `activeTab` permission. The native
Oops global shortcut cannot grant that permission. The development companion supports visible,
focused, top-level standard text inputs and textareas only. It refuses read-only, disabled,
sensitive, hidden, frame and shadow-root targets. It does not support contenteditable.

The extension keeps the exact element, text and selection in an isolated content-script port.
It sends only the selected text, or the whole field at a caret, to an allowlisted Gecko
Native Messaging helper. The helper uses only a local Unix socket in an owner-only directory.
Oops runs its configured Fix provider and reconciliation. Hosted providers still receive the
eligible draft through Oops, just as on its normal Fix path. The browser has no provider key,
external webpage messaging API or hosted endpoint. The socket is a deliberate same-user trust
boundary for this developer build, not a sandbox against another local process running as you.

Before applying a response, the browser checks the same attached element, focus, URL, selection
and unchanged draft again. It stops on observed input, focus or document changes. All refusals
before capture send no draft; focus changes after an eligible provider request prevent application
but cannot unsend the original request. Application uses the browser-native insert-text command. If the command is refused, there is no fallback write.

## Isolated developer setup only

Do not install in an everyday browser profile or launch this beside the everyday Oops instance.
Use a separate macOS QA account or VM with a disposable Zen profile and stub provider. Nothing
is installed automatically or available in a release build.

- Create a fresh private (mode 0700) temporary directory and choose a previously absent socket
  path below it. Keep the full path below 100 UTF-8 bytes.
- Launch a Debug Oops with `-ZenCompanionSocket <absolute-socket-path>` and the stub provider.
  In this launch only, the native Fix shortcut refuses in Zen; other apps and features are unchanged.
- Copy `native-host.py` to an isolated local directory, make it executable, and place a
  `zen-dev.json` beside it with `{"socket":"/absolute/path/to/bridge.sock"}`.
- Register a Gecko Native Messaging host named `dev.oops.zen_companion` in the isolated account's
  host manifest directory. Use type `stdio`, the absolute helper path and
  `allowed_extensions: ["zen-companion@oops.mrwn"]`. Confirm the manifest directory on the
  actual Zen build before testing; this draft does not install or overwrite any host manifest.
- Copy only manifest.json and the three JavaScript files into a clean directory, then load it as a
  temporary extension. Do not package the helper, tests, or socket config with the extension. Bind its extension command in browser
  extension shortcut settings; no default chord is assigned.

Run both Node suites with:

```sh
node --test companions/zen/proof.test.cjs companions/zen/companion.test.cjs
```

## Acceptance before considering a release

Check an editable textarea selection and caret, and refusals for read-only, disabled, password,
hidden, frame and shadow-root targets. Use synthetic text and a stub provider. Refusals must
leave the field untouched and make zero stub calls. Change focus, selection and draft during
a delayed stub response and check that nothing changes. Test Zen's actual socket connection,
browser action and shortcut, input handling and ordinary browser undo. The first candidate's direct DOM write failed the real Cmd-Z check. Retest whether the native
insert-text command restores the entire edit in one step.
No installation, release packaging, or real Zen check has been performed. A signed distribution
must provide Mozilla's data collection declaration for the actual provider routing.
