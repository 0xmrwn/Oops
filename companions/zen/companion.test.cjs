const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");
const assert = require("node:assert/strict");
const { test } = require("node:test");
const load = name => fs.readFileSync(path.join(__dirname, name), "utf8");

function event() {
    const listeners = [];
    return {
        addListener(fn) { listeners.push(fn); },
        emit(...args) { return listeners.at(0)?.(...args); },
    };
}

async function scenario({ readonly = false, select = true, changeBeforeDispatch = false, changeBeforeApply = false, rejectInsert = false } = {}) {
    const onConnect = event(), onClick = event(), requests = [], writes = [];
    const browserWindow = new EventTarget();
    browserWindow.top = browserWindow;
    const doc = new EventTarget();
    class TextArea extends EventTarget {}
    const field = Object.assign(new TextArea(), {
        type: "textarea", value: "Hello teh world", name: "draft", isConnected: true, readOnly: readonly,
        selectionStart: 6, selectionEnd: select ? 9 : 6, selectionDirection: "backward",
        getRootNode: () => doc, getClientRects: () => [1],
        getBoundingClientRect: () => ({ left: 10, top: 10, right: 100, bottom: 40 }),
        matches: () => false, getAttribute: () => null,
        setSelectionRange(start, end, direction = "none") {
            this.selectionStart = start;
            this.selectionEnd = end;
            this.selectionDirection = direction;
        },
    });
    Object.assign(doc, {
        hasFocus: () => true, visibilityState: "visible", activeElement: field, elementFromPoint: () => field,
        execCommand(command, showUI, answer) {
            assert.equal(command, "insertText");
            assert.equal(showUI, false);
            if (rejectInsert) return false;
            writes.push(answer);
            field.value = field.value.slice(0, field.selectionStart) + answer + field.value.slice(field.selectionEnd);
            return true;
        },
    });
    const fromBackground = event(), fromContent = event(), disconnected = event(), otherDisconnected = event();
    const content = {
        name: "oops-zen-target", sender: { id: "unit-test-extension" },
        onDisconnect: otherDisconnected, onMessage: fromBackground,
        postMessage: value => queueMicrotask(() => fromContent.emit(value)),
    };
    const background = {
        onDisconnect: disconnected, onMessage: fromContent,
        postMessage: value => queueMicrotask(() => fromBackground.emit(value)),
        disconnect() { otherDisconnected.emit(); disconnected.emit(); },
    };
    let queries = 0;
    const browser = {
        runtime: {
            id: "unit-test-extension", onConnect,
            async sendNativeMessage(host, request) {
                requests.push({ host, source: request.source });
                if (changeBeforeApply) {
                    field.readOnly = true;
                }
                return { ok: true, text: request.source.replace("teh", "the") };
            },
        },
        scripting: { async executeScript() { return [{ frameId: 0 }]; } },
        tabs: {
            connect() { onConnect.emit(content); return background; },
            async query() {
                if (++queries === 1 && changeBeforeDispatch) field.readOnly = true;
                return [{ id: 8 }];
            },
        },
        action: { onClicked: onClick, async setBadgeText() {}, async setTitle() {} },
        commands: { onCommand: event() },
    };
    const context = vm.createContext({
        browser, window: browserWindow, document: doc, location: { href: "https://example.test/draft" },
        HTMLTextAreaElement: TextArea, HTMLInputElement: class {}, AbortController, Event, setTimeout, clearTimeout,
        innerWidth: 1000, innerHeight: 1000,
        getComputedStyle: () => ({ visibility: "visible", display: "block", opacity: "1" }),
    });
    for (const script of ["proof.js", "content.js", "background.js"]) vm.runInContext(load(script), context);
    await onClick.emit({ id: 8, active: true });
    return { requests, writes, value: field.value, selection: [field.selectionStart, field.selectionEnd, field.selectionDirection] };
}

test("selected text and caret use the local native host and apply to the original field", async () => {
    for (const select of [true, false]) {
        const { requests, writes, value } = await scenario({ select });
        assert.deepEqual(requests, [{ host: "dev.oops.zen_companion", source: select ? "teh" : "Hello teh world" }]);
        assert.equal(writes.length, 1);
        assert.equal(value, "Hello the world");
    }
});

test("read-only target and one changed during active-tab await never reach the host", async () => {
    for (const options of [{ readonly: true }, { changeBeforeDispatch: true }]) {
        const { requests, writes, value } = await scenario(options);
        assert.deepEqual(requests, []);
        assert.deepEqual(writes, []);
        assert.equal(value, "Hello teh world");
    }
});

test("a field changed during provider wait receives no edit", async () => {
    const { requests, writes, value } = await scenario({ changeBeforeApply: true });
    assert.equal(requests.length, 1);
    assert.deepEqual(writes, []);
    assert.equal(value, "Hello teh world");
});

test("browser refusal leaves the draft unchanged and restores the original caret without a fallback write", async () => {
    const { requests, writes, value, selection } = await scenario({ select: false, rejectInsert: true });
    assert.equal(requests.length, 1);
    assert.deepEqual(writes, []);
    assert.equal(value, "Hello teh world");
    assert.deepEqual(selection, [6, 6, "backward"]);
});
