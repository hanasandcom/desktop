import AppKit
import ApplicationServices
import Combine
import CryptoKit
import Darwin
import Foundation
import Network
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

struct ServerWorkspace: View {
    @EnvironmentObject var model: DesktopAgentModel

    var body: some View {
          FeatureWorkspace(
            title: "",
            subtitle: "",
            initialScrollTarget: model.visualFixtureScrolledVMInventory && model.infrastructureVMInventory != nil ? "codex-mouiy4" : nil,
            fillsAvailableHeight: true
          ) {
            HostsNativePanel()
        }
          .task {
              async let hosts: Void = model.loadHostOverview()
              await model.loadInfrastructureVMInventory()
              _ = await hosts
          }
    }
}
