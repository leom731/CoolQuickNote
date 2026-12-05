import SwiftUI
import AppKit
import UniformTypeIdentifiers

private enum QuickNoteDateInsertion {
    private static func formattedString(_ format: String, date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = format
        return formatter.string(from: date)
    }

    static func dateString(date: Date) -> String {
        formattedString("MMM dd, yyyy EEE", date: date)
    }

    static func timeString(date: Date) -> String {
        formattedString("h:mm a", date: date)
    }

    static func dateTimeInsertString() -> String {
        let now = Date()
        return "\(dateString(date: now))\n\(timeString(date: now))\n"
    }

    static func dateInsertString() -> String {
        "\(dateString(date: Date()))\n"
    }

    static func timeInsertString() -> String {
        "\(timeString(date: Date()))\n"
    }
}

private enum RecentHistoryClearConfirmation {
    case notes
    case readingAids
}

private struct RecentItemRemovalConfirmation {
    let noteId: UUID
    let title: String
    let isReadingAid: Bool
}

private enum NoteDialog: Identifiable {
    case saveReadingAid
    case closeNote
    case clearRecentHistory(RecentHistoryClearConfirmation)
    case removeRecentItem(RecentItemRemovalConfirmation)

    var id: String {
        switch self {
        case .saveReadingAid: "saveReadingAid"
        case .closeNote: "closeNote"
        case .clearRecentHistory: "clearRecentHistory"
        case .removeRecentItem(let item): item.noteId.uuidString
        }
    }
}

struct ContentView: View {
    let noteId: UUID
    @ObservedObject var appDelegate: AppDelegate

    @AppStorage var noteContent: String
    @AppStorage var selectedFont: String
    @AppStorage var fontSize: Double
    @AppStorage var fontColorName: String
    @AppStorage var backgroundColorName: String
    @AppStorage var stayOnThisScreen: Bool
    @AppStorage var alwaysOnTop: Bool
    @AppStorage var dynamicSizingEnabled: Bool
    @AppStorage var noteOpacity: Double
    @AppStorage var disappearOnHover: Bool
    @AppStorage var isReadingAid: Bool
    @AppStorage var imageScale: Double

    @State private var windowSize: CGSize = .zero
    @State private var effectiveFontSize: Double = 11.0
    @State private var isTextEditorFocused: Bool = false
    @State private var currentWindow: NSWindow?
    @State private var pastedImage: NSImage?
    @State private var pastedImageData: Data?
    @State private var isHovering: Bool = false
    @State private var isCommandKeyPressed: Bool = false
    @State private var presentedDialog: NoteDialog?
    @State private var actionAfterDialogDismisses: (() -> Void)?
    @State private var readingAidNameDraft: String = ""
    @FocusState private var isReadingAidNameFocused: Bool
    private let persistenceQueue = DispatchQueue(label: "com.coolquicknote.image.persistence", qos: .userInitiated)

    init(noteId: UUID, appDelegate: AppDelegate) {
        self.noteId = noteId
        self.appDelegate = appDelegate

        _noteContent = AppStorage(wrappedValue: "", "note_\(noteId.uuidString)_content")
        _selectedFont = AppStorage(wrappedValue: "regular", "note_\(noteId.uuidString)_font")
        _fontSize = AppStorage(wrappedValue: 11, "note_\(noteId.uuidString)_fontSize")
        _fontColorName = AppStorage(wrappedValue: "blue", "note_\(noteId.uuidString)_fontColor")
        _backgroundColorName = AppStorage(wrappedValue: "yellow", "note_\(noteId.uuidString)_backgroundColor")
        let stayOnThisScreenKey = "note_\(noteId.uuidString)_stayOnThisScreen"
        let stayOnThisScreenDefault = appDelegate.ensureStayOnThisScreenSetting(for: noteId)
        _stayOnThisScreen = AppStorage(wrappedValue: stayOnThisScreenDefault, stayOnThisScreenKey)
        let alwaysOnTopKey = "note_\(noteId.uuidString)_alwaysOnTopEnabled"
        let alwaysOnTopDefault = appDelegate.ensureAlwaysOnTopSetting(for: noteId)
        _alwaysOnTop = AppStorage(wrappedValue: alwaysOnTopDefault, alwaysOnTopKey)
        _dynamicSizingEnabled = AppStorage(wrappedValue: false, "note_\(noteId.uuidString)_dynamicSizing")
        _noteOpacity = AppStorage(wrappedValue: 1.0, "note_\(noteId.uuidString)_opacity")
        _disappearOnHover = AppStorage(wrappedValue: false, "note_\(noteId.uuidString)_disappearOnHover")
        _isReadingAid = AppStorage(wrappedValue: false, "note_\(noteId.uuidString)_readingAid")
        _imageScale = AppStorage(wrappedValue: 1.0, "note_\(noteId.uuidString)_imageScale")
    }

    private func formatCurrentDateTime() -> String {
        QuickNoteDateInsertion.dateTimeInsertString()
    }

    private func insertCurrentDateTime() {
        insertText(QuickNoteDateInsertion.dateTimeInsertString())
    }

    private func insertCurrentDateOnly() {
        insertText(QuickNoteDateInsertion.dateInsertString())
    }

    private func insertCurrentTimeOnly() {
        insertText(QuickNoteDateInsertion.timeInsertString())
    }

    private func insertText(_ text: String) {
        if let textView = resolveTextView() {
            textView.insertText(text, replacementRange: textView.selectedRange())
        } else {
            noteContent.append(text)
        }
    }

    private func resolveTextView() -> NSTextView? {
        if let textView = resolveWindow()?.firstResponder as? NSTextView {
            return textView
        }
        guard let contentView = resolveWindow()?.contentView else { return nil }
        return findTextView(in: contentView)
    }

    private func findTextView(in view: NSView) -> NSTextView? {
        if let textView = view as? NSTextView {
            return textView
        }
        for subview in view.subviews {
            if let textView = findTextView(in: subview) {
                return textView
            }
        }
        return nil
    }

    private var imageStorageKey: String {
        "note_\(noteId.uuidString)_imageData"
    }

    private func calculateImageHeight(for image: NSImage, availableWidth: CGFloat) -> CGFloat {
        let imageSize = image.size
        guard imageSize.width > 0 && imageSize.height > 0 else { return 100 }
        let scaledWidth = availableWidth * imageScale
        let aspectRatio = imageSize.height / imageSize.width
        return scaledWidth * aspectRatio
    }

    private var canHideOnHover: Bool {
        disappearOnHover && presentedDialog == nil
    }

    private var shouldHideOnHover: Bool {
        canHideOnHover && isHovering && !isCommandKeyPressed
    }

