# Ansible: Converging Remote Systems on Declared State

[Learning path](DEVOPS_FOUNDATIONS.md) · [Project module guide](ANSIBLE_MODULES.md) · Next: [Docker](DOCKER.md)

## Mental model and terminology

Ansible is a configuration-management and orchestration system. A **control node** reads automation content and connects to **managed nodes**. An **inventory** tells it which nodes exist and how they are grouped. A **playbook** maps selected hosts to ordered **tasks**. Each task calls a **module** that observes or changes a particular kind of state.

The central idea is convergence:

```text
desired state + observed state + module logic → result
```

If a package should be present, the package module checks whether it is installed and installs it only when necessary. Ansible is normally agentless: managed Linux nodes need a usable connection, commonly SSH, and a compatible Python environment for many modules, but no permanently running Ansible agent.

## Architecture and data flow

```mermaid
flowchart LR
    P[Playbook and roles] --> C[Ansible control process]
    I[Inventory] --> C
    V[Variables and facts] --> C
    C -->|connection plugin, commonly SSH| H1[Managed host A]
    C -->|module transfer and execution| H2[Managed host B]
    H1 -->|result: ok, changed, failed| C
    H2 -->|result: ok, changed, failed| C
```

The inventory is both an address book and a classification system. Host patterns select groups; group and host variables add data. A play then creates an implicit matrix of tasks and hosts. With the default linear strategy, Ansible applies one task across the active hosts before moving to the next task. Forks permit concurrent host execution.

## From invocation to task result

1. **Parse:** Ansible loads configuration, inventory sources, playbooks, roles, collections, and variable sources.
2. **Resolve hosts:** each play's host pattern becomes a concrete host set. Limits can narrow it further.
3. **Resolve variables:** values come from many scopes with defined precedence. Templates are evaluated in the context of the current host.
4. **Gather facts:** when enabled, the setup module observes operating-system, network, architecture, and other host properties.
5. **Connect:** a connection plugin establishes transport, usually SSH for Unix-like systems.
6. **Escalate if required:** `become` asks an escalation mechanism such as `sudo` to execute with another identity.
7. **Execute a module:** Ansible prepares arguments, transfers or invokes module code, and receives structured output.
8. **Classify the result:** the host reports `ok`, `changed`, `failed`, `unreachable`, or `skipped` semantics.
9. **Notify handlers:** changed tasks may queue named handlers, typically to restart or reload a service.
10. **Summarize:** the play recap reports results per host.

```mermaid
sequenceDiagram
    participant C as Control node
    participant S as SSH service
    participant B as Become mechanism
    participant M as Module
    C->>S: Authenticate and open session
    S->>B: Request elevated execution if configured
    B->>M: Run module with arguments
    M->>M: Inspect current state
    M-->>C: JSON result and change status
```

## Desired state, idempotency, and convergence

An operation is **idempotent** when repeating it produces the same final state after the first successful application. “Ensure user Alice exists” can be idempotent. “Append Alice to this file” may duplicate data unless the implementation first checks the file.

Idempotency is a property of the complete task in context, not merely the word “Ansible.” Declarative modules such as package, user, service, file, and template modules generally contain state comparison logic. A raw shell or command task usually cannot infer whether its external effect is already present. Authors must supply conditions such as `creates`, `removes`, or explicit status checks where appropriate.

Convergence also differs from transactionality. A playbook can change three resources and fail on the fourth; Ansible does not automatically roll back the first three. A rerun should continue converging safely if earlier tasks were designed to be repeatable.

## Facts, variables, and templates

**Facts** are observations gathered from a host. **Variables** are inputs assembled from inventory, playbooks, roles, facts, extra variables, and other sources. Facts describe what Ansible discovered; variables can express policy.

A Jinja template converts data into a concrete file. Its correctness has two layers:

- the template must render successfully;
- the rendered file must be valid for the consuming program.

A validation command can test a temporary rendered file before replacement. This prevents a syntactically invalid configuration from overwriting the last valid one. Validation still cannot prove that DNS resolves, credentials work, or an external service is available.

Variable precedence is powerful but can hide the origin of a value. Stable automation uses clear ownership: defaults for overridable values, inventory for environment data, and secrets systems for confidential material.

## Handlers and change propagation

A handler is a task triggered by notification from a changed task. If several tasks notify the same handler, it normally runs once at the end of the relevant play section. This models a dependency: update several configuration files, then reload the service once.

Handlers are conditional on Ansible's `changed` result. Incorrect change reporting can cause unnecessary restarts or omit necessary ones. A command forced to report `changed` on every run makes the play operationally noisy; a command incorrectly forced to report unchanged may suppress its handler.

`meta: flush_handlers` executes queued handlers early when later tasks require the new service state. This creates an explicit synchronization point.

## Check mode and prediction limits

Check mode asks modules to predict changes without applying them. Modules with full check-mode support can inspect state and report what would change. Other modules may skip, return incomplete predictions, or require authors to opt out with `check_mode: false` for essential observations.

