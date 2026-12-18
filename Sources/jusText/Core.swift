import SwiftSoup

// P1 (8a96691 footer drop excl. blockquote; 1e1cf39 nav kill; ab4c03d
// +noscript/svg/menu/dialog/canvas/audio/video/template; 99b013d
// nav/menu/dialog/footer -> empty-div; 3f3676c Cleaner -> plain-lxml sets):
// element sets verified against upstream HEAD justext/core.py:248-270
// (_ELEMENTS_REMOVED_WITH_CONTENT / _ELEMENTS_REMOVED_BUT_CONTENT_KEPT),
// :278-308 (_remove_unwanted_parts), :312-326 (stylesheet-link /
// param-outside-object / empty-div helpers) at 129eee7.
private let elementsRemovedWithContent: [String] = [
    "script", "style", "head", "base", "noscript", "svg", "canvas", "audio",
    "video", "template", "applet", "button", "input", "select", "textarea",
]
// "param" is also in upstream's content-kept set (:268) but is handled in
// removeUnwantedSubtrees: it is a void element, so upstream's drop_tag
// (unwrap) and drop_tree (remove) differ by no observable content —
// SHOULD-10 no-op dual-set membership. Handled before object/applet
// unwrapping/removal so the ancestor check sees the original tree.
private let elementsUnwrappedKeepingContent: [String] = ["form", "layer", "object", "embed"]

public func preprocessHTML(_ html: String) throws -> Element {
    let doc = try SwiftSoup.parse(html)
    try preprocessDocument(doc)
    // Upstream root rule (core.py:302-308: root in a removal set -> empty
    // <div>) needs no analog here: the returned root is the parser-
    // synthesised <body>, and a root-level removed element in the source
    // (e.g. a lone <canvas> fragment) lands inside body and is removed by
    // the descendant pass, leaving an empty body -> no paragraphs.
    // P9 (0ef3ba1): a document with no element (empty / whitespace /
    // comment-only / BOM-only input) yields an empty body, mirroring
    // upstream's empty <html> element, so justext() returns [] instead
    // of throwing (JusTextError.noBody is deprecated, kept for source
    // compatibility).
    guard let body = doc.body() else { return try doc.createElement("body") }
    return body
}

private func preprocessDocument(_ doc: Document) throws {
    try replaceWithEmptyDivs(in: doc)
    try removeUnwantedSubtrees(in: doc)
    try unwrapContentKeptElements(in: doc)
}

/// nav/menu/dialog and footer-not-in-blockquote become empty <div>s
/// (core.py:281-283 xpath, :320-326 _replace_with_empty_div): children
/// cleared, tag retagged so the paragraph break they were is preserved,
/// tail text (a following sibling in DOM terms) survives untouched.
/// Attributes are retained (upstream clears them); ParagraphMaker reads
/// only tag names and text, so this has no observable effect here.
private func replaceWithEmptyDivs(in doc: Document) throws {
    var targets: [Element] = []
    collectElements(in: doc, matching: { element in
        let tag = element.tagName().lowercased()
        if tag == "nav" || tag == "menu" || tag == "dialog" {
            return true
        }
        return tag == "footer" && !hasAncestor(element, tags: ["blockquote"])
    }, into: &targets)
    for element in targets {
        // Detached by an ancestor target's clearing (e.g. footer in nav).
        guard element.parent() != nil else { continue }
        for child in element.getChildNodes() {
            try child.remove()
        }
        _ = try element.tagName("div")
    }
}

private func collectElements(in node: Node, matching: (Element) -> Bool, into targets: inout [Element]) {
    if let element = node as? Element, matching(element) {
        targets.append(element)
    }
    for child in node.getChildNodes() {
        collectElements(in: child, matching: matching, into: &targets)
    }
}

private func hasAncestor(_ element: Element, tags: Set<String>) -> Bool {
    var node: Node? = element.parent()
    while let current = node {
        if let ancestor = current as? Element, tags.contains(ancestor.tagName().lowercased()) {
            return true
        }
        node = current.parent()
    }
    return false
}

private func removeUnwantedSubtrees(in doc: Document) throws {
    // SwiftSoup's InBody tree builder does not pop <input> (unlike the
    // other void elements), so following content nests inside it;
    // <param> may nest likewise. Both are void upstream
    // (core.py drop_tree/drop_tag of a void). Hoist any parser-nested
    // children out, in order, before removal so no tail text is lost.
    for tag in ["input", "param"] {
        for element in try doc.select(tag).array() {
            for child in element.getChildNodes().reversed() {
                _ = try element.after(child)
            }
        }
    }
    for tag in elementsRemovedWithContent {
        try doc.select(tag).remove()
    }
    // Stylesheet <link>s only (core.py:312-313); other links are void and
    // inert for paragraph making.
    for link in try doc.select("link").array() {
        let rel = try link.attr("rel").lowercased()
        if rel.contains("stylesheet") {
            try link.remove()
        }
    }
    // Comments are in upstream's removed-with-content set via their
    // pseudo-tag (core.py:248-249).
    try removeComments(in: doc)
    // param: outside object/applet -> removed (core.py:316-317); inside ->
    // upstream drop_tag (unwrap). param is void (no children), so unwrap
    // and remove both delete just the node (SHOULD-10).
    for param in try doc.select("param").array() {
        if hasAncestor(param, tags: ["object", "applet"]) {
            _ = try param.unwrap()
        } else {
            try param.remove()
        }
    }
}

private func removeComments(in node: Node) throws {
    for child in node.getChildNodes() {
        if child is Comment {
            try child.remove()
        } else {
            try removeComments(in: child)
        }
    }
}

private func unwrapContentKeptElements(in doc: Document) throws {
    for tag in elementsUnwrappedKeepingContent {
        for element in try doc.select(tag).array() {
            _ = try element.unwrap()
        }
    }
    try expandIframes(in: doc)
}

/// MUST-FIX 3: SwiftSoup's HTML5 tokenizer treats <iframe> content as
/// RAWTEXT — a single TextNode holding literal markup — so a plain
/// unwrap() would leak "<p>fallback</p>" as visible text. Re-parse the
/// raw text as a body fragment (same preprocessor pipeline, recursively
/// for nested iframes), transplant its nodes where the iframe was, then
/// drop the iframe with its raw text child.
private func expandIframes(in doc: Document) throws {
    for iframe in try doc.select("iframe").array() {
        guard iframe.parent() != nil else { continue }
        let raw = iframe.getChildNodes()
            .compactMap { ($0 as? TextNode)?.getWholeText() }
            .joined()
        if raw.isEmpty {
            _ = try iframe.unwrap()
            continue
        }
        let fragment = try SwiftSoup.parseBodyFragment(raw)
        try preprocessDocument(fragment)
        guard let fragmentBody = fragment.body() else {
            _ = try iframe.unwrap()
            continue
        }
        for node in fragmentBody.getChildNodes() {
            _ = try iframe.before(node)
        }
        try iframe.remove()
    }
}
