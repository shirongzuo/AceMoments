import SwiftUI

extension View {
    /// 在当前视图层级展示保存结果提示。
    /// 必须挂在触发保存的视图上（行、预览 sheet、列表页），
    /// 这样在 sheet 里保存时弹窗属于 sheet 自身，不会把 sheet 挤掉。
    func saveOutcomeAlert(_ outcome: Binding<AppModel.SaveOutcome?>) -> some View {
        alert(outcome.wrappedValue?.error != nil ? "出错了" : "AceMoments",
              isPresented: Binding(
                get: { outcome.wrappedValue != nil },
                set: { if !$0 { outcome.wrappedValue = nil } }
              )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(outcome.wrappedValue?.error ?? outcome.wrappedValue?.notice ?? "")
        }
    }
}
