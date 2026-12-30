import SwiftUI

struct PanelBox<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        content
            .padding(19)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18).fill(Color.white))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(cLine, lineWidth: 1))
    }
}

struct PanelHeading: View {
    let eyebrow: String
    let title: String
    var meta: String? = nil

    var body: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 5) {
                Text(eyebrow).font(.app(15.6, .heavy)).kerning(2.2).foregroundColor(cFaint)
                Text(title).font(.app(24.5, .bold)).foregroundColor(cInk)
            }
            Spacer(minLength: 14)
            if let m = meta {
                Text(m).font(.app(17.5)).foregroundColor(cFaint)
            }
        }
    }
}

struct SectionRowLine: View {
    var body: some View {
        Rectangle().fill(Color(hex: 0xF0F1F3)).frame(height: 1)
    }
}

struct AppHeader: View {
    @ObservedObject var store: Store
    var onRefresh: (Bool) -> Void = { _ in }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12).fill(cInk).frame(width: 38, height: 38)
                Text("L").font(.app(30, .heavy)).foregroundColor(.white)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("经营中心").font(.app(38.5, .bold)).foregroundColor(cInk)
                Text(todayHeaderText()).font(.app(19.2)).foregroundColor(cFaint)
            }
            Spacer(minLength: 12)
            Button {
                Task { await store.toggleDsh() }
            } label: {
                Text(store.dshBusy ? store.dshBusyLabel : (store.dshActive ? "吃大米饭中" : "躺着睡觉中"))
                    .font(.app(19.2, .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 13)
                    .frame(height: 36)
                    .background(RoundedRectangle(cornerRadius: 10).fill(cInk))
            }
            .buttonStyle(.plain)
            .disabled(store.dshBusy)
            Button {
                Task {
                    let ok = await store.runRefresh()
                    onRefresh(ok)
                }
            } label: {
                Text("刷新数据")
                    .font(.app(19.2, .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 13)
                    .frame(height: 36)
                    .background(RoundedRectangle(cornerRadius: 10).fill(cInk))
            }
            .buttonStyle(.plain)
            .disabled(store.refreshing)
        }
        .padding(.bottom, 18)
        .task { await store.loadDshStatus() }
    }
}
