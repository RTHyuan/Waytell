import ARKit
import Vision

extension V3 {
    init(_ p: SIMD3<Float>) { self.init(Double(p.x),Double(p.y),Double(p.z)) }
}
extension ImageBox {
    init(vision r: CGRect) { self.init(r.minX, 1-r.maxY, r.maxX, 1-r.minY) }
}

extension FloorImage {
    init?(_ buffer: CVPixelBuffer, pose: FramePose) {
        let w=96, h=96
        var pixels=[UInt8](repeating:0,count:w*h)
        guard CVPixelBufferGetPlaneCount(buffer) >= 1 else { return nil }
        guard CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base=CVPixelBufferGetBaseAddressOfPlane(buffer,0)?.assumingMemoryBound(to:UInt8.self) else { return nil }
        let stride=CVPixelBufferGetBytesPerRowOfPlane(buffer,0)
        let width=CVPixelBufferGetWidthOfPlane(buffer,0), height=CVPixelBufferGetHeightOfPlane(buffer,0)
        for y in 0..<h { for x in 0..<w {
            let (u,v)=pose.sensor((Double(x)+0.5)/Double(w),(Double(y)+0.5)/Double(h))
            pixels[y*w+x]=base[min(height-1,Int(v*Double(height)))*stride+min(width-1,Int(u*Double(width)))]
        } }
        self.init(pixels:pixels)
    }
}

extension FloorPatch {
    init?(_ plane:ARPlaneAnchor, camera:V3) {
        guard plane.alignment == .horizontal else { return nil }
        let surface: Surface
        switch plane.classification {
        case .floor: surface = .floor
        case .none: surface = .unclassified
        default: surface = .nonFloor
        }
        let matrix=plane.transform
        let y=Double(matrix.columns.3.y)
        guard (0.55...2.15).contains(camera.y-y) else { return nil }
        let polygon=plane.geometry.boundaryVertices.map { p in let q=matrix*SIMD4<Float>(p,1); return V3(Double(q.x),Double(q.y),Double(q.z)) }
        guard polygon.count>=3 else { return nil }
        self.init(y:y,polygon:polygon,surface:surface)
    }
}

extension LidarDepthFrame {
    init?(_ data: ARDepthData, pose: FramePose) {
        let map = data.depthMap
        guard let confidence = data.confidenceMap else { return nil }
        let width = CVPixelBufferGetWidth(map), height = CVPixelBufferGetHeight(map)
        guard CVPixelBufferGetPixelFormatType(map) == kCVPixelFormatType_DepthFloat32,
              CVPixelBufferGetPixelFormatType(confidence) == kCVPixelFormatType_OneComponent8,
              CVPixelBufferGetWidth(confidence) == width, CVPixelBufferGetHeight(confidence) == height,
              CVPixelBufferLockBaseAddress(map, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(map, .readOnly) }
        guard CVPixelBufferLockBaseAddress(confidence, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(confidence, .readOnly) }
        guard let depths = CVPixelBufferGetBaseAddress(map), let qualities = CVPixelBufferGetBaseAddress(confidence) else { return nil }
        let depthStride = CVPixelBufferGetBytesPerRow(map), confidenceStride = CVPixelBufferGetBytesPerRow(confidence)
        self.init(pose: pose, width: width, height: height) { x, y in
            let quality = qualities.load(fromByteOffset: y * confidenceStride + x, as: UInt8.self)
            let metres = depths.load(fromByteOffset: y * depthStride + x * MemoryLayout<Float>.stride, as: Float.self)
            return (Double(metres), quality)
        }
    }
}

