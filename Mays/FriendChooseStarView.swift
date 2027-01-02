import SwiftUI
import os

// اختيار النجمة المشتركة ثم إرسال الدعوة.
// المجموعات بنفس الأسماء والرسومات الموجودة في «اختار نجمتك» (StarProgress وConstellationDrawing).
struct FriendChooseStarView: View {
    // The habit just drafted on the previous screen (Wahj/AddHabitView.swift's onCreateShared) —
    // name/icon/days only, never an existing personal habit looked up from HabitStore.
    let draft: SharedHabitDraft
    // وش يصير بعد ما تنرسل الدعوة (يجي من FriendsTab)
    let onFinish: (String) -> Void

    @Environment(HabitStore.self) private var store
    @Environment(JourneyService.self) private var service
    @Environment(\.dismiss) private var dismiss

    @State private var selected = 0
    @State private var isWorking = false
    @State private var errorMessage: String?

    var body: some View {
        ZStack {
            SpaceBackground()

            VStack(spacing: 16) {
                // زر الرجوع أول شي = على اليمين بالعربي، والسهم يأشر يمين
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.backward")
                            .font(.system(size: 18, weight: .semibold))
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("رجوع")
                    Text(byGender(male: String(localized: "اختار نجمتكم"), female: String(localized: "اختاروا نجمتكم")))
                        .scaledFont(size: 22, weight: .bold)
                    Spacer()
                }
                .foregroundStyle(AppTheme.text)
                .padding(.top, 8)

                Text("عادتكم: \(draft.name)")
                    .font(.footnote)
                    .foregroundStyle(AppTheme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                ScrollView {
                    VStack(spacing: 14) {
                        ForEach(StarProgress.names.indices, id: \.self) { index in
                            FriendStarCard(index: index, isSelected: selected == index)
                                .onTapGesture { selected = index }
                                .accessibilityAddTraits(.isButton)
                                .accessibilityAddTraits(selected == index ? .isSelected : [])
                        }
                    }
                    .padding(.bottom, 8)
                }
                .scrollIndicators(.hidden)

                // زر إرسال الدعوة: ينشئ الرحلة والدعوة ثم يفتح نافذة المشاركة
                Button(action: sendInvite) {
                    Group {
                        if isWorking {
                            ProgressView().tint(AppTheme.onAccent)
                        } else {
                            Text("التالي: إرسال الدعوة").bold()
                        }
                    }
                    .foregroundStyle(AppTheme.onAccent)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 56)
                    .background(AppTheme.accent, in: Capsule())
                }
                .disabled(isWorking)
                .padding(.bottom, 12)
            }
            .padding(.horizontal, 20)
        }
        .toolbar(.hidden, for: .navigationBar)
        .alert("ما قدرنا نرسل الدعوة", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("تمام", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func sendInvite() {
        journeyTrace("send invite tapped")
        isWorking = true
        // Transient only: built from the draft to satisfy createJourney(for:)'s existing
        // signature, never added to store.habits. createJourney() itself creates the real,
        // independent shared-habit record via HabitStore.addSharedHabit().
        let draftHabit = Habit(
            name: draft.name, icon: draft.icon, days: draft.days,
            reminderEnabled: false, reminderTime: .now, durationDays: 21, dailyGoal: 1
        )
        Task {
            defer { isWorking = false }
            do {
                let id = try await service.createJourney(for: draftHabit, constellationIndex: selected)
                let invite = try await service.createInvite(for: id)
                // نافذة المشاركة حقت ابل (Lamis/SystemShare.swift)، وبعدها تظهر الرحلة
                SystemShare.present(items: [InviteItem(invite: invite)]) { _ in
                    onFinish(id)
                }
            } catch {
                journeyTrace("send invite failed: \(error.localizedDescription)")
                errorMessage = friendsErrorMessage(error)
            }
        }
    }
}

// بطاقة مجموعة: نفس خلفية ورسم بطاقات «اختار نجمتك».
struct FriendStarCard: View {
    let index: Int
    let isSelected: Bool

    var body: some View {
        ZStack {
            ConstellationCardBackground(seed: index)

            VStack(alignment: .leading, spacing: 8) {
                ConstellationDrawing(index: index, progress: 1, locked: false)
                    .frame(height: 110)
                    .padding(.horizontal, 24)

                HStack {
                    Text(StarProgress.names[index])
                        .scaledFont(size: 18, weight: .bold)
                        .foregroundStyle(AppTheme.onSky)
                    Spacer()
                    if isSelected {
                        Text("مختارة")
                            .scaledFont(size: 11, weight: .semibold)
                            .foregroundStyle(AppTheme.onSkyAccentText)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 4)
                            .background(AppTheme.onSkyAccent, in: Capsule())
                    }
                }
                Text("١٠٠ نقطة لكل مجموعة")
                    .scaledFont(size: 11)
                    .foregroundStyle(AppTheme.onSkyAccent)
            }
            .padding(14)
        }
        .frame(minHeight: 200)
        // 200 pt as before (its background would otherwise fill all the space offered);
        // taller only when bigger text needs it.
        .fixedSize(horizontal: false, vertical: true)
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .overlay {
            RoundedRectangle(cornerRadius: 22)
                .stroke(isSelected ? AppTheme.onSkyAccent : AppTheme.onSkyAccent.opacity(0.12), lineWidth: isSelected ? 2 : 1)
        }
        .environment(\.layoutDirection, appLayoutDirection)
    }
}

#Preview {
    NavigationStack {
        FriendChooseStarView(draft: SharedHabitDraft(name: "قراءة", icon: "book", days: Set(0...6))) { _ in }
    }
    .environment(HabitStore.preview)
    .environment(JourneyService())
}
