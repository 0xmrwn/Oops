// Runs in the extension's isolated world. Keep this function self-contained for executeScript.
async function focusedFieldProof(challenge) {
    const refuse = () => ({ status: "unverified" });
    function eligibleField() {
        if (window !== window.top || !document.hasFocus() || document.visibilityState !== "visible") return null;
        const field = document.activeElement;
        if (!(field instanceof HTMLTextAreaElement || field instanceof HTMLInputElement && field.type === "text") ||
            field.getRootNode() !== document || !field.isConnected || field.readOnly || field.matches(":disabled") ||
            field.shadowRoot || !field.getClientRects().length) return null;

        const hints = [field.name, field.id, field.placeholder, field.title, field.getAttribute("aria-label"),
            field.getAttribute("autocomplete"), field.form?.getAttribute("autocomplete")];
        const labelIDs = (field.getAttribute("aria-labelledby") || "").split(/\s+/).filter(Boolean);
        for (const id of labelIDs) hints.push(document.getElementById(id)?.textContent);
        for (const label of field.labels || []) hints.push(label.textContent);
        // Fields can disguise credential inputs as text. Prefer refusing a dubious label to guessing.
        const sensitive = /password|passcode|passwd|passphrase|pin(?:\b|\d)|one[-_ ]?time|(?:^|[^a-z])otp(?:[^a-z]|$)|(?:^|[^a-z])2fa(?:[^a-z]|$)|verification[-_ ]?code|security[-_ ]?code|recovery[-_ ]?code|token|secret|cc[-_]|cvc|cvv|mot[-_ ]de[-_ ]passe|code[-_ ](de[-_ ])?(sécurité|verification|vérification)/i;
        if (hints.some(hint => hint && sensitive.test(hint))) return null;

        for (let node = field; node; node = node.parentElement) {
            const style = getComputedStyle(node);
            if (node.hidden || node.inert || node.getAttribute("aria-hidden") === "true" ||
                node.getAttribute("aria-disabled") === "true" || node.getAttribute("aria-readonly") === "true" ||
                style.visibility !== "visible" || style.display === "none" || Number(style.opacity) === 0) return null;
        }
        const rect = field.getBoundingClientRect();
        const x = Math.max(0, rect.left) + (Math.min(innerWidth, rect.right) - Math.max(0, rect.left)) / 2;
        const y = Math.max(0, rect.top) + (Math.min(innerHeight, rect.bottom) - Math.max(0, rect.top)) / 2;
        if (rect.left >= innerWidth || rect.top >= innerHeight || rect.right <= 0 || rect.bottom <= 0 ||
            document.elementFromPoint(x, y) !== field) return null;
        return field;
    }

    const field = eligibleField();
    if (!field) return refuse();

    // Eligibility previews never read the field's value.
    if (!challenge) return { status: "editable" };
    if (!isSecureContext || !/^[0-9a-f]{64}$/.test(challenge)) return refuse();
    const encodedKey = Uint8Array.from(challenge.match(/../g), byte => parseInt(byte, 16));
    const value = field.value, start = field.selectionStart, end = field.selectionEnd, url = location.href;
    if (!Number.isInteger(start) || !Number.isInteger(end) || start < 0 || end < start || end > value.length ||
        value.length > 20000 || url.length > 4000) return refuse();
    const encoder = new TextEncoder();
    const text = encoder.encode(value), page = encoder.encode(url);
    const payload = new Uint8Array(16 + page.length + text.length);
    const header = new DataView(payload.buffer);
    for (const [index, word] of [page.length, text.length, start, end].entries()) header.setUint32(index * 4, word);
    payload.set(page, 16);
    payload.set(text, 16 + page.length);
    const key = await crypto.subtle.importKey("raw", encodedKey, { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
    const digest = await crypto.subtle.sign("HMAC", key, payload);
    // Never return a proof after focus, target state, or the captured draft has moved while signing.
    if (eligibleField() !== field || field.value !== value || field.selectionStart !== start || field.selectionEnd !== end || location.href !== url) return refuse();
    return { status: "editable", proof: Array.from(new Uint8Array(digest), byte => byte.toString(16).padStart(2, "0")).join("") };
}

if (typeof module !== "undefined") module.exports = { focusedFieldProof };
