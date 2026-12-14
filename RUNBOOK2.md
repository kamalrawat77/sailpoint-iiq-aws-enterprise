SailPoint IdentityIQ 9.0 on AWS — Repeatable Operations & Troubleshooting Runbook


1. Architecture Summary

This repository deploys SailPoint IdentityIQ 9.0 across two isolated AWS accounts using parameterized Terraform (environments/dev.tfvars and environments/prod.tfvars), separated UI and Task runtimes, PostgreSQL 17, CyberArk Conjur (authn-iam), and an SSB-style overlay (ssb/):
• Account A (ENV=dev — Free Tier / Sandbox):
	• Single m7i-flex.large instance (2 vCPU, 8 GiB RAM) in us-east-2 launched inside pre-existing VPC, subnet, and security group IDs via terraform_data + aws ec2 run-instances.
	• Docker Compose stack with iiq-postgres (postgres:17-alpine using named volume iiq_pgdata), iiq-conjur (cyberark/conjur:latest), iiq-ui (tomcat:10.1-jdk21-temurin, -Diiq.scheduler.enabled=false on port 8080), and iiq-task (tomcat:10.1-jdk21-temurin, -Diiq.scheduler.enabled=true, no exposed web port).
• Account B (ENV=prod — Pay-As-You-Go, enable_enterprise_ha = true):
	• Modular Multi-AZ 3-tier VPC (modules/network), Multi-AZ RDS PostgreSQL 17 primary + read replica with KMS encryption and AWS Secrets Manager (modules/database), shared EFS, ALB with duration-based sticky sessions, and separate UI and Task Auto Scaling Groups (modules/compute).
• Zero-SSH Administration: EC2 IAM Instance Profile attaches AmazonSSMManagedInstanceCore for audited browser/CLI access via AWS Systems Manager Session Manager without opening port 22.

2. Prerequisites & Staging Layout


A. Private Amazon S3 Bucket Structure

Keep proprietary binaries and compiled environment builds in your private S3 bucket (never committed to Git):
text
s3://<your-artifacts-bucket>/
├── base/
│   ├── identityiq.war              # Base SailPoint IdentityIQ 9.0 WAR
│   └── postgresql-42.7.4.jar       # PostgreSQL JDBC driver for JDK 21 / PostgreSQL 17
├── builds/
│   ├── identityiq-9.0-dev.war      # Output of `make build-war ENV=dev`
│   └── identityiq-9.0-prod.war     # Output of `make build-war ENV=prod`
├── conjur/
│   ├── policy.yml                  # Declarative Conjur authn-iam & variable policy
│   └── fetch-secret.py             # Keyless AWS STS SigV4 -> Conjur secret retriever
└── docker-compose.demo.yml
Use code with caution.

B. Local Environment Files (Gitignored)

Copy the tracked templates and fill in account-specific IDs locally (*.tfvars is excluded by .gitignore):
bash
cp environments/dev.tfvars.example environments/dev.tfvars
cp environments/prod.tfvars.example environments/prod.tfvars
Use code with caution.

C. AWS CloudShell Terraform Persistence

CloudShell resets /usr/bin between sessions while $HOME/bin persists. Keep Terraform in ~/bin:
bash
export PATH="$HOME/bin:$PATH"
terraform -v
Use code with caution.

3. Command Reference (Makefile)

The legacy demo-up and demo-down targets were replaced by parameterized targets defaulting to ENV=dev:

Command	Purpose	Cost / Impact
make validate
	Runs terraform init -backend=false && terraform validate across root and enterprise modules.	$0.00 (syntax check only).
make plan ENV=dev or ENV=prod
	Previews Terraform changes for the selected account profile.	$0.00 (read-only plan).