Check mode is not a disposable replica of reality. It may not predict data created by an earlier skipped task, external API behavior, package-script effects, or runtime failures. Syntax checking proves parseability; linting checks conventions; check mode predicts supported changes; integration testing observes actual behavior. These are complementary forms of evidence.

## Failure semantics

| Result | Meaning | Consequence by default |
|---|---|---|
| `ok` | Task succeeded without a reported change | Continue |
| `changed` | Task succeeded and reports mutation | Continue; notify handlers if declared |
| `failed` | Module ran but the task's success condition failed | Remove that host from later tasks |
| `unreachable` | Transport to the host could not be established | Remove that host from later tasks |
| `skipped` | A condition, tag, or host state excluded the task | Continue |

`failed_when` and `changed_when` reinterpret results; `ignore_errors`, blocks with `rescue`, retries, serial batches, and strategies alter control flow. These features should express an intentional recovery model. Suppressing an error without restoring a valid state turns a visible failure into hidden drift.

## Security and trust boundaries

Ansible's control node is highly trusted. It may hold SSH credentials, vault passwords, inventories, rendered secrets, and authority to become root. Compromise of it can become compromise of every managed node it controls.

SSH authenticates the remote host through host keys and authenticates the operator through a key, password, or other mechanism. `become` is a second authorization boundary on the managed host. It does not strengthen the network transport; it changes the identity used for the remote operation.

Ansible Vault encrypts data at rest in files. Once decrypted for use, secret values exist in process memory and may be sent to managed nodes or external APIs. `no_log: true` reduces accidental output but is not access control and does not erase every possible trace. Source control, CI logs, temporary files, process arguments, and backups remain part of the threat model.

## Roles and repeatability at scale

A role packages tasks, handlers, defaults, variables, templates, files, and metadata behind a reusable interface. Roles improve structure when their input variables and supported outcomes are clear. A role is not automatically portable: assumptions about distributions, init systems, architectures, repositories, and network access must still be modeled.

Repeatability requires more than idempotent syntax:

- pin or constrain important software versions;
- use authenticated repositories and artifacts;
- model multiple operating systems explicitly;
- validate generated configuration;
- avoid depending on undocumented external state;
- keep secret delivery separate from public configuration;
- test first-run, rerun, upgrade, and partial-failure paths.

## Common misconceptions

- **“YAML performs the work.”** YAML describes data; Ansible modules and plugins implement behavior.
- **“Agentless means dependency-free.”** Transport, credentials, interpreters, privilege rules, and target utilities still matter.
- **“Idempotent means no task ever reports changed twice.”** External drift or a changed desired value should cause a new change.
- **“A successful task proves the service is usable.”** Installing and starting a service does not prove end-to-end reachability or application health.
- **“Check mode is a perfect dry run.”** It is a module-dependent prediction.
- **“Encrypted variables remain encrypted everywhere.”** Secrets must be decrypted before consumers can use them.

## Failure model

Diagnose in execution order: parse and inventory errors, variable/template errors, transport and host-key failures, privilege escalation failures, module dependency problems, invalid desired state, runtime service failures, then external connectivity. The location of the error matters. `unreachable` is transport-level; a package-not-found response proves the package manager ran but could not select a candidate.

## Connection to Docker

Ansible can install Docker packages, write daemon configuration, enable the service, and start containers. After convergence, Docker becomes an independent long-running subsystem. The next guide explains what that daemon actually manages.

## Review questions

1. Why can a playbook fail halfway without reverting earlier tasks?<br>
   **Answer:** Ansible executes ordered operations and is not generally transactional.
2. Why is `command` not automatically idempotent?<br>
   **Answer:** Ansible cannot infer the command's external effects without additional checks.
3. What is the difference between a fact and a policy variable?<br>
   **Answer:** A fact observes host state; a policy variable states an intended choice.
4. Why might a handler fail to run after a configuration change?<br>
   **Answer:** The notifying task may not report `changed`, the play may fail before handlers run, or notification names may not match.
5. What does check mode prove?<br>
   **Answer:** Only what participating modules can predict under the available state.

## References

- [Ansible concepts](https://docs.ansible.com/projects/ansible/latest/getting_started/basic_concepts.html)
- [Ansible playbooks](https://docs.ansible.com/projects/ansible/latest/playbook_guide/playbooks_intro.html)
- [Inventory](https://docs.ansible.com/projects/ansible/latest/inventory_guide/intro_inventory.html)
- [Variable precedence](https://docs.ansible.com/projects/ansible/latest/reference_appendices/general_precedence.html)
- [Privilege escalation](https://docs.ansible.com/projects/ansible/latest/playbook_guide/playbooks_privilege_escalation.html)
- [Handlers](https://docs.ansible.com/projects/ansible/latest/playbook_guide/playbooks_handlers.html)
- [Vault](https://docs.ansible.com/projects/ansible/latest/vault_guide/index.html)
