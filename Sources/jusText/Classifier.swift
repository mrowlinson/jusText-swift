public struct ClassifierOptions: Sendable {
    public var maxLinkDensity: Double = 0.2
    public var lengthLow: Int = 70
    public var lengthHigh: Int = 200
    public var stopwordsLow: Double = 0.30
    public var stopwordsHigh: Double = 0.32
    public var maxHeadingDistance: Int = 200
    // P5 (23d74b7 neighbour limit; b4183bf distance-0; 66baa26 exact-distance
    // off-by-one; 84c251a O(n) rewrite + default None): maximum distance of a
    // short/near-good paragraph from a neighbouring good/bad paragraph.
    // Semantics verified in upstream HEAD justext/core.py:29-31 (comment +
    // MAX_GOOD_DISTANCE_DEFAULT = None) and :481-498 (_prev_neighbours /
    // _next_neighbours): distance is in PARAGRAPHS (index difference;
    // short/neargood paragraphs occupy positions), the boundary is
    // INCLUSIVE (`i - neighbour_index <= max_good_distance`), and nil
    // means unlimited (float("inf")). Distance 0 finds no neighbour.
    public var maxGoodDistance: Int? = nil
    public var noHeadings: Bool = false
    public var boilerplateKeywords: Set<String> = []
    public init() {}
}

/// Context-free classification pass.
public func classifyParagraphs(
    _ paragraphs: [Paragraph],
    stoplist: Set<String>,
    options: ClassifierOptions
) {
    // P11 (8b9a787 slice): normalize custom stoplist once (strip+lowercase, drop empties).
    let normalizedStoplist = Set(stoplist.map {
        $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }.filter { !$0.isEmpty })

    for p in paragraphs {
        let linkDensity = p.linksDensity()
        let text = p.text
        let length = p.length
        let stopwordDensity = p.stopwordsDensity(normalizedStoplist)

        var cls: ParagraphClass
        if linkDensity > options.maxLinkDensity {
            cls = .bad
        } else if p.domPath.split(separator: ".").contains(where: { $0 == "select" }) {
            // SHOULD-9: match path components, not substrings ("selectx" is not <select>).
            cls = .bad
        } else if !options.boilerplateKeywords.isEmpty &&
                  options.boilerplateKeywords.contains(where: { text.localizedCaseInsensitiveContains($0) }) {
            cls = .bad
        } else if length < options.lengthLow {
            cls = p.charsCountInLinks > 0 ? .bad : .short
        } else if stopwordDensity >= options.stopwordsHigh {
            cls = length > options.lengthHigh ? .good : .nearGood
        } else if stopwordDensity >= options.stopwordsLow {
            cls = .nearGood
        } else {
            cls = .bad
        }

        // P3 (9aa41df): copyright symbol demotes one step, not force-bad.
        // boilerplateKeywords branch yields .bad above, so it is unaffected
        // (demotion only touches .good/.short); context pass can still rescue.
        if text.contains("\u{00A9}") || text.contains("&copy") {
            if cls == .good {
                cls = .nearGood
            } else if cls == .short {
                cls = .bad
            }
        }

        p.computedLinkDensity = linkDensity
        p.computedStopwordDensity = stopwordDensity
        p.cfClass = cls
        p.classType = cls
        p.heading = !options.noHeadings && p.isHeading
    }
}

// P5 (84c251a): O(n) neighbour arrays replacing per-lookup scans.
// Mirrors upstream _prev_neighbours (core.py:481-494): for each index, the
// class of the closest previous paragraph whose class is in `classes`, if
// it is within maxGoodDistance paragraphs (inclusive, nil = unlimited),
// else .bad. Evaluated over the paragraphs' classType values at call time:
// callers materialise arrays for snapshot semantics, except the near-good
// phase's prev side, which is computed live (see revise phase 3).
private func prevNeighbourClasses(
    _ paragraphs: [Paragraph],
    in classes: Set<ParagraphClass>,
    maxGoodDistance: Int?
) -> [ParagraphClass] {
    var result: [ParagraphClass] = []
    result.reserveCapacity(paragraphs.count)
    var neighbour: ParagraphClass = .bad
    var neighbourIndex: Int? = nil
    for (i, p) in paragraphs.enumerated() {
        if let neighbourIndex, maxGoodDistance.map({ i - neighbourIndex <= $0 }) ?? true {
            result.append(neighbour)
        } else {
            result.append(.bad)
        }
        if classes.contains(p.classType) {
            neighbour = p.classType
            neighbourIndex = i
        }
    }
    return result
}

private func nextNeighbourClasses(
    _ paragraphs: [Paragraph],
    in classes: Set<ParagraphClass>,
    maxGoodDistance: Int?
) -> [ParagraphClass] {
    // Upstream _next_neighbours (core.py:497-499): reversed prev scan.
    Array(prevNeighbourClasses(
        Array(paragraphs.reversed()), in: classes, maxGoodDistance: maxGoodDistance
    ).reversed())
}

