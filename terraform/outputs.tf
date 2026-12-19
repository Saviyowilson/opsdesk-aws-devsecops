output "vpc_id" {
  description = "OpsDesk VPC ID"
  value       = aws_vpc.main.id
}

output "app_instance_id" {
  description = "Application EC2 instance ID"
  value       = aws_instance.app.id
}

output "app_public_ip" {
  description = "Application EC2 public IP"
  value       = aws_instance.app.public_ip
}

output "app_url" {
  description = "OpsDesk application URL"
  value       = "http://${aws_instance.app.public_ip}:5000"
}

output "rds_endpoint" {
  description = "RDS database hostname"
  value       = aws_db_instance.main.address
}

output "database_name" {
  value = aws_db_instance.main.db_name
}

output "db_secret_arn" {
  description = "Database credentials secret ARN"
  value       = aws_db_instance.main.master_user_secret[0].secret_arn
}

output "ecr_repository_url" {
  description = "Amazon ECR repository URL"
  value       = aws_ecr_repository.app.repository_url
}