make build-war ENV=dev or ENV=prod
	Validates ssb/config/custom/*.xml with xmllint, merges S3 base/ binaries + environment tokens, generates sp.init-custom.xml, and uploads builds/identityiq-9.0-<ENV>.war to S3.	S3 storage only (pennies/month).
make up ENV=dev or ENV=prod
	Provisions IAM role/instance profile and deploys the target environment.	dev: Free-Tier-eligible m7i-flex.large; prod: Multi-AZ stack.
make stop
	Stops the running dev EC2 instance while preserving Docker named volume iiq_pgdata and IIQ state.	$0.00/hr compute & IPv4; ~$0.04 per 12h night for 30 GB gp3 EBS.
make start
	Starts the stopped dev EC2 instance, waits for instance-running, and prints the new URL.	Containers auto-restart in ~45s.
make url
	Prints http://<PUBLIC_IP>:8080/identityiq for the active instance.	Read-only lookup.
make down ENV=dev or ENV=prod
	Destroys Terraform-managed resources and terminates instances tagged iiq-90-<ENV>-server.	Drops compute and EBS billing to $0.00.


Fallback Cleanup Sweep (Pre-Refactor Instances)

If an instance was launched earlier under the legacy tag iiq-90-demo-server, sweep and verify zero active instances remain:
bash
OLD_IDS=$(aws ec2 describe-instances \
  --region us-east-2 \
  --filters "Name=tag:Name,Values=iiq-90-demo-server,iiq-90-dev-server" \
            "Name=instance-state-name,Values=pending,running,stopping,stopped" \
  --query "Reservations[*].Instances[*].InstanceId" \
  --output text)

if [ -n "$OLD_IDS" ]; then
  aws ec2 terminate-instances --region us-east-2 --instance-ids $OLD_IDS
fi

aws ec2 describe-instances \
  --region us-east-2 \
  --filters "Name=instance-state-name,Values=pending,running,stopping,stopped" \
  --query "Reservations[*].Instances[*].[InstanceId,State.Name]" \
  --output table
Use code with caution.

4. Keyless Secrets Flow (CyberArk Conjur authn-iam)

1. conjur/policy.yml enables conjur/authn-iam/aws-demo, declares variable iiq/db/password, and registers the EC2 IAM role host (<aws_account_id>/iiq-90-<env>-ec2-role) as a permitted member.
2. conjur/fetch-secret.py signs an AWS STS GetCallerIdentity request with SigV4 using the EC2 IAM Instance Profile (boto3), posts the signed headers to /authn-iam/aws-demo/<account>/<host>/authenticate, and reads iiq/db/password with the returned short-lived token.
3. scripts/bootstrap-iiq.sh writes the fetched password into WEB-INF/classes/iiq.properties before starting iiq-ui and iiq-task.

5. Verification Commands (AWS Systems Manager Session Manager)

Connect to the instance via EC2 Console -> Instances -> Connect -> Session Manager:
bash
# Watch initial bootstrap log
tail -f /var/log/iiq-bootstrap.log

# Confirm all containers are running
sudo docker ps

# Check memory footprint within 8 GiB RAM
sudo docker stats --no-stream

# Inspect UI Tomcat startup and errors
sudo docker logs --tail 100 iiq-ui
Use code with caution.
Default login after init.xml and init-lcm.xml import completes:
• URL: http://<EC2_PUBLIC_IP>:8080/identityiq
• Username: spadmin
• Password: admin

6. Verified Troubleshooting & Platform Lessons

1. IdentityIQ 9.0 Supported Stack: IIQ 9.0 targets Jakarta EE and requires Apache Tomcat 10.1.40+ or 11.0.6+, JDK 17 or 21 (tomcat:10.1-jdk21-temurin), and PostgreSQL 17 or 18 (postgres:17-alpine) with org.hibernate.dialect.PostgreSQLDialect. Tomcat 9.0 fails to deploy.
2. Missing PostgreSQL JDBC Driver (ClassNotFoundException: org.postgresql.Driver): identityiq.war does not bundle the PostgreSQL driver, and Ubuntu's default apt repos did not locate libpostgresql-java. Stage the verified 1.1M postgresql-42.7.4.jar (not a 3.8K HTML redirect) in S3 and copy it into WEB-INF/lib/.
3. PostgreSQL Superuser & Volume Permissions: create_identityiq_tables-9.0.postgresql connects as role postgres. Initialize iiq-postgres with POSTGRES_USER=postgres on a Docker named volume (iiq_pgdata:/var/lib/postgresql/data) rather than a host bind mount, and run DDL via docker exec -i iiq-postgres psql -U postgres -d postgres < <ddl-file>.
4. Access History Datasource (identityiqah): IIQ 9.0 checks dataSourceAccessHistory at startup and defaults to MySQL (jdbc:mysql://localhost/identityiqah). Configure both dataSource (identityiq) and dataSourceAccessHistory (identityiqah) for PostgreSQL 17 in iiq.properties and load any separate Access History DDL script.
5. NullPointerException on webResourceConf in Admin Console: Schema DDL alone creates empty tables. Run import init.xml and import init-lcm.xml (or import sp.init-custom.xml for SSB builds) via WEB-INF/bin/iiq console, then restart iiq-ui and iiq-task.
6. AWS Sandbox & Free Tier Guardrails:
	• Keep aws_region (us-east-2) aligned across console, S3 bucket, subnet, security group, and AMI (InvalidAMIID.NotFound occurs on cross-region AMI IDs).
	• Query aws ec2 describe-instance-types --filters "Name=free-tier-eligible,Values=true" when t3a.large is rejected; m7i-flex.large provides 2 vCPUs and 8,192 MiB RAM on Free Tier in us-east-2.
	• When organization SCPs explicitly deny ec2:CreateVpc, ec2:CreateSecurityGroup, ec2:DescribeImages, ec2:DescribeSubnets, ec2:CreateLaunchTemplate, ssm:GetParameter, secretsmanager:CreateSecret, or cloudformation:CreateStack, pass pre-existing network/AMI IDs in dev.tfvars and invoke aws ec2 run-instances via terraform_data.
	• Install AWS CLI on Ubuntu hosts with snap install aws-cli --classic, install Terraform in CloudShell via the HashiCorp Amazon Linux RPM repo copied to ~/bin, and ensure Makefile recipe lines start with real Tab (\t) characters.
	• When syncing a new GitHub repo that already has commits, run git config pull.rebase false before git pull origin main --allow-unrelated-histories --no-edit.