    private var trimmedReadingAidName: String {
        readingAidNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar

            GeometryReader { geometry in
                VStack(spacing: 0) {
                    if !isReadingAid, let image = pastedImage {
                        VStack(spacing: 4) {
                            ZStack(alignment: .topTrailing) {
                                GeometryReader { imageGeometry in
                                    let availableWidth = imageGeometry.size.width - 24
                                    let scaledWidth = availableWidth * imageScale

                                    HStack {
                                        Spacer()
                                        Image(nsImage: image)
                                            .resizable()
                                            .scaledToFit()
                                            .frame(width: scaledWidth)
                                            .clipped()
                                        Spacer()
                                    }
                                }
                                .frame(height: calculateImageHeight(for: image, availableWidth: geometry.size.width - 24))
                                .padding(.horizontal, 12)
                                .padding(.top, 12)

                                Button(action: clearPastedImage) {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(.gray.opacity(0.7))
                                        .padding(8)
                                        .background(.ultraThinMaterial, in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .padding(8)
                                .help("Remove image")
                            }

                            HStack(spacing: 8) {
                                Image(systemName: "photo.fill")
                                    .font(.system(size: 10))
                                    .foregroundColor(.secondary)
                                Slider(value: $imageScale, in: 0.2...1.0, step: 0.05)
                                    .frame(maxWidth: 120)
                                Text("\(Int(imageScale * 100))%")
                                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                                    .foregroundColor(.secondary)
                                    .frame(width: 35, alignment: .trailing)
                            }
                            .padding(.horizontal, 12)
                            .padding(.bottom, 8)
                        }
                    }

                    NoteTextEditor(
                        text: $noteContent,
                        isFocused: $isTextEditorFocused,
                        isEditable: !isReadingAid,
                        font: currentNSFont,
                        textColor: currentFontNSColor,
                        tabSpaces: "    "
                    )
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onChange(of: noteContent) { _, _ in
                        if dynamicSizingEnabled {
                            updateDynamicSizing(for: windowSize)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onChange(of: geometry.size) { _, newSize in
                    updateDynamicSizing(for: newSize)
                }
                .onAppear {
                    updateDynamicSizing(for: geometry.size)
                }
            }
        }
        .frame(minWidth: 100, minHeight: 60)
        .background(isClearReadingAid ? Color.clear : currentBackgroundColor)
        .cornerRadius(12)
        .shadow(color: isClearReadingAid ? .clear : .black.opacity(0.2), radius: 8, x: 0, y: 4)
        .opacity(shouldHideOnHover ? 0 : noteOpacity)
        .animation(.easeInOut(duration: 0.2), value: isHovering)
        .animation(.easeInOut(duration: 0.2), value: isCommandKeyPressed)
        .animation(.easeInOut(duration: 0.2), value: noteOpacity)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(isClearReadingAid ? Color.gray.opacity(0.6) : Color.clear, lineWidth: 2)
                .allowsHitTesting(false)
        )
        .contentShape(Rectangle())
        .overlay(
            HoverAndWindowController(
                isHovering: $isHovering,
                isCommandKeyPressed: $isCommandKeyPressed,
                disappearOnHover: canHideOnHover
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)
        )
        .sheet(item: $presentedDialog, onDismiss: runDialogAction) { dialog in
            dialogContent(for: dialog)
                .padding(20)
                .frame(width: 320)
                .fixedSize(horizontal: false, vertical: true)
        }
        .contextMenu {
            noteContextMenu
        }
        .background(WindowAccessor(window: $currentWindow))
        .onAppear {
            if !isReadingAid {
                loadStoredImage()
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                if !isReadingAid {
                    isTextEditorFocused = true
                }
            }

            applyWindowChrome()
        }
        .onChange(of: currentWindow) { _, _ in
            applyWindowChrome()
        }
        .onPasteCommand(of: [.image, .png, .jpeg, .tiff]) { providers in
            guard !isReadingAid else { return }
            handleImagePaste(from: providers)
        }
        .onReceive(NotificationCenter.default.publisher(for: .quickNotePasteImage)) { notification in
            guard !isReadingAid else { return }
            guard let targetId = notification.userInfo?["noteId"] as? UUID else { return }
            guard targetId == noteId else { return }
            pasteImageFromClipboard()
        }
    }

    @ViewBuilder
    private var noteContextMenu: some View {
        if !isReadingAid {
            insertMenu
        }

        Menu("Appearance", systemImage: "paintpalette") {
            backgroundColorMenu
            opacityMenu
            if !isReadingAid {
                textSizeMenu
            }
        }

        Divider()

        if !isReadingAid {
            Button(action: createNewNote) {
                Label("New Note", systemImage: "plus.circle")
            }
        }
        readingAidMenu
        Menu("Recently Closed", systemImage: "clock.arrow.circlepath") {
            recentClosedNotesMenu
            recentClosedReadingAidsMenu
        }

        Divider()

        noteOptionsCommands

        Divider()

        windowPlacementCommands

        Divider()

        Menu("Window", systemImage: "macwindow") {
            windowSizeCommands
            Divider()
            hideAllNotesCommand
        }
        if !isReadingAid {
            saveToNotesCommand
        }
        Button(action: openSettings) {
            Label("Settings", systemImage: "gear")
        }
        closeNoteCommand

        Divider()

        Button(action: { appDelegate.presentTipJar(from: resolveWindow()) }) {
            Label("Leave a Tip", systemImage: "cup.and.saucer.fill")
        }
    }

    private var insertMenu: some View {
        Menu("Insert", systemImage: "text.insert") {
            Button(action: pasteImageFromClipboard) {
                Label("Paste Image", systemImage: "doc.on.clipboard")
            }
            Button(action: insertCurrentDateTime) {
                Label("Insert Date & Time", systemImage: "calendar.badge.clock")
            }
            Button(action: insertCurrentDateOnly) {
                Label("Insert Date", systemImage: "calendar")
            }
            .keyboardShortcut("d", modifiers: .command)
            Button(action: insertCurrentTimeOnly) {
                Label("Insert Time", systemImage: "clock")
            }
            .keyboardShortcut("t", modifiers: .command)
        }
    }

    private var recentClosedNotesMenu: some View {
        Menu("Notes") {
            Button("Clear List…", role: .destructive) {
                presentedDialog = .clearRecentHistory(.notes)
            }
            .disabled(appDelegate.recentClosedNotes.isEmpty)
            Divider()

            if appDelegate.recentClosedNotes.isEmpty {
                Text("No Recently Closed Notes")
            } else {
                ForEach(appDelegate.recentClosedNotes.prefix(10)) { note in
                    let title = recentClosedTitle(for: note)
                    Menu(title) {
                        Button("Reopen") {
                            appDelegate.reopenRecentlyClosedNote(noteId: note.id)
                        }
                        Button("Remove from Recently Closed…", role: .destructive) {
                            presentedDialog = .removeRecentItem(RecentItemRemovalConfirmation(
                                noteId: note.id,
                                title: title,
                                isReadingAid: false
                            ))
                        }
                    }
                }
            }
        }
    }

    private var recentClosedReadingAidsMenu: some View {
        Menu("Reading Aids") {
            Button("Clear List…", role: .destructive) {
                presentedDialog = .clearRecentHistory(.readingAids)
            }
            .disabled(appDelegate.recentClosedReadingAids.isEmpty)
            Divider()

            if appDelegate.recentClosedReadingAids.isEmpty {
                Text("No Recently Closed Reading Aids")
            } else {
                ForEach(appDelegate.recentClosedReadingAids.prefix(10)) { note in
                    let title = recentClosedReadingAidTitle(for: note)
                    Menu(title) {
                        Button("Reopen") {
                            appDelegate.reopenRecentlyClosedReadingAid(noteId: note.id)
                        }
                        Button("Remove from Recently Closed…", role: .destructive) {
                            presentedDialog = .removeRecentItem(RecentItemRemovalConfirmation(
                                noteId: note.id,
                                title: title,
                                isReadingAid: true
                            ))
                        }
                    }
                }
            }
        }
    }

    private func recentClosedTitle(for note: RecentClosedNote) -> String {
        let lines = note.noteData.content.components(separatedBy: .newlines)
        let firstLine = lines.first(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) ?? ""
        let trimmed = firstLine.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return "Untitled Note"
        }
        if trimmed.count > 40 {
            let prefix = trimmed.prefix(40)
            return "\(prefix)..."
        }
        return trimmed
    }

    private func recentClosedReadingAidTitle(for note: RecentClosedNote) -> String {
        let label = note.noteData.backgroundColorName.capitalized
        guard let size = note.noteData.windowFrame?.size else {
            return "\(label) Reading Aid"
        }
        return "\(label) Reading Aid (\(Int(size.width))x\(Int(size.height)))"
    }

    @ViewBuilder
    private func dialogContent(for dialog: NoteDialog) -> some View {
        switch dialog {
        case .saveReadingAid:
            readingAidPrompt
        case .closeNote:
            closeConfirmation
        case .clearRecentHistory(let confirmation):
            recentHistoryClearConfirmation(for: confirmation)
        case .removeRecentItem(let confirmation):
            recentItemRemovalConfirmation(for: confirmation)
        }
    }

    private var readingAidPrompt: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "book")
                    .font(.system(size: 22, weight: .semibold))
                Text("Save Reading Aid")
                    .font(.system(size: 16, weight: .semibold))
            }
            Text("Enter a name for this reading aid preset.")
                .font(.system(size: 12))
                .foregroundColor(.secondary)
            TextField("Reading aid name", text: $readingAidNameDraft)
                .textFieldStyle(.roundedBorder)
                .frame(width: 240)
                .focused($isReadingAidNameFocused)
            HStack(spacing: 12) {
                cancelDialogButton
                Button("Save") {
                    confirmReadingAidSave()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(trimmedReadingAidName.isEmpty)
            }
        }
        .onAppear {
            isReadingAidNameFocused = true
        }
    }

    private var closeConfirmation: some View {
        VStack(spacing: 10) {
            Text("Close Note")
                .font(.system(size: 16, weight: .semibold))
            Text("Keep this note in Reopen Recently Closed Notes or discard it permanently.")
                .font(.system(size: 12))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)

            VStack(spacing: 6) {
                Button("Save to Notes and Close") {
                    dismissDialog {
                        saveToNotesApp(closeAfterSave: true)
                    }
                }
                Button("Save to Stickies and Close") {
                    dismissDialog(then: saveToStickiesApp)
                }
                Button("Close and Keep Note") {
                    dismissDialog {
                        appDelegate.closeNote(id: noteId)
                    }
                }
                Button("Discard", role: .destructive) {
                    dismissDialog {
                        appDelegate.closeNote(id: noteId, keepInHistory: false)
                    }
                }
                cancelDialogButton
            }
            .controlSize(.small)
        }
    }

    private func recentHistoryClearConfirmation(for confirmation: RecentHistoryClearConfirmation) -> some View {
        let isReadingAidHistory = confirmation == .readingAids

        return VStack(spacing: 12) {
            Image(systemName: "trash")
                .font(.system(size: 22, weight: .semibold))
            Text(isReadingAidHistory
                 ? "Clear Recently Closed Reading Aids?"
                 : "Clear Recently Closed Notes?")
                .font(.system(size: 15, weight: .semibold))
                .multilineTextAlignment(.center)
            Text("This removes the entire list and cannot be undone.")
                .font(.system(size: 12))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)

            HStack(spacing: 12) {
                cancelDialogButton

                Button("Clear", role: .destructive) {
                    if isReadingAidHistory {
                        appDelegate.clearRecentlyClosedReadingAids()
                    } else {
                        appDelegate.clearRecentlyClosedNotes()
                    }
                    dismissDialog()
                }
            }
            .controlSize(.small)
        }
    }

    private func recentItemRemovalConfirmation(for confirmation: RecentItemRemovalConfirmation) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "trash")
                .font(.system(size: 22, weight: .semibold))
            Text(confirmation.isReadingAid
                 ? "Remove Recently Closed Reading Aid?"
                 : "Remove Recently Closed Note?")
                .font(.system(size: 15, weight: .semibold))
                .multilineTextAlignment(.center)
            Text("“\(confirmation.title)” will be removed from the list. This cannot be undone.")
                .font(.system(size: 12))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)

            HStack(spacing: 12) {
                cancelDialogButton

                Button("Remove", role: .destructive) {
                    if confirmation.isReadingAid {
                        appDelegate.removeRecentlyClosedReadingAid(noteId: confirmation.noteId)
                    } else {
                        appDelegate.removeRecentlyClosedNote(noteId: confirmation.noteId)
                    }
                    dismissDialog()
                }
            }
            .controlSize(.small)
        }
    }

    private var cancelDialogButton: some View {
        Button("Cancel", role: .cancel) {
            dismissDialog()
        }
        .keyboardShortcut(.cancelAction)
    }

    private func dismissDialog(then action: (() -> Void)? = nil) {
        actionAfterDialogDismisses = action
        presentedDialog = nil
    }

    private func runDialogAction() {
        let action = actionAfterDialogDismisses
        actionAfterDialogDismisses = nil
        action?()
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            Button(action: openSettings) {
                topBarIcon("gear")
            }
            .buttonStyle(.plain)
            .help("Settings")

            if !isReadingAid {
                Button(action: createNewNote) {
                    topBarIcon("plus.circle")
                }
                .buttonStyle(.plain)
                .help("New Note")

                Button(action: pasteImageFromClipboard) {
                    topBarIcon("doc.on.clipboard")
                }
                .buttonStyle(.plain)
                .help("Paste image from clipboard")
            }

            Spacer(minLength: 0)

            Menu {
                windowActionsMenu
            } label: {
                topBarIcon("ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .tint(topBarIconColor)
            .buttonStyle(.plain)
            .fixedSize()
            .help("Window actions")
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .opacity(isHovering ? 1.0 : 0.0)
        .animation(.easeInOut(duration: 0.2), value: isHovering)
    }

    @ViewBuilder
    private var backgroundColorMenu: some View {
        Menu {
            if isReadingAid {
                Button {
                    backgroundColorName = "clear"
                } label: {
                    if backgroundColorName == "clear" {
                        Label("🔲 Clear", systemImage: "checkmark")
                    } else {
                        Text("🔲 Clear")
                    }
                }
            }

            Button {
                backgroundColorName = "white"
            } label: {
                if backgroundColorName == "white" {
                    Label("⚪️ White", systemImage: "checkmark")
                } else {
                    Text("⚪️ White")
                }
            }

            Button {
                backgroundColorName = "yellow"
            } label: {
                if backgroundColorName == "yellow" {
                    Label("🟡 Yellow", systemImage: "checkmark")
                } else {
                    Text("🟡 Yellow")
                }
            }

            Button {
                backgroundColorName = "pink"
            } label: {
                if backgroundColorName == "pink" {
                    Label("🩷 Pink", systemImage: "checkmark")
                } else {
                    Text("🩷 Pink")
                }
            }

            Button {
                backgroundColorName = "blue"
            } label: {
                if backgroundColorName == "blue" {
                    Label("🔵 Blue", systemImage: "checkmark")
                } else {
                    Text("🔵 Blue")
                }
            }

            Button {
                backgroundColorName = "green"
            } label: {
                if backgroundColorName == "green" {
                    Label("🟢 Green", systemImage: "checkmark")
                } else {
                    Text("🟢 Green")
                }
            }

            Button {
                backgroundColorName = "purple"
            } label: {
                if backgroundColorName == "purple" {
                    Label("🟣 Purple", systemImage: "checkmark")
                } else {
                    Text("🟣 Purple")
                }
            }

            Button {
                backgroundColorName = "orange"
            } label: {
                if backgroundColorName == "orange" {
                    Label("🟠 Orange", systemImage: "checkmark")
                } else {
                    Text("🟠 Orange")
                }
            }
        } label: {
            Label("Background Color", systemImage: "paintpalette")
        }
    }

    private var readingAidMenu: some View {
        Menu {
            Button(action: createReadingAidNote) {
                Label("Add Reading Aid", systemImage: "book")
            }
            if isReadingAid {
                Button(action: saveCurrentReadingAid) {
                    Label("Save Reading Aid", systemImage: "square.and.arrow.down")
                }
            }
            Divider()

            if appDelegate.readingAidPresets.isEmpty {
                Button("No Saved Reading Aids") {}
                    .disabled(true)
            } else {
                ForEach(appDelegate.readingAidPresets) { preset in
                    Button(action: {
                        appDelegate.activeNoteId = noteId
                        appDelegate.createReadingAidNoteFromPreset(preset)
                    }) {
                        Text(preset.name)
                    }
                }
                Divider()
                Menu {
                    ForEach(appDelegate.readingAidPresets) { preset in
                        Button(role: .destructive) {
                            appDelegate.deleteReadingAidPreset(preset)
                        } label: {
                            Text(preset.name)
                        }
                    }
                } label: {
                    Text("Delete Reading Aid")
                }
            }
        } label: {
            Label("Reading Aids", systemImage: "book")
        }
    }

    @ViewBuilder
    private var noteOptionsCommands: some View {
        Button {
            dynamicSizingEnabled.toggle()
            if dynamicSizingEnabled {
                updateDynamicSizing(for: windowSize)
            }
        } label: {
            if dynamicSizingEnabled {
                Label("Dynamic Sizing", systemImage: "checkmark")
            } else {
                Text("Dynamic Sizing")
            }
        }

        Button {
            disappearOnHover.toggle()
        } label: {
            if disappearOnHover {
                Label("Hide on Hover", systemImage: "checkmark")
            } else {
                Text("Hide on Hover")
            }
        }
    }

    @ViewBuilder
    private var opacityMenu: some View {
        Menu {
            Button {
                noteOpacity = 1.0
            } label: {
                if noteOpacity == 1.0 {
                    Label("100%", systemImage: "checkmark")
                } else {
                    Text("100%")
                }
            }

            Button {
                noteOpacity = 0.8
            } label: {
                if noteOpacity == 0.8 {
                    Label("80%", systemImage: "checkmark")
                } else {
                    Text("80%")
                }
            }

            Button {
                noteOpacity = 0.6
            } label: {
                if noteOpacity == 0.6 {
                    Label("60%", systemImage: "checkmark")
                } else {
                    Text("60%")
                }
            }

            Button {
                noteOpacity = 0.4
            } label: {
                if noteOpacity == 0.4 {
                    Label("40%", systemImage: "checkmark")
                } else {
                    Text("40%")
                }
            }

            Button {
                noteOpacity = 0.2
            } label: {
                if noteOpacity == 0.2 {
                    Label("20%", systemImage: "checkmark")
                } else {
                    Text("20%")
                }
            }
        } label: {
            Label("Opacity (\(Int(noteOpacity * 100))%)", systemImage: "circle.lefthalf.filled")
        }
    }

    @ViewBuilder
    private var textSizeMenu: some View {
        Menu {
            Button("Smaller", systemImage: "textformat.size.smaller") {
                setTextSize(max(10, fontSize - 1))
            }
            .disabled(!dynamicSizingEnabled && fontSize <= 10)

            Button("Larger", systemImage: "textformat.size.larger") {
                setTextSize(min(32, fontSize + 1))
            }
            .disabled(!dynamicSizingEnabled && fontSize >= 32)

            Divider()

            ForEach([10.0, 12.0, 14.0, 16.0, 18.0, 24.0, 32.0], id: \.self) { size in
                Button {
                    setTextSize(size)
                } label: {
                    if !dynamicSizingEnabled && fontSize == size {
                        Label("\(Int(size)) pt", systemImage: "checkmark")
                    } else {
                        Text("\(Int(size)) pt")
                    }
                }
            }
        } label: {
            if dynamicSizingEnabled {
                Label("Text Size (Auto)", systemImage: "textformat.size")
            } else {
                Label("Text Size (\(Int(fontSize)) pt)", systemImage: "textformat.size")
            }
        }
    }

    private func setTextSize(_ size: Double) {
        dynamicSizingEnabled = false
        fontSize = min(max(size, 10), 32)
    }

    @ViewBuilder
    private var windowActionsMenu: some View {
        windowPlacementCommands

        if !isReadingAid {
            Divider()
            saveToNotesCommand
        }

        Divider()
        windowSizeCommands

        Divider()
        hideAllNotesCommand

        Divider()
        closeNoteCommand
    }

    @ViewBuilder
    private var windowPlacementCommands: some View {
        Button {
            alwaysOnTop.toggle()
            appDelegate.updateAlwaysOnTop(for: noteId, alwaysOnTop: alwaysOnTop)
        } label: {
            if alwaysOnTop {
                Label("Always on Top", systemImage: "checkmark")
            } else {
                Text("Always on Top")
            }
        }

        Button {
            stayOnThisScreen.toggle()
            appDelegate.updateStayOnThisScreen(for: noteId, stayOnThisScreen: stayOnThisScreen)
        } label: {
            if stayOnThisScreen {
                Label("Stay on This Desktop", systemImage: "checkmark")
            } else {
                Text("Stay on This Desktop")
            }
        }
        .keyboardShortcut("l", modifiers: .command)

        Button {
            appDelegate.disableStayOnThisScreenForAllNotes()
            stayOnThisScreen = false
        } label: {
            Text("Show All Notes on All Desktops")
        }
        .keyboardShortcut("g", modifiers: .command)
    }

    private var saveToNotesCommand: some View {
        Button("Save to Notes", systemImage: "note.text") {
            saveToNotesApp(closeAfterSave: false)
        }
    }

    @ViewBuilder
    private var windowSizeCommands: some View {
        Button("Minimize", systemImage: "minus.square") {
            minimizeCurrentWindow()
        }
        .disabled(resolveWindow() == nil)

        Button("Zoom", systemImage: "arrow.up.left.and.arrow.down.right") {
            toggleZoomCurrentWindow()
        }
        .disabled(resolveWindow() == nil)
    }

    private var hideAllNotesCommand: some View {
        Button("Hide All Notes", systemImage: "eye.slash") {
            appDelegate.hideAllNotes()
        }
    }

    private var closeNoteCommand: some View {
        Button("Close Note", systemImage: "xmark.circle") {
            closeNote()
        }
    }

    private func openSettings() {
        appDelegate.toggleSettingsPanel(
            for: noteId,
            selectedFont: $selectedFont,
            fontSize: $fontSize,
            fontColorName: $fontColorName,
            backgroundColorName: $backgroundColorName,
            stayOnThisScreen: $stayOnThisScreen,
            alwaysOnTop: $alwaysOnTop,
            dynamicSizingEnabled: $dynamicSizingEnabled,
            noteOpacity: $noteOpacity,
            disappearOnHover: $disappearOnHover,
            isReadingAid: isReadingAid
        )
    }

    private func createNewNote() {
        appDelegate.activeNoteId = noteId
        appDelegate.createNewNoteFromNote()
    }

    private func createReadingAidNote() {
        appDelegate.activeNoteId = noteId
        appDelegate.createReadingAidNote()
    }

    private func closeNote() {
        // Menu actions run while AppKit is still tracking the menu. Defer the
        // close/prompt until that tracking session has ended so secondary
        // panels receive the action just as reliably as the initial panel.
        DispatchQueue.main.async {
            if isReadingAid {
                appDelegate.closeNote(id: noteId)
            } else {
                presentedDialog = .closeNote
            }
        }
    }

    private func saveToNotesApp(closeAfterSave: Bool = true) {
        let script = """
        on run argv
            set noteBody to item 1 of argv

        tell application "Notes"
            set targetFolder to missing value
            repeat with aFolder in folders
                if name of aFolder is "CoolQuickNote" then
                    set targetFolder to aFolder
                    exit repeat
                end if
            end repeat

            if targetFolder is missing value then
                set targetFolder to make new folder with properties {name:"CoolQuickNote"}
            end if

            make new note at targetFolder with properties {body:noteBody}
        end tell
        end run
        """

        let noteBody = notesHTMLBody(from: noteContent)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script, "--", noteBody]

        let pipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = pipe
        process.standardError = errorPipe

        do {
            try process.run()
            process.waitUntilExit()

            if process.terminationStatus != 0 {
                let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
                let errorMessage = String(data: errorData, encoding: .utf8) ?? "Unknown error"

                showExportError(errorMessage, appName: "Notes", reopenCloseConfirmation: closeAfterSave)
                return
            }

            if closeAfterSave {
                DispatchQueue.main.async {
                    self.appDelegate.closeNote(id: self.noteId)
                }
            }
        } catch {
            showExportError(error.localizedDescription, appName: "Notes", reopenCloseConfirmation: closeAfterSave)
        }
    }

    private func notesHTMLBody(from text: String) -> String {
        let escaped = text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
            .replacingOccurrences(of: "\n", with: "<br>")
        return "<div>\(escaped.isEmpty ? "<br>" : escaped)</div>"
    }

    private func showExportError(_ message: String, appName: String, reopenCloseConfirmation: Bool) {
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = "Failed to Save to \(appName)"
            alert.informativeText = message
            alert.alertStyle = .warning
            alert.addButton(withTitle: "OK")
            alert.runModal()
            if reopenCloseConfirmation, appDelegate.notePanels[noteId] != nil {
                presentedDialog = .closeNote
            }
        }
    }

    private func saveToStickiesApp() {
        preparePasteboardForExport()

        let script = """
        tell application "Stickies"
            activate
        end tell
        tell application "System Events"
            repeat 30 times
                if exists process "Stickies" then exit repeat
                delay 0.1
            end repeat
            tell process "Stickies"
                keystroke "n" using command down
                delay 0.1
                keystroke "v" using command down
            end tell
        end tell
        """

        var errorInfo: NSDictionary?
        if let appleScript = NSAppleScript(source: script) {
            appleScript.executeAndReturnError(&errorInfo)
        } else {
            errorInfo = [NSAppleScript.errorMessage: "Unable to compile AppleScript"]
        }

        if let errorInfo {
            let errorMessage = errorInfo[NSAppleScript.errorMessage] as? String ?? "Unknown error"
            showExportError(errorMessage, appName: "Stickies", reopenCloseConfirmation: true)
            return
        }

        DispatchQueue.main.async {
            self.appDelegate.closeNote(id: self.noteId)
        }
    }

    private func saveCurrentReadingAid() {
        guard isReadingAid else { return }
        readingAidNameDraft = ""
        presentedDialog = .saveReadingAid
    }

    private func confirmReadingAidSave() {
        let name = trimmedReadingAidName
        guard !name.isEmpty else { return }
        let size = resolveWindow()?.frame.size ?? windowSize
        guard size.width > 0, size.height > 0 else { return }
        appDelegate.saveReadingAidPreset(
            name: name,
            size: size,
            backgroundColorName: backgroundColorName
        )
        dismissDialog()
    }

    private func minimizeCurrentWindow() {
        resolveWindow()?.miniaturize(nil)
    }

    private func toggleZoomCurrentWindow() {
        resolveWindow()?.zoom(nil)
    }

    private func applyWindowChrome() {
        guard let window = resolveWindow() else { return }

        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true

        let buttons: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
        buttons.forEach { window.standardWindowButton($0)?.isHidden = true }

        // Round the full window frame (including title bar area) to match the content view
        if let frameView = window.contentView?.superview {
            frameView.wantsLayer = true
            frameView.layer?.cornerRadius = 12
            frameView.layer?.cornerCurve = .continuous
            frameView.layer?.maskedCorners = [
                .layerMinXMinYCorner, .layerMaxXMinYCorner,
                .layerMinXMaxYCorner, .layerMaxXMaxYCorner
            ]
            frameView.layer?.masksToBounds = true
        }
    }

    private func resolveWindow() -> NSWindow? {
        currentWindow
            ?? appDelegate.notePanels[noteId]
            ?? NSApp?.keyWindow
            ?? NSApp?.mainWindow
            ?? NSApp?.windows.first
    }

    // MARK: - Image Handling

    private func handleImagePaste(from providers: [NSItemProvider]) {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) }) else {
            return
        }

        let preferredTypes: [UTType] = [.png, .jpeg, .tiff]

        for type in preferredTypes where provider.hasItemConformingToTypeIdentifier(type.identifier) {
            provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in
                guard let data else { return }
                persistImage(from: data)
            }
            return
        }

        provider.loadObject(ofClass: NSImage.self) { object, _ in
            guard let image = object as? NSImage else { return }
            persistImage(image)
        }
    }

    private func pasteImageFromClipboard() {
        let pasteboard = NSPasteboard.general

        if let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff) {
            persistImage(from: data)
            return
        }

        if let image = NSImage(pasteboard: pasteboard) {
            persistImage(image)
        }
    }

    private func persistImage(from data: Data) {
        let storageKey = imageStorageKey
        if Thread.isMainThread {
            pastedImageData = data
        } else {
            DispatchQueue.main.async {
                self.pastedImageData = data
            }
        }
        persistenceQueue.async {
            autoreleasepool {
                let image = NSImage(data: data)
                DispatchQueue.main.async {
                    guard self.appDelegate.notePanels[self.noteId] != nil else { return }
                    UserDefaults.standard.set(data, forKey: storageKey)
                    if let image {
                        self.pastedImage = image
                    }
                }
            }
        }
    }

    private func persistImage(_ image: NSImage) {
        let storageKey = imageStorageKey
        persistenceQueue.async {
            autoreleasepool {
                let data = image.tiffRepresentation
                DispatchQueue.main.async {
                    guard self.appDelegate.notePanels[self.noteId] != nil else { return }
                    if let data {
                        UserDefaults.standard.set(data, forKey: storageKey)
                    }
                    self.pastedImage = image
                    self.pastedImageData = data
                }
            }
        }
    }

    private func loadStoredImage() {
        guard let data = UserDefaults.standard.data(forKey: imageStorageKey) else { return }
        persistImage(from: data)
    }

    private func clearPastedImage() {
        pastedImage = nil
        pastedImageData = nil
        imageScale = 1.0
        UserDefaults.standard.removeObject(forKey: imageStorageKey)
    }

    private func resolvedPastedImage() -> NSImage? {
        if let image = pastedImage {
            return image
        }
        if let data = pastedImageData, let image = NSImage(data: data) {
            return image
        }
        guard let data = UserDefaults.standard.data(forKey: imageStorageKey) else { return nil }
        return NSImage(data: data)
    }

    private func preparePasteboardForExport() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()

        guard let image = resolvedPastedImage() else {
            pasteboard.setString(noteContent, forType: .string)
            return
        }

        let attributed = NSMutableAttributedString()

        if noteContent.isEmpty {
            attributed.append(NSAttributedString(string: " "))
        } else {
            attributed.append(NSAttributedString(string: noteContent))
            attributed.append(NSAttributedString(string: "\n"))
        }

        let attachment = NSTextAttachment()
        if let tiffData = image.tiffRepresentation {
            let wrapper = FileWrapper(regularFileWithContents: tiffData)
            wrapper.preferredFilename = "QuickNoteImage.tiff"
            attachment.fileWrapper = wrapper
        }
        attachment.image = image
        attributed.append(NSAttributedString(attachment: attachment))

        let fullRange = NSRange(location: 0, length: attributed.length)

        if let rtfd = try? attributed.data(
            from: fullRange,
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtfd]
        ) {
            pasteboard.setData(rtfd, forType: .rtfd)
        } else if let rtf = try? attributed.data(
            from: fullRange,
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        ) {
            pasteboard.setData(rtf, forType: .rtf)
        }

        if !noteContent.isEmpty {
            pasteboard.setString(noteContent, forType: .string)
        }

        if let tiffData = image.tiffRepresentation {
            pasteboard.setData(tiffData, forType: .tiff)
        }

        if let originalData = pastedImageData {
            if isPNGData(originalData) {
                pasteboard.setData(originalData, forType: .png)
            } else if isTIFFData(originalData) {
                pasteboard.setData(originalData, forType: .tiff)
            }
        }
    }

    private func isPNGData(_ data: Data) -> Bool {
        let pngSignature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        return data.starts(with: pngSignature)
    }

    private func isTIFFData(_ data: Data) -> Bool {
        let littleEndian: [UInt8] = [0x49, 0x49, 0x2A, 0x00]
        let bigEndian: [UInt8] = [0x4D, 0x4D, 0x00, 0x2A]
        return data.starts(with: littleEndian) || data.starts(with: bigEndian)
    }

    // MARK: - Dynamic Sizing

    private let minFontSize: CGFloat = 11.0
    private let maxFontSize: CGFloat = 200.0

    private func measureTextHeight(for text: String, font: NSFont, width: CGFloat) -> CGFloat {
        guard !text.isEmpty, width > 0 else { return 0 }

        let textStorage = NSTextStorage(string: text)
        let textContainer = NSTextContainer(containerSize: CGSize(width: width, height: .greatestFiniteMagnitude))
        let layoutManager = NSLayoutManager()

        textContainer.lineFragmentPadding = 0
        layoutManager.addTextContainer(textContainer)
        textStorage.addLayoutManager(layoutManager)
        textStorage.addAttributes([.font: font], range: NSRange(location: 0, length: text.count))

        layoutManager.glyphRange(for: textContainer)
        return layoutManager.usedRect(for: textContainer).height
    }

    private func calculateOptimalFontSize(for text: String, in size: CGSize) -> Double {
        guard !text.isEmpty else { return Double(maxFontSize) }

        let padding: CGFloat = 24
        let availableWidth = max(size.width - padding, 10)
        let availableHeight = max(size.height - padding, 10)

        let fontForSize: (CGFloat) -> NSFont = { fontSize in
            switch self.selectedFont {
            case "handwritten":
                return NSFont(name: "Bradley Hand", size: fontSize) ?? NSFont.systemFont(ofSize: fontSize)
            default:
                return NSFont.systemFont(ofSize: fontSize)
            }
        }

        var low = minFontSize
        var high = maxFontSize
        var bestFit = minFontSize

        while high - low > 0.5 {
            let mid = (low + high) / 2
            let font = fontForSize(mid)
            let textHeight = measureTextHeight(for: text, font: font, width: availableWidth)

            if textHeight <= availableHeight {
                bestFit = mid
                low = mid + 0.5
            } else {
                high = mid - 0.5
            }
        }

        return Double(max(minFontSize, bestFit))
    }

    private func updateDynamicSizing(for size: CGSize) {
        windowSize = size
        guard dynamicSizingEnabled else { return }

        effectiveFontSize = calculateOptimalFontSize(for: noteContent, in: size)
    }

    var currentNSFont: NSFont {
        let size: CGFloat = dynamicSizingEnabled ? CGFloat(effectiveFontSize) : CGFloat(fontSize)

        switch selectedFont {
        case "handwritten":
            return NSFont(name: "Bradley Hand", size: size) ?? NSFont.systemFont(ofSize: size)
        default:
            return NSFont.systemFont(ofSize: size)
        }
    }

    var currentFontNSColor: NSColor {
        switch fontColorName {
        case "blue":
            return NSColor(calibratedRed: 0.0, green: 0.4, blue: 0.8, alpha: 1.0)
        case "red":
            return NSColor(calibratedRed: 0.8, green: 0.0, blue: 0.0, alpha: 1.0)
        case "black":
            return NSColor.black
        default:
            return NSColor(calibratedRed: 0.0, green: 0.4, blue: 0.8, alpha: 1.0)
        }
    }

    var currentBackgroundColor: Color {
        switch backgroundColorName {
        case "clear":
            return Color.clear
        case "white":
            return Color.white
        case "yellow":
            return Color(red: 1.0, green: 0.98, blue: 0.7)
        case "pink":
            return Color(red: 1.0, green: 0.85, blue: 0.9)
        case "blue":
            return Color(red: 0.85, green: 0.95, blue: 1.0)
        case "green":
            return Color(red: 0.88, green: 0.98, blue: 0.88)
        case "purple":
            return Color(red: 0.93, green: 0.88, blue: 0.98)
        case "orange":
            return Color(red: 1.0, green: 0.92, blue: 0.8)
        default:
            return Color(red: 1.0, green: 0.98, blue: 0.7)
        }
    }

    private var isClearReadingAid: Bool {
        isReadingAid && backgroundColorName == "clear"
    }

    private var topBarIconColor: Color {
        Color(white: 0.4)
    }

    private var topBarIconNSColor: NSColor {
        NSColor(white: 0.4, alpha: 1.0)
    }

    @ViewBuilder
    private func topBarIcon(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 14, weight: .medium))
            .foregroundColor(topBarIconColor)
    }
}

