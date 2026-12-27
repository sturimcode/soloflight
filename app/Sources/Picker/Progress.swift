extension Picker {
    public enum Reading: Sendable, Equatable {
        case instructions, apps, window(String), extra, answer
    }

    /// A reading begins with the number of tokens still to come. After each bite it says how many it read and how long that took.
    public enum Progress: Sendable {
        case load(Double)
        case reading(Reading, left: Int, tokens: Int = 0, seconds: Double = 0)
        case windows(Bool), deciding(Bool)
        case idle
    }
}
