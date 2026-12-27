//
//  FirstRunReference.swift
//  Wahj
//
//  First-run UX reference (preview only, not connected to the app): what Home actually
//  shows today for a brand-new account with zero habits, next to two proposed replacements
//  for that exact state. Nothing here changes the real Home (Lujain/lujainbgview.swift),
//  onboarding, Skip, or star-assignment/progression logic.
//
//  Confirmed product rule (2026-12-26, re-verified against Shared/HabitProgress.swift and
//  the README): Little Dipper is automatically everyone's first constellation — it is never
//  a user choice, Skip or not. A next constellation can only be chosen after the current one
//  is fully complete. The empty state below reflects that honestly: it invites the first
//  habit, not a star decision that doesn't exist yet at this stage.
//
//  "Current" reuses the real HomeConstellationCard at index 0 / 0 points — the literal
//  values a fresh, habit-less account shows today — so it's not a guess, it's the actual component.
//

import SwiftUI

// MARK: - Current: what Skip leaves on Home today

struct FirstRunCurrentReference: View {
    var body: some View {
        ZStack {
            HomeReferencePalette.current.background.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("مساء الخير يا لميس")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(HomeReferencePalette.current.text)
                        Text("الخميس، ٢٦ ديسمبر")
                            .font(.footnote)
                            .foregroundStyle(HomeReferencePalette.current.textSecondary)
                    }
                    Spacer()
                    // لا نجمة نُجيمة هنا: الشرط الحقيقي (habits.isEmpty) يخفيها بالضبط هنا.
                }

                // القيم الحقيقية اللي يتركها «تخطي»: index 0, points 0 — مو تقريب.
                HomeConstellationCard(index: 0, points: 0, nextUnlocked: true)

                Text("لسى ما ضفت عادات")
                    .font(.subheadline)
                    .foregroundStyle(HomeReferencePalette.current.textSecondary)

                Spacer()
            }
            .padding(20)
        }
    }
}

// MARK: - Proposed: an honest, warm "not started yet" state

struct FirstRunProposedReference: View {
    var body: some View {
        ZStack {
            HomeReferencePalette.current.background.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("مساء الخير يا لميس")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(HomeReferencePalette.current.text)
                        Text("الخميس، ٢٦ ديسمبر")
                            .font(.footnote)
                            .foregroundStyle(HomeReferencePalette.current.textSecondary)
                    }
                    Spacer()
                    // نُجيمة حاضرة حتى بدون عادات — مو مشروطة باختفائها هنا.
                    Image("starWink")
                        .resizable().scaledToFit()
                        .frame(width: 30, height: 30)
                }

                emptySkyCard
                    .frame(minHeight: 260)

                Spacer()
            }
            .padding(20)
        }
    }

    // لا تسمية مجموعة ولا «٠ / ١٠٠ نقطة»: لا شي اتفق عليه بعد. الدعوة واحدة وواضحة.
    // Najima gets the same orbit motif a real in-progress constellation earns (OrbitRings,
    // reused verbatim from MySkyView) plus a quiet starfield (DistantStars, also reused) —
    // she's not floating alone in a blank box, she's waiting at the center of a sky that's
    // already quietly alive, foreshadowing what the real orbit looks like once a star lights up.
    private var emptySkyCard: some View {
        ZStack {
            ConstellationCardBackground(seed: 99)

            TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                DistantStars(time: t, moving: true, shootingStars: false)
            }
            .accessibilityHidden(true)

            VStack(spacing: 16) {
                ZStack {
                    Circle()
                        .fill(RadialGradient(colors: [AppTheme.gold.opacity(0.28), .clear],
                                             center: .center, startRadius: 0, endRadius: 85))
                        .frame(width: 170, height: 170)

                    TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { context in
                        let angle = context.date.timeIntervalSinceReferenceDate
                            .truncatingRemainder(dividingBy: 30) / 30 * 360
                        OrbitRings(rotation: angle)
                            .frame(width: 150, height: 150)
                            .opacity(0.55)
                    }
                    .accessibilityHidden(true)

                    AnimatedStar(imageName: "starWink", size: 104)
                }
                .padding(.top, 4)

                VStack(spacing: 6) {
                    Text("سماؤك لسا فاضية")
                        .font(.system(size: 21, weight: .bold))
                        .foregroundStyle(AppTheme.onSky)
                    // لا ادّعاء باختيار نجمة: الدب الأصغر معيّن تلقائيًا للجميع (2026-12-26،
                    // تصحيحها) — الدعوة الوحيدة الحقيقية هنا هي أول عادة.
                    Text("ضيفي أول عادة وخلي الدب الأصغر يبدأ يضيء")
                        .font(.system(size: 14))
                        .foregroundStyle(AppTheme.onSkySecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 12)
                }

                // يفتح AddHabitView مباشرة (الدب الأصغر معيّن تلقائيًا أصلًا منذ الإعداد؛ لا
                // شي يُعيَّن أو يتغيّر هنا — 2026-12-26، تصحيح التسلسل).
                Button {
                } label: {
                    Text("أضيفي أول عادة")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(AppTheme.background)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(AppTheme.accent, in: Capsule())
                }
                .buttonStyle(.plain)
                .compositingGroup()
                .shadow(color: AppTheme.accentShadow, radius: 0, y: 5)
                .padding(.horizontal, 16)
                .padding(.top, 2)
            }
            .padding(.vertical, 24)
            .padding(.horizontal, 20)
        }
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .overlay {
            RoundedRectangle(cornerRadius: 22)
                .stroke(AppTheme.onSkyAccent.opacity(0.2), lineWidth: 1)
        }
        .environment(\.layoutDirection, appLayoutDirection)
    }
}

