import SwiftData
import SwiftUI

/// Kleine ronde afvinkknop voor een subtaak (op de kaart en in het detailvenster).
struct SubtaskCheckbox: View {
    let isDone: Bool
    let action: () -> Void

    var body: some View {
        if ThemeStore.shared.look == .glas {
            // Glas: het ronde glasvinkje van de kaarten.
            GlassCheckbox(isOn: Binding(get: { isDone }, set: { _ in withAnimation(.easeOut(duration: 0.15)) { action() } }),
                          box: 12, circle: true, subtle: true)
                .frame(width: 22, height: 22)
                .accessibilityLabel(isDone ? "Subtaak afgerond, tik om te heropenen" : "Subtaak afronden")
        } else {
            plain
        }
    }

    private var plain: some View {
        Button {
            withAnimation(.easeOut(duration: 0.15)) { action() }
        } label: {
            ZStack {
                Circle()
                    .strokeBorder(isDone ? Color.clear : ThingsColor.checkboxStroke, lineWidth: 1.2)
                if isDone {
                    Circle().fill(ThingsColor.accent)
                    Image(systemName: "checkmark")
                        .font(.werk(size: 7, weight: .bold))
                        .foregroundStyle(ThingsColor.onAccent)
                }
            }
            .frame(width: 12, height: 12)
            .frame(width: 22, height: 22)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isDone ? "Subtaak afgerond, tik om te heropenen" : "Subtaak afronden")
    }
}

/// De geopende taak: titel, klant, notities en subtaken. Wijzigingen worden direct bewaard.
struct TaskDetailView: View {
    @Bindable var card: TodoCard

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var subtasks: [Subtask]

    @State private var title = ""
    @State private var label = ""
    @State private var logoDomain = ""
    @State private var newSubtask = ""
    @State private var showsMail = false
    @FocusState private var newSubtaskFocused: Bool

    init(card: TodoCard) {
        self.card = card
        let id = card.id
        _subtasks = Query(filter: #Predicate<Subtask> { $0.cardID == id }, sort: \Subtask.sortOrder)
    }

    private var glas: Bool { ThemeStore.shared.look == .glas }

    var body: some View {
        // Glas: de knoppen en vinkjes zijn glas, en glas moet weten op welk vlak het ligt.
        if glas {
            content.glassSurface(ThemeStore.shared.rgb(.surface))
        } else {
            content
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    notesSection
                    subtasksSection
                    if let text = card.bodyText, !text.isEmpty { mailSection(text) }
                }
                .padding(20)
            }
            Rectangle().fill(ThingsColor.separator).frame(height: 1)
            HStack {
                Spacer()
                if glas {
                    GlassButton(material: .tinted(ThemeStore.shared.rgb(.accent)), size: .sm, foreground: ThingsColor.onAccent,
                                action: close) {
                        Text("Klaar").font(.werk(size: 13, weight: .semibold))
                    }
                    // Een glasknop kent geen sneltoets: ↩ via een onzichtbare knop.
                    .background { Button("", action: close).keyboardShortcut(.defaultAction).opacity(0).accessibilityHidden(true) }
                } else {
                    Button("Klaar", action: close)
                        .keyboardShortcut(.defaultAction)
                        .werkProminent()
                }
            }
            // Zelfde inspringing als de inhoud erboven.
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .background(ThingsColor.backgroundContent)
        .scrollIndicators(.never)
        #if os(macOS)
        .frame(minWidth: 480, idealWidth: 520, minHeight: 560)
        #endif
        .onAppear {
            title = card.title
            label = card.clientLabel ?? ""
            logoDomain = card.logoDomain ?? ""
        }
        // Ook bewaren als het venster op een andere manier sluit (iOS: omlaag vegen).
        .onDisappear { commitHeader() }
    }

    private func close() {
        commitHeader()
        dismiss()
    }

