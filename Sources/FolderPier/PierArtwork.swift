import SwiftUI

/// A folder and drive sharing one link. All layers scale with the window.
struct PierArtwork: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14)
                .fill(LinearGradient(colors: [.indigo, .blue], startPoint: .top, endPoint: .bottom))
                .frame(width: 128, height: 83)
                .overlay(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 9)
                        .fill(.indigo).frame(width: 54, height: 22).offset(y: -9)
                }
            RoundedRectangle(cornerRadius: 9)
                .fill(.white.gradient).frame(width: 112, height: 68).offset(y: -1)
            RoundedRectangle(cornerRadius: 13)
                .fill(LinearGradient(colors: [.cyan, .blue], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 134, height: 73)
                .overlay {
                    Image(systemName: "link")
                        .font(.system(size: 33, weight: .semibold)).foregroundStyle(.white)
                }
                .offset(y: 12)
        }
        .rotationEffect(.degrees(-8))
        .offset(x: -12, y: -4)
        .shadow(color: .blue.opacity(0.16), radius: 11, y: 7)
        .overlay(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: 11)
                .fill(LinearGradient(colors: [.gray, .black], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 66, height: 42)
                .overlay(alignment: .bottom) {
                    HStack {
                        Capsule().fill(.black).frame(width: 28, height: 4)
                        Circle().fill(.mint).frame(width: 5, height: 5)
                    }.padding(9)
                }
                .rotationEffect(.degrees(8)).shadow(radius: 3, y: 4)
                .offset(x: 18, y: 3)
        }
        .accessibilityHidden(true)
    }
}
