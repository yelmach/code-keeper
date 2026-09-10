# Ansible CLI: Practical Command Reference

This guide is a working reference for the Ansible commands used most often when inspecting inventory, testing connectivity, running playbooks, managing Vault secrets, working with roles, and diagnosing failures. The examples use this repository's `inventory.ini` and `playbook.yml` where appropriate.

Commands that contact a managed host assume you are in the repository root:

```bash
cd /home/helazzou/Desktop/code-keeper/ansible
```

## Command families

| Command | Purpose | Usually changes managed hosts? |
|---|---|---:|
| `ansible` | Run one module as an ad hoc operation | Depends on the module |
| `ansible-playbook` | Parse or execute one or more playbooks | Yes, unless using an inspection option |
| `ansible-vault` | Encrypt, view, edit, decrypt, or rekey protected data | Changes local files only |
| `ansible-inventory` | Show Ansible's interpreted inventory | No |
| `ansible-config` | Inspect and generate Ansible configuration | No, except generated output |
| `ansible-doc` | Read module, plugin, and keyword documentation | No |
| `ansible-galaxy` | Create, install, and manage roles and collections | Changes local dependencies |
| `ansible-console` | Open an interactive ad hoc command console | Depends on commands entered |
| `ansible-pull` | Pull automation from source control and run it locally | Usually yes |

`ansible-navigator`, `ansible-builder`, and Automation Controller provide additional workflows, but they are separate tools rather than replacements for the core commands above.

## CLI syntax conventions

Commands in this guide use these placeholders:

| Placeholder | Meaning | Repository example |
|---|---|---|
| `<inventory>` | Inventory file, directory, or plugin source | `inventory.ini` |
| `<pattern>` | Selected host, group, or group expression | `gitlab_servers` |
| `<playbook>` | YAML playbook to parse or execute | `playbook.yml` |
| `<module>` | Module invoked by an ad hoc command | `ansible.builtin.ping` |

The common ad hoc form is:

```bash
ansible <pattern> -i <inventory> -m <module> -a '<module arguments>'
```

The common playbook form is:

```bash
ansible-playbook -i <inventory> <playbook>
```

Use fully qualified module names such as `ansible.builtin.service`. They make the module's collection explicit and prevent ambiguity.

## Installation and version information

Show the active Ansible version, Python interpreter, configuration file, module paths, and collection paths:

```bash
ansible --version
ansible-playbook --version
ansible-vault --version
```

Show general or command-specific help:

```bash
ansible --help
ansible-playbook --help
ansible-vault --help
ansible-vault edit --help
```

Find which executable the shell will run:

```bash
command -v ansible
command -v ansible-playbook
```

The current project environment was validated with Ansible Core 2.16.19. Always use `--help` from the installed version when a flag differs from an online example.

On this workstation, the complete Ansible CLI suite is installed in the `ansible` virtual environment. If a utility such as `ansible-inventory`, `ansible-config`, or `ansible-doc` reports `command not found`, activate that environment first:

```bash
source /home/helazzou/ansible/bin/activate
```

## Inventory inspection

Display the inventory as a group hierarchy:

```bash
ansible-inventory -i inventory.ini --graph
```

Display the complete interpreted inventory as JSON:

```bash
ansible-inventory -i inventory.ini --list
```

Display variables Ansible associates with one inventory alias:

```bash
ansible-inventory -i inventory.ini --host oracle-gitlab
```

List hosts matched by a pattern without connecting to them:

```bash
ansible gitlab_servers -i inventory.ini --list-hosts
ansible all -i inventory.ini --list-hosts
```

Useful patterns include:

| Pattern | Selection |
|---|---|
| `all` | Every inventory host |
| `oracle-gitlab` | One inventory alias |
| `webservers:dbservers` | Hosts in either group |
| `webservers:&production` | Hosts in both groups |
| `all:!staging` | Every host except the staging group |
| `webservers[0]` | First host in the group |

