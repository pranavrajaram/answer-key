/// macOS only finds the Messages extension inside an app, so this one exists to hold it.
/// Everything happens in Messages: opening the app does nothing and it quits at once.
@main enum MacApp {
    static func main() {}
}
