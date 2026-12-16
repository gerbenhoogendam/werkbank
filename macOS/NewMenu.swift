import AppKit
import SwiftUI

/// Wat het plusje rechtsboven kan maken.
enum NewItem: Int, CaseIterable, Identifiable {
    case mail, event, contact, task

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .mail: "Nieuwe mail"
        case .event: "Nieuwe afspraak"
        case .contact: "Nieuw contact"
        case .task: "Nieuwe taak"
        }
    }

    var symbol: String {
        switch self {
        case .mail: "square.and.pencil"
        case .event: "calendar.badge.plus"
        case .contact: "person.crop.circle.badge.plus"
        case .task: "checklist"
        }
    }

    @MainActor func open() {
        switch self {
        case .mail:
            DefaultMailApp.composeNew()
        case .event:
            // Het eerstvolgende hele uur, een uur lang.
            let start = Calendar.current.nextDate(after: Date(), matching: DateComponents(minute: 0),
                                                  matchingPolicy: .nextTime) ?? Date()
            PanelStore.shared.open(.newEvent(start: start, end: start.addingTimeInterval(3600)))
        case .contact:
            let nav = AddressBookNavigation.shared
            nav.tab = .contacts
            nav.editing = .some(nil)
            if WindowViews.shared.addressBook != WindowViews.shared.here { WindowRouter.showAddressBook() }
        case .task:
            QuickEntryController.shared.show(task: true)
        }
    }
}

/// Het plusje rechtsboven: een glazen lijst die uit de knop groeit. ↑ en ↓ kiezen, ↩ opent, Esc of een klik ernaast
/// sluit.
struct NewMenu: View {
    @Binding var isOpen: Bool
    @State private var selected = NewItem.mail
    @State private var monitor: Any?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.opacity(0.001)
                .contentShape(Rectangle())
                .onTapGesture { close() }
            VStack(spacing: 2) {
                ForEach(NewItem.allCases) { item in
                    row(item)
                }
            }
            .padding(6)
            .frame(width: 214)
            .background(GlasSheen(shape: RoundedRectangle(cornerRadius: 22, style: .continuous)))
            .padding(.top, 6)
            .padding(.trailing, 10)
        }
        .onAppear { listen() }
        .onDisappear {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }

    private func row(_ item: NewItem) -> some View {
        let on = item == selected
        return Button { choose(item) } label: {
            HStack(spacing: 10) {
                Image(systemName: item.symbol)
                    .font(.werk(size: 14, weight: .medium))
                    .foregroundStyle(on ? ThingsColor.accent : ThingsColor.textSecondary)
                    .frame(width: 20)
                Text(item.title)
                    .font(.werk(size: 14, weight: .medium))
                    .foregroundStyle(ThingsColor.textPrimary)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            .background(Capsule().fill(on ? ThingsColor.accent.opacity(0.14) : Color.clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { if $0 { selected = item } }
    }

    private func listen() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let all = NewItem.allCases
            switch event.keyCode {
            case 125: selected = all[min(selected.rawValue + 1, all.count - 1)]   // ↓
            case 126: selected = all[max(selected.rawValue - 1, 0)]               // ↑
            case 36, 76: choose(selected)                                         // ↩
            case 53: close()                                                      // Esc
            default: return event
            }
            return nil
        }
    }

    private func choose(_ item: NewItem) {
        close()
        item.open()
    }

    private func close() {
        withAnimation(.easeOut(duration: 0.15)) { isOpen = false }
    }
}
