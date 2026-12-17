/// De klantversie (configuratie Klant, vlag KLANT): de Mac-app zonder de eigen onderdelen van de eigenaar (tijd
/// schrijven, klanten, Claude, inspreken, verbeteringen, "GH:" in de agenda). Een gewone `Bool`, zodat beide builds
/// dezelfde code compileren.
enum Klantversie {
    #if KLANT
    static let aan = true
    #else
    static let aan = false
    #endif
}
