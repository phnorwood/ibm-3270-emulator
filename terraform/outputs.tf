# outputs.tf — Useful values to display after `terraform apply`

output "public_ip" {
  description = "Public IP address of the TNZ emulator EC2 instance"
  value       = aws_instance.tnz_host.public_ip
}

output "ssh_connection_string" {
  description = "Ready-to-use SSH command (replace <key>.pem with your actual key file path)"
  value       = "ssh -i <key>.pem ec2-user@${aws_instance.tnz_host.public_ip}"
}

output "instance_id" {
  description = "EC2 instance ID (useful for aws CLI operations)"
  value       = aws_instance.tnz_host.id
}
