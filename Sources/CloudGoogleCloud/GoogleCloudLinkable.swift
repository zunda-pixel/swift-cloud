import CloudCore

public protocol GoogleCloudLinkable {
    var environmentVariables: [String: any Input<String>] { get }

    func grantAccess(
        to serviceAccountEmail: any Input<String>,
        named: String,
        context: Context
    )
}

extension GoogleCloudLinkable {
    public var environmentVariables: [String: any Input<String>] {
        [:]
    }
}
