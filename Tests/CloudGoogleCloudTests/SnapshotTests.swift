import Foundation
import Testing

@testable import CloudCore
@testable import CloudGoogleCloud

@Suite("CloudRun YAML snapshot")
struct SnapshotTests {
    /// Renders a representative multi-container Cloud Run service and compares
    /// the encoded JSON resource entry against a pinned expected value. Catches
    /// regressions in property ordering, env-shape encoding, probe encoding,
    /// volume encoding, and ignoreChanges plumbing.
    ///
    /// To regenerate the expected value, run with `SWIFT_CLOUD_UPDATE_SNAPSHOTS=1`
    /// and copy the printed `actual` JSON into `expected` below.
    @Test func multiContainerCloudRunMatchesSnapshot() async throws {
        let context = Context(
            stage: "test",
            project: SnapshotProject(),
            package: .init(name: "snap"),
            store: .init(),
            builder: .init()
        )
        try Context.$current.withValue(context) {
            _ = GoogleCloud.CloudRun(
                "blindlog-api",
                location: "asia-northeast1",
                containers: [
                    .init(
                        name: "app",
                        image: "us-docker.pkg.dev/p/r/app:bootstrap",
                        ports: [.init(name: "http1", containerPort: 8080)],
                        env: [
                            .plain("CLOUD_RUN_REGION", "asia-northeast1"),
                            .secret("POSTGRES_PASSWORD", secretId: "POSTGRES_PASSWORD"),
                        ],
                        startupProbe: .tcp(
                            port: 8080,
                            timeoutSeconds: 240,
                            periodSeconds: 240,
                            failureThreshold: 1
                        )
                    ),
                    .init(
                        name: "collector",
                        image: "us-docker.pkg.dev/co/otelcol-google:0.144.0",
                        args: ["--config=/etc/otelcol-google/config.yaml"],
                        cpu: "1",
                        memory: "256Mi",
                        env: [.plain("GRAFANA_OTLP_ENDPOINT", "")],
                        volumeMounts: [.init(
                            name: "otel-collector-config",
                            mountPath: "/etc/otelcol-google/"
                        )],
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
                ignoreImageChanges: true,
                labels: ["managed_by": "swift-cloud"]
            )

            let cloudRun = context.store.resources.first { $0.type == "gcp:cloudrunv2:Service" }!
            let actual = try Self.render(cloudRun)

            if Context.environment["SWIFT_CLOUD_UPDATE_SNAPSHOTS"] == "1" {
                print("=== ACTUAL SNAPSHOT (copy into `expected`) ===")
                print(actual)
                print("=== END SNAPSHOT ===")
            }

            #expect(actual == Self.expected, "Snapshot drift detected. Diff:\n\(actual)")
        }
    }

    private static func render(_ resource: Resource) throws -> String {
        let entry = resource.pulumiProjectResources()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(entry)
        return String(data: data, encoding: .utf8) ?? ""
    }

    private static let expected: String = #"""
        {
          "test-blindlog-api" : {
            "options" : {
              "dependsOn" : [
                "${test-api-run}"
              ],
              "ignoreChanges" : [
                "template.containers[0].image"
              ]
            },
            "properties" : {
              "deletionProtection" : true,
              "ingress" : "INGRESS_TRAFFIC_ALL",
              "labels" : {
                "managed_by" : "swift-cloud"
              },
              "location" : "asia-northeast1",
              "template" : {
                "containers" : [
                  {
                    "args" : null,
                    "command" : null,
                    "dependsOn" : null,
                    "env" : [
                      {
                        "name" : "CLOUD_RUN_REGION",
                        "value" : "asia-northeast1"
                      },
                      {
                        "name" : "POSTGRES_PASSWORD",
                        "valueSource" : {
                          "secretKeyRef" : {
                            "secret" : "POSTGRES_PASSWORD",
                            "version" : "latest"
                          }
                        }
                      }
                    ],
                    "image" : "us-docker.pkg.dev/p/r/app:bootstrap",
                    "livenessProbe" : null,
                    "name" : "app",
                    "ports" : [
                      {
                        "containerPort" : 8080,
                        "name" : "http1"
                      }
                    ],
                    "resources" : {
                      "cpuIdle" : false,
                      "limits" : {
                        "cpu" : "1",
                        "memory" : "512Mi"
                      },
                      "startupCpuBoost" : true
                    },
                    "startupProbe" : {
                      "failureThreshold" : 1,
                      "initialDelaySeconds" : null,
                      "periodSeconds" : 240,
                      "tcpSocket" : {
                        "port" : 8080
                      },
                      "timeoutSeconds" : 240
                    },
                    "volumeMounts" : null
                  },
                  {
                    "args" : [
                      "--config=/etc/otelcol-google/config.yaml"
                    ],
                    "command" : null,
                    "dependsOn" : null,
                    "env" : [
                      {
                        "name" : "GRAFANA_OTLP_ENDPOINT",
                        "value" : ""
                      }
                    ],
                    "image" : "us-docker.pkg.dev/co/otelcol-google:0.144.0",
                    "livenessProbe" : {
                      "failureThreshold" : null,
                      "httpGet" : {
                        "httpHeaders" : null,
                        "path" : "/",
                        "port" : 13133
                      },
                      "initialDelaySeconds" : null,
                      "periodSeconds" : 30,
                      "timeoutSeconds" : 30
                    },
                    "name" : "collector",
                    "ports" : null,
                    "resources" : {
                      "cpuIdle" : false,
                      "limits" : {
                        "cpu" : "1",
                        "memory" : "256Mi"
                      },
                      "startupCpuBoost" : true
                    },
                    "startupProbe" : {
                      "failureThreshold" : null,
                      "httpGet" : {
                        "httpHeaders" : null,
                        "path" : "/",
                        "port" : 13133
                      },
                      "initialDelaySeconds" : null,
                      "periodSeconds" : 30,
                      "timeoutSeconds" : 30
                    },
                    "volumeMounts" : [
                      {
                        "mountPath" : "/etc/otelcol-google/",
                        "name" : "otel-collector-config"
                      }
                    ]
                  }
                ],
                "executionEnvironment" : null,
                "maxInstanceRequestConcurrency" : 80,
                "scaling" : {
                  "maxInstanceCount" : 100,
                  "minInstanceCount" : 0
                },
                "serviceAccount" : "${test-blindlog-api-sa.email}",
                "timeout" : "300s",
                "volumes" : [
                  {
                    "name" : "otel-collector-config",
                    "secret" : {
                      "defaultMode" : null,
                      "items" : [
                        {
                          "mode" : null,
                          "path" : "config.yaml",
                          "version" : "latest"
                        }
                      ],
                      "secret" : "blindlog-otel-collector-config"
                    }
                  }
                ]
              },
              "traffic" : [
                {
                  "percent" : 100,
                  "type" : "TRAFFIC_TARGET_ALLOCATION_TYPE_LATEST"
                }
              ]
            },
            "type" : "gcp:cloudrunv2:Service"
          }
        }
        """#
}

private struct SnapshotProject: GoogleCloudProject {
    var projectId: String { "snap-project" }
    var region: String { "asia-northeast1" }
    func build() async throws -> Outputs { .init() }
}