// MARK: - Proposed, integrated: no enclosing card, sits directly on Home's real background

// Same content as the card version above, but with the box removed: Najima, her glow and
// orbit sit directly on StarryBackground (Home's own real background, reused verbatim — not
// approximated), at the same vertical position and roughly the same footprint
// HomeConstellationCard occupies, so the later swap to the real card doesn't jump the layout.
struct FirstRunProposedIntegratedReference: View {
    var body: some View {
        ZStack {
            StarryBackground()

            VStack(alignment: .leading, spacing: 12) {
                header
                Spacer(minLength: 6)
                najimaBlock
                Spacer(minLength: 6)
                Spacer()
            }
            .padding(20)
        }
    }

    // يطابق DashboardHeader الحقيقي حرفيًا (Lujain/lujainbgview.swift:273-285):
    // .title bold للتحية، .headline medium بلون Theme.pink.opacity(0.8) للتاريخ —
    // مو تقريب بحجم مختلف (2026-12-26، لتطابق هوية الرئيسية الفعلية).
    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("مساء الخير يا لميس")
                    .font(.title)
                    .bold()
                    .foregroundStyle(AppTheme.text)
                Text("الخميس، ٢٦ ديسمبر")
                    .font(.headline)
                    .fontWeight(.medium)
                    .foregroundStyle(Theme.pink.opacity(0.8))
            }
            Spacer()
            Image("starWink")
                .resizable().scaledToFit()
                .frame(width: 30, height: 30)
        }
    }

    // الحلقة نفسها (OrbitRings) بدون تعديل — إضافة واحدة فقط: شرارة ذهبية صغيرة تدور
    // بنفس زاوية الحلقة بالضبط، كأول نور يسافر على المدار قبل ما تختار عادتك الأولى؛
    // تربط المدار بلحظة البداية بدل ما يبان زخرفة عامة فاضية (2026-12-26، تنقيحها).
    private var najimaOrbit: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { context in
            let angle = context.date.timeIntervalSinceReferenceDate
                .truncatingRemainder(dividingBy: 26) / 26 * 360
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [AppTheme.gold.opacity(0.26), .clear],
                                         center: .center, startRadius: 0, endRadius: 95))
                    .frame(width: 190, height: 190)

                OrbitRings(rotation: angle)
                    .frame(width: 165, height: 165)
                    .opacity(0.5)

                Circle()
                    .fill(AppTheme.gold)
                    .frame(width: 7, height: 7)
                    .shadow(color: AppTheme.gold.opacity(0.9), radius: 4)
                    .offset(x: 78)
                    .rotationEffect(.degrees(angle - 12))
                    .accessibilityHidden(true)

                AnimatedStar(imageName: "starWink", size: 112)
            }
        }
        .accessibilityHidden(true)
    }

    private var najimaText: some View {
        VStack(spacing: 5) {
            Text("سماؤك لسا فاضية")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(AppTheme.text)
            // عربية خليجية طبيعية، مختصرة: لا ادّعاء باختيار نجمة (الدب الأصغر معيّن
            // تلقائيًا للجميع) ولا صياغة "خلّي...يبدأ" الأطول (2026-12-26، مراجعة الصياغة).
            Text("ضيفي أول عادة ويضيء أول نجم بالدب الأصغر")
                .font(.system(size: 14))
                .foregroundStyle(AppTheme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 24)
        }
    }

    // يفتح AddHabitView مباشرة — الدب الأصغر معيّن تلقائيًا أصلًا؛ لا شي يُعيَّن أو
    // يتغيّر هنا (2026-12-26، تصحيح التسلسل).
    private var startButton: some View {
        Button {
        } label: {
            Text("أضيفي أول عادة")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(AppTheme.background)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(AppTheme.accent, in: Capsule())
        }
        .buttonStyle(.plain)
        .compositingGroup()
        .shadow(color: AppTheme.accentShadow, radius: 0, y: 5)
        .padding(.horizontal, 28)
    }

    private var najimaBlock: some View {
        VStack(spacing: 14) {
            najimaOrbit
            najimaText
            startButton
        }
    }
}

#Preview("Current: Skip without choosing") {
    FirstRunCurrentReference()
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(.dark)
}

#Preview("Proposed: card version") {
    FirstRunProposedReference()
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(.dark)
}

// مقارنة أمانة: صفحة HomeView الحقيقية بدون أي تعديل، مع حساب فعليًا فاضٍ (HabitStore(previewHabits: []))
// — مو تقريب، نفس الواجهة التي يشوفها المستخدم الحقيقي اليوم.
#Preview("Current production Home (real, empty account)") {
    HomeView()
        .environment(HabitStore(previewHabits: []))
}

#Preview("Proposed: integrated version") {
    FirstRunProposedIntegratedReference()
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(.dark)
}

// نفس المظهر الفعلي الافتراضي لصفحة Home الحقيقية أعلاه (بدون فرض الوضع الداكن):
// «سمائي» وحدها ليلية دائمًا؛ الرئيسية تتبع مظهر الجهاز/الحساب الفعلي.
#Preview("Proposed: integrated, light mode (matches real Home default)") {
    FirstRunProposedIntegratedReference()
        .environment(\.layoutDirection, .rightToLeft)
}