struct NoteTextEditor: NSViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    let isEditable: Bool
    let font: NSFont
    let textColor: NSColor
    let tabSpaces: String

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let textView = TabInsertionTextView()
        textView.delegate = context.coordinator
        textView.isEditable = isEditable
        textView.isSelectable = isEditable
        textView.isRichText = false
        textView.allowsUndo = isEditable
        textView.drawsBackground = false
        textView.backgroundColor = .clear
        textView.font = font
        textView.textColor = textColor

        if textView.isEditable != isEditable {
            textView.isEditable = isEditable
        }
        if textView.isSelectable != isEditable {
            textView.isSelectable = isEditable
        }
        if textView.allowsUndo != isEditable {
            textView.allowsUndo = isEditable
        }
        textView.string = text
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.lineFragmentPadding = 0
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.tabSpaces = tabSpaces
        textView.updateWrappedLineIndents()

        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.documentView = textView

        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        guard let textView = nsView.documentView as? TabInsertionTextView else { return }
        context.coordinator.parent = self

        if textView.string != text {
            context.coordinator.isUpdating = true
            textView.string = text
            context.coordinator.isUpdating = false
        }

        textView.font = font
        textView.textColor = textColor

        if textView.isEditable != isEditable {
            textView.isEditable = isEditable
        }
        if textView.isSelectable != isEditable {
            textView.isSelectable = isEditable
        }
        if textView.allowsUndo != isEditable {
            textView.allowsUndo = isEditable
        }

        if textView.tabSpaces != tabSpaces {
            textView.tabSpaces = tabSpaces
        }
        textView.updateWrappedLineIndents()

        if isFocused, textView.window?.firstResponder != textView {
            DispatchQueue.main.async {
                guard let window = textView.window, window.isVisible, window.isOnActiveSpace else { return }
                window.makeFirstResponder(textView)
            }
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: NoteTextEditor
        var isUpdating = false

        init(_ parent: NoteTextEditor) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard !isUpdating,
                  let textView = notification.object as? NSTextView else { return }
            parent.text = textView.string
        }

        func textDidBeginEditing(_ notification: Notification) {
            if !parent.isFocused {
                parent.isFocused = true
            }
        }

        func textDidEndEditing(_ notification: Notification) {
            if parent.isFocused {
                parent.isFocused = false
            }
        }
    }
}

