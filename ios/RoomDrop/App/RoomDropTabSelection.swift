import SwiftUI

private struct RoomDropSelectedTabKey: EnvironmentKey {
    static var defaultValue: Binding<RoomDropTab>? { nil }
}

extension EnvironmentValues {
    var roomDropSelectedTab: Binding<RoomDropTab>? {
        get { self[RoomDropSelectedTabKey.self] }
        set { self[RoomDropSelectedTabKey.self] = newValue }
    }
}
