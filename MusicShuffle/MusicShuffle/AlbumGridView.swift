//
//  AlbumGridView.swift
//  MusicShuffle
//

import SwiftUI

/// A grid of covers with three rows. It scrolls sideways only. The albums fill each column from
/// the top down, then the next column to the right. The columns at the left and the right of the
/// middle column can be cut off by the screen edges.
struct AlbumGrid<Cell: View>: View {
    let count: Int
    /// The item to bring to the middle of the screen, from 0. Change it to scroll to another item.
    let focus: Int?
    /// Makes the cover at an index. The first value is the side length of the cover.
    @ViewBuilder var cell: (Int, CGFloat) -> Cell

    static var rowCount: Int { 3 }
    static var gap: CGFloat { 10 }
    /// The height of the text under a cover.
    static var captionHeight: CGFloat { 40 }
    static var captionGap: CGFloat { 6 }

    @State private var position = ScrollPosition()

    var body: some View {
        GeometryReader { proxy in
            // Three rows must fit in the height. The covers are at most 52% of the width.
            let captions = Self.captionGap + Self.captionHeight
            let fitHeight = (proxy.size.height - CGFloat(Self.rowCount - 1) * Self.gap - 8) / CGFloat(Self.rowCount) - captions
            let side = max(60, min(proxy.size.width * 0.52, fitHeight))
            let cellHeight = side + captions
            let columnCount = (count + Self.rowCount - 1) / Self.rowCount

            ScrollView(.horizontal) {
                LazyHStack(alignment: .center, spacing: Self.gap) {
                    ForEach(0..<columnCount, id: \.self) { column in
                        VStack(spacing: Self.gap) {
                            ForEach(0..<Self.rowCount, id: \.self) { row in
                                let index = column * Self.rowCount + row
                                if index < count {
                                    cell(index, side)
                                        .frame(width: side, height: cellHeight, alignment: .top)
                                } else {
                                    Color.clear.frame(width: side, height: cellHeight)
                                }
                            }
                        }
                        .id(column)
                    }
                }
                .scrollTargetLayout()
                .frame(maxHeight: .infinity)
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .never))
            .scrollPosition($position)
            // The first and the last column can reach the middle of the screen.
            .contentMargins(.horizontal, max(0, (proxy.size.width - side) / 2), for: .scrollContent)
            .onAppear { scroll(animated: false) }
            .onChange(of: focus) { scroll(animated: true) }
            .onChange(of: count) { scroll(animated: false) }
        }
    }

    /// Brings the column of `focus` to the middle of the screen.
    private func scroll(animated: Bool) {
        let column = (focus ?? 0) / Self.rowCount
        if animated {
            withAnimation(.smooth) { position.scrollTo(id: column, anchor: .center) }
        } else {
            position.scrollTo(id: column, anchor: .center)
        }
    }
}