final class TabInsertionTextView: NSTextView {
    var tabSpaces: String = "    "

    /// Keeps soft-wrapped lines aligned with their paragraph's Tab indentation.
    func updateWrappedLineIndents() {
        guard let textStorage,
              !string.isEmpty,
              !tabSpaces.isEmpty else { return }

        let fullText = string as NSString
        let indentUnitLength = (tabSpaces as NSString).length
        let effectiveFont = font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let indentUnitWidth = (tabSpaces as NSString).size(withAttributes: [.font: effectiveFont]).width

        textStorage.beginEditing()
        var paragraphLocation = 0
        while paragraphLocation < fullText.length {
            let paragraphRange = fullText.paragraphRange(
                for: NSRange(location: paragraphLocation, length: 0)
            )
            var indentLevel = 0
            var location = paragraphRange.location
            let paragraphEnd = NSMaxRange(paragraphRange)

            while location + indentUnitLength <= paragraphEnd,
                  fullText.substring(with: NSRange(location: location, length: indentUnitLength)) == self.tabSpaces {
                indentLevel += 1
                location += indentUnitLength
            }

            let style = NSMutableParagraphStyle()
            style.firstLineHeadIndent = 0
            style.headIndent = CGFloat(indentLevel) * indentUnitWidth
            textStorage.addAttribute(.paragraphStyle, value: style, range: paragraphRange)
            paragraphLocation = paragraphEnd
        }
        textStorage.endEditing()

        // A trailing newline has no character range on which to store the new
        // paragraph's style. Reset the insertion style so the next typed line
        // does not inherit the previous paragraph's hanging indent.
        if selectedRange().location == fullText.length,
           let lastCharacter = string.last,
           lastCharacter.isNewline {
            var attributes = typingAttributes
            attributes[.paragraphStyle] = NSMutableParagraphStyle()
            typingAttributes = attributes
        }
    }

