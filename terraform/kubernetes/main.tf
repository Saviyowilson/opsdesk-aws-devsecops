terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = "us-west-2"
}

# Existing VPC
data "aws_vpc" "existing" {
  filter {
    name   = "tag:Name"
    values = ["opsdesk-vpc"]
  }
}

# Existing Public Subnet
data "aws_subnet" "public" {
  vpc_id = data.aws_vpc.existing.id

  filter {
    name   = "tag:Name"
    values = ["opsdesk-public-subnet"]
  }
}

# Amazon Linux 2023 AMI
data "aws_ssm_parameter" "ami" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

# SSH access
variable "allowed_ssh_cidr" {
  type = string
}

# Kubernetes Security Group
resource "aws_security_group" "k8s" {
  name        = "opsdesk-k8s-sg"
  description = "Kubernetes cluster communication"
  vpc_id      = data.aws_vpc.existing.id

  ingress {
    description = "SSH access"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.allowed_ssh_cidr]
  }

  ingress {
    description = "Kubernetes API Server"
    from_port   = 6443
    to_port     = 6443
    protocol    = "tcp"
    self        = true
  }

  ingress {
    description = "Kubelet API"
    from_port   = 10250
    to_port     = 10250
    protocol    = "tcp"
    self        = true
  }

  ingress {
    description = "Flannel VXLAN"
    from_port   = 8472
    to_port     = 8472
    protocol    = "udp"
    self        = true
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "opsdesk-k8s-sg"
  }
}

# Kubernetes Master and Worker
resource "aws_instance" "k8s" {
  for_each = toset(["Master", "Worker"])

  ami                         = data.aws_ssm_parameter.ami.value
  instance_type               = "t3.medium"
  subnet_id                   = data.aws_subnet.public.id
  vpc_security_group_ids      = [aws_security_group.k8s.id]
  key_name                    = var.key_name
  associate_public_ip_address = true

  root_block_device {
    volume_size = 20
    volume_type = "gp3"
    encrypted   = true
  }

  metadata_options {
    http_tokens = "required"
  }

  tags = {
    Name = "OpsDesk-K8s-${each.key}"
  }
}

# Public IP addresses
output "public_ips" {
  value = {
    for name, instance in aws_instance.k8s :
    name => instance.public_ip
  }
}

# Private IP addresses
output "private_ips" {
  value = {
    for name, instance in aws_instance.k8s :
    name => instance.private_ip
  }
}
