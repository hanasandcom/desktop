import Foundation

struct ApplicationReleases: Decodable {
    let releases: [ApplicationRelease]
    let rollbacks: [RollbackPolicy]?
    let watches: [BranchWatch]?

    struct RollbackPolicy: Decodable {
        let deployment: String
        let state: String
        let expires: String
    }

    struct BranchWatch: Decodable {
        let release_id: String
        let state: String
        let pending: String?
    }

    func confirmed(_ id: String, replacing current: ApplicationRelease, with target: ApplicationRelease) -> ApplicationRelease? {
        guard current.accepts(target), id != current.deployment_id, id != target.deployment_id else { return nil }
        return active(in: current.conversation_id).first {
            $0.deployment_id == id && $0.vm_name == current.vm_name && $0.vm_created == current.vm_created
                && $0.service_name == current.service_name && $0.repository_id == current.repository_id
                && $0.environment == current.environment && $0.branch == current.branch && $0.repo == current.repo
                && $0.image == target.image && $0.revision == target.revision && $0.config_hash == target.config_hash
        }
    }

    func active(in conversation: String) -> [ApplicationRelease] {
        releases.filter { $0.conversation_id == conversation && $0.isCurrent }
    }
}

struct ApplicationRelease: Decodable, Identifiable, Equatable {
    let id, deployment_id, conversation_id, vm_name, vm_created, service_name: String
    let repository_id, repo, branch, environment, revision, image, config_hash, status, created_at: String
    let live: Bool

    static func validID(_ id: String) -> Bool {
        id.range(of: #"^[A-Za-z0-9_-]{1,200}\z"#, options: .regularExpression) != nil
    }

    private var valid: Bool {
        Self.validID(id) && Self.validID(deployment_id) && Self.validID(vm_name)
            && !vm_created.isEmpty && !repository_id.isEmpty && !service_name.isEmpty
            && !repo.isEmpty && !branch.isEmpty && !conversation_id.isEmpty
            && ["staging", "production"].contains(environment)
            && revision.range(of: #"^[a-f0-9]{40}\z"#, options: .regularExpression) != nil
            && image.range(of: #"^sha256:[a-f0-9]{64}\z"#, options: .regularExpression) != nil
            && config_hash.range(of: #"^[a-f0-9]{64}\z"#, options: .regularExpression) != nil
    }

    var isCurrent: Bool { valid && live && status == "current" }
    var confirmation: String { "rollback " + vm_name }

    func accepts(_ target: Self) -> Bool {
        isCurrent && target.valid && !target.live && target.status == "superseded"
            && id != target.id && deployment_id != target.deployment_id && image != target.image
            && repository_id == target.repository_id && repo == target.repo && branch == target.branch
            && vm_name == target.vm_name && vm_created == target.vm_created && service_name == target.service_name
            && environment == target.environment && config_hash == target.config_hash
    }
}

struct ApplicationHealth: Decodable {
    let checkedAt, state: String
    let streak, restarts: Int
}
