import SwiftUI

struct AutomationDetailSheet: View {
    let automation: Automation
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            AutomationDetailView(automation: automation)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("Done") {
                            dismiss()
                        }
                        .foregroundColor(AppColors.accentPrimary)
                    }
                }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}
