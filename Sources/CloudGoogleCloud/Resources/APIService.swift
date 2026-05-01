import CloudCore

extension GoogleCloud {
    public struct APIService: GoogleCloudResourceProvider {
        public let resource: Resource
        public let identifier: String

        public init(
            _ identifier: String,
            disableOnDestroy: Bool = false,
            disableDependentServices: Bool = false,
            options: Resource.Options? = nil,
            context: Context = .current
        ) {
            self.identifier = identifier
            resource = Resource(
                name: "api-\(identifier)",
                type: "gcp:projects:Service",
                properties: [
                    "service": "\(identifier).googleapis.com",
                    "disableOnDestroy": disableOnDestroy,
                    "disableDependentServices": disableDependentServices,
                ],
                options: options,
                context: context
            )
        }
    }
}

extension GoogleCloud.APIService {
    public static let required: [String] = [
        "artifactregistry",
        "cloudresourcemanager",
        "cloudtrace",
        "iam",
        "iamcredentials",
        "logging",
        "monitoring",
        "run",
        "secretmanager",
        "serviceusage",
        "storage",
        "sts",
    ]

    @discardableResult
    public static func enableRequired(
        options: Resource.Options? = nil,
        context: Context = .current
    ) -> [GoogleCloud.APIService] {
        required.map {
            GoogleCloud.APIService($0, options: options, context: context)
        }
    }

    public static func dependency(
        _ identifier: String,
        options: Resource.Options? = nil,
        context: Context = .current
    ) -> GoogleCloud.APIService {
        GoogleCloud.APIService(identifier, options: options, context: context)
    }
}
