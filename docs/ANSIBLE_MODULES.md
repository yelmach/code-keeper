# Ansible Modules Used by Code Keeper

[Ansible concepts](ANSIBLE.md) · [Command reference](ANSIBLE_CLI.md) · [Project README](../README.md)

## Scope of this guide

An Ansible **module** is a unit of work such as installing a package, creating a
file, starting a service, or making an HTTP request. A task selects one module
and supplies its arguments.

This guide explains every module used by the current Code Keeper playbook. It
does not attempt to cover every module available in Ansible.

The project consistently uses fully qualified collection names such as
`ansible.builtin.apt`. The three parts mean:

- `ansible` is the collection namespace.
- `builtin` is the collection included with `ansible-core`.
- `apt` is the module name.

Using the complete name makes the source of a module clear and avoids conflicts
with modules from other collections.

## Modules and roles are different

A **module** performs one operation. A **role** organizes related tasks,
defaults, templates, and handlers.

| Project role | Responsibility | Important modules |
|---|---|---|
| `common` | Base Ubuntu configuration and SonarQube kernel settings | `apt`, `copy`, `command`, `service` |
| `firewall` | Host HTTP and HTTPS firewall rules | `stat`, `iptables`, `lineinfile` |
| `docker` | Docker repository, packages, and daemon | `command`, `file`, `get_url`, `copy`, `apt`, `service` |
| `sonarqube` | SonarQube, PostgreSQL, health checks, and CI token | `template`, `command`, `uri`, `stat`, `slurp`, `set_fact`, `copy` |
| `gitlab` | GitLab package and configuration | `get_url`, `command`, `apt`, `template`, `meta` |
| `gitlab_projects` | GitLab project variables | `stat`, `slurp`, `set_fact`, `command`, `uri` |
| `gitlab_runner` | Runner installation and registration | `apt`, `user`, `stat`, `uri`, `command`, `replace`, `lineinfile`, `service` |

```mermaid
flowchart LR
    Playbook --> Role
    Role --> Task
    Task --> Module
    Variables --> Task
    Module --> Host[Managed Ubuntu host]
    Host --> Result[ok / changed / failed / skipped]
    Result --> Handler
```

## Anatomy of a task

```yaml
- name: Ensure Docker service is enabled and running
  ansible.builtin.service:
    name: docker
    state: started
    enabled: true
```

This task has three important parts:

1. `name` describes the intended result.
2. `ansible.builtin.service` selects the module.
3. The indented mapping supplies module arguments.

The module examines the managed host, applies the requested state when needed,
and returns structured data to Ansible. The result normally includes booleans
such as `changed` and `failed`, along with module-specific fields.

## Module overview

| Module | Main purpose | Typical behavior in this project |
|---|---|---|
| `apt` | Manage Debian and Ubuntu packages | Installs dependencies, Docker, GitLab, and Runner |
| `assert` | Validate conditions | Stops before deployment when required secrets are empty |
| `command` | Execute a program | Runs repository scripts, Docker Compose, GitLab utilities, and system commands |
| `copy` | Manage static file content | Writes repository definitions, sysctl settings, and token files |
| `debug` | Display information | Prints the configured GitLab address |
| `fail` | Stop with a custom failure | Explains rejected SonarQube credentials |
| `file` | Manage paths and metadata | Creates directories and protects configuration files |
| `get_url` | Download a remote file | Downloads package-repository scripts and signing keys |
| `iptables` | Manage live IPv4 firewall rules | Allows HTTP and HTTPS traffic |
| `lineinfile` | Manage one line in a text file | Persists firewall rules and sets Runner network mode |
| `meta` | Control Ansible execution | Runs notified handlers before dependent tasks |
| `replace` | Replace text using a regular expression | Enforces the Runner privileged setting |
| `service` | Manage operating-system services | Starts and enables SSH, Docker, and GitLab Runner |
| `set_fact` | Create host variables during a run | Selects tokens, cookies, headers, and project IDs |
| `slurp` | Read a remote file as Base64 | Reads protected token files from the server |
| `stat` | Inspect a remote path | Determines whether rules, tokens, or Runner configuration exist |
| `template` | Render a Jinja template | Produces `gitlab.rb` and the SonarQube Compose file |
| `uri` | Call HTTP and HTTPS APIs | Checks health and manages SonarQube and GitLab resources |
| `user` | Manage user accounts and memberships | Adds `gitlab-runner` to the Docker group |

## Package and operating-system modules

