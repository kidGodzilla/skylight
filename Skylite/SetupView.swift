import SwiftUI

struct SetupView: View {
    @ObservedObject var setup: Setup
    var body: some View { Text("\(String(describing: setup.step))").frame(width: 720, height: 520) }
}
