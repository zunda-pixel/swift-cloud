import CloudCore

extension GoogleCloud {
    public enum IAM {}
}

extension GoogleCloud.IAM {
    public struct ProjectMember: GoogleCloudResourceProvider {
        public let resource: Resource

        public init(
            _ name: String,
            project: any Input<String>,
            role: String,
            member: any Input<String>,
            options: Resource.Options? = nil,
            context: Context = .current
        ) {
            resource = Resource(
                name: name,
                type: "gcp:projects:IAMMember",
                properties: [
                    "project": project,
                    "role": role,
                    "member": member,
                ],
                options: options,
                context: context
            )
        }
    }
}

extension GoogleCloud.IAM {
    public struct ServiceAccountMember: GoogleCloudResourceProvider {
        public let resource: Resource

        public init(
            _ name: String,
            serviceAccount: GoogleCloud.ServiceAccount,
            role: String,
            member: any Input<String>,
            options: Resource.Options? = nil,
            context: Context = .current
        ) {
            self.init(
                name,
                serviceAccountId: serviceAccount.resource.name,
                role: role,
                member: member,
                options: options,
                context: context
            )
        }

        public init(
            _ name: String,
            serviceAccountId: any Input<String>,
            role: String,
            member: any Input<String>,
            options: Resource.Options? = nil,
            context: Context = .current
        ) {
            resource = Resource(
                name: name,
                type: "gcp:serviceaccount:IAMMember",
                properties: [
                    "serviceAccountId": serviceAccountId,
                    "role": role,
                    "member": member,
                ],
                options: options,
                context: context
            )
        }
    }
}

extension GoogleCloud.IAM {
    public struct ArtifactRegistryMember: GoogleCloudResourceProvider {
        public let resource: Resource

        public init(
            _ name: String,
            repository: GoogleCloud.ArtifactRegistry,
            role: String,
            member: any Input<String>,
            options: Resource.Options? = nil,
            context: Context = .current
        ) {
            resource = Resource(
                name: name,
                type: "gcp:artifactregistry:RepositoryIamMember",
                properties: [
                    "project": repository.output.keyPath("project") as Output<String>,
                    "location": repository.output.keyPath("location") as Output<String>,
                    "repository": repository.repositoryId,
                    "role": role,
                    "member": member,
                ],
                options: options,
                context: context
            )
        }
    }
}

extension GoogleCloud.IAM {
    public struct CloudRunServiceMember: GoogleCloudResourceProvider {
        public let resource: Resource

        public init(
            _ name: String,
            service: GoogleCloud.CloudRun,
            role: String,
            member: any Input<String>,
            options: Resource.Options? = nil,
            context: Context = .current
        ) {
            resource = Resource(
                name: name,
                type: "gcp:cloudrunv2:ServiceIamMember",
                properties: [
                    "project": service.service.output.keyPath("project") as Output<String>,
                    "location": service.location,
                    "name": service.name,
                    "role": role,
                    "member": member,
                ],
                options: options,
                context: context
            )
        }
    }
}

extension GoogleCloud.IAM {
    public struct SecretMember: GoogleCloudResourceProvider {
        public let resource: Resource

        public init(
            _ name: String,
            secret: GoogleCloud.Secret,
            role: String,
            member: any Input<String>,
            options: Resource.Options? = nil,
            context: Context = .current
        ) {
            resource = Resource(
                name: name,
                type: "gcp:secretmanager:SecretIamMember",
                properties: [
                    "secretId": secret.fullName,
                    "role": role,
                    "member": member,
                ],
                options: options,
                context: context
            )
        }
    }
}