    // MARK: Kop

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Titel", text: $title, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.werk(size: 20, weight: .semibold))
                .foregroundStyle(ThingsColor.textPrimary)
            // Het domein voor het logo is niet in te vullen (het logo komt vanzelf of niet); wat er stond blijft bewaard.
            labeledField("Klant", text: $label)
            if let sender = card.senderLine {
                Text(sender)
                    .thingsFont(.metadata)
                    .foregroundStyle(ThingsColor.textSecondary)
                    .textSelection(.enabled)
            }
        }
    }

    private func labeledField(_ name: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.werk(size: 12, weight: .semibold)).foregroundStyle(Color.fieldLabel)
            if glas {
                TextField("", text: text)
                    .accessibilityLabel(name)
                    .textFieldStyle(.plain)
                    .font(.werk(size: 13))
                    .padding(.horizontal, 14)
                    .frame(height: 32)
                    .background(glasField(radius: 16))
            } else {
                TextField(name, text: text)
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
            }
        }
    }

    /// Glas: een wit vlak met een rand van 8 %, zoals de velden van het afspraakvenster.
    /// Een veld van één regel heeft ronde einden (straal = halve hoogte); een groter vak een ruime ronding.
    private func glasField(radius: CGFloat = 14) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return shape.fill(ThingsColor.cardBackground).overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
    }

    // MARK: Notities

    private var notesSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Notities").font(.werk(size: 12, weight: .semibold)).foregroundStyle(Color.fieldLabel)
            TextEditor(text: $card.notes)
                .font(.werk(size: 13))
                .scrollContentBackground(.hidden)
                // Glas: de tekst begint op de lijn van het veld Klant erboven (14, waarvan 5 van het tekstvak zelf).
                .padding(.horizontal, glas ? 9 : 6)
                .padding(.vertical, glas ? 8 : 6)
                .frame(minHeight: 110)
                .background {
                    if glas {
                        glasField()
                    } else {
                        RoundedRectangle(cornerRadius: ThingsMetrics.selectionRadius, style: .continuous)
                            .fill(ThingsColor.backgroundSidebar)
                    }
                }
        }
    }

    // MARK: Subtaken

    private var subtasksSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Subtaken").font(.werk(size: 12, weight: .semibold)).foregroundStyle(Color.fieldLabel)
                if !subtasks.isEmpty {
                    Text("\(subtasks.filter(\.isDone).count)/\(subtasks.count)")
                        .thingsFont(.metadata)
                        .foregroundStyle(ThingsColor.textSecondary)
                        .monospacedDigit()
                }
            }
            ForEach(subtasks) { subtask in
                SubtaskEditRow(subtask: subtask)
            }
            HStack(spacing: 6) {
                Image(systemName: "plus")
                    .font(.werk(size: 11, weight: .semibold))
                    .foregroundStyle(ThingsColor.accent)
                    .frame(width: 22, height: 22)
                TextField(glas ? "" : "Nieuwe subtaak", text: $newSubtask)
                    .accessibilityLabel("Nieuwe subtaak")
                    .textFieldStyle(.plain)
                    .thingsFont(.notes)
                    .focused($newSubtaskFocused)
                    .onSubmit(addSubtask)
            }
        }
    }

    private func addSubtask() {
        BoardService.addSubtask(to: card, title: newSubtask, in: context)
        newSubtask = ""
        newSubtaskFocused = true   // direct de volgende
    }

    // MARK: Mail

    private func mailSection(_ text: String) -> some View {
        DisclosureGroup(isExpanded: $showsMail) {
            Text(text)
                .font(.werk(size: 12))
                .foregroundStyle(ThingsColor.textSecondary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6)
        } label: {
            Text("Mailtekst").thingsFont(.heading).foregroundStyle(ThingsColor.textPrimary)
        }
    }

    // MARK: Bewaren

    /// Titel, klant en logo gaan via `BoardService.update`, zodat de koppeltabel domein → klant ook wordt bijgewerkt.
    private func commitHeader() {
        guard title != card.title || label != (card.clientLabel ?? "") || logoDomain != (card.logoDomain ?? "") else {
            try? context.save()
            return
        }
        BoardService.update(card, title: title, label: label, logoDomain: logoDomain, in: context)
    }
}

/// Eén subtaak in het detailvenster: afvinken, titel aanpassen, verwijderen.
private struct SubtaskEditRow: View {
    @Bindable var subtask: Subtask
    @Environment(\.modelContext) private var context

    var body: some View {
        HStack(spacing: 6) {
            SubtaskCheckbox(isDone: subtask.isDone) { BoardService.toggle(subtask, in: context) }
            TextField("Subtaak", text: $subtask.title)
                .textFieldStyle(.plain)
                .thingsFont(.notes)
                .strikethrough(subtask.isDone)
                .foregroundStyle(subtask.isDone ? ThingsColor.textSecondary : ThingsColor.textPrimary)
            Button {
                BoardService.delete(subtask, in: context)
            } label: {
                Image(systemName: "xmark")
                    .font(.werk(size: 10, weight: .semibold))
                    .foregroundStyle(ThingsColor.textTertiary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Subtaak verwijderen")
            .accessibilityLabel("Verwijder subtaak \(subtask.title)")
        }
    }
}
