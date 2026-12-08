import Foundation

enum BuiltInTracks {
    static let all: [Track] = [
        bugattiLeMans,
        dijonPrenois,
        magnyCours,
        circuitDeBresse,
        spaFrancorchamps
    ]

    /// Circuit Bugatti — Le Mans (4.185 km)
    static let bugattiLeMans: Track = {
        let coords: [(Double, Double)] = [
            (47.95605, 0.20775), // Start/Finish straight
            (47.95875, 0.20965), // Courbe Dunlop entry
            (47.95985, 0.21165), // Chicane Dunlop
            (47.95855, 0.21455), // Descente Chapelle
            (47.95685, 0.21495), // Virage de la Chapelle
            (47.95470, 0.21310), // Virage du Musée
            (47.95220, 0.21330), // Garage Vert entry
            (47.95025, 0.21560), // Garage Vert apex
            (47.94910, 0.21380), // Garage Vert exit
            (47.95015, 0.21020), // Chemin aux Bœufs
            (47.94885, 0.20805), // S Bleus entry
            (47.94760, 0.20595), // Raccordement entry
            (47.94915, 0.20390), // Raccordement apex
            (47.95250, 0.20555), // Main straight south
            (47.95450, 0.20675)  // Approach start/finish
        ]
        let points = coords.map { TrackPoint(latitude: $0.0, longitude: $0.1) }
        var track = Track.makeFromPoints(
            name: "Circuit Bugatti (Le Mans)",
            country: "France",
            trackType: .circuit,
            points: points,
            gateWidthMeters: 26,
            isBuiltIn: true
        )
        track.id = UUID(uuidString: "11111111-1111-1111-1111-111111111101")!
        return track
    }()

    /// Circuit de Dijon-Prenois (3.801 km)
    static let dijonPrenois: Track = {
        let coords: [(Double, Double)] = [
            (47.36245, 4.89895), // Start/Finish straight
            (47.36670, 4.90415), // Bout de ligne droite
            (47.36740, 4.90610), // Double droite de Villeroy
            (47.36520, 4.90720), // S de la Sablière
            (47.36370, 4.90475), // Virage de la Bretelle
            (47.36235, 4.90640), // Parabolique entry
            (47.36025, 4.90615), // Parabolique apex
            (47.36055, 4.90320), // Épingle de la Combe
            (47.36205, 4.90225), // Gauche de la Bretelle
            (47.36115, 4.89985), // S des Sablières retour
            (47.35920, 4.89820), // Courbe de Pouas entry
            (47.35955, 4.89620), // Courbe de Pouas apex
            (47.36100, 4.89730)  // Return main straight
        ]
        let points = coords.map { TrackPoint(latitude: $0.0, longitude: $0.1) }
        var track = Track.makeFromPoints(
            name: "Circuit de Dijon-Prenois",
            country: "France",
            trackType: .circuit,
            points: points,
            gateWidthMeters: 24,
            isBuiltIn: true
        )
        track.id = UUID(uuidString: "11111111-1111-1111-1111-111111111102")!
        return track
    }()

    /// Circuit de Nevers Magny-Cours (4.411 km)
    static let magnyCours: Track = {
        let coords: [(Double, Double)] = [
            (46.86415, 3.16360), // Start/Finish
            (46.86695, 3.16520), // Grande Courbe
            (46.86895, 3.16340), // Estoril
            (46.86830, 3.15750), // Golf straight
            (46.86680, 3.15380), // Adélaïde hairpin
            (46.86640, 3.15790), // Exit Adélaïde
            (46.86505, 3.15880), // Nürburgring chicane
            (46.86390, 3.15660), // 180° hairpin
            (46.86245, 3.15810), // Imola chicane
            (46.86065, 3.15970), // Château d'Eau
            (46.86170, 3.16260), // Lycée entry
            (46.86045, 3.16420), // Lycée hairpin
            (46.86235, 3.16310)  // Chicane finale
        ]
        let points = coords.map { TrackPoint(latitude: $0.0, longitude: $0.1) }
        var track = Track.makeFromPoints(
            name: "Circuit de Magny-Cours",
            country: "France",
            trackType: .circuit,
            points: points,
            gateWidthMeters: 26,
            isBuiltIn: true
        )
        track.id = UUID(uuidString: "11111111-1111-1111-1111-111111111103")!
        return track
    }()

    /// Circuit de Bresse (3.000 km)
    static let circuitDeBresse: Track = {
        let coords: [(Double, Double)] = [
            (46.59790, 5.27470), // Start/Finish
            (46.60120, 5.27760), // Virage 1
            (46.60205, 5.27620), // Pif-paf nord
            (46.60030, 5.27430), // Courbe intérieure
            (46.60140, 5.27210), // Épingle ouest
            (46.59985, 5.27095), // Descente sud
            (46.59760, 5.27230), // Double gauche
            (46.59655, 5.27125), // Épingle sud
            (46.59555, 5.27310), // Retour ligne droite
            (46.59660, 5.27410)  // Sortie dernier virage
        ]
        let points = coords.map { TrackPoint(latitude: $0.0, longitude: $0.1) }
        var track = Track.makeFromPoints(
            name: "Circuit de Bresse",
            country: "France",
            trackType: .circuit,
            points: points,
            gateWidthMeters: 22,
            isBuiltIn: true
        )
        track.id = UUID(uuidString: "11111111-1111-1111-1111-111111111104")!
        return track
    }()

    /// Circuit de Spa-Francorchamps (7.004 km)
    static let spaFrancorchamps: Track = {
        let coords: [(Double, Double)] = [
            (50.43720, 5.97135), // F1 Start/Finish
            (50.43575, 5.97370), // La Source
            (50.44080, 5.96935), // Eau Rouge
            (50.44365, 5.96690), // Raidillon
            (50.44880, 5.96340), // Kemmel straight
            (50.45195, 5.96450), // Les Combes
            (50.45015, 5.96840), // Malmedy / Bruxelles
            (50.44840, 5.96720), // Bruxelles hairpin
            (50.44545, 5.96925), // Speaker's Corner
            (50.44375, 5.97290), // Pouhon
            (50.44525, 5.97650), // Campus / Fagnes
            (50.44340, 5.97980), // Stavelot
            (50.44095, 5.97810), // Blanchimont approach
            (50.43845, 5.97460), // Blanchimont
            (50.43680, 5.97220)  // Bus Stop Chicane
        ]
        let points = coords.map { TrackPoint(latitude: $0.0, longitude: $0.1) }
        var track = Track.makeFromPoints(
            name: "Spa-Francorchamps",
            country: "Belgique",
            trackType: .circuit,
            points: points,
            gateWidthMeters: 28,
            isBuiltIn: true
        )
        track.id = UUID(uuidString: "11111111-1111-1111-1111-111111111105")!
        return track
    }()
}