### `ansible.builtin.apt`

The `apt` module manages packages through the APT system used by Ubuntu and
Debian. With `state: present`, it checks the package database and installs only
packages that are missing. With `update_cache: true`, it refreshes repository
metadata before package resolution.

```yaml
- name: Install Docker Engine and build dependencies
  ansible.builtin.apt:
    name: "{{ docker_packages }}"
    state: present
    update_cache: true
```

In this project it installs:

- base Linux dependencies in `common`;
- Docker Engine and its plugins in `docker`;
- GitLab CE in `gitlab`;
- GitLab Runner in `gitlab_runner`.

The module is generally idempotent. An installed package at the requested
version produces `ok`. Installing or upgrading a package produces `changed`.
Package availability still depends on valid APT repository metadata and the
correct Ubuntu release and CPU architecture.

### `ansible.builtin.service`

The `service` module manages services through the host's service manager. On
Ubuntu this normally delegates to systemd.

```yaml
- name: Ensure Docker service is enabled and running
  ansible.builtin.service:
    name: docker
    state: started
    enabled: true
```

`state: started` means the process should be running now. `enabled: true` means
the service should start during boot. These are separate states: a service can
be running but disabled, or enabled but currently stopped.

The project uses this module for SSH, Docker, and GitLab Runner. Runner handlers
also use `state: restarted` after group membership or `config.toml` changes.

### `ansible.builtin.user`

The `user` module manages local users and their account properties. The Runner
role uses it to grant the existing `gitlab-runner` user access to Docker:

```yaml
- name: Add gitlab-runner user to the docker group
  ansible.builtin.user:
    name: gitlab-runner
    groups: docker
    append: true
```

`append: true` is essential. It adds `docker` without removing the user's other
supplementary groups. A running process does not automatically receive new
group membership, so the task notifies a handler that restarts GitLab Runner.

### `ansible.builtin.iptables`

The `iptables` module changes the live kernel firewall rules. The firewall role
inserts rules accepting TCP ports 80 and 443.

```yaml
- name: Allow GitLab HTTP and HTTPS
  ansible.builtin.iptables:
    chain: INPUT
    protocol: tcp
    destination_port: "443"
    jump: ACCEPT
```

An iptables rule affects current packet filtering, but the kernel rule normally
disappears after reboot. That is why the project also uses `lineinfile` to add
the equivalent rule to `/etc/iptables/rules.v4` when that persistence file
exists. The cloud provider's firewall remains a separate security boundary.

## File and content modules

### `ansible.builtin.file`

The `file` module manages filesystem objects and metadata. It can create
directories, remove paths, create links, touch files, and enforce ownership or
permissions.

```yaml
- name: Create the protected automation directory
  ansible.builtin.file:
    path: /etc/code-keeper
    state: directory
    owner: root
    group: root
    mode: "0700"
```

The module does not populate file content. In this project it creates working
and secret directories and enforces mode `0600` on the Runner configuration.
Quoted modes are used so YAML does not reinterpret them as decimal numbers.

### `ansible.builtin.copy`

The `copy` module places static content on a managed node. The source can be a
controller-side file through `src`, or inline text through `content`.

```yaml
- name: Persist the SonarQube token
  ansible.builtin.copy:
    content: "{{ sonarqube_ci_token }}\n"
    dest: /etc/code-keeper/sonarqube-ci-token
    owner: root
    group: root
    mode: "0600"
  no_log: true
```

Before writing, it compares content and relevant metadata. Equal content and
permissions produce `ok`; a difference produces `changed`. The project uses
`copy` for the timezone, sysctl configuration, Docker repository declaration,
and protected token files.

`no_log: true` is a task directive rather than a module argument. It prevents
secret content from appearing in normal Ansible output.

### `ansible.builtin.template`

The `template` module renders a Jinja template on the control node using the
current host's variables, then transfers the result to the managed node.

```yaml
- name: Deploy GitLab configuration
  ansible.builtin.template:
    src: gitlab.rb.j2
    dest: /etc/gitlab/gitlab.rb
    mode: "0600"
    validate: /opt/gitlab/embedded/bin/ruby -c %s
  notify: Reconfigure GitLab
```

The GitLab role uses `validate` to check the temporary rendered file before it
replaces the active configuration. If validation fails, Ansible reports a
failure and leaves the previous file in place.

The module compares the rendered result with the destination. The handler is
not notified when they are identical. This is how configuration changes cause
GitLab reconfiguration without reconfiguring on every playbook run.