    override func didChangeText() {
        super.didChangeText()
        updateWrappedLineIndents()
    }

    override func insertTab(_ sender: Any?) {
        if isEditable {
            insertText(tabSpaces, replacementRange: selectedRange())
        } else {
            super.insertTab(sender)
        }
    }

    override func insertNewline(_ sender: Any?) {
        guard isEditable, selectedRanges.count == 1, !hasMarkedText() else {
            super.insertNewline(sender)
            return
        }

        let selection = selectedRange()
        let text = string as NSString
        let line = text.lineRange(for: NSRange(location: selection.location, length: 0))
        let beforeSelection = NSRange(location: line.location, length: selection.location - line.location)
        let indentation = text.substring(with: beforeSelection).prefix { $0 == " " || $0 == "\t" }

        guard !indentation.isEmpty, text.substring(with: line).contains(where: { !$0.isWhitespace }) else {
            super.insertNewline(sender)
            return
        }

        insertText("\n" + indentation, replacementRange: selection)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if !isEditable {
            return super.performKeyEquivalent(with: event)
        }
        // Handle Command+A for Select All
        if event.modifierFlags.contains(.command) && event.charactersIgnoringModifiers == "a" {
            selectAll(nil)
            return true
        }
        if event.modifierFlags.contains(.command),
           let key = event.charactersIgnoringModifiers?.lowercased() {
            switch key {
            case "d":
                insertText(QuickNoteDateInsertion.dateInsertString(), replacementRange: selectedRange())
                return true
            case "t":
                insertText(QuickNoteDateInsertion.timeInsertString(), replacementRange: selectedRange())
                return true
            default:
                break
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}

struct SettingsView: View {
    @Binding var selectedFont: String
    @Binding var fontSize: Double
    @Binding var fontColorName: String
    @Binding var backgroundColorName: String
    @Binding var stayOnThisScreen: Bool
    @Binding var alwaysOnTop: Bool
    @Binding var dynamicSizingEnabled: Bool
    @Binding var noteOpacity: Double
    @Binding var disappearOnHover: Bool

    let noteId: UUID
    let appDelegate: AppDelegate
    let isReadingAid: Bool

    private var colorOptions: [(name: String, color: Color, display: String)] {
        var options: [(name: String, color: Color, display: String)] = [
            ("white", Color.white, "White"),
            ("yellow", Color(red: 1.0, green: 0.98, blue: 0.7), "Yellow"),
            ("pink", Color(red: 1.0, green: 0.85, blue: 0.9), "Pink"),
            ("blue", Color(red: 0.85, green: 0.95, blue: 1.0), "Blue"),
            ("green", Color(red: 0.88, green: 0.98, blue: 0.88), "Green"),
            ("purple", Color(red: 0.93, green: 0.88, blue: 0.98), "Purple"),
            ("orange", Color(red: 1.0, green: 0.92, blue: 0.8), "Orange")
        ]
        if isReadingAid {
            options.insert(("clear", Color.clear, "Clear"), at: 0)
        }
        return options
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Settings")
                    .font(.title2)
                    .bold()
                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.top, 24)
            .padding(.bottom, 16)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Font Style")
                            .font(.headline)

                        Picker("", selection: $selectedFont) {
                            Text("Regular").tag("regular")
                            Text("Handwritten").tag("handwritten")
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Dynamic Text Sizing")
                                .font(.headline)
                            Spacer()
                            Toggle("", isOn: $dynamicSizingEnabled)
                                .labelsHidden()
                        }

                        Text("Automatically adjusts text size to fit the window")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    Divider()
                        .padding(.vertical, 4)

                    if !dynamicSizingEnabled {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Font Size: \(Int(fontSize))pt")
                                .font(.headline)

                            Slider(value: $fontSize, in: 10...32, step: 1)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("Font Size")
                                    .font(.headline)
                                Spacer()
                                Text("Auto")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }

                            Text("Disable dynamic sizing to adjust manually")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Pen Color")
                            .font(.headline)

                        HStack(spacing: 16) {
                            ForEach([("blue", Color(red: 0.0, green: 0.4, blue: 0.8), "Blue"),
                                     ("red", Color(red: 0.8, green: 0.0, blue: 0.0), "Red"),
                                     ("black", Color.black, "Black")], id: \.0) { option in
                                Button(action: {
                                    fontColorName = option.0
                                }) {
                                    VStack(spacing: 4) {
                                        Circle()
                                            .fill(option.1)
                                            .frame(width: 40, height: 40)
                                            .overlay(
                                                Circle()
                                                    .stroke(fontColorName == option.0 ? Color.blue : Color.gray.opacity(0.3), lineWidth: fontColorName == option.0 ? 3 : 1)
                                            )

                                        Text(option.2)
                                            .font(.caption)
                                            .foregroundColor(.primary)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Background Color")
                            .font(.headline)

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 60))], spacing: 12) {
                            ForEach(colorOptions, id: \.name) { option in
                                Button(action: {
                                    backgroundColorName = option.name
                                }) {
                                    VStack(spacing: 4) {
                                        RoundedRectangle(cornerRadius: 8)
                                            .fill(option.color)
                                            .frame(width: 50, height: 50)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 8)
                                                    .stroke(backgroundColorName == option.name ? Color.blue : Color.gray.opacity(0.3), lineWidth: backgroundColorName == option.name ? 3 : 1)
                                            )

                                        Text(option.display)
                                            .font(.caption)
                                            .foregroundColor(.primary)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Divider()
                        .padding(.vertical, 4)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Note Opacity: \(Int(noteOpacity * 100))%")
                            .font(.headline)

                        Slider(value: $noteOpacity, in: 0.2...1.0, step: 0.05)

                        Text("Adjust transparency like the Clock app")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    Divider()
                        .padding(.vertical, 4)

                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("Hide on Hover", isOn: $disappearOnHover)

                        Text("Hold Command to keep the note visible while hovering")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    Divider()
                        .padding(.vertical, 4)

                    Toggle("Always on Top", isOn: $alwaysOnTop)
                        .onChange(of: alwaysOnTop) { _, newValue in
                            appDelegate.updateAlwaysOnTop(for: noteId, alwaysOnTop: newValue)
                        }

                    Toggle("Stay on This Desktop", isOn: $stayOnThisScreen)
                        .onChange(of: stayOnThisScreen) { _, newValue in
                            appDelegate.updateStayOnThisScreen(for: noteId, stayOnThisScreen: newValue)
                        }

                    Divider()
                        .padding(.vertical, 4)

                    VStack(spacing: 8) {
                        Text("Enjoying CoolQuickNote?")
                            .font(.headline)
                            .foregroundColor(.secondary)

                        Button(action: {
                            appDelegate.presentTipJar(from: appDelegate.settingsPanels[noteId])
                        }) {
                            HStack(spacing: 6) {
                                Image(systemName: "cup.and.saucer.fill")
                                Text("Leave a Tip")
                            }
                            .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.bordered)
                        .tint(.secondary)
                        .frame(maxWidth: .infinity)

                        Text("Tipping is greatly appreciated but not necessary")
                            .font(.caption)
                            .foregroundColor(.secondary.opacity(0.7))
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 8)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
            }

            HStack {
                Spacer()
                Button("Done") {
                    if let settingsPanel = appDelegate.settingsPanels[noteId] {
                        settingsPanel.close()
                    } else {
                        NSApp.keyWindow?.close()
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .background(Color(NSColor.windowBackgroundColor))
        }
        .frame(width: 400, height: 550)
    }
}

struct WindowAccessor: NSViewRepresentable {
    @Binding var window: NSWindow?

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            self.window = view.window
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            self.window = nsView.window
        }
    }
}

struct HoverAndWindowController: NSViewRepresentable {
    @Binding var isHovering: Bool
    @Binding var isCommandKeyPressed: Bool
    let disappearOnHover: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(isHovering: $isHovering, isCommandKeyPressed: $isCommandKeyPressed)
    }

    func makeNSView(context: Context) -> HoverControlView {
        let view = HoverControlView()
        view.coordinator = context.coordinator
        context.coordinator.disappearOnHover = disappearOnHover
        return view
    }

    func updateNSView(_ nsView: HoverControlView, context: Context) {
        context.coordinator.disappearOnHover = disappearOnHover
        nsView.refreshHoverState()
    }

    class Coordinator {
        @Binding var isHovering: Bool
        @Binding var isCommandKeyPressed: Bool
        var disappearOnHover: Bool = false
        var isMouseButtonPressed: Bool = false
        var isPointerInside: Bool = false
        var isContextMenuOpen: Bool = false

        private var updateWorkItem: DispatchWorkItem?
        private var hoverWorkItem: DispatchWorkItem?
        private let hoverDismissDelay: TimeInterval = 0.75

        init(isHovering: Binding<Bool>, isCommandKeyPressed: Binding<Bool>) {
            _isHovering = isHovering
            _isCommandKeyPressed = isCommandKeyPressed
        }

        func updateWindow(_ window: NSWindow?, hovering: Bool, commandPressed: Bool) {
            updateWorkItem?.cancel()

            let shouldIgnore = hovering && !commandPressed && !isMouseButtonPressed && !isContextMenuOpen && disappearOnHover
            let workItem = DispatchWorkItem { [weak window] in
                guard let window, window.isVisible, window.isOnActiveSpace else { return }
                if window.ignoresMouseEvents != shouldIgnore {
                    window.ignoresMouseEvents = shouldIgnore
                }
                let shouldAllowMove = !shouldIgnore
                if window.isMovableByWindowBackground != shouldAllowMove {
                    window.isMovableByWindowBackground = shouldAllowMove
                }
                let targetAlpha: CGFloat = shouldIgnore ? 0.0 : 1.0
                if window.alphaValue != targetAlpha {
                    window.alphaValue = targetAlpha
                }
                if window.hasShadow == shouldIgnore {
                    window.hasShadow = !shouldIgnore
                }
            }

            updateWorkItem = workItem
            DispatchQueue.main.async(execute: workItem)
        }

        func pointerChanged(isInside: Bool, window: NSWindow?) {
            isPointerInside = isInside
            hoverWorkItem?.cancel()

            if isInside {
                scheduleHoverDismissal(window: window)
            } else {
                isHovering = false
                updateWindow(window, hovering: false, commandPressed: isCommandKeyPressed)
            }
        }

        func mouseButtonChanged(isPressed: Bool, window: NSWindow?) {
            isMouseButtonPressed = isPressed
            hoverWorkItem?.cancel()

            if isPressed {
                isHovering = false
                updateWindow(window, hovering: false, commandPressed: isCommandKeyPressed)
            } else if isPointerInside {
                scheduleHoverDismissal(window: window)
            }
        }

        func contextMenuChanged(isOpen: Bool, window: NSWindow?) {
            isContextMenuOpen = isOpen
            hoverWorkItem?.cancel()

            if isOpen {
                isHovering = false
                updateWindow(window, hovering: false, commandPressed: isCommandKeyPressed)
            } else if isPointerInside {
                scheduleHoverDismissal(window: window)
            }
        }

        private func scheduleHoverDismissal(window: NSWindow?) {
            hoverWorkItem?.cancel()

            let workItem = DispatchWorkItem { [weak self, weak window] in
                guard let self, let window, window.isVisible, window.isOnActiveSpace,
                      self.isPointerInside,
                      !self.isMouseButtonPressed,
                      !self.isContextMenuOpen else { return }
                self.isHovering = true
                self.updateWindow(window, hovering: true, commandPressed: self.isCommandKeyPressed)
            }

            hoverWorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + hoverDismissDelay, execute: workItem)
        }
    }
}

final class HoverControlView: NSView {
    weak var coordinator: HoverAndWindowController.Coordinator?
    private var flagsMonitor: Any?
    private var localMouseMonitor: Any?
    private var globalMouseMonitor: Any?
    private var activeSpaceObserver: Any?
    private var menuBeginObserver: Any?
    private var menuEndObserver: Any?
    private var menuTrackingDepth: Int = 0
    private var isMenuTracking: Bool = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupMonitors()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupMonitors()
    }

