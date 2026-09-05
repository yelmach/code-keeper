# Docker: Images, Containers, and Host-Kernel Isolation

Previous: [Ansible](ANSIBLE.md) · [Learning path](DEVOPS_FOUNDATIONS.md) · Next: [Networking](NETWORKING.md)

## Mental model and terminology

Docker packages a filesystem and runtime metadata into an **image**, then asks a container runtime to start an isolated process from that image. A **container** is that running or stopped process environment plus writable state and configuration. An image is an immutable template; a container is an instance.

Docker Engine uses a client-server design. A CLI sends API requests to the Docker daemon. The daemon manages images, networks, volumes, and container lifecycles, delegating lower-level work to components such as containerd and an OCI runtime.

Containers are not small virtual machines. A VM normally runs its own kernel behind virtual hardware. Linux containers share the host kernel and use kernel controls to give processes restricted views and resources.

## Architecture and data flow

```mermaid
flowchart TB
    CLI[Docker CLI or API client] -->|Engine API| D[Docker daemon]
    R[Image registry] <-->|manifests and blobs| D
    D --> C[containerd]
    C --> O[OCI runtime]
    O --> P[Container process]
    K[Host Linux kernel] --> P
    K -->|namespaces| P
    K -->|cgroups| P
    K -->|capabilities and security policy| P
```

The daemon is a privileged control plane. The container process is ordinary host-kernel work with a constructed root filesystem, namespace membership, resource controls, credentials, and security policy.

## OS package repository versus image registry

These repositories serve different layers:

| System | Stores | Typical consumer | Example operation |
|---|---|---|---|
| OS package repository | Host packages and metadata | `apt`, `dnf` | Install Docker Engine binaries |
| Container registry | Image manifests and content blobs | Docker Engine, BuildKit | Pull an application image |

An OS package repository publishes architecture- and distribution-specific packages. Its signed metadata lets the package manager verify that repository indexes and packages come from a configured source. The repository must actually publish a candidate matching the distribution suite and architecture.

A container registry implements a content-distribution API. It stores manifests describing images and blobs containing layers or configuration. Registry authentication controls pull and push rights; content digests verify that downloaded bytes match referenced content.

Adding Docker's APT repository does not create a Docker image registry. Logging in to Docker Hub does not install the Docker daemon.

## CPU architecture and platform compatibility

Machine code targets an instruction-set architecture. Common Linux image platforms include `linux/amd64` and `linux/arm64`. Package ecosystems may use related but different names: a machine can report `aarch64` through one interface while Debian's package architecture is `arm64`.

An executable compiled only for AMD64 cannot run natively on an ARM64 CPU. The kernel rejects an incompatible binary, often with an “exec format error.” Emulation such as QEMU can translate instructions, but it adds setup, overhead, and behavioral differences.

A **multi-platform image** has a top-level image index that points to platform-specific manifests:

```mermaid
flowchart TD
    I[Image index: application:v1] --> A[Manifest: linux/amd64]
    I --> B[Manifest: linux/arm64]
    A --> AL[AMD64 layers and config]
    B --> BL[ARM64 layers and config]
```

On pull, the client sends its platform preference, obtains the matching manifest, and downloads that manifest's referenced blobs. A tag is a mutable name; a digest is a content identifier. Pinning a digest gives stronger reproducibility than relying on a moving tag, though referenced runtime dependencies and external inputs can still vary.

## Images, layers, and content-addressable storage

An image configuration records metadata such as environment, entrypoint, command, working directory, and an ordered list of filesystem layer digests. Each layer represents a filesystem change set. Multiple images can reference the same blob, allowing storage and transfer reuse.

Content-addressable storage names content by a cryptographic digest. If one byte changes, the digest changes. This detects corruption and substitution relative to a trusted manifest, but a digest alone does not tell you whether the original content was safe.

When a container starts, a storage driver presents image layers as a combined filesystem and adds a writable container layer. With overlay-style filesystems, reads see the merged view; writes create or copy data into the upper writable layer. Removing the container normally removes that writable layer, so durable data belongs in volumes or external storage.

## Build lifecycle

A Dockerfile describes ordered build steps. BuildKit evaluates them as a build graph:

1. Resolve the base image for the requested platform.
2. Send or obtain the build context, filtered by `.dockerignore`.
3. Execute build steps in temporary environments.
4. Cache results based on inputs and operation definitions.
5. Produce configuration and filesystem blobs.
6. Export an image, registry result, or other artifact.

Build arguments and secrets differ. Build arguments can influence cache keys and may appear in image metadata or history. Build secrets are intended to be mounted temporarily during a build step and excluded from the final image. Copying a secret into one layer and deleting it in a later layer does not erase it from the earlier blob.

Multi-stage builds separate compilation from the runtime image. Files explicitly copied from a builder stage enter the final stage; compilers and intermediate source need not.

## Container creation and runtime lifecycle

```mermaid
sequenceDiagram
    participant U as API client
    participant D as Docker daemon
    participant R as Registry
    participant K as Kernel/runtime
    U->>D: Create container from image and settings
    D->>R: Pull missing manifests and blobs
    D->>K: Prepare filesystem, namespaces, cgroups
    U->>D: Start container
    D->>K: Execute configured process
    K-->>D: Process exit status
    D-->>U: Logs, inspection data, final state
```