Quote patterns containing `!`, `&`, wildcards, or brackets so the shell does not interpret them:

```bash
ansible 'all:!staging' -i inventory.ini --list-hosts
```

An inventory alias and `ansible_host` are different. In this project, commands target the alias `oracle-gitlab`; Ansible then connects to the address assigned to `ansible_host`.

## Connectivity and facts

Test whether Ansible can authenticate, start Python remotely, and execute a module:

```bash
ansible gitlab_servers -i inventory.ini -m ansible.builtin.ping
```

The `ping` module is not an ICMP network ping. Success proves substantially more: inventory selection, SSH transport, authentication, remote Python, module transfer, and module execution all worked.

Gather every fact from the selected host:

```bash
ansible oracle-gitlab -i inventory.ini -m ansible.builtin.setup
```

Filter facts to reduce output:

```bash
ansible oracle-gitlab -i inventory.ini \
  -m ansible.builtin.setup \
  -a 'filter=ansible_distribution*'

ansible oracle-gitlab -i inventory.ini \
  -m ansible.builtin.setup \
  -a 'filter=ansible_architecture'
```

Run a read-only operating-system command:

```bash
ansible oracle-gitlab -i inventory.ini \
  -m ansible.builtin.command \
  -a 'uptime'
```

Use `command` by default. Use `shell` only when shell features such as pipes, redirection, variable expansion, or `&&` are actually required:

```bash
ansible oracle-gitlab -i inventory.ini \
  -m ansible.builtin.shell \
  -a 'systemctl --failed --no-legend | head'
```

Shell input is interpreted by a remote shell, so treat interpolated input carefully.

## Privilege escalation and SSH options

Run a module with privilege escalation:

```bash
ansible oracle-gitlab -i inventory.ini -b \
  -m ansible.builtin.command \
  -a 'id'
```

Prompt for the remote `sudo` password when passwordless sudo is unavailable:

```bash
ansible oracle-gitlab -i inventory.ini -b -K \
  -m ansible.builtin.command \
  -a 'id'
```

Common connection options are:

| Option | Meaning |
|---|---|
| `-u ubuntu` | Remote SSH user |
| `--private-key path/to/key` | SSH private key |
| `-k` | Prompt for SSH password |
| `-b` or `--become` | Enable privilege escalation |
| `-K` or `--ask-become-pass` | Prompt for the privilege-escalation password |
| `--become-user root` | Select the user after escalation |
| `-T 30` | Set connection timeout in seconds |
| `--ssh-common-args '...'` | Pass options to SSH for proxies or special routing |

This repository already defines the user, private key, SSH port, Python interpreter, and `become` behavior in `inventory.ini`, so repeating them on every command is unnecessary.

## Common ad hoc modules

Inspect a service:

```bash
ansible oracle-gitlab -i inventory.ini -b \
  -m ansible.builtin.command \
  -a 'systemctl status docker --no-pager'
```

Ensure a service is started and enabled:

```bash
ansible oracle-gitlab -i inventory.ini -b \
  -m ansible.builtin.service \
  -a 'name=docker state=started enabled=true'
```

Check whether a file exists:

```bash
ansible oracle-gitlab -i inventory.ini \
  -m ansible.builtin.stat \
  -a 'path=/etc/gitlab/gitlab.rb'
```

Install a package on Ubuntu:

```bash
ansible oracle-gitlab -i inventory.ini -b \
  -m ansible.builtin.apt \
  -a 'name=curl state=present update_cache=true'
```

Copy a file:

```bash
ansible oracle-gitlab -i inventory.ini -b \
  -m ansible.builtin.copy \
  -a 'src=local-file.txt dest=/tmp/local-file.txt mode=0644'
```

Ad hoc commands are useful for inspection and one-time recovery. Put lasting desired state in a playbook or role so it remains repeatable and reviewable.

## Inspecting a playbook without applying it

