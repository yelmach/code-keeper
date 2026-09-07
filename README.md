# Code Keeper

Code Keeper is a learning-oriented DevOps platform built around three Python
services, a self-hosted GitLab control plane, and an AWS runtime. This root
repository coordinates four independent Git repositories as submodules and
contains the Ansible automation, local integration topology, and shared
documentation.

## Implemented architecture

```mermaid
flowchart LR
    Developer[Developer]

    subgraph Host[Ubuntu DevOps host]
        Nginx[GitLab bundled NGINX\nHTTPS :443]
        GitLab[GitLab CE]
        Runner[GitLab Runner\nDocker executor]
        Sonar[SonarQube\n127.0.0.1:9000]
        SonarDB[(PostgreSQL)]
        Docker[Docker Engine]

        Nginx -->|gitlab domain| GitLab
        Sonar --> SonarDB
        Runner --> Docker
        Runner --> GitLab
        Runner --> Sonar
    end

    subgraph AWS[AWS application runtime]
        APIGW[API Gateway HTTP API\nmanaged HTTPS endpoint]
        Cognito[Cognito JWT authorizer]
        Link[VPC Link]
        ALB[Private ALB\nHTTP inside VPC]
        Gateway[Gateway service]
        Inventory[Inventory service]
        Rabbit[RabbitMQ]
        Billing[Billing service]
        InventoryDB[(Inventory PostgreSQL)]
        BillingDB[(Billing PostgreSQL)]

        APIGW --> Cognito
        APIGW --> Link --> ALB --> Gateway
        Gateway --> Inventory --> InventoryDB
        Gateway --> Rabbit --> Billing --> BillingDB
    end

    Developer -->|HTTPS| Nginx
    Developer -->|HTTPS| APIGW
    GitLab -. future pipelines .-> Runner
    Runner -. future deployment jobs .-> AWS
```

The Ansible playbook configures one Ubuntu host with Docker, GitLab CE,
SonarQube, PostgreSQL, and an instance Runner. GitLab's bundled NGINX terminates
TLS for the GitLab domain. SonarQube listens only on `127.0.0.1:9000` and joins
the `code-keeper-ci` Docker network. Runner job containers join the same network
and reach SonarQube as `http://sonarqube:9000`; SonarQube has no public endpoint.

The AWS application entry point is already HTTPS: API Gateway supplies the
public `execute-api` TLS endpoint. API Gateway reaches the private Application
Load Balancer through a VPC Link. HTTP on that private hop stays inside the VPC;
the ALB is not internet-facing.

## Repositories

