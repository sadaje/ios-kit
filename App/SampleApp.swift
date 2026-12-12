import SwiftUI

// A tiny app with a counter, a text field and a second screen,
// so the UI test has something real to tap through.

@main
struct SampleApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    @State private var count = 0
    @State private var name = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Text("Hello from iOS")
                    .font(.largeTitle.bold())
                    .accessibilityIdentifier("title")

                Text("Taps: \(count)")
                    .font(.title2)
                    .accessibilityIdentifier("countLabel")

                Button("Tap me") { count += 1 }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("tapButton")

                TextField("Your name", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .padding(.horizontal, 40)
                    .accessibilityIdentifier("nameField")

                NavigationLink("Open details") {
                    DetailView(name: name, count: count)
                }
                .accessibilityIdentifier("detailsLink")
            }
            .padding()
            .navigationTitle("Sample App")
        }
    }
}

struct DetailView: View {
    let name: String
    let count: Int

    var body: some View {
        VStack(spacing: 16) {
            Text(name.isEmpty ? "Hi there!" : "Hi \(name)!")
                .font(.title)
                .accessibilityIdentifier("greeting")
            Text("You tapped \(count) times.")
                .accessibilityIdentifier("summary")
            Text(UIDevice.current.model + " · iOS " + UIDevice.current.systemVersion)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("deviceInfo")
        }
        .padding()
        .navigationTitle("Details")
    }
}
