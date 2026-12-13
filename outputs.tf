output "next_step" {
  depends_on = [terraform_data.iiq_ec2_instance]
  value      = "Open EC2 Console -> Instances -> click 'iiq-90-demo-server' to copy its Public IPv4 address, then open http://<PUBLIC_IP>:8080/identityiq after ~5 minutes."
}
