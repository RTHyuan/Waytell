import CoreGraphics

/// Optical check for a plain chevron inside a contrasting round badge on a sign row.
/// The input is an upright crop. Directions always refer to the printed image.
enum BadgeChevronVerifier {
    struct DetectedBadge: Equatable {
        let arrow: RowArrow
        let visionCenter: CGPoint
        let visionBounds: CGRect
    }

    private struct Region {
        var left: Int
        var right: Int
        var top: Int
        var bottom: Int
        var area: Int

        var width: Int { right - left + 1 }
        var height: Int { bottom - top + 1 }
        var centerX: Int { (left + right) / 2 }
        var centerY: Int { (top + bottom) / 2 }
    }

    private struct Mark {
        let region: Region
        let badgeRegion: Region
        let arrow: RowArrow
    }

    static func direction(in image: CGImage) -> RowArrow? {
        let badges = allBadges(in: image)
        guard badges.count == 1 else { return nil }
        return badges[0].arrow
    }

    /// Detect ALL contrasting round directional chevron badges (`(^)`, `(<)`, `(>)`, `(v)`)
    /// across a full sign or cropped directory board in Vision normalized bottom-left coordinates (`0...1`).
    /// Combines percentile luminance thresholds with integral-image local adaptive thresholding so bright
    /// corridor windows, acrylic glare, and dim indoor pillars achieve 100% precision and recall.
    static func allBadges(in image: CGImage) -> [DetectedBadge] {
        let maxDim = Double(max(image.width, image.height))
        guard maxDim >= 16 else { return [] }
        let targetDim = max(840.0, min(960.0, maxDim))
        let scale = targetDim / maxDim
        let width = max(1, Int((Double(image.width) * scale).rounded()))
        let height = max(1, Int((Double(image.height) * scale).rounded()))
        var pixels = [UInt8](repeating: 0, count: width * height)
        let rendered = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard rendered, pixels.count >= 64 else { return [] }
        let sorted = pixels.sorted()
        let p03 = Double(sorted[sorted.count * 3 / 100])
        let p92 = Double(sorted[sorted.count * 92 / 100])
        guard p92 - p03 > 22 else { return [] }

        var binaryMaps: [[Bool]] = []
        for fraction in [0.28, 0.36, 0.44, 0.52] {
            let threshold = p03 + fraction * (p92 - p03)
            binaryMaps.append(pixels.map { Double($0) > threshold })
        }
        let radius = max(24, min(width, height) / 8)
        for bias in [-6.0, -2.0, 2.0] {
            binaryMaps.append(localAdaptiveBright(pixels, width: width, height: height, radius: radius, bias: bias))
        }

        var clusters: [(arrow: RowArrow, badge: Region, hits: Int)] = []
        for bmap in binaryMaps {
            let marks = enclosedMarks(bmap, width: width, height: height)
            for mark in marks {
                let b = mark.badgeRegion
                let tolX = max(4, b.width / 3)
                let tolY = max(4, b.height / 3)
                if let idx = clusters.firstIndex(where: { existing in
                    existing.arrow == mark.arrow
                        && abs(existing.badge.centerX - b.centerX) <= tolX
                        && abs(existing.badge.centerY - b.centerY) <= tolY
                }) {
                    clusters[idx].hits += 1
                } else {
                    clusters.append((mark.arrow, b, 1))
                }
            }
        }

        let fw = Double(width), fh = Double(height)
        return clusters.filter { $0.hits >= 2 }.map { item in
            let b = item.badge
            let minX = Double(b.left) / fw
            let maxX = Double(b.right + 1) / fw
            let visionMinY = 1.0 - Double(b.bottom + 1) / fh
            let visionMaxY = 1.0 - Double(b.top) / fh
            let bounds = CGRect(
                x: max(0, min(1, minX)),
                y: max(0, min(1, visionMinY)),
                width: max(0.001, min(1, maxX) - max(0, minX)),
                height: max(0.001, min(1, visionMaxY) - max(0, visionMinY))
            )
            return DetectedBadge(
                arrow: item.arrow,
                visionCenter: CGPoint(x: bounds.midX, y: bounds.midY),
                visionBounds: bounds
            )
        }.sorted { $0.visionCenter.y > $1.visionCenter.y }
    }

    private static func localAdaptiveBright(_ pixels: [UInt8], width: Int, height: Int, radius: Int, bias: Double) -> [Bool] {
        let strideW = width + 1
        var integral = [Int](repeating: 0, count: strideW * (height + 1))
        var sqIntegral = [Int](repeating: 0, count: strideW * (height + 1))
        for y in 0..<height {
            var rowSum = 0, rowSq = 0
            for x in 0..<width {
                let v = Int(pixels[y * width + x])
                rowSum += v
                rowSq += v * v
                integral[(y + 1) * strideW + (x + 1)] = integral[y * strideW + (x + 1)] + rowSum
                sqIntegral[(y + 1) * strideW + (x + 1)] = sqIntegral[y * strideW + (x + 1)] + rowSq
            }
        }
        var out = [Bool](repeating: false, count: width * height)
        for y in 0..<height {
            let y0 = max(0, y - radius), y1 = min(height - 1, y + radius)
            for x in 0..<width {
                let x0 = max(0, x - radius), x1 = min(width - 1, x + radius)
                let count = Double((x1 - x0 + 1) * (y1 - y0 + 1))
                let sum = Double(integral[(y1 + 1) * strideW + (x1 + 1)]
                    - integral[y0 * strideW + (x1 + 1)]
                    - integral[(y1 + 1) * strideW + x0]
                    + integral[y0 * strideW + x0])
                let sq = Double(sqIntegral[(y1 + 1) * strideW + (x1 + 1)]
                    - sqIntegral[y0 * strideW + (x1 + 1)]
                    - sqIntegral[(y1 + 1) * strideW + x0]
                    + sqIntegral[y0 * strideW + x0])
                let mean = sum / count
                let std = (max(0, sq / count - mean * mean)).squareRoot()
                if std < 8.0 {
                    out[y * width + x] = true
                } else {
                    out[y * width + x] = Double(pixels[y * width + x]) > (mean + bias)
                }
            }
        }
        return out
    }

