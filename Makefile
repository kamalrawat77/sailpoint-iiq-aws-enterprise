ENV ?= dev
REGION ?= us-east-2
BUCKET ?= kamal-iiq-artifacts-2026

.PHONY: up down stop start url validate plan build-war

validate:
	export PATH="$$HOME/bin:$$PATH" && terraform init -backend=false && terraform validate

plan:
	export PATH="$$HOME/bin:$$PATH" && terraform init && terraform plan -var-file="environments/$(ENV).tfvars"

up:
	export PATH="$$HOME/bin:$$PATH" && terraform init && terraform apply -var-file="environments/$(ENV).tfvars" -auto-approve

down:
	export PATH="$$HOME/bin:$$PATH" && terraform destroy -var-file="environments/$(ENV).tfvars" -auto-approve
	@INSTANCE_IDS=$$(aws ec2 describe-instances --region $(REGION) --filters "Name=tag:Name,Values=iiq-90-$(ENV)-server" "Name=instance-state-name,Values=pending,running,stopping,stopped" --query "Reservations[*].Instances[*].InstanceId" --output text); if [ -n "$$INSTANCE_IDS" ]; then aws ec2 terminate-instances --region $(REGION) --instance-ids $$INSTANCE_IDS; fi

stop:
	@INSTANCE_ID=$$(cat .iiq_instance_id); echo "Stopping EC2 instance $$INSTANCE_ID..."; aws ec2 stop-instances --region $(REGION) --instance-ids "$$INSTANCE_ID" --output table

start:
	@INSTANCE_ID=$$(cat .iiq_instance_id); echo "Starting EC2 instance $$INSTANCE_ID..."; aws ec2 start-instances --region $(REGION) --instance-ids "$$INSTANCE_ID" --output table && aws ec2 wait instance-running --region $(REGION) --instance-ids "$$INSTANCE_ID" && $(MAKE) url

url:
	@INSTANCE_ID=$$(cat .iiq_instance_id); PUBLIC_IP=$$(aws ec2 describe-instances --region $(REGION) --instance-ids "$$INSTANCE_ID" --query "Reservations[0].Instances[0].PublicIpAddress" --output text); echo "IdentityIQ 9.0 ($(ENV)) URL: http://$$PUBLIC_IP:8080/identityiq"

build-war:
	bash ssb/build.sh $(ENV) $(BUCKET) $(REGION)
