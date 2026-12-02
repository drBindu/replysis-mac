import SwiftUI
import UniformTypeIdentifiers

/// "Your stories" (Windows StoryBankWindow, 2026-11-29): the candidate writes real projects, conflicts, failures and wins,
/// and the one that fits a question grounds the answer (StoryBank). Minimal on the Mac: a list, a title and the story, add,
/// delete, and import from a text file split at blank lines. Saved only once the saved stories have been read, and only when
/// something was changed here (Windows overnight round 1).
struct StoryBankView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var stories: [Story] = []
    @State private var selectedID: String?
    @State private var loaded = StoryBank.isLoaded
    @State private var changed = false
    @State private var importNote = ""

    private var selectedIndex: Int? { stories.firstIndex { $0.id == selectedID } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Your stories").font(.system(size: 17, weight: .bold))
                Spacer()
                Button("Done") { saveIfChanged(); dismiss() }.keyboardShortcut(.defaultAction)
            }
            Text("Write real projects, conflicts, failures and wins in your own words. When a question fits one, the answer is told from it. Kept on this Mac.")
                .font(.system(size: 11)).foregroundColor(.secondary)
            if !loaded {
                Text("Loading your stories").font(.system(size: 12)).foregroundColor(.secondary)
                Spacer()
            } else {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        List(selection: $selectedID) {
                            ForEach(stories) { s in
                                Text(s.title.isEmpty ? String(s.text.prefix(40)) : s.title).lineLimit(1).tag(s.id)
                            }
                        }
                        .frame(width: 200)
                        HStack {
                            Button("New") { addStory() }.disabled(stories.count >= StoryBank.maxStories)
                            Button("Import") { importFile() }
                            Button("Delete") { deleteSelected() }.disabled(selectedIndex == nil)
                        }
                        if !importNote.isEmpty {
                            Text(importNote).font(.system(size: 11)).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if let i = selectedIndex {
                        VStack(alignment: .leading, spacing: 6) {
                            TextField("Title", text: Binding(get: { stories[i].title }, set: { stories[i].title = $0; changed = true }))
                            TextEditor(text: Binding(get: { stories[i].text },
                                                     set: { stories[i].text = String($0.prefix(StoryBank.maxStoryChars)); changed = true }))
                                .font(.system(size: 12))
                            Text("\(stories[i].text.count) of \(StoryBank.maxStoryChars) characters")
                                .font(.system(size: 10)).foregroundColor(.secondary)
                        }
                    } else {
                        Text(stories.isEmpty ? "No stories yet. Choose New to write one." : "Choose a story to edit it.")
                            .font(.system(size: 12)).foregroundColor(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
        .padding(18)
        .frame(width: 640, height: 440)
        .onAppear(perform: refresh)
        .onDisappear { saveIfChanged() }
    }

    private func refresh() {
        loaded = StoryBank.isLoaded
        if loaded { stories = StoryBank.all; selectedID = stories.first?.id; return }
        // Opened before the saved stories were read: wait for them, never show or save an empty list in their place.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { refresh() }
    }

    private func addStory() {
        let s = Story.new(title: "", text: "")
        stories.insert(s, at: 0); selectedID = s.id; changed = true
    }

    private func deleteSelected() {
        guard let i = selectedIndex else { return }
        stories.remove(at: i); selectedID = stories.first?.id; changed = true
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .text]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url,
              let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        let found = StoryBank.splitImported(text)
        guard !found.isEmpty else { return }
        // Only as many as there is room for: the oldest saved stories were silently dropped to make space (review 2026-12-02).
        let room = max(0, StoryBank.maxStories - stories.count)
        let taken = Array(found.prefix(room))
        importNote = taken.count < found.count
            ? "Added \(taken.count) of \(found.count) stories. Up to \(StoryBank.maxStories) can be kept, so delete some to add the rest."
            : ""
        guard !taken.isEmpty else { return }
        stories = taken + stories
        selectedID = stories.first?.id; changed = true
    }

    private func saveIfChanged() {
        guard changed, loaded else { return }
        changed = false
        let kept = stories.map { s -> Story in var c = s; c.updatedUtc = Date(); return c }.filter { !$0.text.trimmedWS.isEmpty }
        StoryBank.save(kept)
    }
}