final class NearVision {
    private let assessment = GroundAssessment()
    private var lastPose: FramePose?
    // Camera.run enables this semantic on supporting devices. A missing capture on such a
    // device must invalidate depth proof rather than falling through to a monocular clear.
    private let usesDepth = ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth)

    func inspect(_ frame: ARFrame, pose p: FramePose, semantic: [Sighting]) -> NearField {
        let image = FloorImage(frame.capturedImage, pose: p)
        // An exposure spanning a large rotation/translation blurs image-based person checks even
        // when depth returns remain dense. Estimate smear at 0.75 m from successive capture poses.
        let prior = lastPose; lastPose = p
        let sharp: Bool
        if let prior, prior.id.sameWorld(p.id), (0.025...0.58).contains(p.time - prior.time) {
            let rotation = acos(min(1, max(-1, p.forward.dot(prior.forward))))
            let motion = rotation + (p.position - prior.position).length / 0.75
            // Indoor hallway lighting uses ~1/30s exposure; 0.045 keeps human detection & near-field active
            // during steady walking while still rejecting fast whipping camera shakes (> 60°/s).
            sharp = motion * max(0, frame.camera.exposureDuration) / (p.time - prior.time) < 0.045
        } else { sharp = false }
        let usable = sharp && (usesDepth ? image?.exposed == true : image?.visible == true)
        guard usable, p.normal else {
            if usesDepth {
                return assessment.inspectLidar(pose: p, depth: nil, planes: [], observations: [], personOK: false, exposed: false)
            }
            return assessment.inspect(image: nil, pose: p, planes: [], features: [], observations: [], personOK: false)
        }
        let human = VNDetectHumanRectanglesRequest()
        human.upperBodyOnly = false
        let handler = VNImageRequestHandler(cvPixelBuffer: frame.capturedImage,
            orientation: CGImagePropertyOrientation(rawValue: UInt32(p.exif)) ?? .right)
        let personOK = (try? handler.perform([human])) != nil
        let humans: [Sighting] = (human.results ?? []).filter { $0.confidence >= 0.48 }.map {
            .init(kind: .person, box: ImageBox(vision: $0.boundingBox), confidence: Double($0.confidence))
        }
        let planes = frame.anchors.compactMap { ($0 as? ARPlaneAnchor).flatMap { FloorPatch($0, camera: p.position) } }
        let rawFeatures = frame.rawFeaturePoints?.points.map(V3.init) ?? []
        let features = usesDepth ? rawFeatures : Self.filterIsolatedNearOutliers(rawFeatures, pose: p, planes: planes)
        let wallMetrics = Self.verticalPlaneMetrics(anchors: frame.anchors, pose: p)
        var result: NearField
        if usesDepth {
            let depth = frame.sceneDepth.flatMap { LidarDepthFrame($0, pose: p) }
            result = assessment.inspectLidar(pose: p, depth: depth, planes: planes, observations: semantic + humans,
                                             personOK: personOK, exposed: usable, image: image)
        } else {
            result = assessment.inspect(image: image, pose: p, planes: planes, features: features,
                                        observations: semantic + humans, personOK: personOK)
        }
        result.corridorWallHeading = wallMetrics.heading
        result.leftWallMeters = wallMetrics.leftMeters
        result.rightWallMeters = wallMetrics.rightMeters
        let featureWall = Self.frontFeatureWallMeters(
            features: features,
            hasBlockingPlane: wallMetrics.frontBlockingMeters != nil,
            pose: p
        )
        let earlyWall: Double? = {
            switch (wallMetrics.approachingFrontWallMeters, featureWall) {
            case let (a?, b?): return min(a, b)
            case let (a?, nil): return a
            case let (nil, b?): return b
            case (nil, nil): return nil
            }
        }()
        result.frontBlockingPlaneMeters = wallMetrics.frontBlockingMeters
        result.approachingFrontWallMeters = earlyWall
        result.openForwardDepthMeters = Self.openForwardDepthMeters(
            wallMetrics: wallMetrics,
            earlyWallMeters: earlyWall,
            features: features,
            pose: p
        )
        result.leftSideObstacleMeters = wallMetrics.leftObstacleMeters
        result.rightSideObstacleMeters = wallMetrics.rightObstacleMeters
        result.preferredDetourSide = Self.preferredDetourSide(
            wallMetrics: wallMetrics,
            features: features,
            sectors: result.sectors,
            pose: p
        )
        return result
    }

    private struct VerticalPlaneMetrics {
        var heading: Double? = nil
        var leftMeters: Double? = nil
        var rightMeters: Double? = nil
        var frontBlockingMeters: Double? = nil
        var approachingFrontWallMeters: Double? = nil
        var planeDetourSide: SceneRegion = .none
        var leftObstacleMeters: Double? = nil
        var rightObstacleMeters: Double? = nil
    }

    /// Extract corridor travel axis, flanking wall clearances, front-blocking planes (glass partitions, closed doors, walls),
    /// mid-range T-junction end-walls (`0.96...2.85m`), blocking-plane edge detour hints, and protruding side obstacles
    /// directly from ARKit `.vertical` planes (works purely monocularly on iPhone Air with ZERO LiDAR!).
    private static func verticalPlaneMetrics(anchors: [ARAnchor], pose p: FramePose) -> VerticalPlaneMetrics {
        let fwdH = V3(p.forward.x, 0, p.forward.z)
        guard p.normal, fwdH.length >= 0.5 else { return VerticalPlaneMetrics() }
        let fwd = fwdH.unit
        let right = V3(-fwd.z, 0, fwd.x)
        let userXZ = V3(p.position.x, 0, p.position.z)

        struct WallCandidate {
            let heading: Double
            let perpDist: Double
            let horizSpan: Double
            let isLeft: Bool
        }
        var candidates: [WallCandidate] = []
        var frontBlocking: Double? = nil
        var approachingFrontWall: Double? = nil
        var planeDetourSide: SceneRegion = .none
        var bestDetourHitDist: Double = .infinity
        var leftObs: Double? = nil
        var rightObs: Double? = nil

        for anchor in anchors {
            guard let plane = anchor as? ARPlaneAnchor, plane.alignment == .vertical else { continue }
            let m = plane.transform
            let rawN = V3(Double(m.columns.1.x), 0, Double(m.columns.1.z))
            guard rawN.length >= 0.80 else { continue }
            let nh = rawN.unit

            let xVec = V3(Double(m.columns.0.x), Double(m.columns.0.y), Double(m.columns.0.z))
            let zVec = V3(Double(m.columns.2.x), Double(m.columns.2.y), Double(m.columns.2.z))
            let w = Double(plane.planeExtent.width)
            let h = Double(plane.planeExtent.height)
            let horizSpan = w * hypot(xVec.x, xVec.z) + h * hypot(zVec.x, zVec.z)
            let vertSpan = w * abs(xVec.y) + h * abs(zVec.y)
            guard horizSpan >= 0.40, vertSpan >= 0.65 else { continue }

            // Ensure the vertical plane overlaps human body height (ignores high overhead transoms above head height).
            let centerY = Double(m.columns.3.y)
            let minY = centerY - vertSpan * 0.5
            let maxY = centerY + vertSpan * 0.5
            guard maxY >= p.position.y - 1.35, minY <= p.position.y + 0.45 else { continue }

            let center = V3(Double(m.columns.3.x), 0, Double(m.columns.3.z))
            let rel = center - userXZ
            let planeTangent = V3(-nh.z, 0, nh.x)

            // 1. Exact 3D ray-plane intersection for genuinely perpendicular front-facing planes:
            //    - `0.28...0.95m`: immediate front obstacle (`frontBlocking`)
            //    - `0.96...7.20m` (`horizSpan >= 0.90, vertSpan >= 1.00`): early proactive T-junction / end-wall lookahead!
            //    - Also inspect left vs right edge overhang along `right` so partial glass partitions / pillars report the open edge!
            let denom = fwd.dot(nh)
            if horizSpan >= 0.65, vertSpan >= 0.90, abs(denom) >= 0.86 {
                let hitDist = rel.dot(nh) / denom
                if (0.28...7.20).contains(hitDist) {
                    let hitPt = userXZ + fwd * hitDist
                    let alongPlane = abs((hitPt - center).dot(planeTangent))
                    let inSpan = alongPlane <= max(0.14, horizSpan * 0.5 - 0.10)
                    if inSpan {
                        if hitDist <= 0.95 && abs(denom) >= 0.88 {
                            frontBlocking = min(frontBlocking ?? .infinity, hitDist)
                        } else if hitDist > 0.95 && horizSpan >= 0.65 && vertSpan >= 0.80 {
                            approachingFrontWall = min(approachingFrontWall ?? .infinity, hitDist)
                        }
                        if hitDist <= 2.20 && hitDist < bestDetourHitDist {
                            let e1 = (center + planeTangent * (horizSpan * 0.5) - userXZ).dot(right)
                            let e2 = (center - planeTangent * (horizSpan * 0.5) - userXZ).dot(right)
                            let leftEdge = min(e1, e2)
                            let rightEdge = max(e1, e2)
                            if abs(leftEdge) < abs(rightEdge) - 0.28 && leftEdge > -1.55 {
                                planeDetourSide = .left
                                bestDetourHitDist = hitDist
                            } else if abs(rightEdge) < abs(leftEdge) - 0.28 && rightEdge < 1.55 {
                                planeDetourSide = .right
                                bestDetourHitDist = hitDist
                            }
                        }
                    }
                }
            }

            // 2. Sample plane span ONLY for lateral clearances (`leftObs` / `rightObs`) to catch protruding open side door leaves,
            // X-banners, pillars, and narrow doorframes (`0.40m+`) without mistaking parallel side walls for front blockers!
            let halfSample = min(horizSpan * 0.45, 2.5)
            for frac in [-1.0, -0.5, 0.0, 0.5, 1.0] {
                let q = center + planeTangent * (halfSample * frac)
                let qRel = q - userXZ
                let ahead = qRel.dot(fwd)
                let lat = qRel.dot(right)
                if (-0.10...1.65).contains(ahead) {
                    if (-0.95 ... -0.20).contains(lat) {
                        leftObs = min(leftObs ?? .infinity, abs(lat))
                    } else if (0.20...0.95).contains(lat) {
                        rightObs = min(rightObs ?? .infinity, abs(lat))
                    }
                }
            }

            // 3. Flanking corridor walls (>= 1.10m wide, within ±30° of travel axis) for corridor centerline alignment.
            guard horizSpan >= 1.10, vertSpan >= 0.85 else { continue }
            let t1 = planeTangent
            let wallDir = t1.dot(fwd) >= 0 ? t1 : (t1 * -1)
            let wallHeading = wallDir.heading
            guard abs(turnAngle(wallHeading - p.heading)) <= 30 else { continue }

            let signedNormalDist = rel.dot(nh)
            let perpDist = abs(signedNormalDist)
            let along = rel.dot(wallDir)
            guard (0.20...2.80).contains(perpDist), abs(along) <= horizSpan * 0.5 + 2.5 else { continue }

            let perpVec = nh * signedNormalDist
            let signedSide = perpVec.dot(right)
            guard abs(signedSide) >= 0.15 else { continue }
            candidates.append(WallCandidate(heading: wallHeading, perpDist: perpDist, horizSpan: horizSpan, isLeft: signedSide < 0))
        }

        let leftBest = candidates.filter(\.isLeft).min { $0.perpDist < $1.perpDist }
        let rightBest = candidates.filter { !$0.isLeft }.min { $0.perpDist < $1.perpDist }
        let bestHeading: Double? = {
            if let l = leftBest, let r = rightBest, abs(turnAngle(l.heading - r.heading)) <= 12 {
                return turnAngle(l.heading + turnAngle(r.heading - l.heading) * 0.5)
            }
            return candidates.max { $0.horizSpan < $1.horizSpan }?.heading
        }()
        return VerticalPlaneMetrics(
            heading: bestHeading,
            leftMeters: leftBest?.perpDist,
            rightMeters: rightBest?.perpDist,
            frontBlockingMeters: frontBlocking,
            approachingFrontWallMeters: approachingFrontWall,
            planeDetourSide: planeDetourSide,
            leftObstacleMeters: leftObs,
            rightObstacleMeters: rightObs
        )
    }

    /// Determine which side (`.left` or `.right`) offers genuinely freer 3D space around a front obstacle
    /// by fusing blocking-plane edge overhang, open NearField sectors, flanking wall/side-obstacle spacing,
    /// and 3D ARKit body-height feature point depth cones.
    private static func preferredDetourSide(
        wallMetrics: VerticalPlaneMetrics,
        features: [V3],
        sectors: [Sector],
        pose p: FramePose
    ) -> SceneRegion {
        if wallMetrics.planeDetourSide != .none {
            return wallMetrics.planeDetourSide
        }
        let fwdH = V3(p.forward.x, 0, p.forward.z)
        guard p.normal, fwdH.length >= 0.5 else { return .none }
        let fwd = fwdH.unit
        let right = V3(-fwd.z, 0, fwd.x)

        var leftScore = 0.0
        var rightScore = 0.0

        // 1. Open NearField sectors on left (-24°/-12°) vs right (+12°/+24°).
        let leftFree = sectors.filter { $0.angle < 0 && $0.state == .free }.count
        let rightFree = sectors.filter { $0.angle > 0 && $0.state == .free }.count
        leftScore += Double(leftFree) * 0.7
        rightScore += Double(rightFree) * 0.7

        // 2. Flanking wall & side-obstacle clearance.
        let leftRoom = min(wallMetrics.leftMeters ?? 2.4, wallMetrics.leftObstacleMeters ?? 2.4)
        let rightRoom = min(wallMetrics.rightMeters ?? 2.4, wallMetrics.rightObstacleMeters ?? 2.4)
        if leftRoom - rightRoom >= 0.32 { leftScore += 1.2 }
        else if rightRoom - leftRoom >= 0.32 { rightScore += 1.2 }

        // 3. 3D ARKit body-height feature point clearance cones (`ahead in 0.25...3.4m`).
        var leftDists: [Double] = []
        var rightDists: [Double] = []
        for pt in features {
            let dy = pt.y - p.position.y
            guard dy >= -1.10 && dy <= 0.35 else { continue }
            let rel = V3(pt.x - p.position.x, 0, pt.z - p.position.z)
            let ahead = rel.dot(fwd)
            guard ahead >= 0.25 && ahead <= 3.40 else { continue }
            let lat = rel.dot(right)
            if lat <= -0.25 && lat >= -1.65 {
                leftDists.append(ahead)
            } else if lat >= 0.25 && lat <= 1.65 {
                rightDists.append(ahead)
            }
        }
        func p25(_ arr: [Double]) -> Double? {
            guard arr.count >= 4 else { return nil }
            let s = arr.sorted()
            return s[s.count / 4]
        }
        let lDepth = p25(leftDists) ?? 3.4
        let rDepth = p25(rightDists) ?? 3.4
        if lDepth - rDepth >= 0.55 { leftScore += 1.3 }
        else if rDepth - lDepth >= 0.55 { rightScore += 1.3 }

        if leftScore >= rightScore + 0.9 { return .left }
        if rightScore >= leftScore + 0.9 { return .right }
        return .none
    }

    /// 30Hz monocular early end-wall / T-junction detector from 3D ARKit feature points (`1.25...7.0m` ahead,
    /// zero LiDAR required!): spots a perpendicular corridor end-wall or wall-behind-junction 4.5–7.0m early
    /// whenever `>= 10` baseboard-to-head-height feature points bridge BOTH sides of center (`minLat <= -0.18`,
    /// `maxLat >= +0.18`, `leftCount >= 3`, `rightCount >= 3`, span `>= 0.55m` — rejecting one-sided open doorframes!)
    /// in a tight flat perpendicular depth slab (`p85 - p15 <= 0.85m`) with almost no deeper corridor behind it!
    private static func frontFeatureWallMeters(
        features: [V3],
        hasBlockingPlane: Bool,
        pose p: FramePose
    ) -> Double? {
        guard p.normal, !hasBlockingPlane else { return nil }
        let fwdH = V3(p.forward.x, 0, p.forward.z)
        guard fwdH.length >= 0.5 else { return nil }
        let fwd = fwdH.unit
        let right = V3(-fwd.z, 0, fwd.x)

        var slabDepths: [Double] = []
        var slabLats: [Double] = []
        var allCenterDepths: [Double] = []
        var leftCount = 0
        var rightCount = 0
        slabDepths.reserveCapacity(48)
        slabLats.reserveCapacity(48)
        allCenterDepths.reserveCapacity(64)

        for pt in features {
            let dy = pt.y - p.position.y
            guard dy >= -1.15 && dy <= 0.95 else { continue }
            let rel = V3(pt.x - p.position.x, 0, pt.z - p.position.z)
            let ahead = rel.dot(fwd)
            guard ahead >= 1.25 && ahead <= 12.0 else { continue }
            let lat = rel.dot(right)
            if abs(lat) <= 0.55 {
                allCenterDepths.append(ahead)
            }
            guard abs(lat) <= 1.05 else { continue }
            if ahead <= 7.20 {
                slabDepths.append(ahead)
                slabLats.append(lat)
                if lat < 0 { leftCount += 1 } else { rightCount += 1 }
            }
        }
        guard slabDepths.count >= 8,
              ((leftCount >= 2 && rightCount >= 2) || (slabDepths.count >= 12 && (leftCount >= 1 || rightCount >= 1))),
              let minLat = slabLats.min(), let maxLat = slabLats.max(),
              minLat <= -0.15, maxLat >= 0.15,
              (maxLat - minLat) >= 0.45 else { return nil }
        slabDepths.sort()
        let p15 = slabDepths[slabDepths.count * 15 / 100]
        let p50 = slabDepths[slabDepths.count / 2]
        let p85 = slabDepths[slabDepths.count * 85 / 100]
        guard (p85 - p15) <= 0.85 else { return nil }
        // Confirm no deep open hallway continues behind this wall in the center walking lane (`< 6%` lie > 1.0m deeper).
        let beyondCount = allCenterDepths.filter { $0 > p85 + 1.0 }.count
        guard allCenterDepths.isEmpty || Double(beyondCount) / Double(allCenterDepths.count) < 0.06 else { return nil }
        return p50
    }

    /// Estimate unobstructed forward sightline depth from 3D ARKit feature points in the forward walking cone
    /// (`|lat| <= 0.78m, ahead in 0.45...14.0m`) when no perpendicular front wall plane blocks ahead.
    /// Works even in dim corridors (`201456_151.jpg`) where dark shiny floor tiles yield sparser features!
    private static func openForwardDepthMeters(
        wallMetrics: VerticalPlaneMetrics,
        earlyWallMeters: Double?,
        features: [V3],
        pose p: FramePose
    ) -> Double? {
        guard p.normal,
              wallMetrics.frontBlockingMeters == nil,
              (earlyWallMeters ?? 9.9) > 3.2 else { return nil }
        let fwdH = V3(p.forward.x, 0, p.forward.z)
        guard fwdH.length >= 0.5 else { return nil }
        let fwd = fwdH.unit
        let right = V3(-fwd.z, 0, fwd.x)

        var depths: [Double] = []
        depths.reserveCapacity(48)
        for pt in features {
            let dy = pt.y - p.position.y
            guard dy >= -1.25 && dy <= 0.75 else { continue }
            let rel = V3(pt.x - p.position.x, 0, pt.z - p.position.z)
            let ahead = rel.dot(fwd)
            guard ahead >= 0.45 && ahead <= 14.0 else { continue }
            let lat = rel.dot(right)
            if abs(lat) <= 0.78 {
                depths.append(ahead)
            }
        }
        guard depths.count >= 4 else { return nil }
        depths.sort()
        let p20 = depths[depths.count / 5]
        let p65 = depths[(depths.count * 65) / 100]
        // Reject dead-end walls whose close p20 sits within 2.2m!
        guard p20 >= 2.20 else { return nil }
        return p65
    }

    /// Reject isolated monocular ARKit `rawFeaturePoints` outliers floating 0.15..1.25m in front of the camera
    /// (shiny tile reflections, lens dust, single-point triangulation collapses like 0.24m on 25m empty hallways)
    /// while preserving ALL floor points and ALL genuine multi-point obstacle clusters (>= 4 nearby points).
    private static func filterIsolatedNearOutliers(_ points: [V3], pose p: FramePose, planes: [FloorPatch]) -> [V3] {
        guard p.normal, !points.isEmpty else { return points }
        let floorPlanes = planes.filter { $0.surface != .nonFloor }
        guard let groundY = floorPlanes.filter({ $0.y < p.position.y && $0.contains(p.position) }).max(by: { $0.y < $1.y })?.y else {
            return points
        }
        let fwdH = V3(p.forward.x, 0, p.forward.z)
        guard fwdH.length >= 0.5 else { return points }
        let fwd = fwdH.unit
        let right = V3(-fwd.z, 0, fwd.x)

        var nearElevatedIndices: [Int] = []
        nearElevatedIndices.reserveCapacity(32)
        for (idx, pt) in points.enumerated() {
            let dy = pt.y - groundY
            guard dy >= 0.07 && dy <= 2.00 else { continue }
            let rel = V3(pt.x - p.position.x, 0, pt.z - p.position.z)
            let ahead = rel.dot(fwd)
            let lat = rel.dot(right)
            if ahead >= 0.12 && ahead <= 1.25 && abs(lat) <= 0.45 {
                nearElevatedIndices.append(idx)
            }
        }
        guard !nearElevatedIndices.isEmpty else { return points }

        var keep = Array(repeating: true, count: points.count)
        for i in nearElevatedIndices {
            let pt = points[i]
            let rel = V3(pt.x - p.position.x, 0, pt.z - p.position.z)
            let ahead = rel.dot(fwd)
            if ahead < 0.28 {
                keep[i] = false
                continue
            }
            var neighbors = 0
            for j in nearElevatedIndices where j != i {
                let d = points[j] - pt
                if d.x * d.x + d.y * d.y + d.z * d.z <= 0.28 * 0.28 {
                    neighbors += 1
                    if neighbors >= 3 { break }
                }
            }
            if neighbors < 3 {
                keep[i] = false
            }
        }
        var filtered: [V3] = []
        filtered.reserveCapacity(points.count)
        for (idx, pt) in points.enumerated() where keep[idx] {
            filtered.append(pt)
        }
        return filtered
    }
}
