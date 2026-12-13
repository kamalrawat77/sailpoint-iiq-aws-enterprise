# Enterprise SailPoint IdentityIQ 9.0 Architecture on AWS

A cloud-native, Infrastructure-as-Code (IaC) implementation of **SailPoint IdentityIQ 9.0** on AWS, engineered to bridge on-premises Identity Governance and Administration (IGA) patterns with automated cloud provisioning, role-based workload isolation, and FinOps cost controls.

---

## Architecture Overview

This solution implements a decoupled **UI vs. Task** Tomcat 10.1 topology backed by **PostgreSQL 17**, automated bootstrap via **Amazon S3**, least-privilege **AWS IAM** instance profiles, and zero-SSH administration through **AWS Systems Manager Session Manager**.

```text
                           [ IGA Administrator / User ]
                                        │
                          (HTTPS / Port 8080 Restricted)
                                        │
┌───────────────────────────────────────▼───────────────────────────────────────┐
│ AWS Cloud (us-east-2)                                                         │
│                                                                               │
│  ┌─────────────────────────────────────────────────────────────────────────┐  │
│  │ Amazon EC2 (m7i-flex.large — 2 vCPU, 8 GB RAM) + IAM Instance Profile   │  │
│  │                                                                         │  │
│  │  ┌──────────────────────────────┐   ┌────────────────────────────────┐  │  │
│  │  │ iiq-ui (Tomcat 10.1 / JDK 21)│   │ iiq-task (Tomcat 10.1 / JDK 21)│  │  │
│  │  │ - Quartz Scheduler Disabled  │   │ - Dedicated Quartz Scheduler   │  │  │
│  │  │ - Handles UI & Approvals     │   │ - Aggregations & Refreshes     │  │  │
│  │  └──────────────┬───────────────┘   └───────────────┬────────────────┘  │  │
│  │                 └─────────────────┬─────────────────┘                   │  │
│  │                                   ▼                                     │  │
│  │  ┌───────────────────────────────────────────────────────────────────┐  │  │
│  │  │ iiq-postgres (PostgreSQL 17 Alpine — Named Docker Volume)         │  │  │
│  │  │ - Primary IGA Schema (`identityiq`)                               │  │  │
│  │  │ - Access History Schema (`identityiqah`)                          │  │  │
│  │  └───────────────────────────────────────────────────────────────────┘  │  │
│  └───────────────────────────────────┬─────────────────────────────────────┘  │
│                                      │ (IAM Role Pull at Boot)                │
│         ┌────────────────────────────┼────────────────────────────┐           │
│         ▼                            ▼                            ▼           │
│  ┌─────────────┐            ┌─────────────────┐          ┌─────────────────┐  │
│  │  Amazon S3  │            │ AWS SSM Session │          │ AWS IAM Targets │  │
│  │ (Artifacts) │            │ Manager (No SSH)│          │ (Governance)    │  │
│  └─────────────┘            └─────────────────┘          └─────────────────┘  │
└───────────────────────────────────────────────────────────────────────────────┘
```

### Target Production Scale-Out Topology
For enterprise production deployments, the modular Terraform design scales horizontally into a **Multi-AZ, three-tier AWS footprint**:
* **Ingress & Edge Security:** Route 53 + AWS WAF + Application Load Balancer (ALB) with duration-based sticky sessions and ACM TLS termination.
* **Compute Auto Scaling:** Separate **UI Auto Scaling Group** and **Task Auto Scaling Group** across private subnets, baked via Packer Golden AMIs.
* **Managed Database Tier:** Multi-AZ **Amazon RDS for PostgreSQL 17** (or Aurora PostgreSQL) with provisioned IOPS and Read Replicas for reporting offload.
* **Secrets & Hybrid Connectivity:** Dynamic credential injection via **AWS Secrets Manager** and **AWS Transit Gateway / Site-to-Site VPN** for on-premises Active Directory and ERP integration.

---

## Key Engineering Highlights

* **Workload Isolation (UI vs. Task Nodes):** Separates interactive user traffic (`iiq-ui` with `-Diiq.scheduler.enabled=false`) from heavy background aggregations and identity refresh tasks (`iiq-task` with `-Diiq.scheduler.enabled=true`), preventing batch jobs from degrading UI latency.
* **Zero-Touch Automated Bootstrap (`scripts/bootstrap-iiq.sh`):** Automatically pulls `identityiq.war`, `docker-compose.demo.yml`, and `postgresql-42.7.4.jar` from S3, configures `iiq.properties` for both primary and Access History (`identityiqah`) PostgreSQL 17 datasources, executes DDL scripts, and imports `init.xml` and `init-lcm.xml` via `iiq console`.
* **Zero-SSH Security Posture:** Eliminates open port `22` and static SSH keys by attaching `AmazonSSMManagedInstanceCore` to the EC2 IAM Instance Profile for audited browser/CLI access via **AWS Systems Manager Session Manager**.
* **FinOps & Single-Command Lifecycle (`Makefile`):** Supports instant daily pause/resume (`make demo-stop` / `make demo-start` at **~\$0.04/night** for EBS storage) and complete teardown (`make demo-down` at **\$0.00** ongoing compute/storage cost).
* **Thin-Client Cloud Workflow:** Designed to be authored in **GitHub Codespaces** and deployed via **AWS CloudShell**, requiring zero local compute overhead.

---

## Repository Structure

```text
sailpoint-iiq-aws-enterprise/
├── Makefile                        # Single-command lifecycle targets (up, down, start, stop, url)
├── RUNBOOK.md                      # Step-by-step operational & troubleshooting guide
├── main.tf                         # Core IAM, SSM, and EC2 provisioning logic
├── variables.tf                    # Parameterized region, S3 bucket, CIDR, and DB settings
├── outputs.tf                      # Connection endpoints and verification instructions
├── environments/
│   └── demo.tfvars.example         # Template configuration for personal lab deployment
└── scripts/
    └── bootstrap-iiq.sh            # End-to-end automated IIQ 9.0 + PostgreSQL 17 setup script
```

---

## Quick Start

### 1. Prerequisites
* An AWS account (`us-east-2`) with a private S3 bucket containing:
  * `identityiq.war` (SailPoint IdentityIQ 9.0)
  * `docker-compose.demo.yml`
  * `postgresql-42.7.4.jar`
* **Terraform >= 1.5.0** and **AWS CLI v2** (pre-installed in AWS CloudShell).

### 2. Configure & Deploy
```bash
cp environments/demo.tfvars.example environments/demo.tfvars
# Update environments/demo.tfvars with your public IP CIDR and S3 bucket name

make demo-up
```

### 3. Daily Operations
* **Pause at end of session (~$0.04 overnight EBS cost):** `make demo-stop`
* **Resume next session (~45s startup):** `make demo-start`
* **Retrieve active login URL:** `make demo-url`
* **Full teardown ($0.00 ongoing cost):** `make demo-down`

*(See [`RUNBOOK.md`](./RUNBOOK.md) for detailed verification steps, container memory tuning, and IdentityIQ 9.0 PostgreSQL 17 configuration notes.)*
