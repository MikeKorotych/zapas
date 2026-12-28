import SwiftUI

/// A system check box or switch in the green of the app. A tint on the whole window would colour the texts of its buttons and menus too.
struct GreenToggle<Look: ToggleStyle>: ToggleStyle {
    let look: Look

    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration).toggleStyle(look).tint(Theme.action)
    }
}

extension ToggleStyle {
    static func green<Look: ToggleStyle>(_ look: Look) -> Self where Self == GreenToggle<Look> { GreenToggle(look: look) }
}
