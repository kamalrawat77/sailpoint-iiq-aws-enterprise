# SailPoint IdentityIQ 9.0 on AWS — Repeatable Deployment & Operations Runbook

## 1. Architecture Overview
This project deploys **SailPoint IdentityIQ 9.0** on AWS using Infrastructure as Code (**Terraform**) and containerized microservices (**Docker Compose**), structured to run on a low-spec client device via **AWS CloudShell** while preserving enterprise separation of duties:

* **Compute:** `m7i-flex.large` (2 vCPU, 8 GB RAM) running Ubuntu 24.04 LTS in `us-east-2` (Ohio).
* **Application Tier (Separated UI & Task Nodes):**
  * `iiq-ui`: Apache Tomcat 10.1 + Eclipse Temurin JDK 21 (`-Diiq.scheduler.enabled=false`) exposed on port `8080`.
  * `iiq-task`: Apache Tomcat 10.1 + Eclipse Temurin JDK 21 (`-Diiq.scheduler.enabled=true`) with no exposed web port, dedicated to Quartz background aggregations and refreshes.
* **Database Tier:** PostgreSQL 17 (`postgres:17-alpine`) hosting both the primary `identityiq` database and the `identityiqah` Access History database on a persistent Docker named volume (`iiq_pgdata`).
* **Artifact Staging & IAM:** Private Amazon S3 bucket (`kamal-iiq-artifacts-2026`) accessed via an EC2 IAM Instance Profile (`iiq-90-demo-profile`), with zero-SSH administration via **AWS Systems Manager Session Manager**.

---

## 2. One-Time Prerequisites

### A. S3 Bucket Artifacts (`s3://kamal-iiq-artifacts-2026` in `us-east-2`)
Ensure these three verified files exist in your private S3 bucket:
1. `identityiq.war` — Compiled SailPoint IdentityIQ 9.0 WAR file.
2. `docker-compose.demo.yml` — Multi-container definition for PostgreSQL 17, `iiq-ui`, and `iiq-task`.
3. `postgresql-42.7.4.jar` — PostgreSQL JDBC driver required for Java 21 / PostgreSQL 17.

### B. AWS CloudShell Terraform Setup
CloudShell resets `/usr/bin` across sessions, while `$HOME/bin` persists. Keep Terraform in `~/bin`:
```bash
export PATH="HOME/bin:PATH"
terraform -v
```

---

## 3. Daily Operations Cheat Sheet (`~/sailpoint-iiq-aws`)

| Command | Action | Use Case |
| :--- | :--- | :--- |
| **`make demo-stop`** | Stops the EC2 instance (~30s). Preserves Docker volumes, PostgreSQL data, and IIQ configurations. | **End of daily study session** (~$0.04 overnight EBS storage; $0.00 compute). |
| **`make demo-start`** | Starts the stopped EC2 instance, waits until healthy, and prints the new UI URL. | **Start of next session** (~45s until Tomcat UI responds). |
| **`make demo-url`** | Fetches and prints the current `http://<PUBLIC_IP>:8080/identityiq` login URL. | Checking the active IP address. |
| **`make demo-up`** | Provisions IAM roles and launches a fresh EC2 instance with automated bootstrap (~6 mins). | Building a brand-new environment from scratch. |
| **`make demo-down`** | Destroys all Terraform-managed resources and terminates the EC2 instance. | Complete tear-down ($0.00 compute and storage cost). |

---

## 4. Automated Bootstrap Sequence (`scripts/bootstrap-iiq.sh`)
On a fresh `make demo-up`, EC2 `user_data` executes six automated steps:
1. Installs `docker.io`, `docker-compose-v2`, `unzip`, and `aws-cli` (via `snap`).
2. Downloads `identityiq.war`, `docker-compose.demo.yml`, and `postgresql-42.7.4.jar` from `s3://kamal-iiq-artifacts-2026`.
3. Unpacks `identityiq.war` into `/opt/sailpoint/webapp` and places `postgresql-42.7.4.jar` into `WEB-INF/lib/`.
4. Updates `WEB-INF/classes/iiq.properties` to configure PostgreSQL 17 (`org.hibernate.dialect.PostgreSQLDialect`) for both `dataSource` (`identityiq`) and `dataSourceAccessHistory` (`identityiqah`).
5. Starts `iiq-postgres` as superuser `postgres` and imports `create_identityiq_tables-9.0.postgresql` (plus Access History DDL if separate).
6. Starts `iiq-ui`, runs `iiq console` to import `init.xml` and `init-lcm.xml`, and restarts both `iiq-ui` and `iiq-task`.

---

## 5. Verification & Troubleshooting Commands (via EC2 Session Manager)

* **Monitor initial bootstrap progress:**
  ```bash
  tail -f /var/log/iiq-bootstrap.log
  ```
* **Verify all 3 containers are running:**
  ```bash
  sudo docker ps
  ```
* **Check memory consumption across containers (within 8 GB RAM):**
  ```bash
  sudo docker stats --no-stream
  ```
* **Inspect UI Tomcat startup logs:**
  ```bash
  sudo docker logs --tail 100 iiq-ui
  ```
* **Default Login Credentials:**
  * **URL:** `http://<EC2_PUBLIC_IP>:8080/identityiq`
  * **Username:** `spadmin`
  * **Password:** `admin`

---

## 6. Key Lessons Learned (Sandbox & IIQ 9.0 Nuances)
1. **Tomcat 10.1+ & JDK 21 Required:** IdentityIQ 9.0 uses Jakarta EE (`jakarta.servlet.*`) and requires Tomcat 10.1.40+ or 11.0.6+ (Tomcat 9.0 fails to deploy).
2. **PostgreSQL JDBC Driver Not Bundled:** `postgresql-42.7.4.jar` must be copied into `WEB-INF/lib/` before Tomcat starts.
3. **Access History Datasource (`identityiqah`):** IIQ 9.0 validates `dataSourceAccessHistory` at startup; both main and Access History datasources must point to PostgreSQL 17.
4. **Initial XML Object Import:** After DDL table creation, `import init.xml` and `import init-lcm.xml` must run via `WEB-INF/bin/iiq console` before `spadmin` or the Administrator Console can load.
5. **AWS Free Tier / Sandbox Guardrails:** When organization SCPs restrict `ec2:CreateVpc`, `ec2:DescribeImages`, or `cloudformation:CreateStack`, invoking `aws ec2 run-instances` via Terraform `terraform_data` inside the pre-existing Default VPC with a Free-Tier-eligible `m7i-flex.large` instance provides full single-command lifecycle control.
