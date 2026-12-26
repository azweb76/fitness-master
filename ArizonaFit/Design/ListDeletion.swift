import SwiftUI

struct ListDeletion<Item> {
    let item: Item
    let name: String
    let generation: UUID
}

extension View {
    @MainActor
    func confirmListDeletion<Item>(
        _ pending: Binding<ListDeletion<Item>?>,
        training: TrainingStore,
        message: LocalizedStringKey,
        delete: @escaping (Item) -> Void
    ) -> some View {
        confirmationDialog("Delete \(pending.wrappedValue?.name ?? "")?", isPresented: Binding(
            get: { pending.wrappedValue != nil },
            set: { if !$0 { pending.wrappedValue = nil } }
        ), titleVisibility: .visible, presenting: pending.wrappedValue) { request in
            Button("Delete", role: .destructive) {
                guard request.generation == training.generation else { return }
                delete(request.item)
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(message)
        }
    }
}
