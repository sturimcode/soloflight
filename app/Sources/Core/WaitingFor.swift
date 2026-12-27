/// What still stands between the person and the next step. A window is named only by its app.
public enum WaitingFor: Equatable, Sendable {
    case speech(afterUpdate: Bool)
    case action, instructions, reading(String), windows, decision, quiet, app(String)
    case answer
}