    deinit {
        removeMonitors()
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    }

    override func layout() {
        super.layout()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            removeMonitors()
        } else {
            setupMonitors()
            refreshHoverState()
        }
    }

    func refreshHoverState() {
        DispatchQueue.main.async { [weak self] in
            self?.updateHoverState(with: nil)
        }
    }

    private func setupMonitors() {
        if flagsMonitor == nil {
            flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
                self?.updateHoverState(with: event)
                return event
            }
        }

        if localMouseMonitor == nil {
            localMouseMonitor = NSEvent.addLocalMonitorForEvents(
                matching: [
                    .mouseMoved,
                    .leftMouseDown, .leftMouseUp, .leftMouseDragged,
                    .rightMouseDown, .rightMouseUp, .rightMouseDragged,
                    .otherMouseDown, .otherMouseUp, .otherMouseDragged
                ]
            ) { [weak self] event in
                if event.window === self?.window {
                    switch event.type {
                    case .leftMouseDown, .rightMouseDown, .otherMouseDown:
                        self?.coordinator?.mouseButtonChanged(isPressed: true, window: self?.window)
                    case .leftMouseUp, .rightMouseUp, .otherMouseUp:
                        self?.coordinator?.mouseButtonChanged(isPressed: false, window: self?.window)
                    default:
                        break
                    }
                }
                self?.handleMouseEvent(event)
                return event
            }
        }

        if globalMouseMonitor == nil {
            globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(
                matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
            ) { [weak self] event in
                self?.handleMouseEvent(event)
            }
        }

        if activeSpaceObserver == nil {
            activeSpaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.refreshHoverState()
            }
        }

        if menuBeginObserver == nil {
            menuBeginObserver = NotificationCenter.default.addObserver(
                forName: NSMenu.didBeginTrackingNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.updateMenuTracking(started: true)
            }
        }

        if menuEndObserver == nil {
            menuEndObserver = NotificationCenter.default.addObserver(
                forName: NSMenu.didEndTrackingNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.updateMenuTracking(started: false)
            }
        }
    }

    private func removeMonitors() {
        if let monitor = flagsMonitor {
            NSEvent.removeMonitor(monitor)
            flagsMonitor = nil
        }
        if let monitor = localMouseMonitor {
            NSEvent.removeMonitor(monitor)
            localMouseMonitor = nil
        }
        if let monitor = globalMouseMonitor {
            NSEvent.removeMonitor(monitor)
            globalMouseMonitor = nil
        }
        if let observer = activeSpaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            activeSpaceObserver = nil
        }
        if let observer = menuBeginObserver {
            NotificationCenter.default.removeObserver(observer)
            menuBeginObserver = nil
        }
        if let observer = menuEndObserver {
            NotificationCenter.default.removeObserver(observer)
            menuEndObserver = nil
        }
        menuTrackingDepth = 0
        isMenuTracking = false
    }

    private func updateMenuTracking(started: Bool) {
        let wasTracking = isMenuTracking
        if started {
            menuTrackingDepth += 1
        } else if menuTrackingDepth > 0 {
            menuTrackingDepth -= 1
        }
        isMenuTracking = menuTrackingDepth > 0
        if !wasTracking && isMenuTracking {
            coordinator?.contextMenuChanged(isOpen: true, window: window)
        } else if wasTracking && !isMenuTracking {
            coordinator?.contextMenuChanged(isOpen: false, window: window)
        }
    }

    private func handleMouseEvent(_ event: NSEvent?) {
        DispatchQueue.main.async { [weak self] in
            self?.updateHoverState(with: event)
        }
    }

    private func updateHoverState(with event: NSEvent?) {
        guard let coordinator = coordinator, let window = window else { return }
        let isOnActiveSpace = window.isVisible && window.isOnActiveSpace
        let isHoveringNow = isOnActiveSpace && window.frame.contains(NSEvent.mouseLocation)
        if coordinator.isPointerInside != isHoveringNow {
            coordinator.pointerChanged(isInside: isHoveringNow, window: window)
        }
        guard isOnActiveSpace else {
            if coordinator.isMouseButtonPressed {
                coordinator.mouseButtonChanged(isPressed: false, window: window)
            }
            return
        }

        let commandPressed = (event?.modifierFlags ?? NSEvent.modifierFlags).contains(.command)
        if coordinator.isCommandKeyPressed != commandPressed {
            coordinator.isCommandKeyPressed = commandPressed
        }

        if !isMenuTracking && !coordinator.isMouseButtonPressed {
            coordinator.updateWindow(window, hovering: coordinator.isHovering, commandPressed: coordinator.isCommandKeyPressed)
        }
    }
}

