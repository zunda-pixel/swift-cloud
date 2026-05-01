import CloudCore

public protocol GoogleCloudResourceProvider: ResourceProvider {}

extension Resource: GoogleCloudResourceProvider {}

extension GoogleCloudResourceProvider {
    public var selfLink: Output<String> {
        output.keyPath("selfLink")
    }
}
