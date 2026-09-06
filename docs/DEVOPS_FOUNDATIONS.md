# DevOps Foundations: From Server State to CI Jobs

This learning path explains five systems that are often used together but solve different problems. Read the guides in order: each layer depends on ideas introduced by the preceding layer.

## Learning goals

After completing the path, you should be able to explain:

- how Ansible turns declarations into repeatable changes on remote machines;
- how Docker packages files and starts isolated processes on a shared kernel;
- how packets travel through DNS, routes, NAT, ports, and firewalls;
- how TLS authenticates a server and protects HTTP traffic;
- how GitLab coordinates CI jobs while runners execute them on separate infrastructure;
- which layer to investigate when a deployment, connection, certificate, or job fails.

## Prerequisites

You should recognize basic Linux concepts such as processes, files, users, services, and shell commands. Familiarity with YAML helps, but the guides define the infrastructure-specific terms they use. The material is conceptual: examples illustrate mechanisms rather than instructing you to change a live system.

## Reading order

1. [Ansible](ANSIBLE.md) — desired state, inventories, remote execution, idempotency, and convergence.
2. [Docker](DOCKER.md) — images, containers, architectures, namespaces, cgroups, storage, and registries.
3. [Networking](NETWORKING.md) — addresses, routes, DNS, transport protocols, ports, NAT, and firewalls.
4. [HTTPS](HTTPS.md) — certificates, TLS 1.3, encryption, trust, redirects, and TLS termination.
5. [GitLab Runner](GITLAB_RUNNER.md) — runner identity, job scheduling, executors, containers, tokens, and results.

Practical companion: [Ansible CLI command reference](ANSIBLE_CLI.md) — inventory inspection, ad hoc operations, playbook execution, Vault, roles, collections, and troubleshooting commands.

## One system, five responsibilities

```mermaid
flowchart LR
    A[Ansible<br/>converges host state] --> D[Docker Engine<br/>runs isolated workloads]
    D --> N[Networking<br/>moves packets between endpoints]
    N --> T[HTTPS<br/>protects and authenticates HTTP]
    T --> G[GitLab Runner<br/>requests and executes CI jobs]
    G -. job containers .-> D
```

The arrows show dependency, not ownership. Ansible may install Docker, but Docker continues running after Ansible exits. A runner may ask Docker to create a job container, but the runner remains responsible for job orchestration. HTTPS uses the network, but opening a firewall does not create a certificate. Keeping these boundaries clear makes troubleshooting much faster.

## End-to-end lifecycle

```mermaid
sequenceDiagram
    participant O as Operator
    participant A as Ansible control node
    participant H as Managed host
    participant E as Docker Engine
    participant L as GitLab
    participant R as GitLab Runner
    participant J as Job container

    O->>A: Start playbook
    A->>H: Connect and gather facts
    A->>H: Converge packages, files, services, firewall
    H->>E: Start Docker daemon
    R->>L: Poll for a job over HTTPS
    L-->>R: Return job payload and scoped token
    R->>E: Create container from selected image
    E->>J: Start isolated job process
    J->>L: Fetch source and artifacts over HTTPS
    J-->>R: Return output and exit status
    R->>L: Upload trace and final state
```

No single “DevOps protocol” performs this sequence. It crosses configuration management, operating-system primitives, network protocols, public-key infrastructure, and application APIs.

## A layered failure model

When something fails, ask the questions in dependency order:

| Layer | First question | Example symptom |
|---|---|---|
| Desired state | Did automation select the host and express a valid operation? | Task skipped, undefined variable, invalid template |
| Host runtime | Are the required process, files, kernel features, and resources present? | Service stopped, wrong CPU image, permission denied |
| Network | Can packets reach a listening socket and return? | Timeout, unreachable address, refused connection |
| TLS/HTTP | Is the server identity trusted, and is the HTTP exchange valid? | Certificate error, redirect, HTTP 502 |
| Application identity | Does the caller have the right token and permissions? | HTTP 401 or 403 |
| Job execution | Can the executor prepare and run the requested workload? | Image pull failure, script exit code, artifact error |

An upper-layer response proves that lower layers worked far enough to deliver it. For example, an HTTP 401 received over verified HTTPS proves DNS, routing, TCP, and TLS completed. It points toward request or credential handling, not a blocked port.

## A useful discipline

Always separate three kinds of state:

- **Declared state:** what configuration says should exist.
- **Observed state:** what is actually running or stored now.
- **Transient state:** connections, containers, tokens, caches, and jobs created during operation.

Repeatable automation reduces drift between declared and observed state. It cannot eliminate transient failures, external dependencies, incompatible artifacts, expired credentials, or incorrect assumptions. The five guides show where each concern belongs.

## References

- [Ansible concepts](https://docs.ansible.com/projects/ansible/latest/getting_started/basic_concepts.html)
- [Docker overview](https://docs.docker.com/get-started/docker-overview/)
- [Internet protocol standards](https://www.rfc-editor.org/)
- [TLS 1.3 specification](https://www.rfc-editor.org/rfc/rfc8446)
- [GitLab Runner documentation](https://docs.gitlab.com/runner/)
