import SwiftUI

/// Klantversie: rechtsonder, op de plek van Tijd schrijven, de agenda's. Aan/uit is dezelfde keuze als de chips boven
/// de agenda (`SettingsKey.agendaHidden`, ook voor de maandagenda); de gesleepte volgorde (`SettingsKey.agendaOrder`)
/// houdt `CalendarService` aan. Alles lokaal.
struct AgendaLijst: View {
    @AppStorage(SettingsKey.agendaHidden) private var hiddenRaw = ""
    @AppStorage(SettingsKey.hiddenCalendars) private var disabledRaw = ""
    @AppStorage(SettingsKey.agendaOrder) private var orderRaw = ""
    private let service = CalendarService.shared
    private static let rowHeight: CGFloat = 30

    var body: some View {
        let look = ThemeStore.shared.look
        let disabled = AppSettings.parseHidden(disabledRaw)
        // Alleen agenda's die in Voorkeuren aan staan, net als de chips.
        let calendars = service.calendars.filter { !disabled.contains($0.id) }
        let hidden = AppSettings.parseHidden(hiddenRaw)
        VStack(alignment: .leading, spacing: 0) {
            Text("Agenda's")
                .font(.werk(size: 15, weight: .semibold))
                .foregroundStyle(ThingsColor.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            List {
                ForEach(calendars) { calendar in
                    row(calendar, isOn: !hidden.contains(calendar.id))
                        .listRowInsets(EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                .onMove { move(calendars, from: $0, to: $1) }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, Self.rowHeight)
            // Het glazen vlak zo hoog als de regels (scrollen als ze er niet in passen).
            .frame(maxHeight: CGFloat(calendars.count) * Self.rowHeight + 8)
            .padding(.vertical, 4)
            .background {
                if look == .glas {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(ThemeStore.shared.isDark ? Color.white.opacity(0.06) : Color.white.opacity(0.78))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(ThemeStore.shared.isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.05)))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.horizontal, 12)
            Spacer(minLength: 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // Glas: het vervagende raster onder de lijst, zoals onder Tijd schrijven.
        .background {
            WindowGradient.inner(ThingsColor.timeListBackground)
            if look == .glas {
                GeometryReader { g in
                    GlassSpanGrid(size: g.size, color: GlassPalette(dark: ThemeStore.shared.isDark).gridLine)
                }
            }
        }
    }

    /// Kleur, naam en rechts het glazen vinkje; de hele regel zet de agenda aan of uit.
    private func row(_ calendar: AgendaCalendar, isOn: Bool) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(calendar.color)
                .frame(width: 10, height: 10)
            Text(calendar.title)
                .font(.werk(size: 13))
                .foregroundStyle(isOn ? ThingsColor.textPrimary : ThingsColor.textSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            GlassCheckbox(isOn: Binding(get: { isOn }, set: { if $0 != isOn { toggle(calendar.id) } }), box: 18)
        }
        .frame(height: Self.rowHeight)
        .contentShape(Rectangle())
        .onTapGesture { toggle(calendar.id) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Agenda \(calendar.title)")
        .accessibilityValue(isOn ? "zichtbaar" : "verborgen")
        .accessibilityAddTraits(.isToggle)
        .accessibilityAction { toggle(calendar.id) }
    }

    private func toggle(_ id: String) {
        var ids = AppSettings.parseHidden(hiddenRaw)
        if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
        hiddenRaw = ids.sorted().joined(separator: ",")
    }

    /// De zichtbare regels in de nieuwe volgorde, de agenda's die in Voorkeuren uit staan erachter.
    private func move(_ shown: [AgendaCalendar], from source: IndexSet, to destination: Int) {
        var ids = shown.map(\.id)
        ids.move(fromOffsets: source, toOffset: destination)
        let rest = service.calendars.map(\.id).filter { !ids.contains($0) }
        orderRaw = (ids + rest).joined(separator: ",")
        service.settingsChanged()
    }
}
