import Testing

@testable import CloudGoogleCloud

@Suite("Plugin Registration")
struct PluginTests {
    @Test func gcpPluginIsRegistered() {
        #expect(Pulumi.Plugin.gcp.name == "gcp")
        #expect(Pulumi.Plugin.gcp.repo == "pulumi/pulumi-gcp")
        #expect(!Pulumi.Plugin.gcp.version.isEmpty)
    }

    @Test func dockerBuildPluginIsRegistered() {
        #expect(Pulumi.Plugin.dockerBuild.name == "docker-build")
        #expect(Pulumi.Plugin.dockerBuild.repo == "pulumi/pulumi-docker-build")
    }

    @Test func providerCarriesProjectAndRegion() {
        let provider = Provider.googleCloud(projectId: "my-project", region: "asia-northeast1")
        #expect(provider.plugin.name == "gcp")
        #expect(provider.configuration["project"] == "my-project")
        #expect(provider.configuration["region"] == "asia-northeast1")
    }

    @Test func providerDependsOnDockerBuild() {
        let provider = Provider.googleCloud(projectId: "x")
        #expect(provider.dependencies.contains { $0.name == "docker-build" })
    }
}
