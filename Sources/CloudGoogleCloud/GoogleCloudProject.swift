import CloudCore

public protocol GoogleCloudProject: Project {
    var projectId: String { get }
    var region: String { get }
}

extension GoogleCloudProject {
    public var region: String {
        "us-central1"
    }

    public var home: any HomeProvider {
        .googleCloud(projectId: projectId, region: region)
    }

    public var providers: [Provider] {
        [.googleCloud(projectId: projectId, region: region)]
    }
}

extension Context {
    public var googleCloudProjectId: String {
        guard let project = project as? any GoogleCloudProject else {
            fatalError("Project definition does not conform to GoogleCloudProject")
        }
        return project.projectId
    }

    public var googleCloudRegion: String {
        guard let project = project as? any GoogleCloudProject else {
            fatalError("Project definition does not conform to GoogleCloudProject")
        }
        return project.region
    }
}