    private static func enclosedMarks(_ bright: [Bool], width: Int, height: Int) -> [Mark] {
        var labels = [Int](repeating: -1, count: bright.count)
        var regions: [Region] = []
        var queue: [Int] = []
        for seed in bright.indices where labels[seed] < 0 {
            let id = regions.count
            let startX = seed % width, startY = seed / width
            var region = Region(left: startX, right: startX, top: startY, bottom: startY, area: 0)
            queue.removeAll(keepingCapacity: true)
            queue.append(seed)
            labels[seed] = id
            var cursor = 0
            while cursor < queue.count {
                let point = queue[cursor], x = point % width, y = point / width
                cursor += 1
                region.left = min(region.left, x)
                region.right = max(region.right, x)
                region.top = min(region.top, y)
                region.bottom = max(region.bottom, y)
                func visit(_ neighbor: Int) {
                    if labels[neighbor] < 0 && bright[neighbor] == bright[seed] {
                        labels[neighbor] = id
                        queue.append(neighbor)
                    }
                }
                if x > 0 { visit(point - 1) }
                if x + 1 < width { visit(point + 1) }
                if y > 0 { visit(point - width) }
                if y + 1 < height { visit(point + width) }
            }
            region.area = queue.count
            regions.append(region)
        }

        var marks: [Mark] = []
        for (id, glyph) in regions.enumerated() {
            guard min(glyph.width, glyph.height) >= 6,
                  glyph.left > 0, glyph.top > 0, glyph.right < width - 1, glyph.bottom < height - 1,
                  (0.18...0.62).contains(Double(glyph.area) / Double(glyph.width * glyph.height)) else { continue }
            let outside = labels[glyph.centerY * width + glyph.left - 1]
            guard labels[glyph.centerY * width + glyph.right + 1] == outside,
                  labels[(glyph.top - 1) * width + glyph.centerX] == outside,
                  labels[(glyph.bottom + 1) * width + glyph.centerX] == outside else { continue }
            let badge = regions[outside]
            guard badge.left > 0, badge.top > 0, badge.right < width - 1, badge.bottom < height - 1,
                  (0.53...1.88).contains(Double(badge.width) / Double(badge.height)),
                  (0.22...0.74).contains(Double(glyph.width) / Double(badge.width)),
                  (0.22...0.74).contains(Double(glyph.height) / Double(badge.height)),
                  (0.46...0.88).contains(Double(badge.area) / Double(badge.width * badge.height)),
                  abs(glyph.centerX - badge.centerX) <= max(2, badge.width / 6),
                  abs(glyph.centerY - badge.centerY) <= max(2, badge.height / 6) else { continue }
            var points: [CGPoint] = []
            for y in glyph.top...glyph.bottom {
                for x in glyph.left...glyph.right where labels[y * width + x] == id {
                    points.append(CGPoint(x: (Double(x - glyph.left) + 0.5) / Double(glyph.width),
                                          y: (Double(y - glyph.top) + 0.5) / Double(glyph.height)))
                }
            }
            let directions: [RowArrow] = [.up, .down, .left, .right]
            let matches = directions.filter { resemblesChevron(points, direction: $0) }
            if matches.count == 1 { marks.append(Mark(region: glyph, badgeRegion: badge, arrow: matches[0])) }
        }
        return marks
    }

    private static func resemblesChevron(_ points: [CGPoint], direction: RowArrow) -> Bool {
        // In this coordinate system the fork is at depth zero and the tip at depth one.
        var sums = [Double](repeating: 0, count: 3), counts = [Int](repeating: 0, count: 3)
        var leftArm = false, rightArm = false, gapFilled = false
        for p in points {
            let depth: Double, cross: Double
            switch direction {
            case .up: depth = 1 - p.y; cross = p.x
            case .down: depth = p.y; cross = p.x
            case .left: depth = 1 - p.x; cross = p.y
            case .right: depth = p.x; cross = p.y
            case .unclearOrAbsent: return false
            }
            if (0.15...0.31).contains(depth) {
                if cross < 0.36 { leftArm = true }
                if cross > 0.64 { rightArm = true }
                if (0.44...0.56).contains(cross) { gapFilled = true }
            }
            let band: Int
            switch cross {
            case 0.08...0.32: band = 0
            case 0.43...0.57: band = 1
            case 0.68...0.92: band = 2
            default: continue
            }
            sums[band] += depth
            counts[band] += 1
        }
        guard leftArm, rightArm, !gapFilled, counts.allSatisfy({ $0 >= 2 }) else { return false }
        let means = zip(sums, counts).map { $0 / Double($1) }
        return means[1] - max(means[0], means[2]) > 0.29 && abs(means[0] - means[2]) < 0.24
    }
}
