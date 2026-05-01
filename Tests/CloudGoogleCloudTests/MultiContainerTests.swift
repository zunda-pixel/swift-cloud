import Foundation
import Testing

@testable import CloudCore
@testable import CloudGoogleCloud

@Suite("Multi-container CloudRun + Secret + IAM + WIF")
struct MultiContainerTests {
    private func makeContext() -> Context {
        Context(
            stage: "test",
            project: TestProject(),
            package: .init(name: "test"),
            store: .init(),
            builder: .init()
        )
    }

    @Test func multiContainerCloudRunRendersBothContainers() async throws {
        let context = makeContext()
        try Context.$current.withValue(context) {
            _ = GoogleCloud.CloudRun(
                "blindlog-api",
                location: "asia-northeast1",
                containers: [
                    .init(
                        name: "app",
                        image: "us-docker.pkg.dev/p/r/app:latest",
                        cpu: "1",
                        memory: "512Mi",
                        ports: [.init(name: "http1", containerPort: 8080)],
                        env: [
                            .plain("CLOUD_RUN_REGION", "asia-northeast1"),
                            .secret("POSTGRES_PASSWORD", secretId: "POSTGRES_PASSWORD"),
                        ],
                        startupProbe: .tcp(port: 8080, timeoutSeconds: 240, periodSeconds: 240, failureThreshold: 1)
                    ),
                    .init(
                        name: "collector",
                        image: "us-docker.pkg.dev/co/otelcol-google:0.144.0",
                        args: ["--config=/etc/otelcol-google/config.yaml"],
                        cpu: "1",
                        memory: "256Mi",
                        env: [
                            .plain("GRAFANA_OTLP_ENDPOINT", ""),
                            .secret("GRAFANA_OTLP_AUTH", secretId: "GRAFANA_OTLP_AUTH"),
                        ],
                        volumeMounts: [.init(name: "otel-collector-config", mountPath: "/etc/otelcol-google/")],
                        startupProbe: .http(path: "/", port: 13133, timeoutSeconds: 30, periodSeconds: 30),
                        livenessProbe: .http(path: "/", port: 13133, timeoutSeconds: 30, periodSeconds: 30)
                    ),
                ],
                volumes: [
                    .init(
                        name: "otel-collector-config",
                        source: .secret(.init(
                            secret: "blindlog-otel-collector-config",
                            items: [.init(version: "latest", path: "config.yaml")]
                        ))
                    )
                ],
                deletionProtection: true,
                ignoreImageChanges: true
            )

            let services = context.store.resources.filter { $0.type == "gcp:cloudrunv2:Service" }
            #expect(services.count == 1)

            // Encode to YAML-equivalent JSON and verify structural elements
            let pulumi = services[0].pulumiProjectResources()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let encoded = try encoder.encode(pulumi)
            let str = String(data: encoded, encoding: .utf8) ?? ""
            #expect(str.contains("\"deletionProtection\":true"))
            #expect(str.contains("\"ignoreChanges\":[\"template.containers[0].image\"]"))
            #expect(str.contains("otel-collector-config"))
            #expect(str.contains("\"tcpSocket\""))
            #expect(str.contains("\"httpGet\""))
            #expect(str.contains("\"valueSource\""))
            #expect(str.contains("\"secretKeyRef\""))
        }
    }

    @Test func secretAndIAMResources() async throws {
        let context = makeContext()
        Context.$current.withValue(context) {
            let secret = GoogleCloud.Secret("POSTGRES_PASSWORD", preventDestroy: true)
            let runtime = GoogleCloud.ServiceAccount("api-runtime")
            _ = GoogleCloud.IAM.SecretMember(
                "runtime-secret-access",
                secret: secret,
                role: "roles/secretmanager.secretAccessor",
                member: "serviceAccount:\(runtime.email)"
            )
            _ = GoogleCloud.IAM.ProjectMember(
                "runtime-log-writer",
                project: "test-project",
                role: "roles/logging.logWriter",
                member: "serviceAccount:\(runtime.email)"
            )
            let types = Set(context.store.resources.map { $0.type })
            #expect(types.contains("gcp:secretmanager:Secret"))
            #expect(types.contains("gcp:secretmanager:SecretIamMember"))
            #expect(types.contains("gcp:projects:IAMMember"))
        }
    }

    @Test func workloadIdentityPoolAndProvider() async throws {
        let context = makeContext()
        Context.$current.withValue(context) {
            let pool = GoogleCloud.WorkloadIdentityPool(
                "github-pool",
                poolId: "github-pool",
                displayName: "GitHub Actions"
            )
            _ = GoogleCloud.WorkloadIdentityPoolProvider(
                "github-provider",
                pool: pool,
                providerId: "github",
                attributeMapping: [
                    "google.subject": "assertion.sub",
                    "attribute.repository": "assertion.repository",
                ],
                attributeCondition: "assertion.repository == \"owner/repo\"",
                issuer: .oidc(issuerUri: "https://token.actions.githubusercontent.com")
            )
            let types = Set(context.store.resources.map { $0.type })
            #expect(types.contains("gcp:iam:WorkloadIdentityPool"))
            #expect(types.contains("gcp:iam:WorkloadIdentityPoolProvider"))
        }
    }

    @Test func providerDefaultLabelsAreEmittedAsPathConfig() throws {
        let provider = Provider.googleCloud(
            projectId: "p",
            defaultLabels: ["managed_by": "swift-cloud", "service": "blindlog-api"]
        )
        #expect(provider.pathConfiguration["defaultLabels.managed_by"] == "swift-cloud")
        #expect(provider.pathConfiguration["defaultLabels.service"] == "blindlog-api")
    }

    @Test func ignoreChangesPlumbsThroughResourceOptions() async throws {
        let context = makeContext()
        Context.$current.withValue(context) {
            let r = Resource(
                name: "test",
                type: "test:Resource",
                properties: nil,
                options: .ignoreChanges(["foo", "bar"]),
                context: context
            )
            let pulumi = r.pulumiProjectResources()["test-test"]
            #expect(pulumi?.options?.ignoreChanges == ["foo", "bar"])
        }
    }
}

private struct TestProject: GoogleCloudProject {
    var projectId: String { "test-project" }
    var region: String { "us-central1" }
    func build() async throws -> Outputs { .init() }
}
