const zenHost = "dev.oops.zen_companion";
const busyTabs = new Set();

async function fixField(tab) {
    if (!tab?.active || !Number.isInteger(tab.id) || busyTabs.has(tab.id)) return;
    busyTabs.add(tab.id);
    let port;
    const show = async (badge, title) => {
        try {
            await browser.action.setBadgeText({ tabId: tab.id, text: badge });
            await browser.action.setTitle({ tabId: tab.id, title });
        } catch {
            // The tab may have closed.
        }
    };
    try {
        const [injected] = await browser.scripting.executeScript({
            target: { tabId: tab.id },
            files: ["proof.js", "content.js"],
        });
        if (injected?.frameId !== 0 || injected.error) return;
        port = browser.tabs.connect(tab.id, { frameId: 0, name: "oops-zen-target" });
        await new Promise(resolve => {
            let phase = "capture";
            const finish = () => { phase = "done"; clearTimeout(timer); resolve(); };
            const timer = setTimeout(finish, 45000);
            port.onDisconnect.addListener(finish);
            port.onMessage.addListener(async message => {
                if (message?.type === "ready" && phase === "capture") {
                    phase = "checking";
                    try {
                        const [active] = await browser.tabs.query({ active: true, lastFocusedWindow: true });
                        if (active?.id !== tab.id || phase !== "checking") { finish(); return; }
                        phase = "commit";
                        port.postMessage({ type: "commit" });
                    } catch { finish(); }
                } else if (message?.type === "source" && phase === "commit" && typeof message.source === "string" &&
                    message.source.length > 0 && message.source.length <= 20000) {
                    phase = "fix";
                    try {
                        const reply = await browser.runtime.sendNativeMessage(zenHost, { version: 1, source: message.source });
                        if (!reply?.ok || typeof reply.text !== "string" || reply.text.length > 20000) { finish(); return; }
                        const [current] = await browser.tabs.query({ active: true, lastFocusedWindow: true });
                        if (current?.id !== tab.id || phase !== "fix") { finish(); return; }
                        phase = "apply";
                        port.postMessage({ type: "apply", text: reply.text });
                    } catch { finish(); }
                } else if (message?.type === "applied" && phase === "apply") {
                    await show("OK", "Oops checked this draft");
                    finish();
                } else if (message?.type === "refused") { finish(); }
            });
            port.postMessage({ type: "capture" });
        });
    } catch {
        // Restricted pages and lost activeTab grants are unverified, not evidence of editability.
    } finally {
        if (port) port.disconnect();
        busyTabs.delete(tab.id);
    }
}

async function startFix(tab) {
    try {
        await browser.action.setBadgeText({ tabId: tab.id, text: "?" });
        await browser.action.setTitle({ tabId: tab.id, title: "Oops has not applied a correction" });
    } catch { return; }
    await fixField(tab);
}

browser.action.onClicked.addListener(startFix);
browser.commands.onCommand.addListener((command, tab) => {
    if (command === "fix-editable") return startFix(tab);
});
