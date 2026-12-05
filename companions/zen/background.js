async function checkField(tab) {
    if (!tab?.active || !Number.isInteger(tab.id)) return;
    let editable = false;
    try {
        const [result] = await browser.scripting.executeScript({
            target: { tabId: tab.id },
            func: focusedFieldProof,
            args: [null],
        });
        const [current] = await browser.tabs.query({ active: true, lastFocusedWindow: true });
        editable = current?.id === tab.id && result?.frameId === 0 && result.result?.status === "editable";
    } catch {
        // Restricted pages and lost activeTab grants are unverified, not evidence of editability.
    }
    try {
        await browser.action.setBadgeText({ tabId: tab.id, text: editable ? "OK" : "?" });
        await browser.action.setTitle({
            tabId: tab.id,
            title: editable ? "Editable field verified (development check only)" : "Could not verify an editable field",
        });
    } catch {
        // The tab may have closed.
    }
}

browser.action.onClicked.addListener(checkField);
browser.commands.onCommand.addListener((command, tab) => {
    if (command === "check-editable") return checkField(tab);
});
