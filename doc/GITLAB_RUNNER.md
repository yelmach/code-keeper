# GitLab Runner: Turning Pipeline Jobs into Processes

Previous: [HTTPS](HTTPS.md) · [Learning path](DEVOPS_FOUNDATIONS.md)

## Mental model and terminology

GitLab is the CI **coordinator**: it parses pipeline configuration, creates jobs, evaluates rules and dependencies, and records state. GitLab Runner is a separate application that asks GitLab for eligible jobs and executes them through an **executor**.

- **Runner manager:** the long-running GitLab Runner process that manages configurations and concurrent jobs.
- **Runner:** a configured execution resource represented in GitLab and by a `[[runners]]` entry in `config.toml`.
- **Executor:** the mechanism used to run a job, such as Docker, Shell, or Kubernetes.
- **Pipeline:** a graph of jobs created from CI configuration and an event.
- **Job:** one scheduled unit with script, environment, dependencies, and result.
- **Tags:** scheduling labels used to match jobs to capable runners; they are not credentials.

## Coordinator and runner architecture

```mermaid
flowchart LR
    U[Push, merge request, schedule, API] --> G[GitLab coordinator]
    Y[CI configuration] --> G
    R[Runner manager] <-->|HTTPS API polling and updates| G
    R --> E[Executor]
    E --> J[Job environment]
    J -->|source, artifacts, services| G
```

The runner commonly initiates outbound requests. GitLab does not need to open an arbitrary inbound shell to the runner. This supports runners behind NAT, provided they can resolve and reach GitLab and any required registries or services.

## Runner creation and registration

The current workflow creates a runner in GitLab first and provides a **runner authentication token**, commonly prefixed `glrt-`. Registration writes a local runner configuration associating the manager with that logical runner.

Older workflows used a broad registration token to create a runner and receive a runner token. That legacy workflow and related registration parameters are deprecated. Keep these credentials separate:

| Credential | Purpose | Scope/lifetime |
|---|---|---|
| Registration credential | Establish a runner configuration in a legacy or enrollment workflow | Used during enrollment |
| Runner authentication token | Authenticate an enrolled runner while requesting jobs | Persistent and rotatable runner identity |
| CI job token | Authenticate a particular running job to allowed GitLab resources | Short-lived and job-scoped |
| User/project access token | Act as a user or integration through APIs | Independent of runner enrollment |

Registration is not the normal job loop. Once configured, the runner uses its runner authentication token to request work. Deleting `config.toml` removes local configuration but does not necessarily delete the server-side runner object.

## Job selection and polling

A pipeline event causes GitLab to evaluate workflow and job rules, construct a graph, and mark eligible jobs pending. A runner repeatedly requests jobs, presenting its identity and capabilities. GitLab matches runner scope, active state, protection policy, tags, job status, and capacity.

```mermaid
sequenceDiagram
    participant G as GitLab
    participant R as Runner manager
    participant E as Executor
    loop Request work
        R->>G: POST job request with runner authentication
        alt Eligible job exists
            G-->>R: Job payload and job token
            R->>E: Prepare and execute job
            E-->>R: Trace and exit status
            R->>G: Upload trace, artifacts, and state
        else No eligible job
            G-->>R: No job; wait and poll again
        end
    end
```

Tags use all-required matching: a runner generally must possess every tag requested by a job. Whether untagged jobs are accepted is a runner setting. A pending job may reflect tag mismatch, protected-resource policy, paused runners, scope, or capacity—not only a network failure.

## Docker executor internals

The Docker executor asks Docker Engine to create a clean container environment for each job. A job-level image overrides the runner's default image when specified.

Execution conceptually includes:

1. Prepare a network and required volumes.
2. Pull the job image according to pull policy.
3. Start declared **service containers**, such as a database.
4. Use a **helper container** for Git, artifact, and cache operations where applicable.
5. Create the build container with variables, mounts, and working directory.
6. Fetch source and restore dependencies or caches.
7. Run script phases through the selected shell.
8. Upload caches and artifacts according to policy.
9. Remove job-specific containers and network resources.

```mermaid
flowchart TB
    R[Runner manager] --> D[Docker Engine API]
    D --> B[Build container<br/>user scripts]
    D --> H[Helper container<br/>Git, cache, artifacts]
    D --> S1[Service container<br/>database]
    D --> S2[Service container<br/>other dependency]
    B <-->|job network| S1
    B <-->|job network| S2
```

Container isolation reduces cross-job state but is not a perfect security boundary. The executor shares the Docker host kernel and daemon. Reused caches, mounted directories, privileged mode, or daemon sockets can cross boundaries.

## Source checkout, caches, and artifacts

| Mechanism | Purpose | Reliability model |
|---|---|---|
| Repository checkout | Supply the selected revision | Git source of truth |
| Cache | Reuse dependencies or generated data | Optimization; may be absent or stale |
| Artifacts | Preserve declared outputs from a completed job | Pipeline output with retention policy |

A correct job must tolerate a cache miss. Artifacts are uploaded to GitLab or configured object storage and can pass to later jobs according to pipeline dependencies. They expire under policy unless retained. Neither mechanism is an unlimited backup system.

The CI job token permits scoped operations such as fetching repository content or artifacts. GitLab controls which resources accept it. It is distinct from the runner's persistent identity.

## Variables and secret exposure

GitLab assembles variables from predefined metadata and configured instance, group, project, environment, pipeline, and job sources under precedence rules. The runner injects the resolved environment into the job.

Masked variables reduce accidental display when values meet masking requirements; protected variables restrict availability to protected refs under configured policy. These controls cannot make secrets safe from a malicious script that can read its environment and send data elsewhere. Code allowed to run with secrets is inside the trust boundary.