/// Context-sensitive revision pass.
public func reviseParagraphClassification(
    _ paragraphs: [Paragraph],
    maxHeadingDistance: Int,
    maxGoodDistance: Int? = nil
) {
    // Phase 1: copy cfClass (hoisted copy: classifyParagraphs also presets
    // classType, upstream 39eb286 hardening), promote short headings with
    // a good neighbour nearby
    for i in paragraphs.indices {
        let p = paragraphs[i]
        p.classType = p.cfClass
        if p.heading && p.classType == .short {
            var distance = 0
            var j = i + 1
            while j < paragraphs.count {
                distance += paragraphs[j].text.count
                if paragraphs[j].classType == .good && distance <= maxHeadingDistance {
                    p.classType = .nearGood
                    break
                }
                if distance > maxHeadingDistance { break }
                j += 1
            }
        }
    }

    // Phase 2: classify short paragraphs using neighbour context.
    // Snapshot semantics (core.py:527-551): all four neighbour arrays are
    // materialised BEFORE any write; revisions are deferred (new_classes
    // upstream) and applied after the loop, so prev/next never see a
    // same-phase revision.
    let goodOrBad: Set<ParagraphClass> = [.good, .bad]
    let goodBadOrNearGood: Set<ParagraphClass> = [.good, .bad, .nearGood]
    let prevNeighbours = prevNeighbourClasses(paragraphs, in: goodOrBad, maxGoodDistance: maxGoodDistance)
    let nextNeighbours = nextNeighbourClasses(paragraphs, in: goodOrBad, maxGoodDistance: maxGoodDistance)
    let prevOrNearGood = prevNeighbourClasses(paragraphs, in: goodBadOrNearGood, maxGoodDistance: maxGoodDistance)
    let nextOrNearGood = nextNeighbourClasses(paragraphs, in: goodBadOrNearGood, maxGoodDistance: maxGoodDistance)
    var staged: [Int: ParagraphClass] = [:]
    for i in paragraphs.indices where paragraphs[i].classType == .short {
        let prev = prevNeighbours[i]
        let next = nextNeighbours[i]
        if prev == .good && next == .good {
            staged[i] = .good
        } else if prev == .bad && next == .bad {
            staged[i] = .bad
        } else if (prev == .bad && prevOrNearGood[i] == .nearGood) ||
                  (next == .bad && nextOrNearGood[i] == .nearGood) {
            staged[i] = .good
        } else {
            staged[i] = .bad
        }
    }
    for (i, cls) in staged { paragraphs[i].classType = cls }

    // Phase 3: revise nearGood paragraphs (core.py:553-562). Next neighbours
    // come from a snapshot array (upstream materialises the reversed list);
    // prev neighbours are LIVE: a running last-good/bad updated after each
    // revision, mirroring upstream's lazy _prev_neighbours generator
    // ("a revised neargood is the previous neighbour of the next one").
    // With a finite maxGoodDistance the two differ — anchor good within
    // distance of ng1 but beyond ng2, next bad: live gives ng2=good,
    // snapshot prev would give bad (see testRevisedNeargoodIsNeighbourOfNext).
    // With maxGoodDistance == nil both give identical results.
    let nextSnapshot = nextNeighbourClasses(paragraphs, in: goodOrBad, maxGoodDistance: maxGoodDistance)
    var lastNeighbour: ParagraphClass = .bad
    var lastNeighbourIndex: Int? = nil
    for i in paragraphs.indices {
        let p = paragraphs[i]
        if p.classType == .nearGood {
            let prev: ParagraphClass
            if let lastNeighbourIndex, maxGoodDistance.map({ i - lastNeighbourIndex <= $0 }) ?? true {
                prev = lastNeighbour
            } else {
                prev = .bad
            }
            p.classType = (prev == .bad && nextSnapshot[i] == .bad) ? .bad : .good
        }
        if p.classType == .good || p.classType == .bad {
            lastNeighbour = p.classType
            lastNeighbourIndex = i
        }
    }

    // Phase 4: more good headings — headings that were bad but aren't cf-bad,
    //           with a good paragraph nearby
    for i in paragraphs.indices {
        let p = paragraphs[i]
        guard p.heading && p.classType == .bad && p.cfClass != .bad else { continue }
        var distance = 0
        var j = i + 1
        while j < paragraphs.count {
            distance += paragraphs[j].text.count
            if paragraphs[j].classType == .good && distance <= maxHeadingDistance {
                p.classType = .good
                break
            }
            if distance > maxHeadingDistance { break }
            j += 1
        }
    }
}
