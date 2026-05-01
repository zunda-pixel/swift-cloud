import CloudCore

extension RoleProvider {
    @discardableResult
    public func link(_ linkable: any Linkable) -> Self {
        let _ = Resource(
            name: "\(name)-\(linkable.name)-role-policy",
            type: "aws:iam:RolePolicy",
            properties: [
                "role": role.id,
                "policy": linkable.policy,
            ],
            options: role.resource.options,
            context: role.resource.context
        )

        if let self = self as? EnvironmentProvider {
            self.environment.merge(linkable.environmentVariables)
        }

        role.resource.context.store.track(linkable)

        return self
    }

    @discardableResult
    public func link(_ linkables: [any Linkable]) -> Self {
        for linkable in linkables {
            link(linkable)
        }
        return self
    }

    @discardableResult
    public func link(_ linkables: any Linkable...) -> Self {
        return link(linkables)
    }
}

extension Linkable {
    @discardableResult
    public func linkTo(_ provider: any RoleProvider) -> Self {
        provider.link(self)
        return self
    }

    @discardableResult
    public func linkTo(_ providers: [any RoleProvider]) -> Self {
        for provider in providers {
            linkTo(provider)
        }
        return self
    }

    @discardableResult
    public func linkTo(_ providers: any RoleProvider...) -> Self {
        return linkTo(providers)
    }
}
