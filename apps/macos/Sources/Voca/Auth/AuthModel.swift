import Foundation
import SwiftUI

/// Phase 4 placeholder — Supabase auth (PKCE, Google/GitHub OAuth).
@MainActor
@Observable
final class AuthModel {
    static let shared = AuthModel()
    private init() {}

    var isSignedIn = false
    var userEmail: String?

    // TODO(Phase 4): implement supabase-swift PKCE flow
}