#Preview {
    ContentView(noteId: UUID(), appDelegate: AppDelegate())
}

// MARK: - StoreKit Manager

@MainActor
class StoreKitManager: ObservableObject {
    // Published properties for UI updates
    @Published var products: [Product] = []
    @Published var purchaseState: PurchaseState = .idle
    @Published var errorMessage: String?

    // Product identifiers
    private let productIdentifiers: Set<String> = [
        "com.coolquicknote.tip.small",
        "com.coolquicknote.tip.medium",
        "com.coolquicknote.tip.large"
    ]

    // Transaction listener
    private var updateListenerTask: Task<Void, Error>?

    // Purchase states
    enum PurchaseState: Equatable {
        case idle
        case loading
        case purchasing
        case purchased
        case failed(Error)
        case cancelled

        static func == (lhs: PurchaseState, rhs: PurchaseState) -> Bool {
            switch (lhs, rhs) {
            case (.idle, .idle),
                 (.loading, .loading),
                 (.purchasing, .purchasing),
                 (.purchased, .purchased),
                 (.cancelled, .cancelled):
                return true
            case (.failed, .failed):
                return true
            default:
                return false
            }
        }
    }

    init() {
        // Start listening for transaction updates
        updateListenerTask = listenForTransactions()

        // Load products on initialization
        Task {
            await loadProducts()
        }
    }

