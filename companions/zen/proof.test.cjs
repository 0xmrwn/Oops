const { createHmac } = require("node:crypto");
const { test } = require("node:test");
const assert = require("node:assert/strict");
const { focusedFieldProof } = require("./proof.js");

function fixture(overrides = {}, { focus = true, frame = false } = {}) {
    let reads = 0;
    class TextArea {}
    class Input extends TextArea {}
    globalThis.HTMLTextAreaElement = TextArea;
    globalThis.HTMLInputElement = Input;
    const field = Object.assign(new (overrides.tag === "input" ? Input : TextArea)(), {
        type: "text", name: "draft", isConnected: true, selectionStart: 2, selectionEnd: 4,
        getRootNode: () => document, getClientRects: () => [1],
        getBoundingClientRect: () => ({ left: 10, top: 10, right: 100, bottom: 40 }),
        matches: () => false, getAttribute: () => null,
        ...overrides,
    });
    // The test double separates type=password from a textarea.
    if (field instanceof Input) globalThis.HTMLTextAreaElement = class {};
    Object.defineProperty(field, "value", { get() { ++reads; return "é good 🐈"; } });
    globalThis.document = {
        hasFocus: () => focus, visibilityState: "visible", activeElement: field,
        elementFromPoint: () => field,
    };
    globalThis.window = frame ? { top: {} } : {};
    if (!frame) window.top = window;
    globalThis.getComputedStyle = () => ({ visibility: "visible", display: "block", opacity: "1" });
    globalThis.innerWidth = 1000;
    globalThis.innerHeight = 1000;
    globalThis.location = { href: "https://example.test/draft" };
    globalThis.isSecureContext = true;
    return { field, reads: () => reads };
}

test("editable selection and caret; preview does not read draft", async () => {
    const { field, reads } = fixture();
    assert.deepEqual(await focusedFieldProof(null), { status: "editable" });
    field.selectionEnd = field.selectionStart;
    assert.deepEqual(await focusedFieldProof(null), { status: "editable" });
    assert.equal(reads(), 0);
});

test("refuses read-only, disabled, sensitive, hidden and indeterminate targets without reading", async () => {
    for (const [field, settings] of [
        [{ readOnly: true }], [{ matches: () => true }], [{ tag: "input", type: "password" }],
        [{ name: "one-time-code" }], [{ hidden: true }], [{}, { focus: false }], [{}, { frame: true }],
    ]) {
        const { reads } = fixture(field, settings);
        assert.deepEqual(await focusedFieldProof("00".repeat(32)), { status: "unverified" });
        assert.equal(reads(), 0);
    }
});

test("sends a fixed keyed digest only and binds UTF-16 offsets", async () => {
    const challenge = "11".repeat(32);
    const { field } = fixture();
    const page = Buffer.from(location.href), draft = Buffer.from(field.value);
    const header = Buffer.alloc(16);
    [page.length, draft.length, 2, 4].forEach((word, i) => header.writeUInt32BE(word, 4 * i));
    const expected = createHmac("sha256", Buffer.from(challenge, "hex"))
        .update(header).update(page).update(draft).digest("hex");
    assert.deepEqual(await focusedFieldProof(challenge), { status: "editable", proof: expected });
    field.selectionEnd = 8;
    assert.notEqual((await focusedFieldProof(challenge)).proof, expected);
});

test("discards a proof if the field becomes read-only or loses focus while signing", async () => {
    const challenge = "11".repeat(32);
    let { field } = fixture();
    let pending = focusedFieldProof(challenge);
    field.readOnly = true;
    assert.deepEqual(await pending, { status: "unverified" });

    ({ field } = fixture());
    pending = focusedFieldProof(challenge);
    document.activeElement = null;
    assert.deepEqual(await pending, { status: "unverified" });
});
