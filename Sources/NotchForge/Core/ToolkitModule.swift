import Foundation
import NotchForgeCore

public protocol ToolkitModule: AnyObject {
    var id: ToolkitModuleID { get }
    var isRunning: Bool { get }
    func start()
    func stop()
}