    deinit {
        updateListenerTask?.cancel()
    }

    // MARK: - Load Products

    /// Loads available products from the App Store
    func loadProducts() async {
        purchaseState = .loading

        do {
            // Request products from App Store
            let storeProducts = try await Product.products(for: productIdentifiers)

            // Sort products by price (lowest to highest)
            self.products = storeProducts.sorted { $0.price < $1.price }

            purchaseState = .idle
            print("✅ Loaded \(products.count) products")
        } catch {
            purchaseState = .failed(error)
            errorMessage = "Failed to load products: \(error.localizedDescription)"
            print("❌ Failed to load products: \(error)")
        }
    }

    // MARK: - Purchase Product

    /// Purchases a product
    func purchase(_ product: Product) async {
        purchaseState = .purchasing

        do {
            // Attempt purchase
            let result = try await product.purchase()

            // Handle purchase result
            switch result {
            case .success(let verification):
                // Verify the transaction
                let transaction = try checkVerified(verification)

                // Deliver content to the user
                await deliverPurchase(transaction: transaction)

                // Mark transaction as finished
                await transaction.finish()

                purchaseState = .purchased
                print("✅ Purchase successful: \(product.displayName)")

            case .userCancelled:
                purchaseState = .cancelled
                print("ℹ️ User cancelled purchase")

            case .pending:
                purchaseState = .idle
                errorMessage = "Purchase is pending approval"
                print("⏳ Purchase pending approval")

            @unknown default:
                purchaseState = .idle
                print("⚠️ Unknown purchase result")
            }

        } catch {
            purchaseState = .failed(error)
            errorMessage = "Purchase failed: \(error.localizedDescription)"
            print("❌ Purchase failed: \(error)")
        }
    }

    // MARK: - Transaction Verification

    /// Verifies a transaction to ensure it's legitimate
    nonisolated private func checkVerified<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .unverified(_, let error):
            // Transaction failed verification
            throw error
        case .verified(let safe):
            // Transaction is verified
            return safe
        }
    }

    // MARK: - Deliver Purchase

    /// Delivers the purchased content to the user
    private func deliverPurchase(transaction: StoreKit.Transaction) async {
        // For consumable products (tips), we just need to acknowledge the purchase
        // No need to persist anything since it's a one-time tip
        print("✅ Delivered purchase: \(transaction.productID)")
    }

    // MARK: - Transaction Listener

    /// Listens for transaction updates from the App Store
    private func listenForTransactions() -> Task<Void, Error> {
        return Task.detached {
            // Iterate through transaction updates
            for await result in StoreKit.Transaction.updates {
                do {
                    let transaction = try self.checkVerified(result)

                    // Deliver the purchase
                    await self.deliverPurchase(transaction: transaction)

                    // Finish the transaction
                    await transaction.finish()
                } catch {
                    print("❌ Transaction verification failed: \(error)")
                }
            }
        }
    }

    // MARK: - Helper Methods

    /// Resets the purchase state
    func resetPurchaseState() {
        purchaseState = .idle
        errorMessage = nil
    }

    /// Gets a product by its identifier
    func product(for identifier: String) -> Product? {
        products.first { $0.id == identifier }
    }

    /// Checks if products are loaded
    var hasLoadedProducts: Bool {
        !products.isEmpty
    }
}

// MARK: - Tip Jar View

import StoreKit

struct TipJarView: View {
    @Binding var isPresented: Bool
    @StateObject private var storeKit = StoreKitManager()
    @State private var selectedProduct: Product?
    @State private var showThankYou = false

    var body: some View {
        VStack(spacing: 24) {
            // Header
            VStack(spacing: 12) {
                Image(systemName: "heart.circle.fill")
                    .font(.system(size: 48))
                    .foregroundColor(.pink.opacity(0.7))

                Text("Support Development")
                    .font(.title2.bold())

                Text("Your tips help keep this app free, ad-free, and constantly improving")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 20)

            Divider()
                .padding(.horizontal)

            // Loading or Product Options
            if storeKit.hasLoadedProducts {
                VStack(spacing: 12) {
                    Text("Choose an amount")
                        .font(.headline)
                        .foregroundColor(.secondary)

                    HStack(spacing: 10) {
                        ForEach(storeKit.products, id: \.id) { product in
                            ProductTipButton(
                                product: product,
                                isSelected: selectedProduct?.id == product.id,
                                isDisabled: storeKit.purchaseState == .purchasing
                            ) {
                                selectedProduct = product
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                }
            } else {
                ProgressView("Loading options...")
                    .padding()
            }

            // Error Message
            if let errorMessage = storeKit.errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundColor(.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
            }

            // Purchase Button
            if let product = selectedProduct {
                Button(action: {
                    Task {
                        await purchaseProduct(product)
                    }
                }) {
                    HStack {
                        if storeKit.purchaseState == .purchasing {
                            ProgressView()
                                .scaleEffect(0.8)
                                .frame(width: 20, height: 20)
                        } else {
                            Image(systemName: "heart.fill")
                        }
                        Text(storeKit.purchaseState == .purchasing ? "Processing..." : "Tip \(product.displayPrice)")
                    }
                    .font(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(storeKit.purchaseState == .purchasing ? Color.gray : Color.blue)
                    .cornerRadius(12)
                }
                .buttonStyle(.plain)
                .disabled(storeKit.purchaseState == .purchasing)
                .padding(.horizontal)
                .transition(.scale.combined(with: .opacity))
            }

            Spacer()

            // Footer note
            VStack(spacing: 8) {
                Text("100% optional – no pressure at all")
                    .font(.subheadline)
                    .foregroundColor(.secondary)

                Text("The app will always remain free\nwith all features")
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .foregroundColor(.secondary.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.bottom, 20)

            // Close button
            Button("Not Now") {
                isPresented = false
            }
            .buttonStyle(.bordered)
            .padding(.bottom, 16)
        }
        .frame(maxWidth: 400, maxHeight: 500)
        .padding(.horizontal, 16)
        .animation(.spring(response: 0.3), value: selectedProduct)
        .alert("Thank You! 💙", isPresented: $showThankYou) {
            Button("You're Welcome!") {
                isPresented = false
            }
        } message: {
            Text("Your support means everything! Thanks for helping keep this app free and awesome.")
        }
        .onChange(of: storeKit.purchaseState) { _, newState in
            if case .purchased = newState {
                showThankYou = true
                storeKit.resetPurchaseState()
            }
        }
        .onAppear {
            print("📱 TipJarView appeared")
            print("📱 Products loaded: \(storeKit.hasLoadedProducts)")
            print("📱 Product count: \(storeKit.products.count)")
            print("📱 Purchase state: \(storeKit.purchaseState)")
            if let error = storeKit.errorMessage {
                print("📱 Error: \(error)")
            }
        }
    }

    private func purchaseProduct(_ product: Product) async {
        await storeKit.purchase(product)
    }
}

// MARK: - Product Tip Button Component
struct ProductTipButton: View {
    let product: Product
    let isSelected: Bool
    let isDisabled: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(spacing: 6) {
                Text(product.displayPrice)
                    .font(.title3.bold())
                    .foregroundColor(isSelected ? .white : .primary)
                    .minimumScaleFactor(0.8)
                    .lineLimit(1)

                Text(descriptionForProduct(product))
                    .font(.caption2)
                    .foregroundColor(isSelected ? .white.opacity(0.9) : .secondary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 70)
            .padding(.horizontal, 4)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(isSelected ? Color.blue : Color.secondary.opacity(0.1))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(isSelected ? Color.blue : Color.clear, lineWidth: 2)
            )
            .opacity(isDisabled ? 0.6 : 1.0)
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
    }

    private func descriptionForProduct(_ product: Product) -> String {
        // Map product IDs to friendly descriptions
        if product.id.contains("small") {
            return "Coffee"
        } else if product.id.contains("medium") {
            return "Generous"
        } else if product.id.contains("large") {
            return "Amazing!"
        } else {
            return "Tip"
        }
    }
}
