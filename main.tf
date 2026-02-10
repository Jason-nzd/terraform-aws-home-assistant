# Basic AWS provider configuration
provider "aws" {
  region = var.aws_region
}
variable "aws_region" {
  type        = string
  description = "AWS region to deploy resources in"
}
variable "ec2_instance_type" {
  type        = string
  description = "EC2 instance type for Home Assistant - t3.small or t3.micro recommended"
}
variable "key_pair_name" {
  type        = string
  description = "Existing AWS key pair name"
}
variable "local_private_key_path" {
  type        = string
  description = "Path to your local .pem file for SSH access"
}

# Ubuntu 22.04 LTS AMI
data "aws_ami" "ubuntu_2204" {
  most_recent = true

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }

  owners = ["099720109477"]
}

# Use default VPC and its subnets
data "aws_vpc" "default" {
  default = true
}
data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
}

# Self-signed certificate
resource "tls_private_key" "self_signed_key" {
  algorithm = "RSA"
  rsa_bits  = 2048
}
resource "tls_self_signed_cert" "self_signed_cert" {
  private_key_pem = tls_private_key.self_signed_key.private_key_pem

  subject {
    common_name  = "homeassistant.local"
    organization = "Home Assistant"
  }

  validity_period_hours = 8760

  allowed_uses = [
    "key_encipherment",
    "digital_signature",
    "server_auth"
  ]
}
resource "aws_acm_certificate" "self_signed" {
  private_key       = tls_private_key.self_signed_key.private_key_pem
  certificate_body  = tls_self_signed_cert.self_signed_cert.cert_pem
  certificate_chain = tls_self_signed_cert.self_signed_cert.cert_pem
}

# Automatically detect your public IP
data "http" "my_ip" {
  url = "https://checkip.amazonaws.com"
}
locals {
  my_ip_cidr = "${chomp(data.http.my_ip.response_body)}/32"
}

# ALB security group (only your IP allowed)
resource "aws_security_group" "alb_sg" {
  name        = "alb-sg"
  description = "Allow HTTPS from your IP"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description = "HTTPS from your IP"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [local.my_ip_cidr]
  }

  egress {
    description = "Allow all outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# EC2 security group (only ALB + your IP for SSH)
resource "aws_security_group" "ec2_sg" {
  name        = "ec2-sg"
  description = "Allow ALB to reach EC2"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description = "Home Assistant from ALB"
    from_port   = 8123
    to_port     = 8123
    protocol    = "tcp"
    security_groups = [aws_security_group.alb_sg.id]
  }

  ingress {
    description = "SSH from your IP"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [local.my_ip_cidr]
  }

  egress {
    description = "Allow all outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# EC2 instance running Home Assistant
resource "aws_instance" "home_assistant" {
  ami                    = data.aws_ami.ubuntu_2204.id
  instance_type          = var.ec2_instance_type
  key_name               = var.key_pair_name
  subnet_id              = data.aws_subnets.default.ids[0]
  vpc_security_group_ids = [aws_security_group.ec2_sg.id]

  user_data = <<EOF
#!/bin/bash
sleep 10
set -e
export DEBIAN_FRONTEND=noninteractive

apt-get update -y
apt-get install -y ca-certificates curl gnupg lsb-release

install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg | gpg --dearmor -o /etc/apt/keyrings/docker.gpg
chmod a+r /etc/apt/keyrings/docker.gpg

echo \
  "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu \
  $(lsb_release -cs) stable" | tee /etc/apt/sources.list.d/docker.list > /dev/null

apt-get update -y
apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

systemctl enable docker
systemctl start docker

# Allow ubuntu user to run docker without sudo
usermod -aG docker ubuntu

mkdir -p /home/ubuntu/homeassistant
mkdir -p /home/ubuntu/homeassistant/config

# Write corrected Home Assistant configuration.yaml
cat << 'EOC' > /home/ubuntu/homeassistant/config/configuration.yaml
default_config:

frontend:
  themes: !include_dir_merge_named themes

automation: !include automations.yaml
script: !include scripts.yaml
scene: !include scenes.yaml

homeassistant:
  external_url: "https://${aws_lb.ha_alb.dns_name}"
  internal_url: "http://localhost:8123"
  allowlist_external_dirs:
    - "/config"

http:
  use_x_forwarded_for: true
  trusted_proxies:
    - 172.31.0.0/16
EOC

# Fix permissions so HA and ubuntu can edit config
chown -R ubuntu:ubuntu /home/ubuntu/homeassistant

# Create docker-compose.yml
cat << 'EOC' > /home/ubuntu/homeassistant/docker-compose.yml
version: '3'
services:
  homeassistant:
    container_name: homeassistant
    image: ghcr.io/home-assistant/home-assistant:stable
    volumes:
      - /home/ubuntu/homeassistant/config:/config
      - /etc/localtime:/etc/localtime:ro
    restart: unless-stopped
    network_mode: host
EOC

docker compose -f /home/ubuntu/homeassistant/docker-compose.yml up -d
EOF

  tags = {
    Name = "home-assistant"
  }

  root_block_device {
    volume_size = 20
    volume_type = "gp3"
  }
}

# ALB
resource "aws_lb" "ha_alb" {
  name               = "ha-alb"
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb_sg.id]
  subnets            = data.aws_subnets.default.ids
}
resource "aws_lb_target_group" "ha_tg" {
  name     = "ha-tg"
  port     = 8123
  protocol = "HTTP"
  vpc_id   = data.aws_vpc.default.id

  health_check {
    path                = "/"
    port                = "8123"
    protocol            = "HTTP"
    healthy_threshold   = 2
    unhealthy_threshold = 2
    timeout             = 5
    interval            = 15
  }
}
resource "aws_lb_target_group_attachment" "ha_attach" {
  target_group_arn = aws_lb_target_group.ha_tg.arn
  target_id        = aws_instance.home_assistant.id
  port             = 8123
}
resource "aws_lb_listener" "https_listener" {
  load_balancer_arn = aws_lb.ha_alb.arn
  port              = "443"
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-2016-08"
  certificate_arn   = aws_acm_certificate.self_signed.arn

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.ha_tg.arn
  }
}

output "home_assistant_url" {
  description = "HTTPS URL for Home Assistant via ALB"
  value       = "https://${aws_lb.ha_alb.dns_name}"
}

output "ssh_command" {
  description = "SSH command for Windows PowerShell"
  value       = "ssh -i ${var.local_private_key_path} ubuntu@${aws_instance.home_assistant.public_ip}"
}