Creation records configuration and allocates resources; start launches the main process. The container is considered running while its main process, PID 1 in its PID namespace, is alive. Stopping sends a configured signal and later forces termination if needed. Restart policies act on container state, not application correctness.

Container PID 1 has special signal and child-reaping responsibilities. An application that ignores termination signals can delay clean shutdown. An init wrapper may be useful for processes that do not handle these duties.

## Namespaces: restricted views

Linux namespaces isolate what a process can see:

- **PID:** separate process-number view.
- **Mount:** separate filesystem mount tree.
- **Network:** interfaces, addresses, routes, sockets, and firewall context.
- **UTS:** hostname and domain name.
- **IPC:** System V IPC and POSIX message queues.
- **User:** map container user IDs to different host IDs.
- **Cgroup and time:** virtualize related views where supported.

Namespace isolation is not invisibility. The host kernel sees and schedules every container process. Configuration can intentionally share namespaces, weakening isolation.

## Cgroups: accounting and limits

Control groups organize processes for resource accounting and control. They can limit or weight CPU, constrain memory, account for I/O, and restrict process counts. Namespaces answer “what can this process see?”; cgroups answer “what resources can it consume?”

A memory limit does not reserve that amount of RAM. CPU shares differ from hard quotas. Resource behavior also depends on cgroup version, kernel configuration, daemon settings, and workload pressure.

## Capabilities and privilege

Linux divides many root powers into capabilities. Docker normally drops several capabilities and applies other restrictions. A process shown as root inside a container may still lack powers available to host root.

Privileged mode removes many boundaries by granting broad capabilities and device access and relaxing security profiles. Mounting the Docker socket is similarly powerful: a client controlling a privileged daemon can commonly create containers that access the host. Containers handling untrusted CI code should be designed with this authority in mind.

## Networking and published ports

A container on a bridge network typically receives an address in its network namespace. Containers on the same user-defined network can communicate through that network and often resolve service names through Docker's embedded DNS.

Publishing `HOST_PORT:CONTAINER_PORT` installs host-side forwarding so traffic arriving at a host socket/address can reach the container port. `EXPOSE` in an image is metadata; it does not publish a port. A process must listen on the appropriate container interface, and host/cloud firewalls must still permit external traffic.

`127.0.0.1` is namespace-relative. Inside a container it refers to that container's loopback interface, not automatically the Docker host or another container.

## Volumes and persistence

The writable container layer is coupled to a container. Docker volumes are daemon-managed persistent storage mounted into containers. Bind mounts expose a specified host path. Volumes improve lifecycle separation; bind mounts give direct host-path integration but couple workloads to host layout and permissions.

Mounting over a nonempty image directory hides the image's files at that mount point while the mount exists. User IDs, group IDs, ownership, labeling systems, and read-only flags determine access. Storage persistence does not equal backup: deletion, corruption, and application-consistency concerns remain.

## Common misconceptions

- **“A container contains a kernel.”** Linux containers normally use the host kernel.
- **“An image tag identifies immutable content.”** Tags can be reassigned; digests identify content.
- **“Deleting a secret in a later build step removes it.”** Earlier immutable layers can retain it.
- **“Root in a container is harmless.”** Its power depends on capabilities, mounts, devices, namespaces, and daemon access.
- **“A published port guarantees reachability.”** Routing, listeners, and firewalls remain independent.
- **“A restart policy is a health check.”** It reacts to process/container state, not necessarily functional health.

## Failure model

| Symptom | Layer to inspect |
|---|---|
| No matching host package | OS repository suite, architecture, metadata, signing |
| No matching image manifest | Registry manifest platform list |
| `exec format error` | Binary/image architecture or interpreter |
| Image pull denied | Registry identity and authorization |
| Container exits immediately | Main process, arguments, dependencies, exit status |
| Data disappears on recreation | Writable layer versus volume design |
| Service works inside container only | Listener address, publish mapping, routes, firewalls |
| Permission denied in mount | Host ownership, IDs, mount flags, security policy |

## Connection to networking

Docker creates network namespaces, virtual interfaces, routes, address translation, and firewall rules. These are ordinary networking mechanisms composed by the daemon. The next guide follows a packet through them.

## Review questions

1. Why is a container not a VM?<br>
   **Answer:** Its processes normally share the host kernel rather than booting a guest kernel.
2. What selects ARM64 versus AMD64 content from a multi-platform image?<br>
   **Answer:** The image index and the platform requested or detected by the client.
3. Why can two images share layers?<br>
   **Answer:** Manifests reference immutable blobs by content digest.
4. What is the difference between namespaces and cgroups?<br>
   **Answer:** Namespaces isolate views; cgroups account for and control resource use.
5. Why is Docker socket access dangerous?<br>
   **Answer:** It grants API control over a usually privileged host daemon.

## References

- [Docker overview](https://docs.docker.com/get-started/docker-overview/)
- [Docker storage drivers](https://docs.docker.com/engine/storage/drivers/)
- [Docker networking](https://docs.docker.com/engine/network/)
- [Multi-platform builds](https://docs.docker.com/build/building/multi-platform/)
- [OCI image specification](https://github.com/opencontainers/image-spec)
- [OCI runtime specification](https://github.com/opencontainers/runtime-spec)
- [Linux namespaces](https://man7.org/linux/man-pages/man7/namespaces.7.html)
- [Linux cgroups v2](https://docs.kernel.org/admin-guide/cgroup-v2.html)

