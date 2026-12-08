import SwiftUI
import CoreLocation

struct TrackMiniMapView: View {
    let track: Track
    var carLatitude: Double? = nil
    var carLongitude: Double? = nil
    var heatmapSamples: [TelemetrySample]? = nil
    var lineWidth: CGFloat = 3.5

    var body: some View {
        Canvas { context, size in
            guard track.points.count >= 2 else { return }
            let pad: CGFloat = 14
            let drawRect = CGRect(
                x: pad,
                y: pad,
                width: max(10, size.width - pad * 2),
                height: max(10, size.height - pad * 2)
            )

            let origin = track.centerCoordinate
            let projected = track.points.map { TrackGeometry.projectToMeters($0.coordinate, origin: origin) }
            let xs = projected.map(\.x)
            let ys = projected.map(\.y)
            guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return }

            let spanX = max(10.0, maxX - minX)
            let spanY = max(10.0, maxY - minY)
            let scale = min(drawRect.width / spanX, drawRect.height / spanY)
            let offsetX = drawRect.midX - ((minX + maxX) / 2.0) * scale
            let offsetY = drawRect.midY + ((minY + maxY) / 2.0) * scale

            func toCanvas(_ coord: CLLocationCoordinate2D) -> CGPoint {
                let p = TrackGeometry.projectToMeters(coord, origin: origin)
                return CGPoint(x: offsetX + p.x * scale, y: offsetY - p.y * scale)
            }

            // 1. Track outline
            var path = Path()
            for (index, pt) in track.points.enumerated() {
                let cg = toCanvas(pt.coordinate)
                if index == 0 { path.move(to: cg) } else { path.addLine(to: cg) }
            }
            if track.trackType == .circuit {
                path.closeSubpath()
            }

            context.stroke(
                path,
                with: .color(Color.white.opacity(heatmapSamples == nil ? 0.85 : 0.25)),
                style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
            )

            // 2. Optional speed heatmap overlay for post-session analysis
            if let samples = heatmapSamples, samples.count >= 2 {
                let speeds = samples.map(\.speedKmh)
                let minS = speeds.min() ?? 40
                let maxS = max(minS + 10, speeds.max() ?? 200)
                for i in 1..<samples.count {
                    let a = toCanvas(CLLocationCoordinate2D(latitude: samples[i - 1].latitude, longitude: samples[i - 1].longitude))
                    let b = toCanvas(CLLocationCoordinate2D(latitude: samples[i].latitude, longitude: samples[i].longitude))
                    let norm = max(0, min(1, (samples[i].speedKmh - minS) / (maxS - minS)))
                    let segColor = Color(hue: 0.35 * norm, saturation: 0.92, brightness: 0.95)
                    var seg = Path()
                    seg.move(to: a)
                    seg.addLine(to: b)
                    context.stroke(seg, with: .color(segColor), style: StrokeStyle(lineWidth: lineWidth + 0.5, lineCap: .round))
                }
            }

            // 3. Sector lines
            for sectorLine in track.sectorLines {
                let (g1, g2) = sectorLine.gateEndpoints()
                var secPath = Path()
                secPath.move(to: toCanvas(g1))
                secPath.addLine(to: toCanvas(g2))
                context.stroke(secPath, with: .color(TrackTheme.warningAmber), lineWidth: 2.5)
            }

            // 4. Start/Finish line
            let (s1, s2) = track.startFinishLine.gateEndpoints()
            var sfPath = Path()
            sfPath.move(to: toCanvas(s1))
            sfPath.addLine(to: toCanvas(s2))
            context.stroke(sfPath, with: .color(TrackTheme.accentRed), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))

            // 5. Live car position marker
            if let lat = carLatitude, let lon = carLongitude {
                let carPt = toCanvas(CLLocationCoordinate2D(latitude: lat, longitude: lon))
                let halo = CGRect(x: carPt.x - 9, y: carPt.y - 9, width: 18, height: 18)
                context.fill(Path(ellipseIn: halo), with: .color(TrackTheme.deltaGreen.opacity(0.30)))
                let dot = CGRect(x: carPt.x - 5, y: carPt.y - 5, width: 10, height: 10)
                context.fill(Path(ellipseIn: dot), with: .color(TrackTheme.deltaGreen))
                context.stroke(Path(ellipseIn: dot), with: .color(.white), lineWidth: 1.5)
            }
        }
    }
}
