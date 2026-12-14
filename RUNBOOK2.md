# IdentityIQ 9.0 AWS Runbook

## 1. Environments
- **Dev account (`ENV=dev`)**: Single Free-Tier `m7i-flex.large` VM (2 vCPUs, 8 GiB RAM) in `us-east-2` using existing VPC, subnet, and security group IDs via `terraform_data` and `aws ec2 run-instances`.
- **Dev containers**: `postgres:17-alpine` on named volume `iiq_pgdata`, `cyberark/conjur:latest`, UI Tomcat 10.1 on JDK 21 (port `8080`, scheduler off), and a task Tomcat 10.1 container (no public port, scheduler on).
- **Prod account (`ENV=prod`)**: Set `enable_enterprise_ha = true` for a two-AZ VPC, RDS PostgreSQL 17 primary plus read replica with KMS and Secrets Manager, EFS, sticky-session ALB, and separate UI and task Auto Scaling groups.
- **Shell access**: Attach `AmazonSSMManagedInstanceCore` to the instance profile and connect through Session Manager with port `22` closed.

## 2. S3 Layout and Local Files
- Keep proprietary files in a private S3 bucket under `base/` (`identityiq.war`, `postgresql-42.7.4.jar`), `builds/` (`identityiq-9.0-dev.war`, `identityiq-9.0-prod.war`), and `conjur/` (`policy.yml`, `fetch-secret.py`), alongside `docker-compose.demo.yml`.
- Copy `environments/dev.tfvars.example` and `environments/prod.tfvars.example` to gitignored `.tfvars` files holding each account's IDs.
- Keep Terraform in persistent `~/bin` inside CloudShell and export `PATH="$HOME/bin:$PATH"` each session.

## 3. Daily Commands
- `make validate` checks Terraform syntax with `-backend=false` at zero cost.
- `make plan ENV=dev` or `ENV=prod` previews changes without creating resources.
- `make build-war ENV=dev` or `ENV=prod` checks custom XML with `xmllint`, combines S3 `base/` files with environment tokens, writes `sp.init-custom.xml`, and uploads the WAR to `builds/`.
- `make up ENV=dev` or `ENV=prod` applies Terraform for that account.
- `make stop` pauses the dev VM (`$0.00/hr` compute and IPv4; about `$0.04` per 12-hour night for 30 GB `gp3` EBS); `make start` resumes it in about 45 seconds; `make url` prints the login link; `make down ENV=dev` or `ENV=prod` removes all resources (sweep legacy tag `iiq-90-demo-server` if any old VM remains).

## 4. Conjur Secrets and Checks
- `conjur/policy.yml` enables `conjur/authn-iam/aws-demo`, declares `iiq/db/password`, and authorizes `<account_id>/iiq-90-<env>-ec2-role`.
- `conjur/fetch-secret.py` signs an STS caller-identity request with SigV4, exchanges it for a short-lived Conjur token, and injects `iiq/db/password` into `WEB-INF/classes/iiq.properties` before Tomcat starts.
- In Session Manager, check `/var/log/iiq-bootstrap.log`, `sudo docker ps`, `sudo docker stats --no-stream`, and `sudo docker logs --tail 100 iiq-ui`, then sign in at `http://<PUBLIC_IP>:8080/identityiq` (`spadmin` / `admin`).

## 5. Fixes to Remember
- Run IdentityIQ 9.0 on Tomcat 10.1.40+ or 11.0.6+ with JDK 17 or 21 and PostgreSQL 17 or 18 using `org.hibernate.dialect.PostgreSQLDialect` (Tomcat 9 fails).
- Copy the real `1.1M` `postgresql-42.7.4.jar` (not a `3.8K` HTML page) into `WEB-INF/lib/`.
- Start `iiq-postgres` with `POSTGRES_USER=postgres` on a named volume and load DDL over `docker exec -i iiq-postgres psql -U postgres -d postgres`.
- Point both `dataSource` (`identityiq`) and `dataSourceAccessHistory` (`identityiqah`) in `iiq.properties` to PostgreSQL 17 and load any Access History DDL script.
- Run `import init.xml` and `import init-lcm.xml` (or `import sp.init-custom.xml`) through `WEB-INF/bin/iiq console` before opening the Admin Console, keep `us-east-2` consistent across AMI and bucket, install AWS CLI via `snap`, use real Tab indentation in `Makefile`, and set `git config pull.rebase false` before merging unrelated histories.