| Repository | Purpose |
|---|---|
| [code-keeper](https://github.com/Hamza-El-Azzouzi/code-keeper) | Root orchestration, Ansible, shared tests, and documentation |
| [api-gateway-app](https://github.com/hamza-el-azzouzi/api-gateway-app) | Public gateway and RabbitMQ publisher |
| [inventory-app](https://github.com/hamza-el-azzouzi/inventory-app) | Inventory HTTP API and PostgreSQL persistence |
| [billing-app](https://github.com/hamza-el-azzouzi/billing-app) | RabbitMQ consumer and billing persistence |
| [cloud-infrastructure](https://github.com/hamza-el-azzouzi/cloud-infrastructure) | Modular AWS Terraform configuration |

Clone the root repository with all submodules:

```bash
git clone --recurse-submodules \
  https://github.com/Hamza-El-Azzouzi/code-keeper.git
cd code-keeper
```

For an existing clone:

```bash
git submodule update --init --recursive
```

## Prerequisites

The Ansible control machine needs Ansible Core and SSH. The managed machine is
expected to run Ubuntu and needs enough CPU, RAM, and disk for GitLab and
SonarQube. Local application validation needs Python 3.12, Docker Engine, and
Docker Compose. AWS deployment needs Terraform and AWS credentials with access
to the resources declared under `cloud-infrastructure/`.

Before the Ansible deployment, create a public DNS `A` or `AAAA` record for the
GitLab hostname and point it to the Ubuntu host. Allow inbound TCP 80 and 443 in
the cloud firewall or security list. Restrict TCP 22 to the administrator's
source network. SonarQube does not need a DNS record or an inbound port.

The inventory uses the SSH alias `oracle-gitlab`. A local `~/.ssh/config` entry
can hold connection details outside the repository:

```sshconfig
Host oracle-gitlab
  HostName 203.0.113.10
  User ubuntu
  IdentityFile ~/.ssh/id_ed25519
```

## Configure Ansible

Create local variable files from the tracked examples:

```bash
cd ansible
cp group_vars/all/vars.yml.example group_vars/all/vars.yml
cp group_vars/all/vault.yml.example group_vars/all/vault.yml
```

Edit `vars.yml` and set at least:

- `gitlab_domain`, such as `gitlab.example.com`.
- a real Let's Encrypt contact email.
- the expected GitLab project names and Runner settings.

Edit `vault.yml` with the GitLab root password, SonarQube database password,
SonarQube administration credential, and Docker Hub token. Then encrypt it:

```bash
ansible-vault encrypt group_vars/all/vault.yml
```

The real `vars.yml` and `vault.yml` files are ignored by Git. Secrets can also
come from the environment variables documented in the example files. Do not
place credentials in `inventory.ini`, role defaults, or templates.

## Deploy the DevOps host

Inspect the playbook before changing the host:

```bash
ansible-playbook -i inventory.ini playbook.yml \
  --syntax-check --ask-vault-pass

ansible-playbook -i inventory.ini playbook.yml \
  --check --diff --ask-vault-pass
```

Run the complete deployment:

```bash
ansible-playbook -i inventory.ini playbook.yml --ask-vault-pass
```

The roles run in this order:

| Role | Responsibility |
|---|---|
| `common` | Base Ubuntu packages and kernel settings |
| `firewall` | Persistent host rules for TCP 80 and 443 |
| `docker` | Docker repository, packages, and service |
| `sonarqube` | Internal SonarQube and PostgreSQL Compose stack, CI token |
| `gitlab` | GitLab CE, HTTPS, and one-time automation credential setup |
| `gitlab_projects` | Docker Hub and SonarQube project variables |
| `gitlab_runner` | One-time Runner creation and Docker-executor registration |

GitLab and SonarQube automation tokens are created once and stored in root-only
files under `/etc/code-keeper/`. Later playbook runs reuse them. The project
role supplies `SONAR_TOKEN` and the internal `SONAR_HOST_URL` to existing GitLab
projects. Runner registration is skipped when
`/etc/gitlab-runner/config.toml` already exists. The default Docker executor
runs job containers without privileged mode.

Setting `gitlab_runner_privileged=true` restores privileged job containers,
but it should be used only for jobs whose build strategy requires that level of
host access.

## Deploy the AWS runtime

The Terraform module creates networking, ECS capacity and services, private
service discovery, PostgreSQL and RabbitMQ workloads, an internal ALB, Cognito,
an API Gateway HTTP API, CloudWatch logs, and autoscaling resources.

Create the S3 state bucket named in `cloud-infrastructure/backend.tf` or supply
equivalent backend settings, then configure the deployment:

```bash
cd cloud-infrastructure
cp terraform.tfvars.example terraform.tfvars
terraform init
terraform fmt -check -recursive
terraform validate
terraform plan
```

Review the plan before applying it:

```bash
terraform apply
terraform output -raw api_gateway_url
```

`api_gateway_url` is the public HTTPS application URL. The committed Terraform
currently models one environment. Independent staging and production state and
promotion pipelines remain future work.

## Validate the implementation

Validate the control plane from a trusted client:

```bash
curl --fail --show-error --head https://gitlab.example.com
```

Validate host services over SSH:

```bash
sudo gitlab-ctl status
sudo systemctl status docker gitlab-runner --no-pager
sudo docker compose -f /opt/code-keeper/docker-compose.yml ps
curl --fail http://127.0.0.1:9000/api/system/status
sudo gitlab-runner verify
```

Run a second complete Ansible deployment to check convergence. Stable services,
configuration files, tokens, and Runner registration should report `ok`; only
real drift should report `changed`.

For local application tests, create one virtual environment per submodule and
run the disposable integration topology:

```bash
for service in api-gateway-app inventory-app billing-app; do
  python3 -m venv "$service/.venv"
  "$service/.venv/bin/python" -m pip install -r "$service/requirements-dev.txt" || break
  (cd "$service" && .venv/bin/python -m pytest -q) || break
done

docker compose -f compose.test.yaml up -d --build --wait --wait-timeout 120

for service in api-gateway-app inventory-app billing-app; do
  (cd "$service" && .venv/bin/python -m pytest -q -m integration) || break
done

docker compose -f compose.test.yaml down -v
```

See [the test guide](docs/testing.md) for service-specific details.

## Current delivery status

The repository contains working application code, test suites, container
definitions, Ansible roles, and modular Terraform. CI/CD pipeline files,
separate staging and production state, deployment promotion, and rollback jobs
are not implemented yet. The [project checklist](docs/PROJECT_CHECKLIST.md)
tracks these remaining items without treating planned work as complete.

## Documentation

- [Architecture](docs/ARCHITECTURE.md)
- [Project checklist](docs/PROJECT_CHECKLIST.md)
- [Ansible command reference](docs/ANSIBLE_CLI.md)
- [DevOps foundations learning path](docs/DEVOPS_FOUNDATIONS.md)
- [Ansible concepts](docs/ANSIBLE.md)
- [Docker concepts](docs/DOCKER.md)
- [Networking concepts](docs/NETWORKING.md)
- [HTTPS concepts](docs/HTTPS.md)
- [GitLab Runner concepts](docs/GITLAB_RUNNER.md)

Primary implementation references:

- [GitLab user API: create a runner](https://docs.gitlab.com/api/users/#create-a-runner-linked-to-a-user)
- [GitLab Runner authentication-token registration](https://docs.gitlab.com/runner/register/#register-with-a-runner-authentication-token)
- [GitLab Runner Docker networking](https://docs.gitlab.com/runner/executors/docker/#network-configurations)
- [AWS API Gateway HTTP API endpoints](https://docs.aws.amazon.com/apigatewayv2/latest/api-reference/apis.html)
