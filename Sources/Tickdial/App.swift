import AppKit

@main
enum Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let arguments = Array(CommandLine.arguments.dropFirst())
        let menuBar = MenuBar()
        if arguments.first?.hasPrefix("--") == true {
            Task { @MainActor in exit(await runCommand(arguments)) }
        } else {
            app.delegate = menuBar
        }
        withExtendedLifetime(menuBar) { app.run() }
    }
}
