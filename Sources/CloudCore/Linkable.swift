public protocol Linkable {
    associatedtype NameType: Input<String>
    var name: NameType { get }

    var effect: String { get }

    var actions: [String] { get }

    associatedtype ResourceType: Input<String>
    var resources: [ResourceType] { get }

    var properties: LinkProperties? { get }
}

public struct LinkProperties: Sendable {
    public let type: any Input<String>

    public let name: any Input<String>

    public let properties: [String: any Input<String>]

    public init(type: any Input<String>, name: any Input<String>, properties: [String: any Input<String>]) {
        self.type = type
        self.name = name
        self.properties = properties
    }

    func environmentKey(_ key: String) -> String {
        return Environment.toKey("\(type) \(name) \(key)")
    }
}

extension Linkable {
    public var effect: String {
        "Allow"
    }

    public var actions: [String] {
        ["*"]
    }

    public var properties: LinkProperties? {
        nil
    }

    public var environmentVariables: [String: any Input<String>] {
        guard let properties else {
            return [:]
        }

        return properties.properties.reduce(into: [:]) {
            $0[properties.environmentKey($1.key)] = $1.value
        }
    }
}

extension Linkable {
    public var policy: AnyEncodable {
        return Resource.JSON([
            "Version": "2012-10-17",
            "Statement": [
                "Effect": effect,
                "Action": actions,
                "Resource": resources,
            ],
        ])
    }
}

public protocol RoleProvider {
    associatedtype RoleType: ResourceProvider

    var name: Output<String> { get }

    var role: RoleType { get }
}

// NOTE: The default `RoleProvider.link(_:)` implementation lives in CloudAWS
// (see `Sources/CloudAWS/AWSRoleProvider.swift`) because it emits an
// `aws:iam:RolePolicy` resource. Other clouds — e.g. GoogleCloud — supply
// their own linking method on the concrete component (`GoogleCloud.CloudRun.link(_:)`)
// rather than going through `Linkable` so that AWS IAM JSON policies don't leak
// into non-AWS provider graphs.

extension Linkable {
    /// Links the current resource to the current context,
    /// ensuring it is written to the CloudSDK resources.
    @discardableResult
    public func linked(context: Context = .current) -> Self {
        context.store.track(self)
        return self
    }
}

// `linkTo(_ provider:)` lives alongside `RoleProvider.link(_:)` in
// `CloudAWS/AWSRoleProvider.swift` because both share the AWS IAM policy
// emission semantics.
