import CloudCore

extension GoogleCloud {
    public struct WorkloadIdentityPool: GoogleCloudResourceProvider {
        public let resource: Resource

        public var workloadIdentityPoolId: Output<String> {
            output.keyPath("workloadIdentityPoolId")
        }

        public init(
            _ name: String,
            poolId: String,
            displayName: String? = nil,
            description: String? = nil,
            options: Resource.Options? = nil,
            context: Context = .current
        ) {
            let api = GoogleCloud.APIService.dependency("iam", options: options, context: context)
            let dependsOn: [any ResourceProvider] = (options?.dependsOn ?? []) + [api]
            let resolved = (options ?? .init()).dependsOn(dependsOn)

            resource = Resource(
                name: name,
                type: "gcp:iam:WorkloadIdentityPool",
                properties: [
                    "workloadIdentityPoolId": poolId,
                    "displayName": displayName,
                    "description": description,
                ],
                options: resolved,
                context: context
            )
        }
    }
}

extension GoogleCloud {
    public struct WorkloadIdentityPoolProvider: GoogleCloudResourceProvider {
        public let resource: Resource

        public var name: Output<String> {
            output.keyPath("name")
        }

        public init(
            _ name: String,
            pool: WorkloadIdentityPool,
            providerId: String,
            displayName: String? = nil,
            attributeMapping: [String: String],
            attributeCondition: String? = nil,
            issuer: Issuer,
            options: Resource.Options? = nil,
            context: Context = .current
        ) {
            let oidc: AnyEncodable?
            let aws: AnyEncodable?
            switch issuer {
            case .oidc(let issuerUri, let allowedAudiences):
                oidc = [
                    "issuerUri": issuerUri,
                    "allowedAudiences": allowedAudiences,
                ]
                aws = nil
            case .aws(let accountId):
                oidc = nil
                aws = ["accountId": accountId]
            }

            resource = Resource(
                name: name,
                type: "gcp:iam:WorkloadIdentityPoolProvider",
                properties: [
                    "workloadIdentityPoolId": pool.workloadIdentityPoolId,
                    "workloadIdentityPoolProviderId": providerId,
                    "displayName": displayName,
                    "attributeMapping": attributeMapping,
                    "attributeCondition": attributeCondition,
                    "oidc": oidc,
                    "aws": aws,
                ],
                options: options,
                context: context
            )
        }
    }
}

extension GoogleCloud.WorkloadIdentityPoolProvider {
    public enum Issuer {
        case oidc(issuerUri: String, allowedAudiences: [String]? = nil)
        case aws(accountId: String)
    }
}
