import Foundation

/// Microsoft Office editors whose accessibility misreports them, so the general field checks would refuse them.
public enum OfficeEditors {
    public static let excel = "com.microsoft.Excel", powerPoint = "com.microsoft.Powerpoint", word = "com.microsoft.Word"

    /// Word makes each paste its own undo step, so a fix pasted word by word takes as many ⌘Z to undo: there a fix
    /// goes in as one paste, carrying the formatting of the words between its changes.
    public static func pastesFixWhole(_ bundleID: String?) -> Bool { same(bundleID, word) }

    /// The type an Office copy names its app in. A paste that carries it is taken as Office's own, keeping paragraph styles.
    public static let clipOwnerType = "com.microsoft.appbundleid"

    /// Excel's cell editor says neither its value nor its selected text can be set while a cell is being edited,
    /// yet it takes a paste like any field.
    public static func ignoresReadOnly(_ bundleID: String?) -> Bool { same(bundleID, excel) }

    /// PowerPoint leaves focus on the slide area while a text box is edited and exposes no text there: only a copy
    /// and a paste reach it. A shape selected there, rather than text in it, copies as a picture with no text, so
    /// a copy refuses it on its own.
    public static func editsInSlideArea(_ bundleID: String?, role: String) -> Bool {
        same(bundleID, powerPoint) && role == "AXScrollArea"
    }

    /// Text copied from an Office text box: Office's text clip, with no shape clip beside it. The RTFD, HTML,
    /// PDF and TIFF that come with it are Office's own renderings of that text, not attachments; a text box
    /// holds none inline.
    public static func copiedTextOnly(types: [String]) -> Bool {
        types.contains("com.microsoft.Art--Text-ClipFormat") && !copiedShape(types: types)
    }

    /// A shape copied whole, as a selected PowerPoint shape copies, rather than text inside it.
    public static func copiedShape(types: [String]) -> Bool {
        types.contains { ["com.microsoft.Art--GVML-ClipFormat", "com.microsoft.PowerPoint-12.0-Internal-Shapes"].contains($0) }
    }

    private static func same(_ bundleID: String?, _ office: String) -> Bool {
        bundleID?.caseInsensitiveCompare(office) == .orderedSame
    }
}
