//
//  FoldLayout.swift
//  Moonbeam
//

import SwiftUI
import UIKit

/// How open a foldable iPhone (like the iPhone Duo) is. Devices without a
/// hinge, and iOS versions before 27.1, report `.unavailable`.
enum HingeState: Equatable {
    case unavailable, closed, partiallyOpen, fullyOpen
}

extension EnvironmentValues {
    @Entry var hingeState: HingeState = .unavailable
    /// The full size of the window, used to find where the fold runs.
    @Entry var windowSize: CGSize = .zero
}

/// Watches the hinge with `UIHingeInteraction`, which SwiftUI has no
/// equivalent for yet.
struct HingeObserver: UIViewRepresentable {
    @Binding var state: HingeState

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        if #available(iOS 27.1, *) {
            let binding = $state
            view.addInteraction(UIHingeInteraction { _, update in
                let state: HingeState
                switch update.hinge?.status {
                case .closed: state = .closed
                case .partiallyOpen: state = .partiallyOpen
                case .fullyOpen: state = .fullyOpen
                default: state = .unavailable
                }
                if binding.wrappedValue != state {
                    binding.wrappedValue = state
                }
            })
        }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

extension View {
    /// Publishes the hinge state and window size to everything inside.
    func observesFold() -> some View {
        modifier(FoldObserving())
    }
}

private struct FoldObserving: ViewModifier {
    @State private var hinge: HingeState = .unavailable
    @State private var windowSize: CGSize = .zero

    func body(content: Content) -> some View {
        content
            .environment(\.hingeState, hinge)
            .environment(\.windowSize, windowSize)
            .background {
                GeometryReader { proxy in
                    HingeObserver(state: $hinge)
                        .onAppear { windowSize = proxy.size }
                        .onChange(of: proxy.size) { _, size in windowSize = size }
                }
                .ignoresSafeArea()
            }
    }
}

/// Lays out two columns on a landscape screen. When the device is partly
/// folded like a book, each column sits on its own side of the fold; when it's
/// flat, the columns sit together at a comfortable width.
struct FoldColumns<Leading: View, Trailing: View>: View {
    /// The space the columns get, in global coordinates, from a GeometryReader
    /// around the scroll view.
    let frame: CGRect
    var spacing: CGFloat = 20
    var alignment: VerticalAlignment = .top
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing

    @Environment(\.hingeState) private var hinge
    @Environment(\.windowSize) private var windowSize

    private let margin: CGFloat = 20
    /// Keeps content clear of the crease either side of the fold.
    private let foldGap: CGFloat = 64

    var body: some View {
        Group { columns }
            .animation(.smooth, value: hinge)
    }

    @ViewBuilder private var columns: some View {
        if hinge == .partiallyOpen, windowSize.width > 0 {
            let fold = windowSize.width / 2 - frame.minX
            HStack(alignment: alignment, spacing: foldGap) {
                leading
                    .frame(width: max(0, fold - foldGap / 2 - margin))
                trailing
                    .frame(width: max(0, frame.width - fold - foldGap / 2 - margin))
            }
            .padding(.horizontal, margin)
            .frame(width: frame.width, alignment: .leading)
        } else {
            HStack(alignment: alignment, spacing: spacing) {
                leading.frame(maxWidth: .infinity)
                trailing.frame(maxWidth: .infinity)
            }
            .padding(.horizontal, margin)
            .moonbeamReadableWidth(940)
        }
    }
}

extension CGSize {
    /// A landscape screen wide enough for two columns, like the unfolded iPhone Duo.
    var fitsTwoColumns: Bool { width > height && width >= 700 }
}