Secrets can leak through command arguments, debug modes, generated files, Docker layers, caches, artifacts, service logs, or network requests. Runners handling untrusted contributions require separation from protected credentials and privileged infrastructure.

## Docker-in-Docker and daemon access

CI jobs often need to build images. Common designs use a Docker-in-Docker service, a host or remote Docker daemon, or a daemonless/alternative builder.

Docker-in-Docker commonly requires privileged operation depending on its configuration. Mounting the host Docker socket gives a job control over the host daemon, which can amount to host-level authority. Plain TCP daemon access without TLS exposes daemon control and traffic to the reachable network.

A job image containing the Docker CLI is only a client. A usable daemon endpoint must also exist. `DOCKER_HOST` selects it; TLS-related variables influence common DinD setups. Client presence does not prove daemon reachability or authorization.

## Privileged mode

Privileged containers receive broad Linux capabilities, relaxed device controls, and weakened security-policy isolation. This is sometimes used for nested container tooling, but it greatly increases the impact of malicious job code.

A secure design separates trust levels through infrastructure: different runners or environments for protected deployment jobs and untrusted code, restricted tags and protected runners, minimal network access, and no unnecessary persistent secrets or host mounts.

## Job status, cancellation, and concurrency

The runner streams trace output and reports state to GitLab. A script's exit status normally determines job success unless CI policy changes evaluation. Infrastructure failures—image pull, executor preparation, lost runner, or upload failure—differ from a script returning nonzero.

Cancellation is cooperative first: the runner asks the executor to stop and later forces termination if needed. If the runner disappears, GitLab eventually classifies the job through timeout and stale-runner behavior. Logs may be incomplete when connectivity fails even if local execution continued temporarily.

Concurrency has several levels: the manager's global limit, per-runner limits, request concurrency, executor resources, and GitLab scheduling. Raising concurrency without CPU, memory, disk, and network capacity creates contention rather than throughput.

## Authentication and connectivity failures

| Symptom | Interpretation |
|---|---|
| TLS hostname or issuer error | Runner cannot authenticate GitLab's HTTPS endpoint |
| HTTP 401 during registration | Credential, workflow, endpoint, or request semantics are invalid |
| HTTP 403 | Authenticated request is forbidden by policy or scope |
| Runner shown offline | Manager is not polling successfully with that identity |
| Job remains pending | No runner matches scope, tags, protection, or capacity |
| Image pull denied | Registry authorization, separate from runner identity |
| Clone denied | Job-token scope, repository permission, or URL problem |
| Artifact upload fails after scripts | Execution succeeded; post-processing failed |

An HTTP-to-HTTPS redirect can break a registration POST if a client changes the redirected method to GET. Configure the canonical HTTPS GitLab URL directly. A 401 delivered over HTTPS proves the request reached GitLab; it is not evidence that port 443 is blocked.

Token rotation requires coordination. Replacing a server-side runner authentication token without updating managers makes them offline. Reusing one configuration across managers affects identity grouping and operational behavior; follow the documented reuse and rotation model deliberately.

## Common misconceptions

- **“GitLab executes scripts.”** GitLab coordinates; runner infrastructure executes them.
- **“Registration happens for every job.”** Enrollment establishes identity; polling is ongoing operation.
- **“Tags authenticate runners.”** Tags influence scheduling and are not credentials.
- **“Masked variables cannot be stolen.”** Authorized job code can often read and transmit them.
- **“Each Docker job is a VM.”** It shares the executor host kernel.
- **“Docker CLI is enough to build.”** It still needs a daemon or compatible builder.

## End-to-end trust boundaries

```mermaid
flowchart LR
    G[GitLab<br/>pipeline and credentials] -->|runner auth and job token| R[Runner manager]
    R -->|executor control| D[Docker daemon]
    D --> J[Job code]
    J -->|selected secrets and network| X[Repositories, registries, services]
```

Every arrow is authority. The runner trusts GitLab for job definitions; GitLab trusts the runner identity with assigned jobs; the runner controls an executor; job code receives selected credentials and access. Runner security is an infrastructure architecture question, not only a CI YAML question.

## Review questions

1. What is the difference between GitLab and GitLab Runner?<br>
   **Answer:** GitLab coordinates pipeline state; Runner executes jobs on provisioned infrastructure.
2. Why are runner and job tokens separate?<br>
   **Answer:** One identifies a persistent runner; the other grants temporary job-scoped access.
3. Why must jobs remain correct without cache?<br>
   **Answer:** Cache is an optional performance optimization.
4. Why is mounting the Docker socket a major trust decision?<br>
   **Answer:** The job can control a privileged host daemon and often escape intended boundaries.
5. Why can a job remain pending while a runner is online?<br>
   **Answer:** Tags, scope, protection policy, and capacity still determine eligibility.

## References

- [GitLab Runner](https://docs.gitlab.com/runner/)
- [Registering runners](https://docs.gitlab.com/runner/register/)
- [Runner authentication token workflow](https://docs.gitlab.com/ci/runners/new_creation_workflow/)
- [Docker executor](https://docs.gitlab.com/runner/executors/docker/)
- [CI/CD job tokens](https://docs.gitlab.com/ci/jobs/ci_job_token/)
- [CI/CD variables](https://docs.gitlab.com/ci/variables/)
- [Job artifacts](https://docs.gitlab.com/ci/jobs/job_artifacts/)
- [Caching](https://docs.gitlab.com/ci/caching/)
- [Using Docker to build images](https://docs.gitlab.com/ci/docker/using_docker_build/)
