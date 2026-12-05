// The port belongs to the extension's isolated world, not to the page. Its closure keeps the exact field alive.
if (!globalThis.oopsZenTargetInstalled) {
    globalThis.oopsZenTargetInstalled = true;
    browser.runtime.onConnect.addListener(port => {
        if (port.name !== "oops-zen-target" || port.sender?.id !== browser.runtime.id) return;
        let target = null;
        const lifetime = new AbortController();
        const stop = () => lifetime.abort();
        const matches = t => !lifetime.signal.aborted && document.activeElement === t.field &&
            t.field.value === t.value && t.field.selectionStart === t.start &&
            t.field.selectionEnd === t.end && location.href === t.href;
        port.onDisconnect.addListener(stop);

        port.onMessage.addListener(async message => {
            if (message?.type === "capture" && !target) {
                const field = document.activeElement;
                if ((await focusedFieldProof(null)).status !== "editable" || document.activeElement !== field) {
                    port.postMessage({ type: "refused" });
                    return;
                }
                const value = field.value, start = field.selectionStart, end = field.selectionEnd;
                if (!Number.isInteger(start) || !Number.isInteger(end) || start < 0 || end < start || end > value.length) {
                    port.postMessage({ type: "refused" });
                    return;
                }
                const from = start === end ? 0 : start, to = start === end ? value.length : end;
                const source = value.slice(from, to);
                if (!source.trim() || source.length > 20000) {
                    port.postMessage({ type: "refused" });
                    return;
                }
                target = { field, value, start, end, from, to, source, href: location.href };
                const options = { signal: lifetime.signal, capture: true };
                field.addEventListener("focusout", stop, options);
                field.addEventListener("beforeinput", stop, options);
                field.addEventListener("input", stop, options);
                field.addEventListener("select", stop, options);
                window.addEventListener("blur", stop, options);
                window.addEventListener("pagehide", stop, options);
                window.addEventListener("popstate", stop, options);
                window.addEventListener("hashchange", stop, options);
                document.addEventListener("visibilitychange", stop, options);
                port.postMessage({ type: "ready" });
            } else if (message?.type === "commit" && target && !target.delivered) {
                const approved = target;
                if ((await focusedFieldProof(null)).status !== "editable" || !matches(approved)) {
                    port.postMessage({ type: "refused" });
                    return;
                }
                approved.delivered = true;
                port.postMessage({ type: "source", source: approved.source });
            } else if (message?.type === "apply" && target?.delivered) {
                const approved = target;
                const { field, value, from, to, source } = approved;
                target = null;
                if ((await focusedFieldProof(null)).status !== "editable" || !matches(approved) ||
                    typeof message.text !== "string" || message.text.length > 20000) {
                    port.postMessage({ type: "refused" });
                    return;
                }
                // This is the requested correction, not a probe. No write on identical text.
                if (message.text !== source) {
                    if (field instanceof HTMLInputElement && /[\r\n]/.test(message.text)) {
                        port.postMessage({ type: "refused" });
                        return;
                    }
                    field.setRangeText(message.text, from, to, "end");
                    field.dispatchEvent(new Event("input", { bubbles: true }));
                    if (field.value !== value.slice(0, from) + message.text + value.slice(to)) {
                        port.postMessage({ type: "refused" });
                        return;
                    }
                }
                stop();
                port.postMessage({ type: "applied" });
            }
        });
    });
}