The SonarQube role renders `docker-compose.yml.j2` in the same way and notifies
the Compose handler when the rendered model changes.

### `ansible.builtin.lineinfile`

The `lineinfile` module ensures that one matching line has the desired value.
It searches using `regexp`; if no match exists, it inserts the line according
to `insertbefore` or `insertafter`.

The Runner role uses it to ensure the Docker executor joins the existing
SonarQube network:

```yaml
- name: Set Runner network mode
  ansible.builtin.lineinfile:
    path: /etc/gitlab-runner/config.toml
    regexp: '^\s*network_mode\s*='
    line: '    network_mode = "code-keeper-ci"'
    insertafter: '^\s*\[runners\.docker\]\s*$'
```

The firewall role also uses it to persist individual web-port rules. It is a
good fit when one line is owned by Ansible. A complete generated configuration
is usually better managed with `template`.

### `ansible.builtin.replace`

The `replace` module performs regular-expression replacements in a file. Unlike
`lineinfile`, it can replace every matching occurrence and supports capture
groups.

```yaml
- name: Keep the Runner unprivileged
  ansible.builtin.replace:
    path: /etc/gitlab-runner/config.toml
    regexp: '^(\s*privileged\s*=\s*).*$'
    replace: '\g<1>false'
```

The capture group preserves indentation and the left side of the setting while
replacing its value. If the file already contains the replacement, the task is
idempotent and reports `ok`.

### `ansible.builtin.stat`

The `stat` module observes a remote path without modifying it. Its result can
describe existence, type, owner, permissions, size, timestamps, and checksums.

```yaml
- name: Check whether Runner is configured
  ansible.builtin.stat:
    path: /etc/gitlab-runner/config.toml
  register: gitlab_runner_config
```

Later tasks read `gitlab_runner_config.stat.exists`. The project uses this
pattern to create tokens only once, register Runner only when configuration is
missing, and avoid reading files that do not exist.

### `ansible.builtin.slurp`

The `slurp` module reads a file from a managed node and returns its bytes as a
Base64 string in the `content` field.

```yaml
- name: Read an existing token
  ansible.builtin.slurp:
    src: /etc/code-keeper/gitlab-api-token
  register: token_file
  no_log: true

- name: Decode the token
  ansible.builtin.set_fact:
    token: "{{ token_file.content | b64decode | trim }}"
  no_log: true
```

Base64 is transport encoding, not encryption. The task therefore still uses
`no_log`, and the source file is protected by operating-system permissions.

## Network and API modules

### `ansible.builtin.get_url`

The `get_url` module downloads HTTP, HTTPS, or FTP content directly to the
managed node. The project uses it for Docker's signing key and the official
GitLab repository setup scripts.

```yaml
- name: Add Docker repository GPG key
  ansible.builtin.get_url:
    url: https://download.docker.com/linux/ubuntu/gpg
    dest: /etc/apt/keyrings/docker.asc
    mode: "0644"
```

The module can compare checksums and metadata to avoid unnecessary downloads.
For stronger supply-chain verification, a known checksum can be supplied when
the publisher provides one.

### `ansible.builtin.uri`

The `uri` module is an HTTP client executed for the managed host. It supports
methods such as GET, POST, PUT, and DELETE; headers; request bodies; TLS
validation; cookies; expected status codes; and parsed JSON responses.

The project uses it for three kinds of operation:

1. SonarQube health and authentication requests.
2. GitLab Runner creation through `POST /api/v4/user/runners`.
3. GitLab project-variable discovery, creation, and updates.

```yaml
- name: Check SonarQube health
  ansible.builtin.uri:
    url: "http://127.0.0.1:9000/api/system/status"
    method: GET
    return_content: true
    status_code: 200
  register: sonarqube_health
```

`status_code` defines which responses count as success. A project-variable GET
accepts `[200, 404]` because both “found” and “missing” are expected states. A
later task then creates the variable after a 404.

`return_content: true` exposes the response body, and JSON responses are made
available under `result.json`. Authentication headers and token responses use
`no_log: true`.

The module does not support predictive check mode. The playbook skips roles
that make GitLab API changes when `ansible_check_mode` is true.

## Execution and control modules

### `ansible.builtin.command`

The `command` module executes a program on the managed node without passing the
text through a shell. Shell operators such as `|`, `>`, `&&`, variable
expansion, and command substitution are therefore not interpreted.

The project uses it when no dedicated module provides the required operation:

- `dpkg --print-architecture`;
- GitLab and Runner repository setup scripts;
- `docker compose` operations;
- `gitlab-ctl` and `gitlab-rails`;
- `gitlab-runner register`;
- `sysctl` and timezone commands.

```yaml
- name: Configure GitLab package repository
  ansible.builtin.command:
    cmd: /tmp/gitlab_repo_script.sh
    creates: /etc/apt/sources.list.d/gitlab_gitlab-ce.list
```

The command module cannot normally know whether an external action changed the
system. Idempotency must be supplied by the task design:

- `creates` skips the command after a path exists;
- `when` runs it only after a status check indicates a need;
- `changed_when: false` marks an observation command as read-only;
- a handler runs a command only after notified configuration changes.

`command` should be preferred to `shell` when shell syntax is unnecessary,
because arguments are not interpreted by a shell.

### `ansible.builtin.meta`

The `meta` module changes Ansible's own execution state. Code Keeper uses one
action:

```yaml
- name: Apply changed configuration before health checks
  ansible.builtin.meta: flush_handlers
```

Handlers normally run at defined synchronization points, often near the end of
a play. `flush_handlers` runs all handlers notified so far immediately. This is
necessary when following tasks depend on the new configuration already being
active. For example, SonarQube must apply a changed Compose model before its API
health check.

### `ansible.builtin.set_fact`

The `set_fact` module creates variables associated with the current host for
the remainder of the play. It does not write a normal file or permanently
change the managed system.

Code Keeper uses it to:

- choose an existing or newly created token;
- construct GitLab authentication headers;
- preserve a SonarQube login cookie;
- build a project-name-to-project-ID dictionary.

Facts containing secrets use `no_log: true`. Unless fact caching is explicitly
enabled with `cacheable`, a value disappears after the playbook process ends.
Persistent tokens are therefore also written to protected files with `copy`.

### `ansible.builtin.assert`

The `assert` module checks one or more expressions. If any expression is false,
the current host fails before later tasks run.

```yaml
- name: Validate Docker Hub token
  ansible.builtin.assert:
    that:
      - dockerhub_token | default('', true) | string | length > 0
    fail_msg: Missing Docker Hub token.
    quiet: true
```

The playbook uses assertions in `pre_tasks` to reject empty required secrets.
This gives a clear error before package installation or API calls begin.
`quiet: true` reduces successful assertion output.

### `ansible.builtin.fail`

The `fail` module deliberately marks the current host as failed and prints a
custom message. It is useful when failure depends on data collected by an
earlier task.

The SonarQube role accepts expected login responses, examines all attempted
credentials, and calls `fail` only if none produced an authenticated session.
This differs from `assert`: `assert` expresses conditions that must be true,
while `fail` directly stops execution when its `when` condition is true.

### `ansible.builtin.debug`

The `debug` module prints a message or variable to the play output. The main
playbook uses it to display the configured GitLab URL and administrator name.

Debug output should never include passwords, access tokens, private keys, or
complete registered results that contain secrets. `no_log` protects sensitive
tasks, but a later debug task can still leak a secret if it prints that value.

## Task directives that control modules

The following keywords are task directives. They are part of playbook
execution rather than separate modules.

### `register`

`register` saves the result returned by a module:

```yaml
- name: Inspect Runner configuration
  ansible.builtin.stat:
    path: /etc/gitlab-runner/config.toml
  register: runner_config
```

Later tasks can read values such as `runner_config.stat.exists`. Common result
fields include `changed`, `failed`, `skipped`, `stdout`, `stderr`, `rc`,
`status`, and `json`; the available fields depend on the module.

### `when`

`when` evaluates a condition for the current host. A false condition produces
`skipped` and the module is not executed.

```yaml
when: not gitlab_runner_config.stat.exists
```

Code Keeper uses this condition to create and register a Runner only once.

### `loop`

`loop` repeats a task for every item in a list. The current value is available
as `item` unless `loop_var` selects another name.

The project loops over firewall ports, possible SonarQube credentials, GitLab
projects, and project variables. A registered loop result contains a `results`
list with one result per item.

### `until`, `retries`, and `delay`

These directives retry a module until a condition becomes true:

```yaml
retries: 60
delay: 10
until: sonarqube_health.json.status | default('DOWN') == 'UP'
```

The example allows up to 60 attempts separated by ten seconds. It is used for
services that may need time to initialize after their process starts.

### `changed_when` and `failed_when`

These directives override Ansible's interpretation of a module result.

