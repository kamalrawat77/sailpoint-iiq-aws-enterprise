.PHONY: demo-up demo-down demo-stop demo-start demo-url prod-validate prod-plan

demo-up:
	export PATH="$$HOME/bin:$$PATH" && terraform init && terraform apply -var-file="environments/demo.tfvars" -auto-approve

demo-down:
	export PATH="$$HOME/bin:$$PATH" && terraform destroy -var-file="environments/demo.tfvars" -auto-approve
	@INSTANCE_IDS=$$(aws ec2 describe-instances --region us-east-2 --filters "Name=tag:Name,Values=iiq-90-demo-server" "Name=instance-state-name,Values=pending,running,stopping,stopped" --query "Reservations[*].Instances[*].InstanceId" --output text); if [ -n "$$INSTANCE_IDS" ]; then aws ec2 terminate-instances --region us-east-2 --instance-ids $$INSTANCE_IDS; fi

demo-stop:
	@INSTANCE_ID=$$(cat .iiq_instance_id); echo "Stopping EC2 instance $$INSTANCE_ID..."; aws ec2 stop-instances --region us-east-2 --instance-ids "$$INSTANCE_ID" --output table

demo-start:
	@INSTANCE_ID=$$(cat .iiq_instance_id); echo "Starting EC2 instance $$INSTANCE_ID..."; aws ec2 start-instances --region us-east-2 --instance-ids "$$INSTANCE_ID" --output table && aws ec2 wait instance-running --region us-east-2 --instance-ids "$$INSTANCE_ID" && $(MAKE) demo-url

demo-url:
	@INSTANCE_ID=$$(cat .iiq_instance_id); PUBLIC_IP=$$(aws ec2 describe-instances --region us-east-2 --instance-ids "$$INSTANCE_ID" --query "Reservations[0].Instances[0].PublicIpAddress" --output text); echo "IdentityIQ 9.0 UI URL: http://$$PUBLIC_IP:8080/identityiq"

prod-validate:
	export PATH="$$HOME/bin:$$PATH" && terraform init && terraform validate

prod-plan:
	export PATH="$$HOME/bin:$$PATH" && terraform init && terraform plan -var-file="environments/enterprise.tfvars"
