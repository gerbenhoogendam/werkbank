import SwiftUI
import WerkbankCore

/// Het bewerkblad dat vanuit een afspraak opent (wijzigen of dupliceren).
struct AgendaEditorStart: Identifiable {
    let id = UUID()
    let mode: AgendaEventEditor.Mode
}

/// Een afspraak bekijken: titel, tijd, plaats (navigeren), notities en deelnemers; wijzigen, dupliceren, verwijderen,
/// tijd schrijven of openen in Agenda.
struct AgendaEventSheet: View {
    let event: AgendaEvent
    /// Sluit het blad en opent daarna de tijdinvoer.
    let onWriteTime: () -> Void

    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState

    @State private var editor: AgendaEditorStart?
    /// Bewaard in het bewerkblad: dit blad toont dan oude gegevens en gaat ook dicht.
    @State private var savedInEditor = false
    @State private var confirmDelete = false
    @State private var confirmDone = false
    @State private var failure: String?

    /// Staat de afspraak in een agenda die je kunt wijzigen?
    private var canModify: Bool {
        CalendarService.shared.writableCalendars.contains { $0.id == event.calendarID }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        // Glas: de agenda staat al in de kaart en verwijderen staat onderin bij de duim.
                        if !Ph.isGlas { HStack(alignment: .center) {
                            PhEyebrow(text: event.calendarTitle)
                            Spacer(minLength: 8)
                            if canModify {
                                asksDelete(Button {
                                    confirmDelete = true
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(PhIconButtonStyle(size: 40))
                                .accessibilityLabel("Verwijder"))
                            }
                        } }
                        Text(event.title.phCaps)
                            .font(Ph.poster(40))
                            .foregroundStyle(Ph.ink)
                            .lineLimit(3)
                            .minimumScaleFactor(0.6)
                            .padding(.bottom, -4)
                        if !event.isAllDay {
                            HStack(alignment: .lastTextBaseline, spacing: 10) {
                                Text("\(DutchDate.time(event.start)) – \(DutchDate.time(event.end))")
                                    .font(Ph.poster(28))
                                    .foregroundStyle(Ph.ink)
                                PhCaps(text: Billing.formatHM(event.end.timeIntervalSince(event.start)), size: 10.5)
                            }
                        }
                    }
                    details
                    if let notes = event.notes { notesCard(notes) }
                    if !event.attendees.isEmpty { attendeesCard }
                    if let failure {
                        Text(failure)
                            .font(Ph.text(13, .medium))
                            .foregroundStyle(Ph.danger)
                    }
                }
                .padding(.horizontal, Ph.isGlas ? PhSize.pad : 20)
                .padding(.top, 24)
                .padding(.bottom, 16)
            }
            if Ph.isGlas { glasActions } else { actions }
        }
        .background(Ph.paper.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationBackground { PhPaper() }
        .presentationDragIndicator(.visible)
        .sheet(item: $editor, onDismiss: {
            if savedInEditor { dismiss() }
        }) { start in
            AgendaEventEditor(mode: start.mode) { savedInEditor = true }
                .phDetents([.large])
                .presentationBackground { PhPaper() }
        }
    }

    /// De vraag hangt aan de knop en groeit daaruit, bij de duim.
    private func asksDelete(_ button: some View) -> some View {
        button.confirmationDialog("Afspraak verwijderen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            if event.isRecurring {
                Button("Alleen deze", role: .destructive) { delete(thisAndFuture: false) }
                Button("Deze en alle volgende", role: .destructive) { delete(thisAndFuture: true) }
            } else {
                Button("Verwijder", role: .destructive) { delete(thisAndFuture: false) }
            }
            Button("Annuleer", role: .cancel) {}
        }
    }

    private func delete(thisAndFuture: Bool) {
        do {
            try CalendarService.shared.deleteEvent(event, thisAndFuture: thisAndFuture)
            appState.showToast("Afspraak verwijderd")
            dismiss()
        } catch {
            failure = error.localizedDescription
        }
    }

    /// Het vinkje: deze afspraak (bij een herhaling alleen deze keer) naar de agenda "Gedaan".
    private func markDone(in calendar: AgendaCalendar) {
        do {
            let undo = try CalendarService.shared.moveEvent(event, toCalendarID: calendar.id, thisAndFuture: false)
            if let undo { PhoneUndo.shared.show("Gedaan", detail: event.title, icon: "checkmark", undo: undo) }
            dismiss()
        } catch {
            failure = error.localizedDescription
        }
    }

    /// Route naar de plaats in de gekozen app (Voorkeuren › Agenda; standaard Waze).
    private func navigate(to location: String) {
        guard let url = PhoneNavigationApp.current.url(to: location) else { return }
        openURL(url)
    }

    private var timeText: String {
        let day = AgendaDates.dayAndMonth(event.start)
        if event.isAllDay { return Ph.isGlas ? "\(day) · hele dag" : "\(day) · HELE DAG" }
        if !AgendaDates.sameDay(event.start, event.end.addingTimeInterval(-1)) {
            return "\(day) \(DutchDate.time(event.start)) – \(AgendaDates.dayAndMonth(event.end)) \(DutchDate.time(event.end))"
        }
        // Glas: de tijden staan al groot onder de titel; hier alleen de dag.
        if Ph.isGlas { return day }
        return "\(day) · \(DutchDate.time(event.start)) – \(DutchDate.time(event.end))"
    }

    private var details: some View {
        VStack(spacing: 0) {
            PhFieldRow(label: Ph.isGlas ? "Dag" : "Tijd") {
                Text(timeText)
                    .font(Ph.text(14))
                    .monospacedDigit()
                    .foregroundStyle(Ph.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 12)
            }
            if let location = event.location {
                PhFieldRow(label: "Waar") {
                    Text(location)
                        .font(Ph.text(14))
                        .foregroundStyle(Ph.ink)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 12)
                    if Ph.isGlas {
                        Button { navigate(to: location) } label: { Image(systemName: "location.fill") }
                            .buttonStyle(PhIconButtonStyle(size: PhSize.rowSmall))
                            .accessibilityLabel("Navigeer")
                    } else {
                    Button {
                        navigate(to: location)
                    } label: {
                        Label(Ph.caps("NAVIGEER"), systemImage: "location.fill")
                            .labelStyle(.titleAndIcon)
                            .padding(.horizontal, 10)
                    }
                    .buttonStyle(PhSecondaryStyle(height: 34))
                    .fixedSize()
                    }
                }
            }
            PhFieldRow(label: "Agenda") {
                HStack(spacing: 8) {
                    PhRect(radius: Ph.isGlas ? 5 : 0).fill(event.color).frame(width: 10, height: 10)
                    Text(event.calendarTitle)
                        .font(Ph.text(14))
                        .foregroundStyle(Ph.ink)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
            if let organizer = event.organizer {
                PhFieldRow(label: "Van") {
                    Text(organizer)
                        .font(Ph.text(14))
                        .foregroundStyle(Ph.ink)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if let url = event.url {
                PhFieldRow(label: "Link") {
                    Button {
                        openURL(url)
                    } label: {
                        Text(url.host ?? url.absoluteString)
                            .font(Ph.text(14, .medium))
                            .foregroundStyle(Ph.tag)
                            .underline()
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .phFieldCard()
    }

    private func notesCard(_ notes: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            PhCaps(text: "Notities")
            Text(notes)
                .font(Ph.text(14))
                .foregroundStyle(Ph.ink)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .phCard()
        }
    }

    private var attendeesCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            PhCaps(text: "Deelnemers \(event.attendees.count)")
            VStack(spacing: 0) {
                ForEach(Array(event.attendees.enumerated()), id: \.offset) { index, name in
                    HStack(spacing: 10) {
                        PhAvatar(name: name, size: 28)
                        Text(name)
                            .font(Ph.text(14))
                            .foregroundStyle(Ph.ink)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .overlay(alignment: .bottom) {
                        if index < event.attendees.count - 1 { PhRect().fill(Ph.hair).frame(height: 1) }
                    }
                }
            }
            .phCard()
        }
    }

    /// Glas: alle handelingen als ronde iconen in één rij bij de duim; tijd schrijven is de ene blauwe.
    private var glasActions: some View {
        HStack(spacing: PhSize.gap) {
            if canModify {
                asksDelete(Button { confirmDelete = true } label: {
                    Image(systemName: "trash").foregroundStyle(Ph.danger)
                }
                .buttonStyle(PhIconButtonStyle(size: PhSize.row))
                .accessibilityLabel("Verwijder"))
            }
            Button { editor = AgendaEditorStart(mode: .duplicate(event)) } label: {
                Image(systemName: "plus.square.on.square")
            }
            .buttonStyle(PhIconButtonStyle(size: PhSize.row))
            .accessibilityLabel("Dupliceer")
            Button {
                let seconds = Int(event.start.timeIntervalSinceReferenceDate)
                if let url = URL(string: "calshow:\(seconds)") { openURL(url) }
            } label: { Image(systemName: "calendar") }
            .buttonStyle(PhIconButtonStyle(size: PhSize.row))
            .accessibilityLabel("In Agenda openen")
            // Zonder agenda "Gedaan" (de klantversie) hier de link naar Google Agenda, zoals op de Mac.
            if let done = CalendarService.shared.doneCalendar(for: event) {
                if canModify, event.calendarID != done.id {
                    Button {
                        // Deelnemers kunnen van hun agenda een afzegging krijgen: dan eerst vragen.
                        if event.attendees.isEmpty { markDone(in: done) } else { confirmDone = true }
                    } label: { Image(systemName: "checkmark") }
                    .buttonStyle(PhIconButtonStyle(size: PhSize.row))
                    .accessibilityLabel("Gedaan")
                    .confirmationDialog("Afspraak met deelnemers naar \(done.title)?", isPresented: $confirmDone,
                                        titleVisibility: .visible) {
                        Button("Naar \(done.title)") { markDone(in: done) }
                        Button("Annuleer", role: .cancel) {}
                    }
                }
            } else if let link = event.googleLink {
                Button { openURL(link) } label: { Image(systemName: "arrow.up.right.square") }
                    .buttonStyle(PhIconButtonStyle(size: PhSize.row))
                    .accessibilityLabel("Openen in Google Agenda")
            }
            if canModify {
                Button { editor = AgendaEditorStart(mode: .edit(event)) } label: { Image(systemName: "pencil") }
                    .buttonStyle(PhIconButtonStyle(size: PhSize.row))
                    .accessibilityLabel("Bewerk")
            }
            Spacer(minLength: 0)
            Button(action: onWriteTime) { Image(systemName: "clock") }
                .buttonStyle(PhActionCircleStyle())
                .accessibilityLabel("Tijd schrijven")
        }
        .padding(.horizontal, PhSize.pad)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private var actions: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Button {
                    editor = AgendaEditorStart(mode: .duplicate(event))
                } label: {
                    Label(Ph.caps("DUPLICEER"), systemImage: "plus.square.on.square")
                }
                .buttonStyle(PhSecondaryStyle())
                Button {
                    let seconds = Int(event.start.timeIntervalSinceReferenceDate)
                    if let url = URL(string: "calshow:\(seconds)") { openURL(url) }
                } label: {
                    Label(Ph.caps("IN AGENDA"), systemImage: "calendar")
                }
                .buttonStyle(PhSecondaryStyle())
            }
            HStack(spacing: 8) {
                if canModify {
                    Button(Ph.caps("BEWERK")) { editor = AgendaEditorStart(mode: .edit(event)) }
                        .buttonStyle(PhSecondaryStyle(height: 52))
                        .frame(width: 130)
                }
                Button(action: onWriteTime) {
                    Label(Ph.caps("TIJD SCHRIJVEN"), systemImage: "clock")
                }
                .buttonStyle(PhPrimaryStyle())
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(Ph.paper)
        .overlay(alignment: .top) { PhRect().fill(Ph.rule).frame(height: 2) }
    }
}
