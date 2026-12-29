import SwiftUI

/// 레퍼런스 전체 보기
struct Library: View {
    let choose: (Ref) -> Void
    @EnvironmentObject var s: Store
    @Environment(\.dismiss) private var dismiss
    @State private var got: [URL] = []
    @State private var adding = false; @State private var picking = false; @State private var marked: Set<String> = []; @State private var sure = false
    private let cols = Array(repeating: GridItem(.flexible(), spacing: 3), count: 3)

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text(picking ? "\(marked.count)장 골랐어요" : "레퍼런스").font(.system(size: 17, weight: .bold))
                HStack {
                    Button { if picking { picking = false; marked = [] } else { dismiss() } } label: { Image(systemName: picking ? "xmark" : "chevron.left").font(.system(size: 20, weight: .semibold)).frame(width: 48, height: 44) }.accessibilityLabel(picking ? "그만 고르기" : "뒤로")
                    Spacer()
                    if picking { Button { sure = true } label: { Text("지우기").font(.system(size: 15, weight: .bold)).foregroundColor(marked.isEmpty ? .gray : .red).frame(width: 66, height: 44) }.disabled(marked.isEmpty) }
                    else {
                        Menu { Button { picking = true } label: { Label("골라서 지우기", systemImage: "trash") }; if s.hiddenCount > 0 { Button { s.restore() } label: { Label("지운 기본 사진 \(s.hiddenCount)장 되돌리기", systemImage: "arrow.uturn.backward") } } } label: { Image(systemName: "ellipsis").font(.system(size: 18, weight: .semibold)).foregroundColor(.white).frame(width: 40, height: 44) }.accessibilityLabel("더 보기")
                        Button { adding = true } label: { Text("사진 추가").font(.system(size: 14, weight: .bold)).foregroundColor(.black).padding(.horizontal, 13).frame(height: 34).background(gold).clipShape(Capsule()) }.padding(.trailing, 10)
                    }
                }
            }.frame(height: 48)
            chips(["전체"] + Store.folders, $s.p.folder) { f in s.refs.filter { f == "전체" || $0.folder == f }.count }
            chips(Store.shapes, $s.p.shape, nil)
            if s.shown.isEmpty { Spacer(); Text("여기에 맞는 사진이 없어요").foregroundColor(.gray); Spacer() } else {
                ScrollView { LazyVGrid(columns: cols, spacing: 3) { ForEach(s.shown) { r in
                    Button { if picking { if marked.remove(r.id) == nil { marked.insert(r.id) } } else { choose(r) } } label: {
                        Color.clear.aspectRatio(0.75, contentMode: .fit).overlay(Thumb(url: r.thumb)).clipped()
                            .overlay(Rectangle().stroke(r == s.ref && !picking ? gold : .clear, lineWidth: 4)).overlay(Group { if picking { Image(systemName: marked.contains(r.id) ? "checkmark.circle.fill" : "circle").font(.system(size: 22)).foregroundColor(marked.contains(r.id) ? gold : .white).shadow(radius: 2).padding(7) } }, alignment: .topTrailing)
                    }.accessibilityLabel("\(r.folder) \(r.shape) 사진")
                } } }
            }
        }
        .foregroundColor(.white).background(Color.black.ignoresSafeArea())
        .sheet(isPresented: $adding, onDismiss: { let u = got; got = []; if !u.isEmpty { Ask.pick("어느 폴더에 넣을까요?", Store.folders, no: { for x in u { try? FileManager.default.removeItem(at: x) } }) { s.add(u, to: $0) } } }) { Picker(limit: 0) { u in got = u; adding = false }.ignoresSafeArea() }
        .alert("사진 \(marked.count)장을 지울까요?", isPresented: $sure) { Button("지우기", role: .destructive) { s.remove(marked); marked = []; picking = false }; Button("취소", role: .cancel) {} } message: { Text("이 앱의 레퍼런스에서만 지워져요. 아이폰 사진 앱은 그대로예요.") }
    }
    private func chips(_ list: [String], _ now: Binding<String>, _ count: ((String) -> Int)?) -> some View {
        ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 7) { ForEach(list, id: \.self) { n in
            let on = now.wrappedValue == n
            Button { now.wrappedValue = n } label: { HStack(spacing: 5) { Text(n).fontWeight(.semibold); if let c = count { Text("\(c(n))").opacity(0.6) } }.font(.system(size: 14)).foregroundColor(on ? .black : .white).padding(.horizontal, 13).frame(height: 34).background(on ? Color.white : Color(white: 0.14)).clipShape(Capsule()) }
        } }.padding(.horizontal, 12) }.frame(height: 42)
    }
}