- `changed_when: false` is used for observation commands such as
  `dpkg --print-architecture` and `gitlab-ctl status`.
- `changed_when: true` is used when an executed command definitely applies a
  change.
- `failed_when: false` allows a task to collect an expected unsuccessful result
  for later analysis.

These directives do not change what the command does. They only change how
Ansible classifies the result, so conditions must represent reality accurately.

### `notify` and handlers

A changed task can notify a named handler:

```yaml
notify: Restart GitLab Runner
```

If several tasks notify the same handler, Ansible normally runs it once. This
prevents repeated restarts while still applying all preceding configuration
changes. A task that reports `ok` does not notify its handler.

### `no_log`

`no_log: true` suppresses the task's arguments and result from normal output.
It reduces accidental disclosure of passwords and tokens. It does not encrypt
the value, secure files automatically, or prevent the target application from
logging received data.

### Check mode

Check mode asks modules to predict changes without applying them:

```bash
ansible-playbook -i inventory.ini playbook.yml --check --ask-vault-pass
```

Support differs by module. Declarative modules often provide useful
predictions. API calls and arbitrary commands frequently cannot. Code Keeper
uses `when: not ansible_check_mode` for runtime operations that require live
services or create API resources.

## End-to-end examples from this project

### First Runner registration

```mermaid
sequenceDiagram
    participant A as Ansible
    participant F as Server filesystem
    participant G as GitLab API
    participant R as gitlab-runner command
    A->>F: stat config.toml
    F-->>A: does not exist
    A->>G: POST /api/v4/user/runners
    G-->>A: Runner authentication token
    A->>R: register --token ...
    R->>F: write config.toml
    A->>F: enforce mode, privilege, and network_mode
```

On a later run, `stat` reports that `config.toml` exists. The creation and
registration tasks are skipped, while file permissions and managed settings
are still checked for drift.

### SonarQube configuration change

```mermaid
sequenceDiagram
    participant A as Ansible
    participant T as template module
    participant H as Compose handler
    participant U as uri module
    A->>T: render docker-compose.yml.j2
    T-->>A: changed
    A->>H: notify Apply SonarQube stack
    A->>A: meta flush_handlers
    A->>H: docker compose up -d
    A->>U: poll /api/system/status
    U-->>A: status UP
```

If the rendered Compose file is identical, the template reports `ok` and does
not notify the handler. An explicit service inspection still starts containers
that are missing.

## Reading failures by layer

| Result | Meaning | First place to investigate |
|---|---|---|
| `unreachable` | Ansible could not establish its transport | Inventory, SSH configuration, keys, route, port 22 |
| Module `failed` before a command | Arguments or prerequisites were invalid | Task arguments, variables, permissions |
| `apt` cannot find a package | APT cannot resolve that package from configured repositories | Repository file, signing key, Ubuntu release, architecture |
| `uri` returns 401 | The server was reached but rejected authentication | Token type, token value, scope, user permissions |
| `uri` times out | TCP connection or application response did not complete | Address, port, firewall, listening service, health |
| `command` returns nonzero | The executed program reported failure | `rc`, `stdout`, `stderr`, and the program's own logs |
| Handler does not run | Its notifying task did not report a change | Task result and handler name |
| Task is `skipped` | Its `when` condition was false or check mode prevented it | Conditional expression and registered inputs |

## Official references

- [Ansible modules overview](https://docs.ansible.com/projects/ansible/latest/plugins/module.html)
- [ansible.builtin collection index](https://docs.ansible.com/projects/ansible/latest/collections/ansible/builtin/index.html)
- [Playbook conditionals](https://docs.ansible.com/projects/ansible/latest/playbook_guide/playbooks_conditionals.html)
- [Loops](https://docs.ansible.com/projects/ansible/latest/playbook_guide/playbooks_loops.html)
- [Handlers](https://docs.ansible.com/projects/ansible/latest/playbook_guide/playbooks_handlers.html)
- [Check mode and diff mode](https://docs.ansible.com/projects/ansible/latest/playbook_guide/playbooks_checkmode.html)
- [Common return values](https://docs.ansible.com/projects/ansible/latest/reference_appendices/common_return_values.html)

Each module heading in the official collection follows this URL pattern:

```text
https://docs.ansible.com/projects/ansible/latest/collections/ansible/builtin/<module>_module.html
```

For example, the project API module is documented at
[ansible.builtin.uri](https://docs.ansible.com/projects/ansible/latest/collections/ansible/builtin/uri_module.html).
