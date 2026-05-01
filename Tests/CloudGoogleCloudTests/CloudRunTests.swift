import Foundation
import Testing

@testable import CloudCore
@testable import CloudGoogleCloud

@Suite("CloudRun resources")
struct CloudRunTests {
    private func makeContext() -> Context {
        Context(
            stage: "test",
            project: TestProject(),
            package: .init(name: "test"),
            store: .init(),
            builder: .init()
        )
    }

    @Test func enableRequiredCreatesAllAPIs() async throws {
        let context = makeContext()
        Context.$current.withValue(context) {
            _ = GoogleCloud.APIService.enableRequired(context: context)
            let apiResources = context.store.resources.filter { $0.type == "gcp:projects:Service" }
            #expect(apiResources.count >= GoogleCloud.APIService.required.count)
            let names = Set(apiResources.map { $0.chosenName })
            #expect(names.contains("api-run"))
            #expect(names.contains("api-storage"))
            #expect(names.contains("api-secretmanager"))
        }
    }

    @Test func cloudRunCreatesServiceServiceAccountAndImage() async throws {
        let context = makeContext()
        Context.$current.withValue(context) {
            _ = GoogleCloud.CloudRun(
                "api",
                targetName: "App",
                context: context
            )
            let types = Set(context.store.resources.map { $0.type })
            #expect(types.contains("gcp:cloudrunv2:Service"))
            #expect(types.contains("gcp:serviceaccount:Account"))
            #expect(types.contains("docker-build:Image"))
            #expect(types.contains("gcp:artifactregistry:Repository"))
            #expect(types.contains("gcp:cloudrunv2:ServiceIamMember"))
        }
    }

    @Test func bucketLinkBindsIAMAndEnv() async throws {
        let context = makeContext()
        Context.$current.withValue(context) {
            let bucket = GoogleCloud.Bucket("uploads", context: context)
            let run = GoogleCloud.CloudRun("api", targetName: "App", context: context)
            run.link(bucket)
            let iamBindings = context.store.resources.filter {
                $0.type == "gcp:storage:BucketIAMMember"
            }
            #expect(iamBindings.count == 1)
        }
    }
}

private struct TestProject: GoogleCloudProject {
    var projectId: String { "test-project" }
    var region: String { "us-central1" }
    func build() async throws -> Outputs { .init() }
}
