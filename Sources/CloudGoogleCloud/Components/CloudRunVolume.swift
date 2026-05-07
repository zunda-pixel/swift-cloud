import CloudCore

// MARK: - Volume

extension GoogleCloud.CloudRun {
    public struct Volume: Sendable {
        public var name: String
        public var source: Source

        public init(name: String, source: Source) {
            self.name = name
            self.source = source
        }

        public enum Source: Sendable {
            case secret(SecretVolume)
            case emptyDir(EmptyDir)
        }

        var encoded: AnyEncodable {
            switch source {
            case .secret(let v):
                return ["name": name, "secret": v.encoded]
            case .emptyDir(let v):
                return ["name": name, "emptyDir": v.encoded]
            }
        }
    }

    public struct SecretVolume: Sendable {
        public var secret: any Input<String>
        public var items: [Item]
        public var defaultMode: Int?

        public init(secret: any Input<String>, items: [Item], defaultMode: Int? = nil) {
            self.secret = secret
            self.items = items
            self.defaultMode = defaultMode
        }

        public init(secret: GoogleCloud.Secret, items: [Item], defaultMode: Int? = nil) {
            self.init(secret: secret.secretId, items: items, defaultMode: defaultMode)
        }

        public struct Item: Sendable {
            public var version: String
            public var path: String
            public var mode: Int?

            public init(version: String = "latest", path: String, mode: Int? = nil) {
                self.version = version
                self.path = path
                self.mode = mode
            }

            var encoded: AnyEncodable {
                ["version": version, "path": path, "mode": mode]
            }
        }

        var encoded: AnyEncodable {
            [
                "secret": secret,
                "items": items.map { $0.encoded },
                "defaultMode": defaultMode,
            ]
        }
    }

    public struct EmptyDir: Sendable {
        public var medium: Medium?
        public var sizeLimit: String?

        public init(medium: Medium? = nil, sizeLimit: String? = nil) {
            self.medium = medium
            self.sizeLimit = sizeLimit
        }

        public enum Medium: String, Sendable {
            case memory = "MEMORY"
        }

        var encoded: AnyEncodable {
            ["medium": medium?.rawValue, "sizeLimit": sizeLimit]
        }
    }
}
