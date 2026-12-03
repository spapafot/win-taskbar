import SwiftUI

/// The Start menu: a search field, every installed app as an icon with its name, A to Z, and a
/// footer with the user, Taskbar Settings and Quit. Laid out like Windows 11's Start.
struct StartMenuView: View {
  private static let columnCount = 6
  private static let cellSize = CGSize(width: 88, height: 84)
  private static let cornerRadius: Double = 8

  let model: StartMenuModel
  let apps: TaskbarAppsModel
  let onOpen: (InstalledApplication) -> Void
  let onShowInFinder: (InstalledApplication) -> Void
  let onSettings: () -> Void
  let onQuit: () -> Void

  @Environment(\.colorScheme) private var colorScheme
  @FocusState private var isSearchFocused: Bool

  var body: some View {
    VStack(spacing: 0) {
      searchField
        .padding(.horizontal, 24)
        .padding(.top, 24)
        .padding(.bottom, 16)
      grid
      Divider()
      footer
    }
    .background(colorScheme == .dark ? Color.startMenuBackgroundDark : .startMenuBackgroundLight)
    .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius))
    .overlay(
      RoundedRectangle(cornerRadius: Self.cornerRadius)
        .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
    )
    .onAppear { isSearchFocused = true }
  }

  // MARK: Search

  private var searchField: some View {
    HStack(spacing: 8) {
      Image(systemName: "magnifyingglass")
        .foregroundStyle(.secondary)
      TextField("Search for apps", text: Bindable(model).query)
        .textFieldStyle(.plain)
        .focused($isSearchFocused)
        .onSubmit {
          if let application = model.highlighted {
            onOpen(application)
          }
        }
    }
    .font(.system(size: 13))
    .padding(.horizontal, 12)
    .frame(height: 34)
    .background(
      RoundedRectangle(cornerRadius: 17).fill(Color.primary.opacity(0.06))
    )
    // Windows marks the focused search box with an accent line along its bottom.
    .overlay(alignment: .bottom) {
      Capsule()
        .fill(Color.windowsBlue)
        .frame(height: 2)
        .padding(.horizontal, 14)
        .opacity(isSearchFocused ? 1 : 0)
    }
  }

  // MARK: Apps

  private var grid: some View {
    let results = model.results
    let highlightedID = model.isSearching ? results.first?.id : nil
    return VStack(alignment: .leading, spacing: 8) {
      Text(model.isSearching ? "Search results" : "All apps")
        .font(.system(size: 13, weight: .semibold))
        .padding(.horizontal, 32)
      ScrollView {
        if results.isEmpty {
          emptyState
        } else {
          LazyVGrid(
            columns: Array(
              repeating: GridItem(.fixed(Self.cellSize.width), spacing: 4),
              count: Self.columnCount
            ),
            spacing: 4
          ) {
            ForEach(results) { application in
              StartMenuAppCell(
                application: application,
                icon: model.icon(for: application),
                size: Self.cellSize,
                isHighlighted: application.id == highlightedID,
                isPinned: apps.isPinned(application),
                onOpen: { onOpen(application) },
                onTogglePin: { apps.togglePin(application) },
                onShowInFinder: { onShowInFinder(application) }
              )
            }
          }
          .padding(.horizontal, 20)
          .padding(.bottom, 16)
        }
      }
    }
    .frame(maxHeight: .infinity)
  }

  private var emptyState: some View {
    Text(model.applications.isEmpty ? "Finding apps…" : "No apps match “\(model.query)”")
      .foregroundStyle(.secondary)
      .frame(maxWidth: .infinity)
      .padding(.top, 40)
  }

  // MARK: Footer

  private var footer: some View {
    HStack(spacing: 4) {
      Image(systemName: "person.crop.circle.fill")
        .font(.system(size: 26))
        .foregroundStyle(.secondary)
      Text(NSFullUserName())
        .font(.system(size: 12))
        .lineLimit(1)
        .padding(.leading, 6)
      Spacer()
      FooterButton(symbol: "gearshape", label: "Taskbar Settings", action: onSettings)
      FooterButton(symbol: "power", label: "Quit Taskbar", action: onQuit)
    }
    .padding(.horizontal, 40)
    .frame(height: 64)
    .background(colorScheme == .dark ? Color.windowsBackgroundDark : .windowsBackgroundLight)
  }
}

/// One app: icon over a name of up to two lines. Click opens it; right-click pins it.
private struct StartMenuAppCell: View {
  let application: InstalledApplication
  let icon: NSImage
  let size: CGSize
  let isHighlighted: Bool
  let isPinned: Bool
  let onOpen: () -> Void
  let onTogglePin: () -> Void
  let onShowInFinder: () -> Void

  @State private var isHovered = false

  var body: some View {
    VStack(spacing: 6) {
      Image(nsImage: icon)
        .resizable()
        .interpolation(.high)
        .frame(width: StartMenuModel.iconSize, height: StartMenuModel.iconSize)
      Text(application.name)
        .font(.system(size: 11))
        .lineLimit(2)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, alignment: .top)
    }
    .padding(.top, 8)
    .padding(.horizontal, 4)
    .frame(width: size.width, height: size.height, alignment: .top)
    .background(RoundedRectangle(cornerRadius: 4).fill(backgroundFill))
    .contentShape(Rectangle())
    .onTapGesture(perform: onOpen)
    .onHover { isHovered = $0 }
    .help(application.name)
    .contextMenu {
      Button(isPinned ? "Unpin from Taskbar" : "Pin to Taskbar", action: onTogglePin)
      Button("Show in Finder", action: onShowInFinder)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityAddTraits(.isButton)
    .accessibilityLabel(application.name)
    .accessibilityAction { onOpen() }
  }

  private var backgroundFill: Color {
    switch (isHighlighted, isHovered) {
    case (true, true): return Color.primary.opacity(0.14)
    case (true, false): return Color.primary.opacity(0.10)
    case (false, true): return Color.primary.opacity(0.07)
    case (false, false): return .clear
    }
  }
}

private struct FooterButton: View {
  let symbol: String
  let label: String
  let action: () -> Void

  @State private var isHovered = false

  var body: some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 15))
        .frame(width: 36, height: 36)
        .background(
          RoundedRectangle(cornerRadius: 4)
            .fill(isHovered ? Color.primary.opacity(0.08) : .clear)
        )
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { isHovered = $0 }
    .help(label)
    .accessibilityLabel(label)
  }
}
