//
//  CommentsSheetView.swift
//  Apex
//
//  Custom partial-height bottom sheet for an activity's comments — not a
//  system `.sheet`/`presentationDetents`, since the drag-to-dismiss needs a
//  hand-rolled 50%-of-sheet-height snap threshold rather than the system's
//  built-in detent snapping. Presented via `.fullScreenCover` with a clear
//  presentation background so the dimmed scrim + sheet read as one custom
//  overlay instead of a second opaque screen.
//

import SwiftUI

struct CommentsSheetView: View {
    var onTapPerson: ((UUID) -> Void)? = nil
    /// Called with the new total whenever `viewModel.comments` changes, so
    /// the feed card's badge (`ActivityCarSpotCard`) can stay in sync
    /// without waiting for `HomeViewModel`'s next full reload.
    var onCommentCountChange: ((Int) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @StateObject private var viewModel: CommentsViewModel
    @FocusState private var isComposerFocused: Bool

    /// Set when the user taps a comment's trash icon; drives the
    /// confirmation dialog. `nil` means no confirmation is showing.
    @State private var commentPendingDelete: ActivityComment?

    /// How far the sheet has been dragged down this gesture. Only ever
    /// positive — dragging up is clamped to 0 rather than letting the sheet
    /// overshoot past its resting position.
    @State private var dragOffset: CGFloat = 0

    /// Fraction of the screen height the sheet occupies at rest.
    private let heightFraction: CGFloat = 0.6
    /// Fraction of the sheet's own height a drag must cross before it snaps
    /// closed instead of springing back.
    private let dismissFraction: CGFloat = 0.5

    init(activityID: UUID, onTapPerson: ((UUID) -> Void)? = nil, onCommentCountChange: ((Int) -> Void)? = nil) {
        self.onTapPerson = onTapPerson
        self.onCommentCountChange = onCommentCountChange
        _viewModel = StateObject(wrappedValue: CommentsViewModel(activityID: activityID))
    }

    var body: some View {
        GeometryReader { geo in
            let sheetHeight = geo.size.height * heightFraction

            ZStack(alignment: .bottom) {
                Color.black.opacity(dimOpacity(sheetHeight: sheetHeight))
                    .ignoresSafeArea()
                    .onTapGesture { dismissWithSnap(sheetHeight: sheetHeight) }

                sheet(height: sheetHeight)
                    .offset(y: dragOffset)
            }
        }
        .presentationBackground(.clear)
        .task { await viewModel.load() }
        .onChange(of: viewModel.comments.count) { _, newCount in
            onCommentCountChange?(newCount)
        }
        .alert("Error", isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { viewModel.errorMessage = nil }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
        .confirmationDialog(
            "Delete this comment?",
            isPresented: Binding(
                get: { commentPendingDelete != nil },
                set: { if !$0 { commentPendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let comment = commentPendingDelete {
                    Task { await viewModel.delete(comment) }
                }
                commentPendingDelete = nil
            }
            Button("Cancel", role: .cancel) { commentPendingDelete = nil }
        } message: {
            Text("This can't be undone.")
        }
    }

    // MARK: - Sheet

    private func sheet(height: CGFloat) -> some View {
        VStack(spacing: 0) {
            grabber(sheetHeight: height)
            Divider().background(AppColor.border)
            commentList
            composer
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .background(AppColor.surface)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 22, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 22))
        .overlay(alignment: .top) {
            UnevenRoundedRectangle(topLeadingRadius: 22, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 22)
                .stroke(AppColor.border, lineWidth: 1)
        }
    }

    /// Handle + title row — the only part of the sheet the drag-to-dismiss
    /// gesture is attached to, so dragging here always dismisses/snaps
    /// while dragging inside the comment list still just scrolls it.
    private func grabber(sheetHeight: CGFloat) -> some View {
        VStack(spacing: 10) {
            Capsule()
                .fill(AppColor.textFaint.opacity(0.5))
                .frame(width: 40, height: 5)
                .padding(.top, 8)

            HStack {
                Text("Comments")
                    .font(.headline)
                    .foregroundColor(AppColor.textMain)
                Spacer()
                Button {
                    dismissWithSnap(sheetHeight: sheetHeight)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(AppColor.textMuted)
                        .frame(width: 26, height: 26)
                        .background(AppColor.raised)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
        }
        .padding(.bottom, 10)
        .contentShape(Rectangle())
        .gesture(dragGesture(sheetHeight: sheetHeight))
    }

    // MARK: - Comment list

    @ViewBuilder
    private var commentList: some View {
        SwiftUI.Group {
            if viewModel.isLoading && viewModel.comments.isEmpty {
                Spacer(minLength: 0)
                ProgressView().tint(AppColor.textFaint)
                Spacer(minLength: 0)
            } else if viewModel.comments.isEmpty {
                Spacer(minLength: 0)
                Text("No comments yet. Be the first to say something.")
                    .font(.subheadline)
                    .foregroundColor(AppColor.textFaint)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                Spacer(minLength: 0)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        ForEach(viewModel.comments) { comment in
                            CommentRow(
                                comment: comment,
                                isMine: viewModel.isMine(comment),
                                onTapPerson: commentPersonTapHandler,
                                onDelete: { commentPendingDelete = comment }
                            )
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 8)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        // Tapping anywhere in the list area (not just scrolling it) also
        // dismisses the keyboard — covers a tap that lands between rows or
        // on the empty/loading state, where there's nothing else to absorb
        // the tap.
        .onTapGesture { isComposerFocused = false }
    }

    // MARK: - Composer

    private var composer: some View {
        CommentComposerBar(draftText: $viewModel.draftText, isPosting: viewModel.isPosting, isFocused: $isComposerFocused) {
            Task { await viewModel.post() }
            isComposerFocused = false
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(AppColor.surface)
    }

    // MARK: - Drag-to-dismiss

    private func dragGesture(sheetHeight: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                dragOffset = max(0, value.translation.height)
            }
            .onEnded { value in
                if value.translation.height > sheetHeight * dismissFraction {
                    dismissWithSnap(sheetHeight: sheetHeight)
                } else {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        dragOffset = 0
                    }
                }
            }
    }

    private func dimOpacity(sheetHeight: CGFloat) -> Double {
        guard sheetHeight > 0 else { return 0.55 }
        let progress = 1 - Double(dragOffset / sheetHeight)
        return max(0, min(0.55, 0.55 * progress))
    }

    private func dismissWithSnap(sheetHeight: CGFloat) {
        isComposerFocused = false
        withAnimation(.easeIn(duration: 0.2)) {
            dragOffset = sheetHeight
        }
        Task {
            try? await Task.sleep(nanoseconds: 200_000_000)
            dismiss()
        }
    }

    /// Tapping a commenter's avatar/name needs to open their profile on the
    /// screen *underneath* this `fullScreenCover` — but presenting a second
    /// sheet from `HomeView` while this cover is still up gets silently
    /// queued by SwiftUI until the cover is dismissed, which is exactly the
    /// "profile only opens after I manually swipe the sheet closed" bug.
    /// Dismissing first and firing `onTapPerson` only after the dismiss
    /// animation has had time to finish avoids that queuing.
    private var commentPersonTapHandler: ((UUID) -> Void)? {
        guard onTapPerson != nil else { return nil }
        return { userID in
            handlePersonTap(userID)
        }
    }

    private func handlePersonTap(_ userID: UUID) {
        isComposerFocused = false
        dismiss()
        Task {
            try? await Task.sleep(nanoseconds: 150_000_000)
            onTapPerson?(userID)
        }
    }
}

// MARK: - Shared composer

/// Comment text field + post button, shared by `CommentsSheetView`'s modal
/// composer and `InlineCommentsSection`'s embedded one — the two differ only
/// in surrounding chrome (bottom sheet vs. inline card section), not in this
/// control itself.
struct CommentComposerBar: View {
    @Binding var draftText: String
    var isPosting: Bool
    var isFocused: FocusState<Bool>.Binding
    var onPost: () -> Void

    private var canPost: Bool {
        !draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var counterColor: Color {
        let count = draftText.count
        if count >= CommentService.maxBodyLength { return AppColor.brakeOrange }
        if count >= 130 { return AppColor.amber }
        return AppColor.textFaint
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(alignment: .bottom, spacing: 10) {
                TextField("Add a comment…", text: $draftText, axis: .vertical)
                    .font(.subheadline)
                    .foregroundColor(AppColor.textMain)
                    .lineLimit(1...4)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(AppColor.raised)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .focused(isFocused)
                    .onChange(of: draftText) { _, newValue in
                        // Hard lock at the cap — the field simply refuses
                        // to grow past it rather than letting the user type
                        // over the limit and only complaining afterward.
                        if newValue.count > CommentService.maxBodyLength {
                            draftText = String(newValue.prefix(CommentService.maxBodyLength))
                        }
                    }

                Button {
                    onPost()
                } label: {
                    ZStack {
                        Circle().fill(canPost ? AppColor.brakeOrange : AppColor.raised)
                        if isPosting {
                            ProgressView().tint(.black)
                        } else {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(canPost ? .black : AppColor.textFaint)
                        }
                    }
                    .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
                .disabled(!canPost || isPosting)
            }

            Text("\(draftText.count)/\(CommentService.maxBodyLength)")
                .font(.caption2.weight(.semibold))
                .foregroundColor(counterColor)
        }
    }
}

// MARK: - Comment row

struct CommentRow: View {
    let comment: ActivityComment
    let isMine: Bool
    let onTapPerson: ((UUID) -> Void)?
    let onDelete: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            AvatarView(
                displayName: comment.actor?.displayName,
                username: comment.actor?.username,
                avatarURL: comment.actor?.avatarURL,
                size: 32,
                onTap: onTapPerson.map { tap in { tap(comment.userID) } }
            )

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(comment.actor?.label ?? "Someone")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(AppColor.textMain)
                        .contentShape(Rectangle())
                        .onTapGesture { onTapPerson?(comment.userID) }
                    Text(comment.createdAt.commentTimeAgo())
                        .font(.caption2)
                        .foregroundColor(AppColor.textFaint)
                }
                Text(comment.body)
                    .font(.subheadline)
                    .foregroundColor(AppColor.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)

            if isMine {
                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(AppColor.textFaint)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Inline comments (non-modal)

/// Embedded comment thread for `ActivityCarSpotCard`'s Detail Mode — same
/// `CommentsViewModel`/`CommentRow`/`CommentComposerBar` as the modal
/// `CommentsSheetView`, laid out inline in the parent's own scroll view
/// instead of a separate bottom sheet (no scrim, no drag-to-dismiss, no
/// fixed height, no `GeometryReader`-based sizing).
struct InlineCommentsSection: View {
    let activityID: UUID
    var onTapPerson: ((UUID) -> Void)? = nil
    var onCommentCountChange: ((Int) -> Void)? = nil

    @StateObject private var viewModel: CommentsViewModel
    @FocusState private var isComposerFocused: Bool
    @State private var commentPendingDelete: ActivityComment?

    init(activityID: UUID, onTapPerson: ((UUID) -> Void)? = nil, onCommentCountChange: ((Int) -> Void)? = nil) {
        self.activityID = activityID
        self.onTapPerson = onTapPerson
        self.onCommentCountChange = onCommentCountChange
        _viewModel = StateObject(wrappedValue: CommentsViewModel(activityID: activityID))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Comments")
                .font(.subheadline.weight(.bold))
                .foregroundColor(AppColor.textMain)

            commentList

            CommentComposerBar(draftText: $viewModel.draftText, isPosting: viewModel.isPosting, isFocused: $isComposerFocused) {
                Task { await viewModel.post() }
                isComposerFocused = false
            }
        }
        .task { await viewModel.load() }
        .onChange(of: viewModel.comments.count) { _, newCount in
            onCommentCountChange?(newCount)
        }
        .alert("Error", isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { viewModel.errorMessage = nil }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
        .confirmationDialog(
            "Delete this comment?",
            isPresented: Binding(
                get: { commentPendingDelete != nil },
                set: { if !$0 { commentPendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let comment = commentPendingDelete {
                    Task { await viewModel.delete(comment) }
                }
                commentPendingDelete = nil
            }
            Button("Cancel", role: .cancel) { commentPendingDelete = nil }
        } message: {
            Text("This can't be undone.")
        }
    }

    @ViewBuilder
    private var commentList: some View {
        if viewModel.isLoading && viewModel.comments.isEmpty {
            HStack {
                Spacer()
                ProgressView().tint(AppColor.textFaint)
                Spacer()
            }
            .padding(.vertical, 16)
        } else if viewModel.comments.isEmpty {
            Text("No comments yet. Be the first to say something.")
                .font(.subheadline)
                .foregroundColor(AppColor.textFaint)
                .padding(.vertical, 8)
        } else {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(viewModel.comments) { comment in
                    CommentRow(
                        comment: comment,
                        isMine: viewModel.isMine(comment),
                        onTapPerson: onTapPerson,
                        onDelete: { commentPendingDelete = comment }
                    )
                }
            }
        }
    }
}

// MARK: - Date helper (local)

private extension Date {
    func commentTimeAgo() -> String {
        let s = -timeIntervalSinceNow
        if s < 60     { return "now" }
        if s < 3600   { return "\(Int(s / 60))m" }
        if s < 86400  { return "\(Int(s / 3600))h" }
        if s < 172800 { return "Yesterday" }
        return "\(Int(s / 86400))d"
    }
}

#Preview {
    Color(AppColor.background)
        .ignoresSafeArea()
        .fullScreenCover(isPresented: .constant(true)) {
            CommentsSheetView(activityID: UUID())
        }
}
