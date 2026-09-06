# GitLab + GitLab Runner + SonarQube + PostgreSQL Architecture

This project deploys a single local GitLab environment that coordinates source control, CI/CD automation, code quality checks, and containerized builds. The infrastructure is intentionally simple but follows the same design principles used in real production DevOps environments: one control plane (GitLab), one execution layer (GitLab Runner), and supporting services (PostgreSQL + SonarQube).

## 1. High-level architecture

```text
+--------------------------------------------------------------+
|                        Developer / Team                       |
|   Push code, open merge requests, review changes, approve MRs |
+-------------------------^------------------------------------+
                          |
                          v
+--------------------------------------------------------------+
|                         GitLab CE                             |
|  - Source code repository                                     |
|  - Merge requests / code review                               |
|  - CI/CD pipeline configuration                               |
|  - Runner registration and job orchestration                  |
|  - Project and authentication settings                       |
+-------------------------^------------------------------------+
                          |
                          | triggers pipelines
                          v
+--------------------------------------------------------------+
|                    GitLab Runner (Docker executor)             |
|  - Receives jobs from GitLab                                  |
|  - Uses Docker to run build/test/scan jobs                   |
|  - Pulls base images like python, docker, sonar-scanner       |
|  - Executes scripts defined in .gitlab-ci.yml                 |
+-------------------------^------------------------------------+
                          |
          +---------------+--------------------+
          |                                    |
          v                                    v
+-------------------------+         +------------------------------+
|   Dockerized CI jobs     |         |     SonarQube service        |
|   - ansible validation    |         |  - code quality analysis     |
|   - docker build          |         |  - security scanning         |
|   - python compilecheck   |         |  - quality gate checks      |
|   - packaging tasks       |         |                              |
+-------------------------+         +------------------------------+
                                              |
                                              v
+--------------------------------------------------------------+
|                    PostgreSQL database                         |
|  - stores SonarQube metadata                                  |
|  - stores project analysis results and scan history           |
+--------------------------------------------------------------+
```

## 2. How GitLab works in this setup

GitLab is the central platform for the project. It is installed on the same VM as the other tools, which keeps the environment easy to manage for local testing and training.

GitLab is responsible for:

- Hosting repositories and access control
- Handling merge requests and code review workflows
- Storing CI/CD configuration through `.gitlab-ci.yml`
- Managing runners that execute pipeline jobs
- Serving as the central hub for team collaboration

In this project, GitLab is configured with:

- an external URL pointing to the local VM
- authentication enabled for the root/admin user
- project-level defaults for issues, merge requests, jobs, and repository features
- runner registration enabled for job execution

## 3. How the GitLab Runner works

GitLab Runner is the execution engine of CI/CD. It connects to the GitLab instance using the registration token and starts listening for jobs assigned by GitLab.

The runner is configured as a Docker executor, which means:

- jobs are executed inside containers
- each pipeline step can use isolated tooling
- Docker images such as `python:3.12-slim`, `docker:24.0.7`, and `sonarsource/sonar-scanner-cli` can be used
- the environment is reproducible and consistent across runs

### Runner execution flow

1. A developer pushes code or opens a merge request in GitLab.
2. GitLab detects the pipeline configuration in `.gitlab-ci.yml`.
3. GitLab assigns jobs to available runners.
4. The runner receives the job request.
5. The runner starts a container for that job.
6. The job executes commands such as:
   - `ansible-playbook --syntax-check`
   - `docker build`
   - `python -m compileall .`
   - `sonar-scanner`
7. Results are sent back to GitLab.
8. GitLab displays the job output, success/failure state, and artifacts.

This makes the runner the bridge between GitLab and the actual CI execution environment.

## 4. How Docker is used in the runner

Docker is installed directly on the GitLab VM because the runner needs it to build and run containerized jobs.

The runner uses Docker in two main ways:

- as the execution runtime for the CI jobs
- as the environment that allows project artifacts to be built using Dockerfiles

This is especially useful for the build stage, where the project is packaged into a container image. It also makes the environment close to real-world DevOps workflows, where applications are usually built and deployed as containers.

## 5. How SonarQube works in the architecture

SonarQube is a static analysis service used to inspect the codebase for:

- bugs
- code smells
- vulnerabilities
- maintainability issues
- duplicated code and quality problems

In this project, SonarQube runs as a containerized service and is connected to a PostgreSQL database. It receives code from the GitLab pipeline and stores results in the database.

### SonarQube lifecycle

1. The GitLab pipeline reaches the `scan` stage.
2. The runner starts the SonarQube scanner container.
3. The scanner analyzes the repository source code.
4. SonarQube connects to its PostgreSQL database to store analysis metadata.
5. The results are displayed in the SonarQube UI and can be used as a quality gate.

This gives the team a quality check before they proceed with image build and deployment steps.

## 6. How PostgreSQL fits into the design

PostgreSQL is used as the backend database for SonarQube.

It stores:

- project metadata
- analysis history
- issue tracking data
- quality metrics
- scan results and reports

Without PostgreSQL, SonarQube would not have a persistent storage layer. The database is essential because SonarQube is not just a CLI tool; it is a service that keeps historical information and project quality data over time.

## 7. Communication flow between services

The architecture works as a chain:

- Developers push changes to GitLab
- GitLab starts CI jobs through the runner
- The runner uses Docker to execute the steps
- The pipeline performs validation and builds
- The scan stage sends code to SonarQube
- SonarQube stores results in PostgreSQL
- If the pipeline passes, the project can move to package and deploy stages

This creates a clean and repeatable pipeline:

```text
GitLab repository
        |
        v
GitLab CI/CD
        |
        v
GitLab Runner (Docker executor)
        |
        +--> build/test/validate jobs
        |
        +--> SonarQube scan
        |
        +--> Docker image build
        |
        +--> deployment stage
```

## 8. Why this architecture is useful

This model is useful because it mirrors real-world DevOps environments:

- GitLab centralizes collaboration and automation
- GitLab Runner provides the execution layer
- Docker isolates build and test jobs
- SonarQube adds quality and security inspection
- PostgreSQL persists SonarQube data reliably

It keeps the environment modular, easy to debug, and aligned with modern CI/CD best practices.

## 9. Practical summary

In one sentence:

GitLab receives the code, the GitLab Runner executes the pipeline jobs in Docker, SonarQube analyzes the code quality and security posture, and PostgreSQL stores the SonarQube data so the full workflow can run as an automated DevOps pipeline.
