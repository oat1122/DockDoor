import SwiftUI

struct SquiggleDivider: View {
    var color: Color = .primary
    var body: some View {
        Image("CuteDivider")
            .resizable()
            .scaledToFit()
            .frame(width: 51, height: 7)
            .foregroundStyle(color)
            .opacity(0.5)
    }
}

#if DEBUG && !LOCAL_BUILD
    #Preview {
        SquiggleDivider()
    }
#endif
