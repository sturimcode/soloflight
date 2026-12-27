import Foundation
import Supply

// The app can't go online, because it has macOS block that for good. This small program gets the two models for it, and asks for the number of the newest version if the person wants that. It can do nothing
// else: what it fetches, from where, and into which folder is written down in Manifest.swift and Newest.swift, and the app can only tell it which of the two to do.

guard Fence.close(around: Manifest.home) else { exit(1) }
serve(.now, in: Manifest.home)