Check YAML structure, task syntax, role discovery, and static imports:

```bash
ansible-playbook -i inventory.ini playbook.yml \
  --syntax-check \
  --ask-vault-pass
```

Because this project explicitly loads an encrypted `vault.yml`, even syntax inspection needs a way to decrypt that file.

List targeted inventory hosts:

```bash
ansible-playbook -i inventory.ini playbook.yml \
  --list-hosts \
  --ask-vault-pass
```

List tasks in execution order:

```bash
ansible-playbook -i inventory.ini playbook.yml \
  --list-tasks \
  --ask-vault-pass
```

List available tags:

```bash
ansible-playbook -i inventory.ini playbook.yml \
  --list-tags \
  --ask-vault-pass
```

These commands parse the playbook but do not make configuration changes on the managed server.

## Check mode and diffs

Predict changes without normally applying them:

```bash
ansible-playbook -i inventory.ini playbook.yml \
  --check \
  --ask-vault-pass
```

Also show proposed text-file differences:

```bash
ansible-playbook -i inventory.ini playbook.yml \
  --check --diff \
  --ask-vault-pass
```

Check mode is a simulation, not a transaction or proof that a real run will succeed. Modules vary in check-mode support, registered results may differ, external APIs can change, and a task may explicitly set `check_mode: false`. Diff output can also expose sensitive file content; this project marks secret-bearing template tasks with `no_log: true` to reduce that risk.

## Running the playbook

Run the complete project playbook and prompt for the Vault password:

```bash
ansible-playbook -i inventory.ini playbook.yml --ask-vault-pass
```

Run against one inventory host only:

```bash
ansible-playbook -i inventory.ini playbook.yml \
  --limit oracle-gitlab \
  --ask-vault-pass
```

Ask before running each task:

```bash
ansible-playbook -i inventory.ini playbook.yml \
  --step \
  --ask-vault-pass
```

Start at an exact task name:

```bash
ansible-playbook -i inventory.ini playbook.yml \
  --start-at-task 'Install Docker Engine and build dependencies' \
  --ask-vault-pass
```

`--start-at-task` skips everything before the named task. It can therefore skip required validation, facts created by tasks, package setup, or registered variables. Use it only when you understand those dependencies.

## Tags

When a playbook assigns tags to tasks or roles, run only selected tags:

```bash
ansible-playbook -i inventory.ini playbook.yml \
  --tags docker,gitlab \
  --ask-vault-pass
```

Skip selected tags:

```bash
ansible-playbook -i inventory.ini playbook.yml \
  --skip-tags sonarqube \
  --ask-vault-pass
```

Special tag selections include:

```bash
ansible-playbook -i inventory.ini playbook.yml --tags all
ansible-playbook -i inventory.ini playbook.yml --tags tagged
ansible-playbook -i inventory.ini playbook.yml --tags untagged
```

The current project roles do not yet define tags, so `--tags docker` will not select the Docker role until tags are added to the playbook or its tasks. Always verify with `--list-tags` first.

## Passing variables from the CLI

Override one ordinary value:

```bash
ansible-playbook -i inventory.ini playbook.yml \
  -e 'gitlab_domain=gitlab.example.com' \
  --ask-vault-pass
```

Use JSON when values contain booleans, numbers, arrays, or nested objects:

```bash
ansible-playbook -i inventory.ini playbook.yml \
  -e '{"gitlab_runner_privileged": false, "gitlab_shell_ssh_port": 2222}' \
  --ask-vault-pass
```

Load overrides from a YAML or JSON file:

```bash
ansible-playbook -i inventory.ini playbook.yml \
  -e @local-overrides.yml \
  --ask-vault-pass
```

Extra variables have very high precedence. They are useful for deliberate overrides but can hide a mistake in inventory or role defaults. Do not pass passwords directly with `-e 'password=...'`; process arguments and shell history may expose them.

In this repository, environment-variable lookups happen on the Ansible control node:

```bash
export SONAR_ADMIN_PASSWORD='value-from-a-secure-source'
export SONARQUBE_DATABASE_PASSWORD='value-from-a-secure-source'
export GITLAB_ROOT_PASSWORD='value-from-a-secure-source'
export DOCKERHUB_TOKEN='value-from-a-secure-source'
export APP_DEPLOY_AWS_ACCESS_KEY_ID='value-from-a-secure-source'
export APP_DEPLOY_AWS_SECRET_ACCESS_KEY='value-from-a-secure-source'
ansible-playbook -i inventory.ini playbook.yml --ask-vault-pass
```

These exports set variables for the local Ansible process. They do not automatically create environment variables on the managed server.

## Creating and managing Vault files

Create a new encrypted file:

```bash
ansible-vault create group_vars/all/vault.yml
```

Encrypt an existing plaintext file in place:

```bash
ansible-vault encrypt group_vars/all/vault.yml
```

View an encrypted file without permanently decrypting it:

```bash
ansible-vault view group_vars/all/vault.yml
```

Edit an encrypted file:

```bash
ansible-vault edit group_vars/all/vault.yml
```

For this repository, `edit` is the normal command because `vault.yml` already exists. Add or update values using `vault.yml.example` as the schema.

Change the Vault password without decrypting the file permanently:

```bash
ansible-vault rekey group_vars/all/vault.yml
```

Decrypt a file in place:

```bash
ansible-vault decrypt group_vars/all/vault.yml
```

`decrypt` leaves plaintext on disk. Prefer `view` or `edit`, and do not commit a decrypted secrets file.

Encrypt one variable rather than an entire file:

```bash
ansible-vault encrypt_string \
  --ask-vault-pass \
  --stdin-name 'vault_example_password'
```

The command reads the secret from standard input and prints YAML containing an `!vault` value. Paste that complete YAML value into a variable file.

## Supplying Vault passwords

Prompt interactively:

```bash
ansible-playbook -i inventory.ini playbook.yml --ask-vault-pass
```

Use a protected password file:

```bash
chmod 600 /secure/path/vault-password
ansible-playbook -i inventory.ini playbook.yml \
  --vault-password-file /secure/path/vault-password
```

Never commit the Vault password file. Vault encryption protects encrypted data at rest; after Ansible decrypts a value, tasks still need `no_log: true` and secure destination permissions to prevent disclosure.

Use named Vault identities when environments have different passwords:

```bash
ansible-vault create \
  --vault-id production@prompt \
  --encrypt-vault-id production \
  group_vars/production/vault.yml

ansible-playbook -i inventories/production playbook.yml \
  --vault-id production@prompt
```

Multiple identities can be supplied more than once:

```bash
ansible-playbook -i inventory.ini playbook.yml \
  --vault-id infrastructure@prompt \
  --vault-id applications@/secure/path/app-vault-password
```

## Roles and collections

Create a role skeleton:

```bash
ansible-galaxy role init roles/example_role
```

List installed roles:

```bash
ansible-galaxy role list
```

Install a role:

```bash
ansible-galaxy role install namespace.role_name
```

Install roles defined in a requirements file:

```bash
ansible-galaxy role install -r requirements.yml
```

List installed collections:

```bash
ansible-galaxy collection list
```

Install a collection:

```bash
ansible-galaxy collection install community.general
```

Install pinned collection dependencies:

```bash
ansible-galaxy collection install -r requirements.yml
```

Pin dependency versions in `requirements.yml` for repeatable CI and provisioning. Installing the newest available dependency on every run can change behavior without changing your repository.

## Module and plugin documentation

Show documentation for a module:

```bash
ansible-doc ansible.builtin.apt
ansible-doc ansible.builtin.template
ansible-doc ansible.builtin.uri
```

List available modules:

```bash
ansible-doc --list
```

Show a short module summary:

```bash
ansible-doc --snippet ansible.builtin.service
```

Inspect a plugin of a specific type:

```bash
ansible-doc -t lookup ansible.builtin.env
ansible-doc -t inventory ansible.builtin.ini
```

Use `ansible-doc` before relying on memory for module parameters. It describes the version installed on the control node.

## Ansible configuration

Display only configuration values changed from defaults:

```bash
ansible-config dump --only-changed
```

Display all effective configuration values:

```bash
ansible-config dump
```

Show the active configuration file contents as interpreted by Ansible:

```bash
ansible-config view
```

List every supported configuration setting:

```bash
ansible-config list
```

Generate a commented starting configuration:

```bash
ansible-config init --disabled > ansible.cfg
```

Ansible searches for configuration according to its documented precedence. `ansible --version` reports which configuration file is active. The `ANSIBLE_CONFIG` environment variable can select an explicit file:

```bash
ANSIBLE_CONFIG=/path/to/ansible.cfg ansible --version
```

## Verbosity and troubleshooting

Increase detail by adding `v` characters:

| Option | Typical use |
|---|---|
| `-v` | Task results and basic context |
| `-vv` | More module and connection detail |
| `-vvv` | Detailed SSH and execution diagnosis |
| `-vvvv` | Very detailed connection debugging |

Example:

```bash
ansible-playbook -i inventory.ini playbook.yml \
  --limit oracle-gitlab \
  --ask-vault-pass \
  -vvv
```

High verbosity can print URLs, arguments, headers, paths, or other sensitive context. Capture and share verbose logs carefully.

When troubleshooting, narrow the problem progressively:

```bash
# 1. Does inventory select the expected alias?
ansible oracle-gitlab -i inventory.ini --list-hosts

# 2. Can Ansible connect and execute Python?
ansible oracle-gitlab -i inventory.ini -m ansible.builtin.ping -vvv

# 3. Can privilege escalation work?
ansible oracle-gitlab -i inventory.ini -b -m ansible.builtin.command -a 'id'

# 4. Does the playbook parse with its Vault file?
ansible-playbook -i inventory.ini playbook.yml --syntax-check --ask-vault-pass

# 5. What does Ansible predict it will change?
ansible-playbook -i inventory.ini playbook.yml --check --diff --ask-vault-pass
```

Interpret common failures by layer:

| Symptom | Likely layer |
|---|---|
| `Could not match supplied host pattern` | Inventory alias or group pattern |
| `UNREACHABLE` | DNS, routing, SSH port, key, remote user, or host firewall |
| `Missing sudo password` | Privilege escalation |
| `Decryption failed` | Vault password or Vault identity |
| `Undefined variable` | Variable name, loading, scope, or precedence |
| `couldn't resolve module/action` | Missing collection or incorrect module name |
| Task returns `FAILED` with HTTP 401 | Application authentication or token |
| Task returns a timeout | Network path, service readiness, or retry limits |

## Parallelism, timeouts, and asynchronous work

Set how many hosts Ansible operates on concurrently:

```bash
ansible-playbook -i inventory.ini playbook.yml --forks 10 --ask-vault-pass
```

The value affects host-level concurrency. It does not make tasks within one host execute concurrently.

Set the connection timeout:

```bash
ansible-playbook -i inventory.ini playbook.yml \
  --timeout 30 \
  --ask-vault-pass
```

Run an ad hoc command asynchronously for up to five minutes and poll every ten seconds:

```bash
ansible oracle-gitlab -i inventory.ini \
  -m ansible.builtin.command \
  -a 'long-running-command' \
  -B 300 -P 10
```

Use asynchronous execution only for operations that remain safe if the control connection is interrupted.

## CI usage

A noninteractive pipeline cannot answer `--ask-vault-pass`. Supply the password through a protected secret mechanism. With a GitLab CI file-type variable whose value is a temporary password-file path:

```bash
ansible-playbook -i inventory.ini playbook.yml \
  --syntax-check \
  --vault-password-file "$ANSIBLE_VAULT_PASSWORD_FILE"
```

Protect and mask the CI variable, restrict it to the intended environment, and do not echo its contents. A syntax check still needs the Vault password when the playbook explicitly loads an encrypted variables file.

## Recommended workflow for this repository

Use this sequence after changing a role, variable file, template, inventory, or playbook:

```bash
# Confirm inventory selection.
ansible all -i inventory.ini --list-hosts

# Verify remote connectivity.
ansible gitlab_servers -i inventory.ini -m ansible.builtin.ping

# Parse the entire playbook.
ansible-playbook -i inventory.ini playbook.yml \
  --syntax-check --ask-vault-pass

# Review the expected task order.
ansible-playbook -i inventory.ini playbook.yml \
  --list-tasks --ask-vault-pass

# Preview supported changes.
ansible-playbook -i inventory.ini playbook.yml \
  --check --diff --limit oracle-gitlab --ask-vault-pass

# Apply to the intended host.
ansible-playbook -i inventory.ini playbook.yml \
  --limit oracle-gitlab --ask-vault-pass
```

Review the `--check --diff` output before the real run, but remember that check mode cannot fully predict commands, remote API behavior, service startup, certificate issuance, or container health.

## Quick flag reference

| Flag | Meaning |
|---|---|
| `-i PATH` | Inventory source |
| `-l PATTERN`, `--limit PATTERN` | Restrict selected inventory hosts |
| `-m MODULE` | Module for an ad hoc command |
| `-a ARGUMENTS` | Module arguments |
| `-e VALUES`, `--extra-vars VALUES` | Extra variables |
| `-b`, `--become` | Enable privilege escalation |
| `-K`, `--ask-become-pass` | Prompt for become password |
| `-k`, `--ask-pass` | Prompt for SSH password |
| `-u USER` | Remote connection user |
| `--private-key PATH` | SSH private key |
| `--check` | Predict supported changes |
| `--diff` | Display supported file differences |
| `--syntax-check` | Parse playbook without executing tasks |
| `--list-hosts` | List selected hosts |
| `--list-tasks` | List task execution order |
| `--list-tags` | List available tags |
| `--tags TAGS` | Run tagged work |
| `--skip-tags TAGS` | Exclude tagged work |
| `--start-at-task NAME` | Begin at a named task |
| `--step` | Confirm each task interactively |
| `--ask-vault-pass` | Prompt for one Vault password |
| `--vault-password-file PATH` | Read Vault password from a protected source |
| `--vault-id LABEL@SOURCE` | Supply a named Vault identity |
| `-f NUMBER`, `--forks NUMBER` | Maximum concurrent hosts |
| `-T SECONDS`, `--timeout SECONDS` | Connection timeout |
| `-v` through `-vvvv` | Increase diagnostic verbosity |

## References

- [Official Ansible CLI cheatsheet](https://docs.ansible.com/projects/ansible/latest/command_guide/cheatsheet.html)
- [ansible-playbook CLI reference](https://docs.ansible.com/ansible/latest/cli/ansible-playbook.html)
- [Inventory guide](https://docs.ansible.com/projects/ansible/latest/inventory_guide/intro_inventory.html)
- [Host and group patterns](https://docs.ansible.com/projects/ansible/latest/inventory_guide/intro_patterns.html)
- [Ansible Vault guide](https://docs.ansible.com/projects/ansible/latest/vault_guide/vault.html)
- [Ansible configuration reference](https://docs.ansible.com/projects/ansible/latest/reference_appendices/config.html)
- [ansible-galaxy CLI reference](https://docs.ansible.com/projects/ansible/latest/cli/ansible-galaxy.html)

Continue with [Ansible concepts](ANSIBLE.md) for the execution model behind these commands, or return to the [DevOps foundations index](DEVOPS_FOUNDATIONS.md).
