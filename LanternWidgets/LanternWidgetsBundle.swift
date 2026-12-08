import WidgetKit
import SwiftUI

@main
struct LanternWidgetsBundle: WidgetBundle {
    var body: some Widget {
        ReadinessWidget()
        OutageLiveActivity()
    }
}
