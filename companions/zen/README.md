# Oops Zen development companion

A browser-owned action or extension command can receive temporary `activeTab` permission. The native
Oops global shortcut cannot grant that permission. The extension inspects the active, focused
top-level field only. It accepts ordinary, visible text inputs and textareas, and otherwise
refuses or reports that it cannot verify the field. No host permissions or persistent content
scripts are requested.

This draft shows eligibility in a badge. It does not fix a draft, send its text anywhere, connect
to native messaging, or protect the existing Oops global Fix shortcut. Don't install it into a
daily browser profile as a workaround. Extension command binding is in the browser's extension
shortcut settings. No default chord is assigned.

## Native integration boundary

The prototype includes an unwired, cross-language verifier. Only after a positive browser check
can the script sign the exact page, field value and UTF-16 selection with a broker-issued challenge.
It returns a keyed digest, never the page or text. The Swift verifier permits one attempt within
two seconds and rejects changed text, URL or selection. Production requires secure random challenges
and a private, installed Native Messaging host with a fixed, signed extension ID and private
same-user IPC to the app. No webpage, external extension, URL handler or loopback endpoint can
be an authority for a grant.

The digest is necessary but does not prove that two different DOM controls with identical text and
selection are one control. Before enabling Fix, bind to a live browser-held document and
element grant and revalidate at handoff. A matching digest alone must not trigger the provider.
Reject unrecognized browser, tab/document changes, focus changes, stale and replayed attempts,
and the native-only Zen fallback. Review how the final edit is directed to that same DOM control.
Leave Actions, Dictate and other apps unchanged.

Run the pure-JavaScript tests with `node --test companions/zen/proof.test.cjs`.

## Before release

Test first in a disposable Zen profile on an isolated Mac. Check two positive cases (selected
text and caret in an editable textarea) and refusals for read-only, disabled, password, hidden,
frame or shadow-root targets. Use synthetic text and a stub provider. After adding native transport,
refusals must leave the field untouched and make zero stub calls. Try focus/navigation and replay
between the browser check and app capture. This development prototype has no release or installer.
