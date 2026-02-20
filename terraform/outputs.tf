# outputs.tf — Values consumed by deploy.sh and Ansible after `terraform apply`

output "deployment_id" {
  description = "Unique identifier for this deployment (e.g. 'noble-salmon'). Used to name all AWS resources."
  value       = random_pet.deployment_id.id
}

output "public_ip" {
  description = "Public IP address of the TNZ emulator EC2 instance"
  value       = aws_instance.tnz_host.public_ip
}

output "key_file_path" {
  description = "Absolute path to the generated private key file on the local machine. Used by Ansible and SSH."
  value       = abspath(local_sensitive_file.private_key.filename)
}

output "ssh_connection_string" {
  description = "Ready-to-use SSH command for this deployment"
  value       = "ssh -i ${abspath(local_sensitive_file.private_key.filename)} ec2-user@${aws_instance.tnz_host.public_ip}"
}

output "instance_id" {
  description = "EC2 instance ID"
  value       = aws_instance.tnz_host.id
}